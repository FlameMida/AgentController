---
spec_dev:
  version: 1
  feature: v1-ui-redesign-and-readme
  status: active
  covers:
    - "Sources/AgentController/UI/**"
    - "Sources/AgentController/Mapping/BaseTapNote.swift"
    - "Sources/AgentController/Mapping/SlotResolver.swift"
    - "Resources/Info-app.plist"
  supersedes:
    - ".spec-dev/2026-10-29-01-settings-ui-redesign/spec/settings-ui-redesign-design.md"
  superseded_by: null
---

# 全窗体 SwiftUI UI/UX 重设计、4 套同向动效浮层与 V1 README 设计

## 目标与成功标准

> 原始需求：见总路线图 [.spec-dev/roadmaps/2026-12-07-01-miremote-v2-overhaul.md](../../roadmaps/2026-12-07-01-miremote-v2-overhaul.md) 子项目 #5（及原始需求第 1、4、7 项、2026-12-07 定稿补充，以及用户追加要求「授权可以在通用页面中再次看到授权状态和再次一键跳转授权」）。

严格按根目录 [DESIGN.md](../../../DESIGN.md)（已通过 `@google/design.md lint` 零错误零警告校验）与已定稿交互原型 [v1-design-v16](../../2026-12-07-02-agentcontroller-v1-core/spec/assets/v1-design-v16/index.html) 完成 AgentController V1 全窗体原生 SwiftUI + AppKit + SceneKit 界面重构、4 套同向克制动效系统浮层升级与旧 UI Spec 正式取代，并基于增强 `--snapshot` 在 GitHub Actions `xcode-27` 产出的真实 V1 应用截图与 `assets/readme/` 44 项方案 B 四语言素材重写中/英/日/韩 V1 README。

**成功标准**：
1. 主设置窗按 `DESIGN.md` 实现宽窗 `1160×744`（侧栏 `224px`）与独立窄窗 `800×816`（`< 960px` 断点、侧栏 `184px`、零横向溢出、上方 `172px` 3D/2D 底座 + 右侧 2 列 13–15 键全键无滚动矩阵 + 下方满宽检查器）；统一配色原则与全 UI 零 Emoji（含修正 `ActionPicker.swift:61` `ShortcutRecorderSheet` 提示文案中的 `✕`）通过 `--self-test ui` 回归门禁。
2. 按键映射页落地两行场景模式卡（支持「当前生效」实时自动跟随与「全局默认」检视切换）与 `0.0px` 零跳动单键检查器（固定 3 槽 `日常直按` / `长按动作` / `TV 专属模式` + 固定 `60px` 上下文说明槽 + 本场景语音策略，支持继承槽位显式禁用 `Action.none` 与快捷改全局，进阶触发收进底部默认折叠区）；3D/2D 舞台等高无跳动（顶栏仅 2 项标签 `日常直按` / `TV 专属模式`），全屏 3D 预览支持毛玻璃暗色幕布、短点空白背景关闭（不误吞拖拽旋转）与 `Esc` 关闭。
3. 场景配置页区分当前生效场景（`跳主映射页编辑`）、全局默认（跳主映射页切至「全局默认」视图）与非生效专用场景（`弹窗编辑…` 打开 `970×642` 独立 `SheetScaffold` 弹窗，全程不污染主映射页视图范围、`selectedKey` 或实时生效场景）。
4. 通用页落地硬件自动识别护照（直达全屏 3D 预览）、「不在 Dock 栏常驻」开关（默认开启，同步 `Info-app.plist` `LSUIElement=true` 并锁死菜单栏图标不可关闭/不可 `⌘+拖走` 杜绝孤儿进程）、**「系统权限与授权」分组（实时展示辅助功能、输入监控、蓝牙及可选屏幕录制 4 项授权状态并支持一键跳转系统设置授权/复检）**、多显示器 HUD 偏好、Secure Input 混合接管开关、ATVV `MIC_EXTEND` 与 AI Agent Hooks 开关（关闭不停 `events.sock` 保住二次启动 `.showUI` 唤窗）、底部折叠「高级与维护」（彻底删除 `seizeDevice` 死开关）与 `AgentController v1.0.0 (com.agentcontroller.app)` 页脚；菜单栏 `StatusGlassPanel` 采用 `DESIGN.md` 暗色黑曜石玻璃外观，升级真实遥控器缩略图、`BatteryGlyph` + 百分比与独立「当前启用场景」行（含 `映射 ›` 跳转）。
5. 4 套重设计系统浮层落地暗色黑曜石液态玻璃（降低透明度时退化为不透明 `#161923`）与原生 SwiftUI 同向克制动效：窗口选择器（`matchedGeometryEffect` + `.snappy` + 默认原生结构卡、已授屏幕录制静默使用 `ScreenCaptureKit` 升级实图、未授权一次性非侵入提醒）、App 控制模式 HUD（顶部灵动岛 4 键条 + 右下角常驻角标 + 屏底单行暗色 `HintBar` + 方向弹簧与切场景滑移）、系统功能菜单（3×3 原生图标 + 2D `matchedGeometryEffect` + 高危区持续 `3.0s` 向上红底填满确认、支持遥控 OK 与鼠标按住、断连/休眠/暂停立即取消防误触发）、液态玻璃 App 轮盘（MRU 上限扩至 8、悬浮环形玻璃轨、`172px` 居中透镜与 3s 径向倒计时、`cumulativeAngle` 最短弧 `.interactiveSpring` 连续旋转）。
6. 正式将旧 active UI Spec `.spec-dev/2026-10-29-01-settings-ui-redesign/spec/settings-ui-redesign-design.md` 翻为 `status: superseded`（回填 `superseded_by`），并由本 spec 接管现行 `covers`；同时在本 spec 中显式声明对 `#1`（Secure Input 开关新增 `.secureInputPassthrough` 态）与 `#2`（侧栏硬件护照固定高度更新）两处局部契约的演进。
7. 扩展 `--snapshot`（含 `--snapshot-preset all|readme`、非空 4 套浮层与独立弹窗确定性 fixture、暗色方案 B 展台），GitHub Actions `xcode-27` 全量 CI（编译、`--self-test`、`package-lint`、`--snapshot` 清单与零失败校验）全绿；从 CI `ui-snapshots` 抽取精选真实 V1 应用截图落盘 `assets/readme/screenshots/`，按 `beautify-github-readme` 与 `assets/readme/source/style-brief.md` 完成 `README.md`（简体中文主入口）+ `README.en.md` / `README.ja.md` / `README.ko.md` 四语重写，零 Emoji、零旧 MiRemote 死链。

## 非目标

- **不重做底层 BLE / ATVV / HID / 音频核心管线、多遥控器 `.usdz` 模型、语音热键探测算法或 13 官方场景匹配规则** —— 分别已由子项目 `#1`–`#4` 交付，本特性仅新增必要的 UI 偏好接线、`MappingMode.secureInputPassthrough`、MRU 容量上调（5→8）及浮层高危确认取消钩子。
- **不将 `.spec-dev/remote-references/photos/` 实拍图打包进 `.app` Bundle** —— 通用页硬件护照预览按钮直接打开内置 4 视角全屏 3D 预览（`立体 3/4` / `正面` / `侧视` / `背面`）。
- **不将「屏幕录制」TCC 权限设为首启拦截门槛** —— 仅在窗口选择器未授权时提供一次性非侵入提醒，并可在通用页「系统权限与授权」随时查看状态与一键跳转授权；拒权或忽略后永久平滑使用原生窗口结构卡。
- **不引入任何第三方 UI / 动效 / 截图依赖** —— 100% Apple 原生 SwiftUI + AppKit + SceneKit + ScreenCaptureKit（macOS 14.0+ 系统框架）。
- **不可接受的结果**：
  1. 窄窗（`800×816`）任意页面出现横向滚动条、内容裁切或全键矩阵无法免滚同时显示 13–15 键。
  2. 点击保护键与自由映射键切换时，单键检查器主 4 槽或上下文说明区产生垂直位置跳动。
  3. 在场景页编辑非生效场景弹窗或添加未激活 App 时，污染主映射页视图范围、`selectedKey` 或实时生效的前台场景。
  4. 开启「不在 Dock 栏常驻」后还能关闭或 `⌘+拖走` 菜单栏图标导致孤儿进程，或关闭 AI Agent Hooks 开关导致第二实例经 `events.sock` 唤起设置窗口失效，或启动时在未装 Claude Code 的机器上静默创建 `~/.claude/settings.json`。
  5. 关闭 Secure Input 混合接管后在密码框内泄漏 `F13–F20` / 语音键 `F5` 或压过暂停态 `.secureInputPaused` 全静默防线。
  6. 系统功能菜单高危项按住 OK 期间若蓝牙断连、系统休眠、切入暂停或松手，倒计时继续执行导致误锁屏/睡眠/退出 App。
  7. 任何界面、浮层、弹窗、通知、快照或四语 README 出现 Emoji，或在浅色模式开启「降低透明度」时暗色浮层/菜单栏面板/全屏 3D 退化为浅灰白底造成浅字白底不可读。
  8. README 嵌入失效路径、遗漏四语互链或引用未实际存在的截图文件。

## 关键决策

### 用户明确决定
- **窗口选择器缩略图与屏幕录制权限策略**：默认渲染高保真原生窗口结构卡（仿 macOS 红黄绿标题栏 + 品牌色画布 + 官方图标 + 窗口标题，对齐 v16）；当 `CGPreflightScreenCaptureAccess() == true` 时静默使用 `ScreenCaptureKit`（`SCScreenshotManager.captureImage`，`build.sh` 链接 `-framework ScreenCaptureKit`，不使用 macOS 15+ 已移除的 `CGWindowListCreateImage`）异步抓取并缓存本次会话窗口实图（失败回退结构卡，绝不静默弹窗索权）；当未授权且 `Prefs.screenRecordingPromptDismissed == false` 时，在窗口选择器底部显示一次性非侵入提示条（「授予屏幕录制权限以开启实时窗口缩略图」+ `前往授权` 打开系统设置 `Privacy_ScreenCapture` + `知道了`），用户点击任一按钮均持久化 `screenRecordingPromptDismissed = true` 不再重复打扰。
- **通用页「系统权限与授权」常驻面板**：在通用页主区新增「系统权限与授权」卡片，实时只读展示 4 项权限状态——**辅助功能（必需）**、**输入监控（必需）**、**蓝牙（必需）**、**屏幕录制（可选 · 窗口选择器实时缩略图）**，每行提供清晰状态胶囊（`已授权` 绿 / `未授权` 红或 `可选 · 未开启` 灰）与一键跳转授权按钮（对未授权的辅助功能/输入监控先调 `EnvironmentCheck.request*` 登记再打开对应系统设置深链，对蓝牙与屏幕录制打开 `Privacy_Bluetooth` / `Privacy_ScreenCapture`，对已授权项提供次级 `前往设置`），并提供「刷新状态」按钮且在窗口重新激活时自动刷新。
- **检查器与通用页既有进阶项保留策略**：主视觉区严格对齐 `DESIGN.md` 与 `v1-design-v16`（映射检查器主区恒定 3 槽 + 固定 `60px` 上下文说明槽 + 本场景语音策略，并支持非全局继承槽位显式禁用 `Action.none` 与行尾快捷改全局；通用页主区为硬件护照 + 外观与常驻 + 系统权限与授权 + 智能控制与安全引擎 + V1 页脚）；既有进阶能力收入底部默认折叠区（检查器折叠 `更多触发（双击 / 导航层）`；通用页折叠 `高级与维护` 含触发阈值滑杆、菜单栏显示/精简、提示音、按键提示条、退出确认、长按删除清空、重跑引导、一键体检与彻底卸载指引）；彻底删除全仓零引用的 `seizeDevice` 死开关。
- **V1 README 语言结构与截图采集策略**：四语全交付，根目录主 `README.md` 为简体中文，配套 `README.en.md` / `README.ja.md` / `README.ko.md` 顶部互链，完整嵌入 `assets/readme/` 44 项方案 B 素材；通过改造 `--snapshot`（新增 `--snapshot-preset all|readme` 与非空浮层/弹窗确定性 fixture）在 GitHub Actions `xcode-27` 产出真实 V1 应用截图，经 `gh run download` 精选落盘 `assets/readme/screenshots/` 并一次性完成四语 README，同时保留同命令供日后本机 Retina 屏一键覆写。

### 取代旧 Spec 与跨 Spec 契约演进
- **完全取代旧 UI Spec（路线图裁决 + `spec-lifecycle.md`）**：本 spec 完全取代 `.spec-dev/2026-10-29-01-settings-ui-redesign/spec/settings-ui-redesign-design.md`。特性分支首提交将旧 spec 置 `status: superseded` 并设置 `superseded_by: ".spec-dev/2026-12-08-04-v1-ui-redesign-and-readme/spec/v1-ui-redesign-and-readme-design.md"`；本 spec 交付合并时翻为 `status: active`。**显式保留**旧 spec 中两项现行有效交互：① 侧栏收起/展开（工具栏按钮 + `⌃⌘S`、`SidebarToggle.swift`），宽/窄窗下均可用；② 菜单栏右键 / Option+左键传统 `NSMenu` 兜底。
- **对 `#1`（`agentcontroller-v1-core-design.md`）的局部演进声明**：新增 `KeyRemapper.MappingMode.secureInputPassthrough` 第 5 态以支持通用页「Secure Input 混合接管」开关关闭语义（详见下方工程裁决），同时严守 `#1` 暂停态 `.secureInputPaused` 最高优先级与防密码框泄漏铁律。
- **对 `#2`（`multi-remote-3d-assets-design.md`）的局部演进声明**：侧栏头由旧版固定三行 `62px`（`36×36` 图标槽）演进为 V1 硬件护照固定高卡片（宽窗 `76px` 配 `34×58` 竖长微缩图、窄窗 `68px` 配 `28×50` 竖长微缩图），跨断连/读电/已连接三态仍严格保持 `0.0px` 高度不变，同步更新 `SidebarHeaderLayout.selfCheck`。

### 代理工程裁决与跨模块契约
- **像素令牌与恒暗黑曜玻璃口径**：`DESIGN.md`（已过 lint）与 `v1-design-v16` 的像素级微差以 `DESIGN.md` 为权威令牌——主蓝 `#0066D6`（深色 `#3D8BFF`）、暖琥珀 `#B45309`（深色 `#F59E0B`）、未设置 `#6E6E73`、深色毛玻璃 `#161923`（主字 `#F8FAFC` / 次字 `#CBD5E1`）、卡片圆角 `14px`、浮层圆角 `20px`、窄窗底座 `172px`、检查器上下文槽固定 `60px`、全屏 3D 标注卡 `178px`；窄窗侧栏按 v16 收窄为 `184px`（宽窗 `224px`）。按 `DESIGN.md:231` 与 `v1-design-v16:2455`，**菜单栏 `StatusGlassPanel`、4 套系统浮层与全屏 3D 幕布均统一采用恒暗黑曜石玻璃（`GlassKind.darkOverlay`）**——玻璃态叠加深黑曜石磨砂，开启「降低透明度」或旧系统回退时均退化为不透明 `#161923` + 高对比 `#272D3F` 细边与浅色字（`.preferredColorScheme(.dark)`），彻底杜绝浅色模式降低透明度出现浅字白底；`SnapshotRunner` 相应收拢为深色黑曜玻璃与不透明回退两态截图。
- **Secure Input 安全防误触保护开关状态机（四态：`.relay` / `.secureInputBase` / `.secureInputPaused` / `.secureInputPassthrough`）**：
  - 两层判定优先级：`!secureInput` 恒返回 `.relay`（常规态暂停由 `TapEngine` 直接拦截，保持 `SelfTest.swift:2302` 契约且不重复重装 `hidutil`）；仅在 `secureInput == true` 分支内按 `remoteSuspended == true` -> `.secureInputPaused`（全键静默，最高优先，满足 `#1` 铁律） > `!secureInputTakeoverEnabled` -> `.secureInputPassthrough` > `.secureInputBase`（方向/OK/音量± 及 Google 静音保持内核原生，其余中转键与语音键映 `F21`，`IOHIDOnlyFilter` 放行 `[]`，同步退出非基础态并阻断语音全链路，屏底展示可用原生键浮层）判定。
  - `.secureInputPassthrough` 行为：`KeyRemapper.pairs(for: .secureInputPassthrough, model:)` 仅保留 `silentUsages`（语音键 F5 / `0x0C:0x0221` 静默至 `F21`，防止密码框误发 `F5/~`），其余全部方向/功能键交还系统原生；`IOHIDOnlyFilter.allowedKeys(for: .secureInputPassthrough)` 返回 `[]`（`back 0xF1` 与功能键不进引擎、不触发宏）；`HealthMonitor` 校验该态在位；四处非抢焦 Secure Input 提示全部抑制。
- **AI Agent Hooks 开关与无副作用启动策略**：
  - `MappingConfig.Settings` 新增可选字段 `secureInputTakeoverEnabled: Bool? = nil`、`agentHooksEnabled: Bool? = nil`（缺省均视为 `true`，100% 兼容 `v12`，无需递增 `currentVersion`）。
  - `AppServices.start()` **绝不在启动时自动向 `~/.claude/settings.json` 写文件**（保护未装 Claude Code 的用户并隔离 `--self-test` / `--snapshot`）。开关为 `true` 时正常处理 `events.sock` 上的 Agent 事件；通用页该行实时展示 `ClaudeHooks.status()`（`已写入 Claude Hooks` / `仅监听 Socket · 未写入 Hooks`），未写入时提供行内「一键写入 Hooks」按钮。用户在通用页手动切换开关时：切 `ON` 执行 `ClaudeHooks.install()` 并恢复事件处理；切 `OFF` 仅当 `~/.claude/settings.json` 存在时执行 `ClaudeHooks.uninstall()` 并忽略 `events.sock` 中非 `.showUI` 事件——**永不停止 `EventListener` Unix Socket**，确保无 Dock 常驻下第二实例 `.showUI` 唤窗恒可用。
- **Dock 策略与防孤儿闭环**：纯本机偏好 `Prefs.hideDockIcon`（默认 `true`）、`Prefs.hudDisplayMode`（默认 `"activeScreen"`）、`Prefs.screenRecordingPromptDismissed`（默认 `false`）存 `UserDefaults`。`Resources/Info-app.plist` 设 `LSUIElement = true` 防启动闪现 Dock；`GUIAppDelegate` 启动及开关变更时同步 `NSApp.setActivationPolicy(hideDockIcon ? .accessory : .regular)`（由 `.regular` 切 `.accessory` 后若设置窗原可见则立即 `makeKeyAndOrderFront` + `activate` 防系统藏窗），并动态切换首次关窗提示文案（无 Dock 态提示从菜单栏重开，有 Dock 态提示 Dock 与菜单栏）。当 `hideDockIcon == true` 时强制 `showStatusItem = true`、在高级折叠区禁用关闭开关，且 `StatusItemController` 将 `statusItem.behavior` 设为 `[]`（禁止 `⌘+拖拽` 移除，仅 `hideDockIcon == false` 时允许 `.removalAllowed`）。
- **主映射页视图范围（`MappingViewScope`）与各入口路由**：
  - `AppModel` 新增 `enum MappingViewScope: String { case activeScene, global }`（默认 `.activeScene`）；主映射页展示的 `displayedProfileID = (mappingViewScope == .activeScene) ? activeSceneID : "global"`，并与 `currentProfile` 保持单向同步。
  - 处于 `.activeScene` 时，前台切换导致 `activeSceneID` 变化，主映射页**实时自动跟随**；当 `activeSceneID == "global"` 时，Row 2 分段仅展示单一当前态胶囊（`当前前台使用全局默认基线`）避免两个重复选项同时指向 `global`。
  - 场景配置页与弹窗路由统一收口：① `id == model.activeSceneID` 行主按钮 `跳主映射页编辑`（置 `mappingViewScope = .activeScene` 并切 `.mapping`）；② `"global"` 行（当 `activeSceneID != "global"` 时）按钮 `跳主映射页编辑`（置 `mappingViewScope = .global` 并切 `.mapping`）；③ 其余非生效场景行（点行或点 `弹窗编辑…`）一律打开 `StandaloneProfileEditorSheet(profileID: id)`，绝不改写 `mappingViewScope` / `currentProfile` / `selectedKey`；④ `AddRunningAppSheet` 添加新 App 后若等于 `activeSceneID` 则跳主映射页，否则直接打开 `StandaloneProfileEditorSheet(profileID: bundle)`；⑤ `MappingDetailView` 仅保留给 Home 长按速查浮层与场景行右键「速查全表」，其编辑入口对非生效场景同样打开独立弹窗。
- **零跳动检查器、保护键与语音策略语义**：
  - `KeyInspectorView(profile: String, selectedKey: Binding<RemoteKey>, showsAdvanced: Binding<Bool>, onEditGlobal: (() -> Void)?)` 主区 3 槽为：① `日常直按`（`.tap`）、② `长按动作`（`.hold`）、③ `TV 专属模式`（`.layer(2)`），**全部 3 槽均保留 `ActionPicker` 可编辑**（忠实反映 `MappingEngine.fireTap` 层缺失回退 `tap` 的真实引擎语义，非全局选「无」按 `SlotResolver.hasEffectiveFallbackWhenUnset` 写 `Action.none` 或 `nil`，继承槽位行尾提供 `22×22` 快捷改全局按钮，且保持 `BaseTapNote.baseAction` 与 `MappingEngine.baseTapNoteParityCheck` 100% 一致）。
  - 保护判定 `isBaseProtected = [.up, .down, .left, .right, .back].contains(key) || (key == .ok && profile == "global")`：受保护键在 `日常直按` 标题旁显示中性 `原生保护` 胶囊；固定 `60px` 上下文说明槽统一调用 `BaseTapNote.inspectorGuidance(key:profile:ownTap:)`，对受保护键说明「原生输入保护：基础态锁定原生光标/退格/确认，仅功能模式未单独设置时回退此处动作」，对非全局 `.ok`（`ownTap == nil`）说明「基础态默认原生回车，可为本场景单独覆盖（如 ⌘+Return 发送）」（`ownTap == Action.none` 区分「已禁用确认键」），对其余自由键说明「自由映射键位」，保证任意切键 `0.0px` 位移。
  - 「本场景语音策略」行：当 `profile == "global"` 时显示当前全局语音工具名称、键帽符号与 `前往语音页 ›` 跳转按钮（无冗余「跟随全局」选项）；当 `profile != "global"` 时提供下拉（`跟随全局 (<全局工具名>)` + 4 款语音工具），选「跟随全局」调 `model.resetVoiceRuleToGlobal(for: profile)`，选具体工具调 `model.selectVoiceTool(toolID, for: profile)`（自动带入该工具探测默认热键与触发模式）。
  - 底部默认折叠 `PrototypeDisclosure("更多触发（双击 / 导航层）")`：包含 `.double`（双击）与 `.layer(3)`（App 导航模式），默认收起零跳动。
- **跨模块接口与边界契约（含跨模块影响文件：`Contracts.swift`、`AppServices.swift`、`EnvironmentCheck.swift`、`main.swift`、`KeyRemapper.swift`、`MappingEngine.swift`、`build.sh`、`.github/workflows/ci.yml`、`README*.md`）**：
  - `AppModel` 新增按 profile 解耦接口：`binding(for: RemoteKey, in profile: String) -> KeyBinding`、`updateBinding(for: RemoteKey, in profile: String, _ mutate: (inout KeyBinding) -> Void)`、`restoreInherited(_ key: RemoteKey, slot: MappingSlot, in profile: String)`、`resetProfileToPreset(_ profile: String) -> Bool`（无内置预设返回 `false` 不写配置）。
  - `EnvironmentCheck` 新增只读检测 `screenRecording() -> EnvCheckResult`（封装 `CGPreflightScreenCaptureAccess()`，深链 `Privacy_ScreenCapture`）与 `bluetooth() -> EnvCheckResult`（封装 `CBCentralManager.authorization`：`.allowedAlways -> .granted`、`.denied/.restricted -> .denied`、`.notDetermined -> .unknown`，深链 `Privacy_Bluetooth`，UI 将 `.denied`/`.unknown` 统一展示为未授权），支持 `PermissionStatus.snapshotMode` 确定性注入。
  - `RemoteStageView` / `RemoteAnnotationStage` 新增 `profile: String` 与 `selectedKey: Binding<RemoteKey>` 参数；`Remote3DSceneView` 拆分 `isFullscreen: Bool` 与 `darkAppearance: Bool`；`Fullscreen3DPreviewView` 仅在无拖拽位移（`< 4pt`）且命中空白幕布（未命中遥控器 `SCNNode` 及顶/底工具栏）时触发点击背景关闭。
  - `SheetScaffold` 新增带默认 `EmptyView()` 的 `headerLeading` 与 `headerBadge` 插槽。
  - `OverlayCenter` 保留 `controlModeRows` 全量返回以兼容 `#2`/`#4` 自测，新增纯函数 `islandCheatStripRows(config:profile:model:maxCount:4) -> [(RemoteKey, String)]`（场景覆盖键优先，其次 `ok`/`back`/`menu`/`home` 或对应机型键）供顶部灵动岛 4 键横条使用；新增 `AppWheelRotation.step(currentIndex:delta:count:cumulativeAngle:) -> (nextIndex: Int, nextAngle: Double, direction: Int)`（`count <= 1` 保持 `0` 角度不变）；`MappingEngine` 在 `_resetInputState`（断连/休眠/Secure Input 切换）与 `setSuspended(true)` 触发 `onCancelOverlayConfirm` 立即终止 3.0s 高危计时，确认期间暂停 `overlayIdleTimer`。
  - `ActiveScreen.current(frontAppPid: pid_t?, mode: HUDDisplayMode) -> NSScreen?`：`.activeScreen` 沿用「光标屏 > 前台窗屏 > 主屏」，`.primaryScreen` 固定主屏；`FloatingBadgeController` 与 `MappingQuickLookController` 同步接入 `frontAppPid` 与 `.fullScreenAuxiliary`。
  - CLI 快照接口：`AgentController --snapshot <outdir> [--snapshot-preset all|readme]`，未知 preset 返回退出码 `2` 并输出错误到 stderr。

- **界面约定、定稿版本与组件映射**：

| 原型路径与版本 | 适用角色/视口/状态 | 界面约定与组件映射 | 已采纳决定与契约指针 | 模拟业务边界 | 确认来源 |
|---|---|---|---|---|---|
| `../../2026-12-07-02-agentcontroller-v1-core/spec/assets/v1-design-v16/index.html`（SHA-256 `a261457e...fa35`）+ `remote-3d-viewer.js`（SHA-256 `a70a223f...cc84`） | 全量桌面用户；宽窗 `1160×744` / 窄窗 `800×816` / 全屏 3D / 独立编辑弹窗 / 菜单栏面板 / 4 套系统浮层；浅深双色 × 液态玻璃/降低透明度 × 正常/断连/失权/暂停/安全输入 | 原生 Apple **SwiftUI + AppKit + SceneKit + ScreenCaptureKit**（等价演示档原型；已知偏差：① 浏览器 Three.js+CSS3D 对应生产原生 `SCNView`+共面 `SCNPlane`；② 审阅台顶栏及 `refs`/`swiftui` 调试 Tab 不进生产；③ 原型 `alert` 占位弹窗由真实原生 `KeyLearnSheet`/`AddRunningAppSheet`/`HealthCheckSheet`/`ShortcutRecorderSheet` 承接；④ 通用页新增用户追加的「系统权限与授权」4 项状态卡，进阶旧项收入底部折叠区）。映射表见下节 | 全部 12 条 Requirement（设计令牌与零 Emoji、双形态窗与护照、零跳动检查器与两行场景卡、等高舞台与全屏 3D、非生效场景独立弹窗、通用页与权限/Dock/引擎开关、菜单栏黑曜玻璃场景行、窗口选择器、控制模式灵动岛 HUD、系统菜单 3.0s 确认、8 节点液态轮盘、快照与四语 README） | 原型中遥控器切换下拉、硬件电量/安全输入开关、窗口列表、轮盘 8 App、BlackHole 状态切换均为演示模拟；生产全部接入真实 HID/BLE、`SceneMatcher`、`WindowSwitcher`、`ScreenCaptureKit`、MRU 栈、`BlackHoleManager` 与 `VoiceHotkeyProber`；仅 `--snapshot` 注入可控 fixture | `v1-design-v16/manifest.json`（`approved_by_user_2026-12-07`）+ 根目录 `DESIGN.md` + 本轮 4 题与通用页权限追加要求的用户对话确认 |

## 界面约定与组件映射

**约定摘要**：技术栈为 100% Apple 原生 **SwiftUI + AppKit (`NSWindow` / `NSSplitViewController` / `NSPanel` / `NSToolbar` / `NSVisualEffectView`) + SceneKit (`SCNView` + `ModelIO`) + ScreenCaptureKit (`SCScreenshotManager`)**，最低目标 `macOS 14.0`（`build.sh:8`），零第三方依赖；液态玻璃与降低透明度退化收口于 `DesignSystem.swift` `GlassSurface`；布局壳为 `SettingsWindowAssembly` → `SettingsContainerViewController`（`SettingsBackdropView` + 窗口级 `Fullscreen3DOverlayHost`）→ `SettingsSplitViewController`（左 `SettingsSidebar` + 右 `.clipped()` `RootView`）；设计令牌统一收口于 `DesignSystem.swift` 对齐 `DESIGN.md:5-205`；仓内参照页为 `VoicePage.swift`（`#3`）与 `ProfilePage.swift`（`#4`）。

| 原型区域 | 项目组件与变体 | 源码路径 | 类型 | 说明 |
|---|---|---|---|---|
| 全局令牌、恒暗黑曜玻璃与圆角体系 | `Palette` / `Radius` / `GlassSurface`（新增 `.darkOverlay` → `.opaqueDark`） | `Sources/AgentController/UI/DesignSystem.swift` | 扩展 | 收敛 `DESIGN.md` 全套色板/圆角与暗色不透明退化 `#161923` |
| 主设置窗双形态壳与侧栏底栏 | `SettingsWindowLayout` / `SettingsSplitViewController` / `SettingsSidebar` | `Sources/AgentController/UI/SettingsWindow.swift` | 扩展 | 默认 `1160×744`、侧栏 `224/184px`、保留 `⌃⌘S` 收起、新增侧栏底栏当前生效场景 |
| 侧栏硬件自动识别护照 | `SidebarHeader` / `SidebarHeaderLayout` / `BatteryGlyph` | `Sources/AgentController/UI/SidebarHeader.swift` | 扩展 | 竖长 `34×58`（窄 `28×50`）缩略图、型号码 + `自动识别` 绿标、固定高 `76/68px` |
| 映射页两行场景卡与宽/窄双布局 | `MappingPage` / `SceneModeBanner` / `NarrowRemoteKeyMatrix` | `Sources/AgentController/UI/MappingPage.swift` | 扩展 + 新增 | 替换 `SceneChip` 为两行场景卡（跟随 `MappingViewScope`）；新增 `< 960px` 垂直堆叠与 2 列全键无滚矩阵 |
| 零跳动 3 槽单键检查器 | `KeyInspectorView`（主映射页与弹窗共用） | `Sources/AgentController/UI/KeyInspectorView.swift` | 新增 | 按 `profile` 参数化；固定 3 槽 + `60px` `BaseTapNote.inspectorGuidance` 槽 + 继承禁用/快捷改全局 + 语音策略 + 折叠「更多触发」 |
| 3D / 静态 2D 舞台与全屏 3D 预览 | `RemoteStageView` / `Remote3DSceneView` / `RemoteArtwork2DView` / `Fullscreen3DPreviewView` | `Sources/AgentController/UI/Remote*.swift`, `Fullscreen3DPreviewView.swift` | 扩展 | `profile`/`selectedKey` 参数化、3D/2D 等高、2D 卡片标注、全屏暗色毛玻璃与空白点击关闭（防吞拖拽）、分离 `isFullscreen` |
| 场景配置页与非生效场景弹窗 | `ProfilePage` / `StandaloneProfileEditorSheet` / `SheetScaffold` | `Sources/AgentController/UI/ProfilePage.swift`, `SheetScaffold.swift` | 扩展 + 新增 | `SheetScaffold` 补 `headerLeading`/`headerBadge`；非生效场景独立 `970×642` 编辑弹窗 |
| 语音页 / 引导 / 体检 / 速查视觉统一 | `VoicePage` / `OnboardingWizard` / `HealthCheckSheet` / `SourceTag` / `MappingDetailView` / `ActionPicker` | `Sources/AgentController/UI/*.swift` | 扩展 | 修正未选中标蓝、暖琥珀来源标、移除 `ActionPicker.swift:61` `✕` 文案与旧文案、统一 `.cardBackground` |
| 通用页、权限状态卡与 Dock / 引擎生命周期 | `GeneralPage` / `GUIAppDelegate` / `AppModel` / `EnvironmentCheck` / `Info-app.plist` | `Sources/AgentController/UI/GeneralPage.swift`, `GUIAppDelegate.swift`, `AppModel.swift`, `App/EnvironmentCheck.swift`, `Resources/Info-app.plist` | 扩展 | 硬件护照、`不在 Dock 栏常驻` 防孤儿锁、**4 项「系统权限与授权」实时状态与一键跳转卡**、多屏 HUD / Secure Input / Hooks 开关、折叠高级区、去 `seizeDevice` |
| 菜单栏黑曜玻璃面板与当前场景行 | `StatusItemController` / `StatusPanelView` | `Sources/AgentController/UI/StatusItemController.swift` | 扩展 | 恒暗 `.darkOverlay` 玻璃、真实遥控微缩图、`BatteryGlyph` + `%`、独立「当前启用场景」行 + `映射 ›` 跳转、保留右键菜单 |
| 4 套同向动效系统浮层与防误触取消 | `OverlayCenter` / `WindowPickerView` / `ControlModeIslandView` / `SystemMenuView` / `AppWheelView` / `FloatingBadgeController` | `Sources/AgentController/UI/OverlayCenter.swift`, `StatusItemController.swift`, `ScreenGeometry.swift`, `Mapping/MappingEngine.swift` | 扩展 | 深色黑曜玻璃 + 4 套原生 SwiftUI 同向动效 + `ScreenCaptureKit` 实图升级 + 3.0s 向上红底填满 + 8 节点悬浮玻璃轮盘 |
| 快照流水线与四语 V1 README | `SnapshotRunner` / `README*.md` / `assets/readme/screenshots/` | `Sources/AgentController/UI/SnapshotRunner.swift`, `README*.md`, `.github/workflows/ci.yml` | 扩展 + 新增 | `1160×744` / `800×816` + 非空浮层 fixture + `--snapshot-preset all|readme` + 四语 README |

**还原要点**：系统蓝 `#0066D6`/`#3D8BFF` 仅限当前选中键、焦点环与主操作按钮；暖琥珀 `6px` 点 `#B45309`/`#F59E0B` 仅限场景覆盖；所有已映射动作名统一使用主文字色；未设置使用 `#6E6E73`；全仓零 Emoji（含 `ActionPicker.swift:61` 提示文案）；所有动效在 `accessibilityReduceMotion == true` 时降级为无位移淡入/瞬切；恒暗玻璃表面（4 浮层、菜单栏面板、全屏 3D 幕布）在 `accessibilityReduceTransparency == true` 下统一退化为不透明 `#161923` + 高对比边线。

## 行为规范

### Requirement: 统一设计令牌、零 Emoji 与暗色玻璃降级
系统 SHALL 将 `DESIGN.md` 色彩、圆角与恒暗玻璃令牌统一收口至 `DesignSystem.swift`，全 UI 文案与四语文档严禁出现任何 Emoji，系统蓝仅用于当前选中态、焦点环与主操作按钮，场景专属覆盖使用暖琥珀标识，且所有恒暗玻璃表面（4 套浮层、菜单栏面板、全屏 3D 幕布）在开启「降低透明度」时 SHALL 退化为不透明 `#161923`。

#### Scenario: 静态与纯逻辑自检拦截 Emoji 与暗色玻璃降级违例
- **GIVEN** 运行 `--self-test ui` 校验全部 UI 常量、文案与 `GlassSurface` 外观矩阵
- **WHEN** 检查 `GlassSurface.appearance(kind: .darkOverlay, glassAvailable: true, reduceTransparency: true)` 及 `ActionPicker`、`SystemMenuCatalog`、`HintBarCatalog`、`GeneralPage`、`ProfilePage`、`StatusPanelView` 全部 UI 文案
- **THEN** `GlassSurface` 返回 `.opaqueDark`（不透明 `#161923`），且所有文案经 `SecureInputTips.containsEmoji` 检验零命中（含移除 `ActionPicker.swift:61` 的 `✕`）

#### Scenario: 非选中态场景覆盖与继承槽位严格遵循统一配色
- **GIVEN** 当前检视场景为非全局场景 `scene:claude_code`，`home` 已覆盖、`menu` 继承全局、当前选中键为 `ok`
- **WHEN** 渲染 `SourceTag`、2D/3D 舞台标注、检查器槽位与通用矢量回退视图
- **THEN** 仅选中键 `ok` 使用系统蓝 `#0066D6`/`#3D8BFF`，未选中键 `home` 的覆盖标记使用暖琥珀色且动作名使用主文字色，未选中继承键 `menu` 动作名亦使用主文字色

### Requirement: 双形态响应式设置窗（宽 1160×744 / 窄 800×816）与侧栏护照
系统 SHALL 默认以 `1160×744`（侧栏 `224px`）打开设置窗并在窗宽 `< 960px` 时切换为独立窄窗布局（目标尺寸 `800×816`、侧栏 `184px`、保留 `⌃⌘S` 与工具栏侧栏收起），侧栏顶部 SHALL 展示固定高度的硬件自动识别护照（竖长遥控器真实缩略图、型号名、型号码、`自动识别` 绿标与连续填充 `BatteryGlyph` + 百分比，禁止电池化学/充电口文案），侧栏底部 SHALL 展示当前实时生效场景的官方品牌 Logo、名称与实时连接点。

#### Scenario: 窗宽跨越 960px 断点切换宽/窄形态且窄窗全键矩阵零滚零溢出
- **GIVEN** 设置窗初始尺寸为 `1160×744`（`SettingsWindowLayout.defaultSize`）
- **WHEN** 窗宽缩窄至 `800×816`（`< 960px`）后再恢复至 `960px` 以上
- **THEN** `800px` 时 `isNarrow == true`、侧栏宽度收窄至 `184px`（玻璃态含左右边距 `200px`），映射页切换为垂直堆叠（上方左 `172px` 3D/2D 底座 + 右侧 2 列全 13–15 键无滚动矩阵，下方满宽检查器），页面无横向溢出；`>= 960px` 时恢复宽窗 `224px` 侧栏与左右两栏布局

#### Scenario: 侧栏硬件护照在断连、读电与已连接态下保持固定高度并随生效场景刷新底栏
- **GIVEN** 硬件识别为 `RC003-MS`，依次处于断连、连接中读电、电量 `86%` 三态，且前台复合场景切至 `scene:claude_code`
- **WHEN** 渲染 `SidebarHeader` 与 `SettingsSidebar` 底栏
- **THEN** 侧栏头在三态下高度恒定（宽窗 `76px` / 窄窗 `68px`），展示竖长缩略图、设备名、`RC003-MS`、`自动识别` 与对应电量文案（零电池化学文案）；底栏同步展示 `Claude Code` 官方图标、名称与绿色实时点

### Requirement: 两行场景横幅与 `0.0px` 零跳动单键检查器
系统 SHALL 在映射页顶部渲染两行场景模式卡（Row 1 场景身份/匹配规则/`管理全部场景 ›`；Row 2 `当前生效 | 全局默认` 范围切换与暖琥珀覆盖计数，处于「当前生效」时自动跟随前台场景变化），并渲染零跳动 `KeyInspectorView`（固定 3 槽 `日常直按`/`长按动作`/`TV 专属模式` + 固定 `60px` `BaseTapNote.inspectorGuidance` 上下文说明槽 + 本场景语音策略 + 默认折叠的 `更多触发（双击 / 导航层）`，支持非全局继承槽位显式禁用 `Action.none`、一键恢复继承与快捷改全局）。

#### Scenario: 保护键与自由映射键连续切换检查器零垂直位移
- **GIVEN** `KeyInspectorView` 折叠区收起，检视 `scene:claude_code`，依次点击受保护键 `.up`、非全局 `.ok`（`ownTap == nil`）与自由键 `.home`
- **WHEN** 渲染固定 3 槽与 `60px` 上下文说明槽
- **THEN** 3 个主槽高度与顺序恒定且均保持可编辑，`.up` 显示中性 `原生保护` 胶囊与保护说明，非全局 `.ok` 说明默认原生回车且支持本场景覆盖，`.home` 显示自由映射说明，底部语音策略行垂直位移为 `0.0px`

#### Scenario: 主映射页「当前生效」自动跟随前台且全局态去重语音策略与范围切换
- **GIVEN** 主映射页 `mappingViewScope == .activeScene`，权威生效场景从 `scene:claude_code` 切换为 `"global"`
- **WHEN** 观察两行场景模式卡与检查器底部「本场景语音策略」
- **THEN** 场景卡实时切为「全局默认（Global）」并在 Row 2 合并为单一基线状态展示（不出现两个均指向 `global` 的重复分段），检查器底部语音行展示当前全局语音工具与 `前往语音页 ›` 入口而非冗余的「跟随全局」选项

### Requirement: 3D 与静态平面舞台等高无跳动且全屏 3D 预览支持毛玻璃幕布与背景退出
系统 SHALL 保持内嵌 `3D` 与 `静态平面` 舞台高度一致、静态平面不可拖拽且 2D 标注采用统一卡片底框，分离 `Remote3DSceneView` 的 `isFullscreen` 与 `darkAppearance` 参数使全屏 3D 标注卡宽为 `178px`，并让 `Fullscreen3DPreviewView` 采用暗色黑曜石毛玻璃幕布、顶栏显示当前生效场景官方 Logo 且支持 `Esc` 或短点空白背景（拖拽位移 `< 4pt` 且未命中遥控器节点）关闭。

#### Scenario: 切换 3D 与静态平面无高度跳动，全屏拖拽旋转不误关闭而点空白背景立即退出
- **GIVEN** 映射页处于宽窗 `3D` 视角，随后切至 `静态平面` 并打开 `Fullscreen3DPreviewView`
- **WHEN** 在全屏 3D 舞台内先拖拽 `80pt` 旋转遥控器，再短点遥控器与工具栏之外的暗色幕布空白处
- **THEN** `3D` 与 `静态平面` 舞台高度严格相等；拖拽 `80pt` 正常旋转模型且不关闭全屏；短点空白幕布与按 `Esc` 均立即退出全屏 3D 预览

### Requirement: 场景配置页当前生效跳转与非生效场景独立弹窗编辑
系统 SHALL 在场景配置页对当前实时生效场景与全局默认行提供 `跳主映射页编辑`（切至 `.mapping` 并定位对应 `MappingViewScope`），对任意非生效专用场景提供 `弹窗编辑…`（点击行或按钮均打开 `970×642` 独立 `SheetScaffold` 弹窗复用舞台与 `KeyInspectorView`），且独立弹窗编辑或添加新 App 全程 MUST 不改动主映射页 `mappingViewScope`、`selectedKey` 或实时生效的 `activeScene`。

#### Scenario: 非生效场景独立弹窗编辑与添加未激活 App 不污染当前生效场景
- **GIVEN** 实时生效场景为 `scene:claude_code`，主映射页停在 `.activeScene` 且选中键为 `.ok`
- **WHEN** 用户在场景配置页点击非生效场景 `com.spotify.client` 的 `弹窗编辑…`，在弹窗中选 `.right` 修改 `TV 专属模式` 绑定后关闭；再通过 `AddRunningAppSheet` 添加未在前台的 `com.apple.TextEdit`
- **THEN** `com.spotify.client` 的新绑定持久化并热重载，`com.apple.TextEdit` 创建后直接在独立弹窗中打开编辑；全程 `model.mappingViewScope` 保持 `.activeScene`、`model.selectedKey` 保持 `.ok`、`model.activeSceneID` 保持 `scene:claude_code`

#### Scenario: 独立弹窗「重置为预设」对内置场景恢复官方绑定、对自定义场景安全返回 false
- **GIVEN** 用户已改写内置场景 `com.spotify.client` 的键位，另存在自定义场景 `com.example.custom`
- **WHEN** 分别调用 `model.resetProfileToPreset("com.spotify.client")` 与 `model.resetProfileToPreset("com.example.custom")`
- **THEN** 内置场景恢复为 `SceneCatalog` 官方默认绑定并落盘返回 `true`；自定义场景配置不受影响并返回 `false`

### Requirement: 通用页硬件护照、「不在 Dock 栏常驻」防孤儿策略与引擎开关
系统 SHALL 在通用页展示硬件自动识别护照（直达全屏 3D 预览）、默认开启的「不在 Dock 栏常驻」开关（同步 `Info-app.plist` `LSUIElement=true` 与 `NSApp.setActivationPolicy`，开启时强制锁定菜单栏图标可见且禁用 `⌘+拖拽` 移除）、多显示器 HUD 位置偏好、Secure Input 混合接管开关、ATVV `MIC_EXTEND` 与 AI Agent Hooks 开关、底部折叠「高级与维护」（删除 `seizeDevice` 死开关）及 `AgentController v1.0.0 (com.agentcontroller.app)` 页脚。

#### Scenario: 「不在 Dock 栏常驻」锁定菜单栏入口且关闭 Agent Hooks 不中断二次启动唤窗
- **GIVEN** `hideDockIcon == true`（默认），用户在通用页关闭「AI Agent Hooks 审批联动」
- **WHEN** 检查菜单栏开关状态、`statusItem.behavior`、文件系统 `~/.claude/settings.json` 与通过 `events.sock` 发送 `.showUI` 事件
- **THEN** 菜单栏图标保持强制开启、折叠高级区中「显示菜单栏图标」不可关闭、`statusItem.behavior` 不含 `.removalAllowed`；启动时不会对未装 Claude Code 的机器静默创建 `~/.claude/settings.json`，关闭开关后忽略非 `.showUI` Agent 事件但 `EventListener` 持续响应 `.showUI` 正常唤起设置窗

#### Scenario: 关闭 Secure Input 混合接管切至 `.secureInputPassthrough` 且暂停态始终优先
- **GIVEN** 用户在通用页将 `secureInputTakeoverEnabled` 置为 `false`
- **WHEN** 案例 A：遥控未暂停且系统进入 Secure Input；案例 B：遥控处于暂停态且系统进入 Secure Input；案例 C：非 Secure Input 态下遥控暂停
- **THEN** 案例 A 进入 `.secureInputPassthrough`（仅保持语音键静默至 `F21`，其余键原生直通、`IOHIDOnlyFilter` 放行集为 `[]`、抑制四处 Secure Input 提示）；案例 B 仍最高优先进入 `.secureInputPaused`（全键静默）；案例 C 保持 `.relay` 不重装 `hidutil`

### Requirement: 通用页「系统权限与授权」实时状态与一键跳转授权
系统 SHALL 在通用页主区展示独立的「系统权限与授权」分组，只读检测并实时呈现辅助功能（必需）、输入监控（必需）、蓝牙（必需）与屏幕录制（可选 · 窗口选择器实时缩略图）4 项授权状态，每项提供一键跳转对应系统设置授权面板的操作按钮（辅助功能与输入监控未授权时先登记请求再跳转），并支持手动刷新及窗口重新激活时自动刷新。

#### Scenario: 通用页展示 4 项权限实时状态并支持屏幕录制一键授权复查
- **GIVEN** 辅助功能与蓝牙已授权、输入监控未授权、屏幕录制未授权且用户此前已关闭窗口选择器的一次性提醒
- **WHEN** 用户打开通用页查看「系统权限与授权」分组并点击输入监控与屏幕录制行的授权按钮，随后系统权限变为已授权并返回窗口
- **THEN** 4 项分别准确展示 `已授权` / `未授权` / `已授权` / `可选 · 未开启` 状态胶囊；点击后分别导向 `Privacy_ListenEvent` 与 `Privacy_ScreenCapture`（且查询状态本身绝不静默弹系统授权框）；窗口重获焦点刷新后两项均更新为绿色 `已授权`

### Requirement: 菜单栏黑曜玻璃 StatusGlassPanel 独立「当前启用场景」行
系统 SHALL 让菜单栏 `StatusGlassPanel` 采用 `DESIGN.md` 恒暗黑曜石玻璃表面（`GlassKind.darkOverlay`，降低透明度退化为不透明 `#161923`），顶部展示真实自动识别遥控器微缩图与 `BatteryGlyph` + 百分比，其下独立展示「当前启用场景」行（官方 22% Squircle Logo、场景名、`自动跟随`/`全局默认` 胶囊与 `映射 ›` 按钮），并保留右键 / Option+左键 `NSMenu` 兜底。

#### Scenario: 菜单栏面板点击「当前启用场景」的映射跳转直达对应场景
- **GIVEN** 当前权威生效场景为 `scene:agy_cli`，设置窗此前停留在「通用」页且 `mappingViewScope == .global`
- **WHEN** 用户左键打开菜单栏 `StatusGlassPanel` 查看「当前启用场景」行并点击 `映射 ›`
- **THEN** 面板以暗色黑曜石玻璃渲染 Antigravity CLI 12×10 彩虹像素图标、`Antigravity CLI` 与 `自动跟随` 胶囊；点击后收起面板、置前设置窗、置 `mappingViewScope = .activeScene` 并切至 `.mapping`

### Requirement: 窗口选择器同向动效、结构卡与 ScreenCaptureKit 实图升级
系统 SHALL 将窗口选择器重构为恒暗黑曜石液态玻璃卡片组，默认预选 `index = 1`（上一窗口），通过 `@Namespace` + `.matchedGeometryEffect(id: "winFocus")` 与 `.snappy(duration: 0.24, extraBounce: 0.04)` 沿左/右方向平移焦点环；默认展示原生窗口结构卡，当 `CGPreflightScreenCaptureAccess() == true` 时静默用 `ScreenCaptureKit` 异步加载实时窗口缩略图（失败回退结构卡），未授权且未提醒过时展示一次性非侵入提醒条。

#### Scenario: 未授屏幕录制权限仅提醒一次，已授权时自动升级 ScreenCaptureKit 实图
- **GIVEN** `CGPreflightScreenCaptureAccess()` 为 `false` 且 `Prefs.screenRecordingPromptDismissed == false`
- **WHEN** 首次打开窗口选择器，点击提示条中的「知道了」或「前往授权」，关闭后再次打开；之后在已授权状态下打开窗口选择器
- **THEN** 首次打开渲染结构卡并展示一次性非侵入提示条；操作后 `screenRecordingPromptDismissed` 持久化为 `true`，再次打开不再提醒（用户仍可在通用页「系统权限与授权」随时开启）；已授权时异步切换为实时窗口缩略图，抓图失败安全回退结构卡

### Requirement: App 控制模式顶部灵动岛 HUD 与三件套方向弹簧动效
系统 SHALL 在进入 App 控制模式（层 2）时由持久 SwiftUI 视图驱动非抢焦三件套提示：顶部居中暗色玻璃灵动岛横幅（含场景官方 Logo、状态标签与 `islandCheatStripRows` 最多 4 键横向速查条，`.move(edge: .top)` + `.scale(0.94, anchor: .top)` `.spring(response: 0.32, dampingFraction: 0.82)` 进退场）、右下角常驻带图标角标（`.move(edge: .trailing)` 且含 `.fullScreenAuxiliary`）与屏底暗色玻璃单行 `HintBarView`（采用常驻值类型视图 + 离屏同步测宽 + `CATransaction` 帧提交 + 整窗 `NSAnimationContext` 同步淡入淡出，超宽由 `HintFlowLayout` 换行兜底不裁切，且在安全输入保护态展示真实可用原生键浮层），全量遵循 `hudDisplayMode` 显示器偏好并在切前台场景时水平方向滑移刷新；菜单栏气泡同步采用同套 4 态离屏测宽与整窗同步淡入淡出。

#### Scenario: 进入层 2、切前台场景与多屏偏好切换同步驱动三件套无重建闪烁
- **GIVEN** 前台场景为 `scene:claude_code`，分别在 `hudDisplayMode == .activeScreen` 与 `.primaryScreen` 下运行
- **WHEN** 按 TV 进入层 2、切前台至 `com.spotify.client`、再按 TV 退出回到层 0
- **THEN** 三件套落在策略指定显示器（活跃屏或固定主屏），顶部灵动岛展示 Claude Code Logo 与 4 键优先级速查条（完整 `controlModeRows` 契约不受破坏），切至 Spotify 时平滑水平滑移更新为 Spotify 图标与键位，退出层 2 后平滑退场收起

### Requirement: 系统功能菜单 2D 同向焦点与高危项 3.0s 向上填满安全确认
系统 SHALL 在系统功能菜单展示 3×3 原生 SF Symbols 常规网格与清晰分隔的高危区 3 项（`退出当前 App`、`锁定屏幕`、`显示器睡眠`，高 `82px`），以 2D `matchedGeometryEffect(id: "sysTileFocus")` + `.snappy(duration: 0.20)` 滑移焦点；任意高危项 MUST 持续按住遥控 OK 或鼠标左键 `3.0s` 完成自下而上 `#DC2626` 红色填满（`0% -> 100%` + 等宽实时倒计时 `.contentTransition(.numericText(countsDown: true))`）方可执行，提前松手在 `0.18s` 内向下平滑清空，且确认期间暂停空闲计时并在断连、休眠、暂停或焦点移动时立即中止计时绝不误执行。

#### Scenario: 持续按住高危项满 3.0s 执行，提前松手或蓝牙断连立即取消
- **GIVEN** 系统功能菜单打开且焦点位于高危项 `锁定屏幕`
- **WHEN** 案例 A：按住 OK `1.2s` 后松手；案例 B：按住 OK `1.5s` 时触发引擎 `_resetInputState`（断连/休眠）或 `setSuspended(true)`；案例 C：在菜单已打开 `8s` 后鼠标按住 `锁定屏幕` 满 `3.0s`
- **THEN** 案例 A 填充条在 `0.18s` 内向下回退至 `0%` 且不执行；案例 B 通过 `onCancelOverlayConfirm` 立即中止确认计时，后续绝不误锁屏；案例 C 确认期间空闲计时器已暂停，满 `3.0s` 填满 `100%` 后关闭菜单并执行 `lock_screen`

### Requirement: 液态玻璃 App 轮盘 8 节点悬浮环与最短弧连续旋转
系统 SHALL 将 `KeyMapperApp` MRU 栈容量提升至 `8`，将 App 轮盘重构为悬浮环形恒暗液态玻璃轨道（无外围矩形框）+ 居中 `172px` 磨砂透镜（显示选中 App 图标、名称、分类徽章与外圈 3.0s 径向倒计时表圈），通过 `AppWheelRotation.step` 维护 `cumulativeAngle` 与 `.interactiveSpring(response: 0.30, dampingFraction: 0.82)` 按最短弧连续旋转（配中心透镜 `.offset(x: dir * 16)` 切换），并在 `count == 0` 或 `count == 1` 时呈现稳定空态/单节点态。

#### Scenario: 8 节点跨首尾连续累进角度且 0/1 节点边界安全不异常
- **GIVEN** 案例 A：轮盘含 `8` 个应用，位于索引 `7`、`cumulativeAngle == 315.0`；案例 B：轮盘含 `0` 或 `1` 个应用
- **WHEN** 案例 A 向右按一次（`delta = +1`）再向左按一次（`delta = -1`）；案例 B 按左右方向键
- **THEN** 案例 A 输出 `(nextIndex: 0, nextAngle: 360.0, direction: +1)` 再回 `(7, 315.0, -1)` 零反向回甩，每次按键重置 3.0s 径向倒计时；案例 B 保持角度 `0.0` 且 `0` 应用时在悬浮环内展示无最近应用提示并于 3.0s 自动关闭

### Requirement: 增强型确定性快照流水线与四语言 V1 README 交付
系统 SHALL 扩展 `SnapshotRunner` 支持 V1 宽/窄标准尺寸（`1160×744` / `800×816`）、非空 4 套系统浮层、通用页权限卡与非生效场景弹窗确定性 fixture，以及 `--snapshot-preset all|readme`（非法 preset 返回退出码 `2`），并在 CI `ui-snapshots` 门禁验证预期 PNG 清单齐全且零 `截图失败`；同时基于 CI 产出的真实 V1 截图（落盘 `assets/readme/screenshots/`）与 `assets/readme/` 44 项方案 B 四语言素材，按 `beautify-github-readme` 与 `style-brief.md` 交付 `README.md`（简体中文）、`README.en.md`、`README.ja.md` 与 `README.ko.md`。

#### Scenario: CI 校验 V1 与 README 预设快照零缺失且未知预设以退出码 2 拒绝
- **GIVEN** 在 `xcode-27` 执行 `--snapshot snapshots --snapshot-preset readme` 与 `--snapshot snapshots --snapshot-preset invalid`
- **WHEN** 校验输出目录、`snapshot.log` 与进程退出码
- **THEN** `readme` 预设产出全部声明的 V1 宽/窄窗、全屏 3D、语音页、场景页与独立弹窗、通用页（含护照与权限卡）、菜单栏黑曜玻璃场景行及 4 套非空浮层 PNG 且 `snapshot.log` 零 `截图失败`；非法 preset 以退出码 `2` 退出

#### Scenario: 四语言 README 资源路径、语言互链与零 Emoji 静态校验全通过
- **GIVEN** 仓库根目录落盘 `README.md`、`README.en.md`、`README.ja.md`、`README.ko.md` 及 `assets/readme/screenshots/*.png`
- **WHEN** 运行静态链接与规范核验检查 4 份 README
- **THEN** 4 份文档均具备顶部四语互链与完整 6 章结构（嵌入 `hero.svg`、`section-01..06.svg`、`hardware-lineup.png`、`install-path.svg`、`ble-channels.svg`、`scene-voice-map.svg` 及真实 V1 应用截图），所有相对路径 100% 存在、零 Emoji、零旧 MiRemote 死链
