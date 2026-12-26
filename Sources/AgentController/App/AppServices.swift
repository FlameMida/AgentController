import Foundation
import AppKit

// M5：把原 main.swift 的接线逻辑抽成可复用的服务容器，
// CLI 模式与 GUI 模式共用同一套接线，不复制两份。

func ts() -> String {
    let f = DateFormatter()
    f.dateFormat = "HH:mm:ss.SSS"
    return f.string(from: Date())
}

func log(_ msg: String) {
    FileHandle.standardError.write("[\(ts())] \(msg)\n".data(using: .utf8)!)
}

// MARK: - 应用存储目录（AppPaths）

enum AppPaths {
    static let appSupportName = "AgentController"
    static let legacySupportName = "MiRemote"

    static func supportDirectory(base: URL? = nil) -> URL {
        let root = base ?? FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        return root.appendingPathComponent(appSupportName, isDirectory: true)
    }

    static func legacySupportDirectory(base: URL? = nil) -> URL {
        let root = base ?? FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        return root.appendingPathComponent(legacySupportName, isDirectory: true)
    }
}

// MARK: - 配置读写（ConfigStore：UI 与 CLI 共用，路径可注入便于自测）

enum ConfigStore {
    /// 默认配置文件 URL（~/Library/Application Support/AgentController/config.json）
    static func defaultURL() -> URL {
        let dir = AppPaths.supportDirectory()
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir.appendingPathComponent("config.json")
    }

    /// 旧版 MiRemote 默认配置文件 URL（只读兼容迁移源）
    static func legacyDefaultURL() -> URL {
        AppPaths.legacySupportDirectory().appendingPathComponent("config.json")
    }

    /// 首次启动兼容迁移：若 targetURL 不存在而 legacyURL 存在，将旧配置只读复制到 targetURL
    /// （绝不删除旧文件）；若 targetURL 已存在则原样保留。返回是否执行了导入。
    @discardableResult
    static func importLegacyIfNeeded(from legacyURL: URL = legacyDefaultURL(),
                                     to targetURL: URL = defaultURL()) -> Bool {
        let fm = FileManager.default
        guard !fm.fileExists(atPath: targetURL.path),
              fm.fileExists(atPath: legacyURL.path) else { return false }
        do {
            try fm.createDirectory(at: targetURL.deletingLastPathComponent(),
                                   withIntermediateDirectories: true)
            try fm.copyItem(at: legacyURL, to: targetURL)
            log("已从旧版路径自动导入配置: \(legacyURL.path) -> \(targetURL.path)")
            return true
        } catch {
            log("自动导入旧版配置失败: \(error)")
            return false
        }
    }

    /// 读配置；解析失败返回 nil（调用方决定回退策略，原文件保留未动）。
    static func load(from url: URL) -> MappingConfig? {
        guard let data = try? Data(contentsOf: url) else { return nil }
        return try? JSONDecoder().decode(MappingConfig.self, from: data)
    }

    /// 只读加载（文件不存在或解析失败返回 nil，绝不创建文件）。
    /// 启动早期读 settings（遥控器 VID/PID、声卡名等）用——语音-only 模式不应因此落盘配置。
    static func loadIfExists(at path: String?) -> MappingConfig? {
        load(from: path.map { URL(fileURLWithPath: $0) } ?? defaultURL())
    }

    /// 目标文件存在但无法解析时把它挪到同目录备份（config.broken.json，已存在则加时间戳），
    /// 返回备份 URL；文件不存在或可正常解析返回 nil。UI 写回前调用：启动时解析失败会回退
    /// 默认配置，此后任何一次界面修改若直接覆盖，就会静默抹掉用户手写的问题文件。
    @discardableResult
    static func backupIfUnreadable(at url: URL) -> URL? {
        let fm = FileManager.default
        guard fm.fileExists(atPath: url.path), load(from: url) == nil else { return nil }
        let dir = url.deletingLastPathComponent()
        var backup = dir.appendingPathComponent("config.broken.json")
        let stamp = Int(Date().timeIntervalSince1970)
        var n = 0
        while fm.fileExists(atPath: backup.path) {
            n += 1
            backup = dir.appendingPathComponent("config.broken-\(stamp)-\(n).json")
        }
        do {
            try fm.moveItem(at: url, to: backup)
            log("配置文件无法解析，已备份到 \(backup.path) 后再写入")
            return backup
        } catch {
            log("无法解析的配置文件备份失败: \(error)")
            return nil
        }
    }

    /// 写配置（pretty + sortedKeys，便于用户手改与 diff）。
    @discardableResult
    static func save(_ config: MappingConfig, to url: URL) -> Bool {
        let enc = JSONEncoder()
        enc.outputFormatting = [.prettyPrinted, .sortedKeys]
        guard let data = try? enc.encode(config) else { return false }
        do {
            try data.write(to: url, options: .atomic)
            return true
        } catch {
            log("配置写入失败: \(error)")
            return false
        }
    }
}

func loadOrCreateConfig(at path: String? = nil) -> MappingConfig {
    let url = path.map { URL(fileURLWithPath: $0) } ?? ConfigStore.defaultURL()
    if path == nil {
        _ = ConfigStore.importLegacyIfNeeded(to: url)
    }
    if FileManager.default.fileExists(atPath: url.path) {
        if let loaded = ConfigStore.load(from: url) {
            let cfg = migrateConfigIfNeeded(loaded)
            if cfg.version != loaded.version, ConfigStore.save(cfg, to: url) {
                log("配置已升级到 v\(cfg.version)，已补齐内置 Profile（用户已有绑定保持不变）")
            }
            log("配置已加载: \(url.path)")
            return cfg
        }
        // Action 严格解码：未知 type/缺字段会走到这里。明确告知回退，绝不静默。
        log("配置解析失败，使用默认配置（原文件保留未动）: \(url.path)")
        return defaultConfig()   // 不覆盖用户的问题文件，便于修复
    }
    let cfg = defaultConfig()
    if ConfigStore.save(cfg, to: url) {
        log("已生成默认配置: \(url.path)")
    }
    return cfg
}

/// 分阶段迁移；每一阶段只执行一次，用户日后主动删除的 Profile 不会被补回。
func migrateConfigIfNeeded(_ input: MappingConfig) -> MappingConfig {
    guard input.version < MappingConfig.currentVersion else { return input }
    var cfg = input
    if cfg.version < 2 {
        if cfg.profiles["global"] == nil { cfg.profiles["global"] = [:] }
        for preset in Presets.all { Presets.apply(preset, to: &cfg) }
        // 导航交互的明确入口：菜单键点按开关导航模式。
        var menu = cfg.profiles["global"]?["menu"] ?? KeyBinding()
        menu.tap = .layerToggle(3)
        cfg.profiles["global"]?["menu"] = menu
        if cfg.settings.doubleMs < 150 { cfg.settings.doubleMs = 250 }
        cfg.version = 2
    }
    if cfg.version < 3 {
        var rules = cfg.voiceProfiles ?? [:]
        if rules["global"] == nil { rules["global"] = VoiceTriggerRule() }
        cfg.voiceProfiles = rules
        cfg.version = 3
    }
    if cfg.version < 4 {
        migrateToMentalModelV2(&cfg)
        cfg.version = 4
    }
    if cfg.version < 5 {
        // Home 双击不能连续执行两次“显示桌面”（结果是一来一回）；
        // 为双击设置独立语义后，MappingEngine 会在双击窗口内决断单/双击。
        var g = cfg.profiles["global"] ?? [:]
        var home = g["home"] ?? KeyBinding()
        home.double = .system("mission_control")
        g["home"] = home
        cfg.profiles["global"] = g
        cfg.version = 5
    }
    if cfg.version < 6 {
        // 支持 App 的预设曾把 Home/菜单基础槽改成聚焦、地址栏、字幕等语义，
        // 造成同一实体键随 App 变义。将有用的 App 专属动作搬到 TV 控制模式（层2），
        // 基础态回归 global；只处理内置支持 App，不动用户自建 Profile。
        let supported = Set(Presets.all.compactMap(\.bundleID))
        for profileName in supported {
            guard var profile = cfg.profiles[profileName] else { continue }
            for key in ["home", "menu"] {
                guard var binding = profile[key] else { continue }
                var layers = binding.layers ?? [:]
                if layers["2"] == nil {
                    if key == "home", let tap = binding.tap {
                        layers["2"] = tap
                    } else if key == "menu" {
                        // 旧媒体/演示预设的真正功能放在 hold；tap=导航层开关丢弃。
                        if let hold = binding.hold {
                            layers["2"] = hold
                        } else if let tap = binding.tap, tap != .layerToggle(3) {
                            layers["2"] = tap
                        }
                    }
                }
                binding.tap = nil
                binding.hold = nil
                binding.double = nil
                binding.layers = layers.isEmpty ? nil : layers
                profile[key] = binding
            }
            cfg.profiles[profileName] = profile
        }
        cfg.version = 6
    }
    if cfg.version < 7 {
        // Home 单按直接进入调度中心；移除双击，保证松开即触发、没有双击等待。
        var g = cfg.profiles["global"] ?? [:]
        var home = g["home"] ?? KeyBinding()
        home.tap = .system("mission_control")
        home.double = nil
        g["home"] = home
        cfg.profiles["global"] = g
        cfg.version = 7
    }
    if cfg.version < 8 {
        // v8：飞书聊天与会议是同一个 App，旧「飞书会议」预设把 tv.tap 占成静音，
        // 槽级覆盖直接盖掉 global 的「TV=进/出 App 控制模式」——结果是飞书里
        // 按 TV 只发静音、进不了控制模式，连带控制模式 HUD/提示条也永远不出现。
        // 这里把 TV 归还给控制模式，静音搬进控制模式的菜单键。
        // 只回收「值仍等于老预设」的那一条，用户改成别的一律不动。
        let bundle = "com.electron.lark"
        let legacyMute = Action.keyStroke(key: "d", mods: ["left_option", "left_shift"])
        if var profile = cfg.profiles[bundle], profile["tv"]?.tap == legacyMute {
            var tv = profile["tv"] ?? KeyBinding()
            tv.tap = nil
            profile["tv"] = tv
            var menu = profile["menu"] ?? KeyBinding()
            var layers = menu.layers ?? [:]
            if layers["2"] == nil { layers["2"] = legacyMute }   // 用户已占用则不动
            menu.layers = layers
            profile["menu"] = menu
            cfg.profiles[bundle] = profile
        }
        // 合并后的飞书预设按 slot 级补齐（force=false，不覆盖用户已设的槽位）。
        Presets.apply(Presets.feishu, to: &cfg)
        cfg.version = 8
    }
    if cfg.version < 9 {
        // v9：电源键默认重整为短按鼠标模式、长按显示器睡眠。
        // 仅迁移仍为旧默认（tap == display_sleep 且 hold == mouseMode 或 nil，或未设置 power）的配置；
        // 用户自定义绑定一律保留。
        var g = cfg.profiles["global"] ?? [:]
        let power = g["power"]
        let isLegacyDefault = power == nil
            || (power?.tap == .system("display_sleep") && (power?.hold == .mouseMode || power?.hold == nil))
        if isLegacyDefault {
            var updated = power ?? KeyBinding()
            updated.tap = .mouseMode
            updated.hold = .system("display_sleep")
            g["power"] = updated
            cfg.profiles["global"] = g
        }
        cfg.version = 9
    }
    if cfg.version < 10 {
        // v10：为 Google 遥控器扩展键补齐默认映射（仅填空位，绝不覆盖用户已有自定义绑定）。
        var g = cfg.profiles["global"] ?? [:]
        for (key, defBinding) in googleExtensionDefaultBindings() {
            var existing = g[key] ?? KeyBinding()
            SlotResolver.mergeInto(defBinding, dst: &existing, force: false)
            g[key] = existing
        }
        cfg.profiles["global"] = g
        cfg.version = 10
    }
    if cfg.version < 11 {
        // v11：多语音工具解耦——按既有 imeBundlePrefix 无损推断并补齐 toolID，
        // 绝不覆写用户已有的 keyName / modifiers / mode / imeBundlePrefix。
        var rules = cfg.voiceProfiles ?? ["global": VoiceTriggerRule()]
        if rules["global"] == nil { rules["global"] = VoiceTriggerRule() }
        for (profileName, var rule) in rules {
            if rule.toolID == nil {
                rule.toolID = VoiceToolRegistry.inferToolID(fromIMEBundlePrefix: rule.imeBundlePrefix).rawValue
            }
            rules[profileName] = rule
        }
        cfg.voiceProfiles = rules
        cfg.version = 11
    }
    if cfg.version < 12 {
        // v12：无损补齐 7 AI Agent + 4 音乐播放器 + Chrome/飞书共 13 个官方场景（仅填空位，
        // 绝不覆写用户已有自定义键位或删除旧版自定义/宿主终端 profile）。
        for preset in Presets.officialScenes {
            Presets.apply(preset, to: &cfg, force: false)
        }
        cfg.version = 12
    }
    if cfg.version < 13 {
        // v13：优化蓝牙遥控器默认长按判定阈值（350ms -> 450ms，减少短按误触长按）与
        // Chatterfly 默认防短按阈值（300ms -> 600ms，避免触发 Chatterfly 免提持续收音锁死麦克风）。
        // 仅迁移未改动的旧默认值，用户自定义阈值保持不变。
        if cfg.settings.holdMs == 350 {
            cfg.settings.holdMs = 450
        }
        if var rules = cfg.voiceProfiles {
            var changed = false
            for (profile, var rule) in rules {
                let id = rule.toolID.flatMap(VoiceToolID.init(rawValue:))
                    ?? VoiceToolRegistry.inferToolID(fromIMEBundlePrefix: rule.imeBundlePrefix)
                if id == .chatterfly, rule.minHoldMs == 300 {
                    rule.minHoldMs = 600
                    rules[profile] = rule
                    changed = true
                }
            }
            if changed { cfg.voiceProfiles = rules }
        }
        cfg.version = 13
    }
    if cfg.version < 14 {
        // v14：优化默认长按判定阈值（450ms -> 300ms，兼顾跟手与防误触），仅迁移未自改的旧默认值；
        // 新增 cmux / iTerm2 官方终端场景，归还 Zoom/腾讯会议被旧版占用的 TV 键，
        // 并为所有已存在的内置场景无损补齐调研后的高频 TV 专属模式（layers["2"]）空槽，绝不覆盖用户自改项。
        if cfg.settings.holdMs == 450 {
            cfg.settings.holdMs = 300
        }
        let legacyMeetingMute = Action.keyStroke(key: "a", mods: ["left_cmd", "left_shift"])
        let legacyMeetingVideo = Action.keyStroke(key: "v", mods: ["left_cmd", "left_shift"])
        for meetingBundle in ["us.zoom.xos", "com.tencent.meeting"] {
            guard var profile = cfg.profiles[meetingBundle], var tv = profile["tv"] else { continue }
            var changed = false
            if tv.tap == legacyMeetingMute { tv.tap = nil; changed = true }
            if tv.double == legacyMeetingVideo { tv.double = nil; changed = true }
            if changed {
                if tv.layers?.isEmpty == true { tv.layers = nil }
                if tv.tap == nil && tv.hold == nil && tv.double == nil && tv.layers == nil {
                    profile.removeValue(forKey: "tv")
                } else {
                    profile["tv"] = tv
                }
                cfg.profiles[meetingBundle] = profile
            }
        }
        // 新加入的官方终端场景（cmux / iTerm2）主动补齐；其余内置场景仅在用户尚未删除该场景时补齐空槽。
        for preset in [Presets.cmux, Presets.iTerm2] {
            Presets.apply(preset, to: &cfg, force: false)
        }
        for preset in Presets.all {
            guard let bid = preset.bundleID, cfg.profiles[bid] != nil else { continue }
            Presets.apply(preset, to: &cfg, force: false)
        }
        cfg.version = 14
    }
    if cfg.version < 15 {
        // v15：彻底移除实机单键上报不支持的 OK 组合键与层 1 引用；
        // 幂等清理所有 profile 的 layers["1"] 与各槽位（含宏步骤）中指向层 1 的动作，
        // 先将空 layers 字典归一化为 nil，再清除变空键条目（保留空 profile 字典不删场景）。
        for (profileName, profile) in cfg.profiles {
            var cleanedProfile: [String: KeyBinding] = [:]
            for (keyName, var b) in profile {
                b.tap = sanitizeLayer1Action(b.tap)
                b.hold = sanitizeLayer1Action(b.hold)
                b.double = sanitizeLayer1Action(b.double)
                if var layers = b.layers {
                    layers.removeValue(forKey: "1")
                    var cleanedLayers: [String: Action] = [:]
                    for (layerKey, act) in layers {
                        if let sanitized = sanitizeLayer1Action(act) {
                            cleanedLayers[layerKey] = sanitized
                        }
                    }
                    b.layers = cleanedLayers.isEmpty ? nil : cleanedLayers
                }
                if b.tap != nil || b.hold != nil || b.double != nil || b.layers != nil {
                    cleanedProfile[keyName] = b
                }
            }
            cfg.profiles[profileName] = cleanedProfile
        }
        cfg.version = 15
    }
    return cfg
}

/// 递归剔除指向已移除层 1 的动作引用（含宏步骤）；宏步骤变空时清空该槽位。
private func sanitizeLayer1Action(_ action: Action?) -> Action? {
    guard let action else { return nil }
    switch action {
    case .layerMomentary(1), .layerToggle(1):
        return nil
    case .macro(let steps):
        let cleaned: [MacroStep] = steps.compactMap { step in
            switch step {
            case .action(let inner):
                guard let sanitized = sanitizeLayer1Action(inner) else { return nil }
                return .action(sanitized)
            case .delay, .text:
                return step
            }
        }
        return cleaned.isEmpty ? nil : .macro(steps: cleaned)
    default:
        return action
    }
}

/// Google 遥控器（G9N9N / GY3LE）扩展键默认全局映射（defaultConfig 与 v9 -> v10 迁移共用）。
func googleExtensionDefaultBindings() -> [String: KeyBinding] {
    [
        "inputSource": KeyBinding(tap: .layerToggle(2),
                                  hold: .overlay("app_wheel")),
        "star":        KeyBinding(tap: .layerToggle(2),
                                  hold: .overlay("app_wheel")),
        "youtube":     KeyBinding(tap: .overlay("window_picker"),
                                  hold: .overlay("system_menu")),
        "netflix":     KeyBinding(tap: .focusInput,
                                  hold: .system("app_mru_back")),
        "mute":        KeyBinding(tap: .system("mute")),
        "playPause":   KeyBinding(tap: .system("play_pause")),
    ]
}

/// v4：按键心智模型 v2（DESIGN §3.1b）。系统导航键（Home/菜单/TV）的 base 槽位
/// 是心智模型的骨架，强制改写到 v2 语义；用户其余自定义（层内/手势/per-app）保留。
func migrateToMentalModelV2(_ cfg: inout MappingConfig) {
    var g = cfg.profiles["global"] ?? [:]

    var home = g["home"] ?? KeyBinding()
    home.tap = .system("mission_control")       // 单按立即进入调度中心
    home.hold = .overlay("tutorial")            // 当前 App 映射教程浮层
    home.double = nil
    g["home"] = home

    var menu = g["menu"] ?? KeyBinding()
    menu.tap = .overlay("window_picker")        // 窗口选择器浮层
    menu.hold = .overlay("system_menu")         // 完整系统功能菜单浮层
    menu.double = nil
    g["menu"] = menu

    var tv = g["tv"] ?? KeyBinding()
    tv.tap = .layerToggle(2)                    // 进/出 App 控制模式（层2 + HUD）
    tv.hold = .overlay("app_wheel")             // App 轮盘（停留式，DESIGN §3.1b）
    tv.double = nil                             // v2 双击不定义（TV 双击切层已被控制模式取代）
    // 层2 内 TV 不再直选数字：留空让 tap 回退 layerToggle(2)，保证「再按 TV 退出模式」。
    tv.layers?.removeValue(forKey: "2")
    g["tv"] = tv

    // 零同按原则（DESIGN §3.1b）：默认不再注入 OK hold=瞬时层；用户已设的 hold 保留。

    // 层2 音量± 由旧「数字 2/3 直选」改为「切 Agent（上一个/下一个标签）」。
    var volUp = g["volUp"] ?? KeyBinding()
    if volUp.tap == nil { volUp.tap = .system("volume_up") }
    if volUp.layers?["2"] == .keyStroke(key: "2", mods: []) {
        volUp.layers?["2"] = .tabJump(dir: 1, index: nil)
    }
    g["volUp"] = volUp
    var volDown = g["volDown"] ?? KeyBinding()
    if volDown.tap == nil { volDown.tap = .system("volume_down") }
    if volDown.layers?["2"] == .keyStroke(key: "3", mods: []) {
        volDown.layers?["2"] = .tabJump(dir: -1, index: nil)
    }
    g["volDown"] = volDown

    cfg.profiles["global"] = g

    // per-app 清理：旧预设的「TV 双击=layer_toggle(2)」与旧 TV tap 接线让位给控制模式。
    let staleTvTaps: [Action] = [
        .keyStroke(key: "return", mods: ["left_cmd", "left_shift"]),   // 旧 Ghostty 预设
        .keyStroke(key: "1", mods: []),                                 // 旧 Codex/Claude 桌面预设
    ]
    for (name, profile) in cfg.profiles where name != "global" {
        guard var tvB = profile["tv"] else { continue }
        if tvB.double == .layerToggle(2) { tvB.double = nil }
        if let tap = tvB.tap, staleTvTaps.contains(tap) { tvB.tap = nil }
        var p = profile
        p["tv"] = tvB
        cfg.profiles[name] = p
    }
}

/// 根据本机实测语音工具探测结果生成全新安装的全局默认语音规则（择优：Chatterfly > 豆包 > 叭哥说 > 自定义）。
func defaultVoiceRule(probes: [VoiceToolID: VoiceProbeResult]) -> VoiceTriggerRule {
    let toolID = VoiceHotkeyProber.recommendedDefaultTool(from: probes)
    let desc = VoiceToolRegistry.descriptor(for: toolID)
    let probed = probes[toolID]
    let shortcut = probed?.shortcut ?? desc.defaultShortcut
    let mode = probed?.mode ?? desc.defaultMode
    return VoiceTriggerRule(
        toolID: toolID.rawValue,
        keyName: shortcut.keyName,
        modifiers: shortcut.modifiers.isEmpty ? nil : shortcut.modifiers,
        mode: mode,
        imeBundlePrefix: desc.defaultIMEBundlePrefix,
        minHoldMs: desc.defaultMinHoldMs,
        autoProbed: true
    )
}

func defaultConfig(voiceProbes: [VoiceToolID: VoiceProbeResult]? = nil) -> MappingConfig {
    // 默认配置 = 按键心智模型 v2（DESIGN §3.1b，2026-07-19 定稿）：
    //   内容操作：方向/OK/返回原生直通（引擎保护）。
    //   同级切换：音量± = 系统音量（跟键帽一致）；控制模式内 = 切 Agent/标签。
    //   系统导航：Home 单击=调度中心（左右切桌面）、长按=映射教程浮层；
    //             菜单单击=窗口选择器浮层、长按=系统功能菜单浮层。
    //   App 专用：TV 单击=进/出 App 控制模式（层2+HUD）、长按=App 轮盘浮层（停留式）。
    //   零同按组合：单手拇指操作，「按住 A 再按 B」（OK+方向手势、OK 长按瞬时层）
    //   不进默认配置；引擎能力保留，供高级用户自配。层1 数据保留但默认无入口。
    var cfg = MappingConfig()
    let probes = voiceProbes ?? VoiceHotkeyProber.probeAll()
    cfg.voiceProfiles = ["global": defaultVoiceRule(probes: probes)]
    cfg.profiles["global"] = [
        "up":      KeyBinding(tap: .keyStroke(key: "up_arrow", mods: [])),
        "down":    KeyBinding(tap: .keyStroke(key: "down_arrow", mods: [])),
        "left":    KeyBinding(tap: .keyStroke(key: "left_arrow", mods: [])),
        "right":   KeyBinding(tap: .keyStroke(key: "right_arrow", mods: [])),
        "ok":      KeyBinding(tap: .keyStroke(key: "return", mods: [])),
        "back":    KeyBinding(tap: .keyStroke(key: "delete", mods: [])),
        "menu":    KeyBinding(tap: .overlay("window_picker"),
                              hold: .overlay("system_menu")),
        "home":    KeyBinding(tap: .system("mission_control"),
                              hold: .overlay("tutorial"),
                              double: nil),
        // TV 单击 = 进/出 App 控制模式（层2；HUD 由 GUI 随层变化显示）；
        // 长按 = App 轮盘浮层（停留式：弹出后可松手，方向选、OK/再按 TV 确认、
        // 返回取消、3s 超时自关；浮层打开期间按键走 uiCapture 路由，UI 侧实现）。
        "tv":      KeyBinding(tap: .layerToggle(2),
                              hold: .overlay("app_wheel")),
        // 电源短按 = 鼠标模式开关（开箱高频可达），长按 = 显示器睡眠（防误触熄屏）。
        "power":   KeyBinding(tap: .mouseMode, hold: .system("display_sleep")),
        "volUp":   KeyBinding(tap: .system("volume_up")),
        "volDown": KeyBinding(tap: .system("volume_down")),
        // 语音键默认长按触发语音输入，避免轻触误开麦或切走蓝牙耳机输入。
        "voice":   KeyBinding(hold: .voice),
    ]
    for (k, b) in googleExtensionDefaultBindings() {
        cfg.profiles["global"]?[k] = b
    }
    // 内置预设并入默认配置：App 控制模式绑定(层2)/多agent跳转 进 global，媒体/会议进 per-app overlay。
    // 不覆盖上面已设的槽位（apply 默认 force=false）。
    for p in Presets.all { Presets.apply(p, to: &cfg) }
    return cfg
}

// MARK: - 电平计（GUI 语音页实时电平表的数据源）

final class LevelMeterSink: PCMSink, @unchecked Sendable {
    /// 每批样本的 RMS（0…1），在 ATVV 队列上回调，消费方自行切主线程。
    var onLevel: ((Float) -> Void)?

    func streamStarted(sampleRate: Double) { onLevel?(0) }
    func write(_ samples: [Int16]) {
        guard !samples.isEmpty else { return }
        var acc = 0.0
        for s in samples { let d = Double(s); acc += d * d }
        let rms = (acc / Double(samples.count)).squareRoot() / 32768.0
        onLevel?(Float(min(1, rms)))
    }
    func streamStopped() { onLevel?(0) }
}

/// 语音键在当前配置下的触发策略：
/// - immediate：短按位（tap）绑定了 .voice，收到语音流立即开启；
/// - hold(thresholdMs)：仅长按位（hold）绑定了 .voice，需按住满阈值才切麦并触发语音工具，短按即取消；
/// - disabled：未绑定 .voice，忽略 ATVV 语音请求。
enum VoiceKeyTriggerPolicy: Equatable, Sendable {
    case immediate
    case hold(thresholdMs: Int)
    case disabled
}

// MARK: - 语音链路（M1）

final class VoiceBridgeApp: ATVVBridgeDelegate {
    private let decoder = ADPCMDecoder()
    private let post: PCMPostprocessor
    private let sink: PCMSink
    private weak var audioBridge: AudioBridge?
    private let verbose: Bool

    /// 统一串行化语音会话状态机、热切模式与延迟还麦，杜绝跨线程读写 restoreWork 或热切竞态。
    private let sessionQueue = DispatchQueue(label: "agentcontroller.voice.session")
    private var _forwardAudio: Bool
    private var _triggerVoiceTool: Bool
    private var _suspended = false
    /// 识别按键模式期间屏蔽语音链路（不切麦、不发语音工具快捷键、不接受 ATVV MIC_REQUEST）。
    private var _keyLearnActive = false
    /// 语音键触发策略（默认 immediate 保持离线单测兼容；AppServices 启动与热加载按 config 同步）。
    private var _voiceKeyPolicy: VoiceKeyTriggerPolicy = .immediate
    private var _voiceShortTapAction: Action?
    /// 实体语音键按压跟踪（HID 0x07:0x3E / 0x0C:0x0221 实时回推）。
    private var physicalVoiceDown = false
    private var physicalVoiceDownAtNs: UInt64 = 0
    private var lastShortTapCancelledAtNs: UInt64 = 0
    /// 长按门控状态：等待满 holdMs 期间暂存预卷帧，既不切默认麦克风也不发送快捷键。
    private var pendingHoldGate = false
    private var pendingHoldToken: UInt64 = 0
    private var holdGateWork: DispatchWorkItem?
    private var pendingGateInheritedRestore = false
    private var preRollFrames: [(frame: Data, sync: (predictor: Int16, stepIndex: Int)?)] = []
    private static let maxPreRollFrames = 60
    /// 暂停遥控（引擎 onSuspendChanged 接线）：暂停期间新语音会话被忽略——
    /// 不切麦克风、不触发语音工具、不转发音频、不报「语音中」。
    var suspended: Bool {
        get { sessionQueue.sync { _suspended } }
        set { sessionQueue.sync { _suspended = newValue } }
    }
    var keyLearnActive: Bool {
        get { sessionQueue.sync { _keyLearnActive } }
        set {
            sessionQueue.sync {
                _keyLearnActive = newValue
                if newValue && pendingHoldGate {
                    cancelHoldGateLocked()
                    sessionIgnored = true
                }
            }
        }
    }
    /// ATVV 收到 0x08 MIC_REQUEST 前快速查询：关闭语音模式、暂停、识别按键模式或解绑语音动作时不发 MIC_OPEN。
    var shouldAcceptATVVSession: Bool {
        sessionQueue.sync {
            !_suspended && !_keyLearnActive && (_forwardAudio || _triggerVoiceTool) && _voiceKeyPolicy != .disabled
        }
    }
    /// 本会话是否因暂停、关闭模式或短按取消被忽略（仅在 sessionQueue 读写）。
    private var sessionIgnored = false

    /// 从当前配置与生效场景解析语音键触发策略（纯函数，供运行时与自测复用）。
    static func resolveVoiceKeyPolicy(config: MappingConfig, profile: String) -> VoiceKeyTriggerPolicy {
        let b = SlotResolver.binding(in: config, profile: profile, key: .voice)
        if b?.tap == .voice { return .immediate }
        if b?.hold == .voice { return .hold(thresholdMs: max(150, config.settings.holdMs)) }
        return .disabled
    }

    static func resolveVoiceShortTapAction(config: MappingConfig, profile: String) -> Action? {
        guard let tap = SlotResolver.binding(in: config, profile: profile, key: .voice)?.tap,
              tap != .voice, tap != .none else { return nil }
        return tap
    }

    func setVoiceKeyBinding(policy: VoiceKeyTriggerPolicy, shortTapAction: Action?) {
        sessionQueue.sync {
            _voiceKeyPolicy = policy
            _voiceShortTapAction = shortTapAction
        }
    }

    /// 语音会话计划（纯函数，供 self-test）：
    /// - suspended 或 off：全关；
    /// - remoteMic (forwardAudio=true)：切默认输入到 BlackHole + 触发语音工具 + 转发 PCM；
    /// - macMic (forwardAudio=false, triggerVoiceTool=true)：仅触发语音工具，严禁切麦或转发远程 PCM。
    static func sessionPlan(forwardAudio: Bool, triggerVoiceTool: Bool, suspended: Bool)
        -> (switchMic: Bool, trigger: Bool, forwardAudio: Bool) {
        if suspended { return (false, false, false) }
        return (forwardAudio, triggerVoiceTool, forwardAudio)
    }

    var forwardAudio: Bool {
        get { sessionQueue.sync { _forwardAudio } }
        set { sessionQueue.sync { _forwardAudio = newValue } }
    }

    var triggerVoiceTool: Bool {
        get { sessionQueue.sync { _triggerVoiceTool } }
        set { sessionQueue.sync { _triggerVoiceTool = newValue } }
    }

    static func clampedGainDB(_ dB: Double) -> Double {
        guard dB.isFinite else { return 0.0 }
        return min(max(dB, -6.0), 18.0)
    }

    /// 实时更新 PCM 输入增益（主线程安全调用，钳位至 -6...+18 dB 并防护 NaN/Inf）。
    func setGain(dB: Double) {
        post.setGain(dB: Self.clampedGainDB(dB))
    }

    /// 实时切换语音模式：串行化切断在途音频转发、立即结束待还原窗口并释放热键，绝不滞留外放或卡键。
    func applyVoiceMode(forwardAudio: Bool, triggerVoiceTool: Bool) {
        sessionQueue.sync {
            _forwardAudio = forwardAudio
            _triggerVoiceTool = triggerVoiceTool
            if !forwardAudio && !triggerVoiceTool && pendingHoldGate {
                cancelHoldGateLocked()
                sessionIgnored = true
            }
            if !forwardAudio {
                pendingMicSwitch = false
                if sessionForwardAudio {
                    sessionForwardAudio = false
                    audioBridge?.stopImmediately()
                    sink.streamStopped()
                    log("语音模式切离遥控器麦克风，已立即切断音频转发")
                }
                let hadPendingRestore = restoreWork.map { !$0.isCancelled } ?? false
                if sessionSwitchedMic || hadPendingRestore {
                    sessionSwitchedMic = false
                    restoreWork?.cancel()
                    restoreWork = nil
                    micRestoreHandler()
                    log("默认麦克风已立即还原")
                }
            }
            if !triggerVoiceTool {
                pendingTrigger = false
                if sessionTrigger && triggered {
                    sessionTrigger = false
                    triggered = false
                    triggerEndHandler()
                }
            }
        }
    }

    /// 会话锁存（sessionQueue 保护）：一次语音会话实际执行过的操作。stop/结束只按锁存
    /// 状态对称清理——会话中把模式切到 off/macMic 不能跳过已做操作的回滚。
    private var sessionActive = false
    private var sessionForwardAudio = false
    private var sessionSwitchedMic = false
    private var sessionTrigger = false

    /// GUI 状态反馈钩子（ATVV/session 队列回调）。
    var onConnection: ((Bool, String?) -> Void)?
    var onVoiceActive: ((Bool) -> Void)?
    /// GUI 注入：在一次语音会话开始时，按最近的前台 App 解析快捷键。
    var resolveTriggerConfig: (() -> VoiceTriggerConfig)?
    /// 主动通知 ATVVBridge 发送 MIC_CLOSE（短按取消或解绑时立刻关麦）。
    var onRequestStopATVV: ((String) -> Void)?
    /// 实体语音键松开时通知 ATVVBridge 准备收尾停麦（防止 click-to-talk 固件持续保活占用麦克风）。
    var onPhysicalVoiceRelease: ((Int) -> Void)?
    /// 语音键绑了非语音短按动作时，在短按取消语音后补发该短按动作。
    var onVoiceShortTapAction: ((Action) -> Void)?

    /// 语音会话期间默认麦克风的切换目标（默认精确绑定 BlackHole2ch_UID）。
    private let micDeviceName: String?
    private let micEngageHandler: () -> DefaultInput.EngageResult
    private let micRestoreHandler: () -> Void
    private let triggerBeginHandler: (VoiceTriggerConfig?) -> Void
    private let triggerEndHandler: () -> Void
    /// 默认输入从外接设备（如 AirPods）刚切向 BlackHole 后的 HAL 稳定等待（毫秒），
    /// 保证语音工具收到热键时 CoreAudio 默认输入通知已生效，不会仍抢占 AirPods 麦克风。
    private let micSwitchSettleMs: Int

    init(outputName: String?, wavPath: String?, gainDB: Double, verbose: Bool,
         forwardAudio: Bool, triggerVoiceTool: Bool, micDeviceName: String? = nil,
         extraSink: PCMSink? = nil,
         primarySink: PCMSink? = nil,
         micEngage: (() -> Bool)? = nil,
         micEngageDetailed: (() -> DefaultInput.EngageResult)? = nil,
         micSwitchSettleMs: Int? = nil,
         micRestore: (() -> Void)? = nil,
         onTriggerBegin: ((VoiceTriggerConfig?) -> Void)? = nil,
         onTriggerEnd: (() -> Void)? = nil) {
        self.post = PCMPostprocessor(gainDB: gainDB)
        self.verbose = verbose
        self._forwardAudio = forwardAudio
        self._triggerVoiceTool = triggerVoiceTool
        self.micDeviceName = micDeviceName
        if let micEngageDetailed {
            self.micEngageHandler = micEngageDetailed
            self.micSwitchSettleMs = micSwitchSettleMs ?? 0
        } else if let micEngage {
            self.micEngageHandler = { micEngage() ? .switched(previous: nil) : .failed }
            self.micSwitchSettleMs = micSwitchSettleMs ?? 0
        } else {
            self.micEngageHandler = { DefaultInput.engageDetailed(deviceName: micDeviceName) }
            self.micSwitchSettleMs = micSwitchSettleMs ?? 100
        }
        self.micRestoreHandler = micRestore ?? { DefaultInput.restore() }
        self.triggerBeginHandler = onTriggerBegin ?? { VoiceTrigger.begin(config: $0) }
        self.triggerEndHandler = onTriggerEnd ?? { VoiceTrigger.end() }

        var sinks: [PCMSink] = []
        if let primarySink {
            sinks.append(primarySink)
        } else {
            let bridge = AudioBridge(target: AudioOutputTarget.forConfiguredName(outputName))
            self.audioBridge = bridge
            sinks.append(bridge)
        }
        if let wavPath {
            sinks.append(WAVSink(url: URL(fileURLWithPath: wavPath)))
        }
        if let extraSink { sinks.append(extraSink) }
        self.sink = sinks.count == 1 ? sinks[0] : TeeSink(sinks)
    }

    func atvvLog(_ message: String) {
        if verbose { log(message) }
    }

    func atvvConnected(deviceName: String) {
        log("已连接: \(deviceName)")
        print("READY")
        onConnection?(true, deviceName)
    }

    func atvvDisconnected(error: String?) {
        log("断开连接\(error.map { ": \($0)" } ?? "")（自动重连中）")
        onConnection?(false, nil)
    }

    /// 实体语音键按下/松开回推（来自 HIDEngine，独立于 ATVV 控制帧）：
    /// 1) 长按策略下未满阈值即松开 → 立即中止预卷并通知遥控器 MIC_CLOSE，零切麦、零误触发语音输入；
    /// 2) 语音已激活后松开 → 通知 ATVVBridge 在短暂尾音后主动 MIC_CLOSE，避免固件保活使麦克风常亮。
    func handlePhysicalVoiceKey(isDown: Bool, nowNs: UInt64 = DispatchTime.now().uptimeNanoseconds) {
        var stopReason: String?
        var releaseTailMs: Int?
        var shortTapAction: Action?
        sessionQueue.sync {
            if _keyLearnActive {
                if !isDown { physicalVoiceDown = false }
                return
            }
            if isDown {
                physicalVoiceDown = true
                physicalVoiceDownAtNs = nowNs
                lastShortTapCancelledAtNs = 0
                return
            }
            let heldMs = physicalVoiceDown && nowNs >= physicalVoiceDownAtNs
                ? Int((nowNs - physicalVoiceDownAtNs) / 1_000_000)
                : Int.max
            physicalVoiceDown = false

            if case .hold(let thresholdMs) = _voiceKeyPolicy {
                if pendingHoldGate || (!sessionActive && heldMs < thresholdMs) {
                    let wasGated = pendingHoldGate
                    cancelHoldGateLocked()
                    if wasGated {
                        sessionIgnored = true
                    }
                    lastShortTapCancelledAtNs = nowNs
                    stopReason = "短按未达长按阈值 (\(heldMs)ms < \(thresholdMs)ms)"
                    shortTapAction = _voiceShortTapAction
                    log("语音键短按 \(heldMs)ms < \(thresholdMs)ms，已取消本次语音输入")
                    return
                }
            }

            if sessionActive {
                releaseTailMs = 180
            }
        }
        if let reason = stopReason {
            onRequestStopATVV?(reason)
        }
        if let tail = releaseTailMs {
            onPhysicalVoiceRelease?(tail)
        }
        if let action = shortTapAction {
            onVoiceShortTapAction?(action)
        }
    }

    private func cancelHoldGateLocked() {
        pendingHoldGate = false
        pendingHoldToken &+= 1
        holdGateWork?.cancel()
        holdGateWork = nil
        preRollFrames.removeAll(keepingCapacity: false)
        if pendingGateInheritedRestore {
            pendingGateInheritedRestore = false
            micRestoreHandler()
        }
    }

    func atvvVoiceStarted() {
        var stopReason: String?
        let notifyActive: Bool = sessionQueue.sync {
            let plan = Self.sessionPlan(forwardAudio: _forwardAudio,
                                        triggerVoiceTool: _triggerVoiceTool,
                                        suspended: _suspended || _keyLearnActive)
            let hadPendingRestore = restoreWork.map { !$0.isCancelled } ?? false
            let policyAllows = _voiceKeyPolicy != .disabled
            sessionIgnored = (!plan.forwardAudio && !plan.trigger) || !policyAllows
            if sessionIgnored {
                if hadPendingRestore {
                    restoreWork?.cancel()
                    restoreWork = nil
                    micRestoreHandler()
                }
                if !policyAllows {
                    stopReason = "语音键未绑定语音输入"
                }
                log("语音开始（已暂停、关闭语音模式或未绑定语音动作，忽略本次会话）")
                return false
            }

            // 短按松开先于 0x04 AUDIO_START 到达的竞态防护：600ms 内的迟到流直接拒绝并关麦。
            if case .hold = _voiceKeyPolicy, !physicalVoiceDown, lastShortTapCancelledAtNs > 0 {
                let nowNs = DispatchTime.now().uptimeNanoseconds
                if nowNs >= lastShortTapCancelledAtNs, (nowNs - lastShortTapCancelledAtNs) < 600_000_000 {
                    sessionIgnored = true
                    stopReason = "短按迟到流立即关闭"
                    log("语音开始被拦截（实体语音键已在长按阈值前松开）")
                    return false
                }
            }

            restoreWork?.cancel()
            restoreWork = nil
            // 若新会话不需要虚拟声卡（macMic）但上一会话仍在 1.2s 还麦窗口内，必须立刻还原，
            // 绝不可把系统默认输入滞留在无音频流入的 BlackHole 2ch。
            var inheritedMicRestore = false
            if hadPendingRestore {
                if plan.switchMic {
                    inheritedMicRestore = true
                } else {
                    micRestoreHandler()
                }
            }

            // 长按触发策略：先进入门控预卷窗，待满 holdMs 且未松手再真正切麦并唤醒语音工具。
            if case .hold(let thresholdMs) = _voiceKeyPolicy {
                let nowNs = DispatchTime.now().uptimeNanoseconds
                let elapsedMs = (physicalVoiceDown && nowNs >= physicalVoiceDownAtNs)
                    ? Int((nowNs - physicalVoiceDownAtNs) / 1_000_000)
                    : 0
                let remainingMs = max(0, thresholdMs - elapsedMs)
                if remainingMs > 0 {
                    pendingHoldGate = true
                    pendingHoldToken &+= 1
                    let token = pendingHoldToken
                    pendingGateInheritedRestore = inheritedMicRestore
                    preRollFrames.removeAll(keepingCapacity: true)
                    let work = DispatchWorkItem { [weak self] in
                        self?.completeHoldGateIfStillPending(token: token)
                    }
                    holdGateWork = work
                    sessionQueue.asyncAfter(deadline: .now() + .milliseconds(remainingMs), execute: work)
                    log("语音开始进入长按门控（剩余 \(remainingMs)ms，等待确认）")
                    return false
                }
            }

            log("语音开始")
            beginImmediateSessionLocked(plan: plan, inheritedMicRestore: inheritedMicRestore)
            return true
        }
        if let reason = stopReason {
            onRequestStopATVV?(reason)
        }
        if notifyActive {
            onVoiceActive?(true)
        }
    }

    private func beginImmediateSessionLocked(plan: (switchMic: Bool, trigger: Bool, forwardAudio: Bool),
                                             inheritedMicRestore: Bool) {
        sessionActive = true
        sessionForwardAudio = plan.forwardAudio
        sessionSwitchedMic = inheritedMicRestore
        sessionTrigger = plan.trigger
        pendingMicSwitch = plan.switchMic
        pendingTrigger = plan.trigger
        triggered = false
        if plan.forwardAudio {
            decoder.reset(predictor: 0, stepIndex: 0)
            post.reset()
            sink.streamStarted(sampleRate: 16000)
        }
    }

    /// 长按门控到期后正式激活语音会话：切麦（带 HAL 稳定窗）→ 触发语音工具 → 启动音频桥并回放预卷帧。
    private func completeHoldGateIfStillPending(token: UInt64) {
        guard pendingHoldGate, pendingHoldToken == token else { return }
        pendingHoldGate = false
        holdGateWork = nil
        let inheritedRestore = pendingGateInheritedRestore
        pendingGateInheritedRestore = false
        let buffered = preRollFrames
        preRollFrames.removeAll(keepingCapacity: false)

        let plan = Self.sessionPlan(forwardAudio: _forwardAudio,
                                    triggerVoiceTool: _triggerVoiceTool,
                                    suspended: _suspended)
        guard plan.forwardAudio || plan.trigger else {
            if inheritedRestore { micRestoreHandler() }
            sessionIgnored = true
            return
        }
        log("语音长按已确认，正式开启语音会话（回放预卷 \(buffered.count) 帧）")
        beginImmediateSessionLocked(plan: plan, inheritedMicRestore: inheritedRestore)
        engageMicAndTriggerIfPendingLocked()
        if sessionForwardAudio {
            for item in buffered {
                if let sync = item.sync {
                    decoder.reset(predictor: sync.predictor, stepIndex: sync.stepIndex)
                }
                sink.write(post.process(decoder.decode(item.frame)))
            }
        }
        // 在当前回调外通知 UI，避免持有队列重入
        let notify = onVoiceActive
        DispatchQueue.global(qos: .userInitiated).async { notify?(true) }
    }

    private func engageMicAndTriggerIfPendingLocked() {
        let doMic = pendingMicSwitch
        let doTrig = pendingTrigger
        pendingMicSwitch = false
        pendingTrigger = false
        if doTrig { triggered = true }

        var switchedFromOther = false
        if doMic {
            let result = micEngageHandler()
            switch result {
            case .alreadyTarget:
                sessionSwitchedMic = true
                log("默认麦克风已在目标 \(micDeviceName ?? CoreAudioDevices.blackHole2chUID)")
            case .switched:
                sessionSwitchedMic = true
                switchedFromOther = true
                log("默认麦克风 → \(micDeviceName ?? CoreAudioDevices.blackHole2chUID)")
            case .failed:
                log("切换默认麦克风失败（未找到 \(micDeviceName ?? CoreAudioDevices.blackHole2chUID)，未装虚拟声卡？语音出字不可用，按键功能不受影响）")
            }
        }
        // 外接蓝牙耳机（如 AirPods）切向 BlackHole 后给 CoreAudio 通知留短暂稳定窗，再发送语音工具快捷键。
        if switchedFromOther && doTrig && micSwitchSettleMs > 0 {
            usleep(useconds_t(micSwitchSettleMs) * 1000)
        }
        if doTrig {
            triggerBeginHandler(resolveTriggerConfig?())
        }
    }

    private var restoreWork: DispatchWorkItem?
    private var pendingMicSwitch = false
    private var pendingTrigger = false
    private var triggered = false

    func atvvVoiceStopped() {
        let notifyInactive: Bool = sessionQueue.sync {
            if pendingHoldGate {
                cancelHoldGateLocked()
                log("语音在长按门控期内结束，已取消")
                return false
            }
            if sessionIgnored {
                sessionIgnored = false
                log("语音结束（已忽略）")
                return false
            }
            guard sessionActive || sessionSwitchedMic || triggered else {
                return false
            }
            log("语音结束")
            pendingMicSwitch = false
            pendingTrigger = false
            let didForward = sessionForwardAudio
            let didSwitch = sessionSwitchedMic
            let didTriggerRole = sessionTrigger
            let didFireTrigger = triggered
            sessionActive = false
            sessionForwardAudio = false
            sessionSwitchedMic = false
            sessionTrigger = false
            triggered = false

            if didTriggerRole && didFireTrigger {
                triggerEndHandler()
            }
            if didSwitch {
                // 延迟还原麦克风：给识别收尾留 1.2s，期间听到的是 BlackHole 静音而非环境音；
                // 回调排回 sessionQueue，与 applyVoiceMode / 新会话严格串行。
                let restoreFn = micRestoreHandler
                var workRef: DispatchWorkItem?
                let work = DispatchWorkItem { [weak self] in
                    guard let self, let current = workRef, self.restoreWork === current else { return }
                    self.restoreWork = nil
                    restoreFn()
                    log("默认麦克风已还原")
                }
                workRef = work
                restoreWork = work
                sessionQueue.asyncAfter(deadline: .now() + 1.2, execute: work)
            }
            if didForward {
                sink.streamStopped()
            }
            return true
        }
        if notifyInactive {
            onVoiceActive?(false)
        }
    }

    /// 服务停止兜底：语音会话仍在进行时按锁存状态强制收尾
    ///（松开触发键、还原默认麦克风），防止 stop 后修饰键粘住/麦克风停在 BlackHole。
    func forceEndSessionIfActive() {
        let (wasActive, needRestore): (Bool, Bool) = sessionQueue.sync {
            cancelHoldGateLocked()
            sessionIgnored = false
            let hadPendingMicRestore = restoreWork.map { !$0.isCancelled } ?? false
            restoreWork?.cancel()
            restoreWork = nil
            pendingMicSwitch = false
            pendingTrigger = false
            let active = sessionActive
            let didForward = sessionForwardAudio
            let didSwitch = sessionSwitchedMic
            sessionActive = false
            sessionForwardAudio = false
            sessionSwitchedMic = false
            sessionTrigger = false
            triggered = false
            if active {
                log("服务停止：语音会话仍在进行，强制收尾")
                if didForward {
                    audioBridge?.stopImmediately()
                    sink.streamStopped()
                }
            }
            return (active, didSwitch || hadPendingMicRestore)
        }
        if wasActive {
            onVoiceActive?(false)
        }
        // 即使 ATVV 已先发 VoiceStopped，普通 end 仍可能在等待最短按住/去抖；
        // 服务停止必须无条件取消延迟并同步补 keyUp/恢复输入法。
        VoiceTrigger.shutdown()
        if needRestore {
            micRestoreHandler()
        }
    }

    func atvvAudioFrame(_ frame: Data, sync: (predictor: Int16, stepIndex: Int)?) {
        sessionQueue.sync {
            if pendingHoldGate {
                if preRollFrames.count < Self.maxPreRollFrames {
                    preRollFrames.append((frame: frame, sync: sync))
                }
                return
            }
            if sessionIgnored { return }
            engageMicAndTriggerIfPendingLocked()
            guard sessionForwardAudio else { return }
            if let sync {
                decoder.reset(predictor: sync.predictor, stepIndex: sync.stepIndex)
            }
            sink.write(post.process(decoder.decode(frame)))
        }
    }

    static func selfCheck(into ctx: TestContext) {
        final class RecordingSink: PCMSink {
            var starts = 0
            var stops = 0
            var writtenSamples: [[Int16]] = []
            func streamStarted(sampleRate: Double) { starts += 1 }
            func write(_ samples: [Int16]) { writtenSamples.append(samples) }
            func streamStopped() { stops += 1 }
        }

        // 1) sessionPlan 四态验证
        let pRemote = sessionPlan(forwardAudio: true, triggerVoiceTool: true, suspended: false)
        let pMac = sessionPlan(forwardAudio: false, triggerVoiceTool: true, suspended: false)
        let pOff = sessionPlan(forwardAudio: false, triggerVoiceTool: false, suspended: false)
        let pSusp = sessionPlan(forwardAudio: true, triggerVoiceTool: true, suspended: true)
        let planOK = pRemote == (true, true, true)
            && pMac == (false, true, false)
            && pOff == (false, false, false)
            && pSusp == (false, false, false)

        // 2) macMic 模式绝不启动 sink、不转发样本、不切默认麦克风，仅触发语音工具
        let macSink = RecordingSink()
        var macMicEngaged = 0
        var macTrigBegins = 0
        var macTrigEnds = 0
        let macApp = VoiceBridgeApp(
            outputName: nil, wavPath: nil, gainDB: 0, verbose: false,
            forwardAudio: false, triggerVoiceTool: true,
            primarySink: macSink,
            micEngage: { macMicEngaged += 1; return true },
            micRestore: {},
            onTriggerBegin: { _ in macTrigBegins += 1 },
            onTriggerEnd: { macTrigEnds += 1 }
        )
        let sampleFrame = Data([0x77, 0x77, 0x77, 0x77])
        macApp.atvvVoiceStarted()
        macApp.atvvAudioFrame(sampleFrame, sync: (predictor: 1000, stepIndex: 10))
        macApp.atvvVoiceStopped()
        let macModeOK = macSink.starts == 0 && macSink.writtenSamples.isEmpty && macSink.stops == 0
            && macMicEngaged == 0 && macTrigBegins == 1 && macTrigEnds == 1

        // 3) 会话中途从 remoteMic 切到 macMic 立即切断转发并还原默认输入，后续帧丢弃
        let liveSink = RecordingSink()
        var liveMicEngaged = 0
        var liveMicRestored = 0
        let liveApp = VoiceBridgeApp(
            outputName: nil, wavPath: nil, gainDB: 0, verbose: false,
            forwardAudio: true, triggerVoiceTool: true,
            primarySink: liveSink,
            micEngage: { liveMicEngaged += 1; return true },
            micRestore: { liveMicRestored += 1 },
            onTriggerBegin: { _ in },
            onTriggerEnd: {}
        )
        liveApp.atvvVoiceStarted()
        liveApp.atvvAudioFrame(sampleFrame, sync: (predictor: 1000, stepIndex: 10))
        let writesBeforeCut = liveSink.writtenSamples.count
        liveApp.applyVoiceMode(forwardAudio: false, triggerVoiceTool: true)
        liveApp.atvvAudioFrame(sampleFrame, sync: nil)
        liveApp.atvvVoiceStopped()
        let midCutOK = liveSink.starts == 1
            && writesBeforeCut == 1
            && liveSink.writtenSamples.count == 1
            && liveSink.stops == 1
            && liveMicEngaged == 1
            && liveMicRestored == 1

        ctx.expect(planOK && macModeOK && midCutOK,
                   "切至 Mac 麦克风或关闭模式立即切断转发",
                   detail: "plan=\(planOK) mac=\(macModeOK) midCut=\(midCutOK) liveStops=\(liveSink.stops) writes=\(liveSink.writtenSamples.count)")

        // 4) 实时增益热更新（0 dB -> +6 dB 峰值约放大 2x）
        let gainSink = RecordingSink()
        let gainApp = VoiceBridgeApp(
            outputName: nil, wavPath: nil, gainDB: 0, verbose: false,
            forwardAudio: true, triggerVoiceTool: false,
            primarySink: gainSink,
            micEngage: { true },
            micRestore: {},
            onTriggerBegin: { _ in },
            onTriggerEnd: {}
        )
        gainApp.atvvVoiceStarted()
        gainApp.atvvAudioFrame(Data([0x22, 0x22, 0x22, 0x22]), sync: (predictor: 2000, stepIndex: 5))
        let peak0 = gainSink.writtenSamples.last?.map { abs(Int($0)) }.max() ?? 0
        gainApp.setGain(dB: 6.0)
        gainApp.atvvAudioFrame(Data([0x22, 0x22, 0x22, 0x22]), sync: (predictor: 2000, stepIndex: 5))
        let peak6 = gainSink.writtenSamples.last?.map { abs(Int($0)) }.max() ?? 0
        gainApp.atvvVoiceStopped()
        let ratio = peak0 > 0 ? Double(peak6) / Double(peak0) : 0
        ctx.expect(peak0 > 500 && ratio > 1.75 && ratio < 2.25,
                   "语音输入增益实时热更新",
                   detail: "peak0=\(peak0) peak6=\(peak6) ratio=\(String(format: "%.2f", ratio))")

        // 5) 审查回归：1.2s 还原窗口切至 macMic 立即还麦 + remoteMic -> off 中途释放热键 + NaN/超界增益钳位 + 空 voiceOutputDevice 不回退扬声器
        let restoreWinSink = RecordingSink()
        var rwRestores = 0
        var rwEngages = 0
        var rwTrigBegins = 0
        var rwTrigEnds = 0
        let rwApp = VoiceBridgeApp(
            outputName: nil, wavPath: nil, gainDB: 0, verbose: false,
            forwardAudio: true, triggerVoiceTool: true,
            primarySink: restoreWinSink,
            micEngage: { rwEngages += 1; return true },
            micRestore: { rwRestores += 1 },
            onTriggerBegin: { _ in rwTrigBegins += 1 },
            onTriggerEnd: { rwTrigEnds += 1 }
        )
        rwApp.atvvVoiceStarted()
        rwApp.atvvAudioFrame(sampleFrame, sync: (predictor: 1000, stepIndex: 10))
        rwApp.atvvVoiceStopped() // 此时进入 1.2s 延迟还麦窗口，rwRestores 仍为 0
        rwApp.applyVoiceMode(forwardAudio: false, triggerVoiceTool: true) // 立即切到 macMic
        let restoredImmediatelyOnSwitch = rwRestores == 1
        // 紧接着在 macMic 下开麦，绝不可继承或再次切换 BlackHole
        rwApp.atvvVoiceStarted()
        rwApp.atvvAudioFrame(sampleFrame, sync: (predictor: 1000, stepIndex: 10))
        rwApp.atvvVoiceStopped()
        let macAfterSwitchOK = restoredImmediatelyOnSwitch && rwEngages == 1 && rwRestores == 1
            && rwTrigBegins == 2 && rwTrigEnds == 2

        // remoteMic 会话中途切到 off：立刻释放热键、停音频、还麦，随后 atvvVoiceStopped 不二次触发
        let offSink = RecordingSink()
        var offRestores = 0
        var offTrigBegins = 0
        var offTrigEnds = 0
        let offApp = VoiceBridgeApp(
            outputName: nil, wavPath: nil, gainDB: 0, verbose: false,
            forwardAudio: true, triggerVoiceTool: true,
            primarySink: offSink,
            micEngage: { true },
            micRestore: { offRestores += 1 },
            onTriggerBegin: { _ in offTrigBegins += 1 },
            onTriggerEnd: { offTrigEnds += 1 }
        )
        offApp.atvvVoiceStarted()
        offApp.atvvAudioFrame(sampleFrame, sync: (predictor: 1000, stepIndex: 10))
        offApp.applyVoiceMode(forwardAudio: false, triggerVoiceTool: false)
        let cutAllImmediately = offSink.stops == 1 && offRestores == 1 && offTrigBegins == 1 && offTrigEnds == 1
        offApp.atvvVoiceStopped()
        let noDoubleEnd = offSink.stops == 1 && offRestores == 1 && offTrigEnds == 1

        // 增益 NaN 防护与 -6...18 dB 钳位
        gainApp.setGain(dB: .nan)
        gainApp.setGain(dB: 40.0) // 钳位到 +18 dB (≈ 7.94x)
        let clampedProc = PCMPostprocessor(gainDB: .nan)
        let nanOut = clampedProc.process([1000, 1000, 1000])
        let nanSafeOK = nanOut.count == 3 && nanOut.allSatisfy { $0 > 500 && $0 < 1500 }
        gainApp.atvvVoiceStarted()
        gainApp.atvvAudioFrame(Data([0x22, 0x22, 0x22, 0x22]), sync: (predictor: 200, stepIndex: 1))
        let peakClamped = gainSink.writtenSamples.last?.map { abs(Int($0)) }.max() ?? 0
        gainApp.setGain(dB: 18.0)
        gainApp.atvvAudioFrame(Data([0x22, 0x22, 0x22, 0x22]), sync: (predictor: 200, stepIndex: 1))
        let peak18 = gainSink.writtenSamples.last?.map { abs(Int($0)) }.max() ?? 0
        gainApp.atvvVoiceStopped()
        let gainClampedOK = nanSafeOK && peak18 > 0 && abs(peakClamped - peak18) <= 2

        // config.json 空 voiceOutputDevice 绝不落回系统扬声器
        let emptyCfgOutput = AppServices.resolveConfiguredOutputName(cliExplicit: false, cliOutput: nil, settingsDevice: "   ")
        let explicitCliEmpty = AppServices.resolveConfiguredOutputName(cliExplicit: true, cliOutput: "", settingsDevice: nil)
        let emptyOutputSafeOK = emptyCfgOutput == nil
            && AudioOutputTarget.forConfiguredName(emptyCfgOutput) == .deviceUID(CoreAudioDevices.blackHole2chUID)
            && explicitCliEmpty == ""

        ctx.expect(macAfterSwitchOK && cutAllImmediately && noDoubleEnd && gainClampedOK && emptyOutputSafeOK,
                   "回归：还原窗切 macMic、切 off 释放热键、NaN/超界增益钳位与空声卡名不外放",
                   detail: "macAfter=\(macAfterSwitchOK)(r=\(rwRestores)) cutOff=\(cutAllImmediately)/\(noDoubleEnd) gain=\(gainClampedOK)(c=\(peakClamped),p18=\(peak18)) out=\(emptyOutputSafeOK)")

        // 6) 语音键短按门控、预卷重放、松开停麦与外接输入切换稳定等待（#1 / #2 / #8）
        let defCfg = defaultConfig()
        let defPolicy = resolveVoiceKeyPolicy(config: defCfg, profile: "global")
        var tapCfg = defCfg
        tapCfg.profiles["global"]?["voice"] = KeyBinding(tap: .voice)
        let tapPolicy = resolveVoiceKeyPolicy(config: tapCfg, profile: "global")
        var unboundCfg = defCfg
        unboundCfg.profiles["global"]?["voice"] = KeyBinding()
        let unboundPolicy = resolveVoiceKeyPolicy(config: unboundCfg, profile: "global")
        let policyOK = defPolicy == .hold(thresholdMs: 300)
            && tapPolicy == .immediate
            && unboundPolicy == .disabled

        // 6a) 长按策略下短按（120ms < 450ms）：零切麦、零触发语音工具、零推音频，主动发 MIC_CLOSE 并补发短按动作
        let shortSink = RecordingSink()
        var shortMicEngages = 0
        var shortTrigBegins = 0
        var shortStopReasons: [String] = []
        var shortFallbackActions: [Action] = []
        let shortApp = VoiceBridgeApp(
            outputName: nil, wavPath: nil, gainDB: 0, verbose: false,
            forwardAudio: true, triggerVoiceTool: true,
            primarySink: shortSink,
            micEngageDetailed: { shortMicEngages += 1; return .switched(previous: 42) },
            micSwitchSettleMs: 0,
            micRestore: {},
            onTriggerBegin: { _ in shortTrigBegins += 1 },
            onTriggerEnd: {}
        )
        shortApp.setVoiceKeyBinding(policy: .hold(thresholdMs: 450), shortTapAction: .system("spotlight"))
        shortApp.onRequestStopATVV = { shortStopReasons.append($0) }
        shortApp.onVoiceShortTapAction = { shortFallbackActions.append($0) }
        let t0Ns = DispatchTime.now().uptimeNanoseconds
        shortApp.handlePhysicalVoiceKey(isDown: true, nowNs: t0Ns)
        shortApp.atvvVoiceStarted()
        shortApp.atvvAudioFrame(sampleFrame, sync: (predictor: 1000, stepIndex: 10))
        shortApp.handlePhysicalVoiceKey(isDown: false, nowNs: t0Ns + 120_000_000)
        shortApp.atvvVoiceStopped()
        let shortCancelOK = shortMicEngages == 0
            && shortTrigBegins == 0
            && shortSink.starts == 0
            && shortSink.writtenSamples.isEmpty
            && shortStopReasons.count == 1
            && shortFallbackActions == [.system("spotlight")]

        // 6b) 长按超过阈值（测试阈值 50ms）：先缓冲预卷帧，达阈值后切麦并重放预卷帧、触发语音工具；松开后发出停麦尾音回调
        let holdSink = RecordingSink()
        let holdLock = NSLock()
        var holdMicEngages = 0
        var holdTrigBegins = 0
        var holdTrigEnds = 0
        var releaseTails: [Int] = []
        let trigSem = DispatchSemaphore(value: 0)
        let holdApp = VoiceBridgeApp(
            outputName: nil, wavPath: nil, gainDB: 0, verbose: false,
            forwardAudio: true, triggerVoiceTool: true,
            primarySink: holdSink,
            micEngageDetailed: {
                holdLock.lock(); holdMicEngages += 1; holdLock.unlock()
                return .switched(previous: 77)
            },
            micSwitchSettleMs: 10,
            micRestore: {},
            onTriggerBegin: { _ in
                holdLock.lock(); holdTrigBegins += 1; holdLock.unlock()
                trigSem.signal()
            },
            onTriggerEnd: {
                holdLock.lock(); holdTrigEnds += 1; holdLock.unlock()
            }
        )
        holdApp.setVoiceKeyBinding(policy: .hold(thresholdMs: 50), shortTapAction: nil)
        holdApp.onPhysicalVoiceRelease = { tail in
            holdLock.lock(); releaseTails.append(tail); holdLock.unlock()
        }
        let h0Ns = DispatchTime.now().uptimeNanoseconds
        holdApp.handlePhysicalVoiceKey(isDown: true, nowNs: h0Ns)
        holdApp.atvvVoiceStarted()
        holdApp.atvvAudioFrame(sampleFrame, sync: (predictor: 1200, stepIndex: 10))
        let gatedBeforeThreshold = holdSink.starts == 0
        let openedInTime = trigSem.wait(timeout: .now() + .milliseconds(400)) == .success
        holdApp.handlePhysicalVoiceKey(isDown: false, nowNs: DispatchTime.now().uptimeNanoseconds)
        holdApp.atvvVoiceStopped()
        holdLock.lock()
        let holdPassOK = gatedBeforeThreshold && openedInTime
            && holdMicEngages == 1 && holdTrigBegins == 1 && holdTrigEnds == 1
            && holdSink.starts == 1 && holdSink.writtenSamples.count == 1
            && releaseTails == [180]
        holdLock.unlock()

        ctx.expect(policyOK && shortCancelOK && holdPassOK,
                   "语音键长按门控取消短按、达阈值切麦重放预卷帧并在松手时主动停麦",
                   detail: "policy=\(policyOK) short=\(shortCancelOK) hold=\(holdPassOK)")
    }
}

// MARK: - M2 按键映射接线

final class KeyMapperApp: HIDEngineDelegate, MappingEngineDelegate, @unchecked Sendable {
    let runner = ActionRunner()
    var engine: MappingEngine!
    let verbose: Bool

    /// GUI 状态反馈钩子。
    var onLayerChanged: ((Int) -> Void)?
    var onSeizeState: ((Bool) -> Void)?
    /// 引擎路径上的每个按键事件（GUI「按下即亮」）。回调线程=事件来源线程。
    var onButtonEvent: ((ButtonEvent) -> Void)?
    /// 权威生效场景变化钩子（按状态序号严格保序回调，消费方如需改 UI 自行切主线程）。
    var onActiveSceneChanged: ((ResolvedScene) -> Void)?

    /// 最近一个「非本进程」的前台应用（防止本 App 自己的设置窗口污染 per-app profile）。
    private(set) var lastExternalApplication: NSRunningApplication?

    /// 权威生效场景状态锁（NSWorkspace 主线程、终端/浏览器后台探测队列与 Hook 线程共享）。
    private let sceneLock = NSLock()
    /// 回调串行锁（仅包覆下发，与 sceneLock 解耦避免重入死锁，并保证并发切场景不乱序倒挂）。
    private let deliveryLock = NSRecursiveLock()
    private var _activeScene: ResolvedScene = .global
    private var configuredProfileIDs: Set<String>
    private var recentClaudeHookAt: Date?
    private var recentClaudeHookBundleID: String?
    private var lastSawClaudeProcess = false
    private var lastSnapshot: SceneProbeSnapshot?
    private var activationGeneration: UInt64 = 0
    private var stateSequence: UInt64 = 0
    private var lastDeliveredSequence: UInt64 = 0
    private let probeQueue = DispatchQueue(label: "com.agentcontroller.scene.probe", qos: .utility)
    private var pollTimer: DispatchSourceTimer?
    private var isInvalidated = false

    /// 当前权威生效场景（贯穿 MappingEngine / VoiceRuleStore / AppModel / OverlayCenter）。
    var activeScene: ResolvedScene {
        sceneLock.withLock { _activeScene }
    }

    /// 当前激活代际号（供自测模拟旧异步探测迟到被丢弃）。
    var currentActivationGeneration: UInt64 {
        sceneLock.withLock { activationGeneration }
    }

    @discardableResult
    func bumpActivationGeneration() -> UInt64 {
        sceneLock.withLock {
            activationGeneration &+= 1
            return activationGeneration
        }
    }

    /// 外部 App 的 MRU 栈（最新在前，最多 8 个；[0]=当前前台，[1]=上一个）。
    /// 主线程维护（NSWorkspace 通知在主线程投递）；App 轮盘 UI 直接读，
    /// `app_mru_back` 动作经主线程走 activateMRUBack()。
    private(set) var mruExternalApplications: [NSRunningApplication] = []
    static let mruCapacity = 8   // App 轮盘容量（DESIGN.md 8 节点液态玻璃轨道环）

    /// MRU 压栈纯逻辑（自测覆盖）：去重后插到栈顶，截断到 cap。
    static func mruPush(_ stack: [String], _ id: String, cap: Int = mruCapacity) -> [String] {
        var next = stack.filter { $0 != id }
        next.insert(id, at: 0)
        if next.count > cap { next.removeLast(next.count - cap) }
        return next
    }

    /// MRU 回切目标纯逻辑（自测覆盖）：栈顶是当前前台，目标 = 第一个非当前项。
    static func mruBackTarget(_ stack: [String], current: String?) -> String? {
        stack.first { $0 != current }
    }

    private func pushMRU(_ app: NSRunningApplication) {
        mruExternalApplications.removeAll {
            $0.processIdentifier == app.processIdentifier || $0.isTerminated
        }
        mruExternalApplications.insert(app, at: 0)
        if mruExternalApplications.count > Self.mruCapacity {
            mruExternalApplications.removeLast(mruExternalApplications.count - Self.mruCapacity)
        }
    }

    /// `app_mru_back`：切到上一个外部 App（栈里第一个非当前前台且仍存活的）。主线程调用。
    func activateMRUBack() {
        let currentPid = NSWorkspace.shared.frontmostApplication?.processIdentifier
        guard let target = mruExternalApplications.first(where: {
            !$0.isTerminated && $0.processIdentifier != currentPid
        }) else {
            log("app_mru_back：无可回切的上一个 App")
            return
        }
        WindowSwitcher.activateApplication(target)
    }

    /// 前台切换 observer token：stop/deinit 时移除，防旧服务泄漏与回调叠加。
    private var activateObserver: NSObjectProtocol?

    init(config: MappingConfig, verbose: Bool, observeWorkspace: Bool = true) {
        self.verbose = verbose
        self.configuredProfileIDs = Set(config.profiles.keys)
        engine = MappingEngine(config: config, runner: runner, delegate: self)
        if observeWorkspace {
            startWorkspaceObservation()
        }
    }

    /// 幂等开启前台应用监听与首轮场景探测（推荐先挂好 onActiveSceneChanged 再调用，避免竞态与漏回调）。
    func startWorkspaceObservation() {
        guard activateObserver == nil else { return }
        let myPid = ProcessInfo.processInfo.processIdentifier
        if let front = NSWorkspace.shared.frontmostApplication, front.processIdentifier != myPid {
            handleActivatedExternalApp(front)
        }
        activateObserver = NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.didActivateApplicationNotification, object: nil, queue: nil) { [weak self] note in
            guard let self,
                  let app = note.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication,
                  app.processIdentifier != myPid else { return }
            self.handleActivatedExternalApp(app)
        }
    }

    private func handleActivatedExternalApp(_ app: NSRunningApplication) {
        lastExternalApplication = app
        pushMRU(app)
        let gen = bumpActivationGeneration()
        // 先用轻量 Bundle ID / 名称立即切换，消除桌面 App 切换延迟；终端/浏览器/WebApp 再异步做内容探测。
        let quick = SceneProbeSnapshot(bundleID: app.bundleIdentifier, appName: app.localizedName)
        _ = resolveAndApply(snapshot: quick, expectedGeneration: gen)
        if SceneMatcher.needsLivePolling(bundleID: app.bundleIdentifier) {
            scheduleAsyncProbe(for: app, generation: gen)
            startLivePolling(for: app, generation: gen)
        } else if SceneMatcher.isWebAppBundle(app.bundleIdentifier) {
            stopLivePolling()
            scheduleAsyncProbe(for: app, generation: gen)
        } else {
            stopLivePolling()
        }
    }

    /// 纯逻辑解析并应用权威场景（可供自测直接驱动快照、代际防倒灌与配置热更新）。
    @discardableResult
    func resolveAndApply(snapshot: SceneProbeSnapshot,
                         expectedGeneration: UInt64? = nil,
                         now: Date = Date()) -> ResolvedScene {
        let outcome: (scene: ResolvedScene, changed: Bool, seq: UInt64) = sceneLock.withLock {
            guard !isInvalidated else { return (_activeScene, false, 0) }
            if let expectedGeneration, expectedGeneration != activationGeneration {
                return (_activeScene, false, 0)
            }
            // 若终端进程树从包含 claude 变为不含 claude（用户已退出 CLI），立即清零旧 Hook 窗口防粘滞。
            if FocusInput.isTerminalApp(snapshot.bundleID) {
                if !snapshot.terminalProcesses.isEmpty {
                    let hasClaude = snapshot.terminalProcesses.contains {
                        $0.isForegroundProcessGroup && SceneMatcher.matchAgentCommand($0.command) == SceneCatalog.claudeCodeID
                    }
                    if lastSawClaudeProcess && !hasClaude {
                        recentClaudeHookAt = nil
                        recentClaudeHookBundleID = nil
                    }
                    lastSawClaudeProcess = hasClaude
                }
            } else {
                lastSawClaudeProcess = false
            }

            lastSnapshot = snapshot
            let next = SceneMatcher.resolve(
                snapshot: snapshot,
                configuredProfiles: configuredProfileIDs,
                recentClaudeHookAt: recentClaudeHookAt,
                recentClaudeHookBundleID: recentClaudeHookBundleID,
                now: now
            )
            let diff = next != _activeScene
            _activeScene = next
            guard diff else { return (next, false, 0) }
            stateSequence &+= 1
            return (next, true, stateSequence)
        }
        if outcome.changed {
            deliverResolvedScene(outcome.scene, sequence: outcome.seq)
        }
        return outcome.scene
    }

    private func deliverResolvedScene(_ scene: ResolvedScene, sequence: UInt64) {
        deliveryLock.lock()
        defer { deliveryLock.unlock() }
        guard sequence > lastDeliveredSequence else { return }
        let invalidated = sceneLock.withLock { isInvalidated }
        guard !invalidated else { return }
        lastDeliveredSequence = sequence
        engine.setActiveProfile(scene.profileID == "global" ? nil : scene.profileID)
        onActiveSceneChanged?(scene)
    }

    /// 配置热更新：同步引擎与可用场景集合，立即按最近快照重算当前权威场景（如删除官方场景后即时降级）。
    func updateConfig(_ config: MappingConfig, now: Date = Date()) {
        engine.setConfig(config)
        let outcome: (scene: ResolvedScene?, seq: UInt64) = sceneLock.withLock {
            configuredProfileIDs = Set(config.profiles.keys)
            guard !isInvalidated, let snap = lastSnapshot else { return (nil, 0) }
            let next = SceneMatcher.resolve(
                snapshot: snap,
                configuredProfiles: configuredProfileIDs,
                recentClaudeHookAt: recentClaudeHookAt,
                recentClaudeHookBundleID: recentClaudeHookBundleID,
                now: now
            )
            guard next != _activeScene else { return (nil, 0) }
            _activeScene = next
            stateSequence &+= 1
            return (next, stateSequence)
        }
        if let scene = outcome.scene {
            deliverResolvedScene(scene, sequence: outcome.seq)
        }
    }

    /// 接收外部 Agent Hook 事件（如 Claude Code events.sock）：活跃态刷新加权窗口，agentDone 清零防粘滞。
    func noteAgentHookEvent(_ event: AgentEvent, now: Date = Date()) {
        guard event.kind != .showUI else { return }
        guard event.source.lowercased().contains("claude") else { return }
        let recheck: (snap: SceneProbeSnapshot?, gen: UInt64) = sceneLock.withLock {
            guard !isInvalidated else { return (nil, 0) }
            if event.kind == .agentDone {
                recentClaudeHookAt = nil
                recentClaudeHookBundleID = nil
            } else {
                recentClaudeHookAt = now
                if let snap = lastSnapshot, FocusInput.isTerminalApp(snap.bundleID) {
                    recentClaudeHookBundleID = snap.bundleID
                } else {
                    recentClaudeHookBundleID = nil
                }
            }
            return (lastSnapshot, activationGeneration)
        }
        if let snap = recheck.snap, FocusInput.isTerminalApp(snap.bundleID) {
            _ = resolveAndApply(snapshot: snap, expectedGeneration: recheck.gen, now: now)
        }
    }

    private func scheduleAsyncProbe(for app: NSRunningApplication, generation: UInt64) {
        probeQueue.async { [weak self] in
            guard let self else { return }
            let valid = self.sceneLock.withLock { !self.isInvalidated && self.activationGeneration == generation }
            guard valid, !app.isTerminated else { return }
            let snap = LiveSceneProber.probe(app: app)
            _ = self.resolveAndApply(snapshot: snap, expectedGeneration: generation)
        }
    }

    /// 仅在前台为终端或浏览器时启用 500ms 后台轻探测，切离后立即停表（零空转）。
    private func startLivePolling(for app: NSRunningApplication, generation: UInt64) {
        sceneLock.withLock {
            pollTimer?.cancel()
            pollTimer = nil
            guard !isInvalidated, activationGeneration == generation else { return }
            let timer = DispatchSource.makeTimerSource(queue: probeQueue)
            timer.schedule(deadline: .now() + .milliseconds(500),
                           repeating: .milliseconds(500),
                           leeway: .milliseconds(100))
            timer.setEventHandler { [weak self, weak app] in
                guard let self, let app, !app.isTerminated else {
                    self?.stopLivePolling()
                    return
                }
                let valid = self.sceneLock.withLock { !self.isInvalidated && self.activationGeneration == generation }
                guard valid else {
                    self.stopLivePolling()
                    return
                }
                let snap = LiveSceneProber.probe(app: app)
                _ = self.resolveAndApply(snapshot: snap, expectedGeneration: generation)
            }
            pollTimer = timer
            timer.resume()
        }
    }

    private func stopLivePolling() {
        sceneLock.withLock {
            pollTimer?.cancel()
            pollTimer = nil
        }
    }

    /// 服务停止时显式解除通知订阅与后台探测定时器（防旧服务泄漏与回调叠加）。
    func invalidate() {
        sceneLock.withLock {
            isInvalidated = true
            activationGeneration &+= 1
            pollTimer?.cancel()
            pollTimer = nil
        }
        if let activateObserver {
            NSWorkspace.shared.notificationCenter.removeObserver(activateObserver)
        }
        activateObserver = nil
    }

    deinit { invalidate() }

    func hidLog(_ message: String) { if verbose { log("HID \(message)") } }
    func hidButton(_ event: ButtonEvent) {
        if verbose { log("KEY \(event.key.rawValue) \(event.isDown ? "↓" : "↑")") }
        onButtonEvent?(event)
        // M5 v2：Home 长按教程浮层改走引擎的 hold=.overlay("tutorial") 常规路径，
        // 浮层打开后由 uiCapture 捕获后续按键（含再按 Home 关闭）。
        engine.handle(event)
    }

    func hidSeizeState(_ exclusive: Bool) {
        log(exclusive ? "按键已独占接管" : "按键降级为监听模式（系统仍会响应原始按键）")
        onSeizeState?(exclusive)
    }
    func mappingLog(_ message: String) { if verbose { log("MAP \(message)") } }
    func layerChanged(_ layer: Int) {
        log("层 → \(layer)")
        onLayerChanged?(layer)
    }
}

/// 主线程写配置/前台场景/本机探测结果，蓝牙队列读；用锁隔离跨线程状态。
private final class VoiceRuleStore: @unchecked Sendable {
    private let lock = NSLock()
    private var rules: [String: VoiceTriggerRule]?
    private var sceneProfileID: String?
    private var bundleID: String?
    private var probes: [VoiceToolID: VoiceProbeResult] = [:]

    func update(config: MappingConfig) {
        lock.lock(); rules = config.voiceProfiles; lock.unlock()
    }

    func update(scene: ResolvedScene) {
        lock.lock()
        self.sceneProfileID = scene.profileID == "global" ? nil : scene.profileID
        self.bundleID = scene.bundleID
        lock.unlock()
    }

    func update(probes: [VoiceToolID: VoiceProbeResult]) {
        lock.lock(); self.probes = probes; lock.unlock()
    }

    func resolve() -> VoiceTriggerConfig {
        lock.lock()
        let snapshotRules = rules
        let snapshotScene = sceneProfileID
        let snapshotBundle = bundleID
        let snapshotProbes = probes
        lock.unlock()
        // 优先匹配权威复合场景的语音覆写，未覆写再回退宿主 App Bundle ID 与全局规则。
        let targetKey: String?
        if let s = snapshotScene, snapshotRules?[s] != nil {
            targetKey = s
        } else {
            targetKey = snapshotBundle
        }
        return VoiceTriggerRouting.resolve(snapshotRules, bundleID: targetKey, probes: snapshotProbes)
    }
}

/// IOHID 监听通道的动态路由器：按当前 MappingMode、暂停态与活跃遥控器型号决定放行哪些键进入 MappingEngine。
final class IOHIDOnlyFilter: HIDEngineDelegate, @unchecked Sendable {
    let target: HIDEngineDelegate
    private let allowedLock = NSLock()
    private var allowed: Set<RemoteKey> = RemoteRegistry.iohidDirectKeys(for: RemoteIdentity.activeModel)
    /// 所有原始按键事件（含被过滤不进引擎的），GUI「识别按键」学习模式用。
    var onRawButton: ((ButtonEvent) -> Void)?
    /// 实体语音键按下/松开独立回调（不被 GUI onRawButton 覆写），用于长按门控与松手收尾停麦。
    var onVoiceKeyEvent: ((ButtonEvent) -> Void)?
    init(_ target: HIDEngineDelegate) { self.target = target }

    static func allowedKeys(mode: KeyRemapper.MappingMode,
                            suspended: Bool,
                            model: RemoteModel = .rc003) -> Set<RemoteKey> {
        if suspended { return [] }
        switch mode {
        case .relay:
            return RemoteRegistry.iohidDirectKeys(for: model)
        case .secureInputBase:
            return Set(model.supportedKeys)
                .subtracting(KeyRemapper.nativeInSecureInput)
                .subtracting([.voice])
        case .secureInputCaptured:
            return Set(model.supportedKeys).subtracting([.voice])
        case .secureInputPaused, .secureInputPassthrough:
            return []
        }
    }

    func updateRouting(mode: KeyRemapper.MappingMode,
                       suspended: Bool,
                       model: RemoteModel = .rc003) {
        let next = Self.allowedKeys(mode: mode, suspended: suspended, model: model)
        allowedLock.lock()
        allowed = next
        allowedLock.unlock()
    }

    func hidLog(_ message: String) { target.hidLog(message) }
    func hidButton(_ event: ButtonEvent) {
        target.hidLog("IOHID读到 \(event.key.rawValue) \(event.isDown ? "↓" : "↑")")
        if event.key == .voice {
            onVoiceKeyEvent?(event)
        }
        onRawButton?(event)
        let shouldForward: Bool = {
            allowedLock.lock(); defer { allowedLock.unlock() }
            return allowed.contains(event.key)
        }()
        if shouldForward { target.hidButton(event) }
    }
    func hidSeizeState(_ exclusive: Bool) {} // 监听模式，无独占概念
}

// MARK: - 服务容器（CLI/GUI 共用的接线）

/// 一次性组装语音链路 + 按键映射链路，start/stop 生命周期成对。
/// GUI 与 CLI 共用；差异只在 Options 与事件钩子。
final class AppServices {

    struct Options {
        var outputName: String? = "BlackHole 2ch"
        /// CLI --output 显式给过（显式值优先于 config settings.voiceOutputDevice）。
        var outputExplicit = false
        /// CLI --trigger-key/--trigger-mode/--ime 的覆盖记录（nil=未给 → 用配置或内置默认）。
        var cliTriggerKey: String?
        var cliTriggerMode: String?
        var cliIMEGiven = false
        var cliIME: String?
        var wavPath: String?
        var gainDB: Double = 0
        var verbose = false
        var forwardAudio = true
        var voiceTrigger = false
        var keys = false
        /// GUI 开启；CLI 保留 --trigger-key/--trigger-mode/--ime 的全局覆盖行为。
        var perAppVoiceRouting = false
        var configPath: String?
        /// GUI 附加：电平表 sink
        var levelSink: PCMSink?
    }

    let options: Options
    let voiceApp: VoiceBridgeApp
    let bridge: ATVVBridge
    let health = HealthMonitor()
    /// 等待批准提醒：本地 socket 收 Claude Code hook 事件（GUI/CLI 服务模式都监听）。
    let eventListener = EventListener()
    private(set) var keyMapper: KeyMapperApp?
    private(set) var tapEngine: TapEngine?
    private(set) var hidFilter: IOHIDOnlyFilter?
    private(set) var hidEngine: HIDEngine?
    private(set) var started = false
    private let voiceRuleStore = VoiceRuleStore()
    /// 当前运行时 MappingConfig 缓存（用于在场景切换时重算语音键短按/长按策略）。
    private let activeConfigLock = NSLock()
    private var activeConfigSnapshot: MappingConfig?
    private var activeSceneProfileSnapshot: String = "global"
    /// 睡眠/唤醒/设备事件的 observer tokens：stop 时逐个移除（否则旧服务无法释放、
    /// 重新 start 会叠加回调；闭包内一律弱捕获 tap/km 作为第二道防线）。
    private var workspaceObservers: [NSObjectProtocol] = []
    private var distributedObservers: [NSObjectProtocol] = []
    /// HID 与 BLE DIS 融合身份状态锁（跨 runloop / ATVV 队列安全访问）。
    private let remoteFusionLock = NSLock()
    private var cachedDISModel: String?
    private var lastHIDRemote: DetectedRemote?
    /// AI Agent Hooks（events.sock 非 .showUI 事件）处理开关锁。
    private let agentHooksLock = NSLock()
    private var agentHooksEnabledFlag = true

    var isAgentHooksEnabled: Bool {
        get { agentHooksLock.withLock { agentHooksEnabledFlag } }
        set { agentHooksLock.withLock { agentHooksEnabledFlag = newValue } }
    }

    /// 启动期语音触发三级合并（纯函数，供自测）：内置默认 ← 配置 global 规则 ← CLI 标志。
    /// cliIME 双层 Optional：nil=CLI 未给；.some(nil)=--ime none（不切输入法）；.some(v)=指定前缀。
    static func startupVoiceTriggerConfig(globalRule: VoiceTriggerRule?,
                                          cliKey: String?, cliMode: String?,
                                          cliIME: String??,
                                          probes: [VoiceToolID: VoiceProbeResult] = [:]) -> VoiceTriggerConfig {
        var cfg = VoiceTriggerRouting.resolve(globalRule.map { ["global": $0] }, bundleID: nil, probes: probes)
        if let cliKey, VoiceShortcut.keySpecs[cliKey.lowercased()] != nil {
            cfg.keyName = cliKey.lowercased()
            cfg.modifiers = []
        }
        if let cliMode, let mode = VoiceTriggerConfig.Mode(rawValue: cliMode) { cfg.mode = mode }
        if let cliIME {
            cfg.imeBundlePrefix = cliIME
            if cliIME == nil { cfg.skipIMESwitch = false }
        }
        return cfg
    }

    /// 配置文件中的空白 voiceOutputDevice 不得转为 ""（避免误触发 .systemDefault 扬声器外放）。
    static func resolveConfiguredOutputName(cliExplicit: Bool, cliOutput: String?, settingsDevice: String?) -> String? {
        if cliExplicit { return cliOutput }
        guard let raw = settingsDevice?.trimmingCharacters(in: .whitespacesAndNewlines), !raw.isEmpty else {
            return cliOutput
        }
        return raw
    }

    init(options: Options) {
        // 首次启动优先导入旧版 MiRemote 配置（只读复制），确保首轮预载即可读到用户 VID/PID、声卡与语音规则。
        if options.configPath == nil {
            _ = ConfigStore.importLegacyIfNeeded()
        }
        // 启动早期只读预载配置：settings 覆盖项（VID/PID、声卡名、终端白名单）
        // 与 voiceProfiles.global 需要在各引擎构建前生效。文件缺失/坏损 → 全部内置默认。
        let preloaded = ConfigStore.loadIfExists(at: options.configPath)
        let settings = preloaded?.settings ?? MappingConfig.Settings()
        RemoteIdentity.configure(vendorID: settings.remoteVendorID,
                                 productID: settings.remoteProductID)
        FocusInput.extraTerminalBundles = Set(settings.terminalApps ?? [])
        var options = options
        options.outputName = Self.resolveConfiguredOutputName(
            cliExplicit: options.outputExplicit,
            cliOutput: options.outputName,
            settingsDevice: settings.voiceOutputDevice
        )
        let cliProbes: [VoiceToolID: VoiceProbeResult] = options.voiceTrigger
            ? [.chatterfly: VoiceHotkeyProber.probe(.chatterfly)]
            : [:]
        VoiceTrigger.config = Self.startupVoiceTriggerConfig(
            globalRule: preloaded?.voiceProfiles?["global"],
            cliKey: options.cliTriggerKey,
            cliMode: options.cliTriggerMode,
            cliIME: options.cliIMEGiven ? .some(options.cliIME) : nil,
            probes: cliProbes)
        self.options = options
        voiceApp = VoiceBridgeApp(outputName: options.outputName,
                                  wavPath: options.wavPath,
                                  gainDB: options.gainDB,
                                  verbose: options.verbose,
                                  forwardAudio: options.forwardAudio,
                                  triggerVoiceTool: options.voiceTrigger,
                                  micDeviceName: settings.voiceOutputDevice,
                                  extraSink: options.levelSink)
        bridge = ATVVBridge(delegate: voiceApp)
        bridge.micExtendEnabled = settings.micExtendKeepAlive ?? true
        bridge.shouldAcceptMicRequest = { [weak voiceApp] in
            voiceApp?.shouldAcceptATVVSession ?? false
        }
        voiceApp.onRequestStopATVV = { [weak bridge] reason in
            bridge?.requestStopStream(reason: reason)
        }
        voiceApp.onPhysicalVoiceRelease = { [weak bridge] tailMs in
            bridge?.notifyPhysicalVoiceRelease(tailMs: tailMs)
        }
        agentHooksEnabledFlag = settings.agentHooksEnabled ?? true
        bridge.onModelNumber = { [weak self] modelNumber in
            self?.handleDISModelNumber(modelNumber)
        }
        health.log = { log("健康 \($0)") }
        voiceApp.onConnection = { [weak self, weak health] connected, _ in
            health?.setBLEConnected(connected)
            if !connected {
                self?.handleBLEDisconnected()
            }
        }
    }

    /// 启动全部服务（幂等）。keys 链路仅在 options.keys 时启动。
    func start() {
        guard !started else { return }
        started = true
        KeyRemapper.log = { log("HIDUTIL \($0)") }
        switch KeyRemapper.cleanResidualMapping() {
        case .cleaned(let count):
            log("检测到上次异常退出残留（\(count) 条 hidutil 中转映射），已清理")
        case .cleanFailed:
            log("检测到上次异常退出残留，但清理失败（可运行 --doctor 重试）")
        case .none, .queryFailed:
            break
        }
        if options.keys {
            let config = loadOrCreateConfig(at: options.configPath)
            isAgentHooksEnabled = config.settings.agentHooksEnabled ?? true
            voiceRuleStore.update(config: config)
            voiceRuleStore.update(probes: VoiceHotkeyProber.probeAll())
            let km = KeyMapperApp(config: config, verbose: options.verbose, observeWorkspace: false)
            km.onActiveSceneChanged = { [weak self, weak voiceRuleStore] scene in
                voiceRuleStore?.update(scene: scene)
                self?.syncVoiceKeyPolicy(config: nil, sceneProfileID: scene.profileID)
                self?.onActiveSceneChanged?(scene)
            }
            km.startWorkspaceObservation()
            voiceRuleStore.update(scene: km.activeScene)
            syncVoiceKeyPolicy(config: config, sceneProfileID: km.activeScene.profileID)
            voiceApp.onVoiceShortTapAction = { [weak km] action in
                DispatchQueue.main.async { km?.runner.run(action) }
            }
            if options.perAppVoiceRouting {
                voiceApp.resolveTriggerConfig = { [weak voiceRuleStore] in
                    voiceRuleStore?.resolve() ?? VoiceTriggerConfig()
                }
            }
            // app_mru_back 动作出口：切到 MRU 栈里的上一个外部 App（P6 核心侧）。
            ActionRunner.onAppMRUBack = { [weak km] in km?.activateMRUBack() }
            // 鼠标模式激活态变化时刷新 MappingEngine 的 TapRoute 快照（供单模态互斥与 Secure Input 监听）。
            MouseMode.shared.onActiveChanged = { [weak km] _ in km?.engine.refreshTapRoute() }
            let tap = TapEngine(delegate: km)
            tap.router = km.engine  // 方向键三态分流的快照来源
            tap.setSecureInputTakeoverEnabled(config.settings.secureInputTakeoverEnabled ?? true)
            let filter = IOHIDOnlyFilter(km)
            filter.onVoiceKeyEvent = { [weak voiceApp] ev in
                voiceApp?.handlePhysicalVoiceKey(isDown: ev.isDown, nowNs: ev.timeNs)
            }
            let hid = HIDEngine(delegate: filter)
            hid.setActiveModel(RemoteIdentity.activeModel)
            hid.setUsageOverrides(config.settings.remoteUsageOverrides)
            // Secure Input 四态双向接线：引擎捕获态 -> TapEngine 形态 -> IOHIDOnlyFilter 动态路由
            km.engine.onTapRouteChanged = { [weak tap] route in
                tap?.setCaptured(KeyRemapper.isCaptured(route: route))
            }
            tap.onMappingModeChanged = { [weak filter] mode, suspended, model in
                filter?.updateRouting(mode: mode, suspended: suspended, model: model)
            }
            tap.onSecureInputChanged = { [weak self] active in
                self?.onSecureInputChanged?(active)
            }
            keyMapper = km
            tapEngine = tap
            hidFilter = filter
            hidEngine = hid
            health.setKeysEnabled(true)
            km.onSeizeState = { [weak health] alive in health?.setTapAlive(alive) }
            // tap 与映射是两个独立健康源：映射在位状态由 TapEngine 的安装结果直接上报。
            tap.onMappingState = { [weak health] installed in
                health?.setMappingInstalled(installed)
            }
            health.reinstallMapping = { [weak tap] in
                tap?.reinstallMapping(reason: "周期健康检查发现映射缺失")
            }
            // 暂停遥控：引擎是唯一事实源，联动 TapEngine（映射保持在位、吞掉全部中转键）、
            // 语音链路（忽略新会话）与 HealthMonitor（暂停不算故障）。
            km.engine.onSuspendChanged = { [weak self, weak tap, weak health] suspended in
                health?.setSuspended(suspended)
                tap?.setSuspended(suspended)
                self?.voiceApp.suspended = suspended
                // 引擎是唯一事实源：变化后推给 UI（菜单栏开关等所有暂停入口同步）
                self?.onRemoteSuspendChanged?(suspended)
            }
            // 映射生命周期：多型号自动识别与跨设备切换（先卸载旧设备快照再装新设备双页映射）；
            // 设备移除 / 系统睡眠可能丢 keyUp → 复位引擎与 tap 的按压状态（不清除 RemoteIdentity）。
            hid.onDeviceDetected = { [weak self, weak tap, weak hid] detected in
                guard let self else { return }
                let fused = self.recordHIDAndFuse(detected)
                hid?.setActiveModel(fused.model)
                tap?.switchRemoteDevice(fused, reason: "设备接入/重连")
                self.onRemoteDetected?(fused)
            }
            hid.onDeviceRemoved = { [weak self, weak km, weak tap] in
                self?.handleHIDDisconnected()
                km?.engine.resetInputState(reason: "设备移除")
                tap?.resetPressState()
                self?.onHIDDisconnected?()
            }
            let wsnc = NSWorkspace.shared.notificationCenter
            workspaceObservers.append(wsnc.addObserver(
                forName: NSWorkspace.didWakeNotification, object: nil, queue: nil) { [weak tap] _ in
                tap?.reinstallMapping(reason: "系统唤醒")
                tap?.refreshSecureInputNow()
            })
            workspaceObservers.append(wsnc.addObserver(
                forName: NSWorkspace.screensDidWakeNotification, object: nil, queue: nil) { [weak tap] _ in
                tap?.refreshSecureInputNow()
            })
            workspaceObservers.append(wsnc.addObserver(
                forName: NSWorkspace.didActivateApplicationNotification, object: nil, queue: nil) { [weak tap] _ in
                // 切换前台 App 或焦点时即时复核 Secure Input，避免后台进程残留锁导致一直卡在安全输入态。
                tap?.refreshSecureInputNow()
            })
            workspaceObservers.append(wsnc.addObserver(
                forName: NSWorkspace.willSleepNotification, object: nil, queue: nil) { [weak km, weak tap] _ in
                km?.engine.resetInputState(reason: "系统睡眠")
                tap?.resetPressState()
            })
            let dnc = DistributedNotificationCenter.default()
            distributedObservers.append(dnc.addObserver(
                forName: NSNotification.Name("com.apple.screenIsUnlocked"), object: nil, queue: nil) { [weak tap] _ in
                tap?.refreshSecureInputNow()
            })
            tap.start()
            hid.start()
            log("按键映射已启用（hidutil 中转 + CGEventTap + IOHID 监听兜底）")
        }
        eventListener.log = { log("EVENT \($0)") }
        eventListener.onEvent = { [weak self] event in
            switch Self.routeSocketEvent(event, hooksEnabled: self?.isAgentHooksEnabled == true) {
            case .showUI:
                self?.onShowUI?()
            case .forwardAgentHook:
                self?.keyMapper?.noteAgentHookEvent(event)
                AgentNotifier.notify(event) { log("EVENT \($0)") }
            case .ignore:
                break
            }
        }
        eventListener.start()
        health.startPeriodicChecks()
        log("启动，输出设备: \(options.outputName ?? "系统默认")\(options.wavPath.map { "，WAV: \($0)" } ?? "")")
        bridge.start()
    }

    /// 本地 events.sock 事件分流策略（纯函数，供自测直测）：
    /// 二次启动唤窗 `.showUI` 永不被 Agent Hooks 开关阻断；其余审批事件仅在开关打开时消费。
    enum SocketEventDecision: Equatable, Sendable {
        case showUI
        case forwardAgentHook
        case ignore
    }

    nonisolated static func routeSocketEvent(_ event: AgentEvent, hooksEnabled: Bool) -> SocketEventDecision {
        if event.kind == .showUI { return .showUI }
        return hooksEnabled ? .forwardAgentHook : .ignore
    }

    /// 停止并恢复系统状态（hidutil 中转恢复、语音断开、shell 进程组清扫）。幂等。
    func stop() {
        guard started else { return }
        started = false
        eventListener.stop()
        health.stop()
        // 先同步排空 ATVV 队列，再从生命周期线程收尾 VoiceBridgeApp；否则首帧回调
        // 可在 forceEnd 之后重新 begin，CLI 紧接 exit 时还会截断 BLE teardown。
        bridge.stopAndWait()
        voiceApp.forceEndSessionIfActive()   // 同步松触发键、还原输入法/麦克风
        tapEngine?.stop() // 恢复 hidutil 映射
        hidEngine?.stop()
        clearFusionState()
        // observer / 回调解除：旧服务对象可释放，重新 start 不叠加回调。
        let wsnc = NSWorkspace.shared.notificationCenter
        workspaceObservers.forEach { wsnc.removeObserver($0) }
        workspaceObservers.removeAll()
        let dnc = DistributedNotificationCenter.default()
        distributedObservers.forEach { dnc.removeObserver($0) }
        distributedObservers.removeAll()
        keyMapper?.invalidate()
        ActionRunner.onAppMRUBack = nil
        MouseMode.shared.deactivate()
        MouseMode.shared.onActiveChanged = nil
        // shell 动作派生的活动进程组：TERM→KILL 清扫，超时承诺随服务生命周期兑现。
        ShellProcessRegistry.shared.terminateAll()
        log("服务已停止，hidutil 中转已恢复")
    }

    /// 将 HID 识别结果与 BLE DIS 型号字符串融合（例如未知 PID 升级为 GY3LE）。
    static func fuseDetectedRemote(hid: DetectedRemote, disModelNumber: String?) -> DetectedRemote {
        let model = RemoteRegistry.identify(
            vendorID: hid.vendorID,
            productID: hid.productID,
            productName: hid.productName,
            disModelNumber: disModelNumber
        )
        return DetectedRemote(model: model, vendorID: hid.vendorID,
                              productID: hid.productID, productName: hid.productName)
    }

    func recordHIDAndFuse(_ detected: DetectedRemote) -> DetectedRemote {
        remoteFusionLock.lock()
        defer { remoteFusionLock.unlock() }
        let fused = Self.fuseDetectedRemote(hid: detected, disModelNumber: cachedDISModel)
        lastHIDRemote = fused
        return fused
    }

    func handleHIDDisconnected() {
        remoteFusionLock.lock()
        lastHIDRemote = nil
        remoteFusionLock.unlock()
    }

    func handleBLEDisconnected() {
        remoteFusionLock.lock()
        cachedDISModel = nil
        remoteFusionLock.unlock()
    }

    private func clearFusionState() {
        remoteFusionLock.lock()
        cachedDISModel = nil
        lastHIDRemote = nil
        remoteFusionLock.unlock()
    }

    func handleDISModelNumber(_ modelNumber: String) {
        let result: (upgraded: DetectedRemote?, displayOnly: RemoteModel?) = {
            remoteFusionLock.lock()
            defer { remoteFusionLock.unlock() }
            cachedDISModel = modelNumber
            if let hid = lastHIDRemote {
                let fused = Self.fuseDetectedRemote(hid: hid, disModelNumber: modelNumber)
                if fused.model != hid.model {
                    lastHIDRemote = fused
                    return (fused, nil)
                }
                return (nil, nil)
            }
            return (nil, RemoteRegistry.identifyFromDIS(modelNumber))
        }()
        if let upgraded = result.upgraded {
            hidEngine?.setActiveModel(upgraded.model)
            tapEngine?.switchRemoteDevice(upgraded, reason: "BLE DIS 型号融合")
            onRemoteDetected?(upgraded)
        } else if let displayOnly = result.displayOnly {
            onDISDisplayModel?(displayOnly)
        }
    }

    /// 同步本机语音热键探测结果至运行时路由（例如 Chatterfly 全局热键状态实时生效）。
    func updateVoiceProbes(_ probes: [VoiceToolID: VoiceProbeResult]) {
        voiceRuleStore.update(probes: probes)
    }

    /// 热加载映射配置（UI 写回 config.json 后调用）。
    /// settings 里的 VID/PID、声卡名改动需重启进程生效（引擎构建期绑定）；终端白名单与热覆盖/保活即刻生效。
    func applyConfig(_ config: MappingConfig) {
        FocusInput.extraTerminalBundles = Set(config.settings.terminalApps ?? [])
        hidEngine?.setUsageOverrides(config.settings.remoteUsageOverrides)
        bridge.micExtendEnabled = config.settings.micExtendKeepAlive ?? true
        isAgentHooksEnabled = config.settings.agentHooksEnabled ?? true
        tapEngine?.setSecureInputTakeoverEnabled(config.settings.secureInputTakeoverEnabled ?? true)
        voiceRuleStore.update(config: config)
        syncVoiceKeyPolicy(config: config, sceneProfileID: nil)
        keyMapper?.updateConfig(config)
    }

    private func syncVoiceKeyPolicy(config: MappingConfig?, sceneProfileID: String?) {
        let pair: (MappingConfig, String)? = activeConfigLock.withLock {
            if let config { activeConfigSnapshot = config }
            if let sceneProfileID { activeSceneProfileSnapshot = sceneProfileID }
            guard let cfg = activeConfigSnapshot else { return nil }
            return (cfg, activeSceneProfileSnapshot)
        }
        guard let (cfg, profile) = pair else { return }
        let policy = VoiceBridgeApp.resolveVoiceKeyPolicy(config: cfg, profile: profile)
        let shortTap = VoiceBridgeApp.resolveVoiceShortTapAction(config: cfg, profile: profile)
        voiceApp.setVoiceKeyBinding(policy: policy, shortTapAction: shortTap)
    }

    /// 权威生效场景变化通知（终端/浏览器/前台 App 切换后回调，接线方自行切主线程）。
    var onActiveSceneChanged: ((ResolvedScene) -> Void)?
    /// 第二实例通过 events.sock 请求弹出设置窗口回调（start() 前一次性接线，消除并发竞态）。
    var onShowUI: (() -> Void)?

    /// 体检「重建通道」：重装 hidutil 映射（TapEngine 内部含 tap 健康自愈）。
    /// 暂停/恢复遥控（UI 菜单栏面板的暂停 toggle 入口）。幂等。
    func setRemoteSuspended(_ suspended: Bool) {
        keyMapper?.engine.setSuspended(suspended)
    }

    /// 识别按键模式开关：开启后按键引擎与语音链路均屏蔽真实触发，仅把实体按键回传给 UI 识别界面。
    func setKeyLearnMode(_ active: Bool, onKey: ((ButtonEvent) -> Void)? = nil) {
        voiceApp.keyLearnActive = active
        if active {
            keyMapper?.engine.setKeyLearnCapture { ev in
                onKey?(ev)
            }
        } else {
            keyMapper?.engine.setKeyLearnCapture(nil)
        }
    }

    /// 暂停态变化通知（引擎执行上下文回调，接线方自行切主线程）。接线期设置，之后只读。
    var onRemoteSuspendChanged: ((Bool) -> Void)?
    /// Secure Input 状态变化通知（TapEngine 回调，接线方自行切主线程）。
    var onSecureInputChanged: ((Bool) -> Void)?
    /// 自动识别到遥控器硬件通知（HID / BLE DIS 融合后回调，接线方自行切主线程）。
    var onRemoteDetected: ((DetectedRemote) -> Void)?
    /// 全部已匹配 HID 遥控器移除通知（不清除 RemoteIdentity，仅更新 UI 连接态与融合缓存）。
    var onHIDDisconnected: (() -> Void)?
    /// BLE DIS 先于 HID 到达时仅更新展示型号（不触发 hidutil 切换）。
    var onDISDisplayModel: ((RemoteModel) -> Void)?
    /// 只读：系统是否处于 Secure Input 激活态。
    var isSecureInputActive: Bool { tapEngine?.isSecureInputActive ?? false }

    /// 按键服务是否在跑（未启动时暂停开关无意义，UI 置灰）。
    var canSuspendRemote: Bool { keyMapper != nil }

    /// 只读：遥控是否处于暂停态（按键服务未启动时视为未暂停）。
    var isRemoteSuspended: Bool { keyMapper?.engine.isSuspended ?? false }

    func reinstallMapping() {
        tapEngine?.reinstallMapping(reason: "体检修复")
    }

    func runRepair() -> RepairReport {
        HealthMonitor.runRepair(runtime: health.sourcesSnapshot) { [weak self] in
            self?.reinstallMapping()
        }
    }
}
