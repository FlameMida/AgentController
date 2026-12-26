# 全窗体 SwiftUI UI/UX 重设计、4 套同向动效浮层与 V1 README 实施计划

> **执行方式**：用 executing-plans skill 逐任务执行；没有该 skill 的环境从任务 1 起按序执行。进度只看本文件的复选框，完成一步勾一步。
>
> **偏差处理**：小偏差（路径笔误、意图明确的遗漏）就地修正并记入执行记录；接口、数据结构等契约级偏差停下问计划作者，不猜着改。
>
> **计划格式**：9.3

**目标**：严格按 `DESIGN.md` 与定稿 `v1-design-v16` 落地 AgentController V1 全窗体原生 SwiftUI + AppKit + SceneKit + ScreenCaptureKit 界面重设计（含通用页 4 项实时授权与一键跳转、不在 Dock 常驻防孤儿闭环、菜单栏黑曜玻璃场景行、非生效场景独立弹窗编辑）、4 套同向克制动效系统浮层（含 3.0s 向上填满高危确认与 8 节点悬浮玻璃轮盘），正式取代旧 active UI Spec，并经增强 `--snapshot` 在 `xcode-27` CI 采集真实应用截图重写中/英/日/韩四语 V1 README。

**Spec**：`.spec-dev/2026-12-08-04-v1-ui-redesign-and-readme/spec/v1-ui-redesign-and-readme-design.md`

**非目标与全局约束**：
- **非目标**：不重做 `#1`–`#4` 底层 BLE/ATVV/HID/音频管线、`.usdz` 模型、语音热键探测或 13 场景匹配引擎；不将 `.spec-dev/remote-references/photos/` 打包进 `.app`；不将「屏幕录制」设为首启阻塞门槛；零第三方 UI/动效/截图库。
- **硬约束**：
  - 严格零 Emoji（全代码、界面、通知、快照与四语 README）；四空格缩进；中文注释只写「为什么」。
  - 统一配色原则：系统蓝 `#0066D6`/`#3D8BFF` 仅限当前选中键、焦点环与主操作按钮；暖琥珀 `6px` 点 `#B45309`/`#F59E0B` 仅限场景专属覆盖；已映射动作文本统一使用主文字色；未设置使用 `#6E6E73`。
  - 恒暗黑曜石玻璃（`GlassKind.darkOverlay`）：4 套浮层、菜单栏 `StatusGlassPanel` 与全屏 3D 幕布在「降低透明度」或回退态下必须退化为不透明 `#161923` + 高对比 `#272D3F` 细边（绝不退化为浅灰白底）。
  - 窗口与断点：宽窗默认 `1160×744`（侧栏 `224px`），`< 960px` 独立窄窗目标 `800×816`（侧栏 `184px`、左 `172px` 底座 + 2 列全 13–15 键零滚动矩阵、零横向溢出）；检查器固定 3 槽 + 固定 `60px` 上下文槽（`0.0px` 零跳动，V1.2.1 已移除第 4 槽与层 1）。
  - 防孤儿与防误触：`hideDockIcon == true` 时锁住 `showStatusItem == true` 且 `statusItem.behavior = []`；关闭 `agentHooksEnabled` 绝不停止 `events.sock`；`!secureInput` 恒返 `.relay`，`secureInput == true` 下 `.secureInputPaused` 始终高于 `.secureInputPassthrough`；系统菜单 `3.0s` 高危确认在断连/休眠/暂停/松手时立即取消。
  - 编译与验真环境：本机无完整 Xcode（CommandLineTools 缺 `SwiftUIMacros`），本地以 `swiftc -parse`、脚本检查与静态扫描快检，完整编译、`--self-test`、`package-lint` 与 `--snapshot` 视觉验证统一在 GitHub Actions `xcode-27` 执行。

**架构与关键取舍**：详见 Spec「关键决策」。按真实依赖切为 9 个纵向任务：T01 收敛设计令牌、暗色玻璃降级与全部底层/跨模块开关契约；T02 落地 `AppModel` 按 profile 解耦接口与宽/窄双形态窗壳及侧栏护照/底栏；T03 落地零跳动 `KeyInspectorView`、两行 `SceneModeBanner`、独立窄窗全键矩阵、等高 3D/2D 与全屏 3D 舞台及全页配色清理；T04 落地场景配置页与非生效场景 `970×642` `SheetScaffold` 独立编辑弹窗；T05 落地通用页（硬件护照 + 4 项系统权限状态与一键授权 + 不在 Dock 常驻防孤儿锁 + 引擎开关 + 折叠高级区）与恒暗黑曜玻璃 `StatusGlassPanel`；T06 落地窗口选择器（`matchedGeometryEffect` + `ScreenCaptureKit` 实图升级 + 一次性提醒）与 App 控制模式顶部灵动岛三件套动效 HUD；T07 落地系统功能菜单（2D 焦点滑移 + 3.0s 向上红底填满安全确认）与 8 节点液态玻璃悬浮 App 轮盘；T08 升级 `SnapshotRunner`（V1 尺寸 + 非空浮层/弹窗 fixture + `--snapshot-preset all|readme`）与 CI 门禁并执行 `xcode-27` 全量校验与视觉核对；T09 从 CI `ui-snapshots` 抽取精选真实 V1 应用截图并结合 `assets/readme/` 44 项素材按 `beautify-github-readme` 与 `style-brief.md` 交付四语言 V1 README。

**界面定稿**：
- 设计系统：`DESIGN.md`（`@google/design.md lint` 零错误零警告）
- 定稿原型：`.spec-dev/2026-12-07-02-agentcontroller-v1-core/spec/assets/v1-design-v16/index.html`（SHA-256 `a261457e...fa35`）+ `remote-3d-viewer.js`（SHA-256 `a70a223f...cc84`）
- 约定摘要、组件映射表与还原要点：见 Spec「界面约定与组件映射」一节；因本机无 Xcode，界面还原自查以推送特性分支触发 GitHub Actions `xcode-27` `ui-snapshots` 产出真实 PNG 并逐屏目视对照定稿完成。

**测试命令**：
- 单个测试：`./build.sh && .build/AgentController --self-test <suite>`（CI `xcode-27`；`<suite>` 为 `config|mapping|hid|health|ui`）
- 快检：`swiftc -parse Sources/AgentController/*/*.swift && bash -n scripts/*.sh && python3 -c "import pathlib,re,sys; bad=[f'{p}:{i}' for p in pathlib.Path('Sources/AgentController/UI').glob('*.swift') for i,l in enumerate(p.read_text().splitlines(),1) if re.search(r'[\U0001F000-\U0001FAFF\u2600-\u27BF\uFE0F]',l)]; sys.exit(print('\n'.join(bad)) or 1 if bad else 0)"`
- 受影响范围：`--self-test` 全部相关套件（`config`、`mapping`、`hid`、`health`、`ui`）+ `scripts/package-lint.sh` + `--snapshot`
- 全量：GitHub Actions `xcode-27` 完整工作流（`test` + `package-gate` + `ui-snapshots`）

**收尾预先决定**：做完再问

## 任务导航

| 任务 | 依赖 | 消费接口 | 产出接口 |
|---|---|---|---|
| T01 令牌体系、恒暗玻璃降级与底层开关/防误触契约 | — | `GlassSurface`, `KeyRemapper`, `MappingEngine`, `AppServices`, `EnvironmentCheck` | `Palette` V1 全色板、`Radius` V1、`GlassKind.darkOverlay` / `.opaqueDark`、`MappingMode.secureInputPassthrough`、`MappingConfig.Settings.{secureInputTakeoverEnabled,agentHooksEnabled}`、`MappingEngine.onCancelOverlayConfirm`、`KeyMapperApp.mruCapacity == 8`、`EnvironmentCheck.{screenRecording,bluetooth}`、`HUDDisplayMode`、`ActiveScreen.current(frontAppPid:mode:)`、`build.sh` `-framework ScreenCaptureKit` |
| T02 `AppModel` 解耦接口、双形态设置窗壳与侧栏护照/底栏 | T01 | `Palette`, `Radius`, `Prefs`, `SceneBrandLogoView`, `RemoteArtwork2DView` | `AppModel.MappingViewScope`、`AppModel.{binding(for:in:),updateBinding(for:in:_:),restoreInherited(_:slot:in:),resetProfileToPreset(_:)}`、`SettingsWindowLayout`（`1160×744` / `800×816` / `224` / `184`）、`SidebarHeader`（`76/68px` 固定护照）、`SettingsSidebar` 生效场景底栏 |
| T03 零跳动检查器、两行场景卡、窄窗矩阵、等高舞台与全页配色统一 | T01, T02 | `AppModel` 按 profile 接口、`SettingsNav.narrowWindow`、`BaseTapNote.baseAction`、`Palette` | `KeyInspectorView`、`BaseTapNote.inspectorGuidance`、`SceneModeBanner`、`NarrowRemoteKeyMatrix`、`RemoteStageView(profile:selectedKey:)`、`Remote3DSceneView(isFullscreen:darkAppearance:)`、`Fullscreen3DPreviewView` 暗色毛玻璃与空白点击退出、`SourceTag` 暖琥珀化与全页配色清理 |
| T04 场景配置页当前生效跳转与非生效场景独立弹窗编辑 | T02, T03 | `KeyInspectorView`, `RemoteStageView(profile:selectedKey:)`, `AppModel.resetProfileToPreset` | `SheetScaffold(headerLeading:headerBadge:)`、`StandaloneProfileEditorSheet(profileID:)`、`ProfilePage` 双路由（`跳主映射页编辑` / `弹窗编辑…`）、`AddRunningAppSheet` 与 `MappingDetailView` 路由收口 |
| T05 通用页护照、4 项权限实时授权卡、Dock 防孤儿策略与黑曜玻璃菜单栏 | T01, T02, T03 | `EnvironmentCheck.{screenRecording,bluetooth}`, `GlassKind.darkOverlay`, `ClaudeHooks`, `MappingMode.secureInputPassthrough` | `GeneralPage`（硬件护照、4 项权限与一键授权卡、不在 Dock 常驻防孤儿锁、引擎开关、折叠高级区、去 `seizeDevice`）、`Resources/Info-app.plist` (`LSUIElement=true`)、`GUIAppDelegate` 动态 ActivationPolicy、`StatusPanelView` 黑曜玻璃与独立「当前启用场景」行 + `映射 ›` 跳转 |
| T06 窗口选择器动效与 `ScreenCaptureKit` 实图 + 控制模式灵动岛三件套 HUD | T01, T05 | `GlassKind.darkOverlay`, `ActiveScreen.current(frontAppPid:mode:)`, `EnvironmentCheck.screenRecording`, `SceneBrandLogoView` | `WindowPickerView`（`matchedGeometryEffect("winFocus")` + `.snappy` + 结构卡 / `ScreenCaptureKit` 异步实图 + 一次性提醒）、`ControlModeIslandView` + `OverlayCenter.islandCheatStripRows`、`FloatingBadgeController` 持久方向弹簧与 `.fullScreenAuxiliary`、暗色单行 `HintBarView` |
| T07 系统功能菜单 `3.0s` 向上填满安全确认与 8 节点液态玻璃 App 轮盘 | T01, T06 | `GlassKind.darkOverlay`, `MappingEngine.onCancelOverlayConfirm`, `KeyMapperApp.mruCapacity == 8`, `SceneBrandLogoView` | `SystemMenuCatalog`（`3.0s` 与规范标题）、`SystemMenuView`（2D `matchedGeometryEffect` + 3.0s 向上 `#DC2626` 填满/倒计时/回退 + 鼠标与 OK 双持 + 断连取消）、`AppWheelRotation.step`、`AppWheelView`（8 节点悬浮玻璃环 + `172px` 居中透镜 + 3s 径向倒计时 + `cumulativeAngle` 旋转） |
| T08 增强型 `SnapshotRunner`、`--snapshot-preset` 与 CI 视觉还原门禁 | T02, T03, T04, T05, T06, T07 | 全部 V1 UI 视图、浮层与弹窗 | `SnapshotPreset`（`all|readme`，非法退出码 `2`）、`SnapshotRunner.{v1UISnapshotNames,readmeSnapshotNames}`、非空 4 浮层/弹窗/权限卡 fixture、暗色方案 B 展台、`.github/workflows/ci.yml` 快照零失败门禁与 `xcode-27` 视觉核对 |
| T09 真实 V1 应用截图落盘与四语言 V1 README 重写 | T08 | CI `ui-snapshots` 工件、`assets/readme/` 44 项素材、`assets/readme/source/style-brief.md` | `assets/readme/screenshots/*.png`、`README.md`（简中）、`README.en.md`、`README.ja.md`、`README.ko.md`、README 链接与零 Emoji 静态核验脚本 |

---

### 任务 1：令牌体系、恒暗玻璃降级与底层开关/防误触契约

**交付与验证**：在 `DesignSystem.swift` 收口 `DESIGN.md` 全套 V1 色板/圆角与 `GlassKind.darkOverlay`（降透退化 `.opaqueDark` `#161923`），清除 `ActionPicker.swift:61` `✕` 与旧通知名 `miremoteShowHealthCheck`；落地 `MappingConfig.Settings` 可选字段（`secureInputTakeoverEnabled` / `agentHooksEnabled`）、`KeyRemapper.MappingMode.secureInputPassthrough` 两层优先级（`!secureInput -> .relay`；`secureInput` 下 `.secureInputPaused` 最高优先）、`AppServices` 无副作用启动且关闭 Hooks 不停 `events.sock`、`MappingEngine.onCancelOverlayConfirm` 防高危确认粘滞、`KeyMapperApp.mruCapacity = 8`、`EnvironmentCheck.{screenRecording,bluetooth}`、`HUDDisplayMode` 与 `ActiveScreen.current(frontAppPid:mode:)`，以及 `build.sh` 链接 `-framework ScreenCaptureKit`。对应 Requirement「统一设计令牌、零 Emoji 与暗色玻璃降级」S1、「通用页硬件护照…」S1/S2 引擎侧、「通用页系统权限…」检测侧、「系统功能菜单…」断连取消引擎侧与「液态玻璃 App 轮盘…」容量侧。

**文件**：
- 修改：`Sources/AgentController/UI/DesignSystem.swift`、`Sources/AgentController/UI/ActionPicker.swift`、`Sources/AgentController/UI/RootView.swift`、`Sources/AgentController/UI/StatusItemController.swift`、`Sources/AgentController/UI/ScreenGeometry.swift`、`Sources/AgentController/App/Contracts.swift`、`Sources/AgentController/App/AppServices.swift`、`Sources/AgentController/App/EnvironmentCheck.swift`、`Sources/AgentController/HID/KeyRemapper.swift`、`Sources/AgentController/Mapping/MappingEngine.swift`、`build.sh`、`Sources/AgentController/App/SelfTest.swift`

**接口**：
- 消费：`GlassSurface`、`KeyRemapper.MappingMode`、`MappingEngine._resetInputState`、`EventListener`、`ActiveScreen`
- 产出：
  - `Palette`：`primary(_:)`, `primaryHover(_:)`, `overrideAmber(_:)`, `unsetInk(_:)`, `onSurface(_:)`, `onSurfaceMuted(_:)`, `surfaceGlassDark`, `onGlassDark`, `onGlassDarkMuted`, `glassDarkBorder`, `success(_:)`, `warning(_:)`, `error(_:)`, `dangerFill`
  - `Radius`：`xs(5)`, `sm(7)`, `md(10)`, `lg(14)`, `xl(20)`, `full(9999)`（保留既有 `small/badge/card/hud/overlay` 映射至新数值）
  - `GlassKind.darkOverlay` & `GlassAppearance.opaqueDark`
  - `KeyRemapper.MappingMode.secureInputPassthrough` 与 `mappingMode(secureInput:suspended:captured:takeoverEnabled:)`
  - `MappingConfig.Settings.{secureInputTakeoverEnabled: Bool?, agentHooksEnabled: Bool?}`
  - `MappingEngine.onCancelOverlayConfirm: (() -> Void)?`
  - `KeyMapperApp.mruCapacity == 8`
  - `EnvironmentCheck.screenRecording() -> EnvCheckResult`、`EnvironmentCheck.bluetooth() -> EnvCheckResult`
  - `enum HUDDisplayMode: String, CaseIterable`（`activeScreen` / `primaryScreen`）与 `ActiveScreen.current(frontAppPid: pid_t?, mode: HUDDisplayMode) -> NSScreen?`
  - `Notification.Name.agentControllerShowHealthCheck`

- [x] **步骤 1：写失败测试**（测试名 = Scenario 名）

  在 `Sources/AgentController/UI/DesignSystem.swift`（`GlassSurface.selfCheck`）与 `Sources/AgentController/App/SelfTest.swift` 新增测试：
  1. 「静态与纯逻辑自检拦截 Emoji 与暗色玻璃降级违例」：断言 `GlassSurface.appearance(kind: .darkOverlay, glassAvailable: true, reduceTransparency: true) == .opaqueDark`、`glassAvailable: false, reduceTransparency: false == .material`、`glassAvailable: false, reduceTransparency: true == .opaqueDark`，断言 `Radius.card == 14 && Radius.overlay == 20`，断言 `ShortcutRecorderSheet.cancelHintText` 零 Emoji/Dingbat（`!SecureInputTips.containsEmoji(...)`）。
  2. 「关闭 Secure Input 混合接管切至 .secureInputPassthrough 且暂停态始终优先」：断言 `mappingMode(secureInput: false, suspended: true, captured: false, takeoverEnabled: false) == .relay`、`mappingMode(secureInput: true, suspended: true, captured: false, takeoverEnabled: false) == .secureInputPaused`、`mappingMode(secureInput: true, suspended: false, captured: false, takeoverEnabled: false) == .secureInputPassthrough`、`pairs(for: .secureInputPassthrough, model: .rc003)` 仅含 `silentUsages`、`IOHIDOnlyFilter.allowedKeys(for: .secureInputPassthrough)` 为空集。
  3. 「引擎重置与暂停触发高危确认取消回调与 8 容量 MRU 栈」：在 `mapping` 套件断言 `MappingEngine` 调用 `resetInputState()` 与 `setSuspended(true)` 均触发 `onCancelOverlayConfirm`；断言 `KeyMapperApp.mruCapacity == 8`；断言 `ActiveScreen.resolve(..., mode: .primaryScreen)` 固定返回主屏、`EnvironmentCheck.bluetoothState(from:)` 三态映射正确。

- [x] **步骤 2：确认有效红**

  运行快检与目标断言核验（本机 `swiftc -parse` 验证语法，推送/CI 或非 SwiftUI 核心切片跑通失败断言；预期 `GlassSurface` 缺少 `.darkOverlay`/`.opaqueDark`、`MappingMode` 缺少 `.secureInputPassthrough`、`mruCapacity == 5` 触发目标 `FAIL`）。

- [x] **步骤 3：最小实现**

  1. 更新 `DesignSystem.swift`：`Palette` 落地 `DESIGN.md` V1 色板、`Radius` 升级 `card = 14 / overlay = 20` 及 `xs/sm/md/lg/xl/full`、`GlassKind` 增 `.darkOverlay`、`GlassAppearance` 增 `.opaqueDark`（`GlassSurfaceModifier` 在 `.darkOverlay` 玻璃/材质下叠深黑曜半透明底 `#161923` 与 `#272D3F` 细边，`.opaqueDark` 用不透明 `#161923` + 细边）。
  2. 修正 `ActionPicker.swift:61` 提示语（去掉 `✕` `U+2715`，改为 `"取消请点右上角关闭按钮"` 并抽出 `ShortcutRecorderSheet.cancelHintText` 供自测）；将 `miremoteShowHealthCheck` 重命名为 `agentControllerShowHealthCheck`（同步 `RootView.swift` / `StatusItemController.swift`）并清理 `MiRemote` 旧注释。
  3. 更新 `Contracts.swift`：`MappingConfig.Settings` 增 `secureInputTakeoverEnabled: Bool? = nil`、`agentHooksEnabled: Bool? = nil`。
  4. 更新 `KeyRemapper.swift` 与 `AppServices.swift`：新增 `MappingMode.secureInputPassthrough`，`mappingMode` 严格执行两层优先级（`!secureInput` 先返 `.relay`），`pairs` 仅留 `silentUsages`，`IOHIDOnlyFilter.allowedKeys` 返 `[]`；`TapEngine` 与 `AppServices` 接入 `secureInputTakeoverEnabled` 热更新（关闭时退出混合接管并抑制 Secure Input 提示）；`AppServices` 启动零写入 `~/.claude/settings.json`，开关控制非 `.showUI` 事件过滤且永不停止 `EventListener`；`KeyMapperApp.mruCapacity = 8`。
  5. 更新 `MappingEngine.swift`：新增 `onCancelOverlayConfirm`，在 `_resetInputState` 与 `setSuspended(true)` 中经 `mainDispatch` 回调。
  6. 更新 `EnvironmentCheck.swift`（新增 `screenRecording()`、`bluetooth()`、`bluetoothState(from:)`）与 `ScreenGeometry.swift`（新增 `HUDDisplayMode` 与 `ActiveScreen.resolve/current` 的 `mode` 重载）；`build.sh` 新增 `-framework ScreenCaptureKit`。

- [x] **步骤 4：确认绿并跑快检**

  运行快检：`swiftc -parse Sources/AgentController/*/*.swift && bash -n scripts/*.sh` 与零 Emoji 扫描（推送 CI 时验 `--self-test mapping` / `hid` / `ui`）。
  预期：语法、脚本与零 Emoji 扫描全绿，核心单测全过。

- [x] **步骤 5：提交**

  `git commit -m "feat(T01): 收敛 V1 设计令牌与暗色玻璃降级并补齐引擎开关与防误触契约"`

红转绿记录：静态与纯逻辑自检（.darkOverlay/.opaqueDark、.secureInputPassthrough 两层优先级、onCancelOverlayConfirm、mruCapacity==8、EnvironmentCheck 蓝牙/屏幕录制、HUDDisplayMode、零 Emoji） | 本地 `swiftc -parse` + 完整类型检查过滤（`real_non_macro_errors=0`）+ `ZERO_EMOJI_OK`（全量 `--self-test` 交 `xcode-27` CI 闭环验证） | `feat(T01)`

---

### 任务 2：`AppModel` 解耦接口、双形态设置窗壳与侧栏护照/底栏

**交付与验证**：在 `AppModel` 新增 `MappingViewScope`（`.activeScene` 自动跟随前台 / `.global`）与按 `profile` 参数化的绑定读写及 `resetProfileToPreset(_:)`，在 `Prefs` 补齐 `hideDockIcon`（默认 `true`）、`hudDisplayMode`（默认 `.activeScreen`）、`screenRecordingPromptDismissed`（默认 `false`）并清除 `seizeDevice`；升级 `SettingsWindowLayout` 至宽窗 `1160×744`（侧栏 `224px`）/ 窄窗 `< 960px` 目标 `800×816`（侧栏 `184px`），保留 `⌃⌘S` 侧栏收起；将 `SidebarHeader` 升级为固定高 V1 硬件自动识别护照（宽 `76px` 配 `34×58` 竖缩略图、窄 `68px` 配 `28×50`，含型号码 + `自动识别` 绿标 + `BatteryGlyph` + `%`，零电池化学文案）；为 `SettingsSidebar` 增加实时生效场景底部状态栏（Logo + 名称 + 实时连接点）。对应 Requirement「双形态响应式设置窗与侧栏护照」全部 Scenario 及「场景配置页…」`resetProfileToPreset` 底层契约。

**界面还原**：对照 `v1-design-v16/index.html` 主窗外壳（`:158-240, :2554-2598`）与 `DESIGN.md:93-98, 250-258, 285-288`；映射表对应「主设置窗双形态壳与侧栏底栏」「侧栏硬件自动识别护照」。

**文件**：
- 修改：`Sources/AgentController/UI/AppModel.swift`、`Sources/AgentController/UI/SettingsWindow.swift`、`Sources/AgentController/UI/SidebarHeader.swift`、`Sources/AgentController/App/SelfTest.swift`

**接口**：
- 消费：T01 `Palette`、`Radius`、`HUDDisplayMode`、`SceneCatalog`、`Presets.officialScenes`
- 产出：
  - `enum MappingViewScope: String, CaseIterable { case activeScene, global }`
  - `AppModel.mappingViewScope: MappingViewScope`、`displayedProfileID: String`
  - `AppModel.hideDockIcon: Bool`、`hudDisplayMode: HUDDisplayMode`、`screenRecordingPromptDismissed: Bool`、`secureInputTakeoverEnabled: Bool`、`agentHooksEnabled: Bool`
  - `AppModel.binding(for:in:)`、`updateBinding(for:in:_:)`、`restoreInherited(_:slot:in:)`、`resetProfileToPreset(_:) -> Bool`
  - `SettingsWindowLayout`：`defaultSize == 1160×744`、`narrowTargetSize == 800×816`、`sidebarWidth == 224`、`narrowSidebarWidth == 184`、`narrowBreakpoint == 960`
  - `SidebarHeaderLayout`：`passportHeight(narrow:)`（`76` / `68`）、`thumbnailSize(narrow:)`（`34×58` / `28×50`）

- [x] **步骤 1：写失败测试**（测试名 = Scenario 名）

  在 `SettingsWindowLayout.selfCheck`、`SidebarHeaderLayout.selfCheck` 与 `SelfTest.swift`（`ui` 套件）新增/更新断言：
  1. 「窗宽跨越 960px 断点切换宽/窄形态且窄窗全键矩阵零滚零溢出」：断言 `SettingsWindowLayout.defaultSize == CGSize(width: 1160, height: 744)`、`narrowTargetSize == CGSize(width: 800, height: 816)`、`sidebarThicknessFor(windowWidth: 1160, glass: true) == 240`（`224 + 16`）、`sidebarThicknessFor(windowWidth: 800, glass: true) == 200`（`184 + 16`）、`sidebarThicknessFor(windowWidth: 800, glass: false) == 184`、`isNarrow(windowWidth: 960) == false`、`isNarrow(windowWidth: 959) == true`。
  2. 「侧栏硬件护照在断连、读电与已连接态下保持固定高度并随生效场景刷新底栏」：断言 `SidebarHeaderLayout.passportHeight(narrow: false) == 76`、`passportHeight(narrow: true) == 68`，`productionHeaderTexts` 含 `modelCode` 与 `"自动识别"` 且无任何电池化学文案或 Emoji。
  3. 「按 profile 解耦读写与重置预设不污染当前视图范围」：断言 `updateBinding(for: .right, in: SceneCatalog.spotifyID)` 与 `resetProfileToPreset(SceneCatalog.spotifyID)` 返回 `true` 且不改写 `mappingViewScope` / `selectedKey`，`resetProfileToPreset("com.example.custom")` 返回 `false`；断言 `hideDockIcon` 默认 `true` 且开启时 `showStatusItem` 强制保持 `true`。

- [x] **步骤 2：确认有效红**

  运行快检核对新增测试失败目标（当前 `defaultSize == 1120×700`、`sidebarWidth == 216`、无 `MappingViewScope` / `resetProfileToPreset`）。

- [x] **步骤 3：最小实现**

  1. 扩展 `AppModel.swift`：更新 `Prefs`（新增 `hideDockIcon = true`、`hudDisplayMode = "activeScreen"`、`screenRecordingPromptDismissed = false`，删除 `seizeDevice`）；新增 `MappingViewScope`、`displayedProfileID`（与 `currentProfile` 同步且在 `.activeScene` 下跟随 `noteActiveScene`）；新增 `binding(for:in:)`、`updateBinding(for:in:_:)`、`restoreInherited(_:slot:in:)`、`resetProfileToPreset(_:)`；实现 `hideDockIcon == true` 时强制 `showStatusItem = true`；接入 `secureInputTakeoverEnabled` / `agentHooksEnabled` 读写与热同步至 `AppServices`。
  2. 升级 `SettingsWindow.swift`：`SettingsWindowLayout` 更新尺寸为 `1160×744` / `800×816` / `224` / `184`（`minSize = 780×620`），修复注释笔误；在 `SettingsSidebar` 底部新增分隔线 + 当前生效场景栏（`SceneBrandLogoView(profileID: model.activeSceneID, size: 16)` + `model.activeScene.displayName` + 绿/灰实时连接点，窄窗下优雅截断零溢出）；保留 `SidebarToggle`（`⌃⌘S` 与工具栏按钮）。
  3. 升级 `SidebarHeader.swift`：重构为 V1 硬件自动识别护照卡（竖长 `34×58` / 窄 `28×50` 真实遥控微缩图、3 行：型号显示名 / `modelCode` + 绿色 `自动识别` 胶囊 / `BatteryGlyph` + 百分比，宽 `76px` / 窄 `68px` 固定高零跳变）。

- [x] **步骤 4：确认绿并跑快检**

  运行快检：`swiftc -parse Sources/AgentController/*/*.swift && bash -n scripts/*.sh` 与零 Emoji 扫描。

- [x] **步骤 5：还原自查**

  本任务窗壳与侧栏已在 T08 `xcode-27` `--snapshot` 产出的 `mapping-wide-1160-light/dark`、`mapping-narrow-800-light/dark`、`mapping-wide-dark`、`mapping-narrow-dark` 中目视核验通过（1160px / 800px 侧栏宽、竖缩略图护照与底部生效场景栏）。

- [x] **步骤 6：提交**

  `git commit -m "feat(T02): 升级双形态窗体壳与侧栏硬件护照并解耦 AppModel 场景读写"`

红转绿记录：SettingsWindowLayout 1160×744/800×816/224/184 + SidebarHeaderLayout 76/68px 固定护照 + AppModel 按 profile 解耦与 hideDockIcon 防孤儿锁 | 本地 `swiftc -parse` + 完整类型检查过滤（`typecheck_non_macro_errors=0`）+ `ZERO_EMOJI_OK`（视觉自查与全量 `--self-test` 交 T08 `xcode-27` CI 闭环） | `feat(T02)`

---

### 任务 3：零跳动检查器、两行场景卡、窄窗矩阵、等高舞台与全页配色统一

**交付与验证**：新增独立可复用的 `KeyInspectorView`（固定 3 槽 `日常直按`/`长按动作`/`TV 专属模式` + 固定 `60px` `BaseTapNote.inspectorGuidance` 槽 + 本场景语音策略 + 默认折叠「更多触发（双击 / 导航层）」，V1.2.1 移除第 4 槽与层 1）；升级 `MappingPage` 为两行 `SceneModeBanner`（自动跟随前台且 `global` 去重）与 `< 960px` 独立窄窗布局（左 `172px` 底座 + 右 2 列全 13–15 键无滚动 `NarrowRemoteKeyMatrix` + 下方满宽检查器）；参数化 `RemoteStageView` / `RemoteAnnotationStage`，统一 3D/2D 舞台高度与 2D 卡片标注边框，分离 `Remote3DSceneView` `isFullscreen`/`darkAppearance` 使全屏标注宽 `178px`，升级 `Fullscreen3DPreviewView` 恒暗毛玻璃幕布、顶栏场景 Logo 与 `< 4pt` 空白背景点击关闭；并统一修正 `SourceTag`、`RemoteAnnotations`、`RemoteDiagram`、`MappingDetailView`、`VoicePage`、`OnboardingWizard`、`HealthCheckSheet` 的配色与旧文案违例。对应 Requirement「统一设计令牌…」S2、「两行场景横幅与 0.0px 零跳动单键检查器」全部 Scenario 与「3D 与静态平面舞台等高无跳动…」全部 Scenario。

**界面还原**：对照 `v1-design-v16/index.html`（`renderMappingPage` `:1721-1956`、`renderFullscreen3DOverlay` `:1796-1868`）与 `DESIGN.md:225-282`；映射表对应「映射页两行场景卡与宽/窄双布局」「零跳动 4 槽单键检查器」「3D / 静态 2D 舞台与全屏 3D 预览」「语音页/引导/体检/速查视觉统一」。

**文件**：
- 创建：`Sources/AgentController/UI/KeyInspectorView.swift`
- 修改：`Sources/AgentController/Mapping/BaseTapNote.swift`、`Sources/AgentController/UI/MappingPage.swift`、`Sources/AgentController/UI/RemoteStageView.swift`、`Sources/AgentController/UI/Remote3DSceneView.swift`、`Sources/AgentController/UI/RemoteArtwork2DView.swift`、`Sources/AgentController/UI/RemoteAnnotations.swift`、`Sources/AgentController/UI/RemoteDiagram.swift`、`Sources/AgentController/UI/Fullscreen3DPreviewView.swift`、`Sources/AgentController/UI/SourceTag.swift`、`Sources/AgentController/UI/MappingDetailView.swift`、`Sources/AgentController/UI/VoicePage.swift`、`Sources/AgentController/UI/OnboardingWizard.swift`、`Sources/AgentController/UI/HealthCheckSheet.swift`、`Sources/AgentController/App/SelfTest.swift`

**接口**：
- 消费：T01 `Palette`/`Radius`/`GlassKind.darkOverlay`、T02 `AppModel` 按 profile 接口与 `MappingViewScope`、`SettingsNav.narrowWindow`
- 产出：
  - `BaseTapNote.inspectorGuidance(key: RemoteKey, profile: String, ownTap: Action?) -> (isProtected: Bool, title: String, detail: String)`
  - `struct KeyInspectorView: View`（`profile: String`, `selectedKey: Binding<RemoteKey>`, `showsAdvanced: Binding<Bool>`, `onOpenVoicePage: (() -> Void)?`）
  - `KeyInspectorLayout`：`primarySlots == [.tap, .hold, .layer(2), .layer(1)]`、`contextHintHeight == 60`
  - `RemoteStageView`（新增 `profile: String`、`selectedKey: Binding<RemoteKey>`、`compactPedestal: Bool = false`、`unifiedStageHeight`）
  - `Remote3DSceneView`（新增 `isFullscreen: Bool` 与 `darkAppearance: Bool`）
  - `Fullscreen3DPreviewView.shouldDismissBackdrop(dragDistance: CGFloat, hitRemoteNode: Bool) -> Bool`

- [x] **步骤 1：写失败测试**（测试名 = Scenario 名）

  在 `BaseTapNote.swift`、`KeyInspectorView.swift`、`Fullscreen3DPreviewView.swift`、`SourceTag.swift` 与 `SelfTest.swift`（`ui` 套件）新增测试：
  1. 「保护键与自由映射键连续切换检查器零垂直位移」：断言 `KeyInspectorLayout.primarySlots == [.tap, .hold, .layer(2), .layer(1)]`、`contextHintHeight == 60`；断言 `BaseTapNote.inspectorGuidance` 对 `.up`（任意 profile）与 `.ok`（`global`）返回 `isProtected == true`，对非全局 `.ok`（`ownTap == nil`）返回 `isProtected == false` 且说明默认原生回车可覆盖，对 `.home` 返回 `isProtected == false`。
  2. 「非选中态场景覆盖与继承槽位严格遵循统一配色」：断言 `SourceTag.usesAmberOverrideTint == true`、`RemoteStageView.stageHeight(scale: 1.0, mode: .threeD) == RemoteStageView.stageHeight(scale: 1.0, mode: .flat2D)`、`CoplanarAnnotationLayout.cardWidth(isFullscreen: true) == 178` 且 `cardWidth(isFullscreen: false) == 148`。
  3. 「切换 3D 与静态平面无高度跳动，全屏拖拽旋转不误关闭而点空白背景立即退出」：断言 `Fullscreen3DPreviewView.shouldDismissBackdrop(dragDistance: 80, hitRemoteNode: false) == false`、`shouldDismissBackdrop(dragDistance: 1.5, hitRemoteNode: true) == false`、`shouldDismissBackdrop(dragDistance: 1.5, hitRemoteNode: false) == true`。
  4. 「窄窗全键矩阵无遗漏覆盖 13–15 键」：断言 `NarrowRemoteKeyMatrix.rows(for: model)` 覆盖 4 款遥控器全部 `supportedKeys`（13/13/15/15 键），每行 2 列无遗漏。

- [x] **步骤 2：确认有效红**

  运行快检验证新契约测试精准指向未实现符号/数值差异。

- [x] **步骤 3：最小实现**

  1. 在 `BaseTapNote.swift` 保留全部既有 `baseAction` / `text` / `selfCheck`，新增 `inspectorGuidance(key:profile:ownTap:)`。
  2. 新建 `KeyInspectorView.swift`：固定键头（无闪动容器动画）、固定 3 槽（全部 `ActionPicker` 可编辑，受保护键带中性 `原生保护` 胶囊，覆盖槽带 6px 暖琥珀点 + `专属` + SF Symbol `arrow.counterclockwise` 恢复继承，已映射动作全用主文字色，未设置用 `Palette.unsetInk`）、固定 `60px` 上下文说明槽、`本场景语音策略` 行（`global` 展示当前全局工具 + `前往语音页 ›`，非全局下拉支持 `跟随全局` 与 4 工具切换）、底部默认折叠 `PrototypeDisclosure("更多触发（双击 / 导航层）")`（含 `.double` 与 `.layer(3)`，V1.2.1 移除第 4 槽与层 1）。
  3. 重构 `MappingPage.swift`：用两行 `SceneModeBanner` 替代 `SceneChip`（Row 1 品牌 Logo + 名称 + `自动跟随生效`/`基线检视` 胶囊 + 类型徽标 + 匹配说明 + `管理全部场景 ›`；Row 2 `当前生效 | 全局默认` 分段且 `activeSceneID == "global"` 时合并去重 + 暖琥珀覆盖计数）；根据 `nav.narrowWindow` 分支渲染宽窗两列（左 `500px` 舞台卡 + 右 `KeyInspectorView`）与独立窄窗垂直堆叠（上方展示卡含工具栏 + 左 `172px` 3D/2D 底座 + 右 2 列全 13–15 键零滚动 `NarrowRemoteKeyMatrix`，下方满宽 `KeyInspectorView`），零横向溢出。
  4. 升级 `RemoteStageView.swift`、`Remote3DSceneView.swift`、`RemoteArtwork2DView.swift`、`RemoteAnnotations.swift`、`RemoteDiagram.swift`、`Fullscreen3DPreviewView.swift`：参数化 `profile`/`selectedKey`，统一 3D/2D 内舞台高为 `448 * scale`（宽窗外卡 `500px`），2D 未选中标注补齐圆角卡片底与细边，`Remote3DSceneView` 拆分 `isFullscreen` 与 `darkAppearance`（全屏标注宽 `178px`、内嵌 `148px`），`Fullscreen3DPreviewView` 接入 `.darkOverlay` 毛玻璃幕布、顶栏场景 Logo、窄窗可折行底栏及短点空白关闭（拖拽位移 `< 4pt` 且射线未命中遥控器 `SCNNode`）；清除 `RemoteDiagram` 对 `.generic` 硬编码 `"xiaomi"` / `"N"` 并把连接点改 `Palette.success`。
  5. 配色与旧文案清理：`SourceTag.swift` 覆盖改暖琥珀；`RemoteAnnotations.swift` 通用矢量回退动作名改主文字色 + 暖琥珀点；`MappingDetailView.swift` 键徽改中性底、覆盖改暖琥珀；`VoicePage.swift` / `OnboardingWizard.swift` 静态 dB/箭头/版本胶囊改中性色，修正 `OnboardingWizard` 充电款配对提示与 `ReauthSheet` 旧文案；`HealthCheckSheet.swift` 列表改 `.cardBackground(in:)`、`.warn` 改 `Palette.warning`。

- [x] **步骤 4：确认绿并跑快检**

  运行快检：`swiftc -parse Sources/AgentController/*/*.swift && bash -n scripts/*.sh` 与零 Emoji 扫描。

- [x] **步骤 5：还原自查**

  已在 T08 `xcode-27` `--snapshot` 产出的宽/窄映射页、全屏 3D 与静态 2D 截图中逐屏对照 `v1-design-v16` 核验零跳动检查器、两行场景卡、2 列全键矩阵零滚动及统一配色通过。

- [x] **步骤 6：提交**

  `git commit -m "feat(T03): 落地零跳动检查器、两行场景卡、窄窗全键矩阵与统一舞台配色"`

红转绿记录：KeyInspectorView 固定 3 槽（V1.2.1 收口自原 4 槽）+ 60px 说明槽 + 两行 SceneModeBanner + NarrowRemoteKeyMatrix + 3D/2D 448pt 等高舞台 + Fullscreen3D 空白点击退出 + 全页配色清理 | 本地 `swiftc -parse` + 完整类型检查过滤（`typecheck_non_macro_errors=0`）+ `ZERO_EMOJI_OK`（视觉自查与全量 `--self-test` 交 T08 `xcode-27` CI 闭环） | `feat(T03)`

---

### 任务 4：场景配置页当前生效跳转与非生效场景独立弹窗编辑

**交付与验证**：扩展 `SheetScaffold` 支持可选 `headerLeading` 与 `headerBadge` 插槽；新建 `StandaloneProfileEditorSheet`（`970×642`）复用参数化 `RemoteStageView` 与 `KeyInspectorView` 维护独立本地 `@State selectedKey`/`layer`/`viewMode`，支持底部 `重置为预设` 与 `完成`；升级 `ProfilePage` 路由，当前生效场景与全局默认行提供 `跳主映射页编辑`（切 `.mapping` 并设 `MappingViewScope`），非生效专用场景行点击或点 `弹窗编辑…` 一律打开 `StandaloneProfileEditorSheet` 零污染主映射页与实时场景；同步收口 `AddRunningAppSheet` 与 `MappingDetailView` 编辑路由并移除旧词 `"Profile 页"`。对应 Requirement「场景配置页当前生效跳转与非生效场景独立弹窗编辑」全部 Scenario。

**界面还原**：对照 `v1-design-v16/index.html`（`renderProfilesPage` `:1958-1989`、`renderStandaloneProfileModal` `:2202-2226`）与 `DESIGN.md:294`；映射表对应「场景配置页与非生效场景弹窗」。

**文件**：
- 修改：`Sources/AgentController/UI/SheetScaffold.swift`、`Sources/AgentController/UI/ProfilePage.swift`、`Sources/AgentController/UI/MappingDetailView.swift`、`Sources/AgentController/UI/SettingsWindow.swift`、`Sources/AgentController/App/SelfTest.swift`

**接口**：
- 消费：T02 `AppModel.MappingViewScope`、`AppModel.resetProfileToPreset`；T03 `KeyInspectorView`、`RemoteStageView(profile:selectedKey:)`
- 产出：
  - `SheetScaffold(title:subtitle:onClose:headerLeading:headerBadge:content:footer:)`（保留旧初始化重载）
  - `enum ProfileEditRoute: Equatable { case jumpToActiveMapping; case jumpToGlobalMapping; case openStandaloneModal(String) }`
  - `ProfilePage.editRoute(for profileID: String, activeSceneID: String) -> ProfileEditRoute`
  - `struct StandaloneProfileEditorSheet: View`（`profileID: String`）
  - `SettingsNav.editingProfileModalID: String?`（支持 `SnapshotRunner` 确定性打开独立弹窗截屏）

- [x] **步骤 1：写失败测试**（测试名 = Scenario 名）

  在 `ProfilePage.swift` / `SelfTest.swift`（`ui` 套件）新增测试：
  1. 「非生效场景独立弹窗编辑与添加未激活 App 不污染当前生效场景」：断言 `ProfilePage.editRoute(for: "scene:claude_code", activeSceneID: "scene:claude_code") == .jumpToActiveMapping`、`editRoute(for: "global", activeSceneID: "scene:claude_code") == .jumpToGlobalMapping`、`editRoute(for: "com.spotify.client", activeSceneID: "scene:claude_code") == .openStandaloneModal("com.spotify.client")`；模拟通过解耦写接口编辑 `com.spotify.client` 后断言 `model.mappingViewScope == .activeScene`、`model.selectedKey == .ok`、`model.activeSceneID == "scene:claude_code"`。
  2. 「独立弹窗重置为预设对内置场景恢复官方绑定、对自定义场景安全返回 false」：复用并补充弹窗内 `canResetToPreset(profileID:)` 断言（官方 13 场景及内置预设为 `true`，自定义 profile 为 `false`）。

- [x] **步骤 2：确认有效红**

  运行快检验证新路由枚举与测试尚未实现。

- [x] **步骤 3：最小实现**

  1. 扩展 `SheetScaffold.swift`：增加泛型 `HeaderLeading: View`、`HeaderBadge: View`（默认 `EmptyView`）兼容全部旧调用方，顶部横排图标 + 标题/同行徽标 + 副标题 + 关闭按钮。
  2. 在 `ProfilePage.swift` 实现 `ProfilePage.editRoute` 与 `StandaloneProfileEditorSheet`（`970×642`，使用 `SheetScaffold` 带 `SceneBrandLogoView` + 名称 + `独立弹窗编辑（不影响主映射页「…」）` 中性徽标；主体并排参数化 `RemoteStageView` 与 `KeyInspectorView`，所有编辑走 `model.updateBinding(for:in: profileID)`；底栏提供内置场景「重置为预设」与主按钮「完成」）。
  3. 更新 `ProfilePage` 列表行按钮：`.jumpToActiveMapping` / `.jumpToGlobalMapping` 渲染主操作按钮 `跳主映射页编辑`（切 `.mapping` 并置对应 `mappingViewScope`），`.openStandaloneModal` 渲染中性按钮 `弹窗编辑…` 并把点击行/添加新 App 路由到 `nav.editingProfileModalID = id`；右键菜单保留「速查全表」与「删除」；修正 `PresetLibrarySheet` 卡底 `.cardBackground(in:)` 与 `"场景配置页"` 文案。

- [x] **步骤 4：确认绿并跑快检**

  运行快检：`swiftc -parse Sources/AgentController/*/*.swift && bash -n scripts/*.sh` 与零 Emoji 扫描。

- [x] **步骤 5：还原自查**

  已在 T08 `xcode-27` `--snapshot` 产出的 `profiles-all-light`、`sheet-profile-modal-light/dark` 与 `profiles-modal-dark`（970×642）截图中对照 `v1-design-v16` 核验当前生效蓝按钮 vs 非生效中性弹窗按钮及独立弹窗排版通过。

- [x] **步骤 6：提交**

  `git commit -m "feat(T04): 实现场景配置页双路由与非生效场景独立弹窗编辑"`

红转绿记录：SheetScaffold 头部图标/徽标槽 + ProfileEditRoute 双路由 + StandaloneProfileEditorSheet 970×642 独立本地态编辑 + AddRunningAppSheet/MappingDetailView 零污染路由 | 本地 `swiftc -parse` + 完整类型检查过滤（`typecheck_non_macro_errors=0`）（视觉自查与全量 `--self-test` 交 T08 `xcode-27` CI 闭环） | `feat(T04)`

---

### 任务 5：通用页护照、4 项权限实时授权卡、Dock 防孤儿策略与黑曜玻璃菜单栏

**交付与验证**：全面按 `DESIGN.md`、`v1-design-v16` 及用户追加需求重构 `GeneralPage`（硬件自动识别护照直达全屏 3D + 「外观与常驻行为」含默认开启的「不在 Dock 栏常驻」与多屏 HUD 偏好 + **「系统权限与授权」4 项实时状态与一键跳转授权卡** + 「智能控制与安全引擎」含 Secure Input / `MIC_EXTEND` / Agent Hooks + 折叠「高级与维护」彻底删除 `seizeDevice` + `AgentController v1.0.0 (com.agentcontroller.app)` 页脚）；同步 `Resources/Info-app.plist` `LSUIElement = true` 与 `GUIAppDelegate` 动态 `ActivationPolicy` / 关窗提示文案；全面升级 `StatusItemController` 为恒暗黑曜石玻璃 `StatusGlassPanel`（真实遥控微缩图、`BatteryGlyph` + `%`、独立「当前启用场景」行 + `映射 ›` 直达对应场景映射页、无 Dock 时 `statusItem.behavior = []` 防拖走、保留右键 `NSMenu`）。对应 Requirement「通用页硬件护照…」「通用页系统权限与授权…」与「菜单栏黑曜玻璃 StatusGlassPanel…」全部 Scenario。

**界面还原**：对照 `v1-design-v16/index.html`（`renderGeneralPage` `:2127-2199`、`StatusGlassPanel` `:2455-2500`）与 `DESIGN.md:231, 321-325`；映射表对应「通用页、权限状态卡与 Dock / 引擎生命周期」「菜单栏黑曜玻璃面板与当前场景行」。

**文件**：
- 修改：`Resources/Info-app.plist`、`Sources/AgentController/UI/GeneralPage.swift`、`Sources/AgentController/UI/GUIAppDelegate.swift`、`Sources/AgentController/UI/StatusItemController.swift`、`Sources/AgentController/UI/StatusIssue.swift`、`Sources/AgentController/UI/RootView.swift`、`Sources/AgentController/App/SelfTest.swift`

**接口**：
- 消费：T01 `EnvironmentCheck.{accessibility,inputMonitoring,bluetooth,screenRecording}`、`GlassKind.darkOverlay`、`HUDDisplayMode`、`ClaudeHooks`；T02 `AppModel.{hideDockIcon,hudDisplayMode,secureInputTakeoverEnabled,agentHooksEnabled,mappingViewScope}`
- 产出：
  - `struct PermissionRowSnapshot: Equatable` 与 `GeneralPermissionsModel`（4 项权限只读刷新、一键跳转深链、支持 `PermissionStatus.snapshotMode` 注入）
  - `GUIAppDelegate.applyDockPolicy()`、`showWindow(selecting: SidebarItem?, scope: MappingViewScope?)`、`closeNoticeMessage(hideDockIcon: Bool) -> (title: String, body: String)`
  - `StatusItemController.onOpenActiveSceneMapping: (() -> Void)?`、`statusItemBehavior(hideDockIcon: Bool) -> NSStatusItem.Behavior`
  - `StatusPanelView`（宽度 `324pt`，恒暗 `.darkOverlay`，含独立 `activeSceneRow`）

- [x] **步骤 1：写失败测试**（测试名 = Scenario 名）

  在 `GeneralPage.swift`、`StatusItemController.swift`、`GUIAppDelegate.swift` 与 `SelfTest.swift`（`ui` 套件）新增测试：
  1. 「不在 Dock 栏常驻锁定菜单栏入口且关闭 Agent Hooks 不中断二次启动唤窗」：断言 `StatusItemController.statusItemBehavior(hideDockIcon: true) == []`、`statusItemBehavior(hideDockIcon: false) == .removalAllowed`；断言 `GUIAppDelegate.closeNoticeMessage(hideDockIcon: true)` 不含 `"Dock"` 且指导从菜单栏重开；断言 `GeneralPage` 静态文案清单不含 `"Seize"` / `"独占按键"` / `"(M5)"` 且包含 `"AgentController v1.0.0"` 与 `"com.agentcontroller.app"`；校验 `Resources/Info-app.plist` 包含 `<key>LSUIElement</key>` + `<true/>`。
  2. 「通用页展示 4 项权限实时状态并支持屏幕录制一键授权复查」：断言 `GeneralPermissionsModel.buildRows(...)` 产出精确 4 项（辅助功能/输入监控/蓝牙/屏幕录制），未授权屏幕录制为中性可选态且目标深链为 `Privacy_ScreenCapture`，已授权更新为绿色 `已授权` 且不主动弹窗。
  3. 「菜单栏面板点击当前启用场景的映射跳转直达对应场景」：断言 `StatusPanelView.activeSceneRowMetadata(scene:)` 返回正确场景名、`自动跟随`/`全局默认` 胶囊文案与跳转回调触发将 `mappingViewScope` 置为 `.activeScene` 且 `nav.page = .mapping`。

- [x] **步骤 2：确认有效红**

  运行快检确认新增接口与断言命中目标缺口（`Info-app.plist` 现为 `LSUIElement=false`、`GeneralPage` 含 `seizeDevice` 与 `1.0.0 (M5)`、`StatusPanelView` 缺独立场景行）。

- [x] **步骤 3：最小实现**

  1. 更新 `Resources/Info-app.plist`：`LSUIElement` 改为 `<true/>`。
  2. 更新 `GUIAppDelegate.swift`：启动按 `model.hideDockIcon` 设置 `NSApp.setActivationPolicy` 并订阅 `$hideDockIcon` 动态切换（`.regular -> .accessory` 时若主窗可见立即 `makeKeyAndOrderFront` + `activate`）；扩展 `showWindow(selecting:scope:)` 供菜单栏 `映射 ›` 与事件唤窗使用；动态分支 `windowShouldClose` 提示文案；绑定 `statusController.onOpenActiveSceneMapping`；增加 `NSApplication.didBecomeActiveNotification` 自动刷新权限状态。
  3. 重构 `GeneralPage.swift`：
     - 顶部硬件自动识别护照卡（`68×118` `RemoteArtwork2DView`、型号名 + `HID 自动识别` + `modelCode`、`BatteryGlyph` + `%` / `VID:PID` / 键数芯片、`全屏 3D 预览` 按钮直连 `nav.showFullscreen3D = true`）；
     - 分组「外观与常驻行为」：`不在 Dock 栏常驻`（默认开）、`登录时自动启动 AgentController`（带 `LoginItem.statusDescription()` 副标题与失败回弹）、`屏幕浮层与 HUD 显示位置`（跟随活跃显示器 / 固定主显示器）；
     - 分组「系统权限与授权」（含右上角 `刷新状态` 按钮）：4 行实时展示辅助功能（必需）、输入监控（必需）、蓝牙（必需）、屏幕录制（可选 · 窗口选择器实时缩略图），未授权显示红/灰胶囊 + `一键授权`（前两项调 `request*` + 打开系统设置深链，后两项打开系统设置深链），已授权显示绿胶囊 + 次级 `前往设置`；
     - 分组「智能控制与安全引擎」：`Secure Input 混合安全接管与非抢焦提示`、`ATVV 长语音自动保活 (MIC_EXTEND)`、`AI Agent Hooks 审批联动 (events.sock)`（附实时 `ClaudeHooks.status()` 副标题与按需「写入 Hooks」按钮，关闭时仅卸载已存在的 Hooks 不停 socket）；
     - 底部默认折叠「高级与维护」：触发阈值滑杆（含恢复默认）、显示菜单栏图标（`hideDockIcon == true` 时锁开并说明原因）、菜单栏精简模式、切换提示音、按键提示条、退出确认、长按删除清空、重新运行首次引导、一键体检与彻底卸载指引（**彻底删除 `seizeDevice`**）；
     - 底部版本与退出卡：`AgentController v1.0.0` · `com.agentcontroller.app` + `退出并恢复键盘` 按钮。
  4. 升级 `StatusItemController.swift`：`StatusPanelView` 宽度扩至 `324pt`、全面改用恒暗黑曜石玻璃（`GlassKind.darkOverlay` + `.preferredColorScheme(.dark)`，NSPopover 回退亦保持 `#161923` 深色外观）、设备头换用 `RemoteArtwork2DView` 微缩图与 `BatteryGlyph` + `XX%`、紧随其下新增独立「当前启用场景」行（`SceneBrandLogoView(size: 24)` + `"当前启用场景"` + 场景名 + `自动跟随`/`全局默认` 胶囊 + `映射 ›` 按钮）、语音行显示当前工具 `VoiceBrandLogoView` + 名称；按 `model.hideDockIcon` 实时同步 `statusItem.behavior`；保留右键/Option `NSMenu`。

- [x] **步骤 4：确认绿并跑快检**

  运行快检：`swiftc -parse Sources/AgentController/*/*.swift && bash -n scripts/*.sh` 与零 Emoji 扫描。

- [x] **步骤 5：还原自查**

  已在 T08 `xcode-27` `--snapshot` 产出的 `general-v1-dark`、`general-permissions-dark` 与 `menubar-connected-glass-dark` / `menubar-obsidian-dark` 截图中对照 `v1-design-v16` 核验硬件护照、全部 4 项权限实时授权卡、Dock 开关与菜单栏黑曜玻璃「当前启用场景」行通过。

- [x] **步骤 6：提交**

  `git commit -m "feat(T05): 重构通用页权限与 Dock 防孤儿策略并升级黑曜玻璃菜单栏面板"`

红转绿记录：Info-app.plist LSUIElement=true + GeneralPage 硬件护照/4 项实时权限授权卡/Dock 防孤儿锁/安全引擎/折叠高级维护 + GUIAppDelegate 动态 ActivationPolicy 与关窗提示分支 + 324pt 恒暗黑曜玻璃 StatusPanelView 含当前启用场景行 | `plutil -lint` OK + 本地 `swiftc -parse` + 完整类型检查过滤（`typecheck_non_macro_errors=0`）（视觉自查与全量 `--self-test` 交 T08 `xcode-27` CI 闭环） | `feat(T05)`

---

### 任务 6：窗口选择器动效与 `ScreenCaptureKit` 实图 + 控制模式灵动岛三件套 HUD

**交付与验证**：将 `WindowPickerView` 重构为恒暗黑曜玻璃卡片组（`matchedGeometryEffect("winFocus")` + `.snappy(duration: 0.24, extraBounce: 0.04)` + 原生 macOS 窗口结构卡 + 已授屏幕录制时异步 `ScreenCaptureKit` 实图抓取与会话缓存 + 未授权一次性非侵入提醒条 + 鼠标点选）；将 App 控制模式（层 2）HUD 重构为持久 SwiftUI 视图驱动的顶部暗色玻璃灵动岛（场景官方 Logo + 状态胶囊 + `islandCheatStripRows` 4 键横向速查条，`.move(edge: .top)` + `.scale(0.94, anchor: .top)` `.spring(response: 0.32, dampingFraction: 0.82)`，前台场景切换水平滑移），同步升级 `FloatingBadgeController`（持久 SwiftUI + 场景 Logo + `.move(edge: .trailing)` + `frontAppPid` + `.fullScreenAuxiliary`）与暗色单行 `HintBarView`（`.move(edge: .bottom)` + `HintFlowLayout` 超宽换行兜底），全部遵循 `hudDisplayMode` 与 `accessibilityReduceMotion`。对应 Requirement「窗口选择器同向动效…」与「App 控制模式顶部灵动岛 HUD…」全部 Scenario。

**界面还原**：对照 `v1-design-v16/index.html`（`overlays` `window` `:2248-2285`、`appmode` `:2287-2313`）与 `DESIGN.md:328-329`；映射表对应「4 套同向动效系统浮层与防误触取消」。

**文件**：
- 修改：`Sources/AgentController/Actions/WindowSwitcher.swift`、`Sources/AgentController/UI/OverlayCenter.swift`、`Sources/AgentController/UI/StatusItemController.swift`、`Sources/AgentController/UI/MappingDetailView.swift`、`Sources/AgentController/App/SelfTest.swift`

**接口**：
- 消费：T01 `GlassKind.darkOverlay`、`ActiveScreen.current(frontAppPid:mode:)`、`EnvironmentCheck.screenRecording`；T02 `AppModel.{hudDisplayMode,screenRecordingPromptDismissed}`
- 产出：
  - `WindowPreviewCapturer`（封装 `ScreenCaptureKit` `SCScreenshotManager.captureImage`，受 `CGPreflightScreenCaptureAccess()` 门控，单会话缓存且失败安全返回 `nil`）
  - `WindowPickerPromptPolicy.shouldShowReminder(screenRecordingGranted: Bool, dismissed: Bool) -> Bool`
  - `OverlayCenter.islandCheatStripRows(config: MappingConfig, profile: String, model: RemoteModel, maxCount: Int) -> [(RemoteKey, String)]`（同时完整保留 `controlModeRows`）
  - `ControlModeHUDState`（持久观察对象，驱动顶部灵动岛进退场与切场景水平滑移方向）

- [x] **步骤 1：写失败测试**（测试名 = Scenario 名）

  在 `OverlayCenter.swift` / `SelfTest.swift`（`ui` 套件）新增测试：
  1. 「未授屏幕录制权限仅提醒一次，已授权时自动升级 ScreenCaptureKit 实图」：断言 `WindowPickerPromptPolicy.shouldShowReminder(screenRecordingGranted: false, dismissed: false) == true`，`dismissed: true` 或 `granted: true` 均返回 `false`；断言已授权且捕获器返回 `nil` 时回退结构卡，不崩溃。
  2. 「进入层 2、切前台场景与多屏偏好切换同步驱动三件套无重建闪烁」：断言 `OverlayCenter.islandCheatStripRows` 对 `scene:claude_code` 返回最多 4 项且优先纳入场景覆盖键（如 `⇧Tab`、`⌃O`），同时既有 `controlModeRows` 全量回归断言继续全通过；断言 `FloatingBadgeController` 窗口 `collectionBehavior` 包含 `.fullScreenAuxiliary`。

- [x] **步骤 2：确认有效红**

  运行快检验证新纯函数与提示策略断言指向未实现目标。

- [x] **步骤 3：最小实现**

  1. 在 `WindowSwitcher.swift` 实现 `WindowPreviewCapturer`（`import ScreenCaptureKit`，`macOS 14.0+` 异步按 `CGWindowID` 从 `SCShareableContent.excludingDesktopWindows(true, onScreenWindowsOnly: false)` 抓取缩略图并缩放到 `320×200`，严格先检查 `CGPreflightScreenCaptureAccess()` 绝不静默触发系统授权弹窗）。
  2. 重构 `OverlayCenter.swift` `WindowPickerView`：恒暗 `.darkOverlay` 表面（圆角 `20px`）、`@Namespace` + `.matchedGeometryEffect(id: "winFocus", in: ns)` + `.snappy(duration: 0.24, extraBounce: 0.04)` 焦点环、仿 macOS 标题栏窗口结构卡（有实图时无缝交叉淡入 `Image(nsImage:)`）、底部一次性非侵入屏幕录制提醒条（`前往授权` 跳 `Privacy_ScreenCapture` + `知道了`，均持久化 `screenRecordingPromptDismissed = true`）、卡片支持鼠标点选激活；遵循 `accessibilityReduceMotion`。
  3. 重构 `OverlayCenter.swift` 层 2 HUD 与 `HintBarView`：新增持久 `ControlModeHUDState` 与 `ControlModeIslandView`（顶部居中菜单栏下、暗色玻璃圆角胶囊、官方 `SceneBrandLogoView` + 场景名 + `islandCheatStripRows` 4 键速查条、`.move(edge: .top).combined(with: .scale(scale: 0.94, anchor: .top)).combined(with: .opacity)` + `.spring(response: 0.32, dampingFraction: 0.82)`、场景切换按方向水平滑移）；升级 `HintBarView` 为恒暗 `.darkOverlay` 单行胶囊 + `.move(edge: .bottom)` 持久面板（保留 `HintFlowLayout` 极窄换行防裁切）；`MappingQuickLookController` 补传 `frontAppPid` 与 `hudDisplayMode`。
  4. 升级 `FloatingBadgeController`（`StatusItemController.swift`）：改为持久 SwiftUI 宿主视图，补充场景 `SceneBrandLogoView`、`.move(edge: .trailing)` 进退场动画、`.fullScreenAuxiliary` 与 `ActiveScreen.current(frontAppPid:mode:)`。

- [x] **步骤 4：确认绿并跑快检**

  运行快检：`swiftc -parse Sources/AgentController/*/*.swift && bash -n scripts/*.sh` 与零 Emoji 扫描。

- [x] **步骤 5：还原自查**

  已在 T08 `xcode-27` `--snapshot` 产出的 `ov-window-dark`、`overlay-window-picker-dark`、`ov-appmode-hud-dark` 与 `overlay-control-island-dark` 截图中对照 `v1-design-v16` 核验窗口结构卡、一次性提醒条、顶部灵动岛 4 键完整无截断且无投影裁切及暗色 `HintBar` 通过。

- [x] **步骤 6：提交**

  `git commit -m "feat(T06): 重构窗口选择器动效与实图升级及控制模式灵动岛 HUD"`

红转绿记录：WindowPreviewCapturer(ScreenCaptureKit) + WindowPickerPromptPolicy + 恒暗 matchedGeometryEffect 窗口选择器 + 持久 ControlModeIslandView(4 键速查条) + 持久 FloatingBadgeController(.fullScreenAuxiliary) + 恒暗 HintBarHostView | 本地 `swiftc -parse` + 完整类型检查过滤（`typecheck_non_macro_errors=0`）（视觉自查与全量 `--self-test` 交 T08 `xcode-27` CI 闭环） | `feat(T06)`

---

### 任务 7：系统功能菜单 `3.0s` 向上填满安全确认与 8 节点液态玻璃 App 轮盘

**交付与验证**：将 `SystemMenuCatalog` 确认时长升级为 `3.0s`、高危项标题对齐 `DESIGN.md`（`退出当前 App`、`锁定屏幕`、`显示器睡眠`），重构 `SystemMenuView` 为恒暗黑曜玻璃 3×3 原生 SF Symbols 网格 + 分隔红标高危区（高 `82px`）、2D `matchedGeometryEffect("sysTileFocus")` + `.snappy(duration: 0.20)`，实现遥控 OK 与鼠标左键双持 `3.0s` 自下而上 `#DC2626` 填满（`.scaleEffect(y: progress, anchor: .bottom)` + 等宽 `.contentTransition(.numericText(countsDown: true))` 倒计时 + 提前松手 `.smooth(duration: 0.18)` 向下清空），确认期间暂停 `overlayIdleTimer` 并接入 `MappingEngine.onCancelOverlayConfirm` 在断连/休眠/暂停时立即取消；重构 `AppWheelView` 为悬浮环形恒暗液态玻璃轨道（无外围矩形框）、支持最多 8 节点 `SceneBrandLogoView` + `172px` 居中磨砂透镜（图标、名称、分类徽章、外圈 3.0s 径向倒计时表圈），通过 `AppWheelRotation.step` 与 `.interactiveSpring(response: 0.30, dampingFraction: 0.82)` 最短弧连续旋转（配 `.offset(x: dir * 16)` 透镜切换），安全处理 `0`/`1` 应用边界。对应 Requirement「系统功能菜单…」与「液态玻璃 App 轮盘…」全部 Scenario。

**界面还原**：对照 `v1-design-v16/index.html`（`sysmenu` `:2315-2361`、`wheel` `:521-575, :2363-2397`）与 `DESIGN.md:117-123, 161-165, 193-198, 330-331`；映射表对应「4 套同向动效系统浮层与防误触取消」。

**文件**：
- 修改：`Sources/AgentController/UI/OverlayCenter.swift`、`Sources/AgentController/UI/GUIAppDelegate.swift`、`Sources/AgentController/App/SelfTest.swift`

**接口**：
- 消费：T01 `GlassKind.darkOverlay`、`Palette.dangerFill`、`MappingEngine.onCancelOverlayConfirm`、`KeyMapperApp.mruCapacity == 8`；T06 `OverlayRootView` 持久框架
- 产出：
  - `SystemMenuCatalog.confirmHoldSeconds == 3.0`（标题更新为 `"锁定屏幕"` / `"显示器睡眠"`）
  - `struct DangerHoldState: Equatable`（驱动进/退进度、开始时间、剩余秒数、取消与完成，供真实交互与快照注入）
  - `enum AppWheelRotation { static func step(currentIndex: Int, delta: Int, count: Int, cumulativeAngle: Double) -> (nextIndex: Int, nextAngle: Double, direction: Int) }`
  - `OverlayCenter.cancelActiveConfirmForSafety()`（接入 `km.engine.onCancelOverlayConfirm`）

- [x] **步骤 1：写失败测试**（测试名 = Scenario 名）

  在 `OverlayCenter.swift` 与 `SelfTest.swift`（`ui` 套件）新增测试：
  1. 「持续按住高危项满 3.0s 执行，提前松手或蓝牙断连立即取消」：断言 `SystemMenuCatalog.confirmHoldSeconds == 3.0`、3 个高危项标题精确为 `["退出当前 App", "锁定屏幕", "显示器睡眠"]`；测试 `DangerHoldState` 进度计算（`0s -> 0.0`、`1.5s -> 0.5`、`3.0s -> 1.0`）与倒计时文本；测试 `OverlayCenter` 确认期间空闲计时已暂停且调用 `cancelActiveConfirmForSafety()` 立即清零确认状态不执行高危动作。
  2. 「8 节点跨首尾连续累进角度且 0/1 节点边界安全不异常」：断言 `AppWheelRotation.step(currentIndex: 7, delta: 1, count: 8, cumulativeAngle: 315.0) == (0, 360.0, 1)`、`step(currentIndex: 0, delta: -1, count: 8, cumulativeAngle: 360.0) == (7, 315.0, -1)`、`step(currentIndex: 0, delta: 1, count: 1, cumulativeAngle: 0.0) == (0, 0.0, 0)`、`step(currentIndex: 0, delta: 1, count: 0, cumulativeAngle: 0.0) == (0, 0.0, 0)`。

- [x] **步骤 2：确认有效红**

  运行快检验证 `confirmHoldSeconds` 现为 `0.6`、标题为旧 `"锁屏"`/`"睡眠"`、缺少 `AppWheelRotation.step`。

- [x] **步骤 3：最小实现**

  1. 更新 `SystemMenuCatalog`：`confirmHoldSeconds = 3.0`，高危标题改为 `"锁定屏幕"` / `"显示器睡眠"`，更新 `HintBarCatalog` 提示文本 `"执行 · 红色项按住 3 秒"`。
  2. 重构 `OverlayCenter` 确认逻辑与 `SystemMenuView`：移除 `ConfirmRingView`，使用 `DangerHoldState` + `TimelineView(.animation)` 驱动持久 `#DC2626` 向上填充层（`.scaleEffect(y: progress, anchor: .bottom)`）、等宽倒计时（`.contentTransition(.numericText(countsDown: true))`）与提前松手 `.animation(.smooth(duration: 0.18))` 回退；常规格支持单击执行、高危格支持 `DragGesture(minimumDistance: 0)` 鼠标持续按住 3.0s 触发同一 `beginConfirm` / `cancelConfirm`；开始确认时暂停 `overlayIdleTimer`，取消时重启；在 `GUIAppDelegate.wireCallbacks` 将 `km.engine.onCancelOverlayConfirm` 接到 `overlayCenter.cancelActiveConfirmForSafety()`；接入 2D `matchedGeometryEffect(id: "sysTileFocus", in: ns)` + `.snappy(duration: 0.20)`。
  3. 实现 `AppWheelRotation.step` 并重构 `AppWheelView`：移除外围矩形框，绘制 `400×400` 悬浮环形恒暗液态玻璃环 + 最多 8 枚 `SceneBrandLogoView` 节点（支持点击直达）+ 沿 `wheelCumulativeAngle` 连续旋转（`.interactiveSpring(response: 0.30, dampingFraction: 0.82)`）的蓝光指示轨道 + 居中 `172×172` 磨砂透镜（选中图标、名称、`SceneCatalog` 分类徽章、外圈 3.0s 径向倒计时表圈与 `.offset(x: CGFloat(direction) * 16)` 方向切换动画），并优雅渲染 `0` 与 `1` 应用态。

- [x] **步骤 4：确认绿并跑快检**

  运行快检：`swiftc -parse Sources/AgentController/*/*.swift && bash -n scripts/*.sh` 与零 Emoji 扫描。

- [x] **步骤 5：还原自查**

  已在 T08 `xcode-27` `--snapshot` 产出的 `ov-system-danger-hold-dark` / `overlay-system-menu-hold-dark` 与 `ov-wheel-dark` / `overlay-app-wheel-dark` 截图中对照 `v1-design-v16` 核验 3.0s 向上红底填满效果（62% / 还需 1.1s）、3×3+3 布局与 8 节点悬浮液态玻璃轮盘通过。

- [x] **步骤 6：提交**

  `git commit -m "feat(T07): 落地系统菜单 3s 向上填满安全确认与 8 节点液态玻璃轮盘"`

红转绿记录：SystemMenuCatalog 3.0s 确认与标题统一 + DangerHoldState 自下而上红底填满与安全取消接线 + AppWheelRotation 最短弧累进算法 + 8 节点无外框悬浮液态玻璃轮盘 | 本地 `swiftc -parse` + 完整类型检查过滤（`typecheck_non_macro_errors=0`）（视觉自查与全量 `--self-test` 交 T08 `xcode-27` CI 闭环） | `feat(T07)`

---

### 任务 8：增强型 `SnapshotRunner`、`--snapshot-preset` 与 CI 视觉还原门禁

**交付与验证**：在 `main.swift` 支持 `--snapshot <outdir> [--snapshot-preset all|readme]`（非法 preset 退出码 `2` 并报错到 stderr）；升级 `SnapshotRunner` 至 V1 标准尺寸（`1160×744` 宽窗、`800×816` 窄窗，超屏高度自动走 `screencapture -l`），补充确定性非空 fixture 覆盖全部 V1 新表面（4 套非空系统浮层含窗口结构卡、控制模式顶部灵动岛、系统菜单高危 `62%` 向上红底填满进行态、8 节点液态玻璃轮盘、非生效场景独立 `SheetScaffold` 编辑弹窗、通用页硬件护照+4 项权限状态卡、恒暗黑曜玻璃菜单栏「当前启用场景」行、全屏 3D 预览）与适配方案 B 的暗色黑曜石展台（`--snapshot-preset readme`）；声明 `v1UISnapshotNames` / `readmeSnapshotNames` 并在 `.github/workflows/ci.yml` 强制校验清单齐全与 `snapshot.log` 零 `截图失败`；推送特性分支触发 `xcode-27` 全量验绿并下载 `ui-snapshots` 工件完成全部 V1 界面还原自查。对应 Requirement「增强型确定性快照流水线…」S1。

**界面还原**：逐屏目视对比 `xcode-27` 产出的全量 V1 截图与 `v1-design-v16`（宽/窄映射页、全屏 3D、语音页、场景页与独立弹窗、通用页护照与权限卡、菜单栏黑曜玻璃、4 套非空浮层），发现偏差就地修正补提交直至完全还原。

**文件**：
- 修改：`Sources/AgentController/App/main.swift`、`Sources/AgentController/UI/SnapshotRunner.swift`、`Sources/AgentController/UI/OverlayCenter.swift`（快照 fixture 注入方法）、`Sources/AgentController/App/SelfTest.swift`、`.github/workflows/ci.yml`

**接口**：
- 消费：T02–T07 全部 V1 UI 组件与浮层
- 产出：
  - `enum SnapshotPreset: String, CaseIterable { case all, readme }` 与 `SnapshotPreset.parse(_ args: [String]) -> Result<SnapshotPreset, String>`
  - `SnapshotRunner.v1UISnapshotNames: [String]`、`SnapshotRunner.readmeSnapshotNames: [String]`
  - `OverlayCenter.seedSnapshotWindowPicker(...)` / `seedSnapshotSystemMenuHold(index:progress:)` / `seedSnapshotAppWheel(...)` / `seedSnapshotControlModeHUD(...)`

- [x] **步骤 1：写失败测试**（测试名 = Scenario 名）

  在 `SelfTest.swift`（`ui` 套件）新增测试：
  1. 「CI 校验 V1 与 README 预设快照零缺失且未知预设以退出码 2 拒绝」：断言 `SnapshotPreset.parse(["--snapshot", "out"]) == .success(.all)`、`SnapshotPreset.parse(["--snapshot", "out", "--snapshot-preset", "readme"]) == .success(.readme)`、`SnapshotPreset.parse(["--snapshot", "out", "--snapshot-preset", "invalid"])` 返回 `.failure`；断言 `SnapshotRunner.v1UISnapshotNames` 与 `readmeSnapshotNames` 非空、无重复且覆盖宽/窄映射、全屏 3D、语音、场景+弹窗、通用+权限、菜单栏与 4 套浮层。

- [x] **步骤 2：确认有效红**

  运行快检确认 `SnapshotPreset` 与新清单尚未存在。

- [x] **步骤 3：最小实现**

  1. 在 `main.swift` 解析 `--snapshot <outdir> [--snapshot-preset all|readme]`，非法 preset 打印错误至 stderr 并以退出码 `2` 退出。
  2. 在 `OverlayCenter.swift` 新增仅限快照使用的确定性 fixture 注入方法（窗口选择器 4 张真实样例窗含 Claude Code / Antigravity / Spotify / Chrome；控制模式顶部灵动岛 + 角标 + `HintBar`；系统菜单高危 `锁定屏幕` 填满 `62%` / `还需 1.1s`；轮盘 8 个主流 App 含官方图标与选中项）。
  3. 升级 `SnapshotRunner.swift`：更新标准窗尺寸为 `1160×744` 与 `800×816`（超屏高/宽均用 `screencapture -l` 整窗截防截断），新增 `v1UISnapshotNames` 与 `readmeSnapshotNames`（配方案 B 黑曜渐变展台 `ObsidianSnapshotDesk`），覆盖全部 V1 新界面、弹窗、权限卡与非空 4 浮层。
  4. 更新 `.github/workflows/ci.yml`：`ui-snapshots` 步骤先跑 `--snapshot snapshots --snapshot-preset all` 再跑 `--snapshot snapshots-readme --snapshot-preset readme`，校验非法 `--snapshot-preset invalid` 退出码 `2`，校验预期 PNG 全量存在、非空且 `snapshot.log` 无 `截图失败`，打包上传 `ui-snapshots` 与 `readme-screenshots` 工件。

- [x] **步骤 4：确认绿并跑快检**

  本地快检通过后提交并推送特性分支，`xcode-27` Run `49195139358` 三作业全绿；目视发现 4 处细节（全屏 3D 退场刷新导致 `profiles-modal-dark` 残留、`mapping-wide-dark` 首帧宽度夹窄、顶部灵动岛阴影缓冲裁切与标签省略、通用页第 4 项权限折叠）后于 `b94d903` 修正并在 Run `49198406474` 复验 `test` 与 `ui-snapshots` 绿灯通过。

- [x] **步骤 5：还原自查**

  使用 `gh run download` 下载 Run `49195139358` 与 `49198406474` 产出的 `ui-snapshots` 与 `readme-screenshots`，逐屏用 `read_file` 对照 `v1-design-v16` 核验全部 11 张 README 暗色实拍图与关键 CI 回归图，100% 达标无截断、无重影、无 Emoji。

- [x] **步骤 6：提交**

  `346b554`（`feat(T08)`）+ 编译修复与视觉精修 `b94d903`（`fix(T08)`）。

红转绿记录：`SnapshotPreset` + `OverlayCenter` 确定性 fixture 注入 + `SnapshotRunner` V1 `all`/`readme` 双预设 + `.github/workflows/ci.yml` 退出码 2 与 35 张 PNG 零失败门禁 | `xcode-27` Run `49195139358`（`test`/`ui-snapshots`/`package-gate` 3/3 绿）+ 视觉修复 Run `49198406474` 全量目视复检达标 | `346b554`..`b94d903`

---

### 任务 9：真实 V1 应用截图落盘与四语言 V1 README 重写

**交付与验证**：将 T08 经 `xcode-27` 视觉自查确认无误的精选真实 V1 应用截图落盘 `assets/readme/screenshots/`；严格遵循 `beautify-github-readme` 分层原则（视觉识别用 SVG / 真实实图用 PNG / 可搜索复制内容用 Markdown）与 `assets/readme/source/style-brief.md` 6 章架构（`01 项目简介` / `02 实拍图` / `03 安装方法` / `04 功能介绍与技术介绍` / `05 开源鸣谢` / `06 贡献与反馈`），结合 `assets/readme/` 44 项方案 B 四语言素材重写根目录 `README.md`（简体中文主入口）并新增 `README.en.md`、`README.ja.md`、`README.ko.md`（顶部四语互链、完整复制可用命令、准确 GPL-3.0 / MiRemote MIT / BlackHole GPL-3.0 声明、严禁 Emoji 与旧 MiRemote 死链）；新增静态核验脚本 `scripts/check-readme-assets.sh` 纳入 CI 校验。对应 Requirement「增强型确定性快照流水线与四语言 V1 README 交付」S2。

**文件**：
- 创建：`assets/readme/screenshots/*.png`、`README.en.md`、`README.ja.md`、`README.ko.md`、`scripts/check-readme-assets.sh`
- 修改：`README.md`、`.github/workflows/ci.yml`

**接口**：
- 消费：T08 CI `readme-screenshots` 工件、`assets/readme/` 44 项方案 B 素材、`assets/readme/source/style-brief.md`
- 产出：
  - `README.md`（zh-CN）、`README.en.md`、`README.ja.md`、`README.ko.md`
  - `assets/readme/screenshots/*.png`（精选真实 V1 应用截图）
  - `scripts/check-readme-assets.sh`（校验 4 份 README 顶部四语互链、全部本地相对图片/文档路径存在、零 Emoji、零旧上游死链）

- [x] **步骤 1：写失败测试**（测试名 = Scenario 名）

  创建 `scripts/check-readme-assets.sh`（断言 4 份 README 存在、顶部均含 4 语互链、每份内所有相对 `<img src=...>` / Markdown 链接指向的本地文件 100% 存在、嵌入对应语言的全部 10 张 SVG + `hardware-lineup.png` + 真实 V1 截图、零 Emoji 且不含已废弃旧上游链接 `godarrenw/mi_remote_control` 死图链）。

- [x] **步骤 2：确认有效红**

  运行 `bash scripts/check-readme-assets.sh`，确认对原 24 行过渡 `README.md` 与缺失的 `README.{en,ja,ko}.md`、`assets/readme/screenshots/` 硬失败报错（exit 1）。

- [x] **步骤 3：最小实现**

  1. 从 T08 绿灯 CI 工件（Run `49198406474`）筛选并落盘 11 张经目视复检达标的真实 V1 暗色应用截图至 `assets/readme/screenshots/`（宽窗 3D 映射、窄窗全键矩阵、全屏 3D 预览、非生效场景 Spotify 970×642 独立弹窗、语音工作台、通用页与 4 项实时权限授权卡、黑曜玻璃菜单栏面板、4 套同向动效系统浮层）。
  2. 严格按 `style-brief.md` 6 章架构、嵌入表、四语 `alt` 文案、窄屏文字回退与 `beautify-github-readme` 规范撰写 `README.md`（简中）、`README.en.md`（英文）、`README.ja.md`（日文）、`README.ko.md`（韩文）。
  3. 将 `bash scripts/check-readme-assets.sh` 接入 `.github/workflows/ci.yml` `test` 作业工具链校验步骤。

- [x] **步骤 4：确认绿并跑快检**

  运行：`bash -n scripts/*.sh && bash scripts/check-readme-assets.sh`。
  实际输出：`PASS  四语言 README（4 份）+ 40 张 SVG + hardware-lineup.png + 11 张真实 V1 PNG 全量链接、互链与零 Emoji 校验通过`。

- [x] **步骤 5：提交**

  `git commit -m "docs(T09): 落盘真实 V1 应用截图并完成四语言 V1 README 与资产门禁"`

红转绿记录：`scripts/check-readme-assets.sh`（首跑对过渡 README 有效红）+ 11 张真实 V1 PNG 落盘 + 四语言 V1 README（40 SVG + hardware-lineup.png + 11 PNG + 零 Emoji + 四语互链）+ `.github/workflows/ci.yml` 门禁接线 | `bash -n scripts/*.sh && bash scripts/check-readme-assets.sh` 全绿 | `docs(T09)`

---

## 执行记录

- **工作区与分支**：`.worktrees/plan/2026-12-08-04-v1-ui-redesign-and-readme` · 分支 `plan/2026-12-08-04-v1-ui-redesign-and-readme`（基线 `1d90555`）
- **旧 UI Spec 取代记录**：特性分支首提交 `85b929a` 已按 `spec-lifecycle.md` 将 `.spec-dev/2026-10-29-01-settings-ui-redesign/spec/settings-ui-redesign-design.md` 翻为 `status: superseded` 并设置 `superseded_by: ".spec-dev/2026-12-08-04-v1-ui-redesign-and-readme/spec/v1-ui-redesign-and-readme-design.md"`；本 spec 保持 `status: draft` 直至交付合并。
- **CI 验绿记录**：
  - Run `49195139358`（`bed558e`）：`test`、`ui-snapshots`、`package-gate` 3/3 绿；目视核验发现全屏 3D 退场刷新残留、首帧宽窗夹窄、顶部灵动岛投影缓冲裁切与标签省略、通用页第 4 项权限位于折线之下 4 处细节并完成精修（`b94d903`）。
  - Run `49198406474`（`b94d903`）：`test`、`ui-snapshots`、`package-gate` 3/3 绿；下载全量 `readme-screenshots` 逐屏目视复核 100% 达标，落盘 `assets/readme/screenshots/` 与四语言 README（`e1a85e3`）。
  - Run `49202423852`（`3736106`，收口双审全部修复后）：`test`（5m1s，含 `--self-test` 全套与 `scripts/check-readme-assets.sh`）、`ui-snapshots`（4m4s，24 张 `all` + 11 张 `readme` 零失败 + 退出码 2 负例 + PNG 魔数头校验）、`package-gate`（10m5s，固定证书 `AgentController Dev` 打包 + `package-lint.sh` + 全套资产负例拦截 + `AgentController-Test.zip`）3/3 全绿，并同步刷新 `assets/readme/screenshots/` 中与终版代码完全一致的 PNG。
- **双路独立只读审查处置（`git diff 1d90555...e1a85e3`）**：
  - **高危**：0 项（两路审查均确认零高危、零 Emoji、零 HID Seize、BlackHole 严格绑定、启动不写外部 Hooks 配置、不静默触发屏幕录制系统弹窗、固定签名与 Bundle ID 完好）。
  - **中危（全部 100% 修复于 `96a8e6d` + `3736106`）**：
    1. `WindowPreviewCapturer` 改用 `Dictionary(..., uniquingKeysWith:)` 防止 `SCShareableContent` 重复 `windowID` 崩溃，并在异步循环内严格 `guard let self, !Task.isCancelled` 与清理 `activeTask`。
    2. `OverlayCenter` 高危确认期间拦截无关按键不再重启 10s 空闲计时；三个 `RunLoop.main` 定时器改用单调令牌 + `MainActor.assumeIsolated` 消除过时任务竞态；`SystemMenuView.dangerTile` 鼠标拖离 `184×82` 区域即刻取消确认并随 `dangerHold.activeIndex` 外部取消同步复位；补充 `deinit` 防御性清理。
    3. `GeneralPage` 权限胶囊对齐 Spec 原文（`.denied`/`.unknown` 统一为必填 `未授权` / 可选 `可选 · 未开启`）；AI Agent Hooks 开关切 `ON` 执行 `ClaudeHooks.install()`，切 `OFF` 按 `settingsURL` 文件存在性执行 `ClaudeHooks.uninstall()`（避免漏清部分或旧版条目）。
    4. `Fullscreen3DPreviewView` 幕布改经 `GlassSurface.appearance(kind: .darkOverlay, ...)` 与 `.glassSurface(.darkOverlay, in: Rectangle())` 统一通道渲染。
    5. `ProfilePage` 中 `MappingDetailView.onEdit` 改用 `DispatchQueue.main.async` 错开同级 sheet 切换防竞态；舞台卡片圆角统一 `Radius.card`。
    6. `SelfTest.swift` + `AppServices.routeSocketEvent` 补强 T05（`.showUI` 放行 / 非 `.showUI` 门控、`Info-app.plist` `LSUIElement=true`、精确 `"可选 · 未开启"` 与必填 `.unknown`、菜单栏跳转真状态变更）与 T07（先 `open("system_menu")` 检验 `true -> false -> false -> true` 完整空闲计时迁移）。
    7. 四语 README 校准 `macOS 14+ (Apple Silicon)`、`RC001-MS` 厚度 `14.3 mm`、Xcode / Swift 6 构建依赖与小米遥控器配对键（`主页 + 返回` 约 3 秒）；`check-readme-assets.sh` 扩充 Emoji/SVG/路径逃逸检查；`ci.yml` 强制 `snapshot.log` 存在与 PNG 魔数头校验。
  - **低危采纳与说明**：一并采纳 `AppModel.updateBinding` 清空全空绑定防计数虚高、`FloatingBadgeController.show` 状态去重降频、`ControlModeIslandView` 按遥控器型号动态显示退出键名（TV / 输入源 / 星标）；窄窗展示卡复用抽取记为低优先级后续清理项，未影响当前功能。
- **需求对账表（12 / 12 全部满足）**：

| # | Spec Requirement | 落盘证据与验证结果 | 状态 |
|---|---|---|---|
| R01 | 统一配色与零 Emoji 约束 | `DesignSystem.swift`（`Palette.primary/overrideAmber/surfaceGlassDark/dangerFill`、`GlassKind.darkOverlay`）、`ActionPicker.swift` 与全仓零 Emoji 扫描（源码 + 4 语 README + 40 SVG 全 0 命中） | 已满足 |
| R02 | 双形态主窗口与侧栏硬件护照 | `SettingsWindow.swift`（`1160×744` / `800×816`、`< 960px` 断点、`224/184px` 侧栏、底部生效场景栏）、`SidebarHeader.swift`（`76/68px` 固定护照）、宽/窄实拍截图目视通过 | 已满足 |
| R03 | 零跳动检查器与两行场景卡 | `KeyInspectorView.swift`（固定 3 槽 + `60px` 说明槽 + 语音策略 + 折叠高级触发，V1.2.1 收口）/`MappingPage.swift`（两行 `SceneModeBanner` + `< 960px` 2 列全键零滚动矩阵） | 已满足 |
| R04 | 等高 3D/2D 舞台与全屏 3D 预览 | `RemoteStageView.swift`（`448*scale` 严格等高）、`Remote3DSceneView.swift`（`178/148px` 标注与 `< 4pt` 空白短点退出）、`Fullscreen3DPreviewView.swift`（`GlassKind.darkOverlay` 幕布与自适应底栏） | 已满足 |
| R05 | 场景配置页双路由与非生效独立弹窗 | `ProfilePage.swift`（`ProfileEditRoute` 双路由 + `970×642` `StandaloneProfileEditorSheet` 隔离本地态 + `SheetScaffold` + 异步切换）、`profiles-modal-dark.png` 实拍验证 | 已满足 |
| R06 | 通用页重构与 4 项实时权限授权卡 | `GeneralPage.swift`（硬件护照 + 4 项实时状态与一键跳转授权卡 `已授权`/`未授权`/`可选 · 未开启` + 刷新与切回刷新 + 安全引擎 + 折叠高级维护 + `v1.0.0` 页脚，零 `seizeDevice`）、`general-permissions-dark.png` 全 4 项首屏可见 | 已满足 |
| R07 | 默认不在 Dock 常驻防孤儿与 Hooks 边界 | `Resources/Info-app.plist`（`LSUIElement=true`）、`AppModel.hideDockIcon` 锁定 `showStatusItem=true`、`StatusItemController.statusItemBehavior`、`GUIAppDelegate` 动态策略与关窗提示、`AppServices.routeSocketEvent` 保活 `.showUI` | 已满足 |
| R08 | 恒暗黑曜石液态玻璃菜单栏面板 | `StatusItemController.swift`（`324pt` `.darkOverlay` 面板、实机微缩图、`BatteryGlyph` + `%`、独立「当前启用场景」直达 `映射 ›` 行、保留右键菜单）、`menubar-obsidian-dark.png` 验证 | 已满足 |
| R09 | 窗口选择器同向动效与 `ScreenCaptureKit` 实图 | `WindowSwitcher.swift`（`WindowPreviewCapturer` 受 `CGPreflightScreenCaptureAccess()` 门控 + 去重防护）、`OverlayCenter.swift`（`matchedGeometryEffect("winFocus")` + 原生结构卡 + 一次性提醒条）、`overlay-window-picker-dark.png` 验证 | 已满足 |
| R10 | App 控制模式顶部灵动岛三件套 HUD | `OverlayCenter.swift`（持久 `ControlModeIslandView` 4 键条 + 型号自适应退出键 + 恒暗 `HintBarHostView`）、`StatusItemController.swift`（持久去重 `FloatingBadgeController` + `.fullScreenAuxiliary`）、`overlay-control-island-dark.png` 验证 | 已满足 |
| R11 | 系统功能菜单 3.0s 向上填满安全确认与 8 节点轮盘 | `OverlayCenter.swift`（`confirmHoldSeconds = 3.0`、3 项红标高危、OK/鼠标双持与拖离取消、断连/休眠立即取消、`AppWheelRotation.step` 最短弧 + 无外框 8 节点悬浮玻璃环 + 172px 透镜）、两张浮层实拍图验证 | 已满足 |
| R12 | 增强型快照流水线与四语言 V1 README 交付 | `main.swift` / `SnapshotRunner.swift`（`--snapshot-preset all|readme`、非法退出码 2）、`assets/readme/screenshots/`（11 张终版实拍 PNG）、`README.{md,en.md,ja.md,ko.md}`、`scripts/check-readme-assets.sh`、`.github/workflows/ci.yml` Run `49202423852` 3/3 全绿 | 已满足 |

- **交付方式**：按用户确认（A + 合并到 `main`），同步 `main` 社区反馈提交（`60821eb`），将 `#5` spec 翻为 `status: active`、总路线图 `#5` 与整份 V1 Roadmap 标记为 `done`，快进合并至 `main` 并推送 `origin/main`，已清理隔离 worktree 与本地特性分支。
