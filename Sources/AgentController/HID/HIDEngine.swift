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

    private let stateLock = NSLock()
    private var activeModel: RemoteModel = RemoteIdentity.activeModel
    private var usageOverrides: [String: String]?
    /// 当前活跃的已通过门控的 HID 设备集合（同一物理遥控器可能暴露多个 HID collection，仅全部移除后才报断开）。
    private var activeDevices: Set<ObjectIdentifier> = []

    /// 设备接入（带识别结果）/ 兼容无参接入 / 设备移除通知。
    /// 回调线程 = manager 调度的 runloop 线程。
    var onDeviceDetected: ((DetectedRemote) -> Void)?
    var onDeviceMatched: (() -> Void)?
    var onDeviceRemoved: (() -> Void)?

    init(delegate: HIDEngineDelegate?) {
        self.delegate = delegate
    }

    func setActiveModel(_ model: RemoteModel) {
        stateLock.lock()
        activeModel = model
        stateLock.unlock()
    }

    func setUsageOverrides(_ overrides: [String: String]?) {
        stateLock.lock()
        usageOverrides = overrides
        stateLock.unlock()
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
        guard let mgr = manager else { return }
        IOHIDManagerUnscheduleFromRunLoop(mgr, CFRunLoopGetMain(), CFRunLoopMode.commonModes.rawValue)
        IOHIDManagerClose(mgr, IOOptionBits(kIOHIDOptionsTypeNone))
        manager = nil
        stateLock.lock()
        activeDevices.removeAll()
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

    private func handleInputValue(_ value: IOHIDValue) {
        let element = IOHIDValueGetElement(value)
        let device = IOHIDElementGetDevice(element)
        guard Self.isAcceptedDevice(device).accepted else { return }

        let usagePage = IOHIDElementGetUsagePage(element)
        guard usagePage == Self.keyboardUsagePage || usagePage == Self.consumerUsagePage else { return }

        let usage = IOHIDElementGetUsage(element)
        // 探针噪声：usage=0xFFFFFFFF(-1) 的元素直接丢弃。
        guard usage != Self.noiseUsage else { return }

        let isDown = IOHIDValueGetIntegerValue(value) != 0

        let (model, overrides): (RemoteModel, [String: String]?) = {
            stateLock.lock()
            defer { stateLock.unlock() }
            return (activeModel, usageOverrides)
        }()

        guard let key = Self.translate(usagePage: usagePage, usage: usage, model: model, overrides: overrides) else {
            delegate?.hidLog(String(format: "HID: 未知 usage 0x%02X:0x%04X (down=%@)", usagePage, usage, isDown ? "1" : "0"))
            return
        }

        let event = ButtonEvent(key: key, isDown: isDown, timeNs: DispatchTime.now().uptimeNanoseconds)
        delegate?.hidButton(event)
    }

    private func handleDeviceMatched(_ device: IOHIDDevice) {
        let check = Self.isAcceptedDevice(device)
        guard check.accepted else { return }
        let model = RemoteRegistry.identify(vendorID: check.vid, productID: check.pid, productName: check.name)
        stateLock.lock()
        activeDevices.insert(ObjectIdentifier(device))
        activeModel = model
        stateLock.unlock()
        let detected = DetectedRemote(model: model, vendorID: check.vid, productID: check.pid, productName: check.name)
        delegate?.hidLog(String(format: "HID: 设备接入 %@ (0x%04X:0x%04X, %@)",
                                model.modelCode, check.vid, check.pid, check.name ?? "未命名"))
        onDeviceDetected?(detected)
        onDeviceMatched?()
    }

    private func handleDeviceRemoved(_ device: IOHIDDevice) {
        guard Self.isAcceptedDevice(device).accepted else { return }
        let allRemoved: Bool = {
            stateLock.lock()
            defer { stateLock.unlock() }
            activeDevices.remove(ObjectIdentifier(device))
            return activeDevices.isEmpty
        }()
        if allRemoved {
            delegate?.hidLog("HID: 全部已接入遥控器设备已移除")
            onDeviceRemoved?()
        }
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
