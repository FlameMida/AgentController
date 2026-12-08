import Foundation
import CryptoKit

// MARK: - BlackHole 2ch 锁定清单与语义版本

struct BlackHoleManifest: Codable, Equatable, Sendable {
    let version: String
    let pkgFilename: String
    let sha256: String
    let downloadURL: String
    let upstreamRepo: String
    let packageID: String
    let driverBundleID: String
    let deviceUID: String
    let expectedDeveloperTeamID: String
    let expectedSignerPrefix: String
}

struct SemVer: Comparable, Equatable, Sendable {
    let major: Int
    let minor: Int
    let patch: Int

    init?(_ raw: String) {
        let cleaned = raw.trimmingCharacters(in: .whitespacesAndNewlines)
            .drop { $0 == "v" || $0 == "V" }
        guard !cleaned.isEmpty else { return nil }
        let parts = cleaned.split(separator: ".", omittingEmptySubsequences: false)
        guard !parts.isEmpty, parts.count <= 3 else { return nil }
        var nums: [Int] = []
        for p in parts {
            let digits = p.prefix { $0.isNumber }
            guard !digits.isEmpty, let v = Int(digits) else { return nil }
            nums.append(v)
        }
        while nums.count < 3 { nums.append(0) }
        self.major = nums[0]
        self.minor = nums[1]
        self.patch = nums[2]
    }

    static func < (lhs: SemVer, rhs: SemVer) -> Bool {
        if lhs.major != rhs.major { return lhs.major < rhs.major }
        if lhs.minor != rhs.minor { return lhs.minor < rhs.minor }
        return lhs.patch < rhs.patch
    }
}

enum BlackHoleStatus: Equatable, Sendable {
    case ready(installedVersion: String, bundledVersion: String)
    case updateAvailable(installedVersion: String, bundledVersion: String)
    case needsReload(installedVersion: String, bundledVersion: String)
    case notInstalled(bundledVersion: String)

    var isReady: Bool {
        if case .ready = self { return true }
        return false
    }

    var bundledVersion: String {
        switch self {
        case .ready(_, let b), .updateAvailable(_, let b), .needsReload(_, let b), .notInstalled(let b):
            return b
        }
    }

    var installedVersion: String? {
        switch self {
        case .ready(let i, _), .updateAvailable(let i, _), .needsReload(let i, _):
            return i
        case .notInstalled:
            return nil
        }
    }
}

enum BlackHoleVerificationError: Error, Equatable, LocalizedError {
    case missingManifest
    case missingPackage
    case sha256Mismatch(expected: String, actual: String)
    case invalidSignature(String)

    var errorDescription: String? {
        switch self {
        case .missingManifest:
            return "未找到内置 BlackHole 锁定清单 (blackhole.json)"
        case .missingPackage:
            return "未找到内置 BlackHole 2ch 安装包"
        case .sha256Mismatch:
            return "内置安装包 SHA-256 校验失败，已中止安装"
        case .invalidSignature(let detail):
            return "内置安装包未通过 Apple Developer ID 签名校验：\(detail)"
        }
    }
}

enum BlackHoleInstallResult: Equatable, Sendable {
    case installed(version: String)
    case reloaded(version: String)
    case cancelled
    case verificationFailed(String)
    case failed(String)
}

enum BlackHoleUpstreamStatus: Equatable, Sendable {
    case idle
    case checking
    case upToDate(bundledVersion: String)
    case upstreamNewer(latestVersion: String, bundledVersion: String, releaseURL: URL)
    case failed(String)
}

// MARK: - BlackHoleManager

enum BlackHoleManager {
    static let fallbackBundledVersion = "0.7.1"
    static let upstreamReleasesAPI = "https://api.github.com/repos/ExistentialAudio/BlackHole/releases/latest"
    static let fallbackHomepageURL = URL(string: "https://existential.audio/blackhole/")!

    private static let requiredDistributionStatus =
        "Status: signed by a developer certificate issued by Apple for distribution"

    static func loadBundledManifest() -> BlackHoleManifest? {
        guard let url = RemoteAssetBundle.audioDriverManifestURL(),
              let data = try? Data(contentsOf: url) else { return nil }
        return try? JSONDecoder().decode(BlackHoleManifest.self, from: data)
    }

    static func installedDriverVersion(driverPath: String = EnvironmentCheck.blackHoleDriverPath) -> String? {
        let plistURL = URL(fileURLWithPath: driverPath).appendingPathComponent("Contents/Info.plist")
        guard let data = try? Data(contentsOf: plistURL),
              let raw = try? PropertyListSerialization.propertyList(from: data, format: nil) as? [String: Any],
              let version = raw["CFBundleShortVersionString"] as? String,
              !version.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            return nil
        }
        return version.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    /// 综合检查磁盘驱动、语义版本与 CoreAudio `BlackHole2ch_UID` 双向流就绪态。
    static func inspect(driverExists: Bool? = nil,
                        installedVersion: String? = nil,
                        uidReady: Bool? = nil,
                        bundledVersion: String? = nil) -> BlackHoleStatus {
        let manifest = loadBundledManifest()
        let bundled = bundledVersion ?? manifest?.version ?? fallbackBundledVersion
        let exists = driverExists ?? FileManager.default.fileExists(atPath: EnvironmentCheck.blackHoleDriverPath)
        guard exists else {
            return .notInstalled(bundledVersion: bundled)
        }
        let installed = installedVersion ?? installedDriverVersion() ?? "0.0.0"
        if let cur = SemVer(installed), let target = SemVer(bundled), cur < target {
            return .updateAvailable(installedVersion: installed, bundledVersion: bundled)
        }
        let uid = manifest?.deviceUID ?? CoreAudioDevices.blackHole2chUID
        let ready = uidReady ?? CoreAudioDevices.hasDevice(uid: uid, requireInput: true, requireOutput: true)
        if !ready {
            return .needsReload(installedVersion: installed, bundledVersion: bundled)
        }
        return .ready(installedVersion: installed, bundledVersion: bundled)
    }

    /// 本地双验签：先核对 SHA-256，再经 `pkgutil --check-signature` 验证 Apple Developer ID Installer。
    static func verifyBundledPackage(
        pkgURL: URL? = nil,
        manifest: BlackHoleManifest? = nil,
        checkSignature: ((URL) -> (ok: Bool, output: String))? = nil
    ) -> Result<URL, BlackHoleVerificationError> {
        guard let resolvedManifest = manifest ?? loadBundledManifest() else {
            return .failure(.missingManifest)
        }
        guard let resolvedPkg = pkgURL ?? RemoteAssetBundle.blackHolePkgURL(fileName: resolvedManifest.pkgFilename),
              let data = try? Data(contentsOf: resolvedPkg),
              !data.isEmpty else {
            return .failure(.missingPackage)
        }
        let actualSha = SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined()
        if actualSha.lowercased() != resolvedManifest.sha256.lowercased() {
            return .failure(.sha256Mismatch(expected: resolvedManifest.sha256, actual: actualSha))
        }

        let sigChecker = checkSignature ?? { url in
            let res = runProcess(executable: "/usr/sbin/pkgutil", arguments: ["--check-signature", url.path])
            return (res.ok, res.output)
        }
        let sig = sigChecker(resolvedPkg)
        guard sig.ok else {
            return .failure(.invalidSignature("pkgutil 执行失败"))
        }
        guard sig.output.contains(requiredDistributionStatus) else {
            return .failure(.invalidSignature("非 Apple 分发签名证书"))
        }
        guard sig.output.contains(resolvedManifest.expectedSignerPrefix) else {
            return .failure(.invalidSignature("签名主体不匹配 \(resolvedManifest.expectedDeveloperTeamID)"))
        }
        return .success(resolvedPkg)
    }

    /// POSIX 单引号安全转义（杜绝路径中含空格/引号/元字符导致 shell 注入）。
    static func shellSingleQuoted(_ text: String) -> String {
        "'" + text.replacingOccurrences(of: "'", with: "'\\''") + "'"
    }

    /// AppleScript 字符串字面量转义。
    static func appleScriptQuoted(_ text: String) -> String {
        text.replacingOccurrences(of: "\\", with: "\\\\")
            .replacingOccurrences(of: "\"", with: "\\\"")
    }

    static func buildPrivilegedInstallCommand(pkgPath: String) -> String {
        let quoted = shellSingleQuoted(pkgPath)
        return "/usr/sbin/installer -pkg \(quoted) -target / && "
            + "(/bin/launchctl kickstart -kp system/com.apple.audio.coreaudiod >/dev/null 2>&1 "
            + "|| /usr/bin/killall -9 coreaudiod >/dev/null 2>&1 || true)"
    }

    static func buildPrivilegedReloadCommand() -> String {
        "/bin/launchctl kickstart -kp system/com.apple.audio.coreaudiod >/dev/null 2>&1 "
            + "|| /usr/bin/killall -9 coreaudiod >/dev/null 2>&1 || true"
    }

    /// 同步执行内置安装（供后台队列与离线自测调用）。未过双验签绝不触发提权弹窗。
    static func runInstallBundledSync(
        pkgURL: URL? = nil,
        manifest: BlackHoleManifest? = nil,
        checkSignature: ((URL) -> (ok: Bool, output: String))? = nil,
        runAdminScript: ((String) -> (status: Int32, stderr: String))? = nil,
        waitForUID: (() -> Bool)? = nil
    ) -> BlackHoleInstallResult {
        let resolvedManifest = manifest ?? loadBundledManifest()
        switch verifyBundledPackage(pkgURL: pkgURL, manifest: resolvedManifest, checkSignature: checkSignature) {
        case .failure(let err):
            return .verificationFailed(err.localizedDescription)
        case .success(let verifiedPkg):
            let version = resolvedManifest?.version ?? fallbackBundledVersion
            let uid = resolvedManifest?.deviceUID ?? CoreAudioDevices.blackHole2chUID
            let shellCmd = buildPrivilegedInstallCommand(pkgPath: verifiedPkg.path)
            let runner = runAdminScript ?? { cmd in
                runAdminShellScript(cmd, prompt: "AgentController 需要管理员权限以安装官方原签 BlackHole 2ch v\(version) 并重载音频服务")
            }
            let execResult = runner(shellCmd)
            if execResult.status != 0 {
                if isUserCancelled(stderr: execResult.stderr) {
                    return .cancelled
                }
                let detail = execResult.stderr.trimmingCharacters(in: .whitespacesAndNewlines)
                return .failed(detail.isEmpty ? "安装失败（退出码 \(execResult.status)）" : detail)
            }
            let uidReady = waitForUID ?? { pollCoreAudioUID(uid, timeoutSeconds: 6.0) }
            if uidReady() {
                return .installed(version: version)
            }
            return .failed("安装包已执行，但系统尚未加载 \(uid)，请点击「重载音频服务」或重启 Mac")
        }
    }

    static func installBundled(completion: @escaping @Sendable (BlackHoleInstallResult) -> Void) {
        DispatchQueue.global(qos: .userInitiated).async {
            let result = runInstallBundledSync()
            DispatchQueue.main.async { completion(result) }
        }
    }

    static func reloadCoreAudio(completion: @escaping @Sendable (BlackHoleInstallResult) -> Void) {
        DispatchQueue.global(qos: .userInitiated).async {
            let manifest = loadBundledManifest()
            let uid = manifest?.deviceUID ?? CoreAudioDevices.blackHole2chUID
            let version = installedDriverVersion() ?? manifest?.version ?? fallbackBundledVersion
            let execResult = runAdminShellScript(
                buildPrivilegedReloadCommand(),
                prompt: "AgentController 需要管理员权限以重载音频服务 (coreaudiod) 加载 BlackHole 2ch"
            )
            let result: BlackHoleInstallResult
            if execResult.status != 0 {
                if isUserCancelled(stderr: execResult.stderr) {
                    result = .cancelled
                } else {
                    let detail = execResult.stderr.trimmingCharacters(in: .whitespacesAndNewlines)
                    result = .failed(detail.isEmpty ? "重载音频服务失败" : detail)
                }
            } else if pollCoreAudioUID(uid, timeoutSeconds: 6.0) {
                result = .reloaded(version: version)
            } else {
                result = .failed("已重载音频服务，但尚未检测到 \(uid)，请重启 Mac 后重试")
            }
            DispatchQueue.main.async { completion(result) }
        }
    }

    // MARK: - 只读上游版本检测（绝不在客户端下载外部 .pkg）

    static func parseUpstreamRelease(data: Data, bundledVersion: String) -> BlackHoleUpstreamStatus {
        struct ReleaseDTO: Decodable {
            let tag_name: String
            let html_url: String?
        }
        guard let dto = try? JSONDecoder().decode(ReleaseDTO.self, from: data) else {
            return .failed("无法解析上游发版响应")
        }
        let cleaned = dto.tag_name.trimmingCharacters(in: .whitespacesAndNewlines)
            .replacingOccurrences(of: "^[vV]", with: "", options: .regularExpression)
        guard let latestVer = SemVer(cleaned), let bundledVer = SemVer(bundledVersion) else {
            return .failed("无法解析上游版本号: \(dto.tag_name)")
        }
        if latestVer > bundledVer {
            let url = dto.html_url.flatMap(URL.init(string:)) ?? fallbackHomepageURL
            return .upstreamNewer(latestVersion: cleaned, bundledVersion: bundledVersion, releaseURL: url)
        }
        return .upToDate(bundledVersion: bundledVersion)
    }

    static func checkUpstreamRelease(completion: @escaping @Sendable (BlackHoleUpstreamStatus) -> Void) {
        let manifest = loadBundledManifest()
        let bundled = manifest?.version ?? fallbackBundledVersion
        let repo = manifest?.upstreamRepo ?? "ExistentialAudio/BlackHole"
        guard let url = URL(string: "https://api.github.com/repos/\(repo)/releases/latest") else {
            DispatchQueue.main.async { completion(.failed("上游地址无效")) }
            return
        }
        var request = URLRequest(url: url, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 10)
        request.setValue("application/vnd.github+json", forHTTPHeaderField: "Accept")
        request.setValue("AgentController", forHTTPHeaderField: "User-Agent")

        URLSession.shared.dataTask(with: request) { data, response, error in
            let result: BlackHoleUpstreamStatus
            if let error {
                result = .failed("网络不可达：\(error.localizedDescription)")
            } else if let http = response as? HTTPURLResponse, !(200...299).contains(http.statusCode) {
                result = .failed("GitHub API 返回状态码 \(http.statusCode)")
            } else if let data {
                result = parseUpstreamRelease(data: data, bundledVersion: bundled)
            } else {
                result = .failed("上游返回空响应")
            }
            DispatchQueue.main.async { completion(result) }
        }.resume()
    }

    // MARK: - 内部工具

    private static func pollCoreAudioUID(_ uid: String, timeoutSeconds: TimeInterval) -> Bool {
        let deadline = Date().addingTimeInterval(timeoutSeconds)
        while Date() < deadline {
            if CoreAudioDevices.hasDevice(uid: uid, requireInput: true, requireOutput: true) {
                return true
            }
            Thread.sleep(forTimeInterval: 0.3)
        }
        return CoreAudioDevices.hasDevice(uid: uid, requireInput: true, requireOutput: true)
    }

    private static func isUserCancelled(stderr: String) -> Bool {
        stderr.contains("-128") || stderr.localizedCaseInsensitiveContains("User canceled")
    }

    private static func runAdminShellScript(_ shellCommand: String, prompt: String) -> (status: Int32, stderr: String) {
        let script = "do shell script \"\(appleScriptQuoted(shellCommand))\" with administrator privileges with prompt \"\(appleScriptQuoted(prompt))\""
        let res = runProcess(executable: "/usr/bin/osascript", arguments: ["-e", script])
        return (res.status, res.output)
    }

    private static func runProcess(executable: String, arguments: [String]) -> (ok: Bool, status: Int32, output: String) {
        let p = Process()
        p.executableURL = URL(fileURLWithPath: executable)
        p.arguments = arguments
        let outPipe = Pipe()
        let errPipe = Pipe()
        p.standardOutput = outPipe
        p.standardError = errPipe
        do {
            try p.run()
            p.waitUntilExit()
            let outData = outPipe.fileHandleForReading.readDataToEndOfFile()
            let errData = errPipe.fileHandleForReading.readDataToEndOfFile()
            let combined = (String(data: outData, encoding: .utf8) ?? "")
                + (String(data: errData, encoding: .utf8) ?? "")
            return (p.terminationStatus == 0, p.terminationStatus, combined)
        } catch {
            return (false, -1, error.localizedDescription)
        }
    }

    // MARK: - 自检

    static func selfCheck(into ctx: TestContext) {
        // 1. 语义版本比对与四态检测
        let verOK = (SemVer("0.6.1")! < SemVer("0.7.1")!)
            && (SemVer("0.10.0")! > SemVer("0.7.1")!)
            && (SemVer("v0.7.1") == SemVer("0.7.1"))
            && (SemVer("invalid") == nil)
        let sMissing = inspect(driverExists: false, installedVersion: nil, uidReady: false, bundledVersion: "0.7.1")
        let sUpdate = inspect(driverExists: true, installedVersion: "0.6.1", uidReady: true, bundledVersion: "0.7.1")
        let sReload = inspect(driverExists: true, installedVersion: "0.7.1", uidReady: false, bundledVersion: "0.7.1")
        let sReady = inspect(driverExists: true, installedVersion: "0.7.1", uidReady: true, bundledVersion: "0.7.1")
        ctx.expect(verOK
                   && sMissing == .notInstalled(bundledVersion: "0.7.1")
                   && sUpdate == .updateAvailable(installedVersion: "0.6.1", bundledVersion: "0.7.1")
                   && sReload == .needsReload(installedVersion: "0.7.1", bundledVersion: "0.7.1")
                   && sReady == .ready(installedVersion: "0.7.1", bundledVersion: "0.7.1"),
                   "语义版本比对准确区分四态",
                   detail: "ver=\(verOK) m=\(sMissing) u=\(sUpdate) r=\(sReload) ok=\(sReady)")

        // 2. 安装前双验签失败拒绝提权 + 路径安全转义
        let tmp = FileManager.default.temporaryDirectory.appendingPathComponent("bh-verify-\(UUID().uuidString)")
        try? FileManager.default.createDirectory(at: tmp, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: tmp) }
        let fakePkg = tmp.appendingPathComponent("BlackHole2ch.pkg")
        let payload = Data("fake-pkg-bytes".utf8)
        try? payload.write(to: fakePkg)
        let actualSha = SHA256.hash(data: payload).map { String(format: "%02x", $0) }.joined()
        let badShaManifest = BlackHoleManifest(
            version: "0.7.1", pkgFilename: "BlackHole2ch.pkg",
            sha256: String(repeating: "0", count: 64),
            downloadURL: "https://existential.audio/downloads/BlackHole2ch-0.7.1.pkg",
            upstreamRepo: "ExistentialAudio/BlackHole",
            packageID: "audio.existential.BlackHole2ch",
            driverBundleID: "audio.existential.BlackHole2ch",
            deviceUID: CoreAudioDevices.blackHole2chUID,
            expectedDeveloperTeamID: "Q5C99V536K",
            expectedSignerPrefix: "Developer ID Installer: Existential Audio Inc. (Q5C99V536K)"
        )
        let goodShaManifest = BlackHoleManifest(
            version: "0.7.1", pkgFilename: "BlackHole2ch.pkg",
            sha256: actualSha,
            downloadURL: "https://existential.audio/downloads/BlackHole2ch-0.7.1.pkg",
            upstreamRepo: "ExistentialAudio/BlackHole",
            packageID: "audio.existential.BlackHole2ch",
            driverBundleID: "audio.existential.BlackHole2ch",
            deviceUID: CoreAudioDevices.blackHole2chUID,
            expectedDeveloperTeamID: "Q5C99V536K",
            expectedSignerPrefix: "Developer ID Installer: Existential Audio Inc. (Q5C99V536K)"
        )
        var adminCalls = 0
        let resBadSha = runInstallBundledSync(
            pkgURL: fakePkg,
            manifest: badShaManifest,
            checkSignature: { _ in (true, "\(requiredDistributionStatus)\nDeveloper ID Installer: Existential Audio Inc. (Q5C99V536K)") },
            runAdminScript: { _ in adminCalls += 1; return (0, "") },
            waitForUID: { true }
        )
        let resBadSig = runInstallBundledSync(
            pkgURL: fakePkg,
            manifest: goodShaManifest,
            checkSignature: { _ in (true, "Status: signed by an untrusted cert\nDeveloper ID Installer: Evil Corp (XXXXXX)") },
            runAdminScript: { _ in adminCalls += 1; return (0, "") },
            waitForUID: { true }
        )
        let shaRejected: Bool
        if case .verificationFailed = resBadSha { shaRejected = true } else { shaRejected = false }
        let sigRejected: Bool
        if case .verificationFailed = resBadSig { sigRejected = true } else { sigRejected = false }
        let quoteOK = shellSingleQuoted("/tmp/a'b c.pkg") == "'/tmp/a'\\''b c.pkg'"
        ctx.expect(shaRejected && sigRejected && adminCalls == 0 && quoteOK,
                   "运行时安装前双验签失败拒绝提权",
                   detail: "badSha=\(resBadSha) badSig=\(resBadSig) adminCalls=\(adminCalls) quote=\(quoteOK)")

        // 3. 只读检查上游更新不静默下载二进制
        let newerJSON = Data(#"{"tag_name":"v0.8.0","html_url":"https://github.com/ExistentialAudio/BlackHole/releases/tag/v0.8.0"}"#.utf8)
        let sameJSON = Data(#"{"tag_name":"v0.7.1","html_url":"https://github.com/ExistentialAudio/BlackHole/releases/tag/v0.7.1"}"#.utf8)
        let upNewer = parseUpstreamRelease(data: newerJSON, bundledVersion: "0.7.1")
        let upSame = parseUpstreamRelease(data: sameJSON, bundledVersion: "0.7.1")
        let expectedURL = URL(string: "https://github.com/ExistentialAudio/BlackHole/releases/tag/v0.8.0")!
        ctx.expect(upNewer == .upstreamNewer(latestVersion: "0.8.0", bundledVersion: "0.7.1", releaseURL: expectedURL)
                   && upSame == .upToDate(bundledVersion: "0.7.1"),
                   "只读检查上游更新不静默下载二进制",
                   detail: "newer=\(upNewer) same=\(upSame)")

        // 4. HealthMonitor 辅助功能缺失文案去除豆包硬编码
        var noAx = HealthSources(keysEnabled: true, bleConnected: true, tapAlive: true, mappingInstalled: true)
        noAx.accessibilityGranted = false
        let overallDesc = HealthMonitor.describe(HealthMonitor.computeOverall(noAx))
        ctx.expect(!overallDesc.contains("豆包"),
                   "HealthMonitor 健康提示不含豆包硬编码",
                   detail: overallDesc)
    }
}
