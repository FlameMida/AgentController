import Foundation
import CoreGraphics

// MARK: - 语音工具规范标识与键帽模型

enum VoiceToolID: String, CaseIterable, Codable, Identifiable, Sendable {
    case chatterfly
    case doubao
    case bageshuo
    case custom

    var id: String { rawValue }
}

/// 苹果物理硬件键帽渲染单元（如 ⌥ 带角标 R、或等宽 F13 / Space）。
struct KeycapGlyph: Equatable, Hashable, Sendable {
    let symbol: String
    let side: String?
    let isMonospace: Bool
}

/// 结构化语音触发快捷键：支持单修饰键（区分左右）、功能键（F1–F20）及修饰键+主键组合。
struct VoiceShortcut: Codable, Equatable, Hashable, Sendable {
    var keyName: String
    var modifiers: [String]

    init(keyName: String, modifiers: [String] = []) {
        self.keyName = keyName.lowercased()
        self.modifiers = Self.canonicalModifiers(modifiers)
    }

    struct KeySpec: Sendable {
        let keyCode: CGKeyCode
        let modifierFlag: CGEventFlags?
        let deviceBit: UInt64?
        let symbol: String
        let side: String?
        let isMonospace: Bool
        let zhName: String
        let enName: String
    }

    static let modifierOrder: [String] = [
        "left_ctrl", "right_ctrl",
        "left_option", "right_option",
        "left_shift", "right_shift",
        "left_cmd", "right_cmd",
    ]

    static let keySpecs: [String: KeySpec] = [
        // 修饰键（区分左右设备位，满足 CGEvent .flagsChanged 真实监听）
        "left_ctrl":    KeySpec(keyCode: 59, modifierFlag: .maskControl,     deviceBit: 0x01,   symbol: "⌃", side: "L", isMonospace: false, zhName: "左侧 Control 键", enName: "Left Control"),
        "right_ctrl":   KeySpec(keyCode: 62, modifierFlag: .maskControl,     deviceBit: 0x2000, symbol: "⌃", side: "R", isMonospace: false, zhName: "右侧 Control 键", enName: "Right Control"),
        "left_option":  KeySpec(keyCode: 58, modifierFlag: .maskAlternate,   deviceBit: 0x20,   symbol: "⌥", side: "L", isMonospace: false, zhName: "左侧 Option 键",  enName: "Left Option"),
        "right_option": KeySpec(keyCode: 61, modifierFlag: .maskAlternate,   deviceBit: 0x40,   symbol: "⌥", side: "R", isMonospace: false, zhName: "右侧 Option 键",  enName: "Right Option"),
        "left_shift":   KeySpec(keyCode: 56, modifierFlag: .maskShift,       deviceBit: 0x02,   symbol: "⇧", side: "L", isMonospace: false, zhName: "左侧 Shift 键",   enName: "Left Shift"),
        "right_shift":  KeySpec(keyCode: 60, modifierFlag: .maskShift,       deviceBit: 0x04,   symbol: "⇧", side: "R", isMonospace: false, zhName: "右侧 Shift 键",   enName: "Right Shift"),
        "left_cmd":     KeySpec(keyCode: 55, modifierFlag: .maskCommand,     deviceBit: 0x08,   symbol: "⌘", side: "L", isMonospace: false, zhName: "左侧 Command 键", enName: "Left Command"),
        "right_cmd":    KeySpec(keyCode: 54, modifierFlag: .maskCommand,     deviceBit: 0x10,   symbol: "⌘", side: "R", isMonospace: false, zhName: "右侧 Command 键", enName: "Right Command"),
        "fn":           KeySpec(keyCode: 63, modifierFlag: .maskSecondaryFn, deviceBit: nil,    symbol: "Fn", side: nil, isMonospace: true,  zhName: "Fn 地球键",       enName: "Fn"),
        // 功能键 F1–F20
        "f1":  KeySpec(keyCode: 122, modifierFlag: nil, deviceBit: nil, symbol: "F1",  side: nil, isMonospace: true, zhName: "功能键 F1",  enName: "F1"),
        "f2":  KeySpec(keyCode: 120, modifierFlag: nil, deviceBit: nil, symbol: "F2",  side: nil, isMonospace: true, zhName: "功能键 F2",  enName: "F2"),
        "f3":  KeySpec(keyCode: 99,  modifierFlag: nil, deviceBit: nil, symbol: "F3",  side: nil, isMonospace: true, zhName: "功能键 F3",  enName: "F3"),
        "f4":  KeySpec(keyCode: 118, modifierFlag: nil, deviceBit: nil, symbol: "F4",  side: nil, isMonospace: true, zhName: "功能键 F4",  enName: "F4"),
        "f5":  KeySpec(keyCode: 96,  modifierFlag: nil, deviceBit: nil, symbol: "F5",  side: nil, isMonospace: true, zhName: "功能键 F5",  enName: "F5"),
        "f6":  KeySpec(keyCode: 97,  modifierFlag: nil, deviceBit: nil, symbol: "F6",  side: nil, isMonospace: true, zhName: "功能键 F6",  enName: "F6"),
        "f7":  KeySpec(keyCode: 98,  modifierFlag: nil, deviceBit: nil, symbol: "F7",  side: nil, isMonospace: true, zhName: "功能键 F7",  enName: "F7"),
        "f8":  KeySpec(keyCode: 100, modifierFlag: nil, deviceBit: nil, symbol: "F8",  side: nil, isMonospace: true, zhName: "功能键 F8",  enName: "F8"),
        "f9":  KeySpec(keyCode: 101, modifierFlag: nil, deviceBit: nil, symbol: "F9",  side: nil, isMonospace: true, zhName: "功能键 F9",  enName: "F9"),
        "f10": KeySpec(keyCode: 109, modifierFlag: nil, deviceBit: nil, symbol: "F10", side: nil, isMonospace: true, zhName: "功能键 F10", enName: "F10"),
        "f11": KeySpec(keyCode: 103, modifierFlag: nil, deviceBit: nil, symbol: "F11", side: nil, isMonospace: true, zhName: "功能键 F11", enName: "F11"),
        "f12": KeySpec(keyCode: 111, modifierFlag: nil, deviceBit: nil, symbol: "F12", side: nil, isMonospace: true, zhName: "功能键 F12", enName: "F12"),
        "f13": KeySpec(keyCode: 105, modifierFlag: nil, deviceBit: nil, symbol: "F13", side: nil, isMonospace: true, zhName: "功能键 F13", enName: "F13"),
        "f14": KeySpec(keyCode: 107, modifierFlag: nil, deviceBit: nil, symbol: "F14", side: nil, isMonospace: true, zhName: "功能键 F14", enName: "F14"),
        "f15": KeySpec(keyCode: 113, modifierFlag: nil, deviceBit: nil, symbol: "F15", side: nil, isMonospace: true, zhName: "功能键 F15", enName: "F15"),
        "f16": KeySpec(keyCode: 106, modifierFlag: nil, deviceBit: nil, symbol: "F16", side: nil, isMonospace: true, zhName: "功能键 F16", enName: "F16"),
        "f17": KeySpec(keyCode: 64,  modifierFlag: nil, deviceBit: nil, symbol: "F17", side: nil, isMonospace: true, zhName: "功能键 F17", enName: "F17"),
        "f18": KeySpec(keyCode: 79,  modifierFlag: nil, deviceBit: nil, symbol: "F18", side: nil, isMonospace: true, zhName: "功能键 F18", enName: "F18"),
        "f19": KeySpec(keyCode: 80,  modifierFlag: nil, deviceBit: nil, symbol: "F19", side: nil, isMonospace: true, zhName: "功能键 F19", enName: "F19"),
        "f20": KeySpec(keyCode: 90,  modifierFlag: nil, deviceBit: nil, symbol: "F20", side: nil, isMonospace: true, zhName: "功能键 F20", enName: "F20"),
        // 常用组合主键
        "space":  KeySpec(keyCode: 49, modifierFlag: nil, deviceBit: nil, symbol: "Space", side: nil, isMonospace: true,  zhName: "空格键",   enName: "Space"),
        "return": KeySpec(keyCode: 36, modifierFlag: nil, deviceBit: nil, symbol: "⏎",     side: nil, isMonospace: false, zhName: "回车键",   enName: "Return"),
        "tab":    KeySpec(keyCode: 48, modifierFlag: nil, deviceBit: nil, symbol: "⇥",     side: nil, isMonospace: false, zhName: "制表键",   enName: "Tab"),
        "delete": KeySpec(keyCode: 51, modifierFlag: nil, deviceBit: nil, symbol: "⌫",     side: nil, isMonospace: false, zhName: "退格键",   enName: "Delete"),
        "escape": KeySpec(keyCode: 53, modifierFlag: nil, deviceBit: nil, symbol: "⎋",     side: nil, isMonospace: false, zhName: "退出键",   enName: "Escape"),
        // ANSI 字母与数字
        "a": KeySpec(keyCode: 0,  modifierFlag: nil, deviceBit: nil, symbol: "A", side: nil, isMonospace: true, zhName: "字母 A", enName: "A"),
        "b": KeySpec(keyCode: 11, modifierFlag: nil, deviceBit: nil, symbol: "B", side: nil, isMonospace: true, zhName: "字母 B", enName: "B"),
        "c": KeySpec(keyCode: 8,  modifierFlag: nil, deviceBit: nil, symbol: "C", side: nil, isMonospace: true, zhName: "字母 C", enName: "C"),
        "d": KeySpec(keyCode: 2,  modifierFlag: nil, deviceBit: nil, symbol: "D", side: nil, isMonospace: true, zhName: "字母 D", enName: "D"),
        "e": KeySpec(keyCode: 14, modifierFlag: nil, deviceBit: nil, symbol: "E", side: nil, isMonospace: true, zhName: "字母 E", enName: "E"),
        "f": KeySpec(keyCode: 3,  modifierFlag: nil, deviceBit: nil, symbol: "F", side: nil, isMonospace: true, zhName: "字母 F", enName: "F"),
        "g": KeySpec(keyCode: 5,  modifierFlag: nil, deviceBit: nil, symbol: "G", side: nil, isMonospace: true, zhName: "字母 G", enName: "G"),
        "h": KeySpec(keyCode: 4,  modifierFlag: nil, deviceBit: nil, symbol: "H", side: nil, isMonospace: true, zhName: "字母 H", enName: "H"),
        "i": KeySpec(keyCode: 34, modifierFlag: nil, deviceBit: nil, symbol: "I", side: nil, isMonospace: true, zhName: "字母 I", enName: "I"),
        "j": KeySpec(keyCode: 38, modifierFlag: nil, deviceBit: nil, symbol: "J", side: nil, isMonospace: true, zhName: "字母 J", enName: "J"),
        "k": KeySpec(keyCode: 40, modifierFlag: nil, deviceBit: nil, symbol: "K", side: nil, isMonospace: true, zhName: "字母 K", enName: "K"),
        "l": KeySpec(keyCode: 37, modifierFlag: nil, deviceBit: nil, symbol: "L", side: nil, isMonospace: true, zhName: "字母 L", enName: "L"),
        "m": KeySpec(keyCode: 46, modifierFlag: nil, deviceBit: nil, symbol: "M", side: nil, isMonospace: true, zhName: "字母 M", enName: "M"),
        "n": KeySpec(keyCode: 45, modifierFlag: nil, deviceBit: nil, symbol: "N", side: nil, isMonospace: true, zhName: "字母 N", enName: "N"),
        "o": KeySpec(keyCode: 31, modifierFlag: nil, deviceBit: nil, symbol: "O", side: nil, isMonospace: true, zhName: "字母 O", enName: "O"),
        "p": KeySpec(keyCode: 35, modifierFlag: nil, deviceBit: nil, symbol: "P", side: nil, isMonospace: true, zhName: "字母 P", enName: "P"),
        "q": KeySpec(keyCode: 12, modifierFlag: nil, deviceBit: nil, symbol: "Q", side: nil, isMonospace: true, zhName: "字母 Q", enName: "Q"),
        "r": KeySpec(keyCode: 15, modifierFlag: nil, deviceBit: nil, symbol: "R", side: nil, isMonospace: true, zhName: "字母 R", enName: "R"),
        "s": KeySpec(keyCode: 1,  modifierFlag: nil, deviceBit: nil, symbol: "S", side: nil, isMonospace: true, zhName: "字母 S", enName: "S"),
        "t": KeySpec(keyCode: 17, modifierFlag: nil, deviceBit: nil, symbol: "T", side: nil, isMonospace: true, zhName: "字母 T", enName: "T"),
        "u": KeySpec(keyCode: 32, modifierFlag: nil, deviceBit: nil, symbol: "U", side: nil, isMonospace: true, zhName: "字母 U", enName: "U"),
        "v": KeySpec(keyCode: 9,  modifierFlag: nil, deviceBit: nil, symbol: "V", side: nil, isMonospace: true, zhName: "字母 V", enName: "V"),
        "w": KeySpec(keyCode: 13, modifierFlag: nil, deviceBit: nil, symbol: "W", side: nil, isMonospace: true, zhName: "字母 W", enName: "W"),
        "x": KeySpec(keyCode: 7,  modifierFlag: nil, deviceBit: nil, symbol: "X", side: nil, isMonospace: true, zhName: "字母 X", enName: "X"),
        "y": KeySpec(keyCode: 16, modifierFlag: nil, deviceBit: nil, symbol: "Y", side: nil, isMonospace: true, zhName: "字母 Y", enName: "Y"),
        "z": KeySpec(keyCode: 6,  modifierFlag: nil, deviceBit: nil, symbol: "Z", side: nil, isMonospace: true, zhName: "字母 Z", enName: "Z"),
        "0": KeySpec(keyCode: 29, modifierFlag: nil, deviceBit: nil, symbol: "0", side: nil, isMonospace: true, zhName: "数字 0", enName: "0"),
        "1": KeySpec(keyCode: 18, modifierFlag: nil, deviceBit: nil, symbol: "1", side: nil, isMonospace: true, zhName: "数字 1", enName: "1"),
        "2": KeySpec(keyCode: 19, modifierFlag: nil, deviceBit: nil, symbol: "2", side: nil, isMonospace: true, zhName: "数字 2", enName: "2"),
        "3": KeySpec(keyCode: 20, modifierFlag: nil, deviceBit: nil, symbol: "3", side: nil, isMonospace: true, zhName: "数字 3", enName: "3"),
        "4": KeySpec(keyCode: 21, modifierFlag: nil, deviceBit: nil, symbol: "4", side: nil, isMonospace: true, zhName: "数字 4", enName: "4"),
        "5": KeySpec(keyCode: 23, modifierFlag: nil, deviceBit: nil, symbol: "5", side: nil, isMonospace: true, zhName: "数字 5", enName: "5"),
        "6": KeySpec(keyCode: 22, modifierFlag: nil, deviceBit: nil, symbol: "6", side: nil, isMonospace: true, zhName: "数字 6", enName: "6"),
        "7": KeySpec(keyCode: 26, modifierFlag: nil, deviceBit: nil, symbol: "7", side: nil, isMonospace: true, zhName: "数字 7", enName: "7"),
        "8": KeySpec(keyCode: 28, modifierFlag: nil, deviceBit: nil, symbol: "8", side: nil, isMonospace: true, zhName: "数字 8", enName: "8"),
        "9": KeySpec(keyCode: 25, modifierFlag: nil, deviceBit: nil, symbol: "9", side: nil, isMonospace: true, zhName: "数字 9", enName: "9"),
    ]

    static func canonicalModifiers(_ raw: [String]) -> [String] {
        var seen = Set<String>()
        let filtered = raw.map { $0.lowercased() }.filter { mod in
            guard modifierOrder.contains(mod), !seen.contains(mod) else { return false }
            seen.insert(mod)
            return true
        }
        return filtered.sorted { (modifierOrder.firstIndex(of: $0) ?? 99) < (modifierOrder.firstIndex(of: $1) ?? 99) }
    }

    static func isModifierKey(_ name: String) -> Bool {
        keySpecs[name.lowercased()]?.modifierFlag != nil
    }

    static func keyName(forVirtualKeyCode code: CGKeyCode) -> String? {
        keySpecs.first(where: { $0.value.keyCode == code })?.key
    }

    var keyCode: CGKeyCode? {
        Self.keySpecs[keyName]?.keyCode
    }

    var isValid: Bool {
        Self.keySpecs[keyName] != nil
    }

    var isSingleModifier: Bool {
        modifiers.isEmpty && Self.isModifierKey(keyName)
    }

    /// 供苹果键帽组件直接渲染的符号数组（修饰键在前，主键在后）。
    var keycaps: [KeycapGlyph] {
        var out: [KeycapGlyph] = []
        for m in modifiers {
            if let spec = Self.keySpecs[m] {
                out.append(KeycapGlyph(symbol: spec.symbol, side: spec.side, isMonospace: spec.isMonospace))
            }
        }
        if let spec = Self.keySpecs[keyName] {
            out.append(KeycapGlyph(symbol: spec.symbol, side: spec.side, isMonospace: spec.isMonospace))
        } else {
            out.append(KeycapGlyph(symbol: keyName.uppercased(), side: nil, isMonospace: true))
        }
        return out
    }

    /// 悬浮提示显示的完整中英文键名与 keyCode。
    var fullDescription: String {
        let modSpecs = modifiers.compactMap { Self.keySpecs[$0] }
        guard let main = Self.keySpecs[keyName] else {
            return keyName
        }
        if modSpecs.isEmpty {
            return "\(main.zhName) (\(main.enName) · keyCode \(main.keyCode))"
        }
        let zh = (modSpecs.map(\.zhName) + [main.zhName]).joined(separator: " + ")
        let en = (modSpecs.map(\.enName) + [main.enName]).joined(separator: " + ")
        return "\(zh) (\(en) · keyCode \(main.keyCode))"
    }

    /// 归一化各输入法配置中的热键名称（如 ["RightOption"]、["LeftOption", "Space"]、"Option+Space"）。
    static func normalize(rawNames: [String]) -> VoiceShortcut? {
        let tokens = rawNames
            .flatMap { $0.split(whereSeparator: { $0 == "+" || $0 == " " }).map(String.init) }
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }
        guard !tokens.isEmpty else { return nil }

        let mapped = tokens.compactMap { normalizeSingleToken($0) }
        guard mapped.count == tokens.count, !mapped.isEmpty else { return nil }

        if mapped.count == 1 {
            return VoiceShortcut(keyName: mapped[0], modifiers: [])
        }
        // 多键组合：最后一个非修饰键为主键，其余为修饰键；若全为修饰键则取末项为主键
        if let mainIdx = mapped.lastIndex(where: { !isModifierKey($0) }) {
            let main = mapped[mainIdx]
            let mods = mapped.enumerated().compactMap { $0.offset == mainIdx ? nil : $0.element }
            return VoiceShortcut(keyName: main, modifiers: mods)
        }
        let last = mapped.last!
        return VoiceShortcut(keyName: last, modifiers: Array(mapped.dropLast()))
    }

    private static func normalizeSingleToken(_ raw: String) -> String? {
        let compact = raw
            .replacingOccurrences(of: "_", with: "")
            .replacingOccurrences(of: "-", with: "")
            .lowercased()
        switch compact {
        case "rightoption", "rightalt", "roption", "ralt", "⌥r": return "right_option"
        case "leftoption", "leftalt", "loption", "lalt", "option", "alt", "⌥", "⌥l": return "left_option"
        case "rightcontrol", "rightctrl", "rcontrol", "rctrl", "⌃r": return "right_ctrl"
        case "leftcontrol", "leftctrl", "lcontrol", "lctrl", "control", "ctrl", "⌃", "⌃l": return "left_ctrl"
        case "rightcommand", "rightcmd", "rcommand", "rcmd", "⌘r": return "right_cmd"
        case "leftcommand", "leftcmd", "lcommand", "lcmd", "command", "cmd", "meta", "⌘", "⌘l": return "left_cmd"
        case "rightshift", "rshift", "⇧r": return "right_shift"
        case "leftshift", "lshift", "shift", "⇧", "⇧l": return "left_shift"
        case "fn", "globe", "function": return "fn"
        case "space", "spacebar": return "space"
        case "return", "enter", "⏎": return "return"
        case "tab", "⇥": return "tab"
        case "delete", "backspace", "⌫": return "delete"
        case "escape", "esc", "⎋": return "escape"
        default:
            if keySpecs[compact] != nil { return compact }
            return nil
        }
    }
}

// MARK: - 语音工具元数据目录

struct VoiceToolDescriptor: Equatable, Sendable {
    let id: VoiceToolID
    let name: String
    let shortTag: String
    let bundleSummary: String
    let defaultIMEBundlePrefix: String?
    let defaultShortcut: VoiceShortcut
    let defaultMode: String
    let defaultMinHoldMs: Int
    let logoFileName: String?
    let sfSymbolFallback: String

    func alignmentSteps(probe: VoiceProbeResult?) -> [String] {
        switch id {
        case .chatterfly:
            let probedText: String
            if let probe, probe.status == .probed, let src = probe.sourcePath {
                probedText = "已从本机 \(src) 自动读取语音热键 \(probe.shortcut.fullDescription)。"
            } else {
                probedText = "在腾讯 Chatterfly 偏好设置中确认按住说话热键（默认右侧 Option），麦克风保持「系统默认」。"
            }
            let globalHint = (probe?.globalVoiceEnabled == true)
                ? "检测到已开启全局语音热键，按遥控器语音键时将直发快捷键、不打断当前键盘输入法；若改动热键点击「重新探测」即可同步。"
                : "若你在 Chatterfly 偏好设置中修改了热键，点击「重新探测」自动同步；按住语音键时将自动切入 Chatterfly 并在结束后还原。"
            return [probedText, globalHint]
        case .doubao:
            let probedText: String
            if let probe, probe.status == .probed, let src = probe.sourcePath {
                probedText = "已从本机 \(src) 同步豆包输入法语音热键 \(probe.shortcut.fullDescription)。"
            } else {
                probedText = "启动时扫描 ~/Library/Preferences/com.bytedance.inputmethod*.plist 与 DoubaoIme 目录；未检出自定义配置时使用默认右侧 Option。"
            }
            return [
                probedText,
                "按住语音键时自动切入豆包输入法，松开 4 秒后自动还原；豆包内麦克风保持「跟随系统默认输入」（或 BlackHole 2ch）。",
            ]
        case .bageshuo:
            let probedText: String
            if let probe, probe.status == .probed, let src = probe.sourcePath {
                probedText = "已从本机 \(src) 读取网易叭哥说全局唤醒热键 \(probe.shortcut.fullDescription)，无需切换系统输入法。"
            } else {
                probedText = "网易叭哥说为独立常驻语音 Agent（bug.youdao.com），无需切换 macOS 键盘输入法；若自定义了唤醒键请点「录制快捷键…」对齐。"
            }
            return [
                probedText,
                "确保「网易叭哥说」后台常驻并开启辅助功能与麦克风权限，拾音设备保持「跟随系统默认」。",
            ]
        case .custom:
            let probedText: String
            if let probe, probe.status == .systemDictation {
                probedText = "已从 macOS 系统听写（com.apple.symbolichotkeys.plist ID 164）读取触发键 \(probe.shortcut.fullDescription)。"
            } else {
                probedText = "支持微信输入法、Typeless、Superwhisper、macOS 听写等任意语音工具，点击「录制快捷键…」可捕获单修饰键或组合键。"
            }
            return [
                probedText,
                "独立桌面语音工具无需切输入法；若使用其他 TIS 输入法，可在下方为特定 App 或全局指定输入法前缀。",
            ]
        }
    }
}

enum VoiceToolRegistry {
    static let all: [VoiceToolDescriptor] = [
        VoiceToolDescriptor(
            id: .chatterfly,
            name: "腾讯 Chatterfly",
            shortTag: "TIS / 热键双模",
            bundleSummary: "com.tencent.inputmethod.chatterfly.pinyin",
            defaultIMEBundlePrefix: "com.tencent.inputmethod.chatterfly",
            defaultShortcut: VoiceShortcut(keyName: "right_option"),
            defaultMode: "hold",
            // 600ms 避开 Chatterfly 短按右 Option 进入“免提持续收音”开关阈值，防止麦克风常亮不退出。
            defaultMinHoldMs: 600,
            logoFileName: "chatterfly.png",
            sfSymbolFallback: "waveform.circle"
        ),
        VoiceToolDescriptor(
            id: .doubao,
            name: "豆包输入法",
            shortTag: "TIS 自动切换",
            bundleSummary: "com.bytedance.inputmethod*",
            defaultIMEBundlePrefix: "com.bytedance.inputmethod",
            defaultShortcut: VoiceShortcut(keyName: "right_option"),
            defaultMode: "hold",
            defaultMinHoldMs: 1000,
            logoFileName: "doubao.png",
            sfSymbolFallback: "mic.circle"
        ),
        VoiceToolDescriptor(
            id: .bageshuo,
            name: "网易叭哥说",
            shortTag: "独立语音 Agent",
            bundleSummary: "独立常驻应用 (bug.youdao.com)",
            defaultIMEBundlePrefix: nil,
            defaultShortcut: VoiceShortcut(keyName: "right_ctrl"),
            defaultMode: "hold",
            defaultMinHoldMs: 250,
            logoFileName: "bageshuo.png",
            sfSymbolFallback: "sparkles.rectangle.stack"
        ),
        VoiceToolDescriptor(
            id: .custom,
            name: "其他输入法 / 工具",
            shortTag: "自定义 TIS / 组合键",
            bundleSummary: "微信输入法 / Typeless / Superwhisper / 系统听写",
            defaultIMEBundlePrefix: nil,
            defaultShortcut: VoiceShortcut(keyName: "f13"),
            defaultMode: "hold",
            defaultMinHoldMs: 300,
            logoFileName: nil,
            sfSymbolFallback: "keyboard"
        ),
    ]

    static func descriptor(for id: VoiceToolID) -> VoiceToolDescriptor {
        all.first { $0.id == id } ?? all[3]
    }

    static func inferToolID(fromIMEBundlePrefix prefix: String?) -> VoiceToolID {
        guard let prefix = prefix?.trimmingCharacters(in: .whitespacesAndNewlines), !prefix.isEmpty else {
            return .custom
        }
        let lower = prefix.lowercased()
        if lower.contains("chatterfly") { return .chatterfly }
        if lower.contains("bytedance.inputmethod") || lower.contains("doubao") { return .doubao }
        if lower.contains("bageshuo") { return .bageshuo }
        return .custom
    }
}
