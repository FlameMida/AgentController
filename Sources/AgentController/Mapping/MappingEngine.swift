import Foundation
import os

/// TapEngine 回调线程同步读取的原子分流快照（M3 方向键三态分流）。
/// 写方在引擎串行 queue 内整体替换，读方（CGEventTap runloop 线程）无阻塞读；
/// 允许毫秒级陈旧（见 MappingEngine.publishTapRoute 的竞争窗口注释），但保证不撕裂。
struct TapRoute: Sendable, Equatable {
    /// 生效层（0=基础层）。非 0 时方向键必须走引擎（层覆盖可能改语义）。
    var effectiveLayer: Int = 0
    /// 「纯原生 tap」的方向键集合：tap=对应原生方向键 keyStroke 且无有效 hold/double。
    /// layers 允许存在——层激活与否由 effectiveLayer 单独把关。
    var nativeDirections: Set<RemoteKey> = []
    /// M5 v2 浮层捕获态：true=有浮层打开，遥控键（含方向键）必须全部吞给引擎，
    /// 由引擎转发给浮层的 OverlayKeyHandler，绝不透传原生方向键。
    var uiCapture: Bool = false
    /// 鼠标模式捕获态：true=方向键吞给引擎（MouseMode.handle 消费为光标移动）。
    var mouseCapture: Bool = false
}

/// 按键映射状态机（DESIGN.md §3.1-§3.3）。
///
/// 职责：把 `HIDEngine` 产出的原始 `ButtonEvent` 流，按每个物理键的触发模型
/// （tap / hold / double / layer）解析成 `Action`，交给 `ActionRunning` 执行。
/// 不碰硬件、不碰 UI，纯逻辑 + 定时器。
///
/// 触发模型（逐键、互相独立的小状态机）：
/// - tap：按下后在 holdMs 内松开 = 短按。若该键配了有效 `double` 且 `doubleMs>0`，松开后进入
///   `waitingDouble`，等满 doubleMs 窗口确认没有第二次按下才发 tap；否则（无 double 或
///   doubleMs==0）松开即零延迟发 tap。
/// - hold：按住超过 holdMs 未松开 = 长按（串行 queue 上 asyncAfter 定时）。触发后打
///   `holdFired` 标记，松开时不再补发 tap。
/// - double：`doubleMs>0` 时，`waitingDouble` 期间的第二次按下即判定双击，立即发 `double`
///   动作并吞掉这次按下的 tap/hold。
/// - layer：hold 动作为 `.layerMomentary(n)` 时（仅允许层 2 / 层 3），按住期间生效层 n，
///   松开回落；`.layerToggle(n)` 点击锁定/解锁。生效层变化调 `delegate.layerChanged`。层激活时，
///   其他键的短按优先查 `binding.layers["\(层)"]`，缺失再退回 `tap`。
///
/// 绑定解析：per-app overlay 按动作槽覆盖；同一键未声明的 tap/hold/double/模式动作
/// 继续继承 global，避免 App Profile 覆盖短按后意外丢掉全局功能模式。
///
/// 线程模型：对外方法（`setConfig`/`setActiveProfile`/`handle`）都把工作投递到同一条串行
/// queue，所有可变状态与定时器回调都只在该 queue 上读写。定时器不用 DispatchWorkItem 取消，
/// 而是每个键持一个自增 `seq` 令牌，回调进来先校验令牌是否仍是最新——按下/松开/被抢占都会
/// 递增令牌，从而作废在途的旧定时器（等价于取消，且对重入更稳）。
///
/// 并发标注：隔离由串行 queue 而非编译器保证，故 `@unchecked Sendable`（同 `ATVVBridge`）。
final class MappingEngine: @unchecked Sendable {

    /// 结构化层状态快照（区分锁定层、瞬时层与瞬时持有键，供 HUD / 提示条生成准确退出提示）。
    struct LayerState: Equatable, Sendable {
        let effectiveLayer: Int
        let lockedLayer: Int
        let momentaryLayer: Int?
        let momentaryOwner: RemoteKey?

        static let base = LayerState(effectiveLayer: 0, lockedLayer: 0, momentaryLayer: nil, momentaryOwner: nil)
    }

    /// 完整层状态变化回调（即便 effectiveLayer 数值未变，如锁定层 2 上叠加瞬时层 2 也会触发）。
    var onLayerStateChanged: ((LayerState) -> Void)?

    // MARK: - 逐键状态

    private enum Phase {
        case idle           // 空闲
        case down           // 物理按下中，hold 定时器在途
        case waitingDouble  // 已松开一次，等 doubleMs 窗口确认是否双击
        case consumed       // 本次按压已决断（双击/跨激活取消），等物理松开，松开时不产出
    }

    private struct KeyState {
        var phase: Phase = .idle
        var seq: Int = 0            // 定时器令牌：任何状态迁移都自增以作废在途回调
        var holdFired = false       // 本次按压的 hold 是否已触发
    }

    // MARK: - 依赖与配置

    private let runner: ActionRunning
    private weak var delegate: MappingEngineDelegate?

    private var config: MappingConfig
    private var globalProfile: [String: KeyBinding]
    private var activeOverlay: [String: KeyBinding]?   // 当前前台 app 的覆盖层（nil=纯 global）
    private var activeBundleID: String?

    // MARK: - 运行时状态

    private var states: [RemoteKey: KeyState] = [:]

    /// 锁定层（layerToggle 设置，0=基础层）。
    private var lockedLayer = 0
    /// 瞬时层（layerMomentary 设置，按住期间覆盖 lockedLayer）。
    private var momentaryLayer: Int?
    /// 瞬时层的持有键，松开时清除。
    private var momentaryOwner: RemoteKey?
    /// 上次通知过的生效层，去重 layerChanged。
    private var lastNotifiedLayer = 0
    /// 上次通知过的完整层状态，去重 onLayerStateChanged。
    private var lastNotifiedLayerState: LayerState = .base
    /// 锁定层长时无遥控操作自动回到基础层，防止用户忘记退出后按键语义一直改变。
    static let lockedLayerIdleMs = 20_000
    /// 自增令牌作废旧的空闲回调，与按键定时器使用同一模式。
    private var lockedLayerIdleSeq = 0

    /// 生效层 = 瞬时层优先，否则锁定层。
    private var effectiveLayer: Int { momentaryLayer ?? lockedLayer }

    /// 浮层键捕获（M5 v2「UI 模态路由」）：非 nil 时按键事件不走动作分发，
    /// 经 mainDispatch 投递到主线程交给浮层处理；浮层关闭（置 nil）即恢复。
    private var overlayHandler: ((ButtonEvent) -> Void)?
    /// 识别按键模式独占捕获：非 nil 时吞掉全部遥控键（含方向键、功能键与逃生键）仅用于识别回显，绝不触发任何映射动作。
    private var keyLearnHandler: ((ButtonEvent) -> Void)?

    // MARK: - 全局逃生键（P2：模式迷路兜底）

    /// 长按逃生键 1.5s = 逃生：清所有层、退出 App 控制模式、关闭所有浮层，回基础层。
    /// 硬编码、独立于配置——迷路的用户不需要记得自己配过什么。小米用 menu，Google 用 youtube。
    static let escapeHatchKeys: Set<RemoteKey> = [.menu, .youtube]
    private static let escapeHoldMs = 1500
    /// 逃生定时器令牌：菜单键任何按下/松开都自增，作废在途回调（同 KeyState.seq 机制）。
    private var escapeSeq = 0
    /// 外部应用激活代际（线程安全只读；跨外部应用切场景同步递增，用于主线程排队动作与语音短按复检）。
    private let activationEpochLock = OSAllocatedUnfairLock<UInt64>(initialState: 1)
    /// 基础态返回键长按连续退格间隔（ms）。
    static let backRepeatIntervalMs = 75
    /// 基础态仅绑双击无长按的方向键按住连发原生光标间隔（ms）。
    static let arrowRepeatIntervalMs = 75
    /// UI 侧接线钩子（主线程回调）：逃生触发时关闭所有浮层/HUD（OverlayCenter 全收）。
    /// 引擎自身已清捕获态与层，未接线（CLI 模式）也能自愈；接线期设置，之后只读。
    var onEscapeHatch: (() -> Void)?
    /// 切入层或鼠标模式需要关闭当前浮层时于主线程回调（UI 侧接 `overlayCenter?.close()`）。
    var onDismissOverlay: (() -> Void)?
    /// 外部打断（蓝牙断连、系统睡眠、遥控暂停、Secure Input 切换）需立即终止高危 3.0s 确认计时时主线程回调。
    var onCancelOverlayConfirm: (() -> Void)?

    // MARK: - 暂停遥控（suspend）

    /// 暂停位（跨线程只读查询用锁；变更在引擎执行上下文内完成）。
    private let suspendedLock = OSAllocatedUnfairLock(initialState: false)
    /// 只读：遥控是否处于暂停态（UI toggle 显示用，任意线程可读）。
    var isSuspended: Bool { suspendedLock.withLock { $0 } }
    /// 暂停态变化钩子（引擎执行上下文回调；AppServices 接线：
    /// true → TapEngine 保留 hidutil 映射并吞掉全部遥控中转键、语音链路忽略新会话，
    /// false → 恢复正常分发。接线期设置，之后只读。
    var onSuspendChanged: ((Bool) -> Void)?

    /// 暂停/恢复遥控。暂停期间所有按键事件（含 IOHID 通道的返回键）在引擎入口丢弃，
    /// 并复位输入运行态（清层/在途定时器，防卡键卡层）；重复设置同值为幂等无副作用。
    func setSuspended(_ suspended: Bool) {
        dispatch { [weak self] in
            guard let self else { return }
            let changed = self.suspendedLock.withLock { current -> Bool in
                guard current != suspended else { return false }
                current = suspended
                return true
            }
            guard changed else { return }
            // 暂停即回到干净基态：锁定层一并清除（_resetInputState 只清瞬时层），
            // 恢复后从基础层开始，不残留看不见的模式态；鼠标模式一并退出。
            if suspended {
                self.lockedLayer = 0
                self.invalidateLockedLayerIdleTimer()
                self.deactivateMouse()
            }
            self._resetInputState(suspended ? "遥控暂停" : "遥控恢复")
            self.onSuspendChanged?(suspended)
        }
    }

    // MARK: - 分流快照（tap 回调线程读，引擎 queue 写）

    /// 层/纯原生的分流判定读本快照（毫秒级陈旧可接受）；不在 tap 回调里
    /// 同步 dispatch 到引擎 queue（有死锁/输入延迟风险）。
    private let tapRouteLock = OSAllocatedUnfairLock(initialState: TapRoute())

    /// 供 TapEngine 在回调线程同步读取的分流快照。
    var tapRoute: TapRoute { tapRouteLock.withLock { $0 } }

    /// 在引擎 queue 内重算并整体替换快照。调用时机：init、setConfig、setActiveProfile、生效层变化。
    private func publishTapRoute() {
        var native: Set<RemoteKey> = []
        for dir: RemoteKey in [.up, .down, .left, .right] {
            let b = binding(for: dir)
            let hasEffectiveHold = effectiveAction(b?.hold) != nil
            let hasEffectiveDouble = config.settings.doubleMs > 0 && effectiveAction(b?.double) != nil
            if !hasEffectiveHold && !hasEffectiveDouble {
                native.insert(dir)
            }
        }
        let route = TapRoute(effectiveLayer: effectiveLayer,
                             nativeDirections: native,
                             uiCapture: overlayHandler != nil || keyLearnHandler != nil,
                             mouseCapture: isMouseActive())
        tapRouteLock.withLock { current in
            current = route
        }
    }

    private static let nativeArrowName: [RemoteKey: String] = [
        .up: "up_arrow", .down: "down_arrow", .left: "left_arrow", .right: "right_arrow",
    ]

    // MARK: - 定时/调度注入（便于 selfCheck 用虚拟时钟做确定性测试）

    /// 把工作投递到执行上下文（生产=串行 queue.async；测试=同步就地执行）。
    private let dispatch: (@escaping () -> Void) -> Void
    /// 同步在执行上下文执行（生产=串行 queue.sync；测试=同步就地执行；仅向主线程异步派发，绝不反向同步等主线程）。
    private let dispatchSync: (@escaping () -> Void) -> Void
    /// 延迟 ms 毫秒后在执行上下文回调（生产=queue.asyncAfter；测试=虚拟时钟登记）。
    private let scheduleAfter: (Int, @escaping () -> Void) -> Void
    /// 浮层回调投递到主线程（生产=DispatchQueue.main.async；测试=同步就地执行）。
    private let mainDispatch: (@escaping () -> Void) -> Void
    /// 可注入鼠标模式钩子（生产默认指向 MouseMode.shared；测试注入假鼠标态）。
    private let isMouseActive: () -> Bool
    private let handleMouseKey: (RemoteKey, Bool) -> Bool
    private let deactivateMouse: () -> Void

    // MARK: - 初始化

    /// 契约要求的入口初始化：内部自建串行 queue，定时器同落该 queue。
    convenience init(config: MappingConfig, runner: ActionRunning, delegate: MappingEngineDelegate?) {
        let queue = DispatchQueue(label: "com.agentcontroller.mapping", qos: .userInitiated)
        self.init(config: config,
                  runner: runner,
                  delegate: delegate,
                  dispatch: { work in queue.async(execute: work) },
                  dispatchSync: { work in queue.sync(execute: work) },
                  scheduleAfter: { ms, work in
                      queue.asyncAfter(deadline: .now() + .milliseconds(max(0, ms)), execute: work)
                  },
                  mainDispatch: { work in DispatchQueue.main.async(execute: work) })
    }

    /// 指定初始化：注入调度闭包，供 selfCheck 用同步/虚拟时钟驱动。
    init(config: MappingConfig,
         runner: ActionRunning,
         delegate: MappingEngineDelegate?,
         dispatch: @escaping (@escaping () -> Void) -> Void,
         dispatchSync: ((@escaping () -> Void) -> Void)? = nil,
         scheduleAfter: @escaping (Int, @escaping () -> Void) -> Void,
         mainDispatch: @escaping (@escaping () -> Void) -> Void = { $0() },
         isMouseActive: @escaping () -> Bool = { MouseMode.shared.isActive },
         handleMouseKey: @escaping (RemoteKey, Bool) -> Bool = { MouseMode.shared.handle(key: $0, isDown: $1) },
         deactivateMouse: @escaping () -> Void = { MouseMode.shared.deactivate() }) {
        self.config = config
        self.runner = runner
        self.delegate = delegate
        self.dispatch = dispatch
        self.dispatchSync = dispatchSync ?? dispatch
        self.scheduleAfter = scheduleAfter
        self.mainDispatch = mainDispatch
        self.isMouseActive = isMouseActive
        self.handleMouseKey = handleMouseKey
        self.deactivateMouse = deactivateMouse
        self.globalProfile = config.profiles["global"] ?? [:]
        publishTapRoute()
    }

    /// 外部模态（如 MouseMode）状态变化时刷新分流快照。
    func refreshTapRoute() {
        dispatch { [weak self] in self?.publishTapRoute() }
    }

    // MARK: - 对外 API（均切到执行上下文）

    /// 热加载配置。重算 global 与当前 overlay，进行中的按压状态不清（阈值下次按压生效）。
    func setConfig(_ config: MappingConfig) {
        dispatch { [weak self] in self?._setConfig(config) }
    }

    /// 当前外部激活代际（线程安全只读；跨外部应用切换递增，用于主线程排队动作与语音短按复检）。
    func currentActivationEpoch() -> UInt64 {
        activationEpochLock.withLock { $0 }
    }

    /// 跨外部应用激活同步切场景入口：经 dispatchSync 同步递增激活代际、无条件作废旧代际全部引擎定时器
    ///（含 .waitingDouble、.down 与独立逃生定时器 escapeSeq）并发布新 TapRoute。
    @discardableResult
    func switchActiveProfileForExternalActivation(_ bundleID: String?) -> UInt64 {
        var nextEpoch: UInt64 = 0
        dispatchSync {
            nextEpoch = self._switchActiveProfileForExternalActivation(bundleID)
        }
        return nextEpoch
    }

    /// 前台 app 变化时调用（同应用内升级或单测兼容路径）。解析该 bundle 的 overlay，找不到则纯用 global。
    func setActiveProfile(_ bundleID: String?) {
        dispatch { [weak self] in self?._setActiveProfile(bundleID) }
    }

    /// 喂入原始按键事件。核心入口。
    func handle(_ event: ButtonEvent) {
        dispatch { [weak self] in self?._handle(event) }
    }

    /// 复位全部输入运行态：作废在途定时器、清按键相位/瞬时层，重发布快照。
    /// 设备移除、系统睡眠、tap 失效恢复等可能丢 keyUp 的场景调用，防止卡键/卡层。
    func resetInputState(reason: String) {
        dispatch { [weak self] in self?._resetInputState(reason) }
    }

    /// 退出所有非基础态（锁定层、瞬时层、鼠标模式与活跃浮层），用于进入安全输入保护态时收口。
    func exitNonBaseModes(reason: String) {
        dispatch { [weak self] in
            guard let self else { return }
            if self.lockedLayer != 0 {
                self.lockedLayer = 0
                self.invalidateLockedLayerIdleTimer()
            }
            if self.isMouseActive() {
                self.deactivateMouse()
            }
            if self.overlayHandler != nil {
                self.overlayHandler = nil
                if let hook = self.onDismissOverlay { self.mainDispatch { hook() } }
            }
            self._resetInputState(reason)
        }
    }

    /// M5 v2 浮层键捕获：handler 非 nil 时所有遥控键改喂浮层（主线程回调），
    /// 置 nil 恢复正常动作分发。单模态互斥：进入浮层时退出锁定层与鼠标模式，并复位输入运行态。
    func setOverlayCapture(_ handler: ((ButtonEvent) -> Void)?) {
        dispatch { [weak self] in
            guard let self else { return }
            if handler != nil {
                if self.lockedLayer != 0 {
                    self.lockedLayer = 0
                    self.invalidateLockedLayerIdleTimer()
                }
                if self.isMouseActive() {
                    self.deactivateMouse()
                }
            }
            self.overlayHandler = handler
            self._resetInputState(handler != nil ? "浮层打开" : "浮层关闭")
        }
    }

    /// 识别按键模式捕获：打开期间截获所有遥控键并同步开启 TapRoute.uiCapture（吞掉方向键不透传），
    /// 严禁触发任何层切换、浮层、鼠标模式或动作执行；退出置 nil 立即恢复正常分发。
    func setKeyLearnCapture(_ handler: ((ButtonEvent) -> Void)?) {
        dispatch { [weak self] in
            guard let self else { return }
            self.keyLearnHandler = handler
            self._resetInputState(handler != nil ? "进入识别按键模式" : "退出识别按键模式")
        }
    }

    // MARK: - 对外 API 实现（均在执行上下文内）

    private struct EffectiveKeySnapshot: Equatable {
        let layer: Int
        let tap: Action?
        let hold: Action?
        let double: Action?
        let layerAction: Action?
        let doubleMs: Int
        let deleteAllOnHold: Bool
    }

    private func effectiveKeySnapshot(for key: RemoteKey) -> EffectiveKeySnapshot {
        let b = binding(for: key)
        let layer = effectiveLayer
        let tapAct: Action?
        if layer == 0, key == .ok {
            tapAct = effectiveAction(overlayDeclared(.ok)?.tap ?? .keyStroke(key: "return", mods: []))
        } else {
            tapAct = effectiveAction(b?.tap)
        }
        let layerAct = layer != 0 ? effectiveAction(b?.layers?["\(layer)"] ?? b?.tap) : nil
        return EffectiveKeySnapshot(
            layer: layer,
            tap: tapAct,
            hold: effectiveAction(b?.hold),
            double: effectiveAction(b?.double),
            layerAction: layerAct,
            doubleMs: config.settings.doubleMs,
            deleteAllOnHold: config.settings.deleteAllOnHold == true
        )
    }

    private func snapshotDownKeys() -> [RemoteKey: EffectiveKeySnapshot] {
        var snap: [RemoteKey: EffectiveKeySnapshot] = [:]
        for (key, st) in states where st.phase == .down {
            snap[key] = effectiveKeySnapshot(for: key)
        }
        return snap
    }

    /// 同应用内变化（配置热更新 / 切层 / 同代际子场景升级）：取消全部双击等待，并作废有效绑定或层已变化的按压定时器。
    private func cancelPendingForIntraAppChange(before: [RemoteKey: EffectiveKeySnapshot]) {
        for (key, var st) in states {
            switch st.phase {
            case .waitingDouble:
                st.seq &+= 1
                st.phase = .idle
                st.holdFired = false
                states[key] = st
            case .down:
                if before[key] != effectiveKeySnapshot(for: key) {
                    // 刚触发当前瞬时层的持有键自身引起的层变化不作废，留待物理松开回落。
                    if momentaryOwner == key && st.holdFired {
                        continue
                    }
                    st.seq &+= 1
                    st.phase = .consumed
                    st.holdFired = false
                    states[key] = st
                }
            case .idle, .consumed:
                break
            }
        }
    }

    private func _applyProfile(_ bundleID: String?) {
        activeBundleID = bundleID
        if let b = bundleID, let p = config.profiles[b] {
            activeOverlay = p
            log("PROFILE overlay=\(b)")
        } else {
            activeOverlay = nil
            log("PROFILE global (bundle=\(bundleID ?? "nil"))")
        }
    }

    private func _switchActiveProfileForExternalActivation(_ bundleID: String?) -> UInt64 {
        let nextEpoch = activationEpochLock.withLock { ep -> UInt64 in
            ep &+= 1
            return ep
        }
        // 跨外部应用激活：无条件作废全部 .waitingDouble、.down 与独立逃生定时器 escapeSeq，
        // 即使前后两应用同解析为 global、继承相同宏或处于浮层捕获（无键 .down）也彻底清零。
        escapeSeq &+= 1
        for (key, var st) in states {
            switch st.phase {
            case .waitingDouble:
                st.seq &+= 1
                st.phase = .idle
                st.holdFired = false
                states[key] = st
            case .down:
                st.seq &+= 1
                st.phase = .consumed
                st.holdFired = false
                states[key] = st
            case .idle, .consumed:
                break
            }
        }
        _applyProfile(bundleID)
        publishTapRoute()
        return nextEpoch
    }

    private func _setConfig(_ config: MappingConfig) {
        let before = snapshotDownKeys()
        self.config = config
        self.globalProfile = config.profiles["global"] ?? [:]
        // overlay 随新配置重解析（同一 bundle 的绑定可能已改）。
        if let b = activeBundleID, let p = config.profiles[b] {
            activeOverlay = p
        } else {
            activeOverlay = nil
        }
        cancelPendingForIntraAppChange(before: before)
        publishTapRoute()
        log("CONFIG reloaded holdMs=\(config.settings.holdMs) doubleMs=\(config.settings.doubleMs)")
    }

    private func _setActiveProfile(_ bundleID: String?) {
        let before = snapshotDownKeys()
        _applyProfile(bundleID)
        cancelPendingForIntraAppChange(before: before)
        publishTapRoute()
    }

    private func _resetInputState(_ reason: String) {
        // 保留 states 条目、只 bump seq：直接清空会让新按压的 seq 从 0 重计，
        // 可能与在途旧定时器的令牌撞值而误触发。
        for (key, var st) in states {
            st.seq &+= 1
            st.phase = .idle
            st.holdFired = false
            states[key] = st
        }
        momentaryLayer = nil
        momentaryOwner = nil
        recomputeLayer()      // 若在瞬时层则通知回落（内部含快照发布）
        publishTapRoute()     // 层未变化时 recomputeLayer 不发布，这里兜底刷新快照
        if let cancel = onCancelOverlayConfirm {
            mainDispatch { cancel() }
        }
        log("RESET input state (\(reason))")
    }

    private func _handle(_ event: ButtonEvent) {
        // 暂停态：遥控完全惰性——不进状态机、不追踪逃生、不喂浮层。
        if suspendedLock.withLock({ $0 }) { return }
        // 识别按键模式：优先于逃生键/浮层/鼠标模式/状态机截获所有键，绝不触发任何真实功能。
        if let keyLearnHandler {
            mainDispatch { keyLearnHandler(event) }
            return
        }
        // 锁定控制模式中的每次遥控操作都延后空闲退出。
        if lockedLayer != 0 { restartLockedLayerIdleTimer() }
        // 全局逃生键跟踪必须在浮层捕获分支【之前】：仅在按下瞬间已处于非基础态
        //（锁定层 / 瞬时层 / 浮层捕获 / 鼠标模式）时启动 1.5s 逃生定时器，避免基础态
        // 长按菜单/YouTube 弹出的系统功能菜单在按住满 1.5s 时被误关。
        if Self.escapeHatchKeys.contains(event.key) {
            escapeSeq &+= 1
            if event.isDown {
                let inNonBaseState = lockedLayer != 0 || momentaryLayer != nil
                    || overlayHandler != nil || isMouseActive()
                if inNonBaseState {
                    let token = escapeSeq
                    let triggerKey = event.key
                    scheduleAfter(Self.escapeHoldMs) { [weak self] in self?.onEscapeTimer(token, key: triggerKey) }
                }
            }
        }
        // 浮层捕获态：事件不进状态机，直接转交浮层（主线程）。
        if let overlayHandler {
            mainDispatch { overlayHandler(event) }
            return
        }
        // 鼠标模式：方向/OK/菜单/返回由 MouseMode 消费（方向=移动、OK=左键、菜单=右键、
        // 返回=退出模式），消费后不再走普通映射；其余键（TV/电源/音量/语音）照常。
        if handleMouseKey(event.key, event.isDown) { return }
        if event.isDown {
            handleDown(event.key)
        } else {
            handleUp(event.key)
        }
    }

    // MARK: - 按下

    private func handleDown(_ key: RemoteKey) {
        var st = states[key] ?? KeyState()

        // 1) 双击窗口内的第二次按下 → 判定双击（与长按严格分离）。
        if st.phase == .waitingDouble {
            st.seq &+= 1                 // 作废在途的 double→tap 定时器
            st.phase = .consumed         // 吞掉这次按压的松开
            states[key] = st
            perform(doubleAction(for: key), key: key, isHold: false)
            log("DOUBLE \(key)")
            return
        }

        // 2) 常规按下：进 down，起 hold 定时器。
        st.phase = .down
        st.holdFired = false
        st.seq &+= 1
        let token = st.seq
        states[key] = st

        scheduleAfter(config.settings.holdMs) { [weak self] in
            self?.onHoldTimer(key, token)
        }
    }

    private func onEscapeTimer(_ token: Int, key: RemoteKey) {
        guard escapeSeq == token else { return }   // 逃生键已松开/重按，逃生作废
        fireEscapeHatch(key: key)
    }

    /// 逃生动作本体：清捕获态 → 清锁定/瞬时层 → 消费掉触发逃生键本次按压（松开不再产出）
    /// → 强制通知 layerChanged(0)（层本就是 0 时 recomputeLayer 去重不发，这里补发，
    /// UI 依此关 HUD/角标）→ 主线程通知 UI 侧关闭所有浮层。
    private func fireEscapeHatch(key: RemoteKey) {
        overlayHandler = nil
        deactivateMouse()   // 迷路兜底：鼠标模式一并退出
        lockedLayer = 0
        invalidateLockedLayerIdleTimer()
        momentaryLayer = nil
        momentaryOwner = nil
        if var st = states[key] {
            st.seq &+= 1
            st.phase = .consumed
            st.holdFired = false
            states[key] = st
        }
        let notified = lastNotifiedLayer
        let prevState = lastNotifiedLayerState
        recomputeLayer()
        if notified == 0 { delegate?.layerChanged(0) }
        if prevState == .base { onLayerStateChanged?(.base) }
        publishTapRoute()   // recomputeLayer 层未变时不发布，这里兜底刷新 uiCapture
        log("ESCAPE 长按 \(key.rawValue) \(Self.escapeHoldMs)ms → 回全局层/关浮层")
        if let hook = onEscapeHatch { mainDispatch { hook() } }
    }

    private func onHoldTimer(_ key: RemoteKey, _ token: Int) {
        guard var st = states[key], st.seq == token, st.phase == .down, !st.holdFired else { return }
        // 基础文字输入态保护删除键：Profile 的 hold 不能篡改它。用户明确打开开关时，
        // 长按执行“全选 + 删除”；默认关闭时每 75ms 连续发送退格并在松开/切层/暂停时停止。
        if key == .back, effectiveLayer == 0 {
            st.holdFired = true
            states[key] = st
            if config.settings.deleteAllOnHold == true {
                runAction(.macro(steps: [
                    .action(.keyStroke(key: "a", mods: ["left_cmd"])),
                    .action(.keyStroke(key: "delete", mods: [])),
                ]))
            } else {
                runAction(.keyStroke(key: "delete", mods: []))
                scheduleAfter(Self.backRepeatIntervalMs) { [weak self] in
                    self?.onBackRepeatTimer(token)
                }
            }
            log("HOLD \(key)")
            return
        }
        // 有有效长按动作：触发长按并置 holdFired 抑制松开时的短按/双击。
        if let holdAction = effectiveAction(binding(for: key)?.hold) {
            st.holdFired = true
            states[key] = st
            perform(holdAction, key: key, isHold: true)
            log("HOLD \(key)")
            return
        }
        // 基础层仅绑双击（无有效长按，含 nil 与 Action.none）的方向键：自 holdMs 起每 75ms 连发原生方向键，
        // 置 holdFired = true 确保松开时直接结束连发而不进入双击等待。
        if effectiveLayer == 0, let arrowName = Self.nativeArrowName[key] {
            st.holdFired = true
            states[key] = st
            runAction(.keyStroke(key: arrowName, mods: []))
            scheduleAfter(Self.arrowRepeatIntervalMs) { [weak self] in
                self?.onArrowRepeatTimer(key, token, arrowName: arrowName)
            }
            log("HOLD(arrow-repeat) \(key)")
            return
        }
        // 非方向、非返回键无有效长按动作时不置 holdFired，松开仍正常走短按。
    }

    private func onArrowRepeatTimer(_ key: RemoteKey, _ token: Int, arrowName: String) {
        guard !suspendedLock.withLock({ $0 }),
              overlayHandler == nil,
              keyLearnHandler == nil,
              !isMouseActive(),
              effectiveLayer == 0,
              let st = states[key], st.seq == token, st.phase == .down, st.holdFired,
              effectiveAction(binding(for: key)?.hold) == nil else {
            return
        }
        runAction(.keyStroke(key: arrowName, mods: []))
        scheduleAfter(Self.arrowRepeatIntervalMs) { [weak self] in
            self?.onArrowRepeatTimer(key, token, arrowName: arrowName)
        }
    }

    private func onBackRepeatTimer(_ token: Int) {
        guard !suspendedLock.withLock({ $0 }),
              overlayHandler == nil,
              !isMouseActive(),
              effectiveLayer == 0,
              config.settings.deleteAllOnHold != true,
              let st = states[.back], st.seq == token, st.phase == .down, st.holdFired else {
            return
        }
        runAction(.keyStroke(key: "delete", mods: []))
        scheduleAfter(Self.backRepeatIntervalMs) { [weak self] in
            self?.onBackRepeatTimer(token)
        }
    }

    // MARK: - 松开

    private func handleUp(_ key: RemoteKey) {
        guard var st = states[key] else { return }

        switch st.phase {
        case .idle:
            return

        case .waitingDouble:
            // 双击窗口里不应出现同键松开（应在按下时已消费）；忽略，保持等待。
            return

        case .consumed:
            // 双击第二次按压 / 跨应用取消 / 同应用绑定变更：松开只复位；若仍持有瞬时层则确保回落。
            if momentaryOwner == key {
                clearMomentary()
            }
            st.seq &+= 1
            st.phase = .idle
            st.holdFired = false
            states[key] = st

        case .down:
            st.seq &+= 1   // 作废在途 hold 定时器

            if st.holdFired {
                // hold 已触发：松开时若持有瞬时层则回落。
                if momentaryOwner == key {
                    clearMomentary()
                }
                st.phase = .idle
                states[key] = st
            } else {
                // 短按候选。配了有效 double 且 doubleMs>0 → 进等待窗口；否则零延迟发 tap。
                let hasDouble = doubleAction(for: key) != nil
                if hasDouble, config.settings.doubleMs > 0 {
                    st.phase = .waitingDouble
                    let token = st.seq
                    states[key] = st
                    scheduleAfter(config.settings.doubleMs) { [weak self] in
                        self?.onDoubleTimer(key, token)
                    }
                } else {
                    st.phase = .idle
                    states[key] = st
                    fireTap(key)
                    log("TAP \(key)")
                }
            }
        }
    }

    private func onDoubleTimer(_ key: RemoteKey, _ token: Int) {
        guard var st = states[key], st.seq == token, st.phase == .waitingDouble else { return }
        st.phase = .idle
        states[key] = st
        fireTap(key)
        log("TAP(after double window) \(key)")
    }

    // MARK: - 动作分发

    /// 短按分发：层激活时优先 `layers["\(层)"]`，缺失退回 `tap`。
    private func fireTap(_ key: RemoteKey) {
        let b = binding(for: key)
        let layer = effectiveLayer
        let action: Action?
        if layer != 0, let layered = b?.layers?["\(layer)"] {
            action = layered
        } else if layer == 0, key == .ok {
            // 基础状态默认是系统确认/换行；仅 per-app profile 的显式覆盖可改写
            //（如飞书设了「Cmd+Enter 发送」）。global 改不动——见 overlayDeclared。
            action = overlayDeclared(.ok)?.tap ?? .keyStroke(key: "return", mods: [])
        } else if layer == 0, key == .back {
            // 无论是否启用长按删除全部，短按都必须是普通 Delete。
            action = .keyStroke(key: "delete", mods: [])
        } else if layer == 0, let arrow = Self.nativeArrowName[key] {
            // 通常由 TapEngine 原生直通；绑定了长按或双击的方向键短按时仍保持原生光标语义。
            action = .keyStroke(key: arrow, mods: [])
        } else {
            action = b?.tap
        }
        perform(action, key: key, isHold: false)
    }

    /// 统一动作执行：层动作由引擎内部消化，其余交给 runner。
    private func perform(_ action: Action?, key: RemoteKey, isHold: Bool) {
        guard let action = effectiveAction(action) else { return }
        switch action {
        case .layerMomentary(let n):
            guard n == 2 || n == 3 else {
                log("ignored unsupported layer_momentary(\(n)) on \(key)")
                return
            }
            if isHold {
                activateMomentary(n, owner: key)
            } else {
                // 瞬时层依赖“按住/松开”语义，短按位无从回落——忽略并记录。
                log("layer_momentary on tap ignored for \(key)")
            }
        case .layerToggle(let n):
            guard n == 2 || n == 3 else {
                log("ignored unsupported layer_toggle(\(n)) on \(key)")
                return
            }
            toggleLayer(n)
        case .mouseMode:
            if !isMouseActive() {
                // 单模态互斥：即将开启鼠标模式前先退出锁定层、瞬时层与浮层。
                if lockedLayer != 0 {
                    lockedLayer = 0
                    invalidateLockedLayerIdleTimer()
                }
                if momentaryLayer != nil {
                    momentaryLayer = nil
                    momentaryOwner = nil
                }
                if overlayHandler != nil {
                    overlayHandler = nil
                    if let hook = onDismissOverlay { mainDispatch { hook() } }
                }
                recomputeLayer()
                publishTapRoute()
            }
            runAction(action)
        default:
            runAction(action)
        }
    }

    /// 统一在主线程调用 ActionRunning.run，兑现线程契约并按激活代际过滤过期排队动作。
    private func runAction(_ action: Action) {
        let capturedEpoch = currentActivationEpoch()
        mainDispatch { [weak self, runner] in
            guard let self else { return }
            guard self.currentActivationEpoch() == capturedEpoch else {
                self.log("DROPPED stale action \(action) (epoch=\(capturedEpoch) current=\(self.currentActivationEpoch()))")
                return
            }
            runner.run(action)
        }
    }

    // MARK: - 层管理

    private func toggleLayer(_ n: Int) {
        let nextLayer = (lockedLayer == n) ? 0 : n
        if nextLayer != 0 {
            // 单模态互斥：切入非 0 控制层时自动退出鼠标模式并关闭活跃浮层。
            if isMouseActive() { deactivateMouse() }
            if overlayHandler != nil {
                overlayHandler = nil
                if let hook = onDismissOverlay { mainDispatch { hook() } }
            }
        }
        lockedLayer = nextLayer
        if lockedLayer == 0 {
            invalidateLockedLayerIdleTimer()
        } else {
            restartLockedLayerIdleTimer()
        }
        recomputeLayer()
        publishTapRoute()
    }

    private func restartLockedLayerIdleTimer() {
        lockedLayerIdleSeq &+= 1
        let token = lockedLayerIdleSeq
        scheduleAfter(Self.lockedLayerIdleMs) { [weak self] in
            guard let self, self.lockedLayerIdleSeq == token, self.lockedLayer != 0 else { return }
            self.lockedLayer = 0
            self.lockedLayerIdleSeq &+= 1
            self.recomputeLayer()
            log("锁定控制模式空闲 \(Self.lockedLayerIdleMs / 1000)s → 自动回到基础层")
        }
    }

    private func invalidateLockedLayerIdleTimer() {
        lockedLayerIdleSeq &+= 1
    }

    private func activateMomentary(_ n: Int, owner: RemoteKey) {
        momentaryLayer = n
        momentaryOwner = owner
        recomputeLayer()
    }

    private func clearMomentary() {
        momentaryLayer = nil
        momentaryOwner = nil
        recomputeLayer()
    }

    private func recomputeLayer() {
        let nextState = LayerState(
            effectiveLayer: effectiveLayer,
            lockedLayer: lockedLayer,
            momentaryLayer: momentaryLayer,
            momentaryOwner: momentaryOwner
        )
        let effChanged = nextState.effectiveLayer != lastNotifiedLayer
        let stateChanged = nextState != lastNotifiedLayerState
        guard effChanged || stateChanged else { return }
        lastNotifiedLayerState = nextState
        if effChanged {
            lastNotifiedLayer = nextState.effectiveLayer
            // 生效层变化属于同应用内上下文切换：取消全部双击等待，并作废非当前瞬时持有键的在途按压定时器。
            for (key, var st) in states {
                switch st.phase {
                case .waitingDouble:
                    st.seq &+= 1
                    st.phase = .idle
                    st.holdFired = false
                    states[key] = st
                case .down:
                    if momentaryOwner == key && st.holdFired { continue }
                    st.seq &+= 1
                    st.phase = .consumed
                    st.holdFired = false
                    states[key] = st
                case .idle, .consumed:
                    break
                }
            }
            publishTapRoute()
            delegate?.layerChanged(nextState.effectiveLayer)
            log("LAYER \(nextState.effectiveLayer)")
        }
        onLayerStateChanged?(nextState)
    }

    // MARK: - 绑定解析与工具

    /// per-app overlay 对某键的【显式】声明（继承自 global 的值不算）。
    ///
    /// 基础文字输入态里只有 **OK 的短按** 认这种覆盖：OK 的语义恒为「确认/发送」，
    /// per-app 换个发送键（如飞书的 ⌘+Enter）不改变这颗键的心智模型；而 global 改不动，
    /// 一次误设不会污染所有 App。此前连 per-app 的显式设置也整条忽略——GUI 允许设、
    /// config.json 存得下、引擎运行时丢弃，用户只看到「设了没用」。
    ///
    /// 方向键与返回键**不**走这条放行：它们在基础态必须保持光标/删除语义，
    /// 而内置预设（Ghostty/浏览器/微信…）的 base 槽里躺着 back=Esc、左右=切标签一类
    /// 的历史绑定，一旦放行会让文字输入态突然删不了字、移不了光标。
    /// 这些 App 专属动作的正确归属是控制模式（layers["2"]）。
    private func overlayDeclared(_ key: RemoteKey) -> KeyBinding? {
        activeOverlay?[key.rawValue]
    }

    /// per-app overlay 只覆盖声明的槽位，其余继承 global（复用 SlotResolver.merge 单一事实源）。
    private func binding(for key: RemoteKey) -> KeyBinding? {
        let name = key.rawValue
        return SlotResolver.merge(base: globalProfile[name], overlay: activeOverlay?[name])
    }

    /// 基础文字输入态保护返回键不被双击覆写；方向键与 OK 显式配置有效双击时放行。
    private func doubleAction(for key: RemoteKey) -> Action? {
        guard let action = effectiveAction(binding(for: key)?.double) else { return nil }
        guard effectiveLayer == 0 else { return action }
        return key == .back ? nil : action
    }

    private func log(_ msg: String) {
        delegate?.mappingLog("MAP \(msg)")
    }
}

// MARK: - 纯逻辑自测

extension MappingEngine {

    /// 记录 runner 收到的动作，供断言。
    private final class RecordingRunner: ActionRunning {
        var actions: [Action] = []
        func run(_ action: Action) { actions.append(action) }
    }

    /// 记录层变化，供断言。
    private final class RecordingDelegate: MappingEngineDelegate {
        var layers: [Int] = []
        func mappingLog(_ message: String) {}
        func layerChanged(_ layer: Int) { layers.append(layer) }
    }

    /// 虚拟时钟：登记延迟回调，`advance` 按时间序触发（允许回调再登记新回调）。
    private final class ManualClock {
        private var now = 0
        private var pending: [(at: Int, work: () -> Void)] = []

        func schedule(_ ms: Int, _ work: @escaping () -> Void) {
            pending.append((now + max(0, ms), work))
        }

        func advance(_ ms: Int) {
            let target = now + ms
            while let idx = pending.enumerated()
                .filter({ $0.element.at <= target })
                .min(by: { $0.element.at < $1.element.at })?.offset {
                let item = pending.remove(at: idx)
                now = item.at
                item.work()
            }
            now = target
        }
    }

    /// 构造带 global profile 的测试配置。holdMs=100，doubleMs=80。
    private static func makeTestConfig() -> MappingConfig {
        var cfg = MappingConfig()
        cfg.settings.holdMs = 100
        cfg.settings.doubleMs = 80
        cfg.profiles["global"] = [
            // 只有 tap、无 double → 松开零延迟发 tap
            "back": KeyBinding(tap: .keyStroke(key: "escape", mods: [])),
            // 有 double，且层 3 有覆盖
            "up": KeyBinding(tap: .keyStroke(key: "up_arrow", mods: []),
                             double: .keyStroke(key: "page_up", mods: []),
                             layers: ["3": .system("mission_control")]),
            "down": KeyBinding(tap: .keyStroke(key: "down_arrow", mods: []),
                               layers: ["3": .keyStroke(key: "k", mods: ["right_option"])]),
            "menu": KeyBinding(tap: .overlay("window_picker"),
                               layers: ["3": .system("next_app")]),
            // hold=瞬时层3（用于场景 D/reset/escapeHatch 回归）
            "ok": KeyBinding(tap: .keyStroke(key: "return", mods: []),
                             hold: .layerMomentary(3),
                             layers: ["3": .system("mute")]),
            // hold=锁定层2
            "tv": KeyBinding(tap: .system("volume_up"),
                             hold: .layerToggle(2)),
        ]
        return cfg
    }

    /// 纯逻辑自测：用虚拟时钟模拟事件序列，断言产出的 action / layer 序列。
    /// 不依赖真实硬件或真实定时器。全部通过返回 true。
    static func selfCheck() -> Bool {
        let ctx = TestContext(suite: "mapping")
        selfCheck(into: ctx)
        return ctx.failedCount == 0
    }

    static func selfCheck(into ctx: TestContext) {
        func expect(_ cond: Bool, _ msg: String, file: StaticString = #filePath, line: UInt = #line) {
            ctx.expect(cond, "MappingEngine: \(msg)", file: file, line: line)
        }

        // 每个场景独立构建引擎，避免跨场景串扰。
        func makeEngine() -> (MappingEngine, RecordingRunner, RecordingDelegate, ManualClock) {
            let clock = ManualClock()
            let runner = RecordingRunner()
            let del = RecordingDelegate()
            let engine = MappingEngine(config: makeTestConfig(),
                                       runner: runner,
                                       delegate: del,
                                       dispatch: { $0() },
                                       scheduleAfter: { ms, work in clock.schedule(ms, work) })
            return (engine, runner, del, clock)
        }
        func down(_ e: MappingEngine, _ k: RemoteKey) { e.handle(ButtonEvent(key: k, isDown: true, timeNs: 0)) }
        func up(_ e: MappingEngine, _ k: RemoteKey)   { e.handle(ButtonEvent(key: k, isDown: false, timeNs: 0)) }

        // 场景 A：基础文字输入态保护返回键，Profile 写成 escape 也只能产出 Delete。
        do {
            let (e, r, _, c) = makeEngine()
            down(e, .back); c.advance(10); up(e, .back)
            expect(r.actions == [.keyStroke(key: "delete", mods: [])], "A protected delete tap immediate")
        }

        // 场景 B：未绑双击的方向键（down）短按零延迟保持光标移动；绑了双击的方向键（up）单击超时后仍保持光标移动。
        do {
            let (e, r, _, c) = makeEngine()
            down(e, .down); c.advance(10); up(e, .down)
            expect(r.actions == [.keyStroke(key: "down_arrow", mods: [])], "B unbound arrow tap is immediate")
            r.actions.removeAll()
            down(e, .up); c.advance(10); up(e, .up)
            expect(r.actions.isEmpty, "B double-bound arrow waits double window")
            c.advance(80)
            expect(r.actions == [.keyStroke(key: "up_arrow", mods: [])], "B double-bound arrow single tap emits cursor after window")
        }

        // 场景 C：基础方向键配置双击时触发双击动作；返回键双击仍受保护保持两次 Delete。
        do {
            let (e, r, _, c) = makeEngine()
            down(e, .up); c.advance(10); up(e, .up)
            c.advance(40)                              // 窗口内
            down(e, .up); c.advance(10); up(e, .up)
            c.advance(100)
            expect(r.actions == [.keyStroke(key: "page_up", mods: [])],
                   "C arrow double action fires in base layer")
            r.actions.removeAll()
            down(e, .back); c.advance(10); up(e, .back)
            c.advance(40)
            down(e, .back); c.advance(10); up(e, .back)
            c.advance(100)
            expect(r.actions == [.keyStroke(key: "delete", mods: []),
                                 .keyStroke(key: "delete", mods: [])],
                   "C back remains protected delete on double tap")
        }

        // 场景 D：ok 长按进瞬时层 3 → down 走模式覆盖(k) → 松开回落。
        do {
            let (e, r, d, c) = makeEngine()
            down(e, .ok); c.advance(100)               // hold → 瞬时层 3
            expect(d.layers == [3], "D layer 3 on hold")
            down(e, .down); c.advance(10); up(e, .down)
            up(e, .ok)                                 // 松开 ok → 回落
            expect(r.actions == [.keyStroke(key: "k", mods: ["right_option"])], "D layered tap = k")
            expect(d.layers == [3, 0], "D layer back to 0 on release")
        }

        // 场景 E：层 1 已被彻底移除，手工注入 .layerToggle(1) / .layerMomentary(1) 被安全拒绝；OK 长按/双击互不干扰。
        do {
            var cfg = makeTestConfig()
            cfg.profiles["global"]?["ok"] = KeyBinding(
                tap: .keyStroke(key: "return", mods: []),
                hold: .keyStroke(key: "return", mods: ["right_shift"]),
                double: .system("spotlight")
            )
            cfg.profiles["global"]?["home"] = KeyBinding(
                tap: .layerToggle(1),
                hold: .layerMomentary(1)
            )
            let c = ManualClock()
            let r = RecordingRunner()
            let d = RecordingDelegate()
            let e = MappingEngine(config: cfg, runner: r, delegate: d,
                                  dispatch: { $0() }, scheduleAfter: { ms, work in c.schedule(ms, work) })

            down(e, .home); c.advance(10); up(e, .home)
            down(e, .home); c.advance(120); up(e, .home)
            let layer1Rejected = e.tapRoute.effectiveLayer == 0 && d.layers.isEmpty

            // OK 长按立即触发 ok.hold（Shift+Return）
            down(e, .ok); c.advance(100); up(e, .ok)
            let okHoldOK = r.actions == [.keyStroke(key: "return", mods: ["right_shift"])]

            // OK 双击触发 ok.double（Spotlight）
            r.actions.removeAll()
            down(e, .ok); c.advance(10); up(e, .ok)
            c.advance(30)
            down(e, .ok); c.advance(10); up(e, .ok)
            c.advance(200)
            let okDoubleOK = r.actions == [.system("spotlight")]

            expect(layer1Rejected && okHoldOK && okDoubleOK,
                   "E 拒绝层 1 且 OK 长按/双击独立正常工作")
        }

        // 场景 F：tv 长按锁定层2，再长按解锁回层0；tv 的 tap(volume_up) 从不发。
        do {
            let (e, r, d, c) = makeEngine()
            down(e, .tv); c.advance(100); up(e, .tv)   // toggle → 层2
            down(e, .tv); c.advance(100); up(e, .tv)   // toggle → 层0
            expect(d.layers == [2, 0], "F toggle layer on/off")
            expect(r.actions.isEmpty, "F no tap fired while holding")
        }

        // 场景 F1：锁定层 20s 无操作自动退出；中途任意按键会重置计时。
        do {
            let (e, _, d, c) = makeEngine()
            down(e, .tv); c.advance(100); up(e, .tv)
            c.advance(Self.lockedLayerIdleMs - 1)
            expect(e.tapRoute.effectiveLayer == 2, "F1 layer remains before idle deadline")
            down(e, .volUp); up(e, .volUp)              // 活动重置 20s
            c.advance(Self.lockedLayerIdleMs - 1)
            expect(e.tapRoute.effectiveLayer == 2, "F1 activity restarts idle deadline")
            c.advance(1)
            expect(e.tapRoute.effectiveLayer == 0, "F1 idle timeout returns to base layer")
            expect(d.layers == [2, 0], "F1 idle timeout emits layerChanged(0)")
        }

            // 场景 F2：基础态的覆盖规则——
            //   · OK 短按：per-app 显式声明放行（飞书 ⌘+Enter 发送这类需求），且支持显式 OK 双击；
            //   · back：仍然一律受保护，overlay 改不动；
            //   · 长按清空返回仍只由 deleteAllOnHold 显式开启。
            do {
                var cfg = makeTestConfig()
                cfg.profiles["com.example.unsafe"] = [
                    "ok": KeyBinding(tap: .shell("unsafe-ok")),
                    "back": KeyBinding(tap: .shell("unsafe-back"), hold: .shell("unsafe-hold"),
                                       double: .shell("unsafe-back-double")),
                ]
                let c = ManualClock()
                let r = RecordingRunner()
                let e = MappingEngine(config: cfg, runner: r, delegate: nil,
                                      dispatch: { $0() }, scheduleAfter: { ms, work in c.schedule(ms, work) })
                e.setActiveProfile("com.example.unsafe")
                down(e, .ok); c.advance(10); up(e, .ok)
                down(e, .back); c.advance(10); up(e, .back)
                expect(r.actions == [.shell("unsafe-ok"),
                                     .keyStroke(key: "delete", mods: [])],
                       "F2 per-app OK tap 生效、back 仍受保护")

            // global 改不动基础语义：同样的 tap 写在 global 上必须无效。
            do {
                var g = cfg
                g.profiles["global"]?["ok"]?.tap = .shell("global-ok")
                g.profiles["com.example.unsafe"] = nil
                let c2 = ManualClock()
                let r2 = RecordingRunner()
                let e2 = MappingEngine(config: g, runner: r2, delegate: nil,
                                       dispatch: { $0() }, scheduleAfter: { ms, work in c2.schedule(ms, work) })
                down(e2, .ok); c2.advance(10); up(e2, .ok)
                expect(r2.actions == [.keyStroke(key: "return", mods: [])],
                       "F2 global 的 OK tap 仍被基础态保护挡下")
            }

            cfg.settings.deleteAllOnHold = true
            e.setConfig(cfg)
            down(e, .back); c.advance(100); up(e, .back)
            expect(r.actions.last == .macro(steps: [
                .action(.keyStroke(key: "a", mods: ["left_cmd"])),
                .action(.keyStroke(key: "delete", mods: [])),
            ]), "F2 delete-all hold requires explicit setting")
        }

        // 场景 G：App Profile 只覆盖 OK.tap 时，仍继承 global 的瞬时层 3 与层内绑定。
        do {
            var cfg = makeTestConfig()
            cfg.profiles["com.example.app"] = ["ok": KeyBinding(tap: .keyStroke(key: "space", mods: []))]
            let clock = ManualClock()
            let runner = RecordingRunner()
            let engine = MappingEngine(config: cfg, runner: runner, delegate: nil,
                                       dispatch: { $0() },
                                       scheduleAfter: { ms, work in clock.schedule(ms, work) })
            engine.setActiveProfile("com.example.app")
            down(engine, .ok); clock.advance(100); down(engine, .up)
            up(engine, .up); clock.advance(100); up(engine, .ok)
            expect(runner.actions == [.system("mission_control")], "G profile slot overlay inherits momentary layer 3")
        }

        // 审查回归 3：层 2 中将 layers["2"] 在 Action.none 与 nil（回退 tap）之间热切换时，在途 .down 按压必须作废置 .consumed。
        do {
            var cfg = MappingConfig()
            cfg.settings.holdMs = 100
            cfg.settings.doubleMs = 0
            cfg.profiles["global"] = [
                "tv": KeyBinding(tap: .layerToggle(2)),
                "home": KeyBinding(tap: .layerToggle(2), layers: ["2": .none]),
            ]
            let clock = ManualClock()
            let runner = RecordingRunner()
            let engine = MappingEngine(config: cfg, runner: runner, delegate: nil,
                                       dispatch: { $0() },
                                       scheduleAfter: { ms, work in clock.schedule(ms, work) })
            // 进入锁定层 2
            down(engine, .tv); up(engine, .tv)
            let enteredL2 = engine.tapRoute.effectiveLayer == 2
            // 层 2 内按住 home（当前 layers["2"] == Action.none，不回退 tap）
            down(engine, .home)
            // 按住期间热更新配置移除 layers["2"]（改为 nil，将回退到 tap = .layerToggle(2)）
            cfg.profiles["global"]?["home"] = KeyBinding(tap: .layerToggle(2), layers: nil)
            engine.setConfig(cfg)
            // 松开 home：在途按压已因层内实际动作变化被置 .consumed，绝不得触发回退 .layerToggle(2) 退出层 2
            up(engine, .home)
            expect(enteredL2 && engine.tapRoute.effectiveLayer == 2,
                   "H layer 2 Action.none <-> nil hot reload cancels in-flight down press")
        }
    }

    /// M3 分流快照 + TapEngine 判定的纯逻辑自测（同步 dispatch + 虚拟时钟）。
    static func tapRouteSelfCheck() -> Bool {
        let ctx = TestContext(suite: "mapping")
        tapRouteSelfCheck(into: ctx)
        return ctx.failedCount == 0
    }

    static func tapRouteSelfCheck(into ctx: TestContext) {
        func expect(_ cond: Bool, _ msg: String, file: StaticString = #filePath, line: UInt = #line) {
            ctx.expect(cond, "MappingEngine.tapRoute: \(msg)", file: file, line: line)
        }

        // 配置：up/down/left 纯原生（up 带 layers 仍算纯原生——层由 effectiveLayer 把关）；
        // right 配了 double；ok hold=瞬时层3；tv hold=锁定层2。
        func makeConfig() -> MappingConfig {
            var cfg = MappingConfig()
            cfg.settings.holdMs = 100
            cfg.settings.doubleMs = 80
            cfg.profiles["global"] = [
                "up":    KeyBinding(tap: .keyStroke(key: "up_arrow", mods: []),
                                    layers: ["3": .system("volume_up")]),
                "down":  KeyBinding(tap: .keyStroke(key: "down_arrow", mods: [])),
                "left":  KeyBinding(tap: .keyStroke(key: "left_arrow", mods: [])),
                "right": KeyBinding(tap: .keyStroke(key: "right_arrow", mods: []),
                                    double: .system("play_pause")),
                "ok":    KeyBinding(tap: .keyStroke(key: "return", mods: []),
                                    hold: .layerMomentary(3)),
                "tv":    KeyBinding(hold: .layerToggle(2)),
            ]
            cfg.profiles["com.example.app"] = [
                "down": KeyBinding(tap: .keyStroke(key: "down_arrow", mods: []),
                                   hold: .system("mute")),
            ]
            return cfg
        }

        let clock = ManualClock()
        let engine = MappingEngine(config: makeConfig(),
                                   runner: RecordingRunner(),
                                   delegate: nil,
                                   dispatch: { $0() },
                                   scheduleAfter: { ms, work in clock.schedule(ms, work) })
        func down(_ k: RemoteKey) { engine.handle(ButtonEvent(key: k, isDown: true, timeNs: 0)) }
        func up(_ k: RemoteKey)   { engine.handle(ButtonEvent(key: k, isDown: false, timeNs: 0)) }

        // 1) 初始快照：基础层 0，仅无有效 hold/double 的方向键（up/down/left）进原生直通，right 配有 double 走引擎。
        var r = engine.tapRoute
        expect(r.effectiveLayer == 0, "1 initial layer 0")
        expect(r.nativeDirections == [.up, .down, .left], "1 dynamic nativeDirections excludes double-bound right")

        // 2) 判定：纯原生方向 → 改写放行；绑定有效 double 的 right → 走引擎，autorepeat 吞弃。
        expect(KeyRemapper.directionVerdict(key: .up, isRepeat: false, route: r) == .rewrite(126),
               "2 up → rewrite(126)")
        expect(KeyRemapper.directionVerdict(key: .right, isRepeat: false, route: r) == .engine,
               "2 right double-bound → engine")
        expect(KeyRemapper.directionVerdict(key: .right, isRepeat: true, route: r) == .drop,
               "2 right autorepeat → drop")
        expect(KeyRemapper.directionVerdict(key: .ok, isRepeat: false, route: r) == nil,
               "2 非方向键 → nil")

        // 3) ok 长按进瞬时层 3 → 快照层 3，方向键走引擎；松开回落层 0。
        down(.ok); clock.advance(100)
        r = engine.tapRoute
        expect(r.effectiveLayer == 3, "3 momentary layer 3 in snapshot")
        expect(KeyRemapper.directionVerdict(key: .up, isRepeat: false, route: r) == .engine,
               "3 layered up → engine")
        up(.ok)
        expect(engine.tapRoute.effectiveLayer == 0, "3 layer back to 0")

        // 5) tv 长按锁定层2 → 快照层2；再长按解锁。
        down(.tv); clock.advance(100); up(.tv)
        expect(engine.tapRoute.effectiveLayer == 2, "5 locked layer in snapshot")
        down(.tv); clock.advance(100); up(.tv)
        expect(engine.tapRoute.effectiveLayer == 0, "5 unlocked")

        // 6) setActiveProfile overlay：com.example.app 给 down 绑了 hold，down 退出 nativeDirections；切回 global 恢复。
        engine.setActiveProfile("com.example.app")
        expect(engine.tapRoute.nativeDirections == [.up, .left], "6 overlay hold captures down")
        engine.setActiveProfile(nil)
        expect(engine.tapRoute.nativeDirections == [.up, .down, .left], "6 global restores down to native")

        // 7) setConfig 热加载：up 增加 hold 后动态退出 nativeDirections。
        var cfg2 = makeConfig()
        cfg2.profiles["global"]?["up"]?.hold = .system("mute")
        engine.setConfig(cfg2)
        expect(engine.tapRoute.nativeDirections == [.down, .left], "7 config hold captures up dynamically")
    }

    /// M5 v2 uiCapture 路由纯逻辑自测：浮层打开时事件全部转交 handler、快照置位、
    /// 方向键分流判定改吞给引擎；关闭后恢复正常分发。
    static func uiCaptureSelfCheck() -> Bool {
        let ctx = TestContext(suite: "mapping")
        uiCaptureSelfCheck(into: ctx)
        return ctx.failedCount == 0
    }

    static func uiCaptureSelfCheck(into ctx: TestContext) {
        func expect(_ cond: Bool, _ msg: String, file: StaticString = #filePath, line: UInt = #line) {
            ctx.expect(cond, "MappingEngine.uiCapture: \(msg)", file: file, line: line)
        }
        let clock = ManualClock()
        let runner = RecordingRunner()
        let engine = MappingEngine(config: makeTestConfig(),
                                   runner: runner,
                                   delegate: nil,
                                   dispatch: { $0() },
                                   scheduleAfter: { ms, work in clock.schedule(ms, work) },
                                   mainDispatch: { $0() })
        func down(_ k: RemoteKey) { engine.handle(ButtonEvent(key: k, isDown: true, timeNs: 0)) }
        func up(_ k: RemoteKey)   { engine.handle(ButtonEvent(key: k, isDown: false, timeNs: 0)) }

        // 1) 初始：uiCapture=false，正常分发。
        expect(!engine.tapRoute.uiCapture, "1 初始 uiCapture=false")
        down(.back); clock.advance(10); up(.back)
        expect(runner.actions == [.keyStroke(key: "delete", mods: [])], "1 捕获前正常 tap")
        runner.actions.removeAll()

        // 2) 打开浮层：快照置位，事件全部喂 handler，不再走动作分发。
        var captured: [String] = []
        engine.setOverlayCapture { ev in captured.append("\(ev.key.rawValue)\(ev.isDown ? "↓" : "↑")") }
        expect(engine.tapRoute.uiCapture, "2 捕获态快照置位")
        down(.left); up(.left); down(.ok); up(.ok); down(.menu); up(.menu)
        clock.advance(500)
        expect(runner.actions.isEmpty, "2 捕获期间无动作分发")
        expect(captured == ["left↓", "left↑", "ok↓", "ok↑", "menu↓", "menu↑"], "2 事件全量转交浮层")

        // 3) 捕获态下方向键分流判定：必须吞给引擎（不能原生放行），autorepeat 吞弃。
        let r = engine.tapRoute
        expect(KeyRemapper.directionVerdict(key: .up, isRepeat: false, route: r) == .engine,
               "3 捕获态方向键 → engine")
        expect(KeyRemapper.directionVerdict(key: .up, isRepeat: true, route: r) == .drop,
               "3 捕获态 autorepeat → drop")

        // 4) 关闭浮层：恢复正常分发，快照复位。
        engine.setOverlayCapture(nil)
        expect(!engine.tapRoute.uiCapture, "4 关闭后快照复位")
        down(.back); clock.advance(10); up(.back)
        expect(runner.actions == [.keyStroke(key: "delete", mods: [])], "4 关闭后恢复分发")
    }

    /// resetInputState 加固自测：瞬时层回落、OK 物理态清除、在途定时器作废、孤儿 keyUp 无副作用。
    /// 基础态 per-app 覆盖的端到端自测：用【真实默认配置】（含飞书预设）走完
    /// setActiveProfile → 按 OK → 产出动作 的完整链路，钉死用户的实际场景。
    /// 单独成一条是因为 makeTestConfig 是简化配置，测不到预设与引擎规则的接缝。
    static func baseOverrideSelfCheck() -> Bool {
        let ctx = TestContext(suite: "mapping")
        baseOverrideSelfCheck(into: ctx)
        return ctx.failedCount == 0
    }

    static func baseOverrideSelfCheck(into ctx: TestContext) {
        func expect(_ cond: Bool, _ msg: String, file: StaticString = #filePath, line: UInt = #line) {
            ctx.expect(cond, "MappingEngine.baseOverride: \(msg)", file: file, line: line)
        }
        let clock = ManualClock()
        let runner = RecordingRunner()
        let engine = MappingEngine(config: defaultConfig(),
                                   runner: runner,
                                   delegate: nil,
                                   dispatch: { $0() },
                                   scheduleAfter: { ms, work in clock.schedule(ms, work) })
        func tapOK() {
            engine.handle(ButtonEvent(key: .ok, isDown: true, timeNs: 0))
            clock.advance(10)
            engine.handle(ButtonEvent(key: .ok, isDown: false, timeNs: 0))
        }
        // 飞书：OK = ⌘Return（飞书设置为「⌘+Enter 发送」时才发得出去）。
        engine.setActiveProfile("com.electron.lark")
        tapOK()
        expect(runner.actions == [.keyStroke(key: "return", mods: ["left_cmd"])],
               "飞书 OK 产出 ⌘Return，实得 \(runner.actions)")
        // 切走后立刻回到基础语义，不残留上一个 App 的覆盖。
        runner.actions.removeAll()
        engine.setActiveProfile("com.apple.TextEdit")
        tapOK()
        expect(runner.actions == [.keyStroke(key: "return", mods: [])],
               "切走后 OK 回到普通 Return，实得 \(runner.actions)")
    }

    static func resetSelfCheck() -> Bool {
        let ctx = TestContext(suite: "mapping")
        resetSelfCheck(into: ctx)
        return ctx.failedCount == 0
    }

    static func resetSelfCheck(into ctx: TestContext) {
        func expect(_ cond: Bool, _ msg: String, file: StaticString = #filePath, line: UInt = #line) {
            ctx.expect(cond, "MappingEngine.reset: \(msg)", file: file, line: line)
        }
        let clock = ManualClock()
        let runner = RecordingRunner()
        let del = RecordingDelegate()
        let engine = MappingEngine(config: makeTestConfig(),
                                   runner: runner,
                                   delegate: del,
                                   dispatch: { $0() },
                                   scheduleAfter: { ms, work in clock.schedule(ms, work) })
        func down(_ k: RemoteKey) { engine.handle(ButtonEvent(key: k, isDown: true, timeNs: 0)) }
        func up(_ k: RemoteKey)   { engine.handle(ButtonEvent(key: k, isDown: false, timeNs: 0)) }

        // 1) ok 长按进瞬时层 3 → reset（模拟睡眠）→ 层回落 0、快照刷新。
        down(.ok); clock.advance(100)
        expect(engine.tapRoute.effectiveLayer == 3, "1 hold 后层 3")
        engine.resetInputState(reason: "test-sleep")
        expect(engine.tapRoute.effectiveLayer == 0, "1 reset 后层 0")
        expect(del.layers == [3, 0], "1 reset 通知层回落")
        // 丢失的 keyUp 事后到达：无动作产出。
        up(.ok); clock.advance(300)
        expect(runner.actions.isEmpty, "1 reset 后孤儿 keyUp 无产出")

        // 2) 在途 hold 定时器被作废：tv 按下 → reset → 时间推进不触发 layerToggle。
        down(.tv)
        engine.resetInputState(reason: "test-cancel-hold")
        clock.advance(200)
        expect(del.layers == [3, 0], "2 reset 作废在途 hold 定时器")
        up(.tv); clock.advance(200)
        expect(runner.actions.isEmpty && del.layers == [3, 0], "2 作废后 up 亦无产出")

        // 3) reset 后正常按键流程不受影响。
        down(.back); clock.advance(10); up(.back)
        expect(runner.actions == [.keyStroke(key: "delete", mods: [])], "3 reset 后受保护 Delete 正常 tap")
    }

    /// 全局逃生键自测（P2）：长按菜单 1.5s 在锁定层/浮层捕获态/基础层三种状态下的行为，
    /// 以及提前松开不触发。
    static func escapeHatchSelfCheck() -> Bool {
        let ctx = TestContext(suite: "mapping")
        escapeHatchSelfCheck(into: ctx)
        return ctx.failedCount == 0
    }

    static func escapeHatchSelfCheck(into ctx: TestContext) {
        func expect(_ cond: Bool, _ msg: String, file: StaticString = #filePath, line: UInt = #line) {
            ctx.expect(cond, "MappingEngine.escapeHatch: \(msg)", file: file, line: line)
        }
        func makeEngine() -> (MappingEngine, RecordingRunner, RecordingDelegate, ManualClock) {
            let clock = ManualClock()
            let runner = RecordingRunner()
            let del = RecordingDelegate()
            let engine = MappingEngine(config: makeTestConfig(),
                                       runner: runner,
                                       delegate: del,
                                       dispatch: { $0() },
                                       scheduleAfter: { ms, work in clock.schedule(ms, work) },
                                       mainDispatch: { $0() })
            return (engine, runner, del, clock)
        }
        func down(_ e: MappingEngine, _ k: RemoteKey) { e.handle(ButtonEvent(key: k, isDown: true, timeNs: 0)) }
        func up(_ e: MappingEngine, _ k: RemoteKey)   { e.handle(ButtonEvent(key: k, isDown: false, timeNs: 0)) }

        // 1) 锁定层 2（tv 长按 toggle）→ 长按菜单 1.5s → 强制回层 0，菜单松开无产出。
        do {
            let (e, r, d, c) = makeEngine()
            down(e, .tv); c.advance(100); up(e, .tv)          // toggle → 层2
            expect(d.layers == [2], "1 先进锁定层2")
            down(e, .menu); c.advance(1500)
            expect(e.tapRoute.effectiveLayer == 0, "1 逃生后快照层0")
            expect(d.layers == [2, 0], "1 逃生通知 layerChanged(0)")
            up(e, .menu); c.advance(500)
            expect(r.actions.isEmpty, "1 逃生消费菜单按压，松开无产出")
        }

        // 2) 浮层捕获态 → 逃生清捕获 + UI 钩子被调 + 层通知补发（层本就 0）。
        do {
            let (e, _, d, c) = makeEngine()
            var hatchFired = 0
            e.onEscapeHatch = { hatchFired += 1 }
            e.setOverlayCapture { _ in }
            expect(e.tapRoute.uiCapture, "2 捕获态就绪")
            down(e, .menu); c.advance(1500)
            expect(!e.tapRoute.uiCapture, "2 逃生清除捕获态")
            expect(hatchFired == 1, "2 UI 关浮层钩子被调一次")
            expect(d.layers == [0], "2 层本为0仍补发 layerChanged(0)")
            up(e, .menu)
        }

        // 3) 提前松开（<1.5s）不触发逃生；锁定层保持。
        do {
            let (e, _, d, c) = makeEngine()
            down(e, .tv); c.advance(100); up(e, .tv)          // 层2
            down(e, .menu); c.advance(1000); up(e, .menu)
            c.advance(1000)                                   // 在途定时器到点但令牌已作废
            expect(d.layers == [2], "3 提前松开不逃生，层保持")
        }

        // 4) 瞬时层 3（OK 按住）期间逃生：层清零；OK 后续松开不再补层回落通知。
        do {
            let (e, _, d, c) = makeEngine()
            down(e, .ok); c.advance(100)                      // 瞬时层 3
            expect(d.layers == [3], "4 瞬时层 3 就绪")
            down(e, .menu); c.advance(1500)
            expect(d.layers == [3, 0], "4 逃生清瞬时层")
            up(e, .menu); up(e, .ok); c.advance(500)
            expect(d.layers == [3, 0], "4 OK 松开无重复层通知")
        }
    }

    /// 暂停遥控自测：suspend 清层/丢事件/钩子单发幂等，resume 恢复正常分发。
    static func suspendSelfCheck() -> Bool {
        let ctx = TestContext(suite: "mapping")
        suspendSelfCheck(into: ctx)
        return ctx.failedCount == 0
    }

    static func suspendSelfCheck(into ctx: TestContext) {
        func expect(_ cond: Bool, _ msg: String, file: StaticString = #filePath, line: UInt = #line) {
            ctx.expect(cond, "MappingEngine.suspend: \(msg)", file: file, line: line)
        }
        let clock = ManualClock()
        let runner = RecordingRunner()
        let del = RecordingDelegate()
        let engine = MappingEngine(config: makeTestConfig(),
                                   runner: runner,
                                   delegate: del,
                                   dispatch: { $0() },
                                   scheduleAfter: { ms, work in clock.schedule(ms, work) },
                                   mainDispatch: { $0() })
        var hooks: [Bool] = []
        engine.onSuspendChanged = { hooks.append($0) }
        func down(_ k: RemoteKey) { engine.handle(ButtonEvent(key: k, isDown: true, timeNs: 0)) }
        func up(_ k: RemoteKey)   { engine.handle(ButtonEvent(key: k, isDown: false, timeNs: 0)) }

        // 1) 锁定层 2 时暂停：层回落 0、钩子收到 true。
        down(.tv); clock.advance(100); up(.tv)              // toggle → 层2
        expect(del.layers == [2], "1 先进层2")
        engine.setSuspended(true)
        expect(engine.isSuspended, "1 isSuspended=true")
        expect(del.layers == [2, 0], "1 暂停清层回0")
        expect(hooks == [true], "1 钩子收到 true")

        // 2) 暂停期间事件全部丢弃（含在途定时器不再产生动作）。
        down(.back); clock.advance(10); up(.back)
        down(.menu); clock.advance(2000); up(.menu)         // 逃生跟踪也不生效
        expect(runner.actions.isEmpty, "2 暂停期间无任何动作产出")

        // 3) 重复 suspend(true) 幂等：钩子不重发、无状态副作用。
        engine.setSuspended(true)
        expect(hooks == [true], "3 同值设置不重发钩子")

        // 4) 恢复：钩子收到 false，正常分发回来。
        engine.setSuspended(false)
        expect(!engine.isSuspended && hooks == [true, false], "4 恢复态与钩子")
        down(.back); clock.advance(10); up(.back)
        expect(runner.actions == [.keyStroke(key: "delete", mods: [])], "4 恢复后正常 tap")
    }
}

// MARK: - BaseTapNote 对拍（UI 说明与 fireTap 同源）

extension MappingEngine {

    /// 用真实引擎（同步调度 + 虚拟时钟）逐键核对：基础状态短按的实际产出
    /// 必须等于 `BaseTapNote.baseAction` 的推导。fireTap 改动而说明未改时此处变红。
    static func baseTapNoteParityCheck() -> Bool {
        let ctx = TestContext(suite: "mapping")
        baseTapNoteParityCheck(into: ctx)
        return ctx.failedCount == 0
    }

    static func baseTapNoteParityCheck(into ctx: TestContext) {
        func check(_ cond: Bool, _ msg: String, file: StaticString = #filePath, line: UInt = #line) {
            ctx.expect(cond, "MappingEngine.baseTapNoteParity: \(msg)", file: file, line: line)
        }
        var cfg = MappingConfig()
        cfg.settings.holdMs = 100
        cfg.settings.doubleMs = 80
        cfg.profiles["global"] = [
            "ok": KeyBinding(tap: .system("spotlight")),
            "back": KeyBinding(tap: .keyStroke(key: "escape", mods: [])),
            "up": KeyBinding(tap: .keyStroke(key: "x", mods: [])),
        ]
        cfg.profiles["com.test.app"] = [
            "ok": KeyBinding(tap: .keyStroke(key: "return", mods: ["command"])),
        ]
        cfg.profiles["com.test.disabled"] = [
            "ok": KeyBinding(tap: Action.none),
            "up": KeyBinding(tap: Action.none),
            "back": KeyBinding(tap: Action.none),
        ]
        let fixture = cfg
        let keys: [RemoteKey] = [.up, .down, .left, .right, .back, .ok]
        for profile in ["global", "com.test.app", "com.test.disabled"] {
            for key in keys {
                let clock = ManualClock()
                let runner = RecordingRunner()
                let delegate = RecordingDelegate()
                let engine = MappingEngine(config: fixture,
                                           runner: runner,
                                           delegate: delegate,
                                           dispatch: { $0() },
                                           scheduleAfter: { ms, work in clock.schedule(ms, work) })
                engine.setActiveProfile(profile == "global" ? nil : profile)
                engine.handle(ButtonEvent(key: key, isDown: true, timeNs: 0))
                clock.advance(10)
                engine.handle(ButtonEvent(key: key, isDown: false, timeNs: 0))
                clock.advance(300)
                let ownTap = fixture.profiles[profile]?[key.rawValue]?.tap
                guard let expected = BaseTapNote.baseAction(key: key, profile: profile, ownTap: ownTap) else {
                    check(false, "baseAction nil for \(profile)/\(key)")
                    continue
                }
                let wantActions: [Action] = (expected == Action.none) ? [] : [expected]
                check(runner.actions == wantActions,
                      "\(profile)/\(key): engine=\(runner.actions) note=\(expected)")
            }
        }
        check(fixture.profiles["global"]?["ok"]?.tap == .system("spotlight"), "fixture unchanged")
    }
}
