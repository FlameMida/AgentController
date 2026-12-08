# 主流 Agent 与音乐播放器场景体系 + 官方品牌 Logo 实施计划

> **执行方式**：用 executing-plans skill 逐任务执行；没有该 skill 的环境从任务 1 起按序执行。进度只看本文件的复选框，完成一步勾一步。
>
> **偏差处理**：小偏差（路径笔误、意图明确的遗漏）就地修正并记入执行记录；接口、数据结构等契约级偏差停下问计划作者，不猜着改。
>
> **计划格式**：9.3

**目标**：交付 7 款主流 AI Agent、4 款音乐播放器及日常效率工具的统一场景注册表、终端/浏览器复合场景自动识别与切回引擎、Spotify 可选后台定向控制、16 项官方品牌 Logo PNG 资产门禁与 22% Squircle 渲染组件，以及 `MappingConfig v11 -> v12` 无损开箱预装迁移。

**Spec**：`.spec-dev/2026-12-08-03-agent-music-scenes/spec/agent-music-scenes-design.md`

**非目标与全局约束**：
- **非目标**：不改造设置窗双形态壳（`1160x744` / `800x816`）、非生效场景独立 `SheetScaffold` 编辑弹窗、菜单栏「当前启用场景」行、通用页「不在 Dock 栏常驻」或 4 套浮层视觉/动效（归属 `#5`）；不引入浏览器 Apple Events JS 注入或 QQ音乐 / 网易云音乐强制后台脚本；不改写 V1 `README.md`（归属 `#5`）。
- **硬约束**：
  - 严格零 Emoji；四空格缩进；中文注释只写「为什么」。
  - 基础态（层 0）仅放行 per-app 显式 `ok.tap`，其余 App 专属动作落 `layers["2"]` 或 `hold`。
  - 复合场景键采用 `"scene:<id>"` 命名，不修改 `MappingConfig` JSON 顶层结构；Spotify 后台动作复用 `.system("spotify_*")` 不改 `Contracts.swift` 冻结 `Action.type` 编码契约。
  - `v11 -> v12` 仅做 `force = false` 槽级补齐，严禁覆写用户已有自定义键位或删除旧版自定义/宿主终端 profile。
  - 终端/浏览器复合探测仅在前台为终端或浏览器时启用 500ms 后台轮询，切离后立即停表（零空转）。
  - 固定签名证书 `AgentController Dev` + Bundle ID `com.agentcontroller.app`；全量最终验证在 GitHub Actions `xcode-27` 执行。

**架构与关键取舍**：详见 spec 关键决策。按依赖由底向上切分为 6 个独立任务：T01 将 13 项官方场景品牌源图光栅化为 256×256 PNG（`agy_cli.png` 最近邻保像素锐度）落盘 `Resources/BrandLogos/` 并建立 16 项品牌门禁；T02 落地 `SceneCatalog`、13 个官方 `Presets` 与 `MappingConfig v11 -> v12` 无损迁移；T03 落地纯函数 `SceneMatcher` 与轻量 `LiveSceneProber`；T04 落地 `SpotifyControl` 非阻塞后台控制动作与 `ActionRunner`/`ActionSummary`/`ActionPicker` 接入；T05 将权威 `activeSceneID` 全链路接入 `KeyMapperApp` / `AppServices` / `AppModel` / `OverlayCenter` / `MappingPage`；T06 落地 `SceneBrandLogoView`、`ProfilePage` 分类筛选与 `SnapshotRunner` 确定性场景快照。

**界面定稿**：
- 设计系统：`DESIGN.md`（`@google/design.md lint` 零错误零警告）
- 定稿原型：`.spec-dev/2026-12-07-02-agentcontroller-v1-core/spec/assets/v1-design-v16/index.html`（`renderProfilesPage` 分类分段与 `OFFICIAL_LOGOS` 22% Squircle 品牌图标规范）
- 还原要点与边界：原生 SwiftUI + AppKit，严格零 Emoji；保留既有编辑按钮行为（非生效场景弹窗编辑留 `#5`）；生产接真实 `SceneMatcher` 与 `NSWorkspace` 图标，仅 `--snapshot` 注入可控场景态并经 `xcode-27` `--snapshot` 核验。

**测试命令**：
- 单个测试：`./build.sh && .build/AgentController --self-test <suite>`（`<suite>` 为 `config|mapping|actions|ui`）
- 快检：`swiftc -parse Sources/AgentController/*/*.swift && bash -n scripts/*.sh && bash scripts/check-brand-assets.sh Resources`（加零 Emoji 扫描）
- 受影响范围：`--self-test` 的 `config`、`mapping`、`actions`、`ui` 套件 + `scripts/check-brand-assets.sh` + `scripts/package-lint.sh`
- 全量：GitHub Actions `xcode-27` 完整工作流（`test` + `package-gate` + `ui-snapshots`）

**收尾预先决定**：做完再问

## 任务导航

| 任务 | 依赖 | 消费接口 | 产出接口 |
|---|---|---|---|
| T01 13 项官方场景品牌 PNG 入库与 16 项打包门禁 | — | `RemoteAssetBundle.brandLogoURL` | `Resources/BrandLogos/*.png`（新增 13 项共 16 项）, `scripts/check-brand-assets.sh`, `package-lint.sh` / `ci.yml` 负例门禁 |
| T02 `SceneCatalog` 注册表、13 官方预设与 `v11 -> v12` 无损迁移 | — | `SlotResolver.mergeInto`, `Presets.apply` | `SceneCategory`, `SceneDescriptor`, `SceneCatalog`, `Presets.officialScenes`, `MappingConfig.currentVersion == 12`, `migrateConfigIfNeeded` v12 |
| T03 `SceneMatcher` 复合场景匹配与 `LiveSceneProber` | T02 | `SceneCatalog`, `FocusInput.isTerminalApp` | `TerminalProcessInfo`, `SceneProbeSnapshot`, `ResolvedScene`, `SceneMatcher.resolve(...)`, `LiveSceneProber` |
| T04 `SpotifyControl` 可选后台定向控制与非阻塞安全降级 | — | `ActionRunner`, `ActionSummary`, `ActionPicker` | `SpotifyCommand`, `SpotifyControl.execute(...)`, `.system("spotify_*")` 五项动作 |
| T05 权威 `activeSceneID` 全链路接线与终端/浏览器轻轮询 | T02, T03 | `SceneCatalog`, `SceneMatcher`, `LiveSceneProber` | `KeyMapperApp.activeScene`, `AppModel.activeScene`, `OverlayCenter` / `MappingPage` / `StatusItemController` 场景统一消费 |
| T06 `SceneBrandLogoView`、`ProfilePage` 分类场景页与快照自查 | T01, T02, T05 | `SceneCatalog`, `RemoteAssetBundle.brandLogoURL`, `AppModel.activeScene` | `SceneIconSource`, `SceneBrandLogoResolver`, `SceneBrandLogoView`, `ProfilePage` 分类筛选与官方品牌行, `SnapshotRunner` 场景快照 |

---

### 任务 1：13 项官方场景品牌 PNG 入库与 16 项打包门禁

**交付与验证**：将 `.spec-dev/brand-logos/` 中 7 款 AI Agent、4 款音乐播放器及 Chrome / 飞书共 13 项官方源图高质量转换/复制为 `256×256` RGBA PNG（`agy_cli.png` 最近邻锐利缩放保持 12×10 像素边；`chatgpt_app.png` 与 `pi_agent.png` 输出清晰白色图形配深底容器）落盘 `Resources/BrandLogos/`；新增 `scripts/check-brand-assets.sh` 校验全部 16 项 PNG（含 `#3` 的 3 项语音品牌）且零 `.DS_Store`/`._*` 污染，接入 `scripts/package-lint.sh` 与 `.github/workflows/ci.yml` 缺失/非 PNG 负例门禁。对应 Requirement「16 项官方品牌 Logo 打包校验与原生优先 Squircle 渲染」之 Scenario「打包校验拦截缺失或非 PNG 的品牌图标与旁车污染」。

**文件**：
- 创建：`Resources/BrandLogos/{claude_code,claude_desktop,codex_cli,chatgpt_app,agy,agy_cli,pi_agent,spotify,yt_music,qq_music,netease_music,chrome,feishu}.png`、`scripts/check-brand-assets.sh`
- 修改：`scripts/package-lint.sh`、`.github/workflows/ci.yml`、`Sources/AgentController/App/SelfTest.swift`

**接口**：
- 消费：`RemoteAssetBundle.brandLogoURL(fileName: String) -> URL?`
- 产出：
  - `Resources/BrandLogos/*.png`（全部 16 项高清 PNG）
  - `scripts/check-brand-assets.sh <resources_dir>`（退出码 0 校验通过，非零失败）

- [x] **步骤 1：写失败测试**（测试名 = Scenario 名）

  在 `Sources/AgentController/App/SelfTest.swift`（`config` 套件）新增测试「打包校验拦截缺失或非 PNG 的品牌图标与旁车污染（16 项品牌 PNG 资源定位）」：断言 `RemoteAssetBundle.brandLogoURL(fileName:)` 能找到全部 16 项官方 PNG（`claude_code.png`、`claude_desktop.png`、`codex_cli.png`、`chatgpt_app.png`、`agy.png`、`agy_cli.png`、`pi_agent.png`、`spotify.png`、`yt_music.png`、`qq_music.png`、`netease_music.png`、`chrome.png`、`feishu.png`、`chatterfly.png`、`doubao.png`、`bageshuo.png`）且文件头均以 PNG 魔数 `89 50 4E 47` 开头。

- [x] **步骤 2：确认有效红**

  运行：`./build.sh && .build/AgentController --self-test config`
  预期：`FAIL [config]`，报告新增 13 项场景品牌 PNG 缺失。

- [x] **步骤 3：最小实现**

  1. 使用本地 Chrome/Pillow 脚本从 `.spec-dev/brand-logos/` 生成 13 项 `256×256` RGBA PNG 至 `Resources/BrandLogos/`（`agy_cli.svg` 用最近邻缩放保 12×10 像素锐利边；`chatgpt_app.svg` 与 `pi_agent.svg` 渲染为纯白前景透明底；其余按官方色彩保透明背景），并目视检验渲染图。
  2. 新建 `scripts/check-brand-assets.sh`：逐项校验全部 16 个 PNG 存在、非符号链接、非空、`file` 判定为 `PNG image data`，并拦截 `BrandLogos` 目录内 `.DS_Store`/`._*` 污染。
  3. 将 `scripts/check-brand-assets.sh` 接入 `scripts/package-lint.sh` 与 `.github/workflows/ci.yml`（含删除 `agy_cli.png` 与伪造非 PNG 的负例自检）。

- [x] **步骤 4：确认绿并跑快检**

  运行：`./build.sh && .build/AgentController --self-test config && bash -n scripts/*.sh && bash scripts/check-brand-assets.sh Resources` 并对临时拷贝验证删除 `agy_cli.png` 与伪造非 PNG 均返回非零退出码。
  预期：正例全绿，负例硬失败。

- [x] **步骤 5：提交**

  `git commit -m "feat(T01): 入库 13 项官方场景品牌 PNG 并接入 16 项打包门禁"`

红转绿记录：打包校验拦截缺失或非 PNG 的品牌图标与旁车污染 | `xcode-27` Run `47991938533` (`c836ad6`) `FAIL [config]`（missing 13 项新增场景 PNG） | `feat(T01)`（本地 `check-brand-assets.sh` 正反例全过，同步交 `xcode-27` 验绿）

---

### 任务 2：`SceneCatalog` 注册表、13 官方预设与 `MappingConfig v11 -> v12` 无损迁移

**交付与验证**：创建 `SceneCatalog` 定义 13 个官方场景元数据（7 AI Agent + 4 音乐播放器 + Chrome + 飞书）、分类、规范主键（`scene:*` / Bundle ID）、Bundle ID 别名表与品牌 Logo 渲染参数；在 `Presets.swift` 补齐全部 13 个官方场景预设（严守层 0 保护规则，App 专属动作落 `layers["2"]` 或 `hold`）；将 `MappingConfig.currentVersion` 升至 `12`，在 `defaultConfig()` 与 `migrateConfigIfNeeded` 中以 `force = false` 无损预装并补齐全部 13 个官方场景，绝不覆写用户已有自定义键位或删旧版宿主终端 profile。对应 Requirement「配置默认生成与 v11 → v12 无损迁移」。

**文件**：
- 创建：`Sources/AgentController/Mapping/SceneCatalog.swift`
- 修改：`Sources/AgentController/Mapping/Presets.swift`、`Sources/AgentController/App/Contracts.swift`（`currentVersion = 12`）、`Sources/AgentController/App/AppServices.swift`（`migrateConfigIfNeeded`、`defaultConfig`）、`Sources/AgentController/App/SelfTest.swift`

**接口**：
- 消费：`SlotResolver.mergeInto`、`Presets.apply`
- 产出：
  - `enum SceneCategory: String, CaseIterable, Sendable { case agent, music, work }`
  - `struct SceneBrandSpec: Equatable, Sendable { let fileName: String; let bgHex: UInt32; let padded: Bool; let cover: Bool }`
  - `struct SceneDescriptor: Identifiable, Equatable, Sendable`（含 `profileID`、`category`、`displayName`、`badge`、`matchSummary`、`bundleIDs`、`terminalCommands`、`browserTitleKeywords`、`hooksSupported`、`brandLogo`）
  - `enum SceneCatalog`：`all: [SceneDescriptor]`、`descriptor(for profileID: String) -> SceneDescriptor?`、`canonicalProfileID(forBundleID: String) -> String?`、`displayName(for profileID: String) -> String?`
  - `Presets.officialScenes: [Preset]`（13 项）
  - `MappingConfig.currentVersion == 12`

- [x] **步骤 1：写失败测试**（测试名 = Scenario 名）

  在 `Sources/AgentController/App/SelfTest.swift`（`config` 套件）新增测试「老配置 v11 升级至 v12 补齐官方场景且保留用户自定义键位」与「新装默认配置预装全部 13 个官方场景且严守层 0 保护」：
  1. 构造 `v11` 配置（含自定义 `com.mitchellh.ghostty`、`ok.tap = .keyStroke(key: "return", mods: [])` 的 `com.electron.lark`，不含 `scene:claude_code` 与 `com.spotify.client`），调用 `migrateConfigIfNeeded`；断言 `version == 12`、全部 13 个官方场景存在、`com.mitchellh.ghostty` 保留、`com.electron.lark` 的自定义 `ok.tap` 未被覆写。
  2. 验证 `defaultConfig()` 包含全部 13 个官方场景且无 Emoji；验证 7 款 AI Agent 预设不改写层 0 方向键与 `back.tap`。

- [x] **步骤 2：确认有效红**

  运行：`./build.sh && .build/AgentController --self-test config`
  预期：`FAIL [config]`，版本仍为 `11` 且缺失 `scene:claude_code` / `com.spotify.client` 等新场景。

- [x] **步骤 3：最小实现**

  1. 创建 `Sources/AgentController/Mapping/SceneCatalog.swift`，精确定义全部 13 个官方场景描述符（7 Agent: `scene:claude_code`, `com.anthropic.claudefordesktop`, `scene:codex_cli`, `com.openai.chat`, `com.google.antigravity` [含别名 `com.google.antigravity-ide`], `scene:agy_cli`, `scene:pi_agent`; 4 Music: `com.spotify.client`, `scene:yt_music`, `com.tencent.QQMusicMac`, `com.netease.163music`; 2 Work: `com.google.Chrome`, `com.electron.lark`）。
  2. 在 `Presets.swift` 新增/更新这 13 个官方场景预设，其中 Spotify 绑定层 2 定向/控制动作、YouTube Music / QQ音乐 / 网易云音乐绑定前台专属控制动作，全部保留旧有预设兼容；在 `Presets.all` 中去重纳入全部官方场景。
  3. 升级 `Contracts.swift` `MappingConfig.currentVersion = 12`；在 `AppServices.swift` `migrateConfigIfNeeded` 新增 `if cfg.version < 12` 分支按 `force = false` 补齐 `Presets.officialScenes`。

- [x] **步骤 4：确认绿并跑快检**

  运行：`./build.sh && .build/AgentController --self-test config && .build/AgentController --self-test mapping`
  预期：全部通过，且零 Emoji。

- [x] **步骤 5：提交**

  `git commit -m "feat(T02): 新增 SceneCatalog 13 官方场景预设与 v11 到 v12 无损迁移"`

红转绿记录：老配置 v11 升级至 v12 补齐官方场景且保留用户自定义键位 | 本地 Swift 校验 `cur=11 migV=11 missingCount=12 FAIL [config]` | `feat(T02)`（本地 Swift 254 断言全绿）

---

### 任务 3：`SceneMatcher` 复合场景联合匹配引擎与 `LiveSceneProber`

**交付与验证**：创建 `SceneMatcher.swift` 实现纯函数复合场景解析与优先级回退（终端前台 TTY 活跃进程 / 窗口标题 / Claude Hooks -> 浏览器或 PWA YouTube Music -> 规范 Bundle ID 别名 -> 宿主 Bundle ID -> `global`），并提供 `LiveSceneProber` 读取前台 AX 窗口标题（0.2s 超时）与宿主终端进程树前台 `+` TTY 活跃子进程（纯 Darwin/ps，支持注入便于单测）。对应 Requirement「终端 CLI Agent 与浏览器 YouTube Music 复合场景自动识别与切回」全部 4 条 Scenario。

**文件**：
- 创建：`Sources/AgentController/Mapping/SceneMatcher.swift`
- 修改：`Sources/AgentController/App/SelfTest.swift`

**接口**：
- 消费：`SceneCatalog`、`FocusInput.isTerminalApp(_:)`
- 产出：
  - `struct TerminalProcessInfo: Equatable, Sendable { let pid: Int32; let ppid: Int32; let stat: String; let command: String }`
  - `struct SceneProbeSnapshot: Equatable, Sendable { let bundleID: String?; let appName: String?; let windowTitle: String?; let terminalProcesses: [TerminalProcessInfo] }`
  - `struct ResolvedScene: Equatable, Sendable { let profileID: String; let matchedSceneID: String?; let displayName: String; let bundleID: String? }`
  - `enum SceneMatcher`：
    - `static func isBrowserApp(_ bundleID: String?) -> Bool`
    - `static func needsLivePolling(bundleID: String?) -> Bool`
    - `static func resolve(snapshot: SceneProbeSnapshot, configuredProfiles: Set<String>, recentClaudeHookAt: Date? = nil, now: Date = Date()) -> ResolvedScene`
    - `static func parsePSOutput(_ output: String, rootPID: Int32) -> [TerminalProcessInfo]`
  - `enum LiveSceneProber { static func probe(app: NSRunningApplication) -> SceneProbeSnapshot }`

- [x] **步骤 1：写失败测试**（测试名 = 4 条 Scenario 名）

  在 `Sources/AgentController/Mapping/SceneMatcher.swift`（`static func selfCheck(into ctx: TestContext)`）与 `SelfTest.swift`（`mapping` 套件）编写 4 组测试：
  1. 「终端内运行 4 款 CLI Agent 自动命中对应场景并在退出后切回」：Ghostty 下前台 `+` 进程依次为 `claude` / `node /.../codex` / `agy` / `pi` / `zsh`，验证依次返回 `scene:claude_code`、`scene:codex_cli`、`scene:agy_cli`、`scene:pi_agent`、退出回 `com.mitchellh.ghostty`（未配宿主时回 `global`），另验证仅窗口标题与 Claude Hooks 活跃时间窗加权；
  2. 「浏览器切换至 YouTube Music 标签自动生效，切离标签立即切回浏览器场景」：Chrome 窗口标题切换 `GitHub` -> `Lo-Fi - YouTube Music` -> `AgentController`，验证 `com.google.Chrome` -> `scene:yt_music` -> `com.google.Chrome`，以及独立 PWA (`com.github.th-ch.youtube-music`) 直接命中；
  3. 「Antigravity 桌面端多 Bundle ID 别名统一命中同一场景」：`com.google.antigravity-ide` 命中已配置的 `com.google.antigravity`；
  4. 「用户手动删除某官方场景后自动降级不空转」：配置移除 `scene:codex_cli` 但保留 `com.mitchellh.ghostty` 时，运行 `codex` 自动降级为 `com.mitchellh.ghostty`（再删宿主时降级为 `global`）；另测 `parsePSOutput` 正确提取终端后代 `+` 进程且忽略无关进程。

- [x] **步骤 2：确认有效红**

  先写 `SceneMatcher.swift` 最小接口空壳（`resolve` 恒返回 `global`），运行 `./build.sh && .build/AgentController --self-test mapping`，确认全部 4 条 Scenario 明确输出 `FAIL [mapping]`。

- [x] **步骤 3：最小实现**

  完整实现 `SceneMatcher`（命令行可执行名提取含 `node`/`bun`/`python` 包装参数、忽略自身非前台进程、TTY `+` 优先、窗口标题关键词兜底、Claude Hooks 120s 活跃加权、浏览器与 PWA YouTube Music 识别、Antigravity 别名映射、用户删场景降级链）与 `LiveSceneProber`（0.2s AX 超时读聚焦窗口标题 + 单次 `ps -axo pid=,ppid=,stat=,command=` 解析宿主终端后代树）。

- [x] **步骤 4：确认绿并跑快检**

  运行：`./build.sh && .build/AgentController --self-test mapping`
  预期：全部通过。

- [x] **步骤 5：提交**

  `git commit -m "feat(T03): 实现 SceneMatcher 复合场景联合匹配引擎与 LiveSceneProber"`

红转绿记录：终端 CLI Agent 命中切回 / 浏览器 YT Music 命中切回 / Antigravity 别名 / 删场景降级（4 条 Scenario） | 本地 Swift 校验 `passed=0 failed=4 FAIL [mapping]` | `feat(T03)`（本地 Swift `passed=4 failed=0` 全绿）

---

### 任务 4：`SpotifyControl` 可选后台定向控制与非阻塞安全降级

**交付与验证**：创建 `SpotifyControl.swift` 实现 5 个 Spotify 后台定向控制动作（`play_pause` / `next` / `prev` / `volume_up` / `volume_down`），严格先检 `com.spotify.client` 运行态（未运行绝不启动 Spotify）、在专用后台队列经 `osascript` 非抢焦执行并施加 1.0 秒超时强杀，无 Automation 权限或失败时静默记日志不阻塞主线程与映射引擎；接入 `ActionRunner`、`ActionSummary` 与 `ActionPicker`。对应 Requirement「Spotify 可选后台定向控制与非阻塞安全降级」全部 2 条 Scenario。

**文件**：
- 创建：`Sources/AgentController/Actions/SpotifyControl.swift`
- 修改：`Sources/AgentController/Actions/ActionRunner.swift`、`Sources/AgentController/UI/AppModel.swift`（`ActionSummary.baseSystemNames`）、`Sources/AgentController/App/SelfTest.swift`

**接口**：
- 消费：`ActionRunner`、`ActionSummary`
- 产出：
  - `enum SpotifyCommand: String, CaseIterable, Sendable { case playPause = "spotify_play_pause", next = "spotify_next", previous = "spotify_prev", volumeUp = "spotify_volume_up", volumeDown = "spotify_volume_down" }`
  - `enum SpotifyControl`:
    - `static func script(for command: SpotifyCommand) -> String`
    - `static func execute(_ command: SpotifyCommand, isRunning: () -> Bool, runner: @escaping @Sendable (String) -> Int32, onLog: ((String) -> Void)?) -> Bool`
    - `static func dispatch(_ command: SpotifyCommand)`（异步后台队列入口，供 `ActionRunner` 调用）

- [x] **步骤 1：写失败测试**（测试名 = 2 条 Scenario 名）

  在 `Sources/AgentController/Actions/SpotifyControl.swift`（`static func selfCheck(into ctx: TestContext)`）与 `SelfTest.swift`（`actions` 套件）新增测试：
  1. 「Spotify 未运行时触发后台定向动作不误启动应用」：注入 `isRunning = { false }`，断言 `runner` 零次调用、`execute` 返回 `false`，且脚本不含 `activate`（绝不抢焦点）；
  2. 「Spotify 后台定向动作执行失败或超时不阻塞主线程」：注入 `isRunning = { true }` 且 `runner` 返回非零退出码（模拟拒权/失败），断言 `execute` 返回 `false` 并记录降级日志；另以真实短超时测试验证超时子进程被强制终止且及时返回；验证 `ActionSummary.describe(.system("spotify_play_pause"))` 返回中文摘要。

- [x] **步骤 2：确认有效红**

  先写 `SpotifyControl` 最小空壳（恒直接调 `runner` 返回 `true`），运行 `./build.sh && .build/AgentController --self-test actions`，确认目标断言明确输出 `FAIL [actions]`。

- [x] **步骤 3：最小实现**

  1. 实现 `SpotifyControl`（5 条无 `activate` AppleScript 命令、运行态预检、后台串行队列、1.0 秒超时终止 `Process` 保护与权限失败静默日志）。
  2. 在 `ActionRunner.swift` `system(_:)` 接入 `SpotifyCommand(rawValue: name)`；在 `AppModel.swift` `ActionSummary.baseSystemNames` 注册 5 项中文展示名（同步让 `ActionPicker` 与预设预览表自动支持）。

- [x] **步骤 4：确认绿并跑快检**

  运行：`./build.sh && .build/AgentController --self-test actions && .build/AgentController --self-test ui`
  预期：全部通过。

- [x] **步骤 5：提交**

  `git commit -m "feat(T04): 实现 SpotifyControl 后台定向控制动作与非阻塞超时降级"`

红转绿记录：Spotify 未运行不误启动 / 失败或超时不阻塞（2 条 Scenario） | 本地 Swift 校验 `passed=0 failed=2 FAIL [actions]` | `feat(T04)`（本地 Swift `passed=2 failed=0` 全绿）

---

### 任务 5：权威 `activeSceneID` 全链路接线与终端/浏览器轻轮询

**交付与验证**：将 `SceneMatcher` 与 `LiveSceneProber` 接入 `KeyMapperApp`（前台应用切换即时解析，仅终端/浏览器前台启 500ms 后台轻轮询，切离非终端/浏览器立即停表、`invalidate()` 清理），将 `EventListener` 收到的 Claude Code Hook 事件时间回灌给 `KeyMapperApp` 触发即时复算；把权威 `ResolvedScene` 贯穿 `MappingEngine`、`VoiceRuleStore`、`AppModel`、`OverlayCenter`（控制模式 HUD、屏底提示条、映射速查）、`StatusItemController` 与 `MappingPage`（`profileDisplayName` 优先查 `SceneCatalog`）。对应 Requirement「控制模式 HUD、提示条与场景页统一消费权威生效场景」之 Scenario「终端运行 Claude Code 进入层 2 时 HUD 与提示条展示 Claude Code 专属映射」。

**文件**：
- 修改：`Sources/AgentController/App/AppServices.swift`（`KeyMapperApp`、`AppServices`）、`Sources/AgentController/UI/AppModel.swift`、`Sources/AgentController/UI/GUIAppDelegate.swift`、`Sources/AgentController/UI/OverlayCenter.swift`、`Sources/AgentController/UI/MappingPage.swift`、`Sources/AgentController/App/SelfTest.swift`

**接口**：
- 消费：`SceneCatalog`、`SceneMatcher`、`LiveSceneProber`
- 产出：
  - `KeyMapperApp.activeScene: ResolvedScene`、`KeyMapperApp.onActiveSceneChanged: ((ResolvedScene) -> Void)?`、`KeyMapperApp.noteAgentHookEvent(_ event: AgentEvent)`
  - `AppModel.activeScene: ResolvedScene`、`AppModel.activeSceneID: String`、`AppModel.activeSceneNameForBadge: String?`
  - `profileDisplayName(_ profileID: String) -> String`（支持 `scene:*` 与官方场景中文/品牌名）

- [x] **步骤 1：写失败测试**（测试名 = Scenario 名）

  在 `Sources/AgentController/App/SelfTest.swift`（`ui` 与 `mapping` 套件）新增测试「终端运行 Claude Code 进入层 2 时 HUD 与提示条展示 Claude Code 专属映射」：
  1. 用含 13 官方场景的默认配置验证 `OverlayCenter.controlModeRows(config:profile:model:)` 与 `HintBarCatalog.hints(forLayer:2, config:, profile: "scene:claude_code")` 包含 Claude Code 专属层 2 映射（如 `展开推理` / `权限模式`）；
  2. 验证 `profileDisplayName("scene:claude_code") == "Claude Code"`、`profileDisplayName("scene:agy_cli") == "Antigravity CLI"`、`profileDisplayName("scene:yt_music") == "YouTube Music"`；
  3. 验证 `KeyMapperApp` 在注入自定义配置热更新（`applyConfig`）后重新解析当前前台场景。

- [x] **步骤 2：确认有效红**

  运行：`./build.sh && .build/AgentController --self-test ui`
  预期：`FAIL [ui]`，`profileDisplayName("scene:claude_code")` 返回裸字符串 `"scene:claude_code"`。

- [x] **步骤 3：最小实现**

  1. 在 `KeyMapperApp` 接入 `SceneMatcher`、`LiveSceneProber` 与仅终端/浏览器前台生效的 500ms 后台 `DispatchSourceTimer`，接收 `EventListener` 的 Claude Code Hook 事件刷新 `recentClaudeHookAt`，并将 `ResolvedScene` 推送给 `engine.setActiveProfile`、`VoiceRuleStore` 与 `onActiveSceneChanged`。
  2. 在 `AppModel` 新增 `@Published var activeScene: ResolvedScene`（并同步 `frontAppNameForBadge` / `frontAppBundleID` 语义，优先展示权威生效场景名）。
  3. 更新 `OverlayCenter.swift`（`noteLayer`、`refreshIdleHintBar`、`openTutorial`、`ControlModeHUDView`）改读 `activeScene`（`profileID` 与 `displayName`）而非直接读 `frontApp?.bundleIdentifier`；更新 `MappingPage.swift` `profileDisplayName(_:)` 优先查 `SceneCatalog`。

- [x] **步骤 4：确认绿并跑快检**

  运行：`./build.sh && .build/AgentController --self-test mapping && .build/AgentController --self-test ui`
  预期：全部通过。

- [x] **步骤 5：提交**

  `git commit -m "feat(T05): 全链路接入权威 activeSceneID 与终端/浏览器轻量探测"`

红转绿记录：终端运行 Claude Code 进入层 2 时 HUD 与提示条展示 Claude Code 专属映射 + KeyMapperApp 热更新与 Hook 联动 | `profileDisplayName("scene:claude_code")` 原先返回裸串且无 `KeyMapperApp.activeScene` | `feat(T05)`（本地 Swift `T05_GREEN passed=1 failed=0` + 全仓 `swiftc -parse` 通过，待 T06 合入推 `xcode-27` 全量验证）

---

### 任务 6：`SceneBrandLogoView`、`ProfilePage` 分类场景页与快照自查

**交付与验证**：创建 `SceneBrandLogoView.swift`（含纯函数可测 `SceneBrandLogoResolver` 与 22% macOS Squircle SwiftUI 视图，已安装桌面 App 优先系统原生图标、CLI/PWA/未装 App 回退 `Resources/BrandLogos/*.png`）；按定稿 `v16` `renderProfilesPage` 升级 `ProfilePage.swift` 支持「全部 / 主流 AI Agent (7) / 音乐播放器 (4) / 日常效率」分类分段、官方品牌 Logo、匹配说明、生效/类型/Hooks 徽标与既有编辑入口（严格零 Emoji）；在 `SnapshotRunner.swift` 增加确定性场景分类快照并在 CI `xcode-27` 执行视觉还原自查。对应 Requirement「16 项官方品牌 Logo 打包校验与原生优先 Squircle 渲染」之 Scenario「桌面 App 原生图标优先与 CLI 官方 PNG 回退」与 Requirement「控制模式 HUD、提示条与场景页统一消费权威生效场景」。

**界面还原**：
- 定稿屏与状态：`.spec-dev/2026-12-07-02-agentcontroller-v1-core/spec/assets/v1-design-v16/index.html` `renderProfilesPage`（全部分类 / 主流 AI Agent 7 项 / 音乐播放器 4 项 / 日常效率，含当前生效绿点与 22% Squircle 品牌图标）。
- 还原要点：原生 SwiftUI + AppKit，沿用 `DESIGN.md` 色彩与圆角令牌（`22%` Squircle + 像素计算内边距），严格零 Emoji，不引入 `#5` 的双形态宽窄壳与独立编辑弹窗。

**文件**：
- 创建：`Sources/AgentController/UI/SceneBrandLogoView.swift`
- 修改：`Sources/AgentController/UI/ProfilePage.swift`、`Sources/AgentController/UI/SnapshotRunner.swift`、`Sources/AgentController/App/SelfTest.swift`

**接口**：
- 消费：`SceneCatalog`、`RemoteAssetBundle.brandLogoURL`、`AppModel.activeScene`
- 产出：
  - `enum SceneIconSource: Equatable, Sendable { case nativeApp(URL); case bundledPNG(SceneBrandSpec); case globeFallback; case monogramFallback(String) }`
  - `enum SceneBrandLogoResolver { static func resolve(profileID: String, appURLResolver: (String) -> URL?) -> SceneIconSource }`
  - `struct SceneBrandLogoView: View`（`profileID: String`, `size: CGFloat`）
  - `enum ProfileFilterTab: String, CaseIterable`（`all` / `agent` / `music` / `work`）与纯函数 `ProfilePage.filteredProfiles(in:category:)`

- [x] **步骤 1：写失败测试**（测试名 = Scenario 名）

  在 `Sources/AgentController/UI/SceneBrandLogoView.swift`（`selfCheck`）与 `SelfTest.swift`（`ui` 套件）新增测试：
  1. 「桌面 App 原生图标优先与 CLI 官方 PNG 回退」：注入 `appURLResolver` 仅对 `com.spotify.client` 返回 `/Applications/Spotify.app`，对 `com.anthropic.claudefordesktop` 返回 `nil`；断言 `com.spotify.client` 解析为 `.nativeApp`、`com.anthropic.claudefordesktop` 与 `scene:agy_cli` 均解析为对应 `.bundledPNG`、`"global"` 为 `.globeFallback`；
  2. 验证 `ProfilePage.filteredProfiles` 在 `.agent` 返回 7 项、`.music` 返回 4 项、`.work` 返回效率场景、`.all` 返回全部（含用户自建 profile），且全部场景名与标签零 Emoji。

- [x] **步骤 2：确认有效红**

  先写最小空壳，运行 `./build.sh && .build/AgentController --self-test ui`，确认目标断言明确输出 `FAIL [ui]`。

- [x] **步骤 3：最小实现**

  1. 创建 `SceneBrandLogoView.swift`（进程级 `NSImage` 缓存、22% continuous rounded rect、像素计算内边距、`agy_cli.png` `.none` 最近邻插值保像素清晰、`chatgpt_app`/`pi_agent` 深底衬托）。
  2. 升级 `ProfilePage.swift`：顶部新增分段筛选器（`全部` / `主流 AI Agent` / `音乐播放器` / `日常效率`），全局默认行 + 场景列表行统一改用 `SceneBrandLogoView`，展示官方场景名、匹配规则说明、覆盖键数、`当前生效` / `终端 CLI` / `音乐` / `Hooks` 胶囊标签与预设库图标接入（保留既有点击/编辑映射流，不提前改 `#5` 弹窗）。
  3. 扩充 `SnapshotRunner.swift` 输出 `profiles-all`、`profiles-agent`、`profiles-music` 快照。

- [x] **步骤 4：确认绿并跑快检**

  运行：`./build.sh && .build/AgentController --self-test ui && bash scripts/check-brand-assets.sh Resources` 与源码零 Emoji 扫描。
  预期：全部通过。

- [x] **步骤 5：还原自查**

  启动本地 `--snapshot`（或推送分支在 GitHub Actions `xcode-27` 运行 `ui-snapshots`）导出 `profiles-all.png`、`profiles-agent.png`、`profiles-music.png`，用 `read_file` 逐屏核对 `renderProfilesPage` 定稿：检查 7 AI Agent + 4 音乐播放器官方 Logo 清晰度（尤其 `agy_cli` 12×10 彩虹像素、Clawd、Codex、ChatGPT、Pi）、分类计数、文案零截断与零 Emoji，记录于执行记录。

- [x] **步骤 6：提交**

  `git commit -m "feat(T06): 落地 SceneBrandLogoView、ProfilePage 分类场景页与快照自查"`

红转绿记录：桌面 App 原生图标优先与 CLI 官方 PNG 回退 + 分类筛选计数与零 Emoji | 本地 Swift 空壳 `passed=0 failed=2 FAIL [ui]` | `feat(T06)` (`a2a7573`) 与审查加固 (`9befcf1`)；`xcode-27` CI Run `47997394995` 三任务（`test` / `package-gate` / `ui-snapshots`）全部绿灯

---

## 执行记录

- **工作区与分支**：`.worktrees/plan/2026-12-08-03-agent-music-scenes` · 分支 `plan/2026-12-08-03-agent-music-scenes`（基线 `1a4c004`）
- **偏差记录**：
  1. T02 升级 `MappingConfig.currentVersion = 12` 时，同步将 `SelfTest.swift:1311` 原 v10→v11 断言中的 `== 11` 对齐为前向兼容写法 `>= 11 && migratedV11?.version == MappingConfig.currentVersion`（与 v9/v10 迁移断言一致）。
  2. 因本机命令行工具链（Swift 6.4.2 CLT）不含 `SwiftUIMacros` 插件，本地用 `swiftc -parse` + 核心模块编译套件快检，完整应用编译、`--self-test`、签名打包门禁与 `--snapshot` 均在 GitHub Actions `xcode-27` 真机环境闭环验证（最终 Run `47997394995` 全绿）。
  3. 同步将用户前置选定的方案 B（Obsidian Liquid Glass）四语言静态 README 品牌素材包共 44 项（`zh-CN`/`en`/`ja`/`ko` × 10 SVG + `hardware-lineup.png` + `source/`）落盘 `assets/readme/`（`014c94c`），`README.md` 按计划留待 `#5` 重写未改动。
- **视觉还原自查（T06 步骤 5）**：已拉取 `xcode-27` Run `47997394995` 的 `ui-snapshots` 工件并逐屏目视校验 `profiles-all-light.png`、`profiles-agent-light.png`、`profiles-music-dark.png`、`profiles-layer-light.png`：
  - 7 款 AI Agent 与 4 款音乐播放器官方品牌 Logo 全部以 22% macOS Squircle 清晰渲染（`agy_cli` 12×10 彩虹像素锐利无模糊，Clawd / Codex / ChatGPT / Pi 对比度正常）；
  - 分段筛选计数（`全部 (24)` / `主流 AI Agent (7)` / `音乐播放器 (4)` / `日常效率 (12)`）与动态分组标题一致；
  - `Claude Code` 行标签收口为中性灰 `终端 CLI` + `Hooks`（无重复文本、严守统一配色原则），`全局默认` 在全局生效时正常显示绿点「当前生效」；全屏零截断、零重叠、零 Emoji。
- **双路独立只读审查处置（`9befcf1`）**：
  - 规格与正确性审查 + 质量与规范审查共识别并落地全部高/中危及精选低危改进：
    1. `KeyMapperApp` 新增单调 `activationGeneration`、`deliveryLock` 保序下发与 `startWorkspaceObservation()` 先接线后观测，根除旧异步探测反写覆盖新前台场景及 `init` 回调竞态；
    2. `KeyMapperApp` / `SceneMatcher` 清理 `.agentDone` 与退出 `claude` 时的旧 Hook 窗口，并绑定 `recentClaudeHookBundleID` 防跨终端劫持；
    3. `LiveSceneProber.runProcessCapture` 改为异步管道读 + 先等 0.4s 硬超时 `SIGTERM -> SIGKILL` + 有损 UTF-8 解码，并补齐 `AXUIElement` 类型核验与 WebApp 单次异步标题探测；
    4. `scripts/package.sh` 与 `scripts/package-test.sh`（.app 与 zip 往返）全量接入 `scripts/check-brand-assets.sh`，加固符号链接目录、`file -b` 路径欺骗与 `.DS_Store` 隔离负例门禁；
    5. 清理 `Presets.claudeCode` 失效层 0 `back.hold` 与 `Presets.chrome` 5 项层 0 `tap` 覆盖，自测扩大至全部 13 个官方场景；收口 `SceneMatcher.matchAgentCommand` 精准解包（消除 `python3 calc.py pi` / `yarn test claude` 误判并支持 `npx @openai/codex@latest`）；
    6. `MappingDetailView` 接入 `SceneBrandLogoView`、`ProfilePage` 改中性徽标并修正全局生效标记、`HintBarCatalog.hints` 优先展示场景显式覆盖层绑定、`FloatingBadgeController` 对齐权威 `activeScene`、`SpotifyControl` 补充 latest-wins 队列折叠、`AppServices.onShowUI` 消除 `eventListener.onEvent` 竞态。
- **任务外发现**：无（已保留的跨子项目非目标均归属 `#5`）。
- **Requirement 对账**：

| Spec Requirement / Scenario | 实现位置 | 验证方式与结果 |
|---|---|---|
| R1-S1 终端内运行 4 款 CLI Agent 自动命中对应场景并在退出后切回 | `SceneMatcher.swift`, `AppServices.swift` | `SceneMatcher.selfCheck` + `KeyMapperApp` 回归（Run `47997394995` PASS） |
| R1-S2 浏览器切换至 YouTube Music 标签自动生效，切离标签立即切回浏览器场景 | `SceneMatcher.swift`, `AppServices.swift` | `SceneMatcher.selfCheck`（Run `47997394995` PASS） |
| R1-S3 Antigravity 桌面端多 Bundle ID 别名统一命中同一场景 | `SceneCatalog.swift`, `SceneMatcher.swift` | `SceneCatalog.selfCheck` + `SceneMatcher.selfCheck`（Run `47997394995` PASS） |
| R1-S4 用户手动删除某官方场景后自动降级不空转 | `SceneMatcher.swift`, `AppServices.swift` | `SceneMatcher.selfCheck` + `KeyMapperApp.updateConfig`（Run `47997394995` PASS） |
| R2-S1 Spotify 未运行时触发后台定向动作不误启动应用 | `SpotifyControl.swift`, `ActionRunner.swift` | `SpotifyControl.selfCheck`（Run `47997394995` PASS） |
| R2-S2 Spotify 后台定向动作执行失败或超时不阻塞主线程 | `SpotifyControl.swift`, `AppModel.swift` | `SpotifyControl.selfCheck`（0.15s 真超时强杀，Run `47997394995` PASS） |
| R3-S1 打包校验拦截缺失或非 PNG 的品牌图标与旁车污染 | `Resources/BrandLogos/*.png`, `scripts/check-brand-assets.sh`, `package*.sh`, `ci.yml` | `config` 套件 16 项魔数校验 + `package-gate` 5 项负例门禁（Run `47997394995` PASS） |
| R3-S2 桌面 App 原生图标优先与 CLI 官方 PNG 回退 | `SceneBrandLogoView.swift`, `ProfilePage.swift`, `MappingDetailView.swift` | `SceneBrandLogoResolver.selfCheck` + `ui-snapshots` 目视复核（Run `47997394995` PASS） |
| R4-S1 老配置 v11 升级至 v12 补齐官方场景且保留用户自定义键位（含新装 13 场景层 0 保护） | `Contracts.swift`, `Presets.swift`, `AppServices.swift` | `SelfTest.swift` `config` 套件（全部 13 场景 tap+hold 保护，Run `47997394995` PASS） |
| R5-S1 终端运行 Claude Code 进入层 2 时 HUD 与提示条展示 Claude Code 专属映射（含分类场景页零 Emoji） | `AppModel.swift`, `OverlayCenter.swift`, `MappingPage.swift`, `ProfilePage.swift`, `StatusItemController.swift` | `SelfTest.swift` `ui` 套件（HUD + HintBar 均含 `⌃O` 与 `⇧Tab`）+ `ui-snapshots`（Run `47997394995` PASS） |

- **交付方式**：本地快进合并至 `main`（`9f2cb3d`），已清理隔离 worktree 与本地分支，并标记总路线图 `#4` 为 `done`（`xcode-27` CI Run `47997394995` 全绿）。
