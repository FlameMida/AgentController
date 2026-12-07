import Foundation
import IOKit.hid

/// 64 位 HID Usage 坐标（page + usage），供双页 0x07/0x0C 映射与自定义覆盖复用。
struct HIDUsage: Hashable, Codable, Sendable {
    let page: UInt32
    let usage: UInt32

    /// hidutil UserKeyMapping 使用的 64 位键值：(page << 32) | usage。
    var hidutilValue: UInt64 {
        (UInt64(page) << 32) | UInt64(usage)
    }

    var formatted: String {
        String(format: "0x%02X:0x%04X", page, usage)
    }

    /// 解析 `"0x0C:0x0196"` 格式（要求 0x 十六进制前缀、正值且不超过 16 位）；非法格式返回 nil。
    static func parse(_ text: String) -> HIDUsage? {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        let parts = trimmed.split(separator: ":", omittingEmptySubsequences: false)
        guard parts.count == 2 else { return nil }
        guard let page = parseHex16(parts[0]), let usage = parseHex16(parts[1]),
              page > 0, usage > 0 else {
            return nil
        }
        return HIDUsage(page: page, usage: usage)
    }

    private static func parseHex16(_ raw: Substring) -> UInt32? {
        let s = raw.trimmingCharacters(in: .whitespaces)
        guard s.count >= 3, s.hasPrefix("0x") || s.hasPrefix("0X") else { return nil }
        let hex = s.dropFirst(2)
        guard !hex.isEmpty, let val = UInt32(hex, radix: 16), val <= 0xFFFF else { return nil }
        return val
    }
}

/// 五态蓝牙遥控器型号枚举（四款真实硬件型号 + 通用 HID 兜底）。
enum RemoteModel: String, CaseIterable, Codable, Sendable {
    case rc003
    case rc001
    case g9n9n
    case gy3le
    case generic

    var modelCode: String {
        switch self {
        case .rc003:   return "RC003-MS"
        case .rc001:   return "RC001-MS"
        case .g9n9n:   return "G9N9N"
        case .gy3le:   return "GY3LE"
        case .generic: return "Generic"
        }
    }

    var displayName: String {
        switch self {
        case .rc003:   return "小米蓝牙遥控器 2 Pro"
        case .rc001:   return "小米蓝牙遥控器 2"
        case .g9n9n:   return "Chromecast Voice Remote"
        case .gy3le:   return "Google TV Streamer Remote"
        case .generic: return "通用蓝牙遥控器"
        }
    }

    var shortName: String {
        switch self {
        case .rc003:   return "小米遥控器 2 Pro"
        case .rc001:   return "小米遥控器 2"
        case .g9n9n:   return "Chromecast 遥控器"
        case .gy3le:   return "TV Streamer 遥控器"
        case .generic: return "通用遥控器"
        }
    }

    var supportedKeys: [RemoteKey] {
        switch self {
        case .rc003, .rc001, .generic:
            return RemoteKey.xiaomi13Keys
        case .g9n9n:
            return [
                .up, .down, .left, .right, .ok,
                .back, .voice, .home, .mute,
                .youtube, .netflix, .power, .inputSource,
                .volUp, .volDown,
            ]
        case .gy3le:
            return [
                .up, .down, .left, .right, .ok,
                .back, .home, .voice, .volUp, .volDown,
                .mute, .youtube, .netflix, .power, .star,
            ]
        }
    }

    var hasSideVolume: Bool {
        self == .g9n9n
    }

    var isGoogleFamily: Bool {
        self == .g9n9n || self == .gy3le
    }

    var artworkDirectory: String? {
        switch self {
        case .rc003:   return "rc003-xiaomi-2-pro"
        case .rc001:   return "rc001-xiaomi-2"
        case .g9n9n:   return "g9n9n-chromecast"
        case .gy3le:   return "gy3le-google-streamer"
        case .generic: return nil
        }
    }

    var usdzFileName: String? {
        switch self {
        case .rc003:   return "rc003.usdz"
        case .rc001:   return "rc001.usdz"
        case .g9n9n:   return "g9n9n.usdz"
        case .gy3le:   return "gy3le.usdz"
        case .generic: return nil
        }
    }

    var manifestKey: String? {
        switch self {
        case .rc003:   return "rc003"
        case .rc001:   return "rc001"
        case .g9n9n:   return "g9n9n"
        case .gy3le:   return "gy3le"
        case .generic: return nil
        }
    }

    var escapeHatchKeys: Set<RemoteKey> {
        switch self {
        case .rc003, .rc001: return [.menu]
        case .g9n9n, .gy3le: return [.youtube]
        case .generic:       return [.menu, .youtube]
        }
    }

    static func selfCheck() -> Bool {
        let ctx = TestContext(suite: "ui")
        selfCheck(into: ctx)
        return ctx.failedCount == 0
    }

    static func selfCheck(into ctx: TestContext) {
        let forbidden = ["Type-C", "锂电", "AAA", "干电池"]
        for model in RemoteModel.allCases {
            let texts = [model.modelCode, model.displayName, model.shortName]
            let noForbidden = texts.allSatisfy { t in
                !t.isEmpty
                    && !SecureInputTips.containsEmoji(t)
                    && !forbidden.contains { t.localizedCaseInsensitiveContains($0) }
            }
            ctx.expect(noForbidden, "RemoteModel 元数据非空、零 Emoji 且无电池化学文案: \(model.rawValue)")
        }
        ctx.expect(RemoteModel.rc003.supportedKeys.count == 13
                   && RemoteModel.rc001.supportedKeys.count == 13
                   && RemoteModel.g9n9n.supportedKeys.count == 15
                   && RemoteModel.gy3le.supportedKeys.count == 15
                   && RemoteModel.generic.supportedKeys.count == 13
                   && RemoteModel.g9n9n.hasSideVolume
                   && !RemoteModel.rc003.hasSideVolume
                   && !RemoteModel.rc001.hasSideVolume
                   && !RemoteModel.gy3le.hasSideVolume
                   && !RemoteModel.generic.hasSideVolume
                   && RemoteModel.generic.artworkDirectory == nil
                   && RemoteModel.generic.usdzFileName == nil
                   && RemoteModel.rc003.artworkDirectory == "rc003-xiaomi-2-pro"
                   && RemoteModel.gy3le.usdzFileName == "gy3le.usdz",
                   "RemoteModel 五态键数、侧键标记与资产路径契约")
    }
}

/// 识别后的遥控器硬件身份。
struct DetectedRemote: Equatable, Sendable {
    let model: RemoteModel
    let vendorID: Int
    let productID: Int
    let productName: String?
}

/// 中转键映射项（支持同一逻辑键多个源 usage 多对一映射至同一无副作用中转键）。
struct RemoteRelayEntry: Equatable, Sendable {
    let key: RemoteKey
    let sources: [HIDUsage]
    let dst: HIDUsage
    let keycode: Int64
}

/// 多遥控器硬件注册表、安全多设备匹配与双页键表。
enum RemoteRegistry {
    static let xiaomiVendorID = 0x2717
    static let rc003ProductID = 0x32B8
    static let rc001ProductID = 0x32B9
    static let googleVendorID = 0x18D1
    static let g9n9nProductID = 0x9450
    static let googleBTSigVendorID = 0x00E0
    static let g9n9nBTSigProductID = 0x0110

    /// 精确内置已知硬件 VID/PID 表（不包含尚未实机抓包验证的 GY3LE PID）。
    static let knownHardwarePairs: [(vendorID: Int, productID: Int, model: RemoteModel)] = [
        (xiaomiVendorID, rc003ProductID, .rc003),
        (xiaomiVendorID, rc001ProductID, .rc001),
        (googleVendorID, g9n9nProductID, .g9n9n),
        (googleBTSigVendorID, g9n9nBTSigProductID, .g9n9n),
    ]

    private static let excludedPeripheralKeywords = ["keyboard", "mouse", "trackpad"]
    private static let googleRemoteKeywords = ["streamer", "gy3le", "chromecast", "google tv remote"]

    /// 仅根据 BLE Device Information Service (0x180A/0x2A24) 型号字符串精确解析。
    static func identifyFromDIS(_ disModelNumber: String?) -> RemoteModel? {
        guard let raw = disModelNumber else { return nil }
        let norm = raw.trimmingCharacters(in: .whitespacesAndNewlines).uppercased()
        switch norm {
        case "RC003", "RC003-MS": return .rc003
        case "RC001", "RC001-MS": return .rc001
        case "G9N9N":             return .g9n9n
        case "GY3LE":             return .gy3le
        default:                  return nil
        }
    }

    /// 按「已知精确 VID/PID -> BLE DIS 精确型号 -> 非普通键盘产品名关键词 -> .generic」优先级识别。
    static func identify(vendorID: Int,
                         productID: Int,
                         productName: String? = nil,
                         disModelNumber: String? = nil) -> RemoteModel {
        if let known = knownHardwarePairs.first(where: { $0.vendorID == vendorID && $0.productID == productID }) {
            return known.model
        }
        if let disModel = identifyFromDIS(disModelNumber) {
            return disModel
        }
        if let rawName = productName?.trimmingCharacters(in: .whitespacesAndNewlines), !rawName.isEmpty {
            let lower = rawName.lowercased()
            if !excludedPeripheralKeywords.contains(where: { lower.contains($0) }) {
                if lower.contains("gy3le") || lower.contains("google tv streamer") {
                    return .gy3le
                }
                if lower.contains("g9n9n") || lower.contains("chromecast remote") || lower.contains("chromecast voice remote") {
                    return .g9n9n
                }
                if lower.contains("rc003") {
                    return .rc003
                }
                if lower.contains("rc001") {
                    return .rc001
                }
            }
        }
        return .generic
    }

    /// IOHIDDevice 二次安全门控：杜绝在多设备匹配中误抢普通蓝牙/USB 键盘、鼠标或触控板。
    static func acceptsHIDDevice(vendorID: Int,
                                 productID: Int,
                                 productName: String?,
                                 configuredVendorID: Int? = nil,
                                 configuredProductID: Int? = nil) -> Bool {
        if knownHardwarePairs.contains(where: { $0.vendorID == vendorID && $0.productID == productID }) {
            return true
        }
        if let cVID = configuredVendorID, let cPID = configuredProductID,
           vendorID == cVID && productID == cPID {
            return true
        }
        if vendorID == googleVendorID {
            let lower = (productName ?? "").trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
            guard !lower.isEmpty else { return false }
            if excludedPeripheralKeywords.contains(where: { lower.contains($0) }) {
                return false
            }
            return googleRemoteKeywords.contains(where: { lower.contains($0) })
        }
        return false
    }

    /// 供 `IOHIDManagerSetDeviceMatchingMultiple` 使用的匹配规则集。
    static func hidMatchingCriteria(configuredVendorID: Int? = nil,
                                    configuredProductID: Int? = nil) -> [[String: Any]] {
        var criteria: [[String: Any]] = knownHardwarePairs.map { pair in
            [
                kIOHIDVendorIDKey as String: pair.vendorID,
                kIOHIDProductIDKey as String: pair.productID,
            ]
        }
        if let cVID = configuredVendorID, let cPID = configuredProductID,
           !knownHardwarePairs.contains(where: { $0.vendorID == cVID && $0.productID == cPID }) {
            criteria.append([
                kIOHIDVendorIDKey as String: cVID,
                kIOHIDProductIDKey as String: cPID,
            ])
        }
        criteria.append([
            kIOHIDVendorIDKey as String: googleVendorID,
            kIOHIDTransportKey as String: "Bluetooth Low Energy",
        ])
        return criteria
    }

    // MARK: - 双页 HID（0x07 Keyboard + 0x0C Consumer）键表

    private static let xiaomiRelayEntries: [RemoteRelayEntry] = [
        RemoteRelayEntry(key: .home,    sources: [HIDUsage(page: 0x07, usage: 0x4A)], dst: HIDUsage(page: 0x07, usage: 0x69), keycode: 107),
        RemoteRelayEntry(key: .menu,    sources: [HIDUsage(page: 0x07, usage: 0x65)], dst: HIDUsage(page: 0x07, usage: 0x6A), keycode: 113),
        RemoteRelayEntry(key: .tv,      sources: [HIDUsage(page: 0x07, usage: 0x35)], dst: HIDUsage(page: 0x07, usage: 0x6B), keycode: 106),
        RemoteRelayEntry(key: .power,   sources: [HIDUsage(page: 0x07, usage: 0x66)], dst: HIDUsage(page: 0x07, usage: 0x6C), keycode: 64),
        RemoteRelayEntry(key: .ok,      sources: [HIDUsage(page: 0x07, usage: 0x28)], dst: HIDUsage(page: 0x07, usage: 0x6D), keycode: 79),
        RemoteRelayEntry(key: .up,      sources: [HIDUsage(page: 0x07, usage: 0x52)], dst: HIDUsage(page: 0x07, usage: 0x6E), keycode: 80),
        RemoteRelayEntry(key: .down,    sources: [HIDUsage(page: 0x07, usage: 0x51)], dst: HIDUsage(page: 0x07, usage: 0x6F), keycode: 90),
        RemoteRelayEntry(key: .left,    sources: [HIDUsage(page: 0x07, usage: 0x50)], dst: HIDUsage(page: 0x07, usage: 0x68), keycode: 105),
        RemoteRelayEntry(key: .right,   sources: [HIDUsage(page: 0x07, usage: 0x4F)], dst: HIDUsage(page: 0x07, usage: 0x53), keycode: 71),
        RemoteRelayEntry(key: .volUp,   sources: [HIDUsage(page: 0x07, usage: 0x80)], dst: HIDUsage(page: 0x07, usage: 0x54), keycode: 75),
        RemoteRelayEntry(key: .volDown, sources: [HIDUsage(page: 0x07, usage: 0x81)], dst: HIDUsage(page: 0x07, usage: 0x55), keycode: 67),
    ]

    private static let googleRelayEntries: [RemoteRelayEntry] = [
        RemoteRelayEntry(key: .home,
                         sources: [HIDUsage(page: 0x0C, usage: 0x0223), HIDUsage(page: 0x07, usage: 0x4A)],
                         dst: HIDUsage(page: 0x07, usage: 0x69), keycode: 107),
        RemoteRelayEntry(key: .mute,
                         sources: [HIDUsage(page: 0x0C, usage: 0x00E2)],
                         dst: HIDUsage(page: 0x07, usage: 0x6A), keycode: 113),
        RemoteRelayEntry(key: .playPause,
                         sources: [HIDUsage(page: 0x0C, usage: 0x00CD)],
                         dst: HIDUsage(page: 0x07, usage: 0x6B), keycode: 106),
        RemoteRelayEntry(key: .power,
                         sources: [HIDUsage(page: 0x0C, usage: 0x0030), HIDUsage(page: 0x07, usage: 0x66)],
                         dst: HIDUsage(page: 0x07, usage: 0x6C), keycode: 64),
        RemoteRelayEntry(key: .ok,
                         sources: [HIDUsage(page: 0x07, usage: 0x28), HIDUsage(page: 0x0C, usage: 0x0041)],
                         dst: HIDUsage(page: 0x07, usage: 0x6D), keycode: 79),
        RemoteRelayEntry(key: .up,
                         sources: [HIDUsage(page: 0x07, usage: 0x52), HIDUsage(page: 0x0C, usage: 0x0042)],
                         dst: HIDUsage(page: 0x07, usage: 0x6E), keycode: 80),
        RemoteRelayEntry(key: .down,
                         sources: [HIDUsage(page: 0x07, usage: 0x51), HIDUsage(page: 0x0C, usage: 0x0043)],
                         dst: HIDUsage(page: 0x07, usage: 0x6F), keycode: 90),
        RemoteRelayEntry(key: .left,
                         sources: [HIDUsage(page: 0x07, usage: 0x50), HIDUsage(page: 0x0C, usage: 0x0044)],
                         dst: HIDUsage(page: 0x07, usage: 0x68), keycode: 105),
        RemoteRelayEntry(key: .right,
                         sources: [HIDUsage(page: 0x07, usage: 0x4F), HIDUsage(page: 0x0C, usage: 0x0045)],
                         dst: HIDUsage(page: 0x07, usage: 0x53), keycode: 71),
        RemoteRelayEntry(key: .volUp,
                         sources: [HIDUsage(page: 0x0C, usage: 0x00E9), HIDUsage(page: 0x07, usage: 0x80)],
                         dst: HIDUsage(page: 0x07, usage: 0x54), keycode: 75),
        RemoteRelayEntry(key: .volDown,
                         sources: [HIDUsage(page: 0x0C, usage: 0x00EA), HIDUsage(page: 0x07, usage: 0x81)],
                         dst: HIDUsage(page: 0x07, usage: 0x55), keycode: 67),
    ]

    static func relayTable(for model: RemoteModel) -> [RemoteRelayEntry] {
        model.isGoogleFamily ? googleRelayEntries : xiaomiRelayEntries
    }

    static func silentUsages(for model: RemoteModel) -> [HIDUsage] {
        if model.isGoogleFamily {
            return [HIDUsage(page: 0x0C, usage: 0x0221), HIDUsage(page: 0x07, usage: 0x3E)]
        }
        return [HIDUsage(page: 0x07, usage: 0x3E)]
    }

    static func iohidDirectKeys(for model: RemoteModel) -> Set<RemoteKey> {
        switch model {
        case .rc003, .rc001, .generic:
            return [.back]
        case .g9n9n:
            return [.back, .youtube, .netflix, .inputSource]
        case .gy3le:
            return [.back, .youtube, .netflix, .star]
        }
    }

    static func usageLookup(for model: RemoteModel,
                            overrides: [String: String]? = nil) -> [HIDUsage: RemoteKey] {
        var map: [HIDUsage: RemoteKey] = [:]
        for entry in relayTable(for: model) {
            for src in entry.sources {
                map[src] = entry.key
            }
        }
        for silent in silentUsages(for: model) {
            map[silent] = .voice
        }

        switch model {
        case .rc003, .rc001:
            map[HIDUsage(page: 0x07, usage: 0xF1)] = .back
        case .generic:
            map[HIDUsage(page: 0x07, usage: 0xF1)] = .back
            // 通用兜底兼容常见 Consumer 0x0C 按键
            map[HIDUsage(page: 0x0C, usage: 0x0224)] = .back
            map[HIDUsage(page: 0x0C, usage: 0x0223)] = .home
            map[HIDUsage(page: 0x0C, usage: 0x0030)] = .power
            map[HIDUsage(page: 0x0C, usage: 0x0221)] = .voice
            map[HIDUsage(page: 0x0C, usage: 0x0041)] = .ok
            map[HIDUsage(page: 0x0C, usage: 0x0042)] = .up
            map[HIDUsage(page: 0x0C, usage: 0x0043)] = .down
            map[HIDUsage(page: 0x0C, usage: 0x0044)] = .left
            map[HIDUsage(page: 0x0C, usage: 0x0045)] = .right
            map[HIDUsage(page: 0x0C, usage: 0x00E9)] = .volUp
            map[HIDUsage(page: 0x0C, usage: 0x00EA)] = .volDown
            map[HIDUsage(page: 0x0C, usage: 0x00E2)] = .mute
            map[HIDUsage(page: 0x0C, usage: 0x00CD)] = .playPause
        case .g9n9n:
            map[HIDUsage(page: 0x0C, usage: 0x0224)] = .back
            map[HIDUsage(page: 0x07, usage: 0xF1)] = .back
            map[HIDUsage(page: 0x0C, usage: 0x0077)] = .youtube
            map[HIDUsage(page: 0x0C, usage: 0x0196)] = .youtube
            map[HIDUsage(page: 0x0C, usage: 0x0078)] = .netflix
            map[HIDUsage(page: 0x0C, usage: 0x0197)] = .netflix
            map[HIDUsage(page: 0x0C, usage: 0x0189)] = .inputSource
            map[HIDUsage(page: 0x0C, usage: 0x009C)] = .inputSource
        case .gy3le:
            map[HIDUsage(page: 0x0C, usage: 0x0224)] = .back
            map[HIDUsage(page: 0x07, usage: 0xF1)] = .back
            map[HIDUsage(page: 0x0C, usage: 0x0077)] = .youtube
            map[HIDUsage(page: 0x0C, usage: 0x0196)] = .youtube
            map[HIDUsage(page: 0x0C, usage: 0x0078)] = .netflix
            map[HIDUsage(page: 0x0C, usage: 0x0197)] = .netflix
            // GY3LE 星标键默认兜底 AC Bookmarks (0x0C:0x022A)，可通过 settings.remoteUsageOverrides 零编译覆盖
            map[HIDUsage(page: 0x0C, usage: 0x022A)] = .star
        }

        if let overrides {
            for (rawKey, rawUsage) in overrides {
                guard let key = RemoteKey(rawValue: rawKey),
                      let parsed = HIDUsage.parse(rawUsage) else {
                    continue
                }
                map[parsed] = key
            }
        }
        return map
    }
}
