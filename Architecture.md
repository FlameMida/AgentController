# AgentController 技术架构文档

> **文档分工说明**：`Architecture.md` 为底层技术架构（BLE / ATVV / HID / 映射与复合场景引擎 / 动作与浮层系统 / 音频与语音工具集成 / 构建分发与 CI 门禁）；UI/UX 视觉规范、设计令牌与组件规格请见符合 Google `@google/design.md` 规范的 [DESIGN.md](./DESIGN.md)。

- **当前版本**：`v1.2.1`（版本号唯一真值源：[VERSION](./VERSION)）
- **应用标识**：`AgentController` / Bundle ID `com.agentcontroller.app`（CLI 嵌入 `com.agentcontroller.cli`）
- **支持设备**：小米蓝牙遥控器 2 Pro（`RC003-MS`，VID `0x2717` / PID `0x32B8`）、小米蓝牙遥控器 2（`RC001-MS`，`0x2717:0x32B9`）、Chromecast Voice Remote（`G9N9N`，`0x18D1:0x9450` 与 BT SIG `0x00E0:0x0110`）、Google TV Streamer Remote（`GY3LE`，BLE DIS / 产品名识别）及通用蓝牙遥控器（`.generic` 兜底）
- **目标平台**：macOS 14+（Apple Silicon，`arm64-apple-macosx14.0`；GitHub Actions CI 固定 `macos-26`）
- **语言与依赖**：Swift 6，**零第三方代码依赖**（全部 macOS 原生框架；BlackHole 2ch 为独立系统 HAL 音频驱动，随包附带官方原签 `.pkg`）

---

## 0. 一页总览

AgentController 是单一可执行目标，同时承载 **CLI 服务/诊断子命令** 与 **SwiftUI 菜单栏优先桌面应用**。核心功能由两条互不依赖的 BLE 通道驱动：按键映射通道负责 13–15 个实体键的短按/长按/双击/功能层与复合场景路由；语音通道负责 ATVV BLE 收音、BlackHole 2ch 虚拟麦克风路由与多语音输入工具热键触发。

```
┌──────────────────────── 蓝牙遥控器 (BLE) ────────────────────────┐
│  通道 1：标准 HID over GATT (0x1812)   通道 2：ATVV 私有 GATT    │
└───────────────┬───────────────────────────────┬──────────────────┘
                │                               │
     ┌──────────▼──────────┐        ┌───────────▼───────────┐
     │ hidutil 内核双页中转 │        │ ATVVBridge            │
     │  (RemoteRegistry)   │        │ (CoreBluetooth/保活/  │
     └──────────┬──────────┘        │  DIS/电量/300s上限)   │
                │                   └───────────┬───────────┘
     ┌──────────▼──────────┐                    │
     │ TapEngine (CGEventTap)       ┌───────────▼───────────┐
     │ + HIDEngine /       │        │ ADPCMDecoder + 后处理 │
     │   IOHIDOnlyFilter   │        └───────────┬───────────┘
     │ (纯监听直读 + 锁存)  │                    │
     └──────────┬──────────┘        ┌───────────▼───────────┐
                │ ButtonEvent       │ VoiceBridgeApp        │
     ┌──────────▼──────────┐        │ (长按门控/全链路阻断/ │
     │ KeyMapperApp        │        │  三层代际隔离)        │
     │  · MappingEngine    │        └─────┬───────────┬─────┘
     │  · SceneMatcher     │              │           │
     │  · 双通道场景切换   │   ┌──────────▼───┐   ┌───▼──────────────┐
     └──────────┬──────────┘   │ AudioBridge  │   │ VoiceTrigger +   │
                │ Action       │ +DefaultInput│   │ VoiceHotkeyProber│
     ┌──────────▼──────────┐   │ (BlackHole   │   │ (Chatterfly/豆包/│
     │ ActionRunner        │   │  2ch UID)    │   │  叭哥说/自定义)  │
     │ / OverlayCenter     │   └──────────────┘   └──────────────────┘
     └─────────────────────┘
  外围协同：EventListener (events.sock / Claude Code Hooks) · HealthMonitor (单实例锁 / 体检 / 周期巡检)
```

---

## 1. 蓝牙、硬件识别与 ATVV 协议

### 1.1 配对与多型号识别

遥控器无屏幕与数字键（SMP IO Capability = `NoInputNoOutput`），按 BLE 规范自动采用 **Just Works 无 PIN 配对**，配对完成后由 macOS 蓝牙栈持久化 bonding 并自动回连。

硬件型号由 `RemoteRegistry.identify`（`HID/RemoteRegistry.swift`）按以下优先级判定为 5 态 `RemoteModel`（`.rc003` / `.rc001` / `.g9n9n` / `.gy3le` / `.generic`）：

1. **精确已知 VID/PID 表**：小米 2 Pro（`0x2717:0x32B8`）、小米 2（`0x2717:0x32B9`）、Chromecast `G9N9N`（`0x18D1:0x9450` 及 `0x00E0:0x0110`）。
2. **BLE Device Information Service（`0x180A` / 特征 `0x2A24` Model Number）**：精确匹配 `RC003` / `RC003-MS` / `RC001` / `RC001-MS` / `G9N9N` / `GY3LE`，并与 HID 识别结果在 `AppServices` 中融合（如未知 PID 的 `GY3LE` 在 DIS 到达后自动升级）；BLE 或 HID 断开时各自清理缓存防止跨设备误判。
3. **非普通键鼠产品名关键词**：过滤含 `keyboard` / `mouse` / `trackpad` 的外设后按 `gy3le` / `google tv streamer` / `g9n9n` / `chromecast` / `rc003` / `rc001` 匹配。
4. **通用兜底**：其余匹配用户配置 VID/PID 的设备归入 `.generic`。

`HIDEngine` 在设备匹配与输入回调两处均经过 `RemoteRegistry.acceptsHIDDevice` 二次安全门控，杜绝在多设备匹配中误捕获普通蓝牙/USB 键盘、鼠标或触控板。

### 1.2 两条互相独立的 BLE 通道

- **通道 1（按键）= HID over GATT（HOGP，服务 `0x1812`）**：macOS 蓝牙栈直接接管为 HID 设备。本应用不碰 HOGP GATT，而通过 `hidutil` 内核双页重映射 + `CGEventTap` + `IOHIDManager` 纯监听组合接管（详见 §3）。
- **通道 2（语音）= ATVV 私有 GATT 服务**：服务 UUID `AB5E0001-5A21-4F05-BC7D-AF01F617B664`。macOS 不占用此服务，App 通过 CoreBluetooth 直连，与系统 HID 连接共享同一 BLE 物理链路且互不干扰。

### 1.3 ATVV 语音协议与保活实现（`Bluetooth/ATVVBridge.swift`、`ADPCMDecoder.swift`）

特征定义（`ATVVUUID`，`App/Contracts.swift`）：`AB5E0002` TX（主机写命令，遵循特征属性优先 `.withoutResponse`，回退 `.withResponse`）、`AB5E0003` Audio（notify，音频分包）、`AB5E0004` Control（notify，控制帧）。同时订阅标准 Battery Service（`0x180F` / `0x2A19`，过滤 `0xFF` 等无效值）与 DIS（`0x180A` / `0x2A24`）。

```
App                                         遥控器
 │── 订阅 0003 / 0004 notify ─────────────────▶│
 │── TX 写 GET_CAPS (0A 01 00 00 03 03) ──────▶│
 │◀─ CTL 0x0B 能力帧(版本/codec/帧长) ─────────│  仅接受 16kHz (codecMask & 0x02)，默认帧长 120B
 │           （用户按下语音键）                 │
 │◀─ CTL 0x08 MIC_REQUEST ────────────────────│  先经 VoiceBridgeApp.micEligibilityToken() 门控
 │── TX 写 MIC_OPEN (v≥1.0: 0C 00; v0.4: 0C 00 02) ▶│
 │◀─ CTL 0x04 AUDIO_START (sessionID) ────────│  启动 300s 硬上限 + 可选 10s 保活
 │◀═ Audio 0003 连续分包 → FrameAccumulator ═══│  IMA ADPCM (16kHz 16-bit 单声道, 4:1)
 │◀─ CTL 0x0A AUDIO_SYNC (predictor/step) ────│  重置解码器状态与平滑历史
 │── 每 10s TX 写 MIC_EXTEND ─────────────────▶│  v≥1.0: [0x0E, sessionID]；v0.4: [0x0C, 0x00, codec]
 │           （松手 / 满 300s / 门控终止）      │
 │◀─ CTL 0x00 AUDIO_STOP ─────────────────────│
 │── TX 写 MIC_CLOSE (v≥1.0: 0D <sid>; v0.4: 0D) ▶│
```

关键工程实现：
- **双版本 CAPS 兼容**：`parseCapabilities` 优先读 `byte[3]` 的 codec 掩码（适配固件 2671 等保留字节布局），仅当未置 16kHz 位时回退读旧布局 `byte[4]`。
- **10 秒保活与 300 秒硬上限（`KeepAliveController`）**：默认开启 `settings.micExtendKeepAlive`（可热切开关，流中途关闭立即停止续发）；v0.4 保活重发 `MIC_OPEN` 会引发固件回响二次 `0x04 AUDIO_START`，控制器识别流内重入且不重复触发 `onVoiceStarted`、不重置 300s 硬上限。
- **跨代隔离**：每次 BLE 连接与每次非重入语音流均分配单调递增代际，旧代回调与音频帧一律丢弃。
- **解码与后处理**：标准 89 级 stepTable + 8 项 indexTable（每字节高 nibble 先解、低 nibble 后解），经 `PCMPostprocessor` 做跨批连续的 `[1,2,1]/4` 三点平滑与锁保护实时可调增益（dB），并由 `LevelMeterSink` 产出 RMS 电平供 GUI 显示。

### 1.4 多遥控器双页 HID 逻辑键表

`RemoteKey`（`App/Contracts.swift`）共定义 **19 个逻辑键**，包含 13 个小米实测键（`xiaomi13Keys`）和 6 个多遥控器扩展键（`mute` / `playPause` / `inputSource` / `youtube` / `netflix` / `star`）。`RemoteRegistry` 维护 `0x07`（Keyboard）与 `0x0C`（Consumer）双页映射表，并支持通过 `settings.remoteUsageOverrides`（格式 `"0x0C:0x0196"`）零编译覆盖任意逻辑键：

| 逻辑键 | 小米 2 Pro / 小米 2（13 键，0x07） | Google G9N9N / GY3LE（15 键，0x07 + 0x0C） | 接入通道（`.relay`） |
|---|---|---|---|
| `up`/`down`/`left`/`right` | `0x52`/`0x51`/`0x50`/`0x4F` | `0x07:0x52..0x4F` + `0x0C:0x0042..0x0045` | hidutil 中转（F19/F20/F13/小键盘 Clear） |
| `ok` | `0x28` | `0x07:0x28` + `0x0C:0x0041` | hidutil 中转（F18） |
| `home` | `0x4A` | `0x0C:0x0223` + `0x07:0x4A` | hidutil 中转（F14） |
| `menu` / `mute` | `menu`: `0x65` | `mute`: `0x0C:0x00E2` | hidutil 中转（F15） |
| `tv` / `playPause` | `tv`: `0x35` | `playPause`: `0x0C:0x00CD` | hidutil 中转（F16） |
| `power` | `0x66` | `0x0C:0x0030` + `0x07:0x66` | hidutil 中转（F17） |
| `volUp` / `volDown` | `0x80` / `0x81` | `0x0C:0x00E9`/`0x00EA` + `0x07:0x80`/`0x81` | hidutil 中转（小键盘 除 / 乘） |
| `voice` | `0x07:0x3E`（F5） | `0x0C:0x0221` + `0x07:0x3E` | hidutil 静默（→ F21）+ IOHID 实体按压监听 + ATVV |
| `back` | `0x07:0xF1` | `0x0C:0x0224` + `0x07:0xF1` | IOHID 纯监听直读 |
| `youtube` / `netflix` / `inputSource` / `star` | — | `0x0C` Consumer 扩展码（`star` 默认 `0x022A`） | IOHID 纯监听直读（按机型） |

---

## 2. 模块划分与代码布局

单一 Swift 可执行目标（`Sources/AgentController/`），8 个模块目录：

```
Sources/AgentController/
├── Bluetooth/
│   ├── ATVVBridge.swift          # CoreBluetooth 状态机、10s 保活、300s 硬上限、DIS/电量读取
│   └── ADPCMDecoder.swift        # IMA ADPCM 解码、FrameAccumulator、PCMPostprocessor
├── Audio/
│   ├── AudioBridge.swift         # AVAudioEngine + 4s 环形缓冲 + 精确 UID 绑定（严禁外放）
│   ├── CoreAudioDevices.swift    # CoreAudio 设备枚举与 BlackHole2ch_UID 查询
│   ├── DefaultInput.swift        # 语音会话期临时切换系统默认输入设备并还原
│   └── BlackHoleManager.swift    # BlackHole 四态检测、本地双验签安装/重载、只读上游更新检查
├── HID/
│   ├── HIDEngine.swift           # IOHIDManager 多设备双页纯监听 + 按设备不可变按下锁存
│   ├── KeyRemapper.swift         # hidutil 四态协调器 + TapEngine（CGEventTap 三态分流与 Secure Input）
│   ├── RemoteRegistry.swift      # 4+1 型号注册表、安全门控、0x07/0x0C 双页表与覆盖解析
│   ├── RemoteAssets.swift        # 3D USDZ / 2D 立绘热区 / 品牌图 / 音频驱动资源定位与校验
│   └── SyntheticEventMarker.swift# eventSourceUserData 自签魔数标记，防 CGEventTap 误吞自合成事件
├── Mapping/
│   ├── MappingEngine.swift       # 层 2/3、tap/hold/double、层 0 保护、逃生键、激活代际与 TapRoute
│   ├── SlotResolver.swift        # 槽位合并单一事实源、来源解析与 Action.none 显式禁用语义
│   ├── SceneCatalog.swift        # 16 官方场景注册表（7 AI Agent + 4 音乐 + 5 日常效率）
│   ├── SceneMatcher.swift        # 终端 TTY ps 进程树 + 浏览器/WebApp AX 窗口标题 + Hook 加权匹配
│   ├── Presets.swift             # 28 项内置预设（25 项场景预设 + 3 项全局层预设）与槽级合并
│   └── BaseTapNote.swift         # 基础态按键保护文案单一事实源
├── Actions/
│   ├── ActionRunner.swift        # 动作执行器、ANSI 键码与左右修饰设备位、ShellProcessRegistry
│   ├── WorkspaceActions.swift    # 公开快捷键封装的系统/窗口/Space 工作区动作目录
│   ├── WindowSwitcher.swift      # CGWindowList + AXRaise 窗口循环与三级缩略图捕获
│   ├── FocusInput.swift          # 二级非破坏式输入框聚焦（终端直前置 / AX 树限时 BFS 评分）
│   ├── MouseMode.swift           # 60Hz 匀加速鼠标模式、多屏边界钳制与 20s 空闲退出
│   ├── Macro.swift               # 串行宏引擎（含 keyboardSetUnicodeString 防输入法串字）
│   ├── SpotifyControl.swift      # Spotify 可选后台定向 AppleScript 控制（1s 超时、命令折叠）
│   ├── VoiceToolRegistry.swift   # 4 类语音工具目录与 VoiceShortcut 键帽模型
│   ├── VoiceHotkeyProber.swift   # 本机语音工具安装检测与偏好热键自动探测
│   └── VoiceTrigger.swift        # 通用语音热键合成（hold/tap/double、TIS 主队列切换与延迟还原）
├── Integrations/
│   ├── EventListener.swift       # Unix domain socket (events.sock) JSON 行监听与 AgentNotifier
│   └── ClaudeHooks.swift         # ~/.claude/settings.json 幂等注入/卸载与通知脚本管理
├── App/
│   ├── Contracts.swift           # 冻结模块契约（RemoteKey/Action/MappingConfig/协议/effectiveAction）
│   ├── AppServices.swift         # CLI/GUI 共用服务容器、ConfigStore、v1→v15 迁移、VoiceBridgeApp、KeyMapperApp、IOHIDOnlyFilter
│   ├── HealthMonitor.swift       # 单实例 flock 锁、周期健康巡检、--doctor 体检修复、SMAppService 开机自启
│   ├── EnvironmentCheck.swift    # 权限/BlackHole/遥控器连接检测与系统设置跳转 URL
│   ├── TestContext.swift         # 自检断言收集与统一 FAIL 格式输出
│   ├── SelfTest.swift            # 7 个具名自检套件（编进二进制）
│   └── main.swift                # 参数解析、单实例锁、CLI 服务 / GUI / 快照分流
└── UI/
    ├── GUIAppDelegate.swift      # 应用生命周期、菜单栏优先策略、台前调度防下沉、SIGTERM 清理
    ├── AppModel.swift            # 响应式状态中枢、Prefs 持久化、配置热写回
    ├── SettingsWindow.swift      # NSSplitViewController 液态玻璃侧栏窗口外壳
    ├── RootView.swift            # 4 页导航路由 + 启动权限门禁（OnboardingWizard / ReauthSheet）
    ├── MappingPage.swift / RemoteStageView.swift / Remote3DSceneView.swift / RemoteArtwork2DView.swift / RemoteDiagram.swift / KeyInspectorView.swift / MappingDetailView.swift / ActionPicker.swift / Fullscreen3DPreviewView.swift
    ├── ProfilePage.swift / VoicePage.swift / GeneralPage.swift / OnboardingWizard.swift / HealthCheckSheet.swift
    ├── OverlayCenter.swift       # 4 捕获浮层 + 控制模式顶部灵动岛 + 4 态屏底 HintBar
    ├── StatusItemController.swift# 菜单栏 6 态模板图标、状态面板、菜单栏下方对话气泡
    └── SnapshotRunner.swift      # 隐藏的 --snapshot 视觉回归截图器（all / readme）
```

### 并发隔离与锁序纪律

全仓遵循严格的无死锁单向锁序：
- `TapEngine`：`modeTransitionLock` → `stateLock` → `KeyRemapper.hidutilLock` → `IOHIDOnlyFilter.allowedLock`（hidutil 子进程 I/O 在释放 `stateLock` 后于串行 `healthQueue` 执行）。
- `AppServices` 语音路由：`voiceRoutingLock` → `VoiceBridgeApp.sessionQueue.sync`（绝不在持有 `KeyMapperApp.sceneLock` 时获取 `voiceRoutingLock`，也绝不从 `sessionQueue` 反向回调外部锁）。
- `KeyMapperApp`：`sceneLock` 仅保护状态读写，回调派发解耦在锁外由 `deliveryLock` 串行保护，防止并发场景切换乱序倒挂。
- `MappingEngine`：所有可变状态与定时器集中在串行队列 `com.agentcontroller.mapping`，通过自增令牌 `seq` 作废在途回调；`TapEngine` 热路径通过 `OSAllocatedUnfairLock` 无阻塞读取原子快照 `TapRoute`。

---

## 3. 按键接管架构（HID / KeyRemapper / TapEngine）

### 3.1 零 Seize 铁律与双通道协作

macOS 内核禁止用户态 `IOHIDManager` seize 蓝牙 HID 键盘（返回 `0xE00002C1`），且 seize 失败后关闭重开会导致 IOHID 回调永久零事件。现行实现彻底放弃 seize，采用双通道协作：

1. **中转通道（`KeyRemapper` + `TapEngine`）**：
   - `KeyRemapper` 调用 `/usr/bin/hidutil` 按设备 `--matching`（VID/PID）将遥控器有副作用的键映射到系统零默认行为的中转键（F13–F20 / 小键盘 Clear·除·乘），把语音键映射至无虚拟键码的 F21（`0x70`）彻底静默。
   - `TapEngine` 在 `.cghidEventTap` 头部挂载 `CGEventTap`，放行带 `SyntheticEventMarker.tag` 的自合成事件与普通键盘事件，吞掉中转键并反查回 `RemoteKey` 喂给 `MappingEngine`。
   - 安装前先读取并持久化设备原有的第三方 `UserKeyMapping` 快照（`savedForeign`），写入时合并保留第三方条目；卸载或跨设备切换时先精准恢复旧设备快照，绝不粗暴清空第三方映射。
2. **直读通道（`HIDEngine` + `IOHIDOnlyFilter`）**：
   - `HIDEngine` 以 `kIOHIDOptionsTypeNone` 纯监听打开所有匹配遥控器，调度在 `CFRunLoopMode.commonModes` 防止窗口拖动/菜单跟踪时饿死回调。
   - 首次按下时按 `(deviceToken, usagePage, usage)` 不可变锁存翻译后的 `RemoteKey`，松手优先消费锁存，防止切机型或热改覆盖导致孤儿 `keyUp`。
   - `IOHIDOnlyFilter` 始终把全部原始事件传给 UI（实时按下高亮 / 识别按键模式），把 `.voice` 实体按压独立传给 `VoiceBridgeApp`，仅向 `MappingEngine` 放行当前机型与当前形态允许的直读键（`.relay` 下小米放行 `[.back]`，Google 放行 `[.back, .youtube, .netflix, .inputSource/.star]`；暂停与 Secure Input 下均放行 `[]`）。

### 3.2 方向键三态分流与防卡键

方向键进中转表，在 `TapEngine` 回调中依据 `MappingEngine.tapRoute` 与首次按压锁存 `nativeHeld` 分流：
- **纯原生直通（`.rewrite`）**：层 0、非浮层/鼠标捕获、且该方向键无有效长按与双击时，就地把 keycode 改回原生方向键放行，保留系统级零延迟与原生 autorepeat。
- **引擎接管（`.engine` / `.drop`）**：其余情形吞掉并转 `ButtonEvent`（吞弃系统 autorepeat）；其中基础态**仅绑双击、无有效长按**的方向键持续按住时，引擎自 `holdMs` 起每 75ms 连发原生方向键并在松开时直接收尾，兼顾双击与连按光标移动。
- **防卡键补发**：`nativeHeld` 在首次 `keyDown` 决定并绑定整次按压生命周期；遇到暂停、设备移除、系统睡眠或 tap 失效恢复时，自动为所有在途 `nativeHeld` 合成带自签标记的原生 `keyUp`。

### 3.3 Secure Input 四态防误触保护与收敛式设备协调器

密码框等 Secure Input 期间，macOS 禁止 `CGEventTap` 接收按键。`TapEngine` 每 250ms 轮询 `systemSecureInputActive()`：
- **权威判定（`evaluateSecureInput`）**：除检查 `IsSecureEventInputEnabled()` 外，还结合 `CGSessionCopyCurrentDictionary()` 的 `kCGSSessionSecureInputPID`、`CGSSessionScreenIsLocked` 与当前前台 App 进程族关系（父/子进程链与同 Bundle 前缀 Helper），放行系统认证进程、屏蔽后台进程泄露粘滞；进入需连续 2 次命中防抖（约 500ms），退出零延迟，并在切窗/唤醒/解锁及 tap 收到真实按键时即时复核。
- **四态映射（`KeyRemapper.MappingMode`）**：
  - `.relay`：正常中转表，由 `TapEngine` 接管。
  - `.secureInputBase`：默认保护态——方向/OK/音量±（及 Google 静音）撤掉中转回内核原生，其余功能键与语音键映 F21 静默；`IOHIDOnlyFilter` 放行 `[]`；自动退出所有非基础态（层/浮层/鼠标模式）、阻断语音全链路，并在实际安装提交后展示屏底原生键提示条。
  - `.secureInputPaused`：Secure Input + 暂停遥控（最高优先），全部遥控键映 F21 静默、语音全链路阻断。
  - `.secureInputPassthrough`：关闭防误触保护偏好时，仅保语音键映 F21 静默（防密码框输入 F5），其余全原生透传，`IOHIDOnlyFilter` 放行 `[]`。
- **收敛式串行设备协调器**：每次目标形态或目标设备变动均递增 `mappingStateEpoch`。写入在 `healthQueue` 串行执行：先做写前代际校验（过期任务零写入），再于 `hidutilLock` 内先恢复旧设备 `savedForeign` 再切换新设备，最后按三分支互斥收口（写入期间目标漂移 → 立即再调度收敛；同代际失败 → 清实装缓存、撤回提示、保留旧设备所有权交由 30s 巡检重试防自旋；同代际成功 → 提交实装态并差量广播安全提示）。即使 `makeTap()` 因无辅助功能权限失败，`TapEngine` 仍启动独立 Secure Input 探测以保证语音全链路门控生效。

### 3.4 失效安全与残留清理

- `TapEngine` 内置 30s 健康定时器；当 tap 被系统因超时/用户输入禁用且重启失败时，立即卸载 `hidutil` 映射并撤回安全提示，杜绝「映射在位、过滤器不在」导致 F13–F20 泄漏到前台应用；tap 恢复后自动穿透缓存强制重装。
- 进程启动（安装映射前）与 `--doctor` 均调用 `KeyRemapper.cleanResidualMapping()`，遍历全部已知硬件 VID/PID 与用户配置设备，剔除上次异常退出残留的本程序条目且保留第三方条目。

---

## 4. 映射引擎、心智模型与复合场景体系

### 4.1 触发模型与显式禁用语义（`MappingEngine.swift`、`SlotResolver.swift`）

受实机蓝牙遥控器单键上报限制，V1.2.1 彻底移除了按住 OK 组合键与层 1，每键收口为固定结构：

| 动作位 | 说明 | 默认参数 |
|---|---|---|
| `tap` | 短按松开；无有效 `double` 或 `doubleMs == 0` 时零延迟触发 | — |
| `hold` | 按住满阈值触发；触发后置 `holdFired`，松开不补发 tap | `300ms`（可调） |
| `double` | 松开后等待窗口内第二次按下触发 | `250ms`（可调） |
| `layers["2"]` / `layers["3"]` | 功能层激活时的短按替代（仅支持层 2 / 层 3），缺失时回退 `tap` | 锁定层 20s 无操作自动回基础层 |

- **有效动作统一判空（`effectiveAction(_:)`）**：非全局场景下，槽位值为 `nil` 表示继承全局，显式写入 `Action.none` 表示覆盖并禁用该槽位（包括在层 2 禁用 `tap` 回退或禁用非全局 OK 默认回车）。
- **跨应用同步取消**：切换到新外部 App 时，通过 `switchActiveProfileForExternalActivation` 在 `0ms` 同步递增 `activationEpoch`、无条件作废旧应用全部在途定时器（含 `.waitingDouble`、`.down` 与独立逃生定时器 `escapeSeq`），并在主线程执行队列与语音短按回调前核对 `activationEpoch` 丢弃陈旧排队动作。

### 4.2 按键心智模型与层 0 保护

默认配置遵循四区单手序列化操作模型（零同按组合）：

| 实体键（小米 / Google 对应） | 单击 | 长按 | 说明 |
|---|---|---|---|
| 方向 / OK / 返回 | 光标 / 确认 / 删除 | 返回：75ms 连续退格（可选全选删除） | **层 0 保护**：profile 不可覆写方向/返回；仅 per-app 显式声明的 `ok.tap` 放行（如飞书 ⌘+Enter） |
| 音量 ± | 系统音量 ± | — | 控制模式（层 2）内复用为同级切换（标签 / Agent / 曲目） |
| 主页（Home） | 调度中心（零延迟无双击） | 当前场景映射教程浮层 | 教程支持方向键上下滚动与左右切当前/全局视图 |
| 菜单 / YouTube | 窗口选择器浮层 | 完整系统功能菜单浮层 | 菜单键为系统级窗口/功能主入口 |
| TV / 输入源 / 星标 | 进/出 **App 控制模式**（层 2 + 灵动岛 HUD） | **全量运行中 App 轮盘**（停留式） | 跨 App 铁律：层 2 内承载当前场景专属高频操作；TV 层 2 留空保证再按退出 |
| 电源（Power） | 开关鼠标模式 | 显示器睡眠 | 开箱即达鼠标模式，长按防误触熄屏 |
| 语音（Voice） | —（可自配短按动作） | 长按语音输入（防误触） | 实体键短按取消门控；配了短按动作时短按执行并校验代际 |

- **单模态互斥**：锁定控制层、鼠标模式与捕获浮层三者互斥，进入任一模态自动收起其他模态。
- **硬编码全局逃生键**：`MappingEngine.escapeHatchKeys` 为 `[.menu, .youtube]`；仅在按下瞬间已处于非基础态（层/浮层/鼠标模式）时启动 1.5s 计时，触发后无条件清层、关浮层、退鼠标模式并重置状态。

### 4.3 动作契约（`Action` / `MacroStep`）

`Action` 与 `MacroStep` 在 `App/Contracts.swift` 中采用严格 `Codable` 解码（未知 `type` 或负 `delay` 直接抛错）：

- `key_stroke`：单键/组合键（含精确左右修饰 IOKit 设备位）。
- `system`：涵盖媒体/音量 aux 键（`volume_up`/`volume_down`/`mute`/`play_pause`/`next`/`prev`）、系统入口（`mission_control`/`launchpad`（macOS 26 无 Launchpad 时退回 Spotlight）/`spotlight`/`display_sleep`/`lock_screen`（Ctrl+Cmd+Q）/`screenshot`/`app_mru_back`）、`WorkspaceActions` 全部公开快捷键动作（窗口/App 切换、左右 Space、`app_expose`、`show_desktop`、最小化/关闭/全屏/隐藏、聚焦栏位、通知/控制中心等）以及 `SpotifyControl` 5 个后台定向指令（`spotify_play_pause`/`spotify_next`/`spotify_prev`/`spotify_volume_up`/`spotify_volume_down`，仅运行态触发、1s 超时、命令折叠）。
- `open_app`：通过 Bundle ID 激活或启动应用。
- `window_cycle`：`scope = "app" | "global"` 窗口循环。
- `tab_jump`：`index = 1...9`（⌘+数字）或 `dir = ±1`（⌘⇧[/]）。
- `focus_input`：二级非破坏式输入框聚焦。
- `mouse_mode`：开关鼠标模式。
- `macro`：串行执行任意动作 / `delay`（上限 60s）/ `text`（非安全输入下采用 `keyboardSetUnicodeString` 防中文输入法串字，安全输入下退回 ANSI 键码）。
- `shell`：以 `posix_spawn` 启动独立进程组执行 `/bin/zsh -c`，10s 超时向整组发 `SIGTERM`、2s 后 `SIGKILL`，由 `ShellProcessRegistry` 在进程退出时统一清扫防孤儿进程。
- `layer_momentary` / `layer_toggle`：切换层 2 / 层 3（层 1 已拒收）。
- `overlay`：唤起 GUI 捕获浮层（`window_picker` / `system_menu` / `app_wheel` / `tutorial`）。
- `voice` / `none`：语音动作与显式禁用标记。

### 4.4 复合场景引擎与官方场景目录（`SceneCatalog.swift`、`SceneMatcher.swift`、`KeyMapperApp`）

`SceneCatalog` 定义 **16 个官方内置场景**（`Presets.all` 共 28 项内置预设：25 项场景预设 + 3 项全局层预设）：
- **7 AI Agent**：Claude Code（`scene:claude_code`）、Claude Desktop、Codex CLI（`scene:codex_cli`）、ChatGPT App、Antigravity（含 `-ide` 别名）、Antigravity CLI（`scene:agy_cli`）、Pi Coding Agent（`scene:pi_agent`）。
- **4 音乐播放器**：Spotify、YouTube Music（独立壳或浏览器活跃标签 `scene:yt_music`）、QQ 音乐、网易云音乐。
- **5 日常效率**：Google Chrome、飞书、cmux、Ghostty、iTerm2。

复合场景解析与双通道切换（`KeyMapperApp`）：
- **多信号识别（`SceneMatcher`）**：终端宿主按 `ps` 探测控制终端前台进程组（STAT 含 `+`，管道读 `150ms` 超时判失败，连续 3 次失败干净回退宿主）叠加 Claude Code Hook 120s 活跃加权与跨切窗退出清理；浏览器/WebApp 经 AX 读取活跃窗口标题识别 YouTube Music；按「复合场景 → 规范别名主键 → 原始 Bundle ID → `global`」回退解析。
- **双通道切换与首轮定型状态机**：切入终端/浏览器/WebApp 复合宿主时，**输入路由通道**在 `0ms` 同步切换 `MappingEngine` 与不可变 `VoiceRoutingSnapshot`；**UI 通知通道**进入 `awaitingFirstProbe` 等待首轮异步探测（`<250ms`，配有独立非阻塞队列 `fallbackQueue` 的 250ms 宿主兜底）一次定型发布，消除「宿主 → 子场景」双气泡闪烁。前台为复合宿主时以 500ms 轻轮询跟踪终端内 CLI 启停与标签切换。

### 4.5 配置文件、存储与版本迁移

- **存储路径**：`~/Library/Application Support/AgentController/config.json`（首次启动若不存在则从旧路径 `MiRemote/config.json` 只读复制导入）。
- **热更新与损坏保护**：UI 修改配置后经 `ConfigStore.save` 原子写回并直接调用 `AppServices.applyConfig` 生效（不做 FSEvents 监听）；启动解析失败时回退默认配置不覆写原文件，UI 写回前调用 `backupIfUnreadable` 移存至 `config.broken.json`。
- **Schema 与迁移**：当前 `MappingConfig.currentVersion = 15`，支持从 v1 逐阶段无损迁移至 v15（含 v4 心智模型 v2、v9 电源键重整、v10 Google 扩展键、v11 语音工具 `toolID`、v12/v14 官方场景与三终端补齐、v15 彻底移除层 1 引用与空键归一化）。配置合并优先级恒为 **CLI 标志 > config.json > 内置默认**。

```jsonc
{
  "version": 15,
  "settings": {
    "holdMs": 300,
    "doubleMs": 250,
    "micExtendKeepAlive": true,
    "secureInputTakeoverEnabled": true,
    "agentHooksEnabled": true
  },
  "profiles": {
    "global": {
      "tv":    { "tap": { "type": "layer_toggle", "value": 2 },
                 "hold": { "type": "overlay", "value": "app_wheel" } },
      "power": { "tap": { "type": "mouse_mode" },
                 "hold": { "type": "system", "value": "display_sleep" } },
      "voice": { "hold": { "type": "voice" } }
    },
    "scene:claude_code": {
      "ok": { "layers": { "2": { "type": "key_stroke", "key": "return", "mods": [] } } }
    }
  },
  "voiceProfiles": {
    "global": { "toolID": "chatterfly", "keyName": "right_option", "mode": "hold", "minHoldMs": 600, "autoProbed": true }
  }
}
```

---

## 5. 高级动作与浮层交互

### 5.1 合成按键与自签标记

`ActionRunner` 与 `VoiceTrigger` 合成键盘事件时，同时 OR 进通用 `CGEventFlags` 与 IOKit 左右修饰设备位（左/右 Cmd `0x08/0x10`、Shift `0x02/0x04`、Option `0x20/0x40`、Ctrl `0x01/0x2000`），并经 `SyntheticEventMarker.mark(_:)` 写入专属 `eventSourceUserData` 魔数，使 `TapEngine` 原样放行自合成按键。

### 5.2 窗口切换与窗口选择器浮层（`WindowSwitcher.swift`、`OverlayCenter.swift`）

- `window_cycle` 通过 `CGWindowListCopyWindowInfo` + `NSRunningApplication.activate()` + `AXUIElementPerformAction(window, kAXRaiseAction)` 精确前置目标窗口（AX 失败静默降级）。
- 窗口选择器浮层最多跟踪 48 个窗口、支持 4 并发截屏与 650ms 实时刷新；建立 **ScreenCaptureKit → SkyLight 硬件窗表（`SLSHWCaptureWindowList`）→ `CGWindowListCreateImage`** 三级缩略图捕获链，并通过像素方差门禁剔除全透明/纯色空白帧；再按菜单/YouTube 键按「全局 → 当前 App → 关闭」循环切换范围。

### 5.3 自动聚焦输入框（`FocusInput.swift`）

采用**二级非破坏式定位**（明确禁止合成鼠标点击与劫持光标指针）：
1. **终端类 App 白名单**（含 Ghostty / cmux / Terminal / iTerm2 / Warp / WezTerm / Kitty / Alacritty / Hyper 及 `settings.terminalApps` 扩展）：前置窗口即结束。
2. **AX 树限时 BFS 评分**：对 Electron/Chromium 先尝试设置 `AXManualAccessibility` / `AXEnhancedUserInterface`，以单节点 0.25s IPC 超时与单次 400ms 总预算遍历可见输入控件，按「编辑区优先、靠近窗口底部、搜索框降权」评分后设 `AXFocused = true`，超时或无候选立即静默返回。

### 5.4 鼠标模式（`MouseMode.swift`）

60Hz `DispatchSourceTimer` 驱动：方向键匀加速移动（4px/tick 起，1.5s 线性增至 40px/tick，支持多方向对角线），坐标在所有在线显示器并集边界内钳制（支持平滑跨屏），同步发 `CGWarpMouseCursorPosition` 与 `mouseMoved`；OK=左键、菜单/YouTube=右键、返回=退出；无操作 20s 自动退出（持续按住方向键不中途强退）。

### 5.5 浮层与提示体系（`OverlayCenter.swift`、`StatusItemController.swift`）

- **4 个捕获式浮层**（打开期间 `MappingEngine` 进入 `uiCapture`）：
  1. **窗口选择器**（`window_picker`，方向按住加速、10s 空闲自动收起）；
  2. **系统功能菜单**（`system_menu`，高危操作需按住 OK 3.0s 填充确认，蓝牙断连/睡眠/暂停/安全输入切换立即终止计时）；
  3. **全量运行中 App 轮盘**（`app_wheel`，汇总系统全部常规运行中桌面 App，按「前台 → MRU → 窗口 Z 序 → 名称」去重排序，单页最多 10 节点自动平滑翻页，3s 无操作自动收起）；
  4. **当前场景映射教程**（`tutorial`，上下滚动 + 左右切当前/全局视图）。
- **常驻状态反馈**：
  - **菜单栏图标下方对话气泡**（`FloatingBadgeController`）：承载录音中、鼠标模式、安全输入与场景切换通知，支持多屏坐标投影并在菜单栏面板/右键菜单打开时让位；
  - **控制模式顶部灵动岛**（`ControlModeIslandView`）：持久宿主，跨切场景无重建闪烁，通过 `ControlModeExitHint` 生成与当前锁定/瞬时层状态一致的退出提示；
  - **屏底按键提示条**（`HintBarView`）：在浮层、功能层或安全输入保护态展示，与菜单栏气泡共用 4 态可见性状态机（离屏测宽 → `CATransaction` 原子帧提交 → 整窗 `NSAnimationContext` 同步淡入淡出）。

---

## 6. 语音输入、虚拟声卡与热键探测

### 6.1 三种语音模式

在 GUI 语音页（`VoiceMode`）或 CLI 标志间切换：
- **遥控器麦克风（`remoteMic`，默认）**：ATVV 收音 → BlackHole 2ch → 会话期切系统默认输入至 BlackHole → 触发目标语音工具 → 松手停麦并还原默认输入。
- **Mac 内置麦克风（`macMic`）**：不转发远程音频、不切默认麦克风，仅触发目标语音工具热键。
- **关闭（`off`）**：关闭语音转发与热键触发，语音键可自由映射到其他动作。

### 6.2 音频防外放与语音全链路三层代际隔离

- **精确 UID 绑定防外放（`AudioBridge.swift`、`CoreAudioDevices.swift`）**：默认目标规范化为精确 `BlackHole2ch_UID`；目标设备缺失时直接返回 `.targetDeviceUnavailable` 拒绝启动引擎，严禁回退至 Mac 扬声器外放。
- **会话期动态切换默认输入（`DefaultInput.swift`）**：语音开始时切系统默认输入至 `BlackHole2ch_UID`（含应对 AirPods 等蓝牙耳机切麦滞后的短重试），结束时核验原设备仍在位后自动还原；语音工具只需保持「跟随系统默认输入」。
- **长按门控与三层代际隔离（`VoiceBridgeApp`）**：
  - 语音键默认绑定在 `hold` 位，触发策略为 `.hold(thresholdMs)`：未满阈值期间把 ATVV 音频帧暂存至预卷缓冲（最多 60 帧），既不切麦也不发快捷键；提前松手即发 `MIC_CLOSE` 取消，并按需执行语音键短按动作。
  - 通过 **实体按压实例代际（`physicalPressGeneration`）**、**开麦资格令牌（`micEligibilityEpoch`）** 与 **BLE 流代际（`streamGeneration`）** 三层隔离，彻底杜绝 BLE/HID 逆序到达、短按取消后迟到帧复活录音或跨场景误触发。
  - 暂停遥控、安全输入保护态与识别按键模式共享统一全链路阻断逻辑：立即取消未首帧会话、作废暂存开麦令牌并拒收后续 `0x08 MIC_REQUEST`。

### 6.3 解耦多语音工具与热键自动探测

- **工具注册表（`VoiceToolRegistry.swift`）**：内置 **腾讯 Chatterfly**（默认右 Option、防短按 600ms、支持全局热键免切 TIS）、**豆包输入法**（默认右 Option、防短按 1000ms、TIS 自动切换）、**网易叭哥说**（独立常驻应用、默认右 Ctrl、防短按 250ms、免切 TIS）与 **其他输入法 / 自定义工具**（支持微信输入法 / Typeless / Superwhisper / macOS 系统听写与任意组合快捷键）。
- **本机自动探测（`VoiceHotkeyProber.swift`）**：检测各工具真实安装状态并读取本机偏好文件（含 Chatterfly/豆包/叭哥说配置及 `com.apple.symbolichotkeys.plist` ID 164 系统听写），首次安装按「Chatterfly > 豆包 > 叭哥说 > 自定义」推荐默认规则；用户手动录制快捷键后置 `autoProbed = false` 防后续重探测覆盖。
- **热键合成（`VoiceTrigger.swift`）**：支持 `hold` / `tap` / `double` 三种模式；单修饰键发送 `.flagsChanged` + 左右设备位，组合键发送 `keyDown`/`keyUp`；所有 TIS API 调用严格切主队列执行（兼容 macOS 26 主队列断言），并在会话结束后延迟 4s 还原原输入法（带代际防新会话干扰），退出时通过 `shutdown()` 同步释放与还原。

### 6.4 内置 BlackHole 2ch 驱动管理器（`BlackHoleManager.swift`）

- **四态检测**：综合检查 `/Library/Audio/Plug-Ins/HAL/BlackHole2ch.driver`、已装版本语义比对（对比内置清单 `Resources/AudioDrivers/blackhole.json`，当前锁定 `v0.7.1`）与 CoreAudio `BlackHole2ch_UID` 双向流就绪态，判定 `ready` / `updateAvailable` / `needsReload` / `notInstalled`。
- **本地双验签安装与零重启重载**：安装前拒绝符号链接与路径穿越，先校验 SHA-256，再调用 `pkgutil --check-signature` 验证 Apple 分发签名、Apple 公证状态与锚定开发者 Team ID（`Q5C99V536K`）；通过系统授权弹窗提权安装并重启 `coreaudiod`，全程无需重启 Mac。
- **只读上游检查**：提供面向 GitHub Releases API 的只读版本比对（绝不从网络静默下载并执行未审核安装包）。

---

## 7. 系统集成、健康监控与 GUI 生命周期

### 7.1 AI Agent Hooks 与本地事件通道（`Integrations/`）

- `EventListener` 在 `~/Library/Application Support/AgentController/events.sock` 监听 Unix domain socket JSON 行协议（单队列管理、`O_NONBLOCK` + `FD_CLOEXEC`、最大 16 并发连接、10s 空闲超时、64KB 截断）。
- 支持事件：`waiting_approval`、`agent_needs_input`、`agent_done`（受 `settings.agentHooksEnabled` 控制，驱动 `AgentNotifier` 系统通知/提示音与 `SceneMatcher` 的 Claude Code 活跃识别），以及 `show_ui`（第二实例双击 `.app` 时向主实例发唤窗信号，永不被 Hooks 开关阻断）。
- `ClaudeHooks` 提供 `--claude-hooks install|uninstall|status` 与 GUI 开关，幂等向 `~/.claude/settings.json` 注入/卸载 3 条 hook 并将发信脚本落盘到 `App Support/AgentController/agentcontroller-notify.sh`。

### 7.2 健康监控、单实例锁与开机自启（`HealthMonitor.swift`）

- **单实例锁**：`~/Library/Application Support/AgentController/agentcontroller.lock` 使用非阻塞 `flock` + `O_CLOEXEC`（防子进程继承锁），锁文件内记录持有者 PID 与模式（`gui` / `cli`）。在参数解析之后获取，使 `--help`、`--doctor`、`--self-test`、`--list-audio-devices`、`--login-item status`、`--claude-hooks status` 等只读命令可在实例运行时并发执行。
- **周期巡检与一键体检**：运行时每 30s 汇总 BLE 连接、TAP 存活、hidutil 映射四态在位、辅助功能与输入监控权限（按键通道故障时驱动菜单栏红点与修复提示，映射丢失自动触发重装）；`--doctor` 与 GUI 体检面板共用 `HealthMonitor.runRepair`。
- **开机自启**：封装 `SMAppService.mainApp`，打包为 `.app` 后生效。

### 7.3 GUI 形态与窗口管理（`GUIAppDelegate.swift`、`SettingsWindow.swift`、`OnboardingWizard.swift`）

- **菜单栏优先双形态**：`Info-app.plist` 设置 `LSUIElement = true`，默认 `hideDockIcon = true`（`.accessory` 常驻菜单栏且禁用 Cmd+拖走防孤儿进程），用户可在通用页关闭「不在 Dock 栏常驻」切换至 `.regular`。关窗不退出，首次关窗按当前 Dock 策略展示对应提示；进程注册 `SIGTERM` 处理器确保外部停止时同步恢复 `hidutil` 映射与麦克风状态。
- **台前调度防下沉（`MenuBarWindowPinPolicy`）**：点击菜单栏图标时临时将设置窗提升至 `normal + 1`，在点击外部普通窗口/桌面/Dock/台前调度侧栏时即时撤销，避免设置窗被背后的常规应用遮挡。
- **4 页主窗口与引导**：左侧液态玻璃边栏（`NSSplitViewController`）切换「按键映射」（3D SceneKit `.usdz` / 2D 立绘双模遥控器舞台 + 全屏 3D 预览 + 连续识键 + 单键 3 槽检查器）、「场景配置」（16 官方场景分类 + 自定义场景）、「语音」（工具自动探测 + 实时电平表 + 增益 + BlackHole 管理）、「通用」（阈值/安全输入/Hooks/Dock 与菜单栏/开机自启/体检）。首次启动自动弹出三步向导（权限 → BlackHole 与语音工具 → 蓝牙配对），升级后仅核心权限失效时走精简重授权面板（`ReauthSheet`）。

---

## 8. 构建、测试、打包与 CI 门禁

### 8.1 构建与内置自检

- **编译**：运行 `./build.sh`（`RELEASE=1` 开 `-O`），通过 `swiftc` 直接编译全部源码并链接 `ScreenCaptureKit`，用 `-Xlinker -sectcreate __TEXT __info_plist Resources/Info-cli.plist` 嵌入蓝牙权限声明。`Package.swift` 仅用于表达目录布局，**不使用 `swift build`**。
- **测试**：所有测试编进二进制，通过 `.build/AgentController --self-test [suite]` 运行，共 7 个具名套件：`audio`、`config`、`mapping`、`actions`、`hid`、`health`、`ui`；未知套件返回退出码 `2`，失败断言统一输出 `FAIL [<suite>] <file>:<line> <message>`。

### 8.2 固定证书签名、资产门禁与分发

- `./scripts/setup-signing.sh`：一次性生成并导入 10 年期自签代码签名证书 `AgentController Dev`。
- `./scripts/package.sh`：Release 构建 → 组装 `.app`（含 3D/2D 遥控器 25 项资产、BlackHole `.pkg` 与清单、19 项品牌 PNG、许可证）→ 清理旁车文件并跑资产门禁 → 以固定证书 `AgentController Dev` + 固定 `com.agentcontroller.app` 签名并校验 DR 锚定 `certificate leaf`（缺证书硬失败，绝不静默回退 ad-hoc；`--unsigned` 仅限无证书调试）→ `ditto` 产出 `dist/AgentController-<ver>.zip`。
- `./scripts/make-dmg.sh`：校验已签名 `.app` 的 DR 与叶证书后生成含 `/Applications` 软链与 `README.txt` 的 `dist/AgentController-<ver>.dmg`。
- `./scripts/package-lint.sh`：端到端验收签、DR 锚定与叶证书比对、`Info.plist`、全量资产门禁（`check-remote-assets.sh` / `check-audio-assets.sh` / `check-brand-assets.sh`）、ZIP 往返一致性、DMG 挂载验签及二次构建 DR 逐字一致性。
- `./scripts/package-test.sh`：生成 ad-hoc 签名的实机验收包 `dist/AgentController-Test.zip`。

### 8.3 CI 流水线（`.github/workflows/ci.yml`）

全分支触发，3 个 Job 全部固定运行在 `macos-26`：
1. **`test`**：`bash -n scripts/*.sh`、`check-readme-assets.sh`、Debug 构建、`--self-test` 全量 + 单套件过滤 + 未知套件退出码 `2` 校验、Release 构建。
2. **`package-gate`**：在临时钥匙串生成 `AgentController Dev` 证书 → 执行 `package.sh` 与 `package-lint.sh` → 运行多项资产篡改/缺失/旁车/符号链接负例门禁校验 → 执行 `package-test.sh` 并上传 `AgentController-Test` 工件。
3. **`ui-snapshots`**：校验非法 `--snapshot-preset` 返回退出码 `2` → 运行 `--snapshot snapshots --snapshot-preset all`（校验全部 24 张 PNG 与零失败日志）与 `--snapshot snapshots-readme --snapshot-preset readme`（校验全部 11 张 README 暗色截图）并上传工件。
