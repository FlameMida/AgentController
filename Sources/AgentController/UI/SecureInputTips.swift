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
            return "安全输入"
        }
        var texts: [String] = []
        // 层 2（TV 专属控制模式）已有顶部灵动岛 HUD，不再由菜单栏对话气泡重复弹出提示。
        if activeLayer != 0 && activeLayer != 2 {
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
            parts.append("安全输入")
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

    /// 安全输入保护态下的屏底非抢焦可用原生键提示条（仅展示 macOS 内核真实可用的原生键，严格零 Emoji）。
    static func hintBarItems(model: RemoteModel) -> [HintBarCatalog.Hint] {
        if model.isGoogleFamily {
            return [
                HintBarCatalog.Hint(keys: [.up, .down, .left, .right], text: "移动光标"),
                HintBarCatalog.Hint(keys: [.ok], text: "确认"),
                HintBarCatalog.Hint(keys: [.volUp, .volDown, .mute], text: "音量/静音"),
                HintBarCatalog.Hint(keys: [], text: "安全输入中 · 其他键已暂停"),
            ]
        }
        return [
            HintBarCatalog.Hint(keys: [.up, .down, .left, .right], text: "移动光标"),
            HintBarCatalog.Hint(keys: [.ok], text: "确认"),
            HintBarCatalog.Hint(keys: [.volUp, .volDown], text: "调音量"),
            HintBarCatalog.Hint(keys: [], text: "安全输入中 · 其他键已暂停"),
        ]
    }

    /// 按连接/暂停态门控后返回安全输入屏底原生键提示条（未激活、未连接或已暂停返回空集）。
    static func hintBarItems(
        secureInput: Bool,
        connected: Bool,
        suspended: Bool,
        config: MappingConfig,
        profile: String,
        model: RemoteModel = .rc003
    ) -> [HintBarCatalog.Hint] {
        _ = (config, profile)
        guard secureInput, connected, !suspended else { return [] }
        return hintBarItems(model: model)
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
