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

完成 AgentController V1.2.1 交互与核心体验修复：彻底移除不适配实机单键上报的 OK 组合键、修复生效场景下继承槽位编辑与方向键长按/双击触发、按 macOS 内核限制收口安全输入模式并以屏底浮层提示可用键、修复菜单栏气泡首帧定位偏移与退场分层残留，并消除终端/浏览器复合场景切换时的双气泡闪烁。

**成功标准**：
1. OK 组合键运行时代码、`OKComboHintView`、检查器第 4 槽、舞台「按住 OK 组合」标签、内置预设 `layers["1"]`、`gesture` 字段及关联 Markdown spec/plan/文档条目全部清除，旧 `config.json` 前向迁移至 v15 不报错且完整保留其余用户绑定；系统功能菜单高危项「按住 OK 3 秒确认」完整保留。
2. 非全局生效场景下编辑 `[继承]` 槽位：选「无」可显式禁用并一键恢复继承，改其他动作写本场景 `[专属]` 覆盖，行尾提供快捷改全局入口（独立弹窗内不污染主映射页视图范围）。
3. 方向键绑定长按或双击动作（含宏）后在基础态正常触发，短按维持原生方向保护；未绑定长按/双击的方向键维持零延迟原生直通与系统连发。
4. Secure Input 开启保护态下，方向/OK/返回（内核级映射为 Delete）/音量（及静音）真实可用，其余非原生功能键静默防误触；屏底展示非抢焦可用键浮层，关闭保护或暂停/退出后自动收起，所有 UI 文案不再宣称经 IOHID 触发宏。
5. 菜单栏对话气泡冷启动与文案切换首帧位置和尖角精准对齐图标；消失回收时中间文字图标与两侧液态玻璃边缘完全同步淡出，快速连续显隐无竞态残留。
6. 切入运行 CLI Agent 的终端（如 cmux + agy / Ghostty + claude）或运行 YouTube Music 的浏览器时仅弹出 1 次最终子场景气泡，从设置窗切回不重复弹气泡，单次 `ps` 轮询超时不降级抖动。
7. `./build.sh` 编译通过，全量 `--self-test` 与零 Emoji 校验全绿。

## 非目标

- 不为多键上报遥控器保留 OK 组合键兼容层或隐藏配置入口。
- 不在安全输入模式下引入菜单栏快捷宏或 BLE 非 HID 补位触发入口。
- 不修改系统功能菜单高危项（退出当前 App / 锁屏 / 显示器睡眠）的「持续按住 OK 3.0s 确认」机制。
- 不改动 `.spec-dev/` 下已归档的历史静态 HTML 原型文件，仅清理 Markdown spec/plan 与根目录文档中的 OK 组合键条目。
- **不可接受的结果**：
  1. 清理 OK 组合键时误删系统功能菜单 3.0s 按住 OK 确认或丢失旧 `config.json` 中其他用户自定义宏/快捷键。
  2. 独立编辑弹窗内点击「改全局」污染主映射页 `mappingViewScope`、`selectedKey` 或实时 `activeScene`。
  3. 未绑定长按/双击的方向键失去原生 autorepeat 连发或出现双击延迟。
  4. 安全输入暂停态（`.secureInputPaused`）漏放返回键 Delete 或音量键，违背暂停全静默铁律。
  5. 菜单栏气泡快速连续 `show -> hide -> show` 时被旧完成回调误隐藏。
  6. 切入普通非复合桌面 App（如 Spotify / 微信 / 飞书）引入任何探测延迟，或在终端 `ps`/AX 卡顿时无限期挂起场景切换。

## 关键决策

- **OK 组合键彻底移除**（用户明确决定）：全量删除关联代码、预设、自测、Markdown spec/plan（含修订现行 active spec `.spec-dev/2026-12-08-04-v1-ui-redesign-and-readme/spec/v1-ui-redesign-and-readme-design.md` 与其 plan）及 `DESIGN.md` / `Architecture.md` / 四语 `README*.md` 条目；`ConfigMigration.currentVersion` 升至 `15` 清理既有 `config.json` 的 `layers["1"]`，`KeyBinding` 删除 `gesture`（Swift `Codable` 自动忽略未知旧键）。
- **生效场景继承槽位编辑语义**（用户明确决定）：保持「改动 = 本场景 `[专属]` 覆盖」；选「无」在全局存在有效动作时写 `Action.none`（显式禁用，右侧可点恢复继承），全局无有效动作时置 `nil`；`[继承]` 行尾对称放 `22×22` 改全局按钮（主映射页切 `mappingViewScope = .global` 保持 `selectedKey`；独立弹窗内切换弹窗局部全局视图态，不污染主映射页）。
- **安全输入保护态收口与屏底可用键浮层**（用户明确决定 + 内核实证）：移除 `.secureInputCaptured` 与 `IOHIDOnlyFilter` 安全输入放行；`nativeInSecureInput` 扩充至 `[.up, .down, .left, .right, .ok, .volUp, .volDown, .mute]`；`.secureInputBase` 在 `hidutil` 内核层将 `.back` 源 usage（`0x07:0xF1` / `0x0C:0x0224`）映为 Keyboard Delete（`0x07:0x2A`），`.secureInputPaused` 全静默至 `F21`；复用屏底 `HintBar` 在安全输入保护态展示真实可用键与「安全输入中 · 宏已暂停」。
- **气泡与提示条渲染协议**（代理工程裁决）：`FloatingBadgeHostView` 与 `HintBarHostView` 改为常驻值类型内容视图，先同步更新 `rootView`、测量 `fittingSize` 并 `panel.setFrame`（移除 `SpeechBubbleShape.animatableData`），再以窗口级 `NSAnimationContext` 动画 `panel.animator().alphaValue` 配单调代际令牌管理 `orderOut(nil)`。
- **复合宿主场景单次定型**（用户追加需求 + 代理工程裁决）：`KeyMapperApp.handleActivatedExternalApp` 对 `SceneMatcher.needsAsyncProbe` 为真的宿主跳过空白 `quick` 广播，等首轮异步探测一次定型并附带 `250ms` 同代际兜底；`LiveSceneProber.terminalDescendants` 返回 `[TerminalProcessInfo]?`，捕获失败返回 `nil` 时该轮询跳过不降级。
- **界面原型豁免说明**（既有界面约定复用）：本次界面变更均为基于既有 `v1-design-v16` / `DESIGN.md` 组件的局部收口与动画修复，无新增页面或布局重设计，按 `visual-preview` 契约跳过 HTML 原型，实施后通过 `--self-test`、`--snapshot` 与实机验证。
- **关键跨模块接口签名**：
  - `KeyInspectorView`：`onEditGlobal: (() -> Void)? = nil`；`KeyInspectorLayout.primarySlots = [.tap, .hold, .layer(2)]`；`AnnotationLayer.stageCases = [.base, .layer2]`。
  - `KeyRemapper.MappingMode`：`.relay`、`.secureInputBase`、`.secureInputPaused`、`.secureInputPassthrough` 四态；移除 `TapRoute.okDown`。
  - `SceneProbeSnapshot`：`terminalProcesses: [TerminalProcessInfo]?`（`nil` 表示未探测或探测失败，非空/空数组表示真实探测结果；常规 `init` 默认 `[]` 兼容既有单测）。

## REMOVED Requirements

### Requirement: 按住 OK 组合键与组合提示浮层
> 移除原因：实机小米蓝牙遥控器 2 Pro（FW 2671）固件物理单键上报限制，经用户明确决定彻底移除该功能及全部关联代码、配置预设、文档、spec 与 plan（保留系统功能菜单高危项「按住 OK 3 秒确认」）。

## MODIFIED Requirements

### Requirement: 单键检查器主槽位与生效场景继承槽位编辑（由固定 4 槽精简为 3 槽，修复继承槽位选「无」弹回并新增快捷改全局入口）
单键检查器主区 SHALL 恒定展示 3 个主槽位（`日常直按`、`长按动作`、`TV 专属模式`）与固定 `60px` 上下文说明槽，切键垂直位移为 `0.0px`；在非全局场景下，对 `[继承]` 槽位选择「无」SHALL 写入本场景显式禁用（`Action.none`）并标为 `[专属]` 且支持一键恢复继承，同时在 `[继承]` 槽位行尾提供直达全局默认编辑的快捷入口（独立弹窗内不污染主映射页视图状态）。

#### Scenario: 主检查器固定 3 槽且切键零垂直跳动
- **GIVEN** `KeyInspectorView` 折叠区收起，在任意场景依次选中 `.up`、`.ok`、`.home`
- **WHEN** 渲染主槽位卡片与上下文说明槽
- **THEN** 主区始终只展示 `日常直按`、`长按动作`、`TV 专属模式` 3 槽（不再出现 `按住 OK 组合` 或 OK 占位行），各键切换时下方 `60px` 说明槽与语音策略卡垂直位移为 `0.0px`

#### Scenario: 生效场景对继承槽位选「无」显式禁用并可恢复继承
- **GIVEN** `global` 配置了 `volUp.hold = macro("since1996")`，当前检视生效场景 `scene:agy_cli` 且该槽位显示 `[继承]`
- **WHEN** 用户在 `scene:agy_cli` 下将该槽位选为「无」，随后点击行尾「恢复继承」按钮
- **THEN** 选「无」后写入 `scene:agy_cli["volUp"].hold = Action.none`，界面显示「无」与暖琥珀 `[专属]` 标且运行时在 `scene:agy_cli` 不触发该宏（其他场景仍正常触发）；点「恢复继承」后移除该覆盖并恢复显示 `[继承]` 与原宏

#### Scenario: 生效场景清除无全局继承的专属覆盖不残留 Action.none
- **GIVEN** `global` 未配置 `menu.double`，当前场景 `scene:agy_cli` 专属配置了 `menu.double = focusInput`
- **WHEN** 用户在 `scene:agy_cli` 下将 `menu.double` 选为「无」
- **THEN** 直接移除 `scene:agy_cli["menu"].double`（置 `nil` 而不写入 `Action.none`），槽位回到未设置态

#### Scenario: 生效场景与独立弹窗点击继承槽位快捷改全局入口
- **GIVEN** 案例 A：主映射页处于 `.activeScene`（`scene:agy_cli`），选中 `.power` 且 `power.double` 为 `[继承]`；案例 B：非生效场景 `com.spotify.client` 在独立弹窗中打开，主映射页停在 `scene:agy_cli` 且选中 `.ok`
- **WHEN** 分别点击 `[继承]` 槽位行尾的快捷改全局按钮
- **THEN** 案例 A 主映射页切至 `mappingViewScope = .global` 且 `selectedKey` 保持 `.power`；案例 B 仅在独立弹窗内部切换至全局编辑视图（可一键返回 `Spotify`），主映射页 `mappingViewScope`、`.ok` 选中态与实时生效场景均不受影响

### Requirement: 遥控器舞台标签与 HUD/详情对显式禁用槽位的过滤（舞台顶栏由 3 标签精简为 2 标签，且统一过滤 Action.none）
遥控器 3D/2D 舞台顶栏 SHALL 仅展示 `日常直按` 与 `TV 专属模式` 2 项层标签；控制模式 HUD、屏底提示条、舞台标注与映射详情表 SHALL 将 `Action.none` 视为本场景已禁用空槽位，不将其作为有效绑定项展示。

#### Scenario: 舞台顶栏仅展示两项层标签且动作选择器不含层 1
- **GIVEN** 打开主映射页宽/窄窗及独立编辑弹窗的遥控器舞台与 `ActionPicker`
- **WHEN** 检查舞台层标签列表与 `ActionPicker` 功能模式子菜单
- **THEN** 舞台顶栏仅含 `日常直按`、`TV 专属模式` 2 项；`ActionPicker` 的按住/开关功能模式菜单仅列出层 2（App 控制模式）与层 3（App 导航模式），不含层 1

#### Scenario: 场景显式禁用层 2 槽位后 HUD 与提示条不展示空动作
- **GIVEN** `global` 配有 `home.layers["2"] = keyStroke("c", ["left_ctrl"])`，当前场景配置 `home.layers["2"] = Action.none`
- **WHEN** 生成 `controlModeRows`、`islandCheatStripRows` 与 `HintBarCatalog.hints(forLayer: 2, ...)`
- **THEN** 返回列表中不包含 `home` 项（不出现「无」条目）

### Requirement: 基础态方向键的长按与双击触发（取消对方向键长按/双击的硬编码拦截，同时保留基础态短按原生光标保护）
系统 SHALL 保留基础态（layer 0）方向键短按的原生光标键语义；仅当某方向键在当前有效配置下既无有效长按动作也无有效双击动作（或 `doubleMs == 0`）时，系统才将该方向键纳入 `nativeDirections` 走零延迟原生改写放行，否则 SHALL 交由映射引擎处理短按、长按与双击动作（含宏）。

#### Scenario: 未绑长按与双击的方向键维持原生直通与连发
- **GIVEN** 当前生效配置中 `.left` 未绑定 `hold` 与 `double`，`.up` 绑定了 `hold = macro("hello")`
- **WHEN** 计算 `TapRoute.nativeDirections` 并分别以 `directionVerdict` 判定 `.left` 与 `.up` 的按下及 `isRepeat == true`
- **THEN** `.left` 在 `nativeDirections` 内，按下与重复事件均返回 `.rewrite(123)` 保持原生连发；`.up` 不在 `nativeDirections` 内，按下返回 `.engine`、重复事件返回 `.drop`

#### Scenario: 方向键绑定长按宏时短按发原生方向、长按触发一次宏
- **GIVEN** `.up` 配置 `hold = macro("hello")` 且无 `double`
- **WHEN** 案例 A：短按 `.up` 后在 `holdMs` 内松开；案例 B：按住 `.up` 超过 `holdMs`（期间伴随系统 autorepeat）后松开
- **THEN** 案例 A 零双击延迟立即输出原生 `up_arrow`；案例 B 满 `holdMs` 触发一次 `macro("hello")` 且松开时不补发 `up_arrow`

#### Scenario: 方向键绑定双击宏且支持关闭双击窗口或场景禁用回退原生直通
- **GIVEN** `.down` 全局配置 `double = macro("world")`，`doubleMs = 250`
- **WHEN** 案例 A：窗口内连按两次 `.down`；案例 B：单击 `.down` 超时 `250ms`；案例 C：将 `doubleMs` 置 `0` 或在当前场景置 `down.double = Action.none`
- **THEN** 案例 A 触发 `macro("world")`；案例 B 超时后输出原生 `down_arrow`；案例 C `.down` 自动回到 `nativeDirections` 恢复原生直通

### Requirement: 安全输入模式（Secure Input）防误触收口与屏底可用键浮层（恢复音量与返回退格可用性，删除失实 IOHID 宏宣称并展示屏底可用键浮层）
系统 SHALL 按 macOS 内核限制移除 `.secureInputCaptured` 态与「经 IOHID 触发宏」宣称；开启安全输入保护时，方向键、OK、音量±（及静音）SHALL 维持系统原生、返回键 SHALL 在 `hidutil` 内核层映射为 Keyboard Delete（`0x07:0x2A`）、其余非原生功能键静默映为 `F21` 防误触，并在屏幕底部展示非抢焦可用键浮层；关闭保护时切至 `.secureInputPassthrough`（仅语音键静默）并抑制屏底浮层；暂停态（`.secureInputPaused`）SHALL 始终最高优先将含返回键在内的全部遥控键静默至 `F21`。

#### Scenario: 开启安全输入保护时方向/OK/返回/音量可用且非原生功能键静默
- **GIVEN** 遥控已连接且未暂停，`secureInputTakeoverEnabled == true`，系统进入 Secure Input
- **WHEN** 检查 `KeyRemapper.mappingMode`、`KeyRemapper.pairs(for: .secureInputBase, model:)`（涵盖小米与 Google 机型）与 `IOHIDOnlyFilter.allowedKeys`
- **THEN** 模式为 `.secureInputBase`；方向/OK/音量±/静音不改映（维持系统原生）；返回键源 usage 映为 `0x07:0x2A`（Delete）；Home/Menu/TV/Power/Voice 映为 `F21`；`IOHIDOnlyFilter.allowedKeys` 返回空集

#### Scenario: 进入安全输入保护态展示屏底非抢焦可用键浮层并在退出或暂停时自动收起
- **GIVEN** 遥控已连接、开启安全输入保护且未暂停，系统分别进入与退出 Secure Input（含切换至暂停态）
- **WHEN** 评估 `HintBarCatalog.visible(overlayActive: false, layer: 0, secureInput:)`、`SecureInputTips.hintBarItems(...)` 与通用页/横幅文案
- **THEN** 进入安全输入时 `visible == true`，屏底非抢焦浮层展示真实可用键（方向移动光标、OK 确认、返回删除、音量调音量，Google 机型含静音）及「安全输入中 · 宏已暂停」；所有文案零 Emoji 且不含「经 IOHID 触发宏」或「TV 层（支持方向宏）」；退出安全输入、关闭保护或进入暂停后浮层自动收起

#### Scenario: 关闭保护与暂停态优先级符合防泄漏铁律
- **GIVEN** `secureInputTakeoverEnabled == false`
- **WHEN** 案例 A：未暂停进入 Secure Input；案例 B：已暂停进入 Secure Input
- **THEN** 案例 A 进入 `.secureInputPassthrough`（仅语音静默至 `F21`，不含返回键改映且抑制屏底浮层）；案例 B 仍最高优先进入 `.secureInputPaused`（含返回键在内的全部遥控键映为 `F21` 全静默）

### Requirement: 菜单栏弹出对话气泡的精准首帧定位与同步整体退场（消除首帧错位偏移与退场中间先消失边缘滞留）
菜单栏对话气泡 SHALL 在显示前基于常驻内容视图同步完成真实尺寸测量与窗口最终帧定位后再淡入显示，杜绝冷启动或切换文案时的瞬时偏移与尖角漂移；退场回收 SHALL 采用整窗级同步淡出并在动画结束后按代际令牌安全隐藏，保证文字、图标、液态玻璃背景与描边完全同步消失（屏底 `HintBar` 同步采用该定位与淡出机制）。

#### Scenario: 菜单栏气泡冷启动与文案切换首帧位置和尖角精准对齐
- **GIVEN** 菜单栏气泡初始处于隐藏态，随后首次弹出 `"Antigravity CLI 布局"`，接着切换为更短文案 `"安全输入"`
- **WHEN** 触发 `show()` 完成布局并显示面板
- **THEN** 首次显示前 `panel.frame` 已按 `"Antigravity CLI 布局"` 的真实测量尺寸与 `bubbleLayout` 定位完成，`tailCenterX` 直接对齐图标中心无漂移；切换为 `"安全输入"` 时窗口宽与尖角同步重算定位，无空尺寸 `64×30` 闪跳

#### Scenario: 菜单栏气泡同步整体退场且中途重新弹出无竞态误隐藏
- **GIVEN** 菜单栏气泡当前可见（`alphaValue == 1.0`）
- **WHEN** 案例 A：触发 `hide()` 完成退场；案例 B：触发 `hide()` 后在淡出完成前立即再次调用 `show()`
- **THEN** 案例 A 内容视图保持挂载，整窗 `alphaValue` 平滑同步淡出至 `0` 后 `orderOut(nil)`，不存在中间文字图标先于两侧玻璃边缘消失的现象；案例 B 新代际令牌使旧退场回调失效，气泡保持可见不被误隐藏

### Requirement: 复合宿主场景切窗单次定型防双气泡（终端/浏览器切窗不再先闪宿主气泡再闪子场景气泡，且单次进程探测超时不降级抖动）
前台切入支持复合子场景的宿主应用（终端 / 浏览器 / WebApp）时，系统 SHALL 等待首轮异步探测一次定型后再发布权威场景与气泡提示（首轮探测超过 `250ms` 时先按宿主场景兜底且受切窗代际保护），普通桌面应用维持零延迟同步切换；终端进程树探测单次捕获失败（超时）时 SHALL 保留当前权威场景，不误降级为宿主终端触发往返气泡。

#### Scenario: 切入运行 agy 的 cmux 仅触发一次 Antigravity CLI 场景变更与气泡
- **GIVEN** 当前权威场景为 `com.google.Chrome`，用户切至运行 `agy` 的 `com.cmuxterm.app`（cmux）
- **WHEN** 激活回调触发后首轮异步探测在 `250ms` 内返回含 `agy` 前台进程的快照；随后用户从设置窗切回同一个 `cmux`
- **THEN** 切入时 `onActiveSceneChanged` 仅触发 1 次且直接为 `scene:agy_cli`（不先发 `cmux` 气泡再发 `Antigravity CLI` 气泡）；从设置窗切回时最终场景仍为 `scene:agy_cli`，触发 0 次多余气泡

#### Scenario: 首轮探测超时兜底与轮询单次 ps 失败防抖动
- **GIVEN** 案例 A：切入 `cmux` 时首轮异步探测耗时超过 `250ms`；案例 B：已在 `cmux + agy`（`scene:agy_cli`）稳定态，一次 500ms 轮询 `ps` 超时返回探测失败（`terminalProcesses == nil`）
- **WHEN** 分别到达 `250ms` 兜底时机与收到失败探测快照
- **THEN** 案例 A 在 `250ms` 时先切至 `cmux` 兜底不阻塞遥控映射（若在此前已切往其他 App 则旧兜底因代际过期被丢弃）；案例 B 忽略该次失败快照，保持 `scene:agy_cli` 不降级至 `cmux`、不重复弹气泡

## ADDED Requirements

### Requirement: 配置前向迁移自动清理历史层 1 绑定
系统 SHALL 在加载低于 v15 的 `config.json` 时自动执行前向迁移（v14 → v15），移除所有 profile 中残留的 `layers["1"]` 条目及因此变空的字典或键记录，同时完整保留其余所有用户自定义绑定与设置。

#### Scenario: 加载含历史 layers["1"] 与 gesture 字段的旧配置安全迁移至 v15
- **GIVEN** 一份旧版 `config.json`（含 `version: 14`、`global` 与各场景的 `layers["1"]`、历史 `ok.gesture` 字段以及用户自定义的 `power.double`、`volUp.hold`、`ok.hold`）
- **WHEN** 解码并执行 `ConfigMigration.migrate`
- **THEN** 解码零报错，版本升至 `15`，所有 profile 中不再存在 `layers["1"]`；用户自定义的 `power.double`、`volUp.hold`、`ok.hold` 与层 2/层 3 绑定 100% 完整保留
