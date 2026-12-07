# AgentController V1 品牌、CI 云端基建与核心引擎重构 设计

## 目标与成功标准

> 原始需求：见 Roadmap `.spec-dev/roadmaps/2026-12-07-01-miremote-v2-overhaul.md` 子项目 #1（V1 品牌与 CI 云端基建 + 核心引擎重构），以及经用户定稿的设计系统 [DESIGN.md](../../../DESIGN.md) 与技术架构 [Architecture.md](../../../Architecture.md)。

在全程基于 GitHub Actions CI（`runs-on: xcode-27`，本地不安装 Xcode）的工程约束下，完成项目向 **AgentController V1（`v1.0.0`，新包名 `com.agentcontroller.app`，固定签名证书 `AgentController Dev`）** 的身份升级、解除上游仓库关联并清理历史旧版宣传物料；补齐云端全分支编译/自检诊断注解/打包签名门禁与测试产物闭环；同时一次性重构核心按键与动作引擎：实现 macOS Secure Input（安全输入态）下的混合接管、真实虚拟键码宏输入与四处非抢焦 Tips 提示，消除单手盲操三大交互陷阱（调度中心 20s 盲猜劫持、菜单长按与逃生键冲突、电源键误熄屏与模态套娃），预留多遥控器扩展键枚举，并修复跨线程 AppKit/AX 调用、合成 `F13–F20` 自环吞键与 AX 无超时卡死等底层隐患。

**成功标准**：
1. 项目身份、打包配置与仓库完成 V1 切换：应用名 `AgentController`、版本 `1.0.0`、Bundle ID `com.agentcontroller.app`、固定开发签名证书 `AgentController Dev`，配置目录迁移至 `~/Library/Application Support/AgentController/config.json`（首次启动若存在旧 `MiRemote/config.json` 自动只读导入）；清理历史旧版遗留文档与旧宣传图片/视频素材（保留 `DESIGN.md`、`Architecture.md`、`.spec-dev/`、工程脚本与开源许可证），并解除与上游仓库关联。
2. 任意分支推送或 PR 均触发 GitHub Actions CI（`runs-on: xcode-27`）：完成脚本语法检查、Debug 与 `RELEASE=1` 双构建、`--self-test` 全绿、临时测试证书下的 `scripts/package.sh` + `scripts/package-lint.sh` 全绿、`--snapshot` 零崩溃并上传 `ui-snapshots` 与 `AgentController-Test.zip` 工件；编译报错与全部 `selfCheck()` 子断言失败均转换为 `::error::` 注解。
3. Secure Input 开启且未暂停时：基础态下方向/OK/音量保持内核原生输入，`Home/菜单/TV/电源/返回` 经 `IOHIDManager` 路由至 `MappingEngine` 可直接触发宏与切入层 2；进入层 2（或浮层/鼠标捕获态）后全部 12 个非语音键切换为 `F21` 静默并由 `IOHIDManager` 全量接管以支持全键位宏；ASCII 宏文本按真实虚拟键码逐键合成，同时在屏幕角落胶囊、屏底提示条、菜单栏面板与设置窗横幅给出非抢焦的安全输入 Tips 提示（零 Emoji）。
4. 浮层、鼠标模式与层锁定保持单模态互斥；移除 `TransientSystemUI` 20s 盲猜计时器；`1.5s` 菜单逃生键仅在按压起始已处于非基础态时生效；默认电源键重整为「短按=鼠标模式、长按=熄屏」（`MappingConfig.currentVersion = 9` 平滑迁移未改动的旧默认配置）；基础态长按返回键支持每 `75ms` 连续退格；窗口选择器默认定位上一窗口（`index = 1`）；全部浮层/HUD/提示条与鼠标模式支持多显示器活跃屏跟随与跨屏移动；`RemoteKey` 预留 `mute`、`playPause`、`inputSource`、`youtube`、`netflix`、`star` 扩展键。
5. 合成按键携带进程自签标记跳过自身 `TapEngine`（`F13–F20` 不自环）；`ActionRunner` 统一在主线程执行；`FocusInput` 具备单节点 `0.25s` 与总计 `400ms` 超时上限且不再点击几何中心篡改光标；`SlotResolver` 成为 `KeyBinding` 槽位合并的唯一实现。

## 非目标

- 不在本子项目实施 4 款遥控器 `0x0C` 键表、`SceneKit` 3D `.usdz` 视图与全屏 3D 预览（归属 Roadmap 子项目 #2；本子项目仅预留 `RemoteKey` 扩展枚举值以防后续破坏序列化）。
- 不在本子项目实施多语音工具热键探测与 BlackHole 2ch 内置安装器（归属 Roadmap 子项目 #3；仅让 `VoiceTrigger` 共享合成 `CGEvent` 自环跳过标记）。
- 不在本子项目新增 7 款 AI Agent 与 4 款音乐播放器场景预设及官方品牌 Logo 资源打包（归属 Roadmap 子项目 #4）。
- 不在本子项目实施全窗体 SwiftUI UI/UX 视觉重设计、4 套同向动效浮层或用真机截图重写最终 V1 `README.md`（归属 Roadmap 子项目 #5）。
- **不可接受的结果**：
  1. Secure Input 期间任何中转键（`F13–F20`、小键盘 Clear/除/乘）或 `Home/菜单/TV/电源` 的原生 HID 副作用泄漏进密码输入框，或安全输入 Tips 抢夺当前密码框的键盘焦点。
  2. 暂停遥控（`suspended == true`）期间，在常规态或 Secure Input 态下有任何遥控键（含 `back 0xF1`）触发动作或输出字符。
  3. 破坏固定 Bundle ID `com.agentcontroller.app` 与固定证书 `AgentController Dev` 的 DR 锚定校验，或 `v8 -> v9` 迁移覆盖了用户已自定义的电源键绑定。
  4. 在任何本子项目新增或修改的界面提示文案中引入 Emoji。

## 关键决策

- **品牌升级与仓库解耦**（用户明确决定）：项目更名为 **AgentController**，版本初始化为 `1.0.0`，Bundle ID 更换为 `com.agentcontroller.app`，开发自签证书命名为 `AgentController Dev`；配置持久化迁至 `~/Library/Application Support/AgentController/config.json`（首次启动若新路径无配置且旧路径 `~/Library/Application Support/MiRemote/config.json` 存在，自动只读复制迁移，保留用户自定义绑定）。解除 Git 上游关联，清理仓库内旧版 `MiRemote` 宣传图片/演示视频/过时历史报告文档（`BUGFIX-REPORT.md`、`FIELD-TEST.md`、`HANDOFF.md`、`RELEASE-STEPS.md`、`TESTPLAN.md`、`mockups/` 与旧 `docs/` 物料），保留 `DESIGN.md`、`Architecture.md`、`.spec-dev/`、`LICENSE`、`CLAUDE.md` 与 `README.md`（`README.md` 待子项目 #5 截全 V1 实机图后按 `beautify-github-readme` 规范重写）。
- **全局视觉定稿与设计系统基线**（用户明确批准）：
  - 定稿设计系统：`DESIGN.md`（已通过官方 `npx @google/design.md lint DESIGN.md` 检测：`0 errors, 0 warnings`，19 色值 WCAG AA 合规，零 Emoji）。
  - 定稿交互原型：`.spec-dev/2026-12-07-02-agentcontroller-v1-core/spec/assets/v1-design-v16/index.html`（v16 定稿，SHA-256 `a261457e...`，涵盖主设置窗宽/窄双形态、共面 3D 旋转标注、全屏 3D 预览、4 套同向动效浮层、菜单栏「当前启用场景」行与 Secure Input 桌面提示；原型中的蓝牙连接、按键事件与系统状态为交互模拟，本子项目率先对齐其中 Secure Input 四处非抢焦 Tips 与零 Emoji 铁律）。
  - 技术栈约定：100% Apple 原生 `SwiftUI + AppKit + SceneKit`，零第三方 UI 框架依赖，经 `build.sh`（`swiftc`）在 GitHub Actions `xcode-27` 编译。
- **既有 UI Spec 局部取代关系**（用户明确决定旧 UI Spec 仅作现状参考，将于 #5 整体取代）：本子项目局部调整旧 Spec 三条边界：(1) 默认电源键改为短按鼠标模式/长按熄屏与单模态互斥；(2) 菜单栏 `statusLine` 在安全输入态显示 `已连接 · 安全输入（支持宏）`（零 Emoji）；(3) 角落胶囊与 `HintBarView` 在安全输入态展示非抢焦安全输入 Tips，全部浮层改定位至当前活跃显示器。
- **Secure Input 四态映射与 IOHID 联动路由**（用户明确决定混合安全接管）：`KeyRemapper.MappingMode` 定义为四态——
  - `.relay`：常规态，11 主控键映中转键、`voice` 映 `F21(0x70)`，`TapEngine` 接管，`IOHIDOnlyFilter` 仅放行 `[.back]`；
  - `.secureInputBase`：Secure Input 开启 + 未暂停 + 基础无捕获态（`effectiveLayer == 0 && !okDown && !uiCapture && !mouseCapture`），`方向/OK/音量±` 撤除中转保持内核原生，`Home/菜单/TV/电源/语音` 映 `F21` 静默，`IOHIDOnlyFilter` 放行 `[.back, .home, .menu, .tv, .power]` 进 `MappingEngine`；
  - `.secureInputCaptured`：Secure Input 开启 + 未暂停 + 捕获态（进入层 2/3、按住瞬时层、打开浮层或鼠标模式），11 主控键与 `voice` 全映 `F21` 静默，`IOHIDOnlyFilter` 放行除 `.voice` 外的全部非语音键进 `MappingEngine`，退出捕获态回层 0 后自动切回 `.secureInputBase`；
  - `.secureInputPaused`：Secure Input 开启 + 已暂停，全部映 `F21` 静默且 `IOHIDOnlyFilter` 放行空集 `[]`（常规暂停态同样拦截 `.back`）。
- **Secure Input 非抢焦 Tips**（用户明确要求，严格零 Emoji）：复用 `.nonactivatingPanel` + `ignoresMouseEvents = true` 点穿面板：(1) 活跃屏右下角 `FloatingBadgeController` 显示 `安全输入 · 方向/OK原生 · 功能键与TV层可执行宏`（叠层 2 时显示 `安全输入 · App 控制 · <App名>`）；(2) `showHintBar == true` 时屏底 `HintBarView` 显示当前安全输入可用键位与宏绑定摘要；(3) 菜单栏 `statusLine` 显示 `已连接 · 安全输入（支持宏）`；(4) 设置窗顶部展示 `StatusBanner(.info)`（SF Symbol `lock.shield`，零 Emoji）。
- **宏文本双轨合成机制**（代理选择）：`MacroEngine.typeText` 对 ASCII 可打印字符（`0x20...0x7E`）及 `\n`/`\t` 按 ANSI 美式键盘表反查 `(CGKeyCode, needsShift)` 逐字符发送真实虚拟键码 `keyDown`/`keyUp`（附 `.maskShift` 与自签标记，间隔 `4ms`）；对非 ASCII Unicode 字符沿用不拆分 UTF-16 代理对的 `keyboardSetUnicodeString` 分段注入。
- **单手盲操状态机与默认电源键重整**（用户明确决定）：
  - 单模态互斥：`uiCapture`、`MouseMode`、`lockedLayer`（层 2/3）三者互斥，进入新模态前自动退出活跃旧模态；`MouseMode` 边界扩展至全在线显示器桌面并集。
  - 移除 `TransientSystemUI`：删除 20s 盲猜调度中心计时器与 `TapRoute.systemUICapture`；`Home` 单击仅切调度中心，切桌面统一走 `按住 OK + 左右`。
  - 逃生键前置门控：`menu` 在 `keyDown` 瞬间检查是否已处于非基础态（`lockedLayer != 0 || uiCapture || mouseCapture`），仅成立时启动 `1.5s` 逃生定时器。
  - 电源键新默认与 `v9` 迁移：`MappingConfig.currentVersion = 9`，默认 `global.power.tap = .mouseMode`、`global.power.hold = .system("display_sleep")`；迁移仅覆盖未自定义的旧默认电源键。
  - 返回键长按连续退格：层 0 且 `deleteAllOnHold == false` 时，按住满 `holdThresholdMs` 后每 `75ms` 连发 `Delete` 直至松开或模式变化。
  - 窗口选择器默认聚焦上一窗口：候选数 `>= 2` 时初始选中 `index = 1`，全局与当前 App 统一使用 `WindowSwitcher.allWindows`。
  - 预留扩展键枚举：`RemoteKey` 新增 `mute`、`playPause`、`inputSource`、`youtube`、`netflix`、`star` 保持 Codable 向后兼容。
- **进程自签、主线程边界与超时契约**（代理选择）：
  - `SyntheticEventMarker.tag: Int64 = 0x4147_4354`（`"AGCT"`），所有本进程合成 `CGEvent` 写入 `.eventSourceUserData`，`TapEngine.handle` 命中即直接放行防自环。
  - `MappingEngine` 保持后台串行队列 `com.agentcontroller.mapping` 计算时序，调 `ActionRunning.run(_:)` 统一经注入的 `mainDispatch` 在主线程执行（`SelfTest` 注入同步执行器）；`MacroEngine` 的 `.action` 步骤同步派发主线程。
  - `FocusInput` 设 `AXUIElementSetMessagingTimeout(axApp, 0.25)` + 单次总计 `400ms` 超时上限，删除几何中心点击兜底；`ActionRunner` 的 `lock_screen` 改为合成 `⌃⌘Q`；`SlotResolver.merge(base:overlay:)` 成为槽位合并唯一实现。
- **CLI 与 CI 接口契约**（代理选择）：
  - 调用方用法：`.build/AgentController --self-test` 运行全部测试套件；`.build/AgentController --self-test <suite>` 仅运行指定套件（未知 `<suite>` 名向 stderr 输出可用套件表并以退出码 `2` 退出）；任意子断言失败输出 `FAIL [<suite>] <file>:<line> <message>` 并以退出码 `1` 退出。
  - `.github/workflows/ci.yml`（`runs-on: xcode-27`）：全分支 `push` / `pull_request` / `workflow_dispatch` 触发，依次执行 `bash -n scripts/*.sh`、Debug 与 `RELEASE=1` 双构建（输出 `::error::` 注解）、`--self-test`（提取全部 `^FAIL` 为 `::error::`）、临时测试证书下 `scripts/package.sh` + `scripts/package-lint.sh`、`scripts/package-test.sh`（上传 `AgentController-Test.zip`）与严格 `--snapshot snapshots`（上传 `ui-snapshots`）。

## ADDED Requirements

### Requirement: AgentController V1 品牌包名切换、旧配置兼容导入与旧物料清理

应用构建、打包与签名校验 SHALL 统一使用应用名 `AgentController`、版本 `1.0.0`、Bundle ID `com.agentcontroller.app` 与固定证书名 `AgentController Dev`；配置存储默认读写 `~/Library/Application Support/AgentController/config.json`，当该文件不存在且旧路径 `~/Library/Application Support/MiRemote/config.json` 存在时 SHALL 自动只读复制导入；仓库 SHALL 清理旧版 MiRemote 遗留历史报告与旧界面宣传素材并解除上游仓库关联。

#### Scenario: 首次启动自动导入旧版 MiRemote 配置而不覆盖已有 AgentController 配置

- **GIVEN** 目标目录 `AgentController/config.json` 尚不存在，而旧目录 `MiRemote/config.json` 存在包含用户自定义绑定的配置
- **WHEN** 配置存储层加载配置
- **THEN** 系统自动将旧配置只读复制到 `AgentController/config.json` 并按最新 schema 迁移加载，不删除旧文件；当 `AgentController/config.json` 已存在时直接读取新文件而不被旧文件覆盖

#### Scenario: 打包校验强制验证新 Bundle ID 与固定证书名

- **GIVEN** CI 使用 `scripts/package.sh` 产出 `AgentController.app`
- **WHEN** 执行 `scripts/package-lint.sh`
- **THEN** 校验确认 `CFBundleIdentifier == com.agentcontroller.app`、`CFBundleShortVersionString == 1.0.0`、`CFBundleName == AgentController` 且代码签名与 DR 锚定匹配指定开发证书，任一项不符立即以非零退出码失败

### Requirement: Secure Input 混合安全接管与层 2 动态全键接管

当系统开启 Secure Input（`IsSecureEventInputEnabled() == true`）且遥控未暂停时，系统 SHALL 在基础无捕获态下保留 `方向 / OK / 音量±` 为内核级原生输入，同时将 `Home / 菜单 / TV / 电源` 经 `hidutil` 静默至 `F21(0x70)` 并连同 `返回` 键经 `IOHIDManager` 路由至 `MappingEngine`；当用户在 Secure Input 期间进入层 2/3、按住瞬时层、打开浮层或开启鼠标模式时，系统 SHALL 将全部 11 个主控键静默至 `F21` 并经 `IOHIDManager` 全量路由至 `MappingEngine`，退出回基础无捕获态后立即恢复 `方向 / OK / 音量±` 原生映射。

#### Scenario: 密码框基础态下原生回车与功能键触发宏并存

- **GIVEN** 系统处于 Secure Input 开启状态、遥控器未暂停且位于层 0 基础态，用户的 `菜单` 短按已绑定一段宏命令
- **WHEN** 用户按下 `菜单` 键，随后按下 `OK` 键
- **THEN** `hidutil` 将 `菜单` 静默不产生原生菜单键或 `F15` 泄漏，`IOHIDManager` 将 `菜单` 送入 `MappingEngine` 执行该宏命令，而 `OK` 键通过内核原生 HID 直接向密码框发送回车确认

#### Scenario: Secure Input 期间切入层 2 使用方向键或 OK 键触发宏并退出还原

- **GIVEN** 系统处于 Secure Input 开启状态、遥控器位于层 0 基础态，且层 2 的 `上` 方向键绑定了宏命令 A
- **WHEN** 用户单击 `TV` 进入层 2、按下 `上` 方向键，随后再次单击 `TV` 退出层 2
- **THEN** 进入层 2 时全部 11 个主控键切换为 `F21` 静默且 `上` 方向键经 `IOHIDManager` 触发宏命令 A（不发生双触发或原生上移），再次单击 `TV` 回到层 0 后 `方向 / OK / 音量±` 恢复为内核级原生映射

#### Scenario: 暂停遥控期间进入或处于 Secure Input 全键完全静默

- **GIVEN** 用户已开启「暂停遥控」，且系统处于 Secure Input 开启状态
- **WHEN** 用户依次按下 `OK`、`方向左`、`菜单` 与 `返回(0xF1)` 键
- **THEN** `hidutil` 维持全键 `F21` 静默且 `IOHIDOnlyFilter` 拦截包括 `返回` 在内的全部按键，`MappingEngine` 与前台密码框均不收到任何按键或动作

### Requirement: 宏文本双轨真实键码合成

执行宏文本步骤（`MacroStep.text`）时，系统 SHALL 对 ASCII 可打印字符（`0x20...0x7E`）及换行/制表符按 ANSI 虚拟键码与 Shift 修饰位逐字符合成 `keyDown`/`keyUp` 事件，并对非 ASCII Unicode 字符按不拆分 UTF-16 代理对的分段方式发送 `keyboardSetUnicodeString` 事件。

#### Scenario: 在安全输入框中通过宏输入含大小写字母、数字与符号的命令或口令

- **GIVEN** 宏步骤包含文本 `"Sudo_Pass!42\n"`
- **WHEN** `MacroEngine` 执行该文本步骤
- **THEN** 每个字符均以对应的真实 ANSI `CGKeyCode`（其中 `'S'`、`'_'`、`'!'` 携带 `.maskShift`，`'\n'` 为 `kVK_Return`）成对发送 `keyDown`/`keyUp`，不以 `virtualKey: 0` 批量发送整串 Unicode 块

#### Scenario: 宏文本包含中文与非 BMP Unicode 字符时不拆分 UTF-16 代理对

- **GIVEN** 宏步骤包含超长混合文本（含中文与跨 UTF-16 代理对字符 `"\u{1F680}"`）
- **WHEN** `MacroEngine` 执行该文本步骤
- **THEN** ASCII 字符按虚拟键码发送，非 ASCII 片段按完整 UTF-16 码点边界切块发送，不产生孤立高低代理项乱码

### Requirement: Secure Input 非抢焦状态 Tips 提示

当系统检测到处于 Secure Input 状态且遥控器已连接、未暂停时，系统 SHALL 在当前活跃显示器的非抢焦角落胶囊、屏底按键提示条（开启时）、菜单栏状态面板以及打开状态下的设置窗顶部展示纯文字加 SF Symbol 的安全输入提示（零 Emoji），且所有提示组件均不得抢夺前台应用的输入焦点；退出 Secure Input 后提示自动清除。

#### Scenario: 聚焦终端 sudo 或密码框时展示非抢焦安全输入 Tips 并在退出后消失

- **GIVEN** 遥控器已连接、未暂停且「显示按键提示条」处于开启状态，前台应用尚未开启 Secure Input
- **WHEN** 前台密码框激活使 `IsSecureEventInputEnabled()` 变为 `true`，随后用户完成输入使 `IsSecureEventInputEnabled()` 变回 `false`
- **THEN** 开启期间活跃屏右下角胶囊显示安全输入状态说明、屏底提示条列出原生键与可触发宏的功能键/TV 层入口、菜单栏 `statusLine` 显示 `已连接 · 安全输入（支持宏）`（零 Emoji），且前台密码框焦点全程不丢失；变回 `false` 后上述安全输入提示全部自动隐藏

### Requirement: 合成 CGEvent 进程自签与防自环拦截

本进程发出的所有合成键盘 `CGEvent` SHALL 携带固定的 `eventSourceUserData` 自签标记，且 `TapEngine` 收到携带该标记的事件时 SHALL 直接原样放行而不做中转键拦截或方向键改写。

#### Scenario: 合成 F13 至 F20 按键不被自身 TapEngine 误吞或改写为方向键

- **GIVEN** `TapEngine` 处于常规 `.relay` 接管态（其中 `F13` keycode `105` 为遥控器 `左` 方向键的中转键）
- **WHEN** 用户触发绑定为合成 `F13` 的快捷键动作或语音触发热键
- **THEN** `TapEngine` 识别到本进程自签标记并将 `F13` 事件直接放行给系统/目标应用，不将其吞掉，也不改写为左方向键或反向喂回 `MappingEngine`

### Requirement: 基础态返回键长按连续退格

当处于层 0 基础态且未开启「长按返回清空整段（`deleteAllOnHold`）」时，按住 `返回` 键达到长按阈值后，系统 SHALL 以 `75ms` 周期连续触发退格（`Delete`）动作，并在松开 `返回` 键、切换模式/层或进入暂停态时立即停止连发。

#### Scenario: 按住返回键连续删除多个字符并在松手后立即停止

- **GIVEN** 处于层 0 基础态，`deleteAllOnHold == false`，长按阈值为 `350ms`，连发周期为 `75ms`
- **WHEN** 用户按住 `返回` 键持续 `580ms` 后松开
- **THEN** 系统在 `350ms` 触发第 1 次 `Delete`，随后在 `425ms`、`500ms`、`575ms` 连续触发 3 次 `Delete`，松开后不再产生额外 `Delete`

### Requirement: 多遥控器扩展按键枚举预留

`RemoteKey` 枚举 SHALL 预留扩展遥控器按键（`mute`、`playPause`、`inputSource`、`youtube`、`netflix`、`star`）并保持既有 JSON 编解码与小米 13 键默认行为完全兼容。

#### Scenario: 新旧配置编解码兼容扩展 RemoteKey 枚举

- **GIVEN** 一份包含 `mute`、`inputSource`、`star` 键位绑定的配置与一份旧版仅含 13 键的配置
- **WHEN** 分别进行 `JSONEncoder` / `JSONDecoder` 往返编解码
- **THEN** 两者均无报错成功往返，原有 13 键 rawValue 与默认映射保持不变

### Requirement: GitHub Actions 全分支云端诊断、打包门禁与产物闭环

CI 工作流（`runs-on: xcode-27`）与 `--self-test` SHALL 支持任意分支推送触发、Debug 与 `RELEASE=1` 双模式编译、`--self-test [suite]` 模块化断言定位、编译错误与全部失败子断言的 `::error::` 注解输出、临时签名证书下的 `package-lint.sh` 严格校验，以及 `AgentController-Test.zip` 与严格模式 `ui-snapshots` 工件产出。

#### Scenario: 模块子断言失败时输出精确文件行号与公开错误注解

- **GIVEN** 某个模块的 `selfCheck()` 内第 N 条子断言失败
- **WHEN** 在 CI 中运行 `.build/AgentController --self-test`
- **THEN** 标准输出打印 `FAIL [<suite>] <file>:<line> <message>`、进程退出码为 `1`，且 CI 步骤将该行转换为对应的 `::error::` 注解而不被截断

#### Scenario: 命令行按套件名过滤运行单测及未知套件报错

- **GIVEN** 已编译出 `.build/AgentController`
- **WHEN** 调用 `.build/AgentController --self-test mapping` 与 `.build/AgentController --self-test nonexistent`
- **THEN** 前者仅执行 `mapping` 套件并以退出码 `0` 结束；后者向 stderr 打印支持的套件名列表并以退出码 `2` 退出

## MODIFIED Requirements

### Requirement: 单模态互斥、逃生键门控与电源键默认映射（改：消除模态套娃、菜单长按自关与电源键误熄屏）

`uiCapture`（屏幕浮层）、`MouseMode`（鼠标模式）与 `lockedLayer`（层 2/3 锁定）SHALL 保持单模态互斥——进入任一模态时自动退出先前处于激活态的其他模态。硬编码 `1.5s` 菜单键长按逃生 SHALL 仅在菜单键按下瞬间已处于非基础态（`lockedLayer != 0 || uiCapture || mouseCapture`）时生效。全新默认配置与从旧版未自定义电源键升级至 `v9` 的配置 SHALL 将 `global.power.tap` 设为 `.mouseMode`、将 `global.power.hold` 设为 `.system("display_sleep")`，同时保留用户已自定义的电源键绑定不变。

#### Scenario: 基础态长按菜单键超过 1.5 秒不会误关刚弹出的系统功能菜单

- **GIVEN** 系统处于层 0 基础态（无锁定层、无浮层、无鼠标模式），`menu.hold` 绑定为打开系统功能菜单（阈值 `350ms`）
- **WHEN** 用户按下 `菜单` 键并持续按住 `1800ms` 后松开
- **THEN** 系统在 `350ms` 打开系统功能菜单，在 `1500ms` 时不触发逃生关闭，松开后系统功能菜单保持打开并处于 `uiCapture` 状态

#### Scenario: 在层 2 或鼠标模式下长按菜单键 1.5 秒触发全局逃生回到基础态

- **GIVEN** 系统当前处于层 2 控制模式（或鼠标模式已激活）
- **WHEN** 用户按下 `菜单` 键并持续按住满 `1500ms`
- **THEN** 系统强制清空所有锁定层、浮层与鼠标模式，回到层 0 基础态

#### Scenario: 鼠标模式下按 TV 自动退出鼠标模式并切入层 2 控制模式

- **GIVEN** 鼠标模式当前处于激活状态
- **WHEN** 用户单击 `TV` 键
- **THEN** 鼠标模式立即关闭（释放光标接管），系统进入层 2 控制模式并显示层 2 HUD，后续方向键执行层 2 绑定而非移动鼠标

#### Scenario: 旧版默认电源键配置平滑迁移至 v9 且保留用户自定义绑定

- **GIVEN** 一份 `version < 9` 的配置 A（`global.power` 为旧默认 `tap = display_sleep`）与一份 `version < 9` 的用户自定义配置 B（用户将 `global.power.tap` 改为了 `.openApp("Ghostty")`）
- **WHEN** `migrateConfigIfNeeded` 执行迁移至 `version = 9`
- **THEN** 配置 A 的 `global.power` 迁移为 `tap = .mouseMode, hold = .system("display_sleep")`；配置 B 的 `global.power.tap` 保持 `.openApp("Ghostty")` 不被覆盖

### Requirement: 窗口选择器默认焦点、多显示器跟随与主线程/超时安全动作执行（改：默认定位上一窗口、全浮层与鼠标模式跨屏支持、AX 超时防卡死）

`ActionRunning.run(_:)` SHALL 统一在主线程调用。打开窗口选择器（`window_picker`）时，若候选窗口数不少于 2 个，初始选中项 SHALL 为 `index = 1`（上一窗口），且「全局」与「当前 App」范围统一基于跨桌面/最小化标准窗口集过滤。所有屏幕浮层、HUD、提示条、角落胶囊 SHALL 定位于当前活跃显示器（鼠标光标所在屏，回退前台窗口屏，再回退主屏），鼠标模式光标移动范围 SHALL 覆盖全部在线显示器的桌面并集。`FocusInput` 查询 AX 节点 SHALL 施加单次 IPC `0.25s` 与总计 `400ms` 超时上限，且不通过模拟鼠标点击几何中心来聚焦。

#### Scenario: 打开窗口选择器后直接按 OK 立即切回上一个窗口

- **GIVEN** 当前有窗口 W0（前台当前窗口）与 W1（最近使用的上一窗口）共 2 个以上候选窗口
- **WHEN** 用户单击 `菜单` 打开窗口选择器并直接按 `OK`
- **THEN** 窗口选择器打开时高亮选中 W1（`index = 1`），按 `OK` 后立即激活切换到 W1 而非停留在原地 W0

#### Scenario: 前台 Electron 应用无响应时触发聚焦输入框不会卡死按键队列

- **GIVEN** 前台应用的辅助功能（AX）响应卡顿超过 `0.25s`
- **WHEN** 用户触发 `focusInput` 动作并紧接着按下下一个遥控按键
- **THEN** `FocusInput` 在不超过 `400ms` 的预算内超时安全中止、不移动系统鼠标位置，后续遥控按键继续正常响应

## REMOVED Requirements

### Requirement: Home 调度中心 20 秒盲猜接管态（`TransientSystemUI`）

移除 `TransientSystemUI` 及其在触发 `mission_control` 后维持 20 秒（按键自动续期）劫持左右方向键为切桌面的机制。原因：无法可靠感知用户通过触控板、键盘或 `OK` 键退出调度中心的真实时机，会导致回到编辑器后长达 20 秒内左右移动光标被误劫持为切换桌面；`Home` 回归纯粹触发/退出调度中心，切桌面统一由确定性的 `按住 OK + 左右` 手势或控制层承接。
