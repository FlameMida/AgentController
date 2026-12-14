import AppKit
import SwiftUI
import Combine

// MARK: - 设置窗（AppKit 外壳 + SwiftUI 内容）
//
// macOS 26 的浮动玻璃侧栏只由 NSSplitViewController 的 sidebar 分栏项绘制；
// 手工 NSWindow + NSHostingView(NavigationSplitView) 拿不到（v0.3.0 验收问题 1/2）。
// 这里用 NSSplitViewController：侧栏项与详情项各一个 NSHostingController，共享 SettingsNav。

/// 设置窗导航状态：侧栏与详情分属两个 hosting controller，选中页与页面级 sheet 放这里共享。
@MainActor
final class SettingsNav: ObservableObject {
    @Published var page: SidebarItem = .mapping
    @Published var showOnboarding = false
    @Published var showHealthCheck = false
    @Published var showReauth = false
    @Published var onboardingStep = 0
    /// 窗宽低于 960px 断点时为 true：侧栏收窄至 184、映射页切独立窄窗全键矩阵。
    @Published var narrowWindow = false
    /// 展开组状态放在导航层：切换按键 / 页面时保持，检查器高度不因重建而跳变
    @Published var mappingLayerExpanded = false
    @Published var generalAdvancedExpanded = false
    @Published var generalUninstallExpanded = false
    /// 3D / 静态平面 / 侧键舞台状态与全屏 3D 预览叠层状态
    @Published var remoteViewMode: RemoteViewMode = .threeD
    @Published var remoteAnnotationLayer: AnnotationLayer = .base
    @Published var showFullscreen3D = false
    /// 场景配置页分类筛选状态（跨视图切换保持，并支持 SnapshotRunner 确定性截屏）
    @Published var profileFilter: ProfileFilterTab = .all
    /// 场景配置页非生效场景独立编辑弹窗目标 profileID（nil=关闭，支持快照确定性打开）
    @Published var editingProfileModalID: String? = nil
}

/// 设置窗尺寸常量（DESIGN.md V1 + 定稿 v16：宽窗 1160×744 / 窄窗 800×816；侧栏宽 224 / 窄 184，玻璃态加左右各 8 边距）。
enum SettingsWindowLayout {
    static let defaultSize = CGSize(width: 1160, height: 744)
    static let narrowTargetSize = CGSize(width: 800, height: 816)
    static let minSize = CGSize(width: 780, height: 620)
    static let sidebarWidth: CGFloat = 224
    static let narrowSidebarWidth: CGFloat = 184
    /// 浮动玻璃卡片外边距（原型 glass-on .side margin 0 8px 8px）
    static let sidebarGlassMargin: CGFloat = 8
    /// 侧栏分栏厚度（含浮动玻璃外边距）：标准 240、窄窗 200
    static let sidebarThickness: CGFloat = sidebarWidth + sidebarGlassMargin * 2
    static let narrowSidebarThickness: CGFloat = narrowSidebarWidth + sidebarGlassMargin * 2
    static let sidebarMinThickness: CGFloat = narrowSidebarThickness

    /// 窄态断点：DESIGN.md narrow-breakpoint = 960；低于 960 切换独立窄窗布局。
    static let narrowBreakpoint: CGFloat = 960
    static func isNarrow(windowWidth: CGFloat) -> Bool { windowWidth < narrowBreakpoint }

    static func sidebarThicknessFor(windowWidth: CGFloat, glass: Bool) -> CGFloat {
        (isNarrow(windowWidth: windowWidth) ? narrowSidebarWidth : sidebarWidth)
            + (glass ? sidebarGlassMargin * 2 : 0)
    }
    static let sidebarMaxThickness: CGFloat = 300
    static let detailMinThickness: CGFloat = 540
    static let mainTitle = "AgentController 设置"

    /// 侧栏收起时标题改为当前页名（原型 winHtml）。
    static func title(sidebarHidden: Bool, page: SidebarItem) -> String {
        sidebarHidden ? page.title : mainTitle
    }

    static func selfCheck() -> Bool {
        let ctx = TestContext(suite: "ui")
        selfCheck(into: ctx)
        return ctx.failedCount == 0
    }

    static func selfCheck(into ctx: TestContext) {
        ctx.expect(title(sidebarHidden: false, page: .voice) == "AgentController 设置"
                   && title(sidebarHidden: true, page: .voice) == "语音"
                   && title(sidebarHidden: true, page: .mapping) == "按键映射",
                   "SettingsWindowLayout 标题随侧栏收起切换")
        ctx.expect(sidebarMinThickness <= sidebarThickness && sidebarThickness <= sidebarMaxThickness
                   && narrowSidebarThickness + detailMinThickness <= minSize.width,
                   "SettingsWindowLayout 分栏宽度约束")
        ctx.expect(sidebarThicknessFor(windowWidth: 1160, glass: true) == 240
                   && sidebarThicknessFor(windowWidth: 800, glass: true) == 200
                   && sidebarThicknessFor(windowWidth: 800, glass: false) == 184,
                   "SettingsWindowLayout 宽窄侧栏与玻璃边距")
        ctx.expect(!isNarrow(windowWidth: 1160) && !isNarrow(windowWidth: 1024)
                   && !isNarrow(windowWidth: 960) && isNarrow(windowWidth: 959) && isNarrow(windowWidth: 800)
                   && defaultSize == CGSize(width: 1160, height: 744)
                   && narrowTargetSize == CGSize(width: 800, height: 816),
                   "SettingsWindowLayout 窄窗断点与默认尺寸")
    }
}

/// 窗口底：macOS 26 液态玻璃开启时为半透明窗底（原型 glass-on .win：白 80% + 背景模糊），
/// 否则（旧系统 / 降低透明度）保持系统不透明窗底。
final class SettingsBackdropView: NSVisualEffectView {
    override init(frame: NSRect) {
        super.init(frame: frame)
        material = .underWindowBackground
        blendingMode = .behindWindow
        state = .followsWindowActiveState
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }
}

@MainActor
final class SettingsSplitViewController: NSSplitViewController {
    private let model: AppModel
    private let nav: SettingsNav
    private let permissions: PermissionStatus
    private(set) var sidebarItem: NSSplitViewItem?
    private var cancellables: Set<AnyCancellable> = []
    private var collapseObservation: NSKeyValueObservation?
    private var didApplyInitialWidth = false

    init(model: AppModel, nav: SettingsNav, permissions: PermissionStatus) {
        self.model = model
        self.nav = nav
        self.permissions = permissions
        super.init(nibName: nil, bundle: nil)
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    override func viewDidLoad() {
        super.viewDidLoad()
        splitView.dividerStyle = .thin
        splitView.autosaveName = "com.agentcontroller.settings.split"

        let sidebarHost = NSHostingController(rootView:
            SettingsSidebar()
                .environmentObject(model)
                .environmentObject(nav)
                .environmentObject(permissions))
        sidebarHost.sizingOptions = []
        let side = NSSplitViewItem(sidebarWithViewController: sidebarHost)
        side.minimumThickness = SettingsWindowLayout.sidebarMinThickness
        side.maximumThickness = SettingsWindowLayout.sidebarMaxThickness
        side.canCollapse = true
        side.allowsFullHeightLayout = true
        side.titlebarSeparatorStyle = .none
        side.holdingPriority = .defaultLow + 10
        addSplitViewItem(side)
        sidebarItem = side

        let detailHost = NSHostingController(rootView:
            RootView()
                .environmentObject(model)
                .environmentObject(nav)
                .environmentObject(permissions))
        detailHost.sizingOptions = []
        let detail = NSSplitViewItem(viewController: detailHost)
        detail.minimumThickness = SettingsWindowLayout.detailMinThickness
        detail.titlebarSeparatorStyle = .none
        addSplitViewItem(detail)

        side.isCollapsed = model.sidebarHidden
        // 系统手势 / 拖拽收起侧栏 → 回写模型（⌃⌘S 菜单标题、窗口标题跟随）
        collapseObservation = side.observe(\.isCollapsed, options: [.new]) { [weak self] item, _ in
            let collapsed = item.isCollapsed
            DispatchQueue.main.async {
                guard let self, self.model.sidebarHidden != collapsed else { return }
                self.model.sidebarHidden = collapsed
            }
        }
        // 模型（⌃⌘S / 工具栏按钮）→ 分栏收起；「减少动态效果」时无动画
        model.$sidebarHidden
            .removeDuplicates()
            .receive(on: DispatchQueue.main)
            .sink { [weak self] hidden in
                guard let item = self?.sidebarItem, item.isCollapsed != hidden else { return }
                if NSWorkspace.shared.accessibilityDisplayShouldReduceMotion {
                    item.isCollapsed = hidden
                } else {
                    item.animator().isCollapsed = hidden
                }
            }
            .store(in: &cancellables)
    }

    override func viewDidAppear() {
        super.viewDidAppear()
        guard !didApplyInitialWidth else { return }
        didApplyInitialWidth = true
        applySidebarWidth(force: true)
    }

    override func viewDidLayout() {
        super.viewDidLayout()
        // 跨过 960px 断点时切换侧栏 224 / 184（不跨断点时保留用户拖拽的宽度）
        let narrow = SettingsWindowLayout.isNarrow(windowWidth: view.bounds.width)
        if narrow != appliedNarrow, didApplyInitialWidth {
            DispatchQueue.main.async { [weak self] in self?.applySidebarWidth(force: false) }
        }
    }

    private var appliedNarrow: Bool?

    private var glassOn: Bool {
        GlassSurface.appearance(kind: .panel, glassAvailable: GlassSurface.glassAvailable,
                                reduceTransparency: NSWorkspace.shared.accessibilityDisplayShouldReduceTransparency)
            == .liquidGlass
    }

    private func applySidebarWidth(force: Bool) {
        let width = view.bounds.width
        let narrow = SettingsWindowLayout.isNarrow(windowWidth: width)
        guard force || narrow != appliedNarrow else { return }
        appliedNarrow = narrow
        if nav.narrowWindow != narrow { nav.narrowWindow = narrow }
        if sidebarItem?.isCollapsed == false {
            splitView.setPosition(SettingsWindowLayout.sidebarThicknessFor(windowWidth: width, glass: glassOn),
                                  ofDividerAt: 0)
        }
    }

    /// 快照模式：恢复默认侧栏宽度（不受 autosave 影响）。
    func resetSidebarWidth() {
        applySidebarWidth(force: true)
    }
}

/// 观察 SettingsNav 的全屏 3D 宿主视图（确保切换顶栏 3 项层标签立即刷新叠层；热切为 .generic 时自动退出全屏）。
@MainActor
private struct Fullscreen3DOverlayHost: View {
    @ObservedObject var nav: SettingsNav
    @EnvironmentObject var model: AppModel

    var body: some View {
        Fullscreen3DPreviewView(
            isPresented: $nav.showFullscreen3D,
            layer: $nav.remoteAnnotationLayer
        )
        .onChange(of: model.displayRemoteModel) { _, next in
            if next == .generic {
                nav.showFullscreen3D = false
            }
        }
    }
}

/// 窗口内容根：玻璃开启时垫一层半透明窗底，分栏控制器作为子控制器铺满，支持全视口全屏 3D 预览叠层。
@MainActor
final class SettingsContainerViewController: NSViewController {
    let split: SettingsSplitViewController
    private let model: AppModel
    private let nav: SettingsNav
    private let translucent: Bool
    private var fullscreenOverlayView: NSView?
    nonisolated(unsafe) private var escMonitor: Any?
    private var cancellables: Set<AnyCancellable> = []

    init(split: SettingsSplitViewController, model: AppModel, nav: SettingsNav, translucent: Bool) {
        self.split = split
        self.model = model
        self.nav = nav
        self.translucent = translucent
        super.init(nibName: nil, bundle: nil)
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    deinit {
        if let escMonitor {
            NSEvent.removeMonitor(escMonitor)
        }
    }

    override func loadView() {
        let root: NSView = translucent ? SettingsBackdropView(frame: .zero) : NSView(frame: .zero)
        root.frame = NSRect(origin: .zero, size: SettingsWindowLayout.defaultSize)
        view = root
    }

    override func viewDidLoad() {
        super.viewDidLoad()
        addChild(split)
        let v = split.view
        v.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(v)
        NSLayoutConstraint.activate([
            v.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            v.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            v.topAnchor.constraint(equalTo: view.topAnchor),
            v.bottomAnchor.constraint(equalTo: view.bottomAnchor),
        ])

        nav.$showFullscreen3D
            .removeDuplicates()
            .receive(on: DispatchQueue.main)
            .sink { [weak self] show in
                self?.syncFullscreen3DOverlay(show)
            }
            .store(in: &cancellables)
    }

    private func syncFullscreen3DOverlay(_ show: Bool) {
        if show {
            guard fullscreenOverlayView == nil else { return }
            let root = Fullscreen3DOverlayHost(nav: nav)
                .environmentObject(model)
            let host = NSHostingView(rootView: root)
            host.translatesAutoresizingMaskIntoConstraints = false
            view.addSubview(host)
            NSLayoutConstraint.activate([
                host.leadingAnchor.constraint(equalTo: view.leadingAnchor),
                host.trailingAnchor.constraint(equalTo: view.trailingAnchor),
                host.topAnchor.constraint(equalTo: view.topAnchor),
                host.bottomAnchor.constraint(equalTo: view.bottomAnchor),
            ])
            fullscreenOverlayView = host
            installEscMonitor()
        } else {
            removeEscMonitor()
            fullscreenOverlayView?.removeFromSuperview()
            fullscreenOverlayView = nil
            view.needsLayout = true
            view.needsDisplay = true
            view.window?.viewsNeedDisplay = true
            view.window?.displayIfNeeded()
        }
    }

    private func installEscMonitor() {
        removeEscMonitor()
        escMonitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] event in
            guard let self, event.keyCode == 53,
                  let win = self.view.window,
                  win.isVisible,
                  event.window === win else {
                return event
            }
            DispatchQueue.main.async { [weak self] in
                self?.nav.showFullscreen3D = false
            }
            return nil
        }
    }

    private func removeEscMonitor() {
        if let escMonitor {
            NSEvent.removeMonitor(escMonitor)
            self.escMonitor = nil
        }
    }
}

/// 工具栏：仅一个侧栏开关（原型 .sbtn，紧跟红绿灯），标题跟随。
@MainActor
final class SettingsToolbarController: NSObject, NSToolbarDelegate {
    static let toggleID = NSToolbarItem.Identifier("com.agentcontroller.settings.toggleSidebar")
    private let model: AppModel
    private weak var toggleItem: NSToolbarItem?

    init(model: AppModel) {
        self.model = model
        super.init()
    }

    func makeToolbar() -> NSToolbar {
        let t = NSToolbar(identifier: "com.agentcontroller.settings.toolbar")
        t.delegate = self
        t.displayMode = .iconOnly
        t.allowsUserCustomization = false
        return t
    }

    // 切换按钮放在侧栏区（紧跟红绿灯，原型 titlebar 布局），侧栏追踪分隔之后才是详情区
    func toolbarDefaultItemIdentifiers(_ toolbar: NSToolbar) -> [NSToolbarItem.Identifier] {
        [Self.toggleID, .sidebarTrackingSeparator]
    }
    func toolbarAllowedItemIdentifiers(_ toolbar: NSToolbar) -> [NSToolbarItem.Identifier] {
        [Self.toggleID, .sidebarTrackingSeparator]
    }

    func toolbar(_ toolbar: NSToolbar, itemForItemIdentifier itemIdentifier: NSToolbarItem.Identifier,
                 willBeInsertedIntoToolbar flag: Bool) -> NSToolbarItem? {
        guard itemIdentifier == Self.toggleID else { return nil }
        let item = NSToolbarItem(itemIdentifier: itemIdentifier)
        item.image = NSImage(systemSymbolName: "sidebar.left", accessibilityDescription: nil)
        item.isBordered = true
        item.target = self
        item.action = #selector(toggle(_:))
        toggleItem = item
        refresh()
        return item
    }

    @objc private func toggle(_ sender: Any?) {
        SidebarToggle.toggle(model)
    }

    func refresh() {
        let title = SidebarToggle.menuTitle(hidden: model.sidebarHidden)
        toggleItem?.label = title
        toggleItem?.toolTip = "\(title)（⌃⌘S）"
    }
}

/// 设置窗装配：窗口、工具栏、分栏与标题联动。
@MainActor
final class SettingsWindowAssembly {
    let window: NSWindow
    let nav: SettingsNav
    let split: SettingsSplitViewController
    private let toolbarController: SettingsToolbarController
    private var cancellables: Set<AnyCancellable> = []

    convenience init(model: AppModel, size: CGSize = SettingsWindowLayout.defaultSize) {
        self.init(model: model, nav: SettingsNav(), permissions: PermissionStatus(), size: size)
    }

    init(model: AppModel, nav: SettingsNav, permissions: PermissionStatus,
         size: CGSize = SettingsWindowLayout.defaultSize) {
        self.nav = nav
        let translucent = GlassSurface.appearance(
            kind: .panel, glassAvailable: GlassSurface.glassAvailable,
            reduceTransparency: NSWorkspace.shared.accessibilityDisplayShouldReduceTransparency) == .liquidGlass
        let split = SettingsSplitViewController(model: model, nav: nav, permissions: permissions)
        self.split = split
        let container = SettingsContainerViewController(split: split, model: model, nav: nav, translucent: translucent)
        let w = NSWindow(contentRect: NSRect(origin: .zero, size: size),
                         styleMask: [.titled, .closable, .miniaturizable, .resizable, .fullSizeContentView],
                         backing: .buffered, defer: false)
        w.contentViewController = container
        w.setContentSize(size)
        w.contentMinSize = SettingsWindowLayout.minSize
        w.title = SettingsWindowLayout.mainTitle
        w.titleVisibility = .visible
        w.titlebarAppearsTransparent = true
        let tc = SettingsToolbarController(model: model)
        toolbarController = tc
        w.toolbar = tc.makeToolbar()
        w.toolbarStyle = .unified
        if translucent {
            w.isOpaque = false
            w.backgroundColor = .clear
        }
        w.isReleasedWhenClosed = false
        window = w

        Publishers.CombineLatest(model.$sidebarHidden, nav.$page)
            .receive(on: DispatchQueue.main)
            .sink { [weak w, weak tc] hidden, page in
                w?.title = SettingsWindowLayout.title(sidebarHidden: hidden, page: page)
                tc?.refresh()
            }
            .store(in: &cancellables)
    }
}

// MARK: - 侧栏内容（原型 .side：头部 + 问题行 + 四个导航行）

@MainActor
struct SettingsSidebar: View {
    @EnvironmentObject var model: AppModel
    @EnvironmentObject var nav: SettingsNav
    @EnvironmentObject var permissions: PermissionStatus
    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            SidebarHeader(narrow: nav.narrowWindow)
                .padding(.top, 4)
                .padding(.horizontal, 2)
                .padding(.bottom, 10)
            SidebarIssueRow(narrow: nav.narrowWindow)
                .padding(.horizontal, 4)
                .padding(.bottom, 6)
            ForEach(SidebarItem.allCases) { item in
                SidebarNavRow(item: item, selected: nav.page == item) {
                    nav.page = item
                }
            }
            Spacer(minLength: 8)
            sidebarActiveSceneFooter
        }
        .padding(.top, SidebarMetrics.topInset)
        .padding(.horizontal, 10)
        .padding(.bottom, 12)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .modifier(SidebarGlassCard())
        .settingsStatusEnvironment(model: model, nav: nav, permissions: permissions)
    }

    /// 侧栏底栏（DESIGN.md Sidebar Footer）：当前实时生效场景官方品牌 Logo + 名称 + 实时连接点。
    private var sidebarActiveSceneFooter: some View {
        let dotColor: Color = {
            if model.degraded { return Palette.error(colorScheme) }
            if model.connected && !model.remoteSuspended { return Palette.success(colorScheme) }
            return Color.secondary.opacity(0.45)
        }()
        let statusHelp: String = {
            if model.degraded { return "按键通道异常" }
            if model.remoteSuspended { return "已暂停" }
            return model.connected ? "运行中" : "离线"
        }()
        return VStack(spacing: 8) {
            Divider().opacity(0.6)
            HStack(spacing: 7) {
                SceneBrandLogoView(profileID: model.activeSceneID, size: 18)
                VStack(alignment: .leading, spacing: 0) {
                    Text(model.activeScene.displayName)
                        .font(.system(size: nav.narrowWindow ? 11 : 11.5, weight: .medium))
                        .foregroundStyle(.primary)
                        .lineLimit(1)
                        .truncationMode(.tail)
                    Text(model.activeSceneID == "global" ? "全局基线" : "当前生效场景")
                        .font(.system(size: 9.5))
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                Circle()
                    .fill(dotColor)
                    .frame(width: 7, height: 7)
                    .help(statusHelp)
            }
            .padding(.horizontal, 6)
            .padding(.vertical, 4)
        }
        .accessibilityElement(children: .combine)
        .accessibilityLabel("当前生效场景 \(model.activeScene.displayName)，\(statusHelp)")
    }
}

/// 原型 glass-on .side：浮动玻璃卡片（外边距 0 8 8、圆角 16、亮边 + 轻投影）；
/// 玻璃关闭（旧系统 / 降低透明度）时保持系统侧栏原样（原型 26 glass-off）。
private struct SidebarGlassCard: ViewModifier {
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency

    func body(content: Content) -> some View {
        let glass = GlassSurface.appearance(kind: .panel, glassAvailable: GlassSurface.glassAvailable,
                                            reduceTransparency: reduceTransparency) == .liquidGlass
        if glass {
            let shape = RoundedRectangle(cornerRadius: 16, style: .continuous)
            let dark = colorScheme == .dark
            content
                .background {
                    shape.fill(LinearGradient(
                        colors: dark ? [Color(red: 70/255, green: 70/255, blue: 80/255).opacity(0.55),
                                        Color(red: 30/255, green: 30/255, blue: 36/255).opacity(0.35)]
                                     : [Color.white.opacity(0.52), Color.white.opacity(0.22)],
                        startPoint: .topLeading, endPoint: .bottomTrailing))
                }
                .glassSurface(.panel, in: shape)
                .overlay(shape.strokeBorder(Color.white.opacity(dark ? 0.12 : 0.6), lineWidth: 1))
                .shadow(color: .black.opacity(0.10), radius: 12, y: 6)
                .padding(.horizontal, 8)
                .padding(.bottom, 8)
        } else {
            content
        }
    }
}

enum SidebarMetrics {
    /// 侧栏顶部避让红绿灯 + 工具栏（全高侧栏，原型 titlebar 38 + .side padding 14）
    static let topInset: CGFloat = 4
}

/// 原型 .nav：padding 7×10、圆角 7、图标列 18、间距 9；选中 = 强调色文字 + 半透明白底（玻璃）/ 强调色淡底（回退）。
struct SidebarNavRow: View {
    let item: SidebarItem
    let selected: Bool
    let action: () -> Void
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency

    private var selectedFill: Color {
        let glass = GlassSurface.appearance(kind: .panel, glassAvailable: GlassSurface.glassAvailable,
                                            reduceTransparency: reduceTransparency) == .liquidGlass
        if glass { return Color.white.opacity(colorScheme == .dark ? 0.14 : 0.55) }
        return Color.accentColor.opacity(colorScheme == .dark ? 0.16 : 0.10)
    }

    var body: some View {
        Button(action: action) {
            HStack(spacing: 9) {
                Image(systemName: item.icon)
                    .font(.system(size: 13))
                    .frame(width: 18)
                Text(item.title)
                    .font(.system(size: 13, weight: selected ? .semibold : .regular))
                    .lineLimit(1)
                Spacer(minLength: 0)
            }
            .foregroundStyle(selected ? AnyShapeStyle(Palette.accent(colorScheme)) : AnyShapeStyle(.primary))
            .padding(.vertical, 7)
            .padding(.horizontal, 10)
            .background(RoundedRectangle(cornerRadius: 7).fill(selected ? selectedFill : Color.clear))
            .contentShape(RoundedRectangle(cornerRadius: 7))
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(selected ? [.isSelected] : [])
    }
}

// MARK: - 两个 hosting controller 共用的状态问题环境

private struct SettingsStatusEnvironment: ViewModifier {
    @ObservedObject var model: AppModel
    @ObservedObject var nav: SettingsNav
    @ObservedObject var permissions: PermissionStatus

    func body(content: Content) -> some View {
        content
            .environment(\.statusIssue, StatusIssue.current(degraded: model.degraded,
                                                             missingPermission: permissions.missing,
                                                             connected: model.connected,
                                                             suspended: model.remoteSuspended,
                                                             secureInput: model.secureInputActive))
            .environment(\.statusFix, { issue in
                switch issue {
                case .degraded, .permission:
                    nav.showHealthCheck = true
                case .disconnected:
                    nav.onboardingStep = 2
                    nav.showOnboarding = true
                case .paused, .secureInput:
                    break
                }
            })
    }
}

extension View {
    func settingsStatusEnvironment(model: AppModel, nav: SettingsNav, permissions: PermissionStatus) -> some View {
        modifier(SettingsStatusEnvironment(model: model, nav: nav, permissions: permissions))
    }
}
