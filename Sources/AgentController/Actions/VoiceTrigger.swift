import Foundation
import Carbon
import CoreGraphics

/// 通用语音触发器：把「遥控器语音键按下/松开」翻译成任意目标语音工具的热键动作。
/// 覆盖常见语音工具的三种触发模式：
///   hold   按住说话（按下=keyDown，松开=keyUp）
///   tap    单击开、再击关
///   double 双击开、单击关（如 macOS 系统听写双击修饰键）
/// 支持单修饰键（区分左右设备位）、功能键（F1–F20）及修饰键+主键组合，
/// 并支持按工具动态防短按阈值与全局热键免切 TIS 输入法。
struct VoiceTriggerConfig: Equatable, Sendable {
    enum Mode: String, Sendable { case hold, tap, double }

    var toolID: VoiceToolID = .custom
    var keyName: String = "right_option"
    var modifiers: [String] = []
    var mode: Mode = .hold
    var imeBundlePrefix: String? = nil
    var minHoldMs: UInt64 = 300
    /// true 表示目标工具支持全局监听或为独立常驻 App，无需切换 macOS 键盘输入源。
    var skipIMESwitch: Bool = false

    var shortcut: VoiceShortcut {
        VoiceShortcut(keyName: keyName, modifiers: modifiers)
    }

    /// 兼容旧调用方的键名表视图：统一来源于 VoiceShortcut.keySpecs。
    static var keyTable: [String: (CGKeyCode, CGEventFlags?, UInt64?)] {
        VoiceShortcut.keySpecs.mapValues { ($0.keyCode, $0.modifierFlag, $0.deviceBit) }
    }
}

/// 纯值类型事件合成规划（供 VoiceTrigger.post 执行及离线 --self-test 断言）。
struct SyntheticKeyEventSpec: Equatable, Sendable {
    let keyCode: CGKeyCode
    let isFlagsChanged: Bool
    let keyDown: Bool
    let flagsRawValue: UInt64
}

/// 按前台 App 选择语音触发规则；无覆盖项时继承全局，坏值安全回退。
enum VoiceTriggerRouting {
    static func resolve(_ rules: [String: VoiceTriggerRule]?,
                        bundleID: String?,
                        probes: [VoiceToolID: VoiceProbeResult] = [:]) -> VoiceTriggerConfig {
        let fallback = VoiceTriggerRule()
        let rule = bundleID.flatMap { rules?[$0] } ?? rules?["global"] ?? fallback
        let toolID = rule.toolID.flatMap(VoiceToolID.init(rawValue:))
            ?? VoiceToolRegistry.inferToolID(fromIMEBundlePrefix: rule.imeBundlePrefix)
        let desc = VoiceToolRegistry.descriptor(for: toolID)
        let normalizedKey = rule.keyName.lowercased()
        let key = VoiceShortcut.keySpecs[normalizedKey] == nil ? fallback.keyName : normalizedKey
        let mods = VoiceShortcut.canonicalModifiers(rule.modifiers ?? [])
        let mode = VoiceTriggerConfig.Mode(rawValue: rule.mode) ?? .hold
        let minHold = UInt64(max(100, rule.minHoldMs ?? desc.defaultMinHoldMs))
        let probe = probes[toolID]
        // Chatterfly 开启全局语音热键时免切 TIS；imeBundlePrefix==nil 时 switchIMEIfNeeded 本身不切输入法。
        let skipIME = (toolID == .chatterfly && probe?.globalVoiceEnabled == true)
        return VoiceTriggerConfig(
            toolID: toolID,
            keyName: key,
            modifiers: mods,
            mode: mode,
            imeBundlePrefix: rule.imeBundlePrefix,
            minHoldMs: minHold,
            skipIMESwitch: skipIME
        )
    }
}

enum VoiceTrigger {

    nonisolated(unsafe) static var config = VoiceTriggerConfig()

    nonisolated(unsafe) private static var savedInputSource: TISInputSource?
    private static let queue = DispatchQueue(label: "com.agentcontroller.voicetrigger")

    // MARK: - 纯事件合成规划（支持单修饰键、单普通键与修饰键+主键组合）

    static func buildEventPlan(for config: VoiceTriggerConfig, down: Bool) -> [SyntheticKeyEventSpec] {
        guard let mainSpec = VoiceShortcut.keySpecs[config.keyName.lowercased()] else {
            return []
        }
        let mods = VoiceShortcut.canonicalModifiers(config.modifiers)
        if mods.isEmpty, let flag = mainSpec.modifierFlag {
            // 单修饰键必须发送 .flagsChanged：按下带修饰位与左右设备位，松开清空。
            var flags: CGEventFlags = []
            if down {
                flags.insert(flag)
                if let bit = mainSpec.deviceBit {
                    flags.insert(CGEventFlags(rawValue: bit))
                }
            }
            return [SyntheticKeyEventSpec(
                keyCode: mainSpec.keyCode,
                isFlagsChanged: true,
                keyDown: down,
                flagsRawValue: flags.rawValue
            )]
        }

        // 普通键或组合快捷键：合并所有修饰键标志与左右设备位。
        var comboFlags: CGEventFlags = []
        for m in mods {
            if let mSpec = VoiceShortcut.keySpecs[m] {
                if let flag = mSpec.modifierFlag { comboFlags.insert(flag) }
                if let bit = mSpec.deviceBit { comboFlags.insert(CGEventFlags(rawValue: bit)) }
            }
        }
        return [SyntheticKeyEventSpec(
            keyCode: mainSpec.keyCode,
            isFlagsChanged: false,
            keyDown: down,
            flagsRawValue: comboFlags.rawValue
        )]
    }

    // MARK: - 输入法切换

    /// macOS 26 起，Text Input Source (TIS) API 会断言调用者位于主队列；
    /// 语音触发本身运行在专用串行队列，因此所有 TIS 调用都必须经这里切回主队列。
    private static func onMain<T>(_ body: () -> T) -> T {
        if Thread.isMainThread { return body() }
        return DispatchQueue.main.sync(execute: body)
    }

    private static func findInputSource(bundlePrefix: String) -> TISInputSource? {
        guard let list = TISCreateInputSourceList(nil, false)?.takeRetainedValue() as? [TISInputSource] else { return nil }
        for src in list {
            guard let ptr = TISGetInputSourceProperty(src, kTISPropertyBundleID) else { continue }
            let bundle = Unmanaged<CFString>.fromOpaque(ptr).takeUnretainedValue() as String
            if bundle.hasPrefix(bundlePrefix),
               let catPtr = TISGetInputSourceProperty(src, kTISPropertyInputSourceCategory) {
                let cat = Unmanaged<CFString>.fromOpaque(catPtr).takeUnretainedValue() as String
                if cat == (kTISCategoryKeyboardInputSource as String) { return src }
            }
        }
        return nil
    }

    private static func switchIMEIfNeeded(_ cfg: VoiceTriggerConfig) {
        guard !cfg.skipIMESwitch, let prefix = cfg.imeBundlePrefix else { return }
        let didSwitch = onMain {
            guard let target = findInputSource(bundlePrefix: prefix) else {
                let hint = "未找到目标输入法（\(prefix)*），跳过切换、触发键照常发送。可在语音设置页切换工具或调整 "
                    + "voiceProfiles.global.imeBundlePrefix；独立语音 App 设为 null\n"
                FileHandle.standardError.write(hint.data(using: .utf8)!)
                return false
            }
            if savedInputSource == nil {
                savedInputSource = TISCopyCurrentKeyboardInputSource()?.takeRetainedValue()
            }
            TISSelectInputSource(target)
            return true
        }
        if didSwitch {
            hasSavedInputSource = true
            usleep(150_000) // 在工作队列等待输入法完成切换，不阻塞主线程
        }
    }

    /// IME 恢复任务的代际令牌：每次 begin 自增，作废前一会话在途的 4s 延迟恢复
    /// （否则旧恢复会在新会话中途切回旧输入法并清掉保存状态）。仅在 queue 上读写。
    nonisolated(unsafe) private static var restoreGeneration = 0
    /// 队列侧镜像标志：前序会话是否曾切走输入法且尚未还回，避免跨工具切到 skipIMESwitch 后遗漏还原。
    nonisolated(unsafe) private static var hasSavedInputSource = false

    static func shouldScheduleIMERestore(hasSavedInputSource: Bool, config: VoiceTriggerConfig) -> Bool {
        hasSavedInputSource || (!config.skipIMESwitch && config.imeBundlePrefix != nil)
    }

    static func shouldSendTapOnEnd(activeSession: VoiceTriggerConfig?) -> Bool {
        activeSession != nil
    }

    private static func restoreIMEIfNeeded(_ cfg: VoiceTriggerConfig) {
        guard shouldScheduleIMERestore(hasSavedInputSource: hasSavedInputSource, config: cfg) else { return }
        let gen = restoreGeneration
        queue.asyncAfter(deadline: .now() + 4.0) { // 等识别文本完全上屏再还原，过早切走会把语音条孤儿化
            guard gen == restoreGeneration else { return } // 新会话已开始，本次恢复作废
            hasSavedInputSource = false
            onMain {
                if let saved = savedInputSource {
                    TISSelectInputSource(saved)
                    savedInputSource = nil
                }
            }
        }
    }

    // MARK: - 按键合成

    private static func post(down: Bool, config: VoiceTriggerConfig) {
        let plan = buildEventPlan(for: config, down: down)
        guard !plan.isEmpty else {
            FileHandle.standardError.write("未知触发键名: \(config.keyName)\n".data(using: .utf8)!)
            return
        }
        let src = CGEventSource(stateID: .hidSystemState)
        for step in plan {
            guard let ev = CGEvent(keyboardEventSource: src, virtualKey: step.keyCode, keyDown: step.keyDown) else {
                continue
            }
            if step.isFlagsChanged {
                ev.type = .flagsChanged
            }
            ev.flags = CGEventFlags(rawValue: step.flagsRawValue)
            SyntheticEventMarker.mark(ev)
            ev.post(tap: .cghidEventTap)
        }
    }

    private static func tap(_ cfg: VoiceTriggerConfig) {
        post(down: true, config: cfg)
        usleep(25_000)
        post(down: false, config: cfg)
    }

    // MARK: - 对外接口（异步，不阻塞 BLE queue）

    // hold 模式的抖动防护：
    //  1) 松开去抖：收到 end 后等 250ms 再真正松键，期间来了新 begin 则合并（不重复按下）
    //  2) 最短按住：按目标工具 cfg.minHoldMs（如豆包 1000ms / Chatterfly 300ms / 叭哥说 250ms）补齐
    nonisolated(unsafe) private static var isDown = false
    nonisolated(unsafe) private static var downAtNs: UInt64 = 0
    nonisolated(unsafe) private static var releaseWork: DispatchWorkItem?
    private static let releaseDebounceMs = 250
    /// 本次会话锁存的配置：keyDown 用哪份配置发出，keyUp 就必须用同一份对称释放。
    nonisolated(unsafe) private static var sessionConfig: VoiceTriggerConfig?

    /// 遥控器语音键按下
    static func begin(config newConfig: VoiceTriggerConfig? = nil) {
        queue.async {
            let cfg = newConfig ?? config
            restoreGeneration &+= 1          // 作废前一会话在途的 IME 延迟恢复
            releaseWork?.cancel()
            releaseWork = nil
            // 旧 hold 会话的键仍按着且配置已变：先用旧配置对称释放，再开新会话。
            if isDown, let old = sessionConfig, old != cfg {
                post(down: false, config: old)
                isDown = false
                sessionConfig = nil
            }
            config = cfg
            switch cfg.mode {
            case .hold:
                if isDown { return } // 抖动合并：同配置仍按着，无需重按
                switchIMEIfNeeded(cfg)
                post(down: true, config: cfg)
                isDown = true
                sessionConfig = cfg
                downAtNs = DispatchTime.now().uptimeNanoseconds
            case .tap:
                switchIMEIfNeeded(cfg)
                sessionConfig = cfg
                tap(cfg)
            case .double:
                switchIMEIfNeeded(cfg)
                sessionConfig = cfg
                tap(cfg); usleep(80_000); tap(cfg)
            }
        }
    }

    /// 遥控器语音键松开
    static func end() {
        queue.async {
            let cfg = sessionConfig ?? config   // 一律按会话锁存配置对称收尾
            switch cfg.mode {
            case .hold:
                guard isDown else { return }
                let heldMs = (DispatchTime.now().uptimeNanoseconds - downAtNs) / 1_000_000
                let extraForMinHold = heldMs >= cfg.minHoldMs ? 0 : Int(cfg.minHoldMs - heldMs)
                let wait = max(extraForMinHold, releaseDebounceMs)
                let work = DispatchWorkItem {
                    post(down: false, config: cfg)
                    isDown = false
                    sessionConfig = nil
                    restoreIMEIfNeeded(cfg)
                }
                releaseWork = work
                queue.asyncAfter(deadline: .now() + .milliseconds(wait), execute: work)
            case .tap, .double:
                guard shouldSendTapOnEnd(activeSession: sessionConfig), let active = sessionConfig else { return }
                tap(active)
                sessionConfig = nil
                restoreIMEIfNeeded(active)
            }
        }
    }

    /// 进程退出专用同步收尾：不等最短按住/去抖/IME 延迟，立即对称释放本会话
    /// 的触发键、关闭 tap/double 会话并取回待恢复输入法。返回时全局键态已清理。
    static func shutdown() {
        let inputSourceToRestore: TISInputSource?
        if Thread.isMainThread {
            let done = DispatchSemaphore(value: 0)
            var result: TISInputSource?
            queue.async {
                result = shutdownLocked()
                done.signal()
            }
            while done.wait(timeout: .now()) != .success {
                _ = RunLoop.main.run(mode: .default, before: Date(timeIntervalSinceNow: 0.01))
            }
            inputSourceToRestore = result
        } else {
            inputSourceToRestore = queue.sync { shutdownLocked() }
        }

        if let inputSourceToRestore {
            _ = onMain { TISSelectInputSource(inputSourceToRestore) }
        }
    }

    /// 仅在 VoiceTrigger queue 上调用。
    private static func shutdownLocked() -> TISInputSource? {
        restoreGeneration &+= 1
        hasSavedInputSource = false
        releaseWork?.cancel()
        releaseWork = nil

        if let cfg = sessionConfig {
            switch cfg.mode {
            case .hold:
                if isDown { post(down: false, config: cfg) }
            case .tap, .double:
                tap(cfg)
            }
        } else if isDown {
            post(down: false, config: config)
        }
        isDown = false
        sessionConfig = nil
        let source = savedInputSource
        savedInputSource = nil
        return source
    }

    // MARK: - 自检

    static func selfCheck(into ctx: TestContext) {
        // 组合快捷键键帽格式化与事件合成
        let combo = VoiceShortcut(keyName: "space", modifiers: ["left_option"])
        let expectedGlyphs = [
            KeycapGlyph(symbol: "⌥", side: "L", isMonospace: false),
            KeycapGlyph(symbol: "Space", side: nil, isMonospace: true),
        ]
        let comboCfg = VoiceTriggerConfig(toolID: .custom, keyName: combo.keyName, modifiers: combo.modifiers, mode: .hold, imeBundlePrefix: nil, minHoldMs: 250, skipIMESwitch: true)
        let downPlan = buildEventPlan(for: comboCfg, down: true)
        let upPlan = buildEventPlan(for: comboCfg, down: false)
        let expectedFlags = CGEventFlags.maskAlternate.rawValue | UInt64(0x20)
        let comboOK = combo.keycaps == expectedGlyphs
            && combo.fullDescription.contains("Option")
            && combo.fullDescription.contains("Space")
            && downPlan == [SyntheticKeyEventSpec(keyCode: 49, isFlagsChanged: false, keyDown: true, flagsRawValue: expectedFlags)]
            && upPlan == [SyntheticKeyEventSpec(keyCode: 49, isFlagsChanged: false, keyDown: false, flagsRawValue: expectedFlags)]

        // 单修饰键（右 Option）走 flagsChanged + 右设备位 0x40
        let singleCfg = VoiceTriggerConfig(toolID: .chatterfly, keyName: "right_option", modifiers: [], mode: .hold, imeBundlePrefix: "com.tencent.inputmethod.chatterfly", minHoldMs: 300, skipIMESwitch: true)
        let singleDown = buildEventPlan(for: singleCfg, down: true)
        let singleUp = buildEventPlan(for: singleCfg, down: false)
        let singleFlags = CGEventFlags.maskAlternate.rawValue | UInt64(0x40)
        let singleOK = singleDown == [SyntheticKeyEventSpec(keyCode: 61, isFlagsChanged: true, keyDown: true, flagsRawValue: singleFlags)]
            && singleUp == [SyntheticKeyEventSpec(keyCode: 61, isFlagsChanged: true, keyDown: false, flagsRawValue: 0)]

        // 各工具默认防短按阈值 & Chatterfly 全局免切 TIS
        let cfProbe = VoiceProbeResult(
            toolID: .chatterfly, installed: true, status: .probed, badgeText: "已自动探测热键",
            shortcut: VoiceShortcut(keyName: "right_option"), mode: "hold",
            globalVoiceEnabled: true, sourcePath: "~/UserPreferences.plist", detailText: ""
        )
        let cfResolved = VoiceTriggerRouting.resolve(
            ["global": VoiceTriggerRule(keyName: "right_option", mode: "hold", imeBundlePrefix: "com.tencent.inputmethod.chatterfly")],
            bundleID: nil,
            probes: [.chatterfly: cfProbe]
        )
        let dbResolved = VoiceTriggerRouting.resolve(
            ["global": VoiceTriggerRule(keyName: "right_option", mode: "hold", imeBundlePrefix: "com.bytedance.inputmethod")],
            bundleID: nil
        )
        let minHoldOK = cfResolved.toolID == .chatterfly && cfResolved.minHoldMs == 300 && cfResolved.skipIMESwitch == true
            && dbResolved.toolID == .doubao && dbResolved.minHoldMs == 1000 && dbResolved.skipIMESwitch == false
            && VoiceToolRegistry.descriptor(for: .bageshuo).defaultMinHoldMs == 250

        ctx.expect(comboOK && singleOK && minHoldOK,
                   "组合快捷键的键帽格式化与事件合成",
                   detail: "combo=\(comboOK) single=\(singleOK) minHold=\(minHoldOK) down=\(downPlan) cf=\(cfResolved)")

        // 审查回归：前序会话保存了 IME 时，即使后续切到 skipIMESwitch 工具仍需调度还原；且 tap/double 无活跃会话时 end 不误触发
        let shouldRestoreAfterSkip = shouldScheduleIMERestore(hasSavedInputSource: true, config: cfResolved)
        let shouldNotRestoreWhenClean = !shouldScheduleIMERestore(hasSavedInputSource: false, config: cfResolved)
        let tapEndNeedsSession = !shouldSendTapOnEnd(activeSession: nil)
            && shouldSendTapOnEnd(activeSession: VoiceTriggerConfig(keyName: "f13", mode: .tap))
        ctx.expect(shouldRestoreAfterSkip && shouldNotRestoreWhenClean && tapEndNeedsSession,
                   "回归：跨工具切换保留待还原输入法且 tap/double 结束校验活跃会话",
                   detail: "restore=\(shouldRestoreAfterSkip)/\(shouldNotRestoreWhenClean) tapEnd=\(tapEndNeedsSession)")
    }
}
