import Foundation

// MARK: - 官方场景注册表（子项目 #4：7 AI Agent + 4 音乐播放器 + 日常效率）

/// 场景页分段分类（与 DESIGN.md 及定稿 v16 renderProfilesPage 一致）。
enum SceneCategory: String, CaseIterable, Sendable {
    case agent
    case music
    case work

    var title: String {
        switch self {
        case .agent: return "主流 AI Agent"
        case .music: return "音乐播放器"
        case .work:  return "日常效率"
        }
    }
}

/// 官方品牌 PNG 渲染规格（22% macOS Squircle 容器消费）。
struct SceneBrandSpec: Equatable, Sendable {
    let fileName: String
    /// 容器背景色（0xRRGGBB）
    let bgHex: UInt32
    /// 是否按像素计算内部留白（与 v16 OFFICIAL_LOGOS pad 一致）
    let padded: Bool
    /// 是否铺满容器（如方形 App Store 图标）
    let cover: Bool
    /// 像素风资产（如 12x10 彩虹像素 Antigravity CLI）禁用双线性模糊插值
    let crispPixel: Bool

    init(fileName: String, bgHex: UInt32, padded: Bool, cover: Bool, crispPixel: Bool = false) {
        self.fileName = fileName
        self.bgHex = bgHex
        self.padded = padded
        self.cover = cover
        self.crispPixel = crispPixel
    }
}

/// 单个内置官方场景的静态元数据（纯值类型，跨线程安全）。
struct SceneDescriptor: Identifiable, Equatable, Sendable {
    var id: String { profileID }
    /// 写入 MappingConfig.profiles / voiceProfiles 的规范键：桌面 App 用规范 Bundle ID，复合场景用 "scene:<id>"。
    let profileID: String
    let category: SceneCategory
    let displayName: String
    let badge: String
    let matchSummary: String
    /// 命中的桌面 App / PWA Bundle ID（首项为规范主键，其余为别名）。
    let bundleIDs: [String]
    /// 终端前台 TTY 进程名/入口命令关键词（仅 CLI Agent 使用）。
    let terminalCommands: [String]
    /// 窗口标题兜底关键词（小写，仅终端 CLI 或浏览器 YouTube Music 使用）。
    let windowTitleKeywords: [String]
    /// 是否支持 Agent Hooks（events.sock）联动。
    let hooksSupported: Bool
    let brandLogo: SceneBrandSpec

    var isComposite: Bool { profileID.hasPrefix("scene:") }
    var primaryBundleID: String? { bundleIDs.first }
}

/// 全部 16 个官方内置场景的单一真值注册表（7 AI Agent + 4 音乐播放器 + 5 日常效率含三款主力终端）。
enum SceneCatalog {

    static let claudeCodeID     = "scene:claude_code"
    static let claudeDesktopID  = "com.anthropic.claudefordesktop"
    static let codexCLIID       = "scene:codex_cli"
    static let chatGPTAppID     = "com.openai.chat"
    static let antigravityID    = "com.google.antigravity"
    static let antigravityCLIID = "scene:agy_cli"
    static let piAgentID        = "scene:pi_agent"
    static let spotifyID        = "com.spotify.client"
    static let youtubeMusicID   = "scene:yt_music"
    static let qqMusicID        = "com.tencent.QQMusicMac"
    static let neteaseMusicID   = "com.netease.163music"
    static let chromeID         = "com.google.Chrome"
    static let feishuID         = "com.electron.lark"
    static let cmuxID           = "com.cmuxterm.app"
    static let ghosttyID        = "com.mitchellh.ghostty"
    static let iTerm2ID         = "com.googlecode.iterm2"

    /// 16 个官方场景（顺序：7 AI Agent -> 4 音乐播放器 -> 5 日常效率）。
    static let all: [SceneDescriptor] = [
        SceneDescriptor(
            profileID: claudeCodeID,
            category: .agent,
            displayName: "Claude Code",
            badge: "终端 CLI",
            matchSummary: "终端前台子进程 claude 或 Hooks 活跃联动",
            bundleIDs: [],
            terminalCommands: ["claude", "claude-code"],
            windowTitleKeywords: ["claude code", "claude"],
            hooksSupported: true,
            brandLogo: SceneBrandSpec(fileName: "claude_code.png", bgHex: 0xFDF3EC, padded: true, cover: false)
        ),
        SceneDescriptor(
            profileID: claudeDesktopID,
            category: .agent,
            displayName: "Claude Desktop",
            badge: "桌面 App",
            matchSummary: "Bundle ID: com.anthropic.claudefordesktop",
            bundleIDs: [claudeDesktopID],
            terminalCommands: [],
            windowTitleKeywords: [],
            hooksSupported: false,
            brandLogo: SceneBrandSpec(fileName: "claude_desktop.png", bgHex: 0xFFF9F5, padded: true, cover: false)
        ),
        SceneDescriptor(
            profileID: codexCLIID,
            category: .agent,
            displayName: "Codex CLI",
            badge: "终端 CLI",
            matchSummary: "终端前台 TTY 子进程 codex (@openai/codex)",
            bundleIDs: [],
            terminalCommands: ["codex"],
            windowTitleKeywords: ["codex"],
            hooksSupported: false,
            brandLogo: SceneBrandSpec(fileName: "codex_cli.png", bgHex: 0xFFFFFF, padded: false, cover: false)
        ),
        SceneDescriptor(
            profileID: chatGPTAppID,
            category: .agent,
            displayName: "ChatGPT App",
            badge: "桌面 App",
            matchSummary: "Bundle ID: com.openai.chat",
            bundleIDs: [chatGPTAppID],
            terminalCommands: [],
            windowTitleKeywords: [],
            hooksSupported: false,
            brandLogo: SceneBrandSpec(fileName: "chatgpt_app.png", bgHex: 0x111318, padded: true, cover: false)
        ),
        SceneDescriptor(
            profileID: antigravityID,
            category: .agent,
            displayName: "Antigravity",
            badge: "桌面 IDE / App",
            matchSummary: "Bundle ID: com.google.antigravity / com.google.antigravity-ide",
            bundleIDs: [antigravityID, "com.google.antigravity-ide"],
            terminalCommands: [],
            windowTitleKeywords: [],
            hooksSupported: false,
            brandLogo: SceneBrandSpec(fileName: "agy.png", bgHex: 0xFFFFFF, padded: true, cover: false)
        ),
        SceneDescriptor(
            profileID: antigravityCLIID,
            category: .agent,
            displayName: "Antigravity CLI",
            badge: "终端 CLI",
            matchSummary: "终端前台 TTY 子进程 agy / antigravity",
            bundleIDs: [],
            terminalCommands: ["agy", "antigravity"],
            windowTitleKeywords: ["antigravity cli", "agy"],
            hooksSupported: false,
            brandLogo: SceneBrandSpec(fileName: "agy_cli.png", bgHex: 0xFFFFFF, padded: true, cover: false, crispPixel: true)
        ),
        SceneDescriptor(
            profileID: piAgentID,
            category: .agent,
            displayName: "Pi Coding Agent",
            badge: "终端 CLI",
            matchSummary: "终端前台 TTY 子进程 pi (pi.dev)",
            bundleIDs: [],
            terminalCommands: ["pi"],
            windowTitleKeywords: ["pi coding agent", "pi.dev"],
            hooksSupported: false,
            brandLogo: SceneBrandSpec(fileName: "pi_agent.png", bgHex: 0x14151B, padded: true, cover: false)
        ),
        SceneDescriptor(
            profileID: spotifyID,
            category: .music,
            displayName: "Spotify",
            badge: "后台定向控制",
            matchSummary: "Bundle ID: com.spotify.client · 支持后台定向切歌与调音",
            bundleIDs: [spotifyID],
            terminalCommands: [],
            windowTitleKeywords: [],
            hooksSupported: false,
            brandLogo: SceneBrandSpec(fileName: "spotify.png", bgHex: 0x121212, padded: false, cover: true)
        ),
        SceneDescriptor(
            profileID: youtubeMusicID,
            category: .music,
            displayName: "YouTube Music",
            badge: "PWA / 浏览器标签",
            matchSummary: "YouTube Music 独立壳或浏览器活跃播放标签",
            bundleIDs: ["com.github.th-ch.youtube-music", "app.ytmdesktop.ytmdesktop"],
            terminalCommands: [],
            windowTitleKeywords: ["youtube music"],
            hooksSupported: false,
            brandLogo: SceneBrandSpec(fileName: "yt_music.png", bgHex: 0xFFFFFF, padded: false, cover: false)
        ),
        SceneDescriptor(
            profileID: qqMusicID,
            category: .music,
            displayName: "QQ音乐",
            badge: "音乐播放",
            matchSummary: "Bundle ID: com.tencent.QQMusicMac",
            bundleIDs: [qqMusicID],
            terminalCommands: [],
            windowTitleKeywords: [],
            hooksSupported: false,
            brandLogo: SceneBrandSpec(fileName: "qq_music.png", bgHex: 0xFFFFFF, padded: false, cover: true)
        ),
        SceneDescriptor(
            profileID: neteaseMusicID,
            category: .music,
            displayName: "网易云音乐",
            badge: "音乐播放",
            matchSummary: "Bundle ID: com.netease.163music",
            bundleIDs: [neteaseMusicID],
            terminalCommands: [],
            windowTitleKeywords: [],
            hooksSupported: false,
            brandLogo: SceneBrandSpec(fileName: "netease_music.png", bgHex: 0xE60026, padded: false, cover: true)
        ),
        SceneDescriptor(
            profileID: chromeID,
            category: .work,
            displayName: "Google Chrome",
            badge: "浏览器",
            matchSummary: "Bundle ID: com.google.Chrome",
            bundleIDs: [chromeID],
            terminalCommands: [],
            windowTitleKeywords: [],
            hooksSupported: false,
            brandLogo: SceneBrandSpec(fileName: "chrome.png", bgHex: 0xFFFFFF, padded: false, cover: true)
        ),
        SceneDescriptor(
            profileID: feishuID,
            category: .work,
            displayName: "飞书",
            badge: "协作 / 会议",
            matchSummary: "Bundle ID: com.electron.lark",
            bundleIDs: [feishuID],
            terminalCommands: [],
            windowTitleKeywords: [],
            hooksSupported: false,
            brandLogo: SceneBrandSpec(fileName: "feishu.png", bgHex: 0xFFFFFF, padded: false, cover: true)
        ),
        SceneDescriptor(
            profileID: cmuxID,
            category: .work,
            displayName: "cmux",
            badge: "Agent 终端",
            matchSummary: "Bundle ID: com.cmuxterm.app · 工作区 / 分屏 / 未读通知终端",
            bundleIDs: [cmuxID],
            terminalCommands: [],
            windowTitleKeywords: [],
            hooksSupported: false,
            brandLogo: SceneBrandSpec(fileName: "cmux.png", bgHex: 0xFFFFFF, padded: false, cover: true)
        ),
        SceneDescriptor(
            profileID: ghosttyID,
            category: .work,
            displayName: "Ghostty",
            badge: "终端",
            matchSummary: "Bundle ID: com.mitchellh.ghostty · 提示符跳转与分屏终端",
            bundleIDs: [ghosttyID],
            terminalCommands: [],
            windowTitleKeywords: [],
            hooksSupported: false,
            brandLogo: SceneBrandSpec(fileName: "ghostty.png", bgHex: 0x10131C, padded: false, cover: true)
        ),
        SceneDescriptor(
            profileID: iTerm2ID,
            category: .work,
            displayName: "iTerm2",
            badge: "终端",
            matchSummary: "Bundle ID: com.googlecode.iterm2 · 多标签与分屏终端",
            bundleIDs: [iTerm2ID],
            terminalCommands: [],
            windowTitleKeywords: [],
            hooksSupported: false,
            brandLogo: SceneBrandSpec(fileName: "iterm2.png", bgHex: 0x08080A, padded: false, cover: true)
        ),
    ]

    private static let byProfileID: [String: SceneDescriptor] = {
        Dictionary(uniqueKeysWithValues: all.map { ($0.profileID, $0) })
    }()

    private static let byBundleAlias: [String: SceneDescriptor] = {
        var map: [String: SceneDescriptor] = [:]
        for desc in all {
            for bid in desc.bundleIDs {
                map[bid.lowercased()] = desc
            }
        }
        return map
    }()

    static let terminalAgentScenes: [SceneDescriptor] = all.filter { !$0.terminalCommands.isEmpty }
    static let officialProfileIDs: [String] = all.map(\.profileID)
    static let officialOrder: [String: Int] = {
        Dictionary(uniqueKeysWithValues: all.enumerated().map { ($0.element.profileID, $0.offset) })
    }()

    static func descriptor(for profileID: String) -> SceneDescriptor? {
        if let exact = byProfileID[profileID] { return exact }
        return byBundleAlias[profileID.lowercased()]
    }

    /// 把桌面 App 或别名 Bundle ID 映射到规范场景主键（如 com.google.antigravity-ide -> com.google.antigravity）。
    static func canonicalProfileID(forBundleID bundleID: String) -> String? {
        byBundleAlias[bundleID.lowercased()]?.profileID
    }

    static func displayName(for profileID: String) -> String? {
        if profileID == "global" { return "全局默认" }
        return descriptor(for: profileID)?.displayName
    }

    static func category(for profileID: String) -> SceneCategory {
        descriptor(for: profileID)?.category ?? .work
    }

    static func isCompositeScene(_ profileID: String) -> Bool {
        profileID.hasPrefix("scene:")
    }

    static func selfCheck(into ctx: TestContext) {
        let agents = all.filter { $0.category == .agent }
        let musics = all.filter { $0.category == .music }
        let works = all.filter { $0.category == .work }
        let uniqueIDs = Set(all.map(\.profileID)).count == all.count
        let aliasOK = canonicalProfileID(forBundleID: "com.google.antigravity-ide") == antigravityID
            && canonicalProfileID(forBundleID: "com.github.th-ch.youtube-music") == youtubeMusicID
        let zeroEmoji = all.allSatisfy { d in
            ![d.displayName, d.badge, d.matchSummary].contains { SecureInputTips.containsEmoji($0) }
        }
        ctx.expect(all.count == 16 && agents.count == 7 && musics.count == 4 && works.count == 5
                   && uniqueIDs && aliasOK && zeroEmoji,
                   "SceneCatalog 包含 7 Agent + 4 音乐 + 5 日常(含 cmux/Ghostty/iTerm2)共 16 官方场景、别名映射与零 Emoji",
                   detail: "total=\(all.count) a=\(agents.count) m=\(musics.count) w=\(works.count) alias=\(aliasOK) zeroEmoji=\(zeroEmoji)")
    }
}
