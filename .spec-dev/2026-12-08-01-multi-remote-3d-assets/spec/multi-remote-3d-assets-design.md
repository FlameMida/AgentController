# 多遥控器硬件适配与真实 Blender 3D/2D 资产管线 设计

## 目标与成功标准

> 原始需求：见总路线图 [.spec-dev/roadmaps/2026-12-07-01-miremote-v2-overhaul.md](../../roadmaps/2026-12-07-01-miremote-v2-overhaul.md) 子项目 #2（及第 28-44 行原始需求与定稿补充）。

将 AgentController 从单一小米蓝牙遥控器 2 Pro（`0x2717:0x32B8`）手绘示意图，升级为覆盖 4 款真实蓝牙遥控器（`RC003-MS`、`RC001-MS`、`G9N9N`、`GY3LE`）及通用 HID 兜底的硬件自动识别、双页（`0x07+0x0C`）按键接管、Google 扩展键端到端路由、ATVV `MIC_EXTEND` 长语音保活，以及原生 SceneKit 真实 `.usdz` 3D 展示（含共面旋转标注、多材质子网格高亮与全屏 3D 预览）+ `Resources/RemoteArtwork/` 2D 静态正交立绘管线。

**成功标准**：
1. 蓝牙接入 4 款目标遥控器或自定义 VID/PID 设备时自动按优先级识别型号并切换 HID 键表、`hidutil` 规则、浮层/鼠标路由与 3D/2D 模型，生产界面无手动切换型号控件、无电池化学类型/充电口文案；蓝牙休眠或断开时保持最近识别型号（首次安装默认 `RC003-MS`），仅已连接未知第三方 VID/PID 时回退通用示意图。
2. `HIDEngine`、`KeyRemapper`、`TapEngine`、`IOHIDOnlyFilter` 与 `EnvironmentCheck` 完整支持 `0x07`（Keyboard）+ `0x0C`（Consumer）双页 64 位接管、多设备枚举、跨设备切换快照无残留清理、`settings.remoteUsageOverrides` 覆盖及 Secure Input 四态路由；Google 遥控器扩展键具备 `v9 -> v10` 平滑默认映射、非基础态 1.5 秒逃生键及浮层/鼠标模式/映射速查等价路由。
3. `ATVVBridge` 旁路读取 BLE DIS 型号特征（`0x180A`/`0x2A24`）辅助识别，并在流进行中支持可配置的每 10 秒 `MIC_EXTEND` 保活（`v1.0+` 静默续期、`v0.4` 防重入回退）及 300 秒（5 分钟）硬安全停麦上限；通用设置页提供 `ATVV 长语音自动保活 (MIC_EXTEND)` 开关。
4. 生产运行时 3D/2D 资产（`Resources/RemoteModels/`、`Resources/RemoteArtwork/`、`tools/blender/`）纳入 Git 与 `scripts/package.sh` / `package-test.sh` / `package-lint.sh` 打包门禁；原生 SceneKit 经 `MDLAsset` 完整保留全部壳体与端盖材质、统一高亮键体多材质子网格（保持丝印层清晰）、在遥控器正面挂载共面 `SCNPlane` 同步旋转标注与背面淡出、提供静态正交 2D 模式（不可拖拽，`hotspots.json` 奇偶多边形精确命中）、`G9N9N` 专属 `侧键` 视角与全屏 3D 交互预览叠层。
5. GitHub Actions `xcode-27` 全量 CI（`test` 含新增确定性自测、`package-gate` 含 25 项资产完整性检验、`ui-snapshots` 含真实 3D/2D/侧键/全屏 3D 预览截图）全部通过，零 Emoji。

## 非目标

- **不重做全窗体宽/窄双形态布局壳（`1160×744` / `800×816` 窄窗双列按键矩阵）、零跳动 4 槽检查器、`GeneralPage` 硬件护照卡与「不在 Dock 栏常驻」开关、菜单栏「当前启用场景」行、非生效场景独立弹窗编辑，或 4 套浮层的视觉与动效重设计** —— 全部归属总路线图子项目 #5；本子项目仅交付可复用的 3D/2D 遥控器舞台组件、全屏 3D 预览叠层、`SidebarHeader` 真实微缩图替换、`GeneralPage` `MIC_EXTEND` 单行开关，以及 Google 扩展键在既有浮层/鼠标模式/映射速查中的功能等价路由。
- **不改动语音输入法解耦、热键自动探测或 BlackHole 内置安装更新** —— 归属子项目 #3。
- **不新增 7 款 AI Agent 与 4 款音乐播放器场景预设及官方品牌 Logo** —— 归属子项目 #4。
- **不可接受的结果**：
  1. 在生产界面暴露手动切换遥控器型号下拉框，或展示 `Type-C 锂电`、`2×AAA`、`干电池` 等电池化学类型/充电口文案。
  2. 将未经实机抓包验证的 `GY3LE` PID 伪造为 `0x18D1:0x9450` 导致与 `G9N9N` 串档，或在多设备匹配中误捕获普通蓝牙/USB 键盘（如 `Magic Keyboard`）。
  3. 跨设备切换或断连退出时遗留旧设备的 `hidutil` 映射或丢失第三方原有 `UserKeyMapping`。
  4. 静态平面模式允许鼠标拖拽旋转，或内嵌 3D 舞台拦截 `MappingPage` 滚动视图的滚轮滚动。
  5. 任何新增或修改的界面文案、日志提示或注释出现 Emoji。

## 关键决策

### 1. 资产入库、忽略边界与打包策略（用户明确决定）

- 仅将生产运行时资产纳入 Git 仓库与 App 打包：
  - `Resources/RemoteModels/`：`rc003.usdz`、`rc001.usdz`、`g9n9n.usdz`、`gy3le.usdz`、`models-manifest.json`（5 个文件，约 15 MB）。
  - `Resources/RemoteArtwork/`：`rc003-xiaomi-2-pro`、`rc001-xiaomi-2`、`g9n9n-chromecast`、`gy3le-google-streamer` 各含 `light@2x.png`、`light@3x.png`、`dark@2x.png`、`dark@3x.png`、`hotspots.json`（20 个文件，约 7.8 MB）。
  - `tools/blender/`：建模与导出脚本（约 108 KB）。
- `.spec-dev/remote-references/` 中既有已追踪的 13 个轻量参考文件（4 套 `dimensions.json`、`orthographic-3view.png/svg` 与 `models-manifest.json`）保持原位不动；在 `.gitignore` 中忽略该目录下的重型未追踪资产（`*.blend`、`*.glb`、`*.usdz`、`photos/`、`*.jpg`、`README.md` 及 `.DS_Store`），保留用户本机文件完好且避免仓库历史膨胀 40 MB。
- `scripts/package.sh` 与 `scripts/package-test.sh` 将 `Resources/RemoteModels` 与 `Resources/RemoteArtwork` 拷入 `$APP/Contents/Resources/` 并清理 `.DS_Store` / `._*`；`scripts/package-lint.sh` 逐一校齐全部 25 个文件。运行态 `RemoteAssetBundle` 按「`Bundle.main.resourceURL` -> 可执行文件上溯 `Resources/` -> 当前工作目录 `Resources/`」顺序解析（同时兼容 `.app` 打包与 `./build.sh` 直跑）。

### 2. 五态遥控器元数据、自动识别优先级与休眠保型号（用户明确决定 + 外部实证核实）

- `RemoteModel: String, CaseIterable, Codable, Sendable` 取代旧 2 态枚举（`.rc2Pro`/`.generic`），精确元数据如下：

| 枚举 | `modelCode` | `displayName` | `shortName` | 键数 | `hasSideVolume` | 资产目录 / `.usdz` | 识别来源 |
|---|---|---|---|---|---|---|---|
| `.rc003` | `RC003-MS` | 小米蓝牙遥控器 2 Pro | 小米遥控器 2 Pro | 13 | `false` | `rc003-xiaomi-2-pro` / `rc003.usdz` | `VID 0x2717, PID 0x32B8`（实机验证）或 DIS `RC003`/`RC003-MS` |
| `.rc001` | `RC001-MS` | 小米蓝牙遥控器 2 | 小米遥控器 2 | 13 | `false` | `rc001-xiaomi-2` / `rc001.usdz` | `VID 0x2717, PID 0x32B9`（Android/LibreELEC 验证）或 DIS `RC001`/`RC001-MS` |
| `.g9n9n` | `G9N9N` | Chromecast Voice Remote | Chromecast 遥控器 | 15 | `true` | `g9n9n-chromecast` / `g9n9n.usdz` | `VID 0x18D1, PID 0x9450` / `0x00E0:0x0110`（社区验证）或 DIS `G9N9N` |
| `.gy3le` | `GY3LE` | Google TV Streamer Remote | TV Streamer 遥控器 | 15 | `false` | `gy3le-google-streamer` / `gy3le.usdz` | BLE DIS `2A24 == "GY3LE"` 或产品名含 `GY3LE`/`Google TV Streamer`（严禁混用 `0x9450`） |
| `.generic` | `Generic` | 通用蓝牙遥控器 | 通用遥控器 | 13 | `false` | 无（回退矢量 `RemoteDiagram`） | 其他已配置的第三方 VID/PID |

- **识别优先级（`RemoteRegistry.identify(vendorID:productID:productName:disModelNumber:)`）**：
  1. 精确内置 `(VID, PID)` 匹配（`0x2717:0x32B8` -> `.rc003`、`0x2717:0x32B9` -> `.rc001`、`0x18D1:0x9450` / `0x00E0:0x0110` -> `.g9n9n`）。
  2. BLE DIS Model Number（`0x180A`/`0x2A24`，去空白大小写不敏感精确匹配 `"RC003"`/`"RC003-MS"`/`"RC001"`/`"RC001-MS"`/`"G9N9N"`/`"GY3LE"`）。
  3. 非普通键盘产品名关键词匹配（包含 `"gy3le"` / `"google tv streamer"` -> `.gy3le`；`"g9n9n"` / `"chromecast remote"` -> `.g9n9n`；`"rc003"` -> `.rc003`；`"rc001"` -> `.rc001`）。
  4. 其余返回 `.generic`。
- **多设备 HID 匹配防误抢（`HIDEngine` 与 `EnvironmentCheck.remoteConnected` 共用）**：
  - 使用 `IOHIDManagerSetDeviceMatchingMultiple`，匹配列表包含：4 组已知精确 `(VID, PID)`、用户 `config.json` 显式配置的 `(remoteVendorID, remoteProductID)`（如有），以及 1 条 Google BLE 候选规则 `{"VendorID": 0x18D1, "Transport": "Bluetooth Low Energy"}`（专供未知 PID 的 `GY3LE` 发现）。
  - 所有接入设备均经纯函数 `RemoteRegistry.acceptsHIDDevice(vendorID:productID:productName:configuredVendorID:configuredProductID:)` 二次门控：命中已知精确 `(VID, PID)` 或用户配置 `(VID, PID)` 直接放行；命中 Google `0x18D1` 未知 PID 时**仅当** `productName` 包含 `"streamer"`/`"gy3le"`/`"chromecast"`/`"google tv remote"` 且不含 `"keyboard"`/`"mouse"`/`"trackpad"` 才放行，杜绝误抢任何普通键盘或外设。
- **休眠/断连保型号与跨设备 `hidutil` 生命周期（用户明确决定 + 代理安全设计）**：
  - 自动识别到 4 款已知型号之一时持久化至 `UserDefaults`（`Prefs.lastDetectedRemoteModel`，首次全新安装默认 `.rc003`）。断连/休眠时 `AppModel.displayRemoteModel` 保持该最近识别型号；仅当**已连接**未知第三方遥控器（解析为 `.generic`）时才显示 `.generic`。
  - **不引入 `clearDetected()` 复位风险**：HID 断连（`onDeviceRemoved`）仅复位按键按压状态与标记离线，**不清除** `RemoteIdentity` 已激活的 `(vendorID, productID, model)`，确保程序退出时 `KeyRemapper.uninstall()` 总能精准还原最后安装设备的第三方映射；仅当检测到**新设备** `(newVID, newPID, newModel)` 与当前已安装设备不同时，在 `hidutilLock` 下先对旧 `(VID, PID)` 执行 `uninstall` 恢复并清空 `savedForeign`，再切换 `RemoteIdentity` / `KeyRemapper.activeModel` / `TapEngine` / `IOHIDOnlyFilter` 并对新设备安装映射。
  - BLE DIS（`ATVVBridge.onModelNumber`）与 HID 身份融合：`AppServices` 缓存 `cachedDISModel`；若 HID 已在位则立即用新 `disModel` 重跑 `RemoteRegistry.identify`（若型号从 `.generic` 升级为 `.gy3le`，即刻切换活跃型号、重装映射并推送 `AppModel`）；若 HID 尚未接入则仅更新 UI 展示型号，等待 HID 接入拿到真实 `(VID, PID)` 后再写 `hidutil`。

### 3. 双页 HID（`0x07` + `0x0C`）精确表、Secure Input 四态与 Google 键位路由（代理工程选择 + 用户默认键位决定）

- `struct HIDUsage: Hashable, Codable, Sendable`：`page: UInt32`, `usage: UInt32`, `var hidutilValue: UInt64 { (UInt64(page) << 32) | UInt64(usage) }`, `static func parse(_ text: String) -> HIDUsage?`（解析 `"0x0C:0x0196"` 格式，非法值返回 `nil`）。
- **各型号完整 `(page, usage)` 与 11 槽中转键表**（严格遵守 CLAUDE.md 三条铁律，只使用已验证无副作用的 11 个中转键 `F13–F20` + `KeypadClear/Divide/Multiply`）：
  - **小米系（`.rc003`、`.rc001`）与 `.generic`**：
    - `relayTable`（11 条，全 `0x07` 页，与子项目 #1 逐字节一致）：`home(0x07:0x4A->F14/107)`、`menu(0x07:0x65->F15/113)`、`tv(0x07:0x35->F16/106)`、`power(0x07:0x66->F17/64)`、`ok(0x07:0x28->F18/79)`、`up(0x07:0x52->F19/80)`、`down(0x07:0x51->F20/90)`、`left(0x07:0x50->F13/105)`、`right(0x07:0x4F->KeypadClear/71)`、`volUp(0x07:0x80->KeypadDivide/75)`、`volDown(0x07:0x81->KeypadMultiply/67)`。
    - `silentUsages`：`voice(0x07:0x3E -> F21/0x07:0x70)`。
    - `iohidDirectKeys`（`.relay` 态）：`[.back]`（`0x07:0xF1`）；`.generic` 的 `usageLookup` 额外兼容标准 `0x0C` 常用键与 `settings.remoteUsageOverrides`。
  - **Google 系（`.g9n9n`、`.gy3le`）—— 方向/OK 双页兼容（同时覆盖原型标注的 `0x07` 与部分固件上报的 `0x0C` 菜单键，多对一映至同一中转键）**：
    - `relayTable`（复用 `F15/113` 给 `.mute`、`F16/106` 给 `.playPause`，因 Google 无 `.menu`/`.tv`）：
      - `.home`：`0x0C:0x0223`（AC Home）与 `0x07:0x4A` -> `F14 (0x07:0x69, keycode 107)`
      - `.mute`：`0x0C:0x00E2`（Mute）-> `F15 (0x07:0x6A, keycode 113)`
      - `.playPause`：`0x0C:0x00CD`（Play/Pause）-> `F16 (0x07:0x6B, keycode 106)`
      - `.power`：`0x0C:0x0030`（Power）与 `0x07:0x66` -> `F17 (0x07:0x6C, keycode 64)`
      - `.ok`：`0x07:0x28` 与 `0x0C:0x0041`（Menu Pick）-> `F18 (0x07:0x6D, keycode 79)`
      - `.up`：`0x07:0x52` 与 `0x0C:0x0042`（Menu Up）-> `F19 (0x07:0x6E, keycode 80)`
      - `.down`：`0x07:0x51` 与 `0x0C:0x0043`（Menu Down）-> `F20 (0x07:0x6F, keycode 90)`
      - `.left`：`0x07:0x50` 与 `0x0C:0x0044`（Menu Left）-> `F13 (0x07:0x68, keycode 105)`
      - `.right`：`0x07:0x4F` 与 `0x0C:0x0045`（Menu Right）-> `KeypadClear (0x07:0x53, keycode 71)`
      - `.volUp`：`0x0C:0x00E9`（Volume+）与 `0x07:0x80` -> `KeypadDivide (0x07:0x54, keycode 75)`
      - `.volDown`：`0x0C:0x00EA`（Volume-）与 `0x07:0x81` -> `KeypadMultiply (0x07:0x55, keycode 67)`
    - `silentUsages`：`.voice`（`0x0C:0x0221` AC Search 与 `0x07:0x3E` F5）-> `0x07:0x70`（`F21` 静默，语音全走 ATVV）。
    - `iohidDirectKeys`（无 macOS 系统副作用，`.relay` 态经 `IOHIDOnlyFilter` 直通引擎）：
      - `.back`：`0x0C:0x0224`（AC Back）与 `0x07:0xF1`
      - `.youtube`：`0x0C:0x0077` 与 `0x0C:0x0196`（AL Internet Browser 兜底）
      - `.netflix`：`0x0C:0x0078` 与 `0x0C:0x0197`
      - `.inputSource`（`G9N9N`）：`0x0C:0x0189` 与 `0x0C:0x009C`
      - `.star`（`GY3LE`）：标准兜底 `0x0C:0x022A`（AC Bookmarks，标注为未抓包默认项，用户可通过 `settings.remoteUsageOverrides["star"]` 零编译覆盖）
  - **动态反查与 Secure Input 四态规则**：
    - `KeyRemapper.keycodeMap(for model: RemoteModel)` 与 `TapEngine.classifyRelayEvent(keycode:userData:suspended:model:)` 按活跃 `RemoteModel` 动态反查中转 keycode（确保 `113`/`106` 在小米译为 `.menu`/`.tv`、在 Google 译为 `.mute`/`.playPause`）。
    - `nativeInSecureInput`：`[.up, .down, .left, .right, .ok, .volUp, .volDown, .mute]`（方向/OK/音量/静音在密码框基础态撤除中转保持内核原生，不影响小米 13 键原有集合）。
    - `IOHIDOnlyFilter.allowedKeys(mode:suspended:model:)`:
      - `suspended == true` 或 `.secureInputPaused`：恒为空集 `[]`。
      - `.relay`：返回 `RemoteRegistry.iohidDirectKeys(for: model)`（小米/通用=`[.back]`；`G9N9N`=`[.back, .youtube, .netflix, .inputSource]`；`GY3LE`=`[.back, .youtube, .netflix, .star]`）。
      - `.secureInputBase`：返回 `Set(model.supportedKeys).subtracting(nativeInSecureInput).subtracting([.voice])`（小米=`[.back, .home, .menu, .tv, .power]`；`G9N9N`=`[.back, .home, .power, .youtube, .netflix, .inputSource]`；`GY3LE`=`[.back, .home, .power, .youtube, .netflix, .star]`，均支持基础态直接触发宏与切入层 2）。
      - `.secureInputCaptured`：返回 `Set(model.supportedKeys).subtracting([.voice])`（捕获态全非语音键经 IOHID 路由）。
- **Google 默认键位、配置迁移与全链路功能等价路由（用户明确决定）**：
  - `MappingConfig.currentVersion` 升至 `10`，在 `Settings` 新增 `remoteUsageOverrides: [String: String]?` 与 `micExtendKeepAlive: Bool?`（均可选，向后兼容旧 JSON）。
  - `v9 -> v10` 迁移仅在 `global` 对应键为空位时补齐：`inputSource` / `star`（`tap=.layerToggle(2)`, `hold=.overlay("app_wheel")`, `layers["1"]=.system("app_expose")`）、`youtube`（`tap=.overlay("window_picker")`, `hold=.overlay("system_menu")`, `layers["1"]=.system("next_app")`）、`netflix`（`tap=.focusInput`, `hold=.system("app_mru_back")`）、`mute`（`tap=.system("mute")`）、`playPause`（`tap=.system("play_pause")`），绝不覆盖用户已有自定义绑定。
  - 端到端闭环路由（不改浮层视觉）：
    - `MappingEngine` 非基础态 1.5s 硬编码逃生键集合扩展为 `[.menu, .youtube]`（按实际触发键复位 `states[key]`）。
    - `OverlayCenter`：窗口选择器扩范围/系统菜单关闭/教程关闭同时接受 `.menu` 与 `.youtube`；App 轮盘确认同时接受 `.ok`、`.tv`、`.inputSource`、`.star`；`HintBarCatalog` 按当前 `RemoteModel.supportedKeys` 过滤展示键位并补齐 6 个扩展键图标。
    - `MouseMode`：右键点击同时接受 `.menu` 与 `.youtube`。
    - `MappingDetailView` 与 `SecureInputTips`：按当前 `RemoteModel.supportedKeys` 动态列键并呈现对应功能键提示。

### 4. ATVV `MIC_EXTEND` 保活与 BLE DIS 读取（遵循 Roadmap #2 与 `DESIGN.md`）

- `ATVVBridge` 旁路发现可选 BLE Device Information Service（`0x180A`）及 Model Number String（`0x2A24`），读出 UTF-8 文本后经 `onModelNumber?(String)` 上报；`0x180A` 缺失或读失败完全不阻断 ATVV 语音握手。
- 纯函数 `ATVVBridge.microphoneExtendCommand(version: UInt16, sessionID: UInt16, codec: UInt8) -> [UInt8]`：`version >= 0x0100` 返回 `[0x0E, UInt8(sessionID & 0xFF)]`；`version < 0x0100` 返回 `[0x0C, 0x00, codec]`。
- 流生命周期（保活定时器与 300 秒安全上限定时器支持注入测试时钟实现 `--self-test` 确定性推进）：
  - `AUDIO_START`（`0x04`）首次进入流时启动 300 秒硬安全上限（无论 `micExtendEnabled` 开关，防止遥控器卡死永不发 `0x00` 耗尽电池），当 `micExtendEnabled == true`（默认）时额外启动每 10 秒重复保活定时器。
  - 若流进行中再次收到 `0x04 AUDIO_START`（如 `v0.4` 保活回响），仅更新 `sessionID` 与帧同步状态，不重发 `delegate?.atvvVoiceStarted()`，也不重置 300 秒硬上限。
  - 达到 300 秒硬上限时写 `MIC_CLOSE`、取消全部定时器、置 `streaming = false` 并触发一次 `delegate?.atvvVoiceStopped()`；收到 `0x00 AUDIO_STOP`、断连或 `stopAndWait()` 时立即取消全部定时器。
- `GeneralPage` 新增单行开关「ATVV 长语音自动保活 (MIC_EXTEND)」写回 `config.settings.micExtendKeepAlive` 并经 `AppServices.applyConfig` 实时生效。

### 5. 原生 SceneKit 3D 舞台、共面旋转标注、2D 静态平面与全屏 3D 预览（已本机实测验证）

- **3D 实模加载（`Remote3DSceneView` / `Remote3DController`）**：
  - 统一经 `MDLAsset(url:)` + `loadTextures()` + `SCNScene(mdlAsset:)` 加载 `.usdz`（本机实测确认 `SCNScene(url:)` 丢失 4 款模型的 `Body`/端盖材质，而 `MDLAsset` 零空材质），仅提取 `Remote` 子树（剔除同级 `Key_softbox`/`Key_face_strip` 等 Blender 灯光与相机节点），按包围盒居中并施加棚拍 PBR 照明。
  - **多材质键体高亮（保持丝印清晰）**：索引严格匹配 `Key_<raw>` 且 `RemoteKey(rawValue: raw) != nil`；`Silk_·_*` / `Print_·_*` 子节点参与点击命中向上追溯至所属 `RemoteKey`，而材质高亮**仅作用于键体几何体本身的所有材质槽**（如小米 `Key_up/down/left/right` 含 `Navigation_·_ring` 与 `Navigation_·_polished_mould_edge` 两个材质槽，全部统一着色系统蓝 `#0066D6` + 柔和自发光；不染色丝印层确保键面符号清晰）。
  - **共面 3D 旋转标注（`SCNPlane` 子节点）**：挂载于遥控器根节点本地坐标正面 `z = frontSurfaceZ + 0.65mm`，按 `2x` Retina 分辨率经 `CoreGraphics` 渲染垂直防重叠（`relaxVertical`）左右标注卡、3 点折线引线与锚点圆，严格遵循 `DESIGN.md` 统一配色原则（仅选中键系统蓝 `#0066D6`，非全局场景覆盖用 6px 暖琥珀点 `#B45309`，所有已映射动作文本用主文字色，未设置用 `#6E6E73`）。点击命中优先检测 `SCNPlane` UV 纹理坐标落入的标注卡矩形，未中卡则透传命中下方 `Key_*`/`Silk_·_*` 3D 网格（遇 `Body` 遮挡即止）。渲染回调按相机本地法线点积平滑淡出（`>= 0.24` 透明度 `1.0`，`<= 0.06` 约 83° 透明度 `0.0`）。
  - **交互分工**：内嵌 `Remote3DSceneView` 仅响应鼠标左键拖拽 3D 旋转与点击选键，**不拦截滚轮缩放事件**（避免抢占 `MappingPage` `ScrollView` 滚动）；全屏预览 `Fullscreen3DPreviewView` 启用 360° 自由拖拽旋转 + 滚轮/捏合缩放。
- **静态正交 2D 模式（`RemoteArtwork2DView`）与 `RemoteStageView`**：
  - `RemoteArtwork2DView` 接收 `model: RemoteModel`, `selected: Binding<RemoteKey>`, `flashing: RemoteKey?`, `emphasized: Set<RemoteKey> = []`, `interactive: Bool = true`：加载 `Resources/RemoteArtwork/<dir>/{light|dark}@{2x|3x}.png` 与 `hotspots.json`，严格静态不可拖拽，采用 `hitPaths` 奇偶多边形进行精确命中测试与系统蓝高亮描绘（含 `G9N9N` 右侧 6° 音量键与小米方向环扇区）；宽态基于 `hotspots.json` 的 `leaderAnchors.left/right` 绘制 13–15 键动态左右折线标注（遵循统一配色原则），窄态（`annotated == false`）仅显示紧凑遥控器底座。
  - `RemoteStageView` 顶部工具栏提供 3 项直白层标签（`日常直按` | `按住 OK+方向` | `TV 专属模式`）与视图切换（`3D` | `静态平面` | 仅 `G9N9N` 显示的 `侧键` 视角按钮）及 `全屏预览` 按钮；连接 `.generic` 设备时自动隐藏 3D/全屏/侧键控件并回退原矢量 `RemoteDiagram`。
  - `Fullscreen3DPreviewView`（全视口深色玻璃叠层 `#161923`）：顶栏含型号名/型号码/尺寸徽标、3 项层标签、4 组视角预设（`立体 3/4`、`正面`、`侧视`、`背面`）、`显示全部标注 / 仅显当前键` 切换与 `退出全屏 (Esc)`；底栏展示当前选中键徽标、名称、HID usage、`Key_<id>` 网格标签及 4 槽摘要胶囊（`日常直按` `tap`、`长按动作` `hold`、`TV 专属模式` `layer(2)`、`按住 OK+方向` `layer(1)`）。
- **与既有 Active Spec 的局部取代及自测更新说明**：
  - 本 spec 局部更新 `.spec-dev/2026-10-29-01-settings-ui-redesign/spec/settings-ui-redesign-design.md` 的 3 条既有需求（`MI RC 2 Pro 专用遥控器示意图`、`按键映射页`、`首次引导三步`）与 `.spec-dev/2026-12-07-02-agentcontroller-v1-core/spec/agentcontroller-v1-core-design.md` 的 3 条既有需求（`Secure Input 混合安全接管`、`单模态互斥/逃生键/电源键`、`打包门禁`）；全窗重设计完成后由子项目 #5 正式整体取代旧 UI spec。
  - 既有手绘 `RC2ProDiagram.swift`（`RC2ProCanvas` / `RC2ProGeometry`）随新 2D/3D 资产管线退役移除；对应旧自测断言（`RemoteModel.selfCheck` 断连回退 `.generic` 与旧名 `"MI RC 2 Pro"`、`RemoteAnnotationLayout` 固定 13 键蓝色覆写、`MappingConfig.currentVersion == 9`、`IOHIDOnlyFilter` 单型号签名）按本 spec 新契约合法升级。
  - 界面约定与原型来源：严格遵循 [DESIGN.md](../../../DESIGN.md) 与定稿原型 [.spec-dev/2026-12-07-02-agentcontroller-v1-core/spec/assets/v1-design-v16/index.html](../../2026-12-07-02-agentcontroller-v1-core/spec/assets/v1-design-v16/index.html)（含 `remote-3d-viewer.js`），100% 原生 SwiftUI + AppKit + SceneKit + ModelIO，零 Emoji；原型顶栏的手动遥控器切换下拉仅作原型评审模拟，生产界面严禁实现。

## ADDED Requirements

### Requirement: 多设备 HID 自动识别、安全过滤与 BLE DIS 型号融合

系统 SHALL 在 HID 设备接入与 BLE DIS Model Number（`0x180A`/`0x2A24`）读回时按「已知精确 VID/PID -> BLE DIS 精确型号 -> 非普通键盘产品名 -> 通用兜底」优先级自动识别 `RC003-MS`、`RC001-MS`、`G9N9N`、`GY3LE` 与 `Generic`，严禁捕获普通蓝牙/USB 键盘，并在跨设备切换时无残留地还原旧设备 `hidutil` 映射后为新设备安装对应规则。

#### Scenario: 四款目标遥控器与普通键盘的识别与安全过滤

- **GIVEN** `RemoteRegistry` 与 `HIDEngine` 匹配规则已初始化，且未配置自定义 VID/PID
- **WHEN** 依次评估 `(0x2717, 0x32B8, "MI RC")`、`(0x2717, 0x32B9, "MI RC")`、`(0x18D1, 0x9450, "Chromecast Remote")`、`(0x18D1, 0x9999, "Google TV Streamer Remote", dis: "GY3LE")` 与普通键盘 `(0x18D1, 0x5044, "Google Magic Keyboard")`
- **THEN** 前四者均通过 `acceptsHIDDevice` 且分别识别为 `.rc003`、`.rc001`、`.g9n9n`、`.gy3le`（不把 `0x18D1:0x9450` 误判为 `.gy3le`）；普通键盘被 `acceptsHIDDevice` 拒绝拦截

#### Scenario: 跨遥控器切换时完整卸载旧设备 hidutil 快照并安装新设备规则

- **GIVEN** 当前活跃设备为 `RC003-MS`（`0x2717:0x32B8`），且 `KeyRemapper` 持有该设备的第三方 `savedForeign` 快照
- **WHEN** 用户改连 `G9N9N`（`0x18D1:0x9450`）触发设备切换，随后退出应用
- **THEN** 切换瞬间系统先将 `0x2717:0x32B8` 恢复为原 `savedForeign` 并清空旧快照，再对 `0x18D1:0x9450` 安装 Google 双页映射表并同步 `TapEngine` 与 `IOHIDOnlyFilter`；休眠断连不清空 `RemoteIdentity`，退出应用时精准卸载 `0x18D1:0x9450` 映射

### Requirement: 蓝牙休眠型号持久化与生产界面零手动切型号/零电池规格红线

系统 SHALL 将最近一次自动识别的已知遥控器型号持久化至 `UserDefaults`（首次安装默认 `.rc003`），在蓝牙休眠或断连期间维持展示该型号且仅在已连接未知第三方 VID/PID 时展示 `.generic`；生产界面 SHALL NOT 提供手动切换遥控器型号控件，亦 SHALL NOT 显示任何电池化学类型或充电口规格文案。

#### Scenario: 休眠断连保留上次型号且仅连接未知设备时回退通用模型

- **GIVEN** 用户曾连接并自动识别 `G9N9N`（已持久化 `lastDetectedRemoteModel = "g9n9n"`）
- **WHEN** `G9N9N` 休眠断连（`connected == false`）；随后又连接一台未知第三方设备 `(0x046D, 0xC52B)`（`connected == true`, `activeModel == .generic`）
- **THEN** 休眠断连期间界面继续展示 `G9N9N` 真实 3D/2D 模型（标记未连接）不跳回通用示意图；接入未知第三方设备并保持连接期间才切换为通用矢量示意图；首次全新安装未连过设备时默认展示 `.rc003`

#### Scenario: 全生产界面不含手动切型号控件与电池化学文案

- **GIVEN** `MappingPage`、`SidebarHeader` 与 `GeneralPage` 渲染全部 4 款内置遥控器型号
- **WHEN** 检查各页面渲染文案与交互控件
- **THEN** 设备标题仅展示型号名、自动识别状态与电量百分比，无任何手动切换遥控器型号的下拉框或按钮，且不含 `Type-C`、`锂电`、`AAA`、`干电池` 文案

### Requirement: 双页 HID（0x07 + 0x0C）接管、自定义 usage 覆盖与 Google 键位等价路由

`HIDEngine`、`KeyRemapper`、`TapEngine`、`OverlayCenter`、`MouseMode`、`MappingDetailView` 与 `SecureInputTips` SHALL 支持 `0x07` 与 `0x0C` 双页解析与 64 位 `hidutil` 映射、动态按活跃型号反查中转 keycode、`settings.remoteUsageOverrides` 覆盖，并使 Google 扩展键在浮层操作、鼠标模式右键与映射速查中与小米 `menu`/`tv` 功能等价。

#### Scenario: Google 遥控器双页中转反查与自定义 usage 覆盖

- **GIVEN** 活跃型号为 `GY3LE` 且 `settings.remoteUsageOverrides` 设为 `["star": "0x0C:0x0196", "bad": "invalid"]`
- **WHEN** `TapEngine.classifyRelayEvent` 分别收到 `F15 (113)` 与 `F16 (106)`，且 `HIDEngine` 收到 `(page: 0x0C, usage: 0x0196, down: true)` 与 `(page: 0x0C, usage: 0x0042, down: true)`
- **THEN** `F15` 与 `F16` 分别反查为 `.mute` 与 `.playPause`（而 `.rc003` 下同 keycode 仍反查为 `.menu` 与 `.tv`）；`0x0C:0x0196` 翻译为 `.star`、`0x0C:0x0042` 翻译为 `.up`，非法覆盖项被安全忽略不破坏其余键表

#### Scenario: Google 扩展键在窗口选择器、App 轮盘与鼠标模式中闭环生效

- **GIVEN** 活跃型号为 `G9N9N`
- **WHEN** 在窗口选择器浮层按下 `.youtube`、在 App 轮盘按下 `.inputSource`、在鼠标模式按下 `.youtube`
- **THEN** 窗口选择器正常切换范围（全局 -> 当前 App -> 关闭），App 轮盘确认切换到选中 App，鼠标模式执行右键点击，`MappingDetailView` 列出全部 15 个键

### Requirement: ATVV MIC_EXTEND 长语音保活、300 秒安全上限与 BLE DIS 读取

`ATVVBridge` SHALL 旁路只读发现 BLE DIS（`0x180A`/`0x2A24`）上报型号名，并在语音流进行中按 `micExtendEnabled`（默认开启）每 10 秒发送对应协议版本的保活命令，且无论保活开关是否启用，均在单次流达到 300 秒时强制发送 `MIC_CLOSE` 并结束会话。

#### Scenario: v1.0 与 v0.4 的 10 秒保活及流内二次 AUDIO_START 防重入

- **GIVEN** `ATVVBridge` 处于语音流中（`sessionID = 0x05`, `micExtendEnabled = true`）
- **WHEN** 在 `protocolVersion = 0x0100` 下推进 10 秒、20 秒；以及在 `protocolVersion = 0x0004` 下推进 10 秒并收到回响 `0x04 AUDIO_START`
- **THEN** `v1.0` 连续两次发送 `[0x0E, 0x05]`；`v0.4` 发送 `[0x0C, 0x00, 0x02]` 且回响 `0x04` 不重复触发 `atvvVoiceStarted()`；收到 `0x00 AUDIO_STOP` 后保活定时器立即停止

#### Scenario: 关闭保活开关与 300 秒硬上限停麦及缺失 DIS 服务容错

- **GIVEN** `ATVVBridge` 连接至不含 `0x180A` 服务的外设且 `micExtendEnabled = false`
- **WHEN** 完成 ATVV 握手进入语音流，推进测试时钟至 10 秒、60 秒与 300 秒（期间遥控器未发 `0x00`）
- **THEN** 缺失 `0x180A` 不影响 `atvvConnected`；10 秒与 60 秒均不发送任何保活命令；到达 300 秒时强制发送 `MIC_CLOSE`、停止定时器并触发一次 `atvvVoiceStopped()`

### Requirement: 原生 SceneKit 3D 实模加载、多材质键体高亮与共面旋转标注

`Remote3DSceneView` SHALL 经 `MDLAsset` 加载 4 款 `.usdz` 资产并仅渲染 `Remote` 子树（零空材质），在命中选键或悬停时仅对目标键体几何体的全部材质槽统一着色高亮（不染色 `Silk_·_*` 丝印层），并在遥控器正面（`z = frontSurfaceZ + 0.65mm`）挂载共面 `SCNPlane` 标注节点随遥控器 3D 旋转缩放同步运动、背面越过约 83° 平滑淡出，且内嵌形态不拦截页面滚轮滚动。

#### Scenario: 四款 USDZ 零丢材质加载与小米方向环双材质统一高亮（丝印清晰）

- **GIVEN** `Resources/RemoteModels/` 下的 4 份 `.usdz` 与 `models-manifest.json`
- **WHEN** 经 `MDLAsset` 逐一加载并选中 `rc003` 与 `rc001` 的 `.up`/`.down`/`.left`/`.right` 按键
- **THEN** 4 款模型的 `Remote` 子树空材质几何体数为 0，排除 `Key_softbox`/`Key_face_strip` 后精确索引全部 56 个 `Key_*` 键（13+13+15+15）；小米方向键全部 2 个材质槽同步染为系统蓝 `#0066D6`，`Silk_·_*` 节点保持原丝印材质不被染蓝，切选他键后键体材质完整还原

#### Scenario: 共面标注锁步旋转、双向点击命中、背面淡出与内嵌滚轮透传

- **GIVEN** 内嵌 `Remote3DSceneView` 加载 `rc003.usdz` 并挂载共面 `SCNPlane`
- **WHEN** 分别计算相机 `0°`（正面）、`35°`（立体 3/4）与 `110°`（背面）时的标注透明度，点击标注卡 UV 区域或 `Key_power`/`Silk_·_power`，以及在舞台上滚动鼠标滚轮
- **THEN** 正面与 3/4 视角标注透明度为 `1.0` 且遵循统一配色原则（仅选中键系统蓝、覆盖键 6px 暖琥珀点、未选中动作主文字色）；点击卡片或 3D 键面/丝印均更新 `selectedKey`；背面 `110°` 时透明度降至 `0.0`；内嵌舞台不吞掉滚轮事件

### Requirement: 静态正交 2D 模式、G9N9N 侧键视角与全屏 3D 交互预览叠层

`RemoteStageView` SHALL 提供 `3D` 与 `静态平面` 视图切换（仅 `G9N9N` 额外显示 `侧键` 视角按钮）及 `全屏预览` 叠层：`静态平面` 使用 `Resources/RemoteArtwork/` 的 `@2x/@3x` 明暗立绘与 `hotspots.json` 奇偶多边形精确命中且严格不可拖拽；`全屏预览` 在深色玻璃叠层中支持 360° 旋转、滚轮/捏合缩放、4 组视角预设、标注过滤开关、4 槽摘要条与 `Esc` 退出。

#### Scenario: 静态平面不可拖拽且 hotspots.json 精确命中与 G9N9N 专属侧键按钮

- **GIVEN** `RemoteStageView` 分别加载 `g9n9n` 与 `rc003`
- **WHEN** 在 `g9n9n` 上检查工具栏按钮、点击 `侧键` 视角，再切换至 `静态平面` 尝试拖拽并点击 `hotspots.json` 中 `volUp` 与 `up` 的 `pressPoint`
- **THEN** `g9n9n` 工具栏显示 `侧键` 按钮并可将 3D 相机切至右侧视角，`rc003`/`rc001`/`gy3le` 隐藏 `侧键` 按钮；`静态平面` 模式下拖拽不产生任何旋转或位移，点击 `pressPoint` 经奇偶多边形精确选中 `.volUp` 与 `.up`

#### Scenario: 全屏 3D 预览支持视角预设、滚轮缩放、标注过滤、4 槽摘要与 Esc 退出

- **GIVEN** 用户点击 `全屏预览` 打开 `Fullscreen3DPreviewView`
- **WHEN** 切换视角至 `背面` 与 `立体 3/4`、滚动滚轮缩放、切换 `仅显当前键`、点击 `.power` 后按 `Esc`
- **THEN** 背面隐藏正面标注、3/4 恢复标注并支持缩放；`仅显当前键` 仅渲染 `.power` 卡片；底部 4 槽摘要条准确显示 `.power` 的 `日常直按`/`长按动作`/`TV 专属模式`/`按住 OK+方向` 绑定；按 `Esc` 关闭叠层并保持主界面 `.power` 选中同步

## MODIFIED Requirements

### Requirement: MI RC 2 Pro 专用遥控器示意图（重设计新增，按型号切换）（改：扩展至 4 款真实 3D/2D 遥控器资产、休眠保型号与新显示名）

> 局部更新 `.spec-dev/2026-10-29-01-settings-ui-redesign/spec/settings-ui-redesign-design.md` 同名需求。

系统 SHALL 用 4 款真实 Blender 导出的 `.usdz` 3D 模型与 `Resources/RemoteArtwork/` 2D 立绘取代原手绘 `RC2ProCanvas`，按自动识别结果及休眠持久化型号展示对应外观与正式型号名，仅在已连接未知第三方设备（`.generic`）时回退通用矢量 `RemoteDiagram`；`SidebarHeader` 设备图标槽同步展示当前型号的真实微缩图（保持固定三行 62px 布局高度）。

#### Scenario: 切换至未知第三方设备自动回退矢量图且零崩溃

- **GIVEN** 活跃型号为 `.generic`（连接未登记 VID/PID 设备）
- **WHEN** 打开映射页与侧栏设备头
- **THEN** 映射舞台隐藏 `3D` / `侧键` / `全屏预览` 按钮并渲染通用矢量 `RemoteDiagram`（13 键点击与编辑正常），无缺失 `.usdz`/PNG 崩溃

### Requirement: 按键映射页（改：视觉与来源标签；结构不变）（改：接入 3D/2D 多键位舞台、3 项直白层标签、统一配色原则与 KeyLearnSheet 多型号立绘）

> 局部更新 `.spec-dev/2026-10-29-01-settings-ui-redesign/spec/settings-ui-redesign-design.md` 同名需求。

`MappingPage` 遥控器面板 SHALL 嵌入 `RemoteStageView`（默认 `3D` 模式，顶部 3 项直白层标签 `日常直按` | `按住 OK+方向` | `TV 专属模式`，支持 13–15 键动态标注、统一配色原则、键盘方向键切键与 0.3 秒实时按键回显 `flashingKey`），`KeyLearnSheet` 同步使用 `RemoteArtwork2DView` 展示当前识别型号的按键定位。

#### Scenario: 3D 与 2D 舞台响应实时按键回显且页内选键零整页闪烁

- **GIVEN** 映射页分别处于 `3D` 模式与 `静态平面` 模式，当前型号为 `.rc003`
- **WHEN** `AppModel.noteButton(ButtonEvent(key: .ok, isDown: true, ...))` 触发 `lastPressedKey = .ok`
- **THEN** 3D 模式下 `Key_ok` 键体立即高亮 0.3 秒，静态平面模式下 `hotspots.json` 的 `ok` 轮廓同步高亮 0.3 秒

### Requirement: 首次引导三步（改：视觉；步骤与文案不变）（改：第 3 步配对图改用真实 2D 立绘并支持强调脉动）

> 局部更新 `.spec-dev/2026-10-29-01-settings-ui-redesign/spec/settings-ui-redesign-design.md` 同名需求。

`OnboardingWizard` 第 3 步配对引导 SHALL 使用非交互式 `RemoteArtwork2DView(interactive: false, emphasized: [.home, .back])` 展示当前默认/识别型号并脉动强调「主页 + 返回」配对键（`.generic` 回退矢量 `RemoteDiagram`）。

#### Scenario: 配对引导以只读模式强调主页与返回键

- **GIVEN** 用户打开首次引导第 3 步且未连接遥控器（默认展示 `.rc003`）
- **WHEN** 点击示意图上任意按键区域
- **THEN** 示意图展示 `rc003-xiaomi-2-pro` 真实立绘并对 `home` 与 `back` 多边形轮廓施加强调高亮，点击不改变编辑页选中键

### Requirement: Secure Input 混合安全接管与层 2 动态全键接管（改：扩展至双页 0x07+0x0C 四态多型号路由）

> 局部更新 `.spec-dev/2026-12-07-02-agentcontroller-v1-core/spec/agentcontroller-v1-core-design.md` 同名需求。

系统 SHALL 按当前活跃 `RemoteModel` 为 `.relay`、`.secureInputBase`、`.secureInputCaptured` 与 `.secureInputPaused` 四态生成对应的 `0x07 + 0x0C` 64 位 `hidutil` 映射与 `IOHIDOnlyFilter` 放行集：在 `.secureInputBase` 下保持方向/OK/音量/静音内核原生、将功能键映 `F21` 并经 IOHID 放行；在 `.secureInputCaptured` 下将全部中转键映 `F21` 并经 IOHID 放行当前型号全部非语音键；在 `.secureInputPaused` 或暂停态下全键静默且 IOHID 放行空集 `[]`。

#### Scenario: G9N9N 在 Secure Input 四态下的双页映射与 IOHID 分流完全正确

- **GIVEN** 活跃型号为 `G9N9N`（`0x18D1:0x9450`）
- **WHEN** 依次评估 `.relay`、`.secureInputBase`、`.secureInputCaptured` 与 `.secureInputPaused` 四态的 `KeyRemapper.pairs(for:model:)` 与 `IOHIDOnlyFilter.allowedKeys(mode:suspended:model:)`
- **THEN** `.relay` 中 `volUp(0xC000000E9)`/`mute(0xC000000E2)` 等走中转键、`voice(0xC00000221)` 走 `F21`、IOHID 放行 `[.back, .youtube, .netflix, .inputSource]`；`.secureInputBase` 撤除方向/OK/音量/静音中转、将 `home`/`power`/`playPause`/`voice` 映 `F21`、IOHID 放行 `[.back, .home, .power, .youtube, .netflix, .inputSource]`；`.secureInputCaptured` 全中转键映 `F21` 且 IOHID 放行全部 14 个非语音键；`.secureInputPaused` 全映 `F21` 且 IOHID 放行 `[]`

### Requirement: 单模态互斥、逃生键门控与电源键默认映射（改：v9 至 v10 Google 扩展键默认补齐与 youtube 逃生键）

> 局部更新 `.spec-dev/2026-12-07-02-agentcontroller-v1-core/spec/agentcontroller-v1-core-design.md` 同名需求。

`MappingConfig.currentVersion` SHALL 升至 `10`，向既有配置无损补齐 Google 扩展键默认绑定（绝不覆盖用户已有自定义），`MappingEngine` 的非基础态 1.5 秒硬编码逃生键 SHALL 同时响应 `.menu` 与 `.youtube`（保留原有仅按压起始处于非基础态时生效的前置门控）。

#### Scenario: v9 至 v10 平滑迁移保留自定义绑定且非基础态长按 youtube 1.5 秒触发逃生

- **GIVEN** 一份 `version == 9` 的配置，其中用户已自定义 `global["inputSource"].tap = .openApp("com.apple.Safari")`，其余 Google 扩展键为空
- **WHEN** 执行 `migrateConfigIfNeeded` 并在 `MappingEngine` 处于层 2（非基础态）时持续按住 `.youtube` 1500ms（及在基础态按住 `.youtube` 1500ms 对照）
- **THEN** 配置升级至 `version == 10`，`inputSource.tap` 保留 Safari 绑定，`star`/`youtube`/`netflix`/`mute`/`playPause` 补齐默认绑定；层 2 下按住 `.youtube` 1500ms 清零锁定层并触发 `onEscapeHatch`，基础态按住 `.youtube` 1500ms 正常触发其 `hold`（`system_menu`）而不触发逃生

### Requirement: GitHub Actions 全分支云端诊断、打包门禁与产物闭环（改：纳入 25 项 3D/2D 资产打包、package-lint 校验与 3D/2D 界面快照）

> 局部更新 `.spec-dev/2026-12-07-02-agentcontroller-v1-core/spec/agentcontroller-v1-core-design.md` 同名需求。

`scripts/package.sh` 与 `scripts/package-test.sh` SHALL 将 `Resources/RemoteModels/`（5 文件）与 `Resources/RemoteArtwork/`（20 文件）完整拷入 `.app/Contents/Resources/` 并清除 `.DS_Store`/`._*`；`scripts/package-lint.sh` SHALL 校齐全部 25 个资产文件，任一缺失时以非零退出码失败；`--snapshot` SHALL 追加截取真实 3D、静态 2D、侧键视角与全屏 3D 预览快照供视觉验收。

#### Scenario: package-lint 校验全部 25 项资产齐全并在缺失资产时硬失败

- **GIVEN** 在 `xcode-27` 上经 `scripts/package.sh` 生成 `dist/AgentController.app`
- **WHEN** 正常执行 `scripts/package-lint.sh`，以及在临时拷贝中删除任意一个 `.usdz` 或 `hotspots.json` 后校验
- **THEN** 资产齐全时 `package-lint.sh` 输出资产检查通过且返回 `0`（同时 zip 往返与 DR 锚定通过）；缺失任一资产文件时明确打印缺失路径并以非零退出码失败
