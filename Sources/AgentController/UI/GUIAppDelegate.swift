import AppKit
import Combine
import SwiftUI

/// 台前调度下点击菜单栏应用图标时防止 Accessory 设置窗掉入下层的纯判定策略（可单测）。
enum MenuBarWindowPinPolicy {
    /// 略高于普通应用窗口（.normal = 0）且严格低于所有悬浮面板/菜单栏弹窗（.floating = 3 / .statusBar = 25 / .popUpMenu = 101）。
    static let pinnedWindowLevel = NSWindow.Level(rawValue: NSWindow.Level.normal.rawValue + 1)

    struct HitWindowInfo: Equatable, Sendable {
        let layer: Int
        let bundleID: String?
        let pid: pid_t
    }

    /// 判定 Cocoa 屏幕坐标点是否落在任一显示器的顶部菜单栏区域。
    static func isPointInMenuBar(_ point: CGPoint, screens: [ScreenBox]) -> Bool {
        for s in screens {
            let barHeight = max(24, s.frame.maxY - s.visibleFrame.maxY)
            let minY = s.frame.maxY - barHeight
            if point.x >= s.frame.minX && point.x <= s.frame.maxX
                && point.y >= minY && point.y <= s.frame.maxY {
                return true
            }
        }
        return false
    }

    /// 点击菜单栏图标时，设置窗是否应临时置顶到 normal + 1 防止台前调度将背后常规应用拉到上层遮盖。
    static func shouldPinOnMenuBarClick(windowVisible: Bool,
                                        windowMiniaturized: Bool,
                                        isActiveOrKey: Bool,
                                        alreadyPinned: Bool) -> Bool {
        windowVisible && !windowMiniaturized && (isActiveOrKey || alreadyPinned)
    }

    /// 设置窗已因点击菜单栏临时置顶时，收到外部鼠标点击后是否保持置顶：
    /// 仍点击菜单栏、设置窗自身或第三方菜单栏弹窗（layer > 0 且非 Dock/WindowManager）时保持；
    /// 点击普通应用窗口、桌面、Dock 或台前调度侧栏缩略图时立即撤销置顶。
    static func shouldStayPinnedOnExternalClick(point: CGPoint,
                                                settingsFrame: CGRect,
                                                screens: [ScreenBox],
                                                topmostWindow: HitWindowInfo?,
                                                selfPid: pid_t) -> Bool {
        if isPointInMenuBar(point, screens: screens) { return true }
        if settingsFrame.contains(point) { return true }
        guard let top = topmostWindow else { return false }
        if top.pid == selfPid { return true }
        if top.bundleID == "com.apple.dock" || top.bundleID == "com.apple.WindowManager" {
            return false
        }
        return top.layer > NSWindow.Level.normal.rawValue
    }
}

/// GUI 模式的应用委托：服务生命周期 + 双形态窗口（DESIGN §6.1）+ 状态反馈三件套。
/// --ui-preview：窗口照常，引擎不启动（开发验证专用）。
@MainActor
final class GUIAppDelegate: NSObject, NSApplicationDelegate, NSWindowDelegate {

    private let uiPreview: Bool
    private var services: AppServices?
    private var model: AppModel!
    private var window: NSWindow?
    private var settingsAssembly: SettingsWindowAssembly?
    private var statusController: StatusItemController?
    private var badgeController: FloatingBadgeController?
    private var overlayCenter: OverlayCenter?
    /// SIGTERM 清理通道（kill / launchd 停止不会走 applicationWillTerminate）。
    private var sigtermSource: DispatchSourceSignal?
    private var cancellables: Set<AnyCancellable> = []
    /// 台前调度下点击菜单栏图标时的设置窗防下沉状态。
    private var pinnedByMenuBarClick = false
    private var lastMenuBarClickAt = Date.distantPast
    private var lastSettingsResignAt = Date.distantPast
    private var underlyingRegularPid: pid_t?
    private var settingsClickMonitor: Any?
    private var workspaceActivateObserver: NSObjectProtocol?

    /// 首次关窗说明文案按 hideDockIcon 动态分支：不在 Dock 常驻时严禁误导用户去 Dock 找图标。
    nonisolated static func closeNoticeMessage(hideDockIcon: Bool) -> (title: String, body: String) {
        if hideDockIcon {
            return (
                title: "AgentController 常驻菜单栏，继续工作",
                body: """
                关闭窗口不会退出：AgentController 会在顶部菜单栏继续响应遥控器。
                · 想再打开设置：点击顶部菜单栏遥控器图标 →「打开设置…」。
                · 想真正退出：菜单栏图标 →「退出 AgentController」（退出时自动恢复真实键盘）。
                · 卸载前请务必先退出，否则按键中转可能残留、影响真实键盘。
                """
            )
        }
        return (
            title: "AgentController 常驻 Dock 与菜单栏，继续工作",
            body: """
            关闭窗口不会退出：AgentController 会保留在 Dock 和菜单栏，继续控制遥控器。
            · 想再打开设置：点 Dock 中的 AgentController，或点菜单栏遥控器图标。
            · 想真正退出：菜单栏图标 →「退出 AgentController」（退出时自动恢复真实键盘）。
            · 卸载前请务必先退出，否则按键中转可能残留、影响真实键盘。
            """
        )
    }

    init(uiPreview: Bool) {
        self.uiPreview = uiPreview
        super.init()
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        Prefs.registerDefaults()
        if let appIcon = BrandAppIcons.appIconImage() {
            NSApp.applicationIconImage = appIcon
        }
        configureMainMenu()

        var opts = AppServices.Options()
        opts.keys = true
        opts.perAppVoiceRouting = true
        let levelSink = LevelMeterSink()
        opts.levelSink = levelSink
        let services = AppServices(options: opts)
        self.services = services

        model = AppModel(services: services)
        applyDockPolicy()
        model.$hideDockIcon
            .dropFirst()
            .removeDuplicates()
            .receive(on: DispatchQueue.main)
            .sink { [weak self] _ in self?.applyDockPolicy() }
            .store(in: &cancellables)

        // M5 v2 浮层体系：窗口选择器 / 系统功能菜单 / 教程浮层（捕获式）+ 控制模式 HUD。
        let center = OverlayCenter(model: model, services: services)
        overlayCenter = center
        center.onOpenSettings = { [weak self] in self?.showWindow() }
        ActionRunner.onOverlay = { name in
            // ActionRunner 已切主线程投递
            MainActor.assumeIsolated { center.open(name) }
        }

        // 服务事件 → 主线程 → AppModel（启动前可挂的通道先挂好）
        wireCallbacks(services: services, levelSink: levelSink)

        // 状态三件套
        statusController = StatusItemController(model: model)
        statusController?.onBeforeMenuBarInteraction = { [weak self] in
            self?.pinSettingsWindowForMenuBarInteraction()
        }
        statusController?.onOpenWindow = { [weak self] in self?.showWindow() }
        statusController?.onOpenActiveSceneMapping = { [weak self] in
            self?.showWindow(selecting: .mapping, scope: .activeScene)
        }
        statusController?.onQuit = { NSApp.terminate(nil) }
        badgeController = FloatingBadgeController(model: model, statusController: statusController)

        if uiPreview {
            log("UI 预览模式：引擎不启动")
        } else {
            model.applyVoiceMode()   // 语音模式偏好落到服务开关
            services.start()
            // 必须在 services.start() 之后同步接线：此前在 start() 前用 DispatchQueue.main.async 延后挂钩，
            // 而 start() 内 KeyRemapper.cleanResidualMapping() 调用 Process.waitUntilExit() 会泵动主 RunLoop，
            // 导致异步闭包在 keyMapper 构建前提前执行并静默 return，造成层切换（短按 TV）与按键图示高亮全部失效。
            wireKeyMapperCallbacks(services: services)
        }

        installSigtermHandler()
        showWindow()
    }

    /// SIGTERM 默认动作直接终止进程，applicationWillTerminate 不会执行：hidutil 中转映射、
    /// 按住的语音触发键与默认麦克风切换都会残留。这里接管 SIGTERM，同步清理后退出
    ///（不走 NSApp.terminate，避免退出确认弹窗挡住外部的停止请求）。
    private func installSigtermHandler() {
        signal(SIGTERM, SIG_IGN)
        let source = DispatchSource.makeSignalSource(signal: SIGTERM, queue: .main)
        source.setEventHandler { [weak self] in
            MainActor.assumeIsolated {
                log("收到 SIGTERM，清理后退出…")
                self?.services?.stop()
                exit(0)
            }
        }
        source.resume()
        sigtermSource = source
    }

    /// 纯代码创建 NSApplication 时系统不会自动生成主菜单；显式补齐标准快捷键，
    /// 否则菜单栏里的 App 菜单为空，⌘Q/⌘H/⌘W 都不会生效。
    private func configureMainMenu() {
        let mainMenu = NSMenu()

        let appRoot = NSMenuItem()
        let appMenu = NSMenu(title: "AgentController")
        let about = NSMenuItem(title: "关于 AgentController",
                               action: #selector(NSApplication.orderFrontStandardAboutPanel(_:)),
                               keyEquivalent: "")
        about.target = NSApp
        appMenu.addItem(about)
        appMenu.addItem(.separator())

        let hide = NSMenuItem(title: "隐藏 AgentController",
                              action: #selector(NSApplication.hide(_:)),
                              keyEquivalent: "h")
        hide.target = NSApp
        appMenu.addItem(hide)
        appMenu.addItem(.separator())

        let quit = NSMenuItem(title: "退出 AgentController",
                              action: #selector(NSApplication.terminate(_:)),
                              keyEquivalent: "q")
        quit.target = NSApp
        appMenu.addItem(quit)
        appRoot.submenu = appMenu
        mainMenu.addItem(appRoot)

        // 「显示」菜单：隐藏 / 显示边栏（⌃⌘S），标题随状态切换，仅设置窗为 key window 时可用。
        let viewRoot = NSMenuItem()
        let viewMenu = NSMenu(title: "显示")
        let toggleSidebar = NSMenuItem(title: SidebarToggle.menuTitle(hidden: false),
                                       action: #selector(toggleSidebarFromMenu(_:)),
                                       keyEquivalent: "s")
        toggleSidebar.keyEquivalentModifierMask = [.control, .command]
        toggleSidebar.target = self
        viewMenu.addItem(toggleSidebar)
        viewRoot.submenu = viewMenu
        mainMenu.addItem(viewRoot)

        let windowRoot = NSMenuItem()
        let windowMenu = NSMenu(title: "窗口")
        let close = NSMenuItem(title: "关闭窗口",
                               action: #selector(NSWindow.performClose(_:)),
                               keyEquivalent: "w")
        windowMenu.addItem(close)
        let minimize = NSMenuItem(title: "最小化",
                                  action: #selector(NSWindow.performMiniaturize(_:)),
                                  keyEquivalent: "m")
        windowMenu.addItem(minimize)
        windowRoot.submenu = windowMenu
        mainMenu.addItem(windowRoot)
        NSApp.windowsMenu = windowMenu

        NSApp.mainMenu = mainMenu
    }

    func applicationWillTerminate(_ notification: Notification) {
        // 退出前清理：恢复 hidutil 中转、断开语音链路（AppServices.stop 幂等）。
        removeSettingsMenuBarGuard()
        services?.stop()
    }

    func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
        // 退出确认（可在通用页关闭）：仅在引擎真的在跑时提示。
        guard model.exitConfirm, let services, services.started, !uiPreview else { return .terminateNow }
        let alert = NSAlert()
        alert.messageText = "退出 AgentController？"
        alert.informativeText = "退出后遥控器将不再控制这台 Mac，按键中转会恢复，真实键盘不受影响。"
        alert.addButton(withTitle: "退出")
        alert.addButton(withTitle: "取消")
        return alert.runModal() == .alertFirstButtonReturn ? .terminateNow : .terminateCancel
    }

    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        showWindow()
        return true
    }

    // MARK: Dock 常驻策略与窗口双形态

    func applyDockPolicy() {
        guard let model else { return }
        let target: NSApplication.ActivationPolicy = model.hideDockIcon ? .accessory : .regular
        let wasVisible = window?.isVisible == true
        NSApp.setActivationPolicy(target)
        // macOS 从 .regular 切向 .accessory 时可能把现有设置窗藏到后台，立即拉回前景保持连续操作。
        if target == .accessory && wasVisible {
            DispatchQueue.main.async { [weak self] in
                self?.window?.makeKeyAndOrderFront(nil)
                NSApp.activate(ignoringOtherApps: true)
            }
        }
    }

    func showWindow(selecting page: SidebarItem? = nil, scope: MappingViewScope? = nil) {
        if window == nil {
            // NSSplitViewController 外壳：macOS 26 起侧栏为系统浮动液态玻璃（SettingsWindow.swift）
            let assembly = SettingsWindowAssembly(model: model!, size: Self.initialWindowSize())
            let w = assembly.window
            w.center()
            w.delegate = self
            settingsAssembly = assembly
            window = w
        }
        if let scope {
            model.mappingViewScope = scope
        }
        if let page {
            settingsAssembly?.nav.page = page
        }
        unpinSettingsWindow()
        installSettingsMenuBarGuard()
        window?.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
    }

    // MARK: 台前调度下点击菜单栏应用图标防设置窗掉入下层

    private func currentScreenBoxes() -> [ScreenBox] {
        NSScreen.screens.map { ScreenBox(frame: $0.frame, visibleFrame: $0.visibleFrame) }
    }

    private func pinSettingsWindowForMenuBarInteraction() {
        guard let window else { return }
        let isActiveOrKey = NSApp.isActive || window.isKeyWindow
            || Date().timeIntervalSince(lastSettingsResignAt) < 0.35
        guard MenuBarWindowPinPolicy.shouldPinOnMenuBarClick(
            windowVisible: window.isVisible,
            windowMiniaturized: window.isMiniaturized,
            isActiveOrKey: isActiveOrKey,
            alreadyPinned: pinnedByMenuBarClick
        ) else { return }
        if !pinnedByMenuBarClick {
            let front = NSWorkspace.shared.frontmostApplication
            if let front, front.processIdentifier != getpid(), front.activationPolicy == .regular {
                underlyingRegularPid = front.processIdentifier
            } else {
                underlyingRegularPid = services?.keyMapper?.lastExternalApplication?.processIdentifier
            }
        }
        pinnedByMenuBarClick = true
        lastMenuBarClickAt = Date()
        if window.level != MenuBarWindowPinPolicy.pinnedWindowLevel {
            window.level = MenuBarWindowPinPolicy.pinnedWindowLevel
        }
        window.orderFrontRegardless()
    }

    private func unpinSettingsWindow() {
        pinnedByMenuBarClick = false
        underlyingRegularPid = nil
        if let window, window.level != .normal {
            window.level = .normal
        }
    }

    private func installSettingsMenuBarGuard() {
        if settingsClickMonitor == nil {
            settingsClickMonitor = NSEvent.addGlobalMonitorForEvents(
                matching: [.leftMouseDown, .rightMouseDown]
            ) { [weak self] _ in
                MainActor.assumeIsolated {
                    self?.handleExternalMouseDown(at: NSEvent.mouseLocation)
                }
            }
        }
        if workspaceActivateObserver == nil {
            workspaceActivateObserver = NSWorkspace.shared.notificationCenter.addObserver(
                forName: NSWorkspace.didActivateApplicationNotification,
                object: nil,
                queue: .main
            ) { [weak self] note in
                let activated = note.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication
                let pid = activated?.processIdentifier
                let isRegular = activated?.activationPolicy == .regular
                MainActor.assumeIsolated {
                    self?.handleWorkspaceAppActivated(pid: pid, isRegular: isRegular)
                }
            }
        }
    }

    private func removeSettingsMenuBarGuard() {
        if let monitor = settingsClickMonitor {
            NSEvent.removeMonitor(monitor)
            settingsClickMonitor = nil
        }
        if let observer = workspaceActivateObserver {
            NSWorkspace.shared.notificationCenter.removeObserver(observer)
            workspaceActivateObserver = nil
        }
    }

    private func handleExternalMouseDown(at point: CGPoint) {
        guard let window, window.isVisible, !window.isMiniaturized else { return }
        let screens = currentScreenBoxes()
        if MenuBarWindowPinPolicy.isPointInMenuBar(point, screens: screens) {
            pinSettingsWindowForMenuBarInteraction()
            return
        }
        guard pinnedByMenuBarClick else { return }
        let top = topmostWindowInfo(atCocoaPoint: point)
        if !MenuBarWindowPinPolicy.shouldStayPinnedOnExternalClick(
            point: point,
            settingsFrame: window.frame,
            screens: screens,
            topmostWindow: top,
            selfPid: getpid()
        ) {
            unpinSettingsWindow()
        }
    }

    private func handleWorkspaceAppActivated(pid: pid_t?, isRegular: Bool) {
        guard pinnedByMenuBarClick, let pid, pid != getpid(), isRegular else { return }
        // 点击第三方菜单栏图标瞬间台前调度会自动把背后常规应用拉回，短暂保护期内保留置顶；
        // 若用户随后主动 Cmd+Tab 切到其他常规应用，则立即释放置顶以免挡住新应用。
        let withinMenuBarSettle = Date().timeIntervalSince(lastMenuBarClickAt) < 0.45
        if !withinMenuBarSettle && pid != underlyingRegularPid {
            unpinSettingsWindow()
        }
    }

    private func topmostWindowInfo(atCocoaPoint point: CGPoint) -> MenuBarWindowPinPolicy.HitWindowInfo? {
        let primaryHeight = NSScreen.screens.first(where: { $0.frame.origin == .zero })?.frame.height
            ?? NSScreen.main?.frame.height ?? 0
        let quartzPoint = CGPoint(x: point.x, y: primaryHeight - point.y)
        guard let list = CGWindowListCopyWindowInfo([.optionOnScreenOnly], kCGNullWindowID) as? [[String: Any]] else {
            return nil
        }
        let cursorLayer = Int(CGWindowLevelForKey(.cursorWindow))
        for d in list {
            guard let boundsDict = d[kCGWindowBounds as String] as? [String: Any],
                  let bounds = CGRect(dictionaryRepresentation: boundsDict as CFDictionary),
                  bounds.width > 1, bounds.height > 1,
                  bounds.contains(quartzPoint),
                  let layer = d[kCGWindowLayer as String] as? Int, layer < cursorLayer,
                  let alpha = d[kCGWindowAlpha as String] as? Double, alpha > 0.01,
                  let pid = d[kCGWindowOwnerPID as String] as? pid_t else { continue }
            // 跳过本应用自身的点穿型浮层（如顶部灵动岛/屏底提示条），避免误判为拦截了下方普通应用点击。
            if pid == getpid(),
               let wid = d[kCGWindowNumber as String] as? Int,
               let ownWin = NSApp.windows.first(where: { $0.windowNumber == wid }),
               ownWin.ignoresMouseEvents {
                continue
            }
            let bundleID = NSRunningApplication(processIdentifier: pid)?.bundleIdentifier
            return MenuBarWindowPinPolicy.HitWindowInfo(layer: layer, bundleID: bundleID, pid: pid)
        }
        return nil
    }

    func applicationWillResignActive(_ notification: Notification) {
        guard let window, window.isVisible, !window.isMiniaturized else { return }
        lastSettingsResignAt = Date()
        if MenuBarWindowPinPolicy.isPointInMenuBar(NSEvent.mouseLocation, screens: currentScreenBoxes()) {
            pinSettingsWindowForMenuBarInteraction()
        }
    }

    func windowDidBecomeKey(_ notification: Notification) {
        unpinSettingsWindow()
    }

    func windowDidResignKey(_ notification: Notification) {
        guard let window, window.isVisible, !window.isMiniaturized else { return }
        lastSettingsResignAt = Date()
        if MenuBarWindowPinPolicy.isPointInMenuBar(NSEvent.mouseLocation, screens: currentScreenBoxes()) {
            pinSettingsWindowForMenuBarInteraction()
        }
    }

    func windowWillMiniaturize(_ notification: Notification) {
        unpinSettingsWindow()
    }

    /// 默认采用宽版布局：原型宽版窗 1120×700；屏幕放不下时宽度贴满可见区（不再额外留边，
    /// 以免掉到窄版断点以下），高度留 40 边距；均不小于最小尺寸。
    static func initialWindowSize() -> CGSize {
        let target = SettingsWindowLayout.defaultSize
        guard let visible = NSScreen.main?.visibleFrame.size else { return target }
        let minS = SettingsWindowLayout.minSize
        return CGSize(width: max(minS.width, min(target.width, visible.width)),
                      height: max(minS.height, min(target.height, visible.height - 40)))
    }

    func windowShouldClose(_ sender: NSWindow) -> Bool {
        // 首次关窗说明「关窗 ≠ 退出」（N-10/25/27 心智坑）：一次性面板 + 不再提示
        let d = UserDefaults.standard
        if !d.bool(forKey: Prefs.closeNoticeAcknowledged) {
            let notice = Self.closeNoticeMessage(hideDockIcon: model.hideDockIcon)
            let alert = NSAlert()
            alert.messageText = notice.title
            alert.informativeText = notice.body
            alert.showsSuppressionButton = true
            alert.suppressionButton?.title = "不再提示"
            alert.addButton(withTitle: "知道了")
            alert.runModal()
            if alert.suppressionButton?.state == .on {
                d.set(true, forKey: Prefs.closeNoticeAcknowledged)
            }
        }
        return true
    }

    func windowWillClose(_ notification: Notification) {
        // 关窗不退出：Dock/菜单栏入口保留，服务照跑；同步收起全屏 3D 预览，避免隐藏窗口残留。
        unpinSettingsWindow()
        removeSettingsMenuBarGuard()
        settingsAssembly?.nav.showFullscreen3D = false
    }

    // MARK: 服务事件接线

    private func wireCallbacks(services: AppServices, levelSink: LevelMeterSink) {
        let healthConnection = services.voiceApp.onConnection
        services.voiceApp.onConnection = { [weak self] ok, name in
            healthConnection?(ok, name)
            DispatchQueue.main.async {
                self?.model.noteConnection(ok, name: name)
                self?.overlayCenter?.noteSecureInput(self?.model.secureInputActive ?? false)
            }
        }
        services.voiceApp.onVoiceActive = { [weak self] active in
            DispatchQueue.main.async { self?.model.noteVoice(active) }
        }
        services.bridge.onBatteryLevel = { [weak self] pct in
            DispatchQueue.main.async { self?.model.noteBattery(pct) }
        }
        levelSink.onLevel = { [weak self] rms in
            DispatchQueue.main.async { self?.model.noteLevel(rms) }
        }
        services.health.onChange = { [weak self, weak services] _ in
            // 红点/故障横幅只表示「按键通道异常」，不是任意健康降级（见 isKeyChannelFault）
            let fault = services.map { HealthMonitor.isKeyChannelFault($0.health.sourcesSnapshot) } ?? false
            DispatchQueue.main.async {
                self?.model.degraded = fault
            }
        }
        services.onRemoteSuspendChanged = { [weak self] suspended in
            DispatchQueue.main.async {
                self?.model.noteRemoteSuspended(suspended)
                self?.overlayCenter?.noteSecureInput(self?.model.secureInputActive ?? false)
            }
        }
        services.onRemoteDetected = { [weak self] detected in
            DispatchQueue.main.async {
                self?.model.noteDetectedRemote(detected)
            }
        }
        services.onHIDDisconnected = { [weak self] in
            DispatchQueue.main.async {
                self?.model.noteHIDDisconnected()
            }
        }
        services.onDISDisplayModel = { [weak self] disModel in
            DispatchQueue.main.async {
                self?.model.noteDetectedModelOnly(disModel)
            }
        }
        services.onSecureInputChanged = { [weak self] active in
            DispatchQueue.main.async {
                self?.model.noteSecureInput(active)
                self?.overlayCenter?.noteSecureInput(active)
            }
        }
        model.onShowHintBarChanged = { [weak self] _ in
            self?.overlayCenter?.refreshIdleHintBar()
        }
        services.onActiveSceneChanged = { [weak self] scene in
            DispatchQueue.main.async {
                self?.model.noteActiveScene(scene)
                self?.overlayCenter?.noteActiveScene(scene)
            }
        }
        // show_ui 事件（第二实例经 events.sock 请求弹设置窗口）：在 services.start() 前一次性接线，消除并发竞态。
        services.onShowUI = { [weak self] in
            DispatchQueue.main.async { self?.showWindow() }
        }
    }

    /// 同步挂接 KeyMapper / MappingEngine / IOHIDOnlyFilter 回调（必须在 services.start() 之后调用）。
    private func wireKeyMapperCallbacks(services: AppServices) {
        guard let km = services.keyMapper, let filter = services.hidFilter else { return }
        // 若启动首刻前台为复合宿主且仍在等待首轮探测定型，交由 onActiveSceneChanged 定型后一次性推送，避免抢发宿主气泡。
        if km.currentProbePhase == .settled {
            model.noteActiveScene(km.activeScene)
        }
        km.engine.onLayerStateChanged = { [weak self] state in
            DispatchQueue.main.async {
                self?.model.noteLayerState(state)
                self?.overlayCenter?.noteLayerState(state)
            }
        }
        // 全局逃生键（长按菜单 1.5s）：引擎已自清层态与捕获态，主线程回调；
        // UI 侧同步收掉全部浮层/HUD（角标随 onLayerChanged 归零自动消失）。
        km.engine.onEscapeHatch = { [weak self] in
            MainActor.assumeIsolated { self?.overlayCenter?.escapeHatch() }
        }
        // 单模态互斥：切入层或鼠标模式时同步关闭活跃浮层。
        km.engine.onDismissOverlay = { [weak self] in
            MainActor.assumeIsolated { self?.overlayCenter?.close() }
        }
        // 安全取消：蓝牙断连、系统睡眠、遥控暂停等场景立即终止进行中的高危 3.0s 确认计时。
        km.engine.onCancelOverlayConfirm = { [weak self] in
            MainActor.assumeIsolated { self?.overlayCenter?.cancelActiveConfirmForSafety() }
        }
        km.onButtonEvent = { [weak self] ev in
            DispatchQueue.main.async { self?.model.noteButton(ev) }
        }
        // IOHID 原始通道：全部遥控键的「按下即亮」与识别按键都靠它。
        filter.onRawButton = { [weak self] ev in
            DispatchQueue.main.async { self?.model.noteButton(ev) }
        }
    }
}

// MARK: - 「显示」菜单

extension GUIAppDelegate: NSMenuItemValidation {
    @objc func toggleSidebarFromMenu(_ sender: Any?) {
        guard let model else { return }
        SidebarToggle.toggle(model)
    }

    func validateMenuItem(_ menuItem: NSMenuItem) -> Bool {
        if menuItem.action == #selector(toggleSidebarFromMenu(_:)) {
            guard let model else { return false }
            menuItem.title = SidebarToggle.menuTitle(hidden: model.sidebarHidden)
            return window?.isKeyWindow == true
        }
        return true
    }
}
