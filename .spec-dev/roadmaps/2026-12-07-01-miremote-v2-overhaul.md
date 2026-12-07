---
spec_dev_roadmap:
  version: 1
  project: miremote-v2-overhaul
  status: active
---

# MiRemote 全仓架构升级与交互重设计 Roadmap

## 目标

在全程基于 GitHub Actions CI（本地无 Xcode）的工程约束下，全面接管并重构 MiRemote 的核心按键/安全输入引擎、多语音工具与 BlackHole 内置安装更新链路、主流 Agent 与音乐播放器场景体系，以及全窗体 UI/UX 与场景弹窗编辑交互。由于需求横跨 CI 工具链、HID/CGEvent 核心状态机、CoreAudio/输入法与安装提权、第三方生态集成与全界面重设计四个耦合度低但有严格上下游依赖的子系统，必须拆分为独立子项目逐个验收交付。

## 分解边界

按「依赖层次 + 独立子系统」切分：先打通无本地 Xcode 下的云端 CI 编译/诊断/打包门禁并夯实核心按键与 Secure Input 引擎根基（#1），再并行或依次落地彼此正交的语音/BlackHole 子系统（#2）与 Agent/音乐场景子系统（#3），最后在底层数据模型与运行时契约全部定型后一次性完成全窗体 UI/UX 重设计与场景独立弹窗编辑（#4），避免上层界面因底层契约演进反复返工。

## 子项目

| # | 子项目 | 范围（一句话） | 依赖 | 状态 | 特性目录 |
|---|--------|--------------|------|------|---------|
| 1 | CI 云端基建与核心引擎重构 | 补齐纯 GitHub Actions 编译/自检注解/打包门禁与测试包工件，重构按键状态机与盲操逻辑，修复线程/自环/AX 超时隐患并实现 Secure Input 宏触发与输入兼容。 | — | pending | — |
| 2 | 多语音工具解耦与 BlackHole 内置安装更新 | 解耦豆包硬编码以自由选择语音输入工具（兼容豆包输入法、Chatterfly、网易叭哥说与自定义），修复音频链路隐患，内置 BlackHole 2ch 安装流程与上游版本自动检测更新机制。 | #1 | pending | — |
| 3 | 主流 Agent 与音乐播放器场景体系 | 扩展终端/桌面复合场景匹配与事件联动，修复内置预设失效断层，内置 7 款主流 Agent（claude code、claude desktop、codex cli、chatgpt app、agy、agy cli、pi）与 4 款音乐播放器（Spotify、YouTube Music、QQ音乐、网易云音乐）场景适配。 | #1 | pending | — |
| 4 | 全窗体 UI/UX 重设计与场景弹窗编辑 | 全面重设计主设置窗、菜单栏、浮层与首次引导的 UI/UX，实现非生效场景通过独立弹窗编辑映射、仅编辑当前生效场景才跳转到按键映射页面，并通过 CI 全量快照验收与正式取代旧 UI Spec。 | #1, #2, #3 | pending | — |

## 原始需求

> /requirement-analysis 全盘接管这个项目的开发、架构，看看这个项目有什么可以提升的地方（允许重构）
> 1.需要重新设计ui、ux
> 2.考虑内置blackhole 2ch的安装流程且能够自动检测上游更新进行更新（由发版时依赖决定是否更新）
> 3.输入法不要绑定豆包，希望可以做成自由选择输入法的方式（目前需要兼容豆包输入法、chatterfly、网易叭哥说）
> 4.全仓审计代码，找出可以提升的地方，优化/简化/合并/新增更好的操作逻辑
> 5.场景配置需要内置对主流agent的配置操作（claude code、claude desktop、codex cli、chatgpt app、agy、agy cli、pi）
> 6.场景配置需要内置对音乐播放器的适配（spotify、youtube music、QQ音乐、网易云音乐）
> 7.场景配置编辑映射希望通过单独的弹窗来操作、仅在编辑当前生效场景时才跳转到按键映射页面
> 全程使用github ci action进行开发，本地不安装xcode环境

> 补充澄清要求（2026-12-07）：旧 UI Spec 仅作现状参考并由新契约取代，保留底层硬件接管与固定签名铁律；并且还要兼容 security input，至少实现可以输入宏命令。

## 上下文胶囊

### #1 CI 云端基建与核心引擎重构

- **关键裁决**：
  - 全程使用 GitHub Actions CI（`runs-on: xcode-27`）编译、自检、打包校验与快照导出，本地不依赖安装 Xcode 环境。
  - 保留底层三条按键接管铁律（`IOHIDManager` 纯监听不 seize、`hidutil` 内核中转 + `CGEventTap` 拦截、`back(0xF1)` 走 IOHID 监听）以及固定自签证书 `MiRemote Dev` + 固定 Bundle ID `com.miremote.controller` 的 DR 锚定策略。
  - 新增硬性要求：兼容 macOS Secure Input（`IsSecureEventInputEnabled()` 安全输入态），至少实现可在 Secure Input 期间触发并可靠输入宏命令。
  - 现行 `active` 的旧 UI Spec 仅作现状参考，不限制本子项目对操作逻辑、默认映射与引擎结构的重构。
- **探索指针**：
  - `.spec-dev/2026-10-29-01-settings-ui-redesign/spec/settings-ui-redesign-design.md` — 旧版 UI 重设计契约与 D1–D11 实施记录（仅作现状参考，用于核对既有 `covers` 范围与 D8–D11 运行时行为）。
  - `CLAUDE.md` — 项目构建脚本约定、双 BLE 通道隔离、三条按键接管铁律与固定证书签名红线说明。
- **已扫范围**：
  - 已静态完整审计 `Sources/MiRemote/App/*`、`HID/*`、`Mapping/*`、`Actions/*`（除 `VoiceTrigger.swift`）、`.github/workflows/ci.yml`、`release.yml`、`build.sh`、`scripts/*.sh`。
  - 已定位待治理项：(1) `MappingEngine` 后台队列直接同步调 `ActionRunner` 违背主线程契约；(2) `FocusInput` 遍历 AX 树缺 `AXUIElementSetMessagingTimeout`；(3) 本进程合成 `F13–F20` 缺 `eventSourceUserData` 标记导致被自身 `TapEngine` 自环吞键；(4) Secure Input 期间 `IOHIDOnlyFilter` 仅放行 `[.back]` 丢弃了 `F21` 静默键，且 `MacroEngine.typeText` 用 `virtualKey: 0` 批量 `keyboardSetUnicodeString` 在密码框/终端 `sudo` 易失效；(5) `TransientSystemUI` 20s 盲猜计时器劫持左右键与 `MouseMode` 绑电源键/模态套娃、菜单键 350ms 长按与 1500ms 逃生键冲突、`back` 长按缺连续删字、窗口选择器默认 `index=0`；(6) 4 套 `KeyBinding` 槽位合并与 2 套键击合成器重复、`lock_screen` 过时 `CGSession` 路径；(7) `ci.yml` 缺编译错误与 `selfCheck()` 子断言 `::error::` 注解、分支过滤过窄、未跑 `RELEASE=1` / `package-lint.sh`、缺测试 `.app` 工件。
- **留给后继的注意事项**：

### #2 多语音工具解耦与 BlackHole 内置安装更新

- **关键裁决**：
  - 解除与豆包输入法的强绑定，改为可自由选择语音输入工具/输入法，首批原生兼容豆包输入法、腾讯 Chatterfly、网易叭哥说，并支持自定义输入法或独立语音 App。
  - 内置 BlackHole 2ch 的安装流程，并建立自动检测上游更新机制（由发版时依赖决定是否更新）。
- **探索指针**：
  - `CLAUDE.md` — ATVV 语音链路与 HID 按键链路完全独立、互不依赖的架构边界说明。
  - `.spec-dev/2026-10-29-01-settings-ui-redesign/spec/settings-ui-redesign-design.md` — 旧版语音页、首次引导第 2 步与体检弹窗的现状记录（仅作现状参考）。
- **已扫范围**：
  - 已静态完整审计 `Sources/MiRemote/Bluetooth/*`、`Audio/*`、`Actions/VoiceTrigger.swift`、`App/EnvironmentCheck.swift`、`App/HealthMonitor.swift`、`UI/VoicePage.swift`、`UI/OnboardingWizard.swift`、`UI/HealthCheckSheet.swift`、`LICENSE` 及打包脚本。
  - 已核实外部与本机事实：(1) BlackHole 2ch 上游 `ExistentialAudio/BlackHole` 为 GPL-3.0（本仓为 MIT），官方已公证安装包 `https://existential.audio/downloads/BlackHole2ch-<version>.pkg`（核实 `0.7.1`，`pkgId: audio.existential.BlackHole2ch`，CoreAudio UID `BlackHole2ch_UID`），严禁用本地自签证书重签 `.driver` 破坏 Apple Developer ID 签名；(2) 豆包输入法为 TIS 输入法（`com.bytedance.inputmethod*`）；腾讯 Chatterfly 为 `/Library/Input Methods/Chatterfly.app`（`CFBundleIdentifier: com.tencent.inputmethod.chatterfly`，`TISInputSourceID: com.tencent.inputmethod.chatterfly.pinyin`，同时支持全局按住 `Fn`/自定义热键）；网易叭哥说（`bug.youdao.com`）为独立桌面 AI 语音工具（全局快捷键触发、读系统默认麦克风、不切 TIS 输入法）。
  - 已定位待修复隐患：`.macMic`/`.off` 未关音频转发且缺 BlackHole 时回退扬声器外放；输入增益滑杆断线（`PCMPostprocessor.setGain` 0 调用）；切输入法 150ms 期间实时播空导致首字吞音；默认麦前缀 `"BlackHole"` 误匹配 16ch 且 `restoreWork` 存在跨队列竞态；`EnvironmentCheck` 只查磁盘目录不查 CoreAudio 加载态；`ATVVBridge` 特征发现报错僵死与 `didConnect` 过早清零退避。
- **留给后继的注意事项**：

### #3 主流 Agent 与音乐播放器场景体系

- **关键裁决**：
  - 场景配置内置 7 款主流 Agent 操作适配：`claude code`、`claude desktop`、`codex cli`、`chatgpt app`、`agy`、`agy cli`、`pi`。
  - 场景配置内置 4 款音乐播放器适配：`Spotify`、`YouTube Music`、`QQ音乐`、`网易云音乐`。
- **探索指针**：
  - `CLAUDE.md` — 层 0 基础态方向/返回/OK 按键保护规则（App 专属动作归属层 2 控制模式或明确手势，避免破坏文字输入）。
- **已扫范围**：
  - 已静态完整审计 `Sources/MiRemote/Mapping/Presets.swift`、`Integrations/ClaudeHooks.swift`、`Integrations/EventListener.swift`、`scripts/miremote-notify.sh`、`Actions/ActionRunner.swift`、`Actions/FocusInput.swift`、`Actions/WindowSwitcher.swift`、`App/AppServices.swift`。
  - 已定位现状差距：(1) `Presets.swift` 现有多数 per-app 预设写在方向/返回 base 槽位，被层 0 保护拦截且在层 2 被全局 `aiApprovalLayer` 覆盖（双重失效），Zoom/腾讯会议占用 `tv.tap`；(2) 现有 `MappingConfig.profiles` 仅支持前台 `bundleIdentifier` 精确匹配，无法区分同一终端模拟器（Ghostty/iTerm2/Terminal 等）或 IDE 内置终端中运行的 4 款 CLI Agent（`claude code`、`codex cli`、`agy cli`、`pi`），且 `EventListener.pendingApprovals` 在引擎与 UI 中零消费；(3) 现有媒体控制仅支持全局 `NX_KEYTYPE_*` 系统媒体键（易被浏览器视频抢占，无定向后台音乐 App 控制及喜欢/歌词等专属操作）。
  - 已核实外部事实：桌面端 Bundle ID（Claude Desktop `com.anthropic.claudefordesktop`、ChatGPT `com.openai.chat`、Antigravity IDE `com.google.antigravity-ide` / App `com.google.antigravity`、Spotify `com.spotify.client`、网易云音乐 `com.netease.163music`、QQ音乐 `com.tencent.QQMusicMac`、YouTube Music 网页/PWA/桌面壳），以及 `agy cli`（`https://antigravity.google/docs/cli/reference.md`：`y`/`n`/`Shift+A` 批准、`Shift+Tab` 切模式、`Ctrl+O` 展开、`Ctrl+R` 审阅、`Alt+J`/`Ctrl+K` 子代理确认）、`pi`（`https://docs.pi.dev/latest/keybindings`：`Enter`/`Esc`/`Shift+Tab` 思考档位、`Ctrl+O` 工具输出、`Ctrl+L` 选模型、`Alt+Enter` 追问队列）、`claude code`（`Enter`/`Esc`/`Shift+Tab`/`Ctrl+O` + Hooks）、`codex cli`（`y`/`n`/`p`/`a`/`Enter`/`Esc`）。
- **留给后继的注意事项**：

### #4 全窗体 UI/UX 重设计与场景弹窗编辑

- **关键裁决**：
  - 全面重新设计 UI/UX；旧 `2026-10-29-01-settings-ui-redesign` 契约仅作现状参考，由本子项目定稿与新 Spec 正式取代（`supersedes`）。
  - 场景配置编辑映射通过单独的弹窗操作，**仅在编辑当前生效场景时才跳转到按键映射页面**。
- **探索指针**：
  - `.spec-dev/2026-10-29-01-settings-ui-redesign/spec/settings-ui-redesign-design.md` — 被取代的旧版 active UI Spec（含既有 23 个 `covers` 文件列表与原型资源位置）。
  - `docs/UI-REVIEW-BACKLOG.md` — 历史 UI 评审遗留的键盘可访问性、多显示器浮层定位、危险操作确认一致性与术语规范待办项。
- **已扫范围**：
  - 已静态完整审计 `Sources/MiRemote/UI/*.swift` 全部 25 个文件，完成项目界面约定盘点（零依赖 Swift 6 + SwiftUI/AppKit、`DesignSystem` 令牌与 `GlassSurface` macOS 26 液态玻璃 / 14–15 回退、`SettingsSplitViewController` 布局壳、`SheetScaffold`、`SnapshotRunner` 离屏/在屏自动快照器）。
  - 已定位场景编辑差距：`AppModel` 的绑定读写与 `MappingPage`/`RemoteAnnotationStage` 均硬编码耦合单例 `model.currentProfile`，`MappingDetailView` 为纯只读表格，`KeyMapperApp.onActiveApplication` 未向 `AppModel` 推送响应式「当前生效场景（Effective Profile）」状态；另已定位 BlackHole 三处重复引导、按键与语音按 App 配置双轨割裂、`SettingsRow` 吞图标、`GeneralPage` 硬编码版本号、浮层硬编码 `NSScreen.main`、删除场景零确认零撤销、`SnapshotRunner` 漏截 7 类弹窗等问题。
- **留给后继的注意事项**：

## 备注

- **全局开发与验证约束**：本地不安装 Xcode 环境，所有编译、内置 `--self-test`、打包签名校验（`scripts/package-lint.sh`）与界面快照（`--snapshot`）均通过 GitHub Actions（`xcode-27` runner）执行与回收证据。
- **全局兼容与安全红线**：`com.miremote.controller` Bundle ID 与 `MiRemote Dev` 固定自签证书 DR 锚定策略不得破坏（保障用户升级后辅助功能/输入监控/蓝牙 TCC 授权不丢失）；`config.json` 演进须通过 `MappingConfig.currentVersion` 递增迁移保持用户自定义配置兼容。
