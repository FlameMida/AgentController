import Foundation
import CoreAudio

/// 语音会话期间把系统默认输入设备切到 BlackHole 2ch（精确匹配 BlackHole2ch_UID），结束后还原。
/// 这样跟随系统默认麦克风的语音工具（Chatterfly、豆包输入法、网易叭哥说等）无需手动切麦。
enum DefaultInput {

    private static var savedDevice: AudioDeviceID?
    /// 正常会话在 ATVV 队列操作；退出/模式切换时可能与延迟恢复 work 交错。
    /// 锁住 engage/restore 的完整读改写，保证重复恢复幂等且无静态变量数据竞争。
    private static let stateLock = NSLock()

    private static func address(_ selector: AudioObjectPropertySelector) -> AudioObjectPropertyAddress {
        AudioObjectPropertyAddress(mSelector: selector,
                                   mScope: kAudioObjectPropertyScopeGlobal,
                                   mElement: kAudioObjectPropertyElementMain)
    }

    static func currentDefault() -> AudioDeviceID? {
        var addr = address(kAudioHardwarePropertyDefaultInputDevice)
        var dev = AudioDeviceID(0)
        var size = UInt32(MemoryLayout<AudioDeviceID>.size)
        let st = AudioObjectGetPropertyData(AudioObjectID(kAudioObjectSystemObject), &addr, 0, nil, &size, &dev)
        return st == noErr && dev != 0 ? dev : nil
    }

    static func setDefault(_ dev: AudioDeviceID) -> Bool {
        var addr = address(kAudioHardwarePropertyDefaultInputDevice)
        var d = dev
        return AudioObjectSetPropertyData(AudioObjectID(kAudioObjectSystemObject), &addr, 0, nil,
                                          UInt32(MemoryLayout<AudioDeviceID>.size), &d) == noErr
    }

    /// 按精确 UID（优先）或自定义前缀查找有输入流的设备。
    static func findInputDevice(uid: String? = CoreAudioDevices.blackHole2chUID,
                                fallbackNamePrefix: String? = nil) -> AudioDeviceID? {
        CoreAudioDevices.findInputDevice(uid: uid, fallbackNamePrefix: fallbackNamePrefix)
    }

    enum EngageResult: Equatable, Sendable {
        case alreadyTarget
        case switched(previous: AudioDeviceID?)
        case failed
    }

    /// 语音开始：默认输入切到指定 UID/前缀设备，记住原设备。已切过则幂等。
    /// 当外接蓝牙耳机（如 AirPods）刚接管系统输入时，CoreAudio 首次切麦偶发滞后，
    /// 这里验证 currentDefault() == target 并在必要时短重试，同时记录真实原设备以便结束后还原。
    static func engageDetailed(uid: String? = CoreAudioDevices.blackHole2chUID,
                               fallbackNamePrefix: String? = nil) -> EngageResult {
        stateLock.lock()
        defer { stateLock.unlock() }
        guard let target = findInputDevice(uid: uid, fallbackNamePrefix: fallbackNamePrefix) else { return .failed }
        let cur = currentDefault()
        if cur == target { return .alreadyTarget }
        var switchedOK = false
        for attempt in 0..<3 {
            if setDefault(target), currentDefault() == target {
                switchedOK = true
                break
            }
            if attempt < 2 { usleep(25_000) }
        }
        guard switchedOK else { return .failed }
        // cur 已确认 != target（例如 AirPods 或内置麦克风），刷新 savedDevice 避免残留旧设备 ID。
        if let cur {
            savedDevice = cur
        }
        return .switched(previous: cur)
    }

    static func engage(uid: String? = CoreAudioDevices.blackHole2chUID,
                       fallbackNamePrefix: String? = nil) -> Bool {
        engageDetailed(uid: uid, fallbackNamePrefix: fallbackNamePrefix) != .failed
    }

    /// 兼容配置字符串入口：BlackHole / BlackHole 2ch 统一按精确 BlackHole2ch_UID 匹配。
    static func engageDetailed(deviceName: String?) -> EngageResult {
        switch AudioOutputTarget.forConfiguredName(deviceName) {
        case .deviceUID(let uid):
            return engageDetailed(uid: uid, fallbackNamePrefix: nil)
        case .deviceNamePrefix(let prefix):
            return engageDetailed(uid: nil, fallbackNamePrefix: prefix)
        case .systemDefault:
            return .failed
        }
    }

    static func engage(deviceName: String?) -> Bool {
        engageDetailed(deviceName: deviceName) != .failed
    }

    /// 语音结束：还原原默认输入（先核验原设备仍在系统列表中，避免蓝牙耳机断开后无效切换）。
    static func restore() {
        stateLock.lock()
        defer { stateLock.unlock() }
        if let dev = savedDevice, CoreAudioDevices.allDeviceIDs().contains(dev) {
            _ = setDefault(dev)
        }
        savedDevice = nil
    }
}
