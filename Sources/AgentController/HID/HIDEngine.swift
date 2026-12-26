import Foundation
import IOKit.hid

/// M2/Subproject #2 多遥控器双页（0x07 Keyboard + 0x0C Consumer）HID 按键引擎。
///
/// 通过 `IOHIDManagerSetDeviceMatchingMultiple` 匹配全部支持型号与用户配置设备，
/// 并在设备接入与输入回调双重经过 `RemoteRegistry.acceptsHIDDevice` 安全门控，
/// 杜绝误捕获普通蓝牙/USB 键盘。打开策略保持 `kIOHIDOptionsTypeNone` 监听模式。
final class HIDEngine: @unchecked Sendable {

    private static let keyboardUsagePage: UInt32 = 0x07
    private static let consumerUsagePage: UInt32 = 0x0C
    /// 探针发现的噪声元素 usage（-1），需忽略。
    private static let noiseUsage: UInt32 = 0xFFFFFFFF

    private weak var delegate: HIDEngineDelegate?
    private var manager: IOHIDManager?

    private struct DeviceEntry {
        let token: UInt64
        var model: RemoteModel
        let vendorID: Int
        let productID: Int
    }

    private struct ActiveHIDKey: Hashable {
        let deviceToken: UInt64
        let usagePage: UInt32
        let usage: UInt32
    }

    private let stateLock = NSLock()
    private var activeModel: RemoteModel = RemoteIdentity.activeModel
    private var usageOverrides: [String: String]?
    /// 单调递增设备实例令牌与按设备映射表（保留各设备自身机型，仅全部移除后才触发全局 onDeviceRemoved）。
    private var nextDeviceToken: UInt64 = 0
    private var activeDevices: [ObjectIdentifier: DeviceEntry] = [:]
    /// 按 (deviceToken, usagePage, usage) 锁存首次按下翻译后的逻辑键：重复 keyDown 复用不可覆盖，松手优先消费。
    private var activePressedKeys: [ActiveHIDKey: RemoteKey] = [:]

    /// 设备接入（带识别结果）/ 兼容无参接入 / 单设备实例移除 / 全部设备移除通知。
    /// 回调线程 = manager 调度的 runloop 线程。
    var onDeviceDetected: ((DetectedRemote) -> Void)?
    var onDeviceMatched: (() -> Void)?
    var onDeviceInstanceRemoved: ((UInt64) -> Void)?
    var onDeviceRemoved: (() -> Void)?

    var activeDeviceCount: Int {
        stateLock.lock(); defer { stateLock.unlock() }
        return activeDevices.count
    }

    var activePressedKeyCount: Int {
        stateLock.lock(); defer { stateLock.unlock() }
        return activePressedKeys.count
    }

    init(delegate: HIDEngineDelegate?) {
        self.delegate = delegate
    }

    func setActiveModel(_ model: RemoteModel) {
        stateLock.lock()
        activeModel = model
        stateLock.unlock()
    }

    /// 仅更新匹配指定 (vendorID, productID) 的设备机型（如 BLE DIS 融合升级），不覆盖其他已接入设备自身机型。
    func updateDeviceModel(_ model: RemoteModel, vendorID: Int, productID: Int) {
        stateLock.lock()
        activeModel = model
        for (id, var entry) in activeDevices where entry.vendorID == vendorID && entry.productID == productID {
            entry.model = model
            activeDevices[id] = entry
        }
        stateLock.unlock()
    }

    func setUsageOverrides(_ overrides: [String: String]?) {
        stateLock.lock()
        usageOverrides = overrides
        stateLock.unlock()
    }

    /// 离线自测驱动：模拟 HID 设备接入（与 handleDeviceMatched 共用按设备登记与令牌分配路径）。
    @discardableResult
    func simulateDeviceMatched(deviceKey: ObjectIdentifier,
                               model: RemoteModel,
                               vendorID: Int = 0,
                               productID: Int = 0,
                               productName: String? = nil) -> UInt64 {
        registerMatchedDevice(deviceKey: deviceKey,
                              model: model,
                              vendorID: vendorID,
                              productID: productID,
                              productName: productName)
    }

    /// 离线自测驱动：模拟 HID 按键输入（与 handleInputValue 共用首次按下不可变锁存与 sourceDeviceID 分配）。
    func simulateInput(deviceKey: ObjectIdentifier,
                       fallbackModel: RemoteModel? = nil,
                       usagePage: UInt32,
                       usage: UInt32,
                       isDown: Bool,
                       timeNs: UInt64 = DispatchTime.now().uptimeNanoseconds) {
        let model = fallbackModel ?? stateLock.withLock { activeModel }
        processInput(deviceKey: deviceKey,
                     fallbackModel: model,
                     vendorID: 0,
                     productID: 0,
                     usagePage: usagePage,
                     usage: usage,
                     isDown: isDown,
                     timeNs: timeNs)
    }

    /// 离线自测驱动：模拟单设备移除（先按设备令牌清理锁存并回调 onDeviceInstanceRemoved，全部移除后回调 onDeviceRemoved）。
    func simulateDeviceRemoved(deviceKey: ObjectIdentifier) {
        processDeviceRemoved(deviceKey: deviceKey)
    }

    // MARK: - 生命周期

    func start() {
        guard manager == nil else { return }

        let mgr = IOHIDManagerCreate(kCFAllocatorDefault, IOOptionBits(kIOHIDOptionsTypeNone))
        self.manager = mgr

        let criteria = RemoteRegistry.hidMatchingCriteria(
            configuredVendorID: RemoteIdentity.configuredVendorID,
            configuredProductID: RemoteIdentity.configuredProductID
        )
        IOHIDManagerSetDeviceMatchingMultiple(mgr, criteria as CFArray)

        // self 以 unretained opaque 指针传进 C 回调；HIDEngine 生命周期覆盖 manager。
        let ctx = Unmanaged.passUnretained(self).toOpaque()
        IOHIDManagerRegisterInputValueCallback(mgr, HIDEngine.inputValueCallback, ctx)
        IOHIDManagerRegisterDeviceMatchingCallback(mgr, HIDEngine.deviceMatchedCallback, ctx)
        IOHIDManagerRegisterDeviceRemovalCallback(mgr, HIDEngine.deviceRemovedCallback, ctx)

        // .commonModes：GUI 模式下主 runloop 常处于事件追踪等非 default 模式
        // （拖动窗口/菜单打开时），default 模式会饿死 IOHID 回调——用 common modes 保回调不断流。
        IOHIDManagerScheduleWithRunLoop(mgr, CFRunLoopGetMain(), CFRunLoopMode.commonModes.rawValue)

        // 只走监听模式，绝不 seize——失败后 Close 重开会让 manager 收不到任何事件。
        let ret = IOHIDManagerOpen(mgr, IOOptionBits(kIOHIDOptionsTypeNone))
        if ret == kIOReturnSuccess {
            delegate?.hidLog("HID: 多设备双页监听模式已打开")
        } else {
            delegate?.hidLog(String(format: "HID: 打开失败 0x%08X（需要输入监控权限？）", ret))
        }
        delegate?.hidSeizeState(false)
    }

    func stop() {
        if let mgr = manager {
            IOHIDManagerUnscheduleFromRunLoop(mgr, CFRunLoopGetMain(), CFRunLoopMode.commonModes.rawValue)
            IOHIDManagerClose(mgr, IOOptionBits(kIOHIDOptionsTypeNone))
            manager = nil
        }
        stateLock.lock()
        activeDevices.removeAll()
        activePressedKeys.removeAll()
        stateLock.unlock()
    }

    // MARK: - 双页翻译纯函数

    /// 双页（0x07 Keyboard + 0x0C Consumer）纯函数按键翻译，供回调与自测复用。
    static func translate(usagePage: UInt32,
                          usage: UInt32,
                          model: RemoteModel,
                          overrides: [String: String]? = nil) -> RemoteKey? {
        guard usagePage == keyboardUsagePage || usagePage == consumerUsagePage else { return nil }
        guard usage != noiseUsage else { return nil }
        let lookup = RemoteRegistry.usageLookup(for: model, overrides: overrides)
        return lookup[HIDUsage(page: usagePage, usage: usage)]
    }

    // MARK: - 事件处理（回调线程）

    private static func readDeviceInfo(_ device: IOHIDDevice) -> (vendorID: Int, productID: Int, productName: String?) {
        let vid = (IOHIDDeviceGetProperty(device, kIOHIDVendorIDKey as CFString) as? NSNumber)?.intValue ?? 0
        let pid = (IOHIDDeviceGetProperty(device, kIOHIDProductIDKey as CFString) as? NSNumber)?.intValue ?? 0
        let name = IOHIDDeviceGetProperty(device, kIOHIDProductKey as CFString) as? String
        return (vid, pid, name)
    }

    private static func isAcceptedDevice(_ device: IOHIDDevice) -> (accepted: Bool, vid: Int, pid: Int, name: String?) {
        let info = readDeviceInfo(device)
        let ok = RemoteRegistry.acceptsHIDDevice(
            vendorID: info.vendorID,
            productID: info.productID,
            productName: info.productName,
            configuredVendorID: RemoteIdentity.configuredVendorID,
            configuredProductID: RemoteIdentity.configuredProductID
        )
        return (ok, info.vendorID, info.productID, info.productName)
    }

    private func ensureDeviceEntryLocked(id: ObjectIdentifier,
                                         fallbackModel: RemoteModel,
                                         vendorID: Int,
                                         productID: Int) -> DeviceEntry {
        if let existing = activeDevices[id] {
            return existing
        }
        nextDeviceToken &+= 1
        let entry = DeviceEntry(token: nextDeviceToken, model: fallbackModel, vendorID: vendorID, productID: productID)
        activeDevices[id] = entry
        return entry
    }

    @discardableResult
    private func registerMatchedDevice(deviceKey: ObjectIdentifier,
                                       model: RemoteModel,
                                       vendorID: Int,
                                       productID: Int,
                                       productName: String?) -> UInt64 {
        let token: UInt64 = stateLock.withLock {
            if var existing = activeDevices[deviceKey] {
                existing.model = model
                activeDevices[deviceKey] = existing
                activeModel = model
                return existing.token
            }
            nextDeviceToken &+= 1
            let entry = DeviceEntry(token: nextDeviceToken, model: model, vendorID: vendorID, productID: productID)
            activeDevices[deviceKey] = entry
            activeModel = model
            return entry.token
        }
        let detected = DetectedRemote(model: model, vendorID: vendorID, productID: productID, productName: productName)
        delegate?.hidLog(String(format: "HID: 设备接入 %@ (0x%04X:0x%04X, %@, token=%llu)",
                                model.modelCode, vendorID, productID, productName ?? "未命名", token))
        onDeviceDetected?(detected)
        onDeviceMatched?()
        return token
    }

    private func processInput(deviceKey: ObjectIdentifier,
                              fallbackModel: RemoteModel,
                              vendorID: Int,
                              productID: Int,
                              usagePage: UInt32,
                              usage: UInt32,
                              isDown: Bool,
                              timeNs: UInt64) {
        guard usagePage == Self.keyboardUsagePage || usagePage == Self.consumerUsagePage else { return }
        // 探针噪声：usage=0xFFFFFFFF(-1) 的元素直接丢弃。
        guard usage != Self.noiseUsage else { return }

        let event: ButtonEvent? = stateLock.withLock {
            let entry = ensureDeviceEntryLocked(id: deviceKey,
                                                fallbackModel: fallbackModel,
                                                vendorID: vendorID,
                                                productID: productID)
            let activeKey = ActiveHIDKey(deviceToken: entry.token, usagePage: usagePage, usage: usage)
            let resolvedKey: RemoteKey?
            if isDown {
                // 首次按下不可变锁存：若已存在锁存（重复 keyDown），直接复用原逻辑键严禁重新翻译覆盖。
                if let latched = activePressedKeys[activeKey] {
                    resolvedKey = latched
                } else if let translated = Self.translate(usagePage: usagePage, usage: usage, model: entry.model, overrides: usageOverrides) {
                    activePressedKeys[activeKey] = translated
                    resolvedKey = translated
                } else {
                    resolvedKey = nil
                }
            } else {
                // 松手优先消费首次按下锁存，再兜底按来源设备自身机型翻译，防跨机型接入/热改覆盖丢 keyUp。
                if let latched = activePressedKeys.removeValue(forKey: activeKey) {
                    resolvedKey = latched
                } else {
                    resolvedKey = Self.translate(usagePage: usagePage, usage: usage, model: entry.model, overrides: usageOverrides)
                }
            }
            guard let key = resolvedKey else { return nil }
            return ButtonEvent(key: key, isDown: isDown, timeNs: timeNs, sourceDeviceID: entry.token)
        }

        guard let event else {
            delegate?.hidLog(String(format: "HID: 未知 usage 0x%02X:0x%04X (down=%@)", usagePage, usage, isDown ? "1" : "0"))
            return
        }
        delegate?.hidButton(event)
    }

    private func processDeviceRemoved(deviceKey: ObjectIdentifier) {
        let (removedToken, allRemoved): (UInt64?, Bool) = stateLock.withLock {
            let entry = activeDevices.removeValue(forKey: deviceKey)
            if let tok = entry?.token {
                activePressedKeys = activePressedKeys.filter { $0.key.deviceToken != tok }
            }
            return (entry?.token, activeDevices.isEmpty)
        }
        if let removedToken {
            onDeviceInstanceRemoved?(removedToken)
        }
        if allRemoved {
            delegate?.hidLog("HID: 全部已接入遥控器设备已移除")
            onDeviceRemoved?()
        }
    }

    private func handleInputValue(_ value: IOHIDValue) {
        let element = IOHIDValueGetElement(value)
        let device = IOHIDElementGetDevice(element)
        let check = Self.isAcceptedDevice(device)
        guard check.accepted else { return }

        let usagePage = IOHIDElementGetUsagePage(element)
        let usage = IOHIDElementGetUsage(element)
        let isDown = IOHIDValueGetIntegerValue(value) != 0
        let fallbackModel = RemoteRegistry.identify(vendorID: check.vid, productID: check.pid, productName: check.name)
        processInput(deviceKey: ObjectIdentifier(device),
                     fallbackModel: fallbackModel,
                     vendorID: check.vid,
                     productID: check.pid,
                     usagePage: usagePage,
                     usage: usage,
                     isDown: isDown,
                     timeNs: DispatchTime.now().uptimeNanoseconds)
    }

    private func handleDeviceMatched(_ device: IOHIDDevice) {
        let check = Self.isAcceptedDevice(device)
        guard check.accepted else { return }
        let model = RemoteRegistry.identify(vendorID: check.vid, productID: check.pid, productName: check.name)
        _ = registerMatchedDevice(deviceKey: ObjectIdentifier(device),
                                  model: model,
                                  vendorID: check.vid,
                                  productID: check.pid,
                                  productName: check.name)
    }

    private func handleDeviceRemoved(_ device: IOHIDDevice) {
        guard Self.isAcceptedDevice(device).accepted else { return }
        processDeviceRemoved(deviceKey: ObjectIdentifier(device))
    }

    // MARK: - C 回调蹦床（无捕获，可转 @convention(c) 指针）

    private static let inputValueCallback: IOHIDValueCallback = { context, _, _, value in
        guard let context else { return }
        let engine = Unmanaged<HIDEngine>.fromOpaque(context).takeUnretainedValue()
        engine.handleInputValue(value)
    }

    private static let deviceMatchedCallback: IOHIDDeviceCallback = { context, _, _, device in
        guard let context else { return }
        let engine = Unmanaged<HIDEngine>.fromOpaque(context).takeUnretainedValue()
        engine.handleDeviceMatched(device)
    }

    private static let deviceRemovedCallback: IOHIDDeviceCallback = { context, _, _, device in
        guard let context else { return }
        let engine = Unmanaged<HIDEngine>.fromOpaque(context).takeUnretainedValue()
        engine.handleDeviceRemoved(device)
    }
}
