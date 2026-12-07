# 多遥控器硬件适配与真实 Blender 3D/2D 资产管线 实施计划

> **执行方式**：用 executing-plans skill 逐任务执行；没有该 skill 的环境从任务 1 起按序执行。进度只看本文件的复选框，完成一步勾一步。
>
> **偏差处理**：小偏差（路径笔误、意图明确的遗漏）就地修正并记入执行记录；接口、数据结构等契约级偏差停下问计划作者，不猜着改。
>
> **计划格式**：9.3

**目标**：交付 4 款遥控器（`RC003-MS`、`RC001-MS`、`G9N9N`、`GY3LE`）+ 通用兜底的自动识别与休眠保型号、`0x07+0x0C` 双页接管与 Google 全链路路由、ATVV DIS 读取与 `MIC_EXTEND` 长语音保活、原生 SceneKit 3D（`MDLAsset` 满材质 + 多材质键体高亮 + 共面 `SCNPlane` 同步旋转标注 + 全屏 3D 预览）与 `Resources/RemoteArtwork/` 2D 静态正交资产及 25 项打包门禁。

**Spec**：`.spec-dev/2026-12-08-01-multi-remote-3d-assets/spec/multi-remote-3d-assets-design.md`

**非目标与全局约束**：
- **非目标**：不重做宽/窄双形态窗体壳（`1160×744`/`800×816`）、零跳动检查器、`GeneralPage` 硬件护照与 Dock 开关、菜单栏场景行、独立弹窗编辑或 4 套浮层视觉动效重设计（均归总路线图 #5）；不改语音输入法热键探测/BlackHole 内置安装（#3）；不增 7 Agent + 4 音乐场景预设（#4）。
- **硬约束**：
  - 本地无完整 Xcode：本机快检用 `swiftc -parse Sources/AgentController/*/*.swift` + `bash -n scripts/*.sh` + 零 Emoji 扫描；所有编译、`--self-test`、`package-lint.sh` 与 `--snapshot` 均在 GitHub Actions `xcode-27` 上执行验证。
  - 严格零 Emoji；生产 UI 严禁手动切换遥控器型号与电池化学类型文案；严禁伪造 `GY3LE` PID 撞 `0x18D1:0x9450` 或误抢普通键盘；遵守 `CLAUDE.md` 三条按键接管铁律与固定签名证书 `AgentController Dev` + `com.agentcontroller.app`。
  - `.spec-dev/remote-references/` 中既有 13 个已追踪轻量文件不动，重型 `.blend`/`.glb`/`.usdz`/`photos/` 加入 `.gitignore` 保留本机。
  - 仅在 `Resources/RemoteModels/`、`Resources/RemoteArtwork/`、`tools/blender/` 入库运行时资产（共 25 项打包资产）。

**架构与关键取舍**：详见 spec 关键决策 §1–§5。核心顺序：先在 T01 入库 25 项运行时 3D/2D 资产并打通 `RemoteAssetBundle` + 打包门禁；T02–T05 沿 HID/Config/Mapping/ATVV 依次落地多型号自动识别、双页 `0x07+0x0C` 与 Secure Input 四态、Google `v10` 键位与全链路闭环路由、ATVV DIS 与 `MIC_EXTEND`；T06–T07 构建原生 SceneKit `MDLAsset` 3D 舞台（共面 `SCNPlane` + 全屏 3D 预览）与 `hotspots.json` 2D 静态舞台；T08 接入主界面、退役手绘 `RC2ProDiagram.swift` 并经 `xcode-27` `--snapshot` 视觉自查。`AnnotationLayer` 枚举保持 `layer3` 兼容既有配置调用，但顶部工具栏仅暴露 3 项直白层标签（`stageCases = [.base, .layer1, .layer2]`：`日常直按`、`按住 OK+方向`、`TV 专属模式`）。

**界面定稿**：
- 设计系统：`DESIGN.md`（`@google/design.md lint` 零错误零警告）
- 定稿原型：`.spec-dev/2026-12-07-02-agentcontroller-v1-core/spec/assets/v1-design-v16/index.html`（含同目录 `remote-3d-viewer.js`）
- 还原要点与边界：统一配色原则（系统蓝 `#0066D6` 仅限当前选中键，6px 暖琥珀点 `#B45309` 仅限非全局场景专属覆盖，已映射文本统一主文字色，未设置用 `#6E6E73`）；原型顶栏手动切型号下拉仅作原型模拟，生产界面不实现；界面任务还原自查经 `xcode-27` `--snapshot` 产出 PNG 后用 `read_file` 逐屏核对。

**测试命令**：
- 单个测试：`gh run` 推送分支触发 `xcode-27` CI，或于 `xcode-27` 执行 `.build/AgentController --self-test <suite>`（`<suite>` 为 `audio|config|mapping|actions|hid|health|ui`）
- 快检：`swiftc -parse Sources/AgentController/*/*.swift && bash -n scripts/*.sh`（本地秒级语法与零 Emoji 扫描）
- 受影响范围：本计划修改涉及的全部 `--self-test` 套件（`ui`、`hid`、`config`、`mapping`、`audio`、`actions`）+ `scripts/package-lint.sh`
- 全量：`xcode-27` CI 全量工作流（`test` + `package-gate` + `ui-snapshots`）

**收尾预先决定**：做完再问

## 任务导航

| 任务 | 依赖 | 消费接口 | 产出接口 |
|---|---|---|---|
| T01 3D/2D 资产入库、解析器与 25 项打包门禁 | — | — | `Resources/RemoteModels/*`, `Resources/RemoteArtwork/*`, `RemoteAssetBundle`, `Remote3DManifest`, `RemoteArtworkHotspots`, `package-lint.sh` 25 项校验 |
| T02 五态 `RemoteModel`、安全多设备 `RemoteRegistry` 与休眠保型号 | T01 | `RemoteAssetBundle` | `HIDUsage`, `RemoteModel`（5 态）, `DetectedRemote`, `RemoteRegistry`, `RemoteIdentity` 扩展, `Prefs.lastDetectedRemoteModel`, `EnvironmentCheck.remoteConnected` |
| T03 双页 HID（`0x07+0x0C`）接管、跨设备 `hidutil` 与四态 Secure Input | T02 | `HIDUsage`, `RemoteModel`, `RemoteRegistry`, `RemoteIdentity` | `HIDEngine` 多设备双页解析, `KeyRemapper` 64 位双页与跨设备切换, `TapEngine` 动态反查, `IOHIDOnlyFilter.allowedKeys(mode:suspended:model:)` |
| T04 `MappingConfig v10` Google 默认迁移、`youtube` 逃生键与全链路路由 | T02 | `RemoteModel`, `RemoteRegistry` | `MappingConfig.currentVersion == 10`, `migrateConfigIfNeeded` v10, `MappingEngine` `[.menu,.youtube]` 逃生键, `OverlayCenter`/`MouseMode`/`MappingDetailView`/`SecureInputTips` Google 路由 |
| T05 `ATVVBridge` BLE DIS 读取、`MIC_EXTEND` 10s 保活、300s 上限与通用页开关 | T02 | `RemoteRegistry.identify`, `MappingConfig.Settings.micExtendKeepAlive` | `ATVVBridge.onModelNumber`, `ATVVBridge.microphoneExtendCommand`, 可注时钟 10s/300s 调度器, `AppServices` DIS+HID 融合, `GeneralPage` 保活开关 |
| T06 原生 SceneKit `MDLAsset` 3D 实模引擎、多材质键体高亮与共面 `SCNPlane` 标注 | T01, T02 | `RemoteAssetBundle`, `Remote3DManifest`, `RemoteModel` | `Remote3DCameraPreset`, `CoplanarAnnotationLayout`, `Remote3DController`, `Remote3DSceneView` |
| T07 静态正交 2D 立绘、多视图舞台与全屏 3D 交互预览叠层 | T01, T02, T06 | `RemoteAssetBundle`, `RemoteArtworkHotspots`, `Remote3DSceneView`, `RemoteModel` | `RemoteViewMode`, `RemoteArtwork2DView`, `RemoteStageView`, `Fullscreen3DPreviewView` |
| T08 主界面接入、退役 `RC2ProDiagram` 与 3D/2D/全屏 CI 快照自查 | T03, T04, T05, T07 | `RemoteStageView`, `RemoteArtwork2DView`, `Fullscreen3DPreviewView`, `AppModel.displayRemoteModel` | `MappingPage`/`KeyLearnSheet`/`OnboardingWizard`/`SidebarHeader` 升级, 移除 `RC2ProDiagram.swift`, `SnapshotRunner` 3D/2D/侧键/全屏快照 |

---

### 任务 1：运行时 3D/2D 资产入库、解析器与 25 项打包门禁

**交付与验证**：将 4 份 `.usdz` + `models-manifest.json`（5 文件）入库至 `Resources/RemoteModels/`，追踪 `Resources/RemoteArtwork/`（20 文件）与 `tools/blender/`，`.gitignore` 忽略 `.spec-dev/remote-references/` 重型文件；实现 `RemoteAssetBundle` 与 `Remote3DManifest` / `RemoteArtworkHotspots`（含奇偶多边形命中）；打通 `scripts/package.sh`、`scripts/package-test.sh` 与 `scripts/package-lint.sh` 25 项资产校验。对应 MODIFIED Requirement「GitHub Actions 全分支云端诊断、打包门禁与产物闭环」。

**文件**：
- 创建：`Resources/RemoteModels/{rc003,rc001,g9n9n,gy3le}.usdz`、`Resources/RemoteModels/models-manifest.json`
- 入库：`Resources/RemoteArtwork/**`、`tools/blender/**`
- 创建：`Sources/AgentController/HID/RemoteAssets.swift`
- 修改：`.gitignore`、`scripts/package.sh`、`scripts/package-test.sh`、`scripts/package-lint.sh`、`Sources/AgentController/App/SelfTest.swift`

**接口**：
- 消费：无
- 产出：
  - `enum RemoteAssetBundle`: `static func resourcesRoot() -> URL?`, `static func usdzURL(fileName: String) -> URL?`, `static func manifestURL() -> URL?`, `static func artworkImageURL(directory: String, dark: Bool, scale: Int) -> URL?`, `static func hotspotsURL(directory: String) -> URL?`
  - `struct Remote3DManifest: Codable`（`keys: [String: KeyAnchor3D]`，含 `mesh`, `center`, `anchor`, `size`, `bboxMin`, `bboxMax`）
  - `struct RemoteArtworkHotspots: Codable`（`canvas`, `camera`, `keys: [HotspotKey]`，含 `hitTest(point: CGPoint) -> String?` 奇偶多边形命中）

- [x] **步骤 1：写失败测试**（测试名 = Scenario 名）

  在 `Sources/AgentController/App/SelfTest.swift`（`ui` 套件）新增测试：
  1. `RemoteAssetBundle` 能定位并解析 `models-manifest.json`（4 款共 56 个 `Key_*` 锚点）与全部 4 份 `.usdz` 文件路径；
  2. `RemoteArtworkHotspots` 能解析全部 4 款 `hotspots.json`，对 `g9n9n-chromecast` 的 `volUp` 与 `up` 的 `pressPoint` 执行 `hitTest` 返回 `"volUp"` / `"up"`，画布外点返回 `nil`。
  同时在 `scripts/package-lint.sh` 校验逻辑就绪前，确认本地或 CI 缺失 `Resources/RemoteModels/` 时测试断言失败。

- [x] **步骤 2：确认有效红**

  运行本地 `swiftc -parse Sources/AgentController/*/*.swift`（预备符号壳后推送触发 `xcode-27` CI `--self-test ui`），确认目标断言因缺少资产文件与解析实现而明确输出 `FAIL [ui]`。

- [x] **步骤 3：最小实现**

  1. 复制 `.spec-dev/remote-references/*/*.usdz` 与 `models-manifest.json` 到 `Resources/RemoteModels/`；更新 `.gitignore` 忽略 `.spec-dev/remote-references/` 下的 `*.blend`、`*.glb`、`*.usdz`、`photos/`、`*.jpg`、`README.md` 与 `.DS_Store`（不动既有 13 个追踪文件）。
  2. 实现 `Sources/AgentController/HID/RemoteAssets.swift`（三级资源根目录解析、`Remote3DManifest`、`RemoteArtworkHotspots` 与精确奇偶射线法多边形命中）。
  3. 更新 `scripts/package.sh` 与 `scripts/package-test.sh` 拷贝 `Resources/RemoteModels` 与 `Resources/RemoteArtwork` 至 `$APP/Contents/Resources/` 并清理 `.DS_Store`/`._*`；更新 `scripts/package-lint.sh` 逐项验证全部 25 个资产文件且在缺失任一文件时非零退出（并在 CI 中执行缺文件负例自检）。

- [x] **步骤 4：确认绿并跑快检**

  运行本地快检 `swiftc -parse Sources/AgentController/*/*.swift && bash -n scripts/*.sh`，推送分支确认 `xcode-27` CI `--self-test ui` 与 `package-gate` 全绿。

- [x] **步骤 5：提交**

  `git commit -m "feat(T01): bundle 3D/2D remote assets, manifest/hotspots parser, and 25-asset package-lint gate"`

红转绿记录：T01 3D/2D 资产与 hotspots 多边形命中 | `xcode-27` Run `47864133086` (`ee645e9`) 4 条 `FAIL [ui]`（`found=0`/`models=0`/`16 PNG`/`volHit=nil`） | `98a181a` (`xcode-27` Run `47865456823` 全绿：test + package-gate + ui-snapshots)

---

### 任务 2：五态 `RemoteModel`、安全多设备 `RemoteRegistry` 与休眠型号持久化

**交付与验证**：将原 2 态 `RemoteModel` 升级为 5 态并迁至 `HID/RemoteRegistry.swift`，实现 `HIDUsage`、`RemoteRegistry` 识别优先级与 `acceptsHIDDevice` 安全门控（拒绝普通键盘）、`RemoteIdentity` 活跃型号追踪、`MappingConfig.Settings` 新可选字段（`remoteUsageOverrides` / `micExtendKeepAlive`）、`Prefs.lastDetectedRemoteModel` 休眠保型号与 `EnvironmentCheck.remoteConnected` 多设备检测。对应 ADDED Requirements 1–2 的识别与持久化 Scenario。

**文件**：
- 创建：`Sources/AgentController/HID/RemoteRegistry.swift`
- 删除：`Sources/AgentController/UI/RemoteModel.swift`（避免同名重复定义，统一收口到 `HID/RemoteRegistry.swift`）
- 修改：`Sources/AgentController/App/Contracts.swift`、`Sources/AgentController/App/EnvironmentCheck.swift`、`Sources/AgentController/UI/AppModel.swift`、`Sources/AgentController/App/SelfTest.swift`

**接口**：
- 消费：`RemoteAssetBundle`（T01）
- 产出：
  - `struct HIDUsage: Hashable, Codable, Sendable`（`page: UInt32`, `usage: UInt32`, `hidutilValue: UInt64`, `static func parse(_:) -> HIDUsage?`）
  - `enum RemoteModel: String, CaseIterable, Codable, Sendable`（`.rc003`, `.rc001`, `.g9n9n`, `.gy3le`, `.generic`；`modelCode`, `displayName`, `shortName`, `supportedKeys`, `hasSideVolume`, `artworkDirectory`, `usdzFileName`, `manifestKey`, `escapeHatchKeys`）
  - `struct DetectedRemote: Equatable, Sendable`（`model`, `vendorID`, `productID`, `productName`）
  - `enum RemoteRegistry`（`identify`, `identifyFromDIS`, `acceptsHIDDevice`, `hidMatchingCriteria`, `relayTable(for:)`, `silentUsages(for:)`, `iohidDirectKeys(for:)`, `usageLookup(for:overrides:)`）
  - `AppModel.displayRemoteModel`、`AppModel.noteDetectedModel(_:)`、`Prefs.lastDetectedRemoteModel`

- [x] **步骤 1：写失败测试**（测试名 = Scenario 名）

  在 `SelfTest.swift`（`hid` 与 `ui` / `config` 套件）新增与升级测试：
  1. 「四款目标遥控器与普通键盘的识别与安全过滤」：验证 `(0x2717,0x32B8)`->`.rc003`、`(0x2717,0x32B9)`->`.rc001`、`(0x18D1,0x9450)`->`.g9n9n`、`(0x18D1,0x9999,"Google TV Streamer Remote",dis:"GY3LE")`->`.gy3le`（且 `0x18D1:0x9450` 不判为 `.gy3le`），普通键盘 `(0x18D1,0x5044,"Google Magic Keyboard")` 被 `acceptsHIDDevice` 拒绝。
  2. 「休眠断连保留上次型号且仅连接未知设备时回退通用模型」：验证全新安装默认 `.rc003`，识别 `.g9n9n` 后断连仍返回 `.g9n9n`，仅在 `connected == true && activeModel == .generic` 时返回 `.generic`。
  3. `HIDUsage.parse("0x0C:0x0196")` 成功与非法格式返回 `nil`；`MappingConfig.Settings` 编解码往返保留 `remoteUsageOverrides` 与 `micExtendKeepAlive`（旧 JSON 缺失两字段时解码成功且默认值正确）；5 态模型元数据不含电池化学词（`Type-C`/`锂电`/`AAA`/`干电池`）。

- [x] **步骤 2：确认有效红**

  运行快检并推送触发 `xcode-27` CI `--self-test hid` / `--self-test ui`，确认新契约断言失败。

- [x] **步骤 3：最小实现**

  1. 创建 `Sources/AgentController/HID/RemoteRegistry.swift`，完整写入 spec §2–§3 的 5 态元数据表、完整 `(page, usage)` 双页表、识别函数与 `acceptsHIDDevice` 门控；移除旧 `Sources/AgentController/UI/RemoteModel.swift`（临时适配 `RemoteDiagram.swift` / `RemoteAnnotations.swift` / `RC2ProDiagram.swift` 中的 `.rc2Pro` 引用为 `.rc003` 保持编译通过）。
  2. 扩展 `Contracts.swift` 的 `RemoteIdentity`（保留旧 API，增加 `activeModel` 与 `activateDetected`，不设 `clearDetected`）与 `MappingConfig.Settings`（`remoteUsageOverrides`、`micExtendKeepAlive`）。
  3. 更新 `EnvironmentCheck.remoteConnected` 使用 `IOHIDManagerSetDeviceMatchingMultiple` + `RemoteRegistry.acceptsHIDDevice`。
  4. 更新 `AppModel.swift` 新增 `Prefs.lastDetectedRemoteModel`、`activeRemoteModel`、`displayRemoteModel` 与 `noteDetectedRemote(_:)`。

- [x] **步骤 4：确认绿并跑快检**

  本地跑快检，推送确认 `xcode-27` CI `--self-test hid`、`--self-test config`、`--self-test ui` 全绿。

- [x] **步骤 5：提交**

  `git commit -m "feat(T02): add 5-model RemoteRegistry, safe multi-device matching, and sleep model persistence"`

红转绿记录：T02 五态 RemoteRegistry 与休眠持久化 | `xcode-27` Run `47869718771` (`6a0a65e`) 11 条 `FAIL`（3 `hid` + 8 `ui`） | `5d717be` (`xcode-27` Run `47870932706` test + ui-snapshots + package-gate 全绿)

---

### 任务 3：双页 HID（`0x07 + 0x0C`）接管、跨设备 `hidutil` 切换与四态 Secure Input 多型号分流

**交付与验证**：将 `HIDEngine` 升级为多设备匹配与 `0x07+0x0C` 双页解析（含 `remoteUsageOverrides`），`KeyRemapper` 升级为 64 位双页映射与跨设备切换时无残留卸载旧 `savedForeign`，`TapEngine` 按活跃型号动态反查 `F15/F16`，`IOHIDOnlyFilter` 按 `(mode, suspended, model)` 动态分流；同步接线 `AppServices`。对应 ADDED Requirement 1 Scenario 2、ADDED Requirement 3 Scenario 1 与 MODIFIED Requirement「Secure Input 混合安全接管与层 2 动态全键接管」。

**文件**：
- 修改：`Sources/AgentController/HID/HIDEngine.swift`、`Sources/AgentController/HID/KeyRemapper.swift`、`Sources/AgentController/App/AppServices.swift`、`Sources/AgentController/App/SelfTest.swift`

**接口**：
- 消费：`HIDUsage`, `RemoteModel`, `DetectedRemote`, `RemoteRegistry`, `RemoteIdentity`（T02）
- 产出：
  - `HIDEngine.onDeviceDetected: ((DetectedRemote) -> Void)?`、`HIDEngine.translate(usagePage:usage:model:overrides:) -> RemoteKey?`
  - `KeyRemapper.pairs(for:model:) -> [(src: UInt64, dst: UInt64)]`、`KeyRemapper.keycodeMap(for:) -> [Int64: RemoteKey]`、`KeyRemapper.switchDevice(vendorID:productID:model:runner:) -> Bool`
  - `TapEngine.classifyRelayEvent(keycode:userData:suspended:model:)`、`TapEngine.setActiveModel(_:)`
  - `IOHIDOnlyFilter.allowedKeys(mode:suspended:model:) -> Set<RemoteKey>`

- [x] **步骤 1：写失败测试**（测试名 = Scenario 名）

  在 `SelfTest.swift`（`hid` 套件）新增测试：
  1. 「G9N9N 在 Secure Input 四态下的双页映射与 IOHID 分流完全正确」：校验 `.relay`/`.secureInputBase`/`.secureInputCaptured`/`.secureInputPaused` 的 64 位 `pairs` 与 `IOHIDOnlyFilter.allowedKeys`。
  2. 「Google 遥控器双页中转反查与自定义 usage 覆盖」：`TapEngine.classifyRelayEvent` 在 `.gy3le` 下 `113 -> .mute`, `106 -> .playPause`，在 `.rc003` 下 `113 -> .menu`, `106 -> .tv`；`HIDEngine.translate` 在 `overrides: ["star": "0x0C:0x0196", "bad": "invalid"]` 下精确翻译 `0x0C:0x0196 -> .star` 与 `0x0C:0x0042 -> .up` 并忽略非法覆盖。
  3. 「跨遥控器切换时完整卸载旧设备 hidutil 快照并安装新设备规则」：通过可注入 `hidutil` 执行器验证从 `0x2717:0x32B8`（持有 `savedForeign`）切至 `0x18D1:0x9450` 时先对旧设备写回 `savedForeign` 并清快照，再对新设备读取快照并写 Google 64 位表；模拟休眠断连后退出仍精准卸载 `0x18D1:0x9450`。

- [x] **步骤 2：确认有效红**

  推送触发 `xcode-27` CI `--self-test hid`，确认目标断言明确失败。

- [x] **步骤 3：最小实现**

  1. `HIDEngine.swift`：改用 `IOHIDManagerSetDeviceMatchingMultiple`，在 `handleDeviceMatched` 读取 VID/PID/ProductName 并过 `RemoteRegistry.acceptsHIDDevice`，在 `handleInputValue` 同时受理 `0x07` 与 `0x0C` 并走 `translate(usagePage:usage:model:overrides:)`。
  2. `KeyRemapper.swift`：全部映射对升级为 64 位 `UInt64`；`nativeInSecureInput` 增加 `.mute`；`pairs(for:model:)`、`mappingSatisfied(_:mode:model:)`、`keycodeMap(for:)` 支持五态型号；引入内部可注入 `hidutilRunner`（生产默认 `/usr/bin/hidutil`）与 `installedMatching` 追踪，实现跨设备切换先卸载旧设备快照再装新设备映射。
  3. `TapEngine` 与 `IOHIDOnlyFilter`：`PressState` 增加 `model: RemoteModel`、`applyModeTransition` 同步推 `(mode, suspended, model)` 给 `IOHIDOnlyFilter.updateRouting`。
  4. `AppServices.swift`：接入 `hid.onDeviceDetected`、`applyConfig` 热更新 `remoteUsageOverrides`。

- [x] **步骤 4：确认绿并跑快检**

  本地快检，推送确认 `xcode-27` CI `--self-test hid` 全绿（含既有小米回归零失败）。

- [x] **步骤 5：提交**

  `git commit -m "feat(T03): support dual-page 0x07+0x0C HID remapping, cross-device switch cleanup, and multi-model Secure Input"`

红转绿记录：T03 双页 HID 与跨设备切换分流 | `xcode-27` Run `47873801061` (`2ee8487`) 3 条 `FAIL [hid]`（同时顺带根治 `SelfTest` `T07` 并发压测竞态） | `23e954b` (`xcode-27` Run `47874866865` `test` 全绿)

---

### 任务 4：`MappingConfig v10` Google 默认键位迁移、`youtube` 逃生键与全链路功能等价路由

**交付与验证**：将 `MappingConfig.currentVersion` 升至 `10`，实现无损 `v9 -> v10` 迁移与 `defaultConfig()` 补齐 Google 扩展键默认绑定；扩展 `MappingEngine` 非基础态 1.5s 硬编码逃生键至 `[.menu, .youtube]`；为 `OverlayCenter`、`MouseMode`、`MappingDetailView` 与 `SecureInputTips` 补齐 Google 扩展键的功能等价路由与动态键列。对应 MODIFIED Requirement「单模态互斥、逃生键门控与电源键默认映射」与 ADDED Requirement 3 Scenario 2。

**文件**：
- 修改：`Sources/AgentController/App/Contracts.swift`、`Sources/AgentController/App/AppServices.swift`、`Sources/AgentController/Mapping/MappingEngine.swift`、`Sources/AgentController/Actions/MouseMode.swift`、`Sources/AgentController/UI/OverlayCenter.swift`、`Sources/AgentController/UI/MappingDetailView.swift`、`Sources/AgentController/UI/SecureInputTips.swift`、`Sources/AgentController/App/SelfTest.swift`

**接口**：
- 消费：`RemoteModel.supportedKeys`, `RemoteModel.escapeHatchKeys`（T02）
- 产出：
  - `MappingConfig.currentVersion == 10`
  - `MappingEngine.escapeHatchKeys: Set<RemoteKey> = [.menu, .youtube]`
  - `OverlayCenter` / `MouseMode` / `MappingDetailView` / `SecureInputTips` 多型号键位路由与动态键表

- [x] **步骤 1：写失败测试**（测试名 = Scenario 名）

  在 `SelfTest.swift`（`config`、`mapping`、`actions`、`ui` 套件）新增测试：
  1. 「v9 至 v10 平滑迁移保留自定义绑定且非基础态长按 youtube 1.5 秒触发逃生」：`v9` 配置自定义 `inputSource.tap = .openApp("com.apple.Safari")` 迁移至 `v10` 保留自定义并补齐 `star`/`youtube`/`netflix`/`mute`/`playPause`；`MappingEngine` 层 2 按住 `.youtube` 1500ms 触发 `onEscapeHatch`，层 0 按住 `.youtube` 1500ms 正常触发 `hold = .overlay("system_menu")` 不触发逃生。
  2. 「Google 扩展键在窗口选择器、App 轮盘与鼠标模式中闭环生效」：`OverlayCenter` 窗口选择器收到 `.youtube` 切范围、App 轮盘收到 `.inputSource`/`.star` 确认切换、`MouseMode` 收到 `.youtube` 判为右键、`MappingDetailView` / `HintBarCatalog` 对 `.g9n9n` 列出 15 键且含扩展键图标。

- [x] **步骤 2：确认有效红**

  推送触发 `xcode-27` CI `--self-test config` / `mapping` / `actions` / `ui`，确认断言失败。

- [x] **步骤 3：最小实现**

  1. `Contracts.swift` `currentVersion = 10`；`AppServices.swift` 在 `defaultConfig()` 与 `migrateConfigIfNeeded` 补齐 `v9 -> v10` 仅填空位分支。
  2. `MappingEngine.swift` 将逃生键判定改为 `Self.escapeHatchKeys.contains(event.key)` 并在触发时复位对应 `states[key]`。
  3. `OverlayCenter.swift`（窗口选择器/系统菜单/教程接受 `.youtube`，App 轮盘确认接受 `.inputSource`/`.star`，`HintBarCatalog` 按 `RemoteModel` 过滤并补齐 6 个 SF Symbol 图标）、`MouseMode.swift`（右键 `case .menu, .youtube:`）、`MappingDetailView.swift` & `SecureInputTips.swift`（使用活跃 `RemoteModel.supportedKeys`）。

- [x] **步骤 4：确认绿并跑快检**

  本地快检，推送确认 `xcode-27` CI `--self-test config` / `mapping` / `actions` / `ui` 全绿。

- [x] **步骤 5：提交**

  `git commit -m "feat(T04): migrate config v10 Google remote defaults, youtube escape hatch, and overlay/mouse routing"`

红转绿记录：T04 v10 迁移与 Google 全链路路由 | `xcode-27` Run `47876213002` (`fc4ede6`) 4 条 `FAIL`（`config`/`mapping`/`actions`/`ui` 各 1） | `5693e9d` (`xcode-27` Run `47877012195` `test` 全绿)

---

### 任务 5：`ATVVBridge` BLE DIS 型号读取、`MIC_EXTEND` 10 秒保活、300 秒上限与通用页开关

**交付与验证**：在 `ATVVBridge` 中旁路发现可选 BLE DIS（`0x180A`/`0x2A24`）上报型号字符串，实现可注时钟的每 10 秒 `MIC_EXTEND`（`v1.0+` `[0x0E, sessionID]`、`v0.4` `[0x0C, 0x00, codec]` 且二次 `0x04` 防重入）与 300 秒无条件硬上限自动 `MIC_CLOSE`；在 `AppServices` 完成 DIS+HID 融合与 `applyConfig` 热更新，在 `GeneralPage` 新增单行开关。对应 ADDED Requirement 4 与 `GeneralPage` 保活开关。

**文件**：
- 修改：`Sources/AgentController/Bluetooth/ATVVBridge.swift`、`Sources/AgentController/App/AppServices.swift`、`Sources/AgentController/UI/GeneralPage.swift`、`Sources/AgentController/UI/GUIAppDelegate.swift`、`Sources/AgentController/App/SelfTest.swift`

**接口**：
- 消费：`RemoteRegistry.identify`, `MappingConfig.Settings.micExtendKeepAlive`（T02）
- 产出：
  - `ATVVBridge.micExtendEnabled: Bool`、`ATVVBridge.onModelNumber: ((String) -> Void)?`
  - `ATVVBridge.microphoneExtendCommand(version: UInt16, sessionID: UInt16, codec: UInt8) -> [UInt8]`
  - `ATVVBridge.KeepAliveController`（纯调度逻辑，支持 `ManualClock` 确定性测试）

- [x] **步骤 1：写失败测试**（测试名 = Scenario 名）

  在 `SelfTest.swift`（`audio` 与 `config` 套件）新增测试：
  1. 「v1.0 与 v0.4 的 10 秒保活及流内二次 AUDIO_START 防重入」：推进 `ManualClock` 10s/20s 验证 `v1.0` 发 `[0x0E, 0x05]`、`v0.4` 发 `[0x0C, 0x00, 0x02]` 且二次 `0x04` 不重发 `atvvVoiceStarted()`，收到 `0x00` 立即停表。
  2. 「关闭保活开关与 300 秒硬上限停麦及缺失 DIS 服务容错」：`micExtendEnabled == false` 在 10s/60s 零发送、300s 触发 `MIC_CLOSE` + 一次 `atvvVoiceStopped()`；`parseDISModelNumber` 正确裁剪空白并拒绝空包；`AppServices.applyConfig` 实时更新 `bridge.micExtendEnabled` 与 DIS+HID 融合从 `.generic` 升级至 `.gy3le`。

- [x] **步骤 2：确认有效红**

  推送触发 `xcode-27` CI `--self-test audio`，确认目标断言失败。

- [x] **步骤 3：最小实现**

  1. `ATVVBridge.swift`：发现服务追加 `0x180A`（可选，缺失绝不断连），读取 `0x2A24` UTF-8 回调 `onModelNumber`；新增 `microphoneExtendCommand` 与基于时钟抽象的 10s 保活 + 300s 安全上限定时器，流内重复 `0x04` 仅刷新 `sessionID`/累加器不重复通知 `atvvVoiceStarted()`。
  2. `AppServices.swift` & `GUIAppDelegate.swift`：缓存 `cachedDISModel` 与 HID 设备融合识别并推给 `AppModel`；`init` 与 `applyConfig` 同步 `bridge.micExtendEnabled = config.settings.micExtendKeepAlive ?? true`。
  3. `GeneralPage.swift`：在既有分组中新增「ATVV 长语音自动保活 (MIC_EXTEND)」开关（零 Emoji）。

- [x] **步骤 4：确认绿并跑快检**

  本地快检，推送确认 `xcode-27` CI `--self-test audio` / `config` 全绿。

- [x] **步骤 5：提交**

  `git commit -m "feat(T05): add BLE DIS model probe, ATVV MIC_EXTEND keep-alive with 300s cap, and General toggle"`

红转绿记录：T05 BLE DIS 与 ATVV MIC_EXTEND 保活 | `xcode-27` Run `47878502804` (`1099d7d`) 2 条 `FAIL [audio]` | `b3cef83` (`xcode-27` Run `47879276753` `test` 全绿)

---

### 任务 6：原生 SceneKit 3D 实模引擎（`MDLAsset` 满材质 + 多材质键体高亮 + 共面 `SCNPlane` 同步旋转标注）

**交付与验证**：实现原生 SceneKit 3D 引擎（`Remote3DController` / `Remote3DSceneView` / `CoplanarAnnotationRenderer`）：经 `MDLAsset` 满材质加载 4 款 `.usdz` 并仅提取 `Remote` 子树；实现 `Key_*` 键体全部材质槽高亮（小米方向环双材质全亮、丝印层 `Silk_·_*` 参与点击但不染蓝）；实现挂在遥控器正面 `z = frontSurfaceZ + 0.65mm` 的共面 `SCNPlane` 同步旋转标注（遵循 `DESIGN.md` 统一配色原则、UV 卡片命中 + 83° 背面淡出 + 内嵌不拦截滚轮）。对应 ADDED Requirement 5。

**界面还原**：
- 定稿屏与状态：`.spec-dev/2026-12-07-02-agentcontroller-v1-core/spec/assets/v1-design-v16/index.html`（宽态 3D 舞台 + `remote-3d-viewer.js` 同平面标注参数与配色令牌）
- 还原要点：仅当前选中键使用系统蓝 `#0066D6`；非全局场景专属覆盖用 6px 暖琥珀点 `#B45309`；已映射动作文案统一主文字色（浅 `#1D1D1F` / 深 `#F8FAFC`）；未设置用 `#6E6E73`；正面视角法线点积 `>= 0.24` 透明度 `1.0`、`<= 0.06` 透明度 `0.0`。

**文件**：
- 创建：`Sources/AgentController/UI/Remote3DSceneView.swift`
- 修改：`Sources/AgentController/App/SelfTest.swift`

**接口**：
- 消费：`RemoteAssetBundle`, `Remote3DManifest`（T01）；`RemoteModel`（T02）
- 产出：
  - `enum Remote3DCameraPreset: String, CaseIterable`（`.threeQuarter`, `.front`, `.side`, `.back`）
  - `struct CoplanarCalloutItem`、`enum CoplanarAnnotationLayout`（`relaxVertical`, `backfaceOpacity(frontDot:)`, `hitTestCard(uv:cards:)`）
  - `final class Remote3DController`（`load(model:)`, `setSelectedKey(_:flashing:hovered:)`, `updateAnnotations(items:selected:dark:showAll:)`, `setCameraPreset(_:animated:)`, `geometryAudit() -> (keyCount: Int, zeroMaterialCount: Int)`）
  - `struct Remote3DSceneView: NSViewRepresentable`（`enableZoom: Bool`, `coplanarAnnotations: Bool`, `darkSheet: Bool`, `showAllAnnotations: Bool`）

- [x] **步骤 1：写失败测试**（测试名 = Scenario 名）

  在 `SelfTest.swift`（`ui` 套件）新增测试：
  1. 「四款 USDZ 零丢材质加载与小米方向环双材质统一高亮（丝印清晰）」：对 `.rc003`/`.rc001`/`.g9n9n`/`.gy3le` 逐一经 `Remote3DController.load` 校验 `zeroMaterialCount == 0`、`keyCount` 精确为 `13/13/15/15`（共 56 键，不含 `Key_softbox`/`Key_face_strip`）；选中 `.rc003` 与 `.rc001` 的 `.up`/`.down`/`.left`/`.right` 后校验全部 2 个键体材质槽均已着色高亮、切选 `.ok` 后原材质还原，且 `Silk_·_back` 材质未变动。
  2. 「共面标注锁步旋转、双向点击命中、背面淡出与内嵌滚轮透传」：校验 `backfaceOpacity` 在 `0°`（`dot = 1.0`）与 `35°`（`dot = 0.819`）为 `1.0`、在 `110°`（`dot = -0.342`）为 `0.0`；校验 `relaxVertical` 卡片无重叠且 `hitTestCard(uv:)` 精确命中对应 `RemoteKey`；校验内嵌 `enableZoom == false` 视图配置不吞滚轮。

- [x] **步骤 2：确认有效红**

  推送触发 `xcode-27` CI `--self-test ui`，确认断言失败。

- [x] **步骤 3：最小实现**

  创建 `Sources/AgentController/UI/Remote3DSceneView.swift`：完整实现 `MDLAsset` 加载、`Remote` 子树居中与棚拍灯光、`Key_*` 多材质快照/高亮（保护 `Silk_·_*`）、`SCNPlane` 2x Retina CoreGraphics 共面标注贴图 + UV 卡片命中 + `SCNView` 子类（内嵌模式将 `scrollWheel(with:)` 转发给 `nextResponder`、全屏模式处理滚轮/捏合缩放）与平滑球面相机插值。

- [x] **步骤 4：确认绿并跑快检**

  本地快检，推送确认 `xcode-27` CI `--self-test ui` 全绿。

- [x] **步骤 5：还原自查**（合并到 T08 真实窗口 `--snapshot` 一起执行并记录，因本任务产出独立组件尚未挂载到主窗口；在 T06 先用 `--self-test` 验证 4 款 `.usdz` 材质与 56 键完整性。）

- [x] **步骤 6：提交**

  `git commit -m "feat(T06): implement native SceneKit MDLAsset 3D stage with multi-material highlight and coplanar annotations"`

红转绿记录：T06 原生 SceneKit 3D 与共面标注 | `xcode-27` Run `47880633503` (`df3f8dd`) 2 条 `FAIL [ui]` | `94c287d` (`xcode-27` Run `47882127018` `test` 全绿：56 键零丢材质 + 双材质高亮还原 + 丝印保护 + 共面淡出/命中)

---

### 任务 7：静态正交 2D 立绘、多视图舞台与全屏 3D 交互预览叠层

**交付与验证**：实现 `RemoteArtwork2DView`（严格不可拖拽、`@2x/@3x` 明暗 PNG + `hotspots.json` 奇偶多边形命中与高亮、`emphasized` 脉动支持、宽态 13–15 键 `leaderAnchors` 标注与统一配色原则）、`RemoteStageView`（3 项直白层标签 `日常直按`/`按住 OK+方向`/`TV 专属模式`、`3D`/`静态平面`/`G9N9N 侧键` 切换与 `全屏预览` 入口，`.generic` 回退矢量 `RemoteDiagram`）以及 `Fullscreen3DPreviewView`（深色玻璃全视口叠层、4 相机预设、标注过滤开关、底栏 4 槽摘要条与 `Esc` 退出）。对应 ADDED Requirement 6。

**界面还原**：
- 定稿屏与状态：`v1-design-v16/index.html` 静态平面模式、G9N9N 侧键视角、全屏 3D 预览叠层（`renderFullscreen3DOverlay`）。
- 还原要点：静态平面严格零拖拽；仅 `G9N9N` 展示 `侧键` 按钮；全屏顶栏 4 视角（`立体 3/4`/`正面`/`侧视`/`背面`）+ `显示全部标注`/`仅显当前键` + `退出全屏 (Esc)`；全屏底栏 4 槽固定为 `日常直按`（`tap`）、`长按动作`（`hold`）、`TV 专属模式`（`layer(2)`）、`按住 OK+方向`（`layer(1)`）。

**文件**：
- 创建：`Sources/AgentController/UI/RemoteArtwork2DView.swift`、`Sources/AgentController/UI/RemoteStageView.swift`、`Sources/AgentController/UI/Fullscreen3DPreviewView.swift`
- 修改：`Sources/AgentController/UI/RemoteAnnotations.swift`（`AnnotationLayer` 补齐 3 项直白 `stageCases` 与新标题，通用多键位布局辅助）、`Sources/AgentController/App/SelfTest.swift`

**接口**：
- 消费：`RemoteAssetBundle`, `RemoteArtworkHotspots`（T01）；`RemoteModel`（T02）；`Remote3DSceneView`, `Remote3DCameraPreset`（T06）
- 产出：
  - `enum RemoteViewMode: String, Equatable`（`.threeD`, `.flat2D`, `.sideKeys`）
  - `struct RemoteArtwork2DView: View`（`model`, `selected`, `flashing`, `emphasized`, `interactive`, `annotated`, `layer`, `resolveSlot`, `isNonGlobal`）
  - `struct RemoteStageView: View`（`showsAnnotations`, `scale`, `onOpenFullscreen3D`）
  - `struct Fullscreen3DPreviewView: View`（`isPresented`, `layer`）

- [x] **步骤 1：写失败测试**（测试名 = Scenario 名）

  在 `SelfTest.swift`（`ui` 套件）新增测试：
  1. 「静态平面不可拖拽且 hotspots.json 精确命中与 G9N9N 专属侧键按钮」：验证 `RemoteStageView.availableViewModes(for: .g9n9n) == [.threeD, .flat2D, .sideKeys]`，而 `.rc003`/`.rc001`/`.gy3le` 仅返回 `[.threeD, .flat2D]`，`.generic` 仅返回 `[.flat2D]`；验证 `RemoteArtwork2DView` 静态标记 `allowsDrag == false` 且对 `g9n9n` `volUp`/`up` 的 `pressPoint` 精确命中。
  2. 「全屏 3D 预览支持视角预设、滚轮缩放、标注过滤、4 槽摘要与 Esc 退出」：验证 `Fullscreen3DPreviewView.slotSummary(config:profile:key:)` 返回 4 槽（`日常直按`/`长按动作`/`TV 专属模式`/`按住 OK+方向`）且 `cameraPresets == [.threeQuarter, .front, .side, .back]`；验证 `AnnotationLayer.stageCases` 精确为 3 项直白标题。

- [x] **步骤 2：确认有效红**

  推送触发 `xcode-27` CI `--self-test ui`，确认断言失败。

- [x] **步骤 3：最小实现**

  1. 更新 `RemoteAnnotations.swift`：`AnnotationLayer.stageCases = [.base, .layer1, .layer2]`，标题更新为 `日常直按`、`按住 OK+方向`、`TV 专属模式`，适配 13–15 键键盘导航。
  2. 创建 `RemoteArtwork2DView.swift`、`RemoteStageView.swift`、`Fullscreen3DPreviewView.swift`（严格遵循 `DESIGN.md` 色值令牌、圆角与零 Emoji 约束）。

- [x] **步骤 4：确认绿并跑快检**

  本地快检，推送确认 `xcode-27` CI `--self-test ui` 全绿。

- [x] **步骤 5：还原自查**（合并到 T08 挂载进主窗体后的 `--snapshot` 视觉核对）

- [x] **步骤 6：提交**

  `git commit -m "feat(T07): add static 2D artwork view, RemoteStageView, and Fullscreen3DPreviewView"`

红转绿记录：T07 静态 2D 舞台与全屏 3D 预览 | `xcode-27` Run `47883351790` (`447b502`) 2 条 `FAIL [ui]` | `8a110ea` (`xcode-27` Run `47884165168` `test` 全绿)

---

### 任务 8：主界面接入、退役 `RC2ProDiagram` 与 3D/2D/全屏 CI 快照自查

**交付与验证**：将 `RemoteStageView` 与 `Fullscreen3DPreviewView` 接入 `MappingPage`，将 `KeyLearnSheet` 与 `OnboardingWizard` 第 3 步迁移至 `RemoteArtwork2DView`，将 `SidebarHeader` 图标槽升级为真实遥控器微缩图（保持 62px 三行布局与零电池化学文案）；退役并删除 `RC2ProDiagram.swift`；在 `SnapshotRunner` 中追加 3D（`rc003` 方向键高亮）、静态 2D（`gy3le`）、`g9n9n` 侧键 3D 与全屏 3D 预览快照并在 `xcode-27` 上生成后拉图核对。对应 MODIFIED Requirements 1–3 与 ADDED Requirement 2 Scenario 2。

**界面还原**：
- 定稿屏与状态：`v1-design-v16/index.html` 映射页 3D 舞台（`rc003` 方向键高亮）、静态 2D 舞台（`gy3le`）、`g9n9n` 侧键 3D 视图、全屏 3D 预览叠层，以及侧栏设备微缩图。
- 还原要点：零 Emoji、无手动切型号下拉、无电池化学文案、小米方向环高亮完整且丝印清晰、共面标注文字清晰可读不裁切、静态 2D 轮廓对齐、全屏 3D 深色玻璃顶底栏完整无重叠。

**文件**：
- 修改：`Sources/AgentController/UI/MappingPage.swift`、`Sources/AgentController/UI/OnboardingWizard.swift`、`Sources/AgentController/UI/SidebarHeader.swift`、`Sources/AgentController/UI/RootView.swift`、`Sources/AgentController/UI/RemoteDiagram.swift`、`Sources/AgentController/UI/SnapshotRunner.swift`、`Sources/AgentController/App/SelfTest.swift`
- 删除：`Sources/AgentController/UI/RC2ProDiagram.swift`

**接口**：
- 消费：`RemoteStageView`, `RemoteArtwork2DView`, `Fullscreen3DPreviewView`, `AppModel.displayRemoteModel`（T02–T07）
- 产出：完整主界面 3D/2D 舞台集成与 `--snapshot` 3D/2D/侧键/全屏快照集

- [x] **步骤 1：写失败测试**（测试名 = Scenario 名）

  在 `SelfTest.swift`（`ui` 套件）新增测试：
  1. 「全生产界面不含手动切型号控件与电池化学文案」：校验全部 5 态 `RemoteModel` 展示名与 `SidebarHeader`/`GeneralPage`/`MappingPage` 公开文案函数不含 `Type-C`/`锂电`/`AAA`/`干电池` 及 Emoji。
  2. 「切换至未知第三方设备自动回退矢量图且零崩溃」&「配对引导以只读模式强调主页与返回键」&「3D 与 2D 舞台响应实时按键回显」：验证 `.generic` 走矢量兜底、配对步非交互状态与 `flashingKey` 同步。

- [x] **步骤 2：确认有效红**

  推送触发 `xcode-27` CI `--self-test ui`，确认新契约测试失败。

- [x] **步骤 3：最小实现**

  1. 更新 `MappingPage.swift` 与 `SettingsWindow.swift`（嵌入 `RemoteStageView` 与全窗体全屏 3D 叠层状态；`KeyLearnSheet` 改用 `RemoteArtwork2DView`）。
  2. 更新 `OnboardingWizard.swift` 第 3 步使用 `RemoteArtwork2DView(interactive: false, emphasized: [.home, .back])`。
  3. 更新 `SidebarHeader.swift` 用真实遥控器微缩图替换 `av.remote` 图标槽（保持固定三行 62px 高度，保留 `SidebarHeaderLayout.selfCheck`）。
  4. 清理 `RemoteDiagram.swift` 中旧 `RC2ProCanvas` 分支并删除 `Sources/AgentController/UI/RC2ProDiagram.swift`；更新 `SelfTest.swift` 移除已退役的 `RC2ProGeometry.selfCheck`。
  5. 更新 `SnapshotRunner.swift` 新增 4 张快照：`remote-3d-rc003-dpad-light`、`remote-2d-gy3le-light`、`remote-3d-g9n9n-side-dark`、`remote-fs3d-rc003-dark`。

- [x] **步骤 4：确认绿并跑快检**

  本地快检 + 全仓零 Emoji 检查；推送确认 `xcode-27` CI `test`、`package-gate`、`ui-snapshots` 全部通过。

- [x] **步骤 5：还原自查**

  从 `xcode-27` CI 下载 `ui-snapshots` 工件，用 `read_file` 逐一检视 `remote-3d-rc003-dpad-light.png`、`remote-2d-gy3le-light.png`、`remote-3d-g9n9n-side-dark.png`、`remote-fs3d-rc003-dark.png`、`mapping-narrow-light.png`、`onb-3-light.png` 与 `general-light.png`，对照 `DESIGN.md` 与定稿 v16 核查材质完整度、方向键高亮、共面标注清晰度、2D 轮廓对齐、无 Emoji 与无电池化学文案；发现并就地修复 2 项视觉细节（`1c1d72c`）后在 Run `47889834080` 拉图复验全部达标。

- [x] **步骤 6：提交**

  `git commit -m "feat(T08): integrate 3D/2D remote stage, fullscreen preview, retire RC2ProDiagram, and verify CI snapshots"` + 视觉细节打磨 `1c1d72c`

红转绿记录：T08 主界面接入与 CI 快照自查 | `xcode-27` Run `47885289024` 有效红 | `56e1cd8` (`xcode-27` Run `47886332711` `test`+`package-gate`+`ui-snapshots` 全绿) -> 视觉修复 `1c1d72c` (`xcode-27` Run `47889834080` `test`+`package-gate`+`ui-snapshots` 全绿)

---

## 执行记录

- **工作区**：`/Users/maverick/mi_remote_control/.worktrees/plan-2026-12-08-01-multi-remote-3d-assets`
- **分支**：`plan/2026-12-08-01-multi-remote-3d-assets`（基线 `7c0c2af`）
- **偏差与任务外发现**：
  - [小偏差] T08 全屏 3D 叠层宿主实际位于 `SettingsWindow.swift`（`SettingsContainerViewController`）而非 `RootView.swift`（该文件为旧名/不存在），已直接挂在 `SettingsWindow.swift` 全窗体 `ZStack` 上，完整覆盖侧栏与内容区。
  - [任务外发现/顺手修复] T03 期间在 CI `package-test.sh` 中暴露出既有的 `SelfTest.swift` `T07` 并发测试数据竞争（`DispatchQueue.concurrentPerform` 并发写 `secureChanges` 数组及绕过串行队列注入 `MappingEngine`），并在 `AppModel.swift` 发现定时器捕获风险；已使用 `NSLock` 与 `[weak self]` + `deinit` 修复并在 `47874866865` / `47886332711` / `47889834080` 连续通过。
- **界面自查记录**：
  - 首轮核对（Run `47886332711`）：检查 `remote-3d-rc003-dpad-light.png`、`remote-2d-gy3le-light.png`、`remote-3d-g9n9n-side-dark.png`、`remote-fs3d-rc003-dark.png`、`onb-3-light.png`、`general-light.png`。发现两处细节差异：(1) `G9N9N` 侧视 3D 顶右卡片在 `154mm` 标注平面下贴边裁切且雪白机身略过曝；(2) 内嵌浅色 3D 共面贴图缺少三线性/各向异性过滤导致小号中文略发虚。
  - 修复与复验（提交 `1c1d72c`，Run `47889834080`）：按 `expectedSheetHeightMm` 拉远 `.side` 相机距离（`1.14x`，`theta = 0.76`）并压缩 15 键卡高至 `34`、下调棚拍灯光至均衡曝光、标注贴图提升至 `3x` + 三线性 + `8x` 各向异性过滤并关闭透明画布次像素平滑。复查 `remote-3d-g9n9n-side-dark.png`、`remote-3d-rc003-dpad-light.png`、`remote-fs3d-rc003-dark.png`、`remote-2d-gy3le-light.png`、`mapping-narrow-light.png`：15 张侧视卡片完整无裁切、白色方向环轮廓清晰、浅色 3D 共面文字锐利、小米方向环双材质蓝光亮起且丝印清晰、零 Emoji、零手动切型号下拉、零电池化学文案。剩余差异：无（宽窄窗体壳/窄态 2 列矩阵/零跳动 4 槽检视器/4 浮层动效按规划延后至子项目 #5）。
- **独立双终审记录**：
  - 派发两位只读子代理并发复核 `7c0c2af...084635b`（正确性与 Spec 符合性 / 质量规范与界面还原），核实全部 6 项高严重性、9 项中严重性、4 项低严重性发现，先提交 5 条复现回归测试确认有效红（`3906d99`，Run `47896203096` `SELF-TEST FAIL (5)`），随后一次性闭环修复并补强单源接线与回归断言（`1c346ab`），在 `xcode-27` Run `47897737353` 三作业全绿（`test` / `ui-snapshots` / `package-gate`）并复验 `mapping-1024-light.png`、`mapping-narrow-light.png`、`remote-fs3d-rc003-dark.png`、`remote-3d-g9n9n-side-dark.png` 均无工具栏溢出与裁切。
