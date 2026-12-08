import Foundation
import AppKit

// MARK: - Spotify 可选后台定向控制（子项目 #4：仅运行态执行、不抢焦点、1s 硬超时、无权限静默降级）

enum SpotifyCommand: String, CaseIterable, Sendable {
    case playPause  = "spotify_play_pause"
    case next       = "spotify_next"
    case previous   = "spotify_prev"
    case volumeUp   = "spotify_volume_up"
    case volumeDown = "spotify_volume_down"

    var displayName: String {
        switch self {
        case .playPause:  return "Spotify 播停（后台）"
        case .next:       return "Spotify 下一首（后台）"
        case .previous:   return "Spotify 上一首（后台）"
        case .volumeUp:   return "Spotify 音量 ＋（后台）"
        case .volumeDown: return "Spotify 音量 －（后台）"
        }
    }
}

enum SpotifyControl {

    static let bundleID = "com.spotify.client"
    /// 专用后台串行队列 + 折叠状态：连续按键期间最多保留 1 个待执行最新命令，防 Spotify 卡顿时队列积压。
    private static let queue = DispatchQueue(label: "com.agentcontroller.spotify", qos: .utility)
    private static let pendingLock = NSLock()
    private static var isDraining = false
    private static var pendingRequest: (command: SpotifyCommand, onLog: (@Sendable (String) -> Void)?)?

    static func script(for command: SpotifyCommand) -> String {
        switch command {
        case .playPause:
            return "if application \"Spotify\" is running then tell application \"Spotify\" to playpause"
        case .next:
            return "if application \"Spotify\" is running then tell application \"Spotify\" to next track"
        case .previous:
            return "if application \"Spotify\" is running then tell application \"Spotify\" to previous track"
        case .volumeUp:
            return """
            if application "Spotify" is running then
                tell application "Spotify"
                    set v to (sound volume) + 10
                    if v > 100 then set v to 100
                    set sound volume to v
                end tell
            end if
            """
        case .volumeDown:
            return """
            if application "Spotify" is running then
                tell application "Spotify"
                    set v to (sound volume) - 10
                    if v < 0 then set v to 0
                    set sound volume to v
                end tell
            end if
            """
        }
    }

    static func isSpotifyRunning() -> Bool {
        !NSRunningApplication.runningApplications(withBundleIdentifier: bundleID).isEmpty
    }

    @discardableResult
    static func execute(_ command: SpotifyCommand,
                        isRunning: () -> Bool = isSpotifyRunning,
                        runner: (String) -> Int32 = { runAppleScript($0, timeoutSeconds: 1.0) },
                        onLog: ((String) -> Void)? = nil) -> Bool {
        guard isRunning() else {
            onLog?("Spotify 未运行，已跳过后台定向控制: \(command.rawValue)")
            return false
        }
        let status = runner(script(for: command))
        if status != 0 {
            onLog?("Spotify 后台控制已降级跳过 (code=\(status)): \(command.rawValue)")
            return false
        }
        return true
    }

    static func dispatch(_ command: SpotifyCommand, onLog: (@Sendable (String) -> Void)? = nil) {
        let shouldStart: Bool = pendingLock.withLock {
            pendingRequest = (command, onLog)
            if isDraining { return false }
            isDraining = true
            return true
        }
        guard shouldStart else { return }
        queue.async {
            while true {
                let next: (command: SpotifyCommand, onLog: (@Sendable (String) -> Void)?)? = pendingLock.withLock {
                    if let req = pendingRequest {
                        pendingRequest = nil
                        return req
                    }
                    isDraining = false
                    return nil
                }
                guard let next else { break }
                _ = execute(next.command, onLog: next.onLog)
            }
        }
    }

    /// 供超时降级测试与生产共用的有界子进程执行器：超时强杀子进程，绝不挂死队列。
    static func runProcess(executable: String, arguments: [String], timeoutSeconds: TimeInterval) -> Int32 {
        let p = Process()
        p.executableURL = URL(fileURLWithPath: executable)
        p.arguments = arguments
        p.standardInput = FileHandle.nullDevice
        p.standardOutput = FileHandle.nullDevice
        p.standardError = FileHandle.nullDevice
        let done = DispatchSemaphore(value: 0)
        p.terminationHandler = { _ in done.signal() }
        do {
            try p.run()
        } catch {
            return -1
        }
        let budget = max(0.05, timeoutSeconds)
        if done.wait(timeout: .now() + budget) == .timedOut {
            let pid = p.processIdentifier
            p.terminate()
            if done.wait(timeout: .now() + 0.15) == .timedOut, p.isRunning, pid > 0 {
                kill(pid, SIGKILL)
                _ = done.wait(timeout: .now() + 0.15)
            }
            return -1
        }
        return p.terminationStatus
    }

    static func runAppleScript(_ script: String, timeoutSeconds: TimeInterval = 1.0) -> Int32 {
        runProcess(executable: "/usr/bin/osascript", arguments: ["-e", script], timeoutSeconds: timeoutSeconds)
    }

    static func selfCheck(into ctx: TestContext) {
        // Scenario 1: Spotify 未运行时触发后台定向动作不误启动应用
        do {
            var calls = 0
            var logs: [String] = []
            let ok = execute(.playPause,
                             isRunning: { false },
                             runner: { _ in calls += 1; return 0 },
                             onLog: { logs.append($0) })
            let noActivate = SpotifyCommand.allCases.allSatisfy { cmd in
                let s = script(for: cmd).lowercased()
                return !s.contains("activate") && s.contains("spotify")
            }
            ctx.expect(!ok && calls == 0 && noActivate,
                       "Spotify 未运行时触发后台定向动作不误启动应用",
                       detail: "ok=\(ok) calls=\(calls) noActivate=\(noActivate)")
        }

        // Scenario 2: Spotify 后台定向动作执行失败或超时不阻塞主线程
        do {
            var logs: [String] = []
            let denied = execute(.next,
                                 isRunning: { true },
                                 runner: { _ in 1 },
                                 onLog: { logs.append($0) })
            let t0 = DispatchTime.now().uptimeNanoseconds
            let timeoutCode = runProcess(executable: "/bin/sleep", arguments: ["5"], timeoutSeconds: 0.15)
            let elapsedMs = Int((DispatchTime.now().uptimeNanoseconds - t0) / 1_000_000)
            let zeroEmoji = SpotifyCommand.allCases.allSatisfy { !SecureInputTips.containsEmoji($0.displayName) }
            ctx.expect(!denied && !logs.isEmpty && timeoutCode != 0 && elapsedMs < 1500 && zeroEmoji,
                       "Spotify 后台定向动作执行失败或超时不阻塞主线程",
                       detail: "denied=\(denied) logs=\(logs) timeoutCode=\(timeoutCode) elapsedMs=\(elapsedMs) zeroEmoji=\(zeroEmoji)")
        }
    }
}
