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
    /// nil 表示终端 ps 探测失败（超时或退出码非 0）；[] 表示 ps 明确成功且无后代进程。
    let terminalProcesses: [TerminalProcessInfo]?
    /// 浏览器/WebApp AX 窗口标题探测是否成功（false 计入轮询失败防抖）。
    let windowTitleProbeSucceeded: Bool

    init(bundleID: String?,
         appName: String? = nil,
         windowTitle: String? = nil,
         terminalProcesses: [TerminalProcessInfo]? = [],
         windowTitleProbeSucceeded: Bool = true) {
        self.bundleID = bundleID
        self.appName = appName
        self.windowTitle = windowTitle
        self.terminalProcesses = terminalProcesses
        self.windowTitleProbeSucceeded = windowTitleProbeSucceeded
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

    static func isWebAppBundle(_ bundleID: String?) -> Bool {
        guard let bundleID else { return false }
        return bundleID.contains(".app.") || bundleID.localizedCaseInsensitiveContains("webapp")
    }

    static func needsLivePolling(bundleID: String?) -> Bool {
        FocusInput.isTerminalApp(bundleID) || isBrowserApp(bundleID)
    }

    /// 终端、浏览器及 WebApp 均需异步探测窗口标题（仅终端/浏览器需要持续 500ms 轻轮询）。
    static func needsAsyncProbe(bundleID: String?) -> Bool {
        needsLivePolling(bundleID: bundleID) || isWebAppBundle(bundleID)
    }

    static func resolve(snapshot: SceneProbeSnapshot,
                        configuredProfiles: Set<String>,
                        recentClaudeHookAt: Date? = nil,
                        recentClaudeHookBundleID: String? = nil,
                        now: Date = Date()) -> ResolvedScene {
        let bundleID = snapshot.bundleID
        let matchedComposite = detectCompositeScene(snapshot: snapshot,
                                                    recentClaudeHookAt: recentClaudeHookAt,
                                                    recentClaudeHookBundleID: recentClaudeHookBundleID,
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
                                             recentClaudeHookBundleID: String?,
                                             now: Date) -> String? {
        let bundleID = snapshot.bundleID
        let lowerTitle = snapshot.windowTitle?.lowercased() ?? ""
        let lowerApp = snapshot.appName?.lowercased() ?? ""

        // 1) 终端宿主：识别 4 款 CLI Agent
        if FocusInput.isTerminalApp(bundleID) {
            let fgMatches = detectAgentsFromProcesses((snapshot.terminalProcesses ?? []).filter(\.isForegroundProcessGroup))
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
            let hookMatchesTerminal = recentClaudeHookBundleID == nil || recentClaudeHookBundleID == bundleID
            if hookMatchesTerminal,
               let hookAt = recentClaudeHookAt,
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
        if isWebAppBundle(bundleID) && (lowerApp.contains("youtube music") || lowerTitle.contains("youtube music")) {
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

    private static let scriptInterpreters: Set<String> = [
        "node", "nodejs", "bun", "deno", "python", "python3",
    ]
    private static let packageRunners: Set<String> = [
        "npx", "uvx",
    ]
    private static let subcommandRunners: Set<String> = [
        "pnpm", "yarn", "bun",
    ]
    private static let runnerSubcommands: Set<String> = [
        "exec", "dlx", "x",
    ]

    /// 从完整命令行识别 CLI Agent 可执行名（精确拆解入口命令，避免把 `python3 calc.py pi` / `yarn test claude` 误判）。
    static func matchAgentCommand(_ commandLine: String) -> String? {
        let tokens = commandLine.split(whereSeparator: { $0.isWhitespace }).map(String.init)
        return matchAgentTokens(tokens, depth: 0)
    }

    private static func matchAgentTokens(_ tokens: [String], depth: Int) -> String? {
        guard depth <= 2, let first = tokens.first else { return nil }
        let execName = normalizedCommandToken(first)
        guard !execName.isEmpty else { return nil }
        if let hit = sceneIDForCommandToken(execName) { return hit }

        let rest = Array(tokens.dropFirst())
        if execName == "env" {
            // 跳过选项与 KEY=VALUE 环境变量，仅将首个实际命令交给下层解析。
            var idx = 0
            while idx < rest.count {
                let tok = rest[idx]
                if tok.hasPrefix("-") || (tok.contains("=") && !tok.hasPrefix("/")) {
                    idx += 1
                    continue
                }
                return matchAgentTokens(Array(rest[idx...]), depth: depth + 1)
            }
            return nil
        }

        if packageRunners.contains(execName) {
            if let pkg = firstNonFlagToken(in: rest) {
                return sceneIDForCommandToken(normalizedCommandToken(pkg))
            }
            return nil
        }

        if subcommandRunners.contains(execName), let firstArg = firstNonFlagToken(in: rest) {
            let normArg = normalizedCommandToken(firstArg)
            if runnerSubcommands.contains(normArg),
               let subIdx = rest.firstIndex(of: firstArg),
               let target = firstNonFlagToken(in: Array(rest[(subIdx + 1)...])) {
                return sceneIDForCommandToken(normalizedCommandToken(target))
            }
            if scriptInterpreters.contains(execName) {
                return sceneIDForCommandToken(normArg)
            }
            return nil
        }

        if scriptInterpreters.contains(execName) {
            if let entry = firstNonFlagToken(in: rest) {
                return sceneIDForCommandToken(normalizedCommandToken(entry))
            }
        }
        return nil
    }

    private static func firstNonFlagToken(in tokens: [String]) -> String? {
        for tok in tokens where !tok.hasPrefix("-") {
            return tok
        }
        return nil
    }

    private static func normalizedCommandToken(_ raw: String) -> String {
        var token = raw.trimmingCharacters(in: CharacterSet(charactersIn: "\"'"))
        if token.hasPrefix("-") { token.removeFirst() }
        guard !token.isEmpty else { return "" }
        // 处理 @openai/codex@latest 等 scoped 包名与版本后缀
        if token.hasPrefix("@"), let slash = token.lastIndex(of: "/") {
            let pkgPart = String(token[token.index(after: slash)...]).lowercased()
            return stripVersionSuffix(pkgPart)
        }
        let base = URL(fileURLWithPath: token).lastPathComponent.lowercased()
        return stripVersionSuffix(base)
    }

    private static func stripVersionSuffix(_ token: String) -> String {
        if let at = token.firstIndex(of: "@"), at > token.startIndex {
            return String(token[..<at])
        }
        return token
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
            childrenByParent[ppid, default: []].append(info)
        }
        guard !childrenByParent.isEmpty else { return [] }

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
                                      configuredProfiles: Set(SceneCatalog.officialProfileIDs.filter { $0 != SceneCatalog.ghosttyID } + ["global"]))
            // cmux / iTerm2 宿主终端：运行 CLI Agent 命中对应场景，退回空闲 shell 命中终端专属场景
            let rCmuxClaude = resolve(snapshot: SceneProbeSnapshot(bundleID: SceneCatalog.cmuxID, appName: "cmux", terminalProcesses: [pClaude]),
                                      configuredProfiles: allConfigured)
            let rCmuxIdle = resolve(snapshot: SceneProbeSnapshot(bundleID: SceneCatalog.cmuxID, appName: "cmux", terminalProcesses: [pZsh]),
                                    configuredProfiles: allConfigured)
            let rITermIdle = resolve(snapshot: SceneProbeSnapshot(bundleID: SceneCatalog.iTerm2ID, appName: "iTerm2", terminalProcesses: [pZsh]),
                                     configuredProfiles: allConfigured)
            let cmuxPollOK = needsLivePolling(bundleID: SceneCatalog.cmuxID)
                && needsLivePolling(bundleID: SceneCatalog.iTerm2ID)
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
                       && rCmuxClaude.profileID == SceneCatalog.claudeCodeID
                       && rCmuxIdle.profileID == SceneCatalog.cmuxID && rCmuxIdle.displayName == "cmux"
                       && rITermIdle.profileID == SceneCatalog.iTerm2ID && rITermIdle.displayName == "iTerm2"
                       && cmuxPollOK
                       && rTitle.profileID == SceneCatalog.codexCLIID
                       && rHook.profileID == SceneCatalog.claudeCodeID
                       && rHookNoSteal.profileID == SceneCatalog.codexCLIID,
                       "终端内运行 4 款 CLI Agent 自动命中对应场景并在退出后切回",
                       detail: "r1=\(r1.profileID) r2=\(r2.profileID) r3=\(r3.profileID) r4=\(r4.profileID) host=\(rBackHost.profileID) glob=\(rBackGlobal.profileID) cmux=\(rCmuxClaude.profileID)/\(rCmuxIdle.profileID) iterm=\(rITermIdle.profileID) title=\(rTitle.profileID) hook=\(rHook.profileID) noSteal=\(rHookNoSteal.profileID)")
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

        // Scenario 5: 负例边界、多标签标题消歧、Hook 过期/跨终端隔离与探测超时/非 UTF-8 容错
        do {
            let fpOK = matchAgentCommand("python3 calc.py pi") == nil
                && matchAgentCommand("yarn test claude") == nil
                && matchAgentCommand("pip install codex") == nil
                && matchAgentCommand("npx -y @openai/codex@latest") == SceneCatalog.codexCLIID
                && matchAgentCommand("env NODE_ENV=prod node /opt/homebrew/bin/claude") == SceneCatalog.claudeCodeID
                && matchAgentCommand("pnpm dlx @anthropic-ai/claude-code") == SceneCatalog.claudeCodeID
                && matchAgentCommand("\"\"") == nil

            // 非前台进程组（无 +）不触发场景；api/pip 窗口标题不误触发 pi
            let bgClaude = TerminalProcessInfo(pid: 210, ppid: 100, stat: "S", command: "claude")
            let rBg = resolve(snapshot: SceneProbeSnapshot(bundleID: "com.mitchellh.ghostty", appName: "Ghostty", windowTitle: "api - pip install", terminalProcesses: [bgClaude]),
                              configuredProfiles: allConfigured)

            // 多标签并存 claude 与 codex，聚焦窗口标题为 claude code 时消歧为 claude_code
            let fgClaude = TerminalProcessInfo(pid: 211, ppid: 100, stat: "S+", command: "claude")
            let fgCodex = TerminalProcessInfo(pid: 299, ppid: 100, stat: "S+", command: "codex")
            let rMultiTab = resolve(snapshot: SceneProbeSnapshot(bundleID: "com.mitchellh.ghostty", appName: "Ghostty", windowTitle: "Claude Code - ~/repo", terminalProcesses: [fgClaude, fgCodex]),
                                    configuredProfiles: allConfigured)

            // 过期/未来 Hook 不生效；Ghostty 的 Hook 不得劫持 iTerm2
            let now = Date(timeIntervalSince1970: 1_500_000)
            let pZsh = TerminalProcessInfo(pid: 212, ppid: 100, stat: "S+", command: "-zsh")
            let rExpired = resolve(snapshot: SceneProbeSnapshot(bundleID: "com.mitchellh.ghostty", appName: "Ghostty", terminalProcesses: [pZsh]),
                                   configuredProfiles: allConfigured,
                                   recentClaudeHookAt: now.addingTimeInterval(-121),
                                   recentClaudeHookBundleID: "com.mitchellh.ghostty",
                                   now: now)
            let rFuture = resolve(snapshot: SceneProbeSnapshot(bundleID: "com.mitchellh.ghostty", appName: "Ghostty", terminalProcesses: [pZsh]),
                                  configuredProfiles: allConfigured,
                                  recentClaudeHookAt: now.addingTimeInterval(5),
                                  recentClaudeHookBundleID: "com.mitchellh.ghostty",
                                  now: now)
            let rCrossTerm = resolve(snapshot: SceneProbeSnapshot(bundleID: "com.googlecode.iterm2", appName: "iTerm2", terminalProcesses: [pZsh]),
                                     configuredProfiles: allConfigured,
                                     recentClaudeHookAt: now.addingTimeInterval(-10),
                                     recentClaudeHookBundleID: "com.mitchellh.ghostty",
                                     now: now)

            // WebApp 需单次异步标题探测，但不开 500ms 持续轮询
            let webProbeOK = needsAsyncProbe(bundleID: "com.google.Chrome.app.cinhimbnkkaeohfgghhklpknlkffjgod")
                && !needsLivePolling(bundleID: "com.google.Chrome.app.cinhimbnkkaeohfgghhklpknlkffjgod")

            // LiveSceneProber 子进程硬超时 + 非 UTF-8 字节容错
            let t0 = DispatchTime.now().uptimeNanoseconds
            let timeoutData = LiveSceneProber.runProcessCapture(executable: "/bin/sleep", arguments: ["5"], timeoutSeconds: 0.15)
            let elapsedMs = Int((DispatchTime.now().uptimeNanoseconds - t0) / 1_000_000)
            let mixedBytes = Data("  100 1 S ghostty\n  202 100 S+ codex\n  300 1 S bad-".utf8) + Data([0xFF, 0xFE]) + Data("\n".utf8)
            let decodedText = String(decoding: mixedBytes, as: UTF8.self)
            let nonUTF8Parsed = parsePSOutput(decodedText, rootPID: 100)
            let proberOK = timeoutData == nil && elapsedMs < 1500 && nonUTF8Parsed.contains(where: { $0.pid == 202 })

            ctx.expect(fpOK
                       && rBg.profileID == "com.mitchellh.ghostty"
                       && rMultiTab.profileID == SceneCatalog.claudeCodeID
                       && rExpired.profileID == "com.mitchellh.ghostty"
                       && rFuture.profileID == "com.mitchellh.ghostty"
                       && rCrossTerm.profileID == SceneCatalog.iTerm2ID
                       && webProbeOK
                       && proberOK,
                       "复合场景负例边界、多标签消歧、Hook 跨终端隔离与探测硬超时容错",
                       detail: "fp=\(fpOK) bg=\(rBg.profileID) multi=\(rMultiTab.profileID) exp=\(rExpired.profileID) fut=\(rFuture.profileID) cross=\(rCrossTerm.profileID) web=\(webProbeOK) prober=\(proberOK)(ms=\(elapsedMs))")
        }
    }
}

enum LiveSceneProber {
    /// 探测前台应用快照：仅终端/浏览器/WebApp 才查询 AX 窗口标题（0.2s 超时），仅终端才查后代进程树。
    static func probe(app: NSRunningApplication) -> SceneProbeSnapshot {
        let bid = app.bundleIdentifier
        let name = app.localizedName
        let pid = app.processIdentifier
        let (title, titleOK): (String?, Bool) = SceneMatcher.needsAsyncProbe(bundleID: bid)
            ? focusedWindowTitle(pid: pid)
            : (nil, true)
        let procs: [TerminalProcessInfo]? = FocusInput.isTerminalApp(bid)
            ? terminalDescendants(rootPID: pid)
            : []
        return SceneProbeSnapshot(bundleID: bid,
                                  appName: name,
                                  windowTitle: title,
                                  terminalProcesses: procs,
                                  windowTitleProbeSucceeded: titleOK)
    }

    private static func focusedWindowTitle(pid: pid_t) -> (title: String?, succeeded: Bool) {
        let appEl = AXUIElementCreateApplication(pid)
        AXUIElementSetMessagingTimeout(appEl, 0.2)
        var winRef: CFTypeRef?
        guard AXUIElementCopyAttributeValue(appEl, kAXFocusedWindowAttribute as CFString, &winRef) == .success,
              let winRef,
              CFGetTypeID(winRef) == AXUIElementGetTypeID() else {
            return (nil, false)
        }
        let winEl = unsafeBitCast(winRef, to: AXUIElement.self)
        AXUIElementSetMessagingTimeout(winEl, 0.2)
        var titleRef: CFTypeRef?
        guard AXUIElementCopyAttributeValue(winEl, kAXTitleAttribute as CFString, &titleRef) == .success,
              let title = titleRef as? String else {
            return (nil, false)
        }
        return (title, true)
    }

    /// 有界超时抓取子进程 stdout：异步消费管道防死锁，超时先 SIGTERM 再 SIGKILL，绝不挂死 probeQueue。
    /// 管道读取超过 150ms 超时或进程非 0 退出一律返回 nil（探测失败），仅退出码为 0 且读完 EOF 才返回 Data。
    static func runProcessCapture(executable: String, arguments: [String], timeoutSeconds: TimeInterval) -> Data? {
        let p = Process()
        p.executableURL = URL(fileURLWithPath: executable)
        p.arguments = arguments
        p.standardInput = FileHandle.nullDevice
        let pipe = Pipe()
        p.standardOutput = pipe
        p.standardError = FileHandle.nullDevice

        let procDone = DispatchSemaphore(value: 0)
        p.terminationHandler = { _ in procDone.signal() }
        do {
            try p.run()
        } catch {
            return nil
        }

        let readLock = NSLock()
        var captured = Data()
        let readDone = DispatchSemaphore(value: 0)
        let readerHandle = pipe.fileHandleForReading
        DispatchQueue.global(qos: .utility).async {
            let chunk = readerHandle.readDataToEndOfFile()
            readLock.withLock { captured = chunk }
            readDone.signal()
        }

        let budget = max(0.05, timeoutSeconds)
        if procDone.wait(timeout: .now() + budget) == .timedOut {
            let pid = p.processIdentifier
            p.terminate()
            if procDone.wait(timeout: .now() + 0.15) == .timedOut, p.isRunning, pid > 0 {
                kill(pid, SIGKILL)
                _ = procDone.wait(timeout: .now() + 0.15)
            }
            return nil
        }
        guard readDone.wait(timeout: .now() + 0.15) == .success else { return nil }
        guard p.terminationStatus == 0 else { return nil }
        return readLock.withLock { captured }
    }

    private static func terminalDescendants(rootPID: Int32) -> [TerminalProcessInfo]? {
        guard let data = runProcessCapture(executable: "/bin/ps",
                                           arguments: ["-axo", "pid=,ppid=,stat=,command="],
                                           timeoutSeconds: 0.4) else {
            return nil
        }
        // 整机进程命令行可能含非 UTF-8 字节：有损解码保证目标终端进程树仍可正常解析。
        let text = String(decoding: data, as: UTF8.self)
        return SceneMatcher.parsePSOutput(text, rootPID: rootPID)
    }
}
