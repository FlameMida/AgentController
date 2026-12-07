import Foundation

/// 模块化自检上下文：为每条子断言记录精确的套件名、仓库相对路径与行号，
/// 失败行严格遵循 `FAIL [<suite>] <file>:<line> <message>` 格式，供本地与 CI 注解解析。
final class TestContext {
    let suite: String
    private let output: (String) -> Void
    private(set) var passedCount = 0
    private(set) var failedCount = 0

    init(suite: String, output: @escaping (String) -> Void = { print($0) }) {
        self.suite = suite
        self.output = output
    }

    static func normalizedPath(_ file: StaticString) -> String {
        let raw = "\(file)"
        if let range = raw.range(of: "Sources/") {
            return String(raw[range.lowerBound...])
        }
        return URL(fileURLWithPath: raw).lastPathComponent
    }

    func expect(_ cond: Bool, _ message: String, detail: String = "",
                file: StaticString = #filePath, line: UInt = #line) {
        if cond {
            passedCount += 1
            output("  ok  [\(suite)] \(message)")
        } else {
            failedCount += 1
            let rel = Self.normalizedPath(file)
            let suffix = detail.isEmpty ? "" : " — \(detail)"
            output("FAIL [\(suite)] \(rel):\(line) \(message)\(suffix)")
        }
    }
}
