# 更新日志

本项目所有值得注意的变更都会记录在此文件。

格式遵循 [Keep a Changelog](https://keepachangelog.com/zh-CN/1.1.0/)，版本号遵循 [语义化版本](https://semver.org/lang/zh-CN/)。

## [1.1.0] — 2026-12-25

### 新增

- **统一「按住 OK 组合」与组合速查浮层**：合并旧版 `ok.gesture` 与 `layers["1"]` 为统一的全键「按住 OK 组合」（配置自动迁移至 v13，排除 OK 自身，独立区分 OK 单击 / 双击 / 长按 / 组合），按住 OK 达阈值时弹出非抢焦液态玻璃浮层提示全部已绑定组合键并实时高亮触发项。
- **教程浮层方向键导航**：长按主页键呼出的按键映射速查浮层支持方向键上下循环高亮滚动（带按住加速）与左右切换当前场景 / 全局默认（全局视图支持翻页）。
- **窗口选择器实时预览刷新**：首轮截屏避开切窗动画过渡帧，开启期间按 650ms 周期实时刷新当前焦点与相邻窗口画面。
- **语音工具安装状态检测**：语音页与首次配置向导严格检测本机输入法 / 应用真实安装状态，未安装工具跳过快捷键探测并置灰禁用，支持一键重新检测。

### 修复

- **语音输入音频链路与防误触**：进入语音输入时从 AirPods 等外接输入自动切至 BlackHole 2ch（带 CoreAudio 切换校验与稳定窗）并在结束后可靠还原；默认长按阈值优化为 `450ms`、语音键默认长按触发并增加实体键短按取消门控；实体语音键松开与音频流空闲超时主动 `MIC_CLOSE`、重置 `AudioEngine` 并提高 Chatterfly 最短按住阈值至 `600ms`，修复系统麦克风常亮不退出问题。
- **短按 TV 进控制模式与映射页实时回显**：修复启动阶段 `keyMapper` 回调异步排队导致的接线丢失，恢复短按 TV 进/出 App 控制模式与按键映射页实时按下高亮。
- **文本宏防输入法串字**：常规文本宏切换独立事件源并改用 `keyboardSetUnicodeString`（保留回车与制表为虚拟键码），解决中文输入法（如 Chatterfly）下字母数字混排串字重排问题；安全输入环境保持 ANSI 键码并放行音量键宏路由。
- **液态玻璃浮层与系统透明度联动**：移除 `.glassEffect` 底层不透明深色底框与重叠阴影，补齐所有无边框面板透明阴影缓冲区，修复杂色矩形暗框并实时跟随系统「降低透明度」设置。
- **3D 遥控器拖拽与全屏视角切换**：改用相机局部四元数轨球消除背面与大仰角拖拽反向；切换全屏 3D 视角预设时立即唤醒 `SCNView` 渲染动画。
- **Secure Input 精准归属判定与界面精简**：校验 `IsSecureEventInputEnabled()`、`kCGSSessionSecureInputPID` 与前台应用进程归属，切窗 / 解锁立即退出不卡死；胶囊与菜单栏状态精简为「安全输入」并隐藏冗余空闲屏底提示条。
- **BlackHole 2ch 一键升级校验失败**：归一化 `pkgutil --check-signature` 缩进空白，修复提权升级返回非零退出码的问题。

## [1.0.0] — 2026-12-14

### 新增

- **全新品牌与小遥视觉体系**：品牌与包名正式确立为 **AgentController**（Bundle ID `com.agentcontroller.app`，固定签名证书 `AgentController Dev`），启用新版小遥应用图标、22pt macOS 菜单栏模板图标与四语言 README 视觉套件（简体中文 / English / 日本語 / 한국어）。
- **四款蓝牙遥控器全新 3D 实模与自动识别**：启用独立重建的 `RemoteStudio-20261212` 四款高精度 3D/2D 资产（小米蓝牙遥控器 2 Pro `RC003-MS`、小米蓝牙遥控器 2 `RC001-MS`、Chromecast Voice Remote `G9N9N`、Google TV Streamer Remote `GY3LE`），按 HID `VID/PID` 与 BLE DIS 自动识别并切换 SceneKit 同平面 3D 标注、2D 静态正交立绘、全屏 3D 交互预览与物理键表。
- **物理隔离的双 BLE 通道与安全输入保护**：按键通道（BLE HID `0x07`/`0x0C` + `hidutil` + `CGEventTap` + Secure Input 混合放行）与语音通道（BLE ATVV `16 kHz IMA ADPCM` + `MIC_EXTEND` 10s 长语音保活 + 内置官方原签 BlackHole 2ch `v0.7.1`）完全独立，不破坏真实键盘。
- **14 套自动跟随场景与独立语音工作台**：内置 7 款 AI Agent（Claude Code、Codex CLI、Antigravity、Antigravity CLI、Claude Desktop、ChatGPT、Pi Agent）、4 款音乐播放器（Spotify、YouTube Music、QQ 音乐、网易云音乐）及 Chrome / 飞书场景预设；支持腾讯 Chatterfly、豆包输入法、网易叭哥说与系统听写热键自动探测。
- **macOS 原生液态玻璃交互体系**：提供宽/窄双形态设置窗、非生效场景 `970×642` 独立编辑弹窗、默认仅驻留菜单栏防孤儿锁定、恒暗黑曜石菜单栏状态面板，以及四套同向动效系统浮层（窗口选择器、App 控制模式顶部灵动岛三件套、3.0s 向上红底防误触系统功能菜单、8 节点悬浮 App 轮盘）。
- **配置平滑迁移**：配置目录迁至 `~/Library/Application Support/AgentController/config.json`，首次启动支持从旧 `MiRemote/config.json` 自动只读导入；完善 `DESIGN.md` 与 `Architecture.md` 规范文档。
