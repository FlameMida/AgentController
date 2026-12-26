import AppKit
import SwiftUI

/// Profile 详情页与遥控器速查浮层共用的映射解析，复用 SlotResolver 单一事实源。
enum MappingDetailResolver {
    static func binding(in config: MappingConfig, profile: String, key: RemoteKey) -> KeyBinding? {
        SlotResolver.binding(in: config, profile: profile, key: key)
    }

    static func ownsOverride(in config: MappingConfig, profile: String, key: RemoteKey) -> Bool {
        profile == "global" || config.profiles[profile]?[key.rawValue] != nil
    }
}

/// 速查浮层持久视图状态（支持遥控器方向键上下滚动高亮与左右切换范围/翻页）。
@MainActor
final class QuickLookUIState: ObservableObject {
    @Published var config: MappingConfig = MappingConfig()
    @Published var sceneProfile: String = "global"
    @Published var sceneAppName: String? = nil
    @Published var showGlobal: Bool = false
    @Published var remoteModel: RemoteModel = .rc003
    @Published var selectedIndex: Int = 0

    var canToggleScope: Bool { sceneProfile != "global" }
    var effectiveProfile: String { showGlobal ? "global" : sceneProfile }
    var effectiveAppName: String? { showGlobal ? "全局默认" : sceneAppName }
    var keys: [RemoteKey] { MappingDetailView.displayKeys(for: remoteModel) }

    func stepSelection(_ delta: Int) {
        let count = keys.count
        guard count > 0 else { return }
        selectedIndex = (selectedIndex + delta + count) % count
    }

    func handleHorizontal(_ delta: Int) {
        let count = keys.count
        guard count > 0 else { return }
        if canToggleScope {
            showGlobal.toggle()
            selectedIndex = min(selectedIndex, count - 1)
        } else {
            selectedIndex = min(max(0, selectedIndex + delta * 4), count - 1)
        }
    }
}

/// 一张能完整看到短按、长按、双击、功能模式和 OK 组合的映射表。
struct MappingDetailView: View {
    let config: MappingConfig
    let profile: String
    var appName: String? = nil
    var isQuickLook = false
    var model: RemoteModel = .rc003
    var selectedIndex: Int? = nil
    var canToggleScope: Bool = false
    var showingGlobalScope: Bool = false
    var onEdit: (() -> Void)? = nil
    var onClose: (() -> Void)? = nil

    struct MoreColumnInfo: Equatable, Sendable {
        let summary: String
        let source: SlotSource?
    }

    /// 计算「更多」列展示文案与来源标签：过滤 Action.none，来源严格依据实际展示的非 Action.none 层槽位计算。
    nonisolated static func moreColumnInfo(config: MappingConfig, profile: String, key: RemoteKey) -> MoreColumnInfo {
        let binding = MappingDetailResolver.binding(in: config, profile: profile, key: key)
        let overlayLayers = profile == "global" ? nil : config.profiles[profile]?[key.rawValue]?.layers
        var parts: [String] = []
        var displayedLayerKeys: [String] = []
        if let layers = binding?.layers {
            for (number, action) in layers.sorted(by: { $0.key < $1.key }) {
                guard let effective = effectiveAction(action) else { continue }
                let name = Int(number).map(modeDisplayName) ?? "模式 \(number)"
                parts.append("\(name)：\(ActionSummary.describe(effective))")
                displayedLayerKeys.append(number)
            }
        }
        guard !parts.isEmpty else { return MoreColumnInfo(summary: "—", source: nil) }
        let source: SlotSource
        if profile == "global" {
            source = .appOverride
        } else {
            let hasDisplayedOverride = displayedLayerKeys.contains { effectiveAction(overlayLayers?[$0]) != nil }
            source = hasDisplayedOverride ? .appOverride : .inherited
        }
        return MoreColumnInfo(summary: parts.joined(separator: "\n"), source: source)
    }

    static func displayKeys(for model: RemoteModel) -> [RemoteKey] {
        model.supportedKeys
    }

    private var keys: [RemoteKey] { Self.displayKeys(for: model) }

    @Environment(\.dismiss) private var dismiss
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private static let footnote = "长按主页键可随时打开这张表；使用方向键浏览按键映射，浮层打开期间遥控键不会触发原动作。"

    private var titleText: String {
        appName ?? (profile == "global" ? "全局默认" : profileDisplayName(profile))
    }

    private var subtitleText: String {
        profile == "global" ? "所有 App 的基础映射" : "当前实际生效映射 · 未覆盖项继承全局"
    }

    var body: some View {
        if isQuickLook {
            quickLookBody
        } else {
            SheetScaffold(title: titleText,
                          subtitle: subtitleText,
                          onClose: { dismiss() },
                          headerLeading: { appIcon }) {
                table
            } footer: {
                Text(Self.footnote)
                    .font(.caption2).foregroundStyle(.secondary)
                Spacer()
                if let onEdit {
                    Button("编辑映射", action: onEdit)
                        .buttonStyle(.borderedProminent)
                        .keyboardShortcut(.defaultAction)
                        .noWrap()
                }
            }
        }
    }

    /// 映射速查浮层：统一恒暗液态玻璃外观，支持方向键上下滚动与左右切范围/翻页。
    private var quickLookBody: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(spacing: 12) {
                appIcon
                VStack(alignment: .leading, spacing: 2) {
                    HStack(spacing: 8) {
                        Text(titleText)
                            .font(.title.bold())
                        if canToggleScope {
                            Text(showingGlobalScope ? "全局视图" : "当前场景")
                                .font(.caption2.weight(.semibold))
                                .foregroundStyle(Palette.primary(.dark))
                                .padding(.horizontal, 7)
                                .padding(.vertical, 2)
                                .background(Palette.primary(.dark).opacity(0.18), in: Capsule())
                                .noWrap()
                        }
                    }
                    Text(subtitleText)
                        .font(.caption).foregroundStyle(.secondary)
                }
                Spacer()
                Text(canToggleScope
                     ? "↑↓ 浏览 · ←→ 切场景/全局 · 主页/返回/OK 关闭"
                     : "↑↓ 浏览 · ←→ 翻页 · 主页/返回/OK 关闭")
                    .font(.caption).foregroundStyle(.secondary)
                if let onEdit {
                    Button("编辑映射", action: onEdit).buttonStyle(.borderedProminent)
                }
                if let onClose {
                    Button(action: onClose) { Image(systemName: "xmark") }
                        .buttonStyle(.borderless).help("关闭")
                }
            }

            table

            Text(Self.footnote)
                .font(.caption2).foregroundStyle(.secondary)
        }
        .padding(Spacing.sheetPadding)
        .frame(minWidth: 760, minHeight: 500)
        .glassSurface(.darkOverlay, in: RoundedRectangle(cornerRadius: Radius.overlay, style: .continuous))
        .preferredColorScheme(.dark)
    }

    /// 表头说明 + 表头行 + 13/15 行映射表（sheet 与速查共用，支持选中行高亮与自动滚动）。
    private var table: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(BaseTapNote.detailHeader)
                .font(.caption)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)

            HStack(spacing: 0) {
                tableHeader("遥控键", width: 116)
                tableHeader("短按", width: 170)
                tableHeader("长按", width: 170)
                tableHeader("双击", width: 150)
                tableHeader("更多", width: nil)
            }
            .padding(.horizontal, 10)

            ScrollViewReader { proxy in
                ScrollView {
                    LazyVStack(spacing: 0) {
                        ForEach(Array(keys.enumerated()), id: \.element) { index, key in
                            if index > 0 { Divider() }
                            mappingRow(key, isSelected: selectedIndex == index)
                                .id(index)
                        }
                    }
                }
                .onAppear {
                    if let idx = selectedIndex {
                        proxy.scrollTo(idx, anchor: .center)
                    }
                }
                .onChange(of: selectedIndex) { _, idx in
                    guard let idx else { return }
                    if reduceMotion {
                        proxy.scrollTo(idx, anchor: .center)
                    } else {
                        withAnimation(.snappy(duration: 0.20)) {
                            proxy.scrollTo(idx, anchor: .center)
                        }
                    }
                }
            }
            .cardBackground(in: RoundedRectangle(cornerRadius: Radius.card, style: .continuous))
            .clipShape(RoundedRectangle(cornerRadius: Radius.card, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: Radius.card, style: .continuous)
                .stroke(Color(nsColor: .separatorColor), lineWidth: 1))
        }
    }

    private func tableHeader(_ title: String, width: CGFloat?) -> some View {
        Text(title).font(.caption.weight(.semibold)).foregroundStyle(.secondary)
            .noWrap()
            .frame(width: width, alignment: .leading)
    }

    private func mappingRow(_ key: RemoteKey, isSelected: Bool) -> some View {
        let binding = MappingDetailResolver.binding(in: config, profile: profile, key: key)
        let overlay = profile == "global" ? nil : config.profiles[profile]?[key.rawValue]
        return HStack(alignment: .top, spacing: 0) {
            HStack(spacing: 7) {
                Text(KeyDisplay.badge(key)).font(.caption2.weight(.bold))
                    .frame(width: 27, height: 24)
                    .background(isSelected ? Palette.primary(colorScheme) : Color.primary.opacity(0.08))
                    .foregroundStyle(isSelected ? .white : .primary)
                    .clipShape(RoundedRectangle(cornerRadius: Radius.small))
                VStack(alignment: .leading, spacing: 1) {
                    Text(KeyDisplay.name(key)).font(.caption.weight(isSelected ? .semibold : .regular))
                    if profile != "global" {
                        HStack(spacing: 4) {
                            if overlay != nil {
                                Circle().fill(Palette.overrideAmber(colorScheme)).frame(width: 5, height: 5)
                            }
                            Text(overlay == nil ? "全部继承" : "场景专属")
                                .font(.caption2)
                                .foregroundStyle(overlay == nil ? .secondary : Palette.overrideAmber(colorScheme))
                        }
                    }
                }
            }
            .frame(width: 116, alignment: .leading)
            actionText(binding?.tap, width: 170,
                       source: SlotResolver.resolve(config: config, profile: profile, key: key, slot: .tap).source)
            actionText(binding?.hold, width: 170,
                       source: SlotResolver.resolve(config: config, profile: profile, key: key, slot: .hold).source)
            actionText(binding?.double, width: 150,
                       source: SlotResolver.resolve(config: config, profile: profile, key: key, slot: .double).source)
            let more = Self.moreColumnInfo(config: config, profile: profile, key: key)
            VStack(alignment: .leading, spacing: 2) {
                Text(more.summary)
                    .font(.caption).foregroundStyle(more.source == nil ? .tertiary : .secondary)
                    .lineLimit(3)
                if let moreSource = more.source {
                    SourceTag(source: moreSource, profile: profile)
                }
            }
                .frame(maxWidth: .infinity, alignment: .leading)
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 8)
        .background(isSelected ? Palette.primary(colorScheme).opacity(0.16) : Color.clear)
        .overlay(alignment: .leading) {
            if isSelected {
                Rectangle()
                    .fill(Palette.primary(colorScheme))
                    .frame(width: 3)
            }
        }
    }

    private func actionText(_ action: Action?, width: CGFloat, source: SlotSource) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(ActionSummary.describe(action))
                .font(.caption)
                .foregroundStyle(effectiveAction(action) == nil ? .tertiary : .primary)
                .lineLimit(2)
            SourceTag(source: source, profile: profile)
        }
            .frame(width: width, alignment: .leading)
    }

    @ViewBuilder private var appIcon: some View {
        SceneBrandLogoView(profileID: profile, size: 38)
    }
}

private struct QuickLookHostView: View {
    @ObservedObject var state: QuickLookUIState

    var body: some View {
        MappingDetailView(
            config: state.config,
            profile: state.effectiveProfile,
            appName: state.effectiveAppName,
            isQuickLook: true,
            model: state.remoteModel,
            selectedIndex: state.selectedIndex,
            canToggleScope: state.canToggleScope,
            showingGlobalScope: state.showGlobal,
            onClose: nil
        )
        .glassOverlayShadow(color: .black.opacity(0.32), radius: 20, y: 8)
        // 四周预留足量透明缓冲（大于 2*radius + y），杜绝阴影被 NSPanel 边界裁出深色矩形杂边。
        .padding(.horizontal, 44)
        .padding(.top, 36)
        .padding(.bottom, 52)
        .preferredColorScheme(.dark)
    }
}

/// 不抢焦点、跨桌面显示的当前 App 映射速查窗（持久宿主，支持方向键滚动与范围切换）。
@MainActor
final class MappingQuickLookController {
    private weak var model: AppModel?
    private var panel: NSPanel?
    private var host: NSHostingView<QuickLookHostView>?
    let uiState = QuickLookUIState()
    private(set) var isVisible = false

    init(model: AppModel) { self.model = model }

    func setVisible(_ visible: Bool, bundleID: String?, appName: String?, frontAppPid: pid_t? = nil) {
        visible ? show(bundleID: bundleID, appName: appName, frontAppPid: frontAppPid) : hide()
    }

    func stepSelection(_ delta: Int) {
        uiState.stepSelection(delta)
    }

    func handleHorizontal(_ delta: Int) {
        uiState.handleHorizontal(delta)
    }

    private func ensurePanel() -> NSPanel {
        if let panel { return panel }
        let h = NSHostingView(rootView: QuickLookHostView(state: uiState))
        h.appearance = NSAppearance(named: .darkAqua)
        h.wantsLayer = true
        h.layer?.backgroundColor = NSColor.clear.cgColor
        let p = NSPanel(contentRect: NSRect(x: 0, y: 0, width: 1000, height: 640),
                        styleMask: [.borderless, .nonactivatingPanel],
                        backing: .buffered, defer: false)
        p.level = .floating
        p.isOpaque = false
        p.backgroundColor = .clear
        p.hasShadow = false
        p.isReleasedWhenClosed = false
        p.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
        p.contentView = h
        self.panel = p
        self.host = h
        return p
    }

    private func show(bundleID: String?, appName: String?, frontAppPid: pid_t?) {
        guard let model else { return }
        uiState.config = model.config
        uiState.sceneProfile = bundleID ?? "global"
        uiState.sceneAppName = appName
        uiState.showGlobal = false
        uiState.remoteModel = model.displayRemoteModel
        uiState.selectedIndex = 0

        let p = ensurePanel()
        // 高度尽量容纳全部按键行，超出活跃屏 90% 时回退为内部滚动
        let screen = ActiveScreen.current(frontAppPid: frontAppPid, mode: model.hudDisplayMode)
        let maxHeight = (screen?.visibleFrame.height ?? 900) * 0.9
        let size = NSSize(width: 1000, height: min(880, maxHeight))
        p.setContentSize(size)
        if let f = screen?.visibleFrame {
            p.setFrameOrigin(NSPoint(x: f.midX - size.width / 2, y: f.midY - size.height / 2))
        } else {
            p.center()
        }
        isVisible = true
        p.orderFrontRegardless()
    }

    private func hide() {
        isVisible = false
        panel?.orderOut(nil)
    }
}
