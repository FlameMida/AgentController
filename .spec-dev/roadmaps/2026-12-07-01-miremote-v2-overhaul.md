---
spec_dev_roadmap:
  version: 1
  project: miremote-v2-overhaul
  status: active
---

# MiRemote 全仓架构升级与交互重设计 Roadmap

## 目标

在全程基于 GitHub Actions CI（本地无 Xcode）的工程约束下，全面接管并重构 MiRemote 的核心按键/安全输入引擎、多遥控器硬件适配与 Blender 3D 专属模型图库、多语音工具与 BlackHole 内置安装更新链路、主流 Agent 与音乐播放器场景体系，以及全窗体 UI/UX 与场景弹窗编辑交互。需求横跨五个独立子系统且存在明确上下游契约依赖，拆分为五个独立子项目逐一设计、实施与验收。

## 分解边界

按「依赖层次 + 独立子系统」切分：先打通无本地 Xcode 下的云端 CI 编译/诊断/打包门禁并夯实核心按键与 Secure Input 引擎根基（#1）；在此之上推进彼此正交的多遥控器硬件与 Blender 3D 专属立绘子系统（#2）、语音工具解耦与 BlackHole 内置安装子系统（#3）、Agent 与音乐播放器场景子系统（#4）；最后在底层硬件、音频、场景数据模型全部定型后一次性完成全窗体 UI/UX 重设计与场景独立弹窗编辑（#5），避免界面层反复返工。

## 子项目

| # | 子项目 | 范围（一句话） | 依赖 | 状态 | 特性目录 |
|---|--------|--------------|------|------|---------|
| 1 | CI 云端基建与核心引擎重构 | 补齐纯 GitHub Actions 编译/自检注解/打包门禁与测试包工件，重构按键状态机与盲操逻辑（预留扩展遥控键枚举），修复线程/自环/AX 超时隐患并实现 Secure Input 宏触发、输入与状态 Tips。 | — | pending | — |
| 2 | 多遥控器硬件适配与 Blender 3D 专属模型图库 | 构建多遥控器硬件描述注册表与 `0x07+0x0C` 双页接管/ATVV 长语音保活，使用本机 Blender MCP 按官网三视图为小米 2 Pro、小米 2/经典款、Chromecast G9N9N、Google TV Streamer GY3LE 精细 3D 建模并导出高精正交立绘与亚像素热区锚点。 | #1 | pending | — |
| 3 | 多语音工具解耦与 BlackHole 内置安装更新 | 解耦豆包硬编码以自由选择语音输入工具（兼容豆包输入法、Chatterfly、网易叭哥说与自定义），修复音频链路隐患，内置 BlackHole 2ch 安装流程与上游版本自动检测更新机制。 | #1 | pending | — |
| 4 | 主流 Agent 与音乐播放器场景体系 | 扩展终端/桌面复合场景匹配与事件联动，修复内置预设失效断层，内置 7 款主流 Agent（claude code、claude desktop、codex cli、chatgpt app、agy、agy cli、pi）与 4 款音乐播放器（Spotify、YouTube Music、QQ音乐、网易云音乐）场景适配。 | #1 | pending | — |
| 5 | 全窗体 UI/UX 重设计与场景弹窗编辑 | 全面重设计主设置窗、菜单栏、浮层与首次引导的 UI/UX（整合多遥控器 3D 舞台、多语音/BlackHole 与新场景体系），实现非生效场景独立弹窗编辑映射、仅编辑当前生效场景才跳转到按键映射页面，并通过 CI 全量快照验收与正式取代旧 UI Spec。 | #1, #2, #3, #4 | pending | — |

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

> 补充澄清要求 1（2026-12-07）：旧 UI Spec 仅作现状参考并由新契约取代，保留底层硬件接管与固定签名铁律；并且还要兼容 security input，至少实现可以输入宏命令，且 secure input 状态要有 tips 进行提示。
> 补充澄清要求 2（2026-12-07）：需要加入更多遥控器的支持且每个遥控器都要有各自独立的遥控器图，如需要的话可以自行上官网采集相应遥控器三视图使用本机 blender mcp 进行详细的 3d 建模。

## 上下文胶囊

### #1 CI 云端基建与核心引擎重构

- **关键裁决**：
  - 全程使用 GitHub Actions CI（`runs-on: xcode-27`）编译、自检、打包校验与快照导出，本地不依赖安装 Xcode 环境。
  - 保留底层三条按键接管铁律与固定自签证书 `MiRemote Dev` + 固定 Bundle ID `com.miremote.controller` 的 DR 锚定策略。
  - Secure Input 采用混合安全接管：基础无捕获态下方向/OK/音量保持内核级原生输入，`Home/菜单/TV/电源/返回` 走 `IOHIDManager` 接管以触发宏，支持按 `TV` 切入层 2 动态接管全部按键执行全键位宏；Secure Input 状态下提供非抢焦 Tips 提示。
  - 单手盲操彻底重整：浮层/鼠标模式/锁定层单模态互斥；移除 `TransientSystemUI` 20s 盲猜计时器（切桌面统一走 `OK+左右`）；`1.5s` 菜单逃生键仅在按压起始已处于非基础态时生效；默认电源键重整为「短按=鼠标模式、长按=熄屏」（`v9` 平滑迁移未改动的旧默认配置）；预留多遥控器扩展 `RemoteKey` 枚举项（`mute`、`playPause`、`inputSource`、`youtube`、`netflix`、`star`）。
- **探索指针**：
  - `.spec-dev/2026-10-29-01-settings-ui-redesign/spec/settings-ui-redesign-design.md` — 旧版 UI 重设计契约与 D1–D11 实施记录（仅作现状参考，核对局部取代条款与 `AppModel.currentProfile` 边界）。
  - `CLAUDE.md` — 项目构建脚本约定、双 BLE 通道隔离、三条按键接管铁律与固定证书签名红线说明。
- **已扫范围**：
  - 已静态完整审计 `Sources/MiRemote/App/*`、`HID/*`、`Mapping/*`、`Actions/*`（除 `VoiceTrigger.swift`）、`UI/OverlayCenter.swift`、`UI/StatusItemController.swift`、`UI/StatusIssue.swift`、`UI/SnapshotRunner.swift`、`.github/workflows/*`、`build.sh`、`scripts/*.sh`。
- **留给后继的注意事项**：

### #2 多遥控器硬件适配与 Blender 3D 专属模型图库

- **关键裁决**：
  - 首批内置支持并建立专属 3D 遥控器图的 4 款型号：(1) 小米蓝牙遥控器 2 Pro（`RC003`）；(2) 小米蓝牙遥控器 2 / 经典蓝牙语音款（`RC001` / `XMRM` 系列）；(3) Google Chromecast Voice Remote（`G9N9N`）；(4) Google TV Streamer Voice Remote（`GY3LE`）；同时保留通用自定义 HID 遥控器兜底。
  - 客户端渲染与交互形态：先采集并整理 4 款型号的官网精确尺寸与三视图归档入库（支持本机 `blender` MCP 自动建模，或交由用户基于三视图在 Blender 中精修建模），再统一由 Blender 导出脚本从 `.blend` 按键网格渲染高精正交分层透明立绘（对 `G9N9N` 侧边音量键做微倾角/侧凸精绘，适配浅/深色光影）并自动导出亚像素 2D 命中热区与左右标注引线锚点（零运行时 3D GPU 开销，CI 快照 100% 稳定）。
- **探索指针**：
  - `Sources/MiRemote/UI/RemoteModel.swift` — 现有遥控器型号单点识别入口。
  - `Sources/MiRemote/UI/RC2ProDiagram.swift` — 现有 RC 2 Pro 2D 矢量绘制与几何锚点参照。
  - `Sources/MiRemote/UI/RemoteAnnotations.swift` — 现有 500×490 标注舞台与左右折线引线布局引擎。
- **已扫范围**：
  - 已审计 `Contracts.swift`（`RemoteIdentity`、`RemoteKey`）、`HIDEngine.swift`、`KeyRemapper.swift`、`ATVVBridge.swift`、`RemoteModel.swift`、`RemoteDiagram.swift`、`RC2ProDiagram.swift`、`RemoteAnnotations.swift`。
  - 已核实外部硬件事实：小米系与 Google 系遥控器除键盘页 `0x07` 外广泛使用 Consumer 页 `0x0C`（`hidutil` 需同时支持 `0x700000000 | usage` 与 `0xC00000000 | usage`）；`G9N9N` 支持点按/长按双语音交互与每 10s `ATVV MIC_EXTEND` 保活突破 60s 时长限制。
- **留给后继的注意事项**：

### #3 多语音工具解耦与 BlackHole 内置安装更新

- **关键裁决**：
  - 解除与豆包输入法的强绑定，改为可自由选择语音输入工具/输入法，首批原生兼容豆包输入法、腾讯 Chatterfly、网易叭哥说，并支持自定义输入法或独立语音 App。
  - 内置 BlackHole 2ch 的安装流程，并建立自动检测上游更新机制（由发版时依赖决定是否更新）。
- **探索指针**：
  - `CLAUDE.md` — ATVV 语音链路与 HID 按键链路完全独立、互不依赖的架构边界说明。
  - `.spec-dev/2026-10-29-01-settings-ui-redesign/spec/settings-ui-redesign-design.md` — 旧版语音页、首次引导第 2 步与体检弹窗的现状记录（仅作现状参考）。
- **已扫范围**：
  - 已静态完整审计 `Sources/MiRemote/Bluetooth/*`、`Audio/*`、`Actions/VoiceTrigger.swift`、`App/EnvironmentCheck.swift`、`App/HealthMonitor.swift`、`UI/VoicePage.swift`、`UI/OnboardingWizard.swift`、`UI/HealthCheckSheet.swift`、`LICENSE` 及打包脚本，并核实了 BlackHole 2ch `0.7.1`（GPL-3.0，CoreAudio UID `BlackHole2ch_UID`）、Chatterfly（`com.tencent.inputmethod.chatterfly`）与网易叭哥说（`bug.youdao.com`）机制。
- **留给后继的注意事项**：

### #4 主流 Agent 与音乐播放器场景体系

- **关键裁决**：
  - 场景配置内置 7 款主流 Agent 操作适配：`claude code`、`claude desktop`、`codex cli`、`chatgpt app`、`agy`、`agy cli`、`pi`。
  - 场景配置内置 4 款音乐播放器适配：`Spotify`、`YouTube Music`、`QQ音乐`、`网易云音乐`。
- **探索指针**：
  - `CLAUDE.md` — 层 0 基础态方向/返回/OK 按键保护规则（App 专属动作归属层 2 控制模式或明确手势，避免破坏文字输入）。
- **已扫范围**：
  - 已静态完整审计 `Sources/MiRemote/Mapping/Presets.swift`、`Integrations/ClaudeHooks.swift`、`Integrations/EventListener.swift`、`scripts/miremote-notify.sh`、`Actions/ActionRunner.swift`、`Actions/FocusInput.swift`、`Actions/WindowSwitcher.swift`、`App/AppServices.swift`，并核实了 7 款 Agent 与 4 款音乐播放器的 Bundle ID、TUI 快捷键与媒体控制接口。
- **留给后继的注意事项**：

### #5 全窗体 UI/UX 重设计与场景弹窗编辑

- **关键裁决**：
  - 全面重新设计 UI/UX；旧 `2026-10-29-01-settings-ui-redesign` 契约仅作现状参考，由本子项目定稿与新 Spec 正式整体取代（`supersedes`）。
  - 场景配置编辑映射通过单独的弹窗操作，**仅在编辑当前生效场景时才跳转到按键映射页面**。
- **探索指针**：
  - `.spec-dev/2026-10-29-01-settings-ui-redesign/spec/settings-ui-redesign-design.md` — 被取代的旧版 active UI Spec（含既有 23 个 `covers` 文件列表与原型资源位置）。
  - `docs/UI-REVIEW-BACKLOG.md` — 历史 UI 评审遗留的键盘可访问性、多显示器浮层定位、危险操作确认一致性与术语规范待办项。
- **已扫范围**：
  - 已静态完整审计 `Sources/MiRemote/UI/*.swift` 全部 25 个文件并完成项目界面约定盘点。
- **留给后继的注意事项**：

## 备注

- **全局开发与验证约束**：本地不安装 Xcode 环境，所有编译、内置 `--self-test`、打包签名校验（`scripts/package-lint.sh`）与界面快照（`--snapshot`）均通过 GitHub Actions（`xcode-27` runner）执行与回收证据；3D 遥控器建模与正交立绘渲染通过本机 `blender` MCP 生成静态资源与锚点表入库。
- **全局兼容与安全红线**：`com.miremote.controller` Bundle ID 与 `MiRemote Dev` 固定自签证书 DR 锚定策略不得破坏；`config.json` 演进须通过 `MappingConfig.currentVersion` 递增迁移保持用户自定义配置兼容。
