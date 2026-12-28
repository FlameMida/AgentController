# CLAUDE.md

This file provides guidance to Claude Code (claude.ai/code) when working with code in this repository.

AgentController（v1.0.0）：蓝牙遥控器 → macOS AI Agent 全能控制台。Swift 6，零第三方依赖，单一可执行目标同时是 CLI 和 GUI（SwiftUI）。

## 构建与测试

```bash
./build.sh                             # swiftc 直编 → .build/AgentController（RELEASE=1 开 -O）
.build/AgentController --self-test     # 全部测试（唯一测试入口，必须全绿）
.build/AgentController --ui-preview    # 只起 GUI，不装 hidutil 映射、不抢键盘、不连蓝牙
.build/AgentController --doctor        # 环境体检 + 残留清理（只读子命令，不受单实例锁限制）
.build/AgentController --verbose --keys --doubao   # CLI 服务模式：完整跑按键+语音，盯日志
.build/AgentController --run-action '{"type":"key_stroke","key":"return"}'   # 单条动作冒烟
bash -n scripts/*.sh                   # 改了打包脚本后的语法闸门
```

**不要用 `swift build`。** `Package.swift` 只用于表达目录布局；Command Line Tools 不带
XCTest/Swift Testing，所以测试是**编进二进制**、用 `--self-test` 跑的。`build.sh` 还用
`-sectcreate` 把 `Resources/Info-cli.plist` 嵌进 `__TEXT`——CLI 二进制没有 bundle，
缺这个 plist 时 TCC 会在用 CoreBluetooth 的瞬间直接杀进程。

### 跑/加单个测试

`SelfTest.run(arguments:)`（`Sources/AgentController/App/SelfTest.swift`）支持按具名套件过滤运行（`--self-test [audio|config|mapping|actions|hid|health|ui]`，未知套件返回退出码 `2`），失败断言统一输出 `FAIL [<suite>] <file>:<line> <message>`。新增测试的两种方式：

- 纯逻辑、属于某个模块 → 在该模块里加 `static func selfCheck(into ctx: TestContext)`（见
  `MappingEngine` / `ActionRunner` / `WorkspaceActions` / `OverlayCenter` / `RemoteDiagram`），
  再在对应套件函数里调用 `X.selfCheck(into: ctx)`。
- 一次性断言 → 直接在对应套件函数里加 `do { ... expect(...) }` 块。

`MappingEngine` 的时序测试用注入的 `ManualClock`（`schedule`/`advance`）做确定性推进，
不要在测试里用真实 sleep。

## 架构

### 两条互不干扰的 BLE 通道

遥控器在同一条链路上同时暴露标准 HID（按键，系统接管）与 ATVV 私有 GATT（语音，系统不认）。
两条链路在代码里完全独立，**互相不能有依赖**：

```
按键：hidutil 内核重映射 → 中转键 → CGEventTap 捕获吞掉 → RemoteKey
      → MappingEngine（层/tap/hold/double/per-app） → Action → ActionRunner
语音：ATVVBridge（CoreBluetooth 状态机） → ADPCMDecoder → PCMSink
      → AudioBridge（AVAudioEngine） → BlackHole 2ch → 输入法出字
```

### 按键接管的三条铁律（实机换来的，别回退）

1. **macOS 禁止用户态 seize 蓝牙 HID 键盘**（`0xE00002C1`）。历史上 `HIDEngine` 先试
   seize 再降级重开，导致 IOHID 回调永远零事件。现在是纯监听模式，**不要重新引入 seize 路径**。
2. 有副作用的键先经 `hidutil` 重映射到系统零默认行为的中转键（F13–F20 / 小键盘 Clear·除·乘，
   表在 `HID/KeyRemapper.swift`），再由 `CGEventTap` 反查回 `RemoteKey`。F21–F24 在 macOS
   没有虚拟键码，映过去不产事件，不可用。
3. **返回键 usage `0xF1` 不进 hidutil 表**（超出标准键盘 usage 范围，系统本来就忽略它），
   它始终走 `HIDEngine` 的 IOHID 监听通道直接读；`IOHIDOnlyFilter` 按当前映射形态动态切换放行集合
   （常规 `.relay` 按机型放行直读键：小米 `[.back]`、Google 4 键；Secure Input 全部形态 `.secureInputBase` / `.secureInputPaused` / `.secureInputPassthrough` 与暂停态均为 `[]`）。

方向键在 `TapEngine` 里按 `MappingEngine` 的快照三态分流：基础态无有效长按/双击时就地改写回方向键
keycode 放行（保住系统 autorepeat 与零延迟），绑有有效长按/双击或处于层/浮层捕获态才吞掉喂引擎。

进程退出必须清空 hidutil 映射，否则污染真键盘（`hidutil property --set '{"UserKeyMapping":[]}'` 可手动恢复）。

### 基础态（层 0）的按键保护

DESIGN §3.1b 的「内容操作」原则：基础态方向=光标、返回=删除、OK=确认，profile 不得改写。
实现在 `MappingEngine.fireTap` / `doubleAction` / `publishTapRoute`，**不是**普通的绑定查表——
改这里前先读 `overlayDeclared` 的注释。

唯一例外是 **OK 的短按**：per-app profile 显式声明时放行（语义仍是「确认/发送」，
只是换了发送键，如飞书的 ⌘+Enter），`global` 与继承值仍被挡下。
方向键与返回键不放行——内置预设（Ghostty/浏览器/微信…）的 base 槽里躺着 `back=Esc`、
`左右=切标签` 一类历史绑定，一旦放行会让文字输入态突然删不了字、移不了光标；
这些 App 专属动作的正确归属是控制模式 `layers["2"]`。
放行范围若变动，`HintBarCatalog.hints(forBaseProfile:)` 要同步扩充，
否则提示条会许诺引擎不认的绑定。

### 模块契约

`App/Contracts.swift` 是冻结的模块边界：`RemoteKey`（13 键 usage 实测表）、`ButtonEvent`、
`Action` / `MacroStep` / `KeyBinding` / `MappingConfig` 的 Codable 模型、以及 `PCMSink` /
`HIDEngineDelegate` / `MappingEngineDelegate` / `ATVVBridgeDelegate` / `ActionRunning` 协议。
跨模块改动从这里开始。`Action` 的解码是**严格**的：未知 `type` 抛错而非静默降级，
拼写错误在加载配置时就暴露。

### 接线中枢

`App/AppServices.swift` 是 CLI 与 GUI 共用的服务容器（`start()` / `stop()` / `applyConfig`），
内含 `ConfigStore`、配置迁移、`VoiceBridgeApp`（语音链路）、`KeyMapperApp`（按键链路 + 前台 App
MRU）。`App/main.swift` 只做参数解析、单实例锁与 CLI/GUI 分流；GUI 走 `UI/GUIAppDelegate.swift`。

单实例锁在**参数解析之后**获取：`--help` / `--doctor` / `--self-test` / `--login-item status`
等只读子命令必须能在 GUI 运行时随时执行，不得争用 hidutil / CGEventTap。

浮层（窗口选择器 / 系统功能菜单 / 教程 / App 轮盘，均在 `UI/OverlayCenter.swift`）打开时，
`MappingEngine.setOverlayCapture` 把遥控键路由给浮层而非动作——这是 uiCapture 路由态。
长按菜单键 1.5s 是硬编码逃生键，强制清空所有层/模式/浮层，不受配置影响。

### 配置与迁移

`~/Library/Application Support/AgentController/config.json`（首次启动自动从旧 `MiRemote/config.json` 只读导入）。
改默认配置语义时：`currentVersion` +1，并在 `AppServices.swift` 的 `migrateConfigIfNeeded`
里加迁移分支（现有迁移只改内置支持 App 的 profile，**不改写用户自建 profile**）。
优先级恒为 **CLI 标志 > config.json > 内置默认**。

## 打包与签名

```bash
./scripts/setup-signing.sh   # 一次性：创建固定自签证书 "AgentController Dev"
./scripts/package.sh         # → dist/AgentController.app + zip
./scripts/make-dmg.sh        # → dist/AgentController-<ver>.dmg
./scripts/package-lint.sh    # 验签 / DR / plist / zip 往返 / DR 二次构建一致性
./scripts/package-test.sh    # ad-hoc 测试包，产出 dist/AgentController-Test.zip
```

签名策略不可动摇：固定证书 `AgentController Dev` + 固定 bundle id `com.agentcontroller.app`，
使 Designated Requirement 锚定 certificate leaf 而非 cdhash——**TCC 授权才能跨重编译存活**。
缺证书时 `package.sh` 硬失败，**绝不静默回退 ad-hoc**（`--unsigned` 只给无证书的 CI 用）。

CI（`.github/workflows/ci.yml`，`xcode-27`）= 全分支触发，执行脚本语法检查、Debug/Release 编译、`--self-test`、临时证书打包与 `package-lint.sh`、`package-test.sh` 及严格 `--snapshot`。

## 约定

- 注释与提交信息用中文；注释只写「为什么」，不写「做了什么」；界面与文档严禁使用 Emoji。四空格缩进。
- 本机无完整 Xcode 时，编译、自检、打包与 `--snapshot` 均在 GitHub Actions `xcode-27` 上执行验证。
- **文档新鲜度**：`DESIGN.md` 为 V1 视觉设计系统规范；`Architecture.md` 为底层蓝牙/ATVV/HID 技术架构文档。

## 已知限制

- **Secure Input**：密码输入期间 macOS 内核禁止 `CGEventTap` 接收按键，且本应用遵守零 IOHID Seize 铁律。TapEngine 每 250ms 轮询
  `IsSecureEventInputEnabled()`（连续 2 次防抖），按 `KeyRemapper.MappingMode` 四态管理：保护态 `.secureInputBase`
  （方向/OK/音量± 及 Google 静音保持内核原生，其余中转键与语音键映 F21 静默，`IOHIDOnlyFilter` 放行空集 `[]`，同步退出非基础态、阻断语音全链路并在屏底提示真实可用原生键）、
  暂停态 `.secureInputPaused`（全键映 F21 静默且最高优先，语音全链路阻断）、
  直通态 `.secureInputPassthrough`（关闭保护时仅语音键映 F21，其余原生透传且 `IOHIDOnlyFilter` 放行 `[]`），退出后切回 `.relay`；HealthMonitor 在位校验按当前四态判定。进入后约 250–500ms 内的按键仍可能走旧映射。
- 未做 Apple 公证：首次打开需右键 → 打开；Release 用固定自签证书签名，升级后权限保留。
- 官方「小米遥控器助手」与本程序不能同时运行（抢 ATVV / HID）。
- BlackHole / 豆包输入法 / 具体 App 缺失时对应功能自动降级，按键映射不受影响。
