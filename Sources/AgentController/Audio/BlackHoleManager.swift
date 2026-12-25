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
    static let pinnedDeveloperTeamID = "Q5C99V536K"
    static let pinnedSigner = "Developer ID Installer: Existential Audio Inc. (Q5C99V536K)"
    static let upstreamReleasesAPI = "https://api.github.com/repos/ExistentialAudio/BlackHole/releases/latest"
    static let fallbackHomepageURL = URL(string: "https://existential.audio/blackhole/")!

    private static let requiredDistributionStatus =
        "Status: signed by a developer certificate issued by Apple for distribution"
    private static let requiredNotarizationStatus =
        "Notarization: trusted by the Apple notary service"

    static func primaryActionTitle(for status: BlackHoleStatus) -> String {
        switch status {
        case .ready:                     return "重新校验驱动状态"
        case .needsReload:               return "重载音频服务"
        case .updateAvailable(_, let b): return "一键升级至内置 v\(b)"
        case .notInstalled:              return "一键安装 BlackHole 2ch"
        }
    }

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

    private static func isValidSHA256Hex(_ hex: String) -> Bool {
        hex.count == 64 && hex.utf8.allSatisfy { b in
            (b >= 48 && b <= 57) || (b >= 97 && b <= 102) || (b >= 65 && b <= 70)
        }
    }

    private static func verifySignatureOutput(_ output: String, expectedSigner: String) -> Result<Void, BlackHoleVerificationError> {
        let lines = output.components(separatedBy: .newlines).map {
            $0.trimmingCharacters(in: .whitespacesAndNewlines)
        }
        guard lines.contains(requiredDistributionStatus) else {
            return .failure(.invalidSignature("非 Apple 分发签名证书"))
        }
        guard lines.contains(requiredNotarizationStatus) else {
            return .failure(.invalidSignature("未通过 Apple 公证服务校验"))
        }
        let expectedLeafLine = "1. \(expectedSigner)"
        guard lines.contains(expectedLeafLine) else {
            return .failure(.invalidSignature("叶证书主体不匹配 \(pinnedDeveloperTeamID)"))
        }
        return .success(())
    }

    /// 本地双验签：锚定代码内 Team ID/叶证书/公证，拒绝符号链接与路径穿越，先核对 SHA-256 再经 `pkgutil --check-signature` 验证。
    static func verifyBundledPackage(
        pkgURL: URL? = nil,
        manifest: BlackHoleManifest? = nil,
        checkSignature: ((URL) -> (ok: Bool, output: String))? = nil
    ) -> Result<URL, BlackHoleVerificationError> {
        guard let resolvedManifest = manifest ?? loadBundledManifest() else {
            return .failure(.missingManifest)
        }
        guard resolvedManifest.expectedDeveloperTeamID == pinnedDeveloperTeamID,
              resolvedManifest.expectedSignerPrefix == pinnedSigner else {
            return .failure(.invalidSignature("清单开发者 Team ID 或签名主体与锚定值 \(pinnedDeveloperTeamID) 不一致"))
        }
        guard isValidSHA256Hex(resolvedManifest.sha256) else {
            return .failure(.invalidSignature("清单 SHA-256 格式无效"))
        }
        guard !resolvedManifest.pkgFilename.contains("/"),
              !resolvedManifest.pkgFilename.contains("\\"),
              !resolvedManifest.pkgFilename.contains("..") else {
            return .failure(.missingPackage)
        }
        guard let resolvedPkg = pkgURL ?? RemoteAssetBundle.blackHolePkgURL(fileName: resolvedManifest.pkgFilename) else {
            return .failure(.missingPackage)
        }
        // 拒绝符号链接，防止将校验目标重定向至非受信任文件。
        if let vals = try? resolvedPkg.resourceValues(forKeys: [.isSymbolicLinkKey]),
           vals.isSymbolicLink == true {
            return .failure(.invalidSignature("拒绝安装符号链接包"))
        }
        guard let data = try? Data(contentsOf: resolvedPkg), !data.isEmpty else {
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
        if case .failure(let err) = verifySignatureOutput(sig.output, expectedSigner: pinnedSigner) {
            return .failure(err)
        }
        return .success(resolvedPkg)
    }

    /// POSIX 单引号安全转义（杜绝路径中含空格/引号/元字符导致 shell 注入）。
    static func shellSingleQuoted(_ text: String) -> String {
        "'" + text.replacingOccurrences(of: "'", with: "'\\''") + "'"
    }

    /// AppleScript 字符串字面量转义（同步消除换行/回车/制表符控制字符）。
    static func appleScriptQuoted(_ text: String) -> String {
        text.replacingOccurrences(of: "\\", with: "\\\\")
            .replacingOccurrences(of: "\"", with: "\\\"")
            .replacingOccurrences(of: "\r", with: " ")
            .replacingOccurrences(of: "\n", with: " ")
            .replacingOccurrences(of: "\t", with: " ")
    }

    /// 构造 root 提权安装脚本：先将 .pkg 拷贝至 root 私有 0700 目录并复验 SHA-256 与 Apple 公证/叶证书签名，
    /// 彻底封堵非特权预验签与管理员授权弹窗等待之间的 TOCTOU 替换窗口。
    /// 注意：pkgutil --check-signature 会在 Status:/Notarization:/叶证书行前输出缩进空格，
    /// 必须先按行去除首尾空白再做精确全行比对，否则 grep -Fqx 必然以退出码 1 失败。
    static func buildPrivilegedInstallCommand(pkgPath: String, expectedSHA256: String? = nil) -> String {
        let quotedSrc = shellSingleQuoted(pkgPath)
        let shaHex = (expectedSHA256 ?? "").lowercased()
        let quotedSha = shellSingleQuoted(shaHex)
        let quotedStatus = shellSingleQuoted(requiredDistributionStatus)
        let quotedNotarize = shellSingleQuoted(requiredNotarizationStatus)
        let quotedLeaf = shellSingleQuoted("1. \(pinnedSigner)")
        return "umask 077 && TMPD=$(/usr/bin/mktemp -d /tmp/agentcontroller-bh.XXXXXX) && "
            + "trap '/bin/rm -rf \"$TMPD\"' EXIT && "
            + "[ ! -L \(quotedSrc) ] && /bin/cp -p \(quotedSrc) \"$TMPD/BlackHole2ch.pkg\" && "
            + "ACTUAL_SHA=$(/usr/bin/shasum -a 256 \"$TMPD/BlackHole2ch.pkg\" | /usr/bin/awk '{print $1}') && "
            + "[ \"$ACTUAL_SHA\" = \(quotedSha) ] && "
            + "SIG_OUT=$(/usr/sbin/pkgutil --check-signature \"$TMPD/BlackHole2ch.pkg\") && "
            + "SIG_NORM=$(printf '%s\\n' \"$SIG_OUT\" | /usr/bin/sed -e 's/^[[:space:]]*//' -e 's/[[:space:]]*$//') && "
            + "printf '%s\\n' \"$SIG_NORM\" | /usr/bin/grep -Fqx \(quotedStatus) && "
            + "printf '%s\\n' \"$SIG_NORM\" | /usr/bin/grep -Fqx \(quotedNotarize) && "
            + "printf '%s\\n' \"$SIG_NORM\" | /usr/bin/grep -Fqx \(quotedLeaf) && "
            + "/usr/sbin/installer -pkg \"$TMPD/BlackHole2ch.pkg\" -target / && "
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
            let expectedSha = resolvedManifest?.sha256 ?? ""
            let shellCmd = buildPrivilegedInstallCommand(pkgPath: verifiedPkg.path, expectedSHA256: expectedSha)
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
            let safeURL: URL
            if let raw = dto.html_url,
               let parsed = URL(string: raw),
               parsed.scheme?.lowercased() == "https",
               let host = parsed.host?.lowercased(),
               host == "github.com" || host == "existential.audio" {
                safeURL = parsed
            } else {
                safeURL = fallbackHomepageURL
            }
            return .upstreamNewer(latestVersion: cleaned, bundledVersion: bundledVersion, releaseURL: safeURL)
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
            // 并发先排空 stdout/stderr 再 waitUntilExit，避免子进程输出超 64 KB 管道缓冲区死锁。
            let group = DispatchGroup()
            let lock = NSLock()
            var outData = Data()
            var errData = Data()
            group.enter()
            DispatchQueue.global(qos: .utility).async {
                let d = outPipe.fileHandleForReading.readDataToEndOfFile()
                lock.lock(); outData = d; lock.unlock()
                group.leave()
            }
            group.enter()
            DispatchQueue.global(qos: .utility).async {
                let d = errPipe.fileHandleForReading.readDataToEndOfFile()
                lock.lock(); errData = d; lock.unlock()
                group.leave()
            }
            group.wait()
            p.waitUntilExit()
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

        // 5. 审查安全回归：TOCTOU root 复验命令 + 锚定 Team ID/Notarization/叶证书 + 拒绝符号链接 + 仅允许 HTTPS GitHub Release URL + 实仓 pkg 真验签
        let symlinkPkg = tmp.appendingPathComponent("link.pkg")
        try? FileManager.default.createSymbolicLink(at: symlinkPkg, withDestinationURL: fakePkg)
        let resSymlink = verifyBundledPackage(
            pkgURL: symlinkPkg,
            manifest: goodShaManifest,
            checkSignature: { _ in (true, "\(requiredDistributionStatus)\nNotarization: trusted by the Apple notary service\n    1. Developer ID Installer: Existential Audio Inc. (Q5C99V536K)") }
        )
        let symlinkRejected: Bool
        if case .failure = resSymlink { symlinkRejected = true } else { symlinkRejected = false }

        let resNoNotarize = verifyBundledPackage(
            pkgURL: fakePkg,
            manifest: goodShaManifest,
            checkSignature: { _ in (true, "\(requiredDistributionStatus)\n    1. Developer ID Installer: Existential Audio Inc. (Q5C99V536K)") }
        )
        let noNotarizeRejected: Bool
        if case .failure = resNoNotarize { noNotarizeRejected = true } else { noNotarizeRejected = false }

        let evilTeamManifest = BlackHoleManifest(
            version: "0.7.1", pkgFilename: "BlackHole2ch.pkg",
            sha256: actualSha,
            downloadURL: "https://existential.audio/downloads/BlackHole2ch-0.7.1.pkg",
            upstreamRepo: "ExistentialAudio/BlackHole",
            packageID: "audio.existential.BlackHole2ch",
            driverBundleID: "audio.existential.BlackHole2ch",
            deviceUID: CoreAudioDevices.blackHole2chUID,
            expectedDeveloperTeamID: "EVILTEAM00",
            expectedSignerPrefix: "Developer ID Installer: Evil Corp (EVILTEAM00)"
        )
        let resEvilTeam = verifyBundledPackage(
            pkgURL: fakePkg,
            manifest: evilTeamManifest,
            checkSignature: { _ in (true, "\(requiredDistributionStatus)\nNotarization: trusted by the Apple notary service\n    1. Developer ID Installer: Evil Corp (EVILTEAM00)") }
        )
        let evilTeamRejected: Bool
        if case .failure = resEvilTeam { evilTeamRejected = true } else { evilTeamRejected = false }

        let privCmd = buildPrivilegedInstallCommand(
            pkgPath: "/Applications/AgentController.app/Contents/Resources/AudioDrivers/BlackHole2ch.pkg",
            expectedSHA256: actualSha
        )
        let rootReverifyOK = privCmd.contains("mktemp -d")
            && privCmd.contains("shasum -a 256")
            && privCmd.contains("pkgutil --check-signature")
            && privCmd.contains("Notarization: trusted by the Apple notary service")
            && privCmd.contains(actualSha)

        let evilURLJSON = Data(#"{"tag_name":"v0.9.0","html_url":"file:///System/Applications/Calculator.app"}"#.utf8)
        let evilURLRes = parseUpstreamRelease(data: evilURLJSON, bundledVersion: "0.7.1")
        let evilURLBlocked = evilURLRes == .upstreamNewer(latestVersion: "0.9.0", bundledVersion: "0.7.1", releaseURL: fallbackHomepageURL)

        let escapedNewline = appleScriptQuoted("a\nb\rc")
        let newlineEscapedOK = !escapedNewline.contains("\n") && !escapedNewline.contains("\r")

        let realPkgResult = verifyBundledPackage()
        let realPkgOK: Bool
        var realShellVerifyOK = false
        if case .success(let realURL) = realPkgResult, let realManifest = loadBundledManifest() {
            realPkgOK = true
            // 实跑提权命令的安装前复验段（截断在 /usr/sbin/installer 之前），真实验证对带缩进 pkgutil 输出通过。
            let fullCmd = buildPrivilegedInstallCommand(pkgPath: realURL.path, expectedSHA256: realManifest.sha256)
            if let cut = fullCmd.range(of: " && /usr/sbin/installer ") {
                let verifyOnlyCmd = String(fullCmd[..<cut.lowerBound])
                realShellVerifyOK = runProcess(executable: "/bin/sh", arguments: ["-c", verifyOnlyCmd]).ok
            }
        } else {
            realPkgOK = false
        }

        ctx.expect(symlinkRejected && noNotarizeRejected && evilTeamRejected && rootReverifyOK
                   && evilURLBlocked && newlineEscapedOK && realPkgOK && realShellVerifyOK,
                   "回归：BlackHole 防 TOCTOU 复验、锚定 Team ID/公证、拒符号链接、验实仓 pkg 与安全 URL",
                   detail: "sym=\(symlinkRejected) notarize=\(noNotarizeRejected) team=\(evilTeamRejected) toctou=\(rootReverifyOK) url=\(evilURLBlocked) nl=\(newlineEscapedOK) real=\(realPkgResult) shellVerify=\(realShellVerifyOK)")
    }
}
