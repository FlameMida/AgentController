# CLAUDE.md

This file provides guidance to Claude Code (claude.ai/code) when working with code in this repository.

AgentController（v1.2.1）：蓝牙遥控器 → macOS AI Agent 全能控制台。Swift 6，零第三方依赖，单一可执行目标同时是 CLI 和 GUI（SwiftUI）。支持 4 款蓝牙遥控器（小米 2 Pro `RC003-MS` / 小米 2 `RC001-MS` / Chromecast `G9N9N` / Google TV Streamer `GY3LE` + 通用 HID 兜底）。

## 构建与测试

```bash
./build.sh                                          # swiftc 直编 → .build/AgentController（RELEASE=1 开 -O）
.build/AgentController --self-test                  # 全部测试（唯一测试入口，必须全绿）
.build/AgentController --self-test mapping          # 跑单个具名套件
.build/AgentController --ui-preview                 # 只起 GUI，不装 hidutil 映射、不抢键盘、不连蓝牙
.build/AgentController --doctor                     # 环境体检 + 残留清理（只读子命令，不受单实例锁限制）
.build/AgentController --verbose --keys --voice-trigger  # CLI 服务模式：完整跑按键+语音，盯日志（兼容旧 --doubao）
.build/AgentController --run-action '{"type":"key_stroke","key":"return"}'   # 单条动作冒烟
.build/AgentController --list-audio-devices         # 列出可用音频输出设备
.build/AgentController --claude-hooks status        # 查看/管理 Claude Code hooks（install|uninstall|status）
.build/AgentController --login-item status          # 查看/管理开机自启（on|off|status，需 .app 打包态）
bash -n scripts/*.sh                                # 改了脚本后的语法闸门
```

**不要用 `swift build`。** `Package.swift` 只用于表达目录布局；Command Line Tools 不带
XCTest/Swift Testing，所以测试是**编进二进制**、用 `--self-test` 跑的。`build.sh` 还用
`-sectcreate` 把 `Resources/Info-cli.plist` 嵌进 `__TEXT`——CLI 二进制没有 bundle，
缺这个 plist 时 TCC 会在用 CoreBluetooth 的瞬间直接杀进程。

### 跑/加单个测试

`SelfTest.run(arguments:)`（`Sources/AgentController/App/SelfTest.swift`）支持按具名套件过滤运行（`--self-test [audio|config|mapping|actions|hid|health|ui]`，未知套件返回退出码 `2`），失败断言统一输出 `FAIL [<suite>] <file>:<line> <message>`。新增测试的两种方式：

- 纯逻辑、属于某个模块 → 在该模块里加 `static func selfCheck(into ctx: TestContext)`（见
  `MappingEngine` / `ActionRunner` / `WorkspaceActions` / `SystemMenuCatalog` / `RemoteDiagramGeometry` / `SceneCatalog` / `SceneMatcher` / `BlackHoleManager`），
  再在对应套件函数里调用 `X.selfCheck(into: ctx)`。
- 一次性断言 → 直接在对应套件函数里加 `do { ... expect(...) }` 块。

`MappingEngine` 与 `ATVVBridge.KeepAliveController` 的时序测试用注入的虚拟时钟（`ManualClock` / `ManualSecClock`）做确定性推进，不要在测试里用真实 sleep。

## 架构

### 两条互不干扰的 BLE 通道

遥控器在同一条链路上同时暴露标准 HID（按键，系统接管）与 ATVV 私有 GATT（语音，系统不认）。
两条链路在代码里完全独立，**互相不能有依赖**：

```
按键：hidutil 内核双页重映射（RemoteRegistry） → 中转键 → TapEngine（CGEventTap 捕获吞掉）
      + HIDEngine / IOHIDOnlyFilter（直读非中转键） → RemoteKey
      → MappingEngine（层 2/3、tap/hold/double、复合场景与 per-app） → Action → ActionRunner / OverlayCenter
语音：ATVVBridge（CoreBluetooth 状态机 + 10s MIC_EXTEND 保活 + 300s 硬上限） → ADPCMDecoder → PCMSink
      → VoiceBridgeApp（长按门控 / 全链路阻断 / 三层代际隔离）
      → AudioBridge（精确绑定 BlackHole2ch_UID，严禁回退扬声器） + DefaultInput（会话期切默认输入并还原）
      + VoiceTrigger / VoiceHotkeyProber（触发 Chatterfly / 豆包 / 叭哥说 / 自定义语音工具）
```

### 按键接管的三条铁律（实机换来的，别回退）

1. **macOS 禁止用户态 seize 蓝牙 HID 键盘**（`0xE00002C1`）。历史上 `HIDEngine` 先试
   seize 再降级重开，导致 IOHID 回调永远零事件。现在是纯监听模式（`kIOHIDOptionsTypeNone`），**不要重新引入 seize 路径**。
2. 有副作用的键先经 `hidutil` 重映射到系统零默认行为的中转键（F13–F20 / 小键盘 Clear·除·乘），
   再由 `TapEngine`（`CGEventTap`）反查回 `RemoteKey`。4 款遥控器的双页（`0x07` Keyboard + `0x0C` Consumer）中转与直读真值源在 `HID/RemoteRegistry.swift`，`HID/KeyRemapper.swift` 含小米 `0x07` 兼容表、四态收敛式设备协调器与 `TapEngine`。F21–F24 在 macOS 没有虚拟键码，映过去不产事件，用作静默目标（如语音键 F5 → F21）。
3. **非标准/直读键不进 hidutil 中转表**（如小米返回键 `0x07:0xF1` 超出标准键盘 usage 范围，系统本来就忽略它），始终走 `HIDEngine` 的 IOHID 监听通道直接读；`HIDEngine` 按 `(deviceToken, usagePage, usage)` 在首次按下时不可变锁存逻辑键防切机型丢 keyUp。`IOHIDOnlyFilter` 按当前映射形态、暂停态与机型动态切换放行集合（常规 `.relay` 按机型放行：小米 `[.back]`、Google 4 键；Secure Input 全部形态 `.secureInputBase` / `.secureInputPaused` / `.secureInputPassthrough` 与暂停态均为 `[]`），并将实体语音键事件独立分流给 `VoiceBridgeApp`。

方向键在 `TapEngine` 里按 `MappingEngine` 的 `TapRoute` 快照三态分流（按压首帧锁存 `nativeHeld` 避免中途切层卡键）：基础态无有效长按/双击时就地改写回原生方向键 keycode 放行（保住系统 autorepeat 与零延迟），绑有有效长按/双击或处于层/浮层/鼠标捕获态才吞掉喂引擎；仅绑双击无有效长按的方向键在基础态持续按住时，引擎自 `holdMs` 起每 75ms 连发原生方向键。

进程退出必须恢复 hidutil 映射（`KeyRemapper.uninstall` 写回安装前保存的第三方 `UserKeyMapping` 快照，绝不清空第三方配置；手工紧急恢复可执行 `hidutil property --set '{"UserKeyMapping":[]}'`）。

### 基础态（层 0）的按键保护与 `effectiveAction`

`Architecture.md §4.2` 的「内容操作」原则：基础态方向=光标、返回=删除、OK=确认，profile 不得改写。
实现在 `MappingEngine.fireTap` / `doubleAction` / `publishTapRoute`，**不是**普通的绑定查表——
改这里前先读 `overlayDeclared` 的注释。

唯一例外是 **OK 的短按**：per-app profile 显式声明时放行（语义仍是「确认/发送」，
只是换了发送键，如飞书的 ⌘+Enter），`global` 与继承值仍被挡下。
方向键与返回键不放行——当前内置预设（`Mapping/Presets.swift`）已把 App 专属动作归位至控制模式 `layers["2"]`，但老用户历史 `config.json` 或误配置仍可能残留 base 槽绑定，引擎在层 0 持续拦截以防文字输入态删不了字、移不了光标。
放行范围若变动，`Mapping/BaseTapNote.swift`（检查器保护提示）与 `UI/OverlayCenter.swift` 的 `HintBarCatalog` 要同步核对。

统一使用 `effectiveAction(_:)`（`App/Contracts.swift`）判断槽位是否有有效动作：非全局场景允许显式写入 `Action.none` 覆盖并禁用全局继承，严禁在 `Action?` 上直接写 `!= .none`（Swift 会解析为 `Optional.none`）。

### 模块契约

`App/Contracts.swift` 是核心模块边界：`RemoteIdentity`（线程安全 VID/PID/型号快照）、`RemoteKey`（19 键：13 小米实测键 + 6 多遥控器扩展键；双页 usage 表在 `HID/RemoteRegistry.swift`）、`ButtonEvent`（含 `sourceDeviceID`）、`VoiceRoutingSnapshot`、`effectiveAction(_:)`、`Action` / `MacroStep` / `KeyBinding`（仅保留 `tap`/`hold`/`double`/`layers` 且只支持层 2 / 层 3，V1.2.1 已移除 OK 组合键与层 1） / `VoiceTriggerRule` / `MappingConfig` 的 Codable 模型，以及 `PCMSink` / `HIDEngineDelegate` / `MappingEngineDelegate` / `ATVVBridgeDelegate` / `ActionRunning` 协议。
跨模块改动从这里开始。`Action` 与 `MacroStep` 的解码是**严格**的：未知 `type` 或负 `delay` 抛错而非静默降级，拼写错误在加载配置时即暴露。

### 接线中枢

`App/AppServices.swift` 是 CLI 与 GUI 共用的服务容器（`start()` / `stop()` / `applyConfig` / `publishVoiceRouting`），内含 `ConfigStore`、分阶段配置迁移、`VoiceBridgeApp`（语音链路 + 全链路门控与三层代际隔离）、`KeyMapperApp`（按键链路 + 前台 App MRU + 复合宿主双通道切换：0ms 同步输入路由与 <250ms 首轮探测定型 UI 通知）、`IOHIDOnlyFilter`、`EventListener`（`events.sock` + Claude Code Hooks）与 `HealthMonitor`。`App/main.swift` 只做参数解析、单实例锁与 CLI/GUI 分流；GUI 走 `UI/GUIAppDelegate.swift`。

单实例锁（`agentcontroller.lock`，`flock` + `O_CLOEXEC`）在**参数解析之后**获取：`--help` / `--doctor` / `--self-test` / `--list-audio-devices` / `--login-item status` / `--claude-hooks status` 等只读子命令必须能在 GUI 运行时随时执行，不得争用 hidutil / CGEventTap（`--ui-preview` 与 `--snapshot` 同样豁免锁）。

浮层（窗口选择器 / 系统功能菜单 / 教程 / 全量运行中 App 轮盘，均在 `UI/OverlayCenter.swift`）打开时，
`MappingEngine.setOverlayCapture` 把遥控键路由给浮层而非动作（`uiCapture` 路由态），并与控制层/鼠标模式严格单模态互斥。
全局逃生键按机型硬编码为 `[.menu, .youtube]`（小米用菜单键、Google 用 YouTube 键），仅在按下瞬间已处于非基础态时起 1.5s 计时，触发后强制清空所有层/模式/浮层，不受配置影响。

### 配置与迁移

`~/Library/Application Support/AgentController/config.json`（首次启动自动从旧 `MiRemote/config.json` 只读导入；损坏文件在写回前备份为 `config.broken.json`；不做 FSEvents 监听）。
当前 schema 为 `MappingConfig.currentVersion = 15`。改默认配置语义时：`currentVersion` +1，并在 `AppServices.swift` 的 `migrateConfigIfNeeded` 里加幂等迁移分支：
- 补齐新预设/空槽用 `Presets.apply(..., force: false)`，不覆盖用户已有自定义绑定；
- 清理已废弃结构（如 v15 移除层 1）时遍历全部 profile 做幂等归一化，并保留空 profile 字典不删用户场景。
优先级恒为 **CLI 标志 > config.json > 内置默认**。

## 打包与签名

```bash
./scripts/setup-signing.sh   # 一次性：创建固定自签证书 "AgentController Dev"
./scripts/package.sh         # → dist/AgentController.app + dist/AgentController-<ver>.zip
./scripts/make-dmg.sh        # → dist/AgentController-<ver>.dmg
./scripts/package-lint.sh    # 验签 / DR / plist / 资产门禁 / zip 往返 / DMG / DR 二次构建一致性
./scripts/package-test.sh    # ad-hoc 测试包，产出 dist/AgentController-Test.zip
```

资产门禁脚本：`scripts/check-remote-assets.sh`（3D/2D 25 项）、`scripts/check-audio-assets.sh`（内置 BlackHole 2ch 原签 `.pkg` SHA-256 + Apple Developer ID 签名）、`scripts/check-brand-assets.sh`（19 项官方品牌 PNG）、`scripts/check-readme-assets.sh`（四语 README 与图片完整性）。

签名策略不可动摇：固定证书 `AgentController Dev` + 固定 bundle id `com.agentcontroller.app`，
使 Designated Requirement 锚定 certificate leaf 而非 cdhash——**TCC 授权才能跨重编译存活**。
缺证书时 `package.sh` 硬失败，**绝不静默回退 ad-hoc**（`--unsigned` 只给无证书的 CI 用）。

CI（`.github/workflows/ci.yml`，`macos-26`）= 全分支触发，执行脚本语法与 README 资产检查、Debug/Release 编译、`--self-test`（全量 + 单套件 + 未知套件负例）、临时证书打包与 `package-lint.sh`（含资产篡改负例自检）、`package-test.sh` 及严格 `--snapshot`（`all` 24 张 + `readme` 11 张）。

## 约定

- 注释与提交信息用中文；注释只写「为什么」，不写「做了什么」；界面与文档严禁使用 Emoji。四空格缩进。
- 本机无完整 Xcode 时，编译、自检、打包与 `--snapshot` 均在 GitHub Actions `macos-26` 上执行验证。
- **文档分工**：`DESIGN.md` 为 V1 视觉设计系统规范（`@google/design.md`）；`Architecture.md` 为底层蓝牙/ATVV/HID/场景/音频/构建技术架构文档。

## 已知限制

- **Secure Input**：密码输入期间 macOS 内核禁止 `CGEventTap` 接收按键，且本应用遵守零 IOHID Seize 铁律。`TapEngine` 每 250ms 轮询 `systemSecureInputActive()`（校验 `IsSecureEventInputEnabled()`、`kCGSSessionSecureInputPID`、`CGSSessionScreenIsLocked` 与前台进程族归属，进入连续 2 次防抖、退出零延迟；无活动 TAP 时仍独立探测以驱动语音全链路阻断），按 `KeyRemapper.MappingMode` 四态收敛协调管理：保护态 `.secureInputBase`（方向/OK/音量± 及 Google 静音保持内核原生，其余中转键与语音键映 F21 静默，`IOHIDOnlyFilter` 放行空集 `[]`，同步退出非基础态、阻断语音全链路并在屏底提示真实可用原生键）、暂停态 `.secureInputPaused`（全键映 F21 静默且最高优先，语音全链路阻断）、直通态 `.secureInputPassthrough`（关闭保护时仅语音键映 F21，其余原生透传且 `IOHIDOnlyFilter` 放行 `[]`），退出后切回 `.relay`；`HealthMonitor` 在位校验按当前四态判定。进入后约 250–500ms 内的按键仍可能走旧映射。
- 未做 Apple 公证：首次打开需右键 → 打开；Release 用固定自签证书签名，升级后 TCC 权限保留。
- 官方「小米遥控器助手」与本程序不能同时运行（抢 ATVV / HID）。
- BlackHole / 目标语音工具（Chatterfly、豆包、叭哥说等） / 具体 App 缺失时对应功能自动降级（BlackHole 缺失时 `AudioBridge` 拒绝启动、严禁回退系统扬声器外放），按键映射不受影响。
