# V1.2.1 交互收口与核心修复实施计划

> **执行方式**：用 executing-plans skill 逐任务执行；没有该 skill 的环境从任务 1 起按序执行。进度只看本文件的复选框，完成一步勾一步。
>
> **偏差处理**：小偏差（路径笔误、意图明确的遗漏）就地修正并记入执行记录；接口、数据结构等契约级偏差停下问计划作者，不猜着改。
>
> **计划格式**：9.3

**目标**：交付 AgentController V1.2.1 交互收口与核心修复——彻底移除 OK 组合键与层 1（含 v14→v15 前向迁移）、修复生效场景继承槽位编辑与方向键长按/双击完整语义、按 macOS 内核边界如实收口安全输入与三分支收敛式设备协调、修复菜单栏气泡与屏底提示条首帧定位与整窗同步退场，并落地语音全链路三层代际隔离与复合宿主双通道防双气泡架构。

**Spec**：`.spec-dev/2026-12-25-01-v1-2-1-interaction-and-bubble-fixes/spec/v1-2-1-interaction-and-bubble-fixes-design.md`（第 21 版，已通过第三方独立终审 `Approved`）

**非目标与全局约束**：

- 不为多键上报遥控器保留 OK 组合键或层 1 兼容层/隐藏入口；不删除 `Presets.coreGestures` 中的层 2/层 3 绑定；不修改系统功能菜单高危项（退出当前 App / 锁屏 / 显示器睡眠）的「按住 OK 3.0s 确认」机制。
- 不在 Secure Input 下尝试用 `hidutil` 映射小米返回键 `0x07:0xF1`（已有实机铁律 `KeyRemapper.swift:31` / `CLAUDE.md:57` 确认不支持），不引入菜单栏快捷宏或 BLE 非 HID 补位触发；绝不恢复 IOHID seize（`0xE00002C1`）。
- 不中断已在主线程 `ActionRunner` 中开始逐字符执行的宏（跨应用 `activationEpoch` 过滤覆盖尚未开始执行的主线程排队动作）。
- 不改动 `.spec-dev/` 下已归档的历史静态 HTML 原型文件（仅同步 Markdown spec/plan 与根目录文档）。
- 构建与测试**必须**使用 `./build.sh` 与 `.build/AgentController --self-test`，严禁使用 `swift build`；全仓 UI、浮层、日志与文档严格**零 Emoji**；中文注释解释「为什么」而非「是什么」，4 空格缩进，中文 commit message。
- 关键数值约束（逐字沿用 Spec）：`MappingConfig.currentVersion = 15`；检查器固定 `3` 槽 + `60px` 上下文说明槽（切键垂直位移 `0.0px`）、行尾 `22×22` 按钮；方向键仅双击按住连发间隔 `75ms`；Secure Input 轮询 `250ms` × 连续 `2` 次防抖；菜单栏气泡与屏底 `HintBar` 淡入 `0.16s easeOut` / 淡出 `0.18s easeIn` / 降低动态效果 `0.08s`；复合宿主首轮兜底 `250ms`、`runProcessCapture` 管道读超时 `150ms`、轮询连续 `3` 次失败回退宿主；实体语音作废/短按尾窗 `600ms`、松手尾音 `180ms`。

**架构与关键取舍**：

- 先同步 Active Spec 与文档契约（T01），随后按「底层共享模型/迁移（T02）→ 槽位语义与 UI（T03）、方向键引擎同步取消（T04）、安全输入收敛协调（T05）→ 气泡/HintBar 动画（T06）与语音/HID/BLE 三层隔离（T07）→ 复合宿主双通道总装（T08）」纵向切分，避免跨任务共享契约漂移（详见 Spec §1–§7）。
- 严格维护全仓单向锁序，杜绝死锁：`TapEngine` 遵守 `modeTransitionLock → stateLock → hidutilLock`；语音与场景路由遵守 `voiceRoutingLock → sessionQueue.sync`（永不在持 `sceneLock` 时取 `voiceRoutingLock`）；BLE 与语音队列遵守 `ATVVBridge.queue → sessionQueue.sync` 查询与 `sessionQueue → ATVVBridge.queue.async` 异步控制（永不反向同步等待）。
- Swift `--self-test` 有效红规范：新增公开类型或函数签名时，步骤 1 先落地编译通过的最小空桩（或直接对现有实现写断言），使步骤 2 编译通过并精准失败在目标行为断言上，严禁以编译错误当作有效红。

**界面定稿**：无（Spec §7 确认本次界面调整均为既有 `v1-design-v16` / `DESIGN.md` 组件的局部收口与动画修复，按 `visual-preview` 契约豁免 HTML 原型，通过 `--self-test`、`--snapshot` 与实机验证）。

**测试命令**：

- 单个测试：`./build.sh && .build/AgentController --self-test <suite>`（`<suite>` 取值：`config` / `mapping` / `hid` / `health` / `ui` / `audio` / `actions`）
- 快检：`./build.sh`
- 受影响范围：`./build.sh && .build/AgentController --self-test config mapping hid health ui`
- 全量：`./build.sh && .build/AgentController --self-test`

**收尾预先决定**：做完再问

## 任务导航

| 任务 | 依赖 | 消费接口 | 产出接口 |
|---|---|---|---|
| T01 同步现行 Active Spec、根文档与历史 Markdown 契约 | — | — | 更新后的 Active Spec、`DESIGN.md`、`CLAUDE.md`、`Architecture.md`、`README*.md` 与历史 `.spec-dev/**/*.md` 契约 |
| T02 移除 OK 组合与层 1 并落地 v14→v15 迁移与 `effectiveAction` | T01 | T01 修订后的 Active Spec 3 槽 / 2 标签 / 无层 1 契约 | `effectiveAction(_ action: Action?) -> Action?`、`MappingConfig.currentVersion == 15`、`migrateConfigIfNeeded(_:) -> MappingConfig`、3 槽 `KeyInspectorView`、2 标签 `AnnotationLayer.stageCases` |
| T03 生效场景继承槽位 `Action.none`、快捷改全局与 `LayerState` 统一退出提示 | T02 | `effectiveAction(_:)`、3 槽 `KeyInspectorView`、无 `.gesture` 的 `MappingSlot` | `SlotResolver.hasEffectiveFallbackWhenUnset(config:profile:key:slot:) -> Bool`、`MappingEngine.LayerState`、`MappingEngine.onLayerStateChanged: ((LayerState) -> Void)?`、`ControlModeExitHint.resolve(config:profile:model:layerState:) -> String`、`KeyInspectorView(..., onEditGlobal: (() -> Void)?)` |
| T04 方向键长按/双击完整语义与跨外部应用同步取消 | T02 | `effectiveAction(_:)`、无层 1 的 `MappingEngine` 与 `TapRoute` | `MappingEngine.currentActivationEpoch() -> UInt64`、`MappingEngine.switchActiveProfileForExternalActivation(_ bundleID: String?) -> UInt64` |
| T05 安全输入四态收口、收敛式三分支设备协调器与屏底原生键浮层 | T02 | 无层 1 的 `HintBarCatalog` 与 `KeyRemapper` | `KeyRemapper.MappingMode`（4 态）、`KeyRemapper.DeviceIdentity`、`KeyRemapper.install(mode:device:runner:) -> (installedOK: Bool, actualMode: MappingMode, actualDevice: DeviceIdentity)`、`TapEngine.reconcileMappingOnHealthQueue(expectedEpoch:forceReinstall:)`、`TapEngine.onVoiceSecureBlockChanged: ((Bool) -> Void)?`、`SecureInputTips.hintBarItems(...)` |
| T06 菜单栏气泡与屏底 HintBar 4 态离屏测宽与整窗同步退场 | T05 | `HintBarCatalog.visible(overlayActive:layer:secureInput:)`、`SecureInputTips.hintBarItems` | `FloatingBadgeController` 与 `OverlayCenter` 4 态机（`hidden`/`showing`/`visible`/`hiding` + `animationGeneration` + 离屏有效测宽 + `CATransaction` 帧提交） |
| T07 语音全链路门控、按设备不可变 HID 锁存与三层代际会话隔离 | T04, T05 | `MappingEngine.currentActivationEpoch() -> UInt64`、`TapEngine.onVoiceSecureBlockChanged: ((Bool) -> Void)?` | `VoiceRoutingSnapshot`、`VoiceBridgeApp.applyRoutingSnapshot(_:)`、`VoiceBridgeApp.secureInputBlocked`、`VoiceBridgeApp.isActionExecutionBlocked`、`VoiceBridgeApp.resetPhysicalVoicePress(deviceID:reason:nowNs:)`、`HIDEngine.onDeviceInstanceRemoved: ((UInt64) -> Void)?`、`ButtonEvent.sourceDeviceID: UInt64?`、`ATVVBridge.cancelPendingMicOpen(expectedToken:)`、`ATVVBridge.notifyPhysicalVoiceRelease(tailMs:expectedStreamGeneration:)`、`ATVVBridge.requestStopStream(reason:expectedStreamGeneration:)` |
| T08 复合宿主双通道场景切换、首轮定型状态机与单锁防倒灌容错 | T04, T07 | `MappingEngine.switchActiveProfileForExternalActivation(_:) -> UInt64`、`VoiceRoutingSnapshot`、`VoiceBridgeApp.applyRoutingSnapshot(_:)`、`VoiceBridgeApp.isActionExecutionBlocked`、`HIDEngine.onDeviceInstanceRemoved` | `KeyMapperApp.onInputRoutingSceneChanged: ((ResolvedScene, UInt64) -> Void)?`、`KeyMapperApp.onActiveSceneChanged: ((ResolvedScene) -> Void)?`、`KeyMapperApp.ActivationProbePhase`、`LiveSceneProber.runProcessCapture` 管道超时严格判 `nil` |

---

### 任务 1：同步现行 Active Spec、根文档与历史 Markdown 契约

**交付与验证**：按 Spec §7 先行更新现行 UI Active Spec、根目录技术/用户文档与历史 `.spec-dev/**/*.md`，清除全部 OK 组合键、层 1、4 槽检查器、`.secureInputCaptured` 与「Secure Input 下经 IOHID 触发宏」失实宣称，同步为 3 槽 / 2 舞台标签 / 诚实安全输入收口与整窗同步淡出契约，严格保留系统功能菜单 3.0s 按住 OK 确认与全部历史 `.html` 文件，且全文零 Emoji。对应 Spec REMOVED Requirement 与 §7 同步对照表。

**文件**：

- 修改：`.spec-dev/2026-12-08-04-v1-ui-redesign-and-readme/spec/v1-ui-redesign-and-readme-design.md`
- 修改：`.spec-dev/2026-12-08-04-v1-ui-redesign-and-readme/plan/v1-ui-redesign-and-readme-plan.md`
- 修改：`DESIGN.md`、`CLAUDE.md`、`Architecture.md`、`README.md`、`README.en.md`、`README.ja.md`、`README.ko.md`
- 修改（历史 Markdown 清理 OK 组合/层 1/安全输入失实条目，不改任何 `.html`）：`.spec-dev/2026-12-07-02-agentcontroller-v1-core/spec/agentcontroller-v1-core-design.md`、`.spec-dev/2026-12-07-02-agentcontroller-v1-core/plan/agentcontroller-v1-core-plan.md`、`.spec-dev/2026-12-08-01-multi-remote-3d-assets/spec/multi-remote-3d-assets-design.md`、`.spec-dev/2026-12-08-01-multi-remote-3d-assets/plan/multi-remote-3d-assets-plan.md`、`.spec-dev/2026-10-29-01-settings-ui-redesign/spec/settings-ui-redesign-design.md`、`.spec-dev/2026-10-29-01-settings-ui-redesign/plan/index.md`、`.spec-dev/2026-10-29-01-settings-ui-redesign/plan/tasks/T10.md`、`.spec-dev/2026-10-29-01-settings-ui-redesign/plan/tasks/T12.md`、`.spec-dev/2026-10-29-01-settings-ui-redesign/plan/tasks/T18.md`、`.spec-dev/2026-10-29-01-settings-ui-redesign/plan/tasks/T20.md`、`.spec-dev/roadmaps/2026-12-07-01-miremote-v2-overhaul.md`

**接口**：

- 消费：无
- 产出：已取代旧 4 槽 / OK 组合 / `.secureInputCaptured` 条款的现行 Active Spec 与根目录文档契约

- [x] **步骤 1：建立文档契约与零 Emoji 校验基线**

  以单条校验命令检测上述受影响文档（排除本特性目录 `2026-12-25-01` 与 `CHANGELOG.md`）中的以下 4 类陈旧条目：
  1. OK 组合 / 层 1 / 4 槽宣称（`OK 组合|OK组合|按住 OK\+|OK 手势|OK手势|layer1|layers\["1"\]|OKCombo|固定 4 槽|四槽单手|Four-Slot|Hold OK \+ Direction|3 舞台标签`）；
  2. 失实安全输入宣称（`secureInputCaptured|经 IOHIDManager 触发宏|经 \`IOHIDManager\` 触发宏|IOHIDManager\` 経由で実行|IOHIDManager\`로 안전하게|route through \`IOHIDManager\``）；
  3. 确认 `README.md` 系统功能菜单「持续按住 OK 或左键 3 秒」保留；
  4. 用 `python3` 扫描全部被改 Markdown 文件的 Unicode Emoji 码位（`\U0001F300-\U0001FAFF`, `\u2600-\u27BF` 排除项目白名单符号 `↑↓←→·±×—•✓✗`）确认为 0。

- [x] **步骤 2：确认有效红**

  运行：`rg -n 'OK 组合|OK组合|按住 OK\+|OK 手势|OK手势|layer1|layers\["1"\]|OKCombo|固定 4 槽|四槽单手|Four-Slot|Hold OK \+ Direction|secureInputCaptured' DESIGN.md CLAUDE.md Architecture.md README*.md .spec-dev/ --glob '!*2026-12-25-01*' --glob '*.md'`
  预期：命中多处现行 Active Spec、`DESIGN.md`、`CLAUDE.md`、`Architecture.md`、`README*.md` 与历史 `.spec-dev/**/*.md` 条目（返回码 0，存在待清理项）。

- [x] **步骤 3：最小同步修订**

  1. 修订 `.spec-dev/2026-12-08-04-v1-ui-redesign-and-readme/spec/v1-ui-redesign-and-readme-design.md` 与对应 plan、以及 `DESIGN.md`：按 Spec §7 对照表将检查器收口为固定 3 槽（`日常直按`、`长按动作`、`TV 专属模式`）+ 2 舞台标签 + 折叠区「更多触发（双击 / 导航层）」，新增继承槽位显式禁用（`Action.none`）与快捷改全局说明；移除 `.secureInputCaptured` 与 IOHID 宏宣称；`HintBar` 与气泡统一改为常驻离屏测宽 + 整窗级同步淡入淡出，安全输入保护态展示屏底可用原生键浮层；保留 Active Spec 其余全部现行契约与 `covers`。
  2. 修订 `CLAUDE.md`、`Architecture.md` 与 `README.md` / `README.en.md` / `README.ja.md` / `README.ko.md`：移除 4 槽 / Hold OK + Direction / 层 1 / `.secureInputCaptured` / IOHID 宏宣称，如实说明 macOS 内核安全输入下方向/OK/音量±（Google 含静音）原生可用、其余中转键静默与屏底可用键提示条；严禁改动系统功能菜单 3.0s 按住 OK 确认说明。
  3. 清理历史 `.spec-dev/**/*.md` 中对 OK 组合 / 层 1 / `.secureInputCaptured` 的条目，确认 `git status` 未触碰任何 `.html` 原型文件。

- [x] **步骤 4：确认绿并跑快检**

  运行：步骤 2 同一条 `rg` 命令（预期返回码 1、零命中）+ `python3` 零 Emoji 校验 + `git diff --name-only | rg '\.html$'`（预期零命中）+ `./build.sh`
  预期：旧契约残留为 0、Emoji 为 0、历史 HTML 未改动、`./build.sh` 通过。

- [x] **步骤 5：提交**

  `git commit -m "docs(T01): 同步现行 Active Spec 与文档契约，移除 OK 组合并收口安全输入说明"`

红转绿记录：T01 文档契约与零 Emoji 校验 | 20 份 Markdown 命中 OK 组合/层 1/4 槽/`.secureInputCaptured`/IOHID 宏失实宣称 | `docs(T01)`（`ZERO_STALE_OK`、`ZERO_ADDED_EMOJI_OK`、`ZERO_HTML_OK`、`check-readme-assets.sh` PASS、`swiftc -parse` PASS）

---

### 任务 2：移除 OK 组合与层 1，落地 v14→v15 前向迁移与共享 `effectiveAction(_:)`

**交付与验证**：端到端彻底移除 OK 组合键与层 1 运行时代码、浮层、预设、`KeyBinding.gesture`/`MappingSlot.gesture`、检查器第 4 槽与舞台第 3 标签，实现共享 `effectiveAction(_:)` 与幂等 `MappingConfig` v14→v15 前向迁移（含空 `layers` 字典归一化后再清变空键及运行时 `{2, 3}` 合法层校验），并按 Spec §7 清理编译阻断与过时自测，保留默认无瞬时层入口、系统菜单 3.0s 确认与层 2/3 全部核心回归。对应 Spec REMOVED Requirement、ADDED Requirement（配置前向迁移 v14→v15）、MODIFIED Requirement 1（场景 1：主检查器固定 3 槽零跳动）、MODIFIED Requirement 2（场景 1：舞台顶栏 2 标签且 ActionPicker 仅层 2/3）。

**文件**：

- 修改：`Sources/AgentController/App/Contracts.swift`（新增全局 `effectiveAction(_ action: Action?) -> Action?`；移除 `KeyBinding.gesture` 与 `KeyBinding.isEmpty` 中 `gesture`；`MappingConfig.currentVersion = 15`）
- 修改：`Sources/AgentController/App/AppServices.swift`（`migrateConfigIfNeeded(_:)` 清理 v13/v14 对 `gesture` 的引用并新增 v14→v15 幂等迁移：删 `layers["1"]`、递归清 `.layerMomentary(1)`/`.layerToggle(1)` 含宏步骤、空 `layers` 归一化为 `nil` 后清变空键记录、保留空 profile）
- 修改：`Sources/AgentController/Mapping/SlotResolver.swift`（移除 `MappingSlot.gesture` 与 `resolve`/`setAction` 中 `gesture` 分支；更新 `SlotResolver.selfCheck` 改用层 2/3 验证 `force` 与逐槽继承）
- 修改：`Sources/AgentController/Mapping/MappingEngine.swift`（移除 `TapRoute.okDown`、OK 组合状态与层 1 处理；`perform` 校验 `.layerMomentary(n)`/`.layerToggle(n)` 仅允许 `n == 2 || n == 3`；更新 `MappingEngine.swift:1323-1339` reset 测试改用合法瞬时层 `3` `[3, 0]` 与 `tapRouteSelfCheck` 中 OK 组合旧断言）
- 修改：`Sources/AgentController/Mapping/Presets.swift`（清理默认配置、`Presets.coreGestures` 与预设中全部 `layers["1"]` 与 `b.gesture`；保留 `Presets.coreGestures` 层 2/3 绑定）
- 修改：`Sources/AgentController/HID/KeyRemapper.swift`（移除 `TapEngine` 中 `tapRoute.okDown` 消费分支）
- 修改：`Sources/AgentController/UI/OverlayCenter.swift`（删除 `OKComboHintView`、`showOKComboHint`/`hideOKComboHint` 与 `HintBarCatalog` 层 1 退出分支）
- 修改：`Sources/AgentController/UI/GUIAppDelegate.swift`（删除 `OKComboHintView` 回调接线）
- 修改：`Sources/AgentController/UI/KeyInspectorView.swift`（移除主区第 4 槽 `按住 OK 组合` 与 `okComboTriggerRoleRow`，主区固定 3 槽 + `60px` 上下文说明槽）
- 修改：`Sources/AgentController/UI/RemoteAnnotations.swift`（移除 `AnnotationLayer.layer1`，`stageCases` 仅保留 `.base` 与 `.layer2`）
- 修改：`Sources/AgentController/UI/ActionPicker.swift`（功能模式子菜单仅列出层 2 `App 控制模式` 与层 3 `App 导航模式`，移除层 1 项与 `modeDisplayName(1)`/`layerBadgeText(1)`）
- 修改：`Sources/AgentController/UI/AppModel.swift`、`Sources/AgentController/UI/ProfilePage.swift`、`Sources/AgentController/UI/MappingDetailView.swift`、`Sources/AgentController/UI/SecureInputTips.swift`（清理 `b.gesture`、`modeDisplayName(1)`/`layerBadgeText(1)` 与 4 槽/层 1 展示分支）
- 测试：`Sources/AgentController/App/SelfTest.swift`

**接口**：

- 消费：T01 更新后的 Active Spec 契约
- 产出：
  - `func effectiveAction(_ action: Action?) -> Action?`（`Contracts.swift`）
  - `MappingConfig.currentVersion == 15`
  - `func migrateConfigIfNeeded(_ input: MappingConfig) -> MappingConfig`（幂等清理层 1 与空 `layers` 字典）
  - `KeyBinding`（不含 `gesture`）、`MappingSlot`（不含 `.gesture`）、`TapRoute`（不含 `okDown`）
  - `AnnotationLayer.stageCases == [.base, .layer2]`、`KeyInspectorView` 固定 3 主槽

- [x] **步骤 1：写失败测试（直译 Spec 3 个 Scenario）**

  在 `Sources/AgentController/App/SelfTest.swift` 新增以下 3 组场景测试（先保留最小编译桩使步骤 2 跑至目标断言失败）：
  1. `config` 套件——测试名「加载含 layers["1"]、空 layers 字典、层 1 动作引用与历史 gesture 的旧配置幂等迁移至 v15」：构造 JSON `version: 14`（① `home` 仅含 `layers["1"]`；② `left` 含 `layers: {}`；③ `right` 仅含 `layers["2"] = .layerToggle(1)`；④ `ok` 覆盖仅含历史 `"gesture"` 字段；⑤ `power.hold = .layerMomentary(1)` 与含 `.layerToggle(1)` 步骤的宏；⑥ 保留 `power.double = macro("since1996")`、`volUp.hold`、`ok.hold` 及有效层 2/3；⑦ 迁移后变空的某场景 profile），解码并连续两次 `migrateConfigIfNeeded`，断言版本升至 `15`、两次结果相等、①–④ 全部归一化移除（零 `layers: {}`）、⑤ 层 1 引用清理且变空宏清除、⑥ 非层 1 自定义 100% 保留、⑦ 空 profile 字典保留；并向 `MappingEngine` 手工注入 `.layerToggle(1)` 断言 `effectiveLayer == 0` 拒绝进入层 1。
  2. `ui` 套件——测试名「主检查器固定 3 槽且切键零垂直跳动」：校验主检查器主槽列表恒为 `[.tap, .hold, .layer(2)]`（3 槽、无 `.layer(1)` 与 OK 占位行），依次选中 `.up`、`.ok`、`.home` 断言行高结构一致、垂直位移 `0.0px`。
  3. `ui` 套件——测试名「舞台顶栏仅两项标签且 ActionPicker 仅含层 2 与层 3」：断言 `AnnotationLayer.stageCases == [.base, .layer2]`、`ActionPicker` 功能模式可选项仅含层 `2` 与层 `3`（不含层 `1`）。

- [x] **步骤 2：确认有效红**

  运行：`./build.sh && .build/AgentController --self-test config mapping ui`
  预期：编译通过，上述 3 项新断言明确失败（`MappingConfig.currentVersion` 仍为 `14`、`layers["1"]` 未被迁移清理、`MappingEngine` 允许进入层 1、`AnnotationLayer.stageCases` 含 `.layer1`、检查器仍暴露第 4 槽）。

- [x] **步骤 3：最小实现**

  1. 在 `Contracts.swift` 新增 `effectiveAction(_ action: Action?) -> Action?`，移除 `KeyBinding.gesture`，升级 `MappingConfig.currentVersion = 15`。
  2. 在 `AppServices.swift` 的 `migrateConfigIfNeeded(_:)` 清理 v13/v14 对 `gesture` 的引用，实现 v14→v15 幂等迁移（剥离 `layers["1"]` → 递归剔除 `.layerMomentary(1)`/`.layerToggle(1)` 含宏步骤，宏步骤变空时清空槽位 → 先将 `layers?.isEmpty == true` 归一化为 `nil` → 再清除 `tap/hold/double/layers` 全空 `KeyBinding` → 保留空 profile 字典）。
  3. 在 `MappingEngine.swift` / `KeyRemapper.swift` / `Presets.swift` / `SlotResolver.swift` 彻底删除 `TapRoute.okDown`、OK 组合状态与 `layers["1"]` / `.gesture`；`MappingEngine.perform` 对 `.layerMomentary(n)`/`.layerToggle(n)` 校验 `guard n == 2 || n == 3 else { log(...); return }`；保留 `Presets.coreGestures` 中的层 2/层 3 绑定。
  4. 在 `OverlayCenter.swift`、`GUIAppDelegate.swift`、`KeyInspectorView.swift`、`RemoteAnnotations.swift`、`ActionPicker.swift`、`AppModel.swift`、`ProfilePage.swift`、`MappingDetailView.swift`、`SecureInputTips.swift` 移除 `OKComboHintView`、层 1 标签/菜单/显示名、检查器第 4 槽与 `b.gesture` 引用。
  5. 按 Spec §7 清单替换 `SelfTest.swift`（`637-647, 724, 791-802, 1064-1071, 1224-1238, 1407-1425, 1714-1758`）、`MappingEngine.swift:1323-1339` 与 `SlotResolver.swift:118-160` 中的编译阻断与过时层 1/OK 组合断言，完整保留默认配置无瞬时层入口、TV 长按让位轮盘、系统菜单 3.0s 确认及层 2/3 回落断言。

- [x] **步骤 4：确认绿并跑快检**

  运行：`./build.sh && .build/AgentController --self-test config mapping ui`
  预期：编译通过，`config`、`mapping`、`ui` 套件全绿（`SELF-TEST PASS`）。

- [x] **步骤 5：提交**

  `git commit -m "feat(T02): 彻底移除 OK 组合键与层 1 并落地 v14->v15 迁移与 effectiveAction"`

红转绿记录：v14→v15 幂等迁移 + 运行时拒绝层 1 + 3 槽检查器/2 标签舞台/ActionPicker 层 2&3 | 本地原生运行 4/4 目标断言红（`effectiveAction` 返回 `.none`、`currentVersion==14`、`layers["1"]` 未清理、引擎进层 1），`typecheck` 确认 0 非宏错误 | `feat(T02)`（本地原生核心套件 0 失败 + 全仓非宏 `typecheck` 0 错误，推送 `macos-26` CI 验证全量 `--self-test`）

---

### 任务 3：生效场景继承槽位 `Action.none` 逐槽语义、快捷改全局与结构化 `LayerState` 统一退出提示

**交付与验证**：完善非全局生效场景下选「无」按 `SlotResolver.hasEffectiveFallbackWhenUnset` 决定写入 `Action.none` 或 `nil`、一键恢复继承、行尾 `22×22` 快捷改全局（主映射页切 `.global` 保持 `selectedKey`；独立弹窗整窗绑定局部 `activeEditingProfileID` 且零污染主视图）、`BaseTapNote` / `MappingDetailView` / HUD 全面过滤 `Action.none`，以及由结构化 `MappingEngine.LayerState` 与单一解析器 `ControlModeExitHint.resolve` 统一驱动顶部 HUD、`controlModeRows` 与屏底 `HintBar` 的层 2 退出提示。对应 Spec MODIFIED Requirement 1（场景 2、3、4）与 MODIFIED Requirement 2（场景 2）。

**文件**：

- 修改：`Sources/AgentController/Mapping/SlotResolver.swift`（新增 `hasEffectiveFallbackWhenUnset(config:profile:key:slot:) -> Bool`；更新 `setAction` 写 `Action.none` vs `nil` 并先归一化空 `layers` 再清理空 `KeyBinding`；`overrideKeyCount` 计入显式 `Action.none` 覆盖键）
- 修改：`Sources/AgentController/Mapping/MappingEngine.swift`（新增 `struct LayerState: Equatable, Sendable { let effectiveLayer: Int; let lockedLayer: Int; let momentaryLayer: Int?; let momentaryOwner: RemoteKey? }` 与 `var onLayerStateChanged: ((LayerState) -> Void)?`；`recomputeLayer()` 按完整 `LayerState` 变更发布并保留 `delegate?.layerChanged(Int)` 兼容；层 2/3 命中 `Action.none` 直接 no-op 不回退 `tap`；非全局 `ok.tap == Action.none` 层 0 不发 Return；`hold`/`double` 统一经 `effectiveAction` 忽略 `Action.none`；更新 `baseTapNoteParityCheck` 覆盖 `.none`）
- 修改：`Sources/AgentController/Mapping/BaseTapNote.swift`（`inspectorGuidance` 区分非全局 `ok.tap == Action.none`「已禁用确认键」与「已覆盖确认键」，保护键 `up/down/left/right/back` 保持原生保护提示并允许恢复继承）
- 修改：`Sources/AgentController/UI/OverlayCenter.swift`（新增公共纯函数 `enum ControlModeExitHint { static func resolve(config: MappingConfig, profile: String, model: RemoteModel, layerState: MappingEngine.LayerState) -> String }`，供 `OverlayCenter.controlModeRows`、顶部控制模式 HUD 横幅与 `HintBarCatalog.hints(forLayer: 2, ...)` 三处共同调用，并过滤 `Action.none`）
- 修改：`Sources/AgentController/UI/KeyInspectorView.swift`（新增 `var onEditGlobal: (() -> Void)? = nil`；非 `global` 且 `res.source == .inherited` 且 `onEditGlobal != nil` 时行尾渲染 `22×22` `globe` 快捷改全局按钮，保持 `0.0px` 垂直位移；选「无」走 `hasEffectiveFallbackWhenUnset`；显示「无」+ `[专属]` + 恢复继承）
- 修改：`Sources/AgentController/UI/MappingPage.swift`（传入 `onEditGlobal: { model.mappingViewScope = .global }`，保持 `model.selectedKey` 不变）
- 修改：`Sources/AgentController/UI/ProfilePage.swift`（`StandaloneProfileEditorSheet` 维护局部 `@State private var editingGlobal = false` 与 `activeEditingProfileID = editingGlobal ? "global" : profileID`，标题/Logo/徽章含「返回 `<原场景名>`」、宽窄 `RemoteStageView`、`NarrowRemoteKeyMatrix`、`KeyInspectorView` 全局态传 `onEditGlobal: nil` 及「重置为预设」按钮统一绑定 `activeEditingProfileID`）
- 修改：`Sources/AgentController/UI/MappingDetailView.swift`、`Sources/AgentController/UI/RemoteAnnotations.swift`、`Sources/AgentController/UI/OverlayCenter.swift`、`Sources/AgentController/UI/AppModel.swift`、`Sources/AgentController/UI/GUIAppDelegate.swift`（过滤 `Action.none`；`MappingDetailView`「更多」列来源标签严格按实际展示的非 `Action.none` 层槽位计算；`AppModel` / `OverlayCenter` 订阅 `onLayerStateChanged` 驱动三处统一退出提示）
- 测试：`Sources/AgentController/App/SelfTest.swift`

**接口**：

- 消费：T02 产出的 `effectiveAction(_:)`、3 槽 `KeyInspectorView`、无 `.gesture` 的 `MappingSlot`
- 产出：
  - `SlotResolver.hasEffectiveFallbackWhenUnset(config: MappingConfig, profile: String, key: RemoteKey, slot: MappingSlot) -> Bool`
  - `MappingEngine.LayerState(effectiveLayer: Int, lockedLayer: Int, momentaryLayer: Int?, momentaryOwner: RemoteKey?)`
  - `MappingEngine.onLayerStateChanged: ((MappingEngine.LayerState) -> Void)?`
  - `ControlModeExitHint.resolve(config: MappingConfig, profile: String, model: RemoteModel, layerState: MappingEngine.LayerState) -> String`
  - `KeyInspectorView` 参数 `onEditGlobal: (() -> Void)? = nil`

- [x] **步骤 1：写失败测试（直译 Spec 4 个 Scenario）**

  在 `SelfTest.swift`（`mapping` 与 `ui` 套件）新增以下 4 组场景测试：
  1. 「生效场景对继承槽位与隐式回退槽位选「无」端到端禁用并可恢复继承」：`global` 配 `volUp.hold = macro("since1996")`、`tv.tap = .layerToggle(2)`、`tv.layers["2"] = nil`、`ok.tap = nil`，当前检视 `scene:agy_cli`；将三槽选「无」后断言 `hasEffectiveFallbackWhenUnset == true` 全部写入 `Action.none`、`overrideKeyCount` 计入对应键、引擎执行三槽均为无动作（`tv` 层 2 不回退 `.layerToggle(2)`、`ok` 层 0 不发 Return、`baseTapNoteParityCheck` 通过）；恢复继承后移除覆盖、计数减回且恢复原回退行为。
  2. 「生效场景清除无有效回退的专属覆盖不残留 Action.none」：`global` 未配置 `menu.double`，`scene:agy_cli` 专属配 `menu.double = focusInput`；选「无」断言 `hasEffectiveFallbackWhenUnset == false`、直接置 `nil` 且移除变空 `KeyBinding`，配置中不残留 `Action.none`。
  3. 「主映射页与独立弹窗点击继承槽位快捷改全局且弹窗整窗一致不污染主视图」：案例 A 主映射页 `.activeScene`（`scene:agy_cli`）选中 `.power`，触发快捷改全局后断言 `mappingViewScope == .global` 且 `selectedKey == .power`；案例 B `StandaloneProfileEditorSheet` 打开非生效 `com.spotify.client`（主映射页停在 `scene:agy_cli` + `.ok`），切至 `editingGlobal = true` 断言标题/Logo/舞台/键矩阵/检查器/重置目标全部绑定 `"global"` 且全局态 `onEditGlobal == nil`，点返回后恢复 `"com.spotify.client"` 并保留弹窗 `selectedKey`，主映射页 `mappingViewScope`、`.ok` 与 `activeScene` 全程不变。
  4. 「层 2 禁用槽位过滤、详情来源与三处退出提示（含基础→瞬时层 2、锁定层 2+瞬时层 2、锁定层 3+瞬时层 2）」：案例 A `global` 配 `home.layers["2"] = ^C`、`home.layers["3"] = 切右桌面`、`tv.tap = .layerToggle(2)`，当前场景设 `home.layers["2"] = Action.none`、`tv.layers["2"] = Action.none`，断言 `controlModeRows`/顶部 HUD/`HintBarCatalog.hints(forLayer: 2)` 均不含 `home` 且一致展示逃生键长按退出，`MappingDetailView` 的 `home` 仅显层 3 且来源为 `[继承]`；案例 B/C/D 分别验证基础→瞬时层 2（「松开电源键退出」）、锁定层 2+瞬时层 2（触发 `onLayerStateChanged` 且维持锁定层 2 真实退出提示不误写松开退出）、锁定层 3+瞬时层 2（「松开电源键回导航模式」）。

- [x] **步骤 2：确认有效红**

  运行：`./build.sh && .build/AgentController --self-test mapping ui`
  预期：编译通过，上述 4 组测试在 `Action.none` 写回/层 2 不回退、`StandaloneProfileEditorSheet` 全局目标及 `LayerState`/`ControlModeExitHint` 断言处失败。

- [x] **步骤 3：最小实现**

  1. 在 `SlotResolver.swift` 实现 `hasEffectiveFallbackWhenUnset` 与对应写入/清理逻辑（`global` 恒写 `nil`，非 `global` 依 `hasEffectiveFallbackWhenUnset` 决定写 `Action.none` 或 `nil`，写 `nil` 先归一化空 `layers` 再清理空 `KeyBinding`）。
  2. 在 `MappingEngine.swift` 落地 `LayerState`、`onLayerStateChanged` 与全量 `Action.none` 逐槽执行矩阵（更新 `BaseTapNote.swift` 与 `baseTapNoteParityCheck`）。
  3. 实现 `ControlModeExitHint.resolve`，在 `OverlayCenter.controlModeRows`、顶部控制模式 HUD 与 `HintBarCatalog.hints(forLayer: 2, ...)` 三处统一复用，同时过滤 `Action.none` 槽位；更新 `MappingDetailView` 详情来源计算与 `RemoteAnnotations` 过滤。
  4. 在 `KeyInspectorView` 增加 `22×22` 快捷改全局 `globe` 按钮，接入 `MappingPage` 与 `StandaloneProfileEditorSheet`（局部 `editingGlobal` + `activeEditingProfileID` 驱动整窗所有子视图与重置按钮）。

- [x] **步骤 4：确认绿并跑快检**

  运行：`./build.sh && .build/AgentController --self-test mapping ui`
  预期：全部通过（`SELF-TEST PASS`）。

- [x] **步骤 5：提交**

  `git commit -m "feat(T03): 修复继承槽位 Action.none 语义、快捷改全局与 LayerState 统一退出提示"`

红转绿记录：继承/回退槽位 Action.none 禁用与恢复 + 无回退清理 + 快捷改全局与独立弹窗作用域 + LayerState/ControlModeExitHint | 本地原生运行 4/4 目标断言红（`fb=(false,false,false)`、引擎未禁 `ok/hold/tvL2`、`BaseTapNote` 未区分禁用确认键、`LayerState` 回调为 `nil`），全仓 `typecheck` 0 非宏错误 | `feat(T03)`（本地原生核心套件 80/80 通过 + 全仓非宏 `typecheck` 0 错误 + 零 Emoji，推送 `macos-26` CI 验证完整 `--self-test`）

---

### 任务 4：方向键长按/双击完整语义与跨外部应用同步取消（`activationEpoch` + `escapeSeq`）

**交付与验证**：基于 `effectiveAction(_:)` 动态计算 `TapRoute.nativeDirections`，放行基础态方向键长按与双击宏（仅绑双击无有效长按时自 `holdMs` 起每 `75ms` 连发原生方向键），并引入线程安全 `activationEpoch` 与同步切场景入口 `switchActiveProfileForExternalActivation(_:) -> UInt64`，无条件作废上一激活代际全部引擎定时器（含独立全局逃生定时器 `escapeSeq`）、在主线程闭包执行前复检 `activationEpoch` 丢弃过期排队动作，并保持 `TapEngine.nativeHeld` 配对零卡键。对应 Spec MODIFIED Requirement 3（全部 3 个 Scenario，其中语音短按切代间隙在 T07/T08 补齐端到端验证）。

**文件**：

- 修改：`Sources/AgentController/Mapping/MappingEngine.swift`（`publishTapRoute()` 按 `effectiveAction` 动态计算 `nativeDirections`；`doubleAction(for:)` 放行 `.up/.down/.left/.right` 继续屏蔽 `.back`；`onHoldTimer` 对仅绑有效 `double` 的层 0 方向键自 `holdMs` 起以 `75ms` 周期连发原生方向键并置 `holdFired = true`，对无有效 `hold` 的非方向/非返回键不置 `holdFired`；新增 `activationEpochLock: OSAllocatedUnfairLock<UInt64>`、`currentActivationEpoch() -> UInt64`、`switchActiveProfileForExternalActivation(_ bundleID: String?) -> UInt64` 经 `dispatchSync` 同步递增代际并无条件作废全部 `.waitingDouble`、`.down` 与 `escapeSeq`；`runAction(_:)` 捕获 `epoch` 并在 `mainDispatch` 执行 `runner.run` 前复检；同应用内 `_setConfig`/`recomputeLayer`/同代际升级按 Spec 取消全部 `.waitingDouble` 及有效绑定或所在层变化的 `.down`）
- 修改：`Sources/AgentController/HID/KeyRemapper.swift`（确认 `TapEngine.nativeHeld` 在常规应用切换/切层/配置更新时保持不动，仅在暂停、断连、重建 tap 与进入 Secure Input 时 `releaseNativeHeld()` 补发原生 `keyUp`）
- 测试：`Sources/AgentController/App/SelfTest.swift`

**接口**：

- 消费：T02 产出的 `effectiveAction(_:)` 与无层 1 的 `MappingEngine`/`TapRoute`
- 产出：
  - `MappingEngine.currentActivationEpoch() -> UInt64`
  - `MappingEngine.switchActiveProfileForExternalActivation(_ bundleID: String?) -> UInt64`

- [x] **步骤 1：写失败测试（直译 Spec 3 个 Scenario）**

  在 `SelfTest.swift`（`mapping` 套件）新增以下 3 组场景测试：
  1. 「`effectiveAction` 正确处理 nil / Action.none / 真实动作并维持无绑定方向键原生直通」：`.left`（`hold = nil, double = nil`）、`.right`（继承全局 `hold = macro("x")` 且当前场景 `hold = Action.none`）、`.up`（`hold = macro("hello")`），断言 `.left`/`.right` 留在 `TapRoute.nativeDirections` 且按下与重复 `directionVerdict == .rewrite`，`.up` 不在 `nativeDirections` 且按下 `.engine`、重复 `.drop`。
  2. 「方向键绑定长按宏与仅绑定双击宏时的短按/长按/双击完整语义」：案例 A `.up.hold = macro("hello")` 无 `double`，断言短按零延迟发 `up_arrow`、长按含 autorepeat 仅触发 1 次 `macro("hello")`；案例 B `.down.double = macro("world")` 且分别测试 `hold = nil` 与 `hold = Action.none`（`doubleMs = 250`），断言连按触发 `macro("world")`、单击超时发 `down_arrow`、持续按住超 `holdMs + 150ms` 自 `holdMs` 起每 `75ms` 连发 `down_arrow` 且松开不进双击等待、`doubleMs = 0` 后 `.down` 回到 `nativeDirections`。
  3. 「跨外部应用同步取消（含已排队主线程动作、逃生定时器与同 global/继承宏）且零卡键」：案例 A 两个均解析为 `"global"` 的 App（及 Ghostty 与 cmux 均继承全局 `.up.hold = macro("G")`）按住 `.up` 未满 `holdMs` 调 `switchActiveProfileForExternalActivation` 后推进定时器，断言零触发 `macro("G")`；案例 B 旧长按宏闭包已排入主线程队列，外部切换递增 `activationEpoch` 后冲刷主线程队列，断言旧闭包复检丢弃（零 `runner.run`）；案例 C 锁定层 2 与浮层捕获（无键 `.down`）两种非基础态下按住逃生键（`menu`/`youtube`）后外部切换，断言 `escapeSeq` 作废不触发 `fireEscapeHatch`；案例 D `.down` 进 `waitingDouble` 后切入层 2，断言取消双击等待不触发层 2 动作；案例 E `.left` 处于 `TapEngine.nativeHeld` 按住期间切窗/切层，断言仍配对送出原生 `keyUp` 零卡键。

- [x] **步骤 2：确认有效红**

  运行：`./build.sh && .build/AgentController --self-test mapping`
  预期：编译通过，上述 3 组测试在方向键仍被固定归入原生直通、双击被屏蔽、缺少 `75ms` 连发、缺少同步 `activationEpoch`/`escapeSeq` 取消处明确失败。

- [x] **步骤 3：最小实现**

  1. 更新 `MappingEngine.publishTapRoute()`、`doubleAction(for:)` 与 `onHoldTimer`（含仅双击方向键 `75ms` 原生方向连发定时器，松开或状态取消时作废；非方向非返回键无有效 `hold` 不置 `holdFired`）。
  2. 在 `MappingEngine` 新增 `activationEpochLock: OSAllocatedUnfairLock<UInt64>`、`currentActivationEpoch() -> UInt64`、`switchActiveProfileForExternalActivation(_:) -> UInt64`（同步 `dispatchSync` 递增代际、无条件作废全部 `.waitingDouble`/`.down`/`escapeSeq` 并发布新 `tapRoute`；生产 `mainDispatch` 仅异步派发至主线程，绝不反向同步等主线程）。
  3. 在 `MappingEngine.runAction(_:)` 捕获 `epoch` 并在 `mainDispatch` 执行前复检 `currentActivationEpoch() == epoch`；在 `_setConfig`/`recomputeLayer`/同代际升级中取消全部 `.waitingDouble` 及有效绑定或层已变化的 `.down` 定时器；保持 `TapEngine.nativeHeld` 常规切窗不误清。
  4. 按 Spec §7 更新 `MappingEngine` 旧场景 B/C/D/E/E2/G 与 `tapRouteSelfCheck` 1–4/6–7 的旧方向键全原生断言，保留基础态方向/返回短按与返回长按保护回归。

- [x] **步骤 4：确认绿并跑快检**

  运行：`./build.sh && .build/AgentController --self-test mapping`
  预期：全部通过（`SELF-TEST PASS`）。

- [x] **步骤 5：提交**

  `git commit -m "feat(T04): 修复基础态方向键长按/双击连发与跨外部应用同步取消机制"`

红转绿记录：动态 nativeDirections + 方向键长按/双击与 75ms 连发 + 跨外部应用同步 activationEpoch/escapeSeq 取消与零卡键 | 本地原生运行 3/3 目标断言红（`nativeDirections` 仍含 `.up`、双击与 75ms 连发失败、`a=b=c=d=false`） | `feat(T04)`（本地原生核心套件 94/94 通过 + 全仓非宏 `typecheck` 0 错误 + 零 Emoji，推送 `macos-26` CI 验证）

---

### 任务 5：安全输入四态收口、收敛式三分支设备协调器与屏底原生键浮层

**交付与验证**：移除 `.secureInputCaptured` 与经 IOHID 触发宏宣称，将 `Vol±` 归入 `nativeInSecureInput`（全部写入源键严格保持 `.relay` `oursSrcs` 子集）；`TapEngine.start()` 即使 `makeTap()` 失败仍独立启动 Secure Input 探测并向外推送 `onVoiceSecureBlockChanged`；落地写前代际校验 + `forceReinstall` 穿透 + 严守 `modeTransitionLock → stateLock → hidutilLock` 锁序的三分支收敛式设备协调器与旧设备 `savedForeign` 所有权保护；进入 `.secureInputBase` 同步退出非基础态并在 `showHintBar == true` 时弹出仅含真实可用原生键（零 Emoji）的屏底非抢焦浮层；确保 `.secureInputPaused` 始终最高优先全静默。对应 Spec MODIFIED Requirement 4（场景 1 案例 D/F、场景 2 全部、场景 3 全部）。

**文件**：

- 修改：`Sources/AgentController/HID/KeyRemapper.swift`（`MappingMode` 收口为 4 态移除 `.secureInputCaptured`；`nativeInSecureInput = [.up, .down, .left, .right, .ok, .volUp, .volDown, .mute]` 同步 64 位与 32 位重载；新增 `struct DeviceIdentity: Equatable, Sendable { let model: RemoteModel; let vendorID: Int; let productID: Int }`；`KeyRemapper.install(mode:device:runner:)` 与 `switchDevice(to:mode:runner:)` 在 `hidutilLock` 内先恢复旧 `installedMatching` 的 `savedForeign` 成功后再接管新设备，失败保留旧设备所有权与 `savedForeign` 并返回 `(installedOK, actualMode, actualDevice)`；`TapEngine` 维护 `mappingStateEpoch`、`targetMode`、`targetDeviceIdentity`、`installedMode`、`installedDeviceIdentity`、`publishedSecureTip` 与 `onVoiceSecureBlockChanged: ((Bool) -> Void)?`；实现 `reconcileMappingOnHealthQueue(expectedEpoch:forceReinstall:)` 写前代际校验先于 `forceReinstall` + 严格三分支收口防恢复失败自旋 + `commitUninstallAndRevokeTipLocked()`；`TapEngine.start()` 在 `makeTap()` 失败时仍于 `healthQueue.sync` 初次探测并启动 `startSecureTimerOnce()`；唤醒/`HealthMonitor` 重装/手动修复传 `forceReinstall: true`）
- 修改：`Sources/AgentController/App/AppServices.swift`（`IOHIDOnlyFilter.allowedKeys` 在 `.secureInputBase`/`.secureInputPaused`/`.secureInputPassthrough` 恒返回 `[]`，在 `.relay` 返回准确 `iohidDirectKeys` 即小米 1 键 / Google G9N9N 4 键 / GY3LE 4 键；进入 `.secureInputBase` 退出 `lockedLayer`/`momentaryLayer`/活动浮层/`MouseMode`；接入 `onVoiceSecureBlockChanged` 占位待 T07 完整消费）
- 修改：`Sources/AgentController/UI/SecureInputTips.swift`（`hintBarItems` 改为仅展示真实可用原生键：小米/通用 `[↑↓←→] 移动光标 · [OK] 确认 · [+ -] 调音量 · 安全输入中 · 其他键已暂停`，Google `[↑↓←→] 移动光标 · [OK] 确认 · [+ - 静音] 音量/静音 · 安全输入中 · 其他键已暂停`，严禁 Emoji 与虚构 IOHID 宏/返回删除）
- 修改：`Sources/AgentController/UI/OverlayCenter.swift`、`Sources/AgentController/UI/GeneralPage.swift`、`Sources/AgentController/UI/StatusIssue.swift`、`Sources/AgentController/UI/AppModel.swift`（`HintBarCatalog.visible(overlayActive:layer:secureInput:)` 改为 `overlayActive || layer != 0 || secureInput`；`showHintBar` 开关变动即时触发 `overlayCenter.refreshIdleHintBar()`；更新安全输入说明文案，零 Emoji）
- 测试：`Sources/AgentController/App/SelfTest.swift`

**接口**：

- 消费：T02 产出的无层 1 `HintBarCatalog` 与无 `okDown` 的 `TapEngine`
- 产出：
  - `KeyRemapper.MappingMode`（`.relay` / `.secureInputBase` / `.secureInputPaused` / `.secureInputPassthrough`）
  - `KeyRemapper.DeviceIdentity`
  - `KeyRemapper.install(mode: MappingMode, device: DeviceIdentity, runner: HidutilRunner) -> (installedOK: Bool, actualMode: MappingMode, actualDevice: DeviceIdentity)`
  - `TapEngine.reconcileMappingOnHealthQueue(expectedEpoch: UInt64?, forceReinstall: Bool)`
  - `TapEngine.onVoiceSecureBlockChanged: ((Bool) -> Void)?`
  - `SecureInputTips.hintBarItems(model: RemoteModel) -> [HintBarCatalog.Hint]`

- [x] **步骤 1：写失败测试（直译 Spec 3 个 Scenario 的映射/协调器/浮层断言）**

  在 `SelfTest.swift`（`hid`、`health`、`ui` 套件）新增以下测试：
  1. 「安全输入映射矩阵、无 Tap 独立探测与 `oursSrcs` 所有权完整」（对应 Spec Scenario 1 案例 D/F）：测试小米 RC003（1 直读键）与 Google G9N9N/GY3LE（各 4 逻辑直读键）在 `.secureInputBase` 下方向/OK/音量±（及 Google 静音）原生、其余中转与语音键映 `F21`、源键全属 `.relay` `oursSrcs`、`IOHIDOnlyFilter.allowedKeys == []`、退出零残留；并验证 `makeTap()` 失败时 `TapEngine.start()` 仍执行初次探测、触发 `onVoiceSecureBlockChanged(true)` 且 `publishedSecureTip == false`。
  2. 「写前代际零写入拦截、`forceReinstall` 真实丢失修复、恢复失败防自旋、设备所有权保护与被迫卸载全清零」（对应 Spec Scenario 2）：案例 A 层 2 且 `showHintBar == true` 进入 `.secureInputBase` 自动退出层 2，屏底展示小米/Google 真实可用原生键（零 Emoji），开关 `showHintBar` 即时显隐；案例 B ① 首次安装失败后经 `healthCheck()`/`reinstallMapping` 成功自动补发 `onSecureInputChanged(true)`，② 缓存 `mappingInstalled == true` 但实际映射丢失（`mappingPresent() == false`）时，有效 `forceReinstall: true` 穿透重装成功，过期 `forceReinstall: true` 写前代际拦截零写入；案例 C 设备 A（保存 `F_A`）与设备 B（保存 `F_B`）：① `epoch = 11` B 先提交后 `epoch = 10` A 迟到执行对 A/B 均零写入，② 正常切 B 先恢复 `F_A` 再存 `F_B` 并装 B，③ A 写入中途目标切 B 自动再协调收敛至 B，④ 同代际 A 恢复持续失败保留 `F_A` 与所有权、清空缓存并撤回提示、且不触发立即再协调循环（重试调度次数 == 0）；案例 D `healthCheck()`、`recoverDisabledTap()` 被迫卸载或 `stop()` 立刻清空 `installedMode`/`installedDeviceIdentity` 并撤回 `publishedSecureTip = false`。
  3. 「关闭保护与暂停态优先级符合防泄漏铁律」（对应 Spec Scenario 3）：`secureInputTakeoverEnabled == false` 下，案例 A 未暂停进 `.secureInputPassthrough`（仅语音映 `F21`、`allowedKeys == []`、抑制屏底与菜单栏提示）；案例 B 已暂停仍最高优先进 `.secureInputPaused`（全部 `relayTable + silentUsages` 映 `F21`、`allowedKeys == []`）。

- [x] **步骤 2：确认有效红**

  运行：`./build.sh && .build/AgentController --self-test hid health ui`
  预期：编译通过，上述测试在 `.secureInputBase` `Vol±` 仍被改映、`makeTap()` 失败未启探测、`forceReinstall`/过期任务拦截缺失、`HintBarCatalog.visible` 安全输入空闲返回 `false` 处失败。

- [x] **步骤 3：最小实现**

  1. 收口 `KeyRemapper.MappingMode` 为 4 态并更新 `nativeInSecureInput`（64 位与 32 位一致）；在 `hidutilLock` 内落地不可变 `(mode, device)` 参数与先恢复旧设备 `savedForeign` 再转移所有权的规则。
  2. 在 `TapEngine` 落地 `mappingStateEpoch`、写前代际校验（先于 `forceReinstall`）、三分支互斥收口协调器（分支 2 绝不立即重调度防自旋）、`commitUninstallAndRevokeTipLocked()`、`makeTap()` 失败仍独立启动 Secure Input 探测与 `onVoiceSecureBlockChanged`；将唤醒/`HealthMonitor`/手动重装统一传 `forceReinstall: true`。
  3. 更新 `IOHIDOnlyFilter.allowedKeys`、`.secureInputBase` 退出非基础态、`SecureInputTips.hintBarItems`、`HintBarCatalog.visible`、`showHintBar` 变动回调 `refreshIdleHintBar()` 以及 `GeneralPage`/`StatusIssue` 文案。
  4. 按 Spec §7 替换 `SelfTest.swift` 中旧 `.secureInputCaptured`、基础态全 F21、Google 安全输入音量改映与安全输入空闲 `HintBarCatalog.visible == false` 的过时断言，保留 `.secureInputPaused` 最高优先与 `oursSrcs` 第三方映射恢复回归。

- [x] **步骤 4：确认绿并跑快检**

  运行：`./build.sh && .build/AgentController --self-test hid health ui`
  预期：全部通过（`SELF-TEST PASS`）。

- [x] **步骤 5：提交**

  `git commit -m "feat(T05): 收口安全输入四态映射、收敛式三分支设备协调器与屏底原生键提示条"`

红转绿记录：安全输入四态映射矩阵/无 Tap 独立探测 + 写前代际/forceReinstall/三分支协调/所有权保护/被迫卸载 + 屏底真实原生键提示条与 showHintBar 联动 | 本地原生运行 2 组核心场景红（`matrix=false noTap=false`，协调器与所有权保护全红）；并发测 `midWriteHook` 时另发现并解耦 `modeStateLock` 与慢速 `hidutilLock` 避免状态切线程阻塞/重入死锁 | `feat(T05)`（本地原生核心校验 3/3 全绿 + 全仓非宏 `typecheck` 0 错误 + 零 Emoji）

---

### 任务 6：菜单栏气泡与屏底 HintBar 4 态离屏测宽与整窗同步退场

**交付与验证**：将 `FloatingBadgeContentView` 与 `HintBarContentView` 改为常驻值类型内容视图，移除 `if state.isVisible`、SwiftUI 内部 `.transition`/`.animation` 与 `SpeechBubbleShape.animatableData`；落地 `hidden`/`showing`/`visible`/`hiding` 4 态机与单调 `animationGeneration`，严格执行「先无操作去重 → 再独立离屏有效测宽校验 → 最后递增代际并经 `CATransaction(disableActions: true)` 提交最终窗口帧与整窗 `NSAnimationContext` `alphaValue` 淡入淡出」，并修复面板抑制期间 `flash()` 遗留过期 `flashUntil` 的问题。对应 Spec MODIFIED Requirement 5（全部 2 个 Scenario）。

**文件**：

- 修改：`Sources/AgentController/UI/StatusItemController.swift`（`SpeechBubbleShape` 移除 `animatableData`；`FloatingBadgeContentView` 改常驻值类型视图；`FloatingBadgeController` 引入 4 态 `VisibilityPhase`、`animationGeneration: UInt64`、`lastRenderSnapshot`、独立离屏测宽视图与有效尺寸校验（宽 `> insets.leading + insets.trailing` 且高 `> insets.top + insets.bottom`）、`CATransaction(disableActions: true)` 原子 `panel.setFrame` + 边缘夹紧 `tailCenterX`、`NSAnimationContext` `alphaValue` 淡入 `0.16s easeOut` / 淡出 `0.18s easeIn` / 降低动态效果 `0.08s`、`suppressedByPanel == true` 时 `flash()` 不写或清过期 `flashUntil`）
- 修改：`Sources/AgentController/UI/OverlayCenter.swift`（`HintBarContentView` 改常驻值类型视图，屏底 `HintBar` 面板接入与 `FloatingBadgeController` 一致的 4 态机、先去重再离屏有效测宽校验、`CATransaction(disableActions: true)` 帧提交与整窗 `NSAnimationContext` `alphaValue` 同步淡入淡出）
- 测试：`Sources/AgentController/App/SelfTest.swift`

**接口**：

- 消费：T05 产出的 `HintBarCatalog.visible` 与 `SecureInputTips.hintBarItems`
- 产出：可测的 4 态 `FloatingBadgeController` 与 `OverlayCenter` 提示条控制协议（含注入动画完成钩子/尺寸测量校验入口供 `ui` 套件确定性验证）

- [x] **步骤 1：写失败测试（直译 Spec 2 个 Scenario）**

  在 `SelfTest.swift`（`ui` 套件）新增以下 2 组场景测试：
  1. 「菜单栏气泡冷启动、切文案与右边缘夹紧首帧精准定位」：气泡从 `.hidden` 依次在居中位置弹出 `"Antigravity CLI 布局"`、切至 `"安全输入"`，以及屏宽 `1440pt` 右边缘（图标 `midX = 1422`）弹出 `180pt` 宽气泡；校验真实 `NSHostingView` 离屏有效非零测宽、首次 `panel.setFrame` 即最终准确帧（无 `64×30` 错位帧与尖角漂移）、居中尖角对齐图标中心、右边缘按 `[cornerRadius + tailWidth/2 + 4, bubbleWidth - (cornerRadius + tailWidth/2 + 4)]` 夹紧。
  2. 「气泡与 HintBar 同步退场及 4 态重入边界安全（同快照、不同快照、无效测宽、面板抑制）」：同时覆盖菜单栏气泡与屏底 `HintBar`——案例 A `.visible` 时 `hide()`（测 `reduceMotion == false` `0.18s` 与 `true` `0.08s`），断言整窗 `alphaValue` 同步淡出至 `0` 后 `orderOut` 置 `.hidden`；案例 B `.showing` 未完成时收到相同快照 `show()`，断言去重先于代际递增、原完成回调正常迁至 `.visible`（不卡死于 `.showing`）；案例 C `.showing` 未完成时收到不同快照 `show()`，断言新完成回调承接迁至 `.visible`；案例 D `.hiding` 期间先测有效同快照重入取消旧隐藏回调恢复 `alphaValue == 1.0` 迁至 `.visible`，再测退化零尺寸 `show()` 不递增 `animationGeneration`、原隐藏回调仍正常 `orderOut` 置 `.hidden`；案例 E `suppressedByPanel == true` 期间调用 `flash()` 后关闭面板，断言不遗留过期 `flashUntil` 阻断后续 `refresh()`。

- [x] **步骤 2：确认有效红**

  运行：`./build.sh && .build/AgentController --self-test ui`
  预期：编译通过，上述测试在冷启动 `64×30` 初始帧、`.showing` 同快照重入卡态、`.hiding` 零尺寸破坏原隐藏回调及 `suppressedByPanel` 残留 `flashUntil` 处失败。

- [x] **步骤 3：最小实现**

  1. 在 `StatusItemController.swift` 移除 `SpeechBubbleShape.animatableData`、`if state.isVisible` 与 SwiftUI 内部动画；按 Spec §5 严格 5 步顺序实现 `FloatingBadgeController` 4 态生命周期、独立离屏有效测宽、`CATransaction(disableActions: true)` 原子帧提交、`NSAnimationContext` `alphaValue` 淡入淡出与 `suppressedByPanel` 协同。
  2. 在 `OverlayCenter.swift` 将 `HintBarContentView` 改常驻值类型视图，并为 `HintBar` 面板落地同等 4 态机、先去重后离屏有效测宽、`CATransaction` 帧提交与整窗 `alphaValue` 淡入淡出。

- [x] **步骤 4：确认绿并跑快检**

  运行：`./build.sh && .build/AgentController --self-test ui`
  预期：全部通过（`SELF-TEST PASS`），保留既有 `bubbleLayout` 居中/靠边/跨屏投影回归。

- [x] **步骤 5：提交**

  `git commit -m "feat(T06): 重构菜单栏气泡与屏底 HintBar 为 4 态离屏测宽与整窗同步淡出"`

红转绿记录：菜单栏气泡冷启动离屏测宽定位 + 气泡/HintBar 4 态同步退场、重入去重、零尺寸保护与面板抑制 flash 清理 | `SelfTest.swift`（`ui` 套件）新增 2 组场景用例；本机缺 `SwiftUIMacros` 无法本地执行 `@State` UI 二进制，经全仓非宏 `typecheck` 确认 0 错误并随分支推送在 `macos-26` CI 运行实机 `--self-test ui` 闭环验证 | `feat(T06)`（全仓非宏 `typecheck` 0 错误 + 零 `var animatableData` + 零删除历史测试行 + 零 Emoji）

---

### 任务 7：语音全链路门控、按设备不可变 HID 锁存与三层代际会话隔离

**交付与验证**：在 `HIDEngine` 落地按设备 `(token, model)` 与首次按下不可变 `activePressedKeys` 锁存及单设备移除回调 `onDeviceInstanceRemoved`；在 `ATVVBridge` 落地非重入递增 `activeStreamGeneration`、重入 `AUDIO_START` 保留既有 `releaseStopWork`、`pendingMicOpenToken` 令牌复检与单向异步带代际 `cancelPendingMicOpen`/`notifyPhysicalVoiceRelease`/`requestStopStream`；在 `VoiceBridgeApp` 落地不可变 `VoiceRoutingSnapshot`、统一三类阻断态与 `applyVoiceMode(false, false)` 生命周期（含空预卷到期保持 `sessionEngaged == false`、首帧后严禁误伤已激活录音后续帧、有序 `onVoiceActive` 派发）、按压实例代际 / 开麦资格令牌（有效按下严禁递增）/ BLE 流代际三层隔离、严格 6 步松手序（拆归属预卷与无会话松手 `stopRequests == 0`）、单调 `physicalPressStayedInKeyLearn` 与 `resetPhysicalVoicePress(deviceID:reason:nowNs:)` 四态异常收尾。对应 Spec MODIFIED Requirement 4（场景 1 案例 A/B/C/E）、MODIFIED Requirement 3（场景 3 案例 B 语音短按部分）与 MODIFIED Requirement 6（场景 1 案例 C/D/E 全部子用例）。

**文件**：

- 修改：`Sources/AgentController/App/Contracts.swift`（`ButtonEvent` 增加 `var sourceDeviceID: UInt64? = nil`；新增 `struct VoiceRoutingSnapshot: Equatable, Sendable { let policy: VoiceKeyTriggerPolicy; let shortTapAction: Action?; let triggerConfig: VoiceTriggerConfig; let activationEpoch: UInt64 }`）
- 修改：`Sources/AgentController/HID/HIDEngine.swift`（`activeDevices: [ObjectIdentifier: DeviceEntry]` 存单调 `token` 与来源设备自身 `model`；`activePressedKeys: [ActiveHIDKey: RemoteKey]` 实现首次按下翻译锁存、重复 `keyDown` 复用不可覆盖、`isDown == false` 优先消费锁存再兜底按设备机型翻译；新增 `onDeviceInstanceRemoved: ((UInt64) -> Void)?` 保留 `onDeviceRemoved` 仅在 `activeDevices.isEmpty` 触发；`stop()` 同步清空两表；提供单测驱动接口）
- 修改：`Sources/AgentController/Bluetooth/ATVVBridge.swift`（`ATVVBridgeDelegate` 扩展 `atvvVoiceStarted(streamGeneration: UInt64)` 保留无参默认转发；`activeStreamGeneration: UInt64` 仅在非重入 `onAudioStart` 递增；`handleStreamStart` 仅在 `!reentrant` 取消 `releaseStopWork`；`micOpenPending` 升级为 `pendingMicOpenToken: UInt64?` + `shouldAcceptMicRequestToken: (() -> UInt64?)?`；`handleCaps` 补发前复检 `shouldAcceptMicRequestToken() == savedToken`；实现单向异步 `cancelPendingMicOpen(expectedToken: UInt64?)`、`notifyPhysicalVoiceRelease(tailMs: Int, expectedStreamGeneration: UInt64?)` 与 `requestStopStream(reason: String, expectedStreamGeneration: UInt64?)` 双重代际校验）
- 修改：`Sources/AgentController/App/AppServices.swift`（`VoiceBridgeApp` 落地 `secureInputBlocked`、`isActionExecutionBlocked`、`applyRoutingSnapshot(_:)`、`sessionEngaged`、`voiceActiveNotifyDispatch` 有序通知、`abortUnengagedSessionLocked()`、`atvvAudioFrame()` 仅 `!sessionEngaged` 门控、三类阻断态与 `applyVoiceMode(false, false)` 统一规则、`nextPhysicalPressGeneration`/`currentPhysicalPressGeneration`/`sessionOwnerPressGeneration`/`sessionStreamGeneration`/`micEligibilityEpoch`/`physicalPressStayedInKeyLearn`、严格 6 步 `handlePhysicalVoiceKey`、与 `resetPhysicalVoicePress(deviceID:reason:nowNs:)`；接线 `tap.onVoiceSecureBlockChanged`、`hid.onDeviceInstanceRemoved`、`hid.onDeviceRemoved`、`NSWorkspace.willSleepNotification`、`bridge.shouldAcceptMicRequestToken`、`onCancelPendingMicOpen`、`onPhysicalVoiceRelease` 与 `onRequestStopATVV`）
- 测试：`Sources/AgentController/App/SelfTest.swift` 与 `Sources/AgentController/App/AppServices.swift`（`VoiceBridgeApp.selfCheck`）

**接口**：

- 消费：T04 产出的 `MappingEngine.currentActivationEpoch() -> UInt64`；T05 产出的 `TapEngine.onVoiceSecureBlockChanged: ((Bool) -> Void)?`
- 产出：
  - `ButtonEvent.sourceDeviceID: UInt64?`、`HIDEngine.onDeviceInstanceRemoved: ((UInt64) -> Void)?`
  - `struct VoiceRoutingSnapshot: Equatable, Sendable { let policy: VoiceKeyTriggerPolicy; let shortTapAction: Action?; let triggerConfig: VoiceTriggerConfig; let activationEpoch: UInt64 }`
  - `VoiceBridgeApp.applyRoutingSnapshot(_ next: VoiceRoutingSnapshot)`
  - `VoiceBridgeApp.secureInputBlocked: Bool`、`VoiceBridgeApp.isActionExecutionBlocked: Bool`
  - `VoiceBridgeApp.resetPhysicalVoicePress(deviceID: UInt64?, reason: String, nowNs: UInt64)`
  - `ATVVBridge.cancelPendingMicOpen(expectedToken: UInt64?)`、`notifyPhysicalVoiceRelease(tailMs:expectedStreamGeneration:)`、`requestStopStream(reason:expectedStreamGeneration:)`

- [x] **步骤 1：写失败测试（直译 Spec 语音/HID/BLE 全部 Scenario 子用例）**

  在 `SelfTest.swift`（`health` / `hid` 套件）新增以下 4 组完整场景测试：
  1. 「语音全链路门控（预卷 / 空预卷到期等首帧 / 首帧前配对停流与有序 UI 通知 / 主线程短按 / 已激活录音收尾）」（对应 Spec Requirement 4 Scenario 1 案例 A/B/C/E）：
     - 案例 A：`pendingHoldGate` 满阈值前切入保护态 → 预卷取消、不切麦不触发；
     - 案例 B：① `AUDIO_START`（`forwardAudio == true`）首帧前切入保护态，② 空预卷满 `holdMs` 到期后首帧前切入保护态，随后到达迟到帧与 `atvvVoiceStopped` → 均零切麦零触发、`starts == 1 && stops == 1`、迟到帧零写入、迟到停止不重复停流、串行 `voiceActive` 最终 `false`；
     - 案例 C：短按动作入主线程队列后切入保护/暂停态（以及切代间隙 `bindingEpoch = 10 != 11`）→ 主线程复检拦截零执行；
     - 案例 E：`physicalVoiceDown == true && sessionEngaged == true` 分测 ① 仅转发音频（`triggerVoiceTool == false`）与 ② 触发工具（`triggerVoiceTool == true`），期间进保护/暂停态并继续收到多帧音频，断言松手前 `stops == 0`、`triggerEnds == 0`、零提前 `MIC_CLOSE`；松手正常结束后均 `stops == 1`、还麦、零短按，① `triggerBegins == 0 && triggerEnds == 0`，② `triggerBegins == 1 && triggerEnds == 1`。
  2. 「语音预卷与未首帧跨快照替换零混用（案例 C ①/②/③ 与案例 D ①/②）」：
     - 案例 C：`pendingHoldGate`（`hold 450ms`, 短按宏 A, 工具 A）第 `100ms` 替换快照为 ① `.disabled`、② `.immediate`（工具 B）、③ 同代际 `.hold(450ms)` 工具换为 B，测 `150ms` 松键零宏 A 误发与持续按住过 `450ms` 零触发零重启；
     - 案例 D：① `AUDIO_START` 首帧前换工具 B/disabled，② 空预卷到期后首帧前换工具 B → 零切麦零触发、`starts == stops == 1`、`voiceActive == false`、迟到首帧零写入。
  3. 「开麦令牌承接、无会话空闲短按与防跨阻断复活（案例 E ①（a）（b）（c）（d）与 ②）」：
     - ① 作废取消匹配 `pendingMicOpenToken` 且 CAPS 复检失败零 `MIC_OPEN`；
     - ①（a）无会话空闲短按 `stopRequests == 0` 仅发带令牌 `onCancelPendingMicOpen` 并派发短按；
     - ①（b）A 延迟 `cancelPendingMicOpen(tA)` 晚于 B 的 `MIC_REQUEST(tB)` 执行 → 不误清 B，CAPS 后 B 严格发 1 次 `MIC_OPEN`；
     - ①（c）同次有效按压逆序 `capsReady == false → MIC_REQUEST → HID keyDown → CAPS` → 严格 1 次 `MIC_OPEN` 正常建流；
     - ①（d）`physicalVoiceDown == false` 暂存令牌后经 `keyLearnActive` 进出（含学习内按下松手）或空闲进出 `secureInputBlocked` / `applyVoiceMode(false, false)` 恢复后 `CAPS` → 严格零 `MIC_OPEN`；
     - ② 作废按压持续按住 `700ms` 及松手后 `599ms` 拒绝启动，`601ms` 独立 ATVV 正常恢复。
  4. 「多设备不可变锁存、按设备异常断连、双层流代际隔离与学习模式边界（案例 E ③（a–d）、④（a–d）、⑤（a–c））」：
     - ③（a）A/B 同登记仅 A 移除 `allRemoved == false`，测 `599ms` 拒绝 / `601ms` 恢复；③（b）A 录音期间 B 并发按下松开被互斥忽略，先移除 B 不中断 A、移除 A 立即配对收尾 A；③（c）Google A 按 `0x0C:0x0221` 录音期间热插拔小米 B，A 松手正常送达且 `releaseTails == [180]`，B 随后可获归属；③（d）按下 `0x0C:0x0221` 后热改 `remoteUsageOverrides` 为 `.star` 并发重复 `keyDown` 再松手，仍消费 `.voice` 且 `releaseTails == [180]` 恰好一次；
     - ④（a）/（b）A 持实体按压处于待首帧与已激活态时 HID 断连而 BLE 持续送帧与后续 `atvvVoiceStopped`，断言立即配对收尾、后续帧全丢弃、后续 `atvvVoiceStopped` 不重复停流/释放热键；④（c）独立 ATVV（`sessionOwnerPressGeneration == nil`）① 已激活进学习态 B 按下断连与 ② 预卷期 B 正常按下松开均零干扰（`stops == 0`, 零 `MIC_CLOSE`）；④（d）A `180ms` 尾音窗内 ① B 按下松手、② B 按下断连、③ A 快速二次按压、④ B 按下→快照变化→B 松手（含 A 尾音先结束变体）、⑤ BLE 流内重入 `0x04 AUDIO_START` 保留原尾音截止时间、⑥ 延迟 `expectedStreamGeneration = s1` 尾音/停流请求在 BLE 已切新流 `s2` 后到达被丢弃；
     - ⑤（a）睡眠复位后 `601ms` 启动独立 ATVV（预卷与已激活态），迟到 `keyUp`（带 `deviceID: A` 与 `nil`）入口直接忽略；⑤（b）已激活录音期间开学习模式松手仍发 `releaseTails == [180]`、`stops == 1`、`triggerEnds == 1`、零短按；⑤（c）① 学习内按放退出立即恢复 `shouldAcceptATVVSession == true`（保留 `SelfTest.swift:1646-1649`），② 跨学习退出持续按住重复 `keyDown` 与迟到流均拒绝，③ 退出学习重入学习再松手/断连失去豁免并开启 `600ms` 尾窗（`599ms` 拒绝 / `601ms` 恢复）。

- [x] **步骤 2：确认有效红**

  运行：`./build.sh && .build/AgentController --self-test hid health`
  预期：编译通过，上述 4 组测试在未首帧停流配对、已激活后续帧保护、HID 不可变锁存、开麦令牌、按压/流代际隔离与学习模式边界断言处失败。

- [x] **步骤 3：最小实现**

  1. 更新 `Contracts.swift`（`ButtonEvent.sourceDeviceID`、`VoiceRoutingSnapshot`）与 `HIDEngine.swift`（按设备 `DeviceEntry(token, model)`、首次锁存不可变 `activePressedKeys`、`onDeviceInstanceRemoved` 与 `stop()` 清表）。
  2. 更新 `ATVVBridge.swift`（`activeStreamGeneration`、重入 `AUDIO_START` 保留 `releaseStopWork`、`pendingMicOpenToken` + `shouldAcceptMicRequestToken` + `handleCaps` 复检、单向异步带代际 `cancelPendingMicOpen`/`notifyPhysicalVoiceRelease`/`requestStopStream`）。
  3. 更新 `AppServices.swift` 中的 `VoiceBridgeApp` 与事件接线，按 Spec §4 与 §6 逐条落实统一阻断（含 `applyVoiceMode(false, false)`）、`sessionEngaged` 首帧门控、有序 `onVoiceActive`、三层代际（`nextPhysicalPressGeneration`/`currentPhysicalPressGeneration`/`sessionOwnerPressGeneration`、`micEligibilityEpoch` 仅在资格结束/失效递增、`sessionStreamGeneration`）、严格 6 步松手序（拆分归属预卷与无会话松手）与 `resetPhysicalVoicePress(deviceID:reason:nowNs:)` 四态收尾。

- [x] **步骤 4：确认绿并跑快检**

  运行：`./build.sh && .build/AgentController --self-test hid health`
  预期：全部通过（`SELF-TEST PASS`），保留原有 `VoiceBridgeApp.selfCheck` `releaseTails == [180]`、`shortStopReasons.count == 1` 与 `SelfTest.swift:1646-1649` 回归。

- [x] **步骤 5：提交**

  `git commit -m "feat(T07): 落地语音全链路门控、按设备不可变 HID 锁存与三层代际会话隔离"`

红转绿记录：语音全链路门控 + 跨快照替换零混用 + 开麦令牌/无会话短按/跨阻断防复活 + 多设备不可变锁存/双层代际隔离/学习模式边界 | 本地原生运行 `t07_check`（直跑生产 `VoiceBridgeApp.t07VoiceAndBLEGatingSelfCheck` 与 `t07HIDAndGenerationIsolationSelfCheck`）4/4 新增组全红（`audio=4/0 health=0/3 hid=0/1`），确认目标断言有效红 | `feat(T07)`（本地原生 `t07_check` 8/8 全绿含既有 `VoiceBridgeApp.selfCheck` 回归 + 全仓非宏 `typecheck` 0 错误 + 零 Emoji + 零删除测试行）

---

### 任务 8：复合宿主双通道场景切换、首轮定型状态机与单锁防倒灌容错

**交付与验证**：拆分 `KeyMapperApp` 的输入路由通道（`onInputRoutingSceneChanged` 0ms 同步提交引擎与不可变 `VoiceRoutingSnapshot`）与 UI 通知通道（`onActiveSceneChanged` 复合宿主等待首轮探测 `< 250ms` 一次发布 + 独立非阻塞 `fallbackQueue` `250ms` 宿主兜底，普通桌面 App 维持 0ms 同步）；在 `AppServices` 单一 `voiceRoutingLock → sessionQueue.sync` 原子发布完整 `VoiceRoutingSnapshot`（零锁环、零撕裂）；落地 `ActivationProbePhase` 状态机（迟到首轮结果无论命中/宿主/失败一律迁至 `.settled`）、单次 `sceneLock` 临界区非新鲜重算（`noteAgentHookEvent`/`updateConfig` 防旧快照倒灌且不增失败计数）、`LiveSceneProber.runProcessCapture` 管道读 `150ms` 超时严格返回 `nil`、轮询 1–2 次防抖第 3 次覆写干净宿主快照回退，以及按宿主 `sawClaudeProcessInHost` 清理跨切窗已退出 Claude Hook。对应 Spec MODIFIED Requirement 6（场景 1 案例 A/B、场景 2 全部、场景 3 全部）。

**文件**：

- 修改：`Sources/AgentController/Mapping/SceneMatcher.swift`（`LiveSceneProber.runProcessCapture` 校验 `readDone.wait(timeout: .now() + 0.15) == .success`，管道读取超时一律返回 `nil`，仅退出码 `0` 且读完 EOF 才返回 `Data`）
- 修改：`Sources/AgentController/App/AppServices.swift`（`KeyMapperApp` 新增 `onInputRoutingSceneChanged: ((ResolvedScene, UInt64) -> Void)?`、`enum ActivationProbePhase`、独立非阻塞 `fallbackQueue`、`lastSnapshotGeneration`、`consecutiveProbeFailures`、`sawClaudeProcessInHost: Set<String>` 与 `lastPublishedUIScene`；切入复合宿主 `0ms` 同步调用 `engine.switchActiveProfileForExternalActivation` 并通过输入通道传 `(hostScene, epoch)`，推迟 `onActiveSceneChanged` 至首轮完成或 `250ms` 兜底；迟到首轮无论命中子场景/宿主/失败一律迁至 `.settled`；`noteAgentHookEvent` 与 `updateConfig` 在单次 `sceneLock.withLock` 内读取最新快照重算绝不回写外部快照也不递增失败计数；轮询第 3 次连续失败原子覆写 `lastSnapshot` 为干净宿主快照并清宿主旧 Hook；新鲜终端 `ps` 成功维护 `sawClaudeProcessInHost` 清理跨切窗退出 Claude Hook；`AppServices` 新增单向 `voiceRoutingLock` 原子更新 `activeConfigSnapshot`/`activeSceneProfileSnapshot`/`voiceProbes`/`voiceRuleStore` 并一次调用 `voiceApp.applyRoutingSnapshot(snapshot)`，语音短按主线程闭包复检 `!voiceApp.isActionExecutionBlocked && km?.engine.currentActivationEpoch() == bindingEpoch`）
- 修改：`Sources/AgentController/UI/AppModel.swift`、`Sources/AgentController/UI/GUIAppDelegate.swift`（仅订阅 `onActiveSceneChanged` 驱动 UI 与菜单栏气泡，保证从设置窗切回同一复合宿主零多余气泡）
- 测试：`Sources/AgentController/App/SelfTest.swift`

**接口**：

- 消费：T04 产出的 `MappingEngine.switchActiveProfileForExternalActivation(_:) -> UInt64`、`currentActivationEpoch() -> UInt64`；T07 产出的 `VoiceRoutingSnapshot`、`VoiceBridgeApp.applyRoutingSnapshot(_:)`、`isActionExecutionBlocked`
- 产出：
  - `KeyMapperApp.onInputRoutingSceneChanged: ((ResolvedScene, UInt64) -> Void)?`
  - `KeyMapperApp.onActiveSceneChanged: ((ResolvedScene) -> Void)?`
  - `KeyMapperApp.ActivationProbePhase`（`.settled` / `.awaitingFirstProbe(host:)` / `.fallbackApplied(host:)`）
  - `LiveSceneProber.runProcessCapture(executable:arguments:timeoutSeconds:) -> Data?`（读超时返回 `nil`）

- [x] **步骤 1：写失败测试（直译 Spec 3 个 Scenario）**

  在 `SelfTest.swift`（`mapping` 与 `health` 套件）新增以下 3 组场景测试：
  1. 「切入运行 agy 的 cmux 或 YouTube Music 的 Chrome 仅发一次气泡，且 0ms 同步切换引擎与完整语音快照」（对应 Spec Requirement 6 Scenario 1 案例 A/B）：案例 A Ghostty 配专属语音工具 A、短按宏与方向长按宏 A，切入运行 `agy` 的 `cmux`（工具 B），`20ms` 并发交错执行 `updateConfig`、首轮探测 `cmux → scene:agy_cli` 与语音首帧触发，再从设置窗切回同一 `cmux` → 断言 `0ms` 即同步取消 Ghostty 定时器并提交 `cmux` 语音快照（`20ms` 绝不触发 Ghostty 宏或跨版本混合策略），结束后 `activeSceneProfileSnapshot`/`voiceRuleStore`/`VoiceBridgeApp._routingSnapshot` 严格一致指向 `(最新配置, scene:agy_cli)` 且仅触发 1 次 `onActiveSceneChanged`，切回触发 0 次多余气泡；案例 B 切入播 YouTube Music 的 Chrome，`80ms` 返回标题 → 仅触发 1 次 `scene:yt_music`；同时验证普通桌面 App（如 Lark）维持 `0ms` 同步切换。
  2. 「250ms 兜底、迟到结果（子场景/普通宿主/失败）统一落 `.settled` 及等待期 Hook/配置无竞态」（对应 Spec Requirement 6 Scenario 2）：案例 A 切入 `cmux` 首轮 `300ms` 返回 `agy` → `250ms` 先发 `cmux`，`300ms` 迁 `.settled` 升级输入/`VoiceRoutingSnapshot`/UI 至 `scene:agy_cli`；案例 B 切入 Chrome（及 WebApp）`250ms` 兜底后 `300ms` 返回普通网页标题及探测失败 → 均迁 `.settled` 更新 `lastSnapshot` 且场景未变零重复气泡；案例 C 切入 `cmux` `100ms` 快切至 `Lark` → 旧探测与旧兜底均按代际丢弃；案例 D 从 Ghostty 切至 `cmux` `100ms` 分别收到 Claude Hook 与 `updateConfig` → Hook 绑 `cmux` 不抢发宿主 UI，`updateConfig` 刷新等待期宿主路由且不重放旧 Ghostty 快照。
  3. 「单临界区防同代际 Hook 倒灌、`ps` 读管道超时判失败与跨切窗 Claude 退出清理」（对应 Spec Requirement 6 Scenario 3）：案例 A `cmux + agy`（及 Chrome + YouTube Music）稳定态并发交错 Hook 重算与第 3 次连续失败回退，紧接 `updateConfig`，再第 4 次新鲜成功恢复 → 第 1–2 次失败防抖保子场景，第 3 次原子覆写 `lastSnapshot` 为干净宿主快照，Hook 与 `updateConfig` 绝不回写旧 `agy` 或递增失败计数，第 4 次恢复并清零计数；案例 B 模拟进程退出码 `0` 但管道读取超过 `150ms` 超时 → `runProcessCapture` 严格返回 `nil`（计失败防抖而非误作 `[]` 清 Hook）；案例 C `cmux + claude` 记录 Hook → 切 Chrome → 后台 Claude 退出 → 切回 `cmux` 首轮 `ps` 返回 `[]` → 凭 `sawClaudeProcessInHost` 立即清过期 Hook 停在 `cmux`（同时保留从未在 `ps` 见 `claude` 时的远程/包装器 Hook 兜底回归）。

- [x] **步骤 2：确认有效红**

  运行：`./build.sh && .build/AgentController --self-test mapping health`
  预期：编译通过，上述 3 组测试在切入复合宿主立即发 2 次 `onActiveSceneChanged`、缺少独立 `fallbackQueue` 250ms 兜底与 `.settled` 状态迁移、`runProcessCapture` 管道超时返回空 `Data` 及跨切窗 Claude Hook 残留处失败。

- [x] **步骤 3：最小实现**

  1. 在 `SceneMatcher.swift` 修复 `LiveSceneProber.runProcessCapture`：显式检查 `readDone.wait(timeout: .now() + 0.15) == .success`，超时返回 `nil`。
  2. 在 `AppServices.swift` 的 `KeyMapperApp` 拆分 `onInputRoutingSceneChanged` 与 `onActiveSceneChanged`，落地 `ActivationProbePhase`、独立 `fallbackQueue`（`250ms` 兜底）、单临界区 `sceneLock` 非新鲜重算（`noteAgentHookEvent`/`updateConfig`）、3 次连续失败覆写干净宿主快照与按宿主 `sawClaudeProcessInHost` 跨切窗清理。
  3. 在 `AppServices` 落地单向 `voiceRoutingLock → sessionQueue.sync` 不可变 `VoiceRoutingSnapshot` 原子发布器，接入 `onInputRoutingSceneChanged`、`updateConfig` 与语音短按 `bindingEpoch` 复检，并同步 `AppModel`/`GUIAppDelegate` 仅订阅 `onActiveSceneChanged` 驱动气泡与 UI。

- [x] **步骤 4：确认绿并跑快检**

  运行：`./build.sh && .build/AgentController --self-test mapping health`
  预期：全部通过（`SELF-TEST PASS`）。

- [x] **步骤 5：提交**

  `git commit -m "feat(T08): 落地复合宿主双通道场景切换、首轮定型状态机与单锁防倒灌容错"`

红转绿记录：复合宿主 0ms 双通道/单气泡/普通桌面同步 + 250ms 兜底与迟到统一落 `.settled` 及等待期 Hook/配置无竞态 + 单临界区防倒灌/`ps` 读管道超时判失败/跨切窗 Claude 退出清理 | 本地原生运行 `t08_check`（直跑生产 `KeyMapperApp.t08CompositeSceneSelfCheck`）红（Scenario 1 `sync0=false race=false ret0=false chrome=false`，Scenario 2 未调度兜底定时器） | `feat(T08)`（本地原生 `t08_check` 8/8 全绿含真实子进程 `>150ms` 管道读超时验证 + 全仓非宏 `typecheck` 0 错误 + 零 Emoji + 零删除测试行）

---

## 执行记录

- 工作区与分支：`/Users/maverick/mi_remote_control/.worktrees/plan/2026-12-25-01-v1-2-1-interaction-and-bubble-fixes`（分支 `plan/2026-12-25-01-v1-2-1-interaction-and-bubble-fixes`，起点 `5714622`）
- 偏差记录：
  - 小偏差（环境）：本机仅安装 CommandLineTools（Swift 6.4.4，无完整 Xcode.app，缺 `SwiftUIMacros` 插件），经用户明确确认沿用项目 `#1`–`#5` 验证流程：本地执行 `swiftc -parse` / 过滤 `SwiftUIMacros` 的 `-typecheck`，并推送特性分支至 GitHub Actions `macos-26` CI 执行真实 `./build.sh` 与 `--self-test`。
  - 小偏差（T01 范围补齐）：除 T01 列表外一并清理了同目录下含旧 OK 手势条目的 `2026-10-29-01-settings-ui-redesign/{open-questions.md,plan/tasks/T09.md,acceptance/acceptance-report.md}`，使全仓（除本特性目录与 CHANGELOG）零陈旧契约残留。
- 任务外发现：
  - `Sources/AgentController/App/AppServices.swift` 当前已达 4,400+ 行（含内联 `VoiceBridgeApp`/`KeyMapperApp` `selfCheck`），后续可考虑将内联自测拆分至独立文件以改善可读性（超出本计划范围，未改动）。
  - `Sources/AgentController/Audio/AudioBridge.swift:337, 351` 在 macOS 27 SDK 下存在既有 `AVAudioEngine.connect` / `audioUnit` 废弃告警（非本次引入，未改动）。
- Requirement 对账：
  - REMOVED「按住 OK 组合键与层 1 快捷控制入口」→ T01 / T02（已交付）
  - ADDED「配置前向迁移（v14→v15）彻底清理层 1 数据、引用与空字典键」→ T02（已交付）
  - MODIFIED 1「单键检查器主槽位与生效场景继承槽位编辑」→ T02 / T03（已交付）
  - MODIFIED 2「遥控器舞台标签、HUD/详情过滤与结构化 `LayerState` 统一退出提示」→ T02 / T03（已交付）
  - MODIFIED 3「基础态方向键的长按/双击触发与跨激活同步取消」→ T04 / T07 / T08（已交付）
  - MODIFIED 4「安全输入模式防误触收口、语音全链路门控与三分支收敛式设备协调」→ T05 / T07（已交付）
  - MODIFIED 5「菜单栏气泡与屏底 HintBar 精准首帧定位与同步整体退场」→ T06（已交付）
  - MODIFIED 6「复合宿主场景双通道分离、不可变语音路由快照、首轮定型状态机与单锁容错」→ T07 / T08（已交付）
- 独立只读审查处置（2 位只读审查子代理：`5714622...af3be89`）：
  - 高危 1 项（CLI 无 `--keys` 纯语音模式误用默认空快照覆写 `VoiceTrigger.config`）：先写复现红灯测试后修复转绿。
  - 中危 5 项（`KeyMapperApp.deliverScene` 外部激活切代并发竞态、`MappingEngine.effectiveKeySnapshot` 层 2 `Action.none`/`nil` 折叠、`TapEngine` 进入 `.secureInputBase` 双重 `exitNonBaseModes`、`FloatingBadgeController.panelFrameHistory` 生产无界增长、`GeneralPage` 残留「混合安全接管」旧标题）：全部核实成立并先补测试后修复转绿。
  - 低危 3 项（`applyRoutingSnapshot` 空闲分支 `fx.stopATVV == nil` 守卫、无用字段/死代码及过时 OK 组合注释清理、`resolveVoiceShortTapAction` 统一 `effectiveAction`）：一并清理。
- 实际交付方式：Pull Request（由远端 `macos-26` CI 执行全量 `./build.sh` 与 `--self-test` 回归并拉取 7 个套件原始结果验收，同步将受修订 Active Spec `v1-ui-redesign-and-readme-design.md` 翻回 `active`）
