import Foundation
import CoreGraphics
import Carbon.HIToolbox

/// 宏步骤执行原语。生产实现 LiveMacroPrimitives 真正合成事件；
/// 自检注入假实现记录调用序列（纯逻辑单测）。
protocol MacroPrimitives {
    func perform(_ action: Action)
    func typeText(_ text: String)
    func wait(ms: Int)
}

/// 宏执行器（DESIGN §3.2 macro）：
///   - 后台串行 queue 顺序执行 steps（action / delay_ms / text）；
///   - 单步之间默认 20ms 间隔（显式 delay 步骤额外累加）；
///   - 防重入：宏执行中再触发宏 → 忽略并 log；
///   - 嵌套限深：宏里嵌宏最多 1 层，再深忽略并 log（嵌套宏内联执行，不走防重入闸门）。
final class MacroEngine: @unchecked Sendable {
    static let shared = MacroEngine()

    static let interStepMs = 20
    static let maxDepth = 1

    private let q = DispatchQueue(label: "com.agentcontroller.macro")
    private let lock = NSLock()
    private var running = false

    /// 是否有宏在执行中（--run-action 等待宏完成再退出用）。
    var isRunning: Bool {
        lock.lock(); defer { lock.unlock() }
        return running
    }

    /// 触发一段宏（异步，不阻塞调用方）。执行中重入直接忽略。
    func run(_ steps: [MacroStep], runner: ActionRunning) {
        lock.lock()
        if running {
            lock.unlock()
            NSLog("[Macro] 已有宏在执行，忽略本次触发")
            return
        }
        running = true
        lock.unlock()
        q.async { [weak self] in
            MacroEngine.execute(steps, primitives: LiveMacroPrimitives(runner: runner), depth: 0)
            guard let self else { return }
            self.lock.lock()
            self.running = false
            self.lock.unlock()
        }
    }

    /// 纯逻辑：顺序执行步骤（步骤间隔/嵌套限深都在这里，可注入假 primitives 单测）。
    static func execute(_ steps: [MacroStep], primitives: MacroPrimitives, depth: Int) {
        for (i, step) in steps.enumerated() {
            if i > 0 { primitives.wait(ms: interStepMs) }
            switch step {
            case .delay(let ms):
                primitives.wait(ms: ms)
            case .text(let s):
                primitives.typeText(s)
            case .action(.macro(let inner)):
                if depth >= maxDepth {
                    NSLog("[Macro] 嵌套宏超过 %d 层，忽略", maxDepth)
                } else {
                    execute(inner, primitives: primitives, depth: depth + 1)
                }
            case .action(let a):
                primitives.perform(a)
            }
        }
    }
}

enum MacroTextToken: Equatable {
    case key(code: CGKeyCode, shift: Bool)
    case unicodeChunk([UInt16])
}

extension MacroEngine {
    /// 完整 ANSI US 键盘映射表：覆盖全部 95 个可打印 ASCII（0x20...0x7E）以及 `\n`/`\r`/`\t`。
    private static let ansiTable: [UInt32: (code: CGKeyCode, shift: Bool)] = {
        var map: [UInt32: (CGKeyCode, Bool)] = [
            0x20: (49, false), // space
            0x09: (48, false), // tab
            0x0A: (36, false), // \n -> Return
            0x0D: (36, false), // \r -> Return
        ]
        let pairs: [(Character, Character, CGKeyCode)] = [
            ("a", "A", 0), ("s", "S", 1), ("d", "D", 2), ("f", "F", 3), ("h", "H", 4),
            ("g", "G", 5), ("z", "Z", 6), ("x", "X", 7), ("c", "C", 8), ("v", "V", 9),
            ("b", "B", 11), ("q", "Q", 12), ("w", "W", 13), ("e", "E", 14), ("r", "R", 15),
            ("y", "Y", 16), ("t", "T", 17), ("o", "O", 31), ("u", "U", 32), ("i", "I", 34),
            ("p", "P", 35), ("l", "L", 37), ("j", "J", 38), ("k", "K", 40), ("n", "N", 45),
            ("m", "M", 46),
            ("1", "!", 18), ("2", "@", 19), ("3", "#", 20), ("4", "$", 21), ("6", "^", 22),
            ("5", "%", 23), ("=", "+", 24), ("9", "(", 25), ("7", "&", 26), ("-", "_", 27),
            ("8", "*", 28), ("0", ")", 29),
            ("]", "}", 30), ("[", "{", 33), ("'", "\"", 39), (";", ":", 41), ("\\", "|", 42),
            (",", "<", 43), ("/", "?", 44), (".", ">", 47), ("`", "~", 50),
        ]
        for (lower, upper, code) in pairs {
            if let s = lower.unicodeScalars.first { map[s.value] = (code, false) }
            if let s = upper.unicodeScalars.first { map[s.value] = (code, true) }
        }
        return map
    }()

    static func ansiKey(for scalar: UnicodeScalar) -> (code: CGKeyCode, shift: Bool)? {
        ansiTable[scalar.value]
    }

    /// 双轨分词：ASCII 可打印字符与换行/制表拆为真实 ANSI 虚拟键码（兼容安全输入与终端），
    /// 连续非 ASCII 片段聚合后按代理对安全边界切为 UTF-16 分块。CRLF（\r\n）合并为单次 Return。
    static func tokenizeText(_ text: String, unicodeChunkSize: Int = 20) -> [MacroTextToken] {
        var tokens: [MacroTextToken] = []
        var nonASCII = ""
        func flushNonASCII() {
            guard !nonASCII.isEmpty else { return }
            for chunk in utf16Chunks(nonASCII, size: unicodeChunkSize) {
                tokens.append(.unicodeChunk(chunk))
            }
            nonASCII.removeAll(keepingCapacity: true)
        }

        let scalars = Array(text.unicodeScalars)
        var i = 0
        while i < scalars.count {
            let sc = scalars[i]
            if sc.value == 0x0D, i + 1 < scalars.count, scalars[i + 1].value == 0x0A {
                flushNonASCII()
                tokens.append(.key(code: 36, shift: false))
                i += 2
                continue
            }
            if let key = ansiKey(for: sc) {
                flushNonASCII()
                tokens.append(.key(code: key.code, shift: key.shift))
            } else {
                nonASCII.unicodeScalars.append(sc)
            }
            i += 1
        }
        flushNonASCII()
        return tokens
    }

    /// 按输入环境分流文本分词策略：
    /// - 安全输入（密码框 / sudo）中 macOS 会屏蔽 keyboardSetUnicodeString 且强制英文布局，
    ///   走 tokenizeText 将 ASCII 拆为真实 ANSI 虚拟键码；
    /// - 常规文本输入中，直接发 ANSI 键码会进入中文输入法（如 Chatterfly 小鹤双拼）组字候选缓冲，
    ///   快速连续输入字母+数字（如 since1996）会被输入法上屏重排错字；改走 keyboardSetUnicodeString
    ///   绕过 IME 组字缓冲，仅保留 Return/Tab 为真实虚拟键码。
    static func tokenizeTextForDelivery(_ text: String,
                                        secureInput: Bool,
                                        unicodeChunkSize: Int = 12) -> [MacroTextToken] {
        if secureInput {
            return tokenizeText(text, unicodeChunkSize: unicodeChunkSize)
        }
        var tokens: [MacroTextToken] = []
        var buffer = ""
        func flushBuffer() {
            guard !buffer.isEmpty else { return }
            for chunk in utf16Chunks(buffer, size: unicodeChunkSize) {
                tokens.append(.unicodeChunk(chunk))
            }
            buffer.removeAll(keepingCapacity: true)
        }

        let scalars = Array(text.unicodeScalars)
        var i = 0
        while i < scalars.count {
            let sc = scalars[i]
            if sc.value == 0x0D, i + 1 < scalars.count, scalars[i + 1].value == 0x0A {
                flushBuffer()
                tokens.append(.key(code: 36, shift: false))
                i += 2
                continue
            }
            if sc.value == 0x0A || sc.value == 0x0D {
                flushBuffer()
                tokens.append(.key(code: 36, shift: false))
            } else if sc.value == 0x09 {
                flushBuffer()
                tokens.append(.key(code: 48, shift: false))
            } else {
                buffer.unicodeScalars.append(sc)
            }
            i += 1
        }
        flushBuffer()
        return tokens
    }

    /// 把文本切成不超过 size 个 UTF-16 单元的分段，且绝不把代理对（emoji、CJK 扩展 B 等
    /// BMP 外字符）拆到两段：拆开后每段各含一个孤立代理单元，目标 App 收到的是乱码/替换符。
    static func utf16Chunks(_ text: String, size: Int) -> [[UInt16]] {
        let units = Array(text.utf16)
        let size = max(size, 2)
        var chunks: [[UInt16]] = []
        var i = 0
        while i < units.count {
            var end = min(i + size, units.count)
            if end < units.count, UTF16.isLeadSurrogate(units[end - 1]) { end -= 1 }
            chunks.append(Array(units[i..<end]))
            i = end
        }
        return chunks
    }
}

/// 生产原语：action 回主线程交给 ActionRunner；text 用 keyboardSetUnicodeString 分段发。
private struct LiveMacroPrimitives: MacroPrimitives {
    let runner: ActionRunning

    func perform(_ action: Action) {
        // MappingEngine 契约是主线程调 run；宏在后台 queue，回主线程保持一致；
        // 若已在主线程则直接执行，防止 DispatchQueue.main.sync 重入死锁。
        if Thread.isMainThread {
            runner.run(action)
        } else {
            DispatchQueue.main.sync { runner.run(action) }
        }
    }

    func typeText(_ text: String) {
        // 使用 .privateState 独立事件源，避免 .combinedSessionState 继承物理按住的遥控键/CapsLock 状态污染宏输出。
        let src = CGEventSource(stateID: .privateState)
        let secure = IsSecureEventInputEnabled()
        let tokens = MacroEngine.tokenizeTextForDelivery(text, secureInput: secure)
        let shiftFlags = CGEventFlags(rawValue: 0x02).union(.maskShift) // left_shift 设备位 + 通用 Shift 位
        for (index, token) in tokens.enumerated() {
            switch token {
            case .key(let code, let shift):
                guard let down = CGEvent(keyboardEventSource: src, virtualKey: code, keyDown: true),
                      let up = CGEvent(keyboardEventSource: src, virtualKey: code, keyDown: false) else { return }
                // 无论 shift 真假均显式写入 flags，避免继承 Caps Lock 或物理修饰键状态导致口令错输。
                let flags = shift ? shiftFlags : CGEventFlags(rawValue: 0)
                down.flags = flags
                up.flags = flags
                SyntheticEventMarker.mark(down)
                SyntheticEventMarker.mark(up)
                down.post(tap: .cghidEventTap)
                usleep(3_000) // 给密码框/终端留足按下持续时间，避免 0us 按放被丢弃或乱序
                up.post(tap: .cghidEventTap)
                if index < tokens.count - 1 { usleep(12_000) }
            case .unicodeChunk(let chunk):
                guard let down = CGEvent(keyboardEventSource: src, virtualKey: 0, keyDown: true),
                      let up = CGEvent(keyboardEventSource: src, virtualKey: 0, keyDown: false) else { return }
                down.flags = CGEventFlags(rawValue: 0)
                up.flags = CGEventFlags(rawValue: 0)
                chunk.withUnsafeBufferPointer { buf in
                    down.keyboardSetUnicodeString(stringLength: chunk.count, unicodeString: buf.baseAddress)
                    up.keyboardSetUnicodeString(stringLength: chunk.count, unicodeString: buf.baseAddress)
                }
                SyntheticEventMarker.mark(down)
                SyntheticEventMarker.mark(up)
                down.post(tap: .cghidEventTap)
                usleep(2_000)
                up.post(tap: .cghidEventTap)
                if index < tokens.count - 1 { usleep(10_000) } // 分段间隙，防长文本丢字或重排
            }
        }
    }

    func wait(ms: Int) {
        // 解码层已把 delay 限制在 0...60_000；这里仍做饱和转换兜底（防负数/
        // 乘法溢出 trap——任意来源的 Action 不能让整个进程崩溃）。
        guard ms > 0 else { return }
        usleep(min(useconds_t(clamping: ms), 60_000) * 1000)
    }
}
