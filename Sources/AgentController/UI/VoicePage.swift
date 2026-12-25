import SwiftUI
import AppKit
import Carbon.HIToolbox

/// 当前键盘输入法的 InputSourceID（如 "com.tencent.inputmethod.chatterfly.pinyin"）。
func currentInputSourceID() -> String? {
    guard let source = TISCopyCurrentKeyboardInputSource()?.takeRetainedValue(),
          let ptr = TISGetInputSourceProperty(source, kTISPropertyInputSourceID) else { return nil }
    return Unmanaged<CFString>.fromOpaque(ptr).takeUnretainedValue() as String
}

/// 语音工作台（对齐 DESIGN.md 与定稿 v16 三区块满宽节奏，严格零 Emoji）。
@MainActor
struct VoicePage: View {
    // MARK: 纯表示逻辑（供 --self-test 断言联动与零豆包硬编码/零 Emoji）

    nonisolated static func blackHoleActionTitle(for status: BlackHoleStatus) -> String {
        BlackHoleManager.primaryActionTitle(for: status)
    }

    nonisolated static func signalChainSummary(voiceMode: VoiceMode,
                                             remote: RemoteModel,
                                             toolID: VoiceToolID,
                                             blackHole: BlackHoleStatus)
        -> (source: String, blackHole: String, tool: String) {
        let source = voiceMode == .macMic ? "Mac 内置麦克风" : remote.shortName
        let bhText: String
        switch blackHole {
        case .ready(let installed, _):
            bhText = "v\(installed) · UID 已就绪"
        case .updateAvailable(let installed, let bundled):
            bhText = "v\(installed) → 可升级 v\(bundled)"
        case .needsReload(let installed, _):
            bhText = "v\(installed) · 需重载音频服务"
        case .notInstalled:
            bhText = "未安装 · 支持一键部署"
        }
        let tool = VoiceToolRegistry.descriptor(for: toolID).name
        return (source, bhText, tool)
    }

    nonisolated static func toolPresentationTexts(for toolID: VoiceToolID,
                                                  probe: VoiceProbeResult?) -> [String] {
        let desc = VoiceToolRegistry.descriptor(for: toolID)
        var out = [
            desc.name,
            desc.shortTag,
            "防短按阈值 \(desc.defaultMinHoldMs) ms",
            "「\(desc.name)」两步对齐说明（\(desc.bundleSummary)）",
        ]
        out.append(contentsOf: desc.alignmentSteps(probe: probe))
        return out
    }

    @EnvironmentObject var model: AppModel

    @Environment(\.colorScheme) private var colorScheme
    @State private var showPerAppOverrides = false
    @State private var selectedProfile = "global"
    @State private var showAddApp = false

    private var activeToolID: VoiceToolID { model.activeVoiceToolID }
    private var activeDescriptor: VoiceToolDescriptor { model.activeVoiceToolDescriptor }
    private var activeProbe: VoiceProbeResult? { model.voiceProbe(for: activeToolID) }
    private var activeRule: VoiceTriggerRule { model.voiceRule(for: "global") }
    private var activeShortcut: VoiceShortcut { model.voiceShortcut(for: "global") }

    private var selectableProfiles: [String] {
        ["global"] + model.config.profiles.keys.filter { $0 != "global" }.sorted {
            profileDisplayName($0) < profileDisplayName($1)
        }
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                headerSection
                PageStatusBanner(page: .voice)

                if model.voiceMode == .remoteMic && !model.blackHoleStatus.isReady {
                    StatusBanner(
                        kind: .warning,
                        title: blackHoleBannerTitle,
                        detail: "遥控器麦克风依赖 \(CoreAudioDevices.blackHole2chUID)，未就绪时已自动阻止回退扬声器外放。",
                        actionTitle: Self.blackHoleActionTitle(for: model.blackHoleStatus),
                        action: { model.performPrimaryBlackHoleAction() }
                    )
                }

                signalChainHeroCard
                blackHoleManagementCard
                voiceToolStudioCard
            }
            .padding(.horizontal, Spacing.page)
            .padding(.vertical, 20)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .sheet(isPresented: $showAddApp) { AddRunningAppSheet { selectedProfile = $0 } }
        .onAppear {
            if model.services != nil {
                model.refreshBlackHoleStatus()
                if model.voiceProbes.isEmpty {
                    model.reprobeVoiceTools(applyAutoProbed: false)
                }
            }
        }
    }

    // MARK: 顶栏（标题 + 三段模式切换）

    private var headerSection: some View {
        PageHeader(title: "语音",
                   subtitle: "可视化音频链路监控 · 内置官方原签 BlackHole 2ch 一键部署 · 自由选择 Chatterfly、豆包、网易叭哥说或任意系统输入法。") {
            Spacer(minLength: 12)
            Picker("输入模式", selection: $model.voiceMode) {
                Text("遥控器麦克风").tag(VoiceMode.remoteMic)
                Text("Mac 麦克风").tag(VoiceMode.macMic)
                Text("关闭").tag(VoiceMode.off)
            }
            .pickerStyle(.segmented)
            .labelsHidden()
            .frame(maxWidth: 300)
        }
    }

    private var blackHoleBannerTitle: String {
        switch model.blackHoleStatus {
        case .notInstalled:
            return "BlackHole 2ch 未安装"
        case .needsReload:
            return "BlackHole 2ch 驱动需重载音频服务"
        case .updateAvailable(let cur, let target):
            return "检测到旧版 BlackHole 2ch v\(cur)（可升至 v\(target)）"
        case .ready:
            return "BlackHole 2ch 已就绪"
        }
    }

    // MARK: 区块 1：实时音频信号链 + 电平表与实时增益

    private var signalChainHeroCard: some View {
        let chain = Self.signalChainSummary(
            voiceMode: model.voiceMode,
            remote: model.displayRemoteModel,
            toolID: activeToolID,
            blackHole: model.blackHoleStatus
        )
        let bhReady = model.blackHoleStatus.isReady
        let isRemoteFlow = model.voiceMode == .remoteMic
        let isAnyVoiceOn = model.voiceMode != .off

        return VStack(alignment: .leading, spacing: 14) {
            ViewThatFits(in: .horizontal) {
                HStack(spacing: 10) {
                    signalNodeSource(title: chain.source).frame(minWidth: 175)
                    signalArrow(active: isRemoteFlow, vertical: false)
                    signalNodeBlackHole(subtitle: chain.blackHole, ready: bhReady, active: isRemoteFlow).frame(minWidth: 175)
                    signalArrow(active: isAnyVoiceOn, vertical: false)
                    signalNodeVoiceTool(title: chain.tool, subtitle: activeDescriptor.shortTag).frame(minWidth: 175)
                }
                VStack(alignment: .leading, spacing: 6) {
                    signalNodeSource(title: chain.source)
                    HStack {
                        Spacer()
                        signalArrow(active: isRemoteFlow, vertical: true)
                        Spacer()
                    }
                    signalNodeBlackHole(subtitle: chain.blackHole, ready: bhReady, active: isRemoteFlow)
                    HStack {
                        Spacer()
                        signalArrow(active: isAnyVoiceOn, vertical: true)
                        Spacer()
                    }
                    signalNodeVoiceTool(title: chain.tool, subtitle: activeDescriptor.shortTag)
                }
            }

            Divider()

            ViewThatFits(in: .horizontal) {
                HStack(spacing: 16) {
                    vuMeterGroup
                    Spacer(minLength: 8)
                    gainControlGroup
                }
                VStack(alignment: .leading, spacing: 10) {
                    vuMeterGroup
                    gainControlGroup
                }
            }
        }
        .padding(16)
        .cardBackground(in: RoundedRectangle(cornerRadius: 14, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous)
            .stroke(Color(nsColor: .separatorColor), lineWidth: 0.75))
    }

    private var vuMeterGroup: some View {
        HStack(spacing: 10) {
            Text("实时拾音电平")
                .font(.system(size: 11.5, weight: .semibold))
                .foregroundStyle(.secondary)
                .noWrap()
            LevelMeterView(bars: model.levelBars, active: model.voiceActive)
                .frame(maxWidth: 210)
        }
    }

    private var gainControlGroup: some View {
        HStack(spacing: 8) {
            Text("PCM 输入增益")
                .font(.system(size: 11.5))
                .foregroundStyle(.secondary)
                .noWrap()
            Slider(value: $model.voiceGainDb, in: -6...18, step: 1)
                .frame(width: 120)
            Text(String(format: "%+.0f dB", model.voiceGainDb))
                .font(.system(size: 11, weight: .semibold, design: .monospaced))
                .monospacedDigit()
                .foregroundStyle(Palette.onSurface(colorScheme))
                .padding(.horizontal, 7)
                .padding(.vertical, 3)
                .background(Color.primary.opacity(colorScheme == .dark ? 0.10 : 0.06),
                            in: RoundedRectangle(cornerRadius: 6, style: .continuous))
                .frame(minWidth: 54)
        }
    }

    private func signalNodeSource(title: String) -> some View {
        let subtitle: String
        switch model.voiceMode {
        case .remoteMic: subtitle = "ATVV 16kHz ADPCM"
        case .macMic:    subtitle = "直接收音 · 跳过虚拟声卡"
        case .off:       subtitle = "语音键已释放给普通映射"
        }
        return HStack(spacing: 10) {
            if model.voiceMode == .macMic {
                medallion(symbol: "mic.fill",
                          colors: [Color(nsColor: .secondaryLabelColor), Color(nsColor: .tertiaryLabelColor)],
                          size: 30)
            } else {
                ZStack {
                    RoundedRectangle(cornerRadius: 7, style: .continuous)
                        .fill(Color.secondary.opacity(0.10))
                    RemoteArtwork2DView(model: model.displayRemoteModel,
                                        selected: .constant(.voice),
                                        flashing: nil,
                                        emphasized: [],
                                        interactive: false,
                                        connected: model.connected)
                        .frame(width: 16, height: 34)
                }
                .frame(width: 30, height: 38)
            }
            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                    .font(.system(size: 12.5, weight: .semibold))
                    .lineLimit(1)
                Text(subtitle)
                    .font(.system(size: 10.5))
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 8)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color.primary.opacity(colorScheme == .dark ? 0.04 : 0.03),
                    in: RoundedRectangle(cornerRadius: 10, style: .continuous))
    }

    private func signalNodeBlackHole(subtitle: String, ready: Bool, active: Bool) -> some View {
        HStack(spacing: 10) {
            medallion(symbol: "waveform",
                      colors: ready ? [Color.green, Color.green.opacity(0.75)] : [Color.orange, Color.orange.opacity(0.75)],
                      size: 30)
            VStack(alignment: .leading, spacing: 2) {
                Text("BlackHole 2ch")
                    .font(.system(size: 12.5, weight: .semibold))
                    .lineLimit(1)
                Text(subtitle)
                    .font(.system(size: 10.5))
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 8)
        .frame(maxWidth: .infinity, alignment: .leading)
        .opacity(active ? 1.0 : 0.55)
        .background(Color.primary.opacity(colorScheme == .dark ? 0.04 : 0.03),
                    in: RoundedRectangle(cornerRadius: 10, style: .continuous))
    }

    private func signalNodeVoiceTool(title: String, subtitle: String) -> some View {
        HStack(spacing: 10) {
            VoiceBrandLogoView(toolID: activeToolID, size: 30)
            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                    .font(.system(size: 12.5, weight: .semibold))
                    .lineLimit(1)
                Text(subtitle)
                    .font(.system(size: 10.5))
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 8)
        .frame(maxWidth: .infinity, alignment: .leading)
        .opacity(model.voiceMode == .off ? 0.5 : 1.0)
        .background(Color.primary.opacity(colorScheme == .dark ? 0.04 : 0.03),
                    in: RoundedRectangle(cornerRadius: 10, style: .continuous))
    }

    private func signalArrow(active: Bool, vertical: Bool = false) -> some View {
        Image(systemName: vertical ? "arrow.down" : "arrow.right")
            .font(.system(size: 12, weight: .semibold))
            .foregroundStyle(model.voiceActive && active
                             ? Palette.success(colorScheme)
                             : Color.secondary.opacity(active ? 0.68 : 0.30))
            .accessibilityHidden(true)
    }

    private func medallion(symbol: String, colors: [Color], size: CGFloat) -> some View {
        ZStack {
            RoundedRectangle(cornerRadius: size * 0.28, style: .continuous)
                .fill(LinearGradient(colors: colors, startPoint: .topLeading, endPoint: .bottomTrailing))
            Image(systemName: symbol)
                .font(.system(size: size * 0.48, weight: .semibold))
                .foregroundStyle(.white)
        }
        .frame(width: size, height: size)
        .accessibilityHidden(true)
    }

    // MARK: 区块 2：满宽两行式内置 BlackHole 2ch 虚拟声卡卡

    private var blackHoleManagementCard: some View {
        let status = model.blackHoleStatus
        let ready = status.isReady

        return VStack(alignment: .leading, spacing: 10) {
            // 第 1 行：标题 + 状态/技术徽标 + 只读上游版本检查（1024/窄窗自动折为两行，确保零水平溢出）
            ViewThatFits(in: .horizontal) {
                HStack(spacing: 8) {
                    blackHoleTitleAndBadge(ready: ready, status: status)
                    neutralTag(CoreAudioDevices.blackHole2chUID)
                    neutralTag("Apple Developer ID 原签校验")
                    Spacer(minLength: 8)
                    upstreamCheckControl
                }
                VStack(alignment: .leading, spacing: 8) {
                    HStack(spacing: 8) {
                        blackHoleTitleAndBadge(ready: ready, status: status)
                        Spacer(minLength: 6)
                        upstreamCheckControl
                    }
                    HStack(spacing: 6) {
                        neutralTag(CoreAudioDevices.blackHole2chUID)
                        neutralTag("Apple Developer ID 原签校验")
                        Spacer(minLength: 0)
                    }
                }
            }

            Divider()

            // 第 2 行：安全隔离说明 + 一键部署/校验按钮
            ViewThatFits(in: .horizontal) {
                HStack(alignment: .center, spacing: 12) {
                    blackHoleDescriptionColumn(ready: ready, status: status)
                    Spacer(minLength: 8)
                    blackHoleActionControl(ready: ready, status: status)
                }
                VStack(alignment: .leading, spacing: 8) {
                    blackHoleDescriptionColumn(ready: ready, status: status)
                    HStack {
                        Spacer(minLength: 0)
                        blackHoleActionControl(ready: ready, status: status)
                    }
                }
            }
        }
        .padding(16)
        .cardBackground(in: RoundedRectangle(cornerRadius: 14, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous)
            .stroke(Color(nsColor: .separatorColor), lineWidth: 0.75))
    }

    private func blackHoleTitleAndBadge(ready: Bool, status: BlackHoleStatus) -> some View {
        HStack(spacing: 8) {
            medallion(symbol: "waveform",
                      colors: ready ? [Color.green, Color.green.opacity(0.75)] : [Color.orange, Color.orange.opacity(0.75)],
                      size: 26)
            Text("内置 BlackHole 2ch 虚拟声卡")
                .font(.system(size: 14, weight: .semibold))
                .noWrap()
            statusBadge(blackHoleBadgeText(for: status), tint: ready ? .green : .orange)
        }
    }

    private func blackHoleDescriptionColumn(ready: Bool, status: BlackHoleStatus) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(ready
                 ? "精确绑定 BlackHole2ch_UID（与 16ch 互不干扰）；关闭语音或切换 Mac 麦克风时立即切断转发，绝不回退扬声器外放。"
                 : "调用随包内置且经官方签名校验的 v\(status.bundledVersion) 安装包，单次管理员授权完成安装、coreaudiod 重载与 UID 校验。")
                .font(.system(size: 12))
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
            if let msg = model.blackHoleActionMessage, !msg.isEmpty {
                Text(msg)
                    .font(.system(size: 11.5))
                    .foregroundStyle(ready ? .green : .orange)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }

    @ViewBuilder
    private func blackHoleActionControl(ready: Bool, status: BlackHoleStatus) -> some View {
        if model.blackHoleBusy {
            HStack(spacing: 6) {
                ProgressView().controlSize(.small)
                Text("正在校验并处理…").font(.caption).foregroundStyle(.secondary).noWrap()
            }
        } else if ready {
            Button {
                model.reverifyBlackHoleStatus()
            } label: {
                Label("重新校验驱动状态", systemImage: "arrow.counterclockwise")
            }
            .controlSize(.small)
            .noWrap()
        } else {
            Button(Self.blackHoleActionTitle(for: status)) {
                model.performPrimaryBlackHoleAction()
            }
            .buttonStyle(.borderedProminent)
            .controlSize(.small)
            .noWrap()
        }
    }

    @ViewBuilder
    private var upstreamCheckControl: some View {
        switch model.blackHoleUpstream {
        case .idle:
            Button("检查上游更新") {
                model.checkBlackHoleUpstream()
            }
            .controlSize(.small)
            .noWrap()
        case .checking:
            HStack(spacing: 4) {
                ProgressView().controlSize(.mini)
                Text("检查中…").font(.caption).foregroundStyle(.secondary).noWrap()
            }
        case .upToDate(let bundled):
            Button {
                model.checkBlackHoleUpstream()
            } label: {
                statusBadge("上游已是最新 v\(bundled)", tint: .green)
            }
            .buttonStyle(.plain)
            .help("点击重新检查 ExistentialAudio/BlackHole 最新 Release")
        case .upstreamNewer(let latest, _, let url):
            Button {
                NSWorkspace.shared.open(url)
            } label: {
                statusBadge("上游已发 v\(latest) · 查看", tint: .orange)
            }
            .buttonStyle(.plain)
            .help("上游已有新版，待 AgentController 下次发版评审内置更新；点击查看 GitHub Release")
        case .failed(let reason):
            Button("重试上游检查") {
                model.checkBlackHoleUpstream()
            }
            .controlSize(.small)
            .noWrap()
            .help(reason)
        }
    }

    private func blackHoleBadgeText(for status: BlackHoleStatus) -> String {
        switch status {
        case .ready(let installed, _):       return "已安装并加载 v\(installed)"
        case .updateAvailable(_, let b):     return "可一键升级至内置 v\(b)"
        case .needsReload(let installed, _): return "已装 v\(installed) · 需重载"
        case .notInstalled:                  return "尚未安装驱动"
        }
    }

    // MARK: 区块 3：满宽目标语音输入工具与触发快捷键

    private var voiceToolStudioCard: some View {
        let probeBadgeText: String = {
            if activeRule.autoProbed == false { return "自定义录制热键" }
            if let probe = activeProbe { return probe.badgeText }
            return "默认热键"
        }()
        let probeTint: Color = {
            if activeRule.autoProbed == false { return Palette.onSurfaceMuted(colorScheme) }
            switch activeProbe?.status {
            case .probed:          return Palette.success(colorScheme)
            case .systemDictation: return Palette.onSurfaceMuted(colorScheme)
            default:               return Palette.warning(colorScheme)
            }
        }()
        let currentMinHold = activeRule.minHoldMs ?? activeDescriptor.defaultMinHoldMs

        return VStack(alignment: .leading, spacing: 14) {
            // 两行标题栈（严格符合 DESIGN.md 防窄窗孤字折行）
            VStack(alignment: .leading, spacing: 4) {
                HStack(spacing: 8) {
                    Text("目标语音输入工具与触发快捷键")
                        .font(.system(size: 14, weight: .semibold))
                        .noWrap()
                    statusBadge(probeBadgeText, tint: probeTint)
                    Spacer(minLength: 0)
                    if let probeMsg = model.voiceProbeMessage, !probeMsg.isEmpty {
                        Text(probeMsg)
                            .font(.system(size: 11))
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                    }
                }
                Text("支持自由切换输入法或独立桌面语音 Agent，启动时自动探测各输入法内已绑定的触发热键")
                    .font(.system(size: 12))
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }

            // 4 品牌工具卡片（2×2 满宽网格，宽窄窗零横滚）
            LazyVGrid(columns: [GridItem(.flexible(), spacing: 10), GridItem(.flexible(), spacing: 10)], spacing: 10) {
                ForEach(VoiceToolRegistry.all, id: \.id) { desc in
                    voiceToolCard(desc)
                }
            }

            Divider()

            // 热键操作条：宽窗单行、窄窗自动折为两行（防横向溢出）
            ViewThatFits(in: .horizontal) {
                HStack(alignment: .center, spacing: 12) {
                    hotkeyActionLeftGroup
                    Spacer(minLength: 8)
                    hotkeyActionRightGroup(currentMinHold: currentMinHold)
                }
                VStack(alignment: .leading, spacing: 10) {
                    hotkeyActionLeftGroup
                    hotkeyActionRightGroup(currentMinHold: currentMinHold)
                }
            }

            // 动态两步对齐说明（随当前工具变化，彻底消除豆包硬编码）
            let steps = activeDescriptor.alignmentSteps(probe: activeProbe)
            VStack(alignment: .leading, spacing: 5) {
                Text("「\(activeDescriptor.name)」两步对齐说明（\(activeDescriptor.bundleSummary)）")
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(.primary)
                ForEach(Array(steps.enumerated()), id: \.offset) { idx, line in
                    Text("\(idx + 1). \(line)")
                        .font(.system(size: 11.5))
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            .padding(12)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(Color.primary.opacity(colorScheme == .dark ? 0.04 : 0.03),
                        in: RoundedRectangle(cornerRadius: 10, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 10, style: .continuous)
                .stroke(Color(nsColor: .separatorColor), lineWidth: 0.6))

            // 折叠式按 App 独立语音规则覆写（保留既有 per-app 能力）
            Divider()
            PrototypeDisclosure(isExpanded: $showPerAppOverrides) {
                perAppVoiceOverrideSection
                    .padding(.top, 10)
            } label: {
                HStack(spacing: 6) {
                    Text("按 App 独立语音规则")
                        .font(.system(size: 12.5, weight: .medium))
                    Text("为特定前台应用单独覆盖语音工具或触发快捷键")
                        .font(.system(size: 11.5))
                        .foregroundStyle(.secondary)
                }
            }
        }
        .padding(16)
        .cardBackground(in: RoundedRectangle(cornerRadius: 14, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous)
            .stroke(Color(nsColor: .separatorColor), lineWidth: 0.75))
    }

    private var hotkeyActionLeftGroup: some View {
        HStack(spacing: 8) {
            Text("当前触发按键")
                .font(.system(size: 12, weight: .medium))
                .noWrap()
            KeycapSymbolsView(
                shortcut: activeShortcut,
                probeSource: activeRule.autoProbed == false ? "手动录制覆盖" : activeProbe?.sourcePath,
                compact: false
            )
            Button {
                model.reprobeVoiceTools(applyAutoProbed: true)
            } label: {
                Label("重新探测", systemImage: "arrow.counterclockwise")
            }
            .controlSize(.small)
            .noWrap()
            .help("重新扫描本机输入法 plist / JSON 与系统听写配置")
            VoiceShortcutRecorderButton(currentShortcut: activeShortcut) { recorded in
                model.applyRecordedVoiceShortcut(recorded, for: "global")
            }
        }
    }

    private func hotkeyActionRightGroup(currentMinHold: Int) -> some View {
        HStack(spacing: 8) {
            Text("触发方式")
                .font(.system(size: 12))
                .foregroundStyle(.secondary)
                .noWrap()
            Picker("", selection: globalTriggerModeBinding) {
                Text("按住说话 (推荐)").tag("hold")
                Text("单击开始 / 再击结束").tag("tap")
                Text("双击开始 / 单击结束").tag("double")
            }
            .labelsHidden()
            .frame(width: 150)
            neutralTag("防短按阈值 \(currentMinHold) ms")
        }
    }

    private func voiceToolCard(_ desc: VoiceToolDescriptor) -> some View {
        let selected = activeToolID == desc.id
        let probe = model.voiceProbe(for: desc.id)
        let installed = model.isVoiceToolInstalled(desc.id)
        let cardShortcut = selected ? activeShortcut : (probe?.shortcut ?? desc.defaultShortcut)
        let cardProbeSource = (selected && activeRule.autoProbed == false) ? "手动录制覆盖" : probe?.sourcePath
        let accent = Palette.accent(colorScheme)

        return Button {
            guard installed else { return }
            model.selectVoiceTool(desc.id, for: "global")
        } label: {
            HStack(spacing: 10) {
                VoiceBrandLogoView(toolID: desc.id, size: 30)
                    .saturation(installed ? 1 : 0)
                VStack(alignment: .leading, spacing: 2) {
                    HStack(spacing: 5) {
                        Text(desc.name)
                            .font(.system(size: 12.5, weight: .semibold))
                            .foregroundStyle(installed ? .primary : .secondary)
                            .lineLimit(1)
                        if installed && desc.id != .custom && probe != nil {
                            Circle()
                                .fill(Color.green)
                                .frame(width: 6, height: 6)
                                .help("本机已检出此工具")
                                .accessibilityLabel("本机已安装")
                        }
                    }
                    Text(installed ? desc.shortTag : "本机未安装 · 已跳过热键探测")
                        .font(.system(size: 10.5))
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }
                Spacer(minLength: 4)
                if installed {
                    KeycapSymbolsView(
                        shortcut: cardShortcut,
                        probeSource: cardProbeSource,
                        compact: true
                    )
                } else {
                    Text("未安装")
                        .font(.system(size: 10.5, weight: .medium))
                        .foregroundStyle(.secondary)
                        .padding(.horizontal, 7)
                        .padding(.vertical, 3)
                        .background(Color.secondary.opacity(0.12), in: Capsule())
                        .noWrap()
                }
            }
            .padding(.horizontal, 11)
            .padding(.vertical, 9)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(selected && installed ? accent.opacity(colorScheme == .dark ? 0.16 : 0.08)
                                              : Color.primary.opacity(colorScheme == .dark ? 0.03 : 0.02),
                        in: RoundedRectangle(cornerRadius: 10, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 10, style: .continuous)
                .stroke(selected && installed ? accent : Color(nsColor: .separatorColor),
                        lineWidth: selected && installed ? 1.5 : 0.75))
            .opacity(installed ? 1.0 : 0.48)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .disabled(!installed)
        .help(installed ? "" : "未检测到本机安装「\(desc.name)」，安装后点击「重新探测」即可启用")
        .accessibilityAddTraits(selected ? [.isSelected] : [])
    }

    private var perAppVoiceOverrideSection: some View {
        let profileRule = model.voiceRule(for: selectedProfile)
        let profileShortcut = model.voiceShortcut(for: selectedProfile)
        let profileToolID = model.voiceToolID(for: selectedProfile)

        return VStack(alignment: .leading, spacing: 10) {
            Grid(alignment: .leading, horizontalSpacing: Spacing.intra, verticalSpacing: 10) {
                GridRow {
                    Text("适用 App").font(.callout).frame(width: 74, alignment: .leading)
                    Picker("", selection: $selectedProfile) {
                        ForEach(selectableProfiles, id: \.self) { profile in
                            Text(profileDisplayName(profile)).tag(profile)
                        }
                    }
                    .labelsHidden()
                    .frame(width: 220, alignment: .leading)
                    Button { showAddApp = true } label: {
                        Image(systemName: "plus")
                    }
                    .buttonStyle(.borderless)
                    .help("从运行中的 App 添加")
                }
                GridRow {
                    Text("语音工具").font(.callout).frame(width: 74, alignment: .leading)
                    Picker("", selection: Binding(
                        get: { profileToolID },
                        set: { newTool in
                            guard model.isVoiceToolInstalled(newTool) else { return }
                            model.selectVoiceTool(newTool, for: selectedProfile)
                        }
                    )) {
                        ForEach(VoiceToolRegistry.all, id: \.id) { desc in
                            let installed = model.isVoiceToolInstalled(desc.id)
                            Text(installed ? desc.name : "\(desc.name)（未安装）")
                                .tag(desc.id)
                        }
                    }
                    .labelsHidden()
                    .frame(width: 220, alignment: .leading)
                    Color.clear.frame(width: 16, height: 1)
                }
                GridRow {
                    Text("触发按键").font(.callout).frame(width: 74, alignment: .leading)
                    HStack(spacing: 8) {
                        KeycapSymbolsView(shortcut: profileShortcut, compact: true)
                        VoiceShortcutRecorderButton(currentShortcut: profileShortcut) { recorded in
                            model.applyRecordedVoiceShortcut(recorded, for: selectedProfile)
                        }
                    }
                    Color.clear.frame(width: 16, height: 1)
                }
                GridRow {
                    Text("触发方式").font(.callout).frame(width: 74, alignment: .leading)
                    Picker("", selection: Binding(
                        get: { profileRule.mode },
                        set: { val in model.updateVoiceRule(for: selectedProfile) { $0.mode = val } }
                    )) {
                        Text("按住说话").tag("hold")
                        Text("单击开始 / 再击结束").tag("tap")
                        Text("双击开始 / 单击结束").tag("double")
                    }
                    .labelsHidden()
                    .frame(width: 220, alignment: .leading)
                    Color.clear.frame(width: 16, height: 1)
                }
                if profileToolID == .custom {
                    GridRow {
                        Text("输入法前缀").font(.callout).frame(width: 74, alignment: .leading)
                        TextField("可选，留空不切输入法（如微信输入法 TIS 前缀）", text: Binding(
                            get: { profileRule.imeBundlePrefix ?? "" },
                            set: { raw in
                                let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
                                model.updateVoiceRule(for: selectedProfile) {
                                    $0.imeBundlePrefix = trimmed.isEmpty ? nil : trimmed
                                }
                            }
                        ))
                        .textFieldStyle(.roundedBorder)
                        .frame(maxWidth: 260)
                        Button("取当前") {
                            if let id = currentInputSourceID(), !id.isEmpty {
                                model.updateVoiceRule(for: selectedProfile) { $0.imeBundlePrefix = id }
                            }
                        }
                        .controlSize(.small)
                        .noWrap()
                        .help("读取系统当前键盘输入法的 InputSourceID")
                    }
                }
            }

            if selectedProfile != "global" {
                HStack {
                    Text(model.hasCustomVoiceRule(for: selectedProfile)
                         ? "此 App 使用独立语音规则" : "此 App 正在继承全局语音规则")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    Spacer()
                    if model.hasCustomVoiceRule(for: selectedProfile) {
                        Button("恢复继承全局") {
                            model.resetVoiceRuleToGlobal(for: selectedProfile)
                        }
                        .controlSize(.small)
                    }
                }
            }
        }
    }

    private var globalTriggerModeBinding: Binding<String> {
        Binding(
            get: { activeRule.mode },
            set: { val in model.updateVoiceRule(for: "global") { $0.mode = val } }
        )
    }

    // MARK: 小徽标

    private func statusBadge(_ text: String, tint: Color) -> some View {
        Text(text)
            .font(.system(size: 10.5, weight: .semibold))
            .foregroundStyle(tint)
            .padding(.horizontal, 8)
            .padding(.vertical, 3)
            .background(tint.opacity(0.13), in: Capsule())
            .noWrap()
    }

    private func neutralTag(_ text: String) -> some View {
        Text(text)
            .font(.system(size: 10.5, weight: .medium, design: .monospaced))
            .foregroundStyle(.secondary)
            .padding(.horizontal, 7)
            .padding(.vertical, 3)
            .background(Color.primary.opacity(colorScheme == .dark ? 0.08 : 0.05),
                        in: RoundedRectangle(cornerRadius: 6, style: .continuous))
            .noWrap()
    }
}

@MainActor
struct LevelMeterView: View {
    var bars: [Float]
    var active: Bool

    var body: some View {
        HStack(alignment: .bottom, spacing: 4) {
            ForEach(Array(bars.enumerated()), id: \.offset) { _, level in
                let h = max(4, CGFloat(level) * 28)
                Capsule()
                    .fill(color(for: level))
                    .frame(width: 5, height: h)
            }
            if active {
                Label("录音中", systemImage: "mic.fill")
                    .font(.caption)
                    .foregroundStyle(Color.accentColor)
                    .padding(.leading, 6)
            }
        }
        .frame(height: 30, alignment: .bottom)
        .animation(Motion.meter, value: bars)
    }

    private func color(for level: Float) -> Color {
        if level > 0.5 { return Color.accentColor }
        if level > 0.15 { return .secondary }
        return Color.secondary.opacity(0.32)
    }
}
