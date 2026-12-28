import SwiftUI

// MARK: - 通用卡片组件（复刻 macOS 系统设置分组外观）

struct SettingsGroup<Content: View>: View {
    let title: String
    @ViewBuilder var content: Content

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(title)
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(.secondary)
                .padding(.leading, 4)
            VStack(spacing: 0) { content }
                .cardBackground(in: RoundedRectangle(cornerRadius: Radius.card))
                .clipShape(RoundedRectangle(cornerRadius: Radius.card))
                .overlay(RoundedRectangle(cornerRadius: Radius.card)
                    .stroke(Color(nsColor: .separatorColor).opacity(0.6), lineWidth: 1))
        }
    }
}

struct SettingsRow<Trailing: View>: View {
    var icon: String
    var iconColor: Color = .accentColor
    var title: String
    var subtitle: String?
    @ViewBuilder var trailing: Trailing

    var body: some View {
        // 原型行无前置图标（icon 参数保留给调用方，不再绘制）
        HStack(spacing: Spacing.intra) {
            VStack(alignment: .leading, spacing: 1) {
                Text(title).font(.body)
                if let subtitle {
                    Text(subtitle).font(.caption).foregroundStyle(.secondary)
                }
            }
            Spacer()
            trailing
        }
        .padding(.horizontal, Spacing.rowH)
        .padding(.vertical, Spacing.rowV)
        .frame(minHeight: Spacing.rowMinHeight)
    }
}

struct RowDivider: View {
    var body: some View {
        Divider().padding(.leading, Spacing.rowH)
    }
}

// MARK: - 映射页（宽窗两栏 + 窄窗 < 960px 独立垂直堆叠 + 两行场景模式横幅）

@MainActor
struct MappingPage: View {
    nonisolated static let hasManualModelSwitcher = false
    @EnvironmentObject var model: AppModel
    @EnvironmentObject var nav: SettingsNav
    @State private var showKeyLearn = false
    @State private var showSaved = false
    let onOpenProfiles: () -> Void
    let onOpenVoice: () -> Void

    init(onOpenProfiles: @escaping () -> Void, onOpenVoice: @escaping () -> Void = {}) {
        self.onOpenProfiles = onOpenProfiles
        self.onOpenVoice = onOpenVoice
    }

    var body: some View {
        GeometryReader { geo in
            content(viewportWidth: geo.size.width)
        }
    }

    private func content(viewportWidth: CGFloat) -> some View {
        let isNarrow = nav.narrowWindow || viewportWidth < 740
        let hPad: CGFloat = isNarrow ? 16 : Spacing.page
        let contentWidth = max(320, viewportWidth - hPad * 2 - 12)
        return ScrollView {
            VStack(alignment: .leading, spacing: Spacing.section) {
                header
                PageStatusBanner(page: .mapping)
                SceneModeBanner(onOpenProfiles: onOpenProfiles)

                if model.activeLayer != 0 {
                    Label("已开启：\(modeDisplayName(model.activeLayer))（同一按键当前执行第二功能）", systemImage: "switch.2")
                        .font(.caption)
                        .foregroundStyle(Color.accentColor)
                }

                if isNarrow {
                    VStack(alignment: .leading, spacing: Spacing.section) {
                        narrowShowcaseCard
                        KeyInspectorView(
                            profile: model.displayedProfileID,
                            selectedKey: $model.selectedKey,
                            showsAdvanced: $nav.mappingLayerExpanded,
                            onOpenVoicePage: onOpenVoice,
                            onEditGlobal: model.displayedProfileID == "global" ? nil : {
                                model.mappingViewScope = .global
                            }
                        )
                    }
                } else {
                    let stageCardWidth = wideStageCardWidth(for: contentWidth)
                    let stageScale = max(0.74, min(1.0, (stageCardWidth - 20) / RemoteStageView.wideStageWidth))
                    HStack(alignment: .top, spacing: RemoteAnnotationLayout.columnGap) {
                        wideRemotePanel(cardWidth: stageCardWidth, scale: stageScale)
                        KeyInspectorView(
                            profile: model.displayedProfileID,
                            selectedKey: $model.selectedKey,
                            showsAdvanced: $nav.mappingLayerExpanded,
                            onOpenVoicePage: onOpenVoice,
                            onEditGlobal: model.displayedProfileID == "global" ? nil : {
                                model.mappingViewScope = .global
                            }
                        )
                        .frame(minWidth: 0, maxWidth: .infinity, alignment: .topLeading)
                    }
                }
            }
            .padding(.horizontal, hPad)
            .padding(.vertical, 20)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .sheet(isPresented: $showKeyLearn) { KeyLearnSheet() }
        .onChange(of: model.savedTick) {
            withAnimation(Motion.quickFade) { showSaved = true }
            DispatchQueue.main.asyncAfter(deadline: .now() + 1) {
                withAnimation(Motion.toastFade) { showSaved = false }
            }
        }
    }

    private func wideStageCardWidth(for contentWidth: CGFloat) -> CGFloat {
        let minInspectorWidth: CGFloat = 330
        let avail = contentWidth - RemoteAnnotationLayout.columnGap - minInspectorWidth
        return max(380, min(500, avail))
    }

    private var header: some View {
        PageHeader(
            title: "按键映射",
            subtitle: "前台切换 App 时自动套用适配场景并在切离后自动切回；非当前生效场景在「场景配置」中以独立弹窗编辑。"
        ) {
            if showSaved {
                Label("已保存", systemImage: "checkmark.circle.fill")
                    .font(.caption)
                    .foregroundStyle(.green)
                    .noWrap()
                    .transition(.opacity)
            }
            Spacer(minLength: 12)
            Button {
                showKeyLearn = true
            } label: {
                Label("识别按键", systemImage: "dot.radiowaves.left.and.right").noWrap()
            }
            .help("按一下遥控器上的键，舞台将高亮定位到对应检查器")
            .glassButton()
        }
    }

    /// 宽窗左侧遥控器舞台卡（标准 500px 宽，内舞台 480×448 等高无跳动）。
    private func wideRemotePanel(cardWidth: CGFloat, scale: CGFloat) -> some View {
        RemoteStageView(
            layer: $nav.remoteAnnotationLayer,
            viewMode: $nav.remoteViewMode,
            showsAnnotations: true,
            scale: scale,
            profile: model.displayedProfileID,
            selectedKeyBinding: $model.selectedKey,
            onOpenFullscreen3D: { nav.showFullscreen3D = true }
        )
        .padding(.horizontal, 10)
        .padding(.top, 10)
        .padding(.bottom, 8)
        .frame(width: cardWidth)
        .cardBackground(in: RoundedRectangle(cornerRadius: Radius.card, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: Radius.card, style: .continuous)
                .stroke(Color(nsColor: .separatorColor).opacity(0.6), lineWidth: 1)
        )
    }

    /// 窄窗（< 960px）上方全键展示卡：共享顶栏 + 左 172px 底座 + 右 2 列全 13–15 键零滚动矩阵。
    private var narrowShowcaseCard: some View {
        let shape = RoundedRectangle(cornerRadius: Radius.card, style: .continuous)
        return VStack(alignment: .leading, spacing: 10) {
            RemoteStageToolbar(
                remoteModel: model.displayRemoteModel,
                layer: $nav.remoteAnnotationLayer,
                viewMode: $nav.remoteViewMode,
                compactFullscreenLabel: true,
                onOpenFullscreen3D: { nav.showFullscreen3D = true }
            )
            HStack(alignment: .top, spacing: 12) {
                RemoteStageView(
                    layer: $nav.remoteAnnotationLayer,
                    viewMode: $nav.remoteViewMode,
                    showsAnnotations: false,
                    scale: 1.0,
                    profile: model.displayedProfileID,
                    selectedKeyBinding: $model.selectedKey,
                    compactPedestal: true,
                    onOpenFullscreen3D: nil
                )
                NarrowRemoteKeyMatrix(
                    remoteModel: model.displayRemoteModel,
                    config: model.config,
                    profile: model.displayedProfileID,
                    layer: nav.remoteAnnotationLayer,
                    selectedKey: $model.selectedKey
                )
                .frame(maxWidth: .infinity, alignment: .topLeading)
            }
        }
        .padding(12)
        .cardBackground(in: shape)
        .overlay(shape.stroke(Color(nsColor: .separatorColor).opacity(0.6), lineWidth: 1))
    }
}

// MARK: - 两行场景模式横幅（自动跟随当前生效场景 + 当前生效 | 全局默认去重切换）

@MainActor
struct SceneModeBanner: View {
    @EnvironmentObject var model: AppModel
    @Environment(\.colorScheme) private var colorScheme
    let onOpenProfiles: () -> Void

    private var displayedID: String { model.displayedProfileID }
    private var activeID: String { model.activeSceneID }
    private var displayedDescriptor: SceneDescriptor? { SceneCatalog.descriptor(for: displayedID) }

    private var matchDescription: String {
        if displayedID == "global" {
            return "全局默认基线 · 适用于所有未单独配置专属映射的应用"
        }
        if let desc = displayedDescriptor {
            return desc.matchSummary
        }
        return "Bundle ID: \(displayedID)"
    }

    private var overrideKeyCount: Int {
        SlotResolver.overrideKeyCount(config: model.config, profile: displayedID)
    }

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: Radius.card, style: .continuous)
        let isFollowingActive = model.mappingViewScope == .activeScene
        return VStack(spacing: 0) {
            // Row 1：当前检视场景身份 + 跟随状态胶囊 + 管理全部场景入口
            HStack(spacing: 10) {
                SceneBrandLogoView(profileID: displayedID, size: 30)
                VStack(alignment: .leading, spacing: 2) {
                    HStack(spacing: 6) {
                        Text(profileDisplayName(displayedID))
                            .font(.system(size: 13.5, weight: .semibold))
                            .foregroundStyle(Palette.onSurface(colorScheme))
                            .lineLimit(1)
                        Text(isFollowingActive ? "自动跟随生效" : "基线检视")
                            .font(.system(size: 10, weight: .semibold))
                            .foregroundStyle(isFollowingActive ? Palette.success(colorScheme) : Palette.onSurfaceMuted(colorScheme))
                            .padding(.horizontal, 6)
                            .padding(.vertical, 2)
                            .background(
                                (isFollowingActive ? Palette.success(colorScheme) : Color.secondary).opacity(0.14),
                                in: Capsule()
                            )
                            .noWrap()
                        if let badge = displayedDescriptor?.badge {
                            Text(badge)
                                .font(.system(size: 10, weight: .medium))
                                .foregroundStyle(.secondary)
                                .padding(.horizontal, 6)
                                .padding(.vertical, 2)
                                .background(Color.secondary.opacity(0.10), in: Capsule())
                                .noWrap()
                        }
                    }
                    Text(matchDescription)
                        .font(.system(size: 11))
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                        .truncationMode(.tail)
                }
                .frame(maxWidth: .infinity, alignment: .leading)

                Button(action: onOpenProfiles) {
                    HStack(spacing: 3) {
                        Text("管理全部场景")
                            .font(.system(size: 11.5, weight: .medium))
                            .noWrap()
                        Image(systemName: "chevron.right")
                            .font(.system(size: 10, weight: .semibold))
                    }
                    .foregroundStyle(.secondary)
                    .padding(.horizontal, 8)
                    .padding(.vertical, 5)
                    .background(Color.primary.opacity(colorScheme == .dark ? 0.07 : 0.045),
                                in: RoundedRectangle(cornerRadius: 7, style: .continuous))
                }
                .buttonStyle(.plain)
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 10)

            Divider()

            // Row 2：检视范围切换（activeSceneID == global 时合并去重）+ 暖琥珀覆盖统计
            ViewThatFits(in: .horizontal) {
                HStack(spacing: 10) {
                    scopeControl
                    Spacer(minLength: 8)
                    overrideSummary
                }
                VStack(alignment: .leading, spacing: 6) {
                    scopeControl
                    overrideSummary
                }
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 7)
            .background(Color.primary.opacity(colorScheme == .dark ? 0.03 : 0.02))
        }
        .cardBackground(in: shape)
        .clipShape(shape)
        .overlay(shape.stroke(Color(nsColor: .separatorColor).opacity(0.6), lineWidth: 1))
    }

    private var scopeControl: some View {
        HStack(spacing: 8) {
            Text("检视范围")
                .font(.system(size: 11, weight: .medium))
                .foregroundStyle(.secondary)
                .noWrap()

            if activeID == "global" {
                Text("当前生效 · 全局默认")
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(Palette.onSurface(colorScheme))
                    .padding(.horizontal, 9)
                    .padding(.vertical, 3.5)
                    .background(Color(nsColor: .controlBackgroundColor),
                                in: RoundedRectangle(cornerRadius: 6, style: .continuous))
                    .overlay(
                        RoundedRectangle(cornerRadius: 6, style: .continuous)
                            .stroke(Color(nsColor: .separatorColor).opacity(0.6), lineWidth: 0.75)
                    )
                    .noWrap()
            } else {
                HStack(spacing: 2) {
                    scopeButton(title: "当前生效 · \(profileDisplayName(activeID))",
                                active: model.mappingViewScope == .activeScene) {
                        model.mappingViewScope = .activeScene
                    }
                    scopeButton(title: "全局默认",
                                active: model.mappingViewScope == .global) {
                        model.mappingViewScope = .global
                    }
                }
                .padding(2)
                .background(
                    RoundedRectangle(cornerRadius: 8, style: .continuous)
                        .fill(Color.primary.opacity(colorScheme == .dark ? 0.09 : 0.055))
                )
            }
        }
    }

    private func scopeButton(title: String, active: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(title)
                .font(.system(size: 11, weight: active ? .semibold : .regular))
                .foregroundStyle(active ? Palette.onSurface(colorScheme) : .secondary)
                .lineLimit(1)
                .padding(.horizontal, 8)
                .padding(.vertical, 3.5)
                .background(
                    RoundedRectangle(cornerRadius: 6, style: .continuous)
                        .fill(active ? Color(nsColor: .controlBackgroundColor) : Color.clear)
                )
        }
        .buttonStyle(.plain)
    }

    private var overrideSummary: some View {
        HStack(spacing: 5) {
            if displayedID != "global" {
                Circle()
                    .fill(Palette.overrideAmber(colorScheme))
                    .frame(width: 6, height: 6)
                Text("已专属定制 \(overrideKeyCount) 键 · 切 App 自动跟随")
                    .font(.system(size: 11))
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            } else {
                Text("基线全键位 · 切 App 自动切回对应生效场景")
                    .font(.system(size: 11))
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }
        }
    }
}

// MARK: - 窄窗 2 列全键矩阵（同时展示全部 13–15 键，零内部滚动）

@MainActor
struct NarrowRemoteKeyMatrix: View {
    let remoteModel: RemoteModel
    let config: MappingConfig
    let profile: String
    let layer: AnnotationLayer
    @Binding var selectedKey: RemoteKey

    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    /// 将遥控器全部支持键排布为 2 列行组，确保 13–15 键无遗漏、零内部滚动一次呈现。
    nonisolated static func rows(for model: RemoteModel) -> [[RemoteKey]] {
        let keys = model.supportedKeys
        var result: [[RemoteKey]] = []
        var idx = 0
        while idx < keys.count {
            let end = min(idx + 2, keys.count)
            result.append(Array(keys[idx..<end]))
            idx = end
        }
        return result
    }

    var body: some View {
        let keyRows = Self.rows(for: remoteModel)
        VStack(alignment: .leading, spacing: 5) {
            ForEach(Array(keyRows.enumerated()), id: \.offset) { _, row in
                HStack(spacing: 5) {
                    ForEach(row, id: \.self) { key in
                        keyTile(key)
                    }
                    if row.count == 1 {
                        Color.clear.frame(maxWidth: .infinity, maxHeight: 1)
                    }
                }
            }
        }
    }

    private func keyTile(_ key: RemoteKey) -> some View {
        let res = SlotResolver.resolve(config: config, profile: profile, key: key, slot: layer.slot)
        let isSel = key == selectedKey
        let isUnset = res.source == .unset || res.action == nil || res.action == Action.none
        let isOverride = profile != "global" && res.source == .appOverride
        let accent = Palette.primary(colorScheme)
        let shape = RoundedRectangle(cornerRadius: 7, style: .continuous)

        return Button {
            if reduceMotion { selectedKey = key }
            else { withAnimation(Motion.select) { selectedKey = key } }
        } label: {
            VStack(alignment: .leading, spacing: 1.5) {
                HStack(spacing: 4) {
                    Text(KeyDisplay.name(key))
                        .font(.system(size: 10, weight: isSel ? .semibold : .medium))
                        .foregroundStyle(isSel ? accent : Palette.onSurfaceMuted(colorScheme))
                        .lineLimit(1)
                    Spacer(minLength: 2)
                    if isOverride {
                        Circle()
                            .fill(Palette.overrideAmber(colorScheme))
                            .frame(width: 6, height: 6)
                    }
                }
                Text(isUnset ? "未设置" : ActionSummary.describe(res.action))
                    .font(.system(size: 11.2, weight: isSel ? .semibold : .medium))
                    .foregroundStyle(isUnset ? Palette.unsetInk(colorScheme) : Palette.onSurface(colorScheme))
                    .lineLimit(1)
                    .truncationMode(.tail)
            }
            .padding(.horizontal, 8)
            .padding(.vertical, 5)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(
                shape.fill(isSel
                           ? accent.opacity(colorScheme == .dark ? 0.20 : 0.10)
                           : Color.primary.opacity(colorScheme == .dark ? 0.04 : 0.025))
            )
            .overlay(
                shape.stroke(isSel ? accent : Color(nsColor: .separatorColor).opacity(0.65),
                             lineWidth: isSel ? 1.4 : 0.75)
            )
            .contentShape(shape)
        }
        .buttonStyle(.plain)
    }
}

func profileDisplayName(_ bundleID: String) -> String {
    if bundleID == "global" { return "全局默认（Global）" }
    if let known = SceneCatalog.displayName(for: bundleID) {
        return known
    }
    if let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: bundleID) {
        return FileManager.default.displayName(atPath: url.path)
    }
    return bundleID
}

// MARK: - 识别按键 sheet（连续学习模式：无需手动重置，连续按任意遥控键即时切换识别结果）

/// 连续识别按键纯状态机（便于自测验证连续覆写语义）。
struct KeyLearnState: Equatable, Sendable {
    var recognizedKey: RemoteKey?
    var recognitionCount: Int = 0

    mutating func receive(_ key: RemoteKey) {
        recognizedKey = key
        recognitionCount += 1
    }
}

@MainActor
struct KeyLearnSheet: View {
    @EnvironmentObject var model: AppModel
    @Environment(\.dismiss) private var dismiss
    @Environment(\.colorScheme) private var colorScheme
    @State private var state = KeyLearnState()

    var body: some View {
        SheetScaffold(title: "识别按键", subtitle: nil, onClose: { dismiss() }) {
          VStack(spacing: 14) {
            if let key = state.recognizedKey {
                RemoteArtwork2DView(model: model.displayRemoteModel,
                                    selected: .constant(key),
                                    flashing: key,
                                    interactive: false)
                    .frame(width: 82, height: 218)
                VStack(spacing: 6) {
                    Text(KeyDisplay.badge(key))
                        .font(.title.bold())
                        .foregroundStyle(.white)
                        .frame(minWidth: 44, minHeight: 44)
                        .padding(.horizontal, 8)
                        .background(Color.accentColor)
                        .clipShape(RoundedRectangle(cornerRadius: Radius.card))
                        .id(key)
                    Text(KeyDisplay.name(key)).font(.title3.weight(.semibold))
                    Text(KeyDisplay.usage(key)).font(.caption).foregroundStyle(.secondary)
                    HStack(spacing: 5) {
                        Circle()
                            .fill(Palette.success(colorScheme))
                            .frame(width: 6, height: 6)
                        Text("继续按其他遥控键可连续识别")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                    .padding(.top, 2)
                }
            } else if model.connected || model.services?.started == true {
                ProgressView().controlSize(.small)
                Text("请按遥控器上的任意键…")
                    .font(.callout)
                Text("识别期间已屏蔽真实按键动作，可连续按多个键查看键位")
                    .font(.caption).foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)
            } else {
                Image(systemName: "antenna.radiowaves.left.and.right.slash")
                    .font(.title)
                    .foregroundStyle(.secondary)
                Text("引擎未运行（预览模式或遥控器未连接），无法识别").font(.callout)
            }
          }
          .frame(maxWidth: .infinity)
        } footer: {
            if let key = state.recognizedKey {
                Spacer()
                Button("编辑此键") {
                    model.selectedKey = key
                    dismiss()
                }
                .buttonStyle(.borderedProminent)
                .keyboardShortcut(.defaultAction)
            }
        }
        .frame(width: 320)
        .onAppear {
            model.setKeyLearnMode(true) { key in
                state.receive(key)
            }
        }
        .onDisappear {
            model.setKeyLearnMode(false)
        }
        .onChange(of: model.lastPressedKey) { _, new in
            if let new { state.receive(new) }
        }
    }
}

/// 单个子视图：取理想宽，提议更窄时按提议宽排（配合 lineLimit(1) 截断），对应 CSS flex: 0 1 auto。
struct ShrinkToFitLayout: Layout {
    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        guard let v = subviews.first else { return .zero }
        let ideal = v.sizeThatFits(.unspecified)
        let w = min(ideal.width, proposal.width ?? ideal.width)
        let h = v.sizeThatFits(ProposedViewSize(width: w, height: proposal.height)).height
        return CGSize(width: w, height: h)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        subviews.first?.place(at: bounds.origin, proposal: ProposedViewSize(width: bounds.width, height: bounds.height))
    }
}
