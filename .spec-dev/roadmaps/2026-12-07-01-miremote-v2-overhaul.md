---
spec_dev_roadmap:
  version: 1
  project: agentcontroller-v1-overhaul
  status: done
---

# AgentController V1 全仓重构与交互重设计 Roadmap

## 目标

将原 MiRemote 仓库整体升级并重塑为独立项目 **AgentController（初始版本 `v1.0.0` / V1，全新包名 `com.agentcontroller.app`，固定开发签名证书 `AgentController Dev`）**，解除与上游 GitHub 仓库关联并清理全部历史旧物料。在全程基于 GitHub Actions CI（`runs-on: xcode-27`，本地不安装 Xcode）的约束下，系统性重构核心按键/安全输入引擎、4 款真实 Blender 3D/2D 遥控器硬件适配、解耦式多语音工具与输入法热键自动探测 + BlackHole 2ch 内置安装更新链路、7 款主流 AI Agent 与 4 款音乐播放器官方品牌场景体系，以及符合 [DESIGN.md](../../DESIGN.md)（已通过 `@google/design.md lint` 零错误零警告校验）与定稿原型 v16 的原生 SwiftUI + AppKit + SceneKit 全窗体 UI/UX，并在完工后截取 V1 真机实图按 `beautify-github-readme` 规范重写全新 `README.md`。

## 分解边界

按「依赖层次 + 独立子系统」切分为 5 个独立子项目逐一设计、实施与验收：先在 #1 完成品牌/包名初始化、清理旧物料、补齐云端 CI 门禁与核心引擎/Secure Input 重构；在此之上正交交付 4 款遥控器硬件与 Blender 3D/2D 资产管线（#2）、多语音工具热键探测与 BlackHole 内置安装（#3）、7 Agent + 4 音乐播放器官方 Logo 场景体系（#4）；最后在 #5 一次性按 `DESIGN.md` 与定稿 v16 落地全窗体原生 SwiftUI/SceneKit 重设计、4 套同向动效浮层、取代旧 UI Spec 并用真机截图重写 V1 `README.md`。

## 子项目

| # | 子项目 | 范围（一句话） | 依赖 | 状态 | 特性目录 |
|---|--------|--------------|------|------|---------|
| 1 | V1 品牌与 CI 云端基建 + 核心引擎重构 | 完成 `AgentController v1.0.0`（`com.agentcontroller.app` / `AgentController Dev`）包名与构建/打包脚本升级、解除上游关联并清理旧物料，补齐纯 GitHub Actions（`xcode-27`）编译/自检注解/打包门禁，重构按键状态机与盲操逻辑（预留扩展键枚举），修复线程/自环/AX 超时隐患并实现 Secure Input 混合接管与非抢焦 Tips。 | — | done | `.spec-dev/2026-12-07-02-agentcontroller-v1-core` |
| 2 | 多遥控器硬件适配与真实 Blender 3D/2D 资产管线 | 构建 4 款遥控器（`RC003-MS`、`RC001-MS`、`G9N9N`、`GY3LE`）+ 通用兜底的 HID VID/PID 自动识别注册表、`0x07+0x0C` 双页接管与 ATVV `MIC_EXTEND` 长语音保活，接入用户精修 `.blend` 导出的 `.usdz`（SceneKit 多材质子网格高亮 + 共面 3D 旋转标注 + 全屏 3D 预览）与 `Resources/RemoteArtwork/` 2D 静态正交资产。 | #1 | done | `.spec-dev/2026-12-08-01-multi-remote-3d-assets` |
| 3 | 多语音工具解耦、热键自动探测与 BlackHole 内置安装更新 | 解耦豆包硬编码，原生兼容腾讯 Chatterfly、豆包输入法、网易叭哥说及自定义工具，自动探测各输入法本地 plist/JSON 触发热键并以苹果按键符号（悬浮显示全称）展示；内置官方原签 BlackHole 2ch `v0.7.1` `.pkg` 一键安装、上游版本检测及严禁回退 Mac 扬声器的硬隔离。 | #1 | done | `.spec-dev/2026-12-08-02-voice-tools-and-blackhole` |
| 4 | 主流 Agent 与音乐播放器场景体系 + 官方品牌 Logo | 扩展终端/桌面复合场景匹配、前台切换自动套用与切离自动切回，内置 7 款主流 AI Agent（Claude Code [Clawd]、Claude Desktop [Claude]、Codex CLI [Codex]、ChatGPT App [ChatGPT]、Antigravity、Antigravity CLI [12x10 像素 Logo]、Pi Coding Agent）与 4 款音乐播放器（Spotify、YouTube Music、QQ音乐、网易云音乐）及 `.spec-dev/brand-logos/` 官方品牌资源。 | #1 | done | `.spec-dev/2026-12-08-03-agent-music-scenes` |
| 5 | 全窗体 SwiftUI UI/UX 重设计、4 套同向动效浮层与 V1 README | 严格按 `DESIGN.md` 与定稿 v16 落地原生 SwiftUI + AppKit + SceneKit 双形态窗（宽 `1160×744` / 窄 `800×816` 零横滚全键显）、零 Emoji、不在 Dock 常驻开关、菜单栏「当前启用场景」独立行、非生效场景弹窗编辑、4 套原生 SwiftUI 同向克制动效浮层（含 3.0s 自下而上填满高危确认与液态玻璃轮盘），正式取代旧 UI Spec，截取真机图并用 `beautify-github-readme` 重写 `README.md`。 | #1, #2, #3, #4 | done | `.spec-dev/2026-12-08-04-v1-ui-redesign-and-readme` |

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

> 补充澄清与定稿决策（2026-12-07）：
> - 项目整体改名为 **AgentController**，初始版本定为 **V1 (`v1.0.0`)**，换全新包名 **`com.agentcontroller.app`**（固定签名证书 `AgentController Dev`），解除与上游 GitHub 仓库关联，清理旧版 MiRemote 图片/视频/文档物料，后期补上本项目真实应用截图并使用 `https://github.com/oil-oil/beautify-github-readme` 重写 `README.md`。
> - 旧 UI Spec 仅作现状参考并由 V1 契约取代；支持 Secure Input 混合安全接管（可输入宏命令且带非抢焦 Tips）。
> - 支持 4 款遥控器（自动按 VID/PID 识别，无手动切换，不展示电池型号）且已用更新后的 4 份 Blender 母工程导出 `.usdz`/`.glb` 与重绘 2D 平面图；3D 模式标注在同平面随遥控器同步旋转（含全屏 3D 预览、小米多材质方向环高亮修复），静态平面不可拖动。
> - 全部 UI/UX 细则（100% 原生 SwiftUI + AppKit + SceneKit、零 Emoji、统一配色原则、双形态宽/窄窗零横滚与全键展示、官网实采品牌 Logo + 像素风 Antigravity CLI Logo、各输入法自动探测触发键并用符号键帽+悬浮全称展示、不在 Dock 栏常驻开关、菜单栏「当前启用场景」独立行、4 套浮层原生 SwiftUI 同向克制动效与 3.0s 自下而上填满确认）已写入根目录 `DESIGN.md` 并通过官方 `npx @google/design.md lint DESIGN.md` 零错误零警告检测；原技术架构迁至 `Architecture.md`；交互定稿原型 v16 归档于 `.spec-dev/2026-12-07-02-agentcontroller-v1-core/spec/assets/v1-design-v16/`。

## 上下文胶囊

### #1 V1 品牌与 CI 云端基建 + 核心引擎重构

- **关键裁决**：
  - 全程使用 GitHub Actions CI（`runs-on: xcode-27`）编译、自检、打包校验与快照导出，本地不安装 Xcode。
  - 品牌与标识切换为 **AgentController `v1.0.0`**、Bundle ID **`com.agentcontroller.app`**、固定自签证书 **`AgentController Dev`**、二进制名 `AgentController`（CLI 兼容或统一构建输出），保持固定证书 DR 锚定策略不破坏 TCC 授权；解除上游 GitHub 关联并清理旧版 MiRemote 遗留文档与宣传物料（保留 `DESIGN.md`、`Architecture.md`、`.spec-dev/` 与必要工程脚本）。
  - 保留底层三条按键接管铁律；Secure Input 在 V1.2.1 收口为四态安全防误触保护（`.relay` / `.secureInputBase` / `.secureInputPaused` / `.secureInputPassthrough`）+ ANSI 键码宏双轨合成 + 非抢焦屏底原生键提示。
  - 单手盲操彻底重整：浮层/鼠标模式/锁定层单模态互斥；移除 `TransientSystemUI` 20s 盲猜计时器；`1.5s` 菜单逃生键仅在按压起始已处于非基础态时生效；默认电源键重整为「短按=鼠标模式、长按=熄屏」（`MappingConfig.currentVersion = 9` 平滑迁移）；基础态长按返回键每 `75ms` 连续退格；窗口选择器默认定位上一窗口（`index = 1`）；全浮层与鼠标模式支持多显示器活跃屏跟随与跨屏移动；预留多遥控器扩展 `RemoteKey` 枚举项（`mute`、`playPause`、`inputSource`、`youtube`、`netflix`、`star`）。
  - 进程合成事件自签（`SyntheticEventMarker` 防 `F13–F20` 自环）、`ActionRunner` 统一主线程执行、`FocusInput` `0.25s/400ms` 超时且移除几何中心点击兜底、`SlotResolver` 单点收口。
- **探索指针**：
  - `DESIGN.md` — 官方 `@google/design.md lint` 零警告校验通过的 AgentController V1 设计系统规范。
  - `Architecture.md` — 迁移自原 `DESIGN.md` 的底层 BLE/ATVV/HID/Audio 技术架构文档。
  - `.spec-dev/2026-12-07-02-agentcontroller-v1-core/spec/assets/v1-design-v16/index.html` — 用户批准定稿的 v16 交互原型。
  - `CLAUDE.md` — 既有双 BLE 通道隔离、三条按键接管铁律与固定证书签名红线。
- **已扫范围**：
  - 已完整审计 `Sources/MiRemote/App/*`、`HID/*`、`Mapping/*`、`Actions/*`、`UI/OverlayCenter.swift`、`UI/StatusItemController.swift`、`UI/StatusIssue.swift`、`UI/SnapshotRunner.swift`、`.github/workflows/*`、`build.sh`、`scripts/*.sh`。

### #2 多遥控器硬件适配与真实 Blender 3D/2D 资产管线

- **关键裁决**：
  - 4 款遥控器（`RC003-MS`、`RC001-MS`、`G9N9N`、`GY3LE`）+ 通用 HID 兜底；蓝牙接入按 VID/PID 自动识别，生产界面不提供手动切型号入口、不展示电池类型。
  - 已落盘用户精修的 4 份 `.blend` 母工程、导出的 `.usdz`（SceneKit 生产用）与 `.glb`、`.spec-dev/remote-references/models-manifest.json`（56 个 `Key_*` 锚点）、`tools/blender/` 与 `Resources/RemoteArtwork/`（`@2x/@3x` 明暗立绘与 `hotspots.json`）。
  - 3D 舞台与全屏 3D 预览使用原生 `SceneKit` 加载 `.usdz`，多材质子网格（如小米方向环 2-primitive `Key_up/down/left/right`）须向上回溯父节点统一着色高亮；标注作为共面 `SCNPlane/SCNNode` 挂载于遥控器正面旋转平面同步旋转；`静态平面` 锁定正交不可拖动。
  - 硬件层扩展 `0x07 + 0x0C` Consumer 页 `hidutil` 映射与 `ATVV MIC_EXTEND` 10s 长语音保活（单次上限 5 分钟）。

### #3 多语音工具解耦、热键自动探测与 BlackHole 内置安装更新

- **关键裁决**：
  - 自由选择语音工具：腾讯 Chatterfly（`com.tencent.inputmethod.chatterfly.pinyin`）、豆包输入法（`com.bytedance.inputmethod*`）、网易叭哥说（`bug.youdao.com`，独立常驻不切 TIS）与自定义/系统听写。
  - 自动探测各输入法本地配置文件中的真实触发热键（已实测 Chatterfly 路径 `~/Library/Application Support/Chatterfly/InputMethod/ChatterflyPY.users/*/UserPreferences.plist` -> `YBSpeechShortcut_voice.keyNames`；豆包 `com.bytedance.inputmethod*.plist`；叭哥说 `bageshuo/settings.json`；系统听写 `com.apple.symbolichotkeys.plist` ID 164），以苹果硬件键帽符号（`⌥`、`⌃`、`F13` 等，悬浮展示完整中文名与探测路径）呈现。
  - 内置官方 Apple Developer ID 原签 BlackHole 2ch `v0.7.1` `.pkg` 单次提权安装 + `coreaudiod` 重载 + `BlackHole2ch_UID` 精确绑定 + 上游版本检测更新；关闭或切 Mac 麦立即切断音频转发，绝不回退 Mac 扬声器外放。

### #4 主流 Agent 与音乐播放器场景体系 + 官方品牌 Logo

- **关键裁决**：
  - 7 款 AI Agent 场景：Claude Code（官方 Clawd Logo）、Claude Desktop（官方 Claude Logo）、Codex CLI（官方 OpenAI Codex Logo）、ChatGPT App（官方 ChatGPT Logo）、Antigravity（平滑官方 Logo）、Antigravity CLI（12x10 彩虹像素 Logo `agy_cli.svg`）、Pi Coding Agent（`pi.dev` Logo）。
  - 4 款音乐播放器场景：Spotify、YouTube Music、QQ音乐、网易云音乐（+ Google Chrome、飞书、全局默认）。
  - 桌面端 App 运行时取 `NSWorkspace.shared.icon(forFile:)`，CLI/预设打包 `.spec-dev/brand-logos/` 官方资源（16 项 PNG 落盘 `Resources/BrandLogos/` 并纳入 `package*.sh` / `ci.yml` 门禁）；前台切换 App 自动套用适配场景，切离后自动切回对应生效场景。
  - 方案 B（Obsidian Liquid Glass）四语言静态 README 品牌素材包共 44 项已前置置入 `assets/readme/`，供 `#5` 重写中英日韩 `README` 时直接引用。

### #5 全窗体 SwiftUI UI/UX 重设计、4 套同向动效浮层与 V1 README

- **关键裁决**：
  - 100% 遵循 `DESIGN.md` 与定稿 v16：100% 原生 SwiftUI + AppKit + SceneKit、严格零 Emoji、统一配色原则（系统蓝仅限当前选中，暖琥珀点仅限场景专属覆盖）、宽窗 `1160×744` 与独立窄窗 `800×816`（零横向滑动、全 13–15 键免滚展示、语音工具标题清晰两行）、零跳动 3 槽检查器、2 组直白层标签（`日常直按` | `TV 专属模式`，V1.2.1 移除层 1）。
  - 通用页新增「不在 Dock 栏常驻」开关（`NSApp.setActivationPolicy(.accessory/.regular)`，默认开）；菜单栏 `StatusGlassPanel` 新增「当前启用场景」独立一行；非当前生效场景在场景页用独立 `SheetScaffold` 弹窗编辑，仅当前生效场景跳主映射页。
  - 4 套浮层全面按 `DESIGN.md` 与 v16 重设计并接入 SwiftUI 原生同向克制动效（`matchedGeometryEffect` + `.snappy` / `.spring` / `.interactiveSpring`），系统功能菜单底部高危项采用原生系统图标 + 持续 `3.0s` 自下而上填满方框确认。
  - 正式取代旧 `2026-10-29-01-settings-ui-redesign` Spec；全部 V1 UI 落地后截取真实应用截图，并采用 `https://github.com/oil-oil/beautify-github-readme` 规范重写项目 `README.md`。

## 备注

- **全局开发与验证约束**：本地不安装 Xcode，所有编译、`--self-test`、`scripts/package-lint.sh` 与 `--snapshot` 均通过 GitHub Actions（`xcode-27`）执行验证。
- **全局命名与兼容红线**：自 V1 起固定 Bundle ID `com.agentcontroller.app` 与开发签名证书 `AgentController Dev`；配置演进通过 `MappingConfig.currentVersion` 递增平滑迁移（兼容自动导入旧 `~/Library/Application Support/MiRemote/config.json` 至新目录 `~/Library/Application Support/AgentController/config.json`）。
