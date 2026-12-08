# 多语音工具解耦、热键自动探测与 BlackHole 内置安装更新 设计

## 目标与成功标准

> 原始需求：见总路线图 [.spec-dev/roadmaps/2026-12-07-01-miremote-v2-overhaul.md](../../roadmaps/2026-12-07-01-miremote-v2-overhaul.md) 子项目 #3（及原始需求第 2、3 项与 2026-12-07 定稿补充）。

彻底解耦 AgentController 对豆包输入法的硬编码，支持自由选择腾讯 Chatterfly、豆包输入法、网易叭哥说及其他输入法/系统听写并自动探测本机触发热键（以苹果按键符号与悬浮全称展示）；同时随包内置官方原签公证版 BlackHole 2ch `v0.7.1` `.pkg`，实现单次提权验签安装、上游发版依赖检测工作流，以及基于 `BlackHole2ch_UID` 精确绑定、严禁回退 Mac 扬声器外放的音频硬隔离。

**成功标准**：
1. 音频通路严格按 CoreAudio Device UID `BlackHole2ch_UID` 绑定输出与临时默认输入；当 BlackHole 不可用，或语音模式处于 `Mac 麦克风` / `关闭` 时，绝不向 Mac 默认扬声器转发任何 PCM 音频，且模式切换立即生效、增益滑块实时作用于 `PCMPostprocessor`。
2. 仓库纳入官方原签 `Resources/AudioDrivers/BlackHole2ch.pkg`（`v0.7.1`，103 KB）与锁定清单 `blackhole.json`，`package.sh` / `package-test.sh` / `package-lint.sh` 校验 SHA-256 与 Apple Developer ID Installer 签名（含缺包/篡改负例门禁）；`BlackHoleManager` 支持本地双验签后单次提权安装与 `coreaudiod` 重载，另配 GitHub Actions 上游检测工作流自动校验新版并提 PR（发版由维护者决定），客户端仅做只读上游版本提示。
3. 多语音工具与组合快捷键链路完整运行：支持腾讯 Chatterfly、豆包输入法、网易叭哥说与自定义/系统听写，按不同工具应用独立 `minHoldMs`，Chatterfly 全局语音开启时免切 TIS 直发；热键探测器正确解析实测 Chatterfly plist、系统听写 ID 164 及豆包/叭哥说候选配置并在缺失时明确标示回退状态；配置 `v10 -> v11` 无损迁移，新装按本机已装工具择优默认。
4. `VoicePage` 按定稿 v16 落地三区块（信号链与电平增益、两行 BlackHole 卡、4 品牌工具卡含 `Resources/BrandLogos/` 官方 PNG、苹果按键符号键帽与悬浮详情、重新探测与快捷键录制、按 App 覆盖），`OnboardingWizard` 第 2/3 步与 `HealthMonitor` / `HealthCheckSheet` 同步升级并清除豆包硬编码；GitHub Actions `xcode-27` 全量 CI（编译、`--self-test`、`package-lint`、`--snapshot`）全绿，零 Emoji。

## 非目标

- **不改造设置窗双形态壳（`1160x744` / `800x816` 窄窗）、侧栏、菜单栏「当前启用场景」行、通用页「不在 Dock 栏常驻」或 4 套系统浮层** —— 归属总路线图子项目 #5。
- **不新增 7 款 AI Agent 与 4 款音乐播放器场景预设** —— 归属总路线图子项目 #4（本子项目提前建立 `Resources/BrandLogos/` 存放 3 个语音工具 PNG 供 #4 复用）。
- **不在客户端运行时静默下载或安装未经发版锁定的外部 BlackHole 二进制** —— 上游版本更新统一经 PR 审核并由发版依赖决定。
- **不可接受的结果**：
  1. BlackHole 缺失、卸载、或切换至 `Mac 麦克风` / `关闭` 时，遥控器语音从 Mac 扬声器外放。
  2. 系统同时装有 `BlackHole 16ch` 与 `2ch` 时误绑 `16ch`。
  3. 未通过 SHA-256 与 Apple Developer ID Installer（`Q5C99V536K`）校验的 `.pkg` 被提交给系统 `installer`。
  4. 配置升级 `v10 -> v11` 覆盖或抹掉用户既有的 `voiceProfiles` 按键/模式/前缀设置。
  5. 任何新增或修改的代码文案、日志或界面出现 Emoji。

## 关键决策

- **BlackHole 分发与上游更新（用户明确决定）**：随仓库纳入官方原签 `Resources/AudioDrivers/BlackHole2ch.pkg` + `blackhole.json`（锁定版本 `0.7.1`、SHA-256 `57b540f27a3e29c37e310e01bee0fdfab76733087e47f997ef9dccf851400dcf`、Team ID `Q5C99V536K`、`BlackHole2ch_UID`），打包时随包分发并更新 `THIRD_PARTY_LICENSES.md` 附 BlackHole GPL-3.0 声明；新增 `scripts/update-blackhole.sh` 与 `.github/workflows/blackhole-upstream.yml` 定时检测 `ExistentialAudio/BlackHole` 新 Release、验签并提 PR；客户端仅安装内置版并提供只读「检查上游更新」提示。
- **默认工具择优与配置迁移 `v10 -> v11`（用户明确决定）**：全新安装探测本机工具按 `chatterfly > doubao > bageshuo > custom` 择优预选并填入探测热键（全部未装选 `custom`）；老配置升级 `v10 -> v11` 仅依现有 `imeBundlePrefix` 推断并补齐 `toolID`，绝不改写已有 `keyName` / `mode` / `imeBundlePrefix`。
- **UI 范围与定稿边界（用户明确决定）**：`VoicePage` 与首启第 2 步采纳用户已批准的 `.spec-dev/2026-12-07-02-agentcontroller-v1-core/spec/assets/v1-design-v16/index.html`（`renderVoicePage` 与 `onb-bh`），100% 原生 SwiftUI + AppKit + `Resources/BrandLogos/{chatterfly,doubao,bageshuo}.png`；移除原型中的演示模拟开关，全部接入真实 `BlackHoleManager` 与 `VoiceHotkeyProber` 状态（仅 `--snapshot` 注入可控测试态）。
- **语音工具触发细节（代理工程选择）**：
  - Chatterfly 若探测到 `keyVoiceEnableGlobalVoice == "1"`，默认免切 TIS 直发全局热键；为 `"0"` 时切 TIS `com.tencent.inputmethod.chatterfly` 并 4 秒后还原。
  - 网易叭哥说未检出本地配置文件时默认回退 `RightControl`（对齐 `DESIGN.md` 第 317 行并规避 macOS 合成 `Fn` 事件不稳定），同时支持录制任意单键/组合键。
  - 保留 CLI `--doubao` 作为 `--voice-trigger` 的兼容别名，不破坏已有命令行调试脚本。
- **关键跨模块接口契约**：
  - `AudioBridge(target: AudioOutputTarget)`：`.deviceUID("BlackHole2ch_UID")` 为默认；目标不可用时 `streamStarted` 记错日志且引擎不启动（绝不回退默认输出），提供 `stopImmediately()` 供模式切换即时切断。
  - `VoiceBridgeApp.sessionPlan(forwardAudio:triggerVoiceTool:suspended:)`：返回 `(switchMic: Bool, trigger: Bool, forwardAudio: Bool)`；仅 `forwardAudio && !suspended` 才允许切默认输入与启动 `AudioBridge`。
  - `VoiceHotkeyProber.probeAll(env: ProbeEnvironment)`：`ProbeEnvironment` 注入 `homeDir` / `applicationsDir` / `inputMethodsDir` / `installedTISBundleIDs`，纯只读返回 `[VoiceToolID: VoiceProbeResult]`。
  - `BlackHoleManager.inspect()` / `installBundled()` / `checkUpstreamRelease()`：安装前双校验 SHA-256 + `pkgutil --check-signature`，失败直接返回 `.verificationFailed(String)`，绝不弹密码框。

## ADDED Requirements

### Requirement: 音频路由精确绑定 BlackHole2ch_UID 且严禁回退 Mac 扬声器
系统 SHALL 在默认语音输出与临时默认麦克风切换时精确按 CoreAudio Device UID `BlackHole2ch_UID` 查找设备；当目标设备不存在、或语音模式为 `Mac 麦克风` / `关闭` 时，系统 SHALL 禁止向系统默认输出播放任何 PCM 样本，并在模式切换离 `遥控器麦克风` 时立即中止在途音频转发。

#### Scenario: BlackHole 未安装时启动语音流不外放
- **GIVEN** 系统音频设备列表中不存在 `BlackHole2ch_UID`（仅存在内置扬声器）
- **WHEN** `AudioBridge` 绑定 `.deviceUID("BlackHole2ch_UID")` 并收到 `streamStarted` 与 PCM 样本
- **THEN** 引擎拒绝启动、不向系统默认输出写入音频，并记录目标设备不可用日志

#### Scenario: 系统并存 BlackHole 16ch 与 2ch 时精确命中 2ch
- **GIVEN** 系统同时存在 `BlackHole16ch_UID`（名 `BlackHole 16ch`）与 `BlackHole2ch_UID`（名 `BlackHole 2ch`）
- **WHEN** `CoreAudioDevices` 与 `DefaultInput` 解析默认虚拟声卡
- **THEN** 两者均精确命中 `BlackHole2ch_UID`，不误选 `BlackHole16ch_UID`

#### Scenario: 切至 Mac 麦克风或关闭模式立即切断转发
- **GIVEN** `VoiceBridgeApp` 处于 `macMic` 或 `off` 模式（或从 `remoteMic` 实时切换过去）
- **WHEN** 遥控器上报 ATVV `AUDIO_START` 与音频帧
- **THEN** `macMic` 仅触发目标语音工具热键且 `switchMic == false`、`forwardAudio == false`；`off` 全部为 `false`；切换瞬间在途音频流立即停止

#### Scenario: 语音输入增益实时热更新
- **GIVEN** 用户在 `VoicePage` 将输入增益调至 `+6 dB`
- **WHEN** 下一批或下一次语音会话解码 PCM 帧
- **THEN** `VoiceBridgeApp` 内 `PCMPostprocessor` 应用 `+6 dB` 增益而非固定 `0 dB`

### Requirement: BlackHole 2ch 官方原签 .pkg 随包内置、双验签一键安装与上游检测
系统 SHALL 随包分发由 `Resources/AudioDrivers/blackhole.json` 锁定的官方原签 `BlackHole2ch.pkg`（`v0.7.1`），在打包门禁与运行时安装前均校验 SHA-256 与 Apple Developer ID Installer 签名（Team ID `Q5C99V536K`），并通过单次管理员授权完成安装与 `coreaudiod` 重载；仓库 SHALL 提供上游新版本检测与自动 PR 工作流，客户端 SHALL 仅以只读方式提示上游新版而不自行下载外部包。

#### Scenario: 打包门禁拦截缺失或篡改的 BlackHole .pkg
- **GIVEN** `dist/AgentController.app/Contents/Resources/AudioDrivers/` 中删除或篡改 `BlackHole2ch.pkg`
- **WHEN** 运行 `scripts/check-audio-assets.sh` 或 `scripts/package-lint.sh`
- **THEN** 校验以非零退出码硬失败，明确报告缺失或 SHA-256/签名不匹配

#### Scenario: 运行时安装前双验签失败拒绝提权
- **GIVEN** 包内 `BlackHole2ch.pkg` 的 SHA-256 与 `blackhole.json` 不符或 `pkgutil --check-signature` 未命中 `Developer ID Installer: Existential Audio Inc. (Q5C99V536K)`
- **WHEN** 调用 `BlackHoleManager.installBundled()`
- **THEN** 立即返回 `.verificationFailed`，绝不唤起 `osascript` 管理员授权弹窗

#### Scenario: 语义版本比对准确区分四态
- **GIVEN** `blackhole.json` 锁定版本为 `0.7.1`
- **WHEN** 本机驱动分别处于「未装」「已装 `0.6.1`」「已装 `0.7.1` 但 CoreAudio 未暴露 `BlackHole2ch_UID`」「已装 `0.7.1` 且 UID 双向就绪」
- **THEN** `BlackHoleManager.inspect()` 分别返回 `.notInstalled`、`.updateAvailable`、`.needsReload`、`.ready`

#### Scenario: 只读检查上游更新不静默下载二进制
- **GIVEN** GitHub Releases API 返回 `tag_name = "v0.8.0"` 且内置版本为 `0.7.1`
- **WHEN** 用户点击「检查上游更新」
- **THEN** 界面显示上游新版提示与发版说明（可外链查看 Release），不发起任何 `.pkg` 下载或安装动作

### Requirement: 多语音工具解耦、自动热键探测与苹果按键符号展示
系统 SHALL 支持腾讯 Chatterfly、豆包输入法、网易叭哥说与自定义/系统听写四类语音工具，自动扫描各工具本机配置文件与系统听写设置并转换为结构化 `VoiceShortcut` 与苹果键帽符号（含左右修饰角标与悬浮完整名称/探测路径），同时支持录制自定义单键或组合快捷键。

#### Scenario: 探测本机 Chatterfly UserPreferences.plist
- **GIVEN** fixture 目录含 `ChatterflyPY/UserPreferences.plist`（`kSwitchUserId = "1"`）与 `ChatterflyPY.users/00000001/UserPreferences.plist`（`YBSpeechShortcut_voice.keyNames = ["RightOption"]`，`keyVoiceEnableGlobalVoice = "1"`）
- **WHEN** `VoiceHotkeyProber.probe(.chatterfly, env:)` 执行
- **THEN** 返回 `.probed`、`VoiceShortcut(keyName: "right_option", modifiers: [])`、`globalVoiceEnabled == true`，键帽渲染为 `⌥` 带角标 `R`，悬浮文案含 `Right Option` 与精确 plist 路径；语音触发时免切 TIS 直接合成右 Option

#### Scenario: 探测 macOS 系统听写 SymbolicHotKeys ID 164
- **GIVEN** fixture 的 `com.apple.symbolichotkeys.plist` 中 ID `164` 为 `enabled = true`、`type = "modifier"`、`parameters = [262144, 4294705151]`
- **WHEN** `VoiceHotkeyProber.probe(.custom, env:)` 执行
- **THEN** 返回 `.systemDictation`、`keyName = "left_ctrl"`、`mode = "double"`，键帽显示 `⌃` 并在悬浮中注明来自 `com.apple.symbolichotkeys.plist (ID 164)`

#### Scenario: 工具未安装或无配置时显式标示默认回退
- **GIVEN** 本机未安装豆包输入法与网易叭哥说，对应配置文件均不存在
- **WHEN** `VoiceHotkeyProber.probeAll(env:)` 执行
- **THEN** 豆包返回 `.defaultFallback`（`right_option`）、叭哥说返回 `.defaultFallback`（`right_ctrl`），状态文案明确告知未检出配置而非伪装已探测

#### Scenario: 组合快捷键的键帽格式化与事件合成
- **GIVEN** 用户录制或探测到 `VoiceShortcut(keyName: "space", modifiers: ["left_option"])`
- **WHEN** 渲染键帽并执行语音触发
- **THEN** 键帽显示 `[⌥(L)][Space]` 且悬浮展示完整按键名；触发器以带 `.maskAlternate`（含左设备位 `0x20`）与 `SyntheticEventMarker` 的 `CGEvent` 正确合成按下与释放

### Requirement: 全新安装择优默认与 v10 -> v11 无损配置迁移
系统 SHALL 在全新生成配置时按本机实测已安装语音工具优先级（`Chatterfly > 豆包 > 叭哥说 > 自定义/系统听写`）预选默认工具与探测热键；老版本配置升级至 `v11` 时 SHALL 按既有 `imeBundlePrefix` 推断并补齐 `toolID`，严禁改写用户已配置的触发键、模式或前缀。

#### Scenario: 新装仅安装 Chatterfly 时开箱自动选中
- **GIVEN** 探测结果仅 `.chatterfly` 的 `installed == true` 且探测到 `right_option`
- **WHEN** 生成默认全局 `VoiceTriggerRule`
- **THEN** 默认规则 `toolID == "chatterfly"`、`keyName == "right_option"`、`minHoldMs == 300`

#### Scenario: v10 豆包与自定义独立 App 配置无损升至 v11
- **GIVEN** 既有 `v10` 配置含 `global`（`keyName = "f13"`, `mode = "tap"`, `imeBundlePrefix = "com.bytedance.inputmethod"`）与某 App 覆写（`keyName = "left_ctrl"`, `imeBundlePrefix = nil`）
- **WHEN** 执行 `migrateConfigIfNeeded`
- **THEN** 升级后 `version == 11`，`global.toolID == "doubao"` 且保留 `f13`/`tap`/`com.bytedance.inputmethod`，App 覆写 `toolID == "custom"` 且保留 `left_ctrl`/`nil`

## MODIFIED Requirements

### Requirement: 语音页、首启引导与健康体检全面去豆包硬编码并接入一键 BlackHole 部署（取代旧版仅支持豆包与外链下载的行为）
`VoicePage`、`OnboardingWizard`（第 2/3 步）与 `HealthMonitor` / `HealthCheckSheet` SHALL 呈现与当前选中语音工具动态一致的文案与两步对齐说明，并在界面与体检中直接提供内置 BlackHole 2ch 一键安装/升级/重载入口与 `VoicePage` 三区块（信号链与实时增益、两行 BlackHole 卡、4 品牌工具卡与符号键帽/重新探测/录制快捷键/按 App 覆盖），严格零 Emoji。

#### Scenario: 切换语音工具卡片联动信号链、键帽与对齐说明
- **GIVEN** 用户打开 `VoicePage`
- **WHEN** 在 4 品牌工具卡之间切换（腾讯 Chatterfly / 豆包输入法 / 网易叭哥说 / 其他输入法）
- **THEN** 顶部信号链末端图标与工具名、热键符号键帽与悬浮详情、防短按阈值与两步对齐说明同步切换，且全程无「豆包」硬编码残留与零 Emoji

#### Scenario: 首启第 2 步与体检支持一键安装并校验 BlackHole2ch_UID
- **GIVEN** 系统未安装 BlackHole 2ch
- **WHEN** 用户打开首启向导第 2 步或一键体检
- **THEN** 显示随包内置 `v0.7.1` 一键安装按钮（无需跳外链浏览器下载）；安装完成后自动轮询 `BlackHole2ch_UID` 亮绿灯推进
