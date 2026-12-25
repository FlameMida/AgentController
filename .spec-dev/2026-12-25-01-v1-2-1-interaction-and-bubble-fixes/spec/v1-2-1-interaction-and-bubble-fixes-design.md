# V1.2.1 交互收口与核心修复设计

## 目标与成功标准

> 原始需求：
> 1. ok组合键不会触发实际功能
> 2. 在生效配置下继承的全局默认配置的自定义按键无法被编辑，要回到全局默认下编辑才会生效
> 3. 方向键长按动作/双击动作下设置宏不会生效，按了没反应
> 4. 安全输入模式输入框全部按键设置了宏无法使用，看看是系统限制还是怎么样
> 5. 菜单栏的弹出气泡框会有瞬间定位异常问题
> 6. 菜单栏的填出气泡在消失回收时消失时间不一致，中间先消失然后两边还会存在一小段时间
> 7. CMUX中开着agy等agent会跳两次气泡框能解决吗？

完成 AgentController V1.2.1 交互与核心体验修复：彻底移除不适配实机单键上报的 OK 组合键与层 1 引用、修复生效场景下继承槽位编辑与方向键长按/双击完整生命周期、按 macOS 内核边界如实收口安全输入模式（含语音全链路门控、统一安装提交与屏底可用键浮层）、修复菜单栏气泡与屏底提示条首帧定位及同步退场，并消除终端/浏览器复合场景切换时的双气泡闪烁、等待期旧宏误触与轮询抖动。

**成功标准**：
1. OK 组合键运行时代码、`OKComboHintView`、检查器第 4 槽、舞台「按住 OK 组合」标签、内置预设 `layers["1"]`、`KeyBinding.gesture` / `MappingSlot.gesture`、层 1 动作入口及关联 Markdown spec/plan/文档条目全部清除；`MappingConfig.currentVersion` 升至 `15`，v14→v15 前向迁移幂等清理 `layers["1"]`、`.layerMomentary(1)`/`.layerToggle(1)`（含宏步骤），先将空 `layers` 字典归一化为 `nil` 再清除变空键条目且无损保留其余自定义绑定；系统功能菜单高危项「按住 OK 3 秒确认」完整保留。
2. 非全局生效场景下编辑 `[继承]` 或存在回退动作的槽位：选「无」按「移除覆盖后是否仍有有效回退动作」决定写入 `Action.none` 或 `nil`，支持一键恢复继承，行尾提供快捷改全局入口；独立编辑弹窗切至全局时整窗统一绑定局部 `activeEditingProfileID` 且绝不污染主映射页视图范围、`selectedKey` 或实时 `activeScene`；层 2 退出提示由单一解析器统一驱动 HUD、键表与屏底提示条。
3. 方向键基础态短按维持原生光标保护；使用统一 `effectiveAction(_:)` 判定（消除 Swift `Action?` 与 `Optional.none` 歧义），未绑定有效长按与双击的方向键维持零延迟原生直通与连发；已绑定长按或双击（含仅绑双击无长按的 75ms 按住连发）时在基础态正常触发，切场景/切层/热更新时立刻取消受影响在途引擎定时器并保留 `nativeHeld` 配对零卡键。
4. Secure Input 开启保护态（`.secureInputBase`）下，方向/OK/音量±（及 Google 静音）维持系统原生、其余 `relayTable + silentUsages` 键静默映为 `F21`、`IOHIDOnlyFilter` 放行空集，且 `VoiceBridgeApp` 全链路（新 ATVV、已进入预卷的 `pendingHoldGate`、物理短按与主线程异步提交前复检）立即可阻断（保留已在途录音松手停麦）；所有安装入口经统一提交协议更新提示并在健康重装恢复后自动补发；同步退出锁定层/浮层/鼠标模式并在屏底展示仅含真实可用原生键的非抢焦浮层；暂停态（`.secureInputPaused`）最高优先全静默。
5. 菜单栏气泡与屏底提示条基于常驻值类型内容视图先去重、再脱离活动动画完成两段同步有效测宽与 `CATransaction` 帧提交，再经 4 态机与单调 `animationGeneration` 以整窗级 `NSAnimationContext` 同步淡入淡出，无错位首帧、无分层退场、无重入卡态或误隐藏。
6. 切入复合宿主（终端 / 浏览器 / WebApp）时，引擎输入归属在 `0ms` 即刻取消旧 App 在途动作并切至新宿主路由，UI 场景通知与气泡则由独立激活定型状态机等待首轮探测（`< 250ms`）一次发布（独立非阻塞队列 `250ms` 宿主兜底，迟到结果无论命中子场景/宿主/失败一律落终态 `.settled`）；等待期 Hook/配置热更新不复用旧快照；按宿主保留 `sawClaudeProcessInHost` 清理跨切窗已退出 Claude Hook；轮询中 1–2 次探测失败防抖、第 3 次连续失败以干净宿主快照回退且非探测重算不重复计数。
7. `./build.sh` 编译通过，全量 `--self-test` 与零 Emoji 校验全绿，旧冲突自测按完整对照清单准确替换、核心回归断言全部保留。

## 非目标

- 不为多键上报遥控器保留 OK 组合键或层 1 兼容层/隐藏入口。
- 不在 Secure Input 下尝试通过 `hidutil` 重映射小米返回键 `0x07:0xF1`（已有实机铁律 `KeyRemapper.swift:31` / `CLAUDE.md:57` 确认 `0xF1` 超出标准键盘范围、`hidutil` 不认且系统忽略），也不引入菜单栏快捷宏或 BLE 非 HID 补位触发。
- 不修改系统功能菜单高危项（退出当前 App / 锁屏 / 显示器睡眠）的「持续按住 OK 3.0s 确认」机制。
- 不删除 `Presets.coreGestures` 中的层 2 与层 3 绑定（仅剥离其中的 `layers["1"]`）。
- 不改动 `.spec-dev/` 下已归档的历史静态 HTML 原型文件，仅清理 Markdown spec/plan 与根目录文档中的受影响条目。
- **不可接受的结果**：
  1. 清理 OK 组合键时误删系统功能菜单 3.0s 按住 OK 确认、层 2/3 功能或丢失旧 `config.json` 中非层 1 的用户自定义宏/快捷键，或遗留 `layers: {}` 空键污染覆盖计数。
  2. 独立编辑弹窗切至全局视图时出现标题/舞台/重置按钮与检查器目标不一致，或污染主映射页 `mappingViewScope`、`selectedKey` 或实时 `activeScene`。
  3. 在 `Action?` 上误写 `!= .none` 导致 `Action.none` 被当作有效动作；或仅绑定双击的方向键长按被吞；或未绑定长按/双击的方向键失去原生连发；或切场景/切层造成卡键或新旧场景错发。
  4. Secure Input 保护态或暂停态下，预卷长按到期、实体语音短按主线程异步提交或新 ATVV 会话绕过门控执行，或破坏 `oursSrcs` 映射所有权，或映射重装恢复后安全提示缺失。
  5. 菜单栏气泡在 `.showing` 同快照重入卡死于 `.showing`、在 `.hiding` 无效测宽破坏原隐藏回调，或在快速 `show -> hide -> show` 中被旧完成回调误隐藏。
  6. 切入普通桌面 App 引入探测延迟；在复合宿主 `250ms` 等待窗口内旧 App 的在途宏继续触发；或第 3 次失败回退后因保存配置重新切回过期子场景。

## 关键决策

### 1. OK 组合键彻底移除与 v14→v15 前向迁移（用户明确决定）
- **删除范围**：运行时 OK 组合与层 1 状态逻辑（`MappingEngine` / `TapEngine` / `TapRoute.okDown`）、`OKComboHintView` 浮层与 `GUIAppDelegate` 接线、`KeyInspectorView` 第 4 槽与 `okComboTriggerRoleRow`、`RemoteAnnotations.AnnotationLayer.layer1`、`ActionPicker` 层 1 菜单项、内置预设与默认配置中的 `layers["1"]`、`KeyBinding.gesture` 与 `MappingSlot.gesture`、`modeDisplayName(1)`/`layerBadgeText(1)` 及 `HintBarCatalog` 层 1 退出分支。
- **精确迁移契约（`MappingConfig.currentVersion = 15` / `migrateConfigIfNeeded(_:)`）**：
  - 保留 v1–v14 既有历史迁移规则（删除 v13/v14 代码中对已移除字段 `KeyBinding.gesture` 的引用）；无损承诺限定在 **v14 → v15 增量**，且默认配置、GUI 加载、CLI 加载与配置导入四条入口一致并幂等。
  - v14 → v15 增量：① 删除所有 profile 中各键的 `layers["1"]`；② 递归清理所有 profile 中 `tap`/`hold`/`double`/剩余 `layers` 及 `macro` 步骤内指向层 1 的 `.layerMomentary(1)` / `.layerToggle(1)`（宏步骤剔除后若步骤为空则清空该槽位）；③ **先将空 `layers` 字典（`layers?.isEmpty == true`）归一化为 `nil`**，再清除 `tap`/`hold`/`double`/`layers` 全为 `nil` 的空 `KeyBinding`（覆盖仅含 `layers["1"]`、原本为 `layers: {}`、递归清理后仅剩空字典及仅含旧 `gesture` 解码变空的键），同时保留空 profile 字典不删除场景列表。
  - **运行时防幽灵层兜底**：`MappingEngine.perform` 对 `.layerMomentary(n)` / `.layerToggle(n)` 显式校验 `n == 2 || n == 3`，拒绝进入层 1 或其他非法层并记录日志。

### 2. 生效场景继承槽位编辑、`Action.none` 逐槽语义与统一退出提示（用户明确决定）
- **有效动作辅助函数（全仓强制复用，禁止在 `Action?` 上使用简写 `.none`）**：
  ```swift
  func effectiveAction(_ action: Action?) -> Action? {
      guard let action, action != Action.none else { return nil }
      return action
  }
  ```
- **写入规则（区分同槽继承与执行回退）**：保持「改动 = 本场景 `[专属]` 覆盖」。在 `global` 场景选「无」恒写入 `nil`；在非 `global` 场景选「无」时，由纯函数 `SlotResolver.hasEffectiveFallbackWhenUnset(config:profile:key:slot:) -> Bool` 判定移除本场景该槽覆盖后是否仍存在有效回退动作：
  - `.tap`：若 `key == .ok` 恒为 `true`（引擎层 0 有原生 Return 回退）；其余键看 `effectiveAction(global[key]?.tap) != nil`。
  - `.hold` / `.double`：看 `effectiveAction(global[key]?.hold / .double) != nil`。
  - `.layer(n)`（`n == 2` 或 `3`）：看 `effectiveAction(global[key]?.layers?["\(n)"]) != nil`，或者 `global[key]?.layers?["\(n)"] == nil` 且该键在 `(profile, key)` 合并后的 `tap` 存在非 `Action.none` 回退（含 `global.tv.tap = .layerToggle(2)` 或受保护基础 `tap`）。
  - 返回 `true` 时写入 `Action.none`（显式禁用）；返回 `false` 时写入 `nil` 并先将空 `layers` 归一化为 `nil` 再清理空 `KeyBinding`。
- **`Action.none` 逐槽位语义矩阵**：

| 槽位 | 存储层 (`config.json` / `SlotResolver`) | 执行层 (`MappingEngine`) | 展示层 (`KeyInspector` / `BaseTapNote` / `Detail` / `Overlay`) |
|---|---|---|---|
| 非保护键 `tap` | 遮蔽全局继承（`.appOverride`） | 无动作（no-op） | 检查器显「无」+ `[专属]` + 恢复继承；舞台标注显未设置 |
| 保护键 `up/down/left/right/back` `tap` | 若非全局显式禁用则保留 `.none` | 层 0 仍受原生光标/删除保护；仅抑制层 2/3 缺失回退 `tap` | 检查器显示 `原生保护`，有专属覆盖时仍提供恢复继承按钮；`BaseTapNote` 与引擎保持 parity |
| 非全局 `ok.tap` | 保留 `.none` 遮蔽全局默认回车 | 层 0 无动作（`overlayDeclared(.ok)?.tap` 命中 `.none`）；恢复继承后回原生 Return | `BaseTapNote.inspectorGuidance` 区分「已禁用确认键」与「已覆盖确认键」，`baseTapNoteParityCheck` 覆盖 `.none` |
| `hold` | 保留 `.none` 遮蔽全局长按 | `effectiveAction` 返回 `nil`：不触发长按、不置 `holdFired` 吞短按；层 0 方向键若有有效 `double` 则按住走原生方向连发 | 检查器显「无」+ `[专属]` + 恢复继承；详情表显「无」 |
| `double` | 保留 `.none` 遮蔽全局双击 | `doubleAction(for:)` 经 `effectiveAction` 返回 `nil`，恢复零双击延迟；方向键若同时无有效 `hold` 则回到 `nativeDirections` | 检查器显「无」+ `[专属]` + 恢复继承；详情表显「无」 |
| `layers["2"]` / `layers["3"]` | 保留 `.none` 遮蔽全局层动作或 `tap` 回退 | 在该层内无动作，**不**回退到 `tap` | HUD（`controlModeRows`/`islandCheatStripRows`）、`HintBarCatalog.hints(forLayer:)` 与 `MappingDetailView.moreSummary` 均过滤 `Action.none` |

- **覆盖计数、详情来源与层 2 统一退出提示**：
  - `overrideKeyCount` 与场景列表统计 `config.profiles[profile]` 中非空键记录数（显式禁用 `Action.none` 计为 1 个专属覆盖键，恢复最后一个覆盖后计数减 1）。
  - `MappingDetailView` 的「更多」列 `SourceTag` 严格按**实际展示的非 `Action.none` 层槽位**计算。
  - 定义单一纯函数 `ControlModeExitHint.resolve(config:profile:model:isMomentary:momentaryOwner:)`，供 `OverlayCenter.controlModeRows`、顶部控制模式 HUD 横幅及屏底 `HintBarCatalog.hints(forLayer: 2, ...)` 三处共同复用：
    - 瞬时层 2（`isMomentary == true`）：返回持有键 `momentaryOwner` 的「松开退出」提示；
    - 锁定层 2：检查该机型退出键（`tv`/`star`/`inputSource`）在层 2 的实际解析结果（`binding.layers?["2"] ?? binding.tap`）；仅当等于 `.layerToggle(2)` 时展示「再按 `<退出键>` 退出」，若已被 `Action.none` 禁用或改绑其他动作，则统一展示逃生提示（`长按 菜单/YouTube 退出`）。
- **快捷改全局与独立弹窗一致性**：
  - `KeyInspectorView` 新增 `onEditGlobal: (() -> Void)? = nil`；当 `profile != "global"` 且 `res.source == .inherited` 且 `onEditGlobal != nil` 时，行尾在与 `[专属]` 恢复按钮相同的 `22×22` 位置渲染 `globe` 按钮（保持 `0.0px` 高度不变）。
  - 主映射页传入 `{ model.mappingViewScope = .global }`（保持 `model.selectedKey` 不变）。
  - `StandaloneProfileEditorSheet` 维护弹窗局部 `@State private var editingGlobal = false` 与统一派生 `activeEditingProfileID = editingGlobal ? "global" : profileID`，标题/Logo/徽章（含 `返回「<原场景名>」` 按钮）、宽/窄 `RemoteStageView`、`NarrowRemoteKeyMatrix`、`KeyInspectorView`（全局态不传 `onEditGlobal`）及「重置为预设」按钮（文案随目标切换）全部绑定同一 `activeEditingProfileID`，全程不修改 `model.mappingViewScope` / `model.selectedKey` / `model.activeScene`。

### 3. 方向键长按/双击与在途按压生命周期（代理工程裁决 + 既有约束）
- **动态直通**：`MappingEngine.publishTapRoute()` 使用 `effectiveAction` 判定 `hasEffectiveHold = (effectiveAction(b?.hold) != nil)` 与 `hasEffectiveDouble = (config.settings.doubleMs > 0 && effectiveAction(b?.double) != nil)`，仅当 `!hasEffectiveHold && !hasEffectiveDouble` 时将方向键纳入 `nativeDirections`。`doubleAction(for:)` 放行 `.up/.down/.left/.right`（继续屏蔽 `.back`）。
- **无有效长按的持续按压处理**：
  - 层 0 方向键仅绑有效 `double`（`effectiveAction(b?.hold) == nil`，含 `hold == nil` 与 `hold == Action.none`）时，按住达 `holdMs` 不得吞掉按压：置 `holdFired = true`，立即输出一次原生方向键并每 `75ms` 连发原生方向键直至松开或状态取消，松开时直接结束连发而不进入 `waitingDouble`。
  - 非方向、非返回键在 `effectiveAction(b?.hold) == nil` 时，`onHoldTimer` 不置 `holdFired = true`，松开仍正常走 `tap`。
- **动态切场景/切层/配置热更新的在途按压归属**：
  - `_setActiveProfile`、`_setConfig` 与 `recomputeLayer` 发生有效切换时：立刻取消全部 `.waitingDouble` 键（`seq &+= 1`, `phase = .idle`）；对 `.down` 中有效绑定或所在层已变化的键递增 `seq` 作废在途 hold/连发定时器并置 `phase = .consumed`（若持有 `momentaryOwner` 则松开仍正常退出瞬时层）。
  - `TapEngine.nativeHeld` 在常规切场景/切层/配置更新时保持不动，确保已发原生 `keyDown` 必配对原生 `keyUp`（零卡键）；暂停、断连、重建 tap 与进入 Secure Input 时由 `releaseNativeHeld()` 补发原生 `keyUp`。

### 4. 安全输入模式（Secure Input）防误触收口、语音全链路门控与统一安装提交（用户明确决定 + 硬件实证）
- **四态映射矩阵（严格保持 `oursSrcs` 为 `.relay` 源键集合子集）**：
  - `KeyRemapper.MappingMode` 收口为 `.relay`、`.secureInputBase`、`.secureInputPaused`、`.secureInputPassthrough` 四态（删除 `.secureInputCaptured`）。
  - `KeyRemapper.nativeInSecureInput = [.up, .down, .left, .right, .ok, .volUp, .volDown, .mute]`（64 位 `pairs(for:model:)` 与 32 位 `pairs(for:)` 小米重载一致）。
  - **逐机型直读键事实（与 `RemoteRegistry.swift:358-428` 对齐）**：
    - 小米 `rc003`/`rc001`/`generic`：1 个直读键 `back`（`0x07:0xF1`，实机确认 macOS 原生忽略、`hidutil` 不认）；
    - `g9n9n`：**4** 个逻辑直读键：`back`（`0x0C:0x0224`, `0x07:0xF1`）、`youtube`（`0x0C:0x0077`, `0x0C:0x0196`）、`netflix`（`0x0C:0x0078`, `0x0C:0x0197`）、`inputSource`（`0x0C:0x0189`, `0x0C:0x009C`）；
    - `gy3le`：**4** 个逻辑直读键：`back`（`0x0C:0x0224`, `0x07:0xF1`）、`youtube`（`0x0C:0x0077`, `0x0C:0x0196`）、`netflix`（`0x0C:0x0078`, `0x0C:0x0197`）、`star`（`0x0C:0x022A`）。

| 形态 | 小米 `hidutil` 写入 | Google `hidutil` 写入 | `IOHIDOnlyFilter.allowedKeys` | `VoiceBridgeApp` 语音全链路门控 |
|---|---|---|---|---|
| `.relay` | 11 中转键 → F13–F20/Keypad + 语音 F5 → F21 | 11 中转键 → F13–F20/Keypad + 语音 → F21 | `iohidDirectKeys`（小米 1 键 / Google 各 4 键） | 正常放行（未暂停时） |
| `.secureInputBase` | `home/menu/tv/power` + 语音 F5 → F21；方向/OK/音量± 原生 | `home/playPause/power` + 语音 → F21；方向/OK/音量±/静音 原生 | `[]`（应用丢弃全部直读键，不转发执行） | **全链路阻断**（新 ATVV、在途 `pendingHoldGate`、短按与主线程异步提交前复检）；仅保留已在途录音松手停麦 |
| `.secureInputPaused` | 全部 11 中转键 + 语音 F5 → F21（最高优先） | 全部 11 中转键 + 语音 → F21（最高优先） | `[]` | **全链路阻断**；仅保留已在途录音松手停麦 |
| `.secureInputPassthrough` | 仅语音 F5 → F21，其余原生透传 | 仅语音 (`0x0C:0x0221`, `0x07:0x3E`) → F21，其余原生透传 | `[]` | 正常放行（关闭安全输入保护） |

- **语音全链路门控生命周期（独立于 `hidutil.install()` 成功与否）**：
  - `VoiceBridgeApp` 在 `sessionQueue` 内维护 `_secureInputBlocked: Bool`，由 `TapEngine` 检测到 `secureInput && takeoverEnabled` 变化时**立刻同步**（不等待 `hidutil.install()` 或 UI 提示回调）。
  - 置为 `true`（或 `_suspended = true`）时在 `sessionQueue` 内立刻中止尚未正式激活的 `pendingHoldGate`（清预卷帧、作废令牌、释放继承还麦并按需通知 `onRequestStopATVV`）。
  - `shouldAcceptATVVSession`、`atvvVoiceStarted()`、`completeHoldGateIfStillPending(token:)`、`handlePhysicalVoiceKey` 短按分支均校验 `!_suspended && !_secureInputBlocked && !_keyLearnActive`；`onVoiceShortTapAction` 在 `DispatchQueue.main.async` 实际调 `runner.run(action)` 前再次复检 `voiceApp.isActionExecutionBlocked == false`。
- **统一安装提交协议与提示同步**：
  - 沿用 `TapEngine` 250ms 轮询 × 连续 2 次命中进入防抖（进入存在约 250–500ms 检测窗口，退出 0ms + 前台/焦点切换即时复检）。
  - 确认进入 `.secureInputBase` 时同步退出非基础态（`lockedLayer = 0`、`momentaryLayer = nil`、关闭活动浮层与 `MouseMode`）。
  - `TapEngine` 分离 `targetMode`、`installedMode` 与 `publishedSecureTip`：所有安装入口（`applySecureInput`、`setSecureInputTakeoverEnabled`、`setSuspended`、`reinstallMapping`、`switchRemoteDevice`、`start`）统一经 `commitInstallOutcomeAndPublishLocked(installedOK:attemptedMode:)` 提交——若 `attemptedMode != targetMode` 丢弃过期结果不覆写新形态；安装成功置 `installedMode = attemptedMode`、上报 `onMappingState?(true)` 并按 `desiredTip = (attemptedMode == .secureInputBase)` 差量广播 `onSecureInputChanged?(desiredTip)`（从而在首次失败后由 `HealthMonitor` 重装成功时自动补发提示）；安装失败置 `installedMode = nil`、上报 `onMappingState?(false)` 且若 `publishedSecureTip == true` 则撤回提示为 `false`。
- **屏底非抢焦可用键浮层与文案**：
  - `HintBarCatalog.visible(overlayActive:layer:secureInput:)` 改为 `overlayActive || layer != 0 || secureInput`，遵守 `model.showHintBar` 且 `showHintBar` 开关变动即时触发 `overlayCenter.refreshIdleHintBar()`。
  - `SecureInputTips.hintBarItems` 仅展示真实可用的内核原生键（零 Emoji、零虚构 IOHID 宏/返回删除）：
    - 小米/通用：`[↑↓←→] 移动光标` · `[OK] 确认` · `[+ -] 调音量` · `安全输入中 · 其他键已暂停`
    - Google：`[↑↓←→] 移动光标` · `[OK] 确认` · `[+ - 静音] 音量/静音` · `安全输入中 · 其他键已暂停`
  - 同步更新 `GeneralPage`、`StatusIssue` 与 `CLAUDE.md` 安全输入文案。

### 5. 菜单栏气泡与屏底 HintBar 4 态渲染与重入安全协议（代理工程裁决）
- **4 态生命周期**：`FloatingBadgeController` 与 `OverlayCenter` 提示条均维护 `hidden` / `showing` / `visible` / `hiding` + 单调 `animationGeneration: UInt64`。
- **严格操作顺序（先去重 → 再脱离活动动画测宽校验 → 最后改代际与提交帧）**：
  1. `FloatingBadgeContentView`（及 `HintBarContentView`）改为常驻值类型视图，彻底删除 `if state.isVisible`、SwiftUI 内部 `.transition`/`.animation` 与 `SpeechBubbleShape.animatableData`。
  2. **无操作去重最先执行**：在 `show()` 入口、**递增 `animationGeneration` 之前**，若 `(visibilityPhase == .visible || visibilityPhase == .showing) && lastRenderSnapshot == snapshot`，直接返回（绝不使正在进行的 `.showing` 完成回调失效）。
  3. **脱离活动动画的同步测宽与有效尺寸校验**：使用独立离屏测量视图（不干扰当前 `.hiding` 面板及旧代际）同步完成尺寸测量并校验有效尺寸（宽 `> insets.leading + insets.trailing` 且高 `> insets.top + insets.bottom`）；若尺寸退化为 0，直接放弃本次展示且**不递增 `animationGeneration`**（确保任何在途 `.hiding` 完成回调仍正常执行 `orderOut(nil)` 并迁回 `.hidden`）。
  4. **最终帧提交与状态迁移**：尺寸有效后，经 `bubbleLayout` 计算 `windowFrame` 与可行范围内 `tailCenterX`（常规对齐图标中心，靠屏幕左右边缘按圆角+尖角边距夹紧至 `[cornerRadius + tailWidth/2 + 4, bubbleWidth - (cornerRadius + tailWidth/2 + 4)]`），同步更新 `host.rootView` 并 `layoutSubtreeIfNeeded()`，在 `CATransaction(disableActions: true)` 内 `panel.setFrame(layout.windowFrame, display: true)` 并记录 `lastRenderSnapshot = snapshot`：
     - `.hidden` → 递增 `animationGeneration = gen`，置 `alphaValue = 0`、`orderFrontRegardless()`、置 `.showing`，`NSAnimationContext`（普通 `0.16s easeOut` / 降低动态效果 `0.08s`）动画 `alphaValue -> 1.0`，完成回调验 `animationGeneration == gen` 后置 `.visible`。
     - `.hiding` → 递增 `animationGeneration = gen`（作废旧隐藏回调防误 `orderOut`），置 `.showing`，动画 `alphaValue -> 1.0`，新完成回调验代际后置 `.visible`。
     - `.showing`（不同快照）→ 递增 `animationGeneration = gen`，保持 `.showing`，以新完成回调承接 `alphaValue -> 1.0` 至 `.visible`（绝不永久卡在 `.showing`）。
     - `.visible`（不同快照）→ 在 `CATransaction(disableActions: true)` 内原子更新帧与内容，保持 `.visible` 与 `alphaValue == 1.0`。
  5. `hide()` 仅在 `.visible`/`.showing` 生效：递增 `animationGeneration = gen`、清 `lastRenderSnapshot`、置 `.hiding`，`NSAnimationContext`（普通 `0.18s easeIn` / 降低动态效果 `0.08s`）动画 `alphaValue -> 0.0`，完成回调验 `animationGeneration == gen` 后 `orderOut(nil)` 并置 `.hidden`。
- **面板抑制与 `flashUntil` 协同**：`flash()` 在 `suppressedByPanel == true` 时不写入过期 `flashUntil`（或清理现有 `flashUntil`），避免关闭状态面板后阻断 `refresh()`。

### 6. 复合宿主场景输入切换分离、首轮定型状态机与轮询容错（用户追加需求 + 代理工程裁决）
- **引擎输入归属切换与 UI 通知分离（消除 250ms 等待期旧 App 宏误触）**：
  - 切入普通桌面 App（`!SceneMatcher.needsAsyncProbe(bundleID:)`）：`0ms` 同步切换引擎、定型 `.settled` 并发布 `onActiveSceneChanged`。
  - 切入复合宿主（终端 / 浏览器 / WebApp）：递增 `activationGeneration = gen`，清 `lastSnapshot = nil`、`consecutiveProbeFailures = 0`，置 `probePhase = .awaitingFirstProbe(host:)`：
    1. **`0ms` 立刻切换引擎输入归属**：按 `host` 解析新宿主 profile 并同步调 `engine.setActiveProfile(...)`（立刻作废旧 App 在途 hold/double 定时器，等待期内按键走新宿主路由绝不执行旧 App 宏；`TapEngine.nativeHeld` 保持配对不变）；
    2. **延迟 UI 场景与气泡广播**：等待期不触发 `onActiveSceneChanged`；派发首轮异步探测到 `probeQueue`，并在**独立非阻塞 `fallbackQueue`** 调度 `250ms` 兜底任务。
- **首轮定型原子状态机（`sceneLock` 内维护）**：
  - `enum ActivationProbePhase { case settled, awaitingFirstProbe(host: SceneProbeSnapshot), fallbackApplied(host: SceneProbeSnapshot) }` + `lastSnapshotGeneration: UInt64` + `consecutiveProbeFailures: Int` + `sawClaudeProcessInHost: Set<String>`（按宿主 Bundle ID 保留，跨切窗不丢失）。
  - 首轮探测在 `250ms` 内返回（`.awaitingFirstProbe` 且代际匹配）：无论命中子场景、仅命中宿主或首轮失败，一律迁至 `.settled`，同步更新 `engine.setActiveProfile`、`lastSnapshot`（若首轮失败则存干净宿主快照并记 `consecutiveProbeFailures = 1`）并发布 `onActiveSceneChanged` 1 次（若与已发布 UI 场景相同如从设置窗切回，则 0 次气泡）；随后到期的 `250ms` 兜底见到 `.settled` 静默丢弃。
  - 若 `250ms` 兜底先触发（`.awaitingFirstProbe` 且代际匹配）：迁至 `.fallbackApplied(host:)`，以 `host` 存入 `lastSnapshot` 并发布 `host` 场景通知；此后同代际首轮探测迟到返回时，**无论命中子场景、仅命中宿主还是探测失败，一律迁至 `.settled`**，更新 `lastSnapshot` 与引擎 profile，仅当解析出的场景与已发布场景不同才触发 `onActiveSceneChanged`。
  - 等待期内收到 `noteAgentHookEvent`：读取 `host.bundleID`（绝不读旧 App 快照）校验是否为终端并记录 `recentClaudeHookAt`/`recentClaudeHookBundleID`，不提前发布 `host`。
  - 等待期内收到 `updateConfig`：刷新 `engine.setConfig` 与 `configuredProfileIDs` 并同步刷新等待期引擎宿主路由，不重放旧快照、不提前发气泡。
- **探测结果四态区分、非探测重算隔离与跨切窗 Claude 退出清理**：
  - `SceneProbeSnapshot`：`terminalProcesses: [TerminalProcessInfo]?`（`nil` = `ps` 失败或非终端，`[]` = `ps` 成功且 0 匹配进程，`[...]` = 查得进程；测试便捷初始化默认 `[]`）与 `windowTitleProbeSucceeded: Bool`（默认 `true`；AX 失败/超时/无权限返回 `false`）。
  - **新鲜探测与重算严格分离**：仅 `scheduleAsyncProbe` / `startLivePolling` 产出的新鲜探测（`isFreshProbe == true`）可更新 `consecutiveProbeFailures` 与 `sawClaudeProcessInHost`；`updateConfig` 与 `noteAgentHookEvent` 仅重算已存 `lastSnapshot`，绝不增加失败计数。
  - **轮询探测失败处理（`.settled`）**：同宿主下终端 `terminalProcesses == nil` 或浏览器 `!windowTitleProbeSucceeded` 时，`consecutiveProbeFailures += 1`；`< 3` 次跳过覆写防抖动；`>= 3` 次回退宿主并将 `lastSnapshot` **覆写为干净的宿主快照**（`windowTitle: nil, terminalProcesses: [], windowTitleProbeSucceeded: true`）同时清理该宿主旧 Hook，使此后立刻保存配置或重算绝不重新切回过期子场景；待后续新鲜探测成功时重置 `consecutiveProbeFailures = 0` 并正常恢复子场景。
  - **跨切窗 Claude 退出清理**：新鲜终端 `ps` 探测成功（`terminalProcesses != nil`，含 `[]` 与 `[-zsh]`）时，若含前台 `claude` 则 `sawClaudeProcessInHost.insert(bid)`；若不含前台 `claude` 且 `sawClaudeProcessInHost.contains(bid)`（即便此前曾切到其他 App 再返回），立刻 `sawClaudeProcessInHost.remove(bid)` 并清零该宿主 `recentClaudeHookAt` / `recentClaudeHookBundleID`（同时保持从未在 `ps` 见过 `claude` 进程时的远程/包装器 Hook 兜底不受影响）。

### 7. 界面原型豁免与现行 Active Spec / `DESIGN.md` / 自测对照
- **界面原型豁免**：本次界面变更均为既有 `v1-design-v16` / `DESIGN.md` 组件上的局部收口与动画修复，无新增页面或布局重设计，按 `visual-preview` 契约跳过 HTML 原型，实施后通过 `--self-test`、`--snapshot` 与实机验证。
- **现行 Active Spec 与 `DESIGN.md` 局部修订范围**（实施计划首步同步修订以下条目，保留 `.spec-dev/2026-12-08-04-v1-ui-redesign-and-readme/spec/v1-ui-redesign-and-readme-design.md` 其余全部现行契约与 `covers`）：

| 原文档位置 | 变更类型 | 本次修订内容 |
|---|---|---|
| Active Spec 两行场景卡、零跳动检查器与折叠区（`4 槽` / `3 舞台标签` / `OK 手势`） | REMOVED + MODIFIED | 收口为固定 3 槽 + 2 舞台标签 + 折叠区「更多触发（双击 / 导航层）」；新增 `[继承]` 显式禁用（`Action.none`）与快捷改全局 |
| Active Spec Secure Input 状态机（`.secureInputCaptured`） | MODIFIED | 移除 `.secureInputCaptured`；`Vol±` 归回原生；`IOHIDOnlyFilter` 安全输入放行集为空且语音全链路门控 |
| Active Spec 控制模式 `HintBar` 与 `DESIGN.md:329`（底部移入动效 + 空闲安全输入隐藏） | MODIFIED | `HintBar` 与菜单栏气泡统一采用常驻同步测宽 + 整窗级同步淡出；安全输入保护态展示屏底可用键浮层 |

- **自测替换与回归保留完整边界**：
  - **需替换的旧断言**：
    1. `MappingEngine` 场景 B/C/D/E/E2/G 与 `tapRouteSelfCheck` 1–4/6–7（原方向键全原生与 OK 组合断言）；
    2. `MappingEngine.swift:1323-1339` reset 测试（移除 `tapRoute.okDown`，改用合法瞬时层 `3` `[3, 0]`，保留定时器作废、孤儿松手与层回落断言）；
    3. `SelfTest.swift:1224-1238` Google 迁移测试（改为断言 `inputSource`/`star`/`youtube` 的 `layers["1"]` 已清理，保留其余扩展键绑定）；
    4. `SlotResolver.swift:118-160` 与 `SelfTest.swift:1723-1758` 槽位合并/移除测试（移除 `gesture` 与层 1，改用层 2/3 验证 `force` 与逐槽继承）；
    5. `SelfTest` 中 `.secureInputCaptured`、基础态全目标 F21、Google 音量在安全输入被改映、安全输入空闲态 `HintBarCatalog.visible == false`、固定 4 槽与 3 舞台标签、v13 `ok.gesture` 迁移断言。
  - **必须保留的核心回归断言**：系统功能菜单高危项 3.0s 按住 OK 确认、层 2/3 进入与 20s 空闲回落、基础态方向/返回短按与返回长按保护、`.secureInputPaused` 最高优先全静默、`oursSrcs` 第三方映射保留与恢复、普通桌面 App 同步切换、无 `ps` 见 `claude` 进程时的 Hook 兜底、`StandaloneProfileEditorSheet` 不污染主映射页状态、`bubbleLayout` 右边缘夹紧与全仓零 Emoji。

## REMOVED Requirements

### Requirement: 按住 OK 组合键与层 1 快捷控制入口
> 移除原因：实机小米蓝牙遥控器 2 Pro（FW 2671）固件物理单键上报限制，经用户明确决定彻底移除 OK 组合键及层 1 入口、提示浮层、预设、历史 `gesture` 字段与关联 Markdown spec/plan/文档条目（保留系统功能菜单高危项「按住 OK 3 秒确认」及层 2/3 功能模式）。

## MODIFIED Requirements

### Requirement: 单键检查器主槽位与生效场景继承槽位编辑（固定 4 槽精简为 3 槽，按回退语义显式禁用与快捷改全局）
单键检查器主区 SHALL 恒定展示 3 个主槽位（`日常直按`、`长按动作`、`TV 专属模式`）与固定 `60px` 上下文说明槽，切键垂直位移为 `0.0px`；在非全局场景下选「无」SHALL 依据 `SlotResolver.hasEffectiveFallbackWhenUnset` 决定写入 `Action.none`（存在有效同槽继承或层回退/非全局 OK 回退时）或 `nil`（无有效回退时清理不残留），并支持一键恢复继承；`[继承]` 槽位行尾 SHALL 提供快捷改全局入口，独立弹窗切至全局时整窗统一绑定局部 `activeEditingProfileID` 且不污染主映射页。

#### Scenario: 主检查器固定 3 槽且切键零垂直跳动
- **GIVEN** `KeyInspectorView` 折叠区收起，在任意场景依次选中 `.up`、`.ok`、`.home`
- **WHEN** 渲染主槽位卡片、行尾对称 `22×22` 按钮与 `60px` 上下文说明槽
- **THEN** 主区仅展示 `日常直按`、`长按动作`、`TV 专属模式` 3 槽，不再出现 `按住 OK 组合` 或 OK 占位行，切键垂直位移为 `0.0px`

#### Scenario: 生效场景对继承槽位与隐式回退槽位选「无」端到端禁用并可恢复继承
- **GIVEN** `global` 配置 `volUp.hold = macro("since1996")`、`tv.tap = .layerToggle(2)`、`tv.layers["2"] = nil`、`ok.tap = nil`，当前检视 `scene:agy_cli`
- **WHEN** 通过检查器分别将 `volUp.hold`、`tv.layers["2"]` 与 `ok.tap` 选为「无」并验证配置与引擎执行，随后点击「恢复继承」
- **THEN** 三者均经 `hasEffectiveFallbackWhenUnset == true` 写入 `Action.none`、`overrideKeyCount` 计入对应键、引擎分别在对应槽位执行无动作（`tv` 在层 2 不再回退 `.layerToggle(2)`、`ok` 在层 0 不发 Return、`BaseTapNote` 对拍通过）；点「恢复继承」后移除覆盖、计数减少并恢复原回退行为

#### Scenario: 生效场景清除无有效回退的专属覆盖不残留 Action.none
- **GIVEN** `global` 未配置 `menu.double`，当前场景 `scene:agy_cli` 专属配置了 `menu.double = focusInput`
- **WHEN** 用户在 `scene:agy_cli` 下将 `menu.double` 选为「无」
- **THEN** `hasEffectiveFallbackWhenUnset == false`，直接移除 `scene:agy_cli["menu"].double`（置 `nil`），键记录变空时自动移除且不残留 `Action.none`

#### Scenario: 主映射页与独立弹窗点击继承槽位快捷改全局且弹窗整窗一致不污染主视图
- **GIVEN** 案例 A：主映射页处于 `.activeScene`（`scene:agy_cli`）且选中 `.power`；案例 B：非生效场景 `com.spotify.client` 在 `StandaloneProfileEditorSheet` 中打开，主映射页停在 `scene:agy_cli` 且选中 `.ok`
- **WHEN** 分别点击 `[继承]` 槽位行尾的快捷改全局按钮，并在案例 B 全局视图校验标题/Logo/宽窄舞台/键矩阵/检查器/重置按钮目标后点「返回 Spotify」
- **THEN** 案例 A 主映射页切至 `mappingViewScope = .global` 且 `selectedKey` 保持 `.power`；案例 B 整窗统一指向 `"global"` 且重置按钮针对全局生效，返回后恢复 `"com.spotify.client"` 并保留弹窗内 `selectedKey`，全程主映射页 `mappingViewScope`、`.ok` 与 `activeScene` 均不受影响

### Requirement: 遥控器舞台标签与 HUD/详情对显式禁用槽位的过滤与统一退出提示（2 标签舞台 + 过滤 Action.none + 单一退出提示源）
遥控器 3D/2D 舞台顶栏 SHALL 仅展示 `日常直按` 与 `TV 专属模式` 2 项层标签，`ActionPicker` 功能模式菜单仅提供层 2 与层 3；控制模式 HUD、屏底提示条、舞台标注与映射详情表 SHALL 过滤 `Action.none`，详情表来源标签按实际显示的层槽位计算；`controlModeRows`、顶部控制模式 HUD 与层 2 屏底提示条 SHALL 共同复用 `ControlModeExitHint.resolve` 生成一致的退出提示。

#### Scenario: 舞台顶栏仅两项标签且 ActionPicker 仅含层 2 与层 3
- **GIVEN** 检查 `AnnotationLayer.stageCases` 与 `ActionPicker` 的功能模式子菜单
- **WHEN** 渲染宽/窄窗与独立弹窗舞台及动作选择器
- **THEN** 舞台顶栏仅含 `日常直按`、`TV 专属模式`；`ActionPicker` 仅列出 `App 控制模式`（2）与 `App 导航模式`（3），不含层 1

#### Scenario: 层 2 禁用槽位过滤、详情来源计算与三处统一退出提示（含瞬时层 2）
- **GIVEN** 案例 A：`global` 配有 `home.layers["2"] = ^C`、`home.layers["3"] = 切右桌面`、`tv.tap = .layerToggle(2)`；当前场景设 `home.layers["2"] = Action.none`、`tv.layers["2"] = Action.none`（或改绑其他动作）；案例 B：通过 `.layerMomentary(2)` 瞬时进入层 2（持有键 `.power`）
- **WHEN** 分别生成 `controlModeRows`、顶部 HUD 退出文案、`HintBarCatalog.hints(forLayer: 2, ...)` 与 `MappingDetailView` 的 `home` 更多列及 `SourceTag`
- **THEN** 案例 A 三处均不含 `home` 且退出提示完全一致改为逃生键长按退出，`MappingDetailView` 的 `home` 仅展示层 3 且来源标为 `[继承]`；案例 B 三处退出提示一致展示「松开电源键退出」

### Requirement: 基础态方向键的长按/双击触发与在途按压保护（`effectiveAction` 判空 + 仅双击长按连发 + 切场景/切层无错发无卡键）
系统 SHALL 保留基础态（layer 0）方向键短按的原生光标保护，并统一经 `effectiveAction(_:)` 区分 `nil`、`Action.none` 与有效动作；仅当某方向键无有效 `hold` 且无有效 `double`（或 `doubleMs == 0`）时才纳入 `nativeDirections` 走原生改写放行，否则 SHALL 由引擎处理短按、长按与双击（含宏）；仅绑有效 `double` 而无有效 `hold` 时持续按住 SHALL 以 `75ms` 周期连发原生方向键；切场景、切层或热更新配置时 SHALL 取消受影响的引擎在途定时并保持 `nativeHeld` 配对零卡键。

#### Scenario: `effectiveAction` 正确处理 nil / Action.none / 真实动作并维持无绑定方向键原生直通
- **GIVEN** `.left` 为 `hold = nil, double = nil`，`.right` 继承全局 `hold = macro("x")` 并在当前场景设 `hold = Action.none`，`.up` 绑定 `hold = macro("hello")`
- **WHEN** 计算 `TapRoute.nativeDirections` 与 `directionVerdict`
- **THEN** `.left` 与 `.right` 均判定为无有效长按/双击并留在 `nativeDirections`（按下与重复返回 `.rewrite`）；`.up` 不在 `nativeDirections`（按下返回 `.engine`、重复返回 `.drop`）

#### Scenario: 方向键绑定长按宏与仅绑定双击宏时的短按/长按/双击完整语义
- **GIVEN** 案例 A：`.up` 配置 `hold = macro("hello")` 无 `double`；案例 B：`.down` 配置 `double = macro("world")` 且 `hold = nil`（以及 `hold = Action.none`），`doubleMs = 250`
- **WHEN** 案例 A 短按与按住超 `holdMs`（含 autorepeat）；案例 B 连按两次、单击超时、持续按住超 `holdMs + 150ms` 后松开，以及 `doubleMs` 置 `0`
- **THEN** 案例 A 短按零延迟发 `up_arrow`，长按仅触发 1 次 `macro("hello")`；案例 B 连按触发 `macro("world")`，单击超时发 `down_arrow`，两种无有效长按情况下持续按住均自 `holdMs` 起每 `75ms` 连发 `down_arrow` 且松开不进双击等待，`doubleMs = 0` 后 `.down` 回到 `nativeDirections`

#### Scenario: 动态切场景与切层取消引擎在途状态且不破坏原生按压配对
- **GIVEN** 案例 A：场景 A 按住绑有宏 A 的 `.up` 未满 `holdMs` 时切至场景 B（`.up.hold = macro("B")`）；案例 B：单击绑有双击宏的 `.down` 进入 `waitingDouble` 后切入层 2；案例 C：原生直通的 `.left` 处于 `nativeHeld` 按住期间切入层 2
- **WHEN** 案例 A 推进时间越过 `holdMs` 并松开；案例 B 推进时间越过 `doubleMs`；案例 C 收到 `.left` 重复与松开事件
- **THEN** 案例 A 不触发宏 B 且松开不补发新场景动作；案例 B 取消双击等待不触发层 2 动作；案例 C `.left` 仍按 `nativeHeld` 送出原生 `keyUp` 零卡键

### Requirement: 安全输入模式（Secure Input）防误触收口、语音全链路门控与统一安装提交（恢复音量原生、全链路阻断语音绕过、统一安装提交与屏底可用键浮层）
系统 SHALL 移除 `.secureInputCaptured` 与经 IOHID 触发宏宣称，将 `Vol±` 归入 `nativeInSecureInput`（保持所有写入源键严格为 `.relay` `oursSrcs` 子集）；检测到 Secure Input 保护态时 SHALL 立刻在 `VoiceBridgeApp` 全链路阻断新 ATVV、在途 `pendingHoldGate` 预卷与语音短按动作（含主线程异步执行前复检，保留已在途录音松手停麦），同步退出锁定层/浮层/鼠标模式、置空 `IOHIDOnlyFilter.allowedKeys`，并经统一安装提交协议在映射安装成功后展示仅含真实可用原生键的屏底非抢焦浮层（遵守并即时响应 `showHintBar`）；关闭保护切至 `.secureInputPassthrough`；暂停态（`.secureInputPaused`）SHALL 始终最高优先全静默并阻断语音全链路。

#### Scenario: 安全输入保护与暂停下映射所有权完整且语音预卷/短按/ATVV 全链路零绕过
- **GIVEN** 语音键配置短按宏 `macro("hi")` 与长按语音，测试小米 RC003 与 Google G9N9N/GY3LE（各 4 个逻辑直读键）
- **WHEN** 案例 A：未激活保护时按下语音键进入 `pendingHoldGate` 预卷，在满 `holdMs` 前切入 Secure Input 保护态并推进时间越过 `holdMs`；案例 B：语音短按动作已入主线程队列后、执行前切入保护态或暂停态；案例 C：已在途正式录音期间进入保护态随后松手；案例 D：校验 `mappingSatisfied` / `oursSrcs` / `cleanupResidual`
- **THEN** 案例 A 预卷立即中止、长按到期绝不切麦或触发语音工具；案例 B 主线程执行前复检拦截、不执行 `macro("hi")`；案例 C 松手仍正常收尾停麦不卡麦；案例 D 方向/OK/音量±（及 Google 静音）原生、其余中转与语音键映 `F21`、源键全属 `oursSrcs`、`allowedKeys == []` 且退出零残留

#### Scenario: 安全输入退出非基础态、展示屏底真实可用键浮层并在重装恢复后自动补发提示
- **GIVEN** 案例 A：遥控在层 2 且 `showHintBar == true` 进入 `.secureInputBase`，运行中在通用页开关 `showHintBar`；案例 B：首次切入 `.secureInputBase` 时 `KeyRemapper.install()` 失败，随后健康检查触发 `reinstallMapping` 成功（以及期间发生过热切偏好使旧安装结果过期）
- **WHEN** 观察锁定层、屏底浮层、`publishedSecureTip` 与健康状态
- **THEN** 案例 A 自动退出层 2，屏底展示真实可用原生键（小米：方向/OK/音量±；Google：含静音）及「安全输入中 · 其他键已暂停」（零 Emoji、不含「返回删除」或「IOHID 宏」），开关 `showHintBar` 即时显隐；案例 B 首次失败上报 `mappingInstalled = false` 且不误发 `publishedSecureTip = true`（但语音门控已生效），重装成功后自动补发 `onSecureInputChanged(true)` 展示浮层，过期安装结果绝不覆写新目标形态

#### Scenario: 关闭保护与暂停态优先级符合防泄漏铁律
- **GIVEN** `secureInputTakeoverEnabled == false`
- **WHEN** 案例 A：未暂停进入 Secure Input；案例 B：已暂停进入 Secure Input
- **THEN** 案例 A 进入 `.secureInputPassthrough`（仅语音静默至 `F21`、`allowedKeys == []`、抑制屏底与菜单栏安全输入提示）；案例 B 仍最高优先进入 `.secureInputPaused`（全部 `relayTable + silentUsages` 键映 `F21`、`allowedKeys == []` 且语音全链路阻断）

### Requirement: 菜单栏气泡与屏底 HintBar 精准首帧定位与同步整体退场（先去重再离屏测宽校验 + 4 态机整窗级淡出）
菜单栏对话气泡与屏底 `HintBar` SHALL 使用常驻值类型内容视图，在 `show()` 入口先完成无操作去重，再经独立离屏测宽验证有效非零尺寸，确认有效后再递增代际并通过 `CATransaction` 禁用隐式动画提交最终窗口帧与可行范围内尖角位置，以整窗级 `NSAnimationContext` 动画 `panel.animator().alphaValue` 实现文字、图标、液态玻璃背景与描边完全同步淡入淡出。

#### Scenario: 菜单栏气泡冷启动、切文案与右边缘夹紧首帧精准定位
- **GIVEN** 菜单栏气泡初始为 `.hidden`，依次在居中位置弹出 `"Antigravity CLI 布局"`、切至 `"安全输入"`，以及在屏宽 `1440pt` 右边缘（图标 `midX = 1422`）弹出 `180pt` 宽气泡
- **WHEN** 执行 `show()`（含真实 `NSHostingView` 离屏测宽与 `bubbleLayout` 校验）
- **THEN** 每次显示前均完成有效非零测宽与最终 `panel.setFrame` 原子提交（无 `64×30` 错位帧与尖角漂移）；居中位置尖角对齐图标中心，右边缘场景按圆角与边距规则夹紧至最近可行位置

#### Scenario: 气泡与 HintBar 同步退场及 4 态重入边界安全（同快照、不同快照、无效测宽、面板抑制）
- **GIVEN** 菜单栏气泡或屏底 `HintBar` 处于 `.visible` 或 `.showing` 或 `.hiding`
- **WHEN** 案例 A：`.visible` 时 `hide()`（含 `reduceMotion == false/true`）；案例 B：`.showing` 未完成时再次收到相同快照 `show()`，随后初始动画完成；案例 C：`.showing` 未完成时收到不同快照 `show()`；案例 D：`.hiding` 期间先收到相同快照 `show()`（有效尺寸），另测 `.hiding` 期间收到退化零尺寸 `show()`；案例 E：面板打开抑制期间触发 `flash()` 后关闭面板
- **THEN** 案例 A 整窗 `alphaValue` 同步淡出至 `0` 后 `orderOut(nil)` 置 `.hidden`；案例 B 去重先于代际递增，原完成回调正常将状态迁至 `.visible`；案例 C 新完成回调承接并迁至 `.visible`；案例 D 有效同快照重入取消旧隐藏回调并恢复 `alphaValue == 1.0`，而退化零尺寸不递增代际，原隐藏回调仍正常 `orderOut(nil)` 置 `.hidden`；案例 E 被抑制 `flash()` 不遗留过期 `flashUntil` 阻断后续 `refresh()`

### Requirement: 复合宿主场景输入切换分离、首轮定型状态机与轮询容错（0ms 引擎切归属 + 独立 250ms 兜底 + 终态收口 + 跨切窗 Hook 清理）
切入支持复合子场景的宿主应用（终端 / 浏览器 / WebApp）时，系统 SHALL 在 `0ms` 立刻取消旧 App 引擎在途动作并切换引擎至新宿主路由，同时通过单次激活定型状态机延迟 UI 场景与气泡广播至首轮异步探测（`< 250ms`）一次定型，并在独立非阻塞 `fallbackQueue` 上提供 `250ms` 兜底（迟到首轮结果无论命中子场景、宿主或失败一律迁至 `.settled`）；等待期内 Hook 与配置热更新 MUST 不复用旧快照；仅新鲜探测更新连续失败计数，1–2 次失败防抖，第 3 次连续失败覆写为干净宿主快照回退；按宿主记录 `sawClaudeProcessInHost` 清理跨切窗已退出 Claude Hook；普通桌面应用维持零延迟同步切换。

#### Scenario: 切入运行 agy 的 cmux 或 YouTube Music 的 Chrome 仅发一次气泡且等待期绝不触发旧 App 宏
- **GIVEN** 案例 A：在 Ghostty 按住绑有宏 A 的方向键（`250ms / 300ms`）且另有一键处于 `waitingDouble`，切入运行 `agy` 的 `cmux`；在 `20ms` 新按一键、`50ms` 旧定时器原定到期、`80ms` 首轮探测返回 `agy`；随后从设置窗切回同一 `cmux`；案例 B：切入播放 YouTube Music 的 Chrome，`80ms` 返回标题
- **WHEN** 推进事件时间轴
- **THEN** 案例 A `0ms` 即取消 Ghostty 在途 hold/double 定时器且 `20ms` 新按键走 `cmux` 路由（绝不触发宏 A），`80ms` 仅发布 1 次 `scene:agy_cli` 气泡，`250ms` 兜底见 `.settled` 丢弃，从设置窗切回触发 0 次多余气泡；案例 B 仅触发 1 次 `scene:yt_music`

#### Scenario: 250ms 兜底、迟到结果（子场景/普通宿主/失败）统一落 `.settled` 及等待期 Hook/配置无竞态
- **GIVEN** 案例 A：切入 `cmux` 首轮探测 `300ms` 返回 `agy`；案例 B：切入 Chrome（或 WebApp）`250ms` 兜底后 `300ms` 返回普通网页标题（或探测失败）；案例 C：切入 `cmux` `100ms` 快切至 `Lark`；案例 D：从 Ghostty 切至 `cmux` `100ms` 分别收到 Claude Hook 与 `updateConfig`
- **WHEN** 推进时间轴与事件序列
- **THEN** 案例 A `250ms` 先发布 `cmux`，`300ms` 迁至 `.settled` 并升级 `scene:agy_cli`；案例 B `300ms` 同样迁至 `.settled` 更新 `lastSnapshot` 且因场景未变不重复弹气泡；案例 C 旧探测与旧兜底均因代际过期丢弃；案例 D Hook 绑定到 `cmux` 不抢发宿主场景，`updateConfig` 刷新配置集合且不重放旧 Ghostty 快照

#### Scenario: 轮询连续 3 次失败以干净宿主快照回退（保存配置不回弹）与跨切窗 Claude 退出清理
- **GIVEN** 案例 A：处于 `Chrome + YouTube Music`（或 `cmux + agy`）稳定态，连续收到 3 次新鲜探测失败（`windowTitleProbeSucceeded == false` 或 `terminalProcesses == nil`），随后立刻调用 `updateConfig` 与一次 Hook 重算，最后收到第 4 次新鲜探测成功恢复；案例 B：`cmux + claude` 活跃并记录 Hook → 切至 Chrome → 后台 Claude 退出 → 切回 `cmux` 且首轮 `ps` 成功返回明确空数组 `[]`
- **WHEN** 逐次驱动快照与事件
- **THEN** 案例 A 第 1–2 次失败保留子场景，第 3 次失败回退宿主并将 `lastSnapshot` 覆写为干净宿主快照；紧随的 `updateConfig` 与非新鲜重算不增加失败计数也不回弹至过期子场景；第 4 次成功恢复子场景并清零失败计数；案例 B 凭 `sawClaudeProcessInHost` 命中 `cmux` 立即清零过期 Claude Hook 并准确停在 `cmux`

## ADDED Requirements

### Requirement: 配置前向迁移（v14→v15）彻底清理层 1 数据、引用与空字典键
系统 SHALL 在 `MappingConfig.currentVersion` 升至 `15` 时通过 `migrateConfigIfNeeded(_:)` 幂等执行 v14→v15 前向迁移：移除所有 profile 的 `layers["1"]`、所有位置（含宏步骤）的 `.layerMomentary(1)`/`.layerToggle(1)` 引用，先将空 `layers` 字典归一化为 `nil` 再清除所有变空键记录（含仅含 `layers["1"]`、原本为 `layers: {}`、递归清理后变空及仅含旧 `gesture` 解码变空的键），保留空 profile 字典并无损保留其余非层 1 用户自定义绑定；同时引擎运行时 SHALL 拒绝激活非 `2`/`3` 层。

#### Scenario: 加载含 layers["1"]、空 layers 字典、层 1 动作引用与历史 gesture 的旧配置幂等迁移至 v15
- **GIVEN** 一份 `version: 14` 配置，包含：① 仅含 `layers["1"]` 的 `home` 键；② 原本含 `layers: {}` 的 `left` 键；③ 仅含 `layers["2"] = .layerToggle(1)` 的 `right` 键；④ 仅含旧 `gesture` 的 `ok` 覆盖键；⑤ `power.hold = .layerMomentary(1)` 与含 `.layerToggle(1)` 步骤的宏；⑥ 用户自定义 `power.double = macro("since1996")`、`volUp.hold`、`ok.hold` 与有效层 2/层 3 绑定；⑦ 迁移后全部键被清空的某场景 profile
- **WHEN** 解码并连续两次调用 `migrateConfigIfNeeded`，再向引擎注入手工构造的 `.layerToggle(1)`
- **THEN** 解码零报错、版本升至 `15`、两次迁移结果完全一致；①–④ 空键均被归一化清除（零残留 `layers: {}`），⑤ 层 1 引用全部清理，⑥ 非层 1 用户绑定 100% 保留，⑦ 空 profile 字典保留；运行时手工注入的 `.layerToggle(1)` 被安全忽略不进入层 1
