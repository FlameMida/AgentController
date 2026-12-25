import SwiftUI
import CoreBluetooth

// MARK: - 逐项检测行组件（首启向导 + 升级重授权复用）

@MainActor
struct PermissionCheckRow: View {
    var icon: String
    var title: String
    var explain: String
    var state: EnvCheckState
    var waitingForRestart = false
    var actionTitle: String = "去授权"
    var action: (() -> Void)?

    var body: some View {
        HStack(spacing: 10) {
            Image(systemName: icon).frame(width: 22).foregroundStyle(.secondary)
            VStack(alignment: .leading, spacing: 1) {
                Text(title).font(.callout)
                Text(explain).font(.caption).foregroundStyle(.secondary)
            }
            Spacer()
            switch state {
            case .granted:
                Label("已授权", systemImage: "checkmark")
                    .font(.caption).foregroundStyle(.green)
            case .denied:
                Label(waitingForRestart ? "等待重启" : "未授权",
                      systemImage: waitingForRestart ? "arrow.clockwise.circle.fill" : "circle.fill")
                    .font(.caption).foregroundStyle(waitingForRestart ? .orange : .red)
                if let action {
                    Button(actionTitle) { action() }
                        .controlSize(.small)
                }
            case .unknown:
                Label("检测中…", systemImage: "circle.dotted")
                    .font(.caption).foregroundStyle(.secondary)
                if let action {
                    Button(actionTitle) { action() }.controlSize(.small)
                }
            }
        }
        .padding(.vertical, 8)
        .padding(.horizontal, 12)
    }
}

/// 权限行分组卡片（原型 .group：圆角卡片底 + 细描边，行间分隔线对齐文字列）。
struct PermissionGroup<Content: View>: View {
    @ViewBuilder var content: Content

    var body: some View {
        VStack(alignment: .leading, spacing: 0) { content }
            .frame(maxWidth: .infinity, alignment: .leading)
            .cardBackground(in: RoundedRectangle(cornerRadius: Radius.card))
            .overlay(RoundedRectangle(cornerRadius: Radius.card)
                .stroke(Color(nsColor: .separatorColor), lineWidth: 0.5))
    }
}

/// 分组内行分隔线：从文字列起（图标 22 + 间距 10 + 行内边距 12）。
struct PermissionDivider: View {
    var body: some View { Divider().padding(.leading, 44) }
}

// MARK: - 首启三步向导（权限 → BlackHole → 配对）

@MainActor
struct OnboardingWizard: View {
    nonisolated static func pairingIllustrationConfig(for model: RemoteModel)
        -> (usesRealArtwork: Bool, interactive: Bool, emphasized: Set<RemoteKey>) {
        (model != .generic, false, [.home, .back])
    }

    nonisolated static func blackHoleActionTitle(for status: BlackHoleStatus) -> String {
        BlackHoleManager.primaryActionTitle(for: status)
    }

    nonisolated static func pairingVoiceTip(for descriptor: VoiceToolDescriptor) -> String {
        "使用遥控器麦克风模式前，请确认「\(descriptor.name)」内麦克风为「跟随系统默认输入」或 BlackHole 2ch。"
    }

    /// 仅在本步观察到由「未就绪 → 就绪」状态跃迁时自动进入第 3 步；本就已装好或从第 3 步返回时不踢走，留出时间选择语音工具。
    nonisolated static func shouldAutoAdvanceBlackHoleStep(step: Int,
                                                           sawNotReadyOnStep2: Bool,
                                                           status: BlackHoleStatus,
                                                           busy: Bool) -> Bool {
        step == 1 && sawNotReadyOnStep2 && status.isReady && !busy
    }

    @EnvironmentObject var model: AppModel
    @Environment(\.dismiss) private var dismiss
    @Environment(\.colorScheme) private var colorScheme

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var step: Int

    init(initialStep: Int = 0) {
        _step = State(initialValue: initialStep)
    }
    @State private var ax: EnvCheckState = .unknown
    @State private var im: EnvCheckState = .unknown
    @State private var bt: EnvCheckState = .unknown
    /// 必须强持有到 CoreBluetooth 回调返回；瞬时创建后立即释放会让首次授权弹窗不可靠。
    @State private var bluetoothPermissionManager: CBCentralManager?
    @State private var remote: EnvCheckState = .unknown
    @State private var pollTimer: Timer?
    @State private var scanTooLong = false
    @State private var axRequestOpened = false
    @State private var imRequestOpened = false
    @State private var sawBlackHoleNotReadyOnStep2 = false

    var body: some View {
        VStack(spacing: 16) {
            HStack {
                Spacer()
                // 步骤指示器
                HStack(spacing: 8) {
                    ForEach(0..<3, id: \.self) { i in
                        Capsule()
                            .fill(i == step ? Color.accentColor : Color.secondary.opacity(0.3))
                            .frame(width: i == step ? 20 : 8, height: 8)
                        if i < 2 { Rectangle().fill(Color.secondary.opacity(0.2)).frame(width: 32, height: 1) }
                    }
                }
                .animation(reduceMotion ? nil : Motion.focus, value: step)
                .accessibilityElement(children: .ignore)
                .accessibilityLabel("第 \(step + 1) 步，共 3 步")
                Spacer()
                Button {
                    dismiss()
                } label: {
                    Image(systemName: "xmark.circle.fill").foregroundStyle(.secondary)
                }
                .buttonStyle(.plain)
                .keyboardShortcut(.cancelAction)
                .help("稍后设置；下次启动仍会显示向导")
            }
            .padding(.top, 4)

            Group {
                switch step {
                case 0: permissionStep
                case 1: blackHoleStep
                default: pairingStep
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)

            Spacer(minLength: 0)

            HStack {
                if step > 0 { Button("上一步") { step -= 1 }.noWrap() }
                Button("退出 App") {
                    terminateApp(relaunch: false)
                }
                .noWrap()
                Spacer()
                if step == 0 {
                    if ax != .granted || im != .granted || axRequestOpened || imRequestOpened {
                        Button("退出并重新打开") {
                            terminateApp(relaunch: true)
                        }
                        .buttonStyle(.borderedProminent)
                        .help("macOS 需要重启 App 才会把新权限应用到输入通道")
                        .noWrap()
                    }
                    Button("下一步") { step = 1 }
                        .buttonStyle(.borderedProminent)
                        .noWrap()
                        .disabled(!(ax == .granted && im == .granted && bt == .granted))
                        .help(ax == .granted && im == .granted && bt == .granted ? "" : "授权全部完成后继续")
                } else if step == 1 {
                    Button(model.blackHoleStatus.isReady ? "下一步" : "跳过") { step = 2 }
                        .buttonStyle(.borderedProminent)
                        .noWrap()
                } else {
                    Button(remote == .granted ? "完成" : "稍后配对，直接完成") {
                        model.hasCompletedOnboarding = true
                        dismiss()
                    }
                    .buttonStyle(.borderedProminent)
                    .noWrap()
                }
            }
        }
        .padding(24)
        .frame(width: 520, height: 520)
        .glassSheetBackground()
        .onAppear { startPolling() }
        .onChange(of: step) { _, next in
            if next == 1 && !PermissionStatus.snapshotMode {
                model.reprobeVoiceTools(applyAutoProbed: false)
            }
        }
        .onDisappear {
            pollTimer?.invalidate(); pollTimer = nil
        }
    }

    // 第 1 步 · 权限
    private var permissionStep: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("第 1 步 · 授权").font(.title3.bold())
            Text("AgentController 需要三项系统权限才能接管遥控器按键。输入监控和辅助功能授权后，请点“退出并重新打开”。")
                .font(.caption).foregroundStyle(.secondary)
            PermissionGroup {
            PermissionCheckRow(icon: "antenna.radiowaves.left.and.right", title: "蓝牙",
                               explain: "连接遥控器、接收语音音频",
                               state: bt,
                               actionTitle: bt == .denied ? "去系统设置" : "去授权") {
                requestBluetoothPermission()
            }
            PermissionDivider()
            PermissionCheckRow(icon: "keyboard", title: "输入监控",
                               explain: "读取遥控器按键事件",
                               state: im,
                               waitingForRestart: imRequestOpened && im != .granted) {
                imRequestOpened = true
                _ = EnvironmentCheck.requestInputMonitoring()
                if let url = EnvironmentCheck.inputMonitoring().guideURL { NSWorkspace.shared.open(url) }
            }
            PermissionDivider()
            PermissionCheckRow(icon: "accessibility", title: "辅助功能",
                               explain: "把按键翻译成快捷键/系统动作",
                               state: ax,
                               waitingForRestart: axRequestOpened && ax != .granted) {
                axRequestOpened = true
                _ = EnvironmentCheck.requestAccessibility()
                if let url = EnvironmentCheck.accessibility().guideURL { NSWorkspace.shared.open(url) }
            }
            }
            Text("提示：正式签名版正常更新会保留授权；测试版或签名身份变化时可能需要重新授权。")
                .font(.footnote).foregroundStyle(.tertiary)
        }
    }

    // 第 2 步 · 内置 BlackHole 2ch 虚拟声卡与首选语音工具（对齐定稿 v16 onb-bh）
    private var blackHoleStep: some View {
        let status = model.blackHoleStatus
        let ready = status.isReady
        return VStack(alignment: .leading, spacing: 10) {
            Text("第 2 步 · 内置虚拟声卡与语音工具").font(.title3.bold())
            Text("AgentController 内置官方原签 BlackHole 2ch (v\(status.bundledVersion))，用于把遥控器语音安全送入你选择的语音输入工具。不用语音可跳过。")
                .font(.caption).foregroundStyle(.secondary)

            PermissionGroup {
                // 行 1：内置 BlackHole 2ch 驱动状态与一键部署
                HStack(spacing: 10) {
                    ZStack {
                        RoundedRectangle(cornerRadius: 7, style: .continuous)
                            .fill(LinearGradient(
                                colors: ready ? [Color.green, Color.green.opacity(0.75)]
                                              : [Color.orange, Color.orange.opacity(0.75)],
                                startPoint: .topLeading,
                                endPoint: .bottomTrailing
                            ))
                        Image(systemName: "waveform")
                            .font(.system(size: 13, weight: .semibold))
                            .foregroundStyle(.white)
                    }
                    .frame(width: 26, height: 26)
                    .accessibilityHidden(true)

                    VStack(alignment: .leading, spacing: 2) {
                        HStack(spacing: 6) {
                            Text("BlackHole 2ch").font(.callout.weight(.medium)).noWrap()
                            Text("内置 v\(status.bundledVersion)")
                                .font(.system(size: 10, weight: .medium))
                                .padding(.horizontal, 6)
                                .padding(.vertical, 2)
                                .background(Color.primary.opacity(colorScheme == .dark ? 0.11 : 0.07), in: Capsule())
                                .foregroundStyle(.secondary)
                                .noWrap()
                        }
                        Text(onboardingBlackHoleSubtitle(for: status))
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            .fixedSize(horizontal: false, vertical: true)
                    }

                    Spacer(minLength: 6)

                    if ready {
                        Label("已就绪", systemImage: "checkmark.circle.fill")
                            .font(.caption)
                            .foregroundStyle(.green)
                            .noWrap()
                    } else if model.blackHoleBusy {
                        HStack(spacing: 5) {
                            ProgressView().controlSize(.small)
                            Text("处理中…").font(.caption).foregroundStyle(.secondary).noWrap()
                        }
                    } else {
                        Button(Self.blackHoleActionTitle(for: status)) {
                            sawBlackHoleNotReadyOnStep2 = true
                            model.performPrimaryBlackHoleAction()
                        }
                        .buttonStyle(.borderedProminent)
                        .controlSize(.small)
                        .noWrap()
                    }
                }
                .padding(.vertical, 9)
                .padding(.horizontal, 12)

                PermissionDivider()

                // 行 2：本机已安装语音输入法检测与选择（未安装置灰、不探测快捷键）
                VStack(alignment: .leading, spacing: 8) {
                    HStack(alignment: .center, spacing: 8) {
                        VStack(alignment: .leading, spacing: 2) {
                            Text("本机语音输入工具").font(.callout.weight(.medium)).noWrap()
                            Text("自动检测安装状态，未安装项已跳过热键探测")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                                .lineLimit(1)
                                .truncationMode(.tail)
                        }
                        Spacer(minLength: 8)
                        Button {
                            model.reprobeVoiceTools(applyAutoProbed: false)
                        } label: {
                            Label("重新检测", systemImage: "arrow.clockwise")
                                .font(.system(size: 12, weight: .medium))
                        }
                        .buttonStyle(.bordered)
                        .controlSize(.regular)
                        .noWrap()
                    }
                    LazyVGrid(columns: [GridItem(.flexible(), spacing: 8), GridItem(.flexible(), spacing: 8)], spacing: 8) {
                        ForEach(VoiceToolRegistry.all, id: \.id) { desc in
                            onboardingVoiceToolTile(desc)
                        }
                    }
                }
                .padding(.vertical, 9)
                .padding(.horizontal, 12)
            }

            if let msg = model.blackHoleActionMessage, !msg.isEmpty {
                HStack(spacing: 6) {
                    if model.blackHoleBusy {
                        ProgressView().controlSize(.mini)
                    } else {
                        Image(systemName: ready ? "checkmark.circle.fill" : "info.circle.fill")
                            .foregroundStyle(ready ? .green : .orange)
                    }
                    Text(msg)
                        .font(.caption)
                        .foregroundStyle(ready ? .green : .secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }

            if ready {
                Label("BlackHole 2ch（\(CoreAudioDevices.blackHole2chUID)）已就绪，可继续下一步",
                      systemImage: "checkmark.circle.fill")
                    .font(.caption)
                    .foregroundStyle(.green)
            } else {
                Text("单次管理员授权即可完成：先校验 SHA-256 与 Apple Developer ID 开发者原签，再静默安装 .pkg、重载 coreaudiod 并轮询校验 \(CoreAudioDevices.blackHole2chUID)。")
                    .font(.footnote)
                    .foregroundStyle(.tertiary)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }

    private func onboardingVoiceToolTile(_ desc: VoiceToolDescriptor) -> some View {
        let installed = model.isVoiceToolInstalled(desc.id)
        let selected = model.activeVoiceToolID == desc.id && installed
        let probe = model.voiceProbe(for: desc.id)
        let accent = Palette.accent(colorScheme)
        let shape = RoundedRectangle(cornerRadius: 8, style: .continuous)

        return Button {
            guard installed else { return }
            model.selectVoiceTool(desc.id, for: "global")
        } label: {
            HStack(spacing: 7) {
                VoiceBrandLogoView(toolID: desc.id, size: 22)
                    .saturation(installed ? 1 : 0)
                VStack(alignment: .leading, spacing: 1) {
                    HStack(spacing: 4) {
                        Text(desc.name)
                            .font(.system(size: 11.5, weight: .semibold))
                            .foregroundStyle(installed ? .primary : .secondary)
                            .lineLimit(1)
                        if installed && desc.id != .custom && probe != nil {
                            Circle()
                                .fill(Color.green)
                                .frame(width: 5, height: 5)
                        }
                    }
                    Text(installed
                         ? (desc.id == .custom ? "自定义 / 系统听写" : (probe?.status == .probed ? "已安装 · 已探测热键" : "已安装"))
                         : "未安装")
                        .font(.system(size: 10))
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }
                Spacer(minLength: 2)
                if installed {
                    let shortcut = selected ? model.voiceShortcut(for: "global") : (probe?.shortcut ?? desc.defaultShortcut)
                    KeycapSymbolsView(shortcut: shortcut, compact: true)
                }
            }
            .padding(.horizontal, 8)
            .padding(.vertical, 6)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(selected ? accent.opacity(colorScheme == .dark ? 0.16 : 0.09)
                                 : Color.primary.opacity(colorScheme == .dark ? 0.04 : 0.03),
                        in: shape)
            .overlay(shape.stroke(selected ? accent : Color(nsColor: .separatorColor).opacity(0.6),
                                  lineWidth: selected ? 1.4 : 0.6))
            .opacity(installed ? 1.0 : 0.45)
            .contentShape(shape)
        }
        .buttonStyle(.plain)
        .disabled(!installed)
        .help(installed ? "" : "未检测到本机安装「\(desc.name)」，已跳过热键探测")
    }

    private func onboardingBlackHoleSubtitle(for status: BlackHoleStatus) -> String {
        switch status {
        case .ready(let installed, _):
            return "v\(installed) · \(CoreAudioDevices.blackHole2chUID) 双向流已就绪"
        case .updateAvailable(let installed, let bundled):
            return "当前 v\(installed)，可一键升级至内置 v\(bundled)"
        case .needsReload(let installed, _):
            return "已装 v\(installed)，需重载 coreaudiod 激活 \(CoreAudioDevices.blackHole2chUID)"
        case .notInstalled:
            return "单次管理员授权完成官方原签安装与 \(CoreAudioDevices.blackHole2chUID) 校验"
        }
    }

    // 第 3 步 · 配对
    private var pairingStep: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("第 3 步 · 配对遥控器").font(.title3.bold())
            if remote == .granted {
                Label("遥控器已连接", systemImage: "checkmark.circle.fill")
                    .font(.callout).foregroundStyle(.green)
                Text("完成后试试按遥控器上任意一个键——映射页的示意图会实时亮起。")
                    .font(.caption).foregroundStyle(.secondary)
                if model.voiceMode == .remoteMic {
                    Text(Self.pairingVoiceTip(for: model.activeVoiceToolDescriptor))
                        .font(.caption).foregroundStyle(.orange)
                }
            } else {
                HStack(alignment: .top, spacing: 16) {
                    // 可视化：真实 2D 立绘（未知设备回退矢量）只读呼吸高亮 主页+返回 两键
                    let cfg = Self.pairingIllustrationConfig(for: model.displayRemoteModel)
                    RemoteArtwork2DView(model: model.displayRemoteModel,
                                        selected: .constant(.ok),
                                        flashing: nil,
                                        emphasized: cfg.emphasized,
                                        interactive: cfg.interactive,
                                        connected: remote == .granted)
                        .frame(width: 88, height: 234)
                    VStack(alignment: .leading, spacing: 6) {
                        Text("同时长按左侧高亮的两个键——「主页 ⌂」和「返回 ←」——约 3 秒")
                            .font(.callout)
                        Text("遥控器指示灯快速闪烁即进入配对模式；若未闪烁请确认同时长按满 3 秒并检查遥控器电量。")
                            .font(.caption).foregroundStyle(.secondary)
                        Text("① 长按进入配对 → ② 点下方按钮到系统蓝牙里点「连接」→ ③ 回到这里，连上会自动打勾。")
                            .font(.caption).foregroundStyle(.secondary)
                        Button("打开蓝牙设置") {
                            if let url = EnvironmentCheck.remoteConnected().guideURL { NSWorkspace.shared.open(url) }
                        }
                        .controlSize(.small)
                        HStack(spacing: 6) {
                            ProgressView().controlSize(.small)
                            Text("正在等待遥控器出现…").font(.caption).foregroundStyle(.secondary)
                        }
                    }
                }
                if scanTooLong {
                    DisclosureGroup("没反应？") {
                        VStack(alignment: .leading, spacing: 4) {
                            Text("· 检查遥控器电量（充电或更换电池后重试）")
                            Text("· 靠近 Mac 半米内重试")
                            Text("· 遥控器可能已连着电视/盒子——先在那边断开")
                        }
                        .font(.caption).foregroundStyle(.secondary)
                    }
                    .font(.caption)
                }
            }
        }
    }

    private func startPolling() {
        if !PermissionStatus.snapshotMode {
            model.reprobeVoiceTools(applyAutoProbed: false)
        }
        refresh()
        pollTimer = Timer.scheduledTimer(withTimeInterval: 1.5, repeats: true) { _ in
            Task { @MainActor in refresh() }
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + 30) { scanTooLong = true }
    }

    private func refresh() {
        ax = EnvironmentCheck.accessibility().state
        im = EnvironmentCheck.inputMonitoring().state
        bt = CBCentralManager.authorization == .allowedAlways ? .granted
            : (CBCentralManager.authorization == .notDetermined ? .unknown : .denied)
        remote = EnvironmentCheck.remoteConnected().state
        // 快照模式保留 SnapshotRunner 注入的确定性 BlackHole 状态，且不自动跳步。
        if PermissionStatus.snapshotMode { return }
        if !model.blackHoleBusy {
            model.refreshBlackHoleStatus()
        }
        if step == 1 && !model.blackHoleStatus.isReady {
            sawBlackHoleNotReadyOnStep2 = true
        } else if step != 1 {
            sawBlackHoleNotReadyOnStep2 = false
        }
        // 自动推进：当前步就绪 → 0.6s 后进下一步（第 2 步仅在由未就绪跃迁至就绪时推进，避免打断工具选择）
        if step == 0, ax == .granted, im == .granted, bt == .granted {
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.6) {
                if step == 0 { step = 1 }
            }
        } else if Self.shouldAutoAdvanceBlackHoleStep(step: step,
                                                      sawNotReadyOnStep2: sawBlackHoleNotReadyOnStep2,
                                                      status: model.blackHoleStatus,
                                                      busy: model.blackHoleBusy) {
            sawBlackHoleNotReadyOnStep2 = false
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.6) {
                if step == 1 { step = 2 }
            }
        }
    }

    /// 首次请求由一个被 View 强持有的 central 触发；明确拒绝后 macOS 不会再次弹框，
    /// 此时直接带用户去「隐私与安全性 → 蓝牙」重新开启。
    private func requestBluetoothPermission() {
        switch CBCentralManager.authorization {
        case .notDetermined:
            if bluetoothPermissionManager == nil {
                bluetoothPermissionManager = CBCentralManager(delegate: nil, queue: .main)
            }
        case .denied, .restricted:
            if let url = URL(string:
                "x-apple.systempreferences:com.apple.preference.security?Privacy_Bluetooth") {
                NSWorkspace.shared.open(url)
            }
        case .allowedAlways:
            refresh()
        @unknown default:
            refresh()
        }
    }

    /// 首启 sheet 期间普通 terminate 会被退出确认/模态层拦住，因此这里先同步清理
    /// BLE、音频与 hidutil，再直接结束进程。重启用独立 helper 延迟拉起同一 app。
    private func terminateApp(relaunch: Bool) {
        relaunch ? AppLifecycle.quitAndRelaunch(model) : AppLifecycle.quit(model)
    }
}

// MARK: - 升级失权检测（ux-flows 旅程 7：无公证分发升级后 cdhash 变化 → TCC 失权）

/// 用 UserDefaults 记住上次运行时两项核心权限的授权状态；本次启动发现
/// 「上次有、这次没」即判定为升级失权，自动弹精简重授权 sheet。
enum PermissionMemory {
    /// 上次记录为已授权、但当前已失效的权限名列表（空 = 无失权）。
    static func lostPermissions() -> [String] {
        let d = UserDefaults.standard
        var lost: [String] = []
        if d.bool(forKey: Prefs.lastAxGranted),
           EnvironmentCheck.accessibility().state != .granted { lost.append("辅助功能") }
        if d.bool(forKey: Prefs.lastImGranted),
           EnvironmentCheck.inputMonitoring().state != .granted { lost.append("输入监控") }
        return lost
    }

    /// 把当前授权状态写入快照（授权只增不减地记录：拿到过就记 true，
    /// 直到重授 sheet 完成才刷新，避免失权后快照被覆盖导致下次不再提醒）。
    static func snapshot() {
        let d = UserDefaults.standard
        if EnvironmentCheck.accessibility().state == .granted { d.set(true, forKey: Prefs.lastAxGranted) }
        if EnvironmentCheck.inputMonitoring().state == .granted { d.set(true, forKey: Prefs.lastImGranted) }
    }
}

/// 精简重授权 sheet（复用向导第 1 步的 PermissionCheckRow）。
@MainActor
struct ReauthSheet: View {
    @EnvironmentObject var model: AppModel
    @Environment(\.dismiss) private var dismiss

    @State private var ax: EnvCheckState = .unknown
    @State private var im: EnvCheckState = .unknown
    @State private var pollTimer: Timer?

    private var allGranted: Bool { ax == .granted && im == .granted }

    var body: some View {
        SheetScaffold(title: "检测到应用签名或权限状态变化，需要重新授权一次",
                      subtitle: "请在下方重新勾选授权，30 秒内即可恢复。你的所有场景与按键映射配置不受任何影响。",
                      onClose: nil) {

            PermissionGroup {
            PermissionCheckRow(icon: "keyboard", title: "输入监控",
                               explain: "读取遥控器按键事件",
                               state: im) {
                _ = EnvironmentCheck.requestInputMonitoring()
                if let url = EnvironmentCheck.inputMonitoring().guideURL { NSWorkspace.shared.open(url) }
            }
            PermissionDivider()
            PermissionCheckRow(icon: "accessibility", title: "辅助功能",
                               explain: "把按键翻译成快捷键/系统动作",
                               state: ax) {
                _ = EnvironmentCheck.requestAccessibility()
                if let url = EnvironmentCheck.accessibility().guideURL { NSWorkspace.shared.open(url) }
            }
            }

            Spacer(minLength: 0)
        } footer: {
                Button("稍后再说") { dismiss() }
                Spacer()
                if allGranted {
                    Button("重启 App 生效") {
                        PermissionMemory.snapshot()
                        AppLifecycle.quitAndRelaunch(model)
                    }
                    .buttonStyle(.borderedProminent)
                } else {
                    Text("授权后此处自动亮绿灯").font(.caption).foregroundStyle(.secondary)
                }
        }
        .frame(width: 430, height: 260)
        .onAppear {
            refresh()
            pollTimer = Timer.scheduledTimer(withTimeInterval: 1.5, repeats: true) { _ in
                Task { @MainActor in refresh() }
            }
        }
        .onDisappear { pollTimer?.invalidate(); pollTimer = nil }
    }

    private func refresh() {
        ax = EnvironmentCheck.accessibility().state
        im = EnvironmentCheck.inputMonitoring().state
    }
}
