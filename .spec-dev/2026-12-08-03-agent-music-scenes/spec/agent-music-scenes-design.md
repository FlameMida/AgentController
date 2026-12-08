# 主流 Agent 与音乐播放器场景体系 + 官方品牌 Logo 设计

## 目标与成功标准

> 原始需求：见总路线图 [.spec-dev/roadmaps/2026-12-07-01-miremote-v2-overhaul.md](../../roadmaps/2026-12-07-01-miremote-v2-overhaul.md) 子项目 #4（及原始需求第 5、6 项与 2026-12-07 定稿补充）。

为 AgentController 构建覆盖 7 款主流 AI Agent、4 款音乐播放器及日常效率工具的统一场景注册表、终端/浏览器复合场景自动匹配与切回引擎、Spotify 可选后台定向控制，以及官方品牌 Logo 资产与 22% Squircle 渲染管线。

**成功标准**：
1. 终端前台运行 `claude` / `codex` / `agy` / `pi`（含 Claude Hooks 加权）或浏览器/PWA 处于 `YouTube Music` 时自动切入对应场景，切离窗口/标签或退出 CLI 后自动即时切回原宿主或新前台场景；非终端/浏览器前台时零轮询。
2. 内置 13 个官方场景（7 AI Agent + 4 音乐播放器 + Chrome + 飞书）全部按 `DESIGN.md` 层 0 保护规则设计映射；新增 5 个 Spotify 后台定向控制动作（`spotify_play_pause` / `spotify_next` / `spotify_prev` / `spotify_volume_up` / `spotify_volume_down`），仅在 Spotify 运行时执行且 1s 超时或无权限静默降级不抢焦点。
3. 13 个场景官方 PNG（连同 `#3` 的 3 项语音品牌共 16 项）落盘 `Resources/BrandLogos/` 并纳入 `package.sh` / `package-test.sh` / `package-lint.sh` 资产门禁；`SceneBrandLogoView` 对已安装桌面 App 优先原生图标、CLI/未装/PWA 回退官方 PNG。
4. `MappingConfig` 升级 `v11 -> v12` 开箱预装并无损补齐 13 个官方场景，不覆写用户已有自定义绑定或旧版宿主终端 profile；`ProfilePage` 按分类展示官方场景，`OverlayCenter` / `MappingPage` / `AppModel` 全链路对齐权威 `activeSceneID`；GitHub Actions `xcode-27` 全量 CI（编译、`--self-test`、`package-lint`、`--snapshot`）全绿，零 Emoji。

## 非目标

- **不重做设置窗双形态壳（`1160x744` / `800x816`）、非生效场景独立 `SheetScaffold` 编辑弹窗、菜单栏「当前启用场景」独立行、通用页「不在 Dock 栏常驻」或 4 套系统浮层视觉与动效** —— 归属总路线图子项目 `#5`。
- **不引入浏览器 Apple Events JS 注入或 QQ音乐 / 网易云音乐强制后台脚本** —— 仅前台专属映射 + 后台零权限系统媒体键 / Spotify 可选 AppleScript。
- **不在本特性中改写 V1 `README.md`** —— 归属 `#5`。
- **不可接受的结果**：
  1. 终端退出 CLI Agent 或浏览器切离 YouTube Music 标签后仍粘滞在旧场景不切回。
  2. Spotify 未运行、无 Automation 权限或 AppleScript 挂起时阻塞按键主线程或强拉 Spotify 到前台。
  3. 配置 `v11 -> v12` 升级覆盖用户已有键位，或破坏旧版自定义/宿主终端 profile。
  4. 任一官方品牌 PNG 缺失、损坏或含 `.DS_Store` 旁车污染却通过打包门禁。
  5. 任何新增代码、文案、日志或快照出现 Emoji。

## 关键决策

- **复合场景匹配机制（用户明确决定）**：终端前台结合 AX 窗口标题 + 宿主进程树前台 TTY 进程组（`STAT` 含 `+` 的活跃进程命令/参数，匹配 `claude` / `codex` / `agy` / `pi`）+ Claude Code `events.sock` 近期活跃加权；浏览器结合独立 PWA Bundle ID 与前台窗口标题含 `YouTube Music`；切离/退出即刻切回，仅终端/浏览器前台启 500ms 后台轻探测。
- **音乐播放器前后台控制边界（用户明确决定）**：4 款播放器前台启用各自专属快捷键；后台默认走零权限系统媒体键（`play_pause` / `next` / `prev`），并额外内置 `.system("spotify_play_pause" | "spotify_next" | "spotify_prev" | "spotify_volume_up" | "spotify_volume_down")` 供 Spotify 后台定向控制（仅运行且触发时走 `osascript`、1s 超时、不抢焦点、拒权静默降级）。
- **开箱预装与 `v11 -> v12` 迁移（用户明确决定）**：新装与 `v11 -> v12` 升级均自动以 `force = false` 槽级补齐 13 个官方场景（7 AI Agent + 4 音乐播放器 + Chrome + 飞书），绝不覆写用户已有绑定，旧版自定义与宿主终端 profile 完整保留兼容。
- **场景键名与跨模块接口契约（代理工程选择）**：
  - 复合场景在 `config.profiles` 与 `config.voiceProfiles` 中采用 `"scene:<id>"` 键（`scene:claude_code`、`scene:codex_cli`、`scene:agy_cli`、`scene:pi_agent`、`scene:yt_music`），桌面 App 沿用规范 Bundle ID（Antigravity 主键 `com.google.antigravity`，别名匹配 `com.google.antigravity-ide`），零破坏保持既有 `MappingConfig` JSON 结构。
  - `SceneCatalog`：只读注册表，提供 13 个官方 `SceneDescriptor`（分类、显示名、标签、匹配描述、Bundle ID 集合、官方 PNG 规格与背景色），`profileDisplayName(_:)` 优先查 `SceneCatalog` 再查 `NSWorkspace`。
  - `SceneMatcher.resolve(snapshot: SceneProbeSnapshot, configuredProfiles: Set<String>, recentClaudeHookAt: Date?, now: Date) -> ResolvedScene`：纯函数、全依赖注入，返回权威 `ResolvedScene(profileID, matchedSceneID, displayName, bundleID)`；命中场景若被用户删除则按「复合场景 -> 规范 Bundle ID -> 宿主 Bundle ID -> `global`」回退。
  - `SpotifyControl.execute(_ command: SpotifyCommand, isRunning: () -> Bool, runner: (String) -> Int32) -> Bool`：不启动未运行的 Spotify，后台队列执行且单次 1s 超时终止，不阻塞主线程与 `MappingEngine`。
- **界面约定与模拟边界（采纳既有定稿）**：沿用根目录 `DESIGN.md` 与 `.spec-dev/2026-12-07-02-agentcontroller-v1-core/spec/assets/v1-design-v16/index.html`（`renderProfilesPage` 分类分段与 22% macOS Squircle 官方品牌图标规范），100% 原生 SwiftUI + AppKit，严格零 Emoji；生产全部接入真实 `SceneMatcher` 与 `NSWorkspace` 原生图标，仅 `--snapshot` 注入可控场景态覆盖 `ProfilePage` 分类截图。

## ADDED Requirements

### Requirement: 终端 CLI Agent 与浏览器 YouTube Music 复合场景自动识别与切回
系统 SHALL 在前台应用切换以及终端/浏览器窗口内容变化时，按「终端前台 TTY 进程 / 窗口标题 / Claude Hooks -> 浏览器或 PWA YouTube Music -> 规范 Bundle ID（含别名） -> 宿主 Bundle ID -> `global`」顺序解析生效场景，并在切离或退出时自动切回新前台对应场景。

#### Scenario: 终端内运行 4 款 CLI Agent 自动命中对应场景并在退出后切回
- **GIVEN** 前台应用为 `com.mitchellh.ghostty`，`config.profiles` 同时包含 `scene:claude_code`、`scene:codex_cli`、`scene:agy_cli`、`scene:pi_agent` 与 `com.mitchellh.ghostty`
- **WHEN** 前台 TTY 活跃子进程依次切换为 `claude`、`codex`、`agy`、`pi`，最后退出回到 `zsh`
- **THEN** `SceneMatcher.resolve` 依次返回 `scene:claude_code`、`scene:codex_cli`、`scene:agy_cli`、`scene:pi_agent`，退出回到 `zsh` 时自动切回 `com.mitchellh.ghostty`（若未配置宿主终端则回退 `global`）

#### Scenario: 浏览器切换至 YouTube Music 标签自动生效，切离标签立即切回浏览器场景
- **GIVEN** 前台应用为 `com.google.Chrome`，`config.profiles` 包含 `scene:yt_music` 与 `com.google.Chrome`
- **WHEN** 聚焦窗口标题由 `GitHub - Google Chrome` 变为 `Lo-Fi Radio - YouTube Music - Google Chrome`，随后再切回 `AgentController - Google Chrome`
- **THEN** 生效场景先自动切为 `scene:yt_music`，切离标签后立即自动切回 `com.google.Chrome`

#### Scenario: Antigravity 桌面端多 Bundle ID 别名统一命中同一场景
- **GIVEN** `config.profiles` 含 `com.google.antigravity` 且不含 `com.google.antigravity-ide`
- **WHEN** 前台应用 Bundle ID 为 `com.google.antigravity-ide`
- **THEN** `SceneMatcher.resolve` 命中 `com.google.antigravity`

#### Scenario: 用户手动删除某官方场景后自动降级不空转
- **GIVEN** 用户从 `config.profiles` 删除了 `scene:codex_cli`，但保留了 `com.mitchellh.ghostty`
- **WHEN** Ghostty 前台子进程为 `codex`
- **THEN** 引擎回退生效 `com.mitchellh.ghostty`（若宿主也未配置则回退 `global`），不产生无效 profile 覆盖

### Requirement: Spotify 可选后台定向控制与非阻塞安全降级
系统 SHALL 提供 `.system("spotify_play_pause" | "spotify_next" | "spotify_prev" | "spotify_volume_up" | "spotify_volume_down")` 五个 Spotify 定向后台控制动作，仅在 Spotify 正在运行时通过非抢焦通道执行，并在未运行、超时或权限受限时静默返回不阻塞按键队列。

#### Scenario: Spotify 未运行时触发后台定向动作不误启动应用
- **GIVEN** 系统中 `com.spotify.client` 未处于运行状态
- **WHEN** 执行 `.system("spotify_play_pause")`
- **THEN** `SpotifyControl` 直接跳过执行，不唤起 Spotify 进程且不弹错误框

#### Scenario: Spotify 后台定向动作执行失败或超时不阻塞主线程
- **GIVEN** Spotify 正在运行但 Automation 权限被拒绝或脚本超过 1 秒未返回
- **WHEN** 触发 `.system("spotify_next")`
- **THEN** 动作在后台队列超时终止并记录降级日志，主线程与后续按键映射不受阻塞

### Requirement: 16 项官方品牌 Logo 打包校验与原生优先 Squircle 渲染
系统 SHALL 将 13 个官方场景 PNG（含最近邻锐利缩放的 12×10 彩虹像素 `agy_cli.png`）与 3 个语音工具 PNG 共 16 项纳入 `Resources/BrandLogos/` 及打包校验脚本；UI 渲染品牌图标时对本机已安装桌面 App SHALL 优先取 `NSWorkspace.shared.icon(forFile:)`，对 CLI、PWA 与未安装 App SHALL 回退官方 PNG 并以 22% Squircle 容器呈现。

#### Scenario: 打包校验拦截缺失或非 PNG 的品牌图标与旁车污染
- **GIVEN** 打包目录 `Contents/Resources/BrandLogos/` 中删除 `agy_cli.png` 或写入伪造非 PNG 文件
- **WHEN** 运行品牌资产校验脚本与 `scripts/package-lint.sh`
- **THEN** 校验以非零退出码硬失败并指出缺失或格式异常的具体文件名

#### Scenario: 桌面 App 原生图标优先与 CLI 官方 PNG 回退
- **GIVEN** 注入的桌面图标解析器仅对 `com.spotify.client` 返回系统图标，对 `com.anthropic.claudefordesktop` 返回 `nil`
- **WHEN** 解析 `com.spotify.client`、`com.anthropic.claudefordesktop` 与 `scene:agy_cli` 的图标来源
- **THEN** `com.spotify.client` 采用系统原生图标，`com.anthropic.claudefordesktop` 与 `scene:agy_cli` 均回退到对应内置官方 PNG 规格

## MODIFIED Requirements

### Requirement: 配置默认生成与 v11 → v12 无损迁移（扩展为 13 个官方场景开箱预装与保护迁移）
系统 SHALL 在全新生成默认配置及 `v11 -> v12` 配置升级时，以槽级非覆盖方式（`force = false`）预装并补齐 7 款 AI Agent、4 款音乐播放器、Chrome 与飞书共 13 个官方场景，严禁改写用户已配置的键位或删除旧版自定义/宿主终端 profile。

#### Scenario: 老配置 v11 升级至 v12 补齐官方场景且保留用户自定义键位
- **GIVEN** 一份 `v11` 配置包含用户自定义的 `com.mitchellh.ghostty` 与已修改 `ok.tap` 的 `com.electron.lark`，且不含 `scene:claude_code` 与 `com.spotify.client`
- **WHEN** 执行 `migrateConfigIfNeeded`
- **THEN** 版本升级为 `12`，补齐全部 13 个官方场景，用户原有 `com.mitchellh.ghostty` 完整保留且 `com.electron.lark` 的自定义 `ok.tap` 未被覆写

### Requirement: 控制模式 HUD、提示条与场景页统一消费权威生效场景（由单一 Bundle ID 改为复合场景 ID）
系统 SHALL 让 `AppModel`、`MappingPage`、`ProfilePage` 与 `OverlayCenter`（控制模式 HUD、屏底提示条、映射速查）统一基于 `SceneMatcher` 解析出的权威 `activeSceneID` 渲染名称、品牌图标与有效键位；`ProfilePage` SHALL 提供「全部 / 主流 AI Agent / 音乐播放器 / 日常效率」分类筛选且严禁出现任何 Emoji。

#### Scenario: 终端运行 Claude Code 进入层 2 时 HUD 与提示条展示 Claude Code 专属映射
- **GIVEN** 前台终端运行 `claude`，权威生效场景为 `scene:claude_code`
- **WHEN** 用户按 TV 键进入 App 控制模式（层 2）
- **THEN** `OverlayCenter.controlModeRows` 与提示条解析并展示 `scene:claude_code` 叠加 `global` 的专属键位与「Claude Code」名称，而非仅显示宿主终端名
