import Foundation

// MARK: - 内置预设库（DESIGN §3.3「内置预设库」）
//
// 本文件只提供【静态数据 + 纯函数】，不做任何接线。所有类型均来自 Contracts.swift。
//
// ┌─────────────────────────────────────────────────────────────────────────┐
// │ 接线说明（给主会话后续做，本代理不碰 main.swift / 引擎）                    │
// └─────────────────────────────────────────────────────────────────────────┘
//
// 1) 层绑定类预设（bundleID == nil，如 aiApprovalLayer / multiAgentBindings）
//    合并进 config.profiles["global"]，其绑定全部写在 KeyBinding.layers["2"] 上，
//    即「层 2 激活时的 tap 替代」。层 1 已被 M3 默认配置（音量微调）占用，故 AI 批准层用层 2。
//
// 2) 进入 / 退出层 2（App 控制模式）的触发：v2 心智模型定为 TV 单击 = layer_toggle(2)
//    （见 defaultConfig / migrateToMentalModelV2）。预设不写 TV 的 base 槽位，
//    aiApprovalLayer 也不占 TV 的 layers["2"]——留空让 tap 回退 layerToggle(2) 以便退出模式。
//
// 3) 「长按 OK = Esc 中断」无法用当前 KeyBinding 模型在层内表达：
//    KeyBinding.layers 只提供 tap 替代，没有 per-layer 的 hold/double 槽。
//    可选接线：把 OK 的【base】hold 设为 .keyStroke("escape")（对所有层生效），
//    或后续给 Contracts 增加 per-layer 的完整槽（hold/double）。本文件不擅自改 Contracts。
//
// 4) per-app 预设（bundleID != nil，媒体 / 会议）合并进 config.profiles[bundleID]，
//    走 overlay 继承 global（DESIGN §3.3）。UI 可直接把某个 Preset 应用到用户配置。
//
// 5) apply(_:to:force:) 是 slot 级 overlay 合并：默认不覆盖用户已设好的同一槽位，
//    force=true 才覆盖。gesture / layers 字典按子键逐项合并。

/// 一个可应用到 MappingConfig 的预设。
/// - bundleID == nil：层绑定类，并入 "global"（绑定通常写在 layers 槽）。
/// - bundleID != nil：per-app profile，并入对应 bundle 覆盖层。
struct Preset {
    let id: String
    let displayName: String   // 中文，给 M5 UI 预设库页展示
    let note: String          // 中文说明 / 待实测标记 / 接线提示
    let bundleID: String?
    let bindings: [String: KeyBinding]   // 遥控键名（RemoteKey.rawValue）→ 绑定
}

enum Presets {

    // 便捷构造：一个 key_stroke 动作。
    private static func ks(_ key: String, _ mods: [String] = []) -> Action {
        .keyStroke(key: key, mods: mods)
    }

    private static func switchAndFocus(_ systemAction: String) -> Action {
        .macro(steps: [.action(.system(systemAction)), .delay(ms: 250), .action(.focusInput)])
    }

    /// 老配置升级时补齐各层内绑定；slot 级合并不会覆盖用户已有设置。
    /// v2 起系统导航键（Home/菜单/TV）的 base 槽位由 defaultConfig / v4 迁移负责，
    /// 预设不再写 menu.tap / tv 的 base 触发位（避免劫持窗口选择器与控制模式入口）。
    /// 零同按原则（DESIGN §3.1b）：OK+方向手势不进预设数据（引擎能力保留，供自配）。
    static let coreGestures = Preset(
        id: "core_gestures",
        displayName: "效率层绑定",
        note: "快捷控制层（层1）与导航层（层3）的效率绑定；TV 单击进入/退出 App 控制模式。层1 默认无入口，可自行给任意键的长按绑「临时进入层 1」。",
        bundleID: nil,
        bindings: [
            "menu": KeyBinding(layers: ["1": .system("next_app"), "3": .layerToggle(3)]),
            // 导航模式（菜单键点一下进入/退出）：切换后自动把光标送回输入位置。
            "left": KeyBinding(layers: ["1": .system("space_left"),
                                        "3": switchAndFocus("previous_app")]),
            "right": KeyBinding(layers: ["1": .system("space_right"),
                                         "3": switchAndFocus("next_app")]),
            "up": KeyBinding(layers: ["3": switchAndFocus("previous_app_window")]),
            "down": KeyBinding(layers: ["3": switchAndFocus("next_app_window")]),
            "ok": KeyBinding(layers: ["3": .focusInput]),
            "back": KeyBinding(layers: ["1": .system("previous_app"), "3": .system("space_left")]),
            "home": KeyBinding(layers: ["1": .system("show_desktop"), "2": ks("c", ["left_ctrl"]),
                                        "3": .system("space_right")]),
            "power": KeyBinding(layers: ["3": .system("show_desktop")]),
            "tv": KeyBinding(layers: ["1": .system("app_expose"), "3": .system("app_expose")]),
        ]
    )

    // MARK: - 1) AI 批准层（用户点名核心）—— 层 2 的 global 绑定集
    //
    // 五家 AI CLI（Claude Code / Codex / Gemini / aider / opencode）的审批 UI 高度一致：
    // 编号/方向选项 + Enter 确认 + Esc 拒绝/中断，Shift+Tab 切自动模式。故一套层复用。
    // 键位依据：scratchpad/feature-menu.md §1A（权威查证表）。
    static let aiApprovalLayer = Preset(
        id: "ai_approval",
        displayName: "App 控制模式 · AI 批准（通用）",
        note: """
        TV 单击进/出 App 控制模式（层2，弹操作提示 HUD）：OK=批准(Enter)、返回=Esc(拒绝/关弹窗)、\
        上下=选项导航、音量+/−=切 Agent（下一个/上一个标签 ⌘⇧]/[）、菜单=Shift+Tab 切自动模式、\
        主页键=Ctrl+C 中断，电源键=回到输入位置；再按 TV 退出。\
        适用于 Codex、Claude Code、Gemini、aider、opencode 等终端类 App。
        """,
        bundleID: nil,
        bindings: [
            "ok":      KeyBinding(layers: ["2": ks("return")]),                 // 批准 / 选中项
            "back":    KeyBinding(layers: ["2": ks("escape")]),                // 拒绝 / 关弹窗 / 中断
            "up":      KeyBinding(layers: ["2": ks("up_arrow")]),              // 选项上移
            "down":    KeyBinding(layers: ["2": ks("down_arrow")]),            // 选项下移
            "menu":    KeyBinding(layers: ["2": ks("tab", ["left_shift"])]),   // Shift+Tab 切自动模式
            "home":    KeyBinding(layers: ["2": ks("c", ["left_ctrl"])]),      // 中断当前生成/任务
            "power":   KeyBinding(layers: ["2": .focusInput]),                  // 回到输入位置
            // TV 不写层2：让 tap 回退 base 的 layerToggle(2)，保证「再按 TV 退出模式」。
            "volUp":   KeyBinding(layers: ["2": .tabJump(dir: 1, index: nil)]),   // 下一个 Agent/标签
            "volDown": KeyBinding(layers: ["2": .tabJump(dir: -1, index: nil)]),  // 上一个 Agent/标签
        ]
    )

    // MARK: - 2) 多 agent 窗口定位后批准 —— 层 2 内标签跳转
    //
    // 层 2 左/右 = 相对切标签（Ghostty / 浏览器 / VS Code 通吃 cmd+shift+[ / ]），
    // 配合 aiApprovalLayer，一个遥控管多个并行跑着的 agent：先切到目标标签，再 OK 批准。
    //
    // 「方向 + 数字直跳第 N 标签再批准」的组合宏示例（供 M5 UI 参考，未落为默认绑定）：
    //   跳到第 2 个标签并批准：
    //     {"type":"macro","steps":[
    //        {"type":"tab_jump","index":2},{"type":"delay","ms":80},{"type":"key_stroke","key":"return"}]}
    //   跳到第 3 个标签并批准：
    //     {"type":"macro","steps":[
    //        {"type":"tab_jump","index":3},{"type":"delay","ms":80},{"type":"key_stroke","key":"return"}]}
    static let multiAgentBindings = Preset(
        id: "multi_agent",
        displayName: "多 agent 定位批准",
        note: """
        App 控制模式中左/右 = 上一个/下一个标签（cmd+shift+[ / ]，Ghostty/浏览器/VS Code 通用），\
        先定位到目标 agent 标签再按 OK 批准。
        """,
        bundleID: nil,
        bindings: [
            "left":  KeyBinding(layers: ["2": .tabJump(dir: -1, index: nil)]),  // 上一个标签
            "right": KeyBinding(layers: ["2": .tabJump(dir: 1, index: nil)]),   // 下一个标签
        ]
    )

    // MARK: - 3) AI、终端与高频工作场景 per-app 预设（严守层 0 保护，全部专属操作放 TV 控制模式 layers["2"]）

    /// cmux（基于 Ghostty 的多工作区 AI Agent 终端）：工作区/标签切换 + 未读通知直达 + 分屏缩放。
    static let cmux = Preset(
        id: "term_cmux",
        displayName: "cmux",
        note: "TV 专属控制模式：上下=切换工作区(⌃⌘[/])、左右=切换 Surface 标签(⌘⇧[/])、菜单=跳至最新未读 Agent 通知(⇧⌘U)、Home=通知面板(⌘I)、电源=放大/还原分屏(⇧⌘⏎)、音量+=开关左侧边栏(⌘B)、音量-=命令面板(⇧⌘P)。",
        bundleID: SceneCatalog.cmuxID,
        bindings: [
            "up":      KeyBinding(layers: ["2": ks("left_bracket", ["left_ctrl", "left_cmd"])]),
            "down":    KeyBinding(layers: ["2": ks("right_bracket", ["left_ctrl", "left_cmd"])]),
            "left":    KeyBinding(layers: ["1": ks("left_bracket", ["left_cmd"]),
                                           "2": .tabJump(dir: -1, index: nil)]),
            "right":   KeyBinding(layers: ["1": ks("right_bracket", ["left_cmd"]),
                                           "2": .tabJump(dir: 1, index: nil)]),
            "menu":    KeyBinding(layers: ["2": ks("u", ["left_cmd", "left_shift"])]),
            "home":    KeyBinding(layers: ["2": ks("i", ["left_cmd"])]),
            "power":   KeyBinding(layers: ["2": ks("return", ["left_cmd", "left_shift"])]),
            "volUp":   KeyBinding(layers: ["2": ks("b", ["left_cmd"])]),
            "volDown": KeyBinding(layers: ["2": ks("p", ["left_cmd", "left_shift"])]),
        ]
    )

    /// Ghostty（高性能原生 macOS 终端）：提示符跳转 + 分屏管理 + 清屏。
    static let ghosttyAI = Preset(
        id: "ai_ghostty",
        displayName: "Ghostty",
        note: "长按 OK=⌃C 中断；TV 专属控制模式：上下=跳上/下一条提示符(⌘↑/↓)、左右=切标签(⌘⇧[/])、菜单=放大/还原分屏(⇧⌘⏎)、Home/电源=切上/下一分屏(⌘[/])、音量+=向右分屏(⌘D)、音量-=清屏(⌘K)。",
        bundleID: SceneCatalog.ghosttyID,
        bindings: [
            "ok":      KeyBinding(hold: ks("c", ["left_ctrl"]),
                                  layers: ["1": ks("return", ["left_cmd", "left_shift"])]),
            "up":      KeyBinding(layers: ["1": ks("up_arrow", ["left_cmd", "left_option"]),
                                           "2": ks("up_arrow", ["left_cmd"])]),
            "down":    KeyBinding(layers: ["1": ks("down_arrow", ["left_cmd", "left_option"]),
                                           "2": ks("down_arrow", ["left_cmd"])]),
            "left":    KeyBinding(layers: ["1": ks("left_bracket", ["left_cmd"]),
                                           "2": .tabJump(dir: -1, index: nil)]),
            "right":   KeyBinding(layers: ["1": ks("right_bracket", ["left_cmd"]),
                                           "2": .tabJump(dir: 1, index: nil)]),
            "menu":    KeyBinding(layers: ["2": ks("return", ["left_cmd", "left_shift"])]),
            "home":    KeyBinding(layers: ["2": ks("left_bracket", ["left_cmd"])]),
            "power":   KeyBinding(layers: ["2": ks("right_bracket", ["left_cmd"])]),
            "volUp":   KeyBinding(layers: ["2": ks("d", ["left_cmd"])]),
            "volDown": KeyBinding(layers: ["2": ks("k", ["left_cmd"])]),
        ]
    )

    /// iTerm2（经典多标签与分屏 macOS 终端）：方向分屏聚焦 + 临时最大化分屏 + 垂直分屏 + 清屏。
    static let iTerm2 = Preset(
        id: "term_iterm2",
        displayName: "iTerm2",
        note: "长按 OK=⌃C 中断；TV 专属控制模式：上下=聚焦上/下方分屏(⌥⌘↑/↓)、左右=切标签(⌘⇧[/])、菜单=临时最大化/还原分屏(⇧⌘⏎)、Home/电源=切上/下一分屏(⌘[/])、音量+=垂直分屏(⌘D)、音量-=清屏(⌘K)。",
        bundleID: SceneCatalog.iTerm2ID,
        bindings: [
            "ok":      KeyBinding(hold: ks("c", ["left_ctrl"])),
            "up":      KeyBinding(layers: ["2": ks("up_arrow", ["left_cmd", "left_option"])]),
            "down":    KeyBinding(layers: ["2": ks("down_arrow", ["left_cmd", "left_option"])]),
            "left":    KeyBinding(layers: ["2": .tabJump(dir: -1, index: nil)]),
            "right":   KeyBinding(layers: ["2": .tabJump(dir: 1, index: nil)]),
            "menu":    KeyBinding(layers: ["2": ks("return", ["left_cmd", "left_shift"])]),
            "home":    KeyBinding(layers: ["2": ks("left_bracket", ["left_cmd"])]),
            "power":   KeyBinding(layers: ["2": ks("right_bracket", ["left_cmd"])]),
            "volUp":   KeyBinding(layers: ["2": ks("d", ["left_cmd"])]),
            "volDown": KeyBinding(layers: ["2": ks("k", ["left_cmd"])]),
        ]
    )

    /// ChatGPT macOS 桌面版（严守层 0 保护，App 专属控制动作均放层 2）。
    static let chatGPT = Preset(
        id: "ai_chatgpt_desktop",
        displayName: "ChatGPT App",
        note: "TV 专属控制模式：返回=停止生成(⌘.)、上下=长回复翻页(PageUp/Down)、左右=历史会话后退/前进(⌘[/])、菜单=搜索历史(⌘K)、Home=新建聊天(⌘N)、电源=复制最后回复(⇧⌘C)、音量+=开关侧边栏(⇧⌘S)、音量-=聚焦输入框(⌘L)。",
        bundleID: SceneCatalog.chatGPTAppID,
        bindings: [
            "ok":      KeyBinding(tap: ks("return")),
            "back":    KeyBinding(layers: ["2": ks("period", ["left_cmd"])]),
            "up":      KeyBinding(layers: ["2": ks("page_up")]),
            "down":    KeyBinding(layers: ["2": ks("page_down")]),
            "left":    KeyBinding(layers: ["2": ks("left_bracket", ["left_cmd"])]),
            "right":   KeyBinding(layers: ["2": ks("right_bracket", ["left_cmd"])]),
            "home":    KeyBinding(layers: ["2": ks("n", ["left_cmd"])]),
            "menu":    KeyBinding(layers: ["2": ks("k", ["left_cmd"])]),
            "power":   KeyBinding(layers: ["2": ks("c", ["left_cmd", "left_shift"])]),
            "volUp":   KeyBinding(layers: ["2": ks("s", ["left_cmd", "left_shift"])]),
            "volDown": KeyBinding(layers: ["2": ks("l", ["left_cmd"])]),
        ]
    )

    static let codexDesktop = Preset(
        id: "ai_codex_desktop",
        displayName: "Codex 桌面版",
        note: "TV 专属控制模式：上下=浏览任务、左右=切任务标签(⌘⇧[/])、菜单=命令菜单(⌘K)、Home=新建任务(⌘N)、电源=聚焦输入框、音量+=开关侧边栏(⌘B)、音量-=复制输出(⇧⌘C)。",
        bundleID: "com.openai.codex",
        bindings: [
            "ok":      KeyBinding(tap: ks("return")),
            "left":    KeyBinding(layers: ["2": .tabJump(dir: -1, index: nil)]),
            "right":   KeyBinding(layers: ["2": .tabJump(dir: 1, index: nil)]),
            "menu":    KeyBinding(layers: ["2": ks("k", ["left_cmd"])]),
            "home":    KeyBinding(layers: ["2": ks("n", ["left_cmd"])]),
            "power":   KeyBinding(layers: ["2": .focusInput]),
            "volUp":   KeyBinding(layers: ["2": ks("b", ["left_cmd"])]),
            "volDown": KeyBinding(layers: ["2": ks("c", ["left_cmd", "left_shift"])]),
        ]
    )

    static let chrome = Preset(
        id: "browser_chrome",
        displayName: "Google Chrome",
        note: "TV 专属控制模式：返回=页面后退(⌘[)、上下=页面翻页(PageUp/Down)、左右=切标签(⌘⇧[/])、菜单=搜索所有标签(⇧⌘A)、Home=地址栏(⌘L)、电源=刷新页面(⌘R)、音量+=页面前进(⌘])、音量-=关闭标签(⌘W)。",
        bundleID: SceneCatalog.chromeID,
        bindings: [
            "ok":      KeyBinding(tap: ks("return")),
            "back":    KeyBinding(layers: ["2": ks("left_bracket", ["left_cmd"])]),
            "up":      KeyBinding(layers: ["2": ks("page_up")]),
            "down":    KeyBinding(layers: ["2": ks("page_down")]),
            "left":    KeyBinding(layers: ["2": .tabJump(dir: -1, index: nil)]),
            "right":   KeyBinding(layers: ["2": .tabJump(dir: 1, index: nil)]),
            "menu":    KeyBinding(layers: ["2": ks("a", ["left_cmd", "left_shift"])]),
            "home":    KeyBinding(layers: ["2": ks("l", ["left_cmd"])]),
            "power":   KeyBinding(layers: ["2": ks("r", ["left_cmd"])]),
            "volUp":   KeyBinding(layers: ["2": ks("right_bracket", ["left_cmd"])]),
            "volDown": KeyBinding(layers: ["2": ks("w", ["left_cmd"])]),
        ]
    )

    static let claudeDesktop = Preset(
        id: "ai_claude_desktop",
        displayName: "Claude Desktop",
        note: "TV 专属控制模式：返回=停止生成(Esc)、上下=长回复翻页(PageUp/Down)、左右=历史后退/前进(⌘[/])、菜单=快捷搜索(⌘K)、Home=新建对话(⌘N)、电源=复制最后回复(⇧⌘C)、音量+=开关侧边栏(⇧⌘S)、音量-=聚焦输入框。",
        bundleID: SceneCatalog.claudeDesktopID,
        bindings: [
            "ok":      KeyBinding(tap: ks("return")),
            "back":    KeyBinding(layers: ["2": ks("escape")]),
            "up":      KeyBinding(layers: ["2": ks("page_up")]),
            "down":    KeyBinding(layers: ["2": ks("page_down")]),
            "left":    KeyBinding(layers: ["2": ks("left_bracket", ["left_cmd"])]),
            "right":   KeyBinding(layers: ["2": ks("right_bracket", ["left_cmd"])]),
            "home":    KeyBinding(layers: ["2": ks("n", ["left_cmd"])]),
            "menu":    KeyBinding(layers: ["2": ks("k", ["left_cmd"])]),
            "power":   KeyBinding(layers: ["2": ks("c", ["left_cmd", "left_shift"])]),
            "volUp":   KeyBinding(layers: ["2": ks("s", ["left_cmd", "left_shift"])]),
            "volDown": KeyBinding(layers: ["2": .focusInput]),
        ]
    )

    // MARK: - 3b) 7 款主流 AI Agent 复合 / 桌面场景预设（严守层 0 保护）

    static let claudeCode = Preset(
        id: "scene_claude_code",
        displayName: "Claude Code",
        note: "命中终端前台 claude 子进程或 Hooks 联动；TV 专属控制模式：OK=批准(Return)、返回=拒绝/打断(Esc)、菜单=切换权限模式(⇧Tab)、Home=展开工具与推理(⌃O)、电源=中断/清行(⌃C)、音量+=任务清单(⌃T)、音量-=后台运行任务(⌃B)。",
        bundleID: SceneCatalog.claudeCodeID,
        bindings: [
            "ok":      KeyBinding(layers: ["2": ks("return")]),
            "back":    KeyBinding(layers: ["2": ks("escape")]),
            "menu":    KeyBinding(layers: ["2": ks("tab", ["left_shift"])]),
            "home":    KeyBinding(layers: ["2": ks("o", ["left_ctrl"])]),
            "power":   KeyBinding(layers: ["2": ks("c", ["left_ctrl"])]),
            "volUp":   KeyBinding(layers: ["2": ks("t", ["left_ctrl"])]),
            "volDown": KeyBinding(layers: ["2": ks("b", ["left_ctrl"])]),
        ]
    )

    static let codexCLI = Preset(
        id: "scene_codex_cli",
        displayName: "Codex CLI",
        note: "命中终端前台 codex 子进程；TV 专属控制模式：OK=批准/确认(Return)、返回=拒绝/取消(Esc)、菜单=排队追加指令(Tab)、Home=复制最新输出(⌃O)、电源=中断会话(⌃C)、音量+=搜索历史提示(⌃R)、音量-=清屏保对话(⌃L)。",
        bundleID: SceneCatalog.codexCLIID,
        bindings: [
            "ok":      KeyBinding(layers: ["2": ks("return")]),
            "back":    KeyBinding(layers: ["2": ks("escape")]),
            "menu":    KeyBinding(layers: ["2": ks("tab")]),
            "home":    KeyBinding(layers: ["2": ks("o", ["left_ctrl"])]),
            "power":   KeyBinding(layers: ["2": ks("c", ["left_ctrl"])]),
            "volUp":   KeyBinding(layers: ["2": ks("r", ["left_ctrl"])]),
            "volDown": KeyBinding(layers: ["2": ks("l", ["left_ctrl"])]),
        ]
    )

    static let antigravity = Preset(
        id: "scene_antigravity",
        displayName: "Antigravity",
        note: "适配 Antigravity 桌面 App/IDE；TV 专属控制模式：OK=批准等待中的 Agent 步骤(⌥⏎)、返回=取消(Esc)、菜单=搜索对话(⌘K)、Home=命令面板(⇧⌘P)、电源=聚焦对话框/引用(⌘L)、音量+=开关终端(⌘J)、音量-=开关侧边栏(⌘B)。",
        bundleID: SceneCatalog.antigravityID,
        bindings: [
            "ok":      KeyBinding(layers: ["2": ks("return", ["left_option"])]),
            "back":    KeyBinding(layers: ["2": ks("escape")]),
            "menu":    KeyBinding(layers: ["2": ks("k", ["left_cmd"])]),
            "home":    KeyBinding(layers: ["2": ks("p", ["left_cmd", "left_shift"])]),
            "power":   KeyBinding(layers: ["2": ks("l", ["left_cmd"])]),
            "volUp":   KeyBinding(layers: ["2": ks("j", ["left_cmd"])]),
            "volDown": KeyBinding(layers: ["2": ks("b", ["left_cmd"])]),
        ]
    )

    static let antigravityCLI = Preset(
        id: "scene_antigravity_cli",
        displayName: "Antigravity CLI",
        note: "命中终端前台 agy 子进程；TV 专属控制模式：OK=批准(Return)、返回=拒绝/取消(Esc)、菜单=切换执行模式(⇧Tab)、Home=查看 Artifact(⌃R)、电源=展开/折叠步骤(⌃O)、音量+=跳至等待子代理(⌥J)、音量-=批准等待子代理(⌃K)。",
        bundleID: SceneCatalog.antigravityCLIID,
        bindings: [
            "ok":      KeyBinding(layers: ["2": ks("return")]),
            "back":    KeyBinding(layers: ["2": ks("escape")]),
            "menu":    KeyBinding(layers: ["2": ks("tab", ["left_shift"])]),
            "home":    KeyBinding(layers: ["2": ks("r", ["left_ctrl"])]),
            "power":   KeyBinding(layers: ["2": ks("o", ["left_ctrl"])]),
            "volUp":   KeyBinding(layers: ["2": ks("j", ["left_option"])]),
            "volDown": KeyBinding(layers: ["2": ks("k", ["left_ctrl"])]),
        ]
    )

    static let piAgent = Preset(
        id: "scene_pi_agent",
        displayName: "Pi Coding Agent",
        note: "命中终端前台 pi 子进程；TV 专属控制模式：OK=追加追问(⌥⏎)、返回=中断回合(Esc)、菜单=思考深度(⇧Tab)、Home=展开工具输出(⌃O)、电源=清空输入/退出(⌃C)、音量+=切换模型(⌃L)、音量-=外部编辑器(⌃G)。",
        bundleID: SceneCatalog.piAgentID,
        bindings: [
            "ok":      KeyBinding(layers: ["2": ks("return", ["left_option"])]),
            "back":    KeyBinding(layers: ["2": ks("escape")]),
            "menu":    KeyBinding(layers: ["2": ks("tab", ["left_shift"])]),
            "home":    KeyBinding(layers: ["2": ks("o", ["left_ctrl"])]),
            "power":   KeyBinding(layers: ["2": ks("c", ["left_ctrl"])]),
            "volUp":   KeyBinding(layers: ["2": ks("l", ["left_ctrl"])]),
            "volDown": KeyBinding(layers: ["2": ks("g", ["left_ctrl"])]),
        ]
    )

    // MARK: - 3c) 4 款音乐播放器官方场景预设

    static let spotify = Preset(
        id: "music_spotify",
        displayName: "Spotify",
        note: "前台 OK=播放/暂停(Space)；TV 专属控制模式：播停/上下首/独立调音均走后台定向控制，返回=循环模式(⌥R)、菜单=喜欢曲目(⌥⇧B)、Home=随机播放(⌥S)、电源=快捷搜歌(⌘K)。",
        bundleID: SceneCatalog.spotifyID,
        bindings: [
            "ok":      KeyBinding(tap: ks("space"),
                                  layers: ["2": .system("spotify_play_pause")]),
            "back":    KeyBinding(layers: ["2": ks("r", ["left_option"])]),
            "left":    KeyBinding(layers: ["2": .system("spotify_prev")]),
            "right":   KeyBinding(layers: ["2": .system("spotify_next")]),
            "up":      KeyBinding(layers: ["2": .system("spotify_volume_up")]),
            "down":    KeyBinding(layers: ["2": .system("spotify_volume_down")]),
            "menu":    KeyBinding(layers: ["2": ks("b", ["left_option", "left_shift"])]),
            "home":    KeyBinding(layers: ["2": ks("s", ["left_option"])]),
            "power":   KeyBinding(layers: ["2": ks("k", ["left_cmd"])]),
            "volUp":   KeyBinding(layers: ["2": .system("spotify_volume_up")]),
            "volDown": KeyBinding(layers: ["2": .system("spotify_volume_down")]),
        ]
    )

    static let youtubeMusic = Preset(
        id: "music_yt_music",
        displayName: "YouTube Music",
        note: "匹配 YouTube Music 独立壳或浏览器标签；TV 专属控制模式：OK=播停、返回=静音(M)、左右=上一首(⇧P)/下一首(⇧N)、上下=喜欢(+)/不喜欢(_)、菜单=随机(S)、Home=循环(R)、电源=队列视图(Q)、音量±=系统音量。",
        bundleID: SceneCatalog.youtubeMusicID,
        bindings: [
            "ok":      KeyBinding(tap: ks("space"),
                                  layers: ["2": .system("play_pause")]),
            "back":    KeyBinding(layers: ["2": ks("m")]),
            "left":    KeyBinding(layers: ["2": ks("p", ["left_shift"])]),
            "right":   KeyBinding(layers: ["2": ks("n", ["left_shift"])]),
            "up":      KeyBinding(layers: ["2": ks("equal", ["left_shift"])]),
            "down":    KeyBinding(layers: ["2": ks("minus", ["left_shift"])]),
            "menu":    KeyBinding(layers: ["2": ks("s")]),
            "home":    KeyBinding(layers: ["2": ks("r")]),
            "power":   KeyBinding(layers: ["2": ks("q")]),
            "volUp":   KeyBinding(layers: ["2": .system("volume_up")]),
            "volDown": KeyBinding(layers: ["2": .system("volume_down")]),
        ]
    )

    static let qqMusic = Preset(
        id: "music_qq_music",
        displayName: "QQ音乐",
        note: "前台 OK=播放/暂停(Space)；TV 专属控制模式：OK/左右=播停与切歌(系统媒体键)、上下/音量±=系统音量、菜单=桌面歌词(⌃⌥L)、Home=喜欢歌曲(⌘L)、电源=搜索歌曲(⌘F)。",
        bundleID: SceneCatalog.qqMusicID,
        bindings: [
            "ok":      KeyBinding(tap: ks("space"),
                                  layers: ["2": .system("play_pause")]),
            "up":      KeyBinding(layers: ["2": .system("volume_up")]),
            "down":    KeyBinding(layers: ["2": .system("volume_down")]),
            "left":    KeyBinding(layers: ["2": .system("prev")]),
            "right":   KeyBinding(layers: ["2": .system("next")]),
            "menu":    KeyBinding(layers: ["2": ks("l", ["left_ctrl", "left_option"])]),
            "home":    KeyBinding(layers: ["2": ks("l", ["left_cmd"])]),
            "power":   KeyBinding(layers: ["2": ks("f", ["left_cmd"])]),
            "volUp":   KeyBinding(layers: ["2": .system("volume_up")]),
            "volDown": KeyBinding(layers: ["2": .system("volume_down")]),
        ]
    )

    static let neteaseMusic = Preset(
        id: "music_netease_music",
        displayName: "网易云音乐",
        note: "前台 OK=播放/暂停(Space)；TV 专属控制模式：OK/左右=播停与切歌(系统媒体键)、上下/音量±=系统音量、菜单=桌面歌词(⌘⌥R)、Home=红心收藏(⌘L)、电源=迷你模式(⌃⌘M)。",
        bundleID: SceneCatalog.neteaseMusicID,
        bindings: [
            "ok":      KeyBinding(tap: ks("space"),
                                  layers: ["2": .system("play_pause")]),
            "up":      KeyBinding(layers: ["2": .system("volume_up")]),
            "down":    KeyBinding(layers: ["2": .system("volume_down")]),
            "left":    KeyBinding(layers: ["2": .system("prev")]),
            "right":   KeyBinding(layers: ["2": .system("next")]),
            "menu":    KeyBinding(layers: ["2": ks("r", ["left_cmd", "left_option"])]),
            "home":    KeyBinding(layers: ["2": ks("l", ["left_cmd"])]),
            "power":   KeyBinding(layers: ["2": ks("m", ["left_ctrl", "left_cmd"])]),
            "volUp":   KeyBinding(layers: ["2": .system("volume_up")]),
            "volDown": KeyBinding(layers: ["2": .system("volume_down")]),
        ]
    )

    static let safari = Preset(
        id: "browser_safari",
        displayName: "Safari",
        note: "TV 专属控制模式：返回=页面后退(⌘[)、上下=翻页(PageUp/Down)、左右=切标签(⌘⇧[/])、菜单=阅读器视图(⇧⌘R)、Home=地址栏(⌘L)、电源=刷新页面(⌘R)、音量+=页面前进(⌘])、音量-=关闭标签(⌘W)。",
        bundleID: "com.apple.Safari",
        bindings: [
            "ok":      KeyBinding(tap: ks("return")),
            "back":    KeyBinding(layers: ["2": ks("left_bracket", ["left_cmd"])]),
            "up":      KeyBinding(layers: ["2": ks("page_up")]),
            "down":    KeyBinding(layers: ["2": ks("page_down")]),
            "left":    KeyBinding(layers: ["2": .tabJump(dir: -1, index: nil)]),
            "right":   KeyBinding(layers: ["2": .tabJump(dir: 1, index: nil)]),
            "menu":    KeyBinding(layers: ["2": ks("r", ["left_cmd", "left_shift"])]),
            "home":    KeyBinding(layers: ["2": ks("l", ["left_cmd"])]),
            "power":   KeyBinding(layers: ["2": ks("r", ["left_cmd"])]),
            "volUp":   KeyBinding(layers: ["2": ks("right_bracket", ["left_cmd"])]),
            "volDown": KeyBinding(layers: ["2": ks("w", ["left_cmd"])]),
        ]
    )

    /// 微信 Mac（严守层 0 保护，所有导航/跳转动作统一落入 TV 控制模式 layers["2"]）。
    static let weChat = Preset(
        id: "chat_wechat",
        displayName: "微信",
        note: "OK=发送；TV 专属控制模式：上下=切换会话/消息、左右=聊天记录翻页(PageUp/Down)、Home=全局搜索(⌘F)、电源=下一条未读消息(⌘G)、菜单=一键切到文件传输助手(宏)、音量±=调节播放音量。",
        bundleID: "com.tencent.xinWeChat",
        bindings: [
            "ok":      KeyBinding(tap: ks("return")),
            "left":    KeyBinding(layers: ["2": ks("page_up")]),
            "right":   KeyBinding(layers: ["2": ks("page_down")]),
            "home":    KeyBinding(layers: ["2": ks("f", ["left_cmd"])]),
            "power":   KeyBinding(layers: ["2": ks("g", ["left_cmd"])]),
            "menu":    KeyBinding(layers: ["2": fileTransferMacro]),
            "volUp":   KeyBinding(layers: ["2": .system("volume_up")]),
            "volDown": KeyBinding(layers: ["2": .system("volume_down")]),
        ]
    )

    /// 微信「切到文件传输助手」宏：聚焦搜索 → 键入名称 → 回车（vibe 调研 §4.3）。
    private static let fileTransferMacro: Action = .macro(steps: [
        .action(ks("f", ["left_cmd"])),
        .delay(ms: 300),
        .text("文件传输助手"),
        .delay(ms: 400),
        .action(ks("return")),
    ])

    static let agentPresets: [Preset] = [
        claudeCode, claudeDesktop, codexCLI, chatGPT, antigravity, antigravityCLI, piAgent,
    ]
    static let musicPresets: [Preset] = [
        spotify, youtubeMusic, qqMusic, neteaseMusic,
    ]
    static let terminalPresets: [Preset] = [
        cmux, ghosttyAI, iTerm2,
    ]
    /// 16 个官方内置场景（与 SceneCatalog.all 一一对应：7 Agent + 4 音乐 + Chrome/飞书/cmux/Ghostty/iTerm2）。
    static let officialScenes: [Preset] = agentPresets + musicPresets + [chrome, feishu] + terminalPresets

    static let workPresets: [Preset] = agentPresets + musicPresets + terminalPresets + [
        codexDesktop, chrome, safari, weChat,
    ]

    // MARK: - 4) 媒体 + 演示 per-app 预设（严守层 0 保护，完整专属 TV 控制模式）

    /// IINA 播放器（快捷键核实自 IINA.app 内置 iina-default-input.conf）。
    static let iina = Preset(
        id: "media_iina",
        displayName: "IINA 播放器",
        note: "前台 OK=播停(Space)；TV 专属控制模式：OK=播停(Space)、返回=退全屏(Esc)、左右=快退/快进 5 秒(←/→)、上下=音量±5%(↑/↓)、菜单=循环字幕轨(⌃⌘S)、Home=全屏开关(⌃⌘F)、电源=画中画(⌃⌘P)、音量±=倍速微调(⌥⌘]/⌥⌘[)。",
        bundleID: "com.colliderli.iina",
        bindings: [
            "ok":      KeyBinding(tap: ks("space"),
                                  layers: ["2": ks("space")]),
            "back":    KeyBinding(layers: ["2": ks("escape")]),
            "up":      KeyBinding(layers: ["2": ks("up_arrow")]),
            "down":    KeyBinding(layers: ["2": ks("down_arrow")]),
            "left":    KeyBinding(layers: ["2": ks("left_arrow")]),
            "right":   KeyBinding(layers: ["2": ks("right_arrow")]),
            "menu":    KeyBinding(layers: ["2": ks("s", ["left_ctrl", "left_cmd"])]),
            "home":    KeyBinding(layers: ["2": ks("f", ["left_ctrl", "left_cmd"])]),
            "power":   KeyBinding(layers: ["2": ks("p", ["left_ctrl", "left_cmd"])]),
            "volUp":   KeyBinding(layers: ["2": ks("right_bracket", ["left_option", "left_cmd"])]),
            "volDown": KeyBinding(layers: ["2": ks("left_bracket", ["left_option", "left_cmd"])]),
        ]
    )

    /// VLC 播放器（快捷键核实自 VLC macOS 官方默认键表）。
    static let vlc = Preset(
        id: "media_vlc",
        displayName: "VLC 播放器",
        note: "前台 OK=播停(Space)；TV 专属控制模式：OK=播停(Space)、返回=退全屏(Esc)、左右=快退/快进 10 秒(⌥⌘←/→)、上下=音量±(⌘↑/↓)、菜单=切换字幕轨(S)、Home=全屏开关(⌘F)、电源=静音(M)、音量±=倍速加快/减慢(⌘=/⌘-)。",
        bundleID: "org.videolan.vlc",
        bindings: [
            "ok":      KeyBinding(tap: ks("space"),
                                  layers: ["2": ks("space")]),
            "back":    KeyBinding(layers: ["2": ks("escape")]),
            "up":      KeyBinding(layers: ["2": ks("up_arrow", ["left_cmd"])]),
            "down":    KeyBinding(layers: ["2": ks("down_arrow", ["left_cmd"])]),
            "left":    KeyBinding(layers: ["2": ks("left_arrow", ["left_cmd", "left_option"])]),
            "right":   KeyBinding(layers: ["2": ks("right_arrow", ["left_cmd", "left_option"])]),
            "menu":    KeyBinding(layers: ["2": ks("s")]),
            "home":    KeyBinding(layers: ["2": ks("f", ["left_cmd"])]),
            "power":   KeyBinding(layers: ["2": ks("m")]),
            "volUp":   KeyBinding(layers: ["2": ks("equal", ["left_cmd"])]),
            "volDown": KeyBinding(layers: ["2": ks("minus", ["left_cmd"])]),
        ]
    )

    /// Keynote 演示（快捷键核实自 Apple Keynote 官方演讲指南）。
    static let keynote = Preset(
        id: "present_keynote",
        displayName: "Keynote 演示",
        note: "前台 OK=下一页(Space)；TV 专属控制模式：OK=下一页(Space)、返回=结束放映(Esc)、左右/上下=上一页/下一页、Home=开始播放(⌥⌘P)、菜单=黑屏暂停(B)、电源=白屏暂停(W)、音量+=显示/隐藏指针(C)、音量-=互换演讲者屏幕(X)。",
        bundleID: "com.apple.iWork.Keynote",
        bindings: [
            "ok":      KeyBinding(tap: ks("space"),
                                  layers: ["2": ks("space")]),
            "back":    KeyBinding(layers: ["2": ks("escape")]),
            "up":      KeyBinding(layers: ["2": ks("up_arrow")]),
            "down":    KeyBinding(layers: ["2": ks("down_arrow")]),
            "left":    KeyBinding(layers: ["2": ks("left_arrow")]),
            "right":   KeyBinding(layers: ["2": ks("right_arrow")]),
            "home":    KeyBinding(layers: ["2": ks("p", ["left_cmd", "left_option"])]),
            "menu":    KeyBinding(layers: ["2": ks("b")]),
            "power":   KeyBinding(layers: ["2": ks("w")]),
            "volUp":   KeyBinding(layers: ["2": ks("c")]),
            "volDown": KeyBinding(layers: ["2": ks("x")]),
        ]
    )

    /// PowerPoint 演示（快捷键核实自 Microsoft PowerPoint macOS 官方放映指南）。
    static let powerpoint = Preset(
        id: "present_powerpoint",
        displayName: "PowerPoint 演示",
        note: "前台 OK=下一页(Space)；TV 专属控制模式：OK=下一页(Space)、返回=结束放映(Esc)、左右/上下=上一页/下一页、Home=从头放映(⇧⌘⏎)、菜单=黑屏暂停(B)、电源=白屏暂停(W)、音量+=激光笔开关(⌘L)、音量-=演讲者视图(⌥⏎)。",
        bundleID: "com.microsoft.Powerpoint",
        bindings: [
            "ok":      KeyBinding(tap: ks("space"),
                                  layers: ["2": ks("space")]),
            "back":    KeyBinding(layers: ["2": ks("escape")]),
            "up":      KeyBinding(layers: ["2": ks("up_arrow")]),
            "down":    KeyBinding(layers: ["2": ks("down_arrow")]),
            "left":    KeyBinding(layers: ["2": ks("left_arrow")]),
            "right":   KeyBinding(layers: ["2": ks("right_arrow")]),
            "home":    KeyBinding(layers: ["2": ks("return", ["left_cmd", "left_shift"])]),
            "menu":    KeyBinding(layers: ["2": ks("b")]),
            "power":   KeyBinding(layers: ["2": ks("w")]),
            "volUp":   KeyBinding(layers: ["2": ks("l", ["left_cmd"])]),
            "volDown": KeyBinding(layers: ["2": ks("return", ["left_option"])]),
        ]
    )

    static let mediaPresets: [Preset] = [iina, vlc, keynote, powerpoint]

    // MARK: - 5) 会议急救预设（绝不占用 TV 键，全部会议控制放 TV 专属控制模式 layers["2"]）

    /// Zoom 会议（快捷键核实自 support.zoom.com macOS 官方文档）。
    static let zoom = Preset(
        id: "meeting_zoom",
        displayName: "Zoom 会议",
        note: "TV 专属控制模式：OK=麦克风静音/取消(⇧⌘A)、菜单=开关摄像头(⇧⌘V)、Home=举手/放下(⌥Y)、电源=共享屏幕(⇧⌘S)、上下=画廊翻页(⌃P/⌃N)、左右=切换视图(⇧⌘W)/全屏(⇧⌘F)、音量+=聊天面板(⇧⌘H)、音量-=参会人列表(⌘U)。",
        bundleID: "us.zoom.xos",
        bindings: [
            "ok":      KeyBinding(layers: ["2": ks("a", ["left_cmd", "left_shift"])]),
            "back":    KeyBinding(layers: ["2": ks("escape")]),
            "up":      KeyBinding(layers: ["2": ks("p", ["left_ctrl"])]),
            "down":    KeyBinding(layers: ["2": ks("n", ["left_ctrl"])]),
            "left":    KeyBinding(layers: ["2": ks("w", ["left_cmd", "left_shift"])]),
            "right":   KeyBinding(layers: ["2": ks("f", ["left_cmd", "left_shift"])]),
            "menu":    KeyBinding(layers: ["2": ks("v", ["left_cmd", "left_shift"])]),
            "home":    KeyBinding(layers: ["2": ks("y", ["left_option"])]),
            "power":   KeyBinding(layers: ["2": ks("s", ["left_cmd", "left_shift"])]),
            "volUp":   KeyBinding(layers: ["2": ks("h", ["left_cmd", "left_shift"])]),
            "volDown": KeyBinding(layers: ["2": ks("u", ["left_cmd"])]),
        ]
    )

    /// 腾讯会议（全部会议高频操作纳入 TV 专属控制模式，TV 键回归全局模式入口）。
    static let tencentMeeting = Preset(
        id: "meeting_tencent",
        displayName: "腾讯会议",
        note: "TV 专属控制模式：OK=麦克风静音/取消(⇧⌘A)、菜单=开关摄像头(⇧⌘V)、Home=举手/放下(⌥Y)、电源=共享屏幕(⇧⌘S)、左右=切换视图(⇧⌘W)/全屏(⇧⌘F)、上下/音量±=调节会议音量（可在腾讯会议设置→快捷键中微调对齐）。",
        bundleID: "com.tencent.meeting",
        bindings: [
            "ok":      KeyBinding(layers: ["2": ks("a", ["left_cmd", "left_shift"])]),
            "back":    KeyBinding(layers: ["2": ks("escape")]),
            "up":      KeyBinding(layers: ["2": .system("volume_up")]),
            "down":    KeyBinding(layers: ["2": .system("volume_down")]),
            "left":    KeyBinding(layers: ["2": ks("w", ["left_cmd", "left_shift"])]),
            "right":   KeyBinding(layers: ["2": ks("f", ["left_cmd", "left_shift"])]),
            "menu":    KeyBinding(layers: ["2": ks("v", ["left_cmd", "left_shift"])]),
            "home":    KeyBinding(layers: ["2": ks("y", ["left_option"])]),
            "power":   KeyBinding(layers: ["2": ks("s", ["left_cmd", "left_shift"])]),
            "volUp":   KeyBinding(layers: ["2": .system("volume_up")]),
            "volDown": KeyBinding(layers: ["2": .system("volume_down")]),
        ]
    )

    /// 飞书：聊天与会议合成同一 profile（com.electron.lark），全部专属操作入 TV 控制模式。
    static let feishu = Preset(
        id: "chat_feishu",
        displayName: "飞书",
        note: "OK=发送(⌘+Enter)；TV 专属控制模式：左右=会话后退/前进(⌘[/])、菜单=会议麦克风静音(⌥⇧D)、Home=全局搜索(⌘K)、电源=会议开关摄像头(⇧⌘V)、音量+=跳至下一未读会话(⇧⌘↓)、音量-=完成/归档当前会话(⌘D)。",
        bundleID: "com.electron.lark",
        bindings: [
            "ok":      KeyBinding(tap: ks("return", ["left_cmd"])),
            "left":    KeyBinding(layers: ["2": ks("left_bracket", ["left_cmd"])]),
            "right":   KeyBinding(layers: ["2": ks("right_bracket", ["left_cmd"])]),
            "menu":    KeyBinding(layers: ["2": ks("d", ["left_option", "left_shift"])]),
            "home":    KeyBinding(layers: ["2": ks("k", ["left_cmd"])]),
            "power":   KeyBinding(layers: ["2": ks("v", ["left_cmd", "left_shift"])]),
            "volUp":   KeyBinding(layers: ["2": ks("down_arrow", ["left_cmd", "left_shift"])]),
            "volDown": KeyBinding(layers: ["2": ks("d", ["left_cmd"])]),
        ]
    )

    static let meetingPresets: [Preset] = [zoom, tencentMeeting, feishu]

    // MARK: - 汇总
    static let layerPresets: [Preset] = [coreGestures, aiApprovalLayer, multiAgentBindings]
    static let all: [Preset] = workPresets + layerPresets + mediaPresets + meetingPresets

    // MARK: - apply：slot 级 overlay 合并
    //
    /// 把一个预设合并进配置。bundleID==nil 并入 "global"，否则并入对应 bundle 覆盖层。
    /// 默认不覆盖用户已设好的同一槽位（tap/hold/double/单个 gesture 方向/单个 layer）；
    /// force=true 时预设值一律覆盖。目标 profile / 目标键不存在则创建。
    static func apply(_ preset: Preset, to config: inout MappingConfig, force: Bool = false) {
        let profileKey = preset.bundleID ?? "global"
        var profile = config.profiles[profileKey] ?? [:]
        for (remoteKey, presetBinding) in preset.bindings {
            var existing = profile[remoteKey] ?? KeyBinding()
            SlotResolver.mergeInto(presetBinding, dst: &existing, force: force)
            profile[remoteKey] = existing
        }
        config.profiles[profileKey] = profile
    }

    // MARK: - selfCheck 支撑：遍历预设内所有 Action
    /// 展平一个 KeyBinding 的全部动作（含 gesture / layers 值），供键名查证。
    static func actions(in binding: KeyBinding) -> [Action] {
        var out: [Action] = []
        if let a = binding.tap { out.append(a) }
        if let a = binding.hold { out.append(a) }
        if let a = binding.double { out.append(a) }
        binding.gesture?.values.forEach { out.append($0) }
        binding.layers?.values.forEach { out.append($0) }
        return out
    }
}
