import Foundation
import AppKit
import ApplicationServices

// MARK: - 复合场景匹配引擎（子项目 #4：终端 CLI Agent + 浏览器/PWA YouTube Music + 别名与回退）

/// 终端进程树中的单个后代进程快照（由 `ps` 输出解析，纯值类型便于单测注入）。
struct TerminalProcessInfo: Equatable, Sendable {
    let pid: Int32
    let ppid: Int32
    let stat: String
    let command: String

    /// BSD `ps` STAT 字段含 `+` 表示该进程属于当前控制终端的前台进程组。
    var isForegroundProcessGroup: Bool { stat.contains("+") }
}

/// 单次前台应用与内容快照。
struct SceneProbeSnapshot: Equatable, Sendable {
    let bundleID: String?
    let appName: String?
    let windowTitle: String?
    let terminalProcesses: [TerminalProcessInfo]

    init(bundleID: String?,
         appName: String? = nil,
         windowTitle: String? = nil,
         terminalProcesses: [TerminalProcessInfo] = []) {
        self.bundleID = bundleID
        self.appName = appName
        self.windowTitle = windowTitle
        self.terminalProcesses = terminalProcesses
    }
}

/// 场景解析结果：贯穿 MappingEngine、VoiceRuleStore、AppModel、OverlayCenter 与 UI 的权威态。
struct ResolvedScene: Equatable, Sendable {
    /// 实际送入 MappingEngine 的配置键（已确认在 configuredProfiles 中存在，否则为 "global"）。
    let profileID: String
    /// 命中的逻辑场景 ID（可能因用户删除配置未生效，便于日志/UI 追踪）。
    let matchedSceneID: String?
    /// 展示给用户的权威场景名称（优先官方场景名，否则前台 App 名或 "全局默认"）。
    let displayName: String
    /// 宿主前台 App Bundle ID（用于桌面原生图标与 MRU/VoiceRouting 参考）。
    let bundleID: String?

    static let global = ResolvedScene(profileID: "global", matchedSceneID: nil, displayName: "全局默认", bundleID: nil)
}

enum SceneMatcher {

    /// 常见浏览器 Bundle ID（用于识别活跃标签页中的 YouTube Music，且仅在浏览器前台时启用轻轮询）。
    static let browserBundles: Set<String> = [
        "com.google.Chrome",
        "com.google.Chrome.canary",
        "com.apple.Safari",
        "company.thebrowser.Browser",
        "com.microsoft.edgemac",
        "org.mozilla.firefox",
        "com.brave.Browser",
        "com.operasoftware.Opera",
        "com.vivaldi.Vivaldi",
    ]

    /// Claude Code Hook 最近活跃加权窗口（秒）：当终端前台未检出其他 CLI 时，近期 Hook 辅助识别 Claude Code。
    static let claudeHookWindowSeconds: TimeInterval = 120

    static func isBrowserApp(_ bundleID: String?) -> Bool {
        guard let bundleID else { return false }
        return browserBundles.contains(bundleID)
    }

    static func needsLivePolling(bundleID: String?) -> Bool {
        FocusInput.isTerminalApp(bundleID) || isBrowserApp(bundleID)
    }

    static func resolve(snapshot: SceneProbeSnapshot,
                        configuredProfiles: Set<String>,
                        recentClaudeHookAt: Date? = nil,
                        now: Date = Date()) -> ResolvedScene {
        let bundleID = snapshot.bundleID
        let matchedComposite = detectCompositeScene(snapshot: snapshot,
                                                    recentClaudeHookAt: recentClaudeHookAt,
                                                    now: now)
        let canonicalFromBundle = bundleID.flatMap { SceneCatalog.canonicalProfileID(forBundleID: $0) }

        var candidates: [String] = []
        if let matchedComposite { candidates.append(matchedComposite) }
        if let canonicalFromBundle, !candidates.contains(canonicalFromBundle) {
            candidates.append(canonicalFromBundle)
        }
        if let bundleID, !candidates.contains(bundleID) {
            candidates.append(bundleID)
        }

        let effectiveProfile = candidates.first(where: { configuredProfiles.contains($0) }) ?? "global"
        let matchedScene = matchedComposite ?? canonicalFromBundle
        let displayName: String = {
            if effectiveProfile != "global", let known = SceneCatalog.displayName(for: effectiveProfile) {
                return known
            }
            if let appName = snapshot.appName, !appName.isEmpty {
                return appName
            }
            return SceneCatalog.displayName(for: effectiveProfile) ?? effectiveProfile
        }()

        return ResolvedScene(
            profileID: effectiveProfile,
            matchedSceneID: matchedScene,
            displayName: displayName,
            bundleID: bundleID
        )
    }

    /// 识别复合场景：终端内 CLI Agent（进程优先 + 标题消歧 + Claude Hooks 兜底）或 YouTube Music（PWA / 浏览器标签）。
    private static func detectCompositeScene(snapshot: SceneProbeSnapshot,
                                             recentClaudeHookAt: Date?,
                                             now: Date) -> String? {
        let bundleID = snapshot.bundleID
        let lowerTitle = snapshot.windowTitle?.lowercased() ?? ""
        let lowerApp = snapshot.appName?.lowercased() ?? ""

        // 1) 终端宿主：识别 4 款 CLI Agent
        if FocusInput.isTerminalApp(bundleID) {
            let fgMatches = detectAgentsFromProcesses(snapshot.terminalProcesses.filter(\.isForegroundProcessGroup))
            let titleMatch = detectAgentFromWindowTitle(lowerTitle)

            if let titleMatch, fgMatches.contains(titleMatch) {
                // 多标签终端并存多个活跃 CLI 时，聚焦窗口标题消歧最准。
                return titleMatch
            }
            if let newestFG = fgMatches.first {
                return newestFG
            }
            if let titleMatch {
                return titleMatch
            }
            if let hookAt = recentClaudeHookAt,
               now.timeIntervalSince(hookAt) >= 0,
               now.timeIntervalSince(hookAt) <= claudeHookWindowSeconds {
                return SceneCatalog.claudeCodeID
            }
            return nil
        }

        // 2) YouTube Music 独立壳 / Chrome·Edge·Safari PWA / 浏览器播放标签
        if let bid = bundleID, SceneCatalog.canonicalProfileID(forBundleID: bid) == SceneCatalog.youtubeMusicID {
            return SceneCatalog.youtubeMusicID
        }
        let isWebAppBundle = bundleID.map {
            $0.contains(".app.") || $0.localizedCaseInsensitiveContains("webapp")
        } ?? false
        if isWebAppBundle && (lowerApp.contains("youtube music") || lowerTitle.contains("youtube music")) {
            return SceneCatalog.youtubeMusicID
        }
        if isBrowserApp(bundleID) && lowerTitle.contains("youtube music") {
            return SceneCatalog.youtubeMusicID
        }
        return nil
    }

    /// 按 PID 降序（最新/最深子进程优先）从进程列表中提取命中的 CLI Agent 场景 ID。
    private static func detectAgentsFromProcesses(_ processes: [TerminalProcessInfo]) -> [String] {
        var result: [String] = []
        for proc in processes.sorted(by: { $0.pid > $1.pid }) {
            if let sceneID = matchAgentCommand(proc.command), !result.contains(sceneID) {
                result.append(sceneID)
            }
        }
        return result
    }

    private static let runtimeWrappers: Set<String> = [
        "node", "nodejs", "bun", "deno", "python", "python3", "env", "npx", "uvx", "pnpm", "yarn",
    ]

    /// 从完整命令行识别 CLI Agent 可执行名（精确匹配命令基名，避免把 pip/api 误判为 pi）。
    static func matchAgentCommand(_ commandLine: String) -> String? {
        let tokens = commandLine.split(whereSeparator: { $0.isWhitespace }).map(String.init)
        guard let first = tokens.first else { return nil }
        let execName = normalizedCommandToken(first)
        if let hit = sceneIDForCommandToken(execName) { return hit }

        // 通过 node/bun/env/npx 启动的 CLI，顺延检查前几个非参数脚本路径。
        if runtimeWrappers.contains(execName) {
            var inspected = 0
            for raw in tokens.dropFirst() {
                if raw.hasPrefix("-") { continue }
                let norm = normalizedCommandToken(raw)
                if let hit = sceneIDForCommandToken(norm) { return hit }
                inspected += 1
                if inspected >= 3 { break }
            }
        }
        return nil
    }

    private static func normalizedCommandToken(_ raw: String) -> String {
        var token = raw.trimmingCharacters(in: CharacterSet(charactersIn: "\"'"))
        if token.hasPrefix("-") { token.removeFirst() }
        // 处理 @openai/codex 等 scoped 包名
        if token.hasPrefix("@"), let slash = token.lastIndex(of: "/") {
            return String(token[token.index(after: slash)...]).lowercased()
        }
        let base = URL(fileURLWithPath: token).lastPathComponent.lowercased()
        return base
    }

    private static func sceneIDForCommandToken(_ token: String) -> String? {
        for desc in SceneCatalog.terminalAgentScenes {
            if desc.terminalCommands.contains(token) {
                return desc.profileID
            }
        }
        if token == "pi-coding-agent" { return SceneCatalog.piAgentID }
        if token == "antigravity-cli" { return SceneCatalog.antigravityCLIID }
        return nil
    }

    /// 终端窗口标题关键词匹配（使用词边界，防误匹配普通文件夹名中的 pi）。
    private static func detectAgentFromWindowTitle(_ lowerTitle: String) -> String? {
        guard !lowerTitle.isEmpty else { return nil }
        for desc in SceneCatalog.terminalAgentScenes {
            for kw in desc.windowTitleKeywords {
                if containsWord(kw, in: lowerTitle) {
                    return desc.profileID
                }
            }
        }
        return nil
    }

    private static func containsWord(_ keyword: String, in text: String) -> Bool {
        let escaped = NSRegularExpression.escapedPattern(for: keyword)
        let pattern = "(^|[^a-z0-9_])\(escaped)($|[^a-z0-9_])"
        return text.range(of: pattern, options: .regularExpression) != nil
    }

    /// 解析 `ps -axo pid=,ppid=,stat=,command=` 输出，仅保留 `rootPID` 的后代进程（不含 root 自身及无关进程）。
    static func parsePSOutput(_ output: String, rootPID: Int32) -> [TerminalProcessInfo] {
        var all: [TerminalProcessInfo] = []
        var childrenByParent: [Int32: [TerminalProcessInfo]] = [:]
        for line in output.split(whereSeparator: \.isNewline) {
            let trimmed = line.trimmingCharacters(in: .whitespaces)
            guard !trimmed.isEmpty else { continue }
            // 前三列：pid ppid stat，剩余全部为 command（含空格参数）
            let parts = trimmed.split(maxSplits: 3, omittingEmptySubsequences: true, whereSeparator: { $0.isWhitespace })
            guard parts.count == 4,
                  let pid = Int32(parts[0]),
                  let ppid = Int32(parts[1]) else { continue }
            let info = TerminalProcessInfo(
                pid: pid,
                ppid: ppid,
                stat: String(parts[2]),
                command: String(parts[3])
            )
            all.append(info)
            childrenByParent[ppid, default: []].append(info)
        }
        guard !all.isEmpty else { return [] }

        var descendants: [TerminalProcessInfo] = []
        var queue: [Int32] = [rootPID]
        var visited: Set<Int32> = [rootPID]
        var head = 0
        while head < queue.count {
            let cur = queue[head]
            head += 1
            for child in childrenByParent[cur] ?? [] where !visited.contains(child.pid) {
                visited.insert(child.pid)
                descendants.append(child)
                queue.append(child.pid)
            }
        }
        return descendants
    }

    static func selfCheck(into ctx: TestContext) {
        let allConfigured = Set(SceneCatalog.officialProfileIDs + ["global", "com.mitchellh.ghostty"])

        // Scenario 1: 终端内运行 4 款 CLI Agent 自动命中对应场景并在退出后切回
        do {
            let pClaude = TerminalProcessInfo(pid: 201, ppid: 100, stat: "S+", command: "/usr/local/bin/claude --dangerously-skip-permissions")
            let pCodex  = TerminalProcessInfo(pid: 202, ppid: 100, stat: "S+", command: "node /opt/homebrew/bin/codex")
            let pAgy    = TerminalProcessInfo(pid: 203, ppid: 100, stat: "S+", command: "/Users/me/.local/bin/agy")
            let pPi     = TerminalProcessInfo(pid: 204, ppid: 100, stat: "S+", command: "bun /usr/local/bin/pi")
            let pZsh    = TerminalProcessInfo(pid: 205, ppid: 100, stat: "S+", command: "-zsh")

            let r1 = resolve(snapshot: SceneProbeSnapshot(bundleID: "com.mitchellh.ghostty", appName: "Ghostty", terminalProcesses: [pClaude]),
                             configuredProfiles: allConfigured)
            let r2 = resolve(snapshot: SceneProbeSnapshot(bundleID: "com.mitchellh.ghostty", appName: "Ghostty", terminalProcesses: [pCodex]),
                             configuredProfiles: allConfigured)
            let r3 = resolve(snapshot: SceneProbeSnapshot(bundleID: "com.mitchellh.ghostty", appName: "Ghostty", terminalProcesses: [pAgy]),
                             configuredProfiles: allConfigured)
            let r4 = resolve(snapshot: SceneProbeSnapshot(bundleID: "com.mitchellh.ghostty", appName: "Ghostty", terminalProcesses: [pPi]),
                             configuredProfiles: allConfigured)
            let rBackHost = resolve(snapshot: SceneProbeSnapshot(bundleID: "com.mitchellh.ghostty", appName: "Ghostty", terminalProcesses: [pZsh]),
                                    configuredProfiles: allConfigured)
            let rBackGlobal = resolve(snapshot: SceneProbeSnapshot(bundleID: "com.mitchellh.ghostty", appName: "Ghostty", terminalProcesses: [pZsh]),
                                      configuredProfiles: Set(SceneCatalog.officialProfileIDs + ["global"]))
            // 窗口标题兜底 + Claude Hooks 活跃加权
            let rTitle = resolve(snapshot: SceneProbeSnapshot(bundleID: "com.googlecode.iterm2", appName: "iTerm2", windowTitle: "codex - ~/repo"),
                                 configuredProfiles: allConfigured)
            let now = Date(timeIntervalSince1970: 1_000_000)
            let rHook = resolve(snapshot: SceneProbeSnapshot(bundleID: "com.mitchellh.ghostty", appName: "Ghostty", terminalProcesses: [pZsh]),
                                configuredProfiles: allConfigured,
                                recentClaudeHookAt: now.addingTimeInterval(-30),
                                now: now)
            // 已有显式前台 CLI (codex) 时，近期 Claude Hook 不得抢占 codex
            let rHookNoSteal = resolve(snapshot: SceneProbeSnapshot(bundleID: "com.mitchellh.ghostty", appName: "Ghostty", terminalProcesses: [pCodex]),
                                       configuredProfiles: allConfigured,
                                       recentClaudeHookAt: now.addingTimeInterval(-10),
                                       now: now)

            ctx.expect(r1.profileID == SceneCatalog.claudeCodeID && r1.displayName == "Claude Code"
                       && r2.profileID == SceneCatalog.codexCLIID && r2.displayName == "Codex CLI"
                       && r3.profileID == SceneCatalog.antigravityCLIID && r3.displayName == "Antigravity CLI"
                       && r4.profileID == SceneCatalog.piAgentID && r4.displayName == "Pi Coding Agent"
                       && rBackHost.profileID == "com.mitchellh.ghostty"
                       && rBackGlobal.profileID == "global"
                       && rTitle.profileID == SceneCatalog.codexCLIID
                       && rHook.profileID == SceneCatalog.claudeCodeID
                       && rHookNoSteal.profileID == SceneCatalog.codexCLIID,
                       "终端内运行 4 款 CLI Agent 自动命中对应场景并在退出后切回",
                       detail: "r1=\(r1.profileID) r2=\(r2.profileID) r3=\(r3.profileID) r4=\(r4.profileID) host=\(rBackHost.profileID) glob=\(rBackGlobal.profileID) title=\(rTitle.profileID) hook=\(rHook.profileID) noSteal=\(rHookNoSteal.profileID)")
        }

        // Scenario 2: 浏览器切换至 YouTube Music 标签自动生效，切离标签立即切回浏览器场景
        do {
            let rChrome1 = resolve(snapshot: SceneProbeSnapshot(bundleID: "com.google.Chrome", appName: "Google Chrome", windowTitle: "GitHub - Google Chrome"),
                                   configuredProfiles: allConfigured)
            let rYTM = resolve(snapshot: SceneProbeSnapshot(bundleID: "com.google.Chrome", appName: "Google Chrome", windowTitle: "Lo-Fi Radio - YouTube Music - Google Chrome"),
                               configuredProfiles: allConfigured)
            let rChrome2 = resolve(snapshot: SceneProbeSnapshot(bundleID: "com.google.Chrome", appName: "Google Chrome", windowTitle: "AgentController - Google Chrome"),
                                   configuredProfiles: allConfigured)
            let rPWA = resolve(snapshot: SceneProbeSnapshot(bundleID: "com.github.th-ch.youtube-music", appName: "YouTube Music"),
                               configuredProfiles: allConfigured)
            let rChromePWA = resolve(snapshot: SceneProbeSnapshot(bundleID: "com.google.Chrome.app.cinhimbnkkaeohfgghhklpknlkffjgod", appName: "YouTube Music"),
                                     configuredProfiles: allConfigured)
            ctx.expect(rChrome1.profileID == SceneCatalog.chromeID
                       && rYTM.profileID == SceneCatalog.youtubeMusicID && rYTM.displayName == "YouTube Music"
                       && rChrome2.profileID == SceneCatalog.chromeID
                       && rPWA.profileID == SceneCatalog.youtubeMusicID
                       && rChromePWA.profileID == SceneCatalog.youtubeMusicID,
                       "浏览器切换至 YouTube Music 标签自动生效，切离标签立即切回浏览器场景",
                       detail: "c1=\(rChrome1.profileID) ytm=\(rYTM.profileID) c2=\(rChrome2.profileID) pwa=\(rPWA.profileID) cpwa=\(rChromePWA.profileID)")
        }

        // Scenario 3: Antigravity 桌面端多 Bundle ID 别名统一命中同一场景
        do {
            let rAlias = resolve(snapshot: SceneProbeSnapshot(bundleID: "com.google.antigravity-ide", appName: "Antigravity"),
                                 configuredProfiles: allConfigured)
            ctx.expect(rAlias.profileID == SceneCatalog.antigravityID && rAlias.displayName == "Antigravity",
                       "Antigravity 桌面端多 Bundle ID 别名统一命中同一场景",
                       detail: "got=\(rAlias)")
        }

        // Scenario 4: 用户手动删除某官方场景后自动降级不空转 + parsePSOutput 提取终端后代树
        do {
            var withoutCodex = allConfigured
            withoutCodex.remove(SceneCatalog.codexCLIID)
            let pCodex = TerminalProcessInfo(pid: 202, ppid: 100, stat: "S+", command: "codex")
            let rFallbackHost = resolve(snapshot: SceneProbeSnapshot(bundleID: "com.mitchellh.ghostty", appName: "Ghostty", terminalProcesses: [pCodex]),
                                        configuredProfiles: withoutCodex)
            var withoutBoth = withoutCodex
            withoutBoth.remove("com.mitchellh.ghostty")
            let rFallbackGlobal = resolve(snapshot: SceneProbeSnapshot(bundleID: "com.mitchellh.ghostty", appName: "Ghostty", terminalProcesses: [pCodex]),
                                          configuredProfiles: withoutBoth)

            let samplePS = """
              100     1 S    /Applications/Ghostty.app/Contents/MacOS/ghostty
              150   100 Ss   /bin/zsh -l
              202   150 S+   node /opt/homebrew/bin/codex --model gpt-6
              300     1 S+   /usr/local/bin/claude
              203   150 S    sleep 60
            """
            let parsed = parsePSOutput(samplePS, rootPID: 100)
            let pids = Set(parsed.map(\.pid))
            let psOK = pids == [150, 202, 203] && !pids.contains(300)

            let pollOK = needsLivePolling(bundleID: "com.mitchellh.ghostty")
                && needsLivePolling(bundleID: "com.google.Chrome")
                && !needsLivePolling(bundleID: "com.spotify.client")
                && !needsLivePolling(bundleID: "com.apple.finder")

            ctx.expect(rFallbackHost.profileID == "com.mitchellh.ghostty"
                       && rFallbackGlobal.profileID == "global"
                       && psOK && pollOK,
                       "用户手动删除某官方场景后自动降级不空转",
                       detail: "host=\(rFallbackHost.profileID) glob=\(rFallbackGlobal.profileID) ps=\(pids) poll=\(pollOK)")
        }
    }
}

enum LiveSceneProber {
    /// 探测前台应用快照：仅终端/浏览器/WebApp 才查询 AX 窗口标题（0.2s 超时），仅终端才查后代进程树。
    static func probe(app: NSRunningApplication) -> SceneProbeSnapshot {
        let bid = app.bundleIdentifier
        let name = app.localizedName
        let pid = app.processIdentifier
        let needTitle = SceneMatcher.needsLivePolling(bundleID: bid)
            || (bid?.contains(".app.") == true)
            || (bid?.localizedCaseInsensitiveContains("webapp") == true)
        let title = needTitle ? focusedWindowTitle(pid: pid) : nil
        let procs = FocusInput.isTerminalApp(bid) ? terminalDescendants(rootPID: pid) : []
        return SceneProbeSnapshot(bundleID: bid, appName: name, windowTitle: title, terminalProcesses: procs)
    }

    private static func focusedWindowTitle(pid: pid_t) -> String? {
        let appEl = AXUIElementCreateApplication(pid)
        AXUIElementSetMessagingTimeout(appEl, 0.2)
        var winRef: CFTypeRef?
        guard AXUIElementCopyAttributeValue(appEl, kAXFocusedWindowAttribute as CFString, &winRef) == .success,
              let winRef else {
            return nil
        }
        let winEl = winRef as! AXUIElement
        AXUIElementSetMessagingTimeout(winEl, 0.2)
        var titleRef: CFTypeRef?
        guard AXUIElementCopyAttributeValue(winEl, kAXTitleAttribute as CFString, &titleRef) == .success,
              let title = titleRef as? String else {
            return nil
        }
        return title
    }

    private static func terminalDescendants(rootPID: Int32) -> [TerminalProcessInfo] {
        let p = Process()
        p.executableURL = URL(fileURLWithPath: "/bin/ps")
        p.arguments = ["-axo", "pid=,ppid=,stat=,command="]
        let pipe = Pipe()
        p.standardOutput = pipe
        p.standardError = FileHandle.nullDevice
        do {
            try p.run()
        } catch {
            return []
        }
        let done = DispatchSemaphore(value: 0)
        p.terminationHandler = { _ in done.signal() }
        let data = pipe.fileHandleForReading.readDataToEndOfFile()
        if done.wait(timeout: .now() + 0.4) == .timedOut {
            p.terminate()
            return []
        }
        guard p.terminationStatus == 0,
              let text = String(data: data, encoding: .utf8) else {
            return []
        }
        return SceneMatcher.parsePSOutput(text, rootPID: rootPID)
    }
}
