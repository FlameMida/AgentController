<p align="center">
  <img src="./assets/brand-e/readme/zh-CN/hero.svg" width="100%" alt="AgentController 把蓝牙电视遥控器变成 Mac 上的单手控制器，并把遥控器麦克风接入语音输入。">
</p>

<p align="center">
  <strong>简体中文</strong> ·
  <a href="./README.en.md">English</a> ·
  <a href="./README.ja.md">日本語</a> ·
  <a href="./README.ko.md">한국어</a>
</p>

<p align="center">
  <a href="https://flamemida.github.io/AgentController/">项目官网</a> ·
  <a href="https://flamemida.github.io/AgentController/en/">English Website</a> ·
  <a href="https://github.com/FlameMida/AgentController/issues/new/choose">反馈问题</a>
</p>

<p align="center">
  <a href="#01-项目简介">项目简介</a> ·
  <a href="#02-实拍图">实拍图</a> ·
  <a href="#03-安装方法">安装方法</a> ·
  <a href="#04-功能介绍与技术介绍">功能与技术</a> ·
  <a href="#05-开源鸣谢">开源鸣谢</a> ·
  <a href="#06-贡献与反馈">贡献与反馈</a>
</p>

<p align="center">
  <code>v1.2.0</code> · <code>macOS 14+ (Apple Silicon)</code> · <code>Swift 6 原生 · 零第三方依赖</code> · <a href="./LICENSE">GPL-3.0</a> · <a href="./DESIGN.md">DESIGN.md</a> · <a href="./Architecture.md">Architecture.md</a>
</p>

---

<a id="01-项目简介"></a>
<p align="center">
  <img src="./assets/brand-e/readme/zh-CN/section-01.svg" width="100%" alt="01 项目简介：双输入端子与 BLE HID / ATVV 独立通道概览。">
</p>

**AgentController** 是一款为 macOS AI Agent 开发者打造的原生单手控制台（Bundle ID：`com.agentcontroller.app`）。它通过两条完全独立的低功耗蓝牙通道，把常见蓝牙电视遥控器直接变成桌面指令终端：

- **按键通道（BLE HID）**：方向环、确认、返回、菜单、主页与 TV 专属键按前台应用与终端 CLI 进程自动切换映射；绝不使用破坏性 HID Seize，不影响真实键盘、鼠标与媒体控制。
- **语音通道（BLE ATVV）**：按住遥控器语音键，实时接收 `16 kHz IMA ADPCM` 蓝牙音频流，经由内置官方原签 **BlackHole 2ch** 虚拟声卡直通至微信/腾讯 Chatterfly、豆包输入法、网易叭哥说或 macOS 系统听写。
- **原生轻量架构**：100% Swift 6 + SwiftUI + AppKit + SceneKit + ScreenCaptureKit 编写，零第三方闭源依赖；默认以 Accessory 模式常驻顶部菜单栏（不在 Dock 栏占空间），配合四套恒暗黑曜石液态玻璃同向动效浮层，让单手操作清晰可控。

---

<a id="02-实拍图"></a>
<p align="center">
  <img src="./assets/brand-e/readme/zh-CN/section-02.svg" width="100%" alt="02 实拍图：自动识别的四款硬件遥控器与 V1 实机界面展示。">
</p>

### 自动识别硬件矩阵（Blender 同尺度正投影）

接入蓝牙时按 HID `VID/PID` 或 BLE 设备信息服务（DIS）自动加载专属 SceneKit 3D 模型、2D 立绘与物理键表，无需手动切换型号：

<p align="center">
  <img src="./assets/brand-e/readme/hardware-lineup.png" width="100%" alt="四款自动识别的遥控器按实际尺寸比例排列，从左至右为 RC003-MS、RC001-MS、G9N9N 和 GY3LE。Blender 正投影渲染。">
</p>

| 型号 | 显示名称 | 物理尺寸（mm） | 键数 | 自动识别标记 |
| --- | --- | --- | --- | --- |
| **RC003-MS** | 小米蓝牙遥控器 2 Pro | `138.0 × 35.0 × 8.9` | 13 键 | `VID 0x2717 · PID 0x32B8` |
| **RC001-MS** | 小米蓝牙遥控器 2 | `146.5 × 37.0 × 14.3` | 13 键 | `VID 0x2717 · PID 0x32B9` |
| **G9N9N** | Chromecast 语音遥控器 | `122.0 × 38.0 × 18.0` | 15 键（含侧音量键） | `VID 0x18D1 · PID 0x9450` |
| **GY3LE** | Google TV Streamer 遥控器 | `137.0 × 38.0 × 16.0` | 15 键（含侧键与星号键） | `BLE DIS · GY3LE` |

### V1 主界面与核心页面实拍

<table>
  <tr>
    <td width="50%" valign="top">
      <img src="./assets/readme/screenshots/mapping-wide-dark.png" width="100%" alt="宽窗 1160×744 按键映射页：浮动液态玻璃侧栏、同平面 3D 标注与固定 3 槽零跳动检查器。">
      <p align="center"><sub><strong>宽窗 3D 按键映射页（1160×744）</strong><br>硬件自动识别护照、两行场景模式卡、同平面 3D 标注与固定 3 槽检查器</sub></p>
    </td>
    <td width="50%" valign="top">
      <img src="./assets/readme/screenshots/mapping-narrow-dark.png" width="100%" alt="窄窗 800×816 映射页：左侧 172px 3D 底座与右侧 2 列 13 键零滚动全键矩阵。">
      <p align="center"><sub><strong>独立窄窗布局（&lt; 960px 断点）</strong><br>184px 窄侧栏、172px 3D 底座 + 2 列全键零滚动矩阵 + 底部满宽检查器</sub></p>
    </td>
  </tr>
  <tr>
    <td width="50%" valign="top">
      <img src="./assets/readme/screenshots/fullscreen-3d-dark.png" width="100%" alt="全屏 3D 交互预览：恒暗黑曜毛玻璃幕布、360 度旋转、4 视角预设与 3 槽底栏。">
      <p align="center"><sub><strong>全屏 3D 交互预览</strong><br>恒暗毛玻璃幕布、178px 宽标注、4 视角预设、空白短点或 Esc 快速退出</sub></p>
    </td>
    <td width="50%" valign="top">
      <img src="./assets/readme/screenshots/profiles-modal-dark.png" width="100%" alt="非生效场景独立编辑弹窗（970×642）：独立编辑 Spotify 场景而不影响主映射页 Claude Code。">
      <p align="center"><sub><strong>非生效场景独立编辑弹窗（970×642）</strong><br>在独立弹窗中编辑 Spotify 等任意非生效场景，零污染当前生效主映射页</sub></p>
    </td>
  </tr>
  <tr>
    <td width="50%" valign="top">
      <img src="./assets/readme/screenshots/voice-studio-dark.png" width="100%" alt="语音工作台：实时音频链路、内置 BlackHole 2ch v0.7.1 原签状态与 4 款语音输入法自动探测。">
      <p align="center"><sub><strong>语音工作台与音频链路监控</strong><br>内置官方原签 BlackHole 2ch v0.7.1 与 4 款输入法热键自动同步</sub></p>
    </td>
    <td width="50%" valign="top">
      <img src="./assets/readme/screenshots/general-permissions-dark.png" width="100%" alt="通用设置页：硬件护照、默认开启的不在 Dock 栏常驻开关与 4 项系统权限实时授权复查卡。">
      <p align="center"><sub><strong>通用页 · 硬件护照与 4 项实时权限授权卡</strong><br>默认仅驻留菜单栏防孤儿锁定，随时查看并一键跳转复查全部 4 项系统权限</sub></p>
    </td>
  </tr>
</table>

### 菜单栏黑曜玻璃与四套同向动效系统浮层

<table>
  <tr>
    <td width="50%" valign="top">
      <img src="./assets/readme/screenshots/menubar-obsidian-dark.png" width="100%" alt="恒暗黑曜石液态玻璃菜单栏面板（324pt）：含遥控器实图、实时电量、独立当前启用场景行与语音模式切换。">
      <p align="center"><sub><strong>恒暗黑曜石液态玻璃菜单栏面板（324pt）</strong><br>含真实型号微缩图、实时电量与独立「当前启用场景」直达入口</sub></p>
    </td>
    <td width="50%" valign="top">
      <img src="./assets/readme/screenshots/overlay-window-picker-dark.png" width="100%" alt="窗口选择器浮层：默认预选上一窗口、蓝色焦点环滑移与一次性屏幕录制升级提醒。">
      <p align="center"><sub><strong>窗口选择器（跨桌面与最小化窗口）</strong><br>默认预选上一窗口，支持原生结构卡并在授权屏幕录制后静默升级实图</sub></p>
    </td>
  </tr>
  <tr>
    <td width="50%" valign="top">
      <img src="./assets/readme/screenshots/overlay-control-island-dark.png" width="100%" alt="App 控制模式顶部灵动岛三件套：顶部 4 键速查灵动岛、右下角浮标与底部暗色提示条。">
      <p align="center"><sub><strong>App 控制模式顶部灵动岛三件套</strong><br>顶部 4 键速查灵动岛、右下角可穿点浮标与底部暗色提示条</sub></p>
    </td>
    <td width="50%" valign="top">
      <img src="./assets/readme/screenshots/overlay-system-menu-hold-dark.png" width="100%" alt="系统功能菜单：3×3 原生 SF Symbols 网格与高危安全区 3.0 秒自下而上红色填满确认。">
      <p align="center"><sub><strong>系统功能菜单（3.0s 向上红底防误触确认）</strong><br>退出 App / 锁定屏幕 / 显示器睡眠需持续按住 OK 或左键 3 秒填满执行</sub></p>
    </td>
  </tr>
</table>

<p align="center">
  <img src="./assets/readme/screenshots/overlay-app-wheel-dark.png" width="76%" alt="8 节点悬浮液态玻璃 App 轮盘：无外围矩形框、最短弧连续旋转指示点与 172px 磨砂中心透镜。">
  <br>
  <sub><strong>8 节点悬浮液态玻璃 App 轮盘</strong> · 纯悬浮圆形轨道（无外框），方向环最短弧连续旋转切换最近使用的 8 个核心应用</sub>
</p>

---

<a id="03-安装方法"></a>
<p align="center">
  <img src="./assets/brand-e/readme/zh-CN/section-03.svg" width="100%" alt="03 安装方法：遥控器配对、获取与构建应用、权限授权及可选 BlackHole 驱动安装。">
</p>

<p align="center">
  <img src="./assets/brand-e/readme/zh-CN/install-path.svg" width="100%" alt="安装流程图：蓝牙配对 -> 安装或构建 AgentController.app -> 授予辅助功能/输入监控/蓝牙权限 -> 按需安装内置 BlackHole 2ch。">
</p>

### 系统要求

- **操作系统**：macOS 14.0（Sonoma）或更高版本（原生适配 macOS 26/27 液态玻璃，低版本与「降低透明度」自动回退高对比材质）
- **蓝牙硬件**：小米蓝牙遥控器 2 Pro（RC003-MS）、小米蓝牙遥控器 2（RC001-MS）、Chromecast 语音遥控器（G9N9N）或 Google TV Streamer 遥控器（GY3LE）；其他标准 HID Consumer 遥控器自动降级为通用键表
- **源码编译依赖**：macOS Apple Silicon（`arm64`）与 Xcode（Swift 6 SDK 及 `SwiftUIMacros` 插件），零第三方包管理器依赖

### 方式 A：下载预构建发布包（推荐）

1. 前往 [GitHub Releases](https://github.com/FlameMida/AgentController/releases) 下载最新的 `AgentController-1.2.0.zip` 或 `.dmg`，将 `AgentController.app` 拖入 `/Applications`。
2. 在 macOS「系统设置 → 蓝牙」配对你的蓝牙遥控器（小米遥控器长按「主页 + 返回」约 3 秒进入配对态；Google 遥控器长按「返回 + 主页」）。
3. 启动 `AgentController`，跟随首次引导依次授予 **蓝牙**、**输入监控** 与 **辅助功能** 权限（后续可随时在「通用 → 系统权限与授权」查看状态并一键复查）。
4. 如需使用遥控器麦克风进行语音输入，在引导或「语音」页面点击一键安装内置官方原签 **BlackHole 2ch v0.7.1** 虚拟声卡。

### 方式 B：从源码构建与固定证书打包

> **为什么要先运行 `scripts/setup-signing.sh`？**
> macOS 的 TCC 权限（辅助功能 / 输入监控）依赖代码签名的 Designated Requirement 锚定。使用固定自签证书 `AgentController Dev` 打包后，后续每次重编译都会自动延续已有授权，无需反复重新勾选权限；`scripts/package.sh` 严禁静默回退 ad-hoc 签名。

```bash
# 1. 克隆仓库
git clone https://github.com/FlameMida/AgentController.git
cd AgentController

# 2. 调试构建与全量内置自检（不使用 swift build）
./build.sh
.build/AgentController --self-test

# 3. 一次性创建固定签名证书「AgentController Dev」（按终端提示设为始终信任）
./scripts/setup-signing.sh

# 4. 构建 Release 正式包、签名校验并产出 dist/AgentController.app
./scripts/package.sh
./scripts/package-lint.sh

# 5. 安装到应用程序目录并启动
cp -R dist/AgentController.app /Applications/
open /Applications/AgentController.app
```

<details>
<summary>开发调试常用命令（UI 预览 / 环境体检 / 快照生成）</summary>

```bash
.build/AgentController --ui-preview                                   # 仅打开设置窗，不接管硬件与蓝牙
.build/AgentController --doctor                                       # 终端输出完整环境体检报告
.build/AgentController --self-test mapping                            # 仅运行单个自检套件
.build/AgentController --snapshot /tmp/snaps --snapshot-preset readme # 生成暗色黑曜展台精选截图
```

</details>

---

<a id="04-功能介绍与技术介绍"></a>
<p align="center">
  <img src="./assets/brand-e/readme/zh-CN/section-04.svg" width="100%" alt="04 功能介绍与技术介绍：双 BLE 通道架构、自动跟随场景与语音输入拓扑。">
</p>

### 4.1 物理隔离的双 BLE 通道架构

<p align="center">
  <img src="./assets/brand-e/readme/zh-CN/ble-channels.svg" width="100%" alt="双 BLE 通道架构图：上方 HID 按键通道经 hidutil 与 CGEventTap 到 MappingEngine，下方 ATVV 语音通道经 16kHz IMA ADPCM 与 AudioBridge 精确写入 BlackHole2ch_UID。">
</p>

- **按键**：BLE HID（`0x07` + `0x0C`）→ `hidutil` 重映射 → `CGEventTap` / 安全输入原生保护 → `MappingEngine` → 前台应用的操作。
- **语音**：ATVV GATT（`AB5E000x`）→ `16 kHz IMA ADPCM` 解码 → `AudioBridge` → `BlackHole 2ch v0.7.1` → 语音输入。`AudioBridge` 精确绑定 `BlackHole2ch_UID`，驱动缺失或切回 Mac 麦时立即停转，绝不回退扬声器外放。

### 4.2 自动跟随场景与独立语音工作台

<p align="center">
  <img src="./assets/brand-e/readme/zh-CN/scene-voice-map.svg" width="100%" alt="场景与语音映射拓扑图：上层 7 款 AI Agent 与 4 款音乐播放器自动跟随前台切换，下层 4 款语音输入法独立于场景并支持热键自动探测。">
</p>

| 能力维度 | V1 实装能力说明 |
| --- | --- |
| **14 套内置智能场景** | 7 款 AI Agent（Claude Code、Codex CLI、Antigravity、Antigravity CLI、Claude Desktop、ChatGPT、Pi Agent）+ 4 款音乐播放器（Spotify、YouTube Music、QQ 音乐、网易云音乐）+ Chrome / 飞书 + 全局基线。终端内前台进程（如 `claude`、`codex`）实时自动匹配，切离自动恢复。 |
| **三槽单手防误触模型** | 每个按键固定展示「日常直按 / 长按动作 / TV 专属模式」三个主槽位，搭配暖琥珀 `6px` 实心点精准标识当前场景覆盖；生效场景支持一键显式禁用继承槽位或直达全局编辑，非生效场景可在 `970×642` 独立弹窗编辑且不打断当前前台映射。 |
| **Secure Input 安全防误触保护** | 密码框或终端 `sudo` 触发 macOS 内核安全输入时，保留方向键、OK 与音量±（Google 遥控器含静音）原生可用，其余中转键与语音键自动静默防泄漏、同步退出非基础态并阻断语音触发，同时在屏底弹出非抢焦可用键提示条；可在通用页一键切换。 |
| **ATVV 长语音自动保活** | 支持 `MIC_EXTEND` 每 10 秒向遥控器续期，避免 15–30 秒强制断麦，单次最长 5 分钟安全自动停麦；自动探测腾讯 Chatterfly、豆包输入法、网易叭哥说与系统听写本地快捷键配置。 |
| **AI Agent Hooks 审批联动** | 内置本地 Unix Domain Socket（`events.sock`），支持按需写入 `~/.claude/settings.json` Hooks 在工具等待审批时角落非抢焦提醒，同时服务多实例单键唤窗；绝不在启动时偷偷改写用户外部配置。 |
| **四套同向动效系统浮层** | 窗口选择器（`matchedGeometryEffect` 焦点滑移 + 授权屏幕录制后 `ScreenCaptureKit` 无缝升级实图）、App 控制模式顶部灵动岛三件套、系统功能菜单（3×3 + 高危 `3.0s` 向上红底填满确认，蓝牙断连/休眠即刻取消）与 8 节点悬浮液态玻璃 App 轮盘。 |
| **防孤儿常驻与权限复查** | 默认启用 `LSUIElement=true` 仅驻留顶部菜单栏，开启后自动锁定菜单栏图标防止失联；通用页内随时查看辅助功能、输入监控、蓝牙与屏幕录制（可选）实时状态并一键跳转系统设置。 |

完整模块分层与设计系统规范请分别查阅 [Architecture.md](./Architecture.md) 与 [DESIGN.md](./DESIGN.md)。

---

<a id="05-开源鸣谢"></a>
<p align="center">
  <img src="./assets/brand-e/readme/zh-CN/section-05.svg" width="100%" alt="05 开源鸣谢：AgentController GPL-3.0、MiRemote MIT 与 BlackHole 2ch GPL-3.0 协议与致谢。">
</p>

| 项目 / 组件 | 许可证 | 说明与归属 |
| --- | --- | --- |
| **AgentController** | [GNU GPL v3.0](./LICENSE) | 本项目全部源代码、3D 资产清单、构建打包脚本与界面实现均以 GPL-3.0 开源。 |
| **MiRemote** | [MIT License](./THIRD_PARTY_LICENSES.md) | 初始原型架构与早期蓝牙 HID / ATVV 探索源自 MiRemote 项目，完整 MIT 版权与许可文本已保留于 [THIRD_PARTY_LICENSES.md](./THIRD_PARTY_LICENSES.md)。 |
| **BlackHole 2ch (`v0.7.1`)** | [GNU GPL v3.0](https://github.com/ExistentialAudio/BlackHole) | 由 Existential Audio Inc. 开发的 macOS 零延迟虚拟音频环回驱动。本项目内置其未经修改、带有 Apple Developer ID 签名与公证的官方 `.pkg` 安装包，并在打包及运行前强制执行 `pkgutil --check-signature` 与 SHA-256 校验。 |

> 本项目提及的所有第三方硬件型号、软件名称及内置品牌图标均为各自权利人的商标或财产，仅用于硬件自动识别与场景联动标识。

---

<a id="06-贡献与反馈"></a>
<p align="center">
  <img src="./assets/brand-e/readme/zh-CN/section-06.svg" width="100%" alt="06 贡献与反馈：Issue 反馈、Pull Request 协作与安全漏洞私密通报。">
</p>

欢迎为 AgentController 补充更多蓝牙遥控器型号（`.usdz` / 2D 立绘 / 键表）、新的 AI Agent 场景预设、语音输入法热键探测器或修复任何问题：

- **提交 Bug 或需求建议**：请通过 [GitHub Issues](https://github.com/FlameMida/AgentController/issues) 提交，附上 macOS 版本、遥控器型号以及 `.build/AgentController --doctor` 的诊断输出。
- **参与代码贡献**：请阅读 [CONTRIBUTING.md](./CONTRIBUTING.md) 与 [CODE_OF_CONDUCT.md](./CODE_OF_CONDUCT.md)。提交 PR 前请确认 `./build.sh && .build/AgentController --self-test`、脚本语法 `bash -n scripts/*.sh` 与资产门禁 `bash scripts/check-readme-assets.sh` 全部通过。
- **报告安全漏洞**：请勿公开披露未修复的安全问题，请通过 [SECURITY.md](./SECURITY.md) 指引的私密 Security Advisories 通道联系维护者。
