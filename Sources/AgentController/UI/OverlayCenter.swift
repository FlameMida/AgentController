import AppKit
import SwiftUI

// M5 v2 浮层体系（DESIGN §3.1b「UI 模态路由」）：
//   窗口选择器（菜单键单击）/ 系统功能菜单（菜单键长按）/ 按键教程（Home 长按）
//   三个捕获式浮层：打开时 MappingEngine.setOverlayCapture 把遥控键喂给本中心；
//   App 控制模式 HUD（TV 单击进层 2 时展示）是非捕获的纯状态提示。
// 面板全部用 NSPanel(.nonactivatingPanel)：不抢焦点、不打断前台 App；
// 内容用系统材质与语义色，深浅色自动适配。

// MARK: - 系统功能菜单目录（静态数据 + 纯函数，供浮层与 self-test）

struct SystemMenuItem {
    let title: String
    let symbol: String
    let action: Action
    /// 危险动作（锁屏/睡眠/退出 App）：OK 需按住 0.6s 填充确认，杜绝单手误触（gamepad-ux D2）。
    var dangerous: Bool = false
}

enum SystemMenuCatalog {
    /// 网格条目（3 列）。全部走 ActionRunner 既有能力，无私有 API；危险项标红并集中排在末尾。
    static let items: [SystemMenuItem] = [
        .init(title: "调度中心",   symbol: "square.grid.3x2",             action: .system("mission_control")),
        .init(title: "App Exposé", symbol: "square.on.square",            action: .system("app_expose")),
        .init(title: "显示桌面",   symbol: "menubar.dock.rectangle",      action: .system("show_desktop")),
        .init(title: "左侧桌面",   symbol: "arrow.left.square",           action: .system("space_left")),
        .init(title: "右侧桌面",   symbol: "arrow.right.square",          action: .system("space_right")),
        .init(title: "聚焦编辑区", symbol: "cursorarrow.and.square.on.square.dashed", action: .focusInput),
        .init(title: "播放 / 暂停", symbol: "playpause",                   action: .system("play_pause")),
        .init(title: "静音",       symbol: "speaker.slash",               action: .system("mute")),
        .init(title: "打开 AgentController 设置", symbol: "gearshape",           action: .overlay("open_settings")),
        .init(title: "退出当前 App", symbol: "escape",                    action: .keyStroke(key: "q", mods: ["left_cmd"]), dangerous: true),
        .init(title: "锁屏",       symbol: "lock",                        action: .system("lock_screen"), dangerous: true),
        .init(title: "睡眠",       symbol: "moon.zzz",                    action: .system("display_sleep"), dangerous: true),
    ]
    /// 常规区列数：9 个常规项 = 3×3；3 个危险项独立一行。
    static let columns = 3
    /// 危险项 OK 按住确认时长（gamepad-ux D2 遥控场景甜点值）。
    static let confirmHoldSeconds: TimeInterval = 0.6
    /// 行宽布局：常规网格 + 末行危险区。
    static var rowWidths: [Int] {
        let regular = items.filter { !$0.dangerous }.count
        var rows = Array(repeating: columns, count: regular / columns)
        if regular % columns != 0 { rows.append(regular % columns) }
        let dangerous = items.filter(\.dangerous).count
        if dangerous > 0 { rows.append(dangerous) }
        return rows
    }

    /// index → (行, 列)（按 rowWidths 切分）。
    static func position(of index: Int, rows: [Int]) -> (row: Int, col: Int) {
        var rest = index
        for (r, width) in rows.enumerated() {
            if rest < width { return (r, rest) }
            rest -= width
        }
        return (max(0, rows.count - 1), 0)
    }

    /// 网格方向移动的纯逻辑（供 self-test）：左右全序回绕，上下跨行保列并夹在行宽内。
    static func move(_ index: Int, key: RemoteKey, rows: [Int]) -> Int {
        let count = rows.reduce(0, +)
        guard count > 0 else { return 0 }
        switch key {
        case .left:  return (index - 1 + count) % count
        case .right: return (index + 1) % count
        case .up, .down:
            let (row, col) = position(of: index, rows: rows)
            let target = key == .up ? max(0, row - 1) : min(rows.count - 1, row + 1)
            guard target != row else { return index }
            let prefix = rows.prefix(target).reduce(0, +)
            return prefix + min(col, rows[target] - 1)
        default:     return index
        }
    }

    /// 浮层数据模型自测：条目非空、标题唯一、system 动作名全部在执行目录内。
    static func selfCheck() -> Bool {
        let ctx = TestContext(suite: "ui")
        selfCheck(into: ctx)
        return ctx.failedCount == 0
    }

    static func selfCheck(into ctx: TestContext) {
        ctx.expect(!items.isEmpty && Set(items.map(\.title)).count == items.count, "SystemMenuCatalog 标题唯一非空")
        let known = Set(WorkspaceActions.actionNames
                        + ["play_pause", "mute", "volume_up", "volume_down",
                           "lock_screen", "display_sleep", "mission_control"])
        for item in items {
            switch item.action {
            case .system(let name): ctx.expect(known.contains(name), "SystemMenuCatalog 已知系统动作: \(name)")
            case .focusInput, .keyStroke: break
            case .overlay(let name): ctx.expect(name == "open_settings", "SystemMenuCatalog 浮层动作: \(name)")
            default: ctx.expect(false, "SystemMenuCatalog 不支持的动作: \(item.title)")
            }
        }
        let systemNames = items.compactMap { item -> String? in
            if case .system(let name) = item.action { return name }
            return nil
        }
        ctx.expect(systemNames.contains("mute") && !systemNames.contains("volume_up") && !systemNames.contains("volume_down"),
                   "SystemMenuCatalog 含静音且不含重复音量键")
        let dangerousIdx = items.enumerated().filter { $0.element.dangerous }.map(\.offset)
        ctx.expect(dangerousIdx == Array((items.count - dangerousIdx.count)..<items.count)
                   && (items.count - dangerousIdx.count) % columns == 0,
                   "SystemMenuCatalog 危险项集中末尾且常规区铺满整行")
        let rows = rowWidths
        ctx.expect(move(0, key: .right, rows: rows) == 1
                   && move(0, key: .left, rows: rows) == 11
                   && move(1, key: .down, rows: rows) == 4
                   && move(4, key: .down, rows: rows) == 7
                   && move(8, key: .down, rows: rows) == 11
                   && move(11, key: .up, rows: rows) == 8
                   && move(1, key: .up, rows: rows) == 1,
                   "SystemMenuCatalog 网格方向移动")
    }
}

// MARK: - 浮层视图状态（持久 HostingView 的唯一数据源）

/// 选中移动 = @Published 变化驱动的连续动画；视图树只在浮层打开时创建一次，不随按键重建。
@MainActor
final class OverlayUIState: ObservableObject {
    @Published var kind: OverlayCenter.Kind?
    @Published var pickerEntries: [WindowSwitcher.PickerEntry] = []
    @Published var pickerIndex = 0
    @Published var pickerCurrentAppOnly = false
    @Published var frontAppName: String?
    @Published var menuIndex = 0
    @Published var menuConfirming = false
    @Published var wheelEntries: [AppWheelView.Entry] = []
    @Published var wheelIndex = 0
}

/// 窗口选择器的菜单键三段流程：全局跨桌面 → 当前 App → 关闭。
enum WindowPickerFlow {
    /// true=当前 App，false=全局，nil=关闭。
    static func nextAfterMenu(currentAppOnly: Bool) -> Bool? {
        currentAppOnly ? nil : true
    }

    static func handlesScopeSwitch(_ key: RemoteKey) -> Bool {
        key == .menu || key == .youtube
    }
}

enum AppWheelFlow {
    static func isConfirmKey(_ key: RemoteKey) -> Bool {
        key == .ok || key == .tv || key == .inputSource || key == .star
    }

    static func isCancelKey(_ key: RemoteKey) -> Bool {
        key == .back || key == .home || key == .menu || key == .youtube
    }
}

// MARK: - 浮层中心

@MainActor
final class OverlayCenter {

    enum Kind: String {
        case windowPicker = "window_picker"
        case systemMenu = "system_menu"
        case tutorial = "tutorial"
        case appWheel = "app_wheel"
    }

    private weak var model: AppModel?
    private weak var services: AppServices?
    private let runner = ActionRunner()
    private let quickLook: MappingQuickLookController

    private var active: Kind?
    private var panel: NSPanel?
    private let uiState = OverlayUIState()
    private var escMonitor: Any?

    // 窗口选择器状态
    private var pickerEntries: [WindowSwitcher.PickerEntry] = []
    private var pickerIndex = 0
    private var pickerCurrentAppOnly = false
    // 系统功能菜单状态
    private var menuIndex = 0
    // App 轮盘状态（停留式，DESIGN §3.1b：TV 长按弹出后松手停留，3s 无操作自动关）
    private var wheelApps: [NSRunningApplication] = []
    private var wheelIndex = 0
    private var wheelIdleTimer: Timer?
    /// 窗口选择/系统菜单/教程不应无限占用遥控路由；10s 无操作自动收起。
    private static let overlayIdleSeconds: TimeInterval = 10
    private var overlayIdleTimer: Timer?
    // App 控制模式 HUD
    private var hudPanel: NSPanel?
    // 按键提示条（gamepad-ux B1：模式/浮层激活时屏底常驻）
    private var hintPanel: NSPanel?
    // 列表导航按住加速（gamepad-ux D3）：400ms 起连发，1.5s 后提速
    private var repeatKey: RemoteKey?
    private var repeatTimer: Timer?
    // 危险动作 hold-to-confirm（gamepad-ux D2）
    private var confirmTimer: Timer?
    private var confirmingIndex: Int?

    init(model: AppModel, services: AppServices?) {
        self.model = model
        self.services = services
        self.quickLook = MappingQuickLookController(model: model)
    }

    private var engine: MappingEngine? { services?.keyMapper?.engine }
    private var frontApp: NSRunningApplication? { services?.keyMapper?.lastExternalApplication }

    /// 运行态优先同步读取 KeyMapperApp 的权威场景（消除主线程异步镜像空窗），预览/快照模式再读 model.activeScene。
    private var authoritativeScene: ResolvedScene? {
        if let km = services?.keyMapper { return km.activeScene }
        return model?.activeScene
    }

    /// 权威生效场景主键与显示名（优先 SceneMatcher 解析出的复合/官方场景，再回退前台 App）。
    private var activeSceneProfileID: String {
        if let scene = authoritativeScene, scene.profileID != "global" {
            return scene.profileID
        }
        return frontApp?.bundleIdentifier ?? "global"
    }

    private var activeSceneDisplayName: String {
        if let scene = authoritativeScene, scene.profileID != "global" {
            return scene.displayName
        }
        return frontApp?.localizedName ?? "当前 App"
    }

    // MARK: 打开 / 关闭

    /// ActionRunner.onOverlay 入口（主线程）。同名浮层已开 → 关闭（同键 toggle 兜底；
    /// 正常路径下浮层打开后按键已被捕获，走 handleKey 关闭）。
    /// 「打开 MiRemote 设置」可绑定动作（菜单栏优先形态的遥控入口，GUIAppDelegate 接线）。
    var onOpenSettings: (() -> Void)?

    func open(_ name: String) {
        if name == "open_settings" {
            close()
            onOpenSettings?()
            return
        }
        guard let kind = Kind(rawValue: name) else {
            log("未知浮层名: \(name)")
            return
        }
        if active == kind { close(); return }
        if active != nil { close() }
        active = kind
        switch kind {
        case .windowPicker:
            pickerCurrentAppOnly = false
            reloadPickerEntries()
            showPanel()
        case .systemMenu:
            menuIndex = 0
            showPanel()
        case .tutorial:
            quickLook.setVisible(true,
                                 bundleID: activeSceneProfileID == "global" ? frontApp?.bundleIdentifier : activeSceneProfileID,
                                 appName: activeSceneDisplayName)
        case .appWheel:
            // 数据源 = KeyMapperApp 的 MRU 栈（[0]=当前前台，[1..]=最近用过，主线程读）
            wheelApps = services?.keyMapper?.mruExternalApplications.filter { !$0.isTerminated } ?? []
            wheelIndex = wheelApps.count > 1 ? 1 : 0   // 默认选「上一个 App」，一确认即回切
            showPanel()
            restartWheelIdleTimer()
        }
        if kind != .appWheel { restartOverlayIdleTimer() }
        installEscMonitor()
        showHintBar(HintBarCatalog.hints(for: kind, model: model?.displayRemoteModel ?? .rc003))
        // 捕获遥控键：浮层期间事件不走动作分发（引擎 mainDispatch 保证主线程回调）。
        engine?.setOverlayCapture { [weak self] event in
            MainActor.assumeIsolated { self?.handleKey(event) }
        }
    }

    func close() {
        guard active != nil else { return }
        active = nil
        engine?.setOverlayCapture(nil)
        if let escMonitor { NSEvent.removeMonitor(escMonitor) }
        escMonitor = nil
        wheelIdleTimer?.invalidate()
        wheelIdleTimer = nil
        overlayIdleTimer?.invalidate()
        overlayIdleTimer = nil
        stopRepeat()
        cancelConfirm(refresh: false)
        // 消失过渡：SwiftUI 侧 kind→nil 驱动缩放淡出，动画结束后仅 orderOut（面板常驻不销毁）
        withAnimation(Motion.overlay) { uiState.kind = nil }
        let closing = panel
        DispatchQueue.main.asyncAfter(deadline: .now() + Motion.fadeOutDuration) { [weak self] in
            guard self?.active == nil else { return }   // 淡出期间又打开了新浮层则不收
            closing?.orderOut(nil)
        }
        quickLook.setVisible(false, bundleID: nil, appName: nil)
        // 若仍处于某个层或安全输入保护态，提示条回落对应键表；否则收起
        refreshIdleHintBar()
    }

    /// 逃生键（长按菜单 1.5s）触发：关闭所有浮层与 HUD。层态由引擎自清，
    /// 菜单栏/角标随 onLayerChanged 回到全局态。
    func escapeHatch() {
        close()
        noteLayer(0)
    }

    /// 真键盘 Esc 关闭（浮层不抢焦点，收不到 keyDown，用全局监听兜底；需输入监控权限，已具备）。
    private func installEscMonitor() {
        guard escMonitor == nil else { return }
        escMonitor = NSEvent.addGlobalMonitorForEvents(matching: .keyDown) { [weak self] ev in
            guard ev.keyCode == 53 else { return }
            MainActor.assumeIsolated { self?.close() }
        }
    }

    // MARK: 遥控键路由（uiCapture 捕获回调，主线程）

    private func handleKey(_ event: ButtonEvent) {
        guard let active else { return }
        if active == .appWheel {
            restartWheelIdleTimer()
        } else {
            restartOverlayIdleTimer()
        }
        guard event.isDown else {
            keyUp(event.key)
            return
        }
        switch active {
        case .windowPicker: handlePickerKey(event.key)
        case .systemMenu:   handleMenuKey(event.key)
        case .appWheel:     handleWheelKey(event.key)
        case .tutorial:
            // 再按 Home / 返回 / OK / 菜单 / YouTube 关闭；其余键吞掉（教程页不该有副作用）。
            if event.key == .home || event.key == .back || event.key == .ok
                || event.key == .menu || event.key == .youtube { close() }
        }
    }

    /// 松键：结束按住连发；OK 松开撤销危险动作确认（gamepad-ux D2/D3）。
    private func keyUp(_ key: RemoteKey) {
        if repeatKey == key { stopRepeat() }
        if key == .ok, confirmingIndex != nil { cancelConfirm(refresh: true) }
    }

    // MARK: 按住加速（gamepad-ux D3：立即 1 步 → 400ms 起 130ms/步 → 1.5s 后 65ms/步）

    private func startRepeat(_ key: RemoteKey, step: @escaping @MainActor () -> Void) {
        stopRepeat()
        repeatKey = key
        let startedAt = Date()
        let t = Timer(timeInterval: 0.13, repeats: true) { [weak self] timer in
            Task { @MainActor in
                guard let self, self.repeatKey == key, self.active != nil else {
                    timer.invalidate()
                    return
                }
                step()
                if Date().timeIntervalSince(startedAt) > 1.5 { step() }   // 提速一倍
            }
        }
        t.fireDate = Date().addingTimeInterval(0.4)   // initial delay 防误连发
        RunLoop.main.add(t, forMode: .common)
        repeatTimer = t
    }

    private func stopRepeat() {
        repeatTimer?.invalidate()
        repeatTimer = nil
        repeatKey = nil
    }

    private func pickerStep(_ delta: Int) {
        guard !pickerEntries.isEmpty else { return }
        pickerIndex = (pickerIndex + delta + pickerEntries.count) % pickerEntries.count
        sync()
    }

    private func handlePickerKey(_ key: RemoteKey) {
        switch key {
        case .left:
            pickerStep(-1)
            startRepeat(key) { [weak self] in self?.pickerStep(-1) }
        case .right:
            pickerStep(1)
            startRepeat(key) { [weak self] in self?.pickerStep(1) }
        case _ where WindowPickerFlow.handlesScopeSwitch(key):
            // 菜单/YouTube 键固定三段：第一下已打开“全局跨桌面”；
            // 第二下切“当前 App”；第三下关闭。
            guard let next = WindowPickerFlow.nextAfterMenu(currentAppOnly: pickerCurrentAppOnly) else {
                close()
                return
            }
            pickerCurrentAppOnly = next
            reloadPickerEntries()
            sync()
        case .up, .down:
            // 上下保留为快速往返查看两个范围，不影响菜单键三段语义。
            pickerCurrentAppOnly.toggle()
            reloadPickerEntries()
            sync()
        case .ok:
            if pickerEntries.indices.contains(pickerIndex) {
                let target = pickerEntries[pickerIndex].window
                close()
                WindowSwitcher.activate(target)
            } else {
                close()
            }
        case .back, .home:
            close()
        default:
            break
        }
    }

    private func menuStep(_ key: RemoteKey) {
        menuIndex = SystemMenuCatalog.move(menuIndex, key: key, rows: SystemMenuCatalog.rowWidths)
        sync()
    }

    private func handleMenuKey(_ key: RemoteKey) {
        switch key {
        case .up, .down, .left, .right:
            cancelConfirm(refresh: false)
            menuStep(key)
            startRepeat(key) { [weak self] in self?.menuStep(key) }
        case .ok:
            let item = SystemMenuCatalog.items[menuIndex]
            if item.dangerous {
                beginConfirm(item: item)
            } else {
                close()
                // 先关浮层再执行：目标动作（如聚焦输入框）需要落在真实前台 App 上。
                runner.run(item.action)
            }
        case .back, .menu, .youtube, .home:
            close()
        default:
            break
        }
    }

    // MARK: 危险动作 hold-to-confirm（OK 按住 0.6s 填充环，中途松开取消）

    private func beginConfirm(item: SystemMenuItem) {
        guard confirmingIndex == nil else { return }
        confirmingIndex = menuIndex
        let index = menuIndex
        sync()
        let t = Timer(timeInterval: SystemMenuCatalog.confirmHoldSeconds, repeats: false) { [weak self] _ in
            Task { @MainActor in
                guard let self, self.confirmingIndex == index else { return }
                self.confirmingIndex = nil
                self.close()
                self.runner.run(SystemMenuCatalog.items[index].action)
            }
        }
        RunLoop.main.add(t, forMode: .common)
        confirmTimer = t
    }

    private func cancelConfirm(refresh: Bool) {
        confirmTimer?.invalidate()
        confirmTimer = nil
        guard confirmingIndex != nil else { return }
        confirmingIndex = nil
        if refresh, active == .systemMenu { sync() }
    }

    /// App 轮盘（停留式）：方向环选 App、OK 或再按 TV 确认切换、返回取消，
    /// 每次按键重置 3s 无操作自动关闭计时。
    private func handleWheelKey(_ key: RemoteKey) {
        restartWheelIdleTimer()
        switch key {
        case .left, .up:
            guard !wheelApps.isEmpty else { return }
            wheelIndex = (wheelIndex - 1 + wheelApps.count) % wheelApps.count
            sync()
        case .right, .down:
            guard !wheelApps.isEmpty else { return }
            wheelIndex = (wheelIndex + 1) % wheelApps.count
            sync()
        case let k where AppWheelFlow.isConfirmKey(k):
            let target = wheelApps.indices.contains(wheelIndex) ? wheelApps[wheelIndex] : nil
            close()
            if let target { WindowSwitcher.activateApplication(target) }
        case let k where AppWheelFlow.isCancelKey(k):
            close()
        default:
            break
        }
    }

    private func restartWheelIdleTimer() {
        wheelIdleTimer?.invalidate()
        wheelIdleTimer = Timer.scheduledTimer(withTimeInterval: 3.0, repeats: false) { [weak self] _ in
            Task { @MainActor in self?.close() }
        }
    }

    private func restartOverlayIdleTimer() {
        overlayIdleTimer?.invalidate()
        overlayIdleTimer = Timer.scheduledTimer(withTimeInterval: Self.overlayIdleSeconds,
                                                repeats: false) { [weak self] _ in
            Task { @MainActor in self?.close() }
        }
    }

    private func reloadPickerEntries() {
        pickerEntries = WindowSwitcher.pickerEntries(currentAppOnly: pickerCurrentAppOnly,
                                                     frontPid: frontApp?.processIdentifier)
        pickerIndex = WindowSwitcher.initialPickerIndex(count: pickerEntries.count)
    }

    // MARK: 面板（持久 HostingView：视图树只建一次，之后全部走 sync() 状态驱动）

    /// 把逻辑状态发布给持久视图树；选中类变化以 Motion.select 驱动连续过渡（Codex 评审 P2-1）。
    private func sync(animated: Bool = true) {
        let apply = { [self] in
            uiState.kind = active
            uiState.pickerEntries = pickerEntries
            uiState.pickerIndex = pickerIndex
            uiState.pickerCurrentAppOnly = pickerCurrentAppOnly
            uiState.frontAppName = frontApp?.localizedName
            uiState.menuIndex = menuIndex
            uiState.menuConfirming = confirmingIndex != nil
            uiState.wheelEntries = wheelApps.map {
                AppWheelView.Entry(name: $0.localizedName ?? $0.bundleIdentifier ?? "App",
                                   bundleID: $0.bundleIdentifier)
            }
            uiState.wheelIndex = wheelIndex
        }
        if animated {
            withAnimation(Motion.select) { apply() }
        } else {
            apply()
        }
    }

    /// 常驻面板：NSPanel 与 NSHostingView 全生命周期只创建一次；
    /// show/hide 仅切换 orderFront/orderOut，显隐与入退场动画全部由 uiState.kind 驱动，
    /// 跨次打开视图树连续（Codex r3 P1：不再是"单次打开期间"的伪持久）。
    private func ensurePanel() -> NSPanel {
        if let panel { return panel }
        let p = NSPanel(contentRect: ActiveScreen.current(frontAppPid: frontApp?.processIdentifier)?.frame ?? .zero,
                        styleMask: [.borderless, .nonactivatingPanel],
                        backing: .buffered, defer: false)
        p.level = .statusBar
        p.isOpaque = false
        p.backgroundColor = .clear
        p.hasShadow = false
        p.isReleasedWhenClosed = false
        p.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
        p.contentView = NSHostingView(rootView: OverlayRootView(state: uiState,
                                                                onDismiss: { [weak self] in self?.close() }))
        panel = p
        return p
    }

    /// 全屏透明面板承载居中内容：不抢焦点；点空白（内容之外任意处）关闭。
    private func showPanel() {
        let p = ensurePanel()
        if let screen = ActiveScreen.current(frontAppPid: frontApp?.processIdentifier) {
            p.setFrame(screen.frame, display: true)
        }
        uiState.kind = nil       // 入场从隐藏态开始（消失后残留的 kind 已在 close 清空，这里兜底）
        sync(animated: false)    // 数据先无动画就位
        uiState.kind = nil
        p.orderFrontRegardless()
        withAnimation(Motion.overlay) { uiState.kind = active }
    }

    // MARK: per-app profile 切换提示（gamepad-ux ⑦：换布局要让用户知道）

    /// 提示条自动收起时长；令牌防止快速连切 App 时旧定时器收掉新提示。
    // 不再有「前台 App 切换闪提示条」：原型/规格定义提示条只在模式或浮层激活时出现
    // （prototype-v2「按键提示条：模式或浮层激活时…」），普通切 App 一律不出提示（t55u）。

    // MARK: App 控制模式 HUD（层 2；非捕获，仅提示）

    /// 层变化钩子（GUIAppDelegate 接线）。进层 2 → 弹角落 HUD 列出当前 App 模式键位；
    /// 回层 0 或进入其他层 → 收起。音效由 AppModel.noteLayer（可选提示音）负责。
    func noteLayer(_ layer: Int) {
        // 按键提示条：层激活或安全输入时显示对应键表（浮层打开期间由浮层键表接管，不在此覆盖）
        refreshIdleHintBar(overrideLayer: layer)
        guard layer == 2 else {
            hudPanel?.orderOut(nil)
            return
        }
        guard let model else { return }
        let sceneProfile = activeSceneProfileID
        let rows = Self.controlModeRows(config: model.config, profile: sceneProfile, model: model.displayRemoteModel)
        let view = ControlModeHUDView(appName: activeSceneDisplayName, rows: rows)
        let host = NSHostingView(rootView: view)
        host.frame.size = host.fittingSize
        if hudPanel == nil {
            let p = NSPanel(contentRect: .zero,
                            styleMask: [.borderless, .nonactivatingPanel],
                            backing: .buffered, defer: true)
            p.level = .statusBar
            p.isOpaque = false
            p.backgroundColor = .clear
            p.hasShadow = true
            p.isReleasedWhenClosed = false
            p.ignoresMouseEvents = true
            p.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
            hudPanel = p
        }
        guard let hudPanel else { return }
        hudPanel.contentView = host
        let size = host.fittingSize
        if let screen = ActiveScreen.current(frontAppPid: frontApp?.processIdentifier) {
            let f = screen.visibleFrame
            hudPanel.setFrame(NSRect(x: f.maxX - size.width - 24, y: f.maxY - size.height - 24,
                                     width: size.width, height: size.height), display: true)
        }
        hudPanel.orderFrontRegardless()
    }

    /// 当前 App 控制模式（层2）键位表：实际生效绑定（global+overlay 合并），按活跃遥控器型号过滤键位与退出徽标。纯函数可测。
    nonisolated static func controlModeRows(config: MappingConfig,
                                            profile: String,
                                            model: RemoteModel = .rc003) -> [(String, String)] {
        let supported = Set(model.supportedKeys)
        let order: [RemoteKey] = [.ok, .back, .up, .down, .left, .right,
                                  .volUp, .volDown, .mute, .playPause,
                                  .menu, .youtube, .netflix, .home, .power]
        var rows: [(String, String)] = []
        for key in order where supported.contains(key) {
            guard let binding = MappingDetailResolver.binding(in: config, profile: profile, key: key),
                  let action = binding.layers?["2"] else { continue }
            rows.append((KeyDisplay.badge(key), ActionSummary.describe(action)))
        }
        let exitKey: RemoteKey = model == .g9n9n ? .inputSource : (model == .gy3le ? .star : .tv)
        rows.append((KeyDisplay.badge(exitKey), "退出控制模式"))
        return rows
    }

    /// Secure Input 状态变化钩子（GUIAppDelegate 接线）：进入安全输入且无浮层时展示非抢焦屏底提示条，
    /// 退出（或暂停/断开）时自动收起不残留。
    func noteSecureInput(_ active: Bool) {
        refreshIdleHintBar(overrideSecureInput: active)
    }

    /// 权威生效场景变化钩子：层 2 HUD 或屏底提示条正在显示时即时刷新为新场景键位与名称。
    func noteActiveScene(_ scene: ResolvedScene) {
        guard let model else { return }
        if model.activeLayer == 2 {
            noteLayer(2)
        } else {
            refreshIdleHintBar()
        }
    }

    private func refreshIdleHintBar(overrideLayer: Int? = nil, overrideSecureInput: Bool? = nil) {
        guard active == nil else { return }
        guard let model else {
            hideHintBar()
            return
        }
        let layer = overrideLayer ?? model.activeLayer
        let profile = activeSceneProfileID
        if layer != 0 {
            if HintBarCatalog.visible(overlayActive: false, layer: layer) {
                showHintBar(HintBarCatalog.hints(forLayer: layer, config: model.config,
                                                 profile: profile, model: model.displayRemoteModel))
            } else {
                hideHintBar()
            }
            return
        }
        let secureActive = (overrideSecureInput ?? model.secureInputActive)
            && model.connected && !model.remoteSuspended
        if HintBarCatalog.visible(overlayActive: false, layer: 0, secureInput: secureActive) {
            let items = SecureInputTips.hintBarItems(
                secureInput: secureActive,
                connected: model.connected,
                suspended: model.remoteSuspended,
                config: model.config,
                profile: profile,
                model: model.displayRemoteModel
            )
            showHintBar(items)
        } else {
            hideHintBar()
        }
    }

    // MARK: 按键提示条面板（屏底半透明横条，可点穿；通用页可关，默认开）

    private func showHintBar(_ items: [HintBarCatalog.Hint]) {
        guard model?.showHintBar != false, !items.isEmpty else {
            hideHintBar()
            return
        }
        // 最大宽 = 活跃屏可见宽减两侧各 24；内容更宽时 HintBarView 换到下一行，不省略
        let activeScreen = ActiveScreen.current(frontAppPid: frontApp?.processIdentifier)
        let maxWidth = max(320, (activeScreen?.visibleFrame.width ?? 1024) - 48)
        let host = NSHostingView(rootView: HintBarView(items: items, maxWidth: maxWidth))
        host.frame.size = host.fittingSize
        if hintPanel == nil {
            let p = NSPanel(contentRect: .zero,
                            styleMask: [.borderless, .nonactivatingPanel],
                            backing: .buffered, defer: true)
            p.level = .statusBar
            p.isOpaque = false
            p.backgroundColor = .clear
            p.hasShadow = true
            p.isReleasedWhenClosed = false
            p.ignoresMouseEvents = true
            p.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
            hintPanel = p
        }
        guard let hintPanel else { return }
        hintPanel.contentView = host
        let size = host.fittingSize
        if let screen = activeScreen {
            let f = screen.visibleFrame
            hintPanel.setFrame(NSRect(x: f.midX - size.width / 2, y: f.minY + 16,
                                      width: size.width, height: size.height), display: true)
        }
        if !hintPanel.isVisible {
            hintPanel.alphaValue = 0
            hintPanel.orderFrontRegardless()
            NSAnimationContext.runAnimationGroup { ctx in
                ctx.duration = Motion.fadeInDuration
                hintPanel.animator().alphaValue = 1
            }
        } else {
            hintPanel.orderFrontRegardless()
        }
    }

    private func hideHintBar() {
        guard let hintPanel, hintPanel.isVisible else { return }
        NSAnimationContext.runAnimationGroup({ ctx in
            ctx.duration = Motion.fadeOutDuration
            hintPanel.animator().alphaValue = 0
        }, completionHandler: {
            hintPanel.orderOut(nil)
            hintPanel.alphaValue = 1
        })
    }

    private func log(_ msg: String) { NSLog("[OverlayCenter] %@", msg) }
}

// MARK: - 按键提示条（gamepad-ux B1：PS5 glyph bar 范式）

enum HintBarCatalog {
    struct Hint {
        let keys: [RemoteKey]
        let text: String
    }

    /// 浮层键表（与各浮层 handleKey 路由保持一致，按活跃遥控器型号显示对应功能键）。
    static func hints(for kind: OverlayCenter.Kind, model: RemoteModel = .rc003) -> [Hint] {
        let scopeKey: RemoteKey = model.isGoogleFamily ? .youtube : .menu
        let modeKey: RemoteKey = {
            switch model {
            case .g9n9n: return .inputSource
            case .gy3le: return .star
            default:     return .tv
            }
        }()
        switch kind {
        case .windowPicker:
            return [Hint(keys: [.left, .right], text: "选窗（按住加速）"),
                    Hint(keys: [scopeKey], text: "全局 → 当前 → 关闭"),
                    Hint(keys: [.ok], text: "前往"),
                    Hint(keys: [.back], text: "关闭")]
        case .systemMenu:
            return [Hint(keys: [.up, .down, .left, .right], text: "选择"),
                    Hint(keys: [.ok], text: "执行 · 红色项按住"),
                    Hint(keys: [.back], text: "关闭")]
        case .appWheel:
            return [Hint(keys: [.up, .down, .left, .right], text: "选 App"),
                    Hint(keys: [.ok, modeKey], text: "切换"),
                    Hint(keys: [.back], text: "取消")]
        case .tutorial:
            return [Hint(keys: [.home, .back, .ok], text: "关闭教程")]
        }
    }

    /// 提示条出现时机（规格：模式、浮层或 Secure Input 安全输入保护态激活时）。
    static func visible(overlayActive: Bool, layer: Int, secureInput: Bool = false) -> Bool {
        overlayActive || layer != 0 || secureInput
    }

    /// 层键表：该层每个键的绑定摘要（最多 5 条 + 退出提示），数据与 HUD 同源。
    static func hints(forLayer layer: Int, config: MappingConfig, profile: String, model: RemoteModel = .rc003) -> [Hint] {
        let supported = Set(model.supportedKeys)
        let candidateOrder: [RemoteKey] = [
            .ok, .back, .up, .down, .left, .right, .volUp, .volDown,
            .menu, .youtube, .netflix, .home, .mute, .playPause, .power,
        ]
        let baseOrder = candidateOrder.filter { supported.contains($0) }
        let layerKey = "\(layer)"
        let order: [RemoteKey]
        if profile != "global", let overrides = config.profiles[profile] {
            // 非全局场景优先展示该场景显式覆盖的层绑定（如 Claude Code 的 ⇧Tab / ⌃O），其余槽位再由全局继承补齐。
            let sceneSpecific = baseOrder.filter { overrides[$0.rawValue]?.layers?[layerKey] != nil }
            let inherited = baseOrder.filter { overrides[$0.rawValue]?.layers?[layerKey] == nil }
            order = sceneSpecific + inherited
        } else {
            order = baseOrder
        }
        var result: [Hint] = []
        for key in order {
            guard result.count < 5,
                  let binding = MappingDetailResolver.binding(in: config, profile: profile, key: key),
                  let action = binding.layers?[layerKey] else { continue }
            // 全文显示，不截断：提示条按内容自动加宽，超出屏宽时换行（HintBarView）
            result.append(Hint(keys: [key], text: ActionSummary.describe(action)))
        }
        if layer == 2 {
            let exitKey: RemoteKey = model == .g9n9n ? .inputSource : (model == .gy3le ? .star : .tv)
            result.append(Hint(keys: [exitKey], text: "退出"))
        } else {
            result.append(Hint(keys: [], text: layer == 1 ? "松开 OK 退出" : "再触发一次退出"))
        }
        return result
    }
}

/// 单键小键帽字形（深底白符，复用 RemoteDiagram 的键面语言）。
struct KeyCapView: View {
    let key: RemoteKey

    private static let symbols: [RemoteKey: String] = [
        .up: "arrow.up", .down: "arrow.down", .left: "arrow.left", .right: "arrow.right",
        .back: "arrow.backward.to.line", .home: "house", .menu: "line.3.horizontal",
        .tv: "tv", .power: "power", .voice: "mic",
        .volUp: "plus", .volDown: "minus",
        .mute: "speaker.slash", .playPause: "playpause",
        .inputSource: "rectangle.portrait.and.arrow.right",
        .youtube: "play.rectangle", .netflix: "film", .star: "star",
    ]

    static func symbolName(for key: RemoteKey) -> String? {
        symbols[key]
    }

    var body: some View {
        Group {
            if let symbol = Self.symbols[key] {
                Image(systemName: symbol).font(.system(size: 12, weight: .semibold))
            } else {
                Text(key == .ok ? "OK" : KeyDisplay.badge(key))
                    .font(.system(size: 10, weight: .bold))
            }
        }
        .foregroundStyle(.white)
        .frame(width: 24, height: 24)
        .background(Color(red: 0.11, green: 0.11, blue: 0.12),
                    in: RoundedRectangle(cornerRadius: Radius.small))
    }
}

/// 屏底提示条：键帽字形 + 短词，随模式/浮层自动换文案。
struct HintBarView: View {
    let items: [HintBarCatalog.Hint]
    /// 整条（含左右内边距）最大宽；单行放不下时整项换到下一行，项内文字永不省略
    var maxWidth: CGFloat = .infinity

    static let hPadding: CGFloat = 18
    static let vPadding: CGFloat = 9
    /// 单行高 24 + 上下 9 = 42 → 圆角 21 即胶囊；换成多行时保持同样圆角
    static let cornerRadius: CGFloat = 21

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: Self.cornerRadius, style: .continuous)
        HintFlowLayout(spacing: Spacing.rowH, lineSpacing: 6,
                       maxWidth: maxWidth - Self.hPadding * 2) {
            ForEach(Array(items.enumerated()), id: \.offset) { _, item in
                HStack(spacing: 5) {
                    ForEach(item.keys, id: \.self) { key in KeyCapView(key: key) }
                    Text(item.text).font(.callout).noWrap()
                }
                .fixedSize()
            }
        }
        .padding(.horizontal, Self.hPadding)
        .padding(.vertical, Self.vPadding)
        .fixedSize()
        .glassSurface(.overlay, in: shape)
        .overlay(shape.stroke(Color(nsColor: .separatorColor), lineWidth: 1))
    }
}

/// 提示条排布：按理想宽从左到右排，超过 maxWidth 换行；每行在整条内居中。
struct HintFlowLayout: Layout {
    var spacing: CGFloat
    var lineSpacing: CGFloat
    var maxWidth: CGFloat

    /// 纯函数：给定各项尺寸，返回各项原点与整体尺寸（selfCheck 可测）。
    nonisolated static func arrange(sizes: [CGSize], spacing: CGFloat, lineSpacing: CGFloat,
                                    maxWidth: CGFloat) -> (origins: [CGPoint], size: CGSize) {
        var rows: [[Int]] = [[]]
        var rowWidth: CGFloat = 0
        for (i, s) in sizes.enumerated() {
            let add = rows[rows.count - 1].isEmpty ? s.width : rowWidth + spacing + s.width
            if !rows[rows.count - 1].isEmpty, add > maxWidth {
                rows.append([i]); rowWidth = s.width
            } else {
                rows[rows.count - 1].append(i); rowWidth = add
            }
        }
        let widths = rows.map { r in r.map { sizes[$0].width }.reduce(0, +) + spacing * CGFloat(max(0, r.count - 1)) }
        let total = widths.max() ?? 0
        var origins = Array(repeating: CGPoint.zero, count: sizes.count)
        var y: CGFloat = 0
        for (ri, r) in rows.enumerated() {
            let h = r.map { sizes[$0].height }.max() ?? 0
            var x = (total - widths[ri]) / 2
            for i in r {
                origins[i] = CGPoint(x: x, y: y + (h - sizes[i].height) / 2)
                x += sizes[i].width + spacing
            }
            y += h + (ri == rows.count - 1 ? 0 : lineSpacing)
        }
        return (origins, CGSize(width: total, height: y))
    }

    nonisolated static func selfCheck() -> Bool {
        let ctx = TestContext(suite: "ui")
        selfCheck(into: ctx)
        return ctx.failedCount == 0
    }

    nonisolated static func selfCheck(into ctx: TestContext) {
        let s = CGSize(width: 100, height: 24)
        let one = arrange(sizes: [s, s, s], spacing: 10, lineSpacing: 6, maxWidth: 1000)
        let two = arrange(sizes: [s, s, s], spacing: 10, lineSpacing: 6, maxWidth: 215)
        ctx.expect(one.size == CGSize(width: 320, height: 24), "HintFlowLayout 单行理想宽")
        ctx.expect(two.size == CGSize(width: 210, height: 54) && two.origins[2] == CGPoint(x: 55, y: 30),
                   "HintFlowLayout 超宽换行居中")
    }

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let sizes = subviews.map { $0.sizeThatFits(.unspecified) }
        return Self.arrange(sizes: sizes, spacing: spacing, lineSpacing: lineSpacing, maxWidth: maxWidth).size
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        let sizes = subviews.map { $0.sizeThatFits(.unspecified) }
        let r = Self.arrange(sizes: sizes, spacing: spacing, lineSpacing: lineSpacing, maxWidth: maxWidth)
        for (i, sv) in subviews.enumerated() {
            sv.place(at: CGPoint(x: bounds.minX + r.origins[i].x, y: bounds.minY + r.origins[i].y),
                     proposal: ProposedViewSize(sizes[i]))
        }
    }
}

// MARK: - 视图

/// 持久根视图：观察 OverlayUIState，选中变化在既有视图树内做连续动画；
/// 入退场也由 kind 驱动（打开=spring 弹入，关闭=缩放淡出），视图树跨次打开不重建。
private struct OverlayRootView: View {
    @ObservedObject var state: OverlayUIState
    let onDismiss: () -> Void

    private var visible: Bool { state.kind != nil }

    var body: some View {
        ZStack {
            // 轻度压暗背景（主机浮层惯例）：突出浮层层级，点空白关闭
            Color.black.opacity(visible ? 0.18 : 0)
                .ignoresSafeArea()
                .contentShape(Rectangle())
                .onTapGesture { onDismiss() }
            Group {
                switch state.kind {
                case .windowPicker:
                    WindowPickerView(entries: state.pickerEntries,
                                     selected: state.pickerIndex,
                                     currentAppOnly: state.pickerCurrentAppOnly,
                                     frontAppName: state.frontAppName)
                case .systemMenu:
                    SystemMenuView(selected: state.menuIndex, confirming: state.menuConfirming)
                case .appWheel:
                    AppWheelView(apps: state.wheelEntries, selected: state.wheelIndex)
                default:
                    EmptyView()
                }
            }
            .scaleEffect(visible ? 1 : 0.96)
            .opacity(visible ? 1 : 0)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}

/// 窗口选择器：横向卡片（App 图标 + 窗口标题），系统蓝描边高亮所选。
private struct WindowPickerView: View {
    let entries: [WindowSwitcher.PickerEntry]
    let selected: Int
    let currentAppOnly: Bool
    let frontAppName: String?

    var body: some View {
        VStack(spacing: 12) {
            HStack(spacing: 8) {
                Image(systemName: "macwindow.on.rectangle")
                Text(currentAppOnly ? "窗口 · \(frontAppName ?? "当前 App")"
                                    : "窗口 · 所有 App · 全部桌面")
                    .font(.headline)
                Spacer()
            }
            if entries.isEmpty {
                Text(currentAppOnly ? "当前 App 没有可见窗口，按菜单键查看所有 App"
                                    : "没有可见窗口")
                    .font(.callout).foregroundStyle(.secondary)
                    .padding(.vertical, 30)
            } else {
                ScrollViewReader { proxy in
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: 16) {
                            ForEach(Array(entries.enumerated()), id: \.offset) { index, entry in
                                card(entry, isSelected: index == selected).id(index)
                            }
                        }
                        .padding(.horizontal, 4)
                        .padding(.vertical, 6)
                    }
                    // 面板随卡片数收缩（原型 .ovl 按内容定宽），上限 1000
                    .frame(width: Self.stripWidth(count: entries.count))
                    .onAppear { proxy.scrollTo(selected, anchor: .center) }
                    .onChange(of: selected) { _, value in
                        withAnimation(Motion.select) {
                            proxy.scrollTo(value, anchor: .center)
                        }
                    }
                    // 两侧渐隐：截断的卡片以淡出收边，暗示可继续滚动
                    .mask(
                        HStack(spacing: 0) {
                            LinearGradient(colors: [.clear, .black],
                                           startPoint: .leading, endPoint: .trailing)
                                .frame(width: 64)
                            Rectangle()
                            LinearGradient(colors: [.black, .clear],
                                           startPoint: .leading, endPoint: .trailing)
                                .frame(width: 64)
                        }
                    )
                }
            }
        }
        .fixedSize(horizontal: true, vertical: false)
        .padding(Spacing.sheetPadding)
        .glassSurface(.overlay, in: RoundedRectangle(cornerRadius: Radius.overlay))
        .overlay(RoundedRectangle(cornerRadius: Radius.overlay)
            .stroke(Color(nsColor: .separatorColor), lineWidth: 1))
        .shadow(radius: 24, y: 8)
    }

    /// 卡片 176（156 + 内边距 20）、间距 16、两侧 4；放大选中卡留 12 余量。
    static func stripWidth(count: Int) -> CGFloat {
        let n = CGFloat(max(count, 1))
        return min(n * 176 + (n - 1) * 16 + 8 + 12, 1000 - Spacing.sheetPadding * 2)
    }

    private func card(_ entry: WindowSwitcher.PickerEntry, isSelected: Bool) -> some View {
        VStack(spacing: 8) {
            appIcon(entry.bundleID)
                .frame(width: 60, height: 60)
            Text(entry.appName)
                .font(.callout)
                .lineLimit(1)
                .multilineTextAlignment(.center)
                .frame(width: 156)
            // 副标题 = 真实窗口标题（无标题时给状态说明），不再重复 App 名
            Text(WindowSwitcher.subtitle(for: entry.window, appName: entry.appName))
                .font(.caption)
                .foregroundStyle(.secondary)
                .lineLimit(2)
                .multilineTextAlignment(.center)
                .frame(width: 156)
        }
        .padding(10)
        .cardBackground(in: RoundedRectangle(cornerRadius: Radius.hud))
        .opacity(isSelected ? 1 : 0.85)
        .overlay(RoundedRectangle(cornerRadius: Radius.hud)
            .stroke(isSelected ? Color.accentColor : .clear, lineWidth: 2.5))
        .shadow(color: isSelected ? Color.accentColor.opacity(0.5) : .clear, radius: 6)
        .scaleEffect(isSelected ? 1.06 : 1)
    }

    @ViewBuilder private func appIcon(_ bundleID: String?) -> some View {
        if let bundleID,
           let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: bundleID) {
            Image(nsImage: NSWorkspace.shared.icon(forFile: url.path)).resizable()
        } else {
            Image(systemName: "app.dashed").font(.title).foregroundStyle(.secondary)
        }
    }
}

/// 系统功能菜单：3 列网格，方向键选择、OK 执行；危险项标红且 OK 按住填充确认。
private struct SystemMenuView: View {
    let selected: Int
    var confirming = false

    var body: some View {
        VStack(spacing: 12) {
            // 操作提示只保留屏底 HintBar 一份（权威），头部不再重复
            HStack(spacing: 8) {
                Image(systemName: "square.grid.3x3")
                Text("系统功能").font(.headline)
                Spacer()
            }
            let normal = SystemMenuCatalog.items.enumerated().filter { !$0.element.dangerous }
            let dangerous = SystemMenuCatalog.items.enumerated().filter { $0.element.dangerous }
            let columns = Array(repeating: GridItem(.fixed(180), spacing: 12),
                                count: SystemMenuCatalog.columns)
            LazyVGrid(columns: columns, spacing: 12) {
                ForEach(normal, id: \.offset) { index, item in
                    tile(item, index: index)
                }
            }
            Divider().padding(.vertical, 2)
            HStack(spacing: 12) {
                ForEach(dangerous, id: \.offset) { index, item in
                    tile(item, index: index)
                }
            }
        }
        .fixedSize(horizontal: true, vertical: false)
        .padding(.vertical, 16)
        .padding(.horizontal, 18)
        .glassSurface(.overlay, in: RoundedRectangle(cornerRadius: Radius.overlay))
        .overlay(RoundedRectangle(cornerRadius: Radius.overlay)
            .stroke(Color(nsColor: .separatorColor), lineWidth: 1))
        .shadow(radius: 24, y: 8)
    }

    @ViewBuilder
    private func tile(_ item: SystemMenuItem, index: Int) -> some View {
        let isSelected = index == selected
        VStack(spacing: 6) {
            Image(systemName: item.symbol).font(.system(size: 24))
            Text(item.title).font(.system(size: 12.5))
            if item.dangerous {
                Text("按住 OK 确认").font(.system(size: 10.5)).foregroundStyle(.secondary)
            }
        }
        .foregroundStyle(item.dangerous ? Color.red : Color.primary)
        .frame(width: 180, height: 96)
        .cardBackground(in: RoundedRectangle(cornerRadius: Radius.hud))
        .opacity(isSelected ? 1 : 0.85)
        .overlay(RoundedRectangle(cornerRadius: Radius.hud)
            .stroke(isSelected ? (item.dangerous ? Color.red : Color.accentColor) : .clear, lineWidth: 2.5))
        .overlay(alignment: .topTrailing) {
            if isSelected, confirming {
                ConfirmRingView(duration: SystemMenuCatalog.confirmHoldSeconds)
                    .padding(5)
            }
        }
        .shadow(color: isSelected ? (item.dangerous ? Color.red : Color.accentColor).opacity(0.4) : .clear,
                radius: 6)
        .scaleEffect(isSelected ? 1.06 : 1)
    }
}

/// hold-to-confirm 填充环：出现后在 duration 内线性填满（执行时机由 OverlayCenter 计时器掌握）。
private struct ConfirmRingView: View {
    let duration: TimeInterval
    @State private var progress: Double = 0

    var body: some View {
        ZStack {
            Circle().stroke(Color.red.opacity(0.25), lineWidth: 3)
            Circle()
                .trim(from: 0, to: progress)
                .stroke(Color.red, style: StrokeStyle(lineWidth: 3, lineCap: .round))
                .rotationEffect(.degrees(-90))
        }
        .frame(width: 24, height: 24)
        .onAppear { withAnimation(.linear(duration: duration)) { progress = 1 } }
    }
}

/// App 轮盘（停留式）：图标沿圆环排布，中心显示选中 App 名与操作提示。
struct AppWheelView: View {
    struct Entry {
        let name: String
        let bundleID: String?
    }
    let apps: [Entry]
    let selected: Int

    private let radius: CGFloat = 140

    var body: some View {
        VStack(spacing: 10) {
            if apps.isEmpty {
                VStack(spacing: 8) {
                    Image(systemName: "circle.dashed").font(.system(size: 28)).foregroundStyle(.secondary)
                    Text("暂无最近使用的 App").font(.callout)
                    Text("切换过几个 App 后再试；3 秒后自动关闭").font(.caption).foregroundStyle(.secondary)
                }
                .padding(.vertical, 30)
            } else {
                wheel
            }
            Text("3 秒无操作自动关闭")
                .font(.callout).foregroundStyle(.secondary)
        }
        .padding(Spacing.sheetPadding)
        .glassSurface(.overlay, in: RoundedRectangle(cornerRadius: Radius.overlay))
        .overlay(RoundedRectangle(cornerRadius: Radius.overlay)
            .stroke(Color(nsColor: .separatorColor), lineWidth: 1))
        .shadow(radius: 24, y: 8)
    }

    private var wheel: some View {
        ZStack {
            Circle()
                .stroke(Color(nsColor: .separatorColor), lineWidth: 1)
                .frame(width: radius * 2, height: radius * 2)
            wheelCenter
            wheelIcons
        }
        .frame(width: radius * 2 + 104, height: radius * 2 + 104)
    }

    private var wheelIcons: some View {
        ForEach(apps.indices, id: \.self) { index in
            let angle = Double(index) / Double(apps.count) * 2 * .pi - .pi / 2
            WheelIcon(
                entry: apps[index],
                isSelected: index == selected,
                x: radius * CGFloat(cos(angle)),
                y: radius * CGFloat(sin(angle))
            )
        }
    }

    private var wheelCenter: some View {
        VStack(spacing: 3) {
            Text(apps.indices.contains(selected) ? apps[selected].name : "")
                .font(.title3.weight(.semibold))
                .lineLimit(1)
                .frame(maxWidth: radius * 1.3)
            Text(selected == 0 ? "当前前台" : "最近使用")
                .font(.callout).foregroundStyle(.secondary)
            HStack(spacing: 3) {
                Image(systemName: "xmark.circle.fill")
                Text("返回取消")
            }
            .font(.caption)
            .foregroundStyle(.secondary)
            .padding(.top, 3)
        }
    }

}

private struct WheelIcon: View {
    let entry: AppWheelView.Entry
    let isSelected: Bool
    let x: CGFloat
    let y: CGFloat

    var body: some View {
        VStack(spacing: 4) {
            Group {
                if let bundleID = entry.bundleID,
                   let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: bundleID) {
                    Image(nsImage: NSWorkspace.shared.icon(forFile: url.path)).resizable()
                } else {
                    Image(systemName: "app.dashed").font(.title).foregroundStyle(.secondary)
                }
            }
            .frame(width: isSelected ? 78 : 58, height: isSelected ? 78 : 58)
            .background(Circle().fill(Color(nsColor: .controlBackgroundColor))
                .padding(-7)
                .shadow(color: isSelected ? Color.accentColor.opacity(0.5) : .clear, radius: 6))
            .overlay(Circle()
                .stroke(isSelected ? Color.accentColor : .clear, lineWidth: 2.5)
                .padding(-7))
        }
        .animation(Motion.select, value: isSelected)
        .offset(x: x, y: y)
    }
}

/// App 控制模式角落 HUD：列出模式内键位含义（非捕获，可点穿）。
private struct ControlModeHUDView: View {
    let appName: String
    let rows: [(String, String)]

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 6) {
                Image(systemName: "dot.radiowaves.left.and.right")
                    .foregroundStyle(Color.accentColor)
                Text("App 控制模式 · \(appName)")
                    .font(.callout.weight(.semibold))
            }
            Divider()
            ForEach(Array(rows.enumerated()), id: \.offset) { _, row in
                HStack(spacing: 8) {
                    Text(row.0)
                        .font(.caption2.weight(.bold))
                        .frame(width: 38, height: 18)
                        .background(Color.accentColor.opacity(0.15),
                                    in: RoundedRectangle(cornerRadius: Radius.small))
                    // 全文显示：HUD 按最长一行自动加宽（最窄 240），不省略
                    Text(row.1).font(.caption).noWrap().fixedSize()
                }
            }
        }
        .padding(12)
        .frame(minWidth: 240, alignment: .leading)
        .fixedSize()
        .glassSurface(.overlay, in: RoundedRectangle(cornerRadius: Radius.hud))
        .overlay(RoundedRectangle(cornerRadius: Radius.hud)
            .stroke(Color(nsColor: .separatorColor), lineWidth: 1))
    }
}
