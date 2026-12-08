import SwiftUI
import AppKit

// MARK: - 场景分类筛选与官方品牌图标解析（子项目 #4）

/// 场景配置页顶部分段筛选（对齐定稿 v16 renderProfilesPage）。
enum ProfileFilterTab: String, CaseIterable, Identifiable, Sendable {
    case all
    case agent
    case music
    case work

    var id: String { rawValue }

    var title: String {
        switch self {
        case .all:   return "全部"
        case .agent: return "主流 AI Agent"
        case .music: return "音乐播放器"
        case .work:  return "日常效率"
        }
    }
}

/// 场景图标来源决策（纯值类型，便于依赖注入与单元测试）。
enum SceneIconSource: Equatable, Sendable {
    /// 桌面 App 已安装在本机：运行时取 NSWorkspace.shared.icon(forFile:) 原生图标。
    case nativeApp(URL)
    /// CLI / PWA / 未安装的官方预设：回退随包打包的 Resources/BrandLogos/*.png + 22% Squircle。
    case bundledPNG(SceneBrandSpec)
    /// 全局默认基线（"global"）。
    case globeFallback
    /// 未知第三方未安装 App 的首字回退。
    case monogramFallback(String)
}

enum SceneBrandLogoResolver {
    static func resolve(profileID: String,
                        appURLResolver: (String) -> URL? = { NSWorkspace.shared.urlForApplication(withBundleIdentifier: $0) }) -> SceneIconSource {
        if profileID == "global" { return .globeFallback }

        if let desc = SceneCatalog.descriptor(for: profileID) {
            if !desc.isComposite {
                for bid in desc.bundleIDs {
                    if let url = appURLResolver(bid) {
                        return .nativeApp(url)
                    }
                }
            }
            return .bundledPNG(desc.brandLogo)
        }

        if let url = appURLResolver(profileID) {
            return .nativeApp(url)
        }
        let rawTail = profileID.split(separator: ".").last.map(String.init) ?? profileID
        return .monogramFallback(String(rawTail.prefix(2)).uppercased())
    }

    /// 按分类过滤与排序场景列表（不含 "global"）：官方场景按 SceneCatalog 规范顺序排列，用户自建场景排在后面。
    static func filteredProfileIDs(in profiles: [String: [String: KeyBinding]],
                                   tab: ProfileFilterTab) -> [String] {
        let nonGlobal = profiles.keys.filter { $0 != "global" }
        let matched = nonGlobal.filter { id in
            switch tab {
            case .all:   return true
            case .agent: return SceneCatalog.category(for: id) == .agent
            case .music: return SceneCatalog.category(for: id) == .music
            case .work:  return SceneCatalog.category(for: id) == .work
            }
        }
        return matched.sorted { lhs, rhs in
            let lo = SceneCatalog.officialOrder[lhs] ?? Int.max
            let ro = SceneCatalog.officialOrder[rhs] ?? Int.max
            if lo != ro { return lo < ro }
            return lhs.localizedCaseInsensitiveCompare(rhs) == .orderedAscending
        }
    }

    static func count(in profiles: [String: [String: KeyBinding]], tab: ProfileFilterTab) -> Int {
        let items = filteredProfileIDs(in: profiles, tab: tab)
        return tab == .all ? items.count + (profiles["global"] != nil ? 1 : 0) : items.count
    }

    static func selfCheck(into ctx: TestContext) {
        // Scenario: 桌面 App 原生图标优先与 CLI 官方 PNG 回退
        do {
            let spotifyURL = URL(fileURLWithPath: "/Applications/Spotify.app")
            let mockResolver: (String) -> URL? = { bid in
                bid == SceneCatalog.spotifyID ? spotifyURL : nil
            }
            let rSpotify = resolve(profileID: SceneCatalog.spotifyID, appURLResolver: mockResolver)
            let rClaudeDesktop = resolve(profileID: SceneCatalog.claudeDesktopID, appURLResolver: mockResolver)
            let rAgyCLI = resolve(profileID: SceneCatalog.antigravityCLIID, appURLResolver: mockResolver)
            let rGlobal = resolve(profileID: "global", appURLResolver: mockResolver)
            let rUnknown = resolve(profileID: "com.example.uninstalled", appURLResolver: mockResolver)

            let agySpec = SceneCatalog.descriptor(for: SceneCatalog.antigravityCLIID)?.brandLogo
            let claudeDeskSpec = SceneCatalog.descriptor(for: SceneCatalog.claudeDesktopID)?.brandLogo

            ctx.expect(rSpotify == .nativeApp(spotifyURL)
                       && rClaudeDesktop == claudeDeskSpec.map(SceneIconSource.bundledPNG)
                       && rAgyCLI == agySpec.map(SceneIconSource.bundledPNG)
                       && agySpec?.crispPixel == true
                       && rGlobal == .globeFallback
                       && rUnknown != .globeFallback,
                       "桌面 App 原生图标优先与 CLI 官方 PNG 回退",
                       detail: "spotify=\(rSpotify) claude=\(rClaudeDesktop) agyCLI=\(rAgyCLI) global=\(rGlobal)")
        }

        // Scenario: ProfilePage 分类筛选计数（7 Agent + 4 音乐 + 日常效率）与零 Emoji
        do {
            var cfg = defaultConfig()
            cfg.profiles["com.example.custom"] = [:]
            let agents = filteredProfileIDs(in: cfg.profiles, tab: .agent)
            let musics = filteredProfileIDs(in: cfg.profiles, tab: .music)
            let works = filteredProfileIDs(in: cfg.profiles, tab: .work)
            let all = filteredProfileIDs(in: cfg.profiles, tab: .all)
            let tabTitlesNoEmoji = ProfileFilterTab.allCases.allSatisfy { !SecureInputTips.containsEmoji($0.title) }
            let snapNames = SnapshotRunner.sceneSnapshotNames
            let snapOK = snapNames.contains("profiles-all-light")
                && snapNames.contains("profiles-agent-light")
                && snapNames.contains("profiles-music-dark")
            ctx.expect(agents.count == 7
                       && musics.count == 4
                       && works.contains(SceneCatalog.chromeID)
                       && works.contains(SceneCatalog.feishuID)
                       && works.contains("com.example.custom")
                       && all.count == agents.count + musics.count + works.count
                       && tabTitlesNoEmoji
                       && snapOK,
                       "场景页分类筛选准确覆盖 7 Agent、4 音乐、日常效率与零 Emoji",
                       detail: "a=\(agents.count) m=\(musics.count) w=\(works.count) all=\(all.count) snap=\(snapNames)")
        }
    }
}

// MARK: - 官方场景品牌图标容器（22% macOS Squircle + 进程级 PNG 解码缓存）

@MainActor
struct SceneBrandLogoView: View {
    let profileID: String
    var size: CGFloat = 28

    /// 进程级解码缓存：滚动场景列表或刷新前台状态时避免主线程重复读盘解码 PNG。
    private static var imageCache: [String: NSImage] = [:]

    var body: some View {
        let radius = size * 0.22
        let shape = RoundedRectangle(cornerRadius: radius, style: .continuous)
        let source = SceneBrandLogoResolver.resolve(profileID: profileID)

        Group {
            switch source {
            case .nativeApp(let url):
                Image(nsImage: NSWorkspace.shared.icon(forFile: url.path))
                    .resizable()
                    .interpolation(.high)
                    .aspectRatio(contentMode: .fit)
                    .frame(width: size, height: size)

            case .bundledPNG(let spec):
                ZStack {
                    hexColor(spec.bgHex)
                    if let img = loadPNG(fileName: spec.fileName) {
                        Image(nsImage: img)
                            .resizable()
                            .interpolation(spec.crispPixel ? .none : .high)
                            .aspectRatio(contentMode: spec.cover ? .fill : .fit)
                            .padding(spec.padded ? max(2, (size * 0.14).rounded()) : 0)
                    } else {
                        fallbackGlyph
                    }
                }
                .frame(width: size, height: size)
                .clipShape(shape)
                .overlay(shape.stroke(Color.primary.opacity(0.10), lineWidth: 0.75))

            case .globeFallback:
                ZStack {
                    LinearGradient(
                        colors: [Color(red: 0.35, green: 0.38, blue: 0.44),
                                 Color(red: 0.25, green: 0.27, blue: 0.32)],
                        startPoint: .topLeading,
                        endPoint: .bottomTrailing
                    )
                    Image(systemName: "globe")
                        .font(.system(size: size * 0.52, weight: .semibold))
                        .foregroundStyle(.white)
                }
                .frame(width: size, height: size)
                .clipShape(shape)
                .overlay(shape.stroke(Color.primary.opacity(0.10), lineWidth: 0.75))

            case .monogramFallback(let text):
                Text(text)
                    .font(.system(size: max(9, (size * 0.36).rounded()), weight: .semibold))
                    .foregroundStyle(.white)
                    .frame(width: size, height: size)
                    .background(Color.gray)
                    .clipShape(shape)
            }
        }
        .accessibilityHidden(true)
    }

    private var fallbackGlyph: some View {
        Image(systemName: "app.fill")
            .font(.system(size: size * 0.48, weight: .semibold))
            .foregroundStyle(.secondary)
    }

    private func loadPNG(fileName: String) -> NSImage? {
        if let cached = Self.imageCache[fileName] {
            return cached
        }
        guard let url = RemoteAssetBundle.brandLogoURL(fileName: fileName),
              let img = NSImage(contentsOf: url) else {
            return nil
        }
        Self.imageCache[fileName] = img
        return img
    }

    private func hexColor(_ hex: UInt32) -> Color {
        Color(
            .sRGB,
            red: Double((hex >> 16) & 0xFF) / 255.0,
            green: Double((hex >> 8) & 0xFF) / 255.0,
            blue: Double(hex & 0xFF) / 255.0,
            opacity: 1
        )
    }
}
