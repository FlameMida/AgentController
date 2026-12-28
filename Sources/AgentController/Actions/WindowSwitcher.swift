import AppKit
import ApplicationServices
import CoreGraphics
import ScreenCaptureKit

/// 窗口切换（DESIGN §4.2）：
///   - scope "app"   ：同 app 多窗口循环（AX 枚举 → 下一个 → AXRaise）
///   - scope "global"：全局 MRU 循环（CGWindowList z 序即近似 MRU，取下一窗口 activate + AXRaise）
/// AX 调用失败一律静默降级为 NSRunningApplication.activate()，全程不抛异常。
/// 需要「辅助功能」权限（AXRaise）；无「屏幕录制」权限时窗口标题可能为空，仅影响标题匹配精度。
enum WindowSwitcher {

    static let visibleListOptions: CGWindowListOption = [.optionOnScreenOnly, .excludeDesktopElements]
    static let globalListOptions: CGWindowListOption = [.optionAll, .excludeDesktopElements]

    struct WindowInfo {
        let pid: pid_t
        let windowID: CGWindowID
        let title: String
        var isMinimized: Bool = false
        /// 不在当前桌面（其他 Space）；仅在能判定时为 true
        var onOtherSpace: Bool = false
    }

    /// 窗口过滤的输入（一条 CGWindowList 记录 + 可选的 AX / Space 旁证），纯数据便于单测。
    struct Candidate {
        let pid: pid_t
        let windowID: CGWindowID
        let layer: Int
        let bounds: CGRect
        let alpha: Double
        let isOnscreen: Bool
        let cgTitle: String
        /// 该 App 的 AX 窗口列表是否成功读到（有辅助功能权限且 App 响应）
        let appAXAvailable: Bool
        /// 本窗口对应的 AX 窗口（按 CGWindowID 匹配）；nil = AX 列表里没有它
        let ax: AXMeta?
        /// 本窗口所在 Space 数；nil = 无法判定（私有接口不可用）
        let spaceCount: Int?
    }

    struct AXMeta {
        let role: String?
        let subrole: String?
        let title: String
        let minimized: Bool
    }

    /// 只保留真实的标准窗口并按 CGWindowID 去重（保持 z 序）。
    ///
    /// 根因（0634c19 起「所有 App」改用 `.optionAll`）：该选项还会返回 App 预建 / 已 orderOut
    /// 的缓存窗口、标签拖拽与弹出层等 layer 0 表面，尺寸过滤挡不住，于是一个窗口的 App
    /// 出现多张卡（magpie ×3、Chrome ×2）。判定规则：
    /// 1. layer 0、alpha > 0、尺寸 ≥ 80×60；
    /// 2. 在 AX 窗口列表里：role 为 AXWindow 且 subrole 为 AXStandardWindow / AXDialog（缺省视为标准）；
    /// 3. 不在 AX 列表里：AX 只列当前桌面与最小化窗口，所以
    ///    - 在屏上却不在 AX 列表（App 的 AX 可用）→ 非标准表面，丢弃；
    ///    - 不在屏上 → 只有确认挂在某个 Space（其他桌面）才保留；无法判定 Space 时，
    ///      仅保留有 CG 标题的（与 AX 不可用时的降级一致）。
    nonisolated static func filterStandardWindows(_ cands: [Candidate]) -> [WindowInfo] {
        var seen = Set<CGWindowID>()
        var out: [WindowInfo] = []
        for c in cands {
            guard c.layer == 0, c.alpha > 0, c.bounds.width >= 80, c.bounds.height >= 60,
                  !seen.contains(c.windowID) else { continue }
            var info: WindowInfo?
            if let ax = c.ax {
                let roleOK = ax.role == nil || ax.role == "AXWindow"
                let subOK = ax.subrole == nil || ax.subrole == "AXStandardWindow" || ax.subrole == "AXDialog"
                if roleOK && subOK {
                    info = WindowInfo(pid: c.pid, windowID: c.windowID,
                                      title: ax.title.isEmpty ? c.cgTitle : ax.title,
                                      isMinimized: ax.minimized)
                }
            } else if c.isOnscreen {
                if !c.appAXAvailable {
                    info = WindowInfo(pid: c.pid, windowID: c.windowID, title: c.cgTitle)
                }
            } else if let spaces = c.spaceCount {
                if spaces > 0 {
                    info = WindowInfo(pid: c.pid, windowID: c.windowID, title: c.cgTitle, onOtherSpace: true)
                }
            } else if !c.cgTitle.isEmpty {
                info = WindowInfo(pid: c.pid, windowID: c.windowID, title: c.cgTitle, onOtherSpace: true)
            }
            if let info {
                seen.insert(c.windowID)
                out.append(info)
            }
        }
        return out
    }

    nonisolated static func filterSelfCheck() -> Bool {
        let ctx = TestContext(suite: "actions")
        filterSelfCheck(into: ctx)
        return ctx.failedCount == 0
    }

    nonisolated static func filterSelfCheck(into ctx: TestContext) {
        let r = CGRect(x: 0, y: 0, width: 800, height: 600)
        func c(_ id: CGWindowID, layer: Int = 0, bounds: CGRect = r, alpha: Double = 1, on: Bool,
               title: String = "", ax: AXMeta?, axOK: Bool = true, spaces: Int?) -> Candidate {
            Candidate(pid: 42, windowID: id, layer: layer, bounds: bounds, alpha: alpha, isOnscreen: on,
                      cgTitle: title, appAXAvailable: axOK, ax: ax, spaceCount: spaces)
        }
        let std = AXMeta(role: "AXWindow", subrole: "AXStandardWindow", title: "文档 1", minimized: false)
        let mini = AXMeta(role: "AXWindow", subrole: "AXStandardWindow", title: "", minimized: true)
        let floating = AXMeta(role: "AXWindow", subrole: "AXFloatingWindow", title: "", minimized: false)
        let list = [
            c(1, on: true, ax: std, spaces: 1),                 // 标准窗：保留，标题取 AX
            c(1, on: true, ax: std, spaces: 1),                 // 同 ID 重复：去重
            c(2, on: false, ax: nil, spaces: 0),                // 缓存 / orderOut 幽灵窗：丢
            c(3, on: true, ax: nil, spaces: 1),                 // 在屏但 AX 无此窗（弹出层）：丢
            c(4, on: false, title: "其他桌面", ax: nil, spaces: 1), // 其他桌面：保留
            c(5, on: false, ax: mini, spaces: 1),               // 最小化：保留
            c(6, on: true, ax: floating, spaces: 1),            // 浮动面板：丢
            c(7, bounds: CGRect(x: 0, y: 0, width: 40, height: 40), on: true, ax: std, spaces: 1), // 太小
            c(8, alpha: 0, on: true, ax: std, spaces: 1),       // 透明
            c(9, layer: 3, on: true, ax: std, spaces: 1),       // 非普通层
            c(10, on: true, ax: nil, axOK: false, spaces: nil), // 无 AX 权限：在屏即保留
            c(11, on: false, ax: nil, axOK: false, spaces: nil),// 无 AX、无 Space、无标题：丢
        ]
        let out = filterStandardWindows(list)
        ctx.expect(out.map(\.windowID) == [1, 4, 5, 10], "WindowSwitcher 过滤标准窗口并去重", detail: "\(out.map(\.windowID))")
        ctx.expect(out.count == 4 && out[0].title == "文档 1" && out[1].onOtherSpace && out[2].isMinimized,
                   "WindowSwitcher 保留 AX 标题、跨桌面与最小化标记")
    }

    // MARK: - 纯逻辑（可单测）

    /// 循环取下一个下标（count<=0 时返回 0）。
    static func nextIndex(after i: Int, count: Int) -> Int {
        count <= 0 ? 0 : ((i + 1) % count + count) % count
    }

    /// 从 MRU 候选列表（前到后）里挑全局切换目标：跳过第 0 个（当前前台），有标题的优先。
    static func pickGlobalTarget(_ wins: [WindowInfo]) -> WindowInfo? {
        guard wins.count > 1 else { return nil }
        let rest = wins.dropFirst()
        return rest.first(where: { !$0.title.isEmpty }) ?? rest.first
    }

    // MARK: - 窗口枚举

    /// 当前桌面上的可见窗口（layer 0，z 序前到后 ≈ MRU）。
    static func visibleWindows() -> [WindowInfo] {
        windows(options: visibleListOptions)
    }

    /// 当前用户会话的全部普通 App 窗口，包括其他 Space/桌面和最小化窗口。
    /// `.optionAll` 会返回很多 0×0 helper/menu-bar 表面，因此统一做尺寸和 App 类型过滤。
    static func allWindows() -> [WindowInfo] {
        windows(options: globalListOptions)
    }

    private static func windows(options: CGWindowListOption) -> [WindowInfo] {
        guard let list = CGWindowListCopyWindowInfo(options, kCGNullWindowID)
                as? [[String: Any]] else { return [] }
        let myPid = getpid()
        var axCache: [pid_t: [CGWindowID: AXMeta]?] = [:]
        let cands: [Candidate] = list.compactMap { d in
            guard let layer = d[kCGWindowLayer as String] as? Int, layer == 0,
                  let pid = d[kCGWindowOwnerPID as String] as? pid_t, pid != myPid,
                  let wid = d[kCGWindowNumber as String] as? CGWindowID,
                  let boundsDict = d[kCGWindowBounds as String] as? [String: Any],
                  let bounds = CGRect(dictionaryRepresentation: boundsDict as CFDictionary),
                  bounds.width >= 80, bounds.height >= 60,
                  let app = NSRunningApplication(processIdentifier: pid),
                  app.activationPolicy == .regular, !app.isTerminated else { return nil }
            if axCache[pid] == nil { axCache[pid] = .some(axWindows(pid: pid)) }
            let axMap = axCache[pid] ?? nil
            return Candidate(pid: pid, windowID: wid, layer: layer, bounds: bounds,
                             alpha: (d[kCGWindowAlpha as String] as? Double) ?? 1,
                             isOnscreen: (d[kCGWindowIsOnscreen as String] as? Bool) ?? false,
                             cgTitle: d[kCGWindowName as String] as? String ?? "",
                             appAXAvailable: axMap != nil,
                             ax: axMap?[wid],
                             spaceCount: PrivateWindowServer.spaceCount(for: wid))
        }
        return filterStandardWindows(cands)
    }

    /// 某 App 的 AX 窗口（按 CGWindowID 索引）；AX 不可用或无法映射窗口 ID 时返回 nil。
    private static func axWindows(pid: pid_t) -> [CGWindowID: AXMeta]? {
        guard AXIsProcessTrusted(), PrivateWindowServer.canMapAXWindows else { return nil }
        let axApp = AXUIElementCreateApplication(pid)
        AXUIElementSetMessagingTimeout(axApp, 0.25)
        var winsRef: CFTypeRef?
        guard AXUIElementCopyAttributeValue(axApp, kAXWindowsAttribute as CFString, &winsRef) == .success,
              let wins = winsRef as? [AXUIElement] else { return nil }
        var map: [CGWindowID: AXMeta] = [:]
        for w in wins {
            guard let wid = PrivateWindowServer.windowID(of: w) else { continue }
            map[wid] = AXMeta(role: axString(w, kAXRoleAttribute),
                              subrole: axString(w, kAXSubroleAttribute),
                              title: axString(w, kAXTitleAttribute) ?? "",
                              minimized: axBool(w, kAXMinimizedAttribute))
        }
        // AX 列表为空（部分 Electron / Java App 不暴露窗口）视同 AX 不可用，避免误删真实窗口
        return map.isEmpty ? nil : map
    }

    /// 卡片副标题：真实窗口标题；无标题时按状态给出说明，不重复 App 名。
    static func subtitle(for w: WindowInfo, appName: String) -> String {
        let t = w.title.trimmingCharacters(in: .whitespacesAndNewlines)
        if !t.isEmpty, t != appName { return t }
        if w.isMinimized { return "已最小化" }
        if w.onOtherSpace { return "其他桌面" }
        return "无标题窗口"
    }

    private static func axString(_ el: AXUIElement, _ attr: String) -> String? {
        var v: CFTypeRef?
        guard AXUIElementCopyAttributeValue(el, attr as CFString, &v) == .success else { return nil }
        return v as? String
    }

    private static func axBool(_ el: AXUIElement, _ attr: String) -> Bool {
        var v: CFTypeRef?
        guard AXUIElementCopyAttributeValue(el, attr as CFString, &v) == .success else { return false }
        return (v as? Bool) ?? false
    }

    // MARK: - 执行入口

    static func cycle(scope: String) {
        scope == "global" ? cycleGlobal() : cycleApp()
    }

    /// 同 app 窗口循环：AX 枚举窗口 → 当前 focused 的下一个 → raise。失败降级 activate。
    private static func cycleApp() {
        guard let app = NSWorkspace.shared.frontmostApplication else { return }
        let axApp = AXUIElementCreateApplication(app.processIdentifier)
        var winsRef: CFTypeRef?
        guard AXUIElementCopyAttributeValue(axApp, kAXWindowsAttribute as CFString, &winsRef) == .success,
              let wins = winsRef as? [AXUIElement], wins.count > 1 else {
            app.activate()   // 降级：单窗口或 AX 不可用
            return
        }
        var focusedRef: CFTypeRef?
        var current = 0
        if AXUIElementCopyAttributeValue(axApp, kAXFocusedWindowAttribute as CFString, &focusedRef) == .success,
           let f = focusedRef {
            current = wins.firstIndex(where: { CFEqual($0, f) }) ?? 0
        }
        raise(wins[nextIndex(after: current, count: wins.count)], app: app)
    }

    /// 全局 MRU 循环：z 序第二个（≈上一个用过的）窗口所属 app 前置 + 按标题 AXRaise 精确定位。
    private static func cycleGlobal() {
        guard let target = pickGlobalTarget(allWindows()),
              let app = NSRunningApplication(processIdentifier: target.pid) else { return }
        activateApplication(app) { activeApp in
            raiseMatchingWindow(target, app: activeApp)
        }
    }

    /// AXRaise + activate；AX 失败静默（activate 已保证 app 前置）。
    private static func raise(_ window: AXUIElement, app: NSRunningApplication) {
        AXUIElementPerformAction(window, kAXRaiseAction as CFString)
        app.activate()
    }

    // MARK: - M5 v2 窗口选择器数据源与激活

    /// 选择器条目：CGWindowList 窗口 + 所属 App 的展示信息。
    struct PickerEntry {
        let window: WindowInfo
        let appName: String
        let bundleID: String?
    }

    /// 窗口选择器初始默认选中下标：候选 >= 2 时默认指向索引 1（上一个窗口，按 OK 立即切回）。
    static func initialPickerIndex(count: Int) -> Int {
        count >= 2 ? 1 : 0
    }

    /// 纯过滤逻辑：把统一窗口源按 scope 与 frontPid 过滤为 PickerEntry（可单测）。
    /// 「当前 App」与「全局」统一基于完整标准窗口集（保留跨桌面与最小化窗口）。
    static func pickerEntries(
        from windows: [WindowInfo],
        currentAppOnly: Bool,
        frontPid: pid_t?,
        appLookup: (pid_t) -> (name: String, bundleID: String?)?
    ) -> [PickerEntry] {
        windows.compactMap { info in
            if currentAppOnly, info.pid != frontPid { return nil }
            guard let app = appLookup(info.pid) else { return nil }
            return PickerEntry(window: info, appName: app.name, bundleID: app.bundleID)
        }
    }

    /// 选择器候选（z 序前到后 ≈ MRU）。
    /// - currentAppOnly=true：只列 pid == frontPid 的窗口（范围「当前 App」，含跨桌面与最小化）。
    /// - false：当前用户会话的所有 App 窗口，跨全部 Space/桌面。
    static func pickerEntries(currentAppOnly: Bool, frontPid: pid_t?) -> [PickerEntry] {
        pickerEntries(from: allWindows(), currentAppOnly: currentAppOnly, frontPid: frontPid) { pid in
            guard let app = NSRunningApplication(processIdentifier: pid) else { return nil }
            return (app.localizedName ?? "未知应用", app.bundleIdentifier)
        }
    }

    /// 激活指定窗口：app 前置 + 按标题 AXRaise 精确定位（复用全局切换的成熟逻辑）。
    static func activate(_ target: WindowInfo) {
        guard let app = NSRunningApplication(processIdentifier: target.pid) else { return }
        activateApplication(app) { activeApp in
            raiseMatchingWindow(target, app: activeApp)
        }
    }

    /// 跨 App 激活统一入口。macOS 的协作式激活不保证一个后台 accessory App 直接
    /// 调用 target.activate() 能拿到焦点；NSWorkspace 会代表当前前台 App 完成交接。
    static func activateApplication(_ app: NSRunningApplication,
                                    completion: ((NSRunningApplication) -> Void)? = nil) {
        if app.isActive {
            completion?(app)
            return
        }
        guard let url = app.bundleURL else {
            _ = app.activate(options: [.activateAllWindows])
            completion?(app)
            return
        }
        let config = NSWorkspace.OpenConfiguration()
        config.activates = true
        config.allowsRunningApplicationSubstitution = true
        NSWorkspace.shared.openApplication(at: url, configuration: config) { running, error in
            DispatchQueue.main.async {
                let activated = running ?? app
                if error != nil {
                    _ = app.activate(options: [.activateAllWindows])
                }
                completion?(activated)
            }
        }
    }

    /// App 已前置后，按标题精确 raise 目标窗口；无标题/无 AX 权限时 App 前置即降级成果。
    private static func raiseMatchingWindow(_ target: WindowInfo, app: NSRunningApplication) {
        let axApp = AXUIElementCreateApplication(app.processIdentifier)
        var winsRef: CFTypeRef?
        guard AXUIElementCopyAttributeValue(axApp, kAXWindowsAttribute as CFString, &winsRef) == .success,
              let wins = winsRef as? [AXUIElement] else { return }
        // 优先按 CGWindowID 精确匹配（同名窗口、无标题窗口也能定位）；最小化的先还原
        if let w = wins.first(where: { PrivateWindowServer.windowID(of: $0) == target.windowID }) {
            if axBool(w, kAXMinimizedAttribute) {
                AXUIElementSetAttributeValue(w, kAXMinimizedAttribute as CFString, kCFBooleanFalse)
            }
            AXUIElementPerformAction(w, kAXRaiseAction as CFString)
            return
        }
        guard !target.title.isEmpty else { return }
        for w in wins {
            var t: CFTypeRef?
            if AXUIElementCopyAttributeValue(w, kAXTitleAttribute as CFString, &t) == .success,
               let s = t as? String, s == target.title {
                AXUIElementPerformAction(w, kAXRaiseAction as CFString)
                return
            }
        }
    }
}

/// 窗口选择器「屏幕录制」一次性非侵入提醒策略（纯函数，供 UI 与自测共用）。
enum WindowPickerPromptPolicy {
    static func shouldShowReminder(screenRecordingGranted: Bool, dismissed: Bool) -> Bool {
        !screenRecordingGranted && !dismissed
    }
}

/// 基于 macOS 14+ ScreenCaptureKit 与 WindowServer 多级兜底的实时窗口缩略图捕获器：
/// 严格受 `CGPreflightScreenCaptureAccess()` 只读门控，绝不静默弹系统授权窗；
/// 主路径使用 ScreenCaptureKit（无阴影），跨桌面/台前调度/最小化/Qt 等 SCK 失败或产出空白帧时，
/// 自动降级至 SkyLight 硬件缓冲与 CGWindowListCreateImage 兜底，并经过空白/全透明帧质量门禁，
/// 杜绝把空白灰块写入卡片；同时跨次打开保留有效缩略图缓存并并发捕获最多 48 个窗口。
@MainActor
final class WindowPreviewCapturer {
    /// 首轮捕获前的动画稳定延迟（ms），避开 Mission Control / 切桌面过渡期间的倾斜变形帧。
    nonisolated static let initialSettleDelayMs: UInt64 = 140
    /// 窗口选择器打开期间的实时画面刷新周期（ms）。
    nonisolated static let liveRefreshIntervalMs: UInt64 = 650
    /// 最多跟踪窗口数（放宽至 48，避免 16 个以后的窗口永不捕获）。
    nonisolated static let maxTrackedWindows = 48
    /// 并发捕获度（平衡响应速度与 WindowServer/GPU 负载）。
    nonisolated static let maxConcurrentCaptures = 4

    private var cache: [CGWindowID: NSImage] = [:]
    private var activeTask: Task<Void, Never>?
    private var frontWarmTask: Task<Void, Never>?
    private var trackedIDs: [CGWindowID] = []
    private var prioritizedIDs: [CGWindowID] = []

    /// 关闭窗口选择器时仅停止后台轮询，保留已捕获的有效缩略图供下次跨桌面/最小化窗口秒显。
    func stopCapturing() {
        activeTask?.cancel()
        activeTask = nil
        trackedIDs.removeAll()
        prioritizedIDs.removeAll()
    }

    /// 完全清空会话状态与缩略图缓存（自测或主动重置用）。
    func resetSession() {
        stopCapturing()
        frontWarmTask?.cancel()
        frontWarmTask = nil
        cache.removeAll()
    }

    /// 前台应用稳定后主动缓存一张平直状态缩略图（台前调度下窗口退回左侧栏后系统会施加 3D 透视倾斜，
    /// 提前在平直前台态缓存有效画面可保证打开窗口选择器时依然展示清晰平直预览）。
    func warmFrontmostWindowCache(for pid: pid_t) {
        guard CGPreflightScreenCaptureAccess(), pid > 0, pid != getpid() else { return }
        frontWarmTask?.cancel()
        frontWarmTask = Task { [weak self] in
            // 等待台前调度切窗动画完全平展稳定
            try? await Task.sleep(nanoseconds: 420_000_000)
            guard !Task.isCancelled, let self else { return }
            let wins = WindowSwitcher.visibleWindows().filter { $0.pid == pid }
            guard let frontWin = wins.first else { return }
            let content = try? await SCShareableContent.excludingDesktopWindows(true, onScreenWindowsOnly: true)
            guard !Task.isCancelled else { return }
            let scWin = content?.windows.first(where: { $0.windowID == frontWin.windowID })
            if let cgImg = await Self.captureSingleWindow(wid: frontWin.windowID, scWindow: scWin) {
                guard !Task.isCancelled else { return }
                let nsImg = NSImage(cgImage: cgImg, size: NSSize(width: cgImg.width, height: cgImg.height))
                self.cache[frontWin.windowID] = nsImg
            }
        }
    }

    func cachedImage(for windowID: CGWindowID) -> NSImage? {
        cache[windowID]
    }

    /// 方向键移动选中项时更新优先刷新窗口（当前选中 + 相邻可见卡片优先实时刷新）。
    func updatePrioritizedIDs(_ ids: [CGWindowID]) {
        prioritizedIDs = ids
    }

    /// 计算按窗口真实宽高比缩放的缩略图尺寸，避免拉伸变形或捕获退化小窗。
    nonisolated static func capturePixelSize(for frame: CGRect,
                                             maxWidth: Int = 360,
                                             maxHeight: Int = 220) -> (width: Int, height: Int)? {
        guard frame.width >= 24, frame.height >= 24 else { return nil }
        let scale = min(Double(maxWidth) / Double(frame.width),
                        Double(maxHeight) / Double(frame.height))
        let w = max(64, Int((Double(frame.width) * scale).rounded()))
        let h = max(48, Int((Double(frame.height) * scale).rounded()))
        return (min(maxWidth, w), min(maxHeight, h))
    }

    /// 质量门禁（纯函数，可供自测）：将候选图像下采样到 16×16 RGBA 网格，
    /// 拦截全透明幽灵帧与零细节单色纯灰/纯黑空白帧，避免覆盖卡片原有的原生窗口结构占位图。
    nonisolated static func isMeaningfulImage(_ image: CGImage) -> Bool {
        guard image.width >= 16, image.height >= 16 else { return false }
        let sampleW = 16
        let sampleH = 16
        var pixels = [UInt8](repeating: 0, count: sampleW * sampleH * 4)
        let colorSpace = CGColorSpaceCreateDeviceRGB()
        let bitmapInfo = CGImageAlphaInfo.premultipliedLast.rawValue | CGBitmapInfo.byteOrder32Big.rawValue
        let drawn: Bool = pixels.withUnsafeMutableBytes { raw -> Bool in
            guard let base = raw.baseAddress,
                  let ctx = CGContext(data: base,
                                      width: sampleW,
                                      height: sampleH,
                                      bitsPerComponent: 8,
                                      bytesPerRow: sampleW * 4,
                                      space: colorSpace,
                                      bitmapInfo: bitmapInfo) else { return false }
            ctx.interpolationQuality = .low
            ctx.draw(image, in: CGRect(x: 0, y: 0, width: sampleW, height: sampleH))
            return true
        }
        guard drawn else { return false }

        var visibleCount = 0
        var minR: UInt8 = 255, maxR: UInt8 = 0
        var minG: UInt8 = 255, maxG: UInt8 = 0
        var minB: UInt8 = 255, maxB: UInt8 = 0
        for i in stride(from: 0, to: pixels.count, by: 4) {
            let a = pixels[i + 3]
            guard a >= 20 else { continue }
            visibleCount += 1
            let r = pixels[i], g = pixels[i + 1], b = pixels[i + 2]
            if r < minR { minR = r }; if r > maxR { maxR = r }
            if g < minG { minG = g }; if g > maxG { maxG = g }
            if b < minB { minB = b }; if b > maxB { maxB = b }
        }
        // 至少 10% 采样像素可见，且 RGB 通道总跨度达到阈值（排除纯灰/纯黑/纯白无内容画布）
        guard visibleCount >= (sampleW * sampleH) / 10 else { return false }
        let spread = Int(maxR - minR) + Int(maxG - minG) + Int(maxB - minB)
        return spread >= 18
    }

    /// 台前调度透视倾斜 / 切窗过渡态变形帧检测（纯函数，可供自测）：
    /// 正常平直 macOS 窗口在 32×32 alpha 采样网格中左右边缘的垂直不透明跨度与上下边界严格对称；
    /// 台前调度左侧/右侧缩略图与切窗动画帧因 3D 透视变形，一侧上下收缩并在四角产生明显透明楔形空隙。
    nonisolated static func isPerspectiveDistortedImage(_ image: CGImage) -> Bool {
        guard image.width >= 32, image.height >= 32 else { return false }
        let grid = 32
        var pixels = [UInt8](repeating: 0, count: grid * grid * 4)
        let colorSpace = CGColorSpaceCreateDeviceRGB()
        let bitmapInfo = CGImageAlphaInfo.premultipliedLast.rawValue | CGBitmapInfo.byteOrder32Big.rawValue
        let drawn: Bool = pixels.withUnsafeMutableBytes { raw -> Bool in
            guard let base = raw.baseAddress,
                  let ctx = CGContext(data: base,
                                      width: grid,
                                      height: grid,
                                      bitsPerComponent: 8,
                                      bytesPerRow: grid * 4,
                                      space: colorSpace,
                                      bitmapInfo: bitmapInfo) else { return false }
            ctx.interpolationQuality = .low
            ctx.draw(image, in: CGRect(x: 0, y: 0, width: grid, height: grid))
            return true
        }
        guard drawn else { return false }

        let alphaThreshold: UInt8 = 32
        func alphaAt(_ x: Int, _ y: Int) -> UInt8 {
            pixels[(y * grid + x) * 4 + 3]
        }

        func columnSpan(_ x: Int) -> (top: Int, bottom: Int)? {
            var top = -1
            var bottom = -1
            for y in 0..<grid {
                if alphaAt(x, y) >= alphaThreshold {
                    if top == -1 { top = y }
                    bottom = y
                }
            }
            guard top != -1 else { return nil }
            return (top, bottom)
        }

        func rowSpan(_ y: Int) -> (left: Int, right: Int)? {
            var left = -1
            var right = -1
            for x in 0..<grid {
                if alphaAt(x, y) >= alphaThreshold {
                    if left == -1 { left = x }
                    right = x
                }
            }
            guard left != -1 else { return nil }
            return (left, right)
        }

        func median(_ values: [Int]) -> Int {
            let s = values.sorted()
            return s[s.count / 2]
        }

        // 取远离窗口圆角的左右内部采样列（10%–18% 与 82%–90%）比对垂直跨度与上下斜率
        let leftCols = [3, 4, 5].compactMap(columnSpan)
        let rightCols = [26, 27, 28].compactMap(columnSpan)
        guard leftCols.count >= 2, rightCols.count >= 2 else { return true }

        let leftTop = median(leftCols.map(\.top))
        let leftBottom = median(leftCols.map(\.bottom))
        let rightTop = median(rightCols.map(\.top))
        let rightBottom = median(rightCols.map(\.bottom))
        let leftHeight = leftBottom - leftTop + 1
        let rightHeight = rightBottom - rightTop + 1

        let topDiff = abs(leftTop - rightTop)
        let bottomDiff = abs(leftBottom - rightBottom)
        let heightDiff = abs(leftHeight - rightHeight)

        // 1) 台前调度透视梯形或显著倾斜边（≥ ~9% 高度差或上下边同时明显倾斜）
        if heightDiff >= 3 || topDiff >= 3 || bottomDiff >= 3 || (topDiff >= 2 && bottomDiff >= 2) {
            return true
        }

        // 2) 垂直方向梯形或显著水平错切（如最小化/切屏过渡态）
        let topRows = [3, 4, 5].compactMap(rowSpan)
        let bottomRows = [26, 27, 28].compactMap(rowSpan)
        guard topRows.count >= 2, bottomRows.count >= 2 else { return true }

        let topLeft = median(topRows.map(\.left))
        let topRight = median(topRows.map(\.right))
        let bottomLeft = median(bottomRows.map(\.left))
        let bottomRight = median(bottomRows.map(\.right))
        let topWidth = topRight - topLeft + 1
        let bottomWidth = bottomRight - bottomLeft + 1

        if abs(topWidth - bottomWidth) >= 4
            || (abs(topLeft - bottomLeft) >= 3 && abs(topRight - bottomRight) >= 3) {
            return true
        }

        return false
    }

    /// 综合画面质量门禁：必须有真实内容且非台前调度/切窗过渡态透视变形帧。
    nonisolated static func isAcceptableWindowPreview(_ image: CGImage) -> Bool {
        isMeaningfulImage(image) && !isPerspectiveDistortedImage(image)
    }

    /// 将高分辨率兜底抓图按比例缩放到缩略图上限（360×220），控制内存占用。
    nonisolated static func downscaledThumbnail(_ image: CGImage,
                                                maxWidth: Int = 360,
                                                maxHeight: Int = 220) -> CGImage {
        guard image.width > maxWidth || image.height > maxHeight,
              let size = capturePixelSize(for: CGRect(x: 0, y: 0, width: image.width, height: image.height),
                                          maxWidth: maxWidth, maxHeight: maxHeight) else {
            return image
        }
        let colorSpace = CGColorSpaceCreateDeviceRGB()
        let bitmapInfo = CGImageAlphaInfo.premultipliedLast.rawValue | CGBitmapInfo.byteOrder32Big.rawValue
        guard let ctx = CGContext(data: nil,
                                  width: size.width,
                                  height: size.height,
                                  bitsPerComponent: 8,
                                  bytesPerRow: 0,
                                  space: colorSpace,
                                  bitmapInfo: bitmapInfo) else {
            return image
        }
        ctx.interpolationQuality = .medium
        ctx.draw(image, in: CGRect(x: 0, y: 0, width: size.width, height: size.height))
        return ctx.makeImage() ?? image
    }

    /// 兼容旧调用入口，内部启动避开过渡帧的并发实时预览捕获循环。
    func capturePreviews(for windowIDs: [CGWindowID],
                         prioritizedIDs: [CGWindowID] = [],
                         pruneMissingFromCache: Bool = true,
                         onUpdate: @escaping @MainActor (CGWindowID, NSImage) -> Void) {
        activeTask?.cancel()
        activeTask = nil
        trackedIDs = Array(windowIDs.prefix(Self.maxTrackedWindows))
        self.prioritizedIDs = prioritizedIDs
        // 仅在全局范围列表下清理已关闭窗口的旧缓存；切到「当前 App」范围时保留其他 App 提前缓存好的平直缩略图。
        if pruneMissingFromCache {
            let liveSet = Set(trackedIDs)
            cache = cache.filter { liveSet.contains($0.key) }
        }
        guard CGPreflightScreenCaptureAccess(), !trackedIDs.isEmpty else { return }

        // 先立即回填当前已有缓存，避免切范围或重开选择器时闪烁
        for wid in trackedIDs {
            if let cached = cache[wid] {
                onUpdate(wid, cached)
            }
        }

        activeTask = Task { [weak self] in
            defer { self?.activeTask = nil }
            // 短暂等待窗口切换/桌面动画稳定，避免把切窗途中的倾斜动画帧截进预览图。
            try? await Task.sleep(nanoseconds: Self.initialSettleDelayMs * 1_000_000)
            var isFirstPass = true
            while !Task.isCancelled {
                guard let self else { return }
                let ordered = self.orderedTargets(fullPass: isFirstPass)
                isFirstPass = false
                if !ordered.isEmpty {
                    await self.captureBatch(ordered, onUpdate: onUpdate)
                }
                guard !Task.isCancelled else { return }
                try? await Task.sleep(nanoseconds: Self.liveRefreshIntervalMs * 1_000_000)
            }
        }
    }

    /// 首轮捕获全部可见候选窗（优先当前选中与相邻窗）；后续实时刷新优先更新焦点邻域及此前未成功的窗口。
    private func orderedTargets(fullPass: Bool) -> [CGWindowID] {
        var seen = Set<CGWindowID>()
        var result: [CGWindowID] = []
        for wid in prioritizedIDs where trackedIDs.contains(wid) && seen.insert(wid).inserted {
            result.append(wid)
        }
        if fullPass {
            for wid in trackedIDs where seen.insert(wid).inserted {
                result.append(wid)
            }
        } else {
            // 尚未捕获到实图的窗口持续补采；已捕获的非焦点窗口轮询降频
            for wid in trackedIDs where cache[wid] == nil && seen.insert(wid).inserted {
                result.append(wid)
            }
            for wid in trackedIDs.prefix(6) where seen.insert(wid).inserted {
                result.append(wid)
            }
        }
        return result
    }

    /// 单窗口三级捕获（脱离主线程并发执行）：优先全尺寸硬件表面与 SCK，严格拦截台前调度倾斜/过渡变形帧。
    nonisolated private static func captureSingleWindow(wid: CGWindowID, scWindow: SCWindow?) async -> CGImage? {
        // Tier 1: ScreenCaptureKit 官方主路径（开启去阴影；若命中台前调度倾斜缩略图则由变形门禁拦截并自动降级）
        if let scWindow, let pixelSize = capturePixelSize(for: scWindow.frame) {
            let filter = SCContentFilter(desktopIndependentWindow: scWindow)
            let cfg = SCStreamConfiguration()
            cfg.width = pixelSize.width
            cfg.height = pixelSize.height
            cfg.scalesToFit = true
            cfg.showsCursor = false
            cfg.ignoreShadowsSingleWindow = true
            if let cgImg = try? await SCScreenshotManager.captureImage(
                contentFilter: filter,
                configuration: cfg
            ), isAcceptableWindowPreview(cgImg) {
                return cgImg
            }
        }
        guard !Task.isCancelled else { return nil }
        // Tier 2: SkyLight 硬件合成缓冲（带 fullSize 1<<19 优先拉取未经台前调度缩放/倾斜的原尺寸表面）
        if let hwImg = PrivateWindowServer.captureWindowHardwareImage(
            windowID: wid,
            validator: { isAcceptableWindowPreview($0) }
        ) {
            return downscaledThumbnail(hwImg)
        }
        guard !Task.isCancelled else { return nil }
        // Tier 3: 动态 CoreGraphics 窗口抓图兜底（仅在已授屏幕录制权限前提下调用）
        if let legacyImg = PrivateWindowServer.captureWindowLegacyImage(windowID: wid),
           isAcceptableWindowPreview(legacyImg) {
            return downscaledThumbnail(legacyImg)
        }
        return nil
    }

    private func captureBatch(_ targets: [CGWindowID],
                              onUpdate: @escaping @MainActor (CGWindowID, NSImage) -> Void) async {
        // SCShareableContent 可能偶发抛错或遗漏部分窗口，失败时仍继续允许 Tier 2/3 兜底补采。
        let content = try? await SCShareableContent.excludingDesktopWindows(true, onScreenWindowsOnly: false)
        guard !Task.isCancelled else { return }
        // 系统在跨桌面或窗口过渡态可能返回重复 windowID，使用 uniquingKeysWith 防御崩溃。
        let byID = Dictionary((content?.windows ?? []).map { ($0.windowID, $0) },
                              uniquingKeysWith: { first, _ in first })

        await withTaskGroup(of: (CGWindowID, CGImage?).self) { group in
            var nextIdx = 0
            let limit = min(Self.maxConcurrentCaptures, targets.count)
            while nextIdx < limit {
                let wid = targets[nextIdx]
                let scw = byID[wid]
                nextIdx += 1
                group.addTask {
                    let img = await Self.captureSingleWindow(wid: wid, scWindow: scw)
                    return (wid, img)
                }
            }
            for await (wid, cgImg) in group {
                if !Task.isCancelled, let cgImg {
                    let nsImg = NSImage(cgImage: cgImg, size: NSSize(width: cgImg.width, height: cgImg.height))
                    cache[wid] = nsImg
                    onUpdate(wid, nsImg)
                }
                if !Task.isCancelled, nextIdx < targets.count {
                    let nextWID = targets[nextIdx]
                    let scw = byID[nextWID]
                    nextIdx += 1
                    group.addTask {
                        let img = await Self.captureSingleWindow(wid: nextWID, scWindow: scw)
                        return (nextWID, img)
                    }
                }
            }
        }
    }
}

/// 窗口服务器私有与动态兼容接口（运行时 dlsym 解析，缺失即降级为纯公开 API 行为，不影响链接）。
/// - `_AXUIElementGetWindow`：AX 窗口 → CGWindowID（AltTab / Hammerspoon 等长期使用）。
/// - `CGSCopySpacesForWindows`：窗口所在 Space；orderOut 的缓存窗口不属于任何 Space。
/// - `SLSHWCaptureWindowList` / `CGSHWCaptureWindowList` / `CGWindowListCreateImage`：
///   在已获屏幕录制权限前提下，为 SCK 失败/空白的跨桌面与台前调度窗口提供硬件缓冲抓图兜底。
enum PrivateWindowServer {
    private typealias AXGetWindowFn = @convention(c) (AXUIElement, UnsafeMutablePointer<CGWindowID>) -> AXError
    private typealias MainConnFn = @convention(c) () -> Int32
    private typealias CopySpacesFn = @convention(c) (Int32, Int32, CFArray) -> Unmanaged<CFArray>?
    private typealias HWCaptureWindowListFn = @convention(c) (Int32, UnsafePointer<CGWindowID>, Int32, UInt32) -> Unmanaged<CFArray>?
    private typealias LegacyCreateImageFn = @convention(c) (CGRect, UInt32, CGWindowID, UInt32) -> Unmanaged<CGImage>?

    private static func sym(_ name: String) -> UnsafeMutableRawPointer? {
        let h = UnsafeMutableRawPointer(bitPattern: -2)   // RTLD_DEFAULT
        if let p = dlsym(h, name) { return p }
        if let sky = dlopen("/System/Library/PrivateFrameworks/SkyLight.framework/SkyLight", RTLD_LAZY) {
            return dlsym(sky, name)
        }
        return nil
    }

    private static let axGetWindow: AXGetWindowFn? =
        sym("_AXUIElementGetWindow").map { unsafeBitCast($0, to: AXGetWindowFn.self) }
    private static let mainConn: MainConnFn? =
        (sym("CGSMainConnectionID") ?? sym("SLSMainConnectionID")).map { unsafeBitCast($0, to: MainConnFn.self) }
    private static let copySpaces: CopySpacesFn? =
        (sym("CGSCopySpacesForWindows") ?? sym("SLSCopySpacesForWindows")).map { unsafeBitCast($0, to: CopySpacesFn.self) }
    private static let hwCaptureList: HWCaptureWindowListFn? =
        (sym("SLSHWCaptureWindowList") ?? sym("CGSHWCaptureWindowList")).map { unsafeBitCast($0, to: HWCaptureWindowListFn.self) }
    private static let legacyCreateImage: LegacyCreateImageFn? =
        sym("CGWindowListCreateImage").map { unsafeBitCast($0, to: LegacyCreateImageFn.self) }

    static var canMapAXWindows: Bool { axGetWindow != nil }

    static func windowID(of el: AXUIElement) -> CGWindowID? {
        guard let f = axGetWindow else { return nil }
        var wid: CGWindowID = 0
        return f(el, &wid) == .success && wid != 0 ? wid : nil
    }

    /// 窗口挂在几个 Space 上（7 = 所有 Space 类型）；接口不可用返回 nil。
    static func spaceCount(for wid: CGWindowID) -> Int? {
        guard let conn = mainConn, let copy = copySpaces else { return nil }
        let arr = [NSNumber(value: wid)] as CFArray
        guard let spaces = copy(conn(), 7, arr)?.takeRetainedValue() as? [Any] else { return nil }
        return spaces.count
    }

    /// 从 WindowServer 硬件合成缓冲抓取单窗预览图（绕开跨桌面/台前调度裁剪与透视缩放，需已授屏幕录制权限）。
    static func captureWindowHardwareImage(windowID: CGWindowID,
                                           validator: ((CGImage) -> Bool)? = nil) -> CGImage? {
        guard CGPreflightScreenCaptureAccess(),
              let conn = mainConn, let capture = hwCaptureList else { return nil }
        var wid = windowID
        // fullSize(1<<19) | ignoreGlobalClipShape(1<<11) | nominalResolution(1<<9) 优先拉取未经台前调度倾斜的原尺寸画面。
        let fullSize: UInt32 = 1 << 19
        let ignoreGlobalClipShape: UInt32 = 1 << 11
        let nominalResolution: UInt32 = 1 << 9
        let optionCandidates: [UInt32] = [
            fullSize | ignoreGlobalClipShape | nominalResolution,
            fullSize | ignoreGlobalClipShape,
            ignoreGlobalClipShape | nominalResolution,
            nominalResolution,
            0,
        ]
        let cid = conn()
        for opts in optionCandidates {
            let arr = withUnsafePointer(to: &wid) { ptr in
                capture(cid, ptr, 1, opts)?.takeRetainedValue()
            }
            if let cfArr = arr, CFArrayGetCount(cfArr) > 0,
               let raw = CFArrayGetValueAtIndex(cfArr, 0) {
                let cfObj = Unmanaged<CFTypeRef>.fromOpaque(raw).takeUnretainedValue()
                if CFGetTypeID(cfObj) == CGImage.typeID {
                    let img = (cfObj as! CGImage)
                    if validator?(img) ?? true {
                        return img
                    }
                }
            }
        }
        return nil
    }

    /// 动态调用 CGWindowListCreateImage 兜底抓单窗（仅在已授屏幕录制权限前提下调用）。
    static func captureWindowLegacyImage(windowID: CGWindowID) -> CGImage? {
        guard CGPreflightScreenCaptureAccess(),
              let fn = legacyCreateImage else { return nil }
        // kCGWindowImageBoundsIgnoreFraming (1<<0) | kCGWindowImageNominalResolution (1<<4)
        let imgOpts: UInt32 = (1 << 0) | (1 << 4)
        let listOpts: UInt32 = CGWindowListOption.optionIncludingWindow.rawValue
        return fn(.null, listOpts, windowID, imgOpts)?.takeRetainedValue()
    }
}
