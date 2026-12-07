import Foundation

/// Secure Input 四处非抢焦 Tips（胶囊 / 屏底提示条 / 菜单栏 / 设置窗横幅）的纯文案与零 Emoji 校验。
enum SecureInputTips {

    /// 活跃屏右下角点穿胶囊文案：返回 nil 表示隐藏胶囊。严格零 Emoji。
    static func badgeText(
        secureInput: Bool,
        connected: Bool,
        suspended: Bool,
        activeLayer: Int,
        frontAppName: String?,
        mouseModeActive: Bool,
        voiceActive: Bool
    ) -> String? {
        guard connected, !suspended else { return nil }
        if secureInput {
            if activeLayer != 0 {
                return "安全输入 · \(layerBadgeText(activeLayer, frontAppName: frontAppName))"
            }
            if mouseModeActive { return "安全输入 · 鼠标模式" }
            if voiceActive { return "安全输入 · 录音中" }
            return "安全输入 · 方向/OK原生 · 功能键与TV层可执行宏"
        }
        var texts: [String] = []
        if activeLayer != 0 {
            texts.append(layerBadgeText(activeLayer, frontAppName: frontAppName))
        }
        if mouseModeActive { texts.append("鼠标模式") }
        if voiceActive { texts.append("录音中") }
        return texts.isEmpty ? nil : texts.joined(separator: " · ")
    }

    /// 菜单栏状态面板状态行分段（使用 `" · "` 拼接）。严格零 Emoji。
    static func statusParts(
        connected: Bool,
        suspended: Bool,
        secureInput: Bool,
        activeLayer: Int,
        frontAppName: String?,
        mouseModeActive: Bool,
        voiceActive: Bool
    ) -> [String] {
        if !connected { return ["未连接", "长按 主页+返回 配对"] }
        if suspended { return ["已连接", "已暂停遥控"] }
        var parts = ["已连接"]
        if secureInput {
            parts.append("安全输入（支持宏）")
            if activeLayer != 0 {
                parts.append(layerBadgeText(activeLayer, frontAppName: frontAppName))
            } else if mouseModeActive {
                parts.append("鼠标模式")
            } else if voiceActive {
                parts.append("录音中")
            }
            return parts
        }
        if activeLayer != 0 {
            parts.append(layerBadgeText(activeLayer, frontAppName: frontAppName))
        } else if mouseModeActive {
            parts.append("鼠标模式")
        } else if voiceActive {
            parts.append("录音中")
        } else {
            parts.append("空闲")
        }
        return parts
    }

    /// 菜单栏图标悬浮 tooltip（与 StatusPanelView.statusParts 同源，严格零 Emoji）。
    static func tooltipText(
        degraded: Bool,
        connected: Bool,
        suspended: Bool,
        secureInput: Bool,
        activeLayer: Int,
        frontAppName: String?,
        mouseModeActive: Bool,
        voiceActive: Bool
    ) -> String {
        var parts: [String] = ["AgentController"]
        if degraded { parts.append("故障：按键通道异常，打开体检修复") }
        parts.append(contentsOf: statusParts(
            connected: connected,
            suspended: suspended,
            secureInput: secureInput,
            activeLayer: activeLayer,
            frontAppName: frontAppName,
            mouseModeActive: mouseModeActive,
            voiceActive: voiceActive
        ))
        return parts.joined(separator: " · ")
    }

    /// 安全输入基础态下的屏底非抢焦提示条：原生键说明 + 功能键动作/宏摘要 + App 控制层入口（按活跃型号动态适配）。
    static func hintBarItems(
        secureInput: Bool,
        connected: Bool,
        suspended: Bool,
        config: MappingConfig,
        profile: String,
        model: RemoteModel = .rc003
    ) -> [HintBarCatalog.Hint] {
        guard secureInput, connected, !suspended else { return [] }
        var items: [HintBarCatalog.Hint] = [
            HintBarCatalog.Hint(keys: [.up, .ok], text: "方向/OK 原生"),
            HintBarCatalog.Hint(keys: [.back], text: "删除"),
        ]
        // 优先展示绑了宏的功能键，再补其他常用功能键，总数保持简洁不拥挤
        let funcKeys: [RemoteKey] = model.isGoogleFamily
            ? [.youtube, .netflix, .home, .power]
            : [.menu, .home, .power]
        var macroHints: [HintBarCatalog.Hint] = []
        var otherHints: [HintBarCatalog.Hint] = []
        for key in funcKeys {
            guard let action = SlotResolver.binding(in: config, profile: profile, key: key)?.tap,
                  action != .none else { continue }
            let hint = HintBarCatalog.Hint(keys: [key], text: ActionSummary.describe(action))
            if case .macro = action {
                macroHints.append(hint)
            } else {
                otherHints.append(hint)
            }
        }
        items.append(contentsOf: (macroHints + otherHints).prefix(2))
        switch model {
        case .g9n9n:
            items.append(HintBarCatalog.Hint(keys: [.inputSource], text: "App 控制层（支持方向宏）"))
        case .gy3le:
            items.append(HintBarCatalog.Hint(keys: [.star], text: "App 控制层（支持方向宏）"))
        default:
            items.append(HintBarCatalog.Hint(keys: [.tv], text: "TV 层（支持方向宏）"))
        }
        return items
    }

    /// 严格零 Emoji 校验（不误判 ASCII 数字/符号及 ⌘⌥⌃⇧⏎ 等 macOS 按键字形）。
    static func containsEmoji(_ text: String) -> Bool {
        text.unicodeScalars.contains { scalar in
            if scalar.properties.isEmojiPresentation { return true }
            if scalar.value == 0xFE0F { return true }
            if (0x1F000...0x1FAFF).contains(scalar.value) { return true }
            if (0x2600...0x27BF).contains(scalar.value) { return true }
            return false
        }
    }
}
