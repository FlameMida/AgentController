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
    //   零同按组合：单手拇指操作，已彻底移除实机不支持的按住 OK 组合键与层 1。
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
    /// 安全输入保护态门控标志（与暂停/学习模式共享统一全链路阻断生命周期）。
    private var _secureInputBlocked = false
    /// 权威不可变语音路由快照（仅在 sessionQueue 读写，绝不反向获取外部锁）。
    private var _routingSnapshot = VoiceRoutingSnapshot()
    private var hasAppliedRoutingSnapshot = false

    /// 实体语音键按压归属与按压实例代际（sessionQueue 保护）。
    private var nextPhysicalPressGeneration: UInt64 = 0
    private var physicalVoiceDown = false
    private var physicalVoiceDeviceID: UInt64?
    private var currentPhysicalPressGeneration: UInt64?
    private var physicalVoiceDownAtNs: UInt64 = 0
    private var physicalPressSnapshot: VoiceRoutingSnapshot?
    private var physicalPressInvalidated = false
    /// 学习模式按压尾窗豁免（单调失效：退出学习或进入暂停/安全输入即不可逆清零）。
    private var physicalPressStayedInKeyLearn = false
    private var lastInvalidatedPressAtNs: UInt64 = 0
    private var lastShortTapCancelledAtNs: UInt64 = 0

    /// 单调递增开麦资格令牌（初值 1；仅在资格结束/失效点递增，全新有效按下严禁递增）。
    private var micEligibilityEpoch: UInt64 = 1

    /// 当前会话归属按压代际（nil = 无 HID 按压启动的独立 ATVV）与 BLE 流代际。
    private var sessionOwnerPressGeneration: UInt64?
    private var sessionStreamGeneration: UInt64?
    private var pendingGateSnapshot: VoiceRoutingSnapshot?
    private var sessionSnapshot: VoiceRoutingSnapshot?

    /// 长按门控状态：等待满 holdMs 期间暂存预卷帧，既不切默认麦克风也不发送快捷键。
    private var pendingHoldGate = false
    private var pendingHoldToken: UInt64 = 0
    private var holdGateWork: DispatchWorkItem?
    private var holdGateCancel: (() -> Void)?
    private var pendingGateInheritedRestore = false
    private var preRollFrames: [(frame: Data, sync: (predictor: Int16, stepIndex: Int)?)] = []
    private static let maxPreRollFrames = 60

    /// 单调时钟与有序 UI 通知调度器（生产默认系统时钟与主线程异步，单测可注入确定性替身）。
    var nowNsProvider: () -> UInt64 = { DispatchTime.now().uptimeNanoseconds }
    var voiceActiveNotifyDispatch: (@escaping () -> Void) -> Void = { block in DispatchQueue.main.async(execute: block) }
    var holdGateScheduler: ((Int, @escaping () -> Void) -> (() -> Void))?

    private struct VoiceSideEffects {
        var stopATVV: (reason: String, streamGen: UInt64)?
        var cancelMicOpenToken: UInt64?
        var releaseTail: (tailMs: Int, streamGen: UInt64?)?
        var shortTap: (action: Action, activationEpoch: UInt64)?
    }

    private func dispatchSideEffects(_ fx: VoiceSideEffects) {
        if let stop = fx.stopATVV {
            emitRequestStopATVV(reason: stop.reason, streamGeneration: stop.streamGen)
        }
        if let cancelToken = fx.cancelMicOpenToken {
            onCancelPendingMicOpen?(cancelToken)
        }
        if let tail = fx.releaseTail {
            emitPhysicalVoiceRelease(tailMs: tail.tailMs, streamGeneration: tail.streamGen)
        }
        if let st = fx.shortTap {
            onVoiceShortTapActionWithEpoch?(st.action, st.activationEpoch)
            onVoiceShortTapAction?(st.action)
        }
    }

    private func emitRequestStopATVV(reason: String, streamGeneration: UInt64) {
        onRequestStopATVVWithGeneration?(reason, streamGeneration)
        onRequestStopATVV?(reason)
    }

    private func emitPhysicalVoiceRelease(tailMs: Int, streamGeneration: UInt64?) {
        onPhysicalVoiceReleaseWithGeneration?(tailMs, streamGeneration)
        onPhysicalVoiceRelease?(tailMs)
    }

    private func enqueueVoiceActiveLocked(_ active: Bool) {
        guard let handler = onVoiceActive else { return }
        voiceActiveNotifyDispatch { handler(active) }
    }

    private func invalidateMicEligibilityLocked() -> UInt64 {
        let cancelToken = micEligibilityEpoch
        micEligibilityEpoch &+= 1
        if micEligibilityEpoch == 0 { micEligibilityEpoch = 1 }
        return cancelToken
    }

    private var isBlockedLocked: Bool {
        _suspended || _secureInputBlocked || _keyLearnActive
    }

    private func applyBlockEnteredLocked(reason: String, clearKeyLearnExemption: Bool) -> VoiceSideEffects {
        var fx = VoiceSideEffects()
        if clearKeyLearnExemption && physicalVoiceDown {
            physicalPressStayedInKeyLearn = false
        }
        if pendingHoldGate {
            let streamGen = sessionStreamGeneration ?? 0
            cancelHoldGateLocked()
            sessionIgnored = true
            sessionOwnerPressGeneration = nil
            sessionStreamGeneration = nil
            fx.stopATVV = (reason, streamGen)
        } else if sessionActive && !sessionEngaged {
            let streamGen = abortUnengagedSessionLocked()
            fx.stopATVV = (reason, streamGen)
        }

        let pressOwnsEngaged = sessionEngaged
            && currentPhysicalPressGeneration != nil
            && sessionOwnerPressGeneration == currentPhysicalPressGeneration
        if physicalVoiceDown && !pressOwnsEngaged {
            physicalPressSnapshot = nil
            physicalPressInvalidated = true
        }

        // 无论 physicalVoiceDown 真假，只要未发停流且当前无活动会话，均递增开麦令牌并异步取消匹配暂存开麦
        if fx.stopATVV == nil && !pendingHoldGate && !sessionActive {
            fx.cancelMicOpenToken = invalidateMicEligibilityLocked()
        }
        return fx
    }

    /// 暂停遥控（引擎 onSuspendChanged 接线）：与安全输入、学习模式共享全链路门控规则。
    var suspended: Bool {
        get { sessionQueue.sync { _suspended } }
        set {
            var fx = VoiceSideEffects()
            sessionQueue.sync {
                guard _suspended != newValue else { return }
                _suspended = newValue
                if newValue {
                    fx = applyBlockEnteredLocked(reason: "遥控已暂停，取消语音会话", clearKeyLearnExemption: true)
                }
            }
            dispatchSideEffects(fx)
        }
    }

    var secureInputBlocked: Bool {
        get { sessionQueue.sync { _secureInputBlocked } }
        set {
            var fx = VoiceSideEffects()
            sessionQueue.sync {
                guard _secureInputBlocked != newValue else { return }
                _secureInputBlocked = newValue
                if newValue {
                    fx = applyBlockEnteredLocked(reason: "进入安全输入保护态，取消语音会话", clearKeyLearnExemption: true)
                }
            }
            dispatchSideEffects(fx)
        }
    }

    var keyLearnActive: Bool {
        get { sessionQueue.sync { _keyLearnActive } }
        set {
            var fx = VoiceSideEffects()
            sessionQueue.sync {
                guard _keyLearnActive != newValue else { return }
                let wasActive = _keyLearnActive
                _keyLearnActive = newValue
                if newValue {
                    fx = applyBlockEnteredLocked(reason: "进入识别按键模式，取消语音会话", clearKeyLearnExemption: false)
                } else if wasActive && physicalVoiceDown {
                    // 学习模式 true → false 时若仍持有实体按压，不可逆清除学习模式尾窗豁免。
                    physicalPressStayedInKeyLearn = false
                }
            }
            dispatchSideEffects(fx)
        }
    }

    var isActionExecutionBlocked: Bool {
        sessionQueue.sync { isBlockedLocked }
    }

    var currentRoutingSnapshot: VoiceRoutingSnapshot {
        sessionQueue.sync { _routingSnapshot }
    }

    private func currentMicEligibilityTokenLocked(nowNs: UInt64) -> UInt64? {
        guard !isBlockedLocked else { return nil }
        guard _forwardAudio || _triggerVoiceTool else { return nil }
        guard _routingSnapshot.policy != .disabled else { return nil }
        if physicalPressInvalidated { return nil }
        if !physicalVoiceDown {
            if lastInvalidatedPressAtNs > 0,
               nowNs >= lastInvalidatedPressAtNs,
               (nowNs - lastInvalidatedPressAtNs) < 600_000_000 {
                return nil
            }
            if case .hold = _routingSnapshot.policy,
               lastShortTapCancelledAtNs > 0,
               nowNs >= lastShortTapCancelledAtNs,
               (nowNs - lastShortTapCancelledAtNs) < 600_000_000 {
                return nil
            }
        }
        return micEligibilityEpoch
    }

    /// ATVV 收到 0x08 MIC_REQUEST 或 CAPS 补发前查询当前有效开麦资格令牌（nil 表示拒收）。
    func micEligibilityToken() -> UInt64? {
        sessionQueue.sync {
            currentMicEligibilityTokenLocked(nowNs: nowNsProvider())
        }
    }

    /// ATVV 收到 0x08 MIC_REQUEST 前快速查询：与 micEligibilityToken 保持严格一致。
    var shouldAcceptATVVSession: Bool {
        micEligibilityToken() != nil
    }

    /// 原子提交完整不可变语音路由快照：中止在途预卷与未首帧会话、作废未拥有已激活录音的按压与过期暂存开麦。
    func applyRoutingSnapshot(_ next: VoiceRoutingSnapshot) {
        var fx = VoiceSideEffects()
        sessionQueue.sync {
            let oldSnapshot = _routingSnapshot
            _routingSnapshot = next
            hasAppliedRoutingSnapshot = true

            // 1) 在途且尚未正式激活的 pendingHoldGate，只要 next != pendingGateSnapshot：立刻中止预卷
            if pendingHoldGate, pendingGateSnapshot != next {
                let streamGen = sessionStreamGeneration ?? 0
                cancelHoldGateLocked()
                sessionIgnored = true
                sessionOwnerPressGeneration = nil
                sessionStreamGeneration = nil
                fx.stopATVV = ("语音路由快照变化，中止长按预卷", streamGen)
            }

            // 2) 在途且尚未首帧激活的会话（含空预卷到期等待首帧），只要 next != sessionSnapshot：完整首帧前配对清理
            if sessionActive && !sessionEngaged, sessionSnapshot != next {
                let streamGen = abortUnengagedSessionLocked()
                fx.stopATVV = ("语音路由快照变化，取消未首帧会话", streamGen)
            }

            // 3) 统一未拥有已激活录音的按压作废
            let pressOwnsEngaged = sessionEngaged
                && currentPhysicalPressGeneration != nil
                && sessionOwnerPressGeneration == currentPhysicalPressGeneration
            if physicalVoiceDown && !pressOwnsEngaged && !physicalPressInvalidated && physicalPressSnapshot != next {
                physicalPressSnapshot = nil
                physicalPressInvalidated = true
                if fx.stopATVV == nil && !pendingHoldGate && !sessionActive {
                    fx.cancelMicOpenToken = invalidateMicEligibilityLocked()
                }
            } else if fx.stopATVV == nil && !physicalVoiceDown && !pendingHoldGate && !sessionActive && next != oldSnapshot {
                fx.cancelMicOpenToken = invalidateMicEligibilityLocked()
            }
            // 4) sessionEngaged == true 的录音会话保留原 sessionSnapshot 正常松手收尾。
        }
        dispatchSideEffects(fx)
    }

    /// 按设备异常终止完整收尾入口（HID 单设备断连 / 全移除 / 系统睡眠）：零短按，仅收尾归属会话并开启 600ms 尾窗。
    func resetPhysicalVoicePress(deviceID: UInt64?, reason: String, nowNs: UInt64? = nil) {
        var fx = VoiceSideEffects()
        sessionQueue.sync {
            let ts = nowNs ?? nowNsProvider()
            if let deviceID {
                guard physicalVoiceDown && physicalVoiceDeviceID == deviceID else { return }
            } else {
                guard physicalVoiceDown || physicalPressInvalidated else { return }
            }

            let pressGen = currentPhysicalPressGeneration
            let ownsSession = (pressGen != nil && sessionOwnerPressGeneration == pressGen)
            let skipTailWindow = physicalPressStayedInKeyLearn && _keyLearnActive

            physicalVoiceDown = false
            physicalVoiceDeviceID = nil
            currentPhysicalPressGeneration = nil
            physicalPressSnapshot = nil
            physicalPressInvalidated = false
            physicalPressStayedInKeyLearn = false

            if !skipTailWindow {
                lastInvalidatedPressAtNs = ts
            }

            if !ownsSession {
                if !pendingHoldGate && !sessionActive {
                    fx.cancelMicOpenToken = invalidateMicEligibilityLocked()
                }
                return
            }

            if pendingHoldGate {
                let streamGen = sessionStreamGeneration ?? 0
                cancelHoldGateLocked()
                sessionIgnored = true
                sessionOwnerPressGeneration = nil
                sessionStreamGeneration = nil
                fx.stopATVV = (reason, streamGen)
            } else if sessionActive && !sessionEngaged {
                let streamGen = abortUnengagedSessionLocked()
                fx.stopATVV = (reason, streamGen)
            } else if sessionActive && sessionEngaged {
                let streamGen = abortEngagedSessionOnAbnormalResetLocked()
                fx.stopATVV = (reason, streamGen)
            }
        }
        dispatchSideEffects(fx)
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
        guard let tap = effectiveAction(SlotResolver.binding(in: config, profile: profile, key: .voice)?.tap),
              tap != .voice else { return nil }
        return tap
    }

    func setVoiceKeyBinding(policy: VoiceKeyTriggerPolicy, shortTapAction: Action?, activationEpoch: UInt64? = nil) {
        sessionQueue.sync {
            _routingSnapshot = VoiceRoutingSnapshot(
                policy: policy,
                shortTapAction: shortTapAction,
                triggerConfig: _routingSnapshot.triggerConfig,
                activationEpoch: activationEpoch ?? _routingSnapshot.activationEpoch
            )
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
        var fx = VoiceSideEffects()
        sessionQueue.sync {
            _forwardAudio = forwardAudio
            _triggerVoiceTool = triggerVoiceTool
            if !forwardAudio && !triggerVoiceTool {
                if pendingHoldGate {
                    let streamGen = sessionStreamGeneration ?? 0
                    cancelHoldGateLocked()
                    sessionIgnored = true
                    sessionOwnerPressGeneration = nil
                    sessionStreamGeneration = nil
                    fx.stopATVV = ("语音模式已关闭", streamGen)
                } else if !sessionActive {
                    // 无活动会话时关闭语音模式：递增开麦令牌并取消匹配暂存开麦请求，防跨关闭态复活。
                    fx.cancelMicOpenToken = invalidateMicEligibilityLocked()
                }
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
        dispatchSideEffects(fx)
    }

    /// 会话锁存（sessionQueue 保护）：一次语音会话实际执行过的操作。stop/结束只按锁存
    /// 状态对称清理——会话中把模式切到 off/macMic 不能跳过已做操作的回滚。
    private var sessionActive = false
    /// 是否已收到首帧并完成切麦/触发阶段（独立于 triggered，覆盖仅转发音频模式）。
    private var sessionEngaged = false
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
    /// 带 BLE 流代际的停流通知（生产与 T07 新接线优先使用）。
    var onRequestStopATVVWithGeneration: ((String, UInt64?) -> Void)?
    /// 取消未发出的延迟开麦请求（绑定预期 micEligibilityEpoch，不停止活动流）。
    var onCancelPendingMicOpen: ((UInt64?) -> Void)?
    /// 实体语音键松开时通知 ATVVBridge 准备收尾停麦（防止 click-to-talk 固件持续保活占用麦克风）。
    var onPhysicalVoiceRelease: ((Int) -> Void)?
    /// 带 BLE 流代际的松手尾音通知。
    var onPhysicalVoiceReleaseWithGeneration: ((Int, UInt64?) -> Void)?
    /// 语音键绑了非语音短按动作时，在短按取消语音后补发该短按动作。
    var onVoiceShortTapAction: ((Action) -> Void)?
    /// 携带绑定自带 activationEpoch 的语音短按动作通知。
    var onVoiceShortTapActionWithEpoch: ((Action, UInt64) -> Void)?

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
    /// 按压期间严格按设备互斥与三层代际隔离，松手严格按 6 步顺序执行。
    func handlePhysicalVoiceKey(isDown: Bool, deviceID: UInt64? = nil, nowNs: UInt64? = nil) {
        var fx = VoiceSideEffects()
        sessionQueue.sync {
            let ts = nowNs ?? nowNsProvider()
            if isDown {
                // 按压互斥：已有实体按压归属时，忽略其他设备新按下及同设备重复 keyDown
                guard !physicalVoiceDown else { return }
                nextPhysicalPressGeneration &+= 1
                physicalVoiceDown = true
                physicalVoiceDeviceID = deviceID
                currentPhysicalPressGeneration = nextPhysicalPressGeneration
                physicalVoiceDownAtNs = ts
                if !isBlockedLocked {
                    // 全新有效实体按下严禁递增 micEligibilityEpoch（承接同次按压先到的 MIC_REQUEST）
                    physicalPressInvalidated = false
                    physicalPressStayedInKeyLearn = false
                    lastInvalidatedPressAtNs = 0
                    lastShortTapCancelledAtNs = 0
                    physicalPressSnapshot = _routingSnapshot
                } else {
                    physicalPressSnapshot = nil
                    physicalPressInvalidated = true
                    physicalPressStayedInKeyLearn = (_keyLearnActive && !_suspended && !_secureInputBlocked)
                }
                return
            }

            // === 严格 6 步松手序（isDown == false）===
            // 第 1 步：无归属过滤
            guard physicalVoiceDown else { return }
            // 第 2 步：归属令牌校验（生产恒传非 nil 令牌；nil 仅兼容旧单测）
            guard deviceID == nil || deviceID == physicalVoiceDeviceID else { return }
            // 第 3 步：捕获局部不可变状态（先于清零）
            let pressGen = currentPhysicalPressGeneration
            let ownsSession = (pressGen != nil && sessionOwnerPressGeneration == pressGen)
            let pressSnap = physicalPressSnapshot
            let wasInvalidated = physicalPressInvalidated
            let stayedInKeyLearn = physicalPressStayedInKeyLearn
            let heldMs = (ts >= physicalVoiceDownAtNs)
                ? Int((ts - physicalVoiceDownAtNs) / 1_000_000)
                : Int.max

            // 第 4 步：清空成员归属
            physicalVoiceDown = false
            physicalVoiceDeviceID = nil
            currentPhysicalPressGeneration = nil
            physicalPressSnapshot = nil
            physicalPressInvalidated = false
            physicalPressStayedInKeyLearn = false

            // 第 5 步：作废按压短路
            if wasInvalidated {
                if !(stayedInKeyLearn && _keyLearnActive) {
                    lastInvalidatedPressAtNs = ts
                }
                return
            }

            // 第 6 步：按代际归属分离的活动会话尾音、非归属预卷保护与双分支短按处理
            if sessionActive {
                if ownsSession {
                    fx.releaseTail = (180, sessionStreamGeneration)
                }
                return
            }

            if pendingHoldGate && !ownsSession {
                return
            }

            if _keyLearnActive {
                return
            }

            let isHoldShortTap: Bool = {
                guard let pressSnap, case .hold(let thresholdMs) = pressSnap.policy else { return false }
                return pendingHoldGate || heldMs < thresholdMs
            }()

            if pendingHoldGate {
                // 子分支 A（归属预卷取消，必有 ownsSession == true）
                let streamGen = sessionStreamGeneration ?? 0
                cancelHoldGateLocked()
                sessionIgnored = true
                sessionOwnerPressGeneration = nil
                sessionStreamGeneration = nil
                if let pressSnap, case .hold(let thresholdMs) = pressSnap.policy {
                    fx.stopATVV = ("短按未达长按阈值 (\(heldMs)ms < \(thresholdMs)ms)", streamGen)
                    log("语音键短按 \(heldMs)ms < \(thresholdMs)ms，已取消本次语音输入")
                } else {
                    fx.stopATVV = ("实体语音键提前松开，取消预卷", streamGen)
                }
            } else {
                // 子分支 B（无会话松手）：严禁调用 onRequestStopATVV，仅取消匹配令牌的暂存开麦
                fx.cancelMicOpenToken = invalidateMicEligibilityLocked()
            }

            if isHoldShortTap, let pressSnap {
                lastShortTapCancelledAtNs = ts
                if !_suspended && !_secureInputBlocked, let action = pressSnap.shortTapAction {
                    fx.shortTap = (action, pressSnap.activationEpoch)
                }
            }
        }
        dispatchSideEffects(fx)
    }

    private func cancelHoldGateLocked() {
        pendingHoldGate = false
        pendingHoldToken &+= 1
        holdGateCancel?()
        holdGateCancel = nil
        holdGateWork?.cancel()
        holdGateWork = nil
        pendingGateSnapshot = nil
        preRollFrames.removeAll(keepingCapacity: false)
        if pendingGateInheritedRestore {
            pendingGateInheritedRestore = false
            micRestoreHandler()
        }
    }

    private func scheduleHoldGateLocked(remainingMs: Int, token: UInt64) {
        if let scheduler = holdGateScheduler {
            holdGateCancel = scheduler(remainingMs) { [weak self] in
                guard let self else { return }
                var fx = VoiceSideEffects()
                self.sessionQueue.sync {
                    if let stop = self.completeHoldGateIfStillPendingLocked(token: token) {
                        fx.stopATVV = stop
                    }
                }
                self.dispatchSideEffects(fx)
            }
        } else {
            let work = DispatchWorkItem { [weak self] in
                guard let self else { return }
                if let stop = self.completeHoldGateIfStillPendingLocked(token: token) {
                    DispatchQueue.global(qos: .userInitiated).async { [weak self] in
                        self?.emitRequestStopATVV(reason: stop.reason, streamGeneration: stop.streamGen)
                    }
                }
            }
            holdGateWork = work
            holdGateCancel = { work.cancel() }
            sessionQueue.asyncAfter(deadline: .now() + .milliseconds(remainingMs), execute: work)
        }
    }

    private func abortUnengagedSessionLocked() -> UInt64 {
        let streamGen = sessionStreamGeneration ?? 0
        let didForward = sessionForwardAudio
        let didSwitch = sessionSwitchedMic
        pendingMicSwitch = false
        pendingTrigger = false
        sessionActive = false
        sessionEngaged = false
        sessionForwardAudio = false
        sessionSwitchedMic = false
        sessionTrigger = false
        triggered = false
        sessionSnapshot = nil
        sessionOwnerPressGeneration = nil
        sessionStreamGeneration = nil
        sessionIgnored = true
        if didForward {
            sink.streamStopped()
        }
        if didSwitch {
            micRestoreHandler()
        }
        enqueueVoiceActiveLocked(false)
        return streamGen
    }

    private func abortEngagedSessionOnAbnormalResetLocked() -> UInt64 {
        let streamGen = sessionStreamGeneration ?? 0
        let didForward = sessionForwardAudio
        let didSwitch = sessionSwitchedMic
        let didTriggerRole = sessionTrigger
        let didFireTrigger = triggered
        pendingMicSwitch = false
        pendingTrigger = false
        sessionActive = false
        sessionEngaged = false
        sessionForwardAudio = false
        sessionSwitchedMic = false
        sessionTrigger = false
        triggered = false
        sessionSnapshot = nil
        sessionOwnerPressGeneration = nil
        sessionStreamGeneration = nil
        sessionIgnored = true
        if didTriggerRole && didFireTrigger {
            triggerEndHandler()
        }
        if didForward {
            sink.streamStopped()
        }
        if didSwitch {
            restoreWork?.cancel()
            restoreWork = nil
            micRestoreHandler()
        }
        enqueueVoiceActiveLocked(false)
        return streamGen
    }

    func atvvVoiceStarted() {
        atvvVoiceStarted(streamGeneration: 0)
    }

    func atvvVoiceStarted(streamGeneration: UInt64) {
        var stopReason: String?
        sessionQueue.sync {
            let nowNs = nowNsProvider()
            let snap = _routingSnapshot
            let plan = Self.sessionPlan(forwardAudio: _forwardAudio,
                                        triggerVoiceTool: _triggerVoiceTool,
                                        suspended: isBlockedLocked)
            let hadPendingRestore = restoreWork.map { !$0.isCancelled } ?? false
            let policyAllows = snap.policy != .disabled

            if (!plan.forwardAudio && !plan.trigger) || !policyAllows {
                sessionIgnored = true
                sessionOwnerPressGeneration = nil
                sessionStreamGeneration = nil
                if hadPendingRestore {
                    restoreWork?.cancel()
                    restoreWork = nil
                    micRestoreHandler()
                }
                if !policyAllows {
                    stopReason = "语音键未绑定语音输入"
                } else if isBlockedLocked {
                    stopReason = "当前处于阻断态，立即关闭语音流"
                }
                log("语音开始（已暂停、安全输入保护、学习模式、关闭语音模式或未绑定语音动作，忽略本次会话）")
                return
            }

            // 当前实体按压已作废：整个持续按住期间均拒绝启动（哪怕超过 600ms）
            if physicalPressInvalidated {
                sessionIgnored = true
                sessionOwnerPressGeneration = nil
                sessionStreamGeneration = nil
                if hadPendingRestore {
                    restoreWork?.cancel()
                    restoreWork = nil
                    micRestoreHandler()
                }
                stopReason = "实体按压已作废，拒绝迟到语音流"
                log("语音开始被拦截（实体按压已作废）")
                return
            }

            // 松手或异常终止后 600ms 尾窗防护（仅无有效新按压时生效）
            if !physicalVoiceDown {
                if lastInvalidatedPressAtNs > 0,
                   nowNs >= lastInvalidatedPressAtNs,
                   (nowNs - lastInvalidatedPressAtNs) < 600_000_000 {
                    sessionIgnored = true
                    sessionOwnerPressGeneration = nil
                    sessionStreamGeneration = nil
                    if hadPendingRestore {
                        restoreWork?.cancel()
                        restoreWork = nil
                        micRestoreHandler()
                    }
                    stopReason = "作废按压尾窗内迟到流立即关闭"
                    log("语音开始被拦截（作废按压 600ms 保护窗内）")
                    return
                }
                if case .hold = snap.policy,
                   lastShortTapCancelledAtNs > 0,
                   nowNs >= lastShortTapCancelledAtNs,
                   (nowNs - lastShortTapCancelledAtNs) < 600_000_000 {
                    sessionIgnored = true
                    sessionOwnerPressGeneration = nil
                    sessionStreamGeneration = nil
                    if hadPendingRestore {
                        restoreWork?.cancel()
                        restoreWork = nil
                        micRestoreHandler()
                    }
                    stopReason = "短按迟到流立即关闭"
                    log("语音开始被拦截（实体语音键已在长按阈值前松开）")
                    return
                }
            }

            sessionIgnored = false
            restoreWork?.cancel()
            restoreWork = nil
            var inheritedMicRestore = false
            if hadPendingRestore {
                if plan.switchMic {
                    inheritedMicRestore = true
                } else {
                    micRestoreHandler()
                }
            }

            // 绑定本次会话归属按压代际（无有效实体按压则 nil = 独立 ATVV）与 BLE 流代际
            sessionOwnerPressGeneration = (physicalVoiceDown && !physicalPressInvalidated)
                ? currentPhysicalPressGeneration
                : nil
            sessionStreamGeneration = streamGeneration

            // 长按触发策略：先进入门控预卷窗，待满 holdMs 且未松手再确认
            if case .hold(let thresholdMs) = snap.policy {
                let elapsedMs = (physicalVoiceDown && nowNs >= physicalVoiceDownAtNs)
                    ? Int((nowNs - physicalVoiceDownAtNs) / 1_000_000)
                    : 0
                let remainingMs = max(0, thresholdMs - elapsedMs)
                if remainingMs > 0 {
                    pendingHoldGate = true
                    pendingHoldToken &+= 1
                    let token = pendingHoldToken
                    pendingGateInheritedRestore = inheritedMicRestore
                    pendingGateSnapshot = snap
                    preRollFrames.removeAll(keepingCapacity: true)
                    scheduleHoldGateLocked(remainingMs: remainingMs, token: token)
                    log("语音开始进入长按门控（剩余 \(remainingMs)ms，等待确认）")
                    return
                }
            }

            log("语音开始")
            beginImmediateSessionLocked(plan: plan, inheritedMicRestore: inheritedMicRestore, snapshot: snap)
            enqueueVoiceActiveLocked(true)
        }
        if let reason = stopReason {
            emitRequestStopATVV(reason: reason, streamGeneration: streamGeneration)
        }
    }

    private func beginImmediateSessionLocked(plan: (switchMic: Bool, trigger: Bool, forwardAudio: Bool),
                                             inheritedMicRestore: Bool,
                                             snapshot: VoiceRoutingSnapshot) {
        sessionActive = true
        sessionEngaged = false
        sessionSnapshot = snapshot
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

    /// 长按门控到期：非空预卷立即切麦、触发并回放；空预卷仅启动会话并保持 sessionEngaged == false 直至首帧到达。
    private func completeHoldGateIfStillPendingLocked(token: UInt64) -> (reason: String, streamGen: UInt64)? {
        guard pendingHoldGate, pendingHoldToken == token else { return nil }
        pendingHoldGate = false
        holdGateWork = nil
        holdGateCancel = nil
        let inheritedRestore = pendingGateInheritedRestore
        pendingGateInheritedRestore = false
        let gateSnap = pendingGateSnapshot ?? _routingSnapshot
        pendingGateSnapshot = nil
        let buffered = preRollFrames
        preRollFrames.removeAll(keepingCapacity: false)

        let plan = Self.sessionPlan(forwardAudio: _forwardAudio,
                                    triggerVoiceTool: _triggerVoiceTool,
                                    suspended: isBlockedLocked)
        let policyAllows = _routingSnapshot.policy != .disabled && gateSnap == _routingSnapshot
        guard (plan.forwardAudio || plan.trigger) && policyAllows else {
            let streamGen = sessionStreamGeneration ?? 0
            if inheritedRestore { micRestoreHandler() }
            sessionIgnored = true
            sessionOwnerPressGeneration = nil
            sessionStreamGeneration = nil
            return ("长按门控到期时处于阻断态或快照已变化", streamGen)
        }
        log("语音长按已确认，正式开启语音会话（回放预卷 \(buffered.count) 帧）")
        beginImmediateSessionLocked(plan: plan, inheritedMicRestore: inheritedRestore, snapshot: gateSnap)
        enqueueVoiceActiveLocked(true)
        if !buffered.isEmpty {
            engageMicAndTriggerIfPendingLocked()
            if sessionForwardAudio {
                for item in buffered {
                    if let sync = item.sync {
                        decoder.reset(predictor: sync.predictor, stepIndex: sync.stepIndex)
                    }
                    sink.write(post.process(decoder.decode(item.frame)))
                }
            }
        }
        return nil
    }

    private func engageMicAndTriggerIfPendingLocked() {
        let doMic = pendingMicSwitch
        let doTrig = pendingTrigger
        pendingMicSwitch = false
        pendingTrigger = false
        sessionEngaged = true
        // 已首帧激活录音的归属按压清空 physicalPressSnapshot，防止松手退回短按分支
        if let pressGen = currentPhysicalPressGeneration, sessionOwnerPressGeneration == pressGen {
            physicalPressSnapshot = nil
        }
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
        if switchedFromOther && doTrig && micSwitchSettleMs > 0 {
            usleep(useconds_t(micSwitchSettleMs) * 1000)
        }
        if doTrig {
            let cfg: VoiceTriggerConfig? = hasAppliedRoutingSnapshot
                ? (sessionSnapshot?.triggerConfig ?? _routingSnapshot.triggerConfig)
                : resolveTriggerConfig?()
            triggerBeginHandler(cfg)
        }
    }

    private var restoreWork: DispatchWorkItem?
    private var pendingMicSwitch = false
    private var pendingTrigger = false
    private var triggered = false

    func atvvVoiceStopped() {
        sessionQueue.sync {
            if pendingHoldGate {
                cancelHoldGateLocked()
                sessionOwnerPressGeneration = nil
                sessionStreamGeneration = nil
                log("语音在长按门控期内结束，已取消")
                return
            }
            if sessionIgnored {
                sessionIgnored = false
                sessionOwnerPressGeneration = nil
                sessionStreamGeneration = nil
                log("语音结束（已忽略）")
                return
            }
            guard sessionActive || sessionSwitchedMic || triggered else {
                sessionOwnerPressGeneration = nil
                sessionStreamGeneration = nil
                return
            }
            log("语音结束")
            pendingMicSwitch = false
            pendingTrigger = false
            let didForward = sessionForwardAudio
            let didSwitch = sessionSwitchedMic
            let didTriggerRole = sessionTrigger
            let didFireTrigger = triggered
            sessionActive = false
            sessionEngaged = false
            sessionForwardAudio = false
            sessionSwitchedMic = false
            sessionTrigger = false
            triggered = false
            sessionSnapshot = nil
            sessionOwnerPressGeneration = nil
            sessionStreamGeneration = nil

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
            enqueueVoiceActiveLocked(false)
        }
    }

    /// 服务停止兜底：语音会话仍在进行时按锁存状态强制收尾
    ///（松开触发键、还原默认麦克风），防止 stop 后修饰键粘住/麦克风停在 BlackHole。
    func forceEndSessionIfActive() {
        let needRestore: Bool = sessionQueue.sync {
            cancelHoldGateLocked()
            physicalVoiceDown = false
            physicalVoiceDeviceID = nil
            currentPhysicalPressGeneration = nil
            physicalPressSnapshot = nil
            physicalPressInvalidated = false
            physicalPressStayedInKeyLearn = false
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
            sessionEngaged = false
            sessionForwardAudio = false
            sessionSwitchedMic = false
            sessionTrigger = false
            triggered = false
            sessionSnapshot = nil
            sessionOwnerPressGeneration = nil
            sessionStreamGeneration = nil
            if active {
                log("服务停止：语音会话仍在进行，强制收尾")
                if didForward {
                    audioBridge?.stopImmediately()
                    sink.streamStopped()
                }
                enqueueVoiceActiveLocked(false)
            }
            return didSwitch || hadPendingMicRestore
        }
        // 即使 ATVV 已先发 VoiceStopped，普通 end 仍可能在等待最短按住/去抖；
        // 服务停止必须无条件取消延迟并同步补 keyUp/恢复输入法。
        VoiceTrigger.shutdown()
        if needRestore {
            micRestoreHandler()
        }
    }

    func atvvAudioFrame(_ frame: Data, sync: (predictor: Int16, stepIndex: Int)?) {
        var stopToSend: (reason: String, streamGen: UInt64)?
        sessionQueue.sync {
            if pendingHoldGate {
                if preRollFrames.count < Self.maxPreRollFrames {
                    preRollFrames.append((frame: frame, sync: sync))
                }
                return
            }
            if sessionIgnored { return }
            if !sessionEngaged {
                guard sessionActive else { return }
                guard !isBlockedLocked else {
                    let gen = abortUnengagedSessionLocked()
                    stopToSend = ("首帧前进入阻断态，取消未首帧会话", gen)
                    return
                }
                engageMicAndTriggerIfPendingLocked()
            }
            guard sessionForwardAudio else { return }
            if let sync {
                decoder.reset(predictor: sync.predictor, stepIndex: sync.stepIndex)
            }
            sink.write(post.process(decoder.decode(frame)))
        }
        if let stop = stopToSend {
            emitRequestStopATVV(reason: stop.reason, streamGeneration: stop.streamGen)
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

    // MARK: - V1.2.1 T07 语音全链路门控、跨快照替换与开麦令牌自测（health 套件）

    static func t07VoiceAndBLEGatingSelfCheck(into ctx: TestContext) {
        final class RecordingSink: PCMSink {
            var starts = 0
            var stops = 0
            var writtenSamples: [[Int16]] = []
            func streamStarted(sampleRate: Double) { starts += 1 }
            func write(_ samples: [Int16]) { writtenSamples.append(samples) }
            func streamStopped() { stops += 1 }
        }
        let sampleFrame = Data([0x77, 0x77, 0x77, 0x77])
        let capsV10: [UInt8] = [0x0B, 0x01, 0x00, 0x02, 0x00, 0x00, 0x78]
        let micReqPkt: [UInt8] = [0x08]
        let audioStartPkt: [UInt8] = [0x04, 0x00, 0x00, 0x01]
        let toolA = VoiceTriggerConfig(toolID: .chatterfly, keyName: "f18", mode: .hold)
        let toolB = VoiceTriggerConfig(toolID: .doubao, keyName: "f19", mode: .hold)
        let macroA = Action.macro(steps: [.text("macroA")])

        // ============================================================
        // 组 1: 语音全链路门控（预卷 / 空预卷到期等首帧 / 首帧前配对停流与有序 UI 通知 / 主线程短按 / 已激活录音收尾）
        // ============================================================
        do {
            // 案例 A: pendingHoldGate 满阈值前进入保护态 → 预卷取消、不切麦不触发
            var nowNs: UInt64 = 1_000_000_000
            let sinkA = RecordingSink()
            var micA = 0; var trigA = 0
            var stopsA: [(String, UInt64?)] = []
            var gateFiresA: [() -> Void] = []
            let appA = VoiceBridgeApp(
                outputName: nil, wavPath: nil, gainDB: 0, verbose: false,
                forwardAudio: true, triggerVoiceTool: true, primarySink: sinkA,
                micEngageDetailed: { micA += 1; return .switched(previous: 1) },
                micSwitchSettleMs: 0, micRestore: {},
                onTriggerBegin: { _ in trigA += 1 }, onTriggerEnd: {}
            )
            appA.nowNsProvider = { nowNs }
            appA.voiceActiveNotifyDispatch = { $0() }
            appA.holdGateScheduler = { _, fire in
                gateFiresA.append(fire)
                return {}
            }
            appA.applyRoutingSnapshot(VoiceRoutingSnapshot(policy: .hold(thresholdMs: 450), shortTapAction: macroA, triggerConfig: toolA, activationEpoch: 10))
            appA.onRequestStopATVVWithGeneration = { stopsA.append(($0, $1)) }
            appA.handlePhysicalVoiceKey(isDown: true, deviceID: 1, nowNs: nowNs)
            appA.atvvVoiceStarted(streamGeneration: 7)
            appA.atvvAudioFrame(sampleFrame, sync: (predictor: 1000, stepIndex: 10))
            nowNs += 100_000_000
            appA.secureInputBlocked = true
            gateFiresA.forEach { $0() } // 到期也必须因已取消而空操作
            let caseAOK = micA == 0 && trigA == 0 && sinkA.starts == 0 && sinkA.stops == 0
                && stopsA.count == 1 && stopsA.first?.1 == 7

            // 案例 B ①: AUDIO_START (immediate) 首帧前切入保护态 → 配对停流 + 有序 voiceActive 最终 false
            let sinkB1 = RecordingSink()
            var micB1 = 0; var trigB1 = 0; var vaB1: [Bool] = []
            var stopsB1: [(String, UInt64?)] = []
            let appB1 = VoiceBridgeApp(
                outputName: nil, wavPath: nil, gainDB: 0, verbose: false,
                forwardAudio: true, triggerVoiceTool: true, primarySink: sinkB1,
                micEngageDetailed: { micB1 += 1; return .switched(previous: 1) },
                micSwitchSettleMs: 0, micRestore: {},
                onTriggerBegin: { _ in trigB1 += 1 }, onTriggerEnd: {}
            )
            appB1.voiceActiveNotifyDispatch = { $0() }
            appB1.onVoiceActive = { vaB1.append($0) }
            appB1.onRequestStopATVVWithGeneration = { stopsB1.append(($0, $1)) }
            appB1.applyRoutingSnapshot(VoiceRoutingSnapshot(policy: .immediate, shortTapAction: nil, triggerConfig: toolA, activationEpoch: 1))
            appB1.atvvVoiceStarted(streamGeneration: 11)
            appB1.secureInputBlocked = true
            appB1.atvvAudioFrame(sampleFrame, sync: nil)
            appB1.atvvVoiceStopped()
            let caseB1OK = micB1 == 0 && trigB1 == 0
                && sinkB1.starts == 1 && sinkB1.stops == 1 && sinkB1.writtenSamples.isEmpty
                && vaB1 == [true, false] && stopsB1.count == 1 && stopsB1.first?.1 == 11

            // 案例 B ②: 空预卷满 holdMs 到期后、首帧未到前切入保护态 → 零切麦零触发、starts==stops==1、voiceActive 最终 false
            let sinkB2 = RecordingSink()
            var micB2 = 0; var trigB2 = 0; var vaB2: [Bool] = []
            var stopsB2: [(String, UInt64?)] = []
            var gateFiresB2: [() -> Void] = []
            let appB2 = VoiceBridgeApp(
                outputName: nil, wavPath: nil, gainDB: 0, verbose: false,
                forwardAudio: true, triggerVoiceTool: true, primarySink: sinkB2,
                micEngageDetailed: { micB2 += 1; return .switched(previous: 1) },
                micSwitchSettleMs: 0, micRestore: {},
                onTriggerBegin: { _ in trigB2 += 1 }, onTriggerEnd: {}
            )
            appB2.nowNsProvider = { nowNs }
            appB2.voiceActiveNotifyDispatch = { $0() }
            appB2.onVoiceActive = { vaB2.append($0) }
            appB2.onRequestStopATVVWithGeneration = { stopsB2.append(($0, $1)) }
            appB2.holdGateScheduler = { _, fire in gateFiresB2.append(fire); return {} }
            appB2.applyRoutingSnapshot(VoiceRoutingSnapshot(policy: .hold(thresholdMs: 100), shortTapAction: nil, triggerConfig: toolA, activationEpoch: 2))
            appB2.handlePhysicalVoiceKey(isDown: true, deviceID: 1, nowNs: nowNs)
            appB2.atvvVoiceStarted(streamGeneration: 12)
            // 不喂预卷帧，直接到期：空预卷应仅启动 sink，保持 sessionEngaged == false（零切麦零触发）
            gateFiresB2.forEach { $0() }
            let emptyRollStillUnengaged = micB2 == 0 && trigB2 == 0 && sinkB2.starts == 1 && sinkB2.stops == 0
            appB2.secureInputBlocked = true
            appB2.atvvAudioFrame(sampleFrame, sync: nil)
            appB2.atvvVoiceStopped()
            let caseB2OK = emptyRollStillUnengaged && micB2 == 0 && trigB2 == 0
                && sinkB2.starts == 1 && sinkB2.stops == 1 && sinkB2.writtenSamples.isEmpty
                && vaB2 == [true, false] && stopsB2.count == 1 && stopsB2.first?.1 == 12

            // 案例 C: 短按动作入主线程队列后切入保护/暂停态，及切代间隙 bindingEpoch=10 != 11 → 主线程复检拦截零执行
            var queuedMain: [() -> Void] = []
            var executedShortTap: [Action] = []
            var currentEpoch: UInt64 = 10
            let appC = VoiceBridgeApp(
                outputName: nil, wavPath: nil, gainDB: 0, verbose: false,
                forwardAudio: true, triggerVoiceTool: true,
                primarySink: RecordingSink(),
                micEngageDetailed: { .switched(previous: 1) }, micSwitchSettleMs: 0, micRestore: {},
                onTriggerBegin: { _ in }, onTriggerEnd: {}
            )
            appC.applyRoutingSnapshot(VoiceRoutingSnapshot(policy: .hold(thresholdMs: 450), shortTapAction: macroA, triggerConfig: toolA, activationEpoch: 10))
            appC.onVoiceShortTapActionWithEpoch = { action, bindingEpoch in
                queuedMain.append {
                    guard !appC.isActionExecutionBlocked, currentEpoch == bindingEpoch else { return }
                    executedShortTap.append(action)
                }
            }
            // C1: 入队后进保护态
            appC.handlePhysicalVoiceKey(isDown: true, deviceID: 1, nowNs: 1_000_000_000)
            appC.handlePhysicalVoiceKey(isDown: false, deviceID: 1, nowNs: 1_100_000_000)
            appC.secureInputBlocked = true
            queuedMain.forEach { $0() }; queuedMain.removeAll()
            let blockedBySecure = executedShortTap.isEmpty
            appC.secureInputBlocked = false
            // C2: 切代间隙（引擎已升至 11，但快照仍为 10）：松手自带 bindingEpoch=10，主线程复检 10 != 11 拦截
            appC.handlePhysicalVoiceKey(isDown: true, deviceID: 1, nowNs: 2_000_000_000)
            currentEpoch = 11
            appC.handlePhysicalVoiceKey(isDown: false, deviceID: 1, nowNs: 2_100_000_000)
            queuedMain.forEach { $0() }; queuedMain.removeAll()
            let blockedByEpoch = executedShortTap.isEmpty
            // C3: 正常态同代际放行
            appC.applyRoutingSnapshot(VoiceRoutingSnapshot(policy: .hold(thresholdMs: 450), shortTapAction: macroA, triggerConfig: toolA, activationEpoch: 11))
            appC.handlePhysicalVoiceKey(isDown: true, deviceID: 1, nowNs: 3_000_000_000)
            appC.handlePhysicalVoiceKey(isDown: false, deviceID: 1, nowNs: 3_100_000_000)
            queuedMain.forEach { $0() }; queuedMain.removeAll()
            let caseCOK = blockedBySecure && blockedByEpoch && executedShortTap == [macroA]

            // 案例 E: physicalVoiceDown == true && sessionEngaged == true，分测 ① 仅转发音频 与 ② 转发+触发工具
            func runCaseE(triggerTool: Bool) -> Bool {
                let sinkE = RecordingSink()
                var restores = 0; var tBeg = 0; var tEnd = 0
                var stopReq = 0; var shortFired = 0; var tails: [Int] = []
                let appE = VoiceBridgeApp(
                    outputName: nil, wavPath: nil, gainDB: 0, verbose: false,
                    forwardAudio: true, triggerVoiceTool: triggerTool, primarySink: sinkE,
                    micEngageDetailed: { .switched(previous: 1) }, micSwitchSettleMs: 0,
                    micRestore: { restores += 1 },
                    onTriggerBegin: { _ in tBeg += 1 }, onTriggerEnd: { tEnd += 1 }
                )
                appE.voiceActiveNotifyDispatch = { $0() }
                appE.applyRoutingSnapshot(VoiceRoutingSnapshot(policy: .immediate, shortTapAction: macroA, triggerConfig: toolA, activationEpoch: 1))
                appE.onRequestStopATVVWithGeneration = { _, _ in stopReq += 1 }
                appE.onPhysicalVoiceReleaseWithGeneration = { tail, _ in tails.append(tail) }
                appE.onVoiceShortTapAction = { _ in shortFired += 1 }
                appE.handlePhysicalVoiceKey(isDown: true, deviceID: 1, nowNs: 1_000_000_000)
                appE.atvvVoiceStarted(streamGeneration: 20)
                appE.atvvAudioFrame(sampleFrame, sync: (predictor: 1000, stepIndex: 10)) // 首帧激活 sessionEngaged == true
                // 进入保护态与暂停态并继续收到多帧音频
                appE.secureInputBlocked = true
                appE.suspended = true
                appE.atvvAudioFrame(sampleFrame, sync: nil)
                appE.atvvAudioFrame(sampleFrame, sync: nil)
                let preservedBeforeRelease = sinkE.stops == 0 && tEnd == 0 && stopReq == 0 && sinkE.writtenSamples.count == 3
                // 松开实体语音键并正常结束
                appE.handlePhysicalVoiceKey(isDown: false, deviceID: 1, nowNs: 1_600_000_000)
                appE.atvvVoiceStopped()
                let trigOK = triggerTool ? (tBeg == 1 && tEnd == 1) : (tBeg == 0 && tEnd == 0)
                return preservedBeforeRelease && sinkE.stops == 1 && tails == [180] && shortFired == 0 && trigOK
            }
            let caseE1OK = runCaseE(triggerTool: false)
            let caseE2OK = runCaseE(triggerTool: true)

            ctx.expect(caseAOK && caseB1OK && caseB2OK && caseCOK && caseE1OK && caseE2OK,
                       "语音全链路门控（预卷/空预卷到期等首帧/首帧前配对停流与有序 UI 通知/主线程短按/已激活录音收尾）",
                       detail: "A=\(caseAOK) B1=\(caseB1OK) B2=\(caseB2OK) C=\(caseCOK) E1=\(caseE1OK) E2=\(caseE2OK)")
        }

        // ============================================================
        // 组 2: 语音预卷与未首帧跨快照替换零混用（案例 C ①/②/③ 与案例 D ①/②）
        // ============================================================
        do {
            // 案例 C ①/②/③: pendingHoldGate 100ms 换快照 → 150ms 松手零旧宏 A，按住过 450ms 零触发零重启
            func runCaseC(_ nextSnap: VoiceRoutingSnapshot) -> Bool {
                func singleRun(releaseAt150: Bool) -> Bool {
                    var nowNs: UInt64 = 1_000_000_000
                    let sink = RecordingSink()
                    var mic = 0; var trig = 0; var shorts: [Action] = []; var stops = 0
                    var fires: [() -> Void] = []
                    let app = VoiceBridgeApp(
                        outputName: nil, wavPath: nil, gainDB: 0, verbose: false,
                        forwardAudio: true, triggerVoiceTool: true, primarySink: sink,
                        micEngageDetailed: { mic += 1; return .switched(previous: 1) },
                        micSwitchSettleMs: 0, micRestore: {},
                        onTriggerBegin: { _ in trig += 1 }, onTriggerEnd: {}
                    )
                    app.nowNsProvider = { nowNs }
                    app.voiceActiveNotifyDispatch = { $0() }
                    app.holdGateScheduler = { _, f in fires.append(f); return {} }
                    app.onVoiceShortTapAction = { shorts.append($0) }
                    app.onRequestStopATVVWithGeneration = { _, _ in stops += 1 }
                    app.applyRoutingSnapshot(VoiceRoutingSnapshot(policy: .hold(thresholdMs: 450), shortTapAction: macroA, triggerConfig: toolA, activationEpoch: 10))
                    app.handlePhysicalVoiceKey(isDown: true, deviceID: 1, nowNs: nowNs)
                    app.atvvVoiceStarted(streamGeneration: 30)
                    app.atvvAudioFrame(sampleFrame, sync: nil)
                    nowNs += 100_000_000
                    app.applyRoutingSnapshot(nextSnap)
                    if releaseAt150 {
                        nowNs += 50_000_000
                        app.handlePhysicalVoiceKey(isDown: false, deviceID: 1, nowNs: nowNs)
                    } else {
                        nowNs += 400_000_000
                        fires.forEach { $0() }
                        app.atvvVoiceStarted(streamGeneration: 31) // 持续按住期间迟到流也必须被拒绝
                    }
                    return mic == 0 && trig == 0 && shorts.isEmpty && sink.starts == 0 && stops >= 1
                }
                return singleRun(releaseAt150: true) && singleRun(releaseAt150: false)
            }
            let c1 = runCaseC(VoiceRoutingSnapshot(policy: .disabled, shortTapAction: nil, triggerConfig: toolB, activationEpoch: 11))
            let c2 = runCaseC(VoiceRoutingSnapshot(policy: .immediate, shortTapAction: nil, triggerConfig: toolB, activationEpoch: 11))
            let c3 = runCaseC(VoiceRoutingSnapshot(policy: .hold(thresholdMs: 450), shortTapAction: macroA, triggerConfig: toolB, activationEpoch: 10))

            // 案例 D ①: AUDIO_START 首帧前换工具 B / .disabled
            func runCaseD1(_ nextSnap: VoiceRoutingSnapshot) -> Bool {
                let sink = RecordingSink()
                var mic = 0; var trig = 0; var va: [Bool] = []; var stops = 0
                let app = VoiceBridgeApp(
                    outputName: nil, wavPath: nil, gainDB: 0, verbose: false,
                    forwardAudio: true, triggerVoiceTool: true, primarySink: sink,
                    micEngageDetailed: { mic += 1; return .switched(previous: 1) },
                    micSwitchSettleMs: 0, micRestore: {},
                    onTriggerBegin: { _ in trig += 1 }, onTriggerEnd: {}
                )
                app.voiceActiveNotifyDispatch = { $0() }
                app.onVoiceActive = { va.append($0) }
                app.onRequestStopATVVWithGeneration = { _, _ in stops += 1 }
                app.applyRoutingSnapshot(VoiceRoutingSnapshot(policy: .immediate, shortTapAction: nil, triggerConfig: toolA, activationEpoch: 1))
                app.atvvVoiceStarted(streamGeneration: 40)
                app.applyRoutingSnapshot(nextSnap)
                app.atvvAudioFrame(sampleFrame, sync: nil)
                app.atvvVoiceStopped()
                return mic == 0 && trig == 0 && sink.starts == 1 && sink.stops == 1
                    && sink.writtenSamples.isEmpty && va == [true, false] && stops == 1
            }
            let d1ToolB = runCaseD1(VoiceRoutingSnapshot(policy: .immediate, shortTapAction: nil, triggerConfig: toolB, activationEpoch: 2))
            let d1Disabled = runCaseD1(VoiceRoutingSnapshot(policy: .disabled, shortTapAction: nil, triggerConfig: toolA, activationEpoch: 2))

            // 案例 D ②: 空预卷到期后首帧前换工具 B
            let sinkD2 = RecordingSink()
            var micD2 = 0; var trigD2 = 0; var vaD2: [Bool] = []; var firesD2: [() -> Void] = []
            let appD2 = VoiceBridgeApp(
                outputName: nil, wavPath: nil, gainDB: 0, verbose: false,
                forwardAudio: true, triggerVoiceTool: true, primarySink: sinkD2,
                micEngageDetailed: { micD2 += 1; return .switched(previous: 1) },
                micSwitchSettleMs: 0, micRestore: {},
                onTriggerBegin: { _ in trigD2 += 1 }, onTriggerEnd: {}
            )
            appD2.voiceActiveNotifyDispatch = { $0() }
            appD2.onVoiceActive = { vaD2.append($0) }
            appD2.holdGateScheduler = { _, f in firesD2.append(f); return {} }
            appD2.applyRoutingSnapshot(VoiceRoutingSnapshot(policy: .hold(thresholdMs: 100), shortTapAction: nil, triggerConfig: toolA, activationEpoch: 1))
            appD2.handlePhysicalVoiceKey(isDown: true, deviceID: 1, nowNs: 1_000_000_000)
            appD2.atvvVoiceStarted(streamGeneration: 41)
            firesD2.forEach { $0() }
            appD2.applyRoutingSnapshot(VoiceRoutingSnapshot(policy: .hold(thresholdMs: 100), shortTapAction: nil, triggerConfig: toolB, activationEpoch: 1))
            appD2.atvvAudioFrame(sampleFrame, sync: nil)
            appD2.atvvVoiceStopped()
            let d2OK = micD2 == 0 && trigD2 == 0 && sinkD2.starts == 1 && sinkD2.stops == 1
                && sinkD2.writtenSamples.isEmpty && vaD2 == [true, false]

            ctx.expect(c1 && c2 && c3 && d1ToolB && d1Disabled && d2OK,
                       "语音预卷与未首帧跨快照替换零混用（案例 C ①/②/③ 与案例 D ①/②）",
                       detail: "c1=\(c1) c2=\(c2) c3=\(c3) d1B=\(d1ToolB) d1Dis=\(d1Disabled) d2=\(d2OK)")
        }

        // ============================================================
        // 组 3: 开麦令牌承接、无会话空闲短按与防跨阻断复活（案例 E ①(a)(b)(c)(d) 与 ②）
        // ============================================================
        do {
            // ① 作废取消匹配 pendingMicOpenToken 且 CAPS 复检失败零 MIC_OPEN
            var nowNs: UInt64 = 1_000_000_000
            var tx1: [[UInt8]] = []
            let app1 = VoiceBridgeApp(
                outputName: nil, wavPath: nil, gainDB: 0, verbose: false,
                forwardAudio: true, triggerVoiceTool: true, primarySink: RecordingSink(),
                micEngageDetailed: { .switched(previous: 1) }, micSwitchSettleMs: 0, micRestore: {},
                onTriggerBegin: { _ in }, onTriggerEnd: {}
            )
            app1.nowNsProvider = { nowNs }
            app1.applyRoutingSnapshot(VoiceRoutingSnapshot(policy: .hold(thresholdMs: 450), shortTapAction: macroA, triggerConfig: toolA, activationEpoch: 1))
            let br1 = ATVVBridge(delegate: app1, startCentral: false) { tx1.append($0) }
            br1.shouldAcceptMicRequestToken = { [weak app1] in app1?.micEligibilityToken() }
            app1.onCancelPendingMicOpen = { [weak br1] tok in br1?.cancelPendingMicOpen(expectedToken: tok) }
            app1.handlePhysicalVoiceKey(isDown: true, deviceID: 1, nowNs: nowNs)
            br1.simulateControlPacket(micReqPkt) // capsReady == false → 暂存 pendingMicOpenToken
            let storedBeforeInv = br1.currentPendingMicOpenToken != nil
            nowNs += 50_000_000
            app1.applyRoutingSnapshot(VoiceRoutingSnapshot(policy: .immediate, shortTapAction: nil, triggerConfig: toolB, activationEpoch: 2))
            br1.flushQueueForTest()
            br1.simulateControlPacket(capsV10)
            let e1OK = storedBeforeInv && tx1.filter { $0.first == 0x0C }.isEmpty

            // ①(a) 无会话空闲短按：stopRequests == 0，仅发带令牌 onCancelPendingMicOpen 并派发短按
            var stopsA0 = 0; var cancelTokensA0: [UInt64?] = []; var shortsA0: [Action] = []
            let app1a = VoiceBridgeApp(
                outputName: nil, wavPath: nil, gainDB: 0, verbose: false,
                forwardAudio: true, triggerVoiceTool: true, primarySink: RecordingSink(),
                micEngageDetailed: { .switched(previous: 1) }, micSwitchSettleMs: 0, micRestore: {},
                onTriggerBegin: { _ in }, onTriggerEnd: {}
            )
            app1a.applyRoutingSnapshot(VoiceRoutingSnapshot(policy: .hold(thresholdMs: 450), shortTapAction: macroA, triggerConfig: toolA, activationEpoch: 1))
            app1a.onRequestStopATVV = { _ in stopsA0 += 1 }
            app1a.onRequestStopATVVWithGeneration = { _, _ in stopsA0 += 1 }
            app1a.onCancelPendingMicOpen = { cancelTokensA0.append($0) }
            app1a.onVoiceShortTapAction = { shortsA0.append($0) }
            app1a.handlePhysicalVoiceKey(isDown: true, deviceID: 1, nowNs: 1_000_000_000)
            app1a.handlePhysicalVoiceKey(isDown: false, deviceID: 1, nowNs: 1_100_000_000)
            let e1aOK = stopsA0 == 0 && cancelTokensA0.count == 1 && cancelTokensA0.first! != nil && shortsA0 == [macroA]

            // ①(b) A 延迟 cancelPendingMicOpen(tA) 晚于 B 的 MIC_REQUEST(tB) 执行 → 不误清 B，CAPS 后严格 1 次 MIC_OPEN
            var tx1b: [[UInt8]] = []
            var delayedCancels: [UInt64?] = []
            let app1b = VoiceBridgeApp(
                outputName: nil, wavPath: nil, gainDB: 0, verbose: false,
                forwardAudio: true, triggerVoiceTool: true, primarySink: RecordingSink(),
                micEngageDetailed: { .switched(previous: 1) }, micSwitchSettleMs: 0, micRestore: {},
                onTriggerBegin: { _ in }, onTriggerEnd: {}
            )
            app1b.applyRoutingSnapshot(VoiceRoutingSnapshot(policy: .hold(thresholdMs: 450), shortTapAction: nil, triggerConfig: toolA, activationEpoch: 1))
            let br1b = ATVVBridge(delegate: app1b, startCentral: false) { tx1b.append($0) }
            br1b.shouldAcceptMicRequestToken = { [weak app1b] in app1b?.micEligibilityToken() }
            app1b.onCancelPendingMicOpen = { delayedCancels.append($0) } // 模拟延迟到达 BLE 队列
            // A 短按松手 → 捕获 tA 并递增至 tB
            app1b.handlePhysicalVoiceKey(isDown: true, deviceID: 1, nowNs: 1_000_000_000)
            app1b.handlePhysicalVoiceKey(isDown: false, deviceID: 1, nowNs: 1_080_000_000)
            // B 获得新有效按压并先发 MIC_REQUEST(tB)
            app1b.handlePhysicalVoiceKey(isDown: true, deviceID: 2, nowNs: 1_090_000_000)
            br1b.simulateControlPacket(micReqPkt)
            let tokenB = br1b.currentPendingMicOpenToken
            // 此时 A 的延迟取消到达 BLE 队列
            for tA in delayedCancels { br1b.cancelPendingMicOpen(expectedToken: tA) }
            br1b.flushQueueForTest()
            let survivedB = delayedCancels.count == 1
                && delayedCancels[0] != nil
                && delayedCancels[0] != tokenB
                && br1b.currentPendingMicOpenToken == tokenB
                && tokenB != nil
            // CAPS 到达 → B 严格发 1 次 MIC_OPEN
            br1b.simulateControlPacket(capsV10)
            let e1bOK = survivedB && tx1b.filter { $0.first == 0x0C }.count == 1

            // ①(c) 同次有效按压逆序 capsReady == false → MIC_REQUEST → HID keyDown → CAPS → 严格 1 次 MIC_OPEN 正常建流
            var tx1c: [[UInt8]] = []
            var trig1c = 0
            let sink1c = RecordingSink()
            let app1c = VoiceBridgeApp(
                outputName: nil, wavPath: nil, gainDB: 0, verbose: false,
                forwardAudio: true, triggerVoiceTool: true, primarySink: sink1c,
                micEngageDetailed: { .switched(previous: 1) }, micSwitchSettleMs: 0, micRestore: {},
                onTriggerBegin: { _ in trig1c += 1 }, onTriggerEnd: {}
            )
            app1c.applyRoutingSnapshot(VoiceRoutingSnapshot(policy: .immediate, shortTapAction: nil, triggerConfig: toolA, activationEpoch: 1))
            let br1c = ATVVBridge(delegate: app1c, startCentral: false) { tx1c.append($0) }
            br1c.shouldAcceptMicRequestToken = { [weak app1c] in app1c?.micEligibilityToken() }
            br1c.simulateControlPacket(micReqPkt) // 先于 HID keyDown 到达
            app1c.handlePhysicalVoiceKey(isDown: true, deviceID: 1, nowNs: 1_000_000_000) // 有效按下不得递增 micEligibilityEpoch
            br1c.simulateControlPacket(capsV10)
            br1c.simulateControlPacket(audioStartPkt)
            app1c.atvvAudioFrame(sampleFrame, sync: nil)
            let e1cOK = tx1c.filter { $0.first == 0x0C }.count == 1 && trig1c == 1 && sink1c.starts == 1

            // ①(d) 无实体按压暂存开麦跨阻断/关闭态防复活（keyLearn 进出含学习内按放 + secureInput 进出 + applyVoiceMode(false,false) 进出）
            func runCaseE1d(_ mode: Int) -> Bool {
                var tx: [[UInt8]] = []
                let app = VoiceBridgeApp(
                    outputName: nil, wavPath: nil, gainDB: 0, verbose: false,
                    forwardAudio: true, triggerVoiceTool: true, primarySink: RecordingSink(),
                    micEngageDetailed: { .switched(previous: 1) }, micSwitchSettleMs: 0, micRestore: {},
                    onTriggerBegin: { _ in }, onTriggerEnd: {}
                )
                app.applyRoutingSnapshot(VoiceRoutingSnapshot(policy: .immediate, shortTapAction: nil, triggerConfig: toolA, activationEpoch: 1))
                let br = ATVVBridge(delegate: app, startCentral: false) { tx.append($0) }
                br.shouldAcceptMicRequestToken = { [weak app] in app?.micEligibilityToken() }
                // 故意不连 onCancelPendingMicOpen 或先延后取消，验证单靠 micEligibilityEpoch 递增 + handleCaps 复检也严格零 MIC_OPEN
                br.simulateControlPacket(micReqPkt)
                switch mode {
                case 0:
                    app.keyLearnActive = true
                    app.handlePhysicalVoiceKey(isDown: true, deviceID: 1, nowNs: 1_000_000_000)
                    app.handlePhysicalVoiceKey(isDown: false, deviceID: 1, nowNs: 1_050_000_000)
                    app.keyLearnActive = false
                case 1:
                    app.secureInputBlocked = true
                    app.secureInputBlocked = false
                default:
                    app.applyVoiceMode(forwardAudio: false, triggerVoiceTool: false)
                    app.applyVoiceMode(forwardAudio: true, triggerVoiceTool: true)
                }
                br.simulateControlPacket(capsV10)
                return tx.filter { $0.first == 0x0C }.isEmpty
            }
            let e1dOK = runCaseE1d(0) && runCaseE1d(1) && runCaseE1d(2)

            // ② 作废按压持续按住 700ms 及松手后 599ms 拒绝启动，601ms 独立 ATVV 正常恢复
            var clock2: UInt64 = 1_000_000_000
            let sink2 = RecordingSink()
            let app2 = VoiceBridgeApp(
                outputName: nil, wavPath: nil, gainDB: 0, verbose: false,
                forwardAudio: true, triggerVoiceTool: true, primarySink: sink2,
                micEngageDetailed: { .switched(previous: 1) }, micSwitchSettleMs: 0, micRestore: {},
                onTriggerBegin: { _ in }, onTriggerEnd: {}
            )
            app2.nowNsProvider = { clock2 }
            app2.voiceActiveNotifyDispatch = { $0() }
            app2.applyRoutingSnapshot(VoiceRoutingSnapshot(policy: .hold(thresholdMs: 450), shortTapAction: macroA, triggerConfig: toolA, activationEpoch: 1))
            app2.handlePhysicalVoiceKey(isDown: true, deviceID: 1, nowNs: clock2)
            clock2 += 50_000_000
            app2.applyRoutingSnapshot(VoiceRoutingSnapshot(policy: .immediate, shortTapAction: nil, triggerConfig: toolB, activationEpoch: 2))
            clock2 += 700_000_000 // 持续按住 700ms > 600ms
            let blockedAt700Hold = !app2.shouldAcceptATVVSession
            app2.atvvVoiceStarted(streamGeneration: 50)
            let rejectedStartAt700 = sink2.starts == 0
            app2.atvvVoiceStopped()
            // 松手开启 600ms 尾窗
            app2.handlePhysicalVoiceKey(isDown: false, deviceID: 1, nowNs: clock2)
            clock2 += 599_000_000
            let blockedAt599 = !app2.shouldAcceptATVVSession
            app2.atvvVoiceStarted(streamGeneration: 51)
            let rejectedStartAt599 = sink2.starts == 0
            app2.atvvVoiceStopped()
            clock2 += 2_000_000 // 合计 601ms
            let recoveredAt601 = app2.shouldAcceptATVVSession
            app2.atvvVoiceStarted(streamGeneration: 52)
            let startedAt601 = sink2.starts == 1
            let e2OK = blockedAt700Hold && rejectedStartAt700 && blockedAt599 && rejectedStartAt599 && recoveredAt601 && startedAt601

            ctx.expect(e1OK && e1aOK && e1bOK && e1cOK && e1dOK && e2OK,
                       "开麦令牌承接、无会话空闲短按与防跨阻断复活（案例 E ①(a)(b)(c)(d) 与 ②）",
                       detail: "e1=\(e1OK) a=\(e1aOK) b=\(e1bOK) c=\(e1cOK) d=\(e1dOK) e2=\(e2OK)")
        }

        // ============================================================
        // 审查回归 1：CLI 纯语音模式（未调用 applyRoutingSnapshot 且 resolveTriggerConfig == nil）不覆写 VoiceTrigger.config
        // ============================================================
        do {
            var receivedCfg: VoiceTriggerConfig? = VoiceTriggerConfig(keyName: "sentinel")
            var trigCount = 0
            let cliApp = VoiceBridgeApp(
                outputName: nil, wavPath: nil, gainDB: 0, verbose: false,
                forwardAudio: true, triggerVoiceTool: true, primarySink: RecordingSink(),
                micEngageDetailed: { .switched(previous: 1) }, micSwitchSettleMs: 0, micRestore: {},
                onTriggerBegin: { cfg in
                    trigCount += 1
                    receivedCfg = cfg
                },
                onTriggerEnd: {}
            )
            cliApp.voiceActiveNotifyDispatch = { $0() }
            cliApp.atvvVoiceStarted(streamGeneration: 101)
            cliApp.atvvAudioFrame(sampleFrame, sync: nil)
            cliApp.atvvVoiceStopped()
            ctx.expect(trigCount == 1 && receivedCfg == nil,
                       "CLI 纯语音模式不传默认快照覆写 VoiceTrigger.config",
                       detail: "trigCount=\(trigCount) received=\(String(describing: receivedCfg))")
        }
    }

    // MARK: - V1.2.1 T07 多设备不可变锁存、按设备异常断连、双层流代际隔离与学习模式边界（hid 套件）

    static func t07HIDAndGenerationIsolationSelfCheck(into ctx: TestContext) {
        final class RecordingSink: PCMSink {
            var starts = 0
            var stops = 0
            var writtenSamples: [[Int16]] = []
            func streamStarted(sampleRate: Double) { starts += 1 }
            func write(_ samples: [Int16]) { writtenSamples.append(samples) }
            func streamStopped() { stops += 1 }
        }
        final class DevBox {}
        final class BridgeHIDDelegate: HIDEngineDelegate {
            var onEvent: ((ButtonEvent) -> Void)?
            func hidLog(_ message: String) {}
            func hidButton(_ event: ButtonEvent) { onEvent?(event) }
            func hidSeizeState(_ exclusive: Bool) {}
        }

        let sampleFrame = Data([0x77, 0x77, 0x77, 0x77])
        let capsV10: [UInt8] = [0x0B, 0x01, 0x00, 0x02, 0x00, 0x00, 0x78]
        let audioStartPkt: [UInt8] = [0x04, 0x00, 0x00, 0x01]
        let audioStopPkt: [UInt8] = [0x00]
        let toolA = VoiceTriggerConfig(toolID: .chatterfly, keyName: "f18", mode: .hold)
        let toolB = VoiceTriggerConfig(toolID: .doubao, keyName: "f19", mode: .hold)
        let macroA = Action.macro(steps: [.text("macroA")])

        // ============================================================
        // 案例 E ③(a)(b)(c)(d): 多设备不可变锁存与按设备移除
        // ============================================================
        do {
            // ③(a) A/B 同登记仅 A 移除 allRemoved == false，599ms 拒绝 / 601ms 恢复
            var nowNs: UInt64 = 1_000_000_000
            let delA = BridgeHIDDelegate()
            let hidA = HIDEngine(delegate: delA)
            let appA = VoiceBridgeApp(
                outputName: nil, wavPath: nil, gainDB: 0, verbose: false,
                forwardAudio: true, triggerVoiceTool: true, primarySink: RecordingSink(),
                micEngageDetailed: { .switched(previous: 1) }, micSwitchSettleMs: 0, micRestore: {},
                onTriggerBegin: { _ in }, onTriggerEnd: {}
            )
            appA.nowNsProvider = { nowNs }
            appA.voiceActiveNotifyDispatch = { $0() }
            appA.applyRoutingSnapshot(VoiceRoutingSnapshot(policy: .hold(thresholdMs: 450), shortTapAction: macroA, triggerConfig: toolA, activationEpoch: 1))
            var allRemovedCalls = 0
            var shortsA: [Action] = []
            appA.onVoiceShortTapAction = { shortsA.append($0) }
            delA.onEvent = { ev in if ev.key == .voice { appA.handlePhysicalVoiceKey(isDown: ev.isDown, deviceID: ev.sourceDeviceID, nowNs: ev.timeNs) } }
            hidA.onDeviceInstanceRemoved = { tok in appA.resetPhysicalVoicePress(deviceID: tok, reason: "devA removed", nowNs: nowNs) }
            hidA.onDeviceRemoved = { allRemovedCalls += 1 }
            let devA = DevBox(); let devB = DevBox()
            let tokA = hidA.simulateDeviceMatched(deviceKey: ObjectIdentifier(devA), model: .rc003, vendorID: 0x2717, productID: 0x32B8)
            let tokB = hidA.simulateDeviceMatched(deviceKey: ObjectIdentifier(devB), model: .rc003, vendorID: 0x2717, productID: 0x32B8)
            hidA.simulateInput(deviceKey: ObjectIdentifier(devA), usagePage: 0x07, usage: 0x3E, isDown: true, timeNs: nowNs)
            nowNs += 50_000_000
            appA.applyRoutingSnapshot(VoiceRoutingSnapshot(policy: .immediate, shortTapAction: nil, triggerConfig: toolB, activationEpoch: 2))
            hidA.simulateDeviceRemoved(deviceKey: ObjectIdentifier(devA)) // 仅 A 移除，B 仍在
            let onlyARemoved = tokA != 0 && tokB != 0 && tokA != tokB && allRemovedCalls == 0 && hidA.activeDeviceCount == 1 && shortsA.isEmpty
            nowNs += 599_000_000
            let rej599 = !appA.shouldAcceptATVVSession
            nowNs += 2_000_000
            let rec601 = appA.shouldAcceptATVVSession
            let c3aOK = onlyARemoved && rej599 && rec601

            // ③(b) A 录音期间 B 并发按下松开被互斥忽略，先移除 B 不中断 A、移除 A 立即配对收尾 A
            let sink3b = RecordingSink()
            var tEnd3b = 0; var rest3b = 0; var stopReq3b = 0
            let del3b = BridgeHIDDelegate()
            let hid3b = HIDEngine(delegate: del3b)
            let app3b = VoiceBridgeApp(
                outputName: nil, wavPath: nil, gainDB: 0, verbose: false,
                forwardAudio: true, triggerVoiceTool: true, primarySink: sink3b,
                micEngageDetailed: { .switched(previous: 1) }, micSwitchSettleMs: 0,
                micRestore: { rest3b += 1 }, onTriggerBegin: { _ in }, onTriggerEnd: { tEnd3b += 1 }
            )
            app3b.voiceActiveNotifyDispatch = { $0() }
            app3b.applyRoutingSnapshot(VoiceRoutingSnapshot(policy: .immediate, shortTapAction: nil, triggerConfig: toolA, activationEpoch: 1))
            app3b.onRequestStopATVVWithGeneration = { _, _ in stopReq3b += 1 }
            del3b.onEvent = { ev in if ev.key == .voice { app3b.handlePhysicalVoiceKey(isDown: ev.isDown, deviceID: ev.sourceDeviceID, nowNs: ev.timeNs) } }
            hid3b.onDeviceInstanceRemoved = { tok in app3b.resetPhysicalVoicePress(deviceID: tok, reason: "dev removed") }
            let d3bA = DevBox(); let d3bB = DevBox()
            _ = hid3b.simulateDeviceMatched(deviceKey: ObjectIdentifier(d3bA), model: .rc003)
            _ = hid3b.simulateDeviceMatched(deviceKey: ObjectIdentifier(d3bB), model: .rc003)
            hid3b.simulateInput(deviceKey: ObjectIdentifier(d3bA), usagePage: 0x07, usage: 0x3E, isDown: true, timeNs: 1_000_000_000)
            app3b.atvvVoiceStarted(streamGeneration: 60)
            app3b.atvvAudioFrame(sampleFrame, sync: nil)
            // B 并发按下松开 + 移除 B
            hid3b.simulateInput(deviceKey: ObjectIdentifier(d3bB), usagePage: 0x07, usage: 0x3E, isDown: true, timeNs: 1_100_000_000)
            hid3b.simulateInput(deviceKey: ObjectIdentifier(d3bB), usagePage: 0x07, usage: 0x3E, isDown: false, timeNs: 1_150_000_000)
            hid3b.simulateDeviceRemoved(deviceKey: ObjectIdentifier(d3bB))
            let aAliveAfterB = sink3b.stops == 0 && tEnd3b == 0 && stopReq3b == 0
            // 移除 A → 立即配对收尾
            hid3b.simulateDeviceRemoved(deviceKey: ObjectIdentifier(d3bA))
            let aClosedAfterA = sink3b.stops == 1 && tEnd3b == 1 && rest3b == 1 && stopReq3b == 1
            let c3bOK = aAliveAfterB && aClosedAfterA

            // ③(c) Google A 按 0x0C:0x0221 录音期间热插拔小米 B，A 松手正常送达 releaseTails == [180]，B 随后可获归属
            let sink3c = RecordingSink()
            var tails3c: [Int] = []
            let del3c = BridgeHIDDelegate()
            let hid3c = HIDEngine(delegate: del3c)
            let app3c = VoiceBridgeApp(
                outputName: nil, wavPath: nil, gainDB: 0, verbose: false,
                forwardAudio: true, triggerVoiceTool: true, primarySink: sink3c,
                micEngageDetailed: { .switched(previous: 1) }, micSwitchSettleMs: 0, micRestore: {},
                onTriggerBegin: { _ in }, onTriggerEnd: {}
            )
            app3c.voiceActiveNotifyDispatch = { $0() }
            app3c.applyRoutingSnapshot(VoiceRoutingSnapshot(policy: .immediate, shortTapAction: nil, triggerConfig: toolA, activationEpoch: 1))
            app3c.onPhysicalVoiceReleaseWithGeneration = { tail, _ in tails3c.append(tail) }
            del3c.onEvent = { ev in if ev.key == .voice { app3c.handlePhysicalVoiceKey(isDown: ev.isDown, deviceID: ev.sourceDeviceID, nowNs: ev.timeNs) } }
            let dGoogle = DevBox(); let dXiaomi = DevBox()
            _ = hid3c.simulateDeviceMatched(deviceKey: ObjectIdentifier(dGoogle), model: .g9n9n)
            hid3c.simulateInput(deviceKey: ObjectIdentifier(dGoogle), usagePage: 0x0C, usage: 0x0221, isDown: true, timeNs: 1_000_000_000)
            app3c.atvvVoiceStarted(streamGeneration: 61)
            app3c.atvvAudioFrame(sampleFrame, sync: nil)
            // 热接入小米 B（改变全局 activeModel → rc003）
            _ = hid3c.simulateDeviceMatched(deviceKey: ObjectIdentifier(dXiaomi), model: .rc003)
            hid3c.simulateInput(deviceKey: ObjectIdentifier(dGoogle), usagePage: 0x0C, usage: 0x0221, isDown: false, timeNs: 1_500_000_000)
            app3c.atvvVoiceStopped()
            let aReleasedOK = tails3c == [180]
            // B 随后按下可获得新归属
            hid3c.simulateInput(deviceKey: ObjectIdentifier(dXiaomi), usagePage: 0x07, usage: 0x3E, isDown: true, timeNs: 2_000_000_000)
            app3c.atvvVoiceStarted(streamGeneration: 62)
            app3c.atvvAudioFrame(sampleFrame, sync: nil)
            hid3c.simulateInput(deviceKey: ObjectIdentifier(dXiaomi), usagePage: 0x07, usage: 0x3E, isDown: false, timeNs: 2_500_000_000)
            let c3cOK = aReleasedOK && tails3c == [180, 180]

            // ③(d) 热改 remoteUsageOverrides + 重复 keyDown 仍复用原 .voice 锁存，松手 releaseTails == [180] 恰好一次
            let sink3d = RecordingSink()
            var tails3d: [Int] = []
            var seenKeys3d: [(RemoteKey, Bool)] = []
            let del3d = BridgeHIDDelegate()
            let hid3d = HIDEngine(delegate: del3d)
            let app3d = VoiceBridgeApp(
                outputName: nil, wavPath: nil, gainDB: 0, verbose: false,
                forwardAudio: true, triggerVoiceTool: true, primarySink: sink3d,
                micEngageDetailed: { .switched(previous: 1) }, micSwitchSettleMs: 0, micRestore: {},
                onTriggerBegin: { _ in }, onTriggerEnd: {}
            )
            app3d.voiceActiveNotifyDispatch = { $0() }
            app3d.applyRoutingSnapshot(VoiceRoutingSnapshot(policy: .immediate, shortTapAction: nil, triggerConfig: toolA, activationEpoch: 1))
            app3d.onPhysicalVoiceReleaseWithGeneration = { tail, _ in tails3d.append(tail) }
            del3d.onEvent = { ev in
                seenKeys3d.append((ev.key, ev.isDown))
                if ev.key == .voice {
                    app3d.handlePhysicalVoiceKey(isDown: ev.isDown, deviceID: ev.sourceDeviceID, nowNs: ev.timeNs)
                }
            }
            let d3d = DevBox()
            _ = hid3d.simulateDeviceMatched(deviceKey: ObjectIdentifier(d3d), model: .g9n9n)
            hid3d.simulateInput(deviceKey: ObjectIdentifier(d3d), usagePage: 0x0C, usage: 0x0221, isDown: true, timeNs: 1_000_000_000)
            app3d.atvvVoiceStarted(streamGeneration: 63)
            app3d.atvvAudioFrame(sampleFrame, sync: nil)
            // 热改 overrides 将 0x0C:0x0221 改映为 .star，并发重复 keyDown 再松手
            hid3d.setUsageOverrides(["star": "0x0C:0x0221"])
            hid3d.simulateInput(deviceKey: ObjectIdentifier(d3d), usagePage: 0x0C, usage: 0x0221, isDown: true, timeNs: 1_200_000_000)
            hid3d.simulateInput(deviceKey: ObjectIdentifier(d3d), usagePage: 0x0C, usage: 0x0221, isDown: false, timeNs: 1_400_000_000)
            let repeatKeptVoice = seenKeys3d.count == 3
                && seenKeys3d[0].0 == .voice && seenKeys3d[1].0 == .voice && seenKeys3d[2].0 == .voice && !seenKeys3d[2].1
            hid3d.stop()
            let stopClearedOK = hid3d.activeDeviceCount == 0 && hid3d.activePressedKeyCount == 0
            let c3dOK = repeatKeptVoice && tails3d == [180] && stopClearedOK

            // ============================================================
            // 案例 E ④(a)(b)(c)(d): HID 断连、独立 ATVV 预卷与 180ms 尾音双层代际隔离
            // ============================================================
            // ④(a) A 持实体按压处于待首帧（含空预卷到期待首帧）时 A 断连 → 立即配对收尾、后续帧丢弃、atvvVoiceStopped 不重停
            let sink4a = RecordingSink()
            var mic4a = 0; var trig4a = 0; var va4a: [Bool] = []; var stop4a: [UInt64?] = []
            var fires4a: [() -> Void] = []
            let app4a = VoiceBridgeApp(
                outputName: nil, wavPath: nil, gainDB: 0, verbose: false,
                forwardAudio: true, triggerVoiceTool: true, primarySink: sink4a,
                micEngageDetailed: { mic4a += 1; return .switched(previous: 1) }, micSwitchSettleMs: 0, micRestore: {},
                onTriggerBegin: { _ in trig4a += 1 }, onTriggerEnd: {}
            )
            app4a.voiceActiveNotifyDispatch = { $0() }
            app4a.onVoiceActive = { va4a.append($0) }
            app4a.onRequestStopATVVWithGeneration = { _, g in stop4a.append(g) }
            app4a.holdGateScheduler = { _, f in fires4a.append(f); return {} }
            app4a.applyRoutingSnapshot(VoiceRoutingSnapshot(policy: .hold(thresholdMs: 100), shortTapAction: nil, triggerConfig: toolA, activationEpoch: 1))
            app4a.handlePhysicalVoiceKey(isDown: true, deviceID: 1, nowNs: 1_000_000_000)
            app4a.atvvVoiceStarted(streamGeneration: 70)
            fires4a.forEach { $0() } // 空预卷到期，sessionActive == true && sessionEngaged == false
            app4a.resetPhysicalVoicePress(deviceID: 1, reason: "hid disconnect", nowNs: 1_200_000_000)
            app4a.atvvAudioFrame(sampleFrame, sync: nil)
            app4a.atvvVoiceStopped()
            let c4aOK = mic4a == 0 && trig4a == 0 && sink4a.starts == 1 && sink4a.stops == 1
                && sink4a.writtenSamples.isEmpty && va4a == [true, false] && stop4a == [70]

            // ④(b) A 持实体按压处于 sessionEngaged == true 时 A 断连 → 配对结束、后续帧丢弃、atvvVoiceStopped 不重复停流/释放热键
            let sink4b = RecordingSink()
            var rest4b = 0; var tBeg4b = 0; var tEnd4b = 0; var va4b: [Bool] = []; var stop4b: [UInt64?] = []
            let app4b = VoiceBridgeApp(
                outputName: nil, wavPath: nil, gainDB: 0, verbose: false,
                forwardAudio: true, triggerVoiceTool: true, primarySink: sink4b,
                micEngageDetailed: { .switched(previous: 1) }, micSwitchSettleMs: 0,
                micRestore: { rest4b += 1 },
                onTriggerBegin: { _ in tBeg4b += 1 }, onTriggerEnd: { tEnd4b += 1 }
            )
            app4b.voiceActiveNotifyDispatch = { $0() }
            app4b.onVoiceActive = { va4b.append($0) }
            app4b.onRequestStopATVVWithGeneration = { _, g in stop4b.append(g) }
            app4b.applyRoutingSnapshot(VoiceRoutingSnapshot(policy: .immediate, shortTapAction: nil, triggerConfig: toolA, activationEpoch: 1))
            app4b.handlePhysicalVoiceKey(isDown: true, deviceID: 1, nowNs: 1_000_000_000)
            app4b.atvvVoiceStarted(streamGeneration: 71)
            app4b.atvvAudioFrame(sampleFrame, sync: nil)
            app4b.resetPhysicalVoicePress(deviceID: 1, reason: "hid disconnect", nowNs: 1_300_000_000)
            app4b.atvvAudioFrame(sampleFrame, sync: nil) // 迟到帧必须丢弃
            app4b.atvvVoiceStopped() // 绝不重复停流或释放热键
            let c4bOK = sink4b.starts == 1 && sink4b.stops == 1 && sink4b.writtenSamples.count == 1
                && tBeg4b == 1 && tEnd4b == 1 && rest4b == 1 && va4b == [true, false] && stop4b == [71]

            // ④(c) 独立 ATVV (sessionOwnerPressGeneration == nil) ① 已激活开学习 B 按下断连 & ② 预卷期 B 按下松手均零干扰
            let sink4c1 = RecordingSink()
            var tEnd4c1 = 0; var stop4c1 = 0
            let app4c1 = VoiceBridgeApp(
                outputName: nil, wavPath: nil, gainDB: 0, verbose: false,
                forwardAudio: true, triggerVoiceTool: true, primarySink: sink4c1,
                micEngageDetailed: { .switched(previous: 1) }, micSwitchSettleMs: 0, micRestore: {},
                onTriggerBegin: { _ in }, onTriggerEnd: { tEnd4c1 += 1 }
            )
            app4c1.voiceActiveNotifyDispatch = { $0() }
            app4c1.onRequestStopATVVWithGeneration = { _, _ in stop4c1 += 1 }
            app4c1.applyRoutingSnapshot(VoiceRoutingSnapshot(policy: .immediate, shortTapAction: nil, triggerConfig: toolA, activationEpoch: 1))
            app4c1.atvvVoiceStarted(streamGeneration: 72) // 无 HID 实体按压
            app4c1.atvvAudioFrame(sampleFrame, sync: nil)
            app4c1.keyLearnActive = true
            app4c1.handlePhysicalVoiceKey(isDown: true, deviceID: 2, nowNs: 1_100_000_000)
            app4c1.resetPhysicalVoicePress(deviceID: 2, reason: "B disconnect", nowNs: 1_200_000_000)
            app4c1.atvvAudioFrame(sampleFrame, sync: nil)
            let c4c1OK = sink4c1.stops == 0 && tEnd4c1 == 0 && stop4c1 == 0 && sink4c1.writtenSamples.count == 2

            let sink4c2 = RecordingSink()
            var stop4c2 = 0; var trig4c2 = 0; var fires4c2: [() -> Void] = []
            let app4c2 = VoiceBridgeApp(
                outputName: nil, wavPath: nil, gainDB: 0, verbose: false,
                forwardAudio: true, triggerVoiceTool: true, primarySink: sink4c2,
                micEngageDetailed: { .switched(previous: 1) }, micSwitchSettleMs: 0, micRestore: {},
                onTriggerBegin: { _ in trig4c2 += 1 }, onTriggerEnd: {}
            )
            app4c2.voiceActiveNotifyDispatch = { $0() }
            app4c2.onRequestStopATVVWithGeneration = { _, _ in stop4c2 += 1 }
            app4c2.holdGateScheduler = { _, f in fires4c2.append(f); return {} }
            app4c2.applyRoutingSnapshot(VoiceRoutingSnapshot(policy: .hold(thresholdMs: 450), shortTapAction: macroA, triggerConfig: toolA, activationEpoch: 1))
            app4c2.atvvVoiceStarted(streamGeneration: 73) // 独立 ATVV 进入预卷
            app4c2.atvvAudioFrame(sampleFrame, sync: nil)
            app4c2.handlePhysicalVoiceKey(isDown: true, deviceID: 2, nowNs: 1_000_000_000)
            app4c2.handlePhysicalVoiceKey(isDown: false, deviceID: 2, nowNs: 1_050_000_000)
            fires4c2.forEach { $0() }
            let c4c2OK = stop4c2 == 0 && trig4c2 == 1 && sink4c2.starts == 1

            // ④(d) 180ms 尾音窗内 ① B 按放、② B 按断、③ A 二次按放/断、④ B 按→换快照→B 放（含 A 先停变体）
            func runCase4dSub(_ sub: Int) -> Bool {
                let sink = RecordingSink()
                var tails: [(Int, UInt64?)] = []; var stops = 0; var shorts: [Action] = []
                let app2 = VoiceBridgeApp(
                    outputName: nil, wavPath: nil, gainDB: 0, verbose: false,
                    forwardAudio: true, triggerVoiceTool: true, primarySink: sink,
                    micEngageDetailed: { .switched(previous: 1) }, micSwitchSettleMs: 0, micRestore: {},
                    onTriggerBegin: { _ in }, onTriggerEnd: {}
                )
                app2.voiceActiveNotifyDispatch = { $0() }
                app2.onPhysicalVoiceReleaseWithGeneration = { tails.append(($0, $1)) }
                app2.onRequestStopATVVWithGeneration = { _, _ in stops += 1 }
                app2.onVoiceShortTapAction = { shorts.append($0) }
                app2.applyRoutingSnapshot(VoiceRoutingSnapshot(policy: .immediate, shortTapAction: macroA, triggerConfig: toolA, activationEpoch: 1))
                app2.handlePhysicalVoiceKey(isDown: true, deviceID: 1, nowNs: 1_000_000_000)
                app2.atvvVoiceStarted(streamGeneration: 80)
                app2.atvvAudioFrame(sampleFrame, sync: nil)
                app2.handlePhysicalVoiceKey(isDown: false, deviceID: 1, nowNs: 1_500_000_000)
                switch sub {
                case 1:
                    app2.handlePhysicalVoiceKey(isDown: true, deviceID: 2, nowNs: 1_550_000_000)
                    app2.handlePhysicalVoiceKey(isDown: false, deviceID: 2, nowNs: 1_600_000_000)
                case 2:
                    app2.handlePhysicalVoiceKey(isDown: true, deviceID: 2, nowNs: 1_550_000_000)
                    app2.resetPhysicalVoicePress(deviceID: 2, reason: "B disc", nowNs: 1_600_000_000)
                case 3:
                    app2.handlePhysicalVoiceKey(isDown: true, deviceID: 1, nowNs: 1_550_000_000)
                    app2.handlePhysicalVoiceKey(isDown: false, deviceID: 1, nowNs: 1_600_000_000)
                    app2.handlePhysicalVoiceKey(isDown: true, deviceID: 1, nowNs: 1_610_000_000)
                    app2.resetPhysicalVoicePress(deviceID: 1, reason: "A2 disc", nowNs: 1_620_000_000)
                case 4:
                    // B 在 hold 策略下按下 → 换快照 → B 松手（覆盖 A 尾音先结束与 A 尾音未结束两种变体）
                    app2.applyRoutingSnapshot(VoiceRoutingSnapshot(policy: .hold(thresholdMs: 450), shortTapAction: macroA, triggerConfig: toolA, activationEpoch: 1))
                    app2.handlePhysicalVoiceKey(isDown: true, deviceID: 2, nowNs: 1_550_000_000)
                    app2.applyRoutingSnapshot(VoiceRoutingSnapshot(policy: .hold(thresholdMs: 450), shortTapAction: nil, triggerConfig: toolB, activationEpoch: 2))
                    app2.atvvVoiceStopped() // 变体 1：A 尾音先结束再 B 松手
                    app2.handlePhysicalVoiceKey(isDown: false, deviceID: 2, nowNs: 1_600_000_000)
                    return tails.count == 1 && tails[0].0 == 180 && tails[0].1 == 80 && stops == 0 && shorts.isEmpty
                case 5:
                    // 变体 2：A 尾音仍在进行中，B 按下 → 换快照 → B 先松手，A 原尾音零干扰且零旧短按
                    app2.applyRoutingSnapshot(VoiceRoutingSnapshot(policy: .hold(thresholdMs: 450), shortTapAction: macroA, triggerConfig: toolA, activationEpoch: 1))
                    app2.handlePhysicalVoiceKey(isDown: true, deviceID: 2, nowNs: 1_550_000_000)
                    app2.applyRoutingSnapshot(VoiceRoutingSnapshot(policy: .hold(thresholdMs: 450), shortTapAction: nil, triggerConfig: toolB, activationEpoch: 2))
                    app2.handlePhysicalVoiceKey(isDown: false, deviceID: 2, nowNs: 1_600_000_000)
                    return tails.count == 1 && tails[0].0 == 180 && tails[0].1 == 80 && stops == 0 && sink.stops == 0 && shorts.isEmpty
                default: break
                }
                return tails.count == 1 && tails[0].0 == 180 && tails[0].1 == 80 && stops == 0 && sink.stops == 0 && shorts.isEmpty
            }
            let c4d14OK = runCase4dSub(1) && runCase4dSub(2) && runCase4dSub(3) && runCase4dSub(4) && runCase4dSub(5)

            // ④(d) ⑤ BLE 流内重入 0x04 AUDIO_START 保留原尾音定时器 & ⑥ 迟到 s1 请求在 s2 启动后被丢弃
            var tx4d: [[UInt8]] = []
            var scheduledRel: [(Int, DispatchWorkItem)] = []
            let app4d = VoiceBridgeApp(
                outputName: nil, wavPath: nil, gainDB: 0, verbose: false,
                forwardAudio: true, triggerVoiceTool: true, primarySink: RecordingSink(),
                micEngageDetailed: { .switched(previous: 1) }, micSwitchSettleMs: 0, micRestore: {},
                onTriggerBegin: { _ in }, onTriggerEnd: {}
            )
            app4d.voiceActiveNotifyDispatch = { $0() }
            app4d.applyRoutingSnapshot(VoiceRoutingSnapshot(policy: .immediate, shortTapAction: nil, triggerConfig: toolA, activationEpoch: 1))
            let br4d = ATVVBridge(delegate: app4d, startCentral: false) { tx4d.append($0) }
            br4d.releaseTimerScheduler = { ms, work in scheduledRel.append((ms, work)) }
            app4d.onPhysicalVoiceReleaseWithGeneration = { [weak br4d] tail, g in
                br4d?.notifyPhysicalVoiceRelease(tailMs: tail, expectedStreamGeneration: g)
            }
            br4d.simulateControlPacket(capsV10)
            app4d.handlePhysicalVoiceKey(isDown: true, deviceID: 1, nowNs: 1_000_000_000)
            br4d.simulateControlPacket(audioStartPkt) // streamGen s1
            let s1 = br4d.currentActiveStreamGeneration
            app4d.atvvAudioFrame(sampleFrame, sync: nil)
            app4d.handlePhysicalVoiceKey(isDown: false, deviceID: 1, nowNs: 1_500_000_000)
            br4d.flushQueueForTest()
            let relCountBeforeReentrant = scheduledRel.count
            let work0 = scheduledRel.first?.1
            // 重入 0x04 AUDIO_START（保活回响）：不得取消 work0，不得递增 activeStreamGeneration
            br4d.simulateControlPacket(audioStartPkt)
            let reentrantPreserved = s1 >= 1 && br4d.currentActiveStreamGeneration == s1
                && relCountBeforeReentrant == 1 && scheduledRel.count == 1
                && (work0?.isCancelled == false)
            if let work0 { br4d.runScheduledReleaseForTest(work0) }
            let stoppedOnceAfterWork0 = !br4d.isStreamingForTest && tx4d.filter { $0.first == 0x0D }.count == 1
            // ⑥ 启动新流 s2，随后投递迟到的 s1 尾音与停流请求 → 必须丢弃，s2 保持 streaming 且无额外 MIC_CLOSE
            br4d.simulateControlPacket(audioStartPkt) // streamGen s2
            let s2 = br4d.currentActiveStreamGeneration
            br4d.notifyPhysicalVoiceRelease(tailMs: 180, expectedStreamGeneration: s1)
            br4d.requestStopStream(reason: "late s1", expectedStreamGeneration: s1)
            br4d.flushQueueForTest()
            let s2Protected = s2 == s1 + 1 && br4d.isStreamingForTest
                && tx4d.filter { $0.first == 0x0D }.count == 1 && scheduledRel.count == 1
            // 清理 s2
            br4d.simulateControlPacket(audioStopPkt)
            let c4d56OK = reentrantPreserved && stoppedOnceAfterWork0 && s2Protected

            // ============================================================
            // 案例 E ⑤(a)(b)(c): 异常复位后迟到 keyUp 与学习模式边界
            // ============================================================
            // ⑤(a) 睡眠复位后 601ms 启动独立 ATVV（预卷与已激活态），迟到 keyUp（带 deviceID: 1 与 nil）入口直接忽略
            var clock5a: UInt64 = 1_000_000_000
            let sink5a = RecordingSink()
            var tails5a: [Int] = []; var stops5a = 0; var shorts5a: [Action] = []
            var fires5a: [() -> Void] = []
            let app5a = VoiceBridgeApp(
                outputName: nil, wavPath: nil, gainDB: 0, verbose: false,
                forwardAudio: true, triggerVoiceTool: true, primarySink: sink5a,
                micEngageDetailed: { .switched(previous: 1) }, micSwitchSettleMs: 0, micRestore: {},
                onTriggerBegin: { _ in }, onTriggerEnd: {}
            )
            app5a.nowNsProvider = { clock5a }
            app5a.voiceActiveNotifyDispatch = { $0() }
            app5a.holdGateScheduler = { _, f in fires5a.append(f); return {} }
            app5a.onPhysicalVoiceReleaseWithGeneration = { t, _ in tails5a.append(t) }
            app5a.onRequestStopATVVWithGeneration = { _, _ in stops5a += 1 }
            app5a.onVoiceShortTapAction = { shorts5a.append($0) }
            app5a.applyRoutingSnapshot(VoiceRoutingSnapshot(policy: .hold(thresholdMs: 450), shortTapAction: macroA, triggerConfig: toolA, activationEpoch: 1))
            app5a.handlePhysicalVoiceKey(isDown: true, deviceID: 1, nowNs: clock5a)
            app5a.resetPhysicalVoicePress(deviceID: nil, reason: "sleep", nowNs: clock5a + 10_000_000)
            clock5a += 611_000_000 // 满 601ms
            app5a.atvvVoiceStarted(streamGeneration: 90) // 独立 ATVV 进入预卷
            app5a.atvvAudioFrame(sampleFrame, sync: nil)
            app5a.handlePhysicalVoiceKey(isDown: false, deviceID: 1, nowNs: clock5a + 10_000_000)
            app5a.handlePhysicalVoiceKey(isDown: false, deviceID: nil, nowNs: clock5a + 20_000_000)
            fires5a.forEach { $0() } // 独立预卷仍正常激活
            // 已激活态再收迟到 keyUp
            app5a.handlePhysicalVoiceKey(isDown: false, deviceID: 1, nowNs: clock5a + 30_000_000)
            app5a.handlePhysicalVoiceKey(isDown: false, deviceID: nil, nowNs: clock5a + 40_000_000)
            let c5aOK = sink5a.starts == 1 && sink5a.stops == 0 && tails5a.isEmpty && stops5a == 0 && shorts5a.isEmpty

            // ⑤(b) 已激活录音期间开学习模式松手仍发 releaseTails == [180]、stops == 1、triggerEnds == 1、零短按
            let sink5b = RecordingSink()
            var tEnd5b = 0; var tails5b: [Int] = []; var shorts5b: [Action] = []
            let app5b = VoiceBridgeApp(
                outputName: nil, wavPath: nil, gainDB: 0, verbose: false,
                forwardAudio: true, triggerVoiceTool: true, primarySink: sink5b,
                micEngageDetailed: { .switched(previous: 1) }, micSwitchSettleMs: 0, micRestore: {},
                onTriggerBegin: { _ in }, onTriggerEnd: { tEnd5b += 1 }
            )
            app5b.voiceActiveNotifyDispatch = { $0() }
            app5b.onPhysicalVoiceReleaseWithGeneration = { t, _ in tails5b.append(t) }
            app5b.onVoiceShortTapAction = { shorts5b.append($0) }
            app5b.applyRoutingSnapshot(VoiceRoutingSnapshot(policy: .immediate, shortTapAction: macroA, triggerConfig: toolA, activationEpoch: 1))
            app5b.handlePhysicalVoiceKey(isDown: true, deviceID: 1, nowNs: 1_000_000_000)
            app5b.atvvVoiceStarted(streamGeneration: 91)
            app5b.atvvAudioFrame(sampleFrame, sync: nil)
            app5b.keyLearnActive = true
            app5b.handlePhysicalVoiceKey(isDown: false, deviceID: 1, nowNs: 1_500_000_000)
            app5b.atvvVoiceStopped()
            let c5bOK = tails5b == [180] && sink5b.stops == 1 && tEnd5b == 1 && shorts5b.isEmpty

            // ⑤(c) 学习模式全周期 ① 立即恢复 / ② 跨退出持续按住拒绝 / ③ 退出重入失去豁免开启 600ms 尾窗（松手与断连）
            var clock5c: UInt64 = 1_000_000_000
            let sink5c = RecordingSink()
            var shorts5c: [Action] = []; var tails5c: [Int] = []
            let app5c = VoiceBridgeApp(
                outputName: nil, wavPath: nil, gainDB: 0, verbose: false,
                forwardAudio: true, triggerVoiceTool: true, primarySink: sink5c,
                micEngageDetailed: { .switched(previous: 1) }, micSwitchSettleMs: 0, micRestore: {},
                onTriggerBegin: { _ in }, onTriggerEnd: {}
            )
            app5c.nowNsProvider = { clock5c }
            app5c.voiceActiveNotifyDispatch = { $0() }
            app5c.onVoiceShortTapAction = { shorts5c.append($0) }
            app5c.onPhysicalVoiceReleaseWithGeneration = { t, _ in tails5c.append(t) }
            app5c.applyRoutingSnapshot(VoiceRoutingSnapshot(policy: .hold(thresholdMs: 450), shortTapAction: macroA, triggerConfig: toolA, activationEpoch: 1))
            // ① 全程学习内按放 → 退出立即恢复
            app5c.keyLearnActive = true
            app5c.handlePhysicalVoiceKey(isDown: true, deviceID: 1, nowNs: clock5c)
            app5c.handlePhysicalVoiceKey(isDown: false, deviceID: 1, nowNs: clock5c + 50_000_000)
            app5c.keyLearnActive = false
            let c5c1 = app5c.shouldAcceptATVVSession
            // ② 学习内按下 → 退出学习继续按住 → 重复 keyDown 与迟到流拒绝 → 松手零短按 → 下一次有效按下恢复
            clock5c += 1_000_000_000
            app5c.keyLearnActive = true
            app5c.handlePhysicalVoiceKey(isDown: true, deviceID: 1, nowNs: clock5c)
            app5c.keyLearnActive = false
            app5c.handlePhysicalVoiceKey(isDown: true, deviceID: 1, nowNs: clock5c + 20_000_000) // 重复 keyDown 被互斥忽略
            let c5c2RejHold = !app5c.shouldAcceptATVVSession
            app5c.atvvVoiceStarted(streamGeneration: 92)
            app5c.atvvVoiceStopped()
            app5c.handlePhysicalVoiceKey(isDown: false, deviceID: 1, nowNs: clock5c + 100_000_000)
            // 下一次全新有效按压可提前清尾窗恢复
            app5c.handlePhysicalVoiceKey(isDown: true, deviceID: 1, nowNs: clock5c + 150_000_000)
            let c5c2Recover = app5c.shouldAcceptATVVSession
            app5c.handlePhysicalVoiceKey(isDown: false, deviceID: 1, nowNs: clock5c + 650_000_000)
            let c5c2 = c5c2RejHold && sink5c.starts == 0 && shorts5c.isEmpty && tails5c.isEmpty && c5c2Recover
            // ③ 学习内按下 → 退出学习（不可逆清 stayedInKeyLearn）→ 重入学习 → 松手 / 断连 → 退出学习后 599ms 拒 / 601ms 恢复
            func runCase5c3(disconnect: Bool) -> Bool {
                var clk: UInt64 = 1_000_000_000
                let a = VoiceBridgeApp(
                    outputName: nil, wavPath: nil, gainDB: 0, verbose: false,
                    forwardAudio: true, triggerVoiceTool: true, primarySink: RecordingSink(),
                    micEngageDetailed: { .switched(previous: 1) }, micSwitchSettleMs: 0, micRestore: {},
                    onTriggerBegin: { _ in }, onTriggerEnd: {}
                )
                a.nowNsProvider = { clk }
                a.applyRoutingSnapshot(VoiceRoutingSnapshot(policy: .immediate, shortTapAction: nil, triggerConfig: toolA, activationEpoch: 1))
                a.keyLearnActive = true
                a.handlePhysicalVoiceKey(isDown: true, deviceID: 1, nowNs: clk)
                a.keyLearnActive = false // 不可逆清除豁免
                a.keyLearnActive = true  // 重入学习模式
                clk += 50_000_000
                if disconnect {
                    a.resetPhysicalVoicePress(deviceID: 1, reason: "disc", nowNs: clk)
                } else {
                    a.handlePhysicalVoiceKey(isDown: false, deviceID: 1, nowNs: clk)
                }
                a.keyLearnActive = false
                clk += 599_000_000
                let r599 = !a.shouldAcceptATVVSession
                clk += 2_000_000
                let r601 = a.shouldAcceptATVVSession
                return r599 && r601
            }
            let c5c3 = runCase5c3(disconnect: false) && runCase5c3(disconnect: true)

            ctx.expect(c3aOK && c3bOK && c3cOK && c3dOK
                       && c4aOK && c4bOK && c4c1OK && c4c2OK && c4d14OK && c4d56OK
                       && c5aOK && c5bOK && c5c1 && c5c2 && c5c3,
                       "多设备不可变锁存、按设备异常断连、双层流代际隔离与学习模式边界（案例 E ③/④/⑤）",
                       detail: "3a=\(c3aOK) 3b=\(c3bOK) 3c=\(c3cOK) 3d=\(c3dOK) 4a=\(c4aOK) 4b=\(c4bOK) 4c=\(c4c1OK)/\(c4c2OK) 4d14=\(c4d14OK) 4d56=\(c4d56OK) 5a=\(c5aOK) 5b=\(c5bOK) 5c=\(c5c1)/\(c5c2)/\(c5c3)")
        }
    }
}

// MARK: - M2 按键映射接线

final class KeyMapperApp: HIDEngineDelegate, MappingEngineDelegate, @unchecked Sendable {
    let runner = ActionRunner()
    var engine: MappingEngine!
    let verbose: Bool

    /// GUI 状态反馈钩子。
    var onSeizeState: ((Bool) -> Void)?
    /// 引擎路径上的每个按键事件（GUI「按下即亮」）。回调线程=事件来源线程。
    var onButtonEvent: ((ButtonEvent) -> Void)?
    /// 权威生效场景变化钩子（UI 通道：复合宿主等待首轮定型或 250ms 兜底一次发布，普通桌面 App 0ms 同步）。
    var onActiveSceneChanged: ((ResolvedScene) -> Void)?
    /// 输入与语音路由通道（0ms 同步提交，携带本次同步激活/升级后的 activationEpoch）。
    var onInputRoutingSceneChanged: ((ResolvedScene, UInt64) -> Void)?

    /// 复合宿主首轮探测定型状态机。
    enum ActivationProbePhase: Equatable, Sendable {
        case settled
        case awaitingFirstProbe(host: SceneProbeSnapshot)
        case fallbackApplied(host: SceneProbeSnapshot)
    }

    var firstProbeFallbackMs: Int = 250
    var fallbackScheduler: ((Int, @escaping () -> Void) -> (() -> Void))?

    var currentProbePhase: ActivationProbePhase { sceneLock.withLock { probePhase } }
    var currentConsecutiveProbeFailures: Int { sceneLock.withLock { consecutiveProbeFailures } }
    var currentLastSnapshot: SceneProbeSnapshot? { sceneLock.withLock { lastSnapshot } }

    /// 离线自测驱动外部应用切换（与生产 handleActivatedExternalApp 共用 0ms 同步引擎切代、双通道与首轮定型状态机）。
    @discardableResult
    func activateExternalAppForTest(bundleID: String?,
                                    appName: String?,
                                    now: Date = Date()) -> UInt64 {
        activateExternalAppCore(bundleID: bundleID, appName: appName, now: now)
    }

    /// 最近一个「非本进程」的前台应用（防止本 App 自己的设置窗口污染 per-app profile）。
    private(set) var lastExternalApplication: NSRunningApplication?

    /// 权威生效场景状态锁（NSWorkspace 主线程、终端/浏览器后台探测队列、兜底队列与 Hook 线程共享）。
    private let sceneLock = NSLock()
    /// 回调串行锁（仅包覆下发，与 sceneLock 解耦避免重入死锁，并保证并发切场景不乱序倒挂）。
    private let deliveryLock = NSRecursiveLock()
    private var _activeScene: ResolvedScene = .global
    private var configuredProfileIDs: Set<String>
    private var recentClaudeHookAt: Date?
    private var recentClaudeHookBundleID: String?
    /// 按终端宿主 Bundle ID 跨切窗记录“是否在本地 ps 见过前台 claude”，用于跨切窗退出后立刻清理旧 Hook。
    private var sawClaudeProcessInHost: Set<String> = []
    private var lastSnapshot: SceneProbeSnapshot?
    private var consecutiveProbeFailures: Int = 0
    private var probePhase: ActivationProbePhase = .settled
    private var activationGeneration: UInt64 = 0
    private var stateSequence: UInt64 = 0
    private var lastDeliveredInputSequence: UInt64 = 0
    private var lastDeliveredExternalGeneration: UInt64 = 0
    private var lastDeliveredUISequence: UInt64 = 0
    private var lastPublishedUIScene: ResolvedScene?
    private let probeQueue = DispatchQueue(label: "com.agentcontroller.scene.probe", qos: .utility)
    /// 独立非阻塞兜底队列：绝不被 probeQueue 上慢 ps / AX 查询阻塞，确保 250ms 宿主兜底准时执行。
    private let fallbackQueue = DispatchQueue(label: "com.agentcontroller.scene.fallback", qos: .userInitiated)
    private var fallbackCancel: (() -> Void)?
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
        let gen = activateExternalAppCore(bundleID: app.bundleIdentifier, appName: app.localizedName)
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

    /// 在释放 sceneLock 之后调度首轮 250ms 宿主兜底，确保即便注入同步调度器也绝不重入 sceneLock 或早于 0ms 切代。
    private func scheduleFirstProbeFallbackIfAwaiting(generation: UInt64, now: Date) {
        let ms = max(0, firstProbeFallbackMs)
        let shouldSchedule: Bool = sceneLock.withLock {
            guard !isInvalidated, generation == activationGeneration else { return false }
            guard case .awaitingFirstProbe = probePhase else { return false }
            return true
        }
        guard shouldSchedule else { return }

        if let scheduler = fallbackScheduler {
            let cancel = scheduler(ms) { [weak self] in
                self?.handleFirstProbeFallback(generation: generation, now: now.addingTimeInterval(Double(ms) / 1000.0))
            }
            sceneLock.withLock {
                if !isInvalidated && activationGeneration == generation,
                   case .awaitingFirstProbe = probePhase {
                    fallbackCancel = cancel
                } else {
                    cancel()
                }
            }
        } else {
            let work = DispatchWorkItem { [weak self] in
                self?.handleFirstProbeFallback(generation: generation, now: Date())
            }
            let registered: Bool = sceneLock.withLock {
                guard !isInvalidated, generation == activationGeneration,
                      case .awaitingFirstProbe = probePhase else { return false }
                fallbackCancel = { work.cancel() }
                return true
            }
            if registered {
                fallbackQueue.asyncAfter(deadline: .now() + .milliseconds(ms), execute: work)
            }
        }
    }

    /// 外部应用激活核心：普通桌面 App 0ms 同步双通道发布；复合宿主（终端/浏览器/WebApp）0ms 同步切引擎并提交
    /// 宿主输入与语音快照，UI 通道进入 .awaitingFirstProbe 等待首轮定型或在独立 fallbackQueue 上 250ms 兜底。
    @discardableResult
    private func activateExternalAppCore(bundleID: String?, appName: String?, now: Date = Date()) -> UInt64 {
        let quick = SceneProbeSnapshot(bundleID: bundleID, appName: appName)
        let isComposite = SceneMatcher.needsAsyncProbe(bundleID: bundleID)
        let plan: (gen: UInt64, scene: ResolvedScene, seq: UInt64, emitUI: Bool, needsFallback: Bool)? = sceneLock.withLock {
            guard !isInvalidated else { return nil }
            fallbackCancel?()
            fallbackCancel = nil
            activationGeneration &+= 1
            let gen = activationGeneration
            consecutiveProbeFailures = 0

            let hostScene = SceneMatcher.resolve(
                snapshot: quick,
                configuredProfiles: configuredProfileIDs,
                recentClaudeHookAt: nil,
                recentClaudeHookBundleID: nil,
                now: now
            )
            _activeScene = hostScene
            stateSequence &+= 1
            let seq = stateSequence

            if isComposite {
                lastSnapshot = nil
                probePhase = .awaitingFirstProbe(host: quick)
                return (gen, hostScene, seq, false, true)
            } else {
                lastSnapshot = quick
                probePhase = .settled
                return (gen, hostScene, seq, true, false)
            }
        }
        guard let plan else { return currentActivationGeneration }
        deliverScene(plan.scene,
                     sequence: plan.seq,
                     emitInput: true,
                     emitUI: plan.emitUI,
                     externalGeneration: plan.gen)
        if plan.needsFallback {
            scheduleFirstProbeFallbackIfAwaiting(generation: plan.gen, now: now)
        }
        return plan.gen
    }

    private func handleFirstProbeFallback(generation: UInt64, now: Date) {
        let outcome: (scene: ResolvedScene, seq: UInt64)? = sceneLock.withLock {
            guard !isInvalidated, generation == activationGeneration else { return nil }
            guard case .awaitingFirstProbe(let host) = probePhase else { return nil }
            fallbackCancel = nil
            probePhase = .fallbackApplied(host: host)
            lastSnapshot = host
            let hostScene = SceneMatcher.resolve(
                snapshot: host,
                configuredProfiles: configuredProfileIDs,
                recentClaudeHookAt: nil,
                recentClaudeHookBundleID: nil,
                now: now
            )
            _activeScene = hostScene
            stateSequence &+= 1
            return (hostScene, stateSequence)
        }
        if let o = outcome {
            deliverScene(o.scene, sequence: o.seq, emitInput: true, emitUI: true, externalGeneration: nil)
        }
    }

    private static func isProbeFailure(_ snapshot: SceneProbeSnapshot) -> Bool {
        if FocusInput.isTerminalApp(snapshot.bundleID) {
            return snapshot.terminalProcesses == nil
        }
        if SceneMatcher.isBrowserApp(snapshot.bundleID) || SceneMatcher.isWebAppBundle(snapshot.bundleID) {
            return !snapshot.windowTitleProbeSucceeded
        }
        return false
    }

    private static func cleanHostSnapshot(from snapshot: SceneProbeSnapshot) -> SceneProbeSnapshot {
        SceneProbeSnapshot(
            bundleID: snapshot.bundleID,
            appName: snapshot.appName,
            windowTitle: nil,
            terminalProcesses: [],
            windowTitleProbeSucceeded: true
        )
    }

    private func updateClaudeProcessTrackingLocked(snapshot: SceneProbeSnapshot) {
        guard FocusInput.isTerminalApp(snapshot.bundleID),
              let bid = snapshot.bundleID,
              let procs = snapshot.terminalProcesses else {
            return
        }
        let hasClaude = procs.contains {
            $0.isForegroundProcessGroup && SceneMatcher.matchAgentCommand($0.command) == SceneCatalog.claudeCodeID
        }
        if hasClaude {
            sawClaudeProcessInHost.insert(bid)
        } else if sawClaudeProcessInHost.contains(bid) {
            // 跨切窗或当前窗口检测到前台 claude 已退出（含 [] 与 [-zsh]）：立刻移除并清零该宿主旧 Hook。
            sawClaudeProcessInHost.remove(bid)
            if recentClaudeHookBundleID == nil || recentClaudeHookBundleID == bid {
                recentClaudeHookAt = nil
                recentClaudeHookBundleID = nil
            }
        }
    }

    /// 纯逻辑解析并应用权威场景（可供自测直接驱动快照、代际防倒灌、3 次失败防抖回退与首轮定型）。
    @discardableResult
    func resolveAndApply(snapshot: SceneProbeSnapshot,
                         expectedGeneration: UInt64? = nil,
                         isFreshProbe: Bool = true,
                         now: Date = Date()) -> ResolvedScene {
        let outcome: (scene: ResolvedScene, emitInput: Bool, emitUI: Bool, seq: UInt64) = sceneLock.withLock {
            guard !isInvalidated else { return (_activeScene, false, false, 0) }
            if let expectedGeneration, expectedGeneration != activationGeneration {
                return (_activeScene, false, false, 0)
            }
            let failed = isFreshProbe && Self.isProbeFailure(snapshot)

            switch probePhase {
            case .awaitingFirstProbe(let host):
                // 首轮探测 < 250ms 返回：无论命中子场景、仅宿主或失败，一律取消兜底并迁至 .settled。
                fallbackCancel?()
                fallbackCancel = nil
                probePhase = .settled
                let effectiveSnap: SceneProbeSnapshot
                if failed {
                    consecutiveProbeFailures = 1
                    effectiveSnap = Self.cleanHostSnapshot(from: host)
                } else {
                    consecutiveProbeFailures = 0
                    if isFreshProbe { updateClaudeProcessTrackingLocked(snapshot: snapshot) }
                    effectiveSnap = snapshot
                }
                lastSnapshot = effectiveSnap
                let next = SceneMatcher.resolve(
                    snapshot: effectiveSnap,
                    configuredProfiles: configuredProfileIDs,
                    recentClaudeHookAt: recentClaudeHookAt,
                    recentClaudeHookBundleID: recentClaudeHookBundleID,
                    now: now
                )
                _activeScene = next
                stateSequence &+= 1
                return (next, true, true, stateSequence)

            case .fallbackApplied(let host):
                // 250ms 兜底后首轮迟到返回：无论命中子场景、普通宿主还是失败，一律迁至 .settled。
                probePhase = .settled
                let effectiveSnap: SceneProbeSnapshot
                if failed {
                    consecutiveProbeFailures = 1
                    effectiveSnap = Self.cleanHostSnapshot(from: host)
                } else {
                    consecutiveProbeFailures = 0
                    if isFreshProbe { updateClaudeProcessTrackingLocked(snapshot: snapshot) }
                    effectiveSnap = snapshot
                }
                lastSnapshot = effectiveSnap
                let next = SceneMatcher.resolve(
                    snapshot: effectiveSnap,
                    configuredProfiles: configuredProfileIDs,
                    recentClaudeHookAt: recentClaudeHookAt,
                    recentClaudeHookBundleID: recentClaudeHookBundleID,
                    now: now
                )
                let changed = next != _activeScene
                _activeScene = next
                guard changed else { return (next, false, false, 0) }
                stateSequence &+= 1
                return (next, true, true, stateSequence)

            case .settled:
                if failed {
                    consecutiveProbeFailures += 1
                    if consecutiveProbeFailures < 3 {
                        // 第 1–2 次轮询探测失败防抖：保留当前子场景与 lastSnapshot。
                        return (_activeScene, false, false, 0)
                    }
                    // 第 3 次连续失败：原子覆写 lastSnapshot 为干净宿主快照并清该宿主旧 Hook，防止后续 Hook/updateConfig 回弹。
                    let clean = Self.cleanHostSnapshot(from: snapshot)
                    lastSnapshot = clean
                    if let bid = snapshot.bundleID,
                       recentClaudeHookBundleID == nil || recentClaudeHookBundleID == bid {
                        recentClaudeHookAt = nil
                        recentClaudeHookBundleID = nil
                    }
                    let next = SceneMatcher.resolve(
                        snapshot: clean,
                        configuredProfiles: configuredProfileIDs,
                        recentClaudeHookAt: recentClaudeHookAt,
                        recentClaudeHookBundleID: recentClaudeHookBundleID,
                        now: now
                    )
                    let changed = next != _activeScene
                    _activeScene = next
                    guard changed else { return (next, false, false, 0) }
                    stateSequence &+= 1
                    return (next, true, true, stateSequence)
                }

                if isFreshProbe {
                    consecutiveProbeFailures = 0
                    updateClaudeProcessTrackingLocked(snapshot: snapshot)
                }
                lastSnapshot = snapshot
                let next = SceneMatcher.resolve(
                    snapshot: snapshot,
                    configuredProfiles: configuredProfileIDs,
                    recentClaudeHookAt: recentClaudeHookAt,
                    recentClaudeHookBundleID: recentClaudeHookBundleID,
                    now: now
                )
                let changed = next != _activeScene
                _activeScene = next
                guard changed else { return (next, false, false, 0) }
                stateSequence &+= 1
                return (next, true, true, stateSequence)
            }
        }
        if outcome.emitInput || outcome.emitUI {
            deliverScene(outcome.scene,
                         sequence: outcome.seq,
                         emitInput: outcome.emitInput,
                         emitUI: outcome.emitUI,
                         externalGeneration: nil)
        }
        return outcome.scene
    }

    private func deliverScene(_ scene: ResolvedScene,
                              sequence: UInt64,
                              emitInput: Bool,
                              emitUI: Bool,
                              externalGeneration: UInt64?) {
        deliveryLock.lock()
        defer { deliveryLock.unlock() }
        let invalidated = sceneLock.withLock { isInvalidated }
        guard !invalidated else { return }

        if let extGen = externalGeneration, extGen > lastDeliveredExternalGeneration {
            // 外部应用切换独立按 externalGeneration 保底：即便并发 updateConfig 抢先推进 stateSequence，
            // 仍必须同步执行 switchActiveProfileForExternalActivation 递增 activationEpoch 并作废旧 App 全部定时器。
            lastDeliveredExternalGeneration = extGen
            if sequence > lastDeliveredInputSequence {
                lastDeliveredInputSequence = sequence
            }
            let latestScene = sceneLock.withLock { _activeScene }
            let latestProfile = latestScene.profileID == "global" ? nil : latestScene.profileID
            let epoch = engine.switchActiveProfileForExternalActivation(latestProfile)
            onInputRoutingSceneChanged?(latestScene, epoch)
        } else if emitInput && sequence > lastDeliveredInputSequence {
            lastDeliveredInputSequence = sequence
            let profileArg = scene.profileID == "global" ? nil : scene.profileID
            engine.setActiveProfile(profileArg)
            let epoch = engine.currentActivationEpoch()
            onInputRoutingSceneChanged?(scene, epoch)
        }
        if emitUI && sequence > lastDeliveredUISequence {
            lastDeliveredUISequence = sequence
            if lastPublishedUIScene != scene {
                lastPublishedUIScene = scene
                onActiveSceneChanged?(scene)
            }
        }
    }

    /// 配置热更新：单次 sceneLock 临界区内重算，绝不回写外部快照、绝不递增失败计数；
    /// 等待期内刷新宿主输入与语音快照、不重放旧应用快照也不提前发气泡。
    func updateConfig(_ config: MappingConfig, now: Date = Date()) {
        engine.setConfig(config)
        let outcome: (scene: ResolvedScene, emitInput: Bool, emitUI: Bool, seq: UInt64)? = sceneLock.withLock {
            configuredProfileIDs = Set(config.profiles.keys)
            guard !isInvalidated else { return nil }
            switch probePhase {
            case .awaitingFirstProbe(let host):
                let hostScene = SceneMatcher.resolve(
                    snapshot: host,
                    configuredProfiles: configuredProfileIDs,
                    recentClaudeHookAt: nil,
                    recentClaudeHookBundleID: nil,
                    now: now
                )
                _activeScene = hostScene
                stateSequence &+= 1
                return (hostScene, true, false, stateSequence)
            case .settled, .fallbackApplied:
                guard let snap = lastSnapshot else { return nil }
                let next = SceneMatcher.resolve(
                    snapshot: snap,
                    configuredProfiles: configuredProfileIDs,
                    recentClaudeHookAt: recentClaudeHookAt,
                    recentClaudeHookBundleID: recentClaudeHookBundleID,
                    now: now
                )
                guard next != _activeScene else { return nil }
                _activeScene = next
                stateSequence &+= 1
                return (next, true, true, stateSequence)
            }
        }
        if let o = outcome {
            deliverScene(o.scene, sequence: o.seq, emitInput: o.emitInput, emitUI: o.emitUI, externalGeneration: nil)
        }
    }

    /// 接收外部 Agent Hook 事件（如 Claude Code events.sock）：单次 sceneLock 临界区内读取最新快照原地重算，
    /// 绝不解锁后携带旧快照倒灌回写，也绝不递增 consecutiveProbeFailures。
    func noteAgentHookEvent(_ event: AgentEvent, now: Date = Date()) {
        guard event.kind != .showUI else { return }
        guard event.source.lowercased().contains("claude") else { return }
        let outcome: (scene: ResolvedScene, emitInput: Bool, emitUI: Bool, seq: UInt64)? = sceneLock.withLock {
            guard !isInvalidated else { return nil }
            if event.kind == .agentDone {
                recentClaudeHookAt = nil
                recentClaudeHookBundleID = nil
            } else {
                recentClaudeHookAt = now
                switch probePhase {
                case .awaitingFirstProbe(let host):
                    recentClaudeHookBundleID = FocusInput.isTerminalApp(host.bundleID) ? host.bundleID : nil
                    return nil
                case .settled, .fallbackApplied:
                    if let snap = lastSnapshot, FocusInput.isTerminalApp(snap.bundleID) {
                        recentClaudeHookBundleID = snap.bundleID
                    } else {
                        recentClaudeHookBundleID = nil
                    }
                }
            }
            if case .awaitingFirstProbe = probePhase {
                return nil
            }
            guard let snap = lastSnapshot, FocusInput.isTerminalApp(snap.bundleID) else {
                return nil
            }
            let next = SceneMatcher.resolve(
                snapshot: snap,
                configuredProfiles: configuredProfileIDs,
                recentClaudeHookAt: recentClaudeHookAt,
                recentClaudeHookBundleID: recentClaudeHookBundleID,
                now: now
            )
            guard next != _activeScene else { return nil }
            _activeScene = next
            stateSequence &+= 1
            return (next, true, true, stateSequence)
        }
        if let o = outcome {
            deliverScene(o.scene, sequence: o.seq, emitInput: o.emitInput, emitUI: o.emitUI, externalGeneration: nil)
        }
    }

    private func scheduleAsyncProbe(for app: NSRunningApplication, generation: UInt64) {
        probeQueue.async { [weak self] in
            guard let self else { return }
            let valid = self.sceneLock.withLock { !self.isInvalidated && self.activationGeneration == generation }
            guard valid, !app.isTerminated else { return }
            let snap = LiveSceneProber.probe(app: app)
            _ = self.resolveAndApply(snapshot: snap, expectedGeneration: generation, isFreshProbe: true)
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
                _ = self.resolveAndApply(snapshot: snap, expectedGeneration: generation, isFreshProbe: true)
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
            fallbackCancel?()
            fallbackCancel = nil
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
    }

    // MARK: - V1.2.1 T08 复合宿主双通道切换、首轮定型状态机与单锁防倒灌容错自测

    static func t08CompositeSceneSelfCheck(into ctx: TestContext) {
        let agyProc = TerminalProcessInfo(pid: 601, ppid: 100, stat: "S+", command: "/Users/me/.local/bin/agy")
        let claudeProc = TerminalProcessInfo(pid: 602, ppid: 100, stat: "S+", command: "/usr/local/bin/claude")
        let zshProc = TerminalProcessInfo(pid: 603, ppid: 100, stat: "S+", command: "-zsh")
        let t0 = Date(timeIntervalSince1970: 3_000_000)

        // ============================================================
        // Scenario 1: 切入运行 agy 的 cmux / YouTube Music 的 Chrome 仅发一次气泡，0ms 同步切引擎与完整语音快照，普通桌面 App 0ms 同步
        // ============================================================
        do {
            var cfg = defaultConfig()
            let macroGhostty = Action.macro(steps: [.text("ghostty-hold")])
            let shortGhostty = Action.macro(steps: [.text("ghostty-short")])
            cfg.settings.holdMs = 100
            cfg.profiles[SceneCatalog.ghosttyID]?["up"] = KeyBinding(hold: macroGhostty)
            cfg.profiles[SceneCatalog.ghosttyID]?["voice"] = KeyBinding(tap: shortGhostty, hold: .voice)
            cfg.profiles[SceneCatalog.cmuxID]?["voice"] = KeyBinding(hold: .voice)
            cfg.profiles[SceneCatalog.antigravityCLIID]?["voice"] = KeyBinding(hold: .voice)
            var vp = cfg.voiceProfiles ?? [:]
            vp[SceneCatalog.ghosttyID] = VoiceTriggerRule(toolID: "chatterfly", keyName: "f18", mode: "hold")
            vp[SceneCatalog.cmuxID] = VoiceTriggerRule(toolID: "doubao", keyName: "f19", mode: "hold")
            vp[SceneCatalog.antigravityCLIID] = VoiceTriggerRule(toolID: "bageshuo", keyName: "f20", mode: "hold")
            cfg.voiceProfiles = vp

            let km = KeyMapperApp(config: cfg, verbose: false, observeWorkspace: false)
            final class RecRunner: ActionRunning {
                var actions: [Action] = []
                func run(_ action: Action) { actions.append(action) }
            }
            let runner = RecRunner()
            var scheduledEngine: [(Int, () -> Void)] = []
            var queuedMain: [() -> Void] = []
            km.engine = MappingEngine(
                config: cfg,
                runner: runner,
                delegate: km,
                dispatch: { $0() },
                scheduleAfter: { ms, work in scheduledEngine.append((ms, work)) },
                mainDispatch: { queuedMain.append($0) }
            )

            var uiScenes: [ResolvedScene] = []
            var inputEvents: [(ResolvedScene, UInt64)] = []
            var fallbacks: [() -> Void] = []
            km.fallbackScheduler = { _, fire in fallbacks.append(fire); return {} }

            var servicesOpts = AppServices.Options()
            servicesOpts.perAppVoiceRouting = true
            let services = AppServices(options: servicesOpts)
            services.publishVoiceRouting(config: cfg, scene: .global, probes: [:], activationEpoch: km.engine.currentActivationEpoch())
            km.onInputRoutingSceneChanged = { scene, epoch in
                inputEvents.append((scene, epoch))
                services.publishVoiceRouting(config: nil, scene: scene, probes: nil, activationEpoch: epoch)
            }
            km.onActiveSceneChanged = { uiScenes.append($0) }

            // 先进入 Ghostty 并按住方向键 .up（启动 hold 定时）
            let gGhostty = km.activateExternalAppForTest(bundleID: SceneCatalog.ghosttyID, appName: "Ghostty", now: t0)
            _ = km.resolveAndApply(snapshot: SceneProbeSnapshot(bundleID: SceneCatalog.ghosttyID, appName: "Ghostty", terminalProcesses: [zshProc]),
                                   expectedGeneration: gGhostty, isFreshProbe: true, now: t0)
            uiScenes.removeAll(); inputEvents.removeAll(); fallbacks.removeAll(); scheduledEngine.removeAll()

            km.engine.handle(ButtonEvent(key: .up, isDown: true, timeNs: 1_000_000))
            let epochBeforeSwitch = km.engine.currentActivationEpoch()

            // 切入 cmux（0ms 同步）：必须立即取消 Ghostty hold 定时、递增 epoch、提交 cmux 语音快照，但暂不发 UI 气泡
            let gCmux = km.activateExternalAppForTest(bundleID: SceneCatalog.cmuxID, appName: "cmux", now: t0.addingTimeInterval(1))
            let epochAt0ms = km.engine.currentActivationEpoch()
            // 推进 Ghostty 旧 hold 定时器与主线程队列 → 绝不触发 macroGhostty
            scheduledEngine.forEach { $0.1() }
            queuedMain.forEach { $0() }
            let syncCancelledAt0ms = epochAt0ms > epochBeforeSwitch
                && runner.actions.isEmpty
                && uiScenes.isEmpty
                && inputEvents.last?.0.profileID == SceneCatalog.cmuxID
                && inputEvents.last?.1 == epochAt0ms
                && services.voiceApp.currentRoutingSnapshot.triggerConfig.keyName == "f19"
                && services.voiceApp.currentRoutingSnapshot.activationEpoch == epochAt0ms
                && km.currentProbePhase == .awaitingFirstProbe(host: SceneProbeSnapshot(bundleID: SceneCatalog.cmuxID, appName: "cmux"))

            // 20ms 并发交错执行 updateConfig（改 agy 工具为 f17）、首轮探测 cmux → scene:agy_cli 与语音首帧读取
            var cfgLatest = cfg
            cfgLatest.voiceProfiles?[SceneCatalog.antigravityCLIID] = VoiceTriggerRule(toolID: "custom", keyName: "f17", mode: "hold")
            let group = DispatchGroup()
            group.enter()
            DispatchQueue.global(qos: .userInitiated).async {
                services.publishVoiceRouting(config: cfgLatest)
                km.updateConfig(cfgLatest, now: t0.addingTimeInterval(1.02))
                group.leave()
            }
            group.enter()
            DispatchQueue.global(qos: .userInitiated).async {
                _ = km.resolveAndApply(
                    snapshot: SceneProbeSnapshot(bundleID: SceneCatalog.cmuxID, appName: "cmux", terminalProcesses: [agyProc]),
                    expectedGeneration: gCmux,
                    isFreshProbe: true,
                    now: t0.addingTimeInterval(1.02)
                )
                group.leave()
            }
            group.wait()
            // 兜底定时器迟到触发（已 .settled）→ 必须静默丢弃
            fallbacks.forEach { $0() }

            let stateAfterRace = services.voiceRoutingStateSnapshotForTest()
            let raceConsistentOK = km.currentProbePhase == .settled
                && km.activeScene.profileID == SceneCatalog.antigravityCLIID
                && uiScenes.map(\.profileID) == [SceneCatalog.antigravityCLIID]
                && stateAfterRace.profileID == SceneCatalog.antigravityCLIID
                && stateAfterRace.storeTriggerKey == "f17"
                && stateAfterRace.voiceSnapshot.triggerConfig.keyName == "f17"

            // 从设置窗切回同一 cmux（重复激活 cmux + 首轮探测仍为 agy）→ 0 次多余 UI 气泡
            let gCmuxBack = km.activateExternalAppForTest(bundleID: SceneCatalog.cmuxID, appName: "cmux", now: t0.addingTimeInterval(2))
            _ = km.resolveAndApply(
                snapshot: SceneProbeSnapshot(bundleID: SceneCatalog.cmuxID, appName: "cmux", terminalProcesses: [agyProc]),
                expectedGeneration: gCmuxBack,
                isFreshProbe: true,
                now: t0.addingTimeInterval(2.05)
            )
            let zeroExtraBubbleOnReturn = uiScenes.count == 1

            // 案例 B: 切入播 YouTube Music 的 Chrome（80ms 返回标题）→ 仅触发 1 次 scene:yt_music
            uiScenes.removeAll(); fallbacks.removeAll()
            let gChrome = km.activateExternalAppForTest(bundleID: SceneCatalog.chromeID, appName: "Google Chrome", now: t0.addingTimeInterval(3))
            let chromeSilentAt0ms = uiScenes.isEmpty
            _ = km.resolveAndApply(
                snapshot: SceneProbeSnapshot(bundleID: SceneCatalog.chromeID, appName: "Google Chrome", windowTitle: "Song - YouTube Music - Google Chrome", windowTitleProbeSucceeded: true),
                expectedGeneration: gChrome,
                isFreshProbe: true,
                now: t0.addingTimeInterval(3.08)
            )
            let chromeOnceOK = chromeSilentAt0ms && uiScenes.map(\.profileID) == [SceneCatalog.youtubeMusicID]

            // 普通桌面 App（Lark）维持 0ms 同步切换（直接 settled + 立刻发布 UI）
            uiScenes.removeAll(); fallbacks.removeAll()
            _ = km.activateExternalAppForTest(bundleID: "com.electron.lark", appName: "Lark", now: t0.addingTimeInterval(4))
            let desktopSyncOK = km.currentProbePhase == .settled && fallbacks.isEmpty
                && uiScenes.count == 1 && uiScenes.first?.bundleID == "com.electron.lark"

            ctx.expect(syncCancelledAt0ms && raceConsistentOK && zeroExtraBubbleOnReturn && chromeOnceOK && desktopSyncOK,
                       "复合宿主 0ms 同步切引擎与完整语音快照、首轮定型仅发一次气泡及普通桌面 App 同步切换",
                       detail: "sync0=\(syncCancelledAt0ms) race=\(raceConsistentOK)(ui=\(uiScenes.count),key=\(stateAfterRace.voiceSnapshot.triggerConfig.keyName)) ret0=\(zeroExtraBubbleOnReturn) chrome=\(chromeOnceOK) desk=\(desktopSyncOK)")
        }

        // ============================================================
        // Scenario 2: 250ms 兜底、迟到结果（子场景/普通宿主/失败）统一落 .settled 及等待期 Hook/配置无竞态
        // ============================================================
        do {
            let cfg = defaultConfig()
            let km = KeyMapperApp(config: cfg, verbose: false, observeWorkspace: false)
            var uiScenes: [ResolvedScene] = []
            var inputScenes: [ResolvedScene] = []
            var fallbacks: [() -> Void] = []
            km.fallbackScheduler = { _, fire in fallbacks.append(fire); return {} }
            km.onActiveSceneChanged = { uiScenes.append($0) }
            km.onInputRoutingSceneChanged = { s, _ in inputScenes.append(s) }

            // 案例 A: cmux 首轮 300ms 返回 agy → 250ms 先发 cmux (.fallbackApplied)，300ms 迁 .settled 升级至 agy
            let gA = km.activateExternalAppForTest(bundleID: SceneCatalog.cmuxID, appName: "cmux", now: t0)
            let waitA = km.currentProbePhase == .awaitingFirstProbe(host: SceneProbeSnapshot(bundleID: SceneCatalog.cmuxID, appName: "cmux")) && uiScenes.isEmpty
            if !fallbacks.isEmpty { fallbacks.removeFirst()() } // 250ms 兜底
            let fbAppliedA = km.currentProbePhase == .fallbackApplied(host: SceneProbeSnapshot(bundleID: SceneCatalog.cmuxID, appName: "cmux"))
                && uiScenes.map(\.profileID) == [SceneCatalog.cmuxID]
            _ = km.resolveAndApply(
                snapshot: SceneProbeSnapshot(bundleID: SceneCatalog.cmuxID, appName: "cmux", terminalProcesses: [agyProc]),
                expectedGeneration: gA, isFreshProbe: true, now: t0.addingTimeInterval(0.3)
            )
            let caseAOK = waitA && fbAppliedA && km.currentProbePhase == .settled
                && uiScenes.map(\.profileID) == [SceneCatalog.cmuxID, SceneCatalog.antigravityCLIID]
                && inputScenes.last?.profileID == SceneCatalog.antigravityCLIID

            // 案例 B: Chrome 250ms 兜底后 300ms 返回普通标题 → 迁 .settled 且零重复气泡；另测探测失败同样迁 .settled 且零重复气泡
            uiScenes.removeAll(); fallbacks.removeAll()
            let gB1 = km.activateExternalAppForTest(bundleID: SceneCatalog.chromeID, appName: "Google Chrome", now: t0.addingTimeInterval(1))
            if !fallbacks.isEmpty { fallbacks.removeFirst()() }
            _ = km.resolveAndApply(
                snapshot: SceneProbeSnapshot(bundleID: SceneCatalog.chromeID, appName: "Google Chrome", windowTitle: "Docs - Google Chrome", windowTitleProbeSucceeded: true),
                expectedGeneration: gB1, isFreshProbe: true, now: t0.addingTimeInterval(1.3)
            )
            let b1OK = km.currentProbePhase == .settled && uiScenes.map(\.profileID) == [SceneCatalog.chromeID]

            uiScenes.removeAll(); fallbacks.removeAll()
            let gB2 = km.activateExternalAppForTest(bundleID: "com.google.Chrome.app.testwebapp", appName: "WebApp", now: t0.addingTimeInterval(2))
            if !fallbacks.isEmpty { fallbacks.removeFirst()() }
            let uiCountAfterFallbackB2 = uiScenes.count
            _ = km.resolveAndApply(
                snapshot: SceneProbeSnapshot(bundleID: "com.google.Chrome.app.testwebapp", appName: "WebApp", windowTitle: nil, windowTitleProbeSucceeded: false),
                expectedGeneration: gB2, isFreshProbe: true, now: t0.addingTimeInterval(2.3)
            )
            let b2OK = km.currentProbePhase == .settled && uiScenes.count == uiCountAfterFallbackB2

            // 案例 C: 切入 cmux 100ms 快切至 Lark → 旧探测与旧兜底均按代际丢弃
            uiScenes.removeAll(); fallbacks.removeAll()
            let gC = km.activateExternalAppForTest(bundleID: SceneCatalog.cmuxID, appName: "cmux", now: t0.addingTimeInterval(3))
            let staleFallback = fallbacks.isEmpty ? {} : fallbacks.removeFirst()
            _ = km.activateExternalAppForTest(bundleID: "com.electron.lark", appName: "Lark", now: t0.addingTimeInterval(3.1))
            staleFallback()
            _ = km.resolveAndApply(
                snapshot: SceneProbeSnapshot(bundleID: SceneCatalog.cmuxID, appName: "cmux", terminalProcesses: [agyProc]),
                expectedGeneration: gC, isFreshProbe: true, now: t0.addingTimeInterval(3.2)
            )
            let caseCOK = km.activeScene.bundleID == "com.electron.lark" && uiScenes.count == 1

            // 案例 D: Ghostty → cmux 等待期 100ms 收到 Claude Hook 与 updateConfig（删 cmux 配置）
            // Hook 绑到 cmux 不抢发宿主 UI；updateConfig 刷新等待期宿主输入路由且不重放 Ghostty 旧快照
            let gGh = km.activateExternalAppForTest(bundleID: SceneCatalog.ghosttyID, appName: "Ghostty", now: t0.addingTimeInterval(4))
            _ = km.resolveAndApply(snapshot: SceneProbeSnapshot(bundleID: SceneCatalog.ghosttyID, appName: "Ghostty", terminalProcesses: [agyProc]),
                                   expectedGeneration: gGh, isFreshProbe: true, now: t0.addingTimeInterval(4.05))
            uiScenes.removeAll(); inputScenes.removeAll(); fallbacks.removeAll()
            let gD = km.activateExternalAppForTest(bundleID: SceneCatalog.cmuxID, appName: "cmux", now: t0.addingTimeInterval(5))
            km.noteAgentHookEvent(AgentEvent(kind: .waitingApproval, source: "claude-code", session: "s1", cwd: "/tmp", message: "ok"), now: t0.addingTimeInterval(5.1))
            let noPrematureUIAfterHook = uiScenes.isEmpty
            var cfgNoCmux = cfg
            cfgNoCmux.profiles.removeValue(forKey: SceneCatalog.cmuxID)
            km.updateConfig(cfgNoCmux, now: t0.addingTimeInterval(5.1))
            let noPrematureUIAfterCfg = uiScenes.isEmpty
                && km.activeScene.profileID == "global"
                && km.activeScene.bundleID == SceneCatalog.cmuxID
                && inputScenes.last?.bundleID == SceneCatalog.cmuxID
                && inputScenes.last?.profileID == "global"
            // 首轮探测返回空闲 shell → 命中等待期绑定的 cmux Claude Hook，一次性发布 scene:claude_code
            _ = km.resolveAndApply(
                snapshot: SceneProbeSnapshot(bundleID: SceneCatalog.cmuxID, appName: "cmux", terminalProcesses: [zshProc]),
                expectedGeneration: gD, isFreshProbe: true, now: t0.addingTimeInterval(5.15)
            )
            let caseDOK = noPrematureUIAfterHook && noPrematureUIAfterCfg
                && uiScenes.map(\.profileID) == [SceneCatalog.claudeCodeID]

            // 审查回归 2：即便同步立即触发 fallbackScheduler，也不死锁 sceneLock 且 0ms 外部激活必先递增 activationEpoch
            let epochBeforeSyncFB = km.engine.currentActivationEpoch()
            km.fallbackScheduler = { _, fire in fire(); return {} }
            _ = km.activateExternalAppForTest(bundleID: SceneCatalog.cmuxID, appName: "cmux", now: t0.addingTimeInterval(6))
            let syncFallbackSafeOK = km.engine.currentActivationEpoch() > epochBeforeSyncFB
                && km.currentProbePhase == .fallbackApplied(host: SceneProbeSnapshot(bundleID: SceneCatalog.cmuxID, appName: "cmux"))

            ctx.expect(caseAOK && b1OK && b2OK && caseCOK && caseDOK && syncFallbackSafeOK,
                       "250ms 兜底、迟到结果统一落 .settled 及等待期 Hook/配置无竞态",
                       detail: "A=\(caseAOK) B1=\(b1OK) B2=\(b2OK) C=\(caseCOK) D=\(caseDOK) syncFB=\(syncFallbackSafeOK)")
        }

        // ============================================================
        // Scenario 3: 单临界区防同代际 Hook 倒灌、ps 读管道超时判失败与跨切窗 Claude 退出清理
        // ============================================================
        do {
            let cfg = defaultConfig()
            let km = KeyMapperApp(config: cfg, verbose: false, observeWorkspace: false)
            var fallbacks: [() -> Void] = []
            km.fallbackScheduler = { _, fire in fallbacks.append(fire); return {} }

            // 案例 A: cmux + agy 稳定态：第 1–2 次失败防抖保子场景，第 3 次覆写干净宿主快照回退，
            // 紧随同代际 Hook 重算与 updateConfig 绝不回写旧 agy 或增加失败计数，第 4 次成功恢复并清零计数
            let g1 = km.activateExternalAppForTest(bundleID: SceneCatalog.cmuxID, appName: "cmux", now: t0)
            _ = km.resolveAndApply(snapshot: SceneProbeSnapshot(bundleID: SceneCatalog.cmuxID, appName: "cmux", terminalProcesses: [agyProc]),
                                   expectedGeneration: g1, isFreshProbe: true, now: t0.addingTimeInterval(0.05))
            let failedTermSnap = SceneProbeSnapshot(bundleID: SceneCatalog.cmuxID, appName: "cmux", windowTitle: nil, terminalProcesses: nil, windowTitleProbeSucceeded: false)
            _ = km.resolveAndApply(snapshot: failedTermSnap, expectedGeneration: g1, isFreshProbe: true, now: t0.addingTimeInterval(1))
            let f1Keep = km.activeScene.profileID == SceneCatalog.antigravityCLIID && km.currentConsecutiveProbeFailures == 1
            _ = km.resolveAndApply(snapshot: failedTermSnap, expectedGeneration: g1, isFreshProbe: true, now: t0.addingTimeInterval(2))
            let f2Keep = km.activeScene.profileID == SceneCatalog.antigravityCLIID && km.currentConsecutiveProbeFailures == 2
            _ = km.resolveAndApply(snapshot: failedTermSnap, expectedGeneration: g1, isFreshProbe: true, now: t0.addingTimeInterval(3))
            let f3Fallback = km.activeScene.profileID == SceneCatalog.cmuxID
                && km.currentConsecutiveProbeFailures == 3
                && km.currentLastSnapshot?.terminalProcesses == []
            // 紧随同代际 agentDone Hook 与 updateConfig：绝不回弹旧 agy，也不增加 consecutiveProbeFailures
            km.noteAgentHookEvent(AgentEvent(kind: .agentDone, source: "claude-code", session: "s1", cwd: "/tmp", message: "done"), now: t0.addingTimeInterval(3.1))
            km.updateConfig(cfg, now: t0.addingTimeInterval(3.2))
            let noBackfillOrCountBump = km.activeScene.profileID == SceneCatalog.cmuxID
                && km.currentConsecutiveProbeFailures == 3
            // 第 4 次新鲜成功恢复并清零失败计数
            _ = km.resolveAndApply(snapshot: SceneProbeSnapshot(bundleID: SceneCatalog.cmuxID, appName: "cmux", terminalProcesses: [agyProc]),
                                   expectedGeneration: g1, isFreshProbe: true, now: t0.addingTimeInterval(4))
            let f4Recovered = km.activeScene.profileID == SceneCatalog.antigravityCLIID
                && km.currentConsecutiveProbeFailures == 0

            // 另测 Chrome + YouTube Music 3 次 !windowTitleProbeSucceeded 防抖回退与恢复
            let gCh = km.activateExternalAppForTest(bundleID: SceneCatalog.chromeID, appName: "Google Chrome", now: t0.addingTimeInterval(5))
            _ = km.resolveAndApply(snapshot: SceneProbeSnapshot(bundleID: SceneCatalog.chromeID, appName: "Google Chrome", windowTitle: "YouTube Music", windowTitleProbeSucceeded: true),
                                   expectedGeneration: gCh, isFreshProbe: true, now: t0.addingTimeInterval(5.05))
            let failedChrome = SceneProbeSnapshot(bundleID: SceneCatalog.chromeID, appName: "Google Chrome", windowTitle: nil, windowTitleProbeSucceeded: false)
            _ = km.resolveAndApply(snapshot: failedChrome, expectedGeneration: gCh, isFreshProbe: true, now: t0.addingTimeInterval(6))
            _ = km.resolveAndApply(snapshot: failedChrome, expectedGeneration: gCh, isFreshProbe: true, now: t0.addingTimeInterval(7))
            let chromeKeptAt2 = km.activeScene.profileID == SceneCatalog.youtubeMusicID
            _ = km.resolveAndApply(snapshot: failedChrome, expectedGeneration: gCh, isFreshProbe: true, now: t0.addingTimeInterval(8))
            km.updateConfig(cfg, now: t0.addingTimeInterval(8.1))
            let chromeDroppedAt3 = km.activeScene.profileID == SceneCatalog.chromeID && km.currentConsecutiveProbeFailures == 3
            let caseAOK = f1Keep && f2Keep && f3Fallback && noBackfillOrCountBump && f4Recovered && chromeKeptAt2 && chromeDroppedAt3

            // 案例 B: 子进程退出码为 0 但后代进程占用 stdout 导致管道读取超 150ms 超时 → runProcessCapture 严格返回 nil
            let pipeTimeoutResult = LiveSceneProber.runProcessCapture(
                executable: "/bin/sh",
                arguments: ["-c", "(sleep 0.45) & exit 0"],
                timeoutSeconds: 0.5
            )
            let caseBOK = pipeTimeoutResult == nil

            // 案例 C: cmux + claude 记录 Hook → 切 Chrome → 后台 Claude 退出 → 切回 cmux 首轮 ps 返回 [] → 立刻清过期 Hook 停在 cmux
            let kmC = KeyMapperApp(config: cfg, verbose: false, observeWorkspace: false)
            kmC.fallbackScheduler = { _, _ in {} }
            let gCm1 = kmC.activateExternalAppForTest(bundleID: SceneCatalog.cmuxID, appName: "cmux", now: t0)
            _ = kmC.resolveAndApply(snapshot: SceneProbeSnapshot(bundleID: SceneCatalog.cmuxID, appName: "cmux", terminalProcesses: [claudeProc]),
                                    expectedGeneration: gCm1, isFreshProbe: true, now: t0.addingTimeInterval(0.1))
            kmC.noteAgentHookEvent(AgentEvent(kind: .waitingApproval, source: "claude-code", session: "s2", cwd: "/tmp", message: "wait"), now: t0.addingTimeInterval(0.2))
            // 切至 Chrome
            let gChr = kmC.activateExternalAppForTest(bundleID: SceneCatalog.chromeID, appName: "Google Chrome", now: t0.addingTimeInterval(1))
            _ = kmC.resolveAndApply(snapshot: SceneProbeSnapshot(bundleID: SceneCatalog.chromeID, appName: "Google Chrome", windowTitle: "GitHub", windowTitleProbeSucceeded: true),
                                    expectedGeneration: gChr, isFreshProbe: true, now: t0.addingTimeInterval(1.1))
            // 切回 cmux 且首轮 ps 完整成功返回 []（Claude 已在后台退出）
            let gCm2 = kmC.activateExternalAppForTest(bundleID: SceneCatalog.cmuxID, appName: "cmux", now: t0.addingTimeInterval(2))
            let backCmux = kmC.resolveAndApply(snapshot: SceneProbeSnapshot(bundleID: SceneCatalog.cmuxID, appName: "cmux", terminalProcesses: []),
                                               expectedGeneration: gCm2, isFreshProbe: true, now: t0.addingTimeInterval(2.1))
            // 保留回归：从未在 ps 见 claude 的终端（Ghostty）收到 Hook 后，ps 返回 [-zsh] 仍命中 Hook 兜底
            let gGhHook = kmC.activateExternalAppForTest(bundleID: SceneCatalog.ghosttyID, appName: "Ghostty", now: t0.addingTimeInterval(3))
            _ = kmC.resolveAndApply(snapshot: SceneProbeSnapshot(bundleID: SceneCatalog.ghosttyID, appName: "Ghostty", terminalProcesses: [zshProc]),
                                    expectedGeneration: gGhHook, isFreshProbe: true, now: t0.addingTimeInterval(3.1))
            kmC.noteAgentHookEvent(AgentEvent(kind: .waitingApproval, source: "claude-code", session: "remote", cwd: "/tmp", message: "ssh"), now: t0.addingTimeInterval(3.2))
            let remoteHookKept = kmC.resolveAndApply(snapshot: SceneProbeSnapshot(bundleID: SceneCatalog.ghosttyID, appName: "Ghostty", terminalProcesses: [zshProc]),
                                                     expectedGeneration: gGhHook, isFreshProbe: true, now: t0.addingTimeInterval(3.3))
            let caseCOK = backCmux.profileID == SceneCatalog.cmuxID && remoteHookKept.profileID == SceneCatalog.claudeCodeID

            ctx.expect(caseAOK && caseBOK && caseCOK,
                       "单临界区防同代际 Hook 倒灌、ps 读管道超时判失败与跨切窗 Claude 退出清理",
                       detail: "A=\(caseAOK)(f1=\(f1Keep),f2=\(f2Keep),f3=\(f3Fallback),noBF=\(noBackfillOrCountBump),f4=\(f4Recovered),ch2=\(chromeKeptAt2),ch3=\(chromeDroppedAt3)) B=\(caseBOK) C=\(caseCOK)(back=\(backCmux.profileID),rem=\(remoteHookKept.profileID))")
        }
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
        case .secureInputBase, .secureInputPaused, .secureInputPassthrough:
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
    /// 单向语音路由发布锁：严格遵守 voiceRoutingLock → voiceApp.sessionQueue.sync（绝不在持 sceneLock 时获取，
    /// 绝不从 sessionQueue 内反向回调），保证 activeConfig/activeScene/voiceRuleStore/VoiceRoutingSnapshot 原子一致。
    private let voiceRoutingLock = NSLock()
    private var activeConfigSnapshot: MappingConfig?
    private var activeSceneProfileSnapshot: String = "global"
    private var lastVoiceActivationEpoch: UInt64 = 0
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
        bridge.shouldAcceptMicRequestToken = { [weak voiceApp] in
            voiceApp?.micEligibilityToken()
        }
        bridge.shouldAcceptMicRequest = { [weak voiceApp] in
            voiceApp?.shouldAcceptATVVSession ?? false
        }
        voiceApp.onRequestStopATVVWithGeneration = { [weak bridge] reason, streamGen in
            bridge?.requestStopStream(reason: reason, expectedStreamGeneration: streamGen)
        }
        voiceApp.onPhysicalVoiceReleaseWithGeneration = { [weak bridge] tailMs, streamGen in
            bridge?.notifyPhysicalVoiceRelease(tailMs: tailMs, expectedStreamGeneration: streamGen)
        }
        voiceApp.onCancelPendingMicOpen = { [weak bridge] expectedToken in
            bridge?.cancelPendingMicOpen(expectedToken: expectedToken)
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
            let probes = VoiceHotkeyProber.probeAll()
            let km = KeyMapperApp(config: config, verbose: options.verbose, observeWorkspace: false)
            // 先播种初始配置与探测结果至 voiceRoutingLock，随后挂双通道并启动前台监听：
            // 输入路由通道（0ms 同步）原子发布完整 VoiceRoutingSnapshot；UI 通知通道仅驱动 AppModel 与气泡。
            publishVoiceRouting(config: config,
                                scene: km.activeScene,
                                probes: probes,
                                activationEpoch: km.engine.currentActivationEpoch())
            km.onInputRoutingSceneChanged = { [weak self] scene, epoch in
                self?.publishVoiceRouting(config: nil, scene: scene, probes: nil, activationEpoch: epoch)
            }
            km.onActiveSceneChanged = { [weak self] scene in
                self?.onActiveSceneChanged?(scene)
            }
            km.startWorkspaceObservation()
            voiceApp.onVoiceShortTapActionWithEpoch = { [weak km, weak voiceApp] action, bindingEpoch in
                DispatchQueue.main.async {
                    guard let voiceApp, !voiceApp.isActionExecutionBlocked else { return }
                    guard let km, km.engine.currentActivationEpoch() == bindingEpoch else { return }
                    km.runner.run(action)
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
                voiceApp?.handlePhysicalVoiceKey(isDown: ev.isDown, deviceID: ev.sourceDeviceID, nowNs: ev.timeNs)
            }
            let hid = HIDEngine(delegate: filter)
            hid.setActiveModel(RemoteIdentity.activeModel)
            hid.setUsageOverrides(config.settings.remoteUsageOverrides)
            // Secure Input 四态与全链路语音门控接线（进入保护态退出非基础态已由 tap.router 统一触发，避免重复派发）
            tap.onMappingModeChanged = { [weak filter] mode, suspended, model in
                filter?.updateRouting(mode: mode, suspended: suspended, model: model)
            }
            tap.onSecureInputChanged = { [weak self] active in
                self?.onSecureInputChanged?(active)
            }
            tap.onVoiceSecureBlockChanged = { [weak voiceApp] blocked in
                voiceApp?.secureInputBlocked = blocked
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
                tap?.reinstallMapping(reason: "周期健康检查发现映射缺失", forceReinstall: true)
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
                if fused.model != detected.model {
                    hid?.updateDeviceModel(fused.model, vendorID: fused.vendorID, productID: fused.productID)
                }
                tap?.switchRemoteDevice(fused, reason: "设备接入/重连")
                self.onRemoteDetected?(fused)
            }
            hid.onDeviceInstanceRemoved = { [weak voiceApp] deviceToken in
                voiceApp?.resetPhysicalVoicePress(deviceID: deviceToken, reason: "遥控器 HID 设备实例断开")
            }
            hid.onDeviceRemoved = { [weak self, weak km, weak tap, weak voiceApp] in
                self?.handleHIDDisconnected()
                voiceApp?.resetPhysicalVoicePress(deviceID: nil, reason: "全部遥控器 HID 设备断开")
                km?.engine.resetInputState(reason: "设备移除")
                tap?.resetPressState()
                self?.onHIDDisconnected?()
            }
            let wsnc = NSWorkspace.shared.notificationCenter
            workspaceObservers.append(wsnc.addObserver(
                forName: NSWorkspace.didWakeNotification, object: nil, queue: nil) { [weak tap] _ in
                tap?.reinstallMapping(reason: "系统唤醒", forceReinstall: true)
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
                forName: NSWorkspace.willSleepNotification, object: nil, queue: nil) { [weak km, weak tap, weak voiceApp] _ in
                voiceApp?.resetPhysicalVoicePress(deviceID: nil, reason: "系统睡眠")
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
            hidEngine?.updateDeviceModel(upgraded.model, vendorID: upgraded.vendorID, productID: upgraded.productID)
            tapEngine?.switchRemoteDevice(upgraded, reason: "BLE DIS 型号融合")
            onRemoteDetected?(upgraded)
        } else if let displayOnly = result.displayOnly {
            onDISDisplayModel?(displayOnly)
        }
    }

    /// 同步本机语音热键探测结果至运行时路由（单向 voiceRoutingLock 原子发布不可变 VoiceRoutingSnapshot）。
    func updateVoiceProbes(_ probes: [VoiceToolID: VoiceProbeResult]) {
        publishVoiceRouting(probes: probes)
    }

    /// 热加载映射配置（UI 写回 config.json 后调用）。
    /// settings 里的 VID/PID、声卡名改动需重启进程生效（引擎构建期绑定）；终端白名单与热覆盖/保活即刻生效。
    func applyConfig(_ config: MappingConfig) {
        FocusInput.extraTerminalBundles = Set(config.settings.terminalApps ?? [])
        hidEngine?.setUsageOverrides(config.settings.remoteUsageOverrides)
        bridge.micExtendEnabled = config.settings.micExtendKeepAlive ?? true
        isAgentHooksEnabled = config.settings.agentHooksEnabled ?? true
        tapEngine?.setSecureInputTakeoverEnabled(config.settings.secureInputTakeoverEnabled ?? true)
        publishVoiceRouting(config: config)
        keyMapper?.updateConfig(config)
    }

    /// 单一 voiceRoutingLock 下原子更新配置/场景/探测结果并一次提交不可变 VoiceRoutingSnapshot 至 VoiceBridgeApp.sessionQueue。
    @discardableResult
    func publishVoiceRouting(config: MappingConfig? = nil,
                             scene: ResolvedScene? = nil,
                             probes: [VoiceToolID: VoiceProbeResult]? = nil,
                             activationEpoch: UInt64? = nil) -> VoiceRoutingSnapshot? {
        voiceRoutingLock.withLock {
            if let config {
                activeConfigSnapshot = config
                voiceRuleStore.update(config: config)
            }
            if let scene {
                activeSceneProfileSnapshot = scene.profileID
                voiceRuleStore.update(scene: scene)
            }
            if let probes {
                voiceRuleStore.update(probes: probes)
            }
            if let activationEpoch {
                lastVoiceActivationEpoch = activationEpoch
            }
            guard let cfg = activeConfigSnapshot else { return nil }
            let policy = VoiceBridgeApp.resolveVoiceKeyPolicy(config: cfg, profile: activeSceneProfileSnapshot)
            let shortTap = VoiceBridgeApp.resolveVoiceShortTapAction(config: cfg, profile: activeSceneProfileSnapshot)
            let triggerConfig = options.perAppVoiceRouting
                ? voiceRuleStore.resolve()
                : VoiceTrigger.config
            let snapshot = VoiceRoutingSnapshot(
                policy: policy,
                shortTapAction: shortTap,
                triggerConfig: triggerConfig,
                activationEpoch: lastVoiceActivationEpoch
            )
            voiceApp.applyRoutingSnapshot(snapshot)
            return snapshot
        }
    }

    func voiceRoutingStateSnapshotForTest() -> (profileID: String, storeTriggerKey: String, voiceSnapshot: VoiceRoutingSnapshot) {
        voiceRoutingLock.withLock {
            (activeSceneProfileSnapshot, voiceRuleStore.resolve().keyName, voiceApp.currentRoutingSnapshot)
        }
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
        tapEngine?.reinstallMapping(reason: "体检修复", forceReinstall: true)
    }

    func runRepair() -> RepairReport {
        HealthMonitor.runRepair(runtime: health.sourcesSnapshot) { [weak self] in
            self?.reinstallMapping()
        }
    }
}
