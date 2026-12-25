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

完成 AgentController V1.2.1 交互与核心体验修复：彻底移除不适配实机单键上报的 OK 组合键与层 1 引用、修复生效场景下继承槽位编辑与方向键长按/双击完整生命周期、按 macOS 内核边界如实收口安全输入模式（含语音全链路/空预卷与首帧前配对停流与有序 UI 通知、无 Tap 独立探测、支持强制重装且防无限重试的写前校验收敛式设备协调、屏底可用键浮层）、修复菜单栏气泡与屏底提示条首帧定位及同步退场，并消除终端/浏览器复合场景切换时的双气泡闪烁、等待期旧宏/跨阶段语音策略混用与轮询抖动。

**成功标准**：
1. OK 组合键运行时代码、`OKComboHintView`、检查器第 4 槽、舞台「按住 OK 组合」标签、内置预设 `layers["1"]`、`KeyBinding.gesture` / `MappingSlot.gesture`、层 1 动作入口及关联 Markdown spec/plan/文档条目全部清除；`MappingConfig.currentVersion` 升至 `15`，v14→v15 前向迁移幂等清理 `layers["1"]`、`.layerMomentary(1)`/`.layerToggle(1)`（含宏步骤），先将空 `layers` 字典归一化为 `nil` 再清除变空键条目且无损保留其余自定义绑定；系统功能菜单高危项「按住 OK 3 秒确认」完整保留。
2. 非全局生效场景下编辑 `[继承]` 或存在回退动作的槽位：选「无」按「移除覆盖后是否仍有有效回退动作」决定写入 `Action.none` 或 `nil`，支持一键恢复继承，行尾提供快捷改全局入口；独立编辑弹窗切至全局时整窗统一绑定局部 `activeEditingProfileID` 且绝不污染主映射页视图范围、`selectedKey` 或实时 `activeScene`；层 2 退出提示由结构化 `LayerState` 与单一解析器 `ControlModeExitHint.resolve` 统一驱动 HUD、键表与屏底提示条。
3. 方向键基础态短按维持原生光标保护；使用统一 `effectiveAction(_:)` 判定（消除 Swift `Action?` 与 `Optional.none` 歧义），未绑定有效长按与双击的方向键维持零延迟原生直通与连发；已绑定长按或双击（含仅绑双击无长按的 75ms 按住连发）时在基础态正常触发；跨外部应用切换同步无条件取消上一激活代际的全部引擎定时器（含独立逃生定时器 `escapeSeq`）、通过绑定自带 `activationEpoch` 过滤尚未在主线程开始执行的旧动作与旧语音短按闭包，并保留 `nativeHeld` 配对零卡键。
4. Secure Input 开启保护态（`.secureInputBase`）下，方向/OK/音量±（及 Google 静音）维持系统原生、其余 `relayTable + silentUsages` 键静默映为 `F21`、`IOHIDOnlyFilter` 放行空集；即使 `makeTap()` 失败，Secure Input 探测仍独立启动以驱动 `VoiceBridgeApp` 全链路阻断（新 ATVV、预卷 `pendingHoldGate`、空预卷到期等待首帧、未首帧会话取消并配对 `sink.streamStopped()` 且在 `sessionQueue` 内按序派发 `onVoiceActive` 防 `true/false` 倒序、物理短按与主线程复检，仅保留 `sessionEngaged == true` 已启动录音的松手收尾）；`TapEngine` 通过**写前代际校验 + 支持 `forceReinstall` 且严格三分支收口的收敛式串行协调器**执行所有安装/切换/卸载（过期任务零写入、系统唤醒/缺失重装可穿透已收敛缓存、同代际失败交由周期健康检查杜绝无限立即重试、仅代际变更时立刻再协调、严格遵守 `modeTransitionLock → stateLock → hidutilLock` 锁序、`hidutilLock` 内先恢复旧设备 `savedForeign` 再转移新设备），失败/卸载/停止同步清空 `installedMode` 与 `installedDeviceIdentity`；同步退出非基础态并在屏底展示仅含真实可用原生键的非抢焦浮层；暂停态（`.secureInputPaused`）最高优先全静默。
5. 菜单栏气泡与屏底提示条基于常驻值类型内容视图先去重、再脱离活动动画完成离屏有效测宽与 `CATransaction` 帧提交，再经 4 态机与单调 `animationGeneration` 以整窗级 `NSAnimationContext` 同步淡入淡出，无错位首帧、无分层退场、无重入卡态或误隐藏。
6. 切入复合宿主（终端 / 浏览器 / WebApp）时，在 `0ms` 同步完成引擎输入归属切换并将完整不可变 `VoiceRoutingSnapshot`（含策略、短按动作、工具配置与 `activationEpoch`）经单向锁序一次提交至 `VoiceBridgeApp.sessionQueue`（在途物理按压含 `AUDIO_START` 到达前窗口、长按预卷与未首帧会话均受快照一致性保护，快照实质变更时立刻作废该按压后续启动资格并中止未启动的预卷与未首帧会话且配对清理，已 `sessionEngaged` 录音保持原快照配对收尾，无 HID 按压的独立 ATVV 路径不受影响），UI 场景通知与气泡则由激活定型状态机等待首轮探测（`< 250ms`）一次发布（独立非阻塞队列 `250ms` 宿主兜底，迟到结果一律落终态 `.settled`）；等待期 Hook/配置热更新不复用旧快照；非新鲜重算在单次 `sceneLock` 临界区内完成绝不回写旧快照；`ps` 管道读超时一律判为探测失败返回 `nil`；按宿主保留 `sawClaudeProcessInHost` 清理跨切窗已退出 Claude Hook；轮询 1–2 次失败防抖、第 3 次连续失败覆写干净宿主快照回退。
7. `./build.sh` 编译通过，全量 `--self-test` 与零 Emoji 校验全绿，旧冲突与编译阻断自测按完整对照清单准确替换、核心回归断言全部保留。

## 非目标

- 不为多键上报遥控器保留 OK 组合键或层 1 兼容层/隐藏入口。
- 不在 Secure Input 下尝试通过 `hidutil` 重映射小米返回键 `0x07:0xF1`（已有实机铁律 `KeyRemapper.swift:31` / `CLAUDE.md:57` 确认 `0xF1` 超出标准键盘范围、`hidutil` 不认且系统忽略），也不引入菜单栏快捷宏或 BLE 非 HID 补位触发。
- 不修改系统功能菜单高危项（退出当前 App / 锁屏 / 显示器睡眠）的「持续按住 OK 3.0s 确认」机制。
- 不中断已经在主线程 `ActionRunner` 中开始逐字符执行的宏（跨应用激活代际过滤覆盖尚未开始执行的主线程排队动作）。
- 不删除 `Presets.coreGestures` 中的层 2 与层 3 绑定（仅剥离其中的 `layers["1"]`）。
- 不改动 `.spec-dev/` 下已归档的历史静态 HTML 原型文件，仅清理 Markdown spec/plan 与根目录文档中的受影响条目。
- **不可接受的结果**：
  1. 清理 OK 组合键时误删系统功能菜单 3.0s 按住 OK 确认、层 2/3 功能或丢失旧 `config.json` 中非层 1 的用户自定义宏/快捷键，或遗留 `layers: {}` 空键污染覆盖计数。
  2. 独立编辑弹窗切至全局视图时出现标题/舞台/重置按钮与检查器目标不一致，或污染主映射页 `mappingViewScope`、`selectedKey` 或实时 `activeScene`。
  3. 在 `Action?` 上误写 `!= .none` 导致 `Action.none` 被当作有效动作；或仅绑定双击的方向键长按被吞；或未绑定长按/双击的方向键失去原生连发；或跨应用切换后旧 App 已排队主线程动作、旧语音短按（含切代间隙松开）或独立逃生定时器在新 App 执行，或造成原生方向键卡键。
  4. Secure Input 保护态或暂停态下，预卷长按、空预卷到期等待首帧期间、未首帧会话（含遗漏 `sink.streamStopped()` 或迟到 `onVoiceActive(true)` 覆盖 `false`）、Tap 创建失败场景、实体语音短按或新 ATVV 会话绕过门控；或过期安装任务在 B 已提交后仍向 A/B 产生写入；或内部缓存成功但系统实际映射缺失时无法重装；或旧设备持续恢复失败陷入无界立即重试循环；或被迫卸载后残留虚假安全提示。
  5. 菜单栏气泡在 `.showing` 同快照重入卡死于 `.showing`、在 `.hiding` 无效测宽破坏原隐藏回调，或在快速 `show -> hide -> show` 中被旧完成回调误隐藏。
  6. 切入普通桌面 App 引入探测延迟；实体按压至 `AUDIO_START` 之间跨快照替换仍用新策略立即触发旧按压，或语音预卷/首帧出现旧策略配新工具或已切 `.disabled` 仍继续触发；反向取 `voiceRoutingLock` 产生死锁；`ps` 读管道超时被误判为成功空数组 `[]`；或同代际 Hook 锁外旧快照覆写最新失败回退结果。

## 关键决策

### 1. OK 组合键彻底移除与 v14→v15 前向迁移（用户明确决定）
- **删除范围**：运行时 OK 组合与层 1 状态逻辑（`MappingEngine` / `TapEngine` / `TapRoute.okDown`）、`OKComboHintView` 浮层与 `GUIAppDelegate` 接线、`KeyInspectorView` 第 4 槽与 `okComboTriggerRoleRow`、`RemoteAnnotations.AnnotationLayer.layer1`、`ActionPicker` 层 1 菜单项、内置预设与默认配置中的 `layers["1"]`、`KeyBinding.gesture` 与 `MappingSlot.gesture`（含 `AppModel.swift:522`、`ProfilePage.swift:688-689`、`Presets.swift:692`、`MappingDetailView.swift:243` 等全部引用）、`modeDisplayName(1)`/`layerBadgeText(1)` 及 `HintBarCatalog` 层 1 退出分支。
- **精确迁移契约（`MappingConfig.currentVersion = 15` / `migrateConfigIfNeeded(_:)`）**：
  - 保留 v1–v14 既有历史迁移规则（删除 v13/v14 代码中对已移除字段 `KeyBinding.gesture` 的引用）；无损承诺限定在 **v14 → v15 增量**，且默认配置、GUI 加载、CLI 加载与配置导入四条入口一致并幂等。
  - v14 → v15 增量：① 删除所有 profile 中各键的 `layers["1"]`；② 递归清理所有 profile 中 `tap`/`hold`/`double`/剩余 `layers` 及 `macro` 步骤内指向层 1 的 `.layerMomentary(1)` / `.layerToggle(1)`（宏步骤剔除后若步骤为空则清空该槽位）；③ **先将空 `layers` 字典（`layers?.isEmpty == true`）归一化为 `nil`**，再清除 `tap`/`hold`/`double`/`layers` 全为 `nil` 的空 `KeyBinding`（覆盖仅含 `layers["1"]`、原本为 `layers: {}`、递归清理后仅剩空字典及仅含旧 `gesture` 解码变空的键），同时保留空 profile 字典不删除场景列表。
  - **运行时防幽灵层兜底**：`MappingEngine.perform` 对 `.layerMomentary(n)` / `.layerToggle(n)` 显式校验 `n == 2 || n == 3`，拒绝进入层 1 或其他非法层并记录日志。

### 2. 生效场景继承槽位编辑、`Action.none` 逐槽语义与结构化层退出提示（用户明确决定）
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

- **覆盖计数、详情来源与结构化 `LayerState` 统一退出提示**：
  - `overrideKeyCount` 与场景列表统计 `config.profiles[profile]` 中非空键记录数（显式禁用 `Action.none` 计为 1 个专属覆盖键，恢复最后一个覆盖后计数减 1）。
  - `MappingDetailView` 的「更多」列 `SourceTag` 严格按**实际展示的非 `Action.none` 层槽位**计算。
  - `MappingEngine` 定义结构化层状态快照 `struct LayerState: Equatable, Sendable { let effectiveLayer: Int; let lockedLayer: Int; let momentaryLayer: Int?; let momentaryOwner: RemoteKey? }`，在 `recomputeLayer()` 中按**完整 `LayerState` 变化**发布 `onLayerStateChanged?(LayerState)`（即便 `effectiveLayer` 数值未变如锁定层 2 上叠加瞬时层 2 也会通知；既有 `delegate?.layerChanged(Int)` 仍在 `effectiveLayer` 变化时兼容触发）。
  - 单一纯函数 `ControlModeExitHint.resolve(config:profile:model:layerState:)` 供 `OverlayCenter.controlModeRows`、顶部控制模式 HUD 横幅及屏底 `HintBarCatalog.hints(forLayer: 2, ...)` 三处共同复用，按**松开后的实际目标层**决定文案：
    - 若 `layerState.momentaryLayer == 2` 且 `let owner = layerState.momentaryOwner`：
      - `layerState.lockedLayer == 0` → 提示「松开 `<owner>` 退出」（松开回基础层 0）；
      - `layerState.lockedLayer == 3` → 提示「松开 `<owner>` 回导航模式」（松开回锁定层 3）；
      - `layerState.lockedLayer == 2` → 松开仍留在锁定层 2，按下方锁定层 2 规则展示真实退出方式！
    - 否则（锁定层 2）：检查该机型退出键（`tv`/`star`/`inputSource`）在层 2 的实际解析结果（`binding.layers?["2"] ?? binding.tap`）；仅当等于 `.layerToggle(2)` 时展示「再按 `<退出键>` 退出」，若已被 `Action.none` 禁用或改绑其他动作，统一展示逃生提示（`长按 菜单/YouTube 退出`）。
- **快捷改全局与独立弹窗一致性**：
  - `KeyInspectorView` 新增 `onEditGlobal: (() -> Void)? = nil`；当 `profile != "global"` 且 `res.source == .inherited` 且 `onEditGlobal != nil` 时，行尾在与 `[专属]` 恢复按钮相同的 `22×22` 位置渲染 `globe` 按钮（保持 `0.0px` 高度不变）。
  - 主映射页传入 `{ model.mappingViewScope = .global }`（保持 `model.selectedKey` 不变）。
  - `StandaloneProfileEditorSheet` 维护弹窗局部 `@State private var editingGlobal = false` 与统一派生 `activeEditingProfileID = editingGlobal ? "global" : profileID`，标题/Logo/徽章（含 `返回「<原场景名>」` 按钮）、宽/窄 `RemoteStageView`、`NarrowRemoteKeyMatrix`、`KeyInspectorView`（全局态不传 `onEditGlobal`）及「重置为预设」按钮全部绑定同一 `activeEditingProfileID`，全程不修改 `model.mappingViewScope` / `model.selectedKey` / `model.activeScene`。

### 3. 方向键长按/双击与跨激活同步输入归属（含绑定自带代际与逃生定时取消）（代理工程裁决 + 既有约束）
- **动态直通**：`MappingEngine.publishTapRoute()` 使用 `effectiveAction` 判定 `hasEffectiveHold = (effectiveAction(b?.hold) != nil)` 与 `hasEffectiveDouble = (config.settings.doubleMs > 0 && effectiveAction(b?.double) != nil)`，仅当 `!hasEffectiveHold && !hasEffectiveDouble` 时将方向键纳入 `nativeDirections`。`doubleAction(for:)` 放行 `.up/.down/.left/.right`（继续屏蔽 `.back`）。
- **无有效长按的持续按压处理**：
  - 层 0 方向键仅绑有效 `double`（`effectiveAction(b?.hold) == nil`，含 `hold == nil` 与 `hold == Action.none`）时，按住达 `holdMs` 置 `holdFired = true`，立即输出一次原生方向键并每 `75ms` 连发原生方向键直至松开或状态取消，松开时结束连发而不进入 `waitingDouble`。
  - 非方向、非返回键在 `effectiveAction(b?.hold) == nil` 时，`onHoldTimer` 不置 `holdFired = true`，松开仍正常走 `tap`。
- **同步外部激活边界、主线程排队动作代际过滤与逃生定时取消**：
  - `MappingEngine` 维护线程安全的单调激活代际 `activationEpochLock: OSAllocatedUnfairLock<UInt64>`（`currentActivationEpoch() -> UInt64`）。
  - **跨外部应用激活（`MappingEngine.switchActiveProfileForExternalActivation(_ bundleID: String?) -> UInt64`）**：通过 `dispatchSync` 在引擎串行队列上**同步完成**并返回新递增的 `activationEpoch`（生产引擎队列只向主线程异步派发 `mainDispatch`，不反向同步等主线程；测试注入的同步调度器直接就地执行），方法返回前原子完成：
    1. 递增 `activationEpoch`；
    2. **无条件**作废上一激活代际的全部 `.waitingDouble`（`seq &+= 1, phase = .idle`）、全部 `.down` 引擎按压/hold/连发定时器（`seq &+= 1, phase = .consumed`，若持有 `momentaryOwner` 保留松开回落清理）以及**独立全局逃生定时器（`escapeSeq &+= 1`）**——无论前后两个 App 是否同解析为 `"global"`、是否继承相同全局宏，或是否处于浮层捕获（无键 `.down` 状态）；
    3. 更新 `activeBundleID`/`activeOverlay` 并同步发布新 `tapRoute`。
  - **主线程已排队动作与语音短按的绑定代际过滤**：
    - `MappingEngine.runAction(_:)` 投递 `mainDispatch` 时捕获当前 `epoch = currentActivationEpoch()`，主线程闭包实际调用 `runner.run(action)` 前复检 `currentActivationEpoch() == epoch`，过期则丢弃并记日志；
    - `VoiceBridgeApp` 实体语音短按在 `sessionQueue` 内直接从按压锁存的不可变快照（`physicalPressSnapshot`）取出 `(action, bindingEpoch = snapshot.activationEpoch)`（**绝不重新读取 `engine.currentActivationEpoch()`**），在 `DispatchQueue.main.async` 调 `km?.runner.run(action)` 前同时复检 `!voiceApp.isActionExecutionBlocked && km?.engine.currentActivationEpoch() == bindingEpoch`，过期或被阻断即丢弃。
  - **同应用内变化（`_setConfig` / `recomputeLayer` / 同代际宿主→子场景升级）**：取消全部 `.waitingDouble`，并对 `.down` 中有效绑定或所在层已变化的键作废在途 hold/连发定时器并置 `.consumed`（保留 `momentaryOwner` 清理）。
  - **`TapEngine.nativeHeld` 配对**：在常规应用切换/切层/配置更新时保持不动，确保已发原生 `keyDown` 必配对原生 `keyUp`（零卡键）；暂停、断连、重建 tap 与进入 Secure Input 时由 `releaseNativeHeld()` 补发原生 `keyUp`。

### 4. 安全输入模式（Secure Input）防误触收口、语音全链路（含空预卷首帧门控/有序 UI 通知/无 Tap 探测）与收敛式设备协调（用户明确决定 + 硬件实证）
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
| `.secureInputBase` | `home/menu/tv/power` + 语音 F5 → F21；方向/OK/音量± 原生 | `home/playPause/power` + 语音 → F21；方向/OK/音量±/静音 原生 | `[]`（应用丢弃全部直读键，不转发执行） | **全链路阻断**（新 ATVV、预卷 `pendingHoldGate`、空预卷等待首帧与未首帧会话配对停流及有序 `onVoiceActive(false)`、短按与主线程复检）；仅保留 `sessionEngaged == true` 已首帧激活录音的松手收尾 |
| `.secureInputPaused` | 全部 11 中转键 + 语音 F5 → F21（最高优先） | 全部 11 中转键 + 语音 → F21（最高优先） | `[]` | **全链路阻断**；仅保留 `sessionEngaged == true` 已首帧激活录音的松手收尾 |
| `.secureInputPassthrough` | 仅语音 F5 → F21，其余原生透传 | 仅语音 (`0x0C:0x0221`, `0x07:0x3E`) → F21，其余原生透传 | `[]` | 正常放行（关闭安全输入保护） |

- **语音全链路门控、空预卷首帧边界、配对停流与无 Tap 独立探测**：
  - **独立于 Tap 创建**：`TapEngine.start()` 即使 `makeTap()` 失败（例如辅助功能未授权），仍 MUST 在 `healthQueue.sync` 内执行初次 `secureInputProbe()`、同步触发 `onVoiceSecureBlockChanged?(secure && takeoverEnabled)` 并启动 `startSecureTimerOnce()`（此时因无 tap 不安装 `hidutil`、`publishedSecureTip` 保持 `false`，但 `VoiceBridgeApp` 安全输入门控仍全程生效）。
  - **区分 `sessionEngaged` 与 `triggered`，并统一空预卷到期的首帧激活边界**：
    - `sessionEngaged: Bool` 仅在收到实际音频帧（预卷非空回放或首个 `atvvAudioFrame`）并真正执行 `engageMicAndTriggerIfPendingLocked()` 时置 `true`（覆盖 CLI 仅转发音频不触发语音工具模式），同时清 `physicalPressSnapshot = nil`（已激活录音的按压绝不再在松手时退回短按分支，即便远端先于松手结束流或中途更换快照）；`triggered: Bool` 仅在 `doTrig == true` 触发语音工具热键时置 `true`，确保 `triggerEndHandler()` 严格配对。
    - **长按门控 `completeHoldGateIfStillPending(token:)` 规则**：长按阈值到期仅代表长按资格成立——若 `preRollFrames` 非空，立即调 `beginImmediateSessionLocked()` + `engageMicAndTriggerIfPendingLocked()`（置 `sessionEngaged = true`）并回放预卷帧；若 `preRollFrames` **为空**，仅调 `beginImmediateSessionLocked()`，**保持 `sessionEngaged == false`、延迟切麦与热键触发直至第一帧 `atvvAudioFrame` 到达**（若在等待第一帧期间进入保护/暂停态或发生快照变化，直接走未首帧配对清理，零切麦、零热键触发、绝无热键未释放风险）。
  - **严格有序的 `onVoiceActive` 派发（杜绝 `true`/`false` 倒序）**：所有 `onVoiceActive(Bool)` 通知均在 **`sessionQueue` 内按状态变更发生的确切顺序**向单一串行通知通道（`voiceActiveNotifyDispatch`，生产默认 `DispatchQueue.main.async`，单测可注入有序收集器）异步入队，绝不在退出 `sessionQueue` 后无序补发 `true`。
  - **`VoiceBridgeApp` 完整阻断生命周期（`sessionQueue` 内原子执行）**：
    - 区分带预期开麦令牌的 `ATVVBridge.cancelPendingMicOpen(expectedToken:)`（仅在 `pendingMicOpenToken == expectedToken` 时清空暂存开麦，绝不停止活动流也不误清后续有效按压的开麦请求）与绑定流代际的 `ATVVBridge.requestStopStream(reason:expectedStreamGeneration:)`（校验流代际后停流发 `MIC_CLOSE` 并清 `pendingMicOpenToken`）。
    - `secureInputBlocked = true`、`suspended = true` 或 `keyLearnActive = true` 时（三类阻断态共享同一原子规则）：
      1. 若 `pendingHoldGate`：先捕获 `let streamGen = sessionStreamGeneration`，立刻中止预卷（清预卷帧、作废令牌、释放继承还麦、`sessionIgnored = true`、清 `pendingGateSnapshot`、`sessionOwnerPressGeneration = nil`、`sessionStreamGeneration = nil`），发 `onRequestStopATVV(reason, expectedStreamGeneration: streamGen)`；
      2. 若 `sessionActive && !sessionEngaged`（`AUDIO_START` 或空预卷到期已调 `beginImmediateSessionLocked()`，但首帧尚未执行 `engageMicAndTriggerIfPendingLocked()`）：
         - 先捕获 `let streamGen = sessionStreamGeneration`，清空 `pendingMicSwitch = false`、`pendingTrigger = false`、`sessionSnapshot = nil`、`sessionOwnerPressGeneration = nil`、`sessionStreamGeneration = nil`；
         - **若 `sessionForwardAudio == true`，立刻配对调用一次 `sink.streamStopped()`**；
         - 若 `sessionSwitchedMic == true`（继承自待还麦窗口），立即调用 `micRestoreHandler()`；
         - 清零全部会话锁存（`sessionActive = false`、`sessionIgnored = true`、`sessionForwardAudio = false`、`sessionSwitchedMic = false`、`sessionTrigger = false`、`triggered = false`、`sessionEngaged = false`），在 `sessionQueue` 内按序入队 `onVoiceActive(false)` 并通知 `onRequestStopATVV(reason, expectedStreamGeneration: streamGen)`；此后迟到 `atvvAudioFrame` 丢弃不写入 `sink`，迟到 `atvvVoiceStopped` 不重复调用 `sink.streamStopped()`；
      3. 若 `physicalVoiceDown == true` 且当前按压未拥有已首帧激活会话（`!(sessionEngaged && currentPhysicalPressGeneration != nil && sessionOwnerPressGeneration == currentPhysicalPressGeneration)`）：同步清 `physicalPressSnapshot = nil`、置 `physicalPressInvalidated = true`（若进入 `suspended`/`secureInputBlocked` 同步清 `physicalPressStayedInKeyLearn = false`；持续按住期间均拒绝启动，松手或异常断连时清 `false` 并按规则开启 `600ms` 尾窗）；
      4. **无论 `physicalVoiceDown` 为 `true` 或 `false`（覆盖逆序 `MIC_REQUEST` 先于 `HID keyDown` 到达与无 HID 独立 ATVV）**：只要第 1/2 步未调用 `onRequestStopATVV` 且当前无活动会话（`!pendingHoldGate && !sessionActive`），一律捕获 `let cancelToken = micEligibilityEpoch`、递增 `micEligibilityEpoch &+= 1` 并异步调用 `onCancelPendingMicOpen(cancelToken)`（`ATVVBridge.cancelPendingMicOpen(expectedToken: cancelToken)`），确保已暂存的 `pendingMicOpenToken` 绝不跨阻断态复活；同样地，`applyVoiceMode(forwardAudio: false, triggerVoiceTool: false)` 在无活动会话（`!pendingHoldGate && !sessionActive`）时亦捕获并递增 `micEligibilityEpoch` 调用 `onCancelPendingMicOpen(cancelToken)`（若在 `pendingHoldGate` 中关闭则按第 1 步捕获流代际中止并停流）；
      5. **若 `sessionEngaged == true`（已首帧激活的正式录音）**：因 `sessionActive == true` 不进入第 4 步，且**严禁**对拥有该录音的按压置 `physicalPressInvalidated`、**严禁**执行 `abortUnengagedSessionLocked()`、**严禁**因保护/暂停/学习态进入调用 `onRequestStopATVV`（松手前保持 `stops == 0`、`triggerEnds == 0`、零提前 `MIC_CLOSE`），完整保留录音直至正常松手停流（`sink.streamStopped()`）、还麦、清空 `sessionEngaged = false` / `sessionSnapshot = nil` / `sessionOwnerPressGeneration = nil` / `sessionStreamGeneration = nil` 与 `triggered == true` 时的 `triggerEndHandler()` 配对。
    - `shouldAcceptATVVSession`、`atvvVoiceStarted()`、`completeHoldGateIfStillPending(token:)` 与 `handlePhysicalVoiceKey` 短按分支全部校验 `!_suspended && !_secureInputBlocked && !_keyLearnActive`。
    - **首帧激活门控严禁误伤已激活录音的后续音频帧**：`atvvAudioFrame()` 中的阻断检查与 `engageMicAndTriggerIfPendingLocked()` 仅在 `!sessionEngaged` 时执行——
      ```swift
      if !sessionEngaged {
          guard sessionActive else { return }
          guard !_suspended && !_secureInputBlocked && !_keyLearnActive else {
              abortUnengagedSessionLocked()
              return
          }
          engageMicAndTriggerIfPendingLocked() // 内部置 sessionEngaged = true
      }
      ```
      已进入 `sessionEngaged == true` 的录音在收到后续帧时绝不进入 `abortUnengagedSessionLocked()`，确保 `triggered` 不被清零，松手时仅在 `triggered == true` 情况下严格配对执行一次 `triggerEndHandler()`（仅转发音频模式维持 `triggerBegins == 0 && triggerEnds == 0`）。
- **写前代际校验 + 支持 `forceReinstall` 的三分支收敛式协调器 + 设备所有权保护**：
  - 沿用 `TapEngine` 250ms 轮询 × 连续 2 次命中进入防抖（进入约 250–500ms 检测窗口，退出 0ms + 前台/焦点切换即时复检）；确认进入 `.secureInputBase` 时同步退出非基础态（`lockedLayer = 0`、`momentaryLayer = nil`、关闭活动浮层与 `MouseMode`）。
  - **严格锁序**：延续并严守 `modeTransitionLock → stateLock → hidutilLock`，**绝对禁止**持有 `hidutilLock` 后反向获取 `stateLock`。
  - **`hidutilLock` 内统一设备所有权转移规则（绝不覆盖未恢复的旧设备 `savedForeign`）**：
    - `KeyRemapper.install(mode: MappingMode, device: DeviceIdentity, ...)` 与 `KeyRemapper.switchDevice(to: DetectedRemote, mode: MappingMode, ...)` 均显式接收不可变 `(mode, device)` 参数，并返回实际写入结果 `(installedOK: Bool, actualMode: MappingMode, actualDevice: DeviceIdentity)`。
    - 在 `hidutilLock` 内，若 `installedMatching != nil && installedMatching != device.matching`：**禁止直接覆写 `savedForeign` 与 `installedMatching`**，必须先对旧 `installedMatching`（设备 A）执行完整卸载/恢复（写回 A 的 `savedForeign`），仅当 A 恢复成功后才读取并保存 B 的 `savedForeign`、更新 `RemoteIdentity` 并向 B 安装映射；若 A 恢复失败则保留 A 的 `savedForeign` 与所有权并返回 `(installedOK: false, actualMode: ..., actualDevice: A)`。
  - **写前校验 + `forceReinstall` + 严格三分支收口（`reconcileMappingOnHealthQueue(expectedEpoch:forceReinstall:)`）**：
    - `TapEngine` 在 `stateLock` 内维护单调递增 `mappingStateEpoch: UInt64`、`targetMode`、`targetDeviceIdentity`（`(model, vendorID, productID)`）、`installedMode`、`installedDeviceIdentity` 与 `publishedSecureTip`；每次目标变化递增 `mappingStateEpoch` 并更新目标，再向串行 `healthQueue` 投递协调任务。
    - **Step 1 写前校验（先于 `forceReinstall` 与任何 `hidutil` 写入！）**：进入 `reconcileMappingOnHealthQueue(expectedEpoch:forceReinstall:)` 先读 `stateLock`——
      1. 若 `expectedEpoch != nil && expectedEpoch != mappingStateEpoch`：**立刻返回，对任何设备产生零 `hidutil` 写入**（即便 `forceReinstall == true` 也必须被过期代际拦截）；
      2. 若当前无活动 tap 或已停止：走 `commitUninstallAndRevokeTipLocked()`；
      3. 仅当 **`!forceReinstall`** 且 `mappingInstalled && installedMode == targetMode && installedDeviceIdentity == targetDeviceIdentity` 时作为已收敛快速返回；系统唤醒、`HealthMonitor` 检测到 `mappingPresent() == false` 调用 `reinstallMapping` 及手动体检修复一律传入 **`forceReinstall: true`**，穿透缓存强制重装！
    - **Step 2 执行不可变目标写入**：释放 `stateLock` 后，携带 Step 1 读取的 `(epoch, mode, device)` 调用 `KeyRemapper.install(mode: mode, device: device)`（含跨设备所有权安全转移）。
    - **Step 3 严格三分支收口（消除恢复失败无界自旋）**：再次进入 `stateLock` 按以下三分支互斥处理：
      - **分支 1（`epoch != mappingStateEpoch`，写入期间目标再变）**：清 `installedMode = nil`、`installedDeviceIdentity = nil`、`mappingInstalled = false`（撤回 `publishedSecureTip` 若为 `true`），并**立即在 `healthQueue` 重新调度一次 `reconcileMappingOnHealthQueue(expectedEpoch: nil, forceReinstall: false)`** 收敛至新目标；
      - **分支 2（`epoch == mappingStateEpoch && !installedOK`，同代际安装或旧设备恢复失败）**：保留 `KeyRemapper` 内旧设备真实所有权与 `savedForeign`，清空 `installedMode = nil`、`installedDeviceIdentity = nil`、`mappingInstalled = false`，上报 `onMappingState?(false)` 并撤回 `publishedSecureTip = false`，**绝不立即重新调度**（交由既有 30s `HealthMonitor` / `healthCheck` 周期重试，彻底避免无界立即重试循环）；
      - **分支 3（`epoch == mappingStateEpoch && installedOK`，同代际写入成功）**：校验 `actualMode == targetMode && actualDevice == targetDeviceIdentity` 后提交 `installedMode = actualMode`、`installedDeviceIdentity = actualDevice`、`mappingInstalled = true`，上报 `onMappingState?(true)` 并按 `desiredTip = (actualMode == .secureInputBase)` 差量广播 `onSecureInputChanged?(desiredTip)`。
    - **全部卸载/停止入口**（`healthCheck` 无法恢复被迫卸载、`recoverDisabledTap` 被迫卸载、`stop()`）统一经 `commitUninstallAndRevokeTipLocked()` 同步清空 `installedMode = nil`、`installedDeviceIdentity = nil`、`mappingInstalled = false`，上报 `onMappingState?(false)`，并在 `publishedSecureTip == true` 时立刻撤回 `onSecureInputChanged?(false)`。
- **屏底非抢焦可用键浮层与文案**：
  - `HintBarCatalog.visible(overlayActive:layer:secureInput:)` 改为 `overlayActive || layer != 0 || secureInput`，遵守 `model.showHintBar` 且 `showHintBar` 开关变动即时触发 `overlayCenter.refreshIdleHintBar()`。
  - `SecureInputTips.hintBarItems` 仅展示真实可用的内核原生键（零 Emoji、零虚构 IOHID 宏/返回删除）：
    - 小米/通用：`[↑↓←→] 移动光标` · `[OK] 确认` · `[+ -] 调音量` · `安全输入中 · 其他键已暂停`
    - Google：`[↑↓←→] 移动光标` · `[OK] 确认` · `[+ - 静音] 音量/静音` · `安全输入中 · 其他键已暂停`
  - 同步更新 `GeneralPage`、`StatusIssue` 与 `CLAUDE.md` 安全输入文案。

### 5. 菜单栏气泡与屏底 HintBar 4 态渲染与重入安全协议（代理工程裁决）
- **4 态生命周期**：`FloatingBadgeController` 与 `OverlayCenter` 提示条均维护 `hidden` / `showing` / `visible` / `hiding` + 单调 `animationGeneration: UInt64`。
- **严格操作顺序（先去重 → 再离屏测宽校验 → 最后改代际与提交帧）**：
  1. `FloatingBadgeContentView`（及 `HintBarContentView`）改为常驻值类型视图，彻底删除 `if state.isVisible`、SwiftUI 内部 `.transition`/`.animation` 与 `SpeechBubbleShape.animatableData`。
  2. **无操作去重最先执行**：在 `show()` 入口、**递增 `animationGeneration` 之前**，若 `(visibilityPhase == .visible || visibilityPhase == .showing) && lastRenderSnapshot == snapshot`，直接返回（绝不使 `.showing` 完成回调失效）。
  3. **离屏同步测宽与有效尺寸校验**：使用独立离屏测量视图（不干扰当前 `.hiding` 面板与旧代际）同步测量并校验有效尺寸（宽 `> insets.leading + insets.trailing` 且高 `> insets.top + insets.bottom`）；退化为 0 时直接放弃展示且**不递增 `animationGeneration`**（原 `.hiding` 完成回调仍正常 `orderOut(nil)` 置 `.hidden`）。
  4. **最终帧提交与状态迁移**：尺寸有效后，经 `bubbleLayout` 计算 `windowFrame` 与可行范围内 `tailCenterX`（常规对齐图标中心，靠屏幕左右边缘夹紧至 `[cornerRadius + tailWidth/2 + 4, bubbleWidth - (cornerRadius + tailWidth/2 + 4)]`），同步更新 `host.rootView` 并 `layoutSubtreeIfNeeded()`，在 `CATransaction(disableActions: true)` 内 `panel.setFrame(layout.windowFrame, display: true)` 并记录 `lastRenderSnapshot = snapshot`：
     - `.hidden` → 递增 `animationGeneration = gen`，置 `alphaValue = 0`、`orderFrontRegardless()`、置 `.showing`，`NSAnimationContext`（普通 `0.16s easeOut` / 降低动态效果 `0.08s`）动画 `alphaValue -> 1.0`，完成回调验代际后置 `.visible`。
     - `.hiding` → 递增 `animationGeneration = gen`（作废旧隐藏回调防误 `orderOut`），置 `.showing`，动画 `alphaValue -> 1.0`，新完成回调验代际后置 `.visible`。
     - `.showing`（不同快照）→ 递增 `animationGeneration = gen`，保持 `.showing`，以新完成回调承接 `alphaValue -> 1.0` 至 `.visible`。
     - `.visible`（不同快照）→ 在 `CATransaction(disableActions: true)` 内原子更新帧与内容，保持 `.visible` 与 `alphaValue == 1.0`。
  5. `hide()` 仅在 `.visible`/`.showing` 生效：递增 `animationGeneration = gen`、清 `lastRenderSnapshot`、置 `.hiding`，`NSAnimationContext`（普通 `0.18s easeIn` / 降低动态效果 `0.08s`）动画 `alphaValue -> 0.0`，完成回调验代际后 `orderOut(nil)` 并置 `.hidden`。
- **面板抑制与 `flashUntil` 协同**：`flash()` 在 `suppressedByPanel == true` 时不写入过期 `flashUntil`（或清理现有 `flashUntil`），避免关闭状态面板后阻断 `refresh()`。

### 6. 复合宿主场景双通道分离、不可变语音路由快照（含按压至 AUDIO_START 窗口作废）、首轮定型状态机与单锁容错（用户追加需求 + 代理工程裁决）
- **输入路由通道与 UI 通知通道分离 + 不可变 `VoiceRoutingSnapshot` 跨阶段一致协议**：
  - `KeyMapperApp` 拆分两条独立通道：
    1. **`onInputRoutingSceneChanged: ((ResolvedScene, UInt64) -> Void)?`**（携带本次同步激活/升级后的 `activationEpoch`，切入复合宿主在 `0ms` 立刻按新宿主提交，首轮定型/升级/配置变更后即时更新，即便 UI 场景去重也保证输入与语音路由同步）；
    2. **`onActiveSceneChanged: ((ResolvedScene) -> Void)?`**（驱动 `AppModel`、`OverlayCenter` 与菜单栏气泡；普通桌面 App `0ms` 发布；复合宿主在 `.awaitingFirstProbe` 期间延迟，直至首轮探测完成或 `250ms` 兜底，并按 `lastPublishedUIScene` 去重）。
  - **不可变 `VoiceRoutingSnapshot` 单向发布、按压窗口作废与跨阶段锁存（零撕裂、零跨版本混用、零锁环）**：
    - 定义 `struct VoiceRoutingSnapshot: Equatable, Sendable { let policy: VoiceKeyTriggerPolicy; let shortTapAction: Action?; let triggerConfig: VoiceTriggerConfig; let activationEpoch: UInt64 }`。
    - `AppServices` 在单一 `voiceRoutingLock` 内完成「更新 `activeConfigSnapshot`/`activeSceneProfileSnapshot`/`voiceProbes` → 更新 `voiceRuleStore` → 计算完整不可变 `VoiceRoutingSnapshot` → 一次 `voiceApp.applyRoutingSnapshot(snapshot)`（`sessionQueue.sync`）」。
    - **严禁反向取锁**：`VoiceBridgeApp` 在 `sessionQueue` 内只读取本地快照，绝不回调 `voiceRuleStore` 或获取 `voiceRoutingLock`（锁序严格单向 `voiceRoutingLock → sessionQueue.sync`，永不在持 `sceneLock` 时取 `voiceRoutingLock`）。
    - **在途交互快照锁存、统一按压作废窗口、按设备异常断连完整收尾与替换规则（`applyRoutingSnapshot(_ next:)` 在 `sessionQueue` 内原子执行）**：
      - **按设备实体按压归属、按设备翻译与不可变 usage 锁存**：`ButtonEvent` 增加 `sourceDeviceID: UInt64? = nil`；`HIDEngine` 维护按设备表 `activeDevices: [ObjectIdentifier: DeviceEntry]`（`DeviceEntry` 保存单调递增 `token: UInt64` 与该设备自身识别的 `model: RemoteModel`，`handleDeviceMatched` 与 `handleInputValue` 统一分配确保生产事件恒带非 nil `sourceDeviceID`）及按 `(token, usagePage, usage)` 索引的 `activePressedKeys: [ActiveHIDKey: RemoteKey]`：
        - `handleInputValue` 处理 `isDown == true` 时，**若 `activePressedKeys[(token, usagePage, usage)]` 已存在锁存，直接复用该既有 `RemoteKey`（严禁重新翻译并覆盖原锁存）**；仅首次按下无锁存时按来源设备自身 `entry.model` 翻译并写入 `activePressedKeys[(token, usagePage, usage)] = key`；
        - 处理 `isDown == false` 时，优先消费 `activePressedKeys.removeValue(forKey: (token, usagePage, usage))` 再兜底按设备机型翻译（确保即使按压期间接入另一机型如 Google→小米、触发 BLE DIS 机型升级或修改 `remoteUsageOverrides` 并伴随重复 `keyDown`，原归属设备的 `keyUp` 绝不被改写或吞掉）；
        - 每个已接入设备移除时清理该 `token` 全部 `activePressedKeys` 条目并先回调 `onDeviceInstanceRemoved: ((UInt64) -> Void)?`（保留 `onDeviceRemoved` 仅在 `activeDevices.isEmpty` 时做全局清理；`HIDEngine.stop()` 同步清空 `activeDevices` 与 `activePressedKeys`）。
      - **实体按压互斥规则与按压代际会话归属（`isDown == true`，三类阻断态统一归属作废）**：
        - **以按压实例代际与 BLE 流代际双层隔离会话归属（彻底隔离独立 ATVV、前后两次按压与跨队列延迟 BLE 请求）**：
          - `VoiceBridgeApp`（`sessionQueue` 内）维护单调递增 `nextPhysicalPressGeneration: UInt64`、当前活动实体按压代际 `currentPhysicalPressGeneration: UInt64?`、当前会话归属代际 `sessionOwnerPressGeneration: UInt64?`、当前会话锁存的 BLE 流代际 `sessionStreamGeneration: UInt64?` 与单调递增开麦资格令牌 **`micEligibilityEpoch: UInt64`**（初值 `1`；**仅在资格结束/失效点递增**——即按压作废、无会话态阻断进入（无论 `physicalVoiceDown` 真假）、`applyVoiceMode(false, false)` 无会话关闭、空闲态快照变更、无会话松手含 `.hold` 空闲短按与 `.immediate` 提前松手、或无会话异常复位前先捕获 `cancelToken = micEligibilityEpoch` 再递增 `micEligibilityEpoch &+= 1`；**全新有效实体按下 `isDown == true` 严禁递增 `micEligibilityEpoch`**，从而天然承接同一次物理按压中先于 HID `keyDown` 到达的合法 `MIC_REQUEST`，同时前次按压结束或任意阻断/关闭已递增令牌故已取消/作废/阻断令牌绝不可复活）：
            - **流建立前暂存开麦的令牌归属保护（单向异步，严禁反向同步等待）**：`ATVVBridge` 将原布尔 `micOpenPending` 升级为 `pendingMicOpenToken: UInt64?`，并通过 `shouldAcceptMicRequestToken: (() -> UInt64?)?`（沿用既有 `ATVVBridge.queue → sessionQueue.sync` 单向查询方向；旧 `Bool` 回调保留兜底）在 `0x08 MIC_REQUEST` 时取得并暂存当前 `micEligibilityEpoch`（拒收返回 `nil`）；
            - `ATVVBridge.cancelPendingMicOpen(expectedToken: UInt64?)` 仍在 `queue.async` 上执行，当 `expectedToken != nil` 时**仅当 `pendingMicOpenToken == expectedToken` 才清空为 `nil`**（若后续有效按压已登记新令牌，旧取消任务直接丢弃绝不误清）；
            - `ATVVBridge.handleCaps` 在 `capsReady` 补发延迟 `MIC_OPEN` 前，先取出 `savedToken` 清 `pendingMicOpenToken = nil`，再重新调用 `shouldAcceptMicRequestToken()` 并**严格校验 `currentToken == savedToken`**，匹配才发 `sendMicOpen()`（既支持同次按压 `MIC_REQUEST → HID keyDown → CAPS` 逆序承接，又防旧取消误清后续有效按压，且防旧按压迟到暂存借用后续按压资格误发 `MIC_OPEN`）；
          - **`ATVVBridge`（`queue` 内）维护单调递增 `activeStreamGeneration: UInt64`**（仅在非重入 `onAudioStart` 时 `activeStreamGeneration &+= 1`，流内重入不递增），随 `atvvVoiceStarted(streamGeneration: UInt64)` 传给 `VoiceBridgeApp` 锁存（旧无参测试重载默认 `0`）：
            - **流内重入 `AUDIO_START` 保留原尾音定时器**：`ATVVBridge.handleStreamStart(_:)` 仅在 `!reentrant` 时取消并清空 `releaseStopWork`；若 `reentrant == true`（保活回响），**必须保留既有 `releaseStopWork` 及其原始截止时间**，确保按期仅停流一次；
            - **异步尾音与停流请求绑定 `expectedStreamGeneration`（保持单向异步，严禁反向同步等待）**：`ATVVBridge.notifyPhysicalVoiceRelease(tailMs:expectedStreamGeneration:)` 与 `ATVVBridge.requestStopStream(reason:expectedStreamGeneration:)` 仍在 `queue.async` 上执行；入队后执行前先校验 `if let expected = expectedStreamGeneration, expected != activeStreamGeneration { return }`（过期请求直接丢弃，绝不触碰 `pendingMicOpenToken`、既有 `releaseStopWork` 或新流 `keepAlive.streaming`），且 `releaseStopWork` 到期回调再次校验 `self.activeStreamGeneration == targetStreamGen`；
          - 每次接受全新实体按下时递增 `nextPhysicalPressGeneration &+= 1` 并赋给 `currentPhysicalPressGeneration`（**有效未阻断按下不递增 `micEligibilityEpoch`**，以承接同次按压先到的 `MIC_REQUEST`）；
          - 仅在 `atvvVoiceStarted(streamGeneration:)` 开启新会话（进 `pendingHoldGate` 或 `beginImmediateSessionLocked()`）且当前存在有效实体按压（`physicalVoiceDown && !physicalPressInvalidated`）时，将 `sessionOwnerPressGeneration = currentPhysicalPressGeneration`；无 HID 实体按压启动的独立 ATVV 锁存 `sessionOwnerPressGeneration = nil`；
          - 会话/预卷结束（`atvvVoiceStopped()` / `cancelHoldGateLocked()` / `abortUnengagedSessionLocked()` / 异常收尾 / `forceEndSessionIfActive()`）统一清 `sessionOwnerPressGeneration = nil` 与 `sessionStreamGeneration = nil`；既有会话（含 `180ms` 尾音收尾窗口与独立 ATVV）运行期间新增的任何实体按下**严禁**改写 `sessionOwnerPressGeneration`；
          - 统一归属判定：`ownsSession(pressGen) = (pressGen != nil && sessionOwnerPressGeneration == pressGen)`；所有 `onPhysicalVoiceRelease(180, expectedStreamGeneration:)` 与 `onRequestStopATVV(reason, expectedStreamGeneration:)`（含 `atvvVoiceStarted(streamGeneration:)` 拒绝、预卷中止、未首帧/已激活异常收尾与松手取消归属预卷）均在清零 `sessionStreamGeneration` 前捕获并传入非空流代际；**无流代际的 `AUDIO_START` 前空闲短按/作废/异常复位统一改调带预期令牌的 `onCancelPendingMicOpen(cancelToken)`（先捕获 `cancelToken = micEligibilityEpoch` 再递增 `micEligibilityEpoch &+= 1`），严禁向 BLE 队列发送无代际约束的 `onRequestStopATVV`**（单测旧闭包重载仍兼容默认 `nil`）。
        - **按压互斥**：在 `sessionQueue` 内，若 **`physicalVoiceDown == true`（已有实体按压归属）**，一律忽略其他设备的新按下及同设备重复 `keyDown`——严禁覆盖 `physicalVoiceDeviceID`、`currentPhysicalPressGeneration`、`physicalVoiceDownAtNs`、`physicalPressSnapshot`、`physicalPressInvalidated`、`physicalPressStayedInKeyLearn` 或 `lastInvalidatedPressAtNs`；仅在原归属正常松手或异常复位使 `physicalVoiceDown` 回到 `false` 后才接受下一次新按下。
        - **接受新按下（`isDown == true, deviceID:`）**：递增 `nextPhysicalPressGeneration &+= 1`，锁存 `physicalVoiceDown = true`、`physicalVoiceDeviceID = deviceID`、`currentPhysicalPressGeneration = nextPhysicalPressGeneration`、`physicalVoiceDownAtNs = nowNs`：若未被阻断（`!_suspended && !_secureInputBlocked && !_keyLearnActive`）重置 `physicalPressInvalidated = false`、`physicalPressStayedInKeyLearn = false`、`lastInvalidatedPressAtNs = 0`、`lastShortTapCancelledAtNs = 0` 并锁存 `physicalPressSnapshot = _routingSnapshot`；若在任一阻断态（`_suspended || _secureInputBlocked || _keyLearnActive`）按下，则置 `physicalPressSnapshot = nil`、`physicalPressInvalidated = true` 与 **`physicalPressStayedInKeyLearn = (_keyLearnActive && !_suspended && !_secureInputBlocked)`**（持续拒绝重复 `keyDown` 与迟到 `AUDIO_START` 直至匹配松手或异常复位）。
        - **学习模式尾窗豁免单调失效**：在 `sessionQueue` 内，只要 `keyLearnActive` 发生 `true → false`（或按住期间进入 `suspended = true` / `secureInputBlocked = true`），若仍持有实体按压，**立即不可逆清除 `physicalPressStayedInKeyLearn = false`**（保持 `physicalPressInvalidated = true`；此后再次进入学习模式绝不恢复豁免资格）。进入长按预卷锁存 `pendingGateSnapshot = _routingSnapshot`；进入 `beginImmediateSessionLocked()` 锁存 `sessionSnapshot = _routingSnapshot`（且 `engageMicAndTriggerIfPendingLocked()` 只消费 `sessionSnapshot.triggerConfig` 并在置 `sessionEngaged = true` 时清 `physicalPressSnapshot = nil`）。
      - 当 `applyRoutingSnapshot(next)` 写入新快照 `_routingSnapshot = next` 时，在同一次 `sessionQueue` 临界区内按以下统一规则处理：
        1. **已在途且尚未正式激活的 `pendingHoldGate`**，只要 `next != pendingGateSnapshot`：立刻中止预卷（`cancelHoldGateLocked()`、`sessionIgnored = true`、`pendingGateSnapshot = nil`、标记调用 `onRequestStopATVV`）；
        2. **已在途且尚未首帧激活的会话（`sessionActive && !sessionEngaged`，含空预卷到期等待首帧）**，只要 `next != sessionSnapshot`：立刻执行与 §4 相同的完整首帧前配对清理（`sink.streamStopped()`、`micRestoreHandler()`、清全部会话锁存、在 `sessionQueue` 内按序入队 `onVoiceActive(false)`、`sessionSnapshot = nil`、标记调用 `onRequestStopATVV`）；
        3. **统一未拥有已激活录音的按压作废（覆盖 `AUDIO_START` 到达前、`pendingHoldGate`、空预卷待首帧、普通未首帧会话及在他人尾音窗/独立录音期间新增的新按压）**：令 `pressOwnsEngaged = sessionEngaged && (currentPhysicalPressGeneration != nil && sessionOwnerPressGeneration == currentPhysicalPressGeneration)`，只要 `physicalVoiceDown && !pressOwnsEngaged && !physicalPressInvalidated && next != physicalPressSnapshot`（含同代际 `.hold → .hold` 仅工具配置变化、`.hold → .immediate`/`.disabled` 或跨代际切换）：
           - 清除 `physicalPressSnapshot = nil`，置 **`physicalPressInvalidated = true`**（整个持续按住期间均拒绝启动，即使持续按住超过 `600ms`），仅当第 1/2 步未调用 `onRequestStopATVV` 且当前无活动会话（`!pendingHoldGate && !sessionActive`）时捕获 `let cancelToken = micEligibilityEpoch`、递增 `micEligibilityEpoch &+= 1` 并异步调用 `onCancelPendingMicOpen(cancelToken)`（仅清除匹配令牌的 `pendingMicOpenToken`，绝不影响流状态或后续有效按压）；同样地，空闲无实体按压（`!physicalVoiceDown && !pendingHoldGate && !sessionActive`）时若 `next != oldSnapshot`，也捕获并递增 `micEligibilityEpoch` 调用 `onCancelPendingMicOpen(cancelToken)` 以作废切换前已暂存的独立 ATVV 开麦请求；同时 `ATVVBridge` 在能力协商完成（`capsReady`）补发 `sendMicOpen()` 前 MUST 再次校验 `shouldAcceptMicRequestToken() == savedToken`，不通过即清空 `pendingMicOpenToken` 且零 `MIC_OPEN`；
           - 该按压**正常松手时（`isDown == false, deviceID:nowNs:`，含松手瞬间 `_keyLearnActive == true`）**在 `sessionQueue` 内严格按以下 6 步顺序执行：
             1. **无归属过滤**：`guard physicalVoiceDown else { return }`（无活动实体按压归属时直接返回，绝不取消独立 ATVV 预卷、不判短按、不触发 `180ms` 尾音关麦）；
             2. **归属令牌校验**：`guard deviceID == nil || deviceID == physicalVoiceDeviceID else { return }`（生产 `HIDEngine` 恒传非 nil 令牌严格匹配 `physicalVoiceDeviceID`；仅 `deviceID == nil` 兼容无令牌旧单测/手工调用）；
             3. **捕获局部不可变状态（必须先于清零）**：`let pressGen = currentPhysicalPressGeneration`、`let ownsSession = (pressGen != nil && sessionOwnerPressGeneration == pressGen)`、`let pressSnap = physicalPressSnapshot`、`let wasInvalidated = physicalPressInvalidated`、`let stayedInKeyLearn = physicalPressStayedInKeyLearn`、`let heldMs = (nowNs >= physicalVoiceDownAtNs) ? Int((nowNs - physicalVoiceDownAtNs) / 1_000_000) : Int.max`；
             4. **清空成员归属**：置 `physicalVoiceDown = false`、`physicalVoiceDeviceID = nil`、`currentPhysicalPressGeneration = nil`、`physicalPressSnapshot = nil`、`physicalPressInvalidated = false`、`physicalPressStayedInKeyLearn = false`；
             5. **作废按压短路**：若 `wasInvalidated == true`，当 `!(stayedInKeyLearn && _keyLearnActive)` 时将 **`lastInvalidatedPressAtNs` 更新为松手时刻 `nowNs`**（自松手起开启 `600ms` 尾窗），仅当 `stayedInKeyLearn && _keyLearnActive`（整个按压周期从未离开学习模式、从未发过 `MIC_OPEN`）时不写入 `lastInvalidatedPressAtNs`（确保退出学习模式后 `shouldAcceptATVVSession` 立即恢复，完整保留 `SelfTest.swift:1646-1649` 断言），两种情况均直接返回（零短按、零尾音停流）；
             6. **按代际归属分离的活动会话尾音、非归属预卷保护与双分支短按处理（严格顺序）**：
                - 若 `sessionActive == true`：仅当 **`ownsSession == true`**（即 `sessionOwnerPressGeneration == pressGen`，含首帧激活已清 `physicalPressSnapshot` 或期间开启学习模式的归属录音）时捕获 `let streamGen = sessionStreamGeneration` 并设置 `releaseTailMs = 180` 触发 `onPhysicalVoiceRelease?(180, streamGen)`（保留 `releaseTails == [180]` 回归契约；若 `ownsSession == false` 例如前一次按压的 `180ms` 尾音窗内其他设备或同设备二次按压、或独立 ATVV 录音，严禁重置/延长尾音或提前停流），随后直接返回；
                - 若 **`pendingHoldGate && !ownsSession`**（当前处于非本按压归属的独立 ATVV 预卷或前次按压预卷）：**直接返回**（严禁取消预卷、严禁写 `lastShortTapCancelledAtNs`、严禁调用 `onRequestStopATVV` 发 `MIC_CLOSE`）；
                - 若 `_keyLearnActive == true`（此时 `!sessionActive`）：直接返回（禁止学习模式触发短按动作）；
                - 否则若 `!pendingHoldGate && !sessionActive` 或（`let pressSnap`、`case .hold(let thresholdMs) = pressSnap.policy` 且 `pendingHoldGate || heldMs < thresholdMs`）：**明确拆分为两个子分支**（命中 `.hold` 短按时共享 `lastShortTapCancelledAtNs = nowNs` 与局部 `pressSnap` 短按派发）：
                  - **子分支 A（归属预卷取消，`pendingHoldGate == true`，必有 `ownsSession == true`）**：先捕获非空 `let streamGen = sessionStreamGeneration`，再调 `cancelHoldGateLocked()`（清 `sessionOwnerPressGeneration = nil` / `sessionStreamGeneration = nil`）、置 `sessionIgnored = true`，并发送绑定流代际的 `onRequestStopATVV(reason, expectedStreamGeneration: streamGen)`；
                  - **子分支 B（无会话松手，`!pendingHoldGate && !sessionActive`，含 `.hold` 空闲短按与 `.immediate` 尚未收到 `AUDIO_START` 即松手）**：**严禁调用 `onRequestStopATVV`**（`stopRequests == 0`），捕获 `let cancelToken = micEligibilityEpoch`、递增 `micEligibilityEpoch &+= 1` 并异步调用 `onCancelPendingMicOpen(cancelToken)`（清除可能已暂存的匹配令牌 `pendingMicOpenToken`，若远端 `AUDIO_START` 随后迟到再由 `600ms` 保护窗携带新流代际拒收关麦）；
                  - 两个子分支在命中 `.hold(thresholdMs)` 且 `pendingHoldGate || heldMs < thresholdMs` 时共享：记录 `lastShortTapCancelledAtNs = nowNs`，并在 `!_suspended && !_secureInputBlocked` 时仅从第 3 步捕获的局部 `pressSnap` 提取 `(pressSnap.shortTapAction, pressSnap.activationEpoch)`（绝不读 `_routingSnapshot`）投递主线程复检执行；
           - **按设备异常终止完整收尾入口（`VoiceBridgeApp.resetPhysicalVoicePress(deviceID: UInt64?, reason: String, nowNs: UInt64 = ...)`）**：区分于普通保护态切换（异常断连/睡眠意味着正常 `keyUp` 可能永不到达，而 BLE 链路可能仍保持连接并持续送帧）；分别接入 **`hid.onDeviceInstanceRemoved`**（传入被移除设备令牌）、`hid.onDeviceRemoved`（`deviceID: nil`）、`NSWorkspace.willSleepNotification`（`deviceID: nil`）与 `forceEndSessionIfActive()`（`deviceID: nil`）：
             - **归属匹配过滤（保护多设备与独立 ATVV）**：若 `deviceID != nil`，仅当 `physicalVoiceDown && physicalVoiceDeviceID == deviceID` 时生效（非按压归属设备移除或无实体按压的独立 ATVV 立即 no-op）；若 `deviceID == nil`，仅当 `physicalVoiceDown || physicalPressInvalidated` 时生效（不误伤无实体按压的独立 ATVV）。
             - **匹配后在同一次 `sessionQueue` 临界区内先按按压代际比较 `ownsSession` 决定会话收尾，再清按压归属（严禁派发任何短按动作）**：先记 `let pressGen = currentPhysicalPressGeneration`、`let ownsSession = (pressGen != nil && sessionOwnerPressGeneration == pressGen)`、`let skipTailWindow = physicalPressStayedInKeyLearn && _keyLearnActive`，清空 `physicalVoiceDown = false`、`physicalVoiceDeviceID = nil`、`currentPhysicalPressGeneration = nil`、`physicalPressSnapshot = nil`、`physicalPressInvalidated = false`、`physicalPressStayedInKeyLearn = false`，除 `skipTailWindow` 外统一以异常终止时刻更新 **`lastInvalidatedPressAtNs = nowNs`**（开启 `600ms` 迟到流尾窗，满 `600ms` 自动恢复无 HID 独立 ATVV 资格）：
               - **若 `ownsSession == false`（该按压未关联当前任何活动会话，例如独立 ATVV 会话或前一次按压的 `180ms` 尾音收尾窗口期间新增的其他设备/同设备二次按压）**：**严禁**中止或停止当前 `pendingHoldGate`/`sessionActive`/`sessionEngaged` 会话，**严禁**调用 `onRequestStopATVV`（保留原录音与既定 `180ms` 尾音定时器不受干扰，`stops == 0`、`triggerEnds == 0`、零提前 `MIC_CLOSE`）；仅当 `!pendingHoldGate && !sessionActive`（当前无任何会话）时捕获 `let cancelToken = micEligibilityEpoch`、递增 `micEligibilityEpoch &+= 1` 并异步调用 `onCancelPendingMicOpen(cancelToken)`（仅清除匹配令牌的 `pendingMicOpenToken`，迟到 `AUDIO_START` 由 `600ms` 尾窗携带新流代际拦截并关麦）；
               - **若 `ownsSession == true`（当前会话代际确与该实体按压匹配）**：先捕获非空 `let streamGen = sessionStreamGeneration`，按当前会话阶段完整收尾并清 `sessionOwnerPressGeneration = nil` / `sessionStreamGeneration = nil`：
                 1. `pendingHoldGate`：中止预卷（`cancelHoldGateLocked()`、`sessionIgnored = true`、`pendingGateSnapshot = nil`）并调用 `onRequestStopATVV(reason, expectedStreamGeneration: streamGen)`；
                 2. `sessionActive && !sessionEngaged`（含空预卷到期等待首帧）：执行与 §4 一致的 `abortUnengagedSessionLocked()`（配对 `sink.streamStopped()`、释放继承还麦、清会话锁存、置 `sessionIgnored = true`、在 `sessionQueue` 内按序入队 `onVoiceActive(false)`）并调用 `onRequestStopATVV(reason, expectedStreamGeneration: streamGen)`（后续迟到 BLE 音频帧丢弃，零切麦、零热键触发）；
                 3. `sessionActive && sessionEngaged`（已首帧激活录音遇 HID 断连/睡眠而 BLE 仍在线）：立即在 `sessionQueue` 内执行配对结束收尾（仅在 `sessionTrigger && triggered` 时调用一次 `triggerEndHandler()`、若 `sessionForwardAudio` 调 `sink.streamStopped()`、若 `sessionSwitchedMic` 立即调 `micRestoreHandler()`、清零全部会话锁存与 `sessionSnapshot = nil`、置 `sessionIgnored = true`、在 `sessionQueue` 内按序入队 `onVoiceActive(false)`），并调用 `onRequestStopATVV(reason, expectedStreamGeneration: streamGen)` 发 `MIC_CLOSE` 终止 BLE 保活；此后迟到 BLE 音频帧因 `sessionIgnored == true` 直接丢弃，随后到达的 `atvvVoiceStopped()` 仅复位 `sessionIgnored = false` 绝不重复停流或重复调用 `triggerEndHandler()`；
           - 处于 `physicalPressInvalidated == true` 或松手/异常终止后 `< 600ms` 尾窗内时，`shouldAcceptATVVSession` 返回 `false`、`atvvVoiceStarted()` 拒绝迟到 `AUDIO_START`（置 `sessionIgnored = true` 并请求 `onRequestStopATVV` 关麦）；满 `600ms` 后自动恢复无 HID 按压的独立 ATVV 启动资格（全新有效实体按下 `isDown == true` 可提前重置 `physicalPressInvalidated = false` 与 `lastInvalidatedPressAtNs = 0`）；
        4. **已正式激活（`sessionEngaged == true`）的录音会话在快照替换/保护态切换时**：**严禁**作废拥有该会话的实体按压或调用 `onRequestStopATVV`/`onCancelPendingMicOpen`，保留其已锁存的 `sessionSnapshot` 完成正常松手停流、还麦、清空 `sessionEngaged = false` / `sessionSnapshot = nil` / `sessionOwnerPressGeneration = nil` 与 `triggered == true` 时的 `triggerEndHandler()` 配对结束。
- **首轮定型原子状态机（`sceneLock` 内维护）**：
  - `enum ActivationProbePhase { case settled, awaitingFirstProbe(host: SceneProbeSnapshot), fallbackApplied(host: SceneProbeSnapshot) }` + `lastSnapshotGeneration: UInt64` + `consecutiveProbeFailures: Int` + `sawClaudeProcessInHost: Set<String>`（按宿主 Bundle ID 跨切窗保留）。
  - 切入复合宿主：递增 `activationGeneration = gen`，清 `lastSnapshot = nil`、`consecutiveProbeFailures = 0`，置 `probePhase = .awaitingFirstProbe(host:)`，`0ms` 同步调用 `let epoch = engine.switchActiveProfileForExternalActivation(...)` 并经输入通道以 `(hostScene, epoch)` 原子提交完整 `VoiceRoutingSnapshot`，派发首轮探测至 `probeQueue`，并在**独立非阻塞 `fallbackQueue`** 调度 `250ms` 兜底。
  - 首轮探测 `< 250ms` 返回（`.awaitingFirstProbe` 且代际匹配）：无论命中子场景、仅命中宿主或首轮失败，一律迁至 `.settled`，更新 `lastSnapshot`（首轮失败则存干净宿主快照并记 `consecutiveProbeFailures = 1`），更新输入与完整 `VoiceRoutingSnapshot` 并按差量发布 UI 场景 1 次；随后到期的 `250ms` 兜底见 `.settled` 静默丢弃。
  - `250ms` 兜底先触发（`.awaitingFirstProbe` 且代际匹配）：迁至 `.fallbackApplied(host:)`，存入 `lastSnapshot = host` 并发布宿主 UI 场景；此后同代际首轮探测迟到返回时，**无论命中子场景、仅命中宿主还是探测失败，一律迁至 `.settled`**，更新 `lastSnapshot`、输入与 `VoiceRoutingSnapshot`，仅当场景变化时发布 UI 通知。
  - 等待期内收到 `noteAgentHookEvent`：在 `sceneLock` 内读取 `host.bundleID` 校验终端并记录 `recentClaudeHookAt`/`recentClaudeHookBundleID`，不提前发布 `host`。
  - 等待期内收到 `updateConfig`：在 `sceneLock` 内更新 `configuredProfileIDs`，刷新引擎配置与等待期宿主输入/`VoiceRoutingSnapshot`，不重放旧快照、不提前发气泡。
- **单临界区非新鲜重算、`ps` 管道超时严格判失败与跨切窗 Claude 清理**：
  - **单临界区防旧快照倒灌**：`noteAgentHookEvent` 与 `updateConfig` 必须在**同一次 `sceneLock.withLock` 临界区内**读取最新 `lastSnapshot`、执行 `SceneMatcher.resolve` 并推进 `stateSequence`（绝不在解锁后携带快照副本回写 `lastSnapshot`），且绝不递增 `consecutiveProbeFailures`。
  - **`runProcessCapture` 管道读超时严格返回 `nil`**：`LiveSceneProber.runProcessCapture` 必须检验 `readDone.wait(timeout: .now() + 0.15) == .success`，管道读取超时一律返回 `nil`（探测失败），仅当进程退出码为 `0` 且完整读到 EOF 时才返回 `Data`（允许 `terminalDescendants` 产出明确空数组 `[]`）。
  - **轮询探测失败（`.settled`）**：仅新鲜探测（`isFreshProbe == true`）修改 `consecutiveProbeFailures` 与 `sawClaudeProcessInHost`。同宿主下终端 `terminalProcesses == nil` 或浏览器 `!windowTitleProbeSucceeded` 时失败计数 `+1`；`< 3` 次防抖保留子场景；`>= 3` 次回退宿主并**原子将 `lastSnapshot` 覆写为干净宿主快照**（`windowTitle: nil, terminalProcesses: [], windowTitleProbeSucceeded: true`）同时清理该宿主旧 Hook，使紧随的配置保存或 Hook 重算绝不回弹；后续新鲜探测成功时清零失败计数并恢复。
  - **跨切窗 Claude 退出清理**：新鲜终端 `ps` 成功（`terminalProcesses != nil`，含 `[]` 与 `[-zsh]`）时，含前台 `claude` 则 `sawClaudeProcessInHost.insert(bid)`；不含前台 `claude` 且 `sawClaudeProcessInHost.contains(bid)` 则立刻移除并清零该宿主 `recentClaudeHookAt`/`recentClaudeHookBundleID`（同时保留从未在 `ps` 见过 `claude` 时的远程/包装器 Hook 兜底）。

### 7. 界面原型豁免与现行 Active Spec / `DESIGN.md` / 自测完整同步对照
- **界面原型豁免**：本次界面变更均为既有 `v1-design-v16` / `DESIGN.md` 组件上的局部收口与动画修复，无新增页面或布局重设计，按 `visual-preview` 契约跳过 HTML 原型，实施后通过 `--self-test`、`--snapshot` 与实机验证。
- **现行 Active Spec 与 `DESIGN.md` 局部修订范围**（实施计划首步同步修订以下条目，保留 `.spec-dev/2026-12-08-04-v1-ui-redesign-and-readme/spec/v1-ui-redesign-and-readme-design.md` 其余全部现行契约与 `covers`）：

| 原文档位置 | 变更类型 | 本次修订内容 |
|---|---|---|
| Active Spec 两行场景卡、零跳动检查器与折叠区（`4 槽` / `3 舞台标签` / `OK 手势`） | REMOVED + MODIFIED | 收口为固定 3 槽 + 2 舞台标签 + 折叠区「更多触发（双击 / 导航层）」；新增 `[继承]` 显式禁用（`Action.none`）与快捷改全局 |
| Active Spec Secure Input 状态机（`.secureInputCaptured`） | MODIFIED | 移除 `.secureInputCaptured`；`Vol±` 归回原生；`IOHIDOnlyFilter` 安全输入放行集为空且语音全链路门控 |
| Active Spec 控制模式 `HintBar` 与 `DESIGN.md:329`（底部移入动效 + 空闲安全输入隐藏） | MODIFIED | `HintBar` 与菜单栏气泡统一采用常驻同步测宽 + 整窗级同步淡出；安全输入保护态展示屏底可用键浮层 |

- **自测与源码 `gesture`/层 1 清理替换清单**：
  - **需替换/清理的旧断言与编译点**：
    1. `MappingEngine` 场景 B/C/D/E/E2/G 与 `tapRouteSelfCheck` 1–4/6–7（原方向键全原生与 OK 组合断言）；
    2. `MappingEngine.swift:1323-1339` reset 测试（移除 `tapRoute.okDown`，改用合法瞬时层 `3` `[3, 0]`，保留定时器作废、孤儿松手与层回落断言）；
    3. `SelfTest.swift:1224-1238` Google 迁移测试（改为断言 `inputSource`/`star`/`youtube` 的 `layers["1"]` 已清理，保留其余扩展键绑定）；
    4. `SlotResolver.swift:118-160` 与 `SelfTest.swift:1714-1758` 槽位合并/移除测试（移除 `gesture` 与层 1，改用层 2/3 验证 `force` 与逐槽继承）；
    5. `SelfTest.swift:637-647, 724, 791-802, 1064-1071, 1407-1425` 与 `Presets.swift:692`、`ProfilePage.swift:688-689`、`AppModel.swift:522`（清理 `b.gesture` 与 v13 `ok.gesture` 迁移引用，保留默认配置无瞬时层入口、TV 长按让位轮盘等既有回归断言）；
    6. `SelfTest` 中 `.secureInputCaptured`、基础态全目标 F21、Google 音量在安全输入被改映、安全输入空闲态 `HintBarCatalog.visible == false`、固定 4 槽与 3 舞台标签断言。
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

### Requirement: 遥控器舞台标签、HUD/详情过滤与结构化 `LayerState` 统一退出提示（2 标签舞台 + 过滤 Action.none + 精确目标层退出提示）
遥控器 3D/2D 舞台顶栏 SHALL 仅展示 `日常直按` 与 `TV 专属模式` 2 项层标签，`ActionPicker` 功能模式菜单仅提供层 2 与层 3；控制模式 HUD、屏底提示条、舞台标注与映射详情表 SHALL 过滤 `Action.none`，详情表来源标签按实际显示的层槽位计算；`MappingEngine` SHALL 按完整 `LayerState` 变化发布通知，`controlModeRows`、顶部控制模式 HUD 与层 2 屏底提示条 SHALL 共同复用 `ControlModeExitHint.resolve` 按松开后的真实目标层生成一致退出提示。

#### Scenario: 舞台顶栏仅两项标签且 ActionPicker 仅含层 2 与层 3
- **GIVEN** 检查 `AnnotationLayer.stageCases` 与 `ActionPicker` 的功能模式子菜单
- **WHEN** 渲染宽/窄窗与独立弹窗舞台及动作选择器
- **THEN** 舞台顶栏仅含 `日常直按`、`TV 专属模式`；`ActionPicker` 仅列出 `App 控制模式`（2）与 `App 导航模式`（3），不含层 1

#### Scenario: 层 2 禁用槽位过滤、详情来源与三处退出提示（含基础→瞬时层 2、锁定层 2+瞬时层 2、锁定层 3+瞬时层 2）
- **GIVEN** 案例 A：`global` 配有 `home.layers["2"] = ^C`、`home.layers["3"] = 切右桌面`、`tv.tap = .layerToggle(2)`；当前场景设 `home.layers["2"] = Action.none`、`tv.layers["2"] = Action.none`；案例 B：在基础层 0 按住 `.power`（`.layerMomentary(2)`）；案例 C：在锁定层 2 上再按住 `.power`（`.layerMomentary(2)`）；案例 D：在锁定层 3 上按住 `.power`（`.layerMomentary(2)`）
- **WHEN** 观察 `onLayerStateChanged` 通知与三处退出提示（`controlModeRows` / 顶部 HUD / `HintBarCatalog.hints(forLayer: 2)`）及 `MappingDetailView` 的 `home` 来源
- **THEN** 案例 A 三处不含 `home` 且一致展示逃生键长按退出，`MappingDetailView` 的 `home` 仅展示层 3 且标 `[继承]`；案例 B 三处一致展示「松开电源键退出」；案例 C `onLayerStateChanged` 正常触发但因松开仍留锁定层 2，三处维持锁定层 2 的真实退出提示（不误写「松开电源键退出」）；案例 D 三处一致展示「松开电源键回导航模式」

### Requirement: 基础态方向键的长按/双击触发与跨激活同步取消（`effectiveAction` 判空 + 仅双击连发 + 绑定自带代际过滤 + 逃生定时取消）
系统 SHALL 保留基础态（layer 0）方向键短按的原生光标保护，并统一经 `effectiveAction(_:)` 区分 `nil`、`Action.none` 与有效动作；仅当某方向键无有效 `hold` 且无有效 `double`（或 `doubleMs == 0`）时才纳入 `nativeDirections` 走原生改写放行，否则 SHALL 由引擎处理短按、长按与双击（含宏）；仅绑有效 `double` 而无有效 `hold` 时持续按住 SHALL 以 `75ms` 周期连发原生方向键；外部应用切换 SHALL 经 `switchActiveProfileForExternalActivation` 在返回前同步更新路由、递增 `activationEpoch` 并无条件取消上一激活代际的全部引擎定时器（含独立全局逃生定时器 `escapeSeq`），主线程排队动作与语音短按闭包在执行前 SHALL 以自身捕获/绑定自带的 `activationEpoch` 复检丢弃过期动作，同时保留 `nativeHeld` 配对零卡键。

#### Scenario: `effectiveAction` 正确处理 nil / Action.none / 真实动作并维持无绑定方向键原生直通
- **GIVEN** `.left` 为 `hold = nil, double = nil`，`.right` 继承全局 `hold = macro("x")` 并在当前场景设 `hold = Action.none`，`.up` 绑定 `hold = macro("hello")`
- **WHEN** 计算 `TapRoute.nativeDirections` 与 `directionVerdict`
- **THEN** `.left` 与 `.right` 均判定为无有效长按/双击并留在 `nativeDirections`（按下与重复返回 `.rewrite`）；`.up` 不在 `nativeDirections`（按下返回 `.engine`、重复返回 `.drop`）

#### Scenario: 方向键绑定长按宏与仅绑定双击宏时的短按/长按/双击完整语义
- **GIVEN** 案例 A：`.up` 配置 `hold = macro("hello")` 无 `double`；案例 B：`.down` 配置 `double = macro("world")` 且 `hold = nil`（以及 `hold = Action.none`），`doubleMs = 250`
- **WHEN** 案例 A 短按与按住超 `holdMs`（含 autorepeat）；案例 B 连按两次、单击超时、持续按住超 `holdMs + 150ms` 后松开，以及 `doubleMs` 置 `0`
- **THEN** 案例 A 短按零延迟发 `up_arrow`，长按仅触发 1 次 `macro("hello")`；案例 B 连按触发 `macro("world")`，单击超时发 `down_arrow`，两种无有效长按情况下持续按住均自 `holdMs` 起每 `75ms` 连发 `down_arrow` 且松开不进双击等待，`doubleMs = 0` 后 `.down` 回到 `nativeDirections`

#### Scenario: 跨外部应用同步取消（含切代间隙语音短按、已排队主线程动作、逃生定时器与同 global/继承宏）且零卡键
- **GIVEN** 案例 A：两个均解析为 `"global"` 的 App（或 Ghostty 与 cmux 均继承全局 `.up.hold = macro("G")`），在旧 App 按住 `.up` 未满 `holdMs` 时切换外部 App；案例 B：旧 App A 的语音短按绑定携带 `bindingEpoch = 10`，切至 App B 引擎同步递增 `activationEpoch` 至 `11`，在 B 的 `applyRoutingSnapshot` 尚未提交间隙实体语音键松开并投递主线程，同时旧长按宏闭包也已排队在主线程；案例 C：在锁定层 2 或浮层捕获（无键 `.down`）期间按住逃生键（`menu` / `youtube`）后切换外部 App；案例 D：单击绑有双击宏的 `.down` 进入 `waitingDouble` 后切入层 2；案例 E：原生直通的 `.left` 处于 `nativeHeld` 按住期间切窗/切层
- **WHEN** 推进定时器与主线程队列
- **THEN** 案例 A 旧按压无条件取消不触发 `macro("G")`；案例 B 切代间隙松开语音键使用绑定自带 `bindingEpoch = 10`（非 `11`），主线程复检 `10 != 11` 丢弃旧语音短按宏且丢弃旧排队动作（零 `runner.run` 调用）；案例 C 两种非基础态下 `escapeSeq` 均已作废，绝不在新 App 误触发 `fireEscapeHatch`；案例 D 取消双击等待不触发层 2 动作；案例 E `.left` 仍按 `nativeHeld` 送出原生 `keyUp` 零卡键

### Requirement: 安全输入模式（Secure Input）防误触收口、语音全链路门控与三分支收敛式设备协调（空预卷首帧门控 + `forceReinstall` 穿透 + 防恢复失败自旋）
系统 SHALL 移除 `.secureInputCaptured` 与经 IOHID 触发宏宣称，将 `Vol±` 归入 `nativeInSecureInput`（严格保持写入源键为 `.relay` `oursSrcs` 子集）；`TapEngine.start()` 即使 `makeTap()` 失败仍 SHALL 独立启动 Secure Input 探测以驱动 `VoiceBridgeApp` 全链路阻断（新 ATVV、预卷 `pendingHoldGate`、空预卷到期保持 `sessionEngaged == false` 直至首帧、未首帧会话取消并配对 `sink.streamStopped()`、物理短按与主线程复检，仅保留 `sessionEngaged == true` 已首帧激活录音的松手收尾），所有 `onVoiceActive` 通知 SHALL 在 `sessionQueue` 内按序入队至串行通道防 `true`/`false` 倒序；进入 `.secureInputBase` SHALL 退出非基础态并置空 `IOHIDOnlyFilter.allowedKeys`，全部安装/切换/重装入口 SHALL 在 `healthQueue` 写前先做代际校验（过期任务即便 `forceReinstall == true` 仍零写入）、支持 `forceReinstall` 穿透已收敛缓存修复系统实际映射丢失、写后按「代际变更立即再协调 / 同代际失败交由周期健康检查杜绝自旋 / 同代际成功提交」严格三分支收口，在 `hidutilLock` 内强制先恢复旧设备 `savedForeign` 再转移至新设备（严守 `modeTransitionLock → stateLock → hidutilLock` 锁序），失败/被迫卸载/停止同步清空 `installedMode` 与 `installedDeviceIdentity` 并撤回提示，安装成功后于 `showHintBar == true` 时展示仅含真实可用原生键的屏底非抢焦浮层；暂停态（`.secureInputPaused`）SHALL 始终最高优先全静默并阻断语音全链路。

#### Scenario: 语音全链路门控（预卷 / 空预卷到期等首帧 / 首帧前配对停流与有序 UI 通知 / 主线程短按 / 无 Tap 启动 / 已激活录音收尾）与映射所有权完整
- **GIVEN** 语音键配置短按宏 `macro("hi")` 与长按语音，接入 `RecordingSink` 与串行 `voiceActive` 记录器，测试小米 RC003 与 Google G9N9N/GY3LE（各 4 个逻辑直读键）
- **WHEN** 案例 A：进入 `pendingHoldGate` 后满阈值前进入保护态；案例 B：① `AUDIO_START`（`forwardAudio == true`）首帧未到前进入保护态，② `AUDIO_START` 进长按预卷且 `preRollFrames` 为空时满 `holdMs` 到期后、首帧未到前进入保护态，随后均到达迟到 `atvvAudioFrame` 与 `atvvVoiceStopped`；案例 C：短按动作已入主线程队列后切入保护/暂停态；案例 D：`makeTap()` 失败情况下系统进入 Secure Input；案例 E：**实体语音键按住（`physicalVoiceDown == true`）且 `sessionEngaged == true`**，分别测试 ① 仅转发音频（`forwardAudio == true, triggerVoiceTool == false`）与 ② 转发音频并触发语音工具（`forwardAudio == true, triggerVoiceTool == true, triggered == true`），期间进入保护/暂停态并**继续到达多帧音频**，最后松开实体语音键并触发 `atvvVoiceStopped`；案例 F：校验 `mappingSatisfied` / `oursSrcs` / `cleanupResidual`
- **THEN** 案例 A 预卷取消、不切麦不触发；案例 B ①/② 均零切麦、零热键触发（绝不遗留未释放热键），立刻配对停流使 `RecordingSink` 严格满足 `starts == 1 && stops == 1`、迟到帧零写入、迟到停止不重复停流且串行通知序列最终 `voiceActive == false`；案例 C 主线程复检拦截不执行 `macro("hi")`；案例 D 独立轮询仍激活 `VoiceBridgeApp._secureInputBlocked`（且 `publishedSecureTip` 保持 `false`）；案例 E ①/② 在保护/暂停态进入与后续多帧均不触发未首帧清理、不调用 `onRequestStopATVV`（松手前均严格保持 `stops == 0`、`triggerEnds == 0`、零提前 `MIC_CLOSE`），松开实体语音键正常结束后均满足 `stops == 1`、还麦、零短按误发，其中 ① 仅转发音频严格保持 `triggerBegins == 0 && triggerEnds == 0`，② 触发工具严格满足 `triggerBegins == 1 && triggerEnds == 1`（零粘键）；案例 F 方向/OK/音量±（及 Google 静音）原生、其余中转与语音键映 `F21`、源键全属 `oursSrcs`、`allowedKeys == []` 且退出零残留

#### Scenario: 写前代际零写入拦截、`forceReinstall` 真实丢失修复、恢复失败防自旋、设备所有权保护与被迫卸载全清零
- **GIVEN** 案例 A：层 2 且 `showHintBar == true` 进入 `.secureInputBase`，并在通用页开关 `showHintBar`；案例 B：① 首次安装失败后经 `healthCheck()` / `reinstallMapping` 成功，② 内部缓存 `mappingInstalled == true` 但系统唤醒导致实际 `UserKeyMapping` 丢失（`mappingPresent() == false`），随后分别触发有效与过期的 `reinstallMapping(forceReinstall: true)`；案例 C：设备 A 已安装并保存 `F_A`，① 反向执行顺序——旧任务捕获 A（`epoch = 10`）被抢占，B（`epoch = 11`）先完成提交，随后 `epoch = 10` 执行，② 普通重装以最新目标 B（`F_B`）抢先执行，③ A 写入中途目标切为 B，④ 目标切 B 但 A 已断连导致恢复持续失败（`installedOK = false, actualDevice = A`）；案例 D：已发布安全提示后，`healthCheck()`、`recoverDisabledTap()` 被迫卸载或 `stop()` 执行
- **WHEN** 依次执行上述事件并检查 `hidutil` 写入日志、重试调度次数、锁定层、屏底浮层、`installedMode`、`installedDeviceIdentity` 与 `publishedSecureTip`
- **THEN** 案例 A 自动退出层 2，屏底展示真实可用原生键（小米：方向/OK/音量±；Google：含静音）及「安全输入中 · 其他键已暂停」（零 Emoji），开关 `showHintBar` 即时显隐；案例 B ① 失败清零且不误发提示、重装成功自动补发 `onSecureInputChanged(true)`，② 有效 `forceReinstall: true` 穿透缓存重新写入恢复映射，过期 `forceReinstall: true` 在写前代际校验直接返回零写入；案例 C ① 旧任务对 A/B 均零写入且 B 不受损，② `hidutilLock` 先恢复 `F_A` 再保存 `F_B` 并装 B，③ 写入期目标变 B 自动再协调收敛至 B，④ 同代际恢复失败后保留 `F_A`、清空缓存与撤回提示且**不触发无限立即再协调**；案例 D 被迫卸载或停止立即清空 `installedMode` 与 `installedDeviceIdentity` 并撤回 `publishedSecureTip = false`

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
- **GIVEN** 菜单栏气泡或屏底 `HintBar` 处于 `.visible`、`.showing` 或 `.hiding`
- **WHEN** 案例 A：`.visible` 时 `hide()`（含 `reduceMotion == false/true`）；案例 B：`.showing` 未完成时再次收到相同快照 `show()`，随后初始动画完成；案例 C：`.showing` 未完成时收到不同快照 `show()`；案例 D：`.hiding` 期间先收到相同快照 `show()`（有效尺寸），另测 `.hiding` 期间收到退化零尺寸 `show()`；案例 E：面板打开抑制期间触发 `flash()` 后关闭面板
- **THEN** 案例 A 整窗 `alphaValue` 同步淡出至 `0` 后 `orderOut(nil)` 置 `.hidden`；案例 B 去重先于代际递增，原完成回调正常将状态迁至 `.visible`；案例 C 新完成回调承接并迁至 `.visible`；案例 D 有效同快照重入取消旧隐藏回调并恢复 `alphaValue == 1.0`，而退化零尺寸不递增代际，原隐藏回调仍正常 `orderOut(nil)` 置 `.hidden`；案例 E 被抑制 `flash()` 不遗留过期 `flashUntil` 阻断后续 `refresh()`

### Requirement: 复合宿主场景双通道分离、不可变语音路由快照（全阶段一致）、首轮定型状态机与单锁容错（0ms 同步切引擎 + 按设备不可变翻译锁存/双层代际隔离/按设备断连收尾 + 单锁防倒灌 + `ps` 读超时判失败）
切入支持复合子场景的宿主应用（终端 / 浏览器 / WebApp）时，系统 SHALL 通过 `onInputRoutingSceneChanged` 在 `0ms` 同步切换引擎输入归属（递增 `activationEpoch` 并无条件取消旧 App 定时器与逃生定时）并将包含策略、短按动作、工具配置与 `activationEpoch` 的完整不可变 `VoiceRoutingSnapshot` 在 `voiceRoutingLock` 下一次原子发布至 `VoiceBridgeApp.sessionQueue`（`sessionQueue` 仅读本地锁存快照严禁反向取锁；`HIDEngine` 按设备实例保存令牌与机型并对已按下 `(token, usagePage, usage) → RemoteKey` 实施首次锁存不可变策略——重复 `keyDown` 直接复用既有锁存严禁覆盖——确保跨机型热插拔或修改 `remoteUsageOverrides` 时原归属 `keyUp` 绝不丢失或变键；实体按压归属在 `physicalVoiceDown == true` 期间严格互斥拒绝其他设备或重复 `keyDown` 覆盖，并以按压实例代际 `currentPhysicalPressGeneration` / `sessionOwnerPressGeneration`、暂存开麦令牌 `micEligibilityEpoch` / `pendingMicOpenToken` 与 BLE 流代际 `activeStreamGeneration` / `expectedStreamGeneration` 三层隔离会话归属——`ATVVBridge` 在 `MIC_REQUEST` 与 `handleCaps` 均通过 `shouldAcceptMicRequestToken()` 校验并匹配 `pendingMicOpenToken`（`micEligibilityEpoch` 仅在资格结束/失效点递增，全新有效实体按下 `isDown == true` 严禁递增以承接同次按压先到的 `MIC_REQUEST`），异步 `cancelPendingMicOpen(expectedToken:)` 仅清除匹配令牌绝不误清后续有效按压；流内重入 `AUDIO_START` 保留既有 `releaseStopWork` 与原截止时间，异步尾音与停流请求携带非空 `expectedStreamGeneration` 在 BLE 队列入队执行及定时回调处双重校验丢弃过期请求且保持单向异步；正常松手按「无归属过滤 → 令牌匹配 → 捕获局部不可变 `pressGen`/`ownsSession`/快照/时长/作废与学习标志 → 清成员归属 → 作废短路 → `sessionActive && ownsSession` 才安排绑定流代际的 `180ms` 尾音（`sessionActive && !ownsSession` 直接返回）、`pendingHoldGate && !ownsSession` 直接返回、非学习态下归属预卷发送绑定流代际 `onRequestStopATVV` 而无会话空闲短按仅发送绑定令牌 `onCancelPendingMicOpen` 且 `stopRequests == 0`」严格 6 步执行；快照实质变化时按 `pressOwnsEngaged = sessionEngaged && ownsSession` 的统一条件 `physicalVoiceDown && !pressOwnsEngaged && !physicalPressInvalidated && next != physicalPressSnapshot` 作废全部未拥有已激活录音的实体按压，并中止尚未正式启动的 `pendingHoldGate`、空预卷待首帧与未首帧会话且配对清理，已 `sessionEngaged` 会话保持原锁存快照且绝不提前停流；`HIDEngine` 按单设备令牌回调 `onDeviceInstanceRemoved`，经 `resetPhysicalVoicePress(deviceID:reason:nowNs:)` 仅在匹配按压来源设备或全局睡眠/全移除时清理按压状态、开启 `600ms` 尾窗、零短按，且仅当 `ownsSession == true` 时对关联会话执行完整配对收尾与绑定流代际关麦，绝不干扰非归属设备、前次按压尾音窗与无实体按压的独立 ATVV 路径），同时通过单次激活定型状态机延迟 UI 通道 `onActiveSceneChanged` 至首轮探测（`< 250ms`）一次发布并在独立非阻塞 `fallbackQueue` 上提供 `250ms` 兜底（迟到首轮结果无论命中子场景、宿主或失败一律迁至 `.settled`）；非新鲜重算（`noteAgentHookEvent` / `updateConfig`）SHALL 在单次 `sceneLock` 临界区内读取并解析最新快照、绝不回写外部快照也不递增失败计数；`runProcessCapture` 管道读取超时 SHALL 返回 `nil`（探测失败）；轮询 1–2 次失败防抖、第 3 次连续失败覆写干净宿主快照回退；按宿主维护 `sawClaudeProcessInHost` 清理跨切窗已退出 Claude Hook；普通桌面应用维持零延迟同步切换。

#### Scenario: 切入运行 agy 的 cmux 或 YouTube Music 的 Chrome 仅发一次气泡，且语音全阶段跨快照替换零混用（含跨机型与重复按下不可变锁存、双层代际与 BLE 尾音重入隔离、学习态边界及按设备断连全态收尾）
- **GIVEN** 案例 A：Ghostty 配置了专属语音工具 A、语音短按宏与方向键长按宏 A，切入运行 `agy` 的 `cmux`（语音工具 B）；在 `20ms` 并发交错执行 `updateConfig`、首轮探测 `cmux → scene:agy_cli` 与语音首帧触发；随后从设置窗切回同一 `cmux`；案例 B：切入播放 YouTube Music 的 Chrome，`80ms` 返回标题；案例 C：实体按下（`hold 450ms`, 短按宏 A, 工具 A）进入 `pendingHoldGate` 后第 `100ms` 分别将快照替换为 ① `.disabled`、② `.immediate`（工具 B）、③ **同代际 `.hold(450ms)` 但工具换为 B**，分别于 `150ms` 松键及持续按住推进过 `450ms`；案例 D：① `AUDIO_START`（`forwardAudio == true`, 工具 A）后首帧前将快照替换为工具 B（或 `.disabled`），② 空预卷满 `holdMs` 到期后首帧前将快照替换为工具 B，随后到达首帧与 `atvvVoiceStopped`；案例 E：① `physicalDown`（`hold 450ms`, 工具 A）→ `MIC_REQUEST`（含 `capsReady == false` 暂存 `pendingMicOpenToken`）→ 第 `50ms` 同代际替换为 `.immediate`（工具 B）或跨代际切场景 → CAPS 返回与第 `80ms` `AUDIO_START` → 首帧；另测（a）无会话空闲短按松手（尚未收到 `AUDIO_START`），（b）跨按压延迟取消开麦交错：`capsReady == false` 时 A 短按松手异步发出 `cancelPendingMicOpen(expectedToken: tA)`，但 B 已获新有效按压且 BLE 队列先处理 B 的 `MIC_REQUEST`（暂存 `pendingMicOpenToken = tB`），随后 A 的旧取消任务执行，最后 CAPS 到达，（c）同次按压 BLE/HID 逆序到达：`capsReady == false` → `MIC_REQUEST` 先到达暂存令牌 → 同一次有效 HID `keyDown` 随后到达 → CAPS 就绪 → 持续按住超过阈值，与（d）**无实体按压暂存开麦跨阻断/关闭态防复活**：`capsReady == false` → `MIC_REQUEST`（`physicalVoiceDown == false`）暂存令牌 → ① 切入 `keyLearnActive = true` → HID `keyDown` → HID `keyUp` → `keyLearnActive = false` → CAPS，以及 ② 空闲进入再退出 `secureInputBlocked` / `applyVoiceMode(false, false)` 恢复后 → CAPS；② 作废后继续按住超过 `600ms`（如 `700ms`）再松手，分别在松手后 `599ms` 与 `601ms` 测试无 HID 按压的独立 ATVV 启动；③ **多设备、跨机型热插拔与重复按下锁存**：（a）A、B 同登记，A 按压作废后未松手仅 A 单独移除（`allRemoved == false`，B 保持连接），测 `599ms`/`601ms`；（b）A 录音（`sessionEngaged == true`）期间 B 按下与松开，再分别测试先移除 B（A 应继续）与先移除 A（A 应立即配对收尾）；（c）Google 遥控器 A 通过 `0x0C:0x0221` 按下语音键并进入录音（首帧清空 `physicalPressSnapshot`），按住期间接入小米遥控器 B（全局 `activeModel` 变为 `rc003`），随后 A 松开 `0x0C:0x0221`，之后 B 按下语音键；（d）热更新 overrides + 重复 `keyDown`：A 按下 `0x0C:0x0221`（锁存 `.voice`）进入录音后，热更新 `remoteUsageOverrides` 将 `0x0C:0x0221` 改映为 `.star`，同设备再次上报重复 `keyDown` 随后松开 `0x0C:0x0221`；④ **HID 断连、独立 ATVV 预卷与 `180ms` 尾音双层代际隔离**：分别测试 A 持有实体按压处于（a）`sessionActive && !sessionEngaged`（含空预卷待首帧）与（b）`sessionActive && sessionEngaged`（`forwardAudio == true, triggerVoiceTool == true`）时 A 断连并继续收到音频帧与后续 `atvvVoiceStopped`；（c）无实体按压独立 ATVV（`sessionOwnerPressGeneration == nil`）① 已首帧激活期间打开学习模式 → 设备 B 按下并单独断连，以及 ② 处于 `.hold(450ms)` `pendingHoldGate` 期间设备 B 正常按下并早于阈值松开；（d）**`180ms` 尾音窗口与 BLE 流代际隔离**：设备 A 首帧激活录音后松手安排 `180ms` 尾音（`sessionOwnerPressGeneration == genA`, `streamGen == s1`），在 `180ms` 内分别测试 ① 设备 B 按下再松手、② 设备 B 按下再单独断连、③ 同设备 A 快速二次按下再松手/断连、④ **设备 B 按下 → 快照变化 → B 松手**（同时测 A 尾音先结束再 B 松手）、⑤ **BLE 流内重入 `AUDIO_START`**：尾音窗口内收到同流保活回响 `0x04 AUDIO_START`、⑥ **跨队列延迟请求**：A 松手发出的 `expectedStreamGeneration = s1` 尾音/停流异步请求滞后执行，期间 BLE 队列已处理 `s1` 的 `AUDIO_STOP` 并启动新流 `s2` 的 `AUDIO_START`；⑤ **异常复位后迟到 `keyUp` 与学习模式边界**：（a）实体按住期间系统睡眠触发 `resetPhysicalVoicePress(deviceID: nil)`，唤醒后满 `601ms` 启动无 HID 独立 ATVV（分别处于 `pendingHoldGate` 与 `sessionEngaged == true`），随后收到原设备迟到 `keyUp`（含带 `deviceID: A` 与 `deviceID: nil`）；（b）首帧激活录音（`physicalVoiceDown == true, sessionEngaged == true, triggered == true`）期间开启学习模式（`keyLearnActive = true`），随后松开实体语音键并结束流；（c）学习模式全周期与退出重入对比：① 全程在学习模式内按下并完成松手，退出学习模式后立即校验 `shouldAcceptATVVSession == true`；② 学习模式内按下 → 保持按住退出学习模式 → 重复 `keyDown` 与迟到 `AUDIO_START` → 松手 → 下一次全新有效按压；③ 学习模式内按下 → 持续按住退出学习模式 → 再次进入学习模式 → 松手（及另一组匹配设备断连）→ 再次退出学习模式并分别在 `599ms` 与 `601ms` 收到迟到 `AUDIO_START`
- **WHEN** 推进事件时间轴与并发交错
- **THEN** 案例 A `0ms` 即同步取消 Ghostty 定时器并提交完整 `cmux` 语音快照（`20ms` 绝不触发 Ghostty 宏或跨版本混合策略），结束后 `activeSceneProfileSnapshot`、`voiceRuleStore` 与 `VoiceBridgeApp._routingSnapshot` 严格一致指向 `(最新配置, scene:agy_cli)` 且仅触发 1 次 `onActiveSceneChanged` 气泡，从设置窗切回触发 0 次多余气泡；案例 B 仅触发 1 次 `scene:yt_music`；案例 C ①/②/③ 均在同一临界区中止旧 `pendingHoldGate` 并统一作废按压，`150ms` 松键零旧短按宏 A 误发，持续按住与 `450ms` 到期零触发、零重启；案例 D ①/② 均零切麦、零热键触发、立刻配对停流（`starts == stops == 1`、`voiceActive == false`）且迟到首帧零写入；案例 E ① 作废时立即以匹配令牌取消 `pendingMicOpenToken` 且 CAPS 返回复检 `currentToken == savedToken` 失败（零 `MIC_OPEN`、零切麦、零工具 B 误触发），（a）无会话空闲短按 `stopRequests == 0`、仅发带令牌 `onCancelPendingMicOpen` 并派发短按动作，（b）A 的延迟 `cancelPendingMicOpen(tA)` 因 `tA != tB` 绝不误清 B 的 `pendingMicOpenToken`，CAPS 就绪后严格为 B 发送恰好 1 次 `MIC_OPEN`，（c）同次有效 HID `keyDown` 不递增 `micEligibilityEpoch`、自然承接先到的 `MIC_REQUEST` 令牌，CAPS 就绪后严格发送恰好 1 次 `MIC_OPEN` 并正常建立录音会话，（d）无论 `physicalVoiceDown` 真假，进入阻断态或 `applyVoiceMode(false, false)` 均已递增 `micEligibilityEpoch` 并取消匹配令牌，①/② 恢复后 CAPS 到达均严格零 `MIC_OPEN`；② 持续按住 `700ms` 期间及松手后 `599ms` 均拒绝启动、松手后 `601ms` 独立 ATVV 正常恢复，③（a）仅 A 移除即触发按压恢复（B 保持正常）、零短按、`599ms` 拒绝、`601ms` 独立 ATVV 恢复，（b）B 的并发按下/松开均被互斥忽略（归属仍为 A），先移除 B 不中断 A 录音，移除 A 立即配对收尾 A 录音，（c）跨机型热插拔后 A 的 `0x0C:0x0221` 松手经设备机型与 usage 锁存正常送达，依据 `sessionActive && ownsSession` 触发 `releaseTails == [180]` 收尾并释放归属（正常短按同样由捕获的局部快照保留短按动作与绑定代际），随后 B 正常取得下一次按压归属，（d）重复 `keyDown` 复用既有 `.voice` 锁存绝不改写为 `.star`，松手消费 `.voice` 正确释放归属且 `releaseTails == [180]` 恰好一次；④（a）立即配对停流（`stops == 1`、`voiceActive == false`）并关麦，后续迟到 BLE 帧全丢弃（零切麦、零热键触发），（b）立即配对结束录音（`stops == 1`、`triggerBegins == 1 && triggerEnds == 1`、还麦一次、`voiceActive == false` 并触发 `onRequestStopATVV` 发 `MIC_CLOSE`），后续迟到 BLE 帧丢弃且后续 `atvvVoiceStopped` 不重复停流或不重复调 `triggerEndHandler()`，（c）① B 单独移除仅清 B 按压状态，原独立录音因 `sessionOwnerPressGeneration == nil` 持续收帧（`stops == 0`、`triggerEnds == 0`、零 `MIC_CLOSE`），② B 在独立预卷期间按下松开命中 `pendingHoldGate && !ownsSession` 直接返回，零 `MIC_CLOSE`、零预卷取消且原独立预卷正常到期激活，（d）①/②/③ 均因新按压代际 `genNew != genA` 判定 `ownsSession == false`，原会话 `180ms` 尾音仅安排一次（`releaseTails == [180]`），不被提前结束、不触发额外 `MIC_CLOSE` 也不被延期重置；④ B 因 `!pressOwnsEngaged` 被快照变化作废（松手零旧短按，即使 A 尾音先结束也不发旧短按）且 A 的原尾音保持不变；⑤ 流内重入 `AUDIO_START` 保留原 `releaseStopWork` 与原截止时间，按期仅停流一次；⑥ 迟到 `s1` 尾音/停流请求因 `s1 != s2` 在 BLE 队列直接丢弃，新流 `s2` 零误停、零截断；⑤（a）迟到 `keyUp` 因 `physicalVoiceDown == false` 在入口直接忽略，不取消独立 ATVV 预卷、不派发短按、不触发 `180ms` 尾音关麦，（b）学习模式下已激活录音松手仍执行第 6 步触发 `releaseTails == [180]`，停流（`stops == 1`）与热键释放（`triggerEnds == 1`）各一次、零短按动作，（c）① 学习内完成松手后退出立即恢复 `shouldAcceptATVVSession == true`；② 跨学习退出持续按住期间重复 `keyDown` 被互斥忽略、迟到 `AUDIO_START` 被拒绝，松手零短按宏、零录音启动、零错误尾音停流且下一次全新有效按压正常恢复；③ 退出学习模式时即不可逆清除 `physicalPressStayedInKeyLearn`，重入学习模式再松手或断连均正常写入 `lastInvalidatedPressAtNs` 开启 `600ms` 尾窗（`599ms` 拒绝、`601ms` 恢复）

#### Scenario: 250ms 兜底、迟到结果（子场景/普通宿主/失败）统一落 `.settled` 及等待期 Hook/配置无竞态
- **GIVEN** 案例 A：切入 `cmux` 首轮探测 `300ms` 返回 `agy`；案例 B：切入 Chrome（或 WebApp）`250ms` 兜底后 `300ms` 返回普通网页标题（或探测失败）；案例 C：切入 `cmux` `100ms` 快切至 `Lark`；案例 D：从 Ghostty 切至 `cmux` `100ms` 分别收到 Claude Hook 与 `updateConfig`
- **WHEN** 推进时间轴与事件序列
- **THEN** 案例 A `250ms` 先发布 `cmux`，`300ms` 迁至 `.settled` 并升级输入/`VoiceRoutingSnapshot` 与 UI 至 `scene:agy_cli`；案例 B `300ms` 同样迁至 `.settled` 更新 `lastSnapshot` 且因场景未变不重复弹气泡；案例 C 旧探测与旧兜底均因代际过期丢弃；案例 D Hook 绑定到 `cmux` 不抢发宿主 UI，`updateConfig` 刷新等待期宿主路由且不重放旧 Ghostty 快照

#### Scenario: 单临界区防同代际 Hook 倒灌、`ps` 读管道超时判失败与跨切窗 Claude 退出清理
- **GIVEN** 案例 A：处于 `cmux + agy`（或 `Chrome + YouTube Music`）稳定态，并发交错执行 Hook 重算与第 3 次连续失败回退，随后立刻调用 `updateConfig`，最后第 4 次新鲜探测成功恢复；案例 B：模拟 `ps` 进程退出码为 `0` 但管道读取超过 `150ms` 超时；案例 C：`cmux + claude` 活跃并记录 Hook → 切至 Chrome → 后台 Claude 退出 → 切回 `cmux` 且首轮 `ps` 完整成功返回 `[]`
- **WHEN** 逐次驱动并发交错、超时捕获与切换序列
- **THEN** 案例 A 第 1–2 次失败保留子场景，第 3 次失败原子覆写 `lastSnapshot` 为干净宿主快照，同代际 Hook 与 `updateConfig` 均在单次锁内读取最新快照绝不回写旧 `agy` 或增加失败计数，第 4 次成功恢复并清零计数；案例 B `runProcessCapture` 返回 `nil`（计入探测失败防抖而非误作空进程树 `[]` 清 Hook）；案例 C 凭 `sawClaudeProcessInHost` 命中 `cmux` 立即清零过期 Hook 并停在 `cmux`

## ADDED Requirements

### Requirement: 配置前向迁移（v14→v15）彻底清理层 1 数据、引用与空字典键
系统 SHALL 在 `MappingConfig.currentVersion` 升至 `15` 时通过 `migrateConfigIfNeeded(_:)` 幂等执行 v14→v15 前向迁移：移除所有 profile 的 `layers["1"]`、所有位置（含宏步骤）的 `.layerMomentary(1)`/`.layerToggle(1)` 引用，先将空 `layers` 字典归一化为 `nil` 再清除所有变空键记录（含仅含 `layers["1"]`、原本为 `layers: {}`、递归清理后变空及仅含旧 `gesture` 解码变空的键），保留空 profile 字典并无损保留其余非层 1 用户自定义绑定；同时引擎运行时 SHALL 拒绝激活非 `2`/`3` 层。

#### Scenario: 加载含 layers["1"]、空 layers 字典、层 1 动作引用与历史 gesture 的旧配置幂等迁移至 v15
- **GIVEN** 一份 `version: 14` 配置，包含：① 仅含 `layers["1"]` 的 `home` 键；② 原本含 `layers: {}` 的 `left` 键；③ 仅含 `layers["2"] = .layerToggle(1)` 的 `right` 键；④ 仅含旧 `gesture` 的 `ok` 覆盖键；⑤ `power.hold = .layerMomentary(1)` 与含 `.layerToggle(1)` 步骤的宏；⑥ 用户自定义 `power.double = macro("since1996")`、`volUp.hold`、`ok.hold` 与有效层 2/层 3 绑定；⑦ 迁移后全部键被清空的某场景 profile
- **WHEN** 解码并连续两次调用 `migrateConfigIfNeeded`，再向引擎注入手工构造的 `.layerToggle(1)`
- **THEN** 解码零报错、版本升至 `15`、两次迁移结果完全一致；①–④ 空键均被归一化清除（零残留 `layers: {}`），⑤ 层 1 引用全部清理，⑥ 非层 1 用户绑定 100% 保留，⑦ 空 profile 字典保留；运行时手工注入的 `.layerToggle(1)` 被安全忽略不进入层 1
