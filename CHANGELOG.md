# 更新日志

本项目所有值得注意的变更都会记录在此文件。

格式遵循 [Keep a Changelog](https://keepachangelog.com/zh-CN/1.1.0/)，版本号遵循 [语义化版本](https://semver.org/lang/zh-CN/)。

## [1.0.0] — 2026-12-14

### 新增

- **全新品牌与小遥视觉体系**：品牌与包名正式确立为 **AgentController**（Bundle ID `com.agentcontroller.app`，固定签名证书 `AgentController Dev`），启用新版小遥应用图标、22pt macOS 菜单栏模板图标与四语言 README 视觉套件（简体中文 / English / 日本語 / 한국어）。
- **四款蓝牙遥控器全新 3D 实模与自动识别**：启用独立重建的 `RemoteStudio-20261212` 四款高精度 3D/2D 资产（小米蓝牙遥控器 2 Pro `RC003-MS`、小米蓝牙遥控器 2 `RC001-MS`、Chromecast Voice Remote `G9N9N`、Google TV Streamer Remote `GY3LE`），按 HID `VID/PID` 与 BLE DIS 自动识别并切换 SceneKit 同平面 3D 标注、2D 静态正交立绘、全屏 3D 交互预览与物理键表。
- **物理隔离的双 BLE 通道与安全输入保护**：按键通道（BLE HID `0x07`/`0x0C` + `hidutil` + `CGEventTap` + Secure Input 混合放行）与语音通道（BLE ATVV `16 kHz IMA ADPCM` + `MIC_EXTEND` 10s 长语音保活 + 内置官方原签 BlackHole 2ch `v0.7.1`）完全独立，不破坏真实键盘。
- **14 套自动跟随场景与独立语音工作台**：内置 7 款 AI Agent（Claude Code、Codex CLI、Antigravity、Antigravity CLI、Claude Desktop、ChatGPT、Pi Agent）、4 款音乐播放器（Spotify、YouTube Music、QQ 音乐、网易云音乐）及 Chrome / 飞书场景预设；支持腾讯 Chatterfly、豆包输入法、网易叭哥说与系统听写热键自动探测。
- **macOS 原生液态玻璃交互体系**：提供宽/窄双形态设置窗、非生效场景 `970×642` 独立编辑弹窗、默认仅驻留菜单栏防孤儿锁定、恒暗黑曜石菜单栏状态面板，以及四套同向动效系统浮层（窗口选择器、App 控制模式顶部灵动岛三件套、3.0s 向上红底防误触系统功能菜单、8 节点悬浮 App 轮盘）。
- **配置平滑迁移**：配置目录迁至 `~/Library/Application Support/AgentController/config.json`，首次启动支持从旧 `MiRemote/config.json` 自动只读导入；完善 `DESIGN.md` 与 `Architecture.md` 规范文档。
