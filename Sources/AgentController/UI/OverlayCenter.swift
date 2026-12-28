import AppKit
import QuartzCore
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
    /// 危险动作（退出当前 App / 锁定屏幕 / 显示器睡眠）：需持续按住 OK 或左键 3.0s 向上填满确认，杜绝单手误触。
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
        .init(title: "打开 AgentController 设置", symbol: "gearshape",     action: .overlay("open_settings")),
        .init(title: "退出当前 App", symbol: "escape",                    action: .keyStroke(key: "q", mods: ["left_cmd"]), dangerous: true),
        .init(title: "锁定屏幕",     symbol: "lock",                      action: .system("lock_screen"), dangerous: true),
        .init(title: "显示器睡眠",   symbol: "moon.zzz",                  action: .system("display_sleep"), dangerous: true),
    ]
    /// 常规区列数：9 个常规项 = 3×3；3 个危险项独立一行。
    static let columns = 3
    /// 危险项 OK / 鼠标左键按住确认时长（DESIGN.md 3.0s 向上填满安全确认）。
    static let confirmHoldSeconds: TimeInterval = 3.0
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

// MARK: - 高危按住确认状态与轮盘最短弧旋转纯逻辑

/// 系统功能菜单高危项 3.0s 持续按住状态（同时支持实时计时、安全取消回弹与快照确定性进度注入）。
struct DangerHoldState: Equatable, Sendable {
    var activeIndex: Int?
    var startedAt: Date?
    var duration: TimeInterval = SystemMenuCatalog.confirmHoldSeconds
    /// 仅快照渲染使用：锁定静态填充比例（0.0...1.0）；常规交互为 nil。
    var fixedProgress: Double? = nil

    static let idle = DangerHoldState()

    var isConfirming: Bool { activeIndex != nil }

    func progress(at now: Date = Date(), for index: Int) -> Double {
        guard activeIndex == index else { return 0 }
        if let fixed = fixedProgress {
            return min(1.0, max(0.0, fixed))
        }
        guard let startedAt, duration > 0 else { return 0 }
        let elapsed = max(0, now.timeIntervalSince(startedAt))
        return min(1.0, elapsed / duration)
    }

    func remainingSeconds(at now: Date = Date(), for index: Int) -> TimeInterval {
        let p = progress(at: now, for: index)
        return max(0, duration * (1.0 - p))
    }

    func countdownLabel(at now: Date = Date(), for index: Int) -> String {
        guard activeIndex == index else { return "按住 3 秒" }
        let p = progress(at: now, for: index)
        if p >= 1.0 { return "已确认触发" }
        let rem = remainingSeconds(at: now, for: index)
        return String(format: "还需 %.1fs", max(0.1, rem))
    }
}

/// 液态玻璃 App 轮盘最短弧累进旋转算法：跨首尾（如 7→0 / 0→7）沿同向连续累进角度，杜绝 315° 反向大回弹。
enum AppWheelRotation {
    static let maxNodesPerPage = 10

    struct PageSlice: Equatable, Sendable {
        let pageIndex: Int
        let pageCount: Int
        let startIndex: Int
        let endIndex: Int
        let localIndex: Int

        var count: Int { max(0, endIndex - startIndex) }
    }

    /// 计算任意数量运行中应用在当前页上的切片与局部下标（≤ maxNodesPerPage 时为单页，超出时无缝翻页）。
    static func pageSlice(totalCount: Int, selectedIndex: Int, pageSize: Int = maxNodesPerPage) -> PageSlice {
        guard totalCount > 0, pageSize > 0 else {
            return PageSlice(pageIndex: 0, pageCount: 1, startIndex: 0, endIndex: 0, localIndex: 0)
        }
        let clamped = ((selectedIndex % totalCount) + totalCount) % totalCount
        let pageCount = (totalCount + pageSize - 1) / pageSize
        let pageIndex = clamped / pageSize
        let start = pageIndex * pageSize
        let end = min(start + pageSize, totalCount)
        return PageSlice(pageIndex: pageIndex, pageCount: pageCount, startIndex: start, endIndex: end, localIndex: clamped - start)
    }

    static func step(currentIndex: Int,
                     delta: Int,
                     count: Int,
                     cumulativeAngle: Double) -> (nextIndex: Int, nextAngle: Double, direction: Int) {
        guard count > 1, delta != 0 else {
            return (0, cumulativeAngle, 0)
        }
        let dir = delta > 0 ? 1 : -1
        let stepDeg = 360.0 / Double(count)
        let nextIndex = ((currentIndex + dir) % count + count) % count
        let nextAngle = cumulativeAngle + Double(dir) * stepDeg
        return (nextIndex, nextAngle, dir)
    }

    /// 支持多页无缝循环的旋转步进：单页时与 step() 完全等价；跨页时自动对齐目标页节点方位角。
    static func stepPaginated(currentIndex: Int,
                              delta: Int,
                              count: Int,
                              cumulativeAngle: Double,
                              pageSize: Int = maxNodesPerPage) -> (nextIndex: Int, nextAngle: Double, direction: Int) {
        guard count > 1, delta != 0 else {
            return (0, cumulativeAngle, 0)
        }
        if count <= pageSize {
            return step(currentIndex: currentIndex, delta: delta, count: count, cumulativeAngle: cumulativeAngle)
        }
        let dir = delta > 0 ? 1 : -1
        let nextIndex = ((currentIndex + dir) % count + count) % count
        let oldSlice = pageSlice(totalCount: count, selectedIndex: currentIndex, pageSize: pageSize)
        let newSlice = pageSlice(totalCount: count, selectedIndex: nextIndex, pageSize: pageSize)
        if oldSlice.pageIndex == newSlice.pageIndex && newSlice.count > 0 {
            let stepDeg = 360.0 / Double(newSlice.count)
            return (nextIndex, cumulativeAngle + Double(dir) * stepDeg, dir)
        }
        let targetMod = newSlice.count > 0
            ? (360.0 / Double(newSlice.count)) * Double(newSlice.localIndex)
            : 0.0
        let currentMod = ((cumulativeAngle.truncatingRemainder(dividingBy: 360.0)) + 360.0)
            .truncatingRemainder(dividingBy: 360.0)
        var deltaDeg: Double
        if dir > 0 {
            deltaDeg = targetMod - currentMod
            if deltaDeg <= 0 { deltaDeg += 360.0 }
        } else {
            deltaDeg = targetMod - currentMod
            if deltaDeg >= 0 { deltaDeg -= 360.0 }
        }
        return (nextIndex, cumulativeAngle + deltaDeg, dir)
    }
}

/// App 轮盘数据源：汇总本机全部运行中的常规桌面 App（不限于本应用启动后切换过的），
/// 按「当前前台 → 启动后 MRU → 系统窗口 Z 序（近似历史最近使用）→ 其余运行中应用名」去重排序。
enum AppWheelDataSource {
    struct Candidate: Equatable, Sendable {
        let pid: pid_t
        let name: String
        let bundleID: String?
        let isMRU: Bool
    }

    static func mergeRunningApps(
        frontPid: pid_t?,
        mruPids: [pid_t],
        windowZOrderPids: [pid_t],
        runningRegular: [(pid: pid_t, name: String, bundleID: String?)],
        selfPid: pid_t
    ) -> [Candidate] {
        var byPid: [pid_t: (name: String, bundleID: String?)] = [:]
        for app in runningRegular where app.pid != selfPid {
            if byPid[app.pid] == nil {
                byPid[app.pid] = (app.name, app.bundleID)
            }
        }
        var seen = Set<pid_t>()
        var result: [Candidate] = []

        func appendIfRunning(_ pid: pid_t, isMRU: Bool) {
            guard pid != selfPid, let info = byPid[pid], seen.insert(pid).inserted else { return }
            result.append(Candidate(pid: pid, name: info.name, bundleID: info.bundleID, isMRU: isMRU))
        }

        if let frontPid {
            appendIfRunning(frontPid, isMRU: true)
        }
        for pid in mruPids {
            appendIfRunning(pid, isMRU: true)
        }
        for pid in windowZOrderPids {
            appendIfRunning(pid, isMRU: false)
        }
        let remaining = runningRegular
            .filter { $0.pid != selfPid && !seen.contains($0.pid) }
            .sorted { $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending }
        for app in remaining {
            appendIfRunning(app.pid, isMRU: false)
        }
        return result
    }

    /// 采集当前系统中所有正在运行的常规 GUI 应用（排除自身与已退出进程）。
    static func liveRunningApps(
        mru: [NSRunningApplication],
        frontmost: NSRunningApplication?,
        selfPid: pid_t = ProcessInfo.processInfo.processIdentifier
    ) -> [(app: NSRunningApplication, isMRU: Bool)] {
        let running = NSWorkspace.shared.runningApplications.filter {
            $0.activationPolicy == .regular && !$0.isTerminated && $0.processIdentifier != selfPid
        }
        let appByPid = Dictionary(running.map { ($0.processIdentifier, $0) }, uniquingKeysWith: { first, _ in first })
        let windowZOrderPids: [pid_t] = {
            guard let list = CGWindowListCopyWindowInfo([.optionAll, .excludeDesktopElements], kCGNullWindowID)
                    as? [[String: Any]] else { return [] }
            var pids: [pid_t] = []
            var seen = Set<pid_t>()
            for d in list {
                guard let layer = d[kCGWindowLayer as String] as? Int, layer == 0,
                      let pid = d[kCGWindowOwnerPID as String] as? pid_t,
                      appByPid[pid] != nil,
                      seen.insert(pid).inserted else { continue }
                pids.append(pid)
            }
            return pids
        }()
        let mruPids = mru.filter { !$0.isTerminated }.map(\.processIdentifier)
        let frontPid = (frontmost?.processIdentifier != selfPid && frontmost?.activationPolicy == .regular)
            ? frontmost?.processIdentifier
            : mruPids.first
        let merged = mergeRunningApps(
            frontPid: frontPid,
            mruPids: mruPids,
            windowZOrderPids: windowZOrderPids,
            runningRegular: running.map { ($0.processIdentifier, $0.localizedName ?? $0.bundleIdentifier ?? "App", $0.bundleIdentifier) },
            selfPid: selfPid
        )
        return merged.compactMap { cand in
            guard let app = appByPid[cand.pid] else { return nil }
            return (app, cand.isMRU)
        }
    }
}

/// 菜单栏气泡与屏底 HintBar 共享的 4 态可见性生命周期。
enum OverlayVisibilityPhase: Equatable, Sendable {
    case hidden
    case showing
    case visible
    case hiding
}

/// 整窗级淡入淡出动画请求（生产走 NSAnimationContext.runAnimationGroup，单测可注入拦截完成回调）。
struct WindowFadeAnimationRequest {
    let panel: NSPanel
    let targetAlpha: CGFloat
    let duration: TimeInterval
    let timingName: CAMediaTimingFunctionName
    let completion: @MainActor () -> Void
}

// MARK: - 浮层视图状态（持久 HostingView 的唯一数据源）

/// 选中移动 = @Published 变化驱动的连续动画；视图树只在浮层打开时创建一次，不随按键重建。
@MainActor
final class OverlayUIState: ObservableObject {
    @Published var kind: OverlayCenter.Kind?
    @Published var pickerEntries: [WindowSwitcher.PickerEntry] = []
    @Published var pickerIndex = 0
    @Published var pickerCurrentAppOnly = false
    @Published var pickerThumbnails: [CGWindowID: NSImage] = [:]
    @Published var showScreenRecordingReminder = false
    @Published var frontAppName: String?
    @Published var menuIndex = 0
    @Published var dangerHold: DangerHoldState = .idle
    @Published var wheelEntries: [AppWheelView.Entry] = []
    @Published var wheelIndex = 0
    @Published var wheelCumulativeAngle: Double = 0
    @Published var wheelDirection: Int = 0
    @Published var wheelIdleDeadline: Date? = nil
    @Published var wheelFixedIdleFraction: Double? = nil
}

/// App 控制模式（层 2）顶部灵动岛持久数据源（跨切场景复用同一宿主视图，无重建闪烁）。
@MainActor
final class ControlModeHUDState: ObservableObject {
    @Published var isVisible = false
    @Published var profileID: String = "global"
    @Published var sceneName: String = "当前 App"
    @Published var exitKeyLabel: String = "TV"
    @Published var exitHintText: String = "再按 TV 退出"
    @Published var rows: [(key: RemoteKey, label: String)] = []
    @Published var transitionDirection: Int = 1
    @Published var sceneRevision: Int = 0
}

/// 屏底提示条渲染快照（供 4 态机无操作去重）。
private struct HintBarRenderSnapshot: Equatable {
    let items: [HintBarCatalog.Hint]
    let maxWidth: CGFloat
    let screenFrame: CGRect?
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
    nonisolated(unsafe) private var escMonitor: Any?

    // 窗口选择器状态
    private var pickerEntries: [WindowSwitcher.PickerEntry] = []
    private var pickerIndex = 0
    private var pickerCurrentAppOnly = false
    private let previewCapturer = WindowPreviewCapturer()
    // 系统功能菜单状态
    private var menuIndex = 0
    // App 轮盘状态（停留式，支持系统全部运行中的常规桌面 App，超出单页 10 节点自动平滑翻页）
    private var wheelApps: [(app: NSRunningApplication, isMRU: Bool)] = []
    private var wheelIndex = 0
    private var wheelCumulativeAngle: Double = 0
    private var wheelDirection: Int = 0
    private var wheelIdleDeadline: Date?
    nonisolated(unsafe) private var wheelIdleTimer: Timer?
    private var wheelIdleToken: UInt64 = 0
    /// 窗口选择/系统菜单/教程不应无限占用遥控路由；10s 无操作自动收起（高危 3s 确认期间自动暂停）。
    private static let overlayIdleSeconds: TimeInterval = 10
    nonisolated(unsafe) private var overlayIdleTimer: Timer?
    private var overlayIdleToken: UInt64 = 0
    // App 控制模式顶部灵动岛（层 2 持久宿主）
    private var hudPanel: NSPanel?
    private var hudHost: NSHostingView<ControlModeIslandHost>?
    private let hudState = ControlModeHUDState()
    private var hudGeneration: UInt64 = 0
    private var lastHUDSceneID: String?
    private var currentLayerState: MappingEngine.LayerState = .base
    // 按键提示条（4 态机 + 常驻值类型内容视图 + 独立离屏测宽 + 整窗 alphaValue 同步淡入淡出）
    private var hintPanel: NSPanel?
    private var hintHost: NSHostingView<HintBarContentView>?
    private var hintMeasureHost: NSHostingView<HintBarContentView>?
    private(set) var hintBarPhase: OverlayVisibilityPhase = .hidden
    private(set) var hintBarAnimationGeneration: UInt64 = 0
    private var lastHintRenderSnapshot: HintBarRenderSnapshot?
    // 列表导航按住加速（gamepad-ux D3）：400ms 起连发，1.5s 后提速
    private var repeatKey: RemoteKey?
    nonisolated(unsafe) private var repeatTimer: Timer?
    // 危险动作 3.0s 向上填满确认（遥控 OK 与鼠标左键共用同一状态机）
    nonisolated(unsafe) private var confirmTimer: Timer?
    private var confirmToken: UInt64 = 0
    private var confirmingIndex: Int?
    private var dangerHoldState: DangerHoldState = .idle
    /// 仅限 SnapshotRunner 确定性截屏注入的覆盖数据源，close() 时自动清空。
    private var snapshotWheelEntries: [AppWheelView.Entry]?
    private var snapshotFrontAppName: String?

    /// 供自测核验：当前是否正处于高危 3.0s 确认中 / 10s 空闲计时是否运行。
    var isConfirmingDanger: Bool { confirmingIndex != nil }
    var isOverlayIdleTimerRunning: Bool { overlayIdleTimer != nil }
    // T06 HintBar 4 态机检查与注入接口
    var hintBarPanelAlpha: CGFloat { hintPanel?.alphaValue ?? 0 }
    var isHintBarOrderedIn: Bool { hintPanel?.isVisible ?? false }
    var hintScreenOverride: CGRect?
    var hintReduceMotionOverride: Bool?
    var hintMeasureSizeOverride: (() -> CGSize?)?
    var hintFadeAnimator: ((WindowFadeAnimationRequest) -> Void)?

    init(model: AppModel, services: AppServices?) {
        self.model = model
        self.services = services
        self.quickLook = MappingQuickLookController(model: model)
    }

    deinit {
        if let escMonitor { NSEvent.removeMonitor(escMonitor) }
        repeatTimer?.invalidate()
        confirmTimer?.invalidate()
        overlayIdleTimer?.invalidate()
        wheelIdleTimer?.invalidate()
    }

    private var engine: MappingEngine? { services?.keyMapper?.engine }
    private var frontApp: NSRunningApplication? { services?.keyMapper?.lastExternalApplication }

    private func currentDisplayScreen() -> NSScreen? {
        ActiveScreen.current(frontAppPid: frontApp?.processIdentifier,
                             mode: model?.hudDisplayMode ?? .activeScreen)
    }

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
                                 appName: activeSceneDisplayName,
                                 frontAppPid: frontApp?.processIdentifier)
        case .appWheel:
            // 数据源 = 全部正在运行的常规 GUI 应用（按当前前台 → MRU → 窗口 Z 序 → 应用名排序）
            let rawMRU = services?.keyMapper?.mruExternalApplications ?? []
            let frontRegular = NSWorkspace.shared.frontmostApplication
            wheelApps = AppWheelDataSource.liveRunningApps(mru: rawMRU, frontmost: frontRegular)
            wheelIndex = wheelApps.count > 1 ? 1 : 0   // 默认选「上一个 App」，一确认即回切
            let initSlice = AppWheelRotation.pageSlice(totalCount: wheelApps.count, selectedIndex: wheelIndex)
            wheelCumulativeAngle = initSlice.count > 1
                ? (360.0 / Double(initSlice.count)) * Double(initSlice.localIndex)
                : 0
            wheelDirection = 0
            uiState.wheelFixedIdleFraction = nil
            restartWheelIdleTimer()
            showPanel()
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
        previewCapturer.stopCapturing()
        snapshotWheelEntries = nil
        snapshotFrontAppName = nil
        uiState.wheelFixedIdleFraction = nil
        // 消失过渡：SwiftUI 侧 kind→nil 驱动缩放淡出，动画结束后仅 orderOut（面板常驻不销毁）
        withAnimation(Motion.overlay) { uiState.kind = nil }
        let closing = panel
        DispatchQueue.main.asyncAfter(deadline: .now() + Motion.fadeOutDuration) { [weak self] in
            guard self?.active == nil else { return }   // 淡出期间又打开了新浮层则不收
            closing?.orderOut(nil)
        }
        quickLook.setVisible(false, bundleID: nil, appName: nil, frontAppPid: nil)
        // 若仍处于某个层或安全输入保护态，提示条回落对应键表；否则收起
        refreshIdleHintBar()
    }

    /// 逃生键（长按菜单 1.5s）触发：关闭所有浮层与 HUD。层态由引擎自清，
    /// 菜单栏/角标随 onLayerChanged 回到全局态。
    func escapeHatch() {
        close()
        noteLayerState(.base)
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

    /// 供自测直接投递遥控键事件验证空闲计时暂停与安全取消等边界。
    func handleKeyForTest(_ event: ButtonEvent) {
        handleKey(event)
    }

    private func handleKey(_ event: ButtonEvent) {
        guard let active else { return }
        if active == .appWheel {
            restartWheelIdleTimer()
        } else if confirmingIndex == nil {
            // 高危 3.0s 确认期间保持空闲计时暂停，防止杂散按键事件重启 10s 自动关闭。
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
            switch event.key {
            case .up:
                quickLook.stepSelection(-1)
                startRepeat(.up) { [weak self] in self?.quickLook.stepSelection(-1) }
            case .down:
                quickLook.stepSelection(1)
                startRepeat(.down) { [weak self] in self?.quickLook.stepSelection(1) }
            case .left:
                quickLook.handleHorizontal(-1)
            case .right:
                quickLook.handleHorizontal(1)
            case .home, .back, .ok, .menu, .youtube:
                close()
            default:
                break
            }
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
        previewCapturer.updatePrioritizedIDs(prioritizedPickerWindowIDs())
        sync()
    }

    /// 优先刷新当前选中窗口及其左右邻近卡片，保持实时画面高响应。
    private func prioritizedPickerWindowIDs() -> [CGWindowID] {
        guard !pickerEntries.isEmpty else { return [] }
        let count = pickerEntries.count
        var ids: [CGWindowID] = []
        var seen = Set<CGWindowID>()
        for offset in [0, 1, -1, 2, -2, 3, -3] {
            let idx = (pickerIndex + offset + count * 4) % count
            let wid = pickerEntries[idx].window.windowID
            if seen.insert(wid).inserted {
                ids.append(wid)
            }
        }
        return ids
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
            triggerSystemMenuItem(at: menuIndex, allowDangerHold: true)
        case .back, .menu, .youtube, .home:
            close()
        default:
            break
        }
    }

    /// 供遥控 OK 与鼠标点击共用：常规项立即关浮层并执行，高危项进入 3.0s 向上填满确认。
    private func triggerSystemMenuItem(at index: Int, allowDangerHold: Bool) {
        guard SystemMenuCatalog.items.indices.contains(index) else { return }
        menuIndex = index
        let item = SystemMenuCatalog.items[index]
        if item.dangerous {
            if allowDangerHold {
                beginConfirm(index: index)
            }
        } else {
            close()
            // 先关浮层再执行：目标动作（如聚焦输入框）需要落在真实前台 App 上。
            runner.run(item.action)
        }
    }

    // MARK: 危险动作 3.0s 向上填满安全确认（OK 与鼠标左键双通道共用，断连/休眠立即取消）

    func beginConfirm(index: Int) {
        guard SystemMenuCatalog.items.indices.contains(index),
              SystemMenuCatalog.items[index].dangerous,
              confirmingIndex == nil else { return }
        menuIndex = index
        confirmingIndex = index
        // 确认期间暂停 10s 自动收起计时，避免用户按住 3 秒中途被空闲定时打断。
        overlayIdleTimer?.invalidate()
        overlayIdleTimer = nil
        overlayIdleToken &+= 1
        dangerHoldState = DangerHoldState(activeIndex: index,
                                          startedAt: Date(),
                                          duration: SystemMenuCatalog.confirmHoldSeconds)
        sync(animated: false)
        confirmToken &+= 1
        let expectedToken = confirmToken
        let t = Timer(timeInterval: SystemMenuCatalog.confirmHoldSeconds, repeats: false) { [weak self] timer in
            MainActor.assumeIsolated {
                guard let self,
                      self.confirmToken == expectedToken,
                      self.confirmTimer === timer,
                      self.confirmingIndex == index else { return }
                self.confirmTimer = nil
                self.confirmingIndex = nil
                self.dangerHoldState = .idle
                self.close()
                self.runner.run(SystemMenuCatalog.items[index].action)
            }
        }
        RunLoop.main.add(t, forMode: .common)
        confirmTimer = t
    }

    func cancelConfirm(refresh: Bool) {
        confirmTimer?.invalidate()
        confirmTimer = nil
        confirmToken &+= 1
        guard confirmingIndex != nil || dangerHoldState.isConfirming else { return }
        confirmingIndex = nil
        dangerHoldState = .idle
        if active == .systemMenu {
            restartOverlayIdleTimer()
            if refresh { sync(animated: false) }
        }
    }

    /// 蓝牙断连 / 系统睡眠 / 遥控暂停 / Secure Input 切入时由 MappingEngine.onCancelOverlayConfirm 调用，立即终止未完成的高危确认。
    func cancelActiveConfirmForSafety() {
        cancelConfirm(refresh: true)
    }

    /// App 轮盘（停留式）：方向环沿最短弧连续旋转选 App（支持按住连发跨页遍历所有运行中的应用）、
    /// OK 或再按 TV 确认切换、返回取消，每次按键重置 3s 无操作自动关闭计时与中心透镜倒计时表圈。
    private func handleWheelKey(_ key: RemoteKey) {
        restartWheelIdleTimer()
        switch key {
        case .left, .up:
            stepWheel(delta: -1)
            startRepeat(key) { [weak self] in
                self?.restartWheelIdleTimer()
                self?.stepWheel(delta: -1)
            }
        case .right, .down:
            stepWheel(delta: 1)
            startRepeat(key) { [weak self] in
                self?.restartWheelIdleTimer()
                self?.stepWheel(delta: 1)
            }
        case let k where AppWheelFlow.isConfirmKey(k):
            activateWheelApp(at: wheelIndex)
        case let k where AppWheelFlow.isCancelKey(k):
            close()
        default:
            break
        }
    }

    private func stepWheel(delta: Int) {
        let res = AppWheelRotation.stepPaginated(currentIndex: wheelIndex,
                                                 delta: delta,
                                                 count: wheelApps.count,
                                                 cumulativeAngle: wheelCumulativeAngle)
        wheelIndex = res.nextIndex
        wheelCumulativeAngle = res.nextAngle
        wheelDirection = res.direction
        sync()
    }

    private func activateWheelApp(at index: Int) {
        let target = wheelApps.indices.contains(index) ? wheelApps[index].app : nil
        close()
        if let target { WindowSwitcher.activateApplication(target) }
    }

    private func restartWheelIdleTimer() {
        wheelIdleTimer?.invalidate()
        wheelIdleToken &+= 1
        let expectedToken = wheelIdleToken
        wheelIdleDeadline = Date().addingTimeInterval(3.0)
        uiState.wheelIdleDeadline = wheelIdleDeadline
        wheelIdleTimer = Timer.scheduledTimer(withTimeInterval: 3.0, repeats: false) { [weak self] timer in
            MainActor.assumeIsolated {
                guard let self,
                      self.wheelIdleToken == expectedToken,
                      self.wheelIdleTimer === timer else { return }
                self.close()
            }
        }
    }

    private func restartOverlayIdleTimer() {
        overlayIdleTimer?.invalidate()
        overlayIdleToken &+= 1
        let expectedToken = overlayIdleToken
        overlayIdleTimer = Timer.scheduledTimer(withTimeInterval: Self.overlayIdleSeconds,
                                                repeats: false) { [weak self] timer in
            MainActor.assumeIsolated {
                guard let self,
                      self.overlayIdleToken == expectedToken,
                      self.overlayIdleTimer === timer else { return }
                self.close()
            }
        }
    }

    private func reloadPickerEntries() {
        pickerEntries = WindowSwitcher.pickerEntries(currentAppOnly: pickerCurrentAppOnly,
                                                     frontPid: frontApp?.processIdentifier)
        pickerIndex = WindowSwitcher.initialPickerIndex(count: pickerEntries.count)
        let validIDs = Set(pickerEntries.map(\.window.windowID))
        uiState.pickerThumbnails = uiState.pickerThumbnails.filter { validIDs.contains($0.key) }
        if !PermissionStatus.snapshotMode {
            let granted = EnvironmentCheck.screenRecording().state == .granted
            let dismissed = model?.screenRecordingPromptDismissed ?? false
            uiState.showScreenRecordingReminder = WindowPickerPromptPolicy.shouldShowReminder(
                screenRecordingGranted: granted,
                dismissed: dismissed
            )
            if granted {
                previewCapturer.capturePreviews(
                    for: pickerEntries.map(\.window.windowID),
                    prioritizedIDs: prioritizedPickerWindowIDs(),
                    pruneMissingFromCache: !pickerCurrentAppOnly
                ) { [weak self] wid, img in
                    guard let self, self.active == .windowPicker else { return }
                    self.uiState.pickerThumbnails[wid] = img
                }
            }
        }
    }

    private func activatePickerEntry(at index: Int) {
        guard pickerEntries.indices.contains(index) else {
            close()
            return
        }
        let target = pickerEntries[index].window
        close()
        WindowSwitcher.activate(target)
    }

    private func dismissScreenRecordingReminder() {
        model?.screenRecordingPromptDismissed = true
        uiState.showScreenRecordingReminder = false
    }

    private func openScreenRecordingSettings() {
        dismissScreenRecordingReminder()
        close()
        if let url = EnvironmentCheck.screenRecording().guideURL {
            NSWorkspace.shared.open(url)
        }
    }

    // MARK: 面板（持久 HostingView：视图树只建一次，之后全部走 sync() 状态驱动）

    /// 把逻辑状态发布给持久视图树；选中类变化以 Motion.select 驱动连续过渡（Codex 评审 P2-1）。
    private func sync(animated: Bool = true) {
        let apply = { [self] in
            uiState.kind = active
            uiState.pickerEntries = pickerEntries
            uiState.pickerIndex = pickerIndex
            uiState.pickerCurrentAppOnly = pickerCurrentAppOnly
            uiState.frontAppName = snapshotFrontAppName ?? frontApp?.localizedName
            uiState.menuIndex = menuIndex
            uiState.dangerHold = dangerHoldState
            uiState.wheelEntries = snapshotWheelEntries ?? wheelApps.map { item in
                let app = item.app
                let bid = app.bundleIdentifier
                let desc = bid.flatMap { SceneCatalog.descriptor(for: $0) }
                return AppWheelView.Entry(
                    name: desc?.displayName ?? (app.localizedName ?? bid ?? "App"),
                    bundleID: bid,
                    profileID: desc?.profileID ?? bid,
                    categoryBadge: desc?.badge,
                    isMRU: item.isMRU
                )
            }
            uiState.wheelIndex = wheelIndex
            uiState.wheelCumulativeAngle = wheelCumulativeAngle
            uiState.wheelDirection = wheelDirection
            uiState.wheelIdleDeadline = wheelIdleDeadline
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
        let p = NSPanel(contentRect: currentDisplayScreen()?.frame ?? .zero,
                        styleMask: [.borderless, .nonactivatingPanel],
                        backing: .buffered, defer: false)
        p.level = .statusBar
        p.isOpaque = false
        p.backgroundColor = .clear
        p.hasShadow = false
        p.isReleasedWhenClosed = false
        p.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
        let host = NSHostingView(rootView: OverlayRootView(
            state: uiState,
            onDismiss: { [weak self] in self?.close() },
            onPickWindow: { [weak self] idx in self?.activatePickerEntry(at: idx) },
            onDismissScreenRecordingReminder: { [weak self] in self?.dismissScreenRecordingReminder() },
            onRequestScreenRecording: { [weak self] in self?.openScreenRecordingSettings() },
            onTriggerSystemMenuItem: { [weak self] idx in self?.triggerSystemMenuItem(at: idx, allowDangerHold: false) },
            onBeginDangerHold: { [weak self] idx in self?.beginConfirm(index: idx) },
            onCancelDangerHold: { [weak self] in self?.cancelConfirm(refresh: true) },
            onPickWheelApp: { [weak self] idx in self?.activateWheelApp(at: idx) }
        ))
        host.appearance = NSAppearance(named: .darkAqua)
        host.wantsLayer = true
        host.layer?.backgroundColor = NSColor.clear.cgColor
        p.contentView = host
        panel = p
        return p
    }

    /// 全屏透明面板承载居中内容：不抢焦点；点空白（内容之外任意处）关闭。
    private func showPanel() {
        let p = ensurePanel()
        if let screen = currentDisplayScreen() {
            p.setFrame(screen.frame, display: true)
        }
        uiState.kind = nil       // 入场从隐藏态开始（消失后残留的 kind 已在 close 清空，这里兜底）
        sync(animated: false)    // 数据先无动画就位
        uiState.kind = nil
        p.orderFrontRegardless()
        withAnimation(Motion.overlay) { uiState.kind = active }
    }

    // MARK: App 控制模式顶部灵动岛 HUD（层 2；持久宿主视图，非捕获可点穿）

    /// 顶部灵动岛精简 4 键速查条：非全局场景优先排入场景专属覆盖键（如 Claude Code 的 ⇧Tab / ⌃O），最多返回 maxCount 项。
    nonisolated static func islandCheatStripRows(config: MappingConfig,
                                                 profile: String,
                                                 model: RemoteModel = .rc003,
                                                 maxCount: Int = 4) -> [(RemoteKey, String)] {
        guard maxCount > 0 else { return [] }
        let supported = Set(model.supportedKeys)
        let candidateOrder: [RemoteKey] = [
            .ok, .back, .up, .down, .left, .right, .menu, .home,
            .volUp, .volDown, .mute, .playPause, .youtube, .netflix, .power,
        ].filter { supported.contains($0) }

        let orderedKeys: [RemoteKey]
        if profile != "global", let overrides = config.profiles[profile] {
            let sceneSpecific = candidateOrder.filter { effectiveAction(overrides[$0.rawValue]?.layers?["2"]) != nil }
            let inherited = candidateOrder.filter { effectiveAction(overrides[$0.rawValue]?.layers?["2"]) == nil }
            orderedKeys = sceneSpecific + inherited
        } else {
            orderedKeys = candidateOrder
        }

        var out: [(RemoteKey, String)] = []
        for key in orderedKeys {
            guard out.count < maxCount,
                  let binding = MappingDetailResolver.binding(in: config, profile: profile, key: key),
                  let action = effectiveAction(binding.layers?["2"]) else { continue }
            out.append((key, ActionSummary.describe(action)))
        }
        return out
    }

    private func ensureHUDPanel() -> (NSPanel, NSHostingView<ControlModeIslandHost>) {
        if let hudPanel, let hudHost { return (hudPanel, hudHost) }
        let host = NSHostingView(rootView: ControlModeIslandHost(state: hudState))
        host.appearance = NSAppearance(named: .darkAqua)
        host.wantsLayer = true
        host.layer?.backgroundColor = NSColor.clear.cgColor
        let p = NSPanel(contentRect: .zero,
                        styleMask: [.borderless, .nonactivatingPanel],
                        backing: .buffered, defer: false)
        p.level = .statusBar
        p.isOpaque = false
        p.backgroundColor = .clear
        p.hasShadow = false
        p.isReleasedWhenClosed = false
        p.ignoresMouseEvents = true
        p.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
        p.contentView = host
        hudPanel = p
        hudHost = host
        return (p, host)
    }

    /// 层变化钩子（兼容仅传层号的调用，如快照注入）：按锁定该层构造结构化 LayerState 转发。
    func noteLayer(_ layer: Int) {
        let state = MappingEngine.LayerState(effectiveLayer: layer, lockedLayer: layer, momentaryLayer: nil, momentaryOwner: nil)
        noteLayerState(state)
    }

    /// 结构化层状态变化钩子（GUIAppDelegate 订阅 MappingEngine.onLayerStateChanged）：
    /// 统一驱动顶部控制模式 HUD 与屏底提示条的精准退出提示（含瞬时层叠加锁定层场景）。
    func noteLayerState(_ state: MappingEngine.LayerState) {
        currentLayerState = state
        refreshIdleHintBar(overrideLayerState: state)
        guard state.effectiveLayer == 2 else {
            hideControlModeIsland()
            return
        }
        guard let model else { return }
        hudGeneration &+= 1
        let sceneProfile = activeSceneProfileID
        let rows = Self.islandCheatStripRows(config: model.config,
                                             profile: sceneProfile,
                                             model: model.displayRemoteModel,
                                             maxCount: 4)
        let exitDetail = ControlModeExitHint.resolveDetail(
            config: model.config,
            profile: sceneProfile,
            model: model.displayRemoteModel,
            layerState: state
        )
        let (panel, host) = ensureHUDPanel()
        if let prev = lastHUDSceneID, prev != sceneProfile {
            hudState.transitionDirection = prev < sceneProfile ? 1 : -1
            hudState.sceneRevision += 1
        }
        lastHUDSceneID = sceneProfile
        hudState.profileID = sceneProfile
        hudState.sceneName = activeSceneDisplayName
        let defaultExitKey: RemoteKey = model.displayRemoteModel == .g9n9n
            ? .inputSource
            : (model.displayRemoteModel == .gy3le ? .star : .tv)
        hudState.exitKeyLabel = KeyDisplay.badge(defaultExitKey)
        hudState.exitHintText = exitDetail.text
        hudState.rows = rows.map { (key: $0.0, label: $0.1) }
        hudState.isVisible = true

        host.layoutSubtreeIfNeeded()
        let size = host.fittingSize
        if let screen = currentDisplayScreen() {
            let f = screen.visibleFrame
            panel.setFrame(NSRect(x: (f.midX - size.width / 2).rounded(),
                                  y: (f.maxY - size.height + 6).rounded(),
                                  width: size.width, height: size.height), display: true)
        }
        panel.orderFrontRegardless()
    }

    private func hideControlModeIsland() {
        guard let panel = hudPanel, hudState.isVisible else { return }
        hudGeneration &+= 1
        let expectedGen = hudGeneration
        hudState.isVisible = false
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.28) { [weak self] in
            guard let self, self.hudGeneration == expectedGen, !self.hudState.isVisible else { return }
            panel.orderOut(nil)
        }
    }

    /// 当前 App 控制模式（层2）键位表：实际生效绑定（global+overlay 合并，过滤 Action.none），按活跃遥控器型号与结构化 LayerState 生成一致退出行。
    nonisolated static func controlModeRows(
        config: MappingConfig,
        profile: String,
        model: RemoteModel = .rc003,
        layerState: MappingEngine.LayerState = MappingEngine.LayerState(effectiveLayer: 2, lockedLayer: 2, momentaryLayer: nil, momentaryOwner: nil)
    ) -> [(String, String)] {
        let supported = Set(model.supportedKeys)
        let order: [RemoteKey] = [.ok, .back, .up, .down, .left, .right,
                                  .volUp, .volDown, .mute, .playPause,
                                  .menu, .youtube, .netflix, .home, .power]
        var rows: [(String, String)] = []
        for key in order where supported.contains(key) {
            guard let binding = MappingDetailResolver.binding(in: config, profile: profile, key: key),
                  let action = effectiveAction(binding.layers?["2"]) else { continue }
            rows.append((KeyDisplay.badge(key), ActionSummary.describe(action)))
        }
        let exitDetail = ControlModeExitHint.resolveDetail(
            config: config,
            profile: profile,
            model: model,
            layerState: layerState
        )
        rows.append((KeyDisplay.badge(exitDetail.key),
                     exitDetail.isDefaultToggleExit ? "退出控制模式" : exitDetail.text))
        return rows
    }

    /// Secure Input 状态变化钩子（GUIAppDelegate 接线）：进入安全输入且无浮层时展示非抢焦屏底提示条，
    /// 退出（或暂停/断开）时自动收起不残留。
    func noteSecureInput(_ active: Bool) {
        refreshIdleHintBar(overrideSecureInput: active)
    }

    /// 权威生效场景变化钩子：层 2 HUD 或屏底提示条正在显示时即时刷新为新场景键位与名称，
    /// 并在后台预热当前平直前台窗口缩略图缓存（防止台前调度侧栏倾斜图进入窗口选择器）。
    func noteActiveScene(_ scene: ResolvedScene) {
        guard let model else { return }
        if !PermissionStatus.snapshotMode,
           let frontPid = services?.keyMapper?.lastExternalApplication?.processIdentifier {
            previewCapturer.warmFrontmostWindowCache(for: frontPid)
        }
        if currentLayerState.effectiveLayer == 2 || model.activeLayer == 2 {
            let state = currentLayerState.effectiveLayer == 2
                ? currentLayerState
                : MappingEngine.LayerState(effectiveLayer: 2, lockedLayer: 2, momentaryLayer: nil, momentaryOwner: nil)
            noteLayerState(state)
        } else {
            refreshIdleHintBar()
        }
    }

    func refreshIdleHintBar(overrideLayerState: MappingEngine.LayerState? = nil,
                            overrideSecureInput: Bool? = nil) {
        guard active == nil else { return }
        guard let model else {
            hideHintBar()
            return
        }
        let layerState = overrideLayerState ?? (currentLayerState.effectiveLayer == model.activeLayer
            ? currentLayerState
            : MappingEngine.LayerState(effectiveLayer: model.activeLayer, lockedLayer: model.activeLayer, momentaryLayer: nil, momentaryOwner: nil))
        let layer = layerState.effectiveLayer
        let profile = activeSceneProfileID
        if layer != 0 {
            if HintBarCatalog.visible(overlayActive: false, layer: layer) {
                showHintBar(HintBarCatalog.hints(forLayer: layer, config: model.config,
                                                 profile: profile, model: model.displayRemoteModel,
                                                 layerState: layerState))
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

    // MARK: 按键提示条面板（常驻值类型内容视图 + 独立离屏有效测宽 + 4 态整窗同步淡入淡出）

    private func ensureHintMeasureHost(initialView: HintBarContentView) -> NSHostingView<HintBarContentView> {
        if let hintMeasureHost { return hintMeasureHost }
        let m = NSHostingView(rootView: initialView)
        m.appearance = NSAppearance(named: .darkAqua)
        self.hintMeasureHost = m
        return m
    }

    private func ensureHintPanel(initialView: HintBarContentView) -> (NSPanel, NSHostingView<HintBarContentView>) {
        if let hintPanel, let hintHost { return (hintPanel, hintHost) }
        let host = NSHostingView(rootView: initialView)
        host.appearance = NSAppearance(named: .darkAqua)
        host.wantsLayer = true
        host.layer?.backgroundColor = NSColor.clear.cgColor
        let p = NSPanel(contentRect: .zero,
                        styleMask: [.borderless, .nonactivatingPanel],
                        backing: .buffered, defer: false)
        p.level = .statusBar
        p.isOpaque = false
        p.backgroundColor = .clear
        p.hasShadow = false
        p.isReleasedWhenClosed = false
        p.ignoresMouseEvents = true
        p.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
        p.contentView = host
        hintPanel = p
        hintHost = host
        return (p, host)
    }

    private func effectiveHintReduceMotion() -> Bool {
        hintReduceMotionOverride ?? NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
    }

    private func runHintFade(panel: NSPanel,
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
        if let hintFadeAnimator {
            hintFadeAnimator(req)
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

    func showHintBar(_ items: [HintBarCatalog.Hint]) {
        guard model?.showHintBar != false, !items.isEmpty else {
            hideHintBar()
            return
        }
        let screenFrame = hintScreenOverride ?? currentDisplayScreen()?.visibleFrame
        let maxWidth = max(320, (screenFrame?.width ?? 1024) - 48)
        let snapshot = HintBarRenderSnapshot(items: items, maxWidth: maxWidth, screenFrame: screenFrame)

        // 1) 无操作去重最先执行（在递增 hintBarAnimationGeneration 之前）
        if (hintBarPhase == .visible || hintBarPhase == .showing), lastHintRenderSnapshot == snapshot {
            return
        }

        // 2) 独立离屏同步测宽并校验有效非零尺寸；退化尺寸直接放弃且不递增代际
        let contentView = HintBarContentView(items: items, maxWidth: maxWidth)
        let insets = HintBarContentView.insets
        let measured: CGSize
        if let overrideSize = hintMeasureSizeOverride?() {
            measured = overrideSize
        } else {
            let mHost = ensureHintMeasureHost(initialView: contentView)
            mHost.rootView = contentView
            mHost.layoutSubtreeIfNeeded()
            measured = mHost.fittingSize
        }
        guard measured.width > insets.leading + insets.trailing,
              measured.height > insets.top + insets.bottom else {
            return
        }

        // 3) 同步更新内容并在 CATransaction(disableActions: true) 内原子提交最终窗口帧
        let (panel, host) = ensureHintPanel(initialView: contentView)
        host.rootView = contentView
        host.layoutSubtreeIfNeeded()
        if let f = screenFrame {
            // 补偿底部透明阴影留白，避免投影被 NSPanel 裁成灰/黑矩形框，同时保持提示条贴合屏底视觉边距。
            let y = (f.minY + 14 - HintBarContentView.bottomPadding).rounded()
            let frame = NSRect(x: (f.midX - measured.width / 2).rounded(),
                               y: y,
                               width: measured.width.rounded(),
                               height: measured.height.rounded())
            CATransaction.begin()
            CATransaction.setDisableActions(true)
            panel.setFrame(frame, display: true)
            CATransaction.commit()
        }
        lastHintRenderSnapshot = snapshot

        // 4) 4 态机迁移 + 整窗级 NSAnimationContext alphaValue 同步淡入
        let showDuration: TimeInterval = effectiveHintReduceMotion() ? 0.08 : 0.16
        switch hintBarPhase {
        case .hidden:
            hintBarAnimationGeneration &+= 1
            let gen = hintBarAnimationGeneration
            panel.alphaValue = 0
            panel.orderFrontRegardless()
            hintBarPhase = .showing
            runHintFade(panel: panel, targetAlpha: 1.0, duration: showDuration, timingName: .easeOut) { [weak self] in
                guard let self, self.hintBarAnimationGeneration == gen else { return }
                self.hintBarPhase = .visible
            }
        case .hiding, .showing:
            hintBarAnimationGeneration &+= 1
            let gen = hintBarAnimationGeneration
            hintBarPhase = .showing
            runHintFade(panel: panel, targetAlpha: 1.0, duration: showDuration, timingName: .easeOut) { [weak self] in
                guard let self, self.hintBarAnimationGeneration == gen else { return }
                self.hintBarPhase = .visible
            }
        case .visible:
            panel.alphaValue = 1.0
        }
    }

    func hideHintBar() {
        guard hintBarPhase == .visible || hintBarPhase == .showing, let panel = hintPanel else { return }
        hintBarAnimationGeneration &+= 1
        let gen = hintBarAnimationGeneration
        lastHintRenderSnapshot = nil
        hintBarPhase = .hiding
        let hideDuration: TimeInterval = effectiveHintReduceMotion() ? 0.08 : 0.18
        runHintFade(panel: panel, targetAlpha: 0.0, duration: hideDuration, timingName: .easeIn) { [weak self, weak panel] in
            guard let self, self.hintBarAnimationGeneration == gen else { return }
            panel?.orderOut(nil)
            self.hintBarPhase = .hidden
        }
    }

    private func log(_ msg: String) { NSLog("[OverlayCenter] %@", msg) }

    // MARK: 快照确定性 Fixture 注入（仅限 --snapshot 模式调用）

    func seedSnapshotWindowPicker(entries: [WindowSwitcher.PickerEntry],
                                  selectedIndex: Int = 1,
                                  currentAppOnly: Bool = false,
                                  frontAppName: String? = "Claude Code",
                                  showScreenRecordingReminder: Bool = true) {
        close()
        active = .windowPicker
        pickerEntries = entries
        pickerIndex = entries.isEmpty ? 0 : min(max(0, selectedIndex), entries.count - 1)
        pickerCurrentAppOnly = currentAppOnly
        snapshotFrontAppName = frontAppName
        uiState.pickerThumbnails = [:]
        uiState.showScreenRecordingReminder = showScreenRecordingReminder
        showPanel()
        showHintBar(HintBarCatalog.hints(for: .windowPicker, model: model?.displayRemoteModel ?? .rc003))
    }

    func seedSnapshotSystemMenuHold(selectedIndex: Int = 10, holdProgress: Double = 0.62) {
        close()
        active = .systemMenu
        let idx = SystemMenuCatalog.items.indices.contains(selectedIndex) ? selectedIndex : 10
        menuIndex = idx
        dangerHoldState = DangerHoldState(
            activeIndex: idx,
            startedAt: Date(),
            duration: SystemMenuCatalog.confirmHoldSeconds,
            fixedProgress: holdProgress
        )
        showPanel()
        showHintBar(HintBarCatalog.hints(for: .systemMenu, model: model?.displayRemoteModel ?? .rc003))
    }

    func seedSnapshotAppWheel(entries: [AppWheelView.Entry],
                              selectedIndex: Int = 1,
                              idleFraction: Double = 0.76) {
        close()
        active = .appWheel
        snapshotWheelEntries = entries
        let idx = entries.isEmpty ? 0 : min(max(0, selectedIndex), entries.count - 1)
        wheelIndex = idx
        wheelCumulativeAngle = entries.count > 1 ? (360.0 / Double(entries.count)) * Double(idx) : 0
        wheelDirection = 1
        uiState.wheelFixedIdleFraction = idleFraction
        showPanel()
        showHintBar(HintBarCatalog.hints(for: .appWheel, model: model?.displayRemoteModel ?? .rc003))
    }

    func seedSnapshotControlModeHUD(profileID: String, sceneName: String) {
        guard let model else { return }
        close()
        model.noteActiveScene(ResolvedScene(
            profileID: profileID,
            matchedSceneID: profileID == "global" ? nil : profileID,
            displayName: sceneName,
            bundleID: SceneCatalog.descriptor(for: profileID)?.primaryBundleID
        ))
        model.activeLayer = 2
        noteLayer(2)
    }
}

/// 层 2 退出提示单一纯解析器（供 controlModeRows / 顶部控制模式 HUD / 屏底 HintBar 共同复用）。
enum ControlModeExitHint {
    struct ResolvedHint: Equatable, Sendable {
        let key: RemoteKey
        let text: String
        let isDefaultToggleExit: Bool
    }

    static func resolveDetail(config: MappingConfig,
                              profile: String,
                              model: RemoteModel,
                              layerState: MappingEngine.LayerState) -> ResolvedHint {
        // 仅当松开瞬时层持有键会真正离开层 2（回到层 0 或锁定层 3）时提示「松开退出/回导航模式」；
        // 若本身已锁定在层 2，松开后仍停留在层 2，必须按锁定层 2 的真实退出方式提示。
        if layerState.momentaryLayer == 2,
           let owner = layerState.momentaryOwner,
           layerState.lockedLayer != 2 {
            let ownerName = KeyDisplay.name(owner)
            if layerState.lockedLayer == 3 {
                return ResolvedHint(key: owner, text: "松开\(ownerName)回导航模式", isDefaultToggleExit: false)
            }
            return ResolvedHint(key: owner, text: "松开\(ownerName)退出", isDefaultToggleExit: false)
        }
        let exitKey: RemoteKey = model == .g9n9n ? .inputSource : (model == .gy3le ? .star : .tv)
        let merged = SlotResolver.binding(in: config, profile: profile, key: exitKey)
        // 若 layers["2"] 显式设为 Action.none，?? 不会回退到 tap，effectiveAction 返回 nil → 落入逃生键提示。
        let resolvedExitAction = merged?.layers?["2"] ?? merged?.tap
        if effectiveAction(resolvedExitAction) == .layerToggle(2) {
            return ResolvedHint(key: exitKey, text: "再按 \(KeyDisplay.badge(exitKey)) 退出", isDefaultToggleExit: true)
        }
        let escapeKey: RemoteKey = model.isGoogleFamily ? .youtube : .menu
        let escapeName = model.isGoogleFamily ? "YouTube" : "菜单"
        return ResolvedHint(key: escapeKey, text: "长按 \(escapeName) 退出", isDefaultToggleExit: false)
    }

    static func resolve(config: MappingConfig,
                        profile: String,
                        model: RemoteModel,
                        layerState: MappingEngine.LayerState) -> String {
        resolveDetail(config: config, profile: profile, model: model, layerState: layerState).text
    }
}

// MARK: - 按键提示条（gamepad-ux B1：PS5 glyph bar 范式）

enum HintBarCatalog {
    struct Hint: Equatable {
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
                    Hint(keys: [.ok], text: "执行 · 红色项按住 3 秒"),
                    Hint(keys: [.back], text: "关闭")]
        case .appWheel:
            return [Hint(keys: [.up, .down, .left, .right], text: "选 App"),
                    Hint(keys: [.ok, modeKey], text: "切换"),
                    Hint(keys: [.back], text: "取消")]
        case .tutorial:
            return [Hint(keys: [.up, .down], text: "上下浏览"),
                    Hint(keys: [.left, .right], text: "翻页 / 切全局"),
                    Hint(keys: [.home, .back, .ok], text: "关闭教程")]
        }
    }

    /// 提示条出现时机：浮层、功能层或安全输入保护态激活时展示（遵守 model.showHintBar）。
    static func visible(overlayActive: Bool, layer: Int, secureInput: Bool = false) -> Bool {
        overlayActive || layer != 0 || secureInput
    }

    /// 层键表：该层每个键的绑定摘要（最多 5 条 + 退出提示，过滤 Action.none），数据与 HUD 同源。
    static func hints(forLayer layer: Int,
                      config: MappingConfig,
                      profile: String,
                      model: RemoteModel = .rc003,
                      layerState: MappingEngine.LayerState? = nil) -> [Hint] {
        let supported = Set(model.supportedKeys)
        let candidateOrder: [RemoteKey] = [
            .ok, .back, .up, .down, .left, .right, .menu, .home,
            .volUp, .volDown, .youtube, .netflix, .mute, .playPause, .power,
        ]
        let baseOrder = candidateOrder.filter { supported.contains($0) }
        let layerKey = "\(layer)"
        let order: [RemoteKey]
        if profile != "global", let overrides = config.profiles[profile] {
            // 非全局场景优先展示该场景显式覆盖的有效层绑定（过滤 Action.none），其余槽位再由全局继承补齐。
            let sceneSpecific = baseOrder.filter { effectiveAction(overrides[$0.rawValue]?.layers?[layerKey]) != nil }
            let inherited = baseOrder.filter { effectiveAction(overrides[$0.rawValue]?.layers?[layerKey]) == nil }
            order = sceneSpecific + inherited
        } else {
            order = baseOrder
        }
        var result: [Hint] = []
        for key in order {
            guard result.count < 5,
                  let binding = MappingDetailResolver.binding(in: config, profile: profile, key: key),
                  let action = effectiveAction(binding.layers?[layerKey]) else { continue }
            // 全文显示，不截断：提示条按内容自动加宽，超出屏宽时换行（HintBarView）
            result.append(Hint(keys: [key], text: ActionSummary.describe(action)))
        }
        if layer == 2 {
            let state = layerState ?? MappingEngine.LayerState(effectiveLayer: 2, lockedLayer: 2, momentaryLayer: nil, momentaryOwner: nil)
            let exitDetail = ControlModeExitHint.resolveDetail(
                config: config,
                profile: profile,
                model: model,
                layerState: state
            )
            result.append(Hint(keys: [exitDetail.key], text: exitDetail.text))
        } else {
            result.append(Hint(keys: [], text: "再触发一次退出"))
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
        .background(Color.white.opacity(0.14),
                    in: RoundedRectangle(cornerRadius: Radius.small, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: Radius.small, style: .continuous)
                .stroke(Color.white.opacity(0.20), lineWidth: 0.75)
        )
    }
}

/// 屏底恒暗黑曜玻璃提示条：键帽字形 + 短词，随模式/浮层自动换文案；超宽时通过 HintFlowLayout 自动居中换行。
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
                HStack(spacing: 6) {
                    ForEach(item.keys, id: \.self) { key in KeyCapView(key: key) }
                    Text(item.text)
                        .font(.system(size: 12.5, weight: .medium))
                        .foregroundStyle(.white.opacity(0.92))
                        .noWrap()
                }
                .fixedSize()
            }
        }
        .padding(.horizontal, Self.hPadding)
        .padding(.vertical, Self.vPadding)
        .fixedSize()
        .glassSurface(.darkOverlay, in: shape)
        .glassOverlayShadow(color: .black.opacity(0.28), radius: 14, y: 5)
        .preferredColorScheme(.dark)
    }
}

/// 屏底提示条常驻值类型内容视图：无 isVisible 条件分支、无内部 .transition/.animation，
/// 进退场全部由 NSPanel 整窗级 NSAnimationContext alphaValue 同步驱动。
struct HintBarContentView: View {
    let items: [HintBarCatalog.Hint]
    let maxWidth: CGFloat

    static let horizontalPadding: CGFloat = 38
    static let topPadding: CGFloat = 26
    static let bottomPadding: CGFloat = 40
    static let insets = EdgeInsets(top: topPadding,
                                   leading: horizontalPadding,
                                   bottom: bottomPadding,
                                   trailing: horizontalPadding)

    var body: some View {
        HintBarView(items: items, maxWidth: maxWidth)
            // 阴影外扩约 2*radius+y=33pt，四周留足透明缓冲杜绝 NSPanel 边线裁出灰色矩形底框。
            .padding(.horizontal, Self.horizontalPadding)
            .padding(.top, Self.topPadding)
            .padding(.bottom, Self.bottomPadding)
            .preferredColorScheme(.dark)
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
    let onPickWindow: (Int) -> Void
    let onDismissScreenRecordingReminder: () -> Void
    let onRequestScreenRecording: () -> Void
    let onTriggerSystemMenuItem: (Int) -> Void
    let onBeginDangerHold: (Int) -> Void
    let onCancelDangerHold: () -> Void
    let onPickWheelApp: (Int) -> Void

    private var visible: Bool { state.kind != nil }

    var body: some View {
        ZStack {
            // 轻度压暗背景（主机浮层惯例）：突出浮层层级，点空白关闭
            Color.black.opacity(visible ? 0.24 : 0)
                .ignoresSafeArea()
                .contentShape(Rectangle())
                .onTapGesture { onDismiss() }
            Group {
                switch state.kind {
                case .windowPicker:
                    WindowPickerView(
                        entries: state.pickerEntries,
                        selected: state.pickerIndex,
                        currentAppOnly: state.pickerCurrentAppOnly,
                        frontAppName: state.frontAppName,
                        thumbnails: state.pickerThumbnails,
                        showScreenRecordingReminder: state.showScreenRecordingReminder,
                        onSelectIndex: onPickWindow,
                        onDismissReminder: onDismissScreenRecordingReminder,
                        onRequestScreenRecording: onRequestScreenRecording
                    )
                case .systemMenu:
                    SystemMenuView(
                        selected: state.menuIndex,
                        dangerHold: state.dangerHold,
                        onTriggerRegular: onTriggerSystemMenuItem,
                        onBeginDangerHold: onBeginDangerHold,
                        onCancelDangerHold: onCancelDangerHold
                    )
                case .appWheel:
                    AppWheelView(
                        apps: state.wheelEntries,
                        selected: state.wheelIndex,
                        cumulativeAngle: state.wheelCumulativeAngle,
                        direction: state.wheelDirection,
                        idleDeadline: state.wheelIdleDeadline,
                        fixedIdleFraction: state.wheelFixedIdleFraction,
                        onSelectIndex: onPickWheelApp
                    )
                default:
                    EmptyView()
                }
            }
            .scaleEffect(visible ? 1 : 0.96)
            .opacity(visible ? 1 : 0)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .preferredColorScheme(.dark)
    }
}

/// 窗口选择器（V1 恒暗黑曜玻璃 + matchedGeometryEffect 同向滑移焦点环 + 原生结构卡 / ScreenCaptureKit 实图无缝升级 + 一次性提醒条）。
private struct WindowPickerView: View {
    let entries: [WindowSwitcher.PickerEntry]
    let selected: Int
    let currentAppOnly: Bool
    let frontAppName: String?
    let thumbnails: [CGWindowID: NSImage]
    let showScreenRecordingReminder: Bool
    let onSelectIndex: (Int) -> Void
    let onDismissReminder: () -> Void
    let onRequestScreenRecording: () -> Void

    @Namespace private var winFocusNS
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        let panelShape = RoundedRectangle(cornerRadius: 20, style: .continuous)
        VStack(alignment: .leading, spacing: 14) {
            HStack(alignment: .center, spacing: 10) {
                Image(systemName: "macwindow.on.rectangle")
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundStyle(Color(red: 0.58, green: 0.77, blue: 0.99))
                VStack(alignment: .leading, spacing: 2) {
                    Text(currentAppOnly ? "窗口选择器 · 仅 \(frontAppName ?? "当前 App")"
                                        : "窗口选择器 · 全部桌面与最小化窗口")
                        .font(.system(size: 14.5, weight: .semibold))
                        .foregroundStyle(.white)
                    Text("默认预选上一窗口 · 方向键滑移选择 · OK 或点击卡片前往")
                        .font(.system(size: 11))
                        .foregroundStyle(Color.white.opacity(0.60))
                }
                Spacer(minLength: 10)
                Text("\(entries.count) 个窗口")
                    .font(.system(size: 11, weight: .medium).monospacedDigit())
                    .foregroundStyle(Color.white.opacity(0.68))
                    .padding(.horizontal, 8)
                    .padding(.vertical, 3)
                    .background(Color.white.opacity(0.09), in: Capsule())
            }

            if entries.isEmpty {
                Text(currentAppOnly ? "当前 App 没有可见窗口，按菜单键查看全部桌面窗口"
                                    : "当前桌面没有可切换的常规窗口")
                    .font(.callout)
                    .foregroundStyle(Color.white.opacity(0.65))
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 36)
            } else {
                ScrollViewReader { proxy in
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: 12) {
                            ForEach(Array(entries.enumerated()), id: \.offset) { index, entry in
                                card(entry, index: index, isSelected: index == selected)
                                    .id(index)
                            }
                        }
                        .padding(.horizontal, 6)
                        .padding(.vertical, 6)
                    }
                    .frame(width: Self.stripWidth(count: entries.count))
                    .onAppear { proxy.scrollTo(selected, anchor: .center) }
                    .onChange(of: selected) { _, value in
                        if reduceMotion {
                            proxy.scrollTo(value, anchor: .center)
                        } else {
                            withAnimation(.snappy(duration: 0.24, extraBounce: 0.04)) {
                                proxy.scrollTo(value, anchor: .center)
                            }
                        }
                    }
                }
            }

            if showScreenRecordingReminder {
                HStack(spacing: 8) {
                    Image(systemName: "photo.on.rectangle.angled")
                        .font(.system(size: 12.5))
                        .foregroundStyle(Color(red: 0.58, green: 0.77, blue: 0.99))
                    Text("授予「屏幕录制」可自动升级实时窗口缩略图（仅提醒一次，不授权不影响使用）")
                        .font(.system(size: 11))
                        .foregroundStyle(Color.white.opacity(0.76))
                        .lineLimit(1)
                    Spacer(minLength: 8)
                    Button("前往授权") { onRequestScreenRecording() }
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundStyle(.white)
                        .padding(.horizontal, 9)
                        .padding(.vertical, 4)
                        .background(Palette.primary(.dark), in: RoundedRectangle(cornerRadius: 6, style: .continuous))
                        .buttonStyle(.plain)
                    Button("知道了") { onDismissReminder() }
                        .font(.system(size: 11, weight: .medium))
                        .foregroundStyle(Color.white.opacity(0.75))
                        .padding(.horizontal, 8)
                        .padding(.vertical, 4)
                        .background(Color.white.opacity(0.10), in: RoundedRectangle(cornerRadius: 6, style: .continuous))
                        .buttonStyle(.plain)
                }
                .padding(.horizontal, 12)
                .padding(.vertical, 7)
                .background(Color.white.opacity(0.07), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                .overlay(
                    RoundedRectangle(cornerRadius: 10, style: .continuous)
                        .stroke(Color.white.opacity(0.12), lineWidth: 0.75)
                )
            }
        }
        .fixedSize(horizontal: true, vertical: false)
        .padding(.horizontal, 20)
        .padding(.vertical, 18)
        .glassSurface(.darkOverlay, in: panelShape)
        .glassOverlayShadow(color: .black.opacity(0.58), radius: 34, y: 14)
        .animation(reduceMotion ? nil : .snappy(duration: 0.24, extraBounce: 0.04), value: selected)
        .preferredColorScheme(.dark)
    }

    static func stripWidth(count: Int) -> CGFloat {
        let n = CGFloat(max(count, 1))
        return min(n * 198 + (n - 1) * 12 + 12, 920)
    }

    private func card(_ entry: WindowSwitcher.PickerEntry, index: Int, isSelected: Bool) -> some View {
        let cardShape = RoundedRectangle(cornerRadius: 13, style: .continuous)
        let subtitle = WindowSwitcher.subtitle(for: entry.window, appName: entry.appName)
        let spaceBadge = entry.window.isMinimized ? "已最小化" : (entry.window.onOtherSpace ? "其他桌面" : "桌面 1")
        let bottomCaption: String = {
            if index == 1 { return "默认预选 · 上一窗口" }
            if index == 0 { return "当前窗口" }
            return spaceBadge
        }()
        let thumb = thumbnails[entry.window.windowID]

        return VStack(alignment: .leading, spacing: 9) {
            // 预览区：有 ScreenCaptureKit 实图时平滑淡入，否则展示原生 macOS 窗口结构卡
            ZStack {
                if let thumb {
                    Image(nsImage: thumb)
                        .resizable()
                        .aspectRatio(contentMode: .fill)
                        .frame(width: 178, height: 102)
                        .clipped()
                        .transition(.opacity)
                } else {
                    windowStructurePlaceholder(entry: entry, spaceBadge: spaceBadge)
                }
            }
            .frame(width: 178, height: 102)
            .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 8, style: .continuous)
                    .stroke(Color.white.opacity(0.12), lineWidth: 0.75)
            )
            .animation(reduceMotion ? nil : .easeInOut(duration: 0.18), value: thumb != nil)

            HStack(spacing: 8) {
                appIcon(entry.bundleID)
                    .frame(width: 24, height: 24)
                VStack(alignment: .leading, spacing: 1) {
                    Text(entry.appName)
                        .font(.system(size: 12.5, weight: .semibold))
                        .foregroundStyle(.white)
                        .lineLimit(1)
                    Text(subtitle)
                        .font(.system(size: 10.5))
                        .foregroundStyle(Color.white.opacity(0.68))
                        .lineLimit(1)
                        .truncationMode(.tail)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }

            Text(bottomCaption)
                .font(.system(size: 10, weight: index == 1 ? .semibold : .regular))
                .foregroundStyle(index == 1 ? Color(red: 0.58, green: 0.77, blue: 0.99) : Color.white.opacity(0.55))
                .lineLimit(1)
        }
        .padding(10)
        .frame(width: 198, alignment: .leading)
        .background(
            cardShape.fill(isSelected ? Color.white.opacity(0.11) : Color.white.opacity(0.05))
        )
        .overlay {
            if isSelected {
                cardShape
                    .stroke(Palette.primary(.dark), lineWidth: 2)
                    .matchedGeometryEffect(id: "winFocus", in: winFocusNS)
                    .shadow(color: Palette.primary(.dark).opacity(0.45), radius: 8)
            } else {
                cardShape.stroke(Color.white.opacity(0.10), lineWidth: 0.85)
            }
        }
        .contentShape(cardShape)
        .onTapGesture { onSelectIndex(index) }
    }

    private func windowStructurePlaceholder(entry: WindowSwitcher.PickerEntry, spaceBadge: String) -> some View {
        let tint = structureTint(for: entry.bundleID)
        return VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 4) {
                Circle().fill(Color(red: 1.0, green: 0.37, blue: 0.34)).frame(width: 7, height: 7)
                Circle().fill(Color(red: 1.0, green: 0.74, blue: 0.18)).frame(width: 7, height: 7)
                Circle().fill(Color(red: 0.16, green: 0.79, blue: 0.25)).frame(width: 7, height: 7)
                Spacer()
                Text(spaceBadge)
                    .font(.system(size: 9, weight: .medium))
                    .foregroundStyle(Color.white.opacity(0.52))
            }
            Spacer(minLength: 4)
            VStack(alignment: .leading, spacing: 5) {
                RoundedRectangle(cornerRadius: 2.5)
                    .fill(tint.opacity(0.75))
                    .frame(width: 112, height: 5)
                RoundedRectangle(cornerRadius: 2.5)
                    .fill(Color.white.opacity(0.24))
                    .frame(width: 84, height: 4)
                RoundedRectangle(cornerRadius: 2.5)
                    .fill(Color.white.opacity(0.14))
                    .frame(width: 132, height: 4)
            }
        }
        .padding(10)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .background(
            LinearGradient(
                colors: [tint.opacity(0.24), Color(red: 0.08, green: 0.10, blue: 0.15)],
                startPoint: .topLeading,
                endPoint: .bottomTrailing
            )
        )
    }

    private func structureTint(for bundleID: String?) -> Color {
        guard let b = bundleID else { return Color(red: 0.36, green: 0.56, blue: 0.92) }
        if b.contains("spotify") || b.contains("QQMusic") { return Color(red: 0.18, green: 0.78, blue: 0.45) }
        if b.contains("anthropic") || b.contains("claude") { return Color(red: 0.85, green: 0.47, blue: 0.34) }
        if b.contains("Chrome") { return Color(red: 0.26, green: 0.52, blue: 0.96) }
        if b.contains("ghostty") || b.contains("Terminal") || b.contains("iTerm") { return Color(red: 0.38, green: 0.65, blue: 0.98) }
        return Color(red: 0.52, green: 0.58, blue: 0.72)
    }

    @ViewBuilder private func appIcon(_ bundleID: String?) -> some View {
        if let bundleID {
            SceneBrandLogoView(profileID: bundleID, size: 24)
        } else {
            Image(systemName: "app.dashed")
                .font(.system(size: 18))
                .foregroundStyle(Color.white.opacity(0.6))
        }
    }
}

/// 系统功能菜单（V1 恒暗黑曜玻璃 3×3 原生 SF Symbols 网格 + 分隔红标高危区 3.0s 向上填满安全确认）。
struct SystemMenuView: View {
    let selected: Int
    var dangerHold: DangerHoldState = .idle
    var onTriggerRegular: ((Int) -> Void)? = nil
    var onBeginDangerHold: ((Int) -> Void)? = nil
    var onCancelDangerHold: (() -> Void)? = nil

    @Namespace private var sysTileFocusNS
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var pointerHoldingIndex: Int? = nil

    var body: some View {
        let shouldAnimateTimeline = dangerHold.isConfirming && dangerHold.fixedProgress == nil
        TimelineView(.animation(minimumInterval: 1.0 / 60.0, paused: !shouldAnimateTimeline)) { context in
            menuSurface(now: context.date)
        }
        .preferredColorScheme(.dark)
    }

    private func menuSurface(now: Date) -> some View {
        let panelShape = RoundedRectangle(cornerRadius: 20, style: .continuous)
        let normal = SystemMenuCatalog.items.enumerated().filter { !$0.element.dangerous }
        let dangerous = SystemMenuCatalog.items.enumerated().filter { $0.element.dangerous }
        let columns = Array(repeating: GridItem(.fixed(184), spacing: 10),
                            count: SystemMenuCatalog.columns)
        let dangerStatusText: String = {
            if let activeIdx = dangerHold.activeIndex {
                return dangerHold.countdownLabel(at: now, for: activeIdx)
            }
            return "按住 3.0s 填满方框确认"
        }()

        return VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 10) {
                Image(systemName: "square.grid.3x3")
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundStyle(Color(red: 0.58, green: 0.77, blue: 0.99))
                VStack(alignment: .leading, spacing: 2) {
                    Text("系统功能菜单")
                        .font(.system(size: 14.5, weight: .semibold))
                        .foregroundStyle(.white)
                    Text("方向键 2D 滑移选择 · 底部高危项需持续按住 OK 或左键 3 秒自下而上填满确认")
                        .font(.system(size: 11))
                        .foregroundStyle(Color.white.opacity(0.60))
                }
                Spacer(minLength: 8)
            }

            LazyVGrid(columns: columns, spacing: 10) {
                ForEach(normal, id: \.offset) { index, item in
                    regularTile(item, index: index, isSelected: index == selected)
                }
            }

            VStack(alignment: .leading, spacing: 9) {
                Rectangle()
                    .fill(Color(red: 0.97, green: 0.44, blue: 0.44).opacity(0.28))
                    .frame(height: 1)
                HStack {
                    Text("高危操作安全区 · 持续按住 3 秒确认")
                        .font(.system(size: 11, weight: .medium))
                        .foregroundStyle(Color(red: 0.99, green: 0.65, blue: 0.65))
                    Spacer()
                    Text(dangerStatusText)
                        .font(.system(size: 11, weight: .semibold).monospacedDigit())
                        .contentTransition(.numericText(countsDown: true))
                        .foregroundStyle(dangerHold.isConfirming ? Color(red: 1.0, green: 0.80, blue: 0.80) : Color.white.opacity(0.60))
                }
                HStack(spacing: 10) {
                    ForEach(dangerous, id: \.offset) { index, item in
                        dangerTile(item, index: index, isSelected: index == selected, now: now)
                    }
                }
            }
            .padding(.top, 2)
        }
        .fixedSize(horizontal: true, vertical: false)
        .padding(.vertical, 18)
        .padding(.horizontal, 20)
        .glassSurface(.darkOverlay, in: panelShape)
        .glassOverlayShadow(color: .black.opacity(0.58), radius: 34, y: 14)
        .animation(reduceMotion ? nil : .snappy(duration: 0.20), value: selected)
    }

    private func regularTile(_ item: SystemMenuItem, index: Int, isSelected: Bool) -> some View {
        let shape = RoundedRectangle(cornerRadius: 12, style: .continuous)
        return VStack(spacing: 7) {
            ZStack {
                RoundedRectangle(cornerRadius: 9, style: .continuous)
                    .fill(medallionGradient(for: index))
                Image(systemName: item.symbol)
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundStyle(.white)
            }
            .frame(width: 32, height: 32)
            Text(item.title)
                .font(.system(size: 12, weight: .semibold))
                .foregroundStyle(.white)
                .lineLimit(1)
        }
        .frame(width: 184, height: 78)
        .background(shape.fill(isSelected ? Color.white.opacity(0.12) : Color.white.opacity(0.05)))
        .overlay {
            if isSelected {
                shape
                    .stroke(Palette.primary(.dark), lineWidth: 2)
                    .matchedGeometryEffect(id: "sysTileFocus", in: sysTileFocusNS)
                    .shadow(color: Palette.primary(.dark).opacity(0.42), radius: 8)
            } else {
                shape.stroke(Color.white.opacity(0.10), lineWidth: 0.85)
            }
        }
        .contentShape(shape)
        .onTapGesture { onTriggerRegular?(index) }
    }

    private func dangerTile(_ item: SystemMenuItem, index: Int, isSelected: Bool, now: Date) -> some View {
        let shape = RoundedRectangle(cornerRadius: 12, style: .continuous)
        let fillProgress = dangerHold.progress(at: now, for: index)
        let countdownText = dangerHold.countdownLabel(at: now, for: index)
        let isHoldingThis = dangerHold.activeIndex == index

        return ZStack {
            // 持久向上填充红底：自下而上按 3.0s 推进，提前松手 .smooth(0.18s) 回退归零
            Rectangle()
                .fill(LinearGradient(
                    colors: [Palette.dangerFill.opacity(0.86), Palette.danger(.dark).opacity(0.46)],
                    startPoint: .bottom,
                    endPoint: .top
                ))
                .overlay(alignment: .top) {
                    if fillProgress > 0.005 {
                        Rectangle()
                            .fill(Color(red: 1.0, green: 0.79, blue: 0.79).opacity(0.90))
                            .frame(height: 1.5)
                    }
                }
                .scaleEffect(y: fillProgress, anchor: .bottom)
                .animation(fillProgress == 0 && !reduceMotion ? .smooth(duration: 0.18) : nil,
                           value: fillProgress)

            VStack(spacing: 4) {
                ZStack {
                    RoundedRectangle(cornerRadius: 8, style: .continuous)
                        .fill(LinearGradient(
                            colors: [Palette.dangerFill, Color(red: 0.60, green: 0.11, blue: 0.11)],
                            startPoint: .topLeading,
                            endPoint: .bottomTrailing
                        ))
                    Image(systemName: item.symbol)
                        .font(.system(size: 14, weight: .semibold))
                        .foregroundStyle(.white)
                }
                .frame(width: 28, height: 28)

                Text(item.title)
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(.white)
                    .lineLimit(1)

                Text(countdownText)
                    .font(.system(size: 10, weight: isHoldingThis ? .semibold : .medium).monospacedDigit())
                    .contentTransition(.numericText(countsDown: true))
                    .foregroundStyle(Color(red: 1.0, green: 0.80, blue: 0.80))
                    .lineLimit(1)
            }
        }
        .frame(width: 184, height: 82)
        .background(
            shape.fill(isSelected
                       ? Palette.danger(.dark).opacity(0.20)
                       : Palette.danger(.dark).opacity(0.09))
        )
        .clipShape(shape)
        .overlay {
            if isSelected {
                shape
                    .stroke(Palette.danger(.dark), lineWidth: 2)
                    .matchedGeometryEffect(id: "sysTileFocus", in: sysTileFocusNS)
                    .shadow(color: Palette.danger(.dark).opacity(0.45), radius: 10)
            } else {
                shape.stroke(Palette.danger(.dark).opacity(0.28), lineWidth: 0.9)
            }
        }
        .contentShape(shape)
        .gesture(
            DragGesture(minimumDistance: 0)
                .onChanged { value in
                    let hitBounds = CGRect(origin: .zero, size: CGSize(width: 184, height: 82))
                    if hitBounds.contains(value.location) {
                        if pointerHoldingIndex != index {
                            pointerHoldingIndex = index
                            onBeginDangerHold?(index)
                        }
                    } else if pointerHoldingIndex == index {
                        // 拖离高危卡片区域即视为反悔，立即终止 3.0s 确认。
                        pointerHoldingIndex = nil
                        onCancelDangerHold?()
                    }
                }
                .onEnded { _ in
                    if pointerHoldingIndex == index {
                        pointerHoldingIndex = nil
                        onCancelDangerHold?()
                    }
                }
        )
        .onChange(of: dangerHold.activeIndex) { _, active in
            if active != index && pointerHoldingIndex == index {
                pointerHoldingIndex = nil
            }
        }
    }

    private func medallionGradient(for index: Int) -> LinearGradient {
        let palette: [(Color, Color)] = [
            (Color(red: 0.23, green: 0.51, blue: 0.96), Color(red: 0.14, green: 0.35, blue: 0.80)),
            (Color(red: 0.31, green: 0.44, blue: 0.92), Color(red: 0.21, green: 0.29, blue: 0.72)),
            (Color(red: 0.06, green: 0.65, blue: 0.78), Color(red: 0.04, green: 0.45, blue: 0.58)),
            (Color(red: 0.36, green: 0.42, blue: 0.52), Color(red: 0.24, green: 0.29, blue: 0.38)),
            (Color(red: 0.36, green: 0.42, blue: 0.52), Color(red: 0.24, green: 0.29, blue: 0.38)),
            (Color(red: 0.55, green: 0.34, blue: 0.94), Color(red: 0.39, green: 0.20, blue: 0.74)),
            (Color(red: 0.11, green: 0.67, blue: 0.38), Color(red: 0.07, green: 0.49, blue: 0.27)),
            (Color(red: 0.85, green: 0.47, blue: 0.08), Color(red: 0.65, green: 0.33, blue: 0.05)),
            (Color(red: 0.33, green: 0.37, blue: 0.45), Color(red: 0.21, green: 0.24, blue: 0.31)),
        ]
        let pair = palette[index % palette.count]
        return LinearGradient(colors: [pair.0, pair.1], startPoint: .topLeading, endPoint: .bottomTrailing)
    }
}

/// 悬浮环形液态玻璃 App 轮盘（无外围矩形框，支持全部运行中应用，单页最多 10 节点、超出无缝翻页 + 最短弧连续旋转指示点 + 172px 磨砂中心透镜 + 3.0s 径向表圈）。
struct AppWheelView: View {
    struct Entry: Equatable {
        let name: String
        let bundleID: String?
        var profileID: String? = nil
        var categoryBadge: String? = nil
        var isMRU: Bool = true

        var logoProfileID: String {
            profileID ?? bundleID ?? "global"
        }
    }

    let apps: [Entry]
    let selected: Int
    var cumulativeAngle: Double = 0
    var direction: Int = 0
    var idleDeadline: Date? = nil
    var fixedIdleFraction: Double? = nil
    var onSelectIndex: ((Int) -> Void)? = nil

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    private let orbitRadius: CGFloat = 148
    private let wheelSize: CGFloat = 400
    private let lensSize: CGFloat = 172

    var body: some View {
        let shouldTickBezel = idleDeadline != nil && fixedIdleFraction == nil && !apps.isEmpty
        TimelineView(.animation(minimumInterval: 1.0 / 30.0, paused: !shouldTickBezel)) { context in
            content(now: context.date)
        }
        .preferredColorScheme(.dark)
    }

    private func remainingBezelFraction(at now: Date) -> CGFloat {
        if let fixed = fixedIdleFraction {
            return CGFloat(min(1.0, max(0.0, fixed)))
        }
        guard let deadline = idleDeadline else { return 0.78 }
        let rem = max(0, deadline.timeIntervalSince(now))
        return CGFloat(min(1.0, rem / 3.0))
    }

    @ViewBuilder
    private func content(now: Date) -> some View {
        if apps.isEmpty {
            emptyLens
        } else if apps.count == 1 {
            singleAppLens(entry: apps[0], bezelFraction: remainingBezelFraction(at: now))
        } else {
            orbitWheel(bezelFraction: remainingBezelFraction(at: now))
        }
    }

    private var emptyLens: some View {
        VStack(spacing: 8) {
            Image(systemName: "circle.dashed")
                .font(.system(size: 28, weight: .medium))
                .foregroundStyle(Color.white.opacity(0.65))
            Text("暂无运行中的 App")
                .font(.system(size: 13.5, weight: .semibold))
                .foregroundStyle(.white)
            Text("打开任意桌面应用后即可在此快速切换")
                .font(.system(size: 11))
                .foregroundStyle(Color.white.opacity(0.62))
                .multilineTextAlignment(.center)
        }
        .padding(20)
        .frame(width: 220, height: 220)
        .glassSurface(.darkOverlay, in: Circle())
        .glassOverlayShadow(color: .black.opacity(0.55), radius: 28, y: 12)
    }

    private func singleAppLens(entry: Entry, bezelFraction: CGFloat) -> some View {
        ZStack {
            Circle()
                .stroke(Color.white.opacity(0.14), lineWidth: 1.5)
                .frame(width: 212, height: 212)
            Circle()
                .trim(from: 0, to: bezelFraction)
                .stroke(Color(red: 0.45, green: 0.70, blue: 1.0).opacity(0.88),
                        style: StrokeStyle(lineWidth: 2, lineCap: .round))
                .rotationEffect(.degrees(-90))
                .frame(width: 212, height: 212)

            VStack(spacing: 6) {
                wheelLogo(entry: entry, size: 46)
                Text(entry.name)
                    .font(.system(size: 14, weight: .bold))
                    .foregroundStyle(.white)
                    .lineLimit(1)
                Text("当前唯一活跃 App")
                    .font(.system(size: 10.5, weight: .semibold))
                    .foregroundStyle(Palette.success(.dark))
                    .padding(.horizontal, 7)
                    .padding(.vertical, 2)
                    .background(Palette.success(.dark).opacity(0.16), in: Capsule())
                Text("按 OK 保持当前 · 返回关闭")
                    .font(.system(size: 10))
                    .foregroundStyle(Color.white.opacity(0.68))
            }
            .padding(18)
        }
        .frame(width: 216, height: 216)
        .glassSurface(.darkOverlay, in: Circle())
        .glassOverlayShadow(color: .black.opacity(0.55), radius: 28, y: 12)
        .onTapGesture { onSelectIndex?(0) }
    }

    private func orbitWheel(bezelFraction: CGFloat) -> some View {
        let clampedSelected = apps.indices.contains(selected) ? selected : 0
        let activeEntry = apps[clampedSelected]
        let slice = AppWheelRotation.pageSlice(totalCount: apps.count, selectedIndex: clampedSelected)
        let pageEntries = Array(apps[slice.startIndex..<slice.endIndex])
        let ringOuter: CGFloat = 382
        let ringStroke: CGFloat = 94
        let isDensePage = pageEntries.count > 8
        let orbSize: CGFloat = isDensePage ? 50 : 56
        let logoSize: CGFloat = isDensePage ? 30 : 34
        let effectiveOrbitRadius: CGFloat = isDensePage ? 152 : orbitRadius
        let statusBadge: String = activeEntry.categoryBadge
            ?? (clampedSelected == 0 ? "当前前台" : (activeEntry.isMRU ? "最近使用" : "运行中"))
        let footerHint: String = slice.pageCount > 1
            ? "第 \(slice.pageIndex + 1)/\(slice.pageCount) 页 · \(clampedSelected + 1)/\(apps.count)"
            : "按 OK 切换并套用场景"

        return ZStack {
            // 1. 悬浮恒暗液态玻璃圆环（严格无外围矩形底框）
            Circle()
                .strokeBorder(Color.clear, lineWidth: 0)
                .frame(width: ringOuter, height: ringOuter)
                .glassSurface(.darkOverlay, in: Circle())
                .mask(
                    Circle()
                        .strokeBorder(Color.white, lineWidth: ringStroke)
                        .frame(width: ringOuter, height: ringOuter)
                )
                .overlay(
                    Circle()
                        .strokeBorder(Color.white.opacity(0.20), lineWidth: 1)
                        .frame(width: ringOuter, height: ringOuter)
                )
                .overlay(
                    Circle()
                        .strokeBorder(Color.white.opacity(0.16), lineWidth: 1)
                        .frame(width: ringOuter - ringStroke * 2, height: ringOuter - ringStroke * 2)
                )
                .glassOverlayShadow(color: .black.opacity(0.54), radius: 30, y: 14)

            // 2. 沿 cumulativeAngle 最短弧连续旋转的蓝光指示轨道点
            ZStack {
                Circle()
                    .stroke(Color.white.opacity(0.12), lineWidth: 1)
                    .frame(width: 214, height: 214)
                Circle()
                    .fill(Color(red: 0.38, green: 0.65, blue: 0.98))
                    .frame(width: 9, height: 9)
                    .shadow(color: Palette.primary(.dark), radius: 8)
                    .shadow(color: .white.opacity(0.85), radius: 2)
                    .offset(y: -107)
            }
            .rotationEffect(.degrees(cumulativeAngle))
            .animation(reduceMotion ? nil : .interactiveSpring(response: 0.30, dampingFraction: 0.82),
                       value: cumulativeAngle)
            .allowsHitTesting(false)

            // 3. 居中 172px 磨砂透镜 + 3.0s 径向倒计时外圈
            ZStack {
                Circle()
                    .fill(RadialGradient(
                        colors: [Color.white.opacity(0.10), Color.clear],
                        center: .topLeading,
                        startRadius: 10,
                        endRadius: 130
                    ))
                    .frame(width: lensSize, height: lensSize)
                    .glassSurface(.darkOverlay, in: Circle())
                    .overlay(Circle().stroke(Color.white.opacity(0.20), lineWidth: 0.75))
                    .glassOverlayShadow(color: .black.opacity(0.48), radius: 24, y: 10)

                Circle()
                    .stroke(Color.white.opacity(0.12), lineWidth: 1.5)
                    .frame(width: lensSize + 4, height: lensSize + 4)
                Circle()
                    .trim(from: 0, to: bezelFraction)
                    .stroke(Color(red: 0.45, green: 0.70, blue: 1.0).opacity(0.88),
                            style: StrokeStyle(lineWidth: 2, lineCap: .round))
                    .rotationEffect(.degrees(-90))
                    .frame(width: lensSize + 4, height: lensSize + 4)

                VStack(spacing: 4) {
                    wheelLogo(entry: activeEntry, size: 42)
                    Text(activeEntry.name)
                        .font(.system(size: 13.5, weight: .bold))
                        .foregroundStyle(.white)
                        .lineLimit(1)
                        .frame(maxWidth: 134)
                    Text(statusBadge)
                        .font(.system(size: 10, weight: .semibold))
                        .foregroundStyle(Palette.success(.dark))
                        .padding(.horizontal, 6)
                        .padding(.vertical, 1.5)
                        .background(Palette.success(.dark).opacity(0.16), in: Capsule())
                        .noWrap()
                    Text(footerHint)
                        .font(.system(size: 9.5))
                        .foregroundStyle(Color.white.opacity(0.68))
                        .lineLimit(1)
                }
                .id(clampedSelected)
                .transition(reduceMotion
                            ? .opacity
                            : .asymmetric(
                                insertion: .offset(x: CGFloat(direction == 0 ? 1 : direction) * 16).combined(with: .opacity),
                                removal: .offset(x: CGFloat(direction == 0 ? -1 : -direction) * 16).combined(with: .opacity)
                            ))
                .animation(reduceMotion ? nil : .snappy(duration: 0.20), value: clampedSelected)
            }

            // 4. 当前页环轨应用图标节点（支持鼠标点击直达，超过 10 个运行中应用自动分页）
            ForEach(Array(pageEntries.enumerated()), id: \.offset) { localIdx, entry in
                let globalIdx = slice.startIndex + localIdx
                let rad = (Double(localIdx) * (360.0 / Double(max(1, pageEntries.count))) - 90.0) * .pi / 180.0
                let isSel = globalIdx == clampedSelected
                let orbShape = RoundedRectangle(cornerRadius: isDensePage ? 13 : 15, style: .continuous)
                Button {
                    onSelectIndex?(globalIdx)
                } label: {
                    ZStack {
                        orbShape
                            .fill(isSel ? Color.white.opacity(0.22) : Color.white.opacity(0.09))
                        wheelLogo(entry: entry, size: logoSize)
                    }
                    .frame(width: orbSize, height: orbSize)
                    .overlay(
                        orbShape.stroke(isSel ? Color.white.opacity(0.90) : Color.white.opacity(0.18),
                                        lineWidth: isSel ? 1.6 : 0.9)
                    )
                    .shadow(color: isSel ? Palette.primary(.dark).opacity(0.55) : .black.opacity(0.32),
                            radius: isSel ? 14 : 6, y: 4)
                    .scaleEffect(isSel ? (isDensePage ? 1.16 : 1.20) : 1.0)
                    .animation(reduceMotion ? nil : .snappy(duration: 0.20), value: isSel)
                }
                .buttonStyle(.plain)
                .offset(x: effectiveOrbitRadius * CGFloat(cos(rad)), y: effectiveOrbitRadius * CGFloat(sin(rad)))
                .zIndex(isSel ? 6 : 4)
                .help(entry.name)
            }
        }
        .frame(width: wheelSize, height: wheelSize)
    }

    @ViewBuilder
    private func wheelLogo(entry: Entry, size: CGFloat) -> some View {
        if let profileID = entry.profileID, SceneCatalog.descriptor(for: profileID) != nil {
            SceneBrandLogoView(profileID: profileID, size: size)
        } else if let bundleID = entry.bundleID {
            SceneBrandLogoView(profileID: bundleID, size: size)
        } else {
            Image(systemName: "app.dashed")
                .font(.system(size: size * 0.58))
                .foregroundStyle(Color.white.opacity(0.72))
                .frame(width: size, height: size)
        }
    }
}

/// App 控制模式（层 2）顶部灵动岛宿主：持久视图驱动 .move(edge: .top) + .scale(0.94) 弹性进退场与切场景水平滑移。
private struct ControlModeIslandHost: View {
    @ObservedObject var state: ControlModeHUDState
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        ZStack(alignment: .top) {
            if state.isVisible {
                ControlModeIslandView(
                    profileID: state.profileID,
                    sceneName: state.sceneName,
                    exitKeyLabel: state.exitKeyLabel,
                    exitHintText: state.exitHintText,
                    rows: state.rows,
                    sceneRevision: state.sceneRevision,
                    transitionDirection: state.transitionDirection
                )
                .transition(reduceMotion
                            ? .opacity
                            : .move(edge: .top)
                                .combined(with: .scale(scale: 0.94, anchor: .top))
                                .combined(with: .opacity))
            }
        }
        // 四周预留足量透明缓冲，防止 28pt 投影被 NSPanel 边界裁成矩形暗框
        .padding(.horizontal, 40)
        .padding(.top, 12)
        .padding(.bottom, 44)
        .preferredColorScheme(.dark)
        .animation(reduceMotion ? nil : .spring(response: 0.32, dampingFraction: 0.82), value: state.isVisible)
    }
}

/// 顶部恒暗黑曜玻璃灵动岛卡片：场景官方 Logo + 状态胶囊 + 4 键横向速查条（非捕获，可点穿）。
struct ControlModeIslandView: View {
    let profileID: String
    let sceneName: String
    var exitKeyLabel: String = "TV"
    var exitHintText: String? = nil
    let rows: [(key: RemoteKey, label: String)]
    var sceneRevision: Int = 0
    var transitionDirection: Int = 1

    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: 20, style: .continuous)
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 11) {
                SceneBrandLogoView(profileID: profileID, size: 32)
                VStack(alignment: .leading, spacing: 2) {
                    HStack(spacing: 7) {
                        Text("\(sceneName) · APP控制")
                            .font(.system(size: 14, weight: .semibold))
                            .foregroundStyle(.white)
                            .lineLimit(1)
                        Text("APP控制生效中")
                            .font(.system(size: 10, weight: .semibold))
                            .foregroundStyle(Palette.success(.dark))
                            .padding(.horizontal, 6)
                            .padding(.vertical, 2)
                            .background(Palette.success(.dark).opacity(0.16), in: Capsule())
                            .noWrap()
                    }
                    Text("切换前台 App 自动套用其专属按键，切回后自动恢复 · \(exitHintText ?? "再按 \(exitKeyLabel) 退出")")
                        .font(.system(size: 11))
                        .foregroundStyle(Color.white.opacity(0.68))
                        .lineLimit(1)
                }
            }

            if !rows.isEmpty {
                Divider().overlay(Color.white.opacity(0.12))
                HStack(spacing: 8) {
                    ForEach(Array(rows.enumerated()), id: \.offset) { _, item in
                        let cardShape = RoundedRectangle(cornerRadius: 9, style: .continuous)
                        VStack(alignment: .leading, spacing: 2) {
                            Text(KeyDisplay.badge(item.key))
                                .font(.system(size: 10, weight: .semibold))
                                .foregroundStyle(Color(red: 0.58, green: 0.77, blue: 0.99))
                                .noWrap()
                            Text(item.label)
                                .font(.system(size: 11.5, weight: .semibold))
                                .foregroundStyle(.white)
                                .lineLimit(1)
                                .truncationMode(.tail)
                        }
                        .padding(.horizontal, 11)
                        .padding(.vertical, 6)
                        .frame(minWidth: 124, maxWidth: 220, alignment: .leading)
                        .background(Color.white.opacity(0.08), in: cardShape)
                        .clipShape(cardShape)
                        .overlay(cardShape.stroke(Color.white.opacity(0.11), lineWidth: 0.75))
                        .fixedSize(horizontal: true, vertical: false)
                    }
                }
            }
        }
        .id(sceneRevision)
        .transition(reduceMotion
                    ? .opacity
                    : .asymmetric(
                        insertion: .move(edge: transitionDirection >= 0 ? .trailing : .leading).combined(with: .opacity),
                        removal: .move(edge: transitionDirection >= 0 ? .leading : .trailing).combined(with: .opacity)
                    ))
        .animation(reduceMotion ? nil : .snappy(duration: 0.24, extraBounce: 0.04), value: sceneRevision)
        .padding(.horizontal, 16)
        .padding(.vertical, 13)
        .fixedSize()
        .glassSurface(.darkOverlay, in: shape)
        .glassOverlayShadow(color: .black.opacity(0.32), radius: 22, y: 10)
        .preferredColorScheme(.dark)
    }
}
