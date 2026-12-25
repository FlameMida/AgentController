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

完成 AgentController V1.2.1 交互与核心体验修复：彻底移除不适配实机单键上报的 OK 组合键与层 1 引用、修复生效场景下继承槽位编辑与方向键长按/双击完整生命周期、按 macOS 内核边界如实收口安全输入模式（含语音链路门控与屏底可用键浮层）、修复菜单栏气泡与屏底提示条首帧定位及同步退场，并消除终端/浏览器复合场景切换时的双气泡闪烁与轮询抖动。

**成功标准**：
1. OK 组合键运行时代码、`OKComboHintView`、检查器第 4 槽、舞台「按住 OK 组合」标签、内置预设 `layers["1"]`、`KeyBinding.gesture` / `MappingSlot.gesture`、层 1 动作入口及关联 Markdown spec/plan/文档条目全部清除；`MappingConfig.currentVersion` 升至 `15`，v14→v15 前向迁移幂等清理 `layers["1"]`、`.layerMomentary(1)`/`.layerToggle(1)`（含宏步骤）与因此变空的键条目且无损保留其余自定义绑定；系统功能菜单高危项「按住 OK 3 秒确认」完整保留。
2. 非全局生效场景下编辑 `[继承]` 槽位：选「无」按逐槽语义写入 `Action.none` 显式禁用并一键恢复继承，改其他动作写本场景 `[专属]` 覆盖，行尾提供快捷改全局入口；独立编辑弹窗切至全局时整窗统一使用局部 `activeEditingProfileID` 且绝不污染主映射页视图范围、`selectedKey` 或实时 `activeScene`。
3. 方向键基础态短按维持原生光标保护；未绑定有效长按与双击的方向键维持零延迟原生直通与连发；已绑定长按或双击（含仅绑双击无长按的按住连续移动）时在基础态正常触发，且切场景/切层/热更新时在途引擎定时状态正确清理、已按下原生方向键保持 `nativeHeld` 完整配对无卡键。
4. Secure Input 开启保护态（`.secureInputBase`）下，方向/OK/音量±（及 Google 静音）维持系统原生、其余 `relayTable + silentUsages` 键静默映为 `F21`、`IOHIDOnlyFilter` 放行空集且 `VoiceBridgeApp` 拦截语音短按宏与新 ATVV 会话；同步退出锁定层/浮层/鼠标模式并在屏底展示非抢焦可用键浮层（仅列出真实可用的原生键），退出、关闭保护或暂停后自动收起；暂停态（`.secureInputPaused`）最高优先全静默；所有 UI 文案不再宣称经 IOHID 触发宏。
5. 菜单栏对话气泡与屏底提示条基于常驻值类型内容视图完成两段同步尺寸测量、有效尺寸校验与 `CATransaction` 无动画帧提交，首帧位置与可行范围内尖角对齐准确；退场以整窗级 `NSAnimationContext` 同步淡出并受 4 态机与单调 `animationGeneration` 保护，无中间先消失两边滞留及重入误隐藏。
6. 切入运行 CLI Agent 的终端或 YouTube Music 浏览器时，通过独立的单次激活定型状态机在首轮异步探测（`< 250ms`）内仅发布 1 次最终子场景与气泡，超时 `250ms` 由独立非阻塞队列先切宿主兜底；等待期内 Hook 与配置热更新不复用旧 App 的 `lastSnapshot`；轮询中单次 `ps`/AX 失败不降级抖动、连续 3 次失败安全回退、真实空进程数组正确清理残留 Claude Hook 状态。
7. `./build.sh` 编译通过，全量 `--self-test` 与零 Emoji 校验全绿，旧冲突自测按对照清单准确替换、核心回归断言全部保留。

## 非目标

- 不为多键上报遥控器保留 OK 组合键或层 1 兼容层/隐藏入口。
- 不在 Secure Input 下尝试通过 `hidutil` 重映射小米返回键 `0x07:0xF1`（已有实机铁律 `KeyRemapper.swift:31` / `CLAUDE.md:57` 确认 `0xF1` 超出标准键盘范围、`hidutil` 不认且系统忽略），也不引入菜单栏快捷宏或 BLE 非 HID 补位触发。
- 不修改系统功能菜单高危项（退出当前 App / 锁屏 / 显示器睡眠）的「持续按住 OK 3.0s 确认」机制。
- 不删除 `Presets.coreGestures` 中的层 2 与层 3 绑定（仅剥离其中的 `layers["1"]`）。
- 不改动 `.spec-dev/` 下已归档的历史静态 HTML 原型文件，仅清理 Markdown spec/plan 与根目录文档中的受影响条目。
- **不可接受的结果**：
  1. 清理 OK 组合键时误删系统功能菜单 3.0s 按住 OK 确认、层 2/3 功能或丢失旧 `config.json` 中非层 1 的用户自定义宏/快捷键。
  2. 独立编辑弹窗切至全局视图时出现标题/舞台/重置按钮与检查器目标不一致，或污染主映射页 `mappingViewScope`、`selectedKey` 或实时 `activeScene`。
  3. 仅绑定双击宏的方向键长按被静默吞掉无反应，或未绑定长按/双击的方向键失去原生 autorepeat 连发，或切场景/切层造成原生方向键卡键/错发新场景动作。
  4. Secure Input 保护态或暂停态下，实体语音键短按宏或新 ATVV 语音会话绕过 `IOHIDOnlyFilter.allowedKeys` 触发，或暂停态漏放任何 `relayTable + silentUsages` 键，或破坏 `oursSrcs` 映射所有权与第三方映射恢复。
  5. 菜单栏气泡在快速连续 `show -> hide -> show`（含相同文案重入）时被去重逻辑吞掉或被旧完成回调误隐藏。
  6. 切入普通非复合桌面 App 引入探测延迟；在复合宿主首轮 `250ms` 等待窗口内，Hook 或 `updateConfig` 误把旧 App 的 `lastSnapshot` 当新代际发布，或首轮探测完成后被同代际 `250ms` 兜底覆盖。

## 关键决策

### 1. OK 组合键彻底移除与 v14→v15 前向迁移（用户明确决定）
- **删除范围**：运行时 OK 组合与层 1 状态逻辑（`MappingEngine` / `TapEngine` / `TapRoute.okDown`）、`OKComboHintView` 浮层与 `GUIAppDelegate` 接线、`KeyInspectorView` 第 4 槽与 `okComboTriggerRoleRow`、`RemoteAnnotations.AnnotationLayer.layer1`、`ActionPicker` 层 1 菜单项、内置预设与默认配置中的 `layers["1"]`、`KeyBinding.gesture` 与 `MappingSlot.gesture`、`modeDisplayName(1)`/`layerBadgeText(1)` 及 `HintBarCatalog` 层 1 退出分支。
- **精确迁移契约（`MappingConfig.currentVersion = 15` / `migrateConfigIfNeeded(_:)`）**：
  - 保留 v1–v14 既有历史迁移规则（仅删除 v13/v14 代码中对已移除字段 `KeyBinding.gesture` 的引用）；无损承诺限定在 **v14 → v15 增量**，且默认配置、GUI 加载、CLI 加载与配置导入四条入口一致并幂等。
  - v14 → v15 增量：① 删除所有 profile 中各键的 `layers["1"]`；② 递归清理所有 profile 中 `tap`/`hold`/`double`/剩余 `layers` 及 `macro` 步骤内指向层 1 的 `.layerMomentary(1)` / `.layerToggle(1)`（宏步骤剔除后若步骤为空则清空该槽位）；③ 清除 `tap`/`hold`/`double`/`layers` 全为 `nil` 的空 `KeyBinding`（含解码旧 JSON 时仅含未知字段 `gesture` 而变空的键条目），但保留空 profile 字典不删除场景列表。
  - **运行时防幽灵层兜底**：`MappingEngine.perform` 对 `.layerMomentary(n)` / `.layerToggle(n)` 显式校验 `n == 2 || n == 3`，拒绝进入层 1 或其他非法层并记录日志（即便用户手工编辑/导入 JSON 也不会进入幽灵层 1）。

### 2. 生效场景继承槽位编辑与 `Action.none` 逐槽语义（用户明确决定）
- **写入规则**：保持「改动 = 本场景 `[专属]` 覆盖」。在非 `global` 场景选「无」时，若 `global` 该槽位存在非 `nil` 且非 `.none` 的动作，则写入 `Action.none`（显式禁用）；否则写入 `nil` 并清理空 `KeyBinding`（不残留无意义的 `Action.none`）。在 `global` 场景选「无」恒写入 `nil`。
- **`Action.none` 逐槽位语义矩阵**：

| 槽位 | 存储层 (`config.json` / `SlotResolver`) | 执行层 (`MappingEngine`) | 展示层 (`KeyInspector` / `BaseTapNote` / `Detail` / `Overlay`) |
|---|---|---|---|
| 非保护键 `tap` | 遮蔽全局继承（`.appOverride`） | 无动作（no-op） | 检查器显「无」+ `[专属]` + 恢复继承；舞台标注显未设置 |
| 保护键 `up/down/left/right/back` `tap` | 若非全局显式禁用则保留 `.none` | 层 0 仍受原生光标/删除保护；仅抑制层 2/3 缺失回退 `tap` | 检查器显示 `原生保护`，有专属覆盖时仍提供恢复继承按钮；`BaseTapNote` 与引擎保持 parity |
| 非全局 `ok.tap` | 保留 `.none` 遮蔽全局默认回车 | 层 0 无动作（`overlayDeclared(.ok)?.tap` 命中 `.none`）；恢复继承后回原生 Return | `BaseTapNote.inspectorGuidance` 区分「已禁用确认键」与「已覆盖确认键」，`baseTapNoteParityCheck` 覆盖 `.none` |
| `hold` | 保留 `.none` 遮蔽全局长按 | 视为无有效长按：不触发长按、不置 `holdFired` 吞掉短按；若为层 0 方向键且仍有有效 `double` 则长按走原生方向连发 | 检查器显「无」+ `[专属]` + 恢复继承；详情表显「无」 |
| `double` | 保留 `.none` 遮蔽全局双击 | `doubleAction(for:)` 忽略 `.none`，恢复零双击延迟；方向键若同时无有效 `hold` 则回到 `nativeDirections` | 检查器显「无」+ `[专属]` + 恢复继承；详情表显「无」 |
| `layers["2"]` / `layers["3"]` | 保留 `.none` 遮蔽全局层动作 | 在该层内无动作，**不**回退到 `tap` | HUD（`controlModeRows`/`islandCheatStripRows`）、`HintBarCatalog.hints(forLayer:)` 与 `MappingDetailView.moreSummary` 均过滤 `.none` |

- **覆盖计数、详情来源与动态退出提示**：
  - `overrideKeyCount` 与场景列表继续统计 `config.profiles[profile]` 中非空键记录数，故显式禁用（`Action.none`）计为 1 个专属覆盖键，恢复该键最后一个覆盖后计数减 1。
  - `MappingDetailView` 的「更多」列来源标签（`SourceTag`）严格按**实际展示的非 `.none` 层槽位**计算（若仅层 2 为 `.none` 而层 3 为继承，展示层 3 时标 `[继承]` 而非 `[专属]`）。
  - `HintBarCatalog.hints(forLayer: 2, ...)` 仅当退出键（`tv`/`star`/`inputSource`）在层 2 实际解析为 `.layerToggle(2)`（`layers["2"] == .layerToggle(2)` 或 `layers["2"] == nil && tap == .layerToggle(2)`）时才追加 `[退出键] 退出`；若该键在当前场景被禁用或改绑其他动作，改展示逃生提示（`[菜单/YouTube] 长按退出`）。
- **快捷改全局与独立弹窗一致性**：
  - `KeyInspectorView` 新增 `onEditGlobal: (() -> Void)? = nil`；当 `profile != "global"` 且 `res.source == .inherited` 且 `onEditGlobal != nil` 时，行尾在与 `[专属]` 恢复按钮相同的 `22×22` 位置渲染 `globe` 按钮（「前往全局默认编辑」，保持 `0.0px` 高度不变）。
  - 主映射页传入 `{ model.mappingViewScope = .global }`（保持 `model.selectedKey` 不变）。
  - `StandaloneProfileEditorSheet` 维护弹窗局部 `@State private var editingGlobal = false` 与统一派生 `activeEditingProfileID = editingGlobal ? "global" : profileID`，标题/Logo/徽章（含 `返回「<原场景名>」` 按钮）、宽/窄 `RemoteStageView`、`NarrowRemoteKeyMatrix`、`KeyInspectorView`（全局态不传 `onEditGlobal`）及「重置为预设」按钮（文案随目标切换为「重置全局默认」/「重置为预设」）**全部绑定同一 `activeEditingProfileID`**，切换与返回均保持弹窗内 `selectedKey`/`layer` 且绝不修改 `model.mappingViewScope` / `model.selectedKey` / `model.activeScene`。

### 3. 方向键长按/双击与在途按压生命周期（代理工程裁决 + 既有约束）
- **动态直通**：`MappingEngine.publishTapRoute()` 逐方向判定 `hasEffectiveHold = (b?.hold != nil && b?.hold != .none)` 与 `hasEffectiveDouble = (config.settings.doubleMs > 0 && b?.double != nil && b?.double != .none)`，仅当 `!hasEffectiveHold && !hasEffectiveDouble` 时纳入 `nativeDirections`。`doubleAction(for:)` 放行 `.up/.down/.left/.right`（继续屏蔽 `.back`）。
- **无有效长按的持续按压处理**：
  - 层 0 方向键仅绑 `double`（无有效 `hold` 或 `hold == .none`）时，按住达 `holdMs` 不得静默吞掉按压：置 `holdFired = true`，立即输出一次原生方向键并每 `75ms` 连发原生方向键直至松开或状态取消，松开时直接结束连发而不进入 `waitingDouble`。
  - 非方向、非返回键在无有效 `hold`（`hold == nil || hold == .none`）时，`onHoldTimer` 不置 `holdFired = true`，避免误吞短按。
- **动态切场景/切层/配置热更新的在途按压归属**：
  - `_setActiveProfile`、`_setConfig` 与 `recomputeLayer` 发生有效切换时：立刻取消全部 `.waitingDouble` 键（`seq &+= 1`, `phase = .idle`）；对 `.down` 中有效绑定或所在层已变化的键递增 `seq` 作废在途 hold/连发定时器并置 `phase = .consumed`（若该键持有 `momentaryOwner` 则松开仍正常退出瞬时层），杜绝按住切场景后错发新场景宏或双击超时错发层 2 命令。
  - `TapEngine.nativeHeld` 在常规切场景/切层/配置更新时保持不动，确保已发原生 `keyDown` 必配对原生 `keyUp`（零卡键）；仅在暂停、断连、重建 tap 与进入 Secure Input 时由 `releaseNativeHeld()` 补发原生 `keyUp`。

### 4. 安全输入模式（Secure Input）防误触收口、语音门控与屏底可用键浮层（用户明确决定 + 硬件实证）
- **四态映射矩阵（严格遵守 `oursSrcs` 为 `.relay` 源键集合契约）**：
  - `KeyRemapper.MappingMode` 收口为 `.relay`、`.secureInputBase`、`.secureInputPaused`、`.secureInputPassthrough` 四态（删除 `.secureInputCaptured`）。
  - `KeyRemapper.nativeInSecureInput = [.up, .down, .left, .right, .ok, .volUp, .volDown, .mute]`（64 位 `pairs(for:model:)` 与 32 位 `pairs(for:)` 小米重载保持严格一致）：

| 形态 | 小米 (`rc003`/`rc001`/`generic`) `hidutil` 写入 | Google (`g9n9n`/`gy3le`) `hidutil` 写入 | `IOHIDOnlyFilter.allowedKeys` | `VoiceBridgeApp` 语音门控 |
|---|---|---|---|---|
| `.relay` | 11 中转键 → F13–F20/Keypad + 语音 F5 → F21 | 11 中转键 → F13–F20/Keypad + 语音 → F21 | `iohidDirectKeys`（小米 `[.back]`；Google 5 键） | 正常放行（未暂停时） |
| `.secureInputBase` | `home/menu/tv/power` + 语音 F5 → F21；方向/OK/音量± 原生；`back(0x07:0xF1)` 不入 `hidutil`（系统原生忽略） | `home/playPause/power` + 语音 → F21；方向/OK/音量±/静音 原生；5 枚 `0x0C` 直读键系统在密码框忽略 | `[]` | **拦截**新 ATVV 会话与语音短按动作；已在途录音松手仍正常收尾停麦 |
| `.secureInputPaused` | 全部 11 中转键 + 语音 F5 → F21（最高优先） | 全部 11 中转键 + 语音 → F21（最高优先） | `[]` | **拦截**新 ATVV 会话与语音短按动作；已在途录音松手仍正常收尾停麦 |
| `.secureInputPassthrough` | 仅语音 F5 → F21，其余原生透传 | 仅语音 (`0x0C:0x0221`, `0x07:0x3E`) → F21，其余原生透传 | `[]` | 正常放行（关闭安全输入保护） |

- **非基础态退场、轮询窗口与安装失败处理**：
  - 沿用 `TapEngine` 250ms 轮询 × 连续 2 次命中进入防抖（进入存在约 250–500ms 检测窗口，退出 0ms + 前台/焦点切换即时复检）。
  - 确认进入 `.secureInputBase` 时：同步退出非基础态（`lockedLayer = 0`、`momentaryLayer = nil`、关闭活动浮层与 `MouseMode`），防止旧 TV 层/浮层遮挡屏底可用键浮层；先完成 `KeyRemapper.install()` 再广播 `onSecureInputChanged`（若 `install()` 失败，向 `HealthMonitor` 上报 `mappingInstalled = false` 触发自动重试并在恢复后重装当前安全形态，失败期间不误报安全映射已生效）。
- **屏底非抢焦可用键浮层与文案**：
  - `HintBarCatalog.visible(overlayActive:layer:secureInput:)` 改为 `overlayActive || layer != 0 || secureInput`。
  - 浮层在 `secureInputActive && connected && !remoteSuspended && showHintBar` 时展示（`model.showHintBar` 开关变动即时触发 `overlayCenter.refreshIdleHintBar()`；关闭安全输入保护时 `effectiveSecureTip == false` 自动抑制）。
  - `SecureInputTips.hintBarItems` 仅展示真实可用的内核原生键（零 Emoji、零虚构 IOHID 宏/返回删除）：
    - 小米/通用：`[↑↓←→] 移动光标` · `[OK] 确认` · `[+ -] 调音量` · `安全输入中 · 其他键已暂停`
    - Google：`[↑↓←→] 移动光标` · `[OK] 确认` · `[+ - 静音] 音量/静音` · `安全输入中 · 其他键已暂停`
  - 同步更新 `GeneralPage`、`StatusIssue` 与 `CLAUDE.md` 安全输入文案，删除「经 IOHID 触发宏」宣称。

### 5. 菜单栏气泡与屏底 HintBar 4 态渲染与定位协议（代理工程裁决）
- **4 态生命周期**：`FloatingBadgeController` 与 `OverlayCenter` 提示条均维护显式状态 `hidden` / `showing` / `visible` / `hiding` + 单调 `animationGeneration: UInt64`。
- **首帧同步两段测宽与帧提交**：
  1. `FloatingBadgeContentView`（及 `HintBarContentView`）改为常驻值类型视图，彻底删除条件卸载 `if state.isVisible`、SwiftUI 内部 `.transition`/`.animation` 与 `SpeechBubbleShape.animatableData`。
  2. `show()` 先递增 `animationGeneration`；仅当 `visibilityPhase == .visible || visibilityPhase == .showing` 且 `lastRenderSnapshot == snapshot` 时去重跳过（`.hiding`/`.hidden` 绝不误跳过）。
  3. 同步设置临时 `tailCenterX` 的 `host.rootView` → `host.layoutSubtreeIfNeeded()` 读取 `host.fittingSize`；校验有效尺寸（宽大于左右透明留白、高大于上下透明留白，退化为 0 时放弃本次展示或下一 RunLoop 重试而不显示错位窗）→ 调用 `bubbleLayout` 计算最终 `windowFrame` 与可行范围内 `tailCenterX`（常规对齐图标中心，靠屏幕左右边缘按圆角+尖角边距夹紧至 `[cornerRadius + tailWidth/2 + 4, bubbleWidth - (cornerRadius + tailWidth/2 + 4)]`）→ 同步提交含最终 `tailCenterX` 的 `host.rootView` 并 `layoutSubtreeIfNeeded()` → 在 `CATransaction`（`setDisableActions(true)`）内 `panel.setFrame(layout.windowFrame, display: true)`。
  4. 状态迁移：从 `.hidden` 置 `panel.alphaValue = 0` → `orderFrontRegardless()` → 切 `.showing` → `NSAnimationContext` 动画 `panel.animator().alphaValue = 1.0`（普通 `0.16s easeOut`，降低动态效果 `0.08s`），完成回调验代际后置 `.visible`；从 `.hiding` 直接切 `.showing` 动画 `alphaValue` 回 `1.0`（旧隐藏完成回调因代际失效不 `orderOut`）；在 `.visible`/`.showing` 更新文案时在 `CATransaction(disableActions: true)` 内原子同步帧与内容并保持 `alphaValue = 1.0`。
  5. `hide()` 仅在 `.visible`/`.showing` 生效：递增 `animationGeneration`、清空 `lastRenderSnapshot`、切 `.hiding`，`NSAnimationContext` 动画 `panel.animator().alphaValue = 0.0`（普通 `0.18s easeIn`，降低动态效果 `0.08s`），完成回调校验 `animationGeneration == gen` 后执行 `panel.orderOut(nil)` 并置 `.hidden`。
- **面板抑制与 `flashUntil` 协同**：`flash()` 在 `suppressedByPanel == true` 时不写入残留 `flashUntil`（或同步安排到期清理），避免关闭状态面板后 `refresh()` 被过期闪现窗口阻断。

### 6. 复合宿主场景首轮定型状态机与轮询防抖动（用户追加需求 + 代理工程裁决）
- **激活定型状态机（`KeyMapperApp` `sceneLock` 内原子维护）**：
  - `enum ActivationProbePhase { case settled, awaitingFirstProbe(host: SceneProbeSnapshot), fallbackApplied(host: SceneProbeSnapshot) }` + `lastSnapshotGeneration: UInt64` + `consecutiveProbeFailures: Int`。
  - 切入普通桌面 App（`!SceneMatcher.needsAsyncProbe(bundleID:)`）：直接 `.settled`、`0ms` 同步发布。
  - 切入复合宿主（终端 / 浏览器 / WebApp）：递增 `activationGeneration = gen`，清 `lastSnapshot = nil`、`lastSawClaudeProcess = false`、`consecutiveProbeFailures = 0`，置 `.awaitingFirstProbe(host:)`，派发首轮异步探测到 `probeQueue`，并在**独立非阻塞 `fallbackQueue`** 调度 `250ms` 兜底任务（不被 `probeQueue` 的 AX/`ps` 阻塞）。
  - **原子竞争裁决**：
    - 首轮探测在 `250ms` 内返回（`.awaitingFirstProbe` 且代际匹配）：立即迁至 `.settled`，发布最终场景 1 次；随后到期的 `250ms` 兜底见到 `.settled` 直接丢弃，绝不覆写。
    - 若 `250ms` 兜底先触发（`.awaitingFirstProbe` 且代际匹配）：迁至 `.fallbackApplied(host:)` 并发布宿主场景保证映射不阻塞；若首轮探测此后迟到（如 `300ms`）仍为同代际且命中复合子场景，则迁至 `.settled` 升级为子场景（明确：`< 250ms` 正常探测窗口内保证仅 1 次气泡；超 `250ms` 慢探测优先保证映射响应并在结果就绪后升级）。
    - 等待期内收到 `noteAgentHookEvent`：读取 `host.bundleID`（绝不读旧 App 的 `lastSnapshot`）校验是否为终端并记录 `recentClaudeHookAt`/`recentClaudeHookBundleID`，不提前发布 `host`。
    - 等待期内收到 `updateConfig`：刷新 `engine.setConfig` 与 `configuredProfileIDs`，不重放旧 `lastSnapshot`，由在途首轮探测或兜底按新配置解析。
- **探测结果四态区分与连续失败上限**：
  - `SceneProbeSnapshot` 扩展：`terminalProcesses: [TerminalProcessInfo]?`（`nil` = 终端 `ps` 失败或非终端未查，`[]` = `ps` 成功但 0 匹配进程，`[...]` = 查得进程；测试便捷初始化默认 `[]`）与 `windowTitleProbeSucceeded: Bool`（默认 `true`；AX 失败/超时/无权限返回 `false`）。
  - 首轮探测失败（终端 `terminalProcesses == nil` 或浏览器 `!windowTitleProbeSucceeded`）：直接迁至 `.settled` 使用可用字段（标题/Hook/宿主）定型，不空等。
  - 轮询期探测失败（同宿主下终端 `ps == nil` 或浏览器 `!windowTitleProbeSucceeded`）：`consecutiveProbeFailures += 1`；`< 3` 次（1–2 轮瞬时失败）跳过覆写保留当前子场景防抖动，`>= 3` 次连续失败则回退宿主场景避免永久粘滞。
  - 终端轮询收到明确空进程数组 `terminalProcesses == []`：重置 `consecutiveProbeFailures = 0`，若 `lastSawClaudeProcess == true` 同步清零 `lastSawClaudeProcess` 与 `recentClaudeHookAt`（修复退出最后一个进程后 Hook 粘滞）。

### 7. 界面原型豁免与现行 Active Spec 局部修订对照
- **界面原型豁免**：本次界面变更均为既有 `v1-design-v16` / `DESIGN.md` 组件上的局部收口与动画修复，无新增页面或布局重设计，按 `visual-preview` 契约跳过 HTML 原型，实施后通过 `--self-test`、`--snapshot` 与实机验证。
- **现行 Active Spec 局部修订范围**（保留 `.spec-dev/2026-12-08-04-v1-ui-redesign-and-readme/spec/v1-ui-redesign-and-readme-design.md` 其余全部现行契约与 `covers`）：

| 原 Active Spec 位置 | 变更类型 | 本次修订内容 |
|---|---|---|
| 两行场景卡与零跳动检查器（固定 4 槽 `按住 OK+方向` / 舞台 3 标签） | REMOVED + MODIFIED | 主区收口为固定 3 槽 + 2 舞台标签；新增 `[继承]` 显式禁用（`Action.none`）与快捷改全局入口 |
| Secure Input 混合接管开关状态机（`.secureInputCaptured` 态） | MODIFIED | 移除 `.secureInputCaptured`；`Vol±` 归回原生；`IOHIDOnlyFilter` 安全输入放行集为空且语音链路受门控 |
| 控制模式三件套 `HintBar`（`.move(edge: .bottom)` 动效 + 空闲安全输入隐藏） | MODIFIED | `HintBar` 与菜单栏气泡统一采用常驻同步测宽 + 整窗级同步淡出；安全输入保护态展示屏底可用键浮层 |

- **自测替换与回归保留边界**：
  - **需替换的旧断言**：`MappingEngine` 场景 B/C/D/E/E2/G 与 `tapRouteSelfCheck` 1–4/6–7（原方向键全原生与 OK 组合断言）；`SelfTest` 中 `.secureInputCaptured`、基础态目标全为 F21、Google 音量在安全输入被改映、安全输入空闲态 `HintBarCatalog.visible == false`、固定 4 槽与 3 舞台标签、v13 `ok.gesture` 迁移断言。
  - **必须保留的核心回归断言**：系统功能菜单高危项 3.0s 按住 OK 确认、层 2/3 进入与 20s 空闲回落、基础态方向/返回短按与返回长按保护、`.secureInputPaused` 最高优先全静默、`oursSrcs` 第三方映射保留与恢复、普通桌面 App 同步切换、`StandaloneProfileEditorSheet` 不污染主映射页状态、`bubbleLayout` 右边缘夹紧与全仓零 Emoji。

## REMOVED Requirements

### Requirement: 按住 OK 组合键与层 1 快捷控制入口
> 移除原因：实机小米蓝牙遥控器 2 Pro（FW 2671）固件物理单键上报限制，经用户明确决定彻底移除 OK 组合键及层 1 入口、提示浮层、预设、历史 `gesture` 字段与关联 Markdown spec/plan/文档条目（保留系统功能菜单高危项「按住 OK 3 秒确认」及层 2/3 功能模式）。

## MODIFIED Requirements

### Requirement: 单键检查器主槽位与生效场景继承槽位编辑（固定 4 槽精简为 3 槽，支持继承槽位选「无」显式禁用与快捷改全局）
单键检查器主区 SHALL 恒定展示 3 个主槽位（`日常直按`、`长按动作`、`TV 专属模式`）与固定 `60px` 上下文说明槽，切键垂直位移为 `0.0px`；在非全局场景下，对有全局继承动作的槽位选「无」SHALL 写入 `Action.none` 显式禁用并标为 `[专属]` 且支持一键恢复继承（全局无有效动作时置 `nil` 不残留），同时在 `[继承]` 槽位行尾提供直达全局编辑的快捷入口（独立弹窗内整窗统一切换至局部全局视图且不污染主映射页）。

#### Scenario: 主检查器固定 3 槽且切键零垂直跳动
- **GIVEN** `KeyInspectorView` 折叠区收起，在任意场景依次选中 `.up`、`.ok`、`.home`
- **WHEN** 渲染主槽位卡片、行尾对称 `22×22` 按钮与 `60px` 上下文说明槽
- **THEN** 主区仅展示 `日常直按`、`长按动作`、`TV 专属模式` 3 槽，不再出现 `按住 OK 组合` 或 OK 占位行，切键垂直位移为 `0.0px`

#### Scenario: 生效场景对继承槽位选「无」写入 Action.none 显式禁用并可恢复继承
- **GIVEN** `global` 配置了 `volUp.hold = macro("since1996")` 与 `ok.tap = Return`，当前检视 `scene:agy_cli`
- **WHEN** 将 `volUp.hold` 选为「无」并检查运行与 `overrideKeyCount`，再点「恢复继承」；另将非全局 `ok.tap` 选为「无」并检查 `BaseTapNote` 与引擎对拍
- **THEN** `volUp.hold` 写入 `Action.none`、`overrideKeyCount` 计入该键、`scene:agy_cli` 运行不触发该宏且不吞短按，点「恢复继承」后删除覆盖、计数减少并恢复 `[继承]`；非全局 `ok.tap = Action.none` 在引擎与 `BaseTapNote` 均解析为无动作并提示可恢复原生回车

#### Scenario: 生效场景清除无全局继承的专属覆盖不残留 Action.none
- **GIVEN** `global` 未配置 `menu.double`，当前场景 `scene:agy_cli` 专属配置了 `menu.double = focusInput`
- **WHEN** 用户在 `scene:agy_cli` 下将 `menu.double` 选为「无」
- **THEN** 直接移除 `scene:agy_cli["menu"].double`（置 `nil`），键记录变空时自动移除且不残留 `Action.none`

#### Scenario: 主映射页与独立弹窗点击继承槽位快捷改全局且弹窗整窗一致不污染主视图
- **GIVEN** 案例 A：主映射页处于 `.activeScene`（`scene:agy_cli`）且选中 `.power`；案例 B：非生效场景 `com.spotify.client` 在 `StandaloneProfileEditorSheet` 中打开，主映射页停在 `scene:agy_cli` 且选中 `.ok`
- **WHEN** 分别点击 `[继承]` 槽位行尾的快捷改全局按钮，并在案例 B 的全局视图检查标题/舞台/重置按钮目标后再点「返回 Spotify」
- **THEN** 案例 A 主映射页切至 `mappingViewScope = .global` 且 `selectedKey` 保持 `.power`；案例 B 弹窗标题/Logo/宽窄舞台/键矩阵/检查器/重置按钮统一指向 `"global"`，点返回后恢复 `"com.spotify.client"` 并保留弹窗内 `selectedKey`，全程主映射页 `mappingViewScope`、`.ok` 与 `activeScene` 均未被改动

### Requirement: 遥控器舞台标签与 HUD/详情对显式禁用槽位的过滤（舞台顶栏精简为 2 标签，统一过滤 Action.none 并修正来源与退出提示）
遥控器 3D/2D 舞台顶栏 SHALL 仅展示 `日常直按` 与 `TV 专属模式` 2 项层标签，`ActionPicker` 功能模式菜单仅提供层 2 与层 3；控制模式 HUD、屏底提示条、舞台标注与映射详情表 SHALL 过滤 `Action.none`，详情表来源标签按实际显示的层槽位计算，层 2 退出提示按退出键实际可执行能力动态生成。

#### Scenario: 舞台顶栏仅两项标签且 ActionPicker 仅含层 2 与层 3
- **GIVEN** 检查 `AnnotationLayer.stageCases` 与 `ActionPicker` 的功能模式子菜单
- **WHEN** 渲染宽/窄窗与独立弹窗舞台及动作选择器
- **THEN** 舞台顶栏仅含 `日常直按`、`TV 专属模式`；`ActionPicker` 仅列出 `App 控制模式`（2）与 `App 导航模式`（3），不含层 1

#### Scenario: 场景禁用层 2 槽位后 HUD/详情来源与退出提示保持真实一致
- **GIVEN** `global` 配有 `home.layers["2"] = ^C`、`home.layers["3"] = 切右桌面` 与 `tv.tap = .layerToggle(2)`；当前场景配置 `home.layers["2"] = Action.none`、`tv.layers["2"] = Action.none`
- **WHEN** 生成 `controlModeRows`、`islandCheatStripRows`、`HintBarCatalog.hints(forLayer: 2, ...)` 与 `MappingDetailView` 的 `home` 更多列及 `SourceTag`
- **THEN** `controlModeRows`、`islandCheatStripRows` 与层 2 提示条不含 `home`；层 2 提示条因退出键已被禁用改为逃生键退出提示；`MappingDetailView` 的 `home` 仅显示层 3 且来源标为 `[继承]`

### Requirement: 基础态方向键的长按/双击触发与在途按压保护（动态直通 + 仅双击长按连发 + 切场景/切层无错发无卡键）
系统 SHALL 保留基础态（layer 0）方向键短按的原生光标保护；仅当某方向键无有效 `hold` 且无有效 `double`（或 `doubleMs == 0`）时才纳入 `nativeDirections` 走原生改写放行，否则 SHALL 由引擎处理短按、长按与双击（含宏）；当方向键仅绑有效 `double` 而无有效 `hold` 时持续按住 SHALL 触发原生方向连发而非吞掉按压；切换场景、切层或热更新配置时 SHALL 取消受影响的引擎在途定时状态并保持 `nativeHeld` 原生配对不卡键。

#### Scenario: 未绑长按与双击的方向键维持原生直通与连发
- **GIVEN** `.left` 未绑 `hold`/`double`，`.up` 绑定 `hold = macro("hello")`
- **WHEN** 计算 `TapRoute.nativeDirections` 并用 `directionVerdict` 判定 `.left` 与 `.up` 的按下及 `isRepeat == true`
- **THEN** `.left` 在 `nativeDirections` 中，按下与重复均返回 `.rewrite(123)`；`.up` 不在其中，按下返回 `.engine`、重复返回 `.drop`

#### Scenario: 方向键绑定长按宏与仅绑定双击宏时的短按/长按/双击完整语义
- **GIVEN** 案例 A：`.up` 配置 `hold = macro("hello")` 无 `double`；案例 B：`.down` 配置 `double = macro("world")` 且 `hold = nil`（或 `Action.none`），`doubleMs = 250`
- **WHEN** 案例 A 分别短按与按住超 `holdMs`（伴随 autorepeat）；案例 B 分别连按两次、单击超时、持续按住超 `holdMs` + `150ms` 后松开，以及将 `doubleMs` 置 `0`
- **THEN** 案例 A 短按零延迟发 `up_arrow`，长按仅触发 1 次 `macro("hello")`；案例 B 连按触发 `macro("world")`，单击超时发 `down_arrow`，持续按住自 `holdMs` 起以 `75ms` 周期连发 `down_arrow` 且松开不进双击等待，`doubleMs = 0` 后 `.down` 回到 `nativeDirections`

#### Scenario: 动态切场景与切层取消引擎在途状态且不破坏原生按压配对
- **GIVEN** 案例 A：场景 A 按住绑有宏 A 的 `.up` 未满 `holdMs` 时切至场景 B（`.up.hold = macro("B")`）；案例 B：单击绑有双击宏的 `.down` 进入 `waitingDouble` 后切入层 2；案例 C：原生直通的 `.left` 处于 `nativeHeld` 按住期间切入层 2
- **WHEN** 案例 A 推进时间越过 `holdMs` 并松开；案例 B 推进时间越过 `doubleMs`；案例 C 收到 `.left` 重复与松开事件
- **THEN** 案例 A 不触发宏 B 且松开不补发新场景动作；案例 B 取消双击等待不触发层 2 动作；案例 C `.left` 仍按 `nativeHeld` 正常送出原生 `keyUp` 零卡键

### Requirement: 安全输入模式（Secure Input）防误触收口、语音门控与屏底可用键浮层（恢复音量原生、拦截语音绕过路径并展示屏底真实可用键浮层）
系统 SHALL 移除 `.secureInputCaptured` 与经 IOHID 触发宏宣称，将 `Vol±` 归入 `nativeInSecureInput`（保持所有写入源键严格为 `.relay` `oursSrcs` 子集）；进入 `.secureInputBase` 时 SHALL 退出锁定层/浮层/鼠标模式、静默非原生中转键与语音键至 `F21`、将 `IOHIDOnlyFilter.allowedKeys` 置空、在 `VoiceBridgeApp` 拦截语音短按宏与新 ATVV 会话（保留已在途录音松手收尾），并在 `showHintBar == true` 时于屏底展示仅含真实可用原生键的非抢焦浮层；关闭保护切至 `.secureInputPassthrough` 抑制浮层；暂停态（`.secureInputPaused`）SHALL 始终最高优先全静默并阻断语音短按。

#### Scenario: 开启安全输入保护时映射所有权完整、音量原生且语音短按与 ATVV 不绕过
- **GIVEN** 遥控已连接且未暂停，`secureInputTakeoverEnabled == true`，且用户为语音键配置了短按宏 `macro("hi")`；分别测试小米 RC003 与 Google G9N9N
- **WHEN** 系统进入 Secure Input（确认防抖后）并触发实体语音键短按、新 ATVV 请求与 `KeyRemapper.mappingSatisfied` / `cleanupResidual` 检查
- **THEN** 模式为 `.secureInputBase`；方向/OK/音量±（及 Google 静音）维持原生、非原生中转键与语音键映为 `F21`，所有源键均属于 `oursSrcs` 且退出恢复零残留；`IOHIDOnlyFilter.allowedKeys` 为空；`VoiceBridgeApp.shouldAcceptATVVSession == false` 且 `handlePhysicalVoiceKey` 不触发 `macro("hi")`（暂停态同样阻断，但已有活动录音松手仍正常停麦）

#### Scenario: 安全输入退出非基础态并在屏底展示真实可用键浮层，响应开关与安装失败
- **GIVEN** 案例 A：遥控在 TV 层（层 2）且 `showHintBar == true` 时进入 `.secureInputBase`；案例 B：运行中在通用页关闭/开启 `showHintBar`；案例 C：`KeyRemapper.install()` 在切换安全形态时失败
- **WHEN** 评估锁定层状态、`HintBarCatalog.visible`、`SecureInputTips.hintBarItems` 与健康检查状态
- **THEN** 案例 A 自动退出层 2 回到层 0，屏底展示真实原生可用键（小米：方向/OK/音量±；Google：含静音）及「安全输入中 · 其他键已暂停」（零 Emoji、不含「返回删除」或「IOHID 宏」），退出或暂停后自动收起；案例 B 屏底浮层即时隐藏/重现；案例 C `onMappingState?(false)` 通知 `HealthMonitor` 重试修复且不误报安全映射已生效

#### Scenario: 关闭保护与暂停态优先级符合防泄漏铁律
- **GIVEN** `secureInputTakeoverEnabled == false`
- **WHEN** 案例 A：未暂停进入 Secure Input；案例 B：已暂停进入 Secure Input
- **THEN** 案例 A 进入 `.secureInputPassthrough`（仅语音静默至 `F21`、`allowedKeys == []`、抑制屏底与菜单栏安全输入提示）；案例 B 仍最高优先进入 `.secureInputPaused`（全部 `relayTable + silentUsages` 键映为 `F21`、`allowedKeys == []` 且语音门控拦截）

### Requirement: 菜单栏气泡与屏底 HintBar 精准首帧定位与同步整体退场（4 态机 + 两段同步测宽 + 整窗级淡出）
菜单栏对话气泡与屏底 `HintBar` SHALL 使用常驻值类型内容视图，在显示前通过两段同步尺寸测量、有效尺寸校验与 `CATransaction` 禁用隐式动画提交最终窗口帧与可行范围内尖角位置，再通过整窗级 `NSAnimationContext` 动画 `panel.animator().alphaValue` 实现文字、图标、液态玻璃背景与描边完全同步淡入淡出，并受 4 态机与单调代际令牌保护重入安全。

#### Scenario: 菜单栏气泡冷启动、切文案与边缘夹紧首帧精准定位
- **GIVEN** 菜单栏气泡初始为 `.hidden`，依次在图标居中位置弹出 `"Antigravity CLI 布局"`、切至更短文案 `"安全输入"`，以及在屏宽 `1440pt` 右边缘（图标 `midX = 1422`）弹出 `180pt` 宽气泡
- **WHEN** 执行 `show()`（含真实 `NSHostingView` 测宽与 `bubbleLayout` 校验）
- **THEN** 每次显示前均完成有效非零测宽与最终 `panel.setFrame` 原子提交（无 `64×30` 错位帧与尖角漂移）；居中位置尖角对齐图标中心，右边缘场景按圆角与边距规则夹紧至最近可行位置

#### Scenario: 气泡与 HintBar 同步整体退场及隐藏中同文案重入不误隐藏
- **GIVEN** 菜单栏气泡或屏底 `HintBar` 当前处于 `.visible`（`alphaValue == 1.0`）
- **WHEN** 案例 A：调用 `hide()` 完成退场（含 `reduceMotion == false/true`）；案例 B：调用 `hide()` 后在淡出完成前立即以**相同快照**再次调用 `show()`；案例 C：状态面板打开抑制期间触发 `flash()` 后关闭面板
- **THEN** 案例 A 内容保持挂载，整窗 `alphaValue` 均匀同步淡出至 `0` 后 `orderOut(nil)` 并置 `.hidden`；案例 B 不被 `lastRenderSnapshot` 误去重，旧隐藏回调因代际过期不 `orderOut`，窗口平滑恢复 `alphaValue == 1.0`；案例 C 被抑制的 `flash()` 不遗留过期 `flashUntil` 阻断后续 `refresh()`

### Requirement: 复合宿主场景首轮定型状态机防双气泡与轮询容错（独立兜底队列 + 代际防倒灌 + 探测失败防抖动）
切入支持复合子场景的宿主应用（终端 / 浏览器 / WebApp）时，系统 SHALL 通过单次激活定型状态机等待首轮异步探测（`< 250ms`）一次发布最终场景与气泡，并在独立非阻塞队列上提供 `250ms` 宿主兜底；等待期内 Hook 与配置热更新 MUST 不复用旧 App 快照；轮询中单次或连续两次探测失败（终端 `ps == nil` 或浏览器 AX 失败）SHALL 保留当前子场景防抖动，连续 3 次失败安全回退宿主；普通桌面应用维持零延迟同步切换。

#### Scenario: 切入运行 agy 的 cmux 或 YouTube Music 的 Chrome 仅发一次最终场景与气泡
- **GIVEN** 案例 A：当前为 Chrome，切至运行 `agy` 的 `cmux` 且首轮探测在 `249ms` 内返回 `agy`；随后从设置窗切回同一个 `cmux`；案例 B：当前为 Finder，切至正在播放 YouTube Music 的 Chrome 且首轮标题探测在 `249ms` 内返回 `"YouTube Music"`
- **WHEN** 观察 `onActiveSceneChanged` 序列与已到期 `250ms` 兜底回调
- **THEN** 案例 A 切入时仅触发 1 次 `scene:agy_cli`，`250ms` 兜底见到 `.settled` 静默忽略，从设置窗切回触发 0 次多余气泡；案例 B 仅触发 1 次 `scene:yt_music`

#### Scenario: 250ms 兜底、迟到升级、跨 App 切换与等待期 Hook/配置更新无竞态
- **GIVEN** 案例 A：切入 `cmux` 后首轮探测阻塞至 `300ms` 才返回 `agy`；案例 B：切入 `cmux` 后 `100ms` 快速切至 `Lark`；案例 C：从 Ghostty 切至 `cmux` 后 `100ms`（仍在 `.awaitingFirstProbe`）分别收到 Claude Hook 与 `updateConfig`
- **WHEN** 推进时间轴与事件序列
- **THEN** 案例 A 在 `250ms` 由独立队列先切至 `cmux` 兜底不卡死，在 `300ms` 平滑升级为 `scene:agy_cli`；案例 B 旧探测与旧 `250ms` 兜底均因代际过期被丢弃；案例 C Hook 绑定到 `cmux`（非旧 Ghostty）且不抢发宿主场景，`updateConfig` 不重放旧 Ghostty 快照

#### Scenario: 轮询单次探测失败防抖动、连续 3 次失败回退与明确空进程清理 Claude Hook
- **GIVEN** 案例 A：处于 `cmux + agy`（或 `Chrome + YouTube Music`）稳定态，依次出现 1 次、2 次、3 次连续探测失败（`terminalProcesses == nil` 或 `windowTitleProbeSucceeded == false`）；案例 B：处于 `cmux + claude` 稳定态且此前记录过 Claude Hook，随后 `ps` 成功返回明确空数组 `terminalProcesses == []`
- **WHEN** 逐次将快照送入 `resolveAndApply`
- **THEN** 案例 A 第 1、2 次失败保持当前子场景不降级不弹气泡，第 3 次连续失败安全回退至宿主场景（`cmux` / `Chrome`）；案例 B 重置失败计数并清零 `lastSawClaudeProcess` 与过期 Claude Hook，正确回退至 `cmux`

## ADDED Requirements

### Requirement: 配置前向迁移（v14→v15）彻底清理层 1 数据与引用
系统 SHALL 在 `MappingConfig.currentVersion` 升至 `15` 时通过 `migrateConfigIfNeeded(_:)` 幂等执行 v14→v15 前向迁移：移除所有 profile 的 `layers["1"]`、所有位置（含宏步骤）的 `.layerMomentary(1)`/`.layerToggle(1)` 引用及因此变空的键记录（含仅含旧 `gesture` 解码变空的键），保留空 profile 字典并完整保留其余非层 1 用户自定义绑定；同时引擎运行时 SHALL 拒绝激活非 `2`/`3` 层。

#### Scenario: 加载含 layers["1"]、layer 1 动作引用与历史 gesture 的旧配置幂等迁移至 v15
- **GIVEN** 一份 `version: 14` 配置，包含 `global` 与场景的 `layers["1"]`、仅含 `gesture` 的键条目、`power.hold = .layerMomentary(1)`、`menu.double = .layerToggle(1)`、含 `.layerToggle(1)` 步骤的宏，以及用户自定义的 `power.double = macro("since1996")`、`volUp.hold`、`ok.hold` 与层 2/层 3 绑定
- **WHEN** 解码并连续两次调用 `migrateConfigIfNeeded`，再向引擎注入手工构造的 `.layerToggle(1)`
- **THEN** 解码零报错、版本升至 `15`、两次迁移结果完全一致；全部 `layers["1"]`、层 1 动作引用与变空键记录均被清除且空 profile 保留；用户自定义的非层 1 绑定与层 2/3 绑定 100% 保留；运行时手工注入的 `.layerToggle(1)` 被安全忽略不进入层 1
