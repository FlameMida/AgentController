import AppKit
import QuartzCore
import SwiftUI
import Combine

// MARK: - 菜单栏图标（菜单栏优先形态的主入口）
//
// 左键点击 = SwiftUI 状态面板（NSPopover）；右键 / Option+左键 = 传统 NSMenu 兜底。
// 图标为模板图（单色随系统着色），6 态用着色/透明度/角标短名表达而不换整图；
// autosaveName 固定以保留排序；“显示菜单栏图标”偏好是可见性权威数据源。
// 用户 Cmd+拖走可在当前会话隐藏，但下次启动（或开关重开）会按偏好恢复，
// 避免旧 autosave 的 false 让图标永久消失。

/// 新版小遥品牌应用图标与 macOS 菜单栏模板图标加载器（兼容 .app Bundle 与 ./build.sh 目录）。
enum BrandAppIcons {
    static let menuBarLogicalSize = NSSize(width: 22, height: 22)

    private static let lock = NSLock()
    nonisolated(unsafe) private static var dataCache: [String: Data] = [:]

    private static func cachedData(key: String, url: URL?) -> Data? {
        lock.lock()
        if let hit = dataCache[key] {
            lock.unlock()
            return hit
        }
        lock.unlock()
        guard let url, let data = try? Data(contentsOf: url), !data.isEmpty else { return nil }
        lock.lock()
        dataCache[key] = data
        lock.unlock()
        return data
    }

    static func menuBarTemplateImage(accessibilityDescription: String? = nil) -> NSImage? {
        let rep1x = cachedData(key: "menubar1x", url: RemoteAssetBundle.menuBarTemplateURL(scale: 1))
            .flatMap { NSBitmapImageRep(data: $0) }
        let rep2x = cachedData(key: "menubar2x", url: RemoteAssetBundle.menuBarTemplateURL(scale: 2))
            .flatMap { NSBitmapImageRep(data: $0) }
        guard rep1x != nil || rep2x != nil else { return nil }
        let image = NSImage(size: menuBarLogicalSize)
        if let rep1x {
            rep1x.size = menuBarLogicalSize
            image.addRepresentation(rep1x)
        }
        if let rep2x {
            rep2x.size = menuBarLogicalSize
            image.addRepresentation(rep2x)
        }
        image.isTemplate = true
        image.accessibilityDescription = accessibilityDescription
        return image
    }

    static func appIconImage() -> NSImage? {
        if let data = cachedData(key: "appIconMaster", url: RemoteAssetBundle.appIconMasterURL()),
           let image = NSImage(data: data) {
            return image
        }
        if let data = cachedData(key: "appIconICNS", url: RemoteAssetBundle.appIconURL()),
           let image = NSImage(data: data) {
            return image
        }
        return nil
    }
}

@MainActor
final class StatusItemController: NSObject, NSPopoverDelegate {

    private var statusItem: NSStatusItem?
    private var popover: NSPopover?
    private let model: AppModel
    private var cancellables: Set<AnyCancellable> = []

    var onOpenWindow: (() -> Void)?
    var onOpenActiveSceneMapping: (() -> Void)?
    var onQuit: (() -> Void)?
    /// 点击菜单栏图标交互前通知宿主（台前调度下避免设置窗被拉入下层）。
    var onBeforeMenuBarInteraction: (() -> Void)?
    /// 菜单栏面板或右键菜单打开/关闭时通知气泡控制器暂避，避免视觉重叠。
    var onPanelVisibilityChanged: ((Bool) -> Void)?

    var isPanelOrMenuOpen: Bool {
        fallbackMenuOpen || (glassPanel?.isVisible == true) || (popover?.isShown == true)
    }

    private var fallbackMenuOpen = false

    /// 防孤儿策略：隐藏 Dock 图标时禁用 Cmd+拖走（behavior = []），仅在 Dock 可见时允许临时拖离。
    nonisolated static func statusItemBehavior(hideDockIcon: Bool) -> NSStatusItem.Behavior {
        hideDockIcon ? [] : .removalAllowed
    }

    init(model: AppModel) {
        self.model = model
        super.init()
        // 任一状态变化 → 重绘图标与菜单
        model.objectWillChange
            .receive(on: DispatchQueue.main)
            .sink { [weak self] _ in
                // objectWillChange 在属性真正写入前发送；延后一拍才能读到新电量/连接状态。
                DispatchQueue.main.async { self?.refresh() }
            }
            .store(in: &cancellables)
        refresh()
    }

    /// 图标当前是否可见（用户可能 Cmd+拖走；autosave 持久，供通用页开关状态同步/恢复）。
    var itemVisible: Bool {
        get { statusItem?.isVisible ?? false }
        set { statusItem?.isVisible = newValue }
    }

    private func refresh() {
        if !model.showStatusItem {
            if let item = statusItem {
                NSStatusBar.system.removeStatusItem(item)
                statusItem = nil
            }
            return
        }
        if statusItem == nil {
            // variableLength：层激活时图标旁要放语义短名
            let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
            item.autosaveName = "com.agentcontroller.statusitem"
            item.behavior = Self.statusItemBehavior(hideDockIcon: model.hideDockIcon)
            // 设置 autosaveName 后系统会读取历史 isVisible；显式覆盖为偏好值。
            item.isVisible = true
            if let button = item.button {
                button.target = self
                button.action = #selector(statusItemClicked(_:))
                button.sendAction(on: [.leftMouseUp, .rightMouseUp])
            }
            statusItem = item
        } else if let item = statusItem {
            item.behavior = Self.statusItemBehavior(hideDockIcon: model.hideDockIcon)
            if model.hideDockIcon && !item.isVisible {
                item.isVisible = true
            }
        }
        guard let button = statusItem?.button else { return }
        let (tint, dimmed, desc) = iconState()
        button.image = Self.statusBarImage(tint: tint, dimmed: dimmed, accessibilityDescription: desc)
        button.contentTintColor = nil
        // 层激活时叠加语义短名（P3：显示名字而非数字）；精简模式仅图标
        button.title = (!model.statusItemCompact && model.activeLayer != 0)
            ? " \(layerShortText(model.activeLayer))" : ""
        button.toolTip = tooltipText()
        button.imagePosition = .imageLeading
    }

    /// 优先使用新版小遥 22pt 菜单栏模板图标（1×/2×），缺失时回退系统 av.remote 符号。
    /// 失联降透明度并保持模板着色；异常/语音/鼠标/层态按语义色实填，确保自定义位图与符号行为一致。
    nonisolated static func statusBarImage(tint: NSColor?, dimmed: Bool, accessibilityDescription desc: String) -> NSImage? {
        guard let base = BrandAppIcons.menuBarTemplateImage(accessibilityDescription: desc)
            ?? NSImage(systemSymbolName: "av.remote", accessibilityDescription: desc) else {
            return nil
        }
        if let tint {
            let tinted = NSImage(size: base.size, flipped: false) { rect in
                base.draw(in: rect, from: .zero, operation: .sourceOver, fraction: 1.0)
                tint.setFill()
                rect.fill(using: .sourceAtop)
                return true
            }
            tinted.isTemplate = false
            tinted.accessibilityDescription = desc
            return tinted
        }
        if dimmed {
            let faded = NSImage(size: base.size, flipped: false) { rect in
                base.draw(in: rect, from: .zero, operation: .sourceOver, fraction: 0.35)
                return true
            }
            faded.isTemplate = true
            faded.accessibilityDescription = desc
            return faded
        }
        base.isTemplate = true
        return base
    }

    /// 6 态：故障红 > 语音 > 鼠标 > 层 > 未连接（降透明度）> 空闲
    private func iconState() -> (tint: NSColor?, dimmed: Bool, desc: String) {
        if model.degraded { return (.systemRed, false, "故障") }
        if model.voiceActive { return (.controlAccentColor, false, "语音中") }
        if model.mouseModeActive { return (.systemGreen, false, "鼠标模式") }
        if model.activeLayer != 0 { return (.controlAccentColor, false, modeDisplayName(model.activeLayer)) }
        if !model.connected { return (nil, true, "未连接") }
        return (nil, false, "已连接")
    }

    /// tooltip 与菜单栏状态面板完全同源（复用 SecureInputTips.tooltipText）。
    private func tooltipText() -> String {
        SecureInputTips.tooltipText(
            degraded: model.degraded,
            connected: model.connected,
            suspended: model.remoteSuspended,
            secureInput: model.secureInputActive,
            activeLayer: model.activeLayer,
            frontAppName: model.frontAppNameForBadge,
            mouseModeActive: model.mouseModeActive,
            voiceActive: model.voiceActive
        )
    }

    // MARK: 点击路由：左键=状态面板，右键/Option=传统菜单兜底

    /// 多显示器点击锚点解析（纯函数，供自测）：
    /// macOS 开启「显示器具有单独的空间」时，statusItem.button.window 可能仍停留在上次激活的屏幕，
    /// 当用户在非激活屏幕右键/左键点击镜像菜单栏图标时，优先以真实光标所在屏幕合成对应锚点，
    /// 避免右键菜单或状态面板跳到激活屏。
    nonisolated static func resolveClickAnchor(buttonFrame: CGRect,
                                               mouseLocation: CGPoint?,
                                               screens: [ScreenBox])
        -> (anchor: CGRect, visibleFrame: CGRect, onSameScreenAsButton: Bool) {
        let buttonCenter = CGPoint(x: buttonFrame.midX, y: buttonFrame.midY)
        let buttonScreen = screens.first { $0.frame.contains(buttonCenter) }
        let mouseScreen = mouseLocation.flatMap { pt in screens.first { $0.frame.contains(pt) } }
        if let mouse = mouseLocation, let ms = mouseScreen, ms != buttonScreen {
            let barHeight = max(24, ms.frame.maxY - ms.visibleFrame.maxY)
            let width = max(24, buttonFrame.width)
            let x = min(max(mouse.x - width / 2, ms.frame.minX), ms.frame.maxX - width)
            let anchor = CGRect(x: x.rounded(),
                                y: (ms.frame.maxY - barHeight).rounded(),
                                width: width,
                                height: barHeight)
            return (anchor, ms.visibleFrame, false)
        }
        let visible = (buttonScreen ?? mouseScreen)?.visibleFrame ?? buttonFrame
        return (buttonFrame, visible, true)
    }

    /// 传统右键 NSMenu.popUp(..., in: nil) 的屏幕顶左锚点（紧贴被点击屏幕的菜单栏底边）。
    nonisolated static func fallbackMenuOrigin(anchor: CGRect, visibleFrame: CGRect) -> CGPoint {
        let x = min(max(anchor.minX, visibleFrame.minX + 4), visibleFrame.maxX - 4).rounded()
        let y = (min(anchor.minY, visibleFrame.maxY) - 2).rounded()
        return CGPoint(x: x, y: y)
    }

    /// 为菜单栏图标气泡解析锚点（支持多显示器：若活跃屏与 button.window 所在屏不同，
    /// 按同右侧边距投影到活跃屏顶部菜单栏，使气泡始终在用户当前注视屏幕的图标正下方弹出）。
    nonisolated static func resolveBubbleAnchor(buttonFrame: CGRect?,
                                                screens: [ScreenBox],
                                                targetScreen: ScreenBox?)
        -> (anchor: CGRect, visibleFrame: CGRect)? {
        guard let target = targetScreen ?? screens.first else { return nil }
        let targetBarHeight = max(24, target.frame.maxY - target.visibleFrame.maxY)
        guard let bf = buttonFrame, bf.width > 0 else {
            let fallbackAnchor = CGRect(x: (target.visibleFrame.maxX - 112).rounded(),
                                        y: (target.frame.maxY - targetBarHeight).rounded(),
                                        width: 24,
                                        height: targetBarHeight)
            return (fallbackAnchor, target.visibleFrame)
        }
        let buttonCenter = CGPoint(x: bf.midX, y: bf.midY)
        if target.frame.contains(buttonCenter) {
            return (bf, target.visibleFrame)
        }
        if let btnScreen = screens.first(where: { $0.frame.contains(buttonCenter) }) {
            let rightInset = max(24, min(target.frame.width - 24, btnScreen.frame.maxX - bf.midX))
            let projectedX = (target.frame.maxX - rightInset - bf.width / 2).rounded()
            let projected = CGRect(x: projectedX,
                                   y: (target.frame.maxY - targetBarHeight).rounded(),
                                   width: bf.width,
                                   height: targetBarHeight)
            return (projected, target.visibleFrame)
        }
        return (bf, target.visibleFrame)
    }

    /// 运行时供菜单栏对话气泡查询图标屏幕坐标。
    func bubbleAnchor(frontAppPid: pid_t?, mode: HUDDisplayMode) -> (anchor: CGRect, visibleFrame: CGRect)? {
        let screens = NSScreen.screens.map { ScreenBox(frame: $0.frame, visibleFrame: $0.visibleFrame) }
        let targetNSScreen = ActiveScreen.current(frontAppPid: frontAppPid, mode: mode) ?? statusItem?.button?.window?.screen ?? NSScreen.main
        let targetBox = targetNSScreen.map { ScreenBox(frame: $0.frame, visibleFrame: $0.visibleFrame) }
        let buttonFrame: CGRect? = {
            guard model.showStatusItem, let button = statusItem?.button, let win = button.window else { return nil }
            return win.convertToScreen(button.convert(button.bounds, to: nil))
        }()
        return Self.resolveBubbleAnchor(buttonFrame: buttonFrame, screens: screens, targetScreen: targetBox)
    }

    @objc private func statusItemClicked(_ sender: NSStatusBarButton) {
        onBeforeMenuBarInteraction?()
        let event = NSApp.currentEvent
        let isRight = event?.type == .rightMouseUp
            || event?.modifierFlags.contains(.option) == true
        if isRight {
            showFallbackMenu(from: sender)
        } else {
            togglePanel()
        }
    }

    /// 玻璃面板（macOS 26 液态玻璃可用时）：无箭头、圆角 18、状态栏下方 8pt（原型 glass-on .mpop）。
    private var glassPanel: StatusGlassPanel?
    private var panelMonitors: [Any] = []
    private var panelResignObserver: NSObjectProtocol?
    private var lastPanelClose = Date.distantPast

    /// 当前面板外观：液态玻璃 → 自绘恒暗黑曜玻璃浮窗；否则（旧系统 / 降低透明度）→ 恒暗 NSPopover。
    static func panelUsesGlass() -> Bool {
        GlassSurface.appearance(kind: .darkOverlay, glassAvailable: GlassSurface.glassAvailable,
                                reduceTransparency: NSWorkspace.shared.accessibilityDisplayShouldReduceTransparency)
            == .liquidGlass
    }

    private func resolvedClickAnchor(for button: NSStatusBarButton) -> (anchor: CGRect, visibleFrame: CGRect, onSameScreenAsButton: Bool)? {
        guard let buttonWindow = button.window else { return nil }
        let buttonFrame = buttonWindow.convertToScreen(button.convert(button.bounds, to: nil))
        let screens = NSScreen.screens.map { ScreenBox(frame: $0.frame, visibleFrame: $0.visibleFrame) }
        return Self.resolveClickAnchor(buttonFrame: buttonFrame, mouseLocation: NSEvent.mouseLocation, screens: screens)
    }

    func togglePanel() {
        if let glassPanel, glassPanel.isVisible {
            closeGlassPanel()
            return
        }
        // 点状态栏图标关闭面板时，失去 key 的关闭先于本次点击到达：避免「关了又开」
        if Date().timeIntervalSince(lastPanelClose) < 0.25 { return }
        if let popover, popover.isShown {
            popover.performClose(nil)
            return
        }
        guard let button = statusItem?.button else { return }
        let resolved = resolvedClickAnchor(for: button)
        if Self.panelUsesGlass() || resolved?.onSameScreenAsButton == false {
            showGlassPanel(below: button, glass: Self.panelUsesGlass(), resolved: resolved)
        } else {
            showPopover(relativeTo: button)
        }
    }

    private func makePanelView(glass: Bool) -> some View {
        StatusPanelView(
            glass: glass,
            onOpenWindow: { [weak self] in
                self?.closeAnyPanel()
                self?.onOpenWindow?()
            },
            onOpenActiveSceneMapping: { [weak self] in
                self?.closeAnyPanel()
                if let jump = self?.onOpenActiveSceneMapping {
                    jump()
                } else {
                    self?.onOpenWindow?()
                }
            },
            onHealthCheck: { [weak self] in
                self?.closeAnyPanel()
                self?.onOpenWindow?()
                NotificationCenter.default.post(name: .agentControllerShowHealthCheck, object: nil)
            },
            onQuit: { [weak self] in self?.onQuit?() })
            .environmentObject(model)
    }

    private func closeAnyPanel() {
        popover?.performClose(nil)
        closeGlassPanel()
    }

    private func showPopover(relativeTo button: NSStatusBarButton) {
        let p = NSPopover()
        p.behavior = .transient
        p.delegate = self
        // 恒暗黑曜石浮层外观：无论桌面处于浅色还是深色主题，菜单栏状态面板始终保持高对比暗色玻璃/实底。
        let darkAppearance = NSAppearance(named: .darkAqua)
        p.appearance = darkAppearance
        let hosting = NSHostingController(rootView: makePanelView(glass: false))
        hosting.view.appearance = darkAppearance
        hosting.sizingOptions = [.preferredContentSize]
        p.contentViewController = hosting
        popover = p
        onPanelVisibilityChanged?(true)
        p.show(relativeTo: button.bounds, of: button, preferredEdge: .minY)
    }

    /// 面板在屏幕上的位置：水平居中于状态栏图标、贴屏幕可见区边缘夹紧；顶边在菜单栏下方 8pt。
    nonisolated static func glassPanelFrame(size: CGSize, anchor: CGRect, visible: CGRect) -> CGRect {
        let gap: CGFloat = 8, margin: CGFloat = 8
        var x = anchor.midX - size.width / 2
        x = min(max(x, visible.minX + margin), visible.maxX - margin - size.width)
        let top = min(anchor.minY, visible.maxY) - gap
        return CGRect(x: x.rounded(), y: (top - size.height).rounded(), width: size.width, height: size.height)
    }

    /// 玻璃面板窗 = 可见面板 + 自绘阴影边距（GlassPanelShadow.insets）。按可见面板尺寸定位后向外扩。
    nonisolated static func glassPanelWindowFrame(size windowSize: CGSize, anchor: CGRect, visible: CGRect) -> CGRect {
        let i = GlassPanelShadow.insets
        let inner = CGSize(width: windowSize.width - i.leading - i.trailing,
                           height: windowSize.height - i.top - i.bottom)
        let f = glassPanelFrame(size: inner, anchor: anchor, visible: visible)
        return CGRect(x: f.minX - i.leading, y: f.minY - i.bottom, width: windowSize.width, height: windowSize.height)
    }

    nonisolated static func selfCheck() -> Bool {
        let ctx = TestContext(suite: "ui")
        selfCheck(into: ctx)
        return ctx.failedCount == 0
    }

    nonisolated static func selfCheck(into ctx: TestContext) {
        let visible = CGRect(x: 0, y: 0, width: 1440, height: 875)
        let mid = glassPanelFrame(size: CGSize(width: 300, height: 200),
                                  anchor: CGRect(x: 1000, y: 875, width: 30, height: 25), visible: visible)
        let edge = glassPanelFrame(size: CGSize(width: 300, height: 200),
                                   anchor: CGRect(x: 1420, y: 875, width: 20, height: 25), visible: visible)
        let i = GlassPanelShadow.insets
        let win = CGSize(width: 300 + i.leading + i.trailing, height: 200 + i.top + i.bottom)
        let padded = glassPanelWindowFrame(size: win, anchor: CGRect(x: 1000, y: 875, width: 30, height: 25),
                                           visible: visible)
        ctx.expect(padded.minX + i.leading == 865 && padded.maxY - i.top == 867 && padded.size == win,
                   "StatusItemController 玻璃面板阴影边距定位")
        ctx.expect(mid.midX == 1015 && mid.maxY == 867 && edge.maxX == 1432 && edge.width == 300,
                   "StatusItemController 玻璃面板居中与边缘夹紧")
        let appIconOK = BrandAppIcons.appIconImage() != nil
        let idleImg = statusBarImage(tint: nil, dimmed: false, accessibilityDescription: "已连接")
        let dimmedImg = statusBarImage(tint: nil, dimmed: true, accessibilityDescription: "未连接")
        let faultImg = statusBarImage(tint: .systemRed, dimmed: false, accessibilityDescription: "故障")
        ctx.expect(appIconOK
                   && idleImg?.isTemplate == true
                   && idleImg?.size == BrandAppIcons.menuBarLogicalSize
                   && dimmedImg?.isTemplate == true
                   && faultImg?.isTemplate == false,
                   "StatusItemController 新版小遥 AppIcon 与 22pt 菜单栏模板图标加载与着色态")

        // 多显示器非激活屏右键菜单定位：光标在副屏菜单栏时必须解析到副屏而非激活屏
        let primary = ScreenBox(frame: CGRect(x: 0, y: 0, width: 1440, height: 900),
                                visibleFrame: CGRect(x: 0, y: 0, width: 1440, height: 875))
        let secondary = ScreenBox(frame: CGRect(x: 1440, y: 0, width: 1920, height: 1080),
                                  visibleFrame: CGRect(x: 1440, y: 0, width: 1920, height: 1055))
        let btnOnPrimary = CGRect(x: 1200, y: 875, width: 28, height: 25)
        let sameScreen = resolveClickAnchor(buttonFrame: btnOnPrimary,
                                            mouseLocation: CGPoint(x: 1212, y: 888),
                                            screens: [primary, secondary])
        let nonActiveScreen = resolveClickAnchor(buttonFrame: btnOnPrimary,
                                                 mouseLocation: CGPoint(x: 3120, y: 1068),
                                                 screens: [primary, secondary])
        let menuOrigin = fallbackMenuOrigin(anchor: nonActiveScreen.anchor, visibleFrame: nonActiveScreen.visibleFrame)
        ctx.expect(sameScreen.onSameScreenAsButton
                   && sameScreen.anchor == btnOnPrimary
                   && !nonActiveScreen.onSameScreenAsButton
                   && secondary.frame.contains(CGPoint(x: nonActiveScreen.anchor.midX, y: nonActiveScreen.anchor.midY))
                   && menuOrigin.x >= secondary.visibleFrame.minX && menuOrigin.x <= secondary.visibleFrame.maxX
                   && menuOrigin.y == 1053,
                   "StatusItemController 非激活屏幕右键菜单锚定到被点击屏幕而非激活屏",
                   detail: "nonActive=\(nonActiveScreen.anchor) origin=\(menuOrigin)")

        // 菜单栏图标对话气泡几何：常规居中、近右边缘夹紧时尖角仍指向图标中心、跨屏同右边距投影
        let bubbleMid = FloatingBadgeController.bubbleLayout(
            bubbleSize: CGSize(width: 120, height: 42),
            anchor: CGRect(x: 1000, y: 875, width: 28, height: 25),
            visibleFrame: primary.visibleFrame
        )
        let bubbleRightEdge = FloatingBadgeController.bubbleLayout(
            bubbleSize: CGSize(width: 180, height: 42),
            anchor: CGRect(x: 1408, y: 875, width: 28, height: 25),
            visibleFrame: primary.visibleFrame
        )
        let projectedAnchor = resolveBubbleAnchor(buttonFrame: btnOnPrimary,
                                                  screens: [primary, secondary],
                                                  targetScreen: secondary)
        ctx.expect(abs(bubbleMid.tailCenterX - 60) < 1
                   && bubbleRightEdge.tailCenterX > 140
                   && bubbleRightEdge.bubbleFrame.maxX <= primary.visibleFrame.maxX - 10 + 0.5
                   && bubbleRightEdge.bubbleFrame.maxY == 871
                   && projectedAnchor != nil
                   && secondary.frame.contains(CGPoint(x: projectedAnchor!.anchor.midX, y: projectedAnchor!.anchor.midY)),
                   "FloatingBadgeController 菜单栏图标对话气泡居中、靠边尖角追踪与跨屏投影",
                   detail: "midTail=\(bubbleMid.tailCenterX) edgeTail=\(bubbleRightEdge.tailCenterX) edgeFrame=\(bubbleRightEdge.bubbleFrame) proj=\(String(describing: projectedAnchor?.anchor))")
    }

    private func showGlassPanel(below button: NSStatusBarButton,
                                glass: Bool = true,
                                resolved: (anchor: CGRect, visibleFrame: CGRect, onSameScreenAsButton: Bool)? = nil) {
        guard let buttonWindow = button.window else { return }
        let fallbackAnchor = buttonWindow.convertToScreen(button.convert(button.bounds, to: nil))
        let anchor = resolved?.anchor ?? fallbackAnchor
        let visible = resolved?.visibleFrame ?? (buttonWindow.screen ?? NSScreen.main)?.visibleFrame ?? anchor
        let host: NSView = glass
            ? NSHostingView(rootView: makePanelView(glass: true).modifier(GlassPanelShadow()))
            : NSHostingView(rootView: makePanelView(glass: false))
        host.appearance = NSAppearance(named: .darkAqua)
        host.wantsLayer = true
        host.layer?.backgroundColor = NSColor.clear.cgColor
        let size = host.fittingSize
        host.frame = NSRect(origin: .zero, size: size)
        let panel = StatusGlassPanel(contentRect: NSRect(origin: .zero, size: size),
                                     styleMask: [.borderless, .nonactivatingPanel],
                                     backing: .buffered, defer: false)
        panel.level = .popUpMenu
        panel.isOpaque = false
        panel.backgroundColor = .clear
        // 不用窗口服务器阴影：它在无边框透明窗外圈再描一道 1px 深色轮廓（深色外观下即「黑描边」）。
        // 阴影改由 GlassPanelShadow 在窗内透明边距里自绘（原型 glass-on .pop：0 24px 70px 25% 黑）。
        panel.hasShadow = !glass
        panel.isReleasedWhenClosed = false
        panel.collectionBehavior = [.transient, .ignoresCycle, .moveToActiveSpace]
        panel.contentView = host
        panel.onCancel = { [weak self] in self?.closeGlassPanel() }
        panel.setFrame(glass ? Self.glassPanelWindowFrame(size: size, anchor: anchor, visible: visible)
                             : Self.glassPanelFrame(size: size, anchor: anchor, visible: visible), display: true)
        glassPanel = panel
        onPanelVisibilityChanged?(true)

        let reduceMotion = NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
        panel.alphaValue = reduceMotion ? 1 : 0
        panel.makeKeyAndOrderFront(nil)
        if !reduceMotion {
            NSAnimationContext.runAnimationGroup { ctx in
                ctx.duration = 0.12
                panel.animator().alphaValue = 1
            }
        }
        // 与 .transient popover 一致：点面板外任意处 / 失去 key / Esc 关闭
        if let m = NSEvent.addGlobalMonitorForEvents(matching: [.leftMouseDown, .rightMouseDown],
                                                     handler: { [weak self] _ in
            MainActor.assumeIsolated { self?.closeGlassPanel() }
        }) {
            panelMonitors.append(m)
        }
        panelResignObserver = NotificationCenter.default.addObserver(
            forName: NSWindow.didResignKeyNotification, object: panel, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.closeGlassPanel() }
        }
    }

    private func closeGlassPanel() {
        guard let panel = glassPanel else { return }
        glassPanel = nil
        panelMonitors.forEach { NSEvent.removeMonitor($0) }
        panelMonitors.removeAll()
        if let o = panelResignObserver { NotificationCenter.default.removeObserver(o) }
        panelResignObserver = nil
        lastPanelClose = Date()
        panel.orderOut(nil)
        onPanelVisibilityChanged?(false)
    }

    nonisolated func popoverDidClose(_ notification: Notification) {
        Task { @MainActor in
            self.popover = nil
            self.lastPanelClose = Date()
            self.onPanelVisibilityChanged?(false)
        }
    }

    // MARK: 快照模式（隐藏 --snapshot）用：在指定锚点下方摆出面板，返回窗口
    func snapshotPanel(anchor: CGRect, glass: Bool) -> NSWindow {
        let host: NSView
        if glass {
            host = NSHostingView(rootView: makePanelView(glass: true).modifier(GlassPanelShadow()))
        } else {
            host = NSHostingView(rootView: makePanelView(glass: false))
        }
        host.appearance = NSAppearance(named: .darkAqua)
        let size = host.fittingSize
        host.frame = NSRect(origin: .zero, size: size)
        let panel = StatusGlassPanel(contentRect: NSRect(origin: .zero, size: size),
                                     styleMask: [.borderless, .nonactivatingPanel],
                                     backing: .buffered, defer: false)
        panel.level = .popUpMenu
        panel.isOpaque = false
        panel.backgroundColor = glass ? .clear : NSColor(srgbRed: 0.086, green: 0.098, blue: 0.137, alpha: 1.0)
        panel.hasShadow = !glass
        panel.contentView = host
        let visible = NSScreen.main?.visibleFrame ?? anchor
        panel.setFrame(glass ? Self.glassPanelWindowFrame(size: size, anchor: anchor, visible: visible)
                             : Self.glassPanelFrame(size: size, anchor: anchor, visible: visible), display: true)
        panel.orderFrontRegardless()
        return panel
    }

    /// 传统 NSMenu 兜底：直接用屏幕坐标 popUp(positioning:at:in:nil)，确保在非激活屏幕
    /// 右键点击镜像菜单栏图标时，菜单精确出现在被点击的屏幕上（不再用 performClick 跳回激活屏）。
    private func showFallbackMenu(from button: NSStatusBarButton) {
        closeAnyPanel()
        let origin: CGPoint
        if let resolved = resolvedClickAnchor(for: button) {
            origin = Self.fallbackMenuOrigin(anchor: resolved.anchor, visibleFrame: resolved.visibleFrame)
        } else {
            let mouse = NSEvent.mouseLocation
            origin = CGPoint(x: mouse.x.rounded(), y: (mouse.y - 8).rounded())
        }
        fallbackMenuOpen = true
        onPanelVisibilityChanged?(true)
        let menu = buildMenu()
        menu.popUp(positioning: nil, at: origin, in: nil)
        fallbackMenuOpen = false
        onPanelVisibilityChanged?(false)
    }

    private func buildMenu() -> NSMenu {
        let menu = NSMenu()
        let open = NSMenuItem(title: "打开设置窗口", action: #selector(openWindow), keyEquivalent: "")
        open.target = self
        menu.addItem(open)
        let health = NSMenuItem(title: "一键体检与修复…", action: #selector(showHealth), keyEquivalent: "")
        health.target = self
        menu.addItem(health)
        menu.addItem(.separator())
        let quit = NSMenuItem(title: "退出 AgentController", action: #selector(quit), keyEquivalent: "q")
        quit.target = self
        menu.addItem(quit)
        return menu
    }

    @objc private func openWindow() { onOpenWindow?() }
    @objc private func quit() { onQuit?() }
    @objc private func showHealth() {
        onOpenWindow?()
        NotificationCenter.default.post(name: .agentControllerShowHealthCheck, object: nil)
    }
}

// MARK: - 菜单栏恒暗黑曜玻璃状态面板（SwiftUI）

struct StatusPanelView: View {
    struct ActiveSceneRowMetadata: Equatable, Sendable {
        let title: String
        let badge: String
        let isAutoFollow: Bool
    }

    nonisolated static func activeSceneRowMetadata(scene: ResolvedScene) -> ActiveSceneRowMetadata {
        let isGlobal = scene.profileID == "global"
        return ActiveSceneRowMetadata(
            title: isGlobal ? "全局默认" : scene.displayName,
            badge: isGlobal ? "全局默认" : "自动跟随",
            isAutoFollow: !isGlobal
        )
    }

    @EnvironmentObject var model: AppModel
    /// true = 自绘恒暗黑曜液态玻璃浮窗（圆角 18）；false = 降级恒暗实底面板
    var glass: Bool = false
    var onOpenWindow: () -> Void
    var onOpenActiveSceneMapping: (() -> Void)? = nil
    var onHealthCheck: () -> Void
    var onQuit: () -> Void

    static let width: CGFloat = 324
    static let cornerRadius: CGFloat = 18

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            statusCard
            PanelSeparator()
            activeSceneRow
            PanelSeparator()
            HStack(spacing: 10) {
                VStack(alignment: .leading, spacing: 2) {
                    Text("暂停遥控器接管")
                        .font(.system(size: 12.5, weight: .medium))
                        .foregroundStyle(.white)
                    Text("开启后双通道全静默，真实键盘不受影响")
                        .font(.system(size: 11))
                        .foregroundStyle(Color.white.opacity(0.62))
                        .fixedSize(horizontal: false, vertical: true)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                Toggle("暂停遥控器接管", isOn: Binding(
                    get: { model.remoteSuspended },
                    set: { model.setRemoteSuspended($0) }))
                    .toggleStyle(.switch).tint(.green)
                    .controlSize(.mini)
                    .labelsHidden()
                    .disabled(!model.canSuspendRemote)
                    .help(model.canSuspendRemote ? "" : "按键服务未运行")
            }
            PanelSeparator()
            HStack(spacing: 6) {
                VoiceBrandLogoView(toolID: model.activeVoiceToolID, size: 16)
                Text("语音收音 · \(model.activeVoiceToolDescriptor.name)")
                    .font(.system(size: 11, weight: .medium))
                    .foregroundStyle(Color.white.opacity(0.76))
                    .lineLimit(1)
            }
            .padding(.bottom, 7)
            PanelSegmented(selection: $model.voiceMode, glass: true, options: [
                (VoiceMode.remoteMic, "遥控器麦"),
                (VoiceMode.macMic, "Mac 麦"),
                (VoiceMode.off, "关闭"),
            ])
            .accessibilityLabel("语音收音")
            PanelSeparator()
            HStack(spacing: 8) {
                Button(action: onOpenWindow) {
                    Text("打开设置…")
                        .font(.system(size: 11.5, weight: .medium))
                        .foregroundStyle(.white)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 5)
                        .background(Color.white.opacity(0.12), in: RoundedRectangle(cornerRadius: 7, style: .continuous))
                }
                .buttonStyle(.plain)

                Button(action: onHealthCheck) {
                    Text("环境体检")
                        .font(.system(size: 11.5, weight: .medium))
                        .foregroundStyle(.white)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 5)
                        .background(Color.white.opacity(0.12), in: RoundedRectangle(cornerRadius: 7, style: .continuous))
                }
                .buttonStyle(.plain)

                Button(role: .destructive, action: onQuit) {
                    Image(systemName: "power")
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(Palette.danger(.dark))
                        .frame(width: 28, height: 26)
                        .background(Color.white.opacity(0.10), in: RoundedRectangle(cornerRadius: 7, style: .continuous))
                }
                .buttonStyle(.plain)
                .help("退出 AgentController（恢复真实键盘）")
                .accessibilityLabel("退出 AgentController")
            }
        }
        .font(.system(size: 12.5))
        .padding(13)
        .frame(width: Self.width, alignment: .leading)
        .modifier(PanelChrome(glass: glass))
        .preferredColorScheme(.dark)
        .onAppear { model.syncRemoteSuspended() }
    }

    // 行 1：设备状态卡（真实竖缩略图 + 型号 + 自动识别状态 + BatteryGlyph 与百分比 + 健康点）
    private var statusCard: some View {
        HStack(spacing: 10) {
            ZStack {
                RoundedRectangle(cornerRadius: 7, style: .continuous)
                    .fill(LinearGradient(
                        colors: [Color(red: 0.23, green: 0.24, blue: 0.29), Color(red: 0.14, green: 0.15, blue: 0.19)],
                        startPoint: .top, endPoint: .bottom
                    ))
                if model.displayRemoteModel.artworkDirectory != nil {
                    RemoteArtwork2DView(model: model.displayRemoteModel,
                                        selected: .constant(.ok),
                                        interactive: false,
                                        connected: model.connected)
                        .padding(.vertical, 2)
                } else {
                    Image(systemName: "av.remote")
                        .font(.callout.weight(.medium))
                        .foregroundStyle(.white)
                }
            }
            .frame(width: 26, height: 42)
            .overlay(
                RoundedRectangle(cornerRadius: 7, style: .continuous)
                    .stroke(Color.white.opacity(0.15), lineWidth: 0.75)
            )

            VStack(alignment: .leading, spacing: 2) {
                Text(model.displayDeviceName)
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(.white)
                    .lineLimit(1)
                    .truncationMode(.tail)
                Text(statusLine)
                    .font(.system(size: 11))
                    .foregroundStyle(model.secureInputActive
                                     ? Color(red: 0.58, green: 0.77, blue: 0.99)
                                     : Color.white.opacity(0.66))
                    .lineLimit(1)
                    .truncationMode(.tail)
            }
            .frame(maxWidth: .infinity, alignment: .leading)

            VStack(alignment: .trailing, spacing: 4) {
                HStack(spacing: 4) {
                    BatteryGlyph(percent: model.batteryPercent)
                    if let pct = model.batteryPercent {
                        Text("\(pct)%")
                            .font(.system(size: 11, weight: .medium).monospacedDigit())
                            .foregroundStyle(Color.white.opacity(0.84))
                            .noWrap()
                    }
                    let dot = StatusDotKind(degraded: model.degraded, connected: model.connected,
                                            suspended: model.remoteSuspended)
                    Circle()
                        .fill(dot.color)
                        .frame(width: 7, height: 7)
                        .help(dot.help)
                }
            }
        }
    }

    // 行 2：独立「当前启用场景」行 + 一键直达对应场景映射页
    private var activeSceneRow: some View {
        let meta = Self.activeSceneRowMetadata(scene: model.activeScene)
        return HStack(spacing: 9) {
            SceneBrandLogoView(profileID: model.activeSceneID, size: 24)
            VStack(alignment: .leading, spacing: 2) {
                Text("当前启用场景")
                    .font(.system(size: 10.5))
                    .foregroundStyle(Color.white.opacity(0.58))
                    .lineLimit(1)
                HStack(spacing: 6) {
                    Text(meta.title)
                        .font(.system(size: 12.5, weight: .semibold))
                        .foregroundStyle(.white)
                        .lineLimit(1)
                        .truncationMode(.tail)
                    Text(meta.badge)
                        .font(.system(size: 9.5, weight: .semibold))
                        .foregroundStyle(meta.isAutoFollow ? Palette.success(.dark) : Color.white.opacity(0.70))
                        .padding(.horizontal, 5)
                        .padding(.vertical, 1)
                        .background(
                            (meta.isAutoFollow ? Palette.success(.dark) : Color.white).opacity(0.15),
                            in: Capsule()
                        )
                        .noWrap()
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)

            Button {
                (onOpenActiveSceneMapping ?? onOpenWindow)()
            } label: {
                HStack(spacing: 3) {
                    Text("映射")
                        .font(.system(size: 11.5, weight: .medium))
                        .noWrap()
                    Image(systemName: "chevron.right")
                        .font(.system(size: 9.5, weight: .semibold))
                }
                .foregroundStyle(Color(red: 0.58, green: 0.77, blue: 0.99))
                .padding(.horizontal, 7)
                .padding(.vertical, 4)
                .background(Color.white.opacity(0.08), in: RoundedRectangle(cornerRadius: 6, style: .continuous))
            }
            .buttonStyle(.plain)
            .help("在主设置窗口中打开当前启用场景的按键映射")
        }
    }

    private var statusLine: String {
        statusParts.joined(separator: " · ")
    }

    private var statusParts: [String] {
        SecureInputTips.statusParts(
            connected: model.connected,
            suspended: model.remoteSuspended,
            secureInput: model.secureInputActive,
            activeLayer: model.activeLayer,
            frontAppName: model.frontAppNameForBadge,
            mouseModeActive: model.mouseModeActive,
            voiceActive: model.voiceActive
        )
    }
}

/// 面板分隔线（恒暗玻璃内柔和 10% 白线，上下 9pt）。
private struct PanelSeparator: View {
    var body: some View {
        Rectangle()
            .fill(Color.white.opacity(0.11))
            .frame(height: 1)
            .padding(.vertical, 9)
    }
}

/// 面板外观：玻璃 = 恒暗黑曜石液态玻璃圆角 18；降级 = 恒暗不透明黑曜底 `#161923` + 柔和白描边。
private struct PanelChrome: ViewModifier {
    let glass: Bool

    func body(content: Content) -> some View {
        let shape = RoundedRectangle(cornerRadius: StatusPanelView.cornerRadius, style: .continuous)
        if glass {
            content.glassSurface(.darkOverlay, in: shape)
        } else {
            content
                .background(Palette.surfaceGlassDark, in: shape)
                .overlay(shape.stroke(Color.white.opacity(0.14), lineWidth: 1))
        }
    }
}

/// 玻璃时按钮为胶囊（原型 glass-on .btn）。
private struct PanelButtonShape: ViewModifier {
    let glass: Bool

    func body(content: Content) -> some View {
        if glass {
            content.buttonStyle(.bordered).buttonBorderShape(.capsule)
        } else {
            content
        }
    }
}

/// 等宽三段选择（原型 .seg.full）：段宽均分整行，不随文字撑宽面板；玻璃时为胶囊。
/// 菜单栏面板健康点（原型 `.hdot green/red/grey`）。
/// 用户决定（偏离原型 prototype-v2.html:873）：暂停遥控时为灰点，不再保持绿点。
/// 红 = 按键通道异常；灰 = 已暂停或未连接；绿 = 已连接且未暂停。
enum StatusDotKind: Equatable {
    case ok, fault, paused, off
    init(degraded: Bool, connected: Bool, suspended: Bool) {
        if degraded { self = .fault }
        else if !connected { self = .off }
        else if suspended { self = .paused }
        else { self = .ok }
    }
    var color: Color {
        switch self {
        case .ok: return .green
        case .fault: return .red
        case .paused, .off: return Color.secondary.opacity(0.4)
        }
    }
    var help: String {
        switch self {
        case .ok: return "运行正常"
        case .fault: return "按键通道异常"
        case .paused: return "遥控已暂停"
        case .off: return "未连接"
        }
    }
}

struct PanelSegmented<Value: Hashable>: View {
    @Binding var selection: Value
    let glass: Bool
    let options: [(Value, String)]
    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        let shapeRadius: CGFloat = glass ? 999 : 7
        HStack(spacing: 2) {
            ForEach(options.indices, id: \.self) { i in
                let (value, title) = options[i]
                let on = value == selection
                Button {
                    selection = value
                } label: {
                    Text(title)
                        .font(.system(size: 12, weight: on ? .semibold : .regular))
                        .foregroundStyle(on ? AnyShapeStyle(.primary) : AnyShapeStyle(.secondary))
                        .lineLimit(1)
                        .minimumScaleFactor(0.85)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 3)
                        .padding(.horizontal, 4)
                        .background {
                            if on {
                                RoundedRectangle(cornerRadius: glass ? 999 : 5, style: .continuous)
                                    .fill(selectedFill)
                                    .shadow(color: .black.opacity(glass ? 0 : 0.12), radius: 1, y: 1)
                            }
                        }
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityAddTraits(on ? [.isSelected] : [])
            }
        }
        .padding(2)
        .background(RoundedRectangle(cornerRadius: shapeRadius, style: .continuous).fill(trackFill))
        .overlay {
            if glass {
                RoundedRectangle(cornerRadius: shapeRadius, style: .continuous)
                    .stroke(Color.white.opacity(colorScheme == .dark ? 0.18 : 0.65), lineWidth: 1)
            }
        }
        .accessibilityElement(children: .contain)
    }

    private var selectedFill: Color {
        if glass { return Color.white.opacity(colorScheme == .dark ? 0.2 : 0.85) }
        return Color(nsColor: .controlBackgroundColor)
    }

    private var trackFill: Color {
        if glass { return Color.white.opacity(colorScheme == .dark ? 0.10 : 0.35) }
        return Color.primary.opacity(colorScheme == .dark ? 0.12 : 0.08)
    }
}

/// 玻璃面板的自绘阴影（原型 glass-on .pop：box-shadow 0 24px 70px rgba(0,0,0,.25)）。
/// 只画在面板形状之外：阴影层用反向形状遮罩挖空，透过半透明玻璃看不到阴影本体。
struct GlassPanelShadow: ViewModifier {
    nonisolated static let insets = EdgeInsets(top: 16, leading: 40, bottom: 56, trailing: 40)
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency
    @ObservedObject private var systemTransparency = SystemTransparencyObserver.shared

    func body(content: Content) -> some View {
        let shape = RoundedRectangle(cornerRadius: StatusPanelView.cornerRadius, style: .continuous)
        let isLiquidGlass = GlassSurface.appearance(
            kind: .darkOverlay,
            glassAvailable: GlassSurface.glassAvailable,
            reduceTransparency: reduceTransparency || systemTransparency.reduceTransparency
        ) == .liquidGlass
        content
            .background {
                if !isLiquidGlass {
                    shape.fill(Color.black)
                        .shadow(color: .black.opacity(0.25), radius: 24, x: 0, y: 14)
                        .mask {
                            Rectangle()
                                .padding(-80)
                                .overlay(shape.fill(Color.black).blendMode(.destinationOut))
                                .compositingGroup()
                        }
                        .allowsHitTesting(false)
                }
            }
            .padding(Self.insets)
    }
}

/// 自绘玻璃面板窗：可成为 key（接收 Esc 与控件键盘操作），不激活 App。
final class StatusGlassPanel: NSPanel {
    var onCancel: (() -> Void)?
    override var canBecomeKey: Bool { true }
    override func cancelOperation(_ sender: Any?) { onCancel?() }
}

/// 小电量环：弧线按电量分档着色（与侧栏电量图标同档：≥60 绿、常规 accent、≤30 橙、≤15 红）+ 百分比数字。
struct BatteryRingView: View {
    let percent: Int

    var body: some View {
        ZStack {
            Circle().stroke(Color.secondary.opacity(0.25), lineWidth: 3)
            Circle()
                .trim(from: 0, to: CGFloat(max(0, min(100, percent))) / 100)
                .stroke(SidebarHeaderLayout.tierColor(percent: percent) ?? Color.accentColor,
                        style: StrokeStyle(lineWidth: 3, lineCap: .round))
                .rotationEffect(.degrees(-90))
            Text("\(percent)")
                .font(.caption2.weight(.semibold).monospacedDigit())
        }
        .frame(width: 28, height: 28)
        .help("电量 \(percent)%")
    }
}

// MARK: - 菜单栏图标对话气泡（持久 SwiftUI 宿主 + 恒暗黑曜玻璃 + 指向上方图标尖角 + .fullScreenAuxiliary）

/// 带平滑向上尖角的菜单栏对话气泡轮廓：尖角与圆角主体一体化绘制，保证液态玻璃与细描边零接缝。
/// 禁止声明 animatableData，避免 SwiftUI 独立插值尖角坐标与窗口帧错拍漂移。
struct SpeechBubbleShape: Shape {
    var cornerRadius: CGFloat = 14
    var tailWidth: CGFloat = 14
    var tailHeight: CGFloat = 7
    var tailCenterX: CGFloat = 48

    func path(in rect: CGRect) -> Path {
        let topY = min(tailHeight, rect.height * 0.45)
        let bodyHeight = max(2, rect.height - topY)
        let r = min(cornerRadius, min(rect.width / 2, bodyHeight / 2))
        let shoulder: CGFloat = 3.0
        let halfTail = tailWidth / 2
        let minCX = rect.minX + r + halfTail + shoulder + 1
        let maxCX = max(minCX, rect.maxX - r - halfTail - shoulder - 1)
        let cx = min(max(tailCenterX, minCX), maxCX)
        let tipHalf: CGFloat = 1.6
        let tipShoulderY: CGFloat = min(topY * 0.22, 1.6)

        var p = Path()
        p.move(to: CGPoint(x: rect.minX + r, y: topY))
        // 顶边左段 → 平滑曲线上扬至尖角圆顶 → 顶边右段
        p.addLine(to: CGPoint(x: cx - halfTail - shoulder, y: topY))
        p.addQuadCurve(to: CGPoint(x: cx - tipHalf, y: tipShoulderY),
                       control: CGPoint(x: cx - halfTail * 0.65, y: topY))
        p.addQuadCurve(to: CGPoint(x: cx + tipHalf, y: tipShoulderY),
                       control: CGPoint(x: cx, y: rect.minY))
        p.addQuadCurve(to: CGPoint(x: cx + halfTail + shoulder, y: topY),
                       control: CGPoint(x: cx + halfTail * 0.65, y: topY))
        p.addLine(to: CGPoint(x: rect.maxX - r, y: topY))
        // 右上角 → 右边 → 右下角 → 底边 → 左下角 → 左边 → 左上角
        p.addArc(center: CGPoint(x: rect.maxX - r, y: topY + r),
                 radius: r, startAngle: .degrees(-90), endAngle: .degrees(0), clockwise: false)
        p.addLine(to: CGPoint(x: rect.maxX, y: rect.maxY - r))
        p.addArc(center: CGPoint(x: rect.maxX - r, y: rect.maxY - r),
                 radius: r, startAngle: .degrees(0), endAngle: .degrees(90), clockwise: false)
        p.addLine(to: CGPoint(x: rect.minX + r, y: rect.maxY))
        p.addArc(center: CGPoint(x: rect.minX + r, y: rect.maxY - r),
                 radius: r, startAngle: .degrees(90), endAngle: .degrees(180), clockwise: false)
        p.addLine(to: CGPoint(x: rect.minX, y: topY + r))
        p.addArc(center: CGPoint(x: rect.minX + r, y: topY + r),
                 radius: r, startAngle: .degrees(180), endAngle: .degrees(270), clockwise: false)
        p.closeSubpath()
        return p
    }
}

/// 菜单栏对话气泡常驻值类型内容视图：无 isVisible 条件分支、无内部 .transition/.animation，
/// 显隐与进退场全部交由 NSPanel 整窗级 NSAnimationContext alphaValue 同步驱动，杜绝分层消失。
struct FloatingBadgeContentView: View {
    let text: String
    let symbol: String?
    let symbolTint: Color
    let profileID: String?
    let tailCenterX: CGFloat

    static let cornerRadius: CGFloat = 14
    static let tailWidth: CGFloat = 14
    static let tailHeight: CGFloat = 7
    static let horizontalPadding: CGFloat = 28
    static let topPadding: CGFloat = 10
    static let bottomPadding: CGFloat = 32

    static let insets = EdgeInsets(top: topPadding,
                                   leading: horizontalPadding,
                                   bottom: bottomPadding,
                                   trailing: horizontalPadding)

    var body: some View {
        let shape = SpeechBubbleShape(
            cornerRadius: Self.cornerRadius,
            tailWidth: Self.tailWidth,
            tailHeight: Self.tailHeight,
            tailCenterX: tailCenterX
        )
        HStack(spacing: 7) {
            if let symbol {
                Image(systemName: symbol)
                    .font(.system(size: 12.5, weight: .semibold))
                    .foregroundStyle(symbolTint)
                    .accessibilityHidden(true)
            } else if let profileID {
                SceneBrandLogoView(profileID: profileID, size: 17)
            }
            Text(text)
                .font(.system(size: 12.5, weight: .semibold))
                .foregroundStyle(.white)
                .noWrap()
        }
        .padding(.horizontal, 13)
        .padding(.top, 7 + Self.tailHeight)
        .padding(.bottom, 7)
        .fixedSize()
        .glassSurface(.darkOverlay, in: shape)
        .overlay(shape.stroke(Color.white.opacity(0.16), lineWidth: 0.75))
        .glassOverlayShadow(color: .black.opacity(0.28), radius: 12, y: 5)
        // 阴影外扩约 2*radius+y=29pt，面板四周保留充足透明缓冲，消除矩形裁切暗框。
        .padding(.top, Self.topPadding)
        .padding(.bottom, Self.bottomPadding)
        .padding(.horizontal, Self.horizontalPadding)
        .preferredColorScheme(.dark)
    }
}

@MainActor
final class FloatingBadgeController {
    typealias VisibilityPhase = OverlayVisibilityPhase

    nonisolated static let panelCollectionBehavior: NSWindow.CollectionBehavior = [
        .canJoinAllSpaces, .stationary, .fullScreenAuxiliary,
    ]

    /// 气泡定位纯算法（供生产与自测共用）：水平居中于菜单栏图标并在屏幕内夹紧；
    /// 靠边时气泡本体内收，但向上尖角 `tailCenterX` 仍精确对准图标中心。
    nonisolated static func bubbleLayout(bubbleSize: CGSize,
                                         anchor: CGRect,
                                         visibleFrame: CGRect,
                                         insets: EdgeInsets = EdgeInsets(top: 10, leading: 28, bottom: 32, trailing: 28),
                                         cornerRadius: CGFloat = 14,
                                         tailWidth: CGFloat = 14)
        -> (windowFrame: CGRect, bubbleFrame: CGRect, tailCenterX: CGFloat) {
        let gap: CGFloat = 4
        let margin: CGFloat = 10
        let idealX = anchor.midX - bubbleSize.width / 2
        let maxOriginX = max(visibleFrame.minX + margin, visibleFrame.maxX - margin - bubbleSize.width)
        let bubbleX = min(max(idealX, visibleFrame.minX + margin), maxOriginX).rounded()
        let bubbleTop = (min(anchor.minY, visibleFrame.maxY) - gap).rounded()
        let bubbleY = (bubbleTop - bubbleSize.height).rounded()
        let bubbleFrame = CGRect(x: bubbleX, y: bubbleY, width: bubbleSize.width, height: bubbleSize.height)

        let minTail = cornerRadius + tailWidth / 2 + 4
        let maxTail = max(minTail, bubbleSize.width - minTail)
        let tailCenterX = min(max(anchor.midX - bubbleX, minTail), maxTail).rounded()

        let windowFrame = CGRect(
            x: (bubbleX - insets.leading).rounded(),
            y: (bubbleY - insets.bottom).rounded(),
            width: (bubbleSize.width + insets.leading + insets.trailing).rounded(),
            height: (bubbleSize.height + insets.top + insets.bottom).rounded()
        )
        return (windowFrame, bubbleFrame, tailCenterX)
    }

    private var panel: NSPanel?
    private var host: NSHostingView<FloatingBadgeContentView>?
    /// 独立离屏测宽宿主：脱离活动面板同步测量真实非零尺寸，绝不干扰正在 .hiding 的窗口与动画代际。
    private var measureHost: NSHostingView<FloatingBadgeContentView>?
    private let model: AppModel
    private weak var statusController: StatusItemController?
    private var cancellables: Set<AnyCancellable> = []
    private struct RenderSnapshot: Equatable {
        let text: String
        let symbol: String?
        let profileID: String?
        let hudDisplayMode: HUDDisplayMode
        let frontPid: pid_t?
        let anchorRect: CGRect?
    }
    private var lastRenderSnapshot: RenderSnapshot?
    /// 场景切换闪现（gamepad-ux C2：权威生效场景切至专用场景时从菜单栏图标弹出「XX 布局」气泡）
    private var flashUntil: Date?
    private var lastSceneProfileID: String?
    /// 状态面板或右键菜单打开期间暂避气泡，避免与面板重叠。
    private var suppressedByPanel = false
    // T06 4 态机检查与注入接口
    private(set) var visibilityPhase: VisibilityPhase = .hidden
    private(set) var animationGeneration: UInt64 = 0
    /// 仅单测按需开启帧提交记录，生产期默认关闭以防长期运行无界增长。
    var recordFrameHistoryForTest = false
    private(set) var panelFrameHistory: [CGRect] = []
    var currentPanelAlpha: CGFloat { panel?.alphaValue ?? 0 }
    var isPanelOrderedIn: Bool { panel?.isVisible ?? false }
    var hasPendingFlashUntil: Bool { flashUntil != nil }
    var anchorOverride: (() -> (anchor: CGRect, visibleFrame: CGRect)?)?
    var reduceMotionOverride: Bool?
    var measureSizeOverride: (() -> CGSize?)?
    var fadeAnimator: ((WindowFadeAnimationRequest) -> Void)?

    init(model: AppModel, statusController: StatusItemController? = nil) {
        self.model = model
        self.statusController = statusController
        statusController?.onPanelVisibilityChanged = { [weak self] open in
            self?.setSuppressedByPanel(open)
        }
        model.objectWillChange
            .receive(on: DispatchQueue.main)
            .sink { [weak self] _ in
                DispatchQueue.main.async { self?.refresh() }
            }
            .store(in: &cancellables)
        model.$activeScene
            .dropFirst()
            .removeDuplicates()
            .receive(on: DispatchQueue.main)
            .sink { [weak self] scene in self?.noteActiveScene(scene) }
            .store(in: &cancellables)
    }

    func setSuppressedByPanel(_ suppressed: Bool) {
        guard suppressedByPanel != suppressed else { return }
        suppressedByPanel = suppressed
        if suppressed {
            flashUntil = nil
            hide()
        } else {
            refresh()
        }
    }

    /// 权威生效场景变化：切进非全局专用场景（含终端 CLI Agent、YouTube Music 与别名桌面 App）时闪现「<场景名> 布局」1.4s。
    /// TV 专属控制模式（层 2）已有顶部灵动岛跟随切换，不再重叠弹出菜单栏气泡。
    private func noteActiveScene(_ scene: ResolvedScene) {
        guard scene.profileID != "global" else {
            lastSceneProfileID = nil
            return
        }
        guard scene.profileID != lastSceneProfileID else { return }
        lastSceneProfileID = scene.profileID
        guard model.activeLayer != 2 else { return }
        flash(text: "\(scene.displayName) 布局", profileID: scene.profileID)
    }

    func flash(text: String, profileID: String?, duration: TimeInterval = 1.4) {
        guard !suppressedByPanel else {
            // 面板抑制期间绝不写入过期 flashUntil，避免关闭状态面板后阻断后续 refresh()。
            flashUntil = nil
            return
        }
        flashUntil = Date().addingTimeInterval(duration)
        show(text: text, symbol: nil, symbolTint: Color(red: 0.58, green: 0.77, blue: 0.99), profileID: profileID)
        DispatchQueue.main.asyncAfter(deadline: .now() + duration) { [weak self] in
            guard let self, let until = self.flashUntil, Date() >= until else { return }
            self.flashUntil = nil
            self.refresh()
        }
    }

    /// 模式态（安全输入/层/鼠标/语音）由菜单栏图标弹出对话气泡常驻提示（纯文字 + 语义图标 / 场景 Logo，严格零 Emoji）。
    func refresh() {
        if suppressedByPanel || statusController?.isPanelOrMenuOpen == true {
            hide()
            return
        }
        // TV 专属控制模式（层 2）由顶部灵动岛独占呈现，立即收起残留的切场景气泡，杜绝双重弹出。
        if model.activeLayer == 2 && !model.secureInputActive && !model.voiceActive && !model.mouseModeActive {
            flashUntil = nil
            hide()
            return
        }
        // 闪现期间不被常规状态刷新覆盖
        if let until = flashUntil, Date() < until { return }
        if let text = SecureInputTips.badgeText(
            secureInput: model.secureInputActive,
            connected: model.connected,
            suspended: model.remoteSuspended,
            activeLayer: model.activeLayer,
            frontAppName: model.frontAppNameForBadge,
            mouseModeActive: model.mouseModeActive,
            voiceActive: model.voiceActive
        ) {
            let isSecure = model.secureInputActive && model.connected && !model.remoteSuspended
            let symbol: String?
            let tint: Color
            let profileID: String?
            if isSecure {
                symbol = "lock.shield"
                tint = Color(red: 0.58, green: 0.77, blue: 0.99)
                profileID = nil
            } else if model.voiceActive {
                symbol = "mic.fill"
                tint = Color(red: 0.45, green: 0.75, blue: 1.0)
                profileID = nil
            } else if model.mouseModeActive {
                symbol = "cursorarrow.motionlines"
                tint = Color(red: 0.30, green: 0.85, blue: 0.49)
                profileID = nil
            } else if model.activeLayer == 2 {
                symbol = nil
                tint = Color(red: 0.58, green: 0.77, blue: 0.99)
                profileID = model.activeSceneID
            } else {
                symbol = "sparkles"
                tint = Color(red: 0.58, green: 0.77, blue: 0.99)
                profileID = nil
            }
            show(text: text, symbol: symbol, symbolTint: tint, profileID: profileID)
        } else {
            hide()
        }
    }

    private func ensureMeasureHost(initialView: FloatingBadgeContentView) -> NSHostingView<FloatingBadgeContentView> {
        if let measureHost { return measureHost }
        let m = NSHostingView(rootView: initialView)
        m.appearance = NSAppearance(named: .darkAqua)
        self.measureHost = m
        return m
    }

    private func ensurePanel(initialView: FloatingBadgeContentView) -> (NSPanel, NSHostingView<FloatingBadgeContentView>) {
        if let panel, let host { return (panel, host) }
        let h = NSHostingView(rootView: initialView)
        h.appearance = NSAppearance(named: .darkAqua)
        h.wantsLayer = true
        h.layer?.backgroundColor = NSColor.clear.cgColor
        let p = NSPanel(contentRect: .zero,
                        styleMask: [.borderless, .nonactivatingPanel],
                        backing: .buffered, defer: false)
        p.level = .statusBar
        p.isOpaque = false
        p.backgroundColor = .clear
        p.hasShadow = false
        p.ignoresMouseEvents = true
        p.isReleasedWhenClosed = false
        p.collectionBehavior = Self.panelCollectionBehavior
        p.contentView = h
        self.panel = p
        self.host = h
        return (p, h)
    }

    private func effectiveReduceMotion() -> Bool {
        reduceMotionOverride ?? NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
    }

    private func runFade(panel: NSPanel,
                         targetAlpha: CGFloat,
                         duration: TimeInterval,
                         timingName: CAMediaTimingFunctionName,
                         completion: @escaping @MainActor () -> Void) {
        let req = WindowFadeAnimationRequest(
            panel: panel,
            targetAlpha: targetAlpha,
            duration: duration,
            timingName: timingName,
            completion: completion
        )
        if let fadeAnimator {
            fadeAnimator(req)
            return
        }
        NSAnimationContext.runAnimationGroup({ ctx in
            ctx.duration = duration
            ctx.timingFunction = CAMediaTimingFunction(name: timingName)
            panel.animator().alphaValue = targetAlpha
        }, completionHandler: {
            if Thread.isMainThread {
                MainActor.assumeIsolated { completion() }
            } else {
                DispatchQueue.main.async { completion() }
            }
        })
    }

    private func resolveAnchor(frontPid: pid_t?) -> (anchor: CGRect, visibleFrame: CGRect)? {
        if let resolved = statusController?.bubbleAnchor(frontAppPid: frontPid, mode: model.hudDisplayMode) {
            return resolved
        }
        let screens = NSScreen.screens.map { ScreenBox(frame: $0.frame, visibleFrame: $0.visibleFrame) }
        let target = ActiveScreen.current(frontAppPid: frontPid, mode: model.hudDisplayMode) ?? NSScreen.main
        let targetBox = target.map { ScreenBox(frame: $0.frame, visibleFrame: $0.visibleFrame) }
        return StatusItemController.resolveBubbleAnchor(buttonFrame: nil, screens: screens, targetScreen: targetBox)
    }

    func show(text: String, symbol: String? = nil, symbolTint: Color = Color(red: 0.58, green: 0.77, blue: 0.99), profileID: String? = nil) {
        let frontPid = model.services?.keyMapper?.lastExternalApplication?.processIdentifier
        let resolved = anchorOverride?() ?? resolveAnchor(frontPid: frontPid)
        let snapshot = RenderSnapshot(
            text: text,
            symbol: symbol,
            profileID: profileID,
            hudDisplayMode: model.hudDisplayMode,
            frontPid: frontPid,
            anchorRect: resolved?.anchor
        )
        // 1) 无操作去重最先执行（在递增 animationGeneration 之前），防止打断正在 .showing 的完成回调。
        if (visibilityPhase == .visible || visibilityPhase == .showing), lastRenderSnapshot == snapshot {
            return
        }

        // 2) 独立离屏同步测宽并校验有效非零尺寸；退化尺寸直接放弃且绝不递增 animationGeneration。
        let insets = FloatingBadgeContentView.insets
        let probeView = FloatingBadgeContentView(
            text: text,
            symbol: symbol,
            symbolTint: symbolTint,
            profileID: profileID,
            tailCenterX: 64
        )
        let measured: CGSize
        if let overrideSize = measureSizeOverride?() {
            measured = overrideSize
        } else {
            let mHost = ensureMeasureHost(initialView: probeView)
            mHost.rootView = probeView
            mHost.layoutSubtreeIfNeeded()
            measured = mHost.fittingSize
        }
        guard measured.width > insets.leading + insets.trailing,
              measured.height > insets.top + insets.bottom else {
            return
        }

        let bubbleSize = CGSize(
            width: measured.width - insets.leading - insets.trailing,
            height: measured.height - insets.top - insets.bottom
        )
        let tailCenterX: CGFloat
        let targetFrame: CGRect?
        if let resolved {
            let layout = Self.bubbleLayout(
                bubbleSize: bubbleSize,
                anchor: resolved.anchor,
                visibleFrame: resolved.visibleFrame,
                insets: insets,
                cornerRadius: FloatingBadgeContentView.cornerRadius,
                tailWidth: FloatingBadgeContentView.tailWidth
            )
            tailCenterX = layout.tailCenterX
            targetFrame = layout.windowFrame
        } else {
            tailCenterX = (bubbleSize.width / 2).rounded()
            targetFrame = nil
        }

        // 3) 同步更新内容并在 CATransaction(disableActions: true) 内原子提交最终窗口帧。
        let finalView = FloatingBadgeContentView(
            text: text,
            symbol: symbol,
            symbolTint: symbolTint,
            profileID: profileID,
            tailCenterX: tailCenterX
        )
        let (panel, host) = ensurePanel(initialView: finalView)
        host.rootView = finalView
        host.layoutSubtreeIfNeeded()
        if let targetFrame {
            CATransaction.begin()
            CATransaction.setDisableActions(true)
            panel.setFrame(targetFrame, display: true)
            CATransaction.commit()
            if recordFrameHistoryForTest {
                panelFrameHistory.append(targetFrame)
            }
        }
        lastRenderSnapshot = snapshot

        // 4) 4 态机状态迁移 + 整窗级 NSAnimationContext alphaValue 同步淡入。
        let showDuration: TimeInterval = effectiveReduceMotion() ? 0.08 : 0.16
        switch visibilityPhase {
        case .hidden:
            animationGeneration &+= 1
            let gen = animationGeneration
            panel.alphaValue = 0
            panel.orderFrontRegardless()
            visibilityPhase = .showing
            runFade(panel: panel, targetAlpha: 1.0, duration: showDuration, timingName: .easeOut) { [weak self] in
                guard let self, self.animationGeneration == gen else { return }
                self.visibilityPhase = .visible
            }
        case .hiding, .showing:
            animationGeneration &+= 1
            let gen = animationGeneration
            visibilityPhase = .showing
            runFade(panel: panel, targetAlpha: 1.0, duration: showDuration, timingName: .easeOut) { [weak self] in
                guard let self, self.animationGeneration == gen else { return }
                self.visibilityPhase = .visible
            }
        case .visible:
            panel.alphaValue = 1.0
        }
    }

    func hide() {
        guard visibilityPhase == .visible || visibilityPhase == .showing, let panel else { return }
        animationGeneration &+= 1
        let gen = animationGeneration
        lastRenderSnapshot = nil
        visibilityPhase = .hiding
        let hideDuration: TimeInterval = effectiveReduceMotion() ? 0.08 : 0.18
        runFade(panel: panel, targetAlpha: 0.0, duration: hideDuration, timingName: .easeIn) { [weak self, weak panel] in
            guard let self, self.animationGeneration == gen else { return }
            panel?.orderOut(nil)
            self.visibilityPhase = .hidden
        }
    }
}
