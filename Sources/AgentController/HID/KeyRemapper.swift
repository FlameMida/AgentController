import Foundation
import AppKit
import CoreGraphics
import Carbon.HIToolbox
import Darwin
import os

/// M2 按键接管的最终架构（实机验证 2026-07-19）：
/// macOS 不允许用户态 seize 蓝牙 HID 键盘（0xE00002C1），IOHID 独占不可行。
/// 正路：hidutil 把有副作用的键在内核层重映射到 F13-F19（系统零默认行为），
/// 再用 CGEventTap 捕获并吞掉这些中转键，反查回原始键触发动作。
/// 音量键保持系统原生（默认行为即所需）。
/// M3：方向键也进中转表，TapEngine 按 MappingEngine 快照三态分流：
/// 纯原生场景就地改写回方向键 keycode 放行（保住系统 autorepeat 与零延迟），
/// 层/手势场景吞掉喂引擎。
///
/// Secure Input（密码框等安全输入）：期间 CGEventTap 收不到按键，若中转映射仍在，
/// 遥控器按键会以中转键（F13-F20/小键盘 Clear/除/乘）直通前台应用。TapEngine 轮询
/// IsSecureEventInputEnabled()，期间把映射切到 MappingMode.secureInput：
/// 方向/OK/音量撤掉中转、回到原生（光标导航、回车提交、系统音量照常），
/// Home/菜单/TV/电源改映到无系统行为的 F21（静默丢弃）；暂停遥控时全部静默。
/// 退出 Secure Input 后切回中转表。只有遥控器受影响，真键盘不经过 hidutil 重映射。

enum KeyRemapper {

    /// 日志通道（main 接线；nil 时静默）。
    nonisolated(unsafe) static var log: ((String) -> Void)?

    /// (遥控器原始 usage, 中转键 usage, 中转键 macOS keycode, 逻辑键)
    static let table: [(src: UInt32, dst: UInt32, keycode: Int64, key: RemoteKey)] = [
        // back(0xF1) 不在此表：超出标准键盘 usage 范围，hidutil 不认、系统也忽略它，
        // 它由 IOHID 监听通道直接读取（无双触发风险，系统本来就不处理 0xF1）。
        (0x4A, 0x69, 107, .home),   // F14
        (0x65, 0x6A, 113, .menu),   // F15
        (0x35, 0x6B, 106, .tv),     // F16
        (0x66, 0x6C, 64,  .power),  // F17
        (0x28, 0x6D, 79,  .ok),     // F18
        // 方向键中转。F21-F24 在 macOS 没有虚拟键码（<HIToolbox/Events.h> 只到 kVK_F20，
        // 2026-07 对照本机 SDK 核实），映过去系统不产事件——不可用。
        // 故第 4 个中转用小键盘 Clear（usage 0x53 → kVK_ANSI_KeypadClear=71）：
        // macOS 无 NumLock 状态、系统零默认行为，即使 tap 失效泄漏也不输出字符。
        (0x52, 0x6E, 80,  .up),     // F19 (kVK_F19)
        (0x51, 0x6F, 90,  .down),   // F20 (kVK_F20)
        (0x50, 0x68, 105, .left),   // F13 (kVK_F13)
        (0x4F, 0x53, 71,  .right),  // Keypad Clear (kVK_ANSI_KeypadClear)
        // 音量键也需进入引擎：基础模式仍执行系统音量，App 控制模式复用为切 Agent。
        // 选用少见的小键盘除/乘作为中转，避免与普通字母数字键冲突。
        (0x80, 0x54, 75,  .volUp),   // Keypad Divide
        (0x81, 0x55, 67,  .volDown), // Keypad Multiply
    ]

    /// 只静默、不送入 MappingEngine 的设备级映射。
    /// 遥控器语音键同时报告键盘 F5；终端会把 F5 的 ESC[15~ 序列显示成 `~`。
    /// 映射到 F21 usage 后 macOS 不产生键盘事件，真正的语音生命周期仍由 ATVV BLE 通道处理。
    private static let silentTable: [(src: UInt32, dst: UInt32)] = [
        (0x3E, 0x70), // voice/F5 → F21（macOS 无虚拟键码，静默）
    ]

    private static var mappingTable: [(src: UInt32, dst: UInt32)] {
        table.map { ($0.src, $0.dst) } + silentTable
    }

    /// hidutil 映射四态。relay = 正常中转表（tap 接管）；Secure Input 期间 tap 收不到事件，
    /// 改用不依赖 tap 的安全形态，杜绝中转键直通前台。
    enum MappingMode: Equatable, Sendable {
        case relay                  // 正常：全部中转，tap 吞键喂引擎
        case secureInputBase        // Secure Input 保护态：方向/OK/音量±（及 Google 静音）回原生，其余中转与语音映 F21 静默
        case secureInputPaused      // Secure Input + 暂停遥控：遥控键全部静默（最高优先）
        case secureInputPassthrough // Secure Input + 关闭防误触保护：仅保语音键静默防密码框泄漏 F5，其余原生直通
    }

    /// 无系统行为的静默目标：F21（macOS 无虚拟键码，系统不产键盘事件，见 silentTable）。
    static let inertUsage: UInt32 = 0x70
    static let inertUsage64: UInt64 = 0x700000070

    /// Secure Input 保护态维持系统原生的键：方向/OK/音量±（及 Google 静音）由 macOS 内核直接处理；
    /// 其余功能键与语音键改映 F21 静默，杜绝中转键泄漏。
    static let nativeInSecureInput: Set<RemoteKey> = [.up, .down, .left, .right, .ok, .volUp, .volDown, .mute]

    /// 四态判定优先级：!secureInput 恒返回 .relay（常规暂停由 TapEngine 直接吞弃，不重装 hidutil）；
    /// 仅在 secureInput == true 内按 suspended(.secureInputPaused) > !takeoverEnabled(.secureInputPassthrough)
    /// > .secureInputBase 判定。
    static func mappingMode(secureInput: Bool,
                            suspended: Bool,
                            takeoverEnabled: Bool = true) -> MappingMode {
        guard secureInput else { return .relay }
        if suspended { return .secureInputPaused }
        return takeoverEnabled ? .secureInputBase : .secureInputPassthrough
    }

    /// 64 位双页 (src, dst) 映射对（按形态与活跃遥控器型号生成）。
    static func pairs(for mode: MappingMode, model: RemoteModel) -> [(src: UInt64, dst: UInt64)] {
        let relay = RemoteRegistry.relayTable(for: model)
        let silent = RemoteRegistry.silentUsages(for: model).map { ($0.hidutilValue, inertUsage64) }
        switch mode {
        case .relay:
            return relay.flatMap { entry in
                entry.sources.map { ($0.hidutilValue, entry.dst.hidutilValue) }
            } + silent
        case .secureInputBase:
            return relay.flatMap { entry -> [(src: UInt64, dst: UInt64)] in
                guard !nativeInSecureInput.contains(entry.key) else { return [] }
                return entry.sources.map { ($0.hidutilValue, inertUsage64) }
            } + silent
        case .secureInputPaused:
            return relay.flatMap { entry in
                entry.sources.map { ($0.hidutilValue, inertUsage64) }
            } + silent
        case .secureInputPassthrough:
            return silent
        }
    }

    static func keycodeMap(for model: RemoteModel) -> [Int64: RemoteKey] {
        Dictionary(uniqueKeysWithValues: RemoteRegistry.relayTable(for: model).map { ($0.keycode, $0.key) })
    }

    typealias HidutilRunner = (_ args: [String], _ capture: Bool) -> (ok: Bool, output: String)

    /// 某形态下本程序应写入的 (src,dst) 对（usage 低 16 位，小米 0x07 兼容入口）。未列出的本程序源键 = 不映射（原生）。
    static func pairs(for mode: MappingMode) -> [(src: UInt32, dst: UInt32)] {
        switch mode {
        case .relay:
            return mappingTable
        case .secureInputBase:
            return table.compactMap { nativeInSecureInput.contains($0.key) ? nil : ($0.src, inertUsage) }
                + silentTable
        case .secureInputPaused:
            return table.map { ($0.src, inertUsage) } + silentTable
        case .secureInputPassthrough:
            return silentTable
        }
    }

    /// 当前映射形态与型号（独立于慢速 hidutil 子进程锁，避免状态切换线程被 hidutil I/O 阻塞）。
    private static let modeStateLock = OSAllocatedUnfairLock(initialState: (mode: MappingMode.relay, model: RemoteModel.rc003))
    /// 当前已写入 hidutil 的设备身份与形态（hidutilLock 保护，用于跨设备所有权保护与断连后精准卸载）。
    nonisolated(unsafe) private static var installedMatching: String?
    nonisolated(unsafe) private static var installedModel: RemoteModel = .rc003
    nonisolated(unsafe) private static var installedDevice: DeviceIdentity?
    nonisolated(unsafe) private static var installedMode: MappingMode = .relay

    /// 切换映射形态（只改目标，不写 hidutil；调用方随后按需 install）。返回是否有变化。
    @discardableResult
    static func setMode(_ mode: MappingMode) -> Bool {
        modeStateLock.withLock { st in
            guard st.mode != mode else { return false }
            st.mode = mode
            return true
        }
    }

    static var mode: MappingMode {
        modeStateLock.withLock { $0.mode }
    }

    @discardableResult
    static func setModel(_ model: RemoteModel) -> Bool {
        modeStateLock.withLock { st in
            guard st.model != model else { return false }
            st.model = model
            return true
        }
    }

    static var activeModel: RemoteModel {
        modeStateLock.withLock { $0.model }
    }

    /// 方向键 → 原生方向键 keycode（就地改写放行用）。
    static let nativeArrowKeycode: [RemoteKey: Int64] = [
        .up: 126, .down: 125, .left: 123, .right: 124,   // kVK_UpArrow 等
    ]

    /// 方向键中转的三态分流判定（纯函数，供 self-test）。非方向键返回 nil。
    enum DirectionVerdict: Equatable {
        case rewrite(Int64)   // 就地改写为原生方向键 keycode 放行（含 autorepeat）
        case drop             // 吞弃（引擎路径上的 autorepeat）
        case engine           // 吞掉并转 ButtonEvent 喂 MappingEngine
    }
    static func directionVerdict(key: RemoteKey, isRepeat: Bool, route: TapRoute) -> DirectionVerdict? {
        guard let arrow = nativeArrowKeycode[key] else { return nil }
        // 浮层捕获态：方向键必须吞给引擎（引擎再转交浮层），绝不原生放行。
        if route.uiCapture { return isRepeat ? .drop : .engine }
        // 鼠标模式：方向键喂引擎（MouseMode.handle 消费为光标移动），autorepeat 吞弃
        //（移动靠按住状态 + 60Hz 定时器，不靠系统重复事件）。
        if route.mouseCapture { return isRepeat ? .drop : .engine }
        if route.effectiveLayer == 0, route.nativeDirections.contains(key) {
            return .rewrite(arrow)
        }
        return isRepeat ? .drop : .engine
    }

    static var keycodeMap: [Int64: RemoteKey] {
        keycodeMap(for: activeModel)
    }

    // MARK: - hidutil 调用（install/uninstall/reinstall 可能来自不同线程，串行化）

    private static var matching: String { RemoteIdentity.hidutilMatching }
    private static let hidutilLock = NSLock()
    /// install 前保存的设备原有映射快照（绑定具体 matching 串，已剔除本进程自己的中转条目）。
    /// nil = 未持有快照（尚未读取或读取失败，或已在 uninstall 恢复时消费）。
    /// 快照缺失时禁止 install（避免覆盖丢失第三方映射）；按 matching 隔离杜绝跨设备串写。
    nonisolated(unsafe) private static var savedForeign: (matching: String, pairs: [(src: UInt64, dst: UInt64)])?

    /// 运行 hidutil，返回 (退出码==0, stdout)。启动失败/非零退出记日志。
    static func defaultHidutilRunner(_ args: [String], capture: Bool) -> (ok: Bool, output: String) {
        let p = Process()
        p.executableURL = URL(fileURLWithPath: "/usr/bin/hidutil")
        p.arguments = args
        let pipe = Pipe()
        p.standardOutput = capture ? pipe : FileHandle.nullDevice
        p.standardError = FileHandle.nullDevice
        do { try p.run() } catch {
            log?("hidutil 启动失败: \(error)")
            return (false, "")
        }
        let data = capture ? pipe.fileHandleForReading.readDataToEndOfFile() : Data()
        p.waitUntilExit()
        if p.terminationStatus != 0 {
            log?("hidutil 非零退出码 \(p.terminationStatus)（\(args.first(where: { $0 == "--set" }) != nil ? "set" : "get")）")
        }
        return (p.terminationStatus == 0, String(data: data, encoding: .utf8) ?? "")
    }

    private static func oursSrcs(for model: RemoteModel) -> Set<UInt64> {
        Set(pairs(for: .relay, model: model).map(\.src))
    }

    /// 解析 `hidutil property --get UserKeyMapping` 的 plist 风格输出为 (src, dst) 对。
    /// 空输出 / (null) / 空数组 → []；有条目 → 逐块提取；输出非空但无法识别 → nil（解析失败）。
    static func parseUserKeyMapping(_ text: String) -> [(src: UInt64, dst: UInt64)]? {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.isEmpty { return [] }
        if !trimmed.contains("{") {
            if trimmed.contains("(null)") { return [] }
            // 空数组：首个 "(" 与末尾 ")" 之间只有空白。
            if let open = trimmed.firstIndex(of: "("), let close = trimmed.lastIndex(of: ")"),
               open < close,
               trimmed[trimmed.index(after: open)..<close]
                   .trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                return []
            }
            return nil
        }
        var pairs: [(src: UInt64, dst: UInt64)] = []
        var rest = Substring(trimmed)
        while let open = rest.firstIndex(of: "{") {
            guard let close = rest[open...].firstIndex(of: "}") else { return nil }
            let block = rest[open...close]
            guard let src = number(after: "HIDKeyboardModifierMappingSrc", in: block),
                  let dst = number(after: "HIDKeyboardModifierMappingDst", in: block) else { return nil }
            pairs.append((src, dst))
            rest = rest[rest.index(after: close)...]
        }
        return pairs
    }

    private static func number(after key: String, in block: Substring) -> UInt64? {
        guard let r = block.range(of: key) else { return nil }
        let digits = block[r.upperBound...].drop(while: { !$0.isNumber }).prefix(while: { $0.isNumber })
        return UInt64(digits)
    }

    /// 首次 install 前读取并保存设备现有映射。剔除本进程自己的中转条目
    /// （重复 install / 上次异常退出的残留不能被当成"原值"保存）。
    /// 返回 false = 读取/解析失败，快照未建立——调用方（install）必须放弃安装。
    private static func saveExistingMappingIfNeeded(matching targetMatch: String,
                                                    model targetModel: RemoteModel,
                                                    runner: HidutilRunner) -> Bool {
        if let existing = savedForeign, existing.matching == targetMatch {
            return true
        }
        let r = runner(["property", "--matching", targetMatch, "--get", "UserKeyMapping"], true)
        guard r.ok, let pairs = parseUserKeyMapping(r.output) else {
            log?("读取设备现有 UserKeyMapping 失败或无法解析，禁止安装（避免覆盖第三方映射）")
            return false
        }
        let ours = oursSrcs(for: targetModel)
        let foreign = pairs.filter { !ours.contains($0.src) }
        savedForeign = (matching: targetMatch, pairs: foreign)
        if !foreign.isEmpty { log?("已保存设备原有 UserKeyMapping \(foreign.count) 条，退出时恢复") }
        return true
    }

    private static func entryJSON(src: UInt64, dst: UInt64) -> String {
        #"{"HIDKeyboardModifierMappingSrc":\#(src),"HIDKeyboardModifierMappingDst":\#(dst)}"#
    }

    private static func installLocked(mode: MappingMode,
                                      device: DeviceIdentity,
                                      runner: HidutilRunner) -> Bool {
        let targetMatch = device.hidutilMatching
        let targetModel = device.model
        guard saveExistingMappingIfNeeded(matching: targetMatch, model: targetModel, runner: runner),
              let snap = savedForeign, snap.matching == targetMatch else {
            log?("hidutil 映射安装跳过：无法确认设备现有映射（健康检查会重试）")
            return false
        }
        var entries = pairs(for: mode, model: targetModel).map {
            entryJSON(src: $0.src, dst: $0.dst)
        }
        entries += snap.pairs.map { entryJSON(src: $0.src, dst: $0.dst) }
        let ok = runner(["property", "--matching", targetMatch,
                         "--set", #"{"UserKeyMapping":[\#(entries.joined(separator: ","))]}"#], false).ok
        if ok {
            installedMatching = targetMatch
            installedModel = targetModel
            installedDevice = device
            installedMode = mode
            modeStateLock.withLock { st in
                st.mode = mode
                st.model = targetModel
            }
        } else {
            if installedMatching != targetMatch, savedForeign?.matching == targetMatch {
                savedForeign = nil
            }
            log?("hidutil 映射安装失败")
        }
        return ok
    }

    private static func uninstallLocked(matching targetMatch: String,
                                        model targetModel: RemoteModel,
                                        runner: HidutilRunner) -> Bool {
        if let snap = savedForeign, snap.matching == targetMatch {
            let entries = snap.pairs.map { entryJSON(src: $0.src, dst: $0.dst) }
            let ok = runner(["property", "--matching", targetMatch,
                             "--set", #"{"UserKeyMapping":[\#(entries.joined(separator: ","))]}"#], false).ok
            if ok {
                savedForeign = nil
                if installedMatching == targetMatch {
                    installedMatching = nil
                    installedDevice = nil
                }
            } else {
                log?("hidutil 映射恢复失败")
            }
            return ok
        }
        // 无匹配快照：等价残留清理——读现状、剔除本程序条目、保留第三方条目。
        let r = runner(["property", "--matching", targetMatch, "--get", "UserKeyMapping"], true)
        guard r.ok, let pairs = parseUserKeyMapping(r.output) else {
            log?("hidutil 映射恢复跳过：无快照且无法读取设备现状（不写空表）")
            return false
        }
        let ours = oursSrcs(for: targetModel)
        let entries = pairs.filter { !ours.contains($0.src) }
            .map { entryJSON(src: $0.src, dst: $0.dst) }
        let ok = runner(["property", "--matching", targetMatch,
                         "--set", #"{"UserKeyMapping":[\#(entries.joined(separator: ","))]}"#], false).ok
        if ok {
            if installedMatching == targetMatch {
                installedMatching = nil
                installedDevice = nil
            }
        } else {
            log?("hidutil 映射恢复失败")
        }
        return ok
    }

    /// 设备身份值对象（供不可变安装与收敛式设备协调器使用）。
    struct DeviceIdentity: Equatable, Sendable {
        let model: RemoteModel
        let vendorID: Int
        let productID: Int

        var hidutilMatching: String {
            RemoteIdentity.hidutilMatching(vendorID: vendorID, productID: productID)
        }

        static var current: DeviceIdentity {
            let snap = RemoteIdentity.snapshot()
            return DeviceIdentity(model: snap.activeModel, vendorID: snap.vendorID, productID: snap.productID)
        }

        init(model: RemoteModel, vendorID: Int, productID: Int) {
            self.model = model
            self.vendorID = vendorID
            self.productID = productID
        }

        init(detected: DetectedRemote) {
            self.model = detected.model
            self.vendorID = detected.vendorID
            self.productID = detected.productID
        }
    }

    /// 不可变目标安装入口（hidutilLock 内保护旧设备 savedForeign 所有权）：
    /// 若当前已安装在另一设备上，必须先完整恢复旧设备 savedForeign 成功后再接管新设备；
    /// 旧设备恢复失败时保留其 savedForeign 与所有权、对新设备零写入并返回 (false, installedMode, oldDevice)。
    @discardableResult
    static func install(mode: MappingMode,
                        device: DeviceIdentity,
                        runner: HidutilRunner = KeyRemapper.defaultHidutilRunner) -> (installedOK: Bool, actualMode: MappingMode, actualDevice: DeviceIdentity) {
        hidutilLock.lock(); defer { hidutilLock.unlock() }
        let targetMatch = device.hidutilMatching
        if let oldMatch = installedMatching, oldMatch != targetMatch {
            let oldDev = installedDevice ?? DeviceIdentity(model: installedModel,
                                                           vendorID: RemoteIdentity.vendorID,
                                                           productID: RemoteIdentity.productID)
            let restored = uninstallLocked(matching: oldMatch, model: installedModel, runner: runner)
            guard restored else {
                log?("旧设备 \(oldDev.model.modelCode) 映射恢复失败，保留其 savedForeign 与所有权，暂不写入新设备 \(device.model.modelCode)")
                return (false, installedMode, oldDev)
            }
        }
        RemoteIdentity.activateDetected(DetectedRemote(model: device.model,
                                                       vendorID: device.vendorID,
                                                       productID: device.productID,
                                                       productName: nil))
        let ok = installLocked(mode: mode, device: device, runner: runner)
        if ok {
            return (true, mode, device)
        }
        return (false, installedDevice != nil ? installedMode : mode, installedDevice ?? device)
    }

    /// 安装重映射（幂等，兼容旧调用方）。保留设备原有的第三方映射条目共存。
    @discardableResult
    static func install(runner: HidutilRunner = KeyRemapper.defaultHidutilRunner) -> Bool {
        install(mode: mode, device: DeviceIdentity.current, runner: runner).installedOK
    }

    /// 跨设备切换（显式不可变模式与设备参数）。
    @discardableResult
    static func switchDevice(to detected: DetectedRemote,
                             mode: MappingMode,
                             runner: HidutilRunner = KeyRemapper.defaultHidutilRunner) -> (installedOK: Bool, actualMode: MappingMode, actualDevice: DeviceIdentity) {
        install(mode: mode, device: DeviceIdentity(detected: detected), runner: runner)
    }

    /// 跨设备切换（兼容旧调用方）。
    @discardableResult
    static func switchDevice(vendorID: Int,
                             productID: Int,
                             model: RemoteModel,
                             runner: HidutilRunner = KeyRemapper.defaultHidutilRunner) -> Bool {
        install(mode: mode,
                device: DeviceIdentity(model: model, vendorID: vendorID, productID: productID),
                runner: runner).installedOK
    }

    // MARK: - 稳定性专项消费接口（HealthMonitor 用：只读查询 + 异常退出残留清理）

    enum ResidueCleanResult: Equatable {
        case none            // 无本程序残留条目
        case cleaned(Int)    // 清理了 n 条残留（第三方条目原样保留）
        case queryFailed     // --get 失败或输出无法解析（遥控器不在场也走这里）
        case cleanFailed     // 有残留但 --set 回写失败
    }

    /// 启动时（安装映射前）/ --doctor 用：遍历全部已知型号及当前/配置身份，清除上次异常退出遗留的本程序中转条目，
    /// 保留第三方条目。映射在用时（tap 运行中）不要调用——在用映射不是残留。
    static func cleanResidualMapping(runner: HidutilRunner = KeyRemapper.defaultHidutilRunner) -> ResidueCleanResult {
        hidutilLock.lock(); defer { hidutilLock.unlock() }
        var targets: [(match: String, model: RemoteModel)] = []
        var seenMatches: Set<String> = []
        func appendTarget(vid: Int, pid: Int, model: RemoteModel) {
            let m = RemoteIdentity.hidutilMatching(vendorID: vid, productID: pid)
            if seenMatches.insert(m).inserted {
                targets.append((m, model))
            }
        }
        let snap = RemoteIdentity.snapshot()
        appendTarget(vid: snap.vendorID, pid: snap.productID, model: snap.activeModel)
        if let cv = snap.configuredVendorID, let cp = snap.configuredProductID {
            appendTarget(vid: cv, pid: cp, model: RemoteRegistry.identify(vendorID: cv, productID: cp))
        }
        for hw in RemoteRegistry.knownHardwarePairs {
            appendTarget(vid: hw.vendorID, pid: hw.productID, model: hw.model)
        }

        var anyQueryOK = false
        var totalCleaned = 0
        for target in targets {
            let r = runner(["property", "--matching", target.match, "--get", "UserKeyMapping"], true)
            guard r.ok, let pairs = parseUserKeyMapping(r.output) else { continue }
            anyQueryOK = true
            let ours = oursSrcs(for: target.model)
            let residual = pairs.filter { ours.contains($0.src) }
            if residual.isEmpty { continue }
            let entries = pairs.filter { !ours.contains($0.src) }
                .map { entryJSON(src: $0.src, dst: $0.dst) }
            let ok = runner(["property", "--matching", target.match,
                             "--set", #"{"UserKeyMapping":[\#(entries.joined(separator: ","))]}"#], false).ok
            if !ok { return .cleanFailed }
            totalCleaned += residual.count
        }
        if !anyQueryOK { return .queryFailed }
        return totalCleaned > 0 ? .cleaned(totalCleaned) : .none
    }

    /// 本程序全部中转条目的完整 (src,dst) 对（含静默表；self-test 构造样本用）。
    static func expectedMappingPairs(for model: RemoteModel) -> [(src: UInt64, dst: UInt64)] {
        pairs(for: .relay, model: model)
    }

    static var expectedMappingPairs: [(src: UInt64, dst: UInt64)] {
        expectedMappingPairs(for: activeModel)
    }

    /// 在位判据（纯函数，供 self-test）：本程序每条 (src,dst) 必须唯一在位且目标正确。
    /// 同源重复条目或被第三方改到错误目标 → 不算在位（健康检查触发重装修复）。
    /// 按形态与型号校验：该形态应映射的每条唯一在位且目标正确；该形态应回原生的本程序源键不得有条目。
    static func mappingSatisfied(_ pairs: [(src: UInt64, dst: UInt64)],
                                 mode: MappingMode = .relay,
                                 model: RemoteModel = .rc003) -> Bool {
        let expected = Self.pairs(for: mode, model: model)
        for entry in expected {
            let matches = pairs.filter { $0.src == entry.src }
            guard matches.count == 1, matches[0].dst == entry.dst else { return false }
        }
        let expectedSrcs = Set(expected.map(\.src))
        for entry in Self.pairs(for: .relay, model: model) where !expectedSrcs.contains(entry.src) {
            if pairs.contains(where: { $0.src == entry.src }) { return false }
        }
        return true
    }

    /// 只读查询：本程序全部中转条目是否在位（nil = 查询/解析失败）。
    /// HealthMonitor 周期校验用，判据见 mappingSatisfied（缺失/错目标/重复即不在位）。
    static func mappingPresent(runner: HidutilRunner = KeyRemapper.defaultHidutilRunner) -> Bool? {
        hidutilLock.lock(); defer { hidutilLock.unlock() }
        let snap = modeStateLock.withLock { $0 }
        let targetMatch = installedMatching ?? matching
        let targetModel = installedMatching != nil ? installedModel : snap.model
        let expectedMode = installedMatching != nil ? installedMode : snap.mode
        let r = runner(["property", "--matching", targetMatch, "--get", "UserKeyMapping"], true)
        guard r.ok, let pairs = parseUserKeyMapping(r.output) else { return nil }
        return mappingSatisfied(pairs, mode: expectedMode, model: targetModel)
    }

    /// 恢复设备原有映射。持有快照 → 写回快照，成功后清除（防服务重启恢复过期状态）；
    /// 无快照（读取曾失败/从未安装）→ 按设备现状只剔除本程序条目，绝不写空表。
    @discardableResult
    static func uninstall(runner: HidutilRunner = KeyRemapper.defaultHidutilRunner) -> Bool {
        hidutilLock.lock(); defer { hidutilLock.unlock() }
        let snap = modeStateLock.withLock { $0 }
        let targetMatch = installedMatching ?? matching
        let targetModel = installedMatching != nil ? installedModel : snap.model
        return uninstallLocked(matching: targetMatch, model: targetModel, runner: runner)
    }
}

/// CGEventTap：捕获中转键（F13-F20/小键盘Clear），吞掉并转成 ButtonEvent。
/// 需要「辅助功能」权限。复用 HIDEngineDelegate 契约。
///
/// 失效安全（Codex 加固）：tap 被禁用（超时/用户输入）或健康检查发现失效时，
/// 先尝试重启；重启失败立即卸载 hidutil 映射——绝不允许「映射在、过滤器不在」
/// 的中转键泄漏态；tap 恢复后由健康检查自动重装映射。
final class TapEngine: @unchecked Sendable {

    weak var delegate: HIDEngineDelegate?
    /// 方向键分流的快照来源（MappingEngine）。nil 时方向键全走引擎路径（安全默认）。
    weak var router: MappingEngine?
    /// hidutil 映射在位状态回调（HealthMonitor.setMappingInstalled 接线）。
    /// tap 存活与映射在位是两个独立健康源，不再经 hidSeizeState 合并上报。
    var onMappingState: ((Bool) -> Void)?
    /// 映射形态、暂停态或活跃遥控器型号变化回调（IOHIDOnlyFilter 动态路由接线）。
    var onMappingModeChanged: ((KeyRemapper.MappingMode, Bool, RemoteModel) -> Void)?
    /// Secure Input 激活态变化回调（UI Tips 接线，仅在 .secureInputBase 实际安装提交后差量广播）。
    var onSecureInputChanged: ((Bool) -> Void)?
    /// Secure Input 对语音全链路的独立门控回调（即使 makeTap() 失败仍独立探测推送）。
    var onVoiceSecureBlockChanged: ((Bool) -> Void)?
    /// 进入 .secureInputBase 时退出非基础态回调。
    var onEnterSecureInputBase: (() -> Void)?
    /// 可注入 hidutil 执行器（生产默认系统 hidutil，单测可注入模拟表）。
    var hidutilRunner: KeyRemapper.HidutilRunner = KeyRemapper.defaultHidutilRunner
    /// 可注入 tap 构造器（nil 走真实 makeTap；单测返回 nil 模拟无辅助功能权限）。
    var tapFactory: (() -> (CFMachPort, CFRunLoopSource?)?)?
    /// 单测注入 tap 存活态（nil 读取真实 tap != nil）。
    var isTapActiveForTest: (() -> Bool)?
    /// 单测观察再协调调度次数。
    var onReconcileScheduled: ((UInt64?, Bool) -> Void)?
    /// 可选再协调调度器（nil 走生产 healthQueue.async；单测可注入以确定性推进）。
    var reconcileScheduler: ((UInt64?, Bool) -> Void)?

    var currentMappingStateEpoch: UInt64 { stateLock.withLock { $0.mappingStateEpoch } }
    var currentInstalledMode: KeyRemapper.MappingMode? { stateLock.withLock { $0.installedMode } }
    var currentInstalledDeviceIdentity: KeyRemapper.DeviceIdentity? { stateLock.withLock { $0.installedDeviceIdentity } }
    var currentPublishedSecureTip: Bool { stateLock.withLock { $0.publishedSecureTip } }
    var isSecureTimerRunning: Bool { healthQueue.sync { secureTimer != nil } }

    /// tap 与 run-loop source：生命周期操作（start/stop/暂停/重装/健康检查）全部
    /// 串行在 healthQueue 上执行（start/stop 用 sync 投递），杜绝 stop 后残留重装。
    private var tap: CFMachPort?
    private var runLoopSource: CFRunLoopSource?

    /// 按压锁存与收敛式协调器状态（严守锁序：modeTransitionLock -> stateLock -> hidutilLock）。
    private struct PressState {
        /// 当前按压走「原生改写放行」路径的方向键。
        var nativeHeld: Set<RemoteKey> = []
        /// hidutil 映射当前是否已安装（失效安全的恢复判据）。
        var mappingInstalled = false
        /// 暂停遥控位：true 期间 hidutil 映射保持在位，tap 吞掉全部中转键（遥控器完全惰性）。
        var suspended = false
        /// Secure Input 是否生效（轮询结果；期间 tap 收不到按键，映射切安全形态）。
        var secureInput = false
        /// 通用页「Secure Input 防误触保护与提示」开关；false 时退回纯原生直通（仅保语音键静默）。
        var takeoverEnabled = true
        /// 当前活跃遥控器型号（用于动态反查 F15/F16 与 IOHIDOnlyFilter 路由）。
        var model: RemoteModel = RemoteIdentity.activeModel
        /// 收敛式设备协调器代际与目标/实装状态。
        var mappingStateEpoch: UInt64 = 1
        var targetMode: KeyRemapper.MappingMode = .relay
        var targetDeviceIdentity: KeyRemapper.DeviceIdentity = .current
        var installedMode: KeyRemapper.MappingMode? = nil
        var installedDeviceIdentity: KeyRemapper.DeviceIdentity? = nil
        var publishedSecureTip = false
        var lastPublishedVoiceSecureBlock = false
    }
    private let stateLock = OSAllocatedUnfairLock(initialState: PressState())
    /// 串行化「PressState 更新 → KeyRemapper.setMode → onMappingModeChanged」的过渡锁：
    /// 严格锁序：modeTransitionLock -> stateLock -> KeyRemapper.hidutilLock -> IOHIDOnlyFilter.allowedLock。
    /// 绝不持有 hidutilLock 后反向获取 stateLock。
    private let modeTransitionLock = NSLock()

    private struct ModeTransitionResult {
        let changed: Bool
        let targetChanged: Bool
        let epoch: UInt64
        let mode: KeyRemapper.MappingMode
        let device: KeyRemapper.DeviceIdentity
        let suspended: Bool
        let secure: Bool
        let voiceSecureBlockChange: Bool?
        let enteredSecureBase: Bool
    }

    /// 在 modeTransitionLock 保护下原子更新状态、推进 mappingStateEpoch 并同步 IOHIDOnlyFilter 路由。
    private func applyModeTransition(_ mutate: (inout PressState) -> Bool) -> ModeTransitionResult {
        modeTransitionLock.lock()
        let snap: ModeTransitionResult = stateLock.withLock { st in
            let prevMode = st.targetMode
            let prevDevice = st.targetDeviceIdentity
            let didChange = mutate(&st)
            let newMode = KeyRemapper.mappingMode(secureInput: st.secureInput,
                                                  suspended: st.suspended,
                                                  takeoverEnabled: st.takeoverEnabled)
            st.targetMode = newMode
            st.model = st.targetDeviceIdentity.model
            let targetChanged = (newMode != prevMode) || (st.targetDeviceIdentity != prevDevice)
            if targetChanged {
                st.mappingStateEpoch &+= 1
            }
            let nextVoiceBlock = st.secureInput && st.takeoverEnabled
            let voiceBlockChange: Bool?
            if nextVoiceBlock != st.lastPublishedVoiceSecureBlock {
                st.lastPublishedVoiceSecureBlock = nextVoiceBlock
                voiceBlockChange = nextVoiceBlock
            } else {
                voiceBlockChange = nil
            }
            let enteredSecureBase = (newMode == .secureInputBase && prevMode != .secureInputBase)
            return ModeTransitionResult(
                changed: didChange || targetChanged,
                targetChanged: targetChanged,
                epoch: st.mappingStateEpoch,
                mode: newMode,
                device: st.targetDeviceIdentity,
                suspended: st.suspended,
                secure: st.secureInput,
                voiceSecureBlockChange: voiceBlockChange,
                enteredSecureBase: enteredSecureBase
            )
        }
        if snap.changed {
            _ = KeyRemapper.setMode(snap.mode)
            _ = KeyRemapper.setModel(snap.device.model)
            onMappingModeChanged?(snap.mode, snap.suspended, snap.device.model)
        }
        modeTransitionLock.unlock()

        if let voiceBlock = snap.voiceSecureBlockChange {
            onVoiceSecureBlockChanged?(voiceBlock)
        }
        if snap.enteredSecureBase {
            router?.exitNonBaseModes(reason: "进入安全输入保护态")
            onEnterSecureInputBase?()
        }
        return snap
    }

    private func scheduleReconcile(expectedEpoch: UInt64?, forceReinstall: Bool) {
        onReconcileScheduled?(expectedEpoch, forceReinstall)
        if let custom = reconcileScheduler {
            custom(expectedEpoch, forceReinstall)
            return
        }
        healthQueue.async { [weak self] in
            self?.reconcileMappingOnHealthQueue(expectedEpoch: expectedEpoch, forceReinstall: forceReinstall)
        }
    }

    /// 更新协调器目标设备（推进 mappingStateEpoch，但不直接调度写入，供 switchRemoteDevice 与确定性单测共用）。
    @discardableResult
    func setTargetDeviceForReconcile(_ device: KeyRemapper.DeviceIdentity) -> UInt64 {
        let res = applyModeTransition { st in
            guard st.targetDeviceIdentity != device else { return false }
            st.targetDeviceIdentity = device
            st.model = device.model
            return true
        }
        return res.epoch
    }

    /// 收敛式串行设备协调器（在 healthQueue 上执行）：
    /// Step 1 写前代际校验（先于 forceReinstall） → Step 2 锁外执行不可变目标写入 → Step 3 严格三分支互斥收口。
    func reconcileMappingOnHealthQueue(expectedEpoch: UInt64?, forceReinstall: Bool) {
        let tapActive = isTapActiveForTest?() ?? (tap != nil)
        enum PreCheck {
            case stale
            case noTap
            case alreadyConverged
            case write(epoch: UInt64, mode: KeyRemapper.MappingMode, device: KeyRemapper.DeviceIdentity)
        }
        let pre: PreCheck = stateLock.withLock { st in
            // 写前代际校验必须先于 forceReinstall 与任何 hidutil 写入，确保过期任务对任何设备零写入。
            if let expectedEpoch, expectedEpoch != st.mappingStateEpoch {
                return .stale
            }
            guard tapActive else {
                return .noTap
            }
            if !forceReinstall,
               st.mappingInstalled,
               st.installedMode == st.targetMode,
               st.installedDeviceIdentity == st.targetDeviceIdentity {
                return .alreadyConverged
            }
            return .write(epoch: st.mappingStateEpoch, mode: st.targetMode, device: st.targetDeviceIdentity)
        }

        switch pre {
        case .stale, .alreadyConverged:
            return
        case .noTap:
            commitUninstallAndRevokeTipLocked()
            return
        case .write(let epoch, let mode, let device):
            // Step 2：释放 stateLock 后执行不可变目标安装（hidutilLock 内先恢复旧设备 savedForeign 再切换）
            let result = KeyRemapper.install(mode: mode, device: device, runner: hidutilRunner)

            // Step 3：严格三分支互斥收口
            enum PostDecision {
                case epochDrifted(revokeTip: Bool)
                case sameEpochFailed(revokeTip: Bool)
                case sameEpochSucceeded(tipDelta: Bool?)
            }
            let decision: PostDecision = stateLock.withLock { st in
                if epoch != st.mappingStateEpoch {
                    // 分支 1：写入期间目标再变 → 清缓存、按需撤回提示并立即再调度一次收敛至最新目标
                    st.installedMode = nil
                    st.installedDeviceIdentity = nil
                    st.mappingInstalled = false
                    let revoke = st.publishedSecureTip
                    if revoke { st.publishedSecureTip = false }
                    return .epochDrifted(revokeTip: revoke)
                }
                if !result.installedOK
                    || result.actualMode != st.targetMode
                    || result.actualDevice != st.targetDeviceIdentity {
                    // 分支 2：同代际安装或旧设备恢复失败 → 保留 KeyRemapper 内旧设备 savedForeign 与所有权，
                    // 清本侧缓存并撤回提示，绝不立即再调度（交由既有 30s HealthMonitor 周期重试防自旋）。
                    st.installedMode = nil
                    st.installedDeviceIdentity = nil
                    st.mappingInstalled = false
                    let revoke = st.publishedSecureTip
                    if revoke { st.publishedSecureTip = false }
                    return .sameEpochFailed(revokeTip: revoke)
                }
                // 分支 3：同代际写入成功且实装目标完全一致 → 提交并按 .secureInputBase 差量广播安全提示
                st.installedMode = result.actualMode
                st.installedDeviceIdentity = result.actualDevice
                st.mappingInstalled = true
                let desiredTip = (result.actualMode == .secureInputBase)
                let tipDelta: Bool?
                if st.publishedSecureTip != desiredTip {
                    st.publishedSecureTip = desiredTip
                    tipDelta = desiredTip
                } else {
                    tipDelta = nil
                }
                return .sameEpochSucceeded(tipDelta: tipDelta)
            }

            switch decision {
            case .epochDrifted(let revokeTip):
                onMappingState?(false)
                if revokeTip { onSecureInputChanged?(false) }
                scheduleReconcile(expectedEpoch: nil, forceReinstall: false)
            case .sameEpochFailed(let revokeTip):
                onMappingState?(false)
                if revokeTip { onSecureInputChanged?(false) }
            case .sameEpochSucceeded(let tipDelta):
                onMappingState?(true)
                if let tipDelta { onSecureInputChanged?(tipDelta) }
            }
        }
    }

    /// 统一卸载/停止收尾（healthCheck / recoverDisabledTap 被迫卸载或 stop()）：
    /// 同步清空 installedMode / installedDeviceIdentity / mappingInstalled 并立刻撤回 publishedSecureTip。
    func commitUninstallAndRevokeTipLocked(skipHidutilUninstall: Bool = false) {
        if !skipHidutilUninstall {
            _ = KeyRemapper.uninstall(runner: hidutilRunner)
        }
        let revokeTip = stateLock.withLock { st -> Bool in
            st.installedMode = nil
            st.installedDeviceIdentity = nil
            st.mappingInstalled = false
            let wasTip = st.publishedSecureTip
            st.publishedSecureTip = false
            return wasTip
        }
        if revokeTip {
            onSecureInputChanged?(false)
        }
        onMappingState?(false)
    }

    /// 热更新 Secure Input 防误触保护偏好：若当前正处于 Secure Input，即时经协调器切换映射形态与提示。
    func setSecureInputTakeoverEnabled(_ enabled: Bool) {
        let res = applyModeTransition { st in
            guard st.takeoverEnabled != enabled else { return false }
            st.takeoverEnabled = enabled
            return true
        }
        guard res.changed else { return }
        guard res.targetChanged else { return }
        scheduleReconcile(expectedEpoch: res.epoch, forceReinstall: false)
    }

    /// 切换活跃遥控器型号并同步 TapEngine / KeyRemapper / IOHIDOnlyFilter。
    func setActiveModel(_ model: RemoteModel) {
        _ = applyModeTransition { st in
            guard st.model != model || st.targetDeviceIdentity.model != model else { return false }
            st.model = model
            st.targetDeviceIdentity = KeyRemapper.DeviceIdentity(
                model: model,
                vendorID: st.targetDeviceIdentity.vendorID,
                productID: st.targetDeviceIdentity.productID
            )
            return true
        }
    }

    /// 检测到设备接入/切换：更新目标设备与代际，在 healthQueue 上串行协调卸载旧设备快照并安装新设备双页映射。
    func switchRemoteDevice(_ detected: DetectedRemote, reason: String = "设备自动识别") {
        let targetDevice = KeyRemapper.DeviceIdentity(detected: detected)
        let epoch = setTargetDeviceForReconcile(targetDevice)
        healthQueue.async { [weak self] in
            guard let self else { return }
            self.resetPressState()
            let tapActive = self.isTapActiveForTest?() ?? (self.tap != nil)
            if !tapActive {
                RemoteIdentity.activateDetected(detected)
                _ = KeyRemapper.setModel(detected.model)
                return
            }
            self.reconcileMappingOnHealthQueue(expectedEpoch: epoch, forceReinstall: false)
            let ok = self.stateLock.withLock { $0.mappingInstalled }
            self.delegate?.hidLog(ok ? "hidutil 已切换并安装 \(detected.model.modelCode) 双页映射（\(reason)）"
                                     : "hidutil 切换 \(detected.model.modelCode) 映射失败（\(reason)）")
        }
    }

    /// TAP 就绪/重建时在 healthQueue 上统一探测 Secure Input、同步目标态、强制协调安装映射并启动轮询。
    private func syncSecureStateOnTapReadyLocked() -> (installed: Bool, secureTip: Bool) {
        let secure = secureInputProbe()
        _ = applyModeTransition { st in
            st.secureInput = secure
            st.targetDeviceIdentity = KeyRemapper.DeviceIdentity.current
            return true
        }
        reconcileMappingOnHealthQueue(expectedEpoch: nil, forceReinstall: true)
        startHealthTimerOnce()
        startSecureTimerOnce()
        return stateLock.withLock { ($0.mappingInstalled, $0.publishedSecureTip) }
    }

    /// 低频健康检查：tap 可能被系统静默禁用（辅助功能撤权等），每 30s 校验一次。
    private var healthTimer: DispatchSourceTimer?
    private let healthQueue = DispatchQueue(label: "com.agentcontroller.taphealth")
    /// Secure Input 轮询（250ms，healthQueue 上执行）。系统没有进入/退出通知，只能轮询；
    /// IsSecureEventInputEnabled 是本地查询，开销可忽略。
    private var secureTimer: DispatchSourceTimer?
    static let secureInputPollMs = 250
    /// 连续确认次数防抖：进入 Secure Input 需连续 2 次轮询命中（约 500ms），过滤浏览器自动填充瞬时闪入；
    /// 退出 Secure Input 零延迟立即生效。
    private static let secureEntryDebounceRequired = 2
    private var securePositiveStreak = 0
    /// 可注入的探针（self-test 用；默认读系统全局 Secure Input 状态）。
    var secureInputProbe: () -> Bool = { TapEngine.systemSecureInputActive() }

    /// Secure Input 权威判定纯函数（供运行时与自测复用）：
    /// 1) 全局 IsSecureEventInputEnabled() 为假时恒返回 false（杜绝陈旧 kCGSSessionSecureInputPID 导致卡死）；
    /// 2) 持有者为系统认证/锁屏守护进程时放行（loginwindow 仅在真正锁屏时放行，避免解锁后残留）；
    /// 3) 持有者 PID 已知且存在前台 App 时，仅当持有者属于当前前台 App（自身或子/父同族进程）才判定激活，
    ///    切换焦点或切换前台 App 到其他进程时立即退出。
    static func evaluateSecureInput(isEnabled: Bool,
                                    ownerPID: pid_t?,
                                    ownerProcessName: String?,
                                    frontmostPID: pid_t?,
                                    ownerBelongsToFrontmost: Bool,
                                    screenLocked: Bool) -> Bool {
        guard isEnabled else { return false }
        if let name = ownerProcessName?.trimmingCharacters(in: .whitespacesAndNewlines).lowercased(),
           !name.isEmpty {
            let systemAuthNames: Set<String> = [
                "securityagent",
                "localauthenticationuiagent",
                "coreservicesuiagent",
                "usernotificationcenter",
                "screensaverengine",
                "authorizationhost",
            ]
            if systemAuthNames.contains(name) { return true }
            if name == "loginwindow" { return screenLocked }
        }
        if let ownerPID, ownerPID > 0, let frontmostPID, frontmostPID > 0 {
            return ownerPID == frontmostPID || ownerBelongsToFrontmost
        }
        return true
    }

    private static func parentPID(of pid: pid_t) -> pid_t? {
        guard pid > 1 else { return nil }
        var info = proc_bsdinfo()
        let size = Int32(MemoryLayout<proc_bsdinfo>.stride)
        let res = proc_pidinfo(pid, PROC_PIDTBSDINFO, 0, &info, size)
        guard res == size else { return nil }
        let ppid = pid_t(info.pbi_ppid)
        return ppid > 0 && ppid != pid ? ppid : nil
    }

    private static func processName(of pid: pid_t) -> String? {
        guard pid > 0 else { return nil }
        if let app = NSRunningApplication(processIdentifier: pid) {
            if let exec = app.executableURL?.lastPathComponent, !exec.isEmpty { return exec }
            if let loc = app.localizedName, !loc.isEmpty { return loc }
        }
        var buf = [CChar](repeating: 0, count: 256)
        let len = proc_name(pid, &buf, UInt32(buf.count))
        guard len > 0 else { return nil }
        return String(decoding: buf.prefix(Int(len)).map { UInt8(bitPattern: $0) }, as: UTF8.self)
    }

    private static func isProcessFamilyRelated(_ ownerPID: pid_t, frontmostPID: pid_t) -> Bool {
        if ownerPID == frontmostPID { return true }
        // 向上追溯 owner 的父链（如 Terminal -> zsh -> sudo、Chrome -> Helper）
        var cur: pid_t? = ownerPID
        for _ in 0..<10 {
            guard let p = cur, let parent = parentPID(of: p) else { break }
            if parent == frontmostPID { return true }
            cur = parent
        }
        // 反向检查 frontmost 是否为 owner 的子进程
        cur = frontmostPID
        for _ in 0..<6 {
            guard let p = cur, let parent = parentPID(of: p) else { break }
            if parent == ownerPID { return true }
            cur = parent
        }
        // 同 bundle ID 的辅助进程（如浏览器/Electron Helper）
        if let ownerBundle = NSRunningApplication(processIdentifier: ownerPID)?.bundleIdentifier,
           let frontBundle = NSRunningApplication(processIdentifier: frontmostPID)?.bundleIdentifier,
           !ownerBundle.isEmpty,
           ownerBundle == frontBundle || ownerBundle.hasPrefix(frontBundle + ".") {
            return true
        }
        return false
    }

    /// 系统全局 Secure Input 是否激活（校验全局开关、持有者 PID 与前台应用归属，防止后台泄露或误入卡死）。
    static func systemSecureInputActive() -> Bool {
        let enabled = IsSecureEventInputEnabled()
        guard enabled else { return false }
        let dict = CGSessionCopyCurrentDictionary() as? [String: Any]
        let rawPID = (dict?["kCGSSessionSecureInputPID"] as? NSNumber)?.int32Value ?? 0
        let ownerPID: pid_t? = rawPID > 0 ? pid_t(rawPID) : nil
        let screenLocked = (dict?["CGSSessionScreenIsLocked"] as? Bool) ?? false
        let ownerName = ownerPID.flatMap { processName(of: $0) }
        let frontPID = NSWorkspace.shared.frontmostApplication?.processIdentifier
        let related: Bool = {
            guard let ownerPID, let frontPID else { return false }
            return isProcessFamilyRelated(ownerPID, frontmostPID: frontPID)
        }()
        return evaluateSecureInput(
            isEnabled: enabled,
            ownerPID: ownerPID,
            ownerProcessName: ownerName,
            frontmostPID: frontPID,
            ownerBelongsToFrontmost: related,
            screenLocked: screenLocked
        )
    }

    init(delegate: HIDEngineDelegate?) {
        self.delegate = delegate
    }

    /// 创建 CGEventTap + run-loop source（不做任何生命周期赋值，供 start/健康检查/
    /// 重装复用）。失败（通常是辅助功能权限缺失）返回 nil。
    private func makeTap() -> (CFMachPort, CFRunLoopSource?)? {
        let mask: CGEventMask = (1 << CGEventType.keyDown.rawValue)
                              | (1 << CGEventType.keyUp.rawValue)
                              | (1 << CGEventType.tapDisabledByTimeout.rawValue)
                              | (1 << CGEventType.tapDisabledByUserInput.rawValue)
        let selfPtr = Unmanaged.passUnretained(self).toOpaque()
        guard let tap = CGEvent.tapCreate(
            tap: .cghidEventTap, place: .headInsertEventTap, options: .defaultTap,
            eventsOfInterest: mask,
            callback: { _, type, ev, userInfo in
                let me = Unmanaged<TapEngine>.fromOpaque(userInfo!).takeUnretainedValue()
                return me.handle(type: type, event: ev)
            },
            userInfo: selfPtr) else { return nil }
        let rls = CFMachPortCreateRunLoopSource(kCFAllocatorDefault, tap, 0)
        CFRunLoopAddSource(CFRunLoopGetMain(), rls, .commonModes)
        CGEvent.tapEnable(tap: tap, enable: true)
        return (tap, rls)
    }

    func start() {
        let created = tapFactory != nil ? tapFactory!() : makeTap()
        guard let (tap, rls) = created else {
            delegate?.hidLog("TAP 创建失败（需辅助功能权限），清理可能残留的 hidutil 映射并启动独立 Secure Input 探测")
            // 即使无 tap 绝不安装 hidutil 且 publishedSecureTip 保持 false，仍须在 healthQueue.sync 内执行
            // 初次 Secure Input 探测、驱动语音全链路门控并启动 250ms 轮询。
            healthQueue.sync {
                _ = KeyRemapper.uninstall(runner: hidutilRunner)
                let secure = secureInputProbe()
                _ = applyModeTransition { st in
                    st.secureInput = secure
                    return true
                }
                commitUninstallAndRevokeTipLocked(skipHidutilUninstall: true)
                startHealthTimerOnce()
                startSecureTimerOnce()
            }
            delegate?.hidSeizeState(false)
            return
        }
        let startResult: (installed: Bool, secureTip: Bool) = healthQueue.sync {
            self.tap = tap
            self.runLoopSource = rls
            // 启动时就处于 Secure Input（如锁屏/密码框聚焦中启动）：直接装安全形态，不留中转窗口
            return syncSecureStateOnTapReadyLocked()
        }
        delegate?.hidSeizeState(true)
        delegate?.hidLog(startResult.installed ? "TAP 就绪，hidutil 中转映射已安装"
                                               : "TAP 就绪，但 hidutil 映射安装失败（中转键位不生效）")
    }

    func stop() {
        let clearVoiceBlock: Bool = healthQueue.sync {
            healthTimer?.cancel()
            healthTimer = nil
            secureTimer?.cancel()
            secureTimer = nil
            if let tap {
                CGEvent.tapEnable(tap: tap, enable: false)
                CFMachPortInvalidate(tap)
            }
            if let runLoopSource {
                CFRunLoopRemoveSource(CFRunLoopGetMain(), runLoopSource, .commonModes)
            }
            tap = nil
            runLoopSource = nil
            commitUninstallAndRevokeTipLocked()
            releaseNativeHeld()
            modeTransitionLock.lock()
            let (hadVoiceBlock, currentModel) = stateLock.withLock { st -> (Bool, RemoteModel) in
                let prevVoice = st.lastPublishedVoiceSecureBlock
                let m = st.model
                let takeover = st.takeoverEnabled
                let nextEpoch = st.mappingStateEpoch &+ 1
                st = PressState()
                st.model = m
                st.takeoverEnabled = takeover
                st.mappingStateEpoch = nextEpoch
                return (prevVoice, m)
            }
            KeyRemapper.setMode(.relay)
            onMappingModeChanged?(.relay, false, currentModel)
            modeTransitionLock.unlock()
            return hadVoiceBlock
        }
        if clearVoiceBlock { onVoiceSecureBlockChanged?(false) }
    }

    /// 「tap 恢复后是否允许自动重装映射」的纯判据（healthCheck 用，self-test 直接测）：
    /// tap 不在或映射已在位不装。暂停期间同样要装：映射是吞掉遥控键的前提。
    static func shouldAutoReinstall(tapEnabled: Bool, mappingInstalled: Bool) -> Bool {
        tapEnabled && !mappingInstalled
    }

    /// 暂停态 tap 判据（纯函数，self-test 直接测）：暂停期间所有中转键（= 只可能来自遥控器，
    /// 真键盘不经 hidutil 重映射）一律吞弃，不改写放行、不上报引擎；非中转键（真键盘）照常放行。
    static func swallowWhileSuspended(keycode: Int64, suspended: Bool, model: RemoteModel = .rc003) -> Bool {
        suspended && KeyRemapper.keycodeMap(for: model)[keycode] != nil
    }

    enum RelayEventVerdict: Equatable {
        case passThrough
        case swallow
        case intercept(RemoteKey)
    }

    static func shouldPassThrough(userData: Int64) -> Bool {
        userData == SyntheticEventMarker.tag
    }

    static func classifyRelayEvent(keycode: Int64,
                                   userData: Int64,
                                   suspended: Bool,
                                   model: RemoteModel = .rc003) -> RelayEventVerdict {
        if shouldPassThrough(userData: userData) { return .passThrough }
        guard let key = KeyRemapper.keycodeMap(for: model)[keycode] else { return .passThrough }
        if suspended { return .swallow }
        return .intercept(key)
    }

    /// 暂停/恢复遥控（MappingEngine.onSuspendChanged 接线）：
    /// 暂停=hidutil 映射保持在位（若不在位则补装），tap 吞掉全部中转键——遥控器完全惰性。
    /// 不能卸载映射：卸载后遥控键以原生 HID 键（方向/回车/Home/音量/F5…）直通系统，暂停形同虚设。
    /// 恢复=映射在位即直接生效。串行在 healthQueue 上执行，与健康检查天然互斥。
    func setSuspended(_ suspended: Bool) {
        let res = applyModeTransition { st in
            guard st.suspended != suspended else { return false }
            st.suspended = suspended
            return true
        }
        guard res.changed else { return }
        healthQueue.async { [weak self] in
            guard let self else { return }
            if suspended {
                // 已原生放行、仍按住的方向键补发 keyUp，防止系统卡键
                self.releaseNativeHeld()
            }
            let tapActive = self.isTapActiveForTest?() ?? (self.tap != nil)
            if tapActive {
                self.reconcileMappingOnHealthQueue(expectedEpoch: res.epoch, forceReinstall: false)
            }
            let ok = self.stateLock.withLock { $0.mappingInstalled }
            self.delegate?.hidLog(suspended
                ? "遥控已暂停：遥控按键全部吞弃（hidutil 映射\(ok ? "在位" : "未在位")）"
                : "遥控已恢复")
        }
    }

    /// 幂等重装 hidutil 映射（蓝牙重连 / 系统唤醒 / 健康检查 / 手动体检修复统一传 forceReinstall: true 穿透缓存）。
    func reinstallMapping(reason: String, forceReinstall: Bool = true) {
        healthQueue.async { [weak self] in
            guard let self else { return }
            let tapActive = self.isTapActiveForTest?() ?? (self.tap != nil)
            if !tapActive {
                let created = self.tapFactory != nil ? self.tapFactory!() : self.makeTap()
                guard let (tap, rls) = created else {
                    self.delegate?.hidLog("映射重装失败：TAP 重建失败（\(reason)），请检查辅助功能权限或重新打开 App")
                    return
                }
                self.tap = tap
                self.runLoopSource = rls
                self.resetPressState()
                self.router?.resetInputState(reason: "重装映射时重建 TAP")
                let sync = self.syncSecureStateOnTapReadyLocked()
                self.delegate?.hidSeizeState(true)
                self.delegate?.hidLog("TAP 已重建（\(reason)），hidutil 映射\(sync.installed ? "已重装" : "安装失败")")
                return
            }
            self.reconcileMappingOnHealthQueue(expectedEpoch: nil, forceReinstall: forceReinstall)
            let ok = self.stateLock.withLock { $0.mappingInstalled }
            self.delegate?.hidLog(ok ? "hidutil 映射已重装（\(reason)）"
                                     : "hidutil 映射重装失败（\(reason)）")
        }
    }

    /// 清空按压锁存（原生按住方向）。设备移除、系统睡眠、tap 失效恢复时调用。
    /// 已透传给系统的「原生改写放行」方向键此刻可能仍处于按下态——为每个补发原生 keyUp，
    /// 否则系统会永久卡住方向键（tap 失效/暂停发生在按住期间的场景）。
    func resetPressState() {
        releaseNativeHeld()
    }

    /// 方向键按压路径判定与 nativeHeld 锁存纯逻辑（TapEngine.handle 与 self-test 共用，常规切窗/切层零卡键）。
    static func resolveDirectionPress(key: RemoteKey,
                                      isDown: Bool,
                                      isRepeat: Bool,
                                      route: TapRoute,
                                      nativeHeld: inout Set<RemoteKey>) -> KeyRemapper.DirectionVerdict? {
        guard let arrow = KeyRemapper.nativeArrowKeycode[key] else { return nil }
        if isDown, !isRepeat {
            let verdict = KeyRemapper.directionVerdict(key: key, isRepeat: false, route: route)!
            if case .rewrite = verdict {
                nativeHeld.insert(key)
            } else {
                nativeHeld.remove(key)
            }
            return verdict
        }
        let wasNative = nativeHeld.contains(key)
        if !isDown {
            nativeHeld.remove(key)
        }
        return wasNative ? .rewrite(arrow) : (isRepeat ? .drop : .engine)
    }

    /// 锁内取出 nativeHeld 快照并清空，锁外为每个键合成原生 keyUp。
    private func releaseNativeHeld() {
        let held = stateLock.withLock { st -> Set<RemoteKey> in
            let h = st.nativeHeld
            st.nativeHeld.removeAll()
            return h
        }
        guard !held.isEmpty else { return }
        let src = CGEventSource(stateID: .hidSystemState)
        for key in held {
            guard let code = KeyRemapper.nativeArrowKeycode[key],
                  let ev = CGEvent(keyboardEventSource: src, virtualKey: CGKeyCode(code),
                                   keyDown: false) else { continue }
            SyntheticEventMarker.mark(ev)
            ev.post(tap: .cghidEventTap)
        }
        delegate?.hidLog("已为按住中的原生方向键补发 keyUp：\(held.map(\.rawValue).joined(separator: ","))")
    }

    // MARK: - Secure Input

    private func startSecureTimerOnce() {
        guard secureTimer == nil else { return }
        let t = DispatchSource.makeTimerSource(queue: healthQueue)
        let ms = Self.secureInputPollMs
        t.schedule(deadline: .now() + .milliseconds(ms), repeating: .milliseconds(ms), leeway: .milliseconds(50))
        t.setEventHandler { [weak self] in self?.pollSecureInput() }
        t.resume()
        secureTimer = t
    }

    /// 轮询一次 Secure Input（healthQueue 上）：
    /// 进入需连续命中 2 次（防浏览器自动填充瞬时误入）；退出零延迟立即生效。
    private func pollSecureInput() {
        let probed = secureInputProbe()
        if probed {
            securePositiveStreak += 1
            let alreadySecure = stateLock.withLock { $0.secureInput }
            if alreadySecure || securePositiveStreak >= Self.secureEntryDebounceRequired {
                applySecureInput(true)
            }
        } else {
            securePositiveStreak = 0
            applySecureInput(false)
        }
    }

    /// 前台 App 切换、焦点变更或解锁屏幕时即时重验 Secure Input（若已非安全输入则立即退出，并延迟复查两次兜底）。
    func refreshSecureInputNow() {
        let check: () -> Void = { [weak self] in
            guard let self else { return }
            let probed = self.secureInputProbe()
            if !probed {
                self.securePositiveStreak = 0
                self.applySecureInput(false)
            }
        }
        healthQueue.async(execute: check)
        healthQueue.asyncAfter(deadline: .now() + .milliseconds(150), execute: check)
        healthQueue.asyncAfter(deadline: .now() + .milliseconds(400), execute: check)
    }

    /// Secure Input 状态迁移（healthQueue 上执行，与暂停/健康检查/stop 串行）。
    /// 进入：映射切安全形态；已原生放行仍按住的方向键补 keyUp，进入 .secureInputBase 同步退出非基础态。
    /// 退出：切回中转表，引擎输入态复位（期间的按压引擎全没见过）。
    /// 仅当协调器实际安装提交 .secureInputBase 时由协调器差量广播 onSecureInputChanged(true)。
    func applySecureInput(_ secure: Bool) {
        let res = applyModeTransition { st in
            guard st.secureInput != secure else { return false }
            st.secureInput = secure
            return true
        }
        guard res.changed else { return }
        resetPressState()
        if !res.enteredSecureBase {
            router?.resetInputState(reason: secure ? "进入 Secure Input" : "退出 Secure Input")
        }
        let tapActive = isTapActiveForTest?() ?? (tap != nil)
        guard tapActive else {
            delegate?.hidLog(secure ? "Secure Input 开启（无活动 TAP，已通过独立通道同步语音门控）"
                                    : "Secure Input 结束（无活动 TAP）")
            return
        }
        reconcileMappingOnHealthQueue(expectedEpoch: res.epoch, forceReinstall: false)
        let ok = stateLock.withLock { $0.mappingInstalled }
        if secure {
            let msg: String
            switch res.mode {
            case .secureInputPaused:      msg = "Secure Input 开启：遥控键全部静默（已暂停）"
            case .secureInputPassthrough: msg = "Secure Input 开启：防误触保护已关闭，仅保语音键静默其余原生直通"
            default:                      msg = "Secure Input 开启：方向/OK/音量回原生，其余功能键与语音已暂停"
            }
            delegate?.hidLog(ok ? msg : "Secure Input 开启，但切换安全映射失败")
        } else {
            delegate?.hidLog(ok ? "Secure Input 结束：已恢复中转映射" : "Secure Input 结束，但恢复中转映射失败")
        }
    }

    /// self-test 钩子：读当前有效 Secure Input 保护提示状态（仅在 .secureInputBase 实际安装提交后为真）。
    var isSecureInputActive: Bool { stateLock.withLock { $0.publishedSecureTip } }

    // MARK: - 失效安全

    /// 幂等：已有定时器时不重复创建（tap 创建失败分支与成功分支都会调用它，
    /// 必须在 healthQueue 上执行才安全）。
    private func startHealthTimerOnce() {
        guard healthTimer == nil else { return }
        let t = DispatchSource.makeTimerSource(queue: healthQueue)
        t.schedule(deadline: .now() + 30, repeating: 30)
        t.setEventHandler { [weak self] in self?.healthCheck() }
        t.resume()
        healthTimer = t
    }

    private func healthCheck() {
        guard let tap else {
            let created = tapFactory != nil ? tapFactory!() : makeTap()
            guard let (newTap, rls) = created else {
                delegate?.hidLog("健康检查：TAP 重建失败，30s 后重试")
                return
            }
            self.tap = newTap
            self.runLoopSource = rls
            resetPressState()
            router?.resetInputState(reason: "健康检查重建 TAP")
            let sync = syncSecureStateOnTapReadyLocked()
            delegate?.hidSeizeState(true)
            delegate?.hidLog(sync.installed ? "健康检查：TAP 已重建，hidutil 映射已重装"
                                            : "健康检查：TAP 已重建，但 hidutil 映射安装失败")
            return
        }
        let installed = stateLock.withLock { $0.mappingInstalled }
        if CGEvent.tapIsEnabled(tap: tap) {
            // tap 健康。若此前因失效或安装失败未在位，自动穿透协调重装。
            if Self.shouldAutoReinstall(tapEnabled: true, mappingInstalled: installed) {
                reconcileMappingOnHealthQueue(expectedEpoch: nil, forceReinstall: true)
                if stateLock.withLock({ $0.mappingInstalled }) {
                    delegate?.hidLog("健康检查：TAP 已恢复，hidutil 映射已重装")
                }
            }
            return
        }
        delegate?.hidLog("健康检查：TAP 已失效，尝试恢复")
        CGEvent.tapEnable(tap: tap, enable: true)
        if CGEvent.tapIsEnabled(tap: tap) {
            delegate?.hidLog("健康检查：TAP 已重新启用")
            resetPressState()
            router?.resetInputState(reason: "健康检查恢复 tap")
            delegate?.hidSeizeState(true)   // 失效期间上报过 false，恢复必须对称上报
        } else if installed {
            commitUninstallAndRevokeTipLocked()
            resetPressState()
            router?.resetInputState(reason: "tap 失效")
            delegate?.hidLog("健康检查：TAP 无法恢复，已卸载 hidutil 映射防止中转键泄漏（恢复后自动重装）")
            delegate?.hidSeizeState(false)
        }
    }

    /// tap 被系统禁用（超时/用户输入）后的恢复：重启成功则复位输入状态
    /// （禁用期间可能丢 keyUp）；失败立即卸载映射并清空安装缓存与安全提示。在 healthQueue 上执行。
    private func recoverDisabledTap(_ reason: String) {
        guard let tap else { return }
        CGEvent.tapEnable(tap: tap, enable: true)
        if CGEvent.tapIsEnabled(tap: tap) {
            delegate?.hidLog("TAP 被禁用（\(reason)），已重新启用")
            resetPressState()
            router?.resetInputState(reason: "tap 重启")
            delegate?.hidSeizeState(true)
        } else {
            delegate?.hidLog("TAP 被禁用（\(reason)）且重启失败，卸载 hidutil 映射防止中转键泄漏")
            commitUninstallAndRevokeTipLocked()
            resetPressState()
            router?.resetInputState(reason: "tap 失效")
            delegate?.hidSeizeState(false)
        }
    }

    // MARK: - 事件回调

    private func handle(type: CGEventType, event: CGEvent) -> Unmanaged<CGEvent>? {
        if type == .tapDisabledByTimeout || type == .tapDisabledByUserInput {
            let reason = type == .tapDisabledByTimeout ? "超时" : "用户输入"
            healthQueue.async { [weak self] in self?.recoverDisabledTap(reason) }
            return Unmanaged.passUnretained(event)
        }
        let keycode = event.getIntegerValueField(.keyboardEventKeycode)
        let userData = event.getIntegerValueField(.eventSourceUserData)
        let (suspended, activeModel, wasSecure) = stateLock.withLock { ($0.suspended, $0.model, $0.secureInput) }
        // 若 CGEventTap 收到真实键盘事件（非本进程自签合成），证明系统并未屏蔽事件监听；
        // 立刻触发一次 Secure Input 复核，及时退出粘滞的安全输入状态。
        if wasSecure && !Self.shouldPassThrough(userData: userData) {
            healthQueue.async { [weak self] in
                guard let self else { return }
                self.securePositiveStreak = 0
                if !self.secureInputProbe() {
                    self.applySecureInput(false)
                }
            }
        }
        let key: RemoteKey
        switch Self.classifyRelayEvent(keycode: keycode, userData: userData,
                                       suspended: suspended, model: activeModel) {
        case .passThrough:
            return Unmanaged.passUnretained(event) // 自签合成事件或非中转键，原样放行
        case .swallow:
            return nil // 暂停遥控：中转键一律吞弃（真键盘与本进程合成事件不受影响）
        case .intercept(let matched):
            key = matched
        }
        let isRepeat = event.getIntegerValueField(.keyboardEventAutorepeat) != 0

        // 方向键三态分流：纯原生场景就地改写 keycode 放行（保住系统 autorepeat 与零延迟）。
        // 分流只在首次 keyDown 时决定（层/纯原生判定读 MappingEngine 快照）；
        // autorepeat 与 keyUp 跟随该次按压记录的路径，避免按压中途层变化导致
        // 原生 down 配不上 up（系统卡住方向键）或引擎收到孤儿 up。
        if KeyRemapper.nativeArrowKeycode[key] != nil {
            let verdict: KeyRemapper.DirectionVerdict = stateLock.withLock { st in
                var route = router?.tapRoute ?? TapRoute()
                route.mouseCapture = MouseMode.shared.isActive
                return Self.resolveDirectionPress(
                    key: key,
                    isDown: type == .keyDown,
                    isRepeat: isRepeat,
                    route: route,
                    nativeHeld: &st.nativeHeld
                )!
            }
            switch verdict {
            case .rewrite(let a):
                event.setIntegerValueField(.keyboardEventKeycode, value: a)
                return Unmanaged.passUnretained(event)
            case .drop:
                return nil
            case .engine:
                // 落到下方吞掉上报
                break
            }
        } else if isRepeat {
            // 非方向中转键的 autorepeat 也吞弃：重复 keyDown 会不断重置
            // MappingEngine 的 hold 定时器，长按（如 ok→瞬时层）永远触发不了。
            return nil
        }
        // 吞掉中转键并上报（注意：外接键盘的真 F13-F20/小键盘Clear 也会被吞——Mac 键盘几乎没有这些键，可接受）
        delegate?.hidButton(ButtonEvent(key: key, isDown: type == .keyDown,
                                        timeNs: DispatchTime.now().uptimeNanoseconds))
        return nil
    }
}
