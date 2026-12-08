# 多语音工具解耦、热键自动探测与 BlackHole 内置安装更新 实施计划

> **执行方式**：用 executing-plans skill 逐任务执行；没有该 skill 的环境从任务 1 起按序执行。进度只看本文件的复选框，完成一步勾一步。
>
> **偏差处理**：小偏差（路径笔误、意图明确的遗漏）就地修正并记入执行记录；接口、数据结构等契约级偏差停下问计划作者，不猜着改。
>
> **计划格式**：9.3

**目标**：交付去豆包硬编码的多语音工具引擎（腾讯 Chatterfly、豆包输入法、网易叭哥说与自定义/系统听写）、本机配置热键自动探测与苹果键帽符号展示、官方原签 BlackHole 2ch `v0.7.1` `.pkg` 随包内置一键双验签安装与上游 PR 更新检测，以及基于 `BlackHole2ch_UID` 精确绑定、严禁回退 Mac 扬声器的音频硬隔离。

**Spec**：`.spec-dev/2026-12-08-02-voice-tools-and-blackhole/spec/voice-tools-and-blackhole-design.md`

**非目标与全局约束**：
- **非目标**：不改造设置窗双形态宽/窄布局壳（`1160x744` / `800x816`）、侧栏、菜单栏「当前启用场景」行、通用页「不在 Dock 栏常驻」或 4 套系统浮层（归属 #5）；不新增 7 AI Agent + 4 音乐播放器场景预设（归属 #4）；客户端运行时绝不静默下载或安装未经发版锁定的外部 BlackHole 二进制。
- **硬约束**：
  - 本地不依赖完整 Xcode：开发过程用 `./build.sh`（若 CLT 完整可用）或 `swiftc -parse Sources/AgentController/*/*.swift && bash -n scripts/*.sh` 做快检，最终编译、`--self-test`、`package-lint.sh` 与 `--snapshot` 均经 GitHub Actions `xcode-27` 执行验证。
  - 严禁回退 Mac 扬声器外放；严格匹配 `BlackHole2ch_UID`；未过 SHA-256 与 Apple Developer ID Installer（`Q5C99V536K`）校验的 `.pkg` 严禁提权执行；`v10 -> v11` 绝不覆盖用户既有 `voiceProfiles`；严格零 Emoji；固定证书 `AgentController Dev` + `com.agentcontroller.app`。

**架构与关键取舍**：详见 spec 关键决策。按依赖由底向上分 7 个独立任务：T01 随仓纳入原签 `BlackHole2ch.pkg`（103 KB）、锁定清单 `blackhole.json`、3 张语音品牌 PNG 与打包验签/上游更新脚本；T02 抽离 `CoreAudioDevices` 实现 `BlackHole2ch_UID` 精确绑定、`AudioBridge` 拒绝回退外放与 `VoiceBridgeApp` 隔离/实时增益；T03 实现 `BlackHoleManager` 四态检测、双验签一键安装与只读上游检测；T04 实现 `VoiceToolRegistry`、`VoiceShortcut` 苹果键帽格式化、`VoiceHotkeyProber` 与组合键 `VoiceTrigger`；T05 升级 `MappingConfig v11` 迁移与 `AppServices`/`AppModel` 状态接线；T06 落地 `KeycapSymbolsView` 与 v16 三区块 `VoicePage`；T07 升级 `OnboardingWizard`/`HealthCheckSheet` 并经 `xcode-27` `--snapshot` 做界面还原自查。

**界面定稿**：
- 设计系统：`DESIGN.md`（`@google/design.md lint` 零错误零警告）
- 定稿原型：`.spec-dev/2026-12-07-02-agentcontroller-v1-core/spec/assets/v1-design-v16/index.html`（`renderVoicePage` 与 `onb-bh`）
- 还原要点与边界：原生 SwiftUI + AppKit，严格零 Emoji，使用 `Resources/BrandLogos/{chatterfly,doubao,bageshuo}.png`；移除原型演示模拟开关，全部接入真实 `BlackHoleManager` 与 `VoiceHotkeyProber` 状态；界面自查通过 `xcode-27` `--snapshot` 导出 PNG 后用 `read_file` 逐屏核验。

**测试命令**：
- 单个测试：`./build.sh && .build/AgentController --self-test <suite>`（`<suite>` 为 `audio|config|actions|health|ui`）；或推送分支经 GitHub Actions `xcode-27` 运行
- 快检：`swiftc -parse Sources/AgentController/*/*.swift && bash -n scripts/*.sh`（加零 Emoji 扫描）
- 受影响范围：`--self-test` 的 `audio`、`config`、`actions`、`health`、`ui` 套件 + `scripts/check-audio-assets.sh` + `scripts/package-lint.sh`
- 全量：GitHub Actions `xcode-27` 完整工作流（`test` + `package-gate` + `ui-snapshots`）

**收尾预先决定**：做完再问

## 任务导航

| 任务 | 依赖 | 消费接口 | 产出接口 |
|---|---|---|---|
| T01 BlackHole 原签 `.pkg`、语音品牌 PNG 入库与打包/上游门禁 | — | — | `Resources/AudioDrivers/{blackhole.json,BlackHole2ch.pkg}`, `Resources/BrandLogos/*.png`, `RemoteAssetBundle` 音频/品牌解析, `scripts/check-audio-assets.sh`, `scripts/update-blackhole.sh`, `.github/workflows/blackhole-upstream.yml` |
| T02 CoreAudio `BlackHole2ch_UID` 绑定、`AudioBridge` 严禁外放与 `VoiceBridgeApp` 隔离/实时增益 | — | — | `CoreAudioDevices`, `AudioOutputTarget`, `AudioBridgeError`, `AudioBridge.stopImmediately()`, `DefaultInput.engage(uid:fallbackNamePrefix:)`, `VoiceBridgeApp.sessionPlan(forwardAudio:triggerVoiceTool:suspended:)`, `VoiceBridgeApp.setGain(dB:)` |
| T03 `BlackHoleManager` 四态检测、双验签一键安装与只读上游检查 | T01, T02 | `RemoteAssetBundle`, `CoreAudioDevices` | `BlackHoleManifest`, `SemVer`, `BlackHoleStatus`, `BlackHoleInstallResult`, `BlackHoleUpstreamStatus`, `BlackHoleManager`, `EnvironmentCheck.blackHole()`, `HealthMonitor` 去豆包/UID 状态 |
| T04 `VoiceToolRegistry`、`VoiceShortcut` 键帽、`VoiceHotkeyProber` 与组合键 `VoiceTrigger` | T01 | `RemoteAssetBundle.brandLogoURL` | `VoiceToolID`, `VoiceToolDescriptor`, `KeycapGlyph`, `VoiceShortcut`, `VoiceProbeResult`, `ProbeEnvironment`, `VoiceHotkeyProber`, `VoiceTriggerConfig`（组合键 + `minHoldMs` + Chatterfly 全局免切） |
| T05 `MappingConfig v11` 迁移、新装择优默认与 `AppServices`/`AppModel` 语音状态接线 | T02, T03, T04 | `VoiceHotkeyProber`, `BlackHoleManager`, `VoiceTriggerConfig`, `VoiceBridgeApp` | `MappingConfig.currentVersion == 11`, `VoiceTriggerRule` 扩展, `migrateConfigIfNeeded` v11, `defaultVoiceRule(probed:)`, `AppModel` 语音探测/BlackHole/录制状态与方法 |
| T06 `KeycapSymbolsView` 与 `VoicePage` v16 三区块完整落地 | T01, T03, T04, T05 | `VoiceToolDescriptor`, `VoiceShortcut`, `KeycapGlyph`, `BlackHoleManager`, `AppModel` | `KeycapSymbolsView`, `VoiceShortcutRecorderButton`, `VoicePage`（信号链/电平增益、两行 BlackHole 卡、4 品牌卡/键帽/重探/录制/按 App 覆写） |
| T07 `OnboardingWizard`、`HealthCheckSheet` 一键 BlackHole 升级与 CI 快照自查 | T03, T05, T06 | `BlackHoleManager`, `AppModel`, `VoicePage` | `OnboardingWizard` 第 2/3 步升级, `HealthCheckSheet` BlackHole 一键动作, `SnapshotRunner` 语音验收快照与视觉自查 |

---

### 任务 1：BlackHole 原签 `.pkg`、语音品牌 PNG 入库与打包/上游门禁

**交付与验证**：仓库入库官方原签公证版 `Resources/AudioDrivers/BlackHole2ch.pkg`（`v0.7.1`，103 KB）与锁定清单 `blackhole.json`，入库 `Resources/BrandLogos/{chatterfly,doubao,bageshuo}.png`，在 `THIRD_PARTY_LICENSES.md` 补充 BlackHole GPL-3.0 归属声明；在 `RemoteAssetBundle` 扩展音频与品牌资源解析；落地 `scripts/check-audio-assets.sh`（被 `package-lint.sh` 与 CI 负例门禁调用）、`scripts/update-blackhole.sh` 与 `.github/workflows/blackhole-upstream.yml`。对应 Requirement「BlackHole 2ch 官方原签 .pkg 随包内置、双验签一键安装与上游检测」之 Scenario「打包门禁拦截缺失或篡改的 BlackHole .pkg」。

**文件**：
- 创建：`Resources/AudioDrivers/blackhole.json`、`Resources/AudioDrivers/BlackHole2ch.pkg`、`Resources/BrandLogos/chatterfly.png`、`Resources/BrandLogos/doubao.png`、`Resources/BrandLogos/bageshuo.png`、`scripts/check-audio-assets.sh`、`scripts/update-blackhole.sh`、`.github/workflows/blackhole-upstream.yml`
- 修改：`THIRD_PARTY_LICENSES.md`、`Sources/AgentController/HID/RemoteAssets.swift`、`scripts/package.sh`、`scripts/package-test.sh`、`scripts/package-lint.sh`、`.github/workflows/ci.yml`、`Sources/AgentController/App/SelfTest.swift`

**接口**：
- 消费：无
- 产出：
  - `RemoteAssetBundle.audioDriverManifestURL() -> URL?`
  - `RemoteAssetBundle.blackHolePkgURL(fileName: String) -> URL?`
  - `RemoteAssetBundle.brandLogoURL(fileName: String) -> URL?`
  - `scripts/check-audio-assets.sh <resources_dir>`（退出码 0 完整验签通过，非零失败）
  - `scripts/update-blackhole.sh [--check | --apply]`

- [x] **步骤 1：写失败测试**（测试名 = Scenario 名）

  在 `Sources/AgentController/App/SelfTest.swift`（`audio` 套件）新增断言「打包门禁拦截缺失或篡改的 BlackHole .pkg（资源定位与校验）」：
  1. `RemoteAssetBundle.audioDriverManifestURL()` 能找到 `Resources/AudioDrivers/blackhole.json` 并解出 `version == "0.7.1"`、`deviceUID == "BlackHole2ch_UID"`、`expectedDeveloperTeamID == "Q5C99V536K"`；
  2. `RemoteAssetBundle.blackHolePkgURL(fileName: "BlackHole2ch.pkg")` 存在且非空，SHA-256 与清单一致；
  3. `RemoteAssetBundle.brandLogoURL(fileName:)` 能找到 `chatterfly.png`、`doubao.png`、`bageshuo.png`。

- [x] **步骤 2：确认有效红**

  先补齐 `RemoteAssetBundle` 方法最小空壳返回 `nil`，运行 `./build.sh && .build/AgentController --self-test audio`，确认目标断言明确输出 `FAIL [audio]`。

- [x] **步骤 3：最小实现**

  1. 下载官方 `https://existential.audio/downloads/BlackHole2ch-0.7.1.pkg` 至 `Resources/AudioDrivers/BlackHole2ch.pkg`，现场验证 SHA-256 等于 `57b540f27a3e29c37e310e01bee0fdfab76733087e47f997ef9dccf851400dcf` 且 `pkgutil --check-signature` 为 `Developer ID Installer: Existential Audio Inc. (Q5C99V536K)`；写入 `Resources/AudioDrivers/blackhole.json`。
  2. 生成/复制 `Resources/BrandLogos/chatterfly.png`（源 `.spec-dev/brand-logos/chatterfly.png`）、`bageshuo.png`（源 `.spec-dev/brand-logos/bageshuo_hr.png`）、`doubao.png`（由 `.spec-dev/brand-logos/doubao.svg` 光栅化为 256×256 RGBA PNG）。
  3. 更新 `THIRD_PARTY_LICENSES.md` 增加 BlackHole 2ch（GPL-3.0，Existential Audio Inc.，https://github.com/ExistentialAudio/BlackHole）声明。
  4. 在 `RemoteAssets.swift` 实现 `audioDriverManifestURL()`、`blackHolePkgURL(fileName:)`、`brandLogoURL(fileName:)`。
  5. 编写 `scripts/check-audio-assets.sh`（校验清单 JSON、`.pkg` SHA-256、`pkgutil --check-signature` 含 `Q5C99V536K`、3 个品牌 PNG、零 `.DS_Store`/`._*`）；接入 `scripts/package.sh`、`scripts/package-test.sh`、`scripts/package-lint.sh` 及 `.github/workflows/ci.yml`（含篡改 `.pkg` 负例门禁）。
  6. 编写 `scripts/update-blackhole.sh` 与 `.github/workflows/blackhole-upstream.yml`（每周一及手动检测 `ExistentialAudio/BlackHole` 新 Release，校验官方签名与 SHA-256 后提 PR，不自动合并）。

- [x] **步骤 4：确认绿并跑快检**

  运行 `./build.sh && .build/AgentController --self-test audio && bash -n scripts/*.sh && bash scripts/check-audio-assets.sh Resources` 并做临时目录篡改 `.pkg` 负例验证，预期正例全绿、篡改负例非零失败。

- [x] **步骤 5：提交**

  `git commit -m "feat(T01): 内置官方原签 BlackHole 2ch pkg、语音品牌 PNG 与打包验签上游检测"`

红转绿记录：打包门禁拦截缺失或篡改的 BlackHole .pkg | `xcode-27` Run `47970143634` (`0c02e5b`) `FAIL [audio]` (`manifest=nil sha=nil logosOK=false`) | `d61e7f7` (`xcode-27` Run `47971028732` 全绿：`test` + `package-gate` 含篡改/缺失负例 + `ui-snapshots`)

---

### 任务 2：CoreAudio `BlackHole2ch_UID` 绑定、`AudioBridge` 严禁外放与 `VoiceBridgeApp` 隔离/实时增益

**交付与验证**：抽离共享 `CoreAudioDevices` 工具精确匹配 `kAudioDevicePropertyDeviceUID`；`AudioBridge` 改用 `AudioOutputTarget`（默认 `.deviceUID("BlackHole2ch_UID")`），设备缺失直接抛错静默绝不回退 Mac 扬声器，支持 `stopImmediately()` 即时切断；`DefaultInput` 精确绑定 `BlackHole2ch_UID`；`VoiceBridgeApp` 去 `doubao` 命名、修正 `sessionPlan` 在 `macMic`/`off` 下绝不转发音频、切换模式即时停流并接入 `PCMPostprocessor` 实时增益更新；CLI 新增 `--voice-trigger` 并保留 `--doubao` 兼容别名。对应 Requirement「音频路由精确绑定 BlackHole2ch_UID 且严禁回退 Mac 扬声器」全部 4 条 Scenario。

**文件**：
- 创建：`Sources/AgentController/Audio/CoreAudioDevices.swift`
- 修改：`Sources/AgentController/Audio/AudioBridge.swift`、`Sources/AgentController/Audio/DefaultInput.swift`、`Sources/AgentController/Bluetooth/ADPCMDecoder.swift`、`Sources/AgentController/App/AppServices.swift`、`Sources/AgentController/UI/AppModel.swift`、`Sources/AgentController/App/main.swift`、`Sources/AgentController/App/SelfTest.swift`

**接口**：
- 消费：无
- 产出：
  - `struct CoreAudioDeviceInfo: Equatable, Sendable`（`id: AudioObjectID`, `uid: String`, `name: String`, `hasInput: Bool`, `hasOutput: Bool`）
  - `enum AudioOutputTarget: Equatable, Sendable`（`.deviceUID(String)`, `.deviceNamePrefix(String)`, `.systemDefault`；`static func forConfiguredName(_ name: String?) -> AudioOutputTarget`）
  - `enum CoreAudioDevices`: `static let blackHole2chUID = "BlackHole2ch_UID"`, `allDevices() -> [CoreAudioDeviceInfo]`, `resolveOutputDevice(target:in:) -> AudioObjectID?`, `resolveInputDevice(uid:fallbackNamePrefix:in:) -> AudioObjectID?`, `hasDevice(uid:requireInput:requireOutput:) -> Bool`
  - `AudioBridge(target: AudioOutputTarget, deviceResolver: ...)`, `AudioBridge.stopImmediately()`, `AudioBridge.lastStartError: AudioBridgeError?`
  - `VoiceBridgeApp.sessionPlan(forwardAudio: Bool, triggerVoiceTool: Bool, suspended: Bool) -> (switchMic: Bool, trigger: Bool, forwardAudio: Bool)`
  - `VoiceBridgeApp.setGain(dB: Double)`、`VoiceBridgeApp.applyVoiceMode(forwardAudio: Bool, triggerVoiceTool: Bool)`

- [x] **步骤 1：写失败测试**（测试名 = Scenario 名）

  在 `Sources/AgentController/App/SelfTest.swift`（`audio` 套件）新增 4 组测试：
  1. 「BlackHole 未安装时启动语音流不外放」：注入仅含内置扬声器的设备列表给 `AudioBridge(target: .deviceUID("BlackHole2ch_UID"))`，验证目标解析返回 `nil` 且尝试启动返回 `.targetDeviceUnavailable`，绝不绑定默认扬声器；
  2. 「系统并存 BlackHole 16ch 与 2ch 时精确命中 2ch」：构造 `[BlackHole 16ch (BlackHole16ch_UID), BlackHole 2ch (BlackHole2ch_UID)]`，验证 `resolveOutputDevice` 与 `resolveInputDevice` 均命中 `2ch` ID；
  3. 「切至 Mac 麦克风或关闭模式立即切断转发」：验证 `VoiceBridgeApp.sessionPlan` 对 `remoteMic`/`macMic`/`off`/`suspended` 返回准确三元组，且 `macMic`/`off` 下 `forwardAudio == false`；在伪造 `PCMSink` 上验证模式从 `remoteMic` 切向 `macMic` 时立即收到 `streamStopped()`；
  4. 「语音输入增益实时热更新」：验证 `PCMPostprocessor` 动态 `setGain(dB: 6)` 后输出幅度约为原值 2 倍，`VoiceBridgeApp.setGain(dB:)` 同步生效。

- [x] **步骤 2：确认有效红**

  运行 `./build.sh && .build/AgentController --self-test audio`，确认目标断言明确输出 `FAIL [audio]`（旧 `sessionPlan` 在 `macMic`/`off` 返回 `forwardAudio == true`，旧设备匹配误中 `16ch` 或回退默认输出）。

- [x] **步骤 3：最小实现**

  1. 创建 `CoreAudioDevices.swift` 统一 CoreAudio 枚举与纯解析函数。
  2. 重构 `AudioBridge.swift` 使用 `AudioOutputTarget` 与可注入设备查找器，找不到目标设备抛 `AudioBridgeError.targetDeviceUnavailable` 不启动引擎，新增 `stopImmediately()`；重构 `DefaultInput.swift` 走 `CoreAudioDevices` 精确 UID 匹配。
  3. 为 `PCMPostprocessor` 加线程安全锁保护 `gain` 读写，接入 `VoiceBridgeApp.setGain(dB:)`、`applyVoiceMode(forwardAudio:triggerVoiceTool:)`，去 `doubao` 属性名耦合并更新 `AppServices`、`AppModel`、`main.swift`（保留 `--doubao` CLI 别名）。

- [x] **步骤 4：确认绿并跑快检**

  运行 `./build.sh && .build/AgentController --self-test audio && bash -n scripts/*.sh`，预期全部通过。

- [x] **步骤 5：提交**

  `git commit -m "feat(T02): 精确绑定 BlackHole2ch_UID、严禁回退扬声器外放并支持语音增益实时更新"`

红转绿记录：系统并存 16ch/2ch 精确命中 + 严禁外放 + 切模式切断 + 实时增益 | 本地 swiftc 红灯 `FAIL [audio]`（旧前缀误中 `16ch`，旧 `sessionPlan` 返回 `mac.forwardAudio=true`） | 见本次 T02 提交（4 项 `ok [audio]`，`T02_GREEN_FAILED=0`）

---

### 任务 3：`BlackHoleManager` 四态检测、双验签一键安装与只读上游检查

**交付与验证**：实现 `BlackHoleManager`（语义版本比较 `SemVer`、四态检测 `.ready`/`.updateAvailable`/`.needsReload`/`.notInstalled`、安装前 `CryptoKit.SHA256` + `pkgutil --check-signature` 双校验、单次 `osascript` 管理员安装与 `coreaudiod` 重载 + UID 轮询、以及只读 GitHub Releases 上游版本检查）；同步升级 `EnvironmentCheck.blackHole()` 与 `HealthMonitor` 体检文案（去除豆包硬编码）。对应 Requirement「BlackHole 2ch 官方原签 .pkg 随包内置、双验签一键安装与上游检测」之 3 条运行时 Scenario。

**文件**：
- 创建：`Sources/AgentController/Audio/BlackHoleManager.swift`
- 修改：`Sources/AgentController/App/EnvironmentCheck.swift`、`Sources/AgentController/App/HealthMonitor.swift`、`Sources/AgentController/App/SelfTest.swift`

**接口**：
- 消费：`RemoteAssetBundle.audioDriverManifestURL()`、`RemoteAssetBundle.blackHolePkgURL(fileName:)`（T01）；`CoreAudioDevices.hasDevice(uid:requireInput:requireOutput:)`（T02）
- 产出：
  - `struct BlackHoleManifest: Codable, Equatable, Sendable`
  - `struct SemVer: Comparable, Equatable, Sendable`（`init?(_ raw: String)`）
  - `enum BlackHoleStatus: Equatable, Sendable`（`.ready(installedVersion: String, bundledVersion: String)`, `.updateAvailable(installedVersion: String, bundledVersion: String)`, `.needsReload(installedVersion: String, bundledVersion: String)`, `.notInstalled(bundledVersion: String)`）
  - `enum BlackHoleInstallResult: Equatable, Sendable`（`.installed(version: String)`, `.reloaded(version: String)`, `.cancelled`, `.verificationFailed(String)`, `.failed(String)`）
  - `enum BlackHoleUpstreamStatus: Equatable, Sendable`（`.idle`, `.checking`, `.upToDate(bundledVersion: String)`, `.upstreamNewer(latestVersion: String, bundledVersion: String, releaseURL: URL)`, `.failed(String)`）
  - `enum BlackHoleManager`：`loadBundledManifest()`, `inspect(...) -> BlackHoleStatus`, `verifyBundledPackage(...) -> Result<URL, BlackHoleVerificationError>`, `installBundled(completion:)` / `reloadCoreAudio(completion:)`, `parseUpstreamRelease(data:bundledVersion:) -> BlackHoleUpstreamStatus`, `checkUpstreamRelease(completion:)`

- [x] **步骤 1：写失败测试**（测试名 = Scenario 名）

  在 `Sources/AgentController/App/SelfTest.swift`（`audio` 与 `health` 套件）新增测试：
  1. 「语义版本比对准确区分四态」：测 `SemVer("0.6.1")! < SemVer("0.7.1")!`、`SemVer("0.10.0")! > SemVer("0.7.1")!`、`SemVer("v0.7.1") == SemVer("0.7.1")`，并用注入状态测试 `BlackHoleManager.inspect` 四种组合精准产出 `.notInstalled` / `.updateAvailable` / `.needsReload` / `.ready`；
  2. 「运行时安装前双验签失败拒绝提权」：注入篡改内容的临时 `.pkg` 与伪造 `osascript` 调用计数器，验证 `installBundled` 返回 `.verificationFailed` 且 `osascript` 调用次数恒为 `0`；再测签名校验输出缺少 `Q5C99V536K` 同样拒绝提权；
  3. 「只读检查上游更新不静默下载二进制」：给 `parseUpstreamRelease(data:bundledVersion:)` 传入模拟 GitHub API JSON `{"tag_name":"v0.8.0","html_url":"https://github.com/ExistentialAudio/BlackHole/releases/tag/v0.8.0"}` 与 `"0.7.1"`，验证产出 `.upstreamNewer("0.8.0", "0.7.1", url)`；传入 `"v0.7.1"` 返回 `.upToDate("0.7.1")`；
  4. `HealthMonitor.computeOverall` 辅助功能缺失文案不再包含「豆包」。

- [x] **步骤 2：确认有效红**

  先放最小空壳符号，运行 `./build.sh && .build/AgentController --self-test audio && .build/AgentController --self-test health`，确认目标断言明确输出 `FAIL`。

- [x] **步骤 3：最小实现**

  1. 实现 `Sources/AgentController/Audio/BlackHoleManager.swift`（`CryptoKit.SHA256`、`pkgutil --check-signature` 解析、单引号安全转义 shell 路径、`osascript` 单次提权安装 + `coreaudiod` 重载 + 6 秒 CoreAudio UID 轮询、只读 `URLSession` 上游检查）。
  2. 更新 `EnvironmentCheck.blackHole()` 改为反映 `BlackHoleManager.inspect()` 就绪态（仅 `.ready` 为 `.granted`）；更新 `HealthMonitor` 体检报告显示 BlackHole 精确版本/UID 状态并清除豆包硬编码。

- [x] **步骤 4：确认绿并跑快检**

  运行 `./build.sh && .build/AgentController --self-test audio && .build/AgentController --self-test health && bash -n scripts/*.sh`，预期全绿。

- [x] **步骤 5：提交**

  `git commit -m "feat(T03): 实现 BlackHoleManager 四态检测、双验签一键安装与只读上游版本检查"`

红转绿记录：四态语义版本 + 双验签拒绝提权 + 只读上游检测 + HealthMonitor 去豆包 | 本地 swiftc 红灯 `T03_RED_FAILED=4`（4 条全部 `FAIL [audio]`） | 见本次 T03 提交（5 项 `ok [audio]` 含实机随仓 `.pkg` 双验签，`T03_GREEN_FAILED=0`）

---

### 任务 4：`VoiceToolRegistry`、`VoiceShortcut` 键帽、`VoiceHotkeyProber` 与组合键 `VoiceTrigger`

**交付与验证**：实现 4 款语音工具注册表（Chatterfly、豆包、叭哥说、自定义/系统听写）、结构化 `VoiceShortcut` 与苹果键帽符号渲染数据模型 `KeycapGlyph`、纯可测试本机热键探测器 `VoiceHotkeyProber`（完整支持 Chatterfly `UserPreferences.plist` + `kSwitchUserId` + `keyVoiceEnableGlobalVoice`、豆包候选配置、叭哥说候选配置、macOS `com.apple.symbolichotkeys.plist` ID `164` 与择优推荐），并升级 `VoiceTrigger` 支持组合键 `CGEvent` 合成、按工具 `minHoldMs` 与 Chatterfly 全局语音免切 TIS。对应 Requirement「多语音工具解耦、自动热键探测与苹果按键符号展示」全部 4 条 Scenario。

**文件**：
- 创建：`Sources/AgentController/Actions/VoiceToolRegistry.swift`、`Sources/AgentController/Actions/VoiceHotkeyProber.swift`
- 修改：`Sources/AgentController/Actions/VoiceTrigger.swift`、`Sources/AgentController/App/SelfTest.swift`

**接口**：
- 消费：`RemoteAssetBundle.brandLogoURL(fileName:)`（T01）
- 产出：
  - `enum VoiceToolID: String, CaseIterable, Codable, Sendable`（`.chatterfly`, `.doubao`, `.bageshuo`, `.custom`）
  - `struct VoiceToolDescriptor: Equatable, Sendable`（`id`, `name`, `shortTag`, `bundleSummary`, `defaultIMEBundlePrefix`, `defaultShortcut`, `defaultMode`, `defaultMinHoldMs`, `logoFileName`, `sfSymbolFallback`, `alignmentSteps(probe:)`）
  - `struct KeycapGlyph: Equatable, Sendable`（`symbol: String`, `side: String?`, `isMonospace: Bool`）
  - `struct VoiceShortcut: Codable, Equatable, Sendable`（`keyName: String`, `modifiers: [String]`, `var keycaps: [KeycapGlyph]`, `var fullDescription: String`, `var keyCode: CGKeyCode?`, `static func normalize(rawNames: [String]) -> VoiceShortcut?`）
  - `enum VoiceProbeStatus: String, Equatable, Sendable`（`.probed`, `.systemDictation`, `.defaultFallback`）
  - `struct VoiceProbeResult: Equatable, Sendable`（`toolID`, `installed`, `status`, `badgeText`, `shortcut`, `mode`, `globalVoiceEnabled`, `sourcePath`, `detailText`）
  - `struct ProbeEnvironment: Sendable`（`homeDirectory: URL`, `applicationsDirectory: URL`, `systemInputMethodsDirectory: URL`, `installedTISBundleIDs: Set<String>?`）
  - `enum VoiceHotkeyProber`：`probe(_ tool: VoiceToolID, env:) -> VoiceProbeResult`, `probeAll(env:) -> [VoiceToolID: VoiceProbeResult]`, `recommendedDefaultTool(from:) -> VoiceToolID`
  - `VoiceTriggerConfig` 扩展：`toolID: VoiceToolID`, `modifiers: [String]`, `minHoldMs: UInt64`, `skipIMESwitch: Bool`；`VoiceTrigger.buildEventPlan(for:down:)` 纯函数供自测校验组合键与单修饰键合成规划

- [x] **步骤 1：写失败测试**（测试名 = Scenario 名）

  在 `Sources/AgentController/App/SelfTest.swift`（`actions` 套件）新增 4 组确定性测试（使用 `FileManager.default.temporaryDirectory` 构造真实 plist/json fixture，测完即清）：
  1. 「探测本机 Chatterfly UserPreferences.plist」：写入 `ChatterflyPY/UserPreferences.plist`（`kSwitchUserId="1"`）和 `ChatterflyPY.users/00000001/UserPreferences.plist`（`YBSpeechShortcut_voice={keyNames:["RightOption"],type:0}`, `keyVoiceEnableGlobalVoice="1"`），验证返回 `.probed`、`right_option`、`globalVoiceEnabled == true`、键帽 `[KeycapGlyph(symbol:"⌥", side:"R", isMonospace:false)]`、`VoiceTriggerConfig.skipIMESwitch == true`；
  2. 「探测 macOS 系统听写 SymbolicHotKeys ID 164」：写入真实 `com.apple.symbolichotkeys.plist`（ID `164` 含 `type="modifier"`, `parameters=[262144, 4294705151]` 及另一组 `type="standard"` 组合键），验证分别返回 `.systemDictation`、`left_ctrl`/`double` 与对应标准组合键；
  3. 「工具未安装或无配置时显式标示默认回退」：空 fixture 目录下 `probeAll(env:)` 验证豆包与叭哥说均 `installed == false`、`status == .defaultFallback`、豆包 `right_option`、叭哥说 `right_ctrl`；
  4. 「组合快捷键的键帽格式化与事件合成」：验证 `VoiceShortcut(keyName: "space", modifiers: ["left_option"])` 的键帽为 `[⌥(L), Space]`，悬浮文案含 `Option` 与 `Space`，且 `VoiceTrigger.buildEventPlan` 产出带 `.maskAlternate` + 左设备位 `0x20` + keyCode `49` 的合成事件计划；并验证按工具 `minHoldMs`（Chatterfly 300 / 豆包 1000 / 叭哥说 250）。

- [x] **步骤 2：确认有效红**

  运行 `./build.sh && .build/AgentController --self-test actions`，确认目标断言明确输出 `FAIL [actions]`。

- [x] **步骤 3：最小实现**

  1. 实现 `Sources/AgentController/Actions/VoiceToolRegistry.swift`（4 款工具元数据、完整按键码与符号映射表、苹果硬件键帽符号生成与本地化全称描述、两步对齐说明模板）。
  2. 实现 `Sources/AgentController/Actions/VoiceHotkeyProber.swift`（Chatterfly、豆包、叭哥说、macOS 听写 164 探测解析器与安装状态检测、`recommendedDefaultTool`）。
  3. 升级 `Sources/AgentController/Actions/VoiceTrigger.swift`：支持单修饰键/功能键/组合键事件规划与 `CGEvent` 合成（全部标记 `SyntheticEventMarker`）、动态 `minHoldMs`、Chatterfly 全局语音免切 TIS。

- [x] **步骤 4：确认绿并跑快检**

  运行 `./build.sh && .build/AgentController --self-test actions && bash -n scripts/*.sh`，预期全绿。

- [x] **步骤 5：提交**

  `git commit -m "feat(T04): 实现多语音工具注册表、本机热键自动探测、键帽模型与组合键触发器"`

红转绿记录：Chatterfly/系统听写 164 探测 + 默认回退 + 组合键合成 | 本地 swiftc 红灯 `T04_RED_FAILED=3`（全部 `FAIL [actions]`） | 见本次 T04 提交（4 项 `ok [actions]` 且实机探测命中 Chatterfly 与听写 164，`T04_GREEN_FAILED=0`）

---

### 任务 5：`MappingConfig v11` 迁移、新装择优默认与 `AppServices`/`AppModel` 语音状态接线

**交付与验证**：将 `MappingConfig.currentVersion` 升至 `11`，向后兼容扩展 `VoiceTriggerRule`（`toolID`、`modifiers`、`minHoldMs`、`autoProbed`）；实现 `v10 -> v11` 无损迁移与全新安装择优默认生成；在 `AppServices` 与 `AppModel` 接入热键探测、重新探测、快捷键录制保存、BlackHole 状态刷新与只读上游更新查询。对应 Requirement「全新安装择优默认与 v10 -> v11 无损配置迁移」全部 2 条 Scenario。

**文件**：
- 修改：`Sources/AgentController/App/Contracts.swift`、`Sources/AgentController/App/AppServices.swift`、`Sources/AgentController/UI/AppModel.swift`、`Sources/AgentController/App/SelfTest.swift`

**接口**：
- 消费：`VoiceHotkeyProber`（T04）、`VoiceToolID` / `VoiceShortcut`（T04）、`BlackHoleManager`（T03）、`VoiceBridgeApp.applyVoiceMode` / `setGain`（T02）
- 产出：
  - `MappingConfig.currentVersion == 11`
  - `VoiceTriggerRule` 新增可选字段：`toolID: String?`, `modifiers: [String]?`, `minHoldMs: Int?`, `autoProbed: Bool?`
  - `defaultVoiceRule(probes: [VoiceToolID: VoiceProbeResult]) -> VoiceTriggerRule`
  - `AppModel` 新增状态与动作：`voiceProbes`, `blackHoleStatus`, `blackHoleUpstream`, `blackHoleBusy`, `blackHoleMessage`, `activeVoiceToolID(for:)`, `reprobeVoiceTools(applyAutoProbed:)`, `selectVoiceTool(_:for:)`, `applyRecordedVoiceShortcut(_:for:)`, `refreshBlackHoleStatus()`, `installOrUpgradeBlackHole()`, `reloadBlackHoleCoreAudio()`, `checkBlackHoleUpstream()`

- [x] **步骤 1：写失败测试**（测试名 = Scenario 名）

  在 `Sources/AgentController/App/SelfTest.swift`（`config` 套件）新增测试：
  1. 「新装仅安装 Chatterfly 时开箱自动选中」：构造仅 `.chatterfly` 已安装且探测到 `right_option` + `globalVoiceEnabled=true` 的探针字典，调用 `defaultVoiceRule(probes:)`，验证 `toolID == "chatterfly"`、`keyName == "right_option"`、`minHoldMs == 300`、`autoProbed == true`；再测全部未装返回 `toolID == "custom"`；
  2. 「v10 豆包与自定义独立 App 配置无损升至 v11」：解码不含新字段的旧 `v10` JSON（`global` 为 `f13`/`tap`/`com.bytedance.inputmethod`，某 App 覆写为 `left_ctrl`/`hold`/`nil`，另一覆写为 Chatterfly 前缀），执行 `migrateConfigIfNeeded`，验证 `version == 11`，`global.toolID == "doubao"` 且原 `f13`/`tap`/前缀完好，独立 App 覆写 `toolID == "custom"` 且原 `left_ctrl`/`nil` 完好，Chatterfly 覆写 `toolID == "chatterfly"`。

- [x] **步骤 2：确认有效红**

  运行 `./build.sh && .build/AgentController --self-test config`，确认目标断言明确输出 `FAIL [config]`。

- [x] **步骤 3：最小实现**

  1. 扩展 `Contracts.swift` 中 `VoiceTriggerRule` 与 `MappingConfig.currentVersion = 11`（旧 JSON 缺省新字段零错误解码）。
  2. 在 `AppServices.swift` 实现 `migrateConfigIfNeeded` `v10 -> v11` 与 `defaultVoiceRule(probes:)`，并在 `AppServices` 启动期传入实时探测到的 Chatterfly `globalVoiceEnabled` 状态与增益初始值。
  3. 在 `AppModel.swift` 补齐语音工具探测、切换、快捷键录制落盘、BlackHole 状态检测/安装/重载/上游检查状态与方法（不阻塞主线程）。

- [x] **步骤 4：确认绿并跑快检**

  运行 `./build.sh && .build/AgentController --self-test config && bash -n scripts/*.sh`，预期全绿。

- [x] **步骤 5：提交**

  `git commit -m "feat(T05): 升级配置 v11 无损迁移、新装择优默认与 AppModel 语音/BlackHole 状态接线"`

红转绿记录：新装择优默认 + v10 -> v11 无损迁移 | 本地 swiftc 红灯 `T05_RED_FAILED=2` (`actual=10`) | 见本次 T05 提交（4 项 `ok [config]` 含旧迁移回归，`T05_GREEN_FAILED=0`）

---

### 任务 6：`KeycapSymbolsView` 与 `VoicePage` v16 三区块完整落地

**交付与验证**：创建原生苹果键帽符号视图组件 `KeycapSymbolsView`（悬浮展示完整中文名、keyCode 与精确探测路径）及单键/组合键录制按钮 `VoiceShortcutRecorderButton`；按定稿 v16 重写 `VoicePage` 三区块（实时音频信号链 + 电平表与 `-6...+18 dB` 实时增益、两行满宽内置 BlackHole 2ch 一键部署与只读上游更新卡、两行标题 + 4 品牌工具卡含官方 PNG + 键帽符号 + 重新探测/录制快捷键 + 触发方式/防短按阈值 + 动态两步对齐说明 + 按 App 独立覆盖），彻底清除所有豆包硬编码与零 Emoji。对应 MODIFIED Requirement 之 Scenario「切换语音工具卡片联动信号链、键帽与对齐说明」。

**界面还原**：
- 定稿屏与状态：`.spec-dev/2026-12-07-02-agentcontroller-v1-core/spec/assets/v1-design-v16/index.html` 中 `renderVoicePage`（第 1992–2125 行）；
- 组件映射：区块 1 `VoiceSignalChainCard`（复用 `RemoteArtwork2DView` 微缩图 + BlackHole 徽章 + `VoiceBrandLogoView` + `LevelMeterView` + 增益滑块）、区块 2 `BlackHoleStatusCard`（两行结构 + `BlackHoleManager` 实时态 + 只读上游检查，无原型模拟按钮）、区块 3 `VoiceToolStudioCard`（两行标题防断行 + 4 格品牌工具卡 + `KeycapSymbolsView` + `VoiceShortcutRecorderButton` + 动态两步说明 + 折叠按 App 覆盖）；
- 还原要点：严格零 Emoji；System Blue 仅限当前选中工具卡与主操作按钮；`KeycapSymbolsView` 展示物理符号（`⌥`/`⌃`/`⇧`/`⌘`/`F13` + 左右角标 `L`/`R`）并在悬浮时显示深色玻璃气泡（全称 + 探测来源路径）；无演示用「状态模拟」控件。

**文件**：
- 创建：`Sources/AgentController/UI/KeycapSymbolsView.swift`
- 修改：`Sources/AgentController/UI/VoicePage.swift`、`Sources/AgentController/App/SelfTest.swift`

**接口**：
- 消费：`VoiceToolDescriptor`、`VoiceShortcut`、`KeycapGlyph`、`VoiceProbeResult`（T04）；`BlackHoleManager`（T03）；`AppModel` 语音与 BlackHole API（T05）；`RemoteAssetBundle.brandLogoURL`（T01）
- 产出：
  - `struct KeycapSymbolsView: View`（`shortcut: VoiceShortcut`, `probeSource: String?`, `compact: Bool`）
  - `struct VoiceBrandLogoView: View`（`toolID: VoiceToolID`, `size: CGFloat`）
  - `struct VoiceShortcutRecorderButton: View`（捕获单修饰键或组合键，Esc 取消）
  - `VoicePage`（v16 三区块语音工作台；暴露静态自检入口 `VoicePage.selfCheck(into:)` 校验 4 工具文案零豆包硬编码、信号链摘要与零 Emoji）

- [x] **步骤 1：写失败测试**（测试名 = Scenario 名）

  在 `Sources/AgentController/App/SelfTest.swift`（`ui` 套件）新增测试「切换语音工具卡片联动信号链、键帽与对齐说明」：
  1. 校验 4 款 `VoiceToolID` 的品牌 Logo 资源路径、信号链节点标题、触发键帽符号（Chatterfly `⌥(R)`、豆包 `⌥(R)`、叭哥说 `⌃(R)`、自定义 `F13`）、防短按阈值标签与两步对齐说明随工具切换准确联动；
  2. 校验切换到非豆包工具（如 Chatterfly / 叭哥说 / 自定义）时，界面说明与链路描述中不含「豆包」硬编码残留；
  3. 校验全部新增 UI 标题、标签与提示字符串零 Emoji。

- [x] **步骤 2：确认有效红**

  运行 `./build.sh && .build/AgentController --self-test ui`，确认新测试断言输出 `FAIL [ui]`。

- [x] **步骤 3：最小实现**

  1. 实现 `Sources/AgentController/UI/KeycapSymbolsView.swift`（雕塑感 macOS 键帽芯片、左右角标、原生悬浮 tooltip/popover 展示全称+keyCode+探测路径、`VoiceBrandLogoView` 加载 `Resources/BrandLogos/*.png` 22% squircle、`VoiceShortcutRecorderButton` 经本地 `NSEvent` 监听录制单修饰键或组合键）。
  2. 按定稿 v16 重写 `Sources/AgentController/UI/VoicePage.swift` 三区块并接入 `AppModel` 实时探测、BlackHole 一键安装/升级/重载/上游检查、增益实时生效与按 App 独立覆盖。

- [x] **步骤 4：确认绿并跑快检**

  运行 `./build.sh && .build/AgentController --self-test ui && bash -n scripts/*.sh`，预期全绿。

- [x] **步骤 5：还原自查（延后至 T07 随 CI `--snapshot` 一并核对，因本地无桌面自动化权限）**

  记入执行记录，并在 T07 推送分支经 `xcode-27` 导出 `voice-light.png`、`voice-dark.png`、`voice-probed-light.png`、`voice-bh-missing-dark.png` 逐屏对照 v16 核验并修正差异。

- [x] **步骤 6：提交**

  `git commit -m "feat(T06): 落地苹果键帽符号组件与 v16 三区块 VoicePage 语音工作台"`

红转绿记录：切换语音工具卡片联动信号链、键帽与对齐说明 | `xcode-27` Run `47975442433` (`412d598`) 唯一 `FAIL [ui]` (`linked=false noDoubao=false`) | 见本次 T06 提交及 T07 完整 `xcode-27` CI 绿灯与截图验证

---

### 任务 7：`OnboardingWizard`、`HealthCheckSheet` 一键 BlackHole 升级与 CI 快照自查

**交付与验证**：将 `OnboardingWizard` 第 2 步从跳转官网下载升级为内置 `v0.7.1` 一键验签安装与自动重载 `coreaudiod` 轮询 `BlackHole2ch_UID`（第 3 步去除豆包硬编码，显示当前工具）；升级 `HealthCheckSheet` BlackHole 体检行支持版本/UID 状态展示与一键安装/升级/重载；在 `SnapshotRunner` 新增语音页（已探测 + BlackHole 未装）与首启第 2 步确定性快照，推送分支在 `xcode-27` 运行完整 CI 并下载截图逐屏自查。对应 MODIFIED Requirement 之 Scenario「首启第 2 步与体检支持一键安装并校验 BlackHole2ch_UID」。

**界面还原**：
- 定稿屏与状态：`.spec-dev/2026-12-07-02-agentcontroller-v1-core/spec/assets/v1-design-v16/index.html` 中 `onb-bh`（首启第 2 步，第 2401–2416 行）与 `renderVoicePage`；
- 还原自查入口：推送至 GitHub Actions `xcode-27` 运行 `ui-snapshots`（`.build/AgentController --snapshot snapshots`），下载 `voice-light.png`、`voice-dark.png`、`voice-probed-light.png`、`voice-bh-missing-dark.png`、`onb-2-light.png` 并用 `read_file` 逐屏核对布局、品牌 Logo、键帽符号、无截断、零 Emoji 与深浅双色对比度。

**文件**：
- 修改：`Sources/AgentController/UI/OnboardingWizard.swift`、`Sources/AgentController/UI/HealthCheckSheet.swift`、`Sources/AgentController/UI/SnapshotRunner.swift`、`Sources/AgentController/App/SelfTest.swift`

**接口**：
- 消费：`BlackHoleManager`（T03）、`AppModel.blackHoleStatus` / `installOrUpgradeBlackHole()` / `activeVoiceToolDescriptor`（T05）、`VoicePage`（T06）
- 产出：
  - `OnboardingWizard.blackHoleActionTitle(for: BlackHoleStatus) -> String`、`OnboardingWizard.pairingVoiceTip(for: VoiceToolDescriptor) -> String`
  - `HealthCheckSheet.blackHoleCheckPresentation(for: BlackHoleStatus) -> (state: ItemState, detail: String, actionTitle: String?)`
  - `SnapshotRunner.voiceSnapshotNames: [String]`

- [x] **步骤 1：写失败测试**（测试名 = Scenario 名）

  在 `Sources/AgentController/App/SelfTest.swift`（`ui` 套件）新增测试「首启第 2 步与体检支持一键安装并校验 BlackHole2ch_UID」：
  1. 验证 `OnboardingWizard.blackHoleActionTitle(for:)` 在 `.notInstalled` 返回「一键安装 BlackHole 2ch」、`.updateAvailable` 返回「一键升级至内置 v0.7.1」、`.needsReload` 返回「重载音频服务」；
  2. 验证 `OnboardingWizard.pairingVoiceTip(for:)` 对 Chatterfly/豆包/叭哥说分别展示对应工具名且对非豆包工具不含「豆包」；
  3. 验证 `HealthCheckSheet.blackHoleCheckPresentation(for:)` 对 4 种 `BlackHoleStatus` 返回准确状态、含版本号/UID 说明与一键动作标题；
  4. 验证 `SnapshotRunner.voiceSnapshotNames` 非空且包含目标语音快照名。

- [x] **步骤 2：确认有效红**

  运行 `./build.sh && .build/AgentController --self-test ui`，确认目标断言输出 `FAIL [ui]`。

- [x] **步骤 3：最小实现**

  1. 升级 `OnboardingWizard.swift` 第 2 步为内置 `v0.7.1` 一键安装/升级/重载 + 自动轮询 `BlackHole2ch_UID`，移除豆包硬编码；第 3 步提示改用 `pairingVoiceTip(for:)`。
  2. 升级 `HealthCheckSheet.swift` BlackHole 行走 `AppModel` 一键安装/重载与状态刷新。
  3. 更新 `SnapshotRunner.swift` 新增 `voice-probed-light`、`voice-bh-missing-dark` 等可控快照（隔离真实系统依赖确保 CI 确定性渲染）。

- [x] **步骤 4：确认绿并跑快检**

  运行 `./build.sh && .build/AgentController --self-test ui && bash -n scripts/*.sh`，预期全绿。

- [x] **步骤 5：还原自查**

  推送特性分支至远端触发 GitHub Actions `xcode-27` 全量 CI，下载 `ui-snapshots` 中的 `voice-light.png`、`voice-dark.png`、`voice-probed-light.png`、`voice-bh-missing-dark.png`、`onb-2-light.png` 用 `read_file` 逐屏对照 v16 核查，若有排版/截断/对比度问题就地修复后重跑确认，结果写入执行记录。

- [x] **步骤 6：提交**

  `git commit -m "feat(T07): 升级首启向导与一键体检 BlackHole 内置部署并完成语音页 CI 快照自查"`

红转绿记录：首启第 2 步与体检支持一键安装并校验 BlackHole2ch_UID | `xcode-27` Run `47976311523` (`6d98ce6`) 唯一 `FAIL [ui]` (`act=false tips=false/true health=false snap=false`) | T07 实现 `40defbd`（Run `47977105626` 全绿）+ 审查与视觉修复 `fd6f616`/`ec672d6`（Run `47980421681` 三项全绿：`test` + `package-gate` + `ui-snapshots`）

---

## 执行记录

- **工作区与分支**：`/Users/maverick/mi_remote_control/.worktrees/plan-2026-12-08-02-voice-tools-and-blackhole` · 分支 `plan/2026-12-08-02-voice-tools-and-blackhole`（基线 `2de7dc7`）
- **偏差记录**：T02 依获批 spec 更新了 `SelfTest.swift` 旧 `sessionPlan` 断言（旧断言允许 `macMic` 转发音频，已被 V1 严禁外放契约取代）。T05 依获批 spec 将 `SelfTest.swift` 中旧 `v2->v3` 精确相等与 `currentVersion == 10` 断言更新为适配 `v11`（`toolID` 非空且 `currentVersion >= 10`）。本地 CLT 缺 `SwiftUIMacros` 插件无法整编 UI，纯非 UI 模块用本地 `swiftc` 跑红绿单测，整仓与 UI 统一经 `xcode-27` CI 验证。
- **任务外发现**：本地运行 `pkgutil --check-signature` 验证负例门禁时发现 XAR `.pkg` 末尾追加垃圾字节不影响 XAR TOC 校验（仅被全文件 SHA-256 拦截），因此在 `ci.yml` 伪造哈希负例中改为翻转 `.pkg` 负载内部字节以确保 `pkgutil --check-signature` 校验和与 Apple 签名双重独立拦截。
- **还原自查记录**：
  - 首轮（Run `47977105626`）：下载检查 `voice-light.png`、`voice-dark.png`、`voice-probed-light.png`、`voice-bh-missing-dark.png`、`onb-2-light.png`、`sheet-health-light.png`、`voice-scrolled-dark.png`；定位到 1024px 窗宽下 `bh-line1` 刚性单行导致整个 `VoicePage` 左边缘被推入侧栏下方，以及 `onb-2-light`/`sheet-health-light` 沿用深色主题、`⌃R` 角标贴底边三项视觉缺陷。
  - 二轮修复后（Run `47980421681`）：用 `ViewThatFits(in: .horizontal)` 实现信号链、VU/增益条、BlackHole 第一/二行与热键操作条全断点自适应，新增 `voice-narrow-light.png`（780×580）并修正主题与键帽留白；逐屏核对全部 7 张截图确认 1120px / 1024px / 780px 深浅双色零水平溢出、零截断、零 Emoji、品牌 Logo 与苹果键帽清晰对齐 v16 定稿。
- **审查与对账**：
  - 双路只读独立审查（正确性/安全/Spec + 代码质量/规范/v16 界面还原）检出 4 高（`VoiceBridgeApp` 串行队列消除 4 处竞态与 1.2s 还麦窗、`BlackHoleManager` 封堵 root 提权 TOCTOU 与锚定 Team ID/公证/叶证书、`VoiceHotkeyProber` `CGKeyCode(exactly:)` 防越界崩溃、`AppModel.reprobeVoiceTools` `autoProbed == true` 防覆写 v10 迁移规则）、多条中危（`PCMPostprocessor` NaN 防护与 `-6...+18 dB` 钳位、上游 Release URL 仅限 HTTPS 可信域名、`package.sh`/`package-test.sh` 接入 `check-audio-assets.sh`、空 `voiceOutputDevice` 不回退扬声器、收窄豆包探测防误判桌面端、`VoiceTrigger` 跨工具保留 IME 还原与 `.tap`/`.double` 活跃会话守卫、`VoiceShortcutRecorderStateMachine` 裸 Esc 取消与多修饰键防误录、`VoiceBrandLogoView` 静态缓存、`VoicePage` 响应式折行 + 重校验状态分支 + 自定义 TIS 前缀输入框、`OnboardingWizard` 第 2 步跃迁推进）及低危细节，全部先写回归红灯再修复（`fd6f616` + `ec672d6`），最终经 `xcode-27` Run `47980421681` 三项全绿（`test` + `package-gate` + `ui-snapshots`）验证通过。
