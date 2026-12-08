import Foundation
import CoreAudio

/// CoreAudio 音频设备快照（纯值类型，供精准 UID/名称路由与离线单测复用）。
struct CoreAudioDeviceInfo: Equatable, Sendable {
    let id: AudioObjectID
    let uid: String
    let name: String
    let hasInput: Bool
    let hasOutput: Bool
}

/// AudioBridge 的输出设备绑定目标。
/// 除显式调试模式 `.systemDefault` 外，目标缺失一律禁止回退至系统默认扬声器。
enum AudioOutputTarget: Equatable, Sendable {
    case deviceUID(String)
    case deviceNamePrefix(String)
    case systemDefault

    /// 将配置项或 CLI `--output` 规范化为精确目标：
    /// nil / "BlackHole" / "BlackHole 2ch" / "BlackHole2ch_UID" 统一绑定 BlackHole2ch_UID；
    /// 显式空串 "" 表示系统默认（仅调试 CLI）；其余按前缀匹配自定义声卡。
    static func forConfiguredName(_ name: String?) -> AudioOutputTarget {
        guard let raw = name else {
            return .deviceUID(CoreAudioDevices.blackHole2chUID)
        }
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.isEmpty {
            return .systemDefault
        }
        let lower = trimmed.lowercased()
        if lower == "blackhole" || lower == "blackhole 2ch" || lower == CoreAudioDevices.blackHole2chUID.lowercased() {
            return .deviceUID(CoreAudioDevices.blackHole2chUID)
        }
        return .deviceNamePrefix(trimmed)
    }
}

/// CoreAudio 设备枚举与精确 UID 查找工具（AudioBridge / DefaultInput / BlackHoleManager 共用）。
enum CoreAudioDevices {
    static let blackHole2chUID = "BlackHole2ch_UID"

    static func allDeviceIDs() -> [AudioObjectID] {
        var address = AudioObjectPropertyAddress(
            mSelector: kAudioHardwarePropertyDevices,
            mScope: kAudioObjectPropertyScopeGlobal,
            mElement: kAudioObjectPropertyElementMain
        )
        var dataSize: UInt32 = 0
        var status = AudioObjectGetPropertyDataSize(
            AudioObjectID(kAudioObjectSystemObject), &address, 0, nil, &dataSize
        )
        guard status == noErr, dataSize > 0 else { return [] }

        let count = Int(dataSize) / MemoryLayout<AudioObjectID>.size
        var ids = [AudioObjectID](repeating: 0, count: count)
        status = AudioObjectGetPropertyData(
            AudioObjectID(kAudioObjectSystemObject), &address, 0, nil, &dataSize, &ids
        )
        guard status == noErr else { return [] }
        return ids
    }

    static func hasStreams(_ deviceID: AudioObjectID, scope: AudioObjectPropertyScope) -> Bool {
        var address = AudioObjectPropertyAddress(
            mSelector: kAudioDevicePropertyStreamConfiguration,
            mScope: scope,
            mElement: kAudioObjectPropertyElementMain
        )
        var dataSize: UInt32 = 0
        guard AudioObjectGetPropertyDataSize(deviceID, &address, 0, nil, &dataSize) == noErr,
              dataSize > 0 else { return false }

        let bufferList = UnsafeMutablePointer<AudioBufferList>.allocate(
            capacity: Int(dataSize) / MemoryLayout<AudioBufferList>.stride + 1
        )
        defer { bufferList.deallocate() }
        guard AudioObjectGetPropertyData(deviceID, &address, 0, nil, &dataSize, bufferList) == noErr
        else { return false }

        let buffers = UnsafeMutableAudioBufferListPointer(bufferList)
        var channels: UInt32 = 0
        for buffer in buffers { channels += buffer.mNumberChannels }
        return channels > 0
    }

    static func hasOutputStreams(_ deviceID: AudioObjectID) -> Bool {
        hasStreams(deviceID, scope: kAudioDevicePropertyScopeOutput)
    }

    static func hasInputStreams(_ deviceID: AudioObjectID) -> Bool {
        hasStreams(deviceID, scope: kAudioDevicePropertyScopeInput)
    }

    private static func stringProperty(_ selector: AudioObjectPropertySelector,
                                       of deviceID: AudioObjectID) -> String? {
        var address = AudioObjectPropertyAddress(
            mSelector: selector,
            mScope: kAudioObjectPropertyScopeGlobal,
            mElement: kAudioObjectPropertyElementMain
        )
        var value: Unmanaged<CFString>?
        var dataSize = UInt32(MemoryLayout<Unmanaged<CFString>?>.size)
        let status = withUnsafeMutablePointer(to: &value) { ptr -> OSStatus in
            AudioObjectGetPropertyData(deviceID, &address, 0, nil, &dataSize, ptr)
        }
        guard status == noErr, let cf = value?.takeRetainedValue() else { return nil }
        return cf as String
    }

    static func name(of deviceID: AudioObjectID) -> String? {
        stringProperty(kAudioObjectPropertyName, of: deviceID)
    }

    static func deviceUID(of deviceID: AudioObjectID) -> String? {
        stringProperty(kAudioDevicePropertyDeviceUID, of: deviceID)
    }

    static func allDevices() -> [CoreAudioDeviceInfo] {
        allDeviceIDs().map { id in
            CoreAudioDeviceInfo(
                id: id,
                uid: deviceUID(of: id) ?? "",
                name: name(of: id) ?? "",
                hasInput: hasInputStreams(id),
                hasOutput: hasOutputStreams(id)
            )
        }
    }

    static func outputDeviceNames(in devices: [CoreAudioDeviceInfo]? = nil) -> [String] {
        (devices ?? allDevices())
            .filter { $0.hasOutput && !$0.name.isEmpty }
            .map(\.name)
    }

    /// 按目标精确查找有输出流的设备（UID 精确匹配，严禁跨声卡串档或回退默认扬声器）。
    static func resolveOutputDevice(target: AudioOutputTarget, in devices: [CoreAudioDeviceInfo]) -> AudioObjectID? {
        switch target {
        case .deviceUID(let uid):
            return devices.first { $0.hasOutput && $0.uid == uid }?.id
        case .deviceNamePrefix(let prefix):
            return devices.first { $0.hasOutput && $0.name.hasPrefix(prefix) }?.id
        case .systemDefault:
            return nil
        }
    }

    /// 按精确 UID（优先）或自定义设备名前缀查找有输入流的设备。
    /// 传入 uid 且无 fallbackNamePrefix 时严格按 UID 匹配，绝不误中同名前缀设备（如 BlackHole 16ch）。
    static func resolveInputDevice(uid: String?,
                                   fallbackNamePrefix: String?,
                                   in devices: [CoreAudioDeviceInfo]) -> AudioObjectID? {
        if let uid, !uid.isEmpty {
            if let exact = devices.first(where: { $0.hasInput && $0.uid == uid })?.id {
                return exact
            }
            if fallbackNamePrefix == nil { return nil }
        }
        if let prefix = fallbackNamePrefix, !prefix.isEmpty {
            return devices.first { $0.hasInput && $0.name.hasPrefix(prefix) }?.id
        }
        return nil
    }

    static func findOutputDevice(target: AudioOutputTarget) -> AudioObjectID? {
        resolveOutputDevice(target: target, in: allDevices())
    }

    static func findInputDevice(uid: String? = blackHole2chUID, fallbackNamePrefix: String? = nil) -> AudioObjectID? {
        resolveInputDevice(uid: uid, fallbackNamePrefix: fallbackNamePrefix, in: allDevices())
    }

    static func hasDevice(uid: String,
                          requireInput: Bool = true,
                          requireOutput: Bool = true,
                          in devices: [CoreAudioDeviceInfo]? = nil) -> Bool {
        (devices ?? allDevices()).contains { dev in
            dev.uid == uid
                && (!requireInput || dev.hasInput)
                && (!requireOutput || dev.hasOutput)
        }
    }

    static func selfCheck(into ctx: TestContext) {
        let speaker = CoreAudioDeviceInfo(id: 10, uid: "BuiltInSpeakerDevice", name: "MacBook Pro Speakers", hasInput: false, hasOutput: true)
        let bh16 = CoreAudioDeviceInfo(id: 16, uid: "BlackHole16ch_UID", name: "BlackHole 16ch", hasInput: true, hasOutput: true)
        let bh2 = CoreAudioDeviceInfo(id: 2, uid: "BlackHole2ch_UID", name: "BlackHole 2ch", hasInput: true, hasOutput: true)
        let mixed = [speaker, bh16, bh2]

        let outByDefault = resolveOutputDevice(target: .forConfiguredName(nil), in: mixed)
        let outByPrefixName = resolveOutputDevice(target: .forConfiguredName("BlackHole"), in: mixed)
        let inByUID = resolveInputDevice(uid: blackHole2chUID, fallbackNamePrefix: nil, in: mixed)
        let only16 = [speaker, bh16]
        let missing2chOut = resolveOutputDevice(target: .deviceUID(blackHole2chUID), in: only16)
        let missing2chIn = resolveInputDevice(uid: blackHole2chUID, fallbackNamePrefix: nil, in: only16)

        ctx.expect(outByDefault == 2 && outByPrefixName == 2 && inByUID == 2
                   && missing2chOut == nil && missing2chIn == nil,
                   "系统并存 BlackHole 16ch 与 2ch 时精确命中 2ch",
                   detail: "outDef=\(String(describing: outByDefault)) outName=\(String(describing: outByPrefixName)) inUID=\(String(describing: inByUID)) missOut=\(String(describing: missing2chOut)) missIn=\(String(describing: missing2chIn))")
    }
}
