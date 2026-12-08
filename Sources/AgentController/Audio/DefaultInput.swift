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

    /// 语音开始：默认输入切到指定 UID/前缀设备，记住原设备。已切过则幂等。
    static func engage(uid: String? = CoreAudioDevices.blackHole2chUID,
                       fallbackNamePrefix: String? = nil) -> Bool {
        stateLock.lock()
        defer { stateLock.unlock() }
        guard let target = findInputDevice(uid: uid, fallbackNamePrefix: fallbackNamePrefix) else { return false }
        let cur = currentDefault()
        if cur == target { return true }
        guard setDefault(target) else { return false }
        if savedDevice == nil { savedDevice = cur }
        return true
    }

    /// 兼容配置字符串入口：BlackHole / BlackHole 2ch 统一按精确 BlackHole2ch_UID 匹配。
    static func engage(deviceName: String?) -> Bool {
        switch AudioOutputTarget.forConfiguredName(deviceName) {
        case .deviceUID(let uid):
            return engage(uid: uid, fallbackNamePrefix: nil)
        case .deviceNamePrefix(let prefix):
            return engage(uid: nil, fallbackNamePrefix: prefix)
        case .systemDefault:
            return false
        }
    }

    /// 语音结束：还原原默认输入。
    static func restore() {
        stateLock.lock()
        defer { stateLock.unlock() }
        if let dev = savedDevice { _ = setDefault(dev) }
        savedDevice = nil
    }
}
