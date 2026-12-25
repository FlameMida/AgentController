import Foundation
import Carbon

// MARK: - 本机语音工具热键自动探测（纯可测试路径注入）

enum VoiceProbeStatus: String, Equatable, Sendable {
    case probed
    case systemDictation
    case defaultFallback
    case notInstalled
}

struct VoiceProbeResult: Equatable, Sendable {
    let toolID: VoiceToolID
    let installed: Bool
    let status: VoiceProbeStatus
    let badgeText: String
    let shortcut: VoiceShortcut
    let mode: String
    let globalVoiceEnabled: Bool
    let sourcePath: String?
    let detailText: String
}

struct ProbeEnvironment: Sendable {
    let homeDirectory: URL
    let applicationsDirectory: URL
    let systemInputMethodsDirectory: URL
    /// 非 nil 时用于离线确定性自测，避免触碰实时 TIS API。
    let installedTISBundleIDs: Set<String>?

    static func live() -> ProbeEnvironment {
        ProbeEnvironment(
            homeDirectory: FileManager.default.homeDirectoryForCurrentUser,
            applicationsDirectory: URL(fileURLWithPath: "/Applications", isDirectory: true),
            systemInputMethodsDirectory: URL(fileURLWithPath: "/Library/Input Methods", isDirectory: true),
            installedTISBundleIDs: nil
        )
    }
}

enum VoiceHotkeyProber {
    private static let shortcutCandidateKeys: [String] = [
        "YBSpeechShortcut_voice",
        "VoiceShortcut",
        "voiceShortcut",
        "voice_shortcut",
        "speechShortcut",
        "SpeechShortcut",
        "globalVoiceHotkey",
        "voiceHotkey",
        "dictationHotkey",
        "dictationShortcut",
        "shortcut",
        "hotkey",
    ]

    static func probeAll(env: ProbeEnvironment = .live()) -> [VoiceToolID: VoiceProbeResult] {
        let tisIDs = resolveInstalledTISBundleIDs(env: env)
        var out: [VoiceToolID: VoiceProbeResult] = [:]
        for tool in VoiceToolID.allCases {
            out[tool] = probe(tool, env: env, cachedTISIDs: tisIDs)
        }
        return out
    }

    static func probe(_ tool: VoiceToolID, env: ProbeEnvironment = .live()) -> VoiceProbeResult {
        probe(tool, env: env, cachedTISIDs: resolveInstalledTISBundleIDs(env: env))
    }

    /// 全新安装择优默认：腾讯 Chatterfly > 豆包输入法 > 网易叭哥说 > 其他输入法 / 系统听写。
    static func recommendedDefaultTool(from probes: [VoiceToolID: VoiceProbeResult]) -> VoiceToolID {
        for candidate in [VoiceToolID.chatterfly, .doubao, .bageshuo] {
            if probes[candidate]?.installed == true {
                return candidate
            }
        }
        return .custom
    }

    // MARK: - 分工具探测

    private static func probe(_ tool: VoiceToolID,
                              env: ProbeEnvironment,
                              cachedTISIDs: Set<String>) -> VoiceProbeResult {
        switch tool {
        case .chatterfly: return probeChatterfly(env: env, tisIDs: cachedTISIDs)
        case .doubao:     return probeDoubao(env: env, tisIDs: cachedTISIDs)
        case .bageshuo:   return probeBageshuo(env: env)
        case .custom:     return probeSystemDictation(env: env)
        }
    }

    private static func probeChatterfly(env: ProbeEnvironment, tisIDs: Set<String>) -> VoiceProbeResult {
        let desc = VoiceToolRegistry.descriptor(for: .chatterfly)
        let fm = FileManager.default
        let sysApp = env.systemInputMethodsDirectory.appendingPathComponent("Chatterfly.app")
        let userApp = env.homeDirectory.appendingPathComponent("Library/Input Methods/Chatterfly.app")
        let installed = fm.fileExists(atPath: sysApp.path)
            || fm.fileExists(atPath: userApp.path)
            || tisIDs.contains(where: { $0.lowercased().hasPrefix("com.tencent.inputmethod.chatterfly") })

        // 未安装时直接跳过快捷键探测，避免把卸载残留配置误展示为有效热键。
        guard installed else {
            return VoiceProbeResult(
                toolID: .chatterfly,
                installed: false,
                status: .notInstalled,
                badgeText: "未安装",
                shortcut: desc.defaultShortcut,
                mode: desc.defaultMode,
                globalVoiceEnabled: false,
                sourcePath: nil,
                detailText: "未检测到本机安装腾讯 Chatterfly，已跳过热键探测"
            )
        }

        let imRoot = env.homeDirectory.appendingPathComponent("Library/Application Support/Chatterfly/InputMethod", isDirectory: true)
        let basePlistURL = imRoot.appendingPathComponent("ChatterflyPY/UserPreferences.plist")
        let usersDir = imRoot.appendingPathComponent("ChatterflyPY.users", isDirectory: true)

        // 优先依据 ChatterflyPY/UserPreferences.plist 的 kSwitchUserId 定位当前用户目录，再按修改时间回退。
        var candidatePlists: [URL] = []
        if let baseDict = readPlistDict(basePlistURL),
           let switchID = stringValue(baseDict["kSwitchUserId"]),
           let numericID = Int(switchID), numericID > 0 {
            let padded = String(format: "%08d", numericID)
            let activeURL = usersDir.appendingPathComponent("\(padded)/UserPreferences.plist")
            if fm.fileExists(atPath: activeURL.path) {
                candidatePlists.append(activeURL)
            }
        }
        if let entries = try? fm.contentsOfDirectory(at: usersDir, includingPropertiesForKeys: [.contentModificationDateKey], options: [.skipsHiddenFiles]) {
            let sortedUsers = entries
                .map { $0.appendingPathComponent("UserPreferences.plist") }
                .filter { fm.fileExists(atPath: $0.path) && !candidatePlists.contains($0) }
                .sorted { lhs, rhs in
                    let lDate = (try? lhs.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate) ?? .distantPast
                    let rDate = (try? rhs.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate) ?? .distantPast
                    if lDate != rDate { return lDate > rDate }
                    return lhs.path < rhs.path
                }
            candidatePlists.append(contentsOf: sortedUsers)
        }
        if fm.fileExists(atPath: basePlistURL.path) {
            candidatePlists.append(basePlistURL)
        }

        for plistURL in candidatePlists {
            guard let dict = readPlistDict(plistURL) else { continue }
            let globalVoice = boolValue(dict["keyVoiceEnableGlobalVoice"]) ?? false
            if let shortcutDict = dict["YBSpeechShortcut_voice"] as? [String: Any] {
                if boolValue(shortcutDict["disabled"]) == true { continue }
                if let keyNames = shortcutDict["keyNames"] as? [String],
                   let parsed = VoiceShortcut.normalize(rawNames: keyNames) {
                    let rel = abbreviateHome(plistURL, home: env.homeDirectory)
                    return VoiceProbeResult(
                        toolID: .chatterfly,
                        installed: true,
                        status: .probed,
                        badgeText: "已自动探测热键",
                        shortcut: parsed,
                        mode: "hold",
                        globalVoiceEnabled: globalVoice,
                        sourcePath: "\(rel) -> YBSpeechShortcut_voice",
                        detailText: "已从本机 Chatterfly 配置读取语音触发键（全局热键\(globalVoice ? "已开启" : "未开启")）"
                    )
                }
            }
        }

        return VoiceProbeResult(
            toolID: .chatterfly,
            installed: true,
            status: .defaultFallback,
            badgeText: "使用默认热键",
            shortcut: desc.defaultShortcut,
            mode: desc.defaultMode,
            globalVoiceEnabled: false,
            sourcePath: nil,
            detailText: "已检出 Chatterfly，未读到自定义语音热键，使用默认右侧 Option"
        )
    }

    private static func probeDoubao(env: ProbeEnvironment, tisIDs: Set<String>) -> VoiceProbeResult {
        let desc = VoiceToolRegistry.descriptor(for: .doubao)
        // 仅依据 Input Methods 内的真实输入法包或已注册 TIS 源判定安装，避免卸载残留 plist/支持目录导致误报。
        let hasAppBundle = hasMatchingApp(in: [
            env.systemInputMethodsDirectory,
            env.homeDirectory.appendingPathComponent("Library/Input Methods", isDirectory: true),
        ], keywords: ["doubao", "豆包", "bytedance.inputmethod"])
        let installed = hasAppBundle
            || tisIDs.contains(where: { $0.lowercased().hasPrefix("com.bytedance.inputmethod") })

        guard installed else {
            return VoiceProbeResult(
                toolID: .doubao,
                installed: false,
                status: .notInstalled,
                badgeText: "未安装",
                shortcut: desc.defaultShortcut,
                mode: desc.defaultMode,
                globalVoiceEnabled: false,
                sourcePath: nil,
                detailText: "未检测到本机安装豆包输入法，已跳过热键探测"
            )
        }

        let prefsDir = env.homeDirectory.appendingPathComponent("Library/Preferences", isDirectory: true)
        let doubaoPrefs = matchingFiles(in: prefsDir) { name in
            let lower = name.lowercased()
            return lower.hasSuffix(".plist")
                && (lower.hasPrefix("com.bytedance.inputmethod") || lower.contains("doubaoime"))
        }
        let appSupportDir = env.homeDirectory.appendingPathComponent("Library/Application Support", isDirectory: true)
        // 仅匹配豆包输入法专属目录，避免误扫飞书/豆包桌面聊天客户端等无关 ByteDance 目录。
        let doubaoSupportDirs = matchingFiles(in: appSupportDir) { name in
            let lower = name.lowercased()
            return lower.contains("doubaoime") || lower.contains("bytedance.inputmethod")
        }

        var configFiles: [URL] = doubaoPrefs
        for dir in doubaoSupportDirs {
            configFiles.append(contentsOf: collectConfigFiles(under: dir, maxDepth: 2))
        }

        for file in configFiles {
            if let hit = extractShortcutFromConfigFile(file) {
                let rel = abbreviateHome(file, home: env.homeDirectory)
                return VoiceProbeResult(
                    toolID: .doubao,
                    installed: true,
                    status: .probed,
                    badgeText: "已自动探测热键",
                    shortcut: hit.shortcut,
                    mode: desc.defaultMode,
                    globalVoiceEnabled: false,
                    sourcePath: "\(rel) -> \(hit.keyPath)",
                    detailText: "已从本机豆包输入法配置读取触发热键"
                )
            }
        }

        return VoiceProbeResult(
            toolID: .doubao,
            installed: true,
            status: .defaultFallback,
            badgeText: "使用默认热键",
            shortcut: desc.defaultShortcut,
            mode: desc.defaultMode,
            globalVoiceEnabled: false,
            sourcePath: nil,
            detailText: "已检出豆包输入法，未读到自定义热键配置，使用默认右侧 Option"
        )
    }

    private static func probeBageshuo(env: ProbeEnvironment) -> VoiceProbeResult {
        let desc = VoiceToolRegistry.descriptor(for: .bageshuo)
        // 仅依据 /Applications 或 ~/Applications 中的真实 App 包判定安装，避免卸载残留配置目录误报。
        let userAppsDir = env.homeDirectory.appendingPathComponent("Applications", isDirectory: true)
        let installed = hasMatchingApp(in: [env.applicationsDirectory, userAppsDir], keywords: ["bageshuo", "叭哥"])

        guard installed else {
            return VoiceProbeResult(
                toolID: .bageshuo,
                installed: false,
                status: .notInstalled,
                badgeText: "未安装",
                shortcut: desc.defaultShortcut,
                mode: desc.defaultMode,
                globalVoiceEnabled: false,
                sourcePath: nil,
                detailText: "未检测到本机安装网易叭哥说，已跳过热键探测"
            )
        }

        let appSupportDir = env.homeDirectory.appendingPathComponent("Library/Application Support", isDirectory: true)
        let prefsDir = env.homeDirectory.appendingPathComponent("Library/Preferences", isDirectory: true)

        let supportDirs = matchingFiles(in: appSupportDir) { name in
            let lower = name.lowercased()
            return lower == "bageshuo" || lower == "youdaobageshuo" || lower.contains("bageshuo")
        }
        let prefFiles = matchingFiles(in: prefsDir) { name in
            let lower = name.lowercased()
            return lower.hasSuffix(".plist") && lower.contains("bageshuo")
        }

        var configFiles: [URL] = []
        for dir in supportDirs {
            for name in ["settings.json", "config.json", "preferences.json"] {
                let direct = dir.appendingPathComponent(name)
                if FileManager.default.fileExists(atPath: direct.path) {
                    configFiles.append(direct)
                }
            }
            configFiles.append(contentsOf: collectConfigFiles(under: dir, maxDepth: 2))
        }
        configFiles.append(contentsOf: prefFiles)

        var seen = Set<String>()
        for file in configFiles where seen.insert(file.path).inserted {
            if let hit = extractShortcutFromConfigFile(file) {
                let rel = abbreviateHome(file, home: env.homeDirectory)
                return VoiceProbeResult(
                    toolID: .bageshuo,
                    installed: true,
                    status: .probed,
                    badgeText: "已自动探测热键",
                    shortcut: hit.shortcut,
                    mode: desc.defaultMode,
                    globalVoiceEnabled: true,
                    sourcePath: "\(rel) -> \(hit.keyPath)",
                    detailText: "已从本机网易叭哥说配置读取全局唤醒热键（独立常驻不切输入法）"
                )
            }
        }

        return VoiceProbeResult(
            toolID: .bageshuo,
            installed: true,
            status: .defaultFallback,
            badgeText: "使用默认热键",
            shortcut: desc.defaultShortcut,
            mode: desc.defaultMode,
            globalVoiceEnabled: true,
            sourcePath: nil,
            detailText: "已检出网易叭哥说，未读到自定义热键配置，使用默认右侧 Control"
        )
    }

    private static func probeSystemDictation(env: ProbeEnvironment) -> VoiceProbeResult {
        let desc = VoiceToolRegistry.descriptor(for: .custom)
        let symURL = env.homeDirectory.appendingPathComponent("Library/Preferences/com.apple.symbolichotkeys.plist")
        if let root = readPlistDict(symURL),
           let hotkeys = root["AppleSymbolicHotKeys"] as? [String: Any],
           let entry = hotkeys["164"] as? [String: Any],
           boolValue(entry["enabled"]) == true,
           let value = entry["value"] as? [String: Any],
           let type = value["type"] as? String,
           let rawParams = value["parameters"] as? [Any] {
            let params = rawParams.compactMap { intValue($0) }
            let rel = "\(abbreviateHome(symURL, home: env.homeDirectory)) (ID 164)"
            if type == "modifier", let flagBits = params.first,
               let modKey = modifierKeyFromSymbolicFlag(flagBits) {
                return VoiceProbeResult(
                    toolID: .custom,
                    installed: true,
                    status: .systemDictation,
                    badgeText: "已读取系统听写",
                    shortcut: VoiceShortcut(keyName: modKey),
                    mode: "double",
                    globalVoiceEnabled: true,
                    sourcePath: rel,
                    detailText: "已从 macOS 系统听写快捷键配置读取修饰键双击触发"
                )
            }
            if type == "standard", params.count >= 3,
               let rawCode = CGKeyCode(exactly: params[1]),
               let keyName = VoiceShortcut.keyName(forVirtualKeyCode: rawCode) {
                let mods = modifiersFromSymbolicFlags(params[2])
                return VoiceProbeResult(
                    toolID: .custom,
                    installed: true,
                    status: .systemDictation,
                    badgeText: "已读取系统听写",
                    shortcut: VoiceShortcut(keyName: keyName, modifiers: mods),
                    mode: "tap",
                    globalVoiceEnabled: true,
                    sourcePath: rel,
                    detailText: "已从 macOS 系统听写快捷键配置读取组合键触发"
                )
            }
        }

        return VoiceProbeResult(
            toolID: .custom,
            installed: true,
            status: .defaultFallback,
            badgeText: "系统默认 / 自定义",
            shortcut: desc.defaultShortcut,
            mode: desc.defaultMode,
            globalVoiceEnabled: true,
            sourcePath: nil,
            detailText: "未启用 macOS 系统听写快捷键，默认使用 F13（支持点击「录制快捷键…」自定义）"
        )
    }

    // MARK: - 配置解析与系统辅助

    private static func modifierKeyFromSymbolicFlag(_ bits: Int) -> String? {
        if bits & 0x0004_0000 != 0 { return "left_ctrl" }
        if bits & 0x0008_0000 != 0 { return "left_option" }
        if bits & 0x0010_0000 != 0 { return "left_cmd" }
        if bits & 0x0002_0000 != 0 { return "left_shift" }
        if bits & 0x0080_0000 != 0 { return "fn" }
        return nil
    }

    private static func modifiersFromSymbolicFlags(_ bits: Int) -> [String] {
        var mods: [String] = []
        if bits & 0x0004_0000 != 0 { mods.append("left_ctrl") }
        if bits & 0x0008_0000 != 0 { mods.append("left_option") }
        if bits & 0x0002_0000 != 0 { mods.append("left_shift") }
        if bits & 0x0010_0000 != 0 { mods.append("left_cmd") }
        return VoiceShortcut.canonicalModifiers(mods)
    }

    private static func resolveInstalledTISBundleIDs(env: ProbeEnvironment) -> Set<String> {
        if let injected = env.installedTISBundleIDs {
            return injected
        }
        let query: () -> Set<String> = {
            guard let list = TISCreateInputSourceList(nil, false)?.takeRetainedValue() as? [TISInputSource] else {
                return []
            }
            var ids = Set<String>()
            for src in list {
                if let ptr = TISGetInputSourceProperty(src, kTISPropertyBundleID) {
                    ids.insert(Unmanaged<CFString>.fromOpaque(ptr).takeUnretainedValue() as String)
                }
                if let ptr = TISGetInputSourceProperty(src, kTISPropertyInputSourceID) {
                    ids.insert(Unmanaged<CFString>.fromOpaque(ptr).takeUnretainedValue() as String)
                }
            }
            return ids
        }
        if Thread.isMainThread { return query() }
        return DispatchQueue.main.sync(execute: query)
    }

    private static func readPlistDict(_ url: URL) -> [String: Any]? {
        guard let data = try? Data(contentsOf: url),
              let raw = try? PropertyListSerialization.propertyList(from: data, format: nil) as? [String: Any] else {
            return nil
        }
        return raw
    }

    private static func readJSONDict(_ url: URL) -> [String: Any]? {
        guard let data = try? Data(contentsOf: url),
              let raw = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else {
            return nil
        }
        return raw
    }

    private static func extractShortcutFromConfigFile(_ url: URL) -> (shortcut: VoiceShortcut, keyPath: String)? {
        let ext = url.pathExtension.lowercased()
        let dict: [String: Any]?
        if ext == "json" {
            dict = readJSONDict(url)
        } else if ext == "plist" {
            dict = readPlistDict(url)
        } else {
            dict = nil
        }
        guard let dict else { return nil }
        return findShortcut(in: dict, prefix: "")
    }

    private static func findShortcut(in dict: [String: Any], prefix: String) -> (shortcut: VoiceShortcut, keyPath: String)? {
        for key in shortcutCandidateKeys {
            if let value = dict[key], let parsed = parseShortcutValue(value) {
                let path = prefix.isEmpty ? key : "\(prefix).\(key)"
                return (parsed, path)
            }
        }
        // 次级扫描一层嵌套字典（如 {"voice": {"hotkey": "RightControl"}}）
        if prefix.isEmpty {
            for (k, v) in dict.sorted(by: { $0.key < $1.key }) {
                if let nested = v as? [String: Any],
                   let found = findShortcut(in: nested, prefix: k) {
                    return found
                }
            }
        }
        return nil
    }

    private static func parseShortcutValue(_ value: Any) -> VoiceShortcut? {
        if let str = value as? String {
            return VoiceShortcut.normalize(rawNames: [str])
        }
        if let arr = value as? [String] {
            return VoiceShortcut.normalize(rawNames: arr)
        }
        if let dict = value as? [String: Any] {
            if boolValue(dict["disabled"]) == true { return nil }
            if let names = dict["keyNames"] as? [String] {
                return VoiceShortcut.normalize(rawNames: names)
            }
            if let key = dict["key"] as? String {
                let mods = (dict["modifiers"] as? [String]) ?? (dict["mods"] as? [String]) ?? []
                return VoiceShortcut.normalize(rawNames: mods + [key])
            }
        }
        return nil
    }

    private static func matchingFiles(in dir: URL, predicate: (String) -> Bool) -> [URL] {
        guard let items = try? FileManager.default.contentsOfDirectory(
            at: dir, includingPropertiesForKeys: nil, options: [.skipsHiddenFiles]
        ) else { return [] }
        return items.filter { predicate($0.lastPathComponent) }.sorted { $0.path < $1.path }
    }

    private static func collectConfigFiles(under dir: URL, maxDepth: Int) -> [URL] {
        guard maxDepth >= 0,
              let items = try? FileManager.default.contentsOfDirectory(
                at: dir, includingPropertiesForKeys: [.isDirectoryKey], options: [.skipsHiddenFiles]
              ) else { return [] }
        var out: [URL] = []
        for item in items.sorted(by: { $0.path < $1.path }) {
            let isDir = (try? item.resourceValues(forKeys: [.isDirectoryKey]).isDirectory) ?? false
            if isDir {
                out.append(contentsOf: collectConfigFiles(under: item, maxDepth: maxDepth - 1))
            } else {
                let ext = item.pathExtension.lowercased()
                if ext == "json" || ext == "plist" {
                    out.append(item)
                }
            }
        }
        return out
    }

    private static func hasMatchingApp(in directories: [URL], keywords: [String]) -> Bool {
        for dir in directories {
            guard let items = try? FileManager.default.contentsOfDirectory(
                at: dir, includingPropertiesForKeys: nil, options: [.skipsHiddenFiles]
            ) else { continue }
            for item in items {
                let lower = item.lastPathComponent.lowercased()
                if keywords.contains(where: { lower.contains($0) }) {
                    return true
                }
            }
        }
        return false
    }

    private static func abbreviateHome(_ url: URL, home: URL) -> String {
        let path = url.path
        let prefix = home.path.hasSuffix("/") ? String(home.path.dropLast()) : home.path
        if path.hasPrefix(prefix) {
            return "~" + path.dropFirst(prefix.count)
        }
        return path
    }

    private static func stringValue(_ raw: Any?) -> String? {
        if let s = raw as? String { return s }
        if let n = raw as? NSNumber { return n.stringValue }
        return nil
    }

    private static func intValue(_ raw: Any?) -> Int? {
        if let i = raw as? Int { return i }
        if let n = raw as? NSNumber { return n.intValue }
        if let s = raw as? String { return Int(s) }
        return nil
    }

    private static func boolValue(_ raw: Any?) -> Bool? {
        if let b = raw as? Bool { return b }
        if let n = raw as? NSNumber { return n.intValue != 0 }
        if let s = raw as? String {
            let lower = s.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
            if lower == "1" || lower == "true" || lower == "yes" { return true }
            if lower == "0" || lower == "false" || lower == "no" { return false }
        }
        return nil
    }

    // MARK: - 自检

    static func selfCheck(into ctx: TestContext) {
        let fm = FileManager.default
        let tmp = fm.temporaryDirectory.appendingPathComponent("voice-probe-\(UUID().uuidString)", isDirectory: true)
        try? fm.createDirectory(at: tmp, withIntermediateDirectories: true)
        defer { try? fm.removeItem(at: tmp) }

        let home = tmp.appendingPathComponent("home", isDirectory: true)
        let apps = tmp.appendingPathComponent("Applications", isDirectory: true)
        let sysIM = tmp.appendingPathComponent("InputMethods", isDirectory: true)
        try? fm.createDirectory(at: home.appendingPathComponent("Library/Preferences"), withIntermediateDirectories: true)
        try? fm.createDirectory(at: apps, withIntermediateDirectories: true)
        try? fm.createDirectory(at: sysIM, withIntermediateDirectories: true)

        // 1) 探测本机 Chatterfly UserPreferences.plist
        let cfRoot = home.appendingPathComponent("Library/Application Support/Chatterfly/InputMethod", isDirectory: true)
        let cfBase = cfRoot.appendingPathComponent("ChatterflyPY", isDirectory: true)
        let cfUser = cfRoot.appendingPathComponent("ChatterflyPY.users/00000001", isDirectory: true)
        try? fm.createDirectory(at: cfBase, withIntermediateDirectories: true)
        try? fm.createDirectory(at: cfUser, withIntermediateDirectories: true)
        try? fm.createDirectory(at: sysIM.appendingPathComponent("Chatterfly.app"), withIntermediateDirectories: true)
        let basePlist: [String: Any] = ["kSwitchUserId": "1"]
        let userPlist: [String: Any] = [
            "keyVoiceEnableGlobalVoice": "1",
            "YBSpeechShortcut_voice": [
                "keyNames": ["RightOption"],
                "type": 0,
            ],
        ]
        if let d = try? PropertyListSerialization.data(fromPropertyList: basePlist, format: .xml, options: 0) {
            try? d.write(to: cfBase.appendingPathComponent("UserPreferences.plist"))
        }
        if let d = try? PropertyListSerialization.data(fromPropertyList: userPlist, format: .xml, options: 0) {
            try? d.write(to: cfUser.appendingPathComponent("UserPreferences.plist"))
        }

        let env = ProbeEnvironment(
            homeDirectory: home,
            applicationsDirectory: apps,
            systemInputMethodsDirectory: sysIM,
            installedTISBundleIDs: ["com.tencent.inputmethod.chatterfly.pinyin"]
        )
        let cfRes = probe(.chatterfly, env: env)
        let cfGlyphs = cfRes.shortcut.keycaps
        let cfOK = cfRes.installed
            && cfRes.status == .probed
            && cfRes.shortcut == VoiceShortcut(keyName: "right_option")
            && cfRes.globalVoiceEnabled == true
            && cfGlyphs == [KeycapGlyph(symbol: "⌥", side: "R", isMonospace: false)]
            && cfRes.shortcut.fullDescription.contains("Right Option")
            && (cfRes.sourcePath?.contains("00000001/UserPreferences.plist") == true)
        ctx.expect(cfOK,
                   "探测本机 Chatterfly UserPreferences.plist",
                   detail: "res=\(cfRes) glyphs=\(cfGlyphs)")

        // 2) 探测 macOS 系统听写 SymbolicHotKeys ID 164（modifier 与 standard 双形态）
        let symURL = home.appendingPathComponent("Library/Preferences/com.apple.symbolichotkeys.plist")
        let modPlist: [String: Any] = [
            "AppleSymbolicHotKeys": [
                "164": [
                    "enabled": true,
                    "value": [
                        "type": "modifier",
                        "parameters": [262144, 4294705151],
                    ],
                ],
            ],
        ]
        if let d = try? PropertyListSerialization.data(fromPropertyList: modPlist, format: .xml, options: 0) {
            try? d.write(to: symURL)
        }
        let dictMod = probe(.custom, env: env)
        let modOK = dictMod.status == .systemDictation
            && dictMod.shortcut == VoiceShortcut(keyName: "left_ctrl")
            && dictMod.mode == "double"
            && dictMod.shortcut.keycaps == [KeycapGlyph(symbol: "⌃", side: "L", isMonospace: false)]
            && (dictMod.sourcePath?.contains("com.apple.symbolichotkeys.plist") == true)

        let stdPlist: [String: Any] = [
            "AppleSymbolicHotKeys": [
                "164": [
                    "enabled": true,
                    "value": [
                        "type": "standard",
                        "parameters": [32, 49, 524288], // Space (49) + Option (0x80000)
                    ],
                ],
            ],
        ]
        if let d = try? PropertyListSerialization.data(fromPropertyList: stdPlist, format: .xml, options: 0) {
            try? d.write(to: symURL)
        }
        let dictStd = probe(.custom, env: env)
        let stdOK = dictStd.status == .systemDictation
            && dictStd.shortcut == VoiceShortcut(keyName: "space", modifiers: ["left_option"])
            && dictStd.mode == "tap"
        ctx.expect(modOK && stdOK,
                   "探测 macOS 系统听写 SymbolicHotKeys ID 164",
                   detail: "mod=\(dictMod) std=\(dictStd)")

        // 3) 未安装工具跳过热键探测（即便存在残留配置）+ 已安装叭哥说 JSON 探测
        let emptyHome = tmp.appendingPathComponent("empty-home", isDirectory: true)
        try? fm.createDirectory(at: emptyHome, withIntermediateDirectories: true)
        let emptyEnv = ProbeEnvironment(
            homeDirectory: emptyHome,
            applicationsDirectory: apps,
            systemInputMethodsDirectory: tmp.appendingPathComponent("empty-im", isDirectory: true),
            installedTISBundleIDs: []
        )
        let allEmpty = probeAll(env: emptyEnv)
        let dbEmpty = allEmpty[.doubao]
        let bgEmpty = allEmpty[.bageshuo]
        let recWhenOnlyCF = recommendedDefaultTool(from: probeAll(env: env))
        let recWhenEmpty = recommendedDefaultTool(from: allEmpty)

        // 残留配置但未装 App 包：必须判定未安装且跳过热键探测（sourcePath == nil）
        let bgDir = home.appendingPathComponent("Library/Application Support/bageshuo", isDirectory: true)
        try? fm.createDirectory(at: bgDir, withIntermediateDirectories: true)
        try? Data(#"{"globalVoiceHotkey":"Option+Space"}"#.utf8)
            .write(to: bgDir.appendingPathComponent("settings.json"))
        let bgUninstalledWithResidual = probe(.bageshuo, env: env)
        let bgSkippedWhenUninstalled = !bgUninstalledWithResidual.installed
            && bgUninstalledWithResidual.status == .notInstalled
            && bgUninstalledWithResidual.sourcePath == nil
            && bgUninstalledWithResidual.badgeText == "未安装"

        // 安装 Bageshuo.app 后即可正常探测 settings.json
        let bgAppDir = apps.appendingPathComponent("Bageshuo.app", isDirectory: true)
        try? fm.createDirectory(at: bgAppDir, withIntermediateDirectories: true)
        let bgProbed = probe(.bageshuo, env: env)
        let bgProbedOK = bgProbed.installed
            && bgProbed.status == .probed
            && bgProbed.shortcut == VoiceShortcut(keyName: "space", modifiers: ["left_option"])
            && bgProbed.globalVoiceEnabled

        let fallbackOK = dbEmpty?.installed == false
            && dbEmpty?.status == .notInstalled
            && dbEmpty?.badgeText == "未安装"
            && dbEmpty?.sourcePath == nil
            && bgEmpty?.installed == false
            && bgEmpty?.status == .notInstalled
            && bgEmpty?.badgeText == "未安装"
            && bgEmpty?.sourcePath == nil
            && recWhenOnlyCF == .chatterfly
            && recWhenEmpty == .custom
            && bgSkippedWhenUninstalled
            && bgProbedOK
        ctx.expect(fallbackOK,
                   "未安装语音工具跳过热键探测且仅在真实安装时读取配置",
                   detail: "db=\(String(describing: dbEmpty)) bg=\(String(describing: bgEmpty)) recCF=\(recWhenOnlyCF) recEmpty=\(recWhenEmpty) skipRes=\(bgSkippedWhenUninstalled) bgProbed=\(bgProbed)")

        // 4) 审查回归：SymbolicHotKeys 越界 Int 参数（-1 / 4294967295）不崩溃 + /Applications/Doubao.app 与 ByteDance 非输入法目录不误判为豆包输入法
        let oobPlist: [String: Any] = [
            "AppleSymbolicHotKeys": [
                "164": [
                    "enabled": true,
                    "value": [
                        "type": "standard",
                        "parameters": [65535, 4294967295, 0],
                    ],
                ],
            ],
        ]
        if let d = try? PropertyListSerialization.data(fromPropertyList: oobPlist, format: .xml, options: 0) {
            try? d.write(to: symURL)
        }
        let oobRes = probe(.custom, env: env)
        let oobNegPlist: [String: Any] = [
            "AppleSymbolicHotKeys": [
                "164": [
                    "enabled": true,
                    "value": [
                        "type": "standard",
                        "parameters": [65535, -1, 0],
                    ],
                ],
            ],
        ]
        if let d = try? PropertyListSerialization.data(fromPropertyList: oobNegPlist, format: .xml, options: 0) {
            try? d.write(to: symURL)
        }
        let oobNegRes = probe(.custom, env: env)
        let oobSafeOK = oobRes.status == .defaultFallback && oobNegRes.status == .defaultFallback

        let chatApps = tmp.appendingPathComponent("chat-apps", isDirectory: true)
        let chatHome = tmp.appendingPathComponent("chat-home", isDirectory: true)
        let chatIM = tmp.appendingPathComponent("chat-im", isDirectory: true)
        try? fm.createDirectory(at: chatApps.appendingPathComponent("Doubao.app"), withIntermediateDirectories: true)
        let bdDir = chatHome.appendingPathComponent("Library/Application Support/ByteDance/Feishu", isDirectory: true)
        try? fm.createDirectory(at: bdDir, withIntermediateDirectories: true)
        try? Data(#"{"shortcut":"Cmd+K"}"#.utf8).write(to: bdDir.appendingPathComponent("config.json"))
        let chatEnv = ProbeEnvironment(
            homeDirectory: chatHome,
            applicationsDirectory: chatApps,
            systemInputMethodsDirectory: chatIM,
            installedTISBundleIDs: []
        )
        let dbFalsePos = probe(.doubao, env: chatEnv)
        let doubaoNoFalsePos = !dbFalsePos.installed && dbFalsePos.status == .notInstalled
            && dbFalsePos.sourcePath == nil
            && recommendedDefaultTool(from: probeAll(env: chatEnv)) == .custom

        ctx.expect(oobSafeOK && doubaoNoFalsePos,
                   "回归：SymbolicHotKeys 越界键码不崩溃且豆包桌面端/无关 ByteDance 目录不误判输入法",
                   detail: "oob=\(oobSafeOK) doubao=\(dbFalsePos)")
    }
}
