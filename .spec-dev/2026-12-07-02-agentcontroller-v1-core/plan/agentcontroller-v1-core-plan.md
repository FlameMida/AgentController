# AgentController V1 品牌、CI 云端基建与核心引擎重构 实施计划

> **执行方式**：用 executing-plans skill 逐任务执行；没有该 skill 的环境从任务 1 起按序执行。进度只看本文件的复选框，完成一步勾一步。
>
> **偏差处理**：小偏差（路径笔误、意图明确的遗漏）就地修正并记入执行记录；接口、数据结构等契约级偏差停下问计划作者，不猜着改。
>
> **计划格式**：9.3

**目标**：将项目升级为 AgentController V1（`v1.0.0`，`com.agentcontroller.app`，`AgentController Dev`）并完成历史旧物料清理，补齐 GitHub Actions `xcode-27` 全分支诊断与打包签名门禁，同时重构核心按键与动作引擎以落地 Secure Input 四态混合接管、双轨真实键码宏输入、单手盲操状态机修复、多显示器跟随与非抢焦安全输入 Tips。

**Spec**：`.spec-dev/2026-12-07-02-agentcontroller-v1-core/spec/agentcontroller-v1-core-design.md`

**非目标与全局约束**：

- 本计划隶属 Roadmap `.spec-dev/roadmaps/2026-12-07-01-miremote-v2-overhaul.md` **子项目 #1**；不实施 4 款遥控器 `0x0C` 键表与 SceneKit 3D 视图（子项目 #2，仅预留 `RemoteKey` 6 个扩展枚举值）、不实施多语音工具热键探测与 BlackHole 内置安装器（子项目 #3，仅让 `VoiceTrigger` 共享合成事件自签标记）、不新增 7 款 AI Agent 与 4 款音乐播放器场景预设（子项目 #4）、不实施全窗体 SwiftUI 视觉重设计或用真机截图重写最终 `README.md`（子项目 #5）。
- 硬约束（数值与标识逐字对齐 Spec）：
  - 应用名 `AgentController`，版本 `1.0.0`，Bundle ID `com.agentcontroller.app`，CLI Identifier `com.agentcontroller.cli`，固定开发自签证书名 `AgentController Dev`，配置目录 `~/Library/Application Support/AgentController/config.json`（首次启动若不存在且旧 `~/Library/Application Support/MiRemote/config.json` 存在则自动只读复制导入，不删旧文件）。
  - 严格零 Emoji 铁律：本计划新增或修改的所有界面文案、脚本输出、日志与文档均不得包含 Emoji。
  - 保留既有未提交/已提交设计资产：绝对不删除 `DESIGN.md`、`Architecture.md`、`.spec-dev/`、`LICENSE`、`CLAUDE.md`、`README.md`、`Resources/RemoteArtwork/` 与 `tools/blender/`。
  - 编译与权威门禁：本机无完整 Xcode（仅 Command Line Tools `swiftc` 可用于本地快速编译与 `--self-test` 迭代，无 `xcodebuild`/`XCTest`）；`RELEASE=1` 打包、临时证书签名 `package-lint.sh`、测试包 `AgentController-Test.zip` 与真实窗口 `--snapshot` 严格以 GitHub Actions `runs-on: xcode-27` 为准。
  - 核心参数红线：`SyntheticEventMarker.tag = 0x4147_4354`；`MacroEngine` ASCII 逐键间隔 `4ms`、非 ASCII UTF-16 分块上限 `20` 且不拆代理对；`MappingConfig.currentVersion = 9`；逃生键 `1500ms` 前置门控；层 0 `back` 长按连发周期 `75ms`；`FocusInput` 单节点 IPC 超时 `0.25s`、总计预算 `400ms` 且移除中心点击兜底；`window_picker` 候选 `>= 2` 时初始 `index = 1`。

**架构与关键取舍**：

- 先通过 T01 完成 `AgentController` 身份、目录迁移（`Sources/MiRemote` -> `Sources/AgentController`）、旧物料清理与 `RemoteKey` 6 键预留，再在 T02 升级 `--self-test [suite]` 模块化诊断与 `.github/workflows/ci.yml` 全分支云端门禁，为后续全部核心引擎重构提供稳定且可定位到 `file:line` 的红绿循环与云端验证网（对应 Spec「品牌升级与仓库解耦」「CLI 与 CI 接口契约」）。
- 核心引擎按真实依赖切为五条纵向切片：T03 建立 `SyntheticEventMarker` 防自环、`SlotResolver.merge` 单一事实源与 `ActionRunner` 主线程边界；T04 在此之上实现宏文本双轨真实键码合成；T05 消除 `TransientSystemUI` 并重构单模态互斥、逃生键门控、返回键连续退格与 `v9` 电源键默认映射；T06 独立收敛 `FocusInput` 超时、`WindowSwitcher` 统一源与多显示器 `ActiveScreen`/并集边界；T07 在 T05 干净路由状态上落地 Secure Input 四态混合接管与 `IOHIDOnlyFilter` 动态路由；T08 汇总 T06 活跃屏定位与 T07 安全输入状态，交付四处零 Emoji 非抢焦 Tips 并完成 `--snapshot` 还原自查（对应 Spec「Secure Input 四态映射与 IOHID 联动路由」「单手盲操状态机与默认电源键重整」「Secure Input 非抢焦 Tips」）。
- 解除 GitHub Fork 上游关联涉及用户远端账号状态（`FlameMida/mi_remote_control` 当前为 `godarrenw/mi_remote_control` 的 Fork）：T01 自动清理仓库内全部上游链接与旧物料，并在执行期先与用户确认远端解绑方式（新建独立仓库 `FlameMida/AgentController` 或在 GitHub Settings 点击 Leave fork network）后再操作远端。

**界面定稿**：

- 设计系统规范：`DESIGN.md`（已通过 `npx @google/design.md lint DESIGN.md`：`0 errors, 0 warnings`，零 Emoji）。
- 定稿交互原型：`.spec-dev/2026-12-07-02-agentcontroller-v1-core/spec/assets/v1-design-v16/index.html`（v16 定稿，SHA-256 `a261457e...`）。
- 界面约定摘要与组件范围：本子项目仅对齐其中的 **Secure Input 四处非抢焦 Tips**（活跃屏右下角胶囊、屏底 `HintBarView`、菜单栏 `StatusPanelView` 的 `已连接 · 安全输入（支持宏）` 状态行、设置窗顶部 `StatusBanner(.info)` + SF Symbol `lock.shield`）与零 Emoji 规范，其余全窗体视觉改版留给子项目 #5。

**测试命令**：

- 单个测试：`./build.sh && .build/AgentController --self-test <suite>`（T01 阶段使用 `./build.sh && .build/AgentController --self-test`，T02 起按 `<suite>` 运行：`audio` / `config` / `mapping` / `actions` / `hid` / `health` / `ui`）
- 快检：`bash -n scripts/*.sh && ./build.sh`
- 受影响范围：本计划新增或修改的测试套件（`.build/AgentController --self-test <suite>`），加上直接引用被改源文件的套件；涉及打包脚本或 CI/UI 快照的任务追加推送分支触发 GitHub Actions `xcode-27` 工作流验证（`gh run watch`）
- 全量：`bash -n scripts/*.sh && ./build.sh && .build/AgentController --self-test && RELEASE=1 ./build.sh && .build/AgentController --self-test`（云端完整门禁另含 GitHub Actions `xcode-27` 的 `package.sh` + `package-lint.sh` + `package-test.sh` + `--snapshot`）

**收尾预先决定**：做完再问

## 任务导航

| 任务 | 依赖 | 消费接口 | 产出接口 |
|---|---|---|---|
| T01 V1 品牌包名切换、旧配置兼容导入、旧物料清理与 `RemoteKey` 扩展预留 | — | — | `VERSION` (`1.0.0`), `.build/AgentController`, `AppPaths`, `ConfigStore.importLegacyIfNeeded(from:to:) -> Bool`, `RemoteKey.{mute,playPause,inputSource,youtube,netflix,star}`, `RemoteKey.xiaomi13Keys` |
| T02 模块化 `--self-test [suite]` 诊断框架与 GitHub Actions 全分支云端 CI 门禁 | T01 | `.build/AgentController`, `scripts/package*.sh` | `TestContext.expect(_:_:detail:file:line:)`, `SelfTest.run(arguments: [String]) -> Int32`, `.github/workflows/ci.yml` (`xcode-27`) |
| T03 合成事件进程自签防自环、`SlotResolver.merge` 单一事实源与 `ActionRunner` 主线程契约 | T02 | `TestContext`, `SelfTest.run(arguments:)` | `SyntheticEventMarker.{tag,mark(_:),isSynthetic(_:)}`, `SlotResolver.merge(base:overlay:) -> KeyBinding?`, `SlotResolver.binding(in:profile:key:) -> KeyBinding?`, `ActionRunner.lockScreenStroke`, `MappingEngine.runAction(_:)` |
| T04 宏文本双轨真实键码合成 | T03 | `SyntheticEventMarker.mark(_:)` | `MacroTextToken`, `MacroEngine.ansiKey(for:) -> (code: CGKeyCode, shift: Bool)?`, `MacroEngine.tokenizeText(_:unicodeChunkSize:) -> [MacroTextToken]` |
| T05 核心状态机盲操修复（去 `TransientSystemUI`、单模态互斥、逃生键门控、返回键连发与 `v9` 电源键） | T03 | `SlotResolver.merge(base:overlay:)`, `MappingEngine.runAction(_:)` | `MappingConfig.currentVersion == 9`, `MappingEngine.backRepeatIntervalMs`, `MappingEngine.onDismissOverlay`, `MappingEngine.onTapRouteChanged`, `MouseMode.onActiveChanged` |
| T06 `FocusInput` 超时保护、`WindowSwitcher` 统一焦点与多显示器活跃屏定位 | T02 | `TestContext`, `SelfTest.run(arguments:)` | `FocusInput.{ipcTimeoutSeconds,totalBudgetMs}`, `WindowSwitcher.initialPickerIndex(count:) -> Int`, `ActiveScreen.resolve(cursorPoint:frontWindowFrame:screens:)`, `DisplayBounds.{union(of:),clamp(_:to:)}` |
| T07 Secure Input 四态混合安全接管与 `IOHIDOnlyFilter` 动态路由 | T05 | `MappingEngine.onTapRouteChanged`, `MouseMode.onActiveChanged`, 无 `systemUICapture` 的 `TapRoute` | `KeyRemapper.MappingMode.{relay,secureInputBase,secureInputCaptured,secureInputPaused}`, `KeyRemapper.mappingMode(secureInput:suspended:captured:)`, `IOHIDOnlyFilter.allowedKeys(mode:suspended:)`, `TapEngine.{setCaptured(_:),onMappingModeChanged,onSecureInputChanged}` |
| T08 Secure Input 四处非抢焦 Tips 与 `--snapshot` 还原自查 | T06, T07 | `ActiveScreen.current(frontAppPid:)`, `TapEngine.onSecureInputChanged`, `KeyRemapper.MappingMode` | `SecureInputTips`, `AppModel.secureInputActive`, `StatusIssue.secureInput`, `HintBarCatalog.visible(overlayActive:layer:secureInput:)`, `SnapshotRunner` Secure Input 快照组 |

---

### 任务 1：V1 品牌包名切换、旧配置兼容导入、旧物料清理与 `RemoteKey` 扩展预留

**交付与验证**：工程源码迁至 `Sources/AgentController/`，产出 `.build/AgentController`、`VERSION` (`1.0.0`)、`com.agentcontroller.app`、`AgentController Dev` 打包与校验脚本；配置存储默认读写 `~/Library/Application Support/AgentController/config.json` 并在首次启动缺失时只读自动导入旧 `MiRemote/config.json` 而不覆盖已有新配置；`RemoteKey` 预留 6 个扩展枚举值并保持 JSON 与现有 13 键兼容；仓库清除历史旧版 `MiRemote` 报告与宣传物料，清除代码库内 `godarrenw/mi_remote_control` 上游引用。覆盖 Requirement「AgentController V1 品牌包名切换、旧配置兼容导入与旧物料清理」（Scenario 1–2）与 Requirement「多遥控器扩展按键枚举预留」（Scenario 1）。

**文件**：

- 创建：`VERSION`（内容 `1.0.0`）
- 迁移：`Sources/MiRemote/` -> `Sources/AgentController/`；`scripts/miremote-notify.sh` -> `scripts/agentcontroller-notify.sh`
- 删除（历史旧物料）：`BUGFIX-REPORT.md`、`FIELD-TEST.md`、`HANDOFF.md`、`RELEASE-STEPS.md`、`TESTPLAN.md`、`README.en.md`、`mockups/`、`docs/`
- 修改：`build.sh`、`Package.swift`、`Resources/Info-app.plist`、`Resources/Info-cli.plist`、`scripts/package.sh`、`scripts/package-lint.sh`、`scripts/package-test.sh`、`scripts/make-dmg.sh`、`scripts/setup-signing.sh`、`.github/ISSUE_TEMPLATE/config.yml`、`.github/PULL_REQUEST_TEMPLATE.md`、`README.md`、`CHANGELOG.md`、`CLAUDE.md`
- 修改：`Sources/AgentController/App/Contracts.swift`（`RemoteKey` 新增 6 case 与 `xiaomi13Keys`）、`Sources/AgentController/App/AppServices.swift`（`AppPaths`、`ConfigStore.defaultURL()`、`ConfigStore.legacyDefaultURL()`、`ConfigStore.importLegacyIfNeeded(from:to:)`、`loadOrCreateConfig`）、`Sources/AgentController/App/HealthMonitor.swift`（`lockFilePath()`、体检文案）、`Sources/AgentController/Integrations/EventListener.swift`（`socketPath()`、`AgentNotifier`）、`Sources/AgentController/Integrations/ClaudeHooks.swift`（`agentcontroller-notify.sh` 与兼容清理旧 `miremote-notify.sh`）、`Sources/AgentController/App/main.swift`（帮助与日志名）、`Sources/AgentController/Mapping/BaseTapNote.swift`（`selfCheck` 覆盖 19 键）、`Sources/AgentController/UI/AppModel.swift`（`Prefs` 键名、`KeyDisplay.info` 补全 6 键并去除 `.voice` Emoji、`AppModel.init` 调用旧配置导入）、`Sources/AgentController/UI/RC2ProDiagram.swift`（`selfCheck` 遍历 `RemoteKey.xiaomi13Keys`）、`Sources/AgentController/UI/SettingsWindow.swift`（`mainTitle = "AgentController 设置"`）、`Sources/AgentController/UI/GUIAppDelegate.swift`、`Sources/AgentController/UI/StatusItemController.swift`、`Sources/AgentController/UI/OverlayCenter.swift`、`Sources/AgentController/UI/GeneralPage.swift`、`Sources/AgentController/UI/HealthCheckSheet.swift`、`Sources/AgentController/UI/OnboardingWizard.swift`
- 测试：`Sources/AgentController/App/SelfTest.swift`

**接口**：

- 消费：无
- 产出：
  - `VERSION` 文件（唯一版本号源 `1.0.0`）
  - `enum AppPaths`: `static func supportDirectory(base: URL? = nil) -> URL` / `static func legacySupportDirectory(base: URL? = nil) -> URL`
  - `ConfigStore.importLegacyIfNeeded(from legacyURL: URL = legacyDefaultURL(), to targetURL: URL = defaultURL()) -> Bool`
  - `RemoteKey`: 新增 `.mute, .playPause, .inputSource, .youtube, .netflix, .star`，以及 `static let xiaomi13Keys: [RemoteKey]`
  - `.build/AgentController` 与 `dist/AgentController.app`（`com.agentcontroller.app` / `1.0.0` / `AgentController Dev`）

- [x] **步骤 1：写失败测试**

  在 `SelfTest.swift` 新增以下 Scenario 测试：
  1. `首次启动自动导入旧版 MiRemote 配置而不覆盖已有 AgentController 配置`：在临时目录构造 `legacy/config.json`（含用户自定义 `ok.tap = .openApp("com.example.custom")`）和不存在的 `target/config.json`，调用 `ConfigStore.importLegacyIfNeeded(from: legacy, to: target)`，断言返回 `true`、`target` 存在且可加载出该自定义绑定、`legacy` 原文件未被删除；随后向 `target` 写入不同绑定并再次调用 `importLegacyIfNeeded(from: legacy, to: target)`，断言返回 `false` 且 `target` 保持新绑定不被覆盖；同时断言 `ConfigStore.defaultURL().path.hasSuffix("/AgentController/config.json")`、`HealthMonitor.lockFilePath().hasSuffix("/AgentController/agentcontroller.lock")`、`EventListener.socketPath().hasSuffix("/AgentController/events.sock")`、`SettingsWindowLayout.mainTitle == "AgentController 设置"`。
  2. `新旧配置编解码兼容扩展 RemoteKey 枚举`：构造含 `mute`、`playPause`、`inputSource`、`youtube`、`netflix`、`star` 键位绑定的 `MappingConfig` 与仅含旧 13 键的配置，分别进行 `JSONEncoder`/`JSONDecoder` 往返编解码并断言无损一致；断言 `RemoteKey.xiaomi13Keys.count == 13` 且原有 13 键 `rawValue` 与 `usageMap` 不变；断言 `KeyDisplay.selfCheck()` 通过且所有 `KeyDisplay.info` 条目不含 Emoji。
  3. 打包校验脚本断言（`scripts/package-lint.sh` 静态断言校验）：确认 `Resources/Info-app.plist`、`scripts/package.sh`、`scripts/package-lint.sh`、`scripts/make-dmg.sh` 均锁定 `com.agentcontroller.app`、`1.0.0`、`AgentController` 与 `AgentController Dev`（可在测试命令里用 `plutil` + `grep` 验证）。

- [x] **步骤 2：确认有效红**

  先补齐 `ConfigStore.importLegacyIfNeeded` 桩（返回 `false`）与 `RemoteKey.xiaomi13Keys` 桩使测试可编译，运行：
  `./build.sh && .build/miremote --self-test`
  预期：新增断言在运行期明确失败——`importLegacyIfNeeded` 返回 `false`、`defaultURL()` 仍指向 `MiRemote/config.json`、`lockFilePath()` 仍指向 `MiRemote/miremote.lock`、`socketPath()` 仍指向 `MiRemote/events.sock`、`RemoteKey` 缺少 6 个扩展枚举或 `KeyDisplay.info[.voice]` 含 Emoji。

- [x] **步骤 3：最小实现**

  1. 创建 `VERSION`（`1.0.0`），`git mv Sources/MiRemote Sources/AgentController` 与 `git mv scripts/miremote-notify.sh scripts/agentcontroller-notify.sh`；更新 `build.sh`（输出 `.build/AgentController`）和 `Package.swift`。
  2. 更新 `Resources/Info-app.plist`（`com.agentcontroller.app` / `AgentController`）、`Resources/Info-cli.plist`（`com.agentcontroller.cli` / `AgentController`）以及 `scripts/{package.sh,package-lint.sh,package-test.sh,make-dmg.sh,setup-signing.sh}`（切换为 `AgentController` / `AgentController Dev` / `com.agentcontroller.app`，从 `VERSION` 读取 `SHORT_VERSION`，`package-lint.sh` 显式校验 `CFBundleIdentifier == com.agentcontroller.app`、`CFBundleShortVersionString == 1.0.0`、`CFBundleName == AgentController` 与 `AgentController Dev` 叶证书 DER SHA-256，`package-test.sh` 产出 `dist/AgentController-Test.zip`，去除脚本输出中的 Emoji）。
  3. 在 `AppServices.swift` 实现 `AppPaths` 与 `ConfigStore.importLegacyIfNeeded(from:to:)` 并在 `loadOrCreateConfig`（仅 `path == nil`）与 `AppModel.init`（仅默认路径）中调用；更新 `HealthMonitor.lockFilePath()`、`EventListener.socketPath()`、`ClaudeHooks`（支持 `agentcontroller-notify.sh` 并在卸载时兼容清理旧 `miremote-notify.sh`）以及 UI 中的 `MiRemote` 文案与 `Prefs` 前缀。
  4. 在 `Contracts.swift` 给 `RemoteKey` 追加 `mute, playPause, inputSource, youtube, netflix, star` 与 `xiaomi13Keys`；更新 `KeyDisplay.info` 补全 6 键并将 `.voice` 徽标由 Emoji 改为 `"语音"`；更新 `BaseTapNote.selfCheck()` 与 `RC2ProGeometry.selfCheck()`（遍历 `RemoteKey.xiaomi13Keys`）。
  5. `git rm -r` 清理 `BUGFIX-REPORT.md`、`FIELD-TEST.md`、`HANDOFF.md`、`RELEASE-STEPS.md`、`TESTPLAN.md`、`README.en.md`、`mockups/`、`docs/`（严禁碰 `DESIGN.md`、`Architecture.md`、`.spec-dev/`、`LICENSE`、`Resources/RemoteArtwork/`、`tools/blender/`）；清理 `.github/ISSUE_TEMPLATE/config.yml`、`.github/PULL_REQUEST_TEMPLATE.md`、`README.md`、`CHANGELOG.md`、`CLAUDE.md` 中的旧 `godarrenw/mi_remote_control` 链接与失效截图引用。
  6. 核查 `gh repo view --json isFork,parent`：向用户确认 GitHub 远端解绑方式（新建独立仓库 `FlameMida/AgentController` 并切换 `origin`，或由用户在 GitHub Settings 执行 Leave fork network）并记录结果。

- [x] **步骤 4：确认绿并跑快检**

  运行：
  `bash -n scripts/*.sh && ./build.sh && .build/AgentController --self-test`
  并用只读 grep 确认仓库代码/脚本/工作流内不再包含 `godarrenw/mi_remote_control` 或 `com.miremote.controller`（历史 `.spec-dev/` 文档与 `ConfigStore` 兼容导入常量除外）。
  预期：全部通过，输出 `SELF-TEST PASS`。

- [x] **步骤 5：提交**

  `git commit -m "feat(T01): rebrand to AgentController v1.0.0, add legacy config import, clean legacy assets, reserve RemoteKey cases"`

红转绿记录：
- `首次启动自动导入旧版 MiRemote 配置且不删除旧文件` & `已有 AgentController 配置不被旧 MiRemote 配置覆盖` & 路径/标题迁移 | CI Run `47822043467` 实报 6 项 FAIL（`importLegacyIfNeeded` 返回 false，路径仍指向 `MiRemote/*`，标题为 `MiRemote 设置`） | CI Run `47823316631` 全绿（`0ce5aa8`）
- `新旧配置编解码兼容扩展 RemoteKey 枚举` & `KeyDisplay 覆盖全部 RemoteKey 且零 Emoji` | CI Run `47822043467` 实报 2 项 FAIL（扩展键解析为空数组、`KeyDisplay.info[.voice]` 含 Emoji） | CI Run `47823316631` 全绿（`0ce5aa8`）

---

### 任务 2：模块化 `--self-test [suite]` 诊断框架与 GitHub Actions 全分支云端 CI 门禁

**交付与验证**：`--self-test` 支持全量与按模块名过滤（`--self-test <suite>`），未知套件向 stderr 输出可用套件表并以退出码 `2` 退出，任意子断言失败按 `FAIL [<suite>] <file>:<line> <message>` 格式打印并以退出码 `1` 退出；`.github/workflows/ci.yml`（`runs-on: xcode-27`）对全分支触发，覆盖 `bash -n`、Debug 与 `RELEASE=1` 编译诊断注解、全量 `::error::` 断言提取、临时测试证书下的 `package.sh` + `package-lint.sh` 校验、`package-test.sh`（上传 `AgentController-Test.zip`）与严格模式 `--snapshot snapshots`（移除 `continue-on-error: true` 并上传 `ui-snapshots`）；同步更新 `.github/workflows/release.yml` 为 `AgentController` 身份。覆盖 Requirement「GitHub Actions 全分支云端诊断、打包门禁与产物闭环」（Scenario 1–2）。

**文件**：

- 创建：`Sources/AgentController/App/TestContext.swift`（`TestContext` 类：收集 pass/fail 计数、规范化仓库相对路径并按 `FAIL [<suite>] <file>:<line> <message>` 打印）
- 修改：`Sources/AgentController/App/SelfTest.swift`（注册 `audio` / `config` / `mapping` / `actions` / `hid` / `health` / `ui` 套件，提供 `SelfTest.run(arguments: [String]) -> Int32` 与参数解析纯函数）
- 修改：`Sources/AgentController/App/main.swift`（将 `--self-test` 与可选 `<suite>` 交由 `SelfTest.run(arguments:)`，支持在单实例锁前直接执行）
- 修改：`Sources/AgentController/Mapping/MappingEngine.swift`、`Sources/AgentController/Mapping/SlotResolver.swift`、`Sources/AgentController/Mapping/BaseTapNote.swift`、`Sources/AgentController/Actions/ActionRunner.swift`、`Sources/AgentController/Actions/WorkspaceActions.swift`、`Sources/AgentController/Actions/WindowSwitcher.swift`、`Sources/AgentController/App/HealthMonitor.swift`、`Sources/AgentController/UI/AppModel.swift`、`Sources/AgentController/UI/DesignSystem.swift`、`Sources/AgentController/UI/StatusIssue.swift`、`Sources/AgentController/UI/StatusItemController.swift`、`Sources/AgentController/UI/OverlayCenter.swift`、`Sources/AgentController/UI/SettingsWindow.swift`、`Sources/AgentController/UI/RC2ProDiagram.swift`、`Sources/AgentController/UI/RemoteDiagram.swift`、`Sources/AgentController/UI/RemoteAnnotations.swift`、`Sources/AgentController/UI/SidebarHeader.swift`、`Sources/AgentController/UI/SidebarToggle.swift`、`Sources/AgentController/UI/RemoteModel.swift`、`Sources/AgentController/UI/GeneralPage.swift`（将 `selfCheck()` 改为接收 `TestContext` 或经 `ctx.expect(..., file:line:)` 上报逐条子断言）
- 修改：`.github/workflows/ci.yml`、`.github/workflows/release.yml`

**接口**：

- 消费：T01 的 `.build/AgentController`、`scripts/package.sh`、`scripts/package-lint.sh`、`scripts/package-test.sh`、`VERSION`
- 产出：
  - `final class TestContext`: `init(suite: String, output: @escaping (String) -> Void = { print($0) })`、`func expect(_ cond: Bool, _ message: String, detail: String = "", file: StaticString = #filePath, line: UInt = #line)`、`var failedCount: Int`
  - `SelfTest.suiteNames: [String]`
  - `SelfTest.run(arguments: [String]) -> Int32`（`[]` 跑全量；`[name]` 跑单套件；未知/多余参数向 stderr 输出可用套件表并返回 `2`）

- [x] **步骤 1：写失败测试**

  在 `SelfTest.swift` 与 CLI 验证命令中编写以下 Scenario 测试：
  1. `模块子断言失败时输出精确文件行号与公开错误注解`：在纯逻辑单元测试里创建捕获输出的 `TestContext(suite: "mapping") { lines.append($0) }`，显式执行一次 `ctx.expect(false, "demo assertion", file: "/repo/Sources/AgentController/Mapping/MappingEngine.swift", line: 412)`，断言捕获行精确匹配 `"FAIL [mapping] Sources/AgentController/Mapping/MappingEngine.swift:412 demo assertion"` 且 `ctx.failedCount == 1`；再执行 `ctx.expect(true, "ok")` 断言不增加 `failedCount`。
  2. `命令行按套件名过滤运行单测及未知套件报错`：在纯逻辑单元测试里测试 `SelfTest.parseSuiteSelection([])` -> `.all`、`SelfTest.parseSuiteSelection(["mapping"])` -> `.single("mapping")`、`SelfTest.parseSuiteSelection(["nonexistent"])` -> `.unknown("nonexistent")`；并在 CLI 集成测试中执行 `.build/AgentController --self-test mapping`（断言退出码 `0` 且仅运行 `mapping`）与 `.build/AgentController --self-test nonexistent`（断言退出码 `2` 且 stderr 包含可用套件列表）。

- [x] **步骤 2：确认有效红**

  先保留旧 `main.swift` 的 `startupArgs == ["--self-test"]` 入口与最小 `TestContext` 桩，运行：
  `./build.sh && .build/AgentController --self-test mapping`
  预期：返回退出码 `2` 并报 `未知参数: mapping`（无法按套件过滤）；`TestContext` 输出格式测试断言失败。

- [x] **步骤 3：最小实现**

  1. 创建 `Sources/AgentController/App/TestContext.swift`，实现 `TestContext`（提取 `Sources/...` 相对路径并在失败时严格输出 `FAIL [<suite>] <relpath>:<line> <message>`）。
  2. 重构 `SelfTest.swift` 为 7 个具名套件（`audio` / `config` / `mapping` / `actions` / `hid` / `health` / `ui`），提供 `SelfTest.parseSuiteSelection(_:)` 与 `SelfTest.run(arguments:)`；更新各模块 `selfCheck(into ctx: TestContext)` 让每一条子断言携带真实的 `#filePath`/`#line`；更新 `main.swift` 在单实例锁之前处理 `startupArgs.first == "--self-test"` 并透传剩余参数。
  3. 升级 `.github/workflows/ci.yml`：
     - `on:` 开放所有分支 `push`、`pull_request`、`workflow_dispatch`；
     - `bash -n scripts/*.sh`；
     - Debug `./build.sh` 与 `RELEASE=1 ./build.sh` 均把 `swiftc` 报错行转换为 `::error file=...,line=...,col=...::...`；
     - `.build/AgentController --self-test` 提取全部 `^FAIL \[([^]]+)\] ([^:]+):([0-9]+) (.*)$` 为 `::error file=\2,line=\3::[\1] \4`（不加 `head -10` 截断）；
     - 在 `$RUNNER_TEMP/ci-signing.keychain-db` 生成临时自签证书 `"AgentController Dev"`，导出 `AGENTCONTROLLER_SIGNING_KEYCHAIN`，依次运行 `scripts/package.sh` 与 `scripts/package-lint.sh`（并在 `if: always()` 步骤删除临时钥匙串）；
     - 运行 `scripts/package-test.sh` 并上传 `dist/AgentController-Test.zip` 工件；
     - 移除 `--snapshot` 的 `continue-on-error: true`，校验截图目录非空且无错误退出，上传 `ui-snapshots`。
  4. 同步升级 `.github/workflows/release.yml` 为 `AgentController`、`AgentController Dev`、`com.agentcontroller.app` 与 `.build/AgentController`。

- [x] **步骤 4：确认绿并跑快检**

  运行：
  `bash -n scripts/*.sh && ./build.sh && .build/AgentController --self-test mapping && (.build/AgentController --self-test nonexistent 2>&1; echo "exit=$?")`
  预期：`--self-test mapping` 以退出码 `0` 通过；`--self-test nonexistent` 输出可用套件列表并以 `exit=2` 退出；全量 `.build/AgentController --self-test` 输出 `SELF-TEST PASS`。

- [x] **步骤 5：提交**

  `git commit -m "feat(T02): add modular --self-test suite diagnostics and full-branch xcode-27 CI gates"`

红转绿记录：有效红经 `xcode-27` CI Run `47824415661` 确认（`TestContext` 输出格式与 `SelfTest.parseSuiteSelection` 双双失败）；实现后经 `xcode-27` CI Run `47826456601` 全绿（`test` 3m54s、`package-gate` 含临时证书+`package-lint.sh`+`AgentController-Test.zip` 7m15s、`ui-snapshots` 严格模式 3m54s）。

---

### 任务 3：合成事件进程自签防自环、`SlotResolver.merge` 单一事实源与 `ActionRunner` 主线程契约

**交付与验证**：所有本进程合成的键盘 `CGEvent`（覆盖 `ActionRunner`、`WorkspaceActions`、`MacroEngine`、`VoiceTrigger` 与 `TapEngine.releaseNativeHeld`）均打上 `SyntheticEventMarker.tag = 0x4147_4354`，`TapEngine` 命中自签标记立即原样放行（`F13–F20` 不再被误吞或改写为方向键）；`SlotResolver.merge` 成为 `KeyBinding` 槽位合并的唯一实现（`MappingEngine`、`MappingDetailResolver`、`Presets`、`AppModel` 全部复用）；`MappingEngine` 统一经 `mainDispatch` 调用 `ActionRunning.run(_:)` 兑现主线程契约；`ActionRunner` 的 `lock_screen` 改用合成 `⌃⌘Q`（带自签标记）替代已移除的 `CGSession`。覆盖 Requirement「合成 CGEvent 进程自签与防自环拦截」（Scenario 1）与 MODIFIED Requirement 2 的主线程契约部分。

**文件**：

- 创建：`Sources/AgentController/HID/SyntheticEventMarker.swift`
- 修改：`Sources/AgentController/HID/KeyRemapper.swift`（`TapEngine.shouldPassThrough(userData:)` 与 `TapEngine.handle` 放行自签事件、`releaseNativeHeld()` 打标）
- 修改：`Sources/AgentController/Actions/ActionRunner.swift`（`keyCodes` 补齐 `f13`–`f20`；`keyStroke`/`synth` 写入自签标记；`lock_screen` 改为 `lockScreenStroke` `⌃⌘Q`）
- 修改：`Sources/AgentController/Actions/WorkspaceActions.swift`（`postKey` 写入自签标记）
- 修改：`Sources/AgentController/Actions/Macro.swift`（`LiveMacroPrimitives.typeText` 写入自签标记，`perform` 增加 `Thread.isMainThread` 防主线程重入死锁）
- 修改：`Sources/AgentController/Actions/VoiceTrigger.swift`（`post(down:config:)` 写入自签标记）
- 修改：`Sources/AgentController/Mapping/SlotResolver.swift`（新增 `merge(base:overlay:) -> KeyBinding?`、`binding(in:profile:key:) -> KeyBinding?`、`mergeInto(_:dst:force:)`）
- 修改：`Sources/AgentController/Mapping/MappingEngine.swift`（`binding(for:)` 委托 `SlotResolver.merge`；所有 `runner.run(...)` 统一走 `runAction(_:)` 经 `mainDispatch` 投递；队列名改为 `com.agentcontroller.mapping`）
- 修改：`Sources/AgentController/Mapping/Presets.swift`（`merge` 委托 `SlotResolver.mergeInto`）
- 修改：`Sources/AgentController/UI/MappingDetailView.swift`（`MappingDetailResolver.binding` 委托 `SlotResolver.binding`）
- 修改：`Sources/AgentController/UI/AppModel.swift`（`mergeBinding` 委托 `SlotResolver.mergeInto`）
- 测试：`Sources/AgentController/App/SelfTest.swift`

**接口**：

- 消费：T02 的 `TestContext`、`SelfTest.run(arguments:)`
- 产出：
  - `enum SyntheticEventMarker`: `static let tag: Int64 = 0x4147_4354`、`static func mark(_ event: CGEvent)`、`static func isSynthetic(_ event: CGEvent) -> Bool`
  - `TapEngine.shouldPassThrough(userData: Int64) -> Bool`
  - `SlotResolver.merge(base: KeyBinding?, overlay: KeyBinding?) -> KeyBinding?`
  - `SlotResolver.binding(in config: MappingConfig, profile: String, key: RemoteKey) -> KeyBinding?`
  - `SlotResolver.mergeInto(_ src: KeyBinding, dst: inout KeyBinding, force: Bool)`
  - `ActionRunner.lockScreenStroke: (keyCode: CGKeyCode, deviceBit: UInt64, mask: CGEventFlags)`（`12`, `0x01 | 0x08`, `[.maskControl, .maskCommand]`）
  - `MappingEngine.runAction(_ action: Action)`（经注入 `mainDispatch` 调用 `runner.run(action)`）

- [x] **步骤 1：写失败测试**

  在 `SelfTest.swift` 的 `hid` / `actions` / `mapping` 套件中编写以下测试：
  1. `合成 F13 至 F20 按键不被自身 TapEngine 误吞或改写为方向键`：断言 `SyntheticEventMarker.tag == 0x4147_4354`；断言 `TapEngine.shouldPassThrough(userData: SyntheticEventMarker.tag) == true` 且 `TapEngine.shouldPassThrough(userData: 0) == false`；构造 `CGEvent(keyboardEventSource: nil, virtualKey: 105, keyDown: true)`（`F13`，遥控器左方向键中转码），调用 `SyntheticEventMarker.mark(ev)` 后断言 `SyntheticEventMarker.isSynthetic(ev) == true` 且 `TapEngine.classifyRelayEvent(keycode: 105, userData: ev.getIntegerValueField(.eventSourceUserData), suspended: false)` 返回 `.passThrough`（即使 `suspended == true` 同样返回 `.passThrough`，而未标记的 `userData == 0` 返回 `.intercept(.left)`）；断言 `ActionRunner.keyCodes["f13"] == 105` 及 `f14`–`f20` 均存在。
  2. `SlotResolver.merge 单一事实源`：断言 `SlotResolver.merge(base:overlay:)` 对 `tap/hold/double/gesture/layers` 逐槽位合并，且 `MappingDetailResolver.binding(in:profile:key:)` 与 `SlotResolver.binding(in:profile:key:)` 结果恒等；断言 `SlotResolver.mergeInto(_:dst:force:)` 在 `force == false` 不覆盖已有槽、`force == true` 覆盖已有槽。
  3. `MappingEngine 经 mainDispatch 统一在主线程调用 ActionRunner`：用自定义 `mainDispatch` 计数器构造 `MappingEngine`（记录进入 `mainDispatch` 时的标记），触发一次 `tap` 与一次 `hold`，断言 `RecordingRunner.run` 每次执行均发生在 `mainDispatch` 闭包内部（计数器精确递增）；断言 `ActionRunner.lockScreenStroke` 为 `keyCode == 12`（`q`）且含 `.maskControl` 与 `.maskCommand`。

- [x] **步骤 2：确认有效红**

  先放空桩（`shouldPassThrough` 返回 `false`、`lockScreenStroke` 返回占位值）让工程编译，运行：
  `./build.sh && .build/AgentController --self-test hid && .build/AgentController --self-test actions && .build/AgentController --self-test mapping`
  预期：上述 3 组断言明确报 `FAIL [<suite>] <file>:<line>`（自签事件被误判为拦截、`runner.run` 未经过 `mainDispatch` 计数器、`lockScreenStroke` 不匹配 `⌃⌘Q`）。

- [x] **步骤 3：最小实现**

  1. 创建 `Sources/AgentController/HID/SyntheticEventMarker.swift`。
  2. 在 `KeyRemapper.swift` 增加 `TapEngine.shouldPassThrough(userData:)` 与 `TapEngine.classifyRelayEvent(keycode:userData:suspended:)`，并在 `TapEngine.handle` 中优先检查 `SyntheticEventMarker.isSynthetic(event)` 直接放行；在 `releaseNativeHeld()` 打标。
  3. 在 `ActionRunner.swift` 补齐 `f13`–`f20` 键码，为 `keyStroke` / `synth` 写入 `SyntheticEventMarker.mark(...)`，将 `lock_screen` 改为按 `lockScreenStroke` 合成 `⌃⌘Q`；在 `WorkspaceActions.postKey`、`Macro.swift`、`VoiceTrigger.post` 写入 `SyntheticEventMarker.mark(...)`。
  4. 在 `SlotResolver.swift` 实现 `merge(base:overlay:)`、`binding(in:profile:key:)`、`mergeInto(_:dst:force:)`，并让 `MappingEngine`、`MappingDetailResolver`、`Presets`、`AppModel` 全部复用，删除 4 处重复合并代码。
  5. 在 `MappingEngine.swift` 增加 `private func runAction(_ action: Action) { mainDispatch { [runner] in runner.run(action) } }`，将引擎内部所有直接 `runner.run(...)` 替换为 `runAction(...)`；在 `LiveMacroPrimitives.perform` 中增加 `Thread.isMainThread` 判定。

- [x] **步骤 4：确认绿并跑快检**

  运行：
  `bash -n scripts/*.sh && ./build.sh && .build/AgentController --self-test hid && .build/AgentController --self-test actions && .build/AgentController --self-test mapping`
  预期：全部通过。

- [x] **步骤 5：提交**

  `git commit -m "feat(T03): add SyntheticEventMarker anti-loop, unify SlotResolver.merge, enforce main-thread ActionRunner"`

红转绿记录：有效红经 `xcode-27` CI Run `47829436763` 确认（`mapping`/`actions`/`hid` 三套件 9 条新增断言全部精准报 `FAIL`）；实现后经 `xcode-27` CI Run `47830041306` `test` 作业全绿（Debug/Release 构建与全部 7 个自检套件通过）。

---

### 任务 4：宏文本双轨真实键码合成

**交付与验证**：`MacroEngine.typeText` 对 ASCII 可打印字符（`0x20...0x7E`）以及 `\n`/`\t` 按 ANSI 美式键盘映射反查 `(CGKeyCode, shift)` 逐字符发送真实虚拟键码 `keyDown`/`keyUp`（带 `.maskShift`、`SyntheticEventMarker` 与 `4ms` 字符间隔）；对非 ASCII Unicode 片段沿用不拆分 UTF-16 代理对的分块 `keyboardSetUnicodeString` 注入（同样携带 `SyntheticEventMarker`）。覆盖 Requirement「宏文本双轨真实键码合成」（Scenario 1–2）。

**文件**：

- 修改：`Sources/AgentController/Actions/Macro.swift`（新增 `MacroTextToken`、`MacroEngine.ansiKey(for:)`、`MacroEngine.tokenizeText(_:unicodeChunkSize:)`；更新 `LiveMacroPrimitives.typeText(_:)` 消费 `tokenizeText` 并设置 `SyntheticEventMarker` 与队列名 `com.agentcontroller.macro`）
- 测试：`Sources/AgentController/App/SelfTest.swift`（`actions` 套件）

**接口**：

- 消费：T03 的 `SyntheticEventMarker.mark(_:)`
- 产出：
  - `enum MacroTextToken: Equatable { case key(code: CGKeyCode, shift: Bool); case unicodeChunk([UInt16]) }`
  - `MacroEngine.ansiKey(for scalar: UnicodeScalar) -> (code: CGKeyCode, shift: Bool)?`
  - `MacroEngine.tokenizeText(_ text: String, unicodeChunkSize: Int = 20) -> [MacroTextToken]`

- [x] **步骤 1：写失败测试**

  在 `SelfTest.swift` 的 `actions` 套件中编写以下两个 Scenario 测试：
  1. `在安全输入框中通过宏输入含大小写字母、数字与符号的命令或口令`：对 `"Sudo_Pass!42\n"` 调用 `MacroEngine.tokenizeText("Sudo_Pass!42\n")`，断言产出全部为 `.key(...)` token（零 `.unicodeChunk`），其中 `'S'` 为 `.key(code: 1, shift: true)`、`'_'` 为 `.key(code: 27, shift: true)`、`'!'` 为 `.key(code: 18, shift: true)`、`'4'` 为 `.key(code: 21, shift: false)`、`'\n'` 为 `.key(code: 36, shift: false)`；遍历全部 95 个可打印 ASCII 标量（`0x20...0x7E`）及 `'\n'`、`'\t'` 断言 `ansiKey(for:)` 均非 `nil`，且 `\r\n` 只产生单个 `kVK_Return(36)`。
  2. `宏文本包含中文与非 BMP Unicode 字符时不拆分 UTF-16 代理对`：构造 `"cd /tmp && echo " + String(repeating: "测", count: 19) + "\u{1F680}完成\n"`，调用 `MacroEngine.tokenizeText(..., unicodeChunkSize: 20)`，断言前缀 ASCII 为逐个 `.key`、中段非 ASCII 切分为完整代理对不拆分的 `.unicodeChunk`（无 `\u{FFFD}`、拼接回原 UTF-16 逐单元相等）、末尾 `'\n'` 为 `.key(code: 36, shift: false)`。

- [x] **步骤 2：确认有效红**

  先放 `tokenizeText` 桩（整串退回单个 `.unicodeChunk`）与 `ansiKey` 返回 `nil`，运行：
  `./build.sh && .build/AgentController --self-test actions`
  预期：Scenario 1 断言失败（实际产出 `.unicodeChunk` 而非逐个 ANSI `.key`）；全部 95 个 ASCII 覆盖断言失败。

- [x] **步骤 3：最小实现**

  1. 在 `Sources/AgentController/Actions/Macro.swift` 建立完整 ANSI US 键表（95 个可打印 ASCII `0x20...0x7E` + `'\n'`/`'\r'` -> `36` + `'\t'` -> `48`），实现 `MacroEngine.ansiKey(for:)` 与 `MacroEngine.tokenizeText(_:unicodeChunkSize:)`（将连续非 ASCII 标量聚合并调用既有 `utf16Chunks(_:size:)` 分块）。
  2. 更新 `LiveMacroPrimitives.typeText(_:)`：对 `.key(code, shift)` 发送真实 `virtualKey: code` 的 `keyDown`/`keyUp`（`shift == true` 时挂 `.maskShift` + 左 Shift 设备位 `0x02`，均调用 `SyntheticEventMarker.mark`，间隔 `4ms`）；对 `.unicodeChunk(chunk)` 沿用 `virtualKey: 0` + `keyboardSetUnicodeString` + `SyntheticEventMarker.mark`，间隔 `8ms`。

- [x] **步骤 4：确认绿并跑快检**

  运行：
  `bash -n scripts/*.sh && ./build.sh && .build/AgentController --self-test actions`
  预期：全部通过。

- [x] **步骤 5：提交**

  `git commit -m "feat(T04): synthesize ASCII macro text via real ANSI keycodes with surrogate-safe Unicode fallback"`

红转绿记录：有效红经 `xcode-27` CI Run `47831010468` 确认（`actions` 套件 3 组新断言全部精准报 `FAIL`）；实现后经 `xcode-27` CI Run `47831672561` `test` 作业全绿（Debug/Release 构建与全部 7 个自检套件通过）。

---

### 任务 5：核心状态机盲操修复（去 `TransientSystemUI`、单模态互斥、逃生键门控、返回键连发与 `v9` 电源键）

**交付与验证**：彻底移除 `TransientSystemUI` 20s 调度中心盲猜计时器与 `TapRoute.systemUICapture`；实现 `uiCapture` / `MouseMode` / `lockedLayer` 三者单模态互斥；硬编码 `1.5s` 菜单长按逃生仅在按下瞬间已处于非基础态时生效；层 0 基础态 `deleteAllOnHold == false` 时按住 `返回` 键达阈值后每 `75ms` 连续退格并在松开/切层/暂停时立即停止；升级 `MappingConfig.currentVersion = 9`，默认电源键重整为 `tap = .mouseMode`、`hold = .system("display_sleep")`，平滑迁移未自定义旧默认且保留用户自定义绑定。覆盖 REMOVED Requirement「Home 调度中心 20 秒盲猜接管态」、ADDED Requirement「基础态返回键长按连续退格」（Scenario 1）与 MODIFIED Requirement「单模态互斥、逃生键门控与电源键默认映射」（Scenario 1–4）。

**文件**：

- 修改：`Sources/AgentController/Actions/WorkspaceActions.swift`（删除 `enum TransientSystemUI`）
- 修改：`Sources/AgentController/Actions/ActionRunner.swift`（移除 `mission_control` 中的 `TransientSystemUI.markMissionControlEntered()`）
- 修改：`Sources/AgentController/HID/KeyRemapper.swift`（移除 `directionVerdict` 与 `TapEngine.handle` 中的 `systemUICapture`）
- 修改：`Sources/AgentController/Actions/MouseMode.swift`（新增 `var onActiveChanged: ((Bool) -> Void)?`，队列名改为 `com.agentcontroller.mousemode`）
- 修改：`Sources/AgentController/Mapping/MappingEngine.swift`（移除 `TapRoute.systemUICapture` 与 `TransientSystemUI` 分支；新增 `static let backRepeatIntervalMs = 75` 与连续退格定时循环；新增单模态互斥与可注入 mouse hooks + `onDismissOverlay` + `onTapRouteChanged`；实现 `menu` `keyDown` 非基础态逃生前置门控）
- 修改：`Sources/AgentController/App/Contracts.swift`（`MappingConfig.currentVersion = 9`）
- 修改：`Sources/AgentController/App/AppServices.swift`（`defaultConfig()` 电源键改 `tap: .mouseMode, hold: .system("display_sleep")`；`migrateConfigIfNeeded` 增加 `v8 -> v9` 迁移；接线 `MouseMode.shared.onActiveChanged` 触发 `engine.refreshTapRoute()`）
- 修改：`Sources/AgentController/UI/GUIAppDelegate.swift`（接线 `km.engine.onDismissOverlay` 调用 `overlayCenter?.close()`）
- 测试：`Sources/AgentController/App/SelfTest.swift`、`Sources/AgentController/Mapping/MappingEngine.swift`

**接口**：

- 消费：T03 的 `SlotResolver.merge(base:overlay:)`、`MappingEngine.runAction(_:)`
- 产出：
  - `MappingConfig.currentVersion == 9`
  - `MappingEngine.backRepeatIntervalMs == 75`
  - `MappingEngine.onDismissOverlay: (() -> Void)?`（切入层/鼠标模式需要关闭活跃浮层时于主线程回调）
  - `MappingEngine.onTapRouteChanged: ((TapRoute) -> Void)?`（快照变化时回调，供 T07 监听捕获态）
  - `MappingEngine.refreshTapRoute()`（外部模态如 `MouseMode` 状态变化时刷新快照）
  - `MouseMode.onActiveChanged: ((Bool) -> Void)?`

- [x] **步骤 1：写失败测试**

  在 `MappingEngine` / `SelfTest.swift`（`mapping` 与 `config` 套件）编写以下全部 Scenario 测试（并移除过时的 `TransientSystemUI` / `FX-2` 旧断言）：
  1. `基础态长按菜单键超过 1.5 秒不会误关刚弹出的系统功能菜单`：层 0 基础态且 `menu.hold = .overlay("system_menu")`（`holdMs = 350`），当 `runner` 收到 `.overlay("system_menu")` 时回调 `engine.setOverlayCapture { _ in }`；模拟 `menu` 按下 -> 推进 `350ms`（确认打开浮层且 `uiCapture == true`）-> 再推进 `1450ms`（总计 `1800ms`）-> 松开 `menu`；断言 `onEscapeHatch` 调用次数为 `0` 且 `engine.tapRoute.uiCapture == true`。
  2. `在层 2 或鼠标模式下长按菜单键 1.5 秒触发全局逃生回到基础态`：分别测试锁定层 2 与鼠标模式激活态下按下 `menu` 满 `1500ms`，断言强制清零锁定层、退出鼠标模式、调用 `onEscapeHatch` 并回到层 0。
  3. `鼠标模式下按 TV 自动退出鼠标模式并切入层 2 控制模式`：使用注入的假鼠标态启动鼠标模式，单击 `TV`（`tap = .layerToggle(2)`），断言鼠标模式变为 `false`、`effectiveLayer == 2`、收到 `layerChanged(2)`，随后按方向键走层 2 绑定而非鼠标消费；同时反向验证层 2 中触发 `.mouseMode` 自动退出层 2（`effectiveLayer == 0`），以及打开浮层（`setOverlayCapture(nonNil)`）自动退出层 2 与鼠标模式。
  4. `按住返回键连续删除多个字符并在松手后立即停止`：层 0、`deleteAllOnHold == false`、`holdMs = 350`、`backRepeatIntervalMs = 75`；按下 `.back` 并推进 `580ms` 后松开，再推进 `300ms`；断言精准触发 4 次 `.keyStroke(key: "delete", mods: [])`（对应 `350 / 425 / 500 / 575ms`），松开后无额外触发；补充验证 `deleteAllOnHold == true` 仍只触发一次全选+删除，以及按住中途进入暂停或切层立即停止连发。
  5. `旧版默认电源键配置平滑迁移至 v9 且保留用户自定义绑定`：测试 `defaultConfig().profiles["global"]?["power"]` 为 `tap == .mouseMode && hold == .system("display_sleep")`；测试 `v8` 旧默认配置 A（`tap = display_sleep, hold = mouseMode` 或 `hold = nil`）迁移至 `v9` 后变为 `tap = .mouseMode, hold = .system("display_sleep")`；测试用户自定义配置 B（`tap = .openApp("com.mitchellh.ghostty")`）迁移至 `v9` 后保持 `.openApp("com.mitchellh.ghostty")` 不变。

- [x] **步骤 2：确认有效红**

  运行：
  `./build.sh && .build/AgentController --self-test mapping && .build/AgentController --self-test config`
  预期：上述 5 组新 Scenario 测试全部在断言处明确报 `FAIL`（菜单长按 1800ms 触发逃生关掉浮层、鼠标模式下按 TV 没退鼠标模式、返回键长按 580ms 仅发 1 次 Delete、`currentVersion == 8` 且电源键默认仍为 `tap = display_sleep`）。

- [x] **步骤 3：最小实现**

  1. 删除 `TransientSystemUI` 及全部调用点（`WorkspaceActions.swift`、`ActionRunner.swift`、`KeyRemapper.swift`、`MappingEngine.swift`），从 `TapRoute` 移除 `systemUICapture`。
  2. 在 `MouseMode.swift` 增加 `onActiveChanged` 回调，在 `activateLocked()` / `deactivateLocked()` 触发通知。
  3. 在 `MappingEngine.swift`：
     - 将 `MouseMode` 交互抽成默认指向 `MouseMode.shared` 的可注入闭包（`isMouseActive`/`handleMouseKey`/`deactivateMouse`）；
     - 实现单模态互斥：`setOverlayCapture(nonNil)` 清 `lockedLayer` + `deactivateMouse()`；`toggleLayer(n)` 进入非 0 层时 `deactivateMouse()` + 清 `overlayHandler` 并触发 `onDismissOverlay`；`perform(.mouseMode)` 在即将开启鼠标模式时清 `lockedLayer` + 清 `overlayHandler` 并触发 `onDismissOverlay`；
     - `publishTapRoute()` 同步填充 `mouseCapture: isMouseActive()` 并在快照变化时调用 `onTapRouteChanged?(route)`；新增 `refreshTapRoute()`；
     - `_handle` 处理 `event.key == .menu && event.isDown` 时仅在 `lockedLayer != 0 || momentaryLayer != nil || overlayHandler != nil || isMouseActive()` 为真时启动 `1500ms` 逃生定时器；
     - `onHoldTimer(.back, token)` 在 `effectiveLayer == 0 && config.settings.deleteAllOnHold != true` 时触发首击 Delete 后启动每 `75ms` 的 `onBackRepeatTimer(token)`，任意松键/切层/浮层/暂停/复位自动失效停止。
  4. 更新 `Contracts.swift`（`MappingConfig.currentVersion = 9`）与 `AppServices.swift`（`defaultConfig()` 电源键、`migrateConfigIfNeeded` `v8 -> v9` 逻辑、接线 `MouseMode.shared.onActiveChanged`），并在 `GUIAppDelegate.swift` 接线 `onDismissOverlay`。

- [x] **步骤 4：确认绿并跑快检**

  运行：
  `bash -n scripts/*.sh && ./build.sh && .build/AgentController --self-test mapping && .build/AgentController --self-test config`
  预期：全部通过。

- [x] **步骤 5：提交**

  `git commit -m "feat(T05): remove TransientSystemUI, add modal mutex, escape pre-gate, back repeat, and v9 power key"`

红转绿记录：有效红经 `xcode-27` CI Run `47833088607` 确认（`config` v9 与 `mapping` 逃生门控/单模态互斥/返回连发共 9 条新断言全部精准报 `FAIL`）；实现后经 `xcode-27` CI Run `47833907106` `test` 作业全绿（Debug/Release 构建与全部 7 个自检套件通过）。

---

### 任务 6：`FocusInput` 超时保护、`WindowSwitcher` 统一焦点与多显示器活跃屏定位

**交付与验证**：`FocusInput` 施加单节点 AX IPC `0.25s` 超时与单次遍历 `400ms` 总预算上限，且彻底移除几何中心点击兜底（不再篡改系统鼠标指针）；`WindowSwitcher` 的「全局」与「当前 App」范围统一基于 `allWindows()`（含跨桌面/最小化标准窗口）过滤，打开窗口选择器且候选数 `>= 2` 时初始默认选中 `index = 1`（上一窗口，按 OK 立即切回）；新增 `ActiveScreen`（光标屏 > 前台窗屏 > 主屏）驱动全部浮层、HUD、速查窗、提示条与角落胶囊定位，并将 `MouseMode` 光标移动边界扩展至全部在线显示器的桌面并集。覆盖 MODIFIED Requirement「窗口选择器默认焦点、多显示器跟随与主线程/超时安全动作执行」（Scenario 1–2）。

**文件**：

- 创建：`Sources/AgentController/UI/ScreenGeometry.swift`（`ScreenBox`、`ActiveScreen.resolve(...)`、`ActiveScreen.current(frontAppPid:)`、`DisplayBounds.union(of:)`、`DisplayBounds.clamp(_:to:)`、`DisplayBounds.onlineDisplayBounds()`）
- 修改：`Sources/AgentController/Actions/FocusInput.swift`（`ipcTimeoutSeconds = 0.25`、`totalBudgetMs = 400`、`AXUIElementSetMessagingTimeout`、带时间预算的 BFS 遍历、删除 `center(of:)` 与 `click(at:)` 兜底）
- 修改：`Sources/AgentController/Actions/WindowSwitcher.swift`（`pickerEntries` 统一基于 `allWindows()`；新增 `initialPickerIndex(count:) -> Int` 与可测纯过滤函数 `pickerEntries(from:currentAppOnly:frontPid:appLookup:)`）
- 修改：`Sources/AgentController/Actions/MouseMode.swift`（`tick()` 改用 `DisplayBounds.onlineDisplayBounds()` 与 `DisplayBounds.clamp(_:to:)` 支持多显示器跨屏移动）
- 修改：`Sources/AgentController/UI/OverlayCenter.swift`（`reloadPickerEntries()` 用 `WindowSwitcher.initialPickerIndex(count:)`；`showPanel`、`noteLayer` HUD、`showHintBar` 改用 `ActiveScreen.current`）
- 修改：`Sources/AgentController/UI/MappingDetailView.swift`（`MappingQuickLookController.show` 定位到 `ActiveScreen.current`）
- 修改：`Sources/AgentController/UI/StatusItemController.swift`（`FloatingBadgeController.show` 定位到 `ActiveScreen.current`）
- 测试：`Sources/AgentController/App/SelfTest.swift`（`actions` 与 `ui` 套件）

**接口**：

- 消费：T02 的 `TestContext`、`SelfTest.run(arguments:)`
- 产出：
  - `FocusInput.ipcTimeoutSeconds: Float` (`0.25`)、`FocusInput.totalBudgetMs: Int` (`400`)
  - `FocusInput.findBestWithinBudget(budgetMs:nowMs:step:)`（纯时间预算遍历原语，供生产 BFS 与单测共用）
  - `WindowSwitcher.initialPickerIndex(count: Int) -> Int`
  - `struct ScreenBox: Equatable { let frame: CGRect; let visibleFrame: CGRect }`
  - `ActiveScreen.resolve(cursorPoint: CGPoint, frontWindowFrame: CGRect?, screens: [ScreenBox]) -> ScreenBox?`
  - `ActiveScreen.current(frontAppPid: pid_t?) -> NSScreen?`
  - `DisplayBounds.union(of rects: [CGRect]) -> CGRect`、`DisplayBounds.clamp(_ point: CGPoint, to rects: [CGRect]) -> CGPoint`

- [x] **步骤 1：写失败测试**

  在 `SelfTest.swift` 的 `actions` 与 `ui` 套件中编写以下测试：
  1. `打开窗口选择器后直接按 OK 立即切回上一个窗口`：断言 `WindowSwitcher.initialPickerIndex(count: 3) == 1`、`initialPickerIndex(count: 2) == 1`、`initialPickerIndex(count: 1) == 0`、`initialPickerIndex(count: 0) == 0`；构造跨桌面 + 最小化的统一窗口集 `[W0(pid:10), W1(pid:20, onOtherSpace:true), W2(pid:10, isMinimized:true)]`，调用 `WindowSwitcher.pickerEntries(from:currentAppOnly:true, frontPid:10, appLookup:)` 断言返回 `[W0, W2]`（保留同 App 最小化/跨桌面窗口）且默认定位索引为 `1`（`W2`），`currentAppOnly: false` 返回 `[W0, W1, W2]` 且默认定位索引为 `1`（`W1`）。
  2. `前台 Electron 应用无响应时触发聚焦输入框不会卡死按键队列`：断言 `FocusInput.ipcTimeoutSeconds == 0.25` 与 `FocusInput.totalBudgetMs == 400`；用虚拟时钟模拟单次 AX 查询耗时 `250ms`、共 10 个节点，调用 `FocusInput.findBestWithinBudget(budgetMs: 400, ...)`，断言在第 2 次节点后因总耗时达 `400ms` 立即安全中止（访问节点数 `<= 2`），不抛出异常且返回当前最优候选或 `nil`。
  3. `多显示器活跃屏定位与鼠标跨屏并集边界`：构造双屏布局（左外接屏 `[-1920, 0, 1920, 1080]`，主屏 `[0, 0, 1440, 900]`），断言：(a) 光标在左屏 `(-500, 300)` 时 `ActiveScreen.resolve` 优先返回左屏；(b) 光标越界不在任一屏且前台窗在左屏时回退左屏；(c) 两者均未命中时回退主屏；(d) `DisplayBounds.clamp(CGPoint(x: -500, y: 300), to: [main, left])` 保持在左屏内不被截断到主屏 `x = 0`，且越过左屏外边界 `(-2500, 300)` 夹紧至 `(-1920, 300)`。

- [x] **步骤 2：确认有效红**

  先放入最小可编译桩（`initialPickerIndex` 返回 `0`、`ActiveScreen.resolve` 恒返 `screens.first`、`DisplayBounds.clamp` 仅夹紧到 `screens.first`），运行：
  `./build.sh && .build/AgentController --self-test actions && .build/AgentController --self-test ui`
  预期：上述 3 组断言明确报 `FAIL`（`initialPickerIndex(count: 3)` 实得 `0`、`findBestWithinBudget` 超出预算、多屏光标被夹到主屏）。

- [x] **步骤 3：最小实现**

  1. 创建 `Sources/AgentController/UI/ScreenGeometry.swift` 实现 `ScreenBox`、`ActiveScreen` 与 `DisplayBounds`。
  2. 在 `FocusInput.swift` 设置 `AXUIElementSetMessagingTimeout(axApp, ipcTimeoutSeconds)`，接入 `findBestWithinBudget(budgetMs: totalBudgetMs, ...)` 控制 BFS 迭代预算，并删除 `center(of:)` 与 `click(at:)` 兜底代码。
  3. 在 `WindowSwitcher.swift` 将 `pickerEntries` 统一基于 `allWindows()` 并实现 `initialPickerIndex(count:)`；在 `OverlayCenter.swift` 的 `reloadPickerEntries()` 中应用 `initialPickerIndex`。
  4. 在 `OverlayCenter.swift`（`showPanel`/`noteLayer`/`showHintBar`）、`MappingDetailView.swift`（`MappingQuickLookController.show`）与 `StatusItemController.swift`（`FloatingBadgeController.show`）中改用 `ActiveScreen.current(frontAppPid:)`；在 `MouseMode.swift` 的 `tick()` 中改用 `DisplayBounds.onlineDisplayBounds()` 与 `DisplayBounds.clamp(_:to:)`。

- [x] **步骤 4：确认绿并跑快检**

  运行：
  `bash -n scripts/*.sh && ./build.sh && .build/AgentController --self-test actions && .build/AgentController --self-test ui`
  预期：全部通过。

- [x] **步骤 5：提交**

  `git commit -m "feat(T06): enforce FocusInput timeouts, unify WindowSwitcher focus, add multi-display positioning"`

红转绿记录：有效红经 `xcode-27` CI Run `47835203963` 确认（`actions` 与 `ui` 套件 6 条新断言全部精准报 `FAIL`）；实现后经 `xcode-27` CI Run `47835991802` `test` 作业全绿（Debug/Release 构建与全部 7 个自检套件通过）。

---

### 任务 7：Secure Input 四态混合安全接管与 `IOHIDOnlyFilter` 动态路由

**交付与验证**：将 `KeyRemapper.MappingMode` 扩展为四态（`.relay` / `.secureInputBase` / `.secureInputCaptured` / `.secureInputPaused`），`IOHIDOnlyFilter` 按当前映射形态与暂停态动态放行按键集合（`.relay` 仅 `[.back]`；`.secureInputBase` 放行 `[.back, .home, .menu, .tv, .power]` 进 `MappingEngine` 同时保留 `方向/OK/音量±` 内核原生；`.secureInputCaptured` 全 11 主控键静默至 `F21` 且放行除 `.voice` 外全部非语音键进 `MappingEngine`；暂停态全键静默且放行空集 `[]`）；在 Secure Input 期间切入/退出层 2（或浮层/鼠标模式）自动热切 `hidutil` 映射与 `IOHIDOnlyFilter` 路由。覆盖 Requirement「Secure Input 混合安全接管与层 2 动态全键接管」（Scenario 1–3）。

**文件**：

- 修改：`Sources/AgentController/HID/KeyRemapper.swift`（`MappingMode` 四态、`mappingMode(secureInput:suspended:captured:)`、`isCaptured(route:)`、`pairs(for:)`、`mappingSatisfied(_:mode:)`；`TapEngine` 新增 `captured` 锁存、`setCaptured(_:)`、`onMappingModeChanged`、`onSecureInputChanged`，以及 `applySecureInput` / `setSuspended` / `start` / `stop` 同步更新路由与回调）
- 修改：`Sources/AgentController/App/AppServices.swift`（`IOHIDOnlyFilter` 新增线程安全 `allowedKeys(mode:suspended:)`、`updateRouting(mode:suspended:)`；`AppServices.start()` 双向接线 `km.engine.onTapRouteChanged -> tap.setCaptured(KeyRemapper.isCaptured(route:))`、`tap.onMappingModeChanged -> filter.updateRouting(mode:suspended:)`、`tap.onSecureInputChanged -> self.onSecureInputChanged`；新增 `AppServices.onSecureInputChanged` 与只读 `isSecureInputActive`）
- 测试：`Sources/AgentController/App/SelfTest.swift`（`hid` 套件）

**接口**：

- 消费：T05 的 `MappingEngine.onTapRouteChanged`、`MouseMode.onActiveChanged`、无 `systemUICapture` 的 `TapRoute`
- 产出：
  - `KeyRemapper.MappingMode`: `.relay`, `.secureInputBase`, `.secureInputCaptured`, `.secureInputPaused`
  - `KeyRemapper.mappingMode(secureInput: Bool, suspended: Bool, captured: Bool = false) -> MappingMode`
  - `KeyRemapper.isCaptured(route: TapRoute) -> Bool`
  - `IOHIDOnlyFilter.allowedKeys(mode: KeyRemapper.MappingMode, suspended: Bool) -> Set<RemoteKey>`
  - `IOHIDOnlyFilter.updateRouting(mode: KeyRemapper.MappingMode, suspended: Bool)`
  - `TapEngine.setCaptured(_ captured: Bool)`、`TapEngine.onMappingModeChanged: ((KeyRemapper.MappingMode, Bool) -> Void)?`、`TapEngine.onSecureInputChanged: ((Bool) -> Void)?`
  - `AppServices.onSecureInputChanged: ((Bool) -> Void)?`、`AppServices.isSecureInputActive: Bool`

- [x] **步骤 1：写失败测试**

  在 `SelfTest.swift` 的 `hid` 套件中编写以下全部 3 个 Scenario 测试（替代原旧版 3 态 D11 测试并保持原有不引入新源键/在位判据测试）：
  1. `密码框基础态下原生回车与功能键触发宏并存`：构造 `MappingEngine`（层 0 `menu.tap = .macro(steps: [.text("sudo\n")])`）+ `TapEngine` + `IOHIDOnlyFilter` 接线；触发 `tap.applySecureInput(true)`，断言 `KeyRemapper.mode == .secureInputBase`、`pairs(for: .secureInputBase)` 中 `menu/home/tv/power/voice` 全映 `0x70(F21)` 且 `up/down/left/right/ok/volUp/volDown` 不在映射表中（保持内核原生）；经 `IOHIDOnlyFilter` 依次送入 `.menu`（down/up）与 `.ok`（down/up），断言 `MappingEngine` 执行了 `.menu` 宏动作，而 `.ok` 被 `IOHIDOnlyFilter` 过滤不进入 `MappingEngine`（由内核原生发回车）。
  2. `Secure Input 期间切入层 2 使用方向键或 OK 键触发宏并退出还原`：在 Secure Input 开启态下配置层 2 `up = .macro(steps: [.text("A")])` 与 `tv.tap = .layerToggle(2)`；经 `IOHIDOnlyFilter` 送入 `.tv` 单击，断言引擎进入层 2、`KeyRemapper.mode` 自动切到 `.secureInputCaptured`（全部 11 主控键映 `0x70`）、`IOHIDOnlyFilter` 放行 `.up`；送入 `.up` 单击断言宏 A 精确执行 1 次；再送入 `.tv` 单击退出层 2，断言 `KeyRemapper.mode` 立即还原为 `.secureInputBase`（方向/OK/音量回原生）且 `IOHIDOnlyFilter` 不再放行 `.up`。
  3. `暂停遥控期间进入或处于 Secure Input 全键完全静默`：设置 `suspended = true` 与 `secureInput = true`，断言 `KeyRemapper.mode == .secureInputPaused`（全部 11 主控键 + `voice` 映 `0x70`）且 `IOHIDOnlyFilter.allowedKeys(mode: .secureInputPaused, suspended: true).isEmpty`（同时验证常规态暂停 `IOHIDOnlyFilter.allowedKeys(mode: .relay, suspended: true).isEmpty`）；经 `IOHIDOnlyFilter` 依次送入 `.ok`、`.left`、`.menu`、`.back`，断言 `MappingEngine` 产出动作列表为空。

- [x] **步骤 2：确认有效红**

  先声明新枚举 case/函数签名桩（保持旧 3 态行为，`IOHIDOnlyFilter` 仍硬编码 `[.back]`），运行：
  `./build.sh && .build/AgentController --self-test hid`
  预期：Scenario 1 中 `.menu` 被 `IOHIDOnlyFilter` 过滤未执行宏；Scenario 2 中进层 2 后模式未切到 `.secureInputCaptured` 且 `.up` 未执行宏 A；Scenario 3 中暂停态 `.back` 仍被放行。

- [x] **步骤 3：最小实现**

  1. 在 `KeyRemapper.swift` 将 `MappingMode` 改为四态并更新 `mappingMode(secureInput:suspended:captured:)`、`isCaptured(route:)`、`pairs(for:)` 与 `mappingSatisfied(_:mode:)`。
  2. 在 `TapEngine` 中于 `PressState` 新增 `captured: Bool = false`，新增 `setCaptured(_:)`（在 `healthQueue` 上同步检查 `modeChanged`，若处于 Secure Input 且 `tap != nil && mappingInstalled` 则立即 `KeyRemapper.install()` 并回调 `onMappingModeChanged`）；在 `start()`、`stop()`、`setSuspended(_:)`、`applySecureInput(_:)` 中统一计算新模式并触发 `onMappingModeChanged` 与 `onSecureInputChanged`。
  3. 在 `AppServices.swift` 将 `IOHIDOnlyFilter` 升级为锁保护的动态路由集合（`allowedKeys(mode:suspended:)` + `updateRouting(mode:suspended:)`），在 `AppServices.start()` 完成 `MappingEngine` <-> `TapEngine` <-> `IOHIDOnlyFilter` 接线，并暴露 `onSecureInputChanged` 与 `isSecureInputActive`。

- [x] **步骤 4：确认绿并跑快检**

  运行：
  `bash -n scripts/*.sh && ./build.sh && .build/AgentController --self-test hid && .build/AgentController --self-test mapping`
  预期：全部通过。

- [x] **步骤 5：提交**

  `git commit -m "feat(T07): implement 4-state Secure Input hybrid takeover and dynamic IOHID routing"`

红转绿记录：有效红经 `xcode-27` CI Run `47837208597` 确认（`hid` 套件 9 条 Secure Input 四态与动态路由断言全部精准报 `FAIL`）；实现后经 `xcode-27` CI Run `47837784454` `test` 作业全绿（Debug/Release 构建与全部 7 个自检套件通过）。

---

### 任务 8：Secure Input 四处非抢焦 Tips 与 `--snapshot` 还原自查

**交付与验证**：当系统处于 Secure Input 且遥控已连接、未暂停时，在四处界面同步呈现纯文字加 SF Symbol 的安全输入提示（零 Emoji、全部非抢焦）：(1) 活跃屏右下角 `FloatingBadgeController` 点穿胶囊（层 0 显示 `安全输入 · 方向/OK原生 · 功能键与TV层可执行宏`，层 2 显示 `安全输入 · App 控制 · <App名>`，同时清掉旧胶囊里的鼠标/麦克风 Emoji）；(2) `showHintBar == true` 时活跃屏底 `HintBarView` 列出原生键、功能键宏摘要与 TV 层入口；(3) 菜单栏 `StatusPanelView` `statusLine` 显示 `已连接 · 安全输入（支持宏）`；(4) 设置窗顶部展示 `StatusBanner(.info)`（SF Symbol `lock.shield`）；退出 Secure Input 后全部安全输入提示自动清除。同步在 `SnapshotRunner` 新增 Secure Input 快照组完成云端视觉还原自查。覆盖 Requirement「Secure Input 非抢焦状态 Tips 提示」（Scenario 1）。

**界面还原**：

- 对照定稿：`DESIGN.md`（零 Emoji 规范、语义色与 `StatusBanner(.info)`、`lock.shield`、非抢焦 `.nonactivatingPanel` 规范）与 `.spec-dev/2026-12-07-02-agentcontroller-v1-core/spec/assets/v1-design-v16/index.html` 的 Secure Input 桌面提示与菜单栏状态面板。
- 涉及组件：`FloatingBadgeController`（活跃屏右下角点穿胶囊）、`HintBarView` / `HintBarCatalog`（活跃屏底提示条）、`StatusPanelView`（菜单栏状态行）、`StatusBanner(.info)` / `StatusIssue.secureInput`（设置窗顶部横幅，SF Symbol `lock.shield`）。
- 还原要点：零 Emoji、非抢焦不激活应用（`styleMask` 含 `.nonactivatingPanel` 且 `ignoresMouseEvents == true`）、浅色与深色模式文字对比度清晰不截断、退出 Secure Input 后自动收起不残留。

**文件**：

- 创建：`Sources/AgentController/UI/SecureInputTips.swift`（`SecureInputTips` 纯文案/状态/零 Emoji 校验与提示条构建器）
- 修改：`Sources/AgentController/UI/AppModel.swift`（新增 `@Published var secureInputActive = false` 与 `noteSecureInput(_ active: Bool)`）
- 修改：`Sources/AgentController/UI/DesignSystem.swift`（`StatusBanner` 支持可选 `symbol: String? = nil` 覆盖默认 `info.circle`，以渲染 `lock.shield`）
- 修改：`Sources/AgentController/UI/StatusIssue.swift`（新增 `case secureInput` 最低优先级提示，`bannerSymbol == "lock.shield"`，`bannerKind == .info`，`sidebarRow(.secureInput) == nil`）
- 修改：`Sources/AgentController/UI/SettingsWindow.swift`（`SettingsStatusEnvironment` 向 `StatusIssue.current` 传入 `secureInput: model.secureInputActive`）
- 修改：`Sources/AgentController/UI/StatusItemController.swift`（`StatusPanelView.statusParts`、`StatusItemController.tooltipText()` 与 `FloatingBadgeController.refresh()` 改由 `SecureInputTips` 驱动，清除旧鼠标/麦克风 Emoji 前缀）
- 修改：`Sources/AgentController/UI/OverlayCenter.swift`（`HintBarCatalog.visible(overlayActive:layer:secureInput:)` 与 `OverlayCenter.noteSecureInput(_ active: Bool)` 控制安全输入态屏底提示条显示/退出自动隐藏）
- 修改：`Sources/AgentController/UI/GUIAppDelegate.swift`（接线 `services.onSecureInputChanged` 到 `model.noteSecureInput` 与 `overlayCenter?.noteSecureInput`，同步更新 `remoteSuspended` / `connected` 变化时的提示条刷新）
- 修改：`Sources/AgentController/UI/SnapshotRunner.swift`（新增 `mapping-secure-input-{light,dark}`、`menubar-secure-input-{glass,fallback}-light` 与 `secure-input-tips-{light,dark}` 快照步骤）
- 测试：`Sources/AgentController/App/SelfTest.swift`（`ui` 套件）

**接口**：

- 消费：T06 的 `ActiveScreen.current(frontAppPid:)`；T07 的 `AppServices.onSecureInputChanged`、`TapEngine.onSecureInputChanged`
- 产出：
  - `enum SecureInputTips`: `badgeText(...) -> String?`、`statusParts(...) -> [String]`、`hintBarItems(...) -> [HintBarCatalog.Hint]`、`containsEmoji(_:) -> Bool`
  - `AppModel.secureInputActive: Bool`、`AppModel.noteSecureInput(_ active: Bool)`
  - `StatusIssue.secureInput`
  - `HintBarCatalog.visible(overlayActive: Bool, layer: Int, secureInput: Bool = false) -> Bool`
  - `OverlayCenter.noteSecureInput(_ active: Bool)`

- [x] **步骤 1：写失败测试**

  在 `SelfTest.swift` 的 `ui` 套件中编写以下测试：
  1. `聚焦终端 sudo 或密码框时展示非抢焦安全输入 Tips 并在退出后消失`：
     - 断言 `SecureInputTips.badgeText(secureInput: true, connected: true, suspended: false, activeLayer: 0, frontAppName: "Ghostty", mouseModeActive: false, voiceActive: false) == "安全输入 · 方向/OK原生 · 功能键与TV层可执行宏"`；
     - 断言层 2 叠加时返回 `"安全输入 · App 控制 · Ghostty"`；
     - 断言 `secureInput: false`（且层 0/非鼠标/非语音）或 `suspended: true` 或 `connected: false` 时 `badgeText(...) == nil`；
     - 断言 `SecureInputTips.statusParts(connected: true, suspended: false, secureInput: true, ...).joined(separator: " · ") == "已连接 · 安全输入（支持宏）"`，退出后回到 `"已连接 · 空闲"`；
     - 断言 `HintBarCatalog.visible(overlayActive: false, layer: 0, secureInput: true) == true` 且 `HintBarCatalog.visible(overlayActive: false, layer: 0, secureInput: false) == false`；
     - 断言 `SecureInputTips.hintBarItems(...)` 在安全输入层 0 下包含原生键提示、功能键动作/宏摘要与 TV 层入口，退出后为空；
     - 断言 `StatusIssue.current(degraded: false, missingPermission: nil, connected: true, suspended: false, secureInput: true) == .secureInput`，`StatusIssue.secureInput.bannerKind == .info`，`StatusIssue.secureInput.bannerSymbol == "lock.shield"`，`StatusIssue.sidebarRow(.secureInput) == nil`，且暂停优先级高于安全输入；
     - 断言所有 `SecureInputTips` 与 `StatusIssue` 输出文案通过 `!SecureInputTips.containsEmoji(...)`（严格零 Emoji，包括鼠标模式与录音中胶囊文案）。

- [x] **步骤 2：确认有效红**

  先放入 `SecureInputTips` 桩与 `StatusIssue.secureInput` 占位让工程编译，运行：
  `./build.sh && .build/AgentController --self-test ui`
  预期：上述安全输入胶囊文案、菜单栏状态行、屏底提示条可见性、`StatusIssue.secureInput` 优先级与零 Emoji 校验全部在断言处明确报 `FAIL`。

- [x] **步骤 3：最小实现**

  1. 创建 `Sources/AgentController/UI/SecureInputTips.swift` 实现全部纯文案/状态推导、`hintBarItems` 与 `containsEmoji`。
  2. 在 `DesignSystem.swift` 给 `StatusBanner` 增加 `symbol: String? = nil`；在 `StatusIssue.swift` 新增 `.secureInput` 分支与 `bannerSymbol`，在 `SettingsWindow.swift` 注入 `model.secureInputActive`。
  3. 在 `AppModel.swift` 新增 `secureInputActive` 与 `noteSecureInput(_:)`；在 `StatusItemController.swift` 接入 `SecureInputTips`（同时清除旧鼠标/麦克风 Emoji 前缀）；在 `OverlayCenter.swift` 扩展 `HintBarCatalog.visible` 并实现 `noteSecureInput(_:)`（面板维持 `.nonactivatingPanel` + `ignoresMouseEvents = true`）；在 `GUIAppDelegate.swift` 完成 `services.onSecureInputChanged` 接线。
  4. 在 `SnapshotRunner.swift` 新增 `mapping-secure-input-{light,dark}`、`menubar-secure-input-{glass,fallback}-light` 与 `secure-input-tips-{light,dark}` 步骤（驱动 `FloatingBadgeController` + `OverlayCenter.noteSecureInput(true)` 截取真实非抢焦桌面提示）。

- [x] **步骤 4：确认绿并跑快检**

  运行：
  `bash -n scripts/*.sh && ./build.sh && .build/AgentController --self-test ui`
  预期：全部通过。

- [x] **步骤 5：还原自查**

  - 启动入口与方式：推送工作分支触发 GitHub Actions `xcode-27` 工作流（或本地在桌面会话运行 `.build/AgentController --snapshot /tmp/ac-snapshots` 并下载 CI `ui-snapshots` 工件），检查生成的 6 张安全输入快照图：`mapping-secure-input-light.png`、`mapping-secure-input-dark.png`、`menubar-secure-input-glass-light.png`、`menubar-secure-input-fallback-light.png`、`secure-input-tips-light.png`、`secure-input-tips-dark.png`。
  - 数据与状态：模拟「已连接 + 未暂停 + `secureInputActive = true`」，依次在浅色与深色外观下核对：
    1. 设置窗顶部展示 `StatusBanner(.info)` 与 SF Symbol `lock.shield`，标题与说明不截断、无 Emoji；
    2. 菜单栏面板状态行精准显示 `已连接 · 安全输入（支持宏）`，无换行错乱或 Emoji；
    3. 桌面快照中右下角胶囊与屏底 `HintBarView` 均清晰可读、位于活跃屏边界内且无 Emoji；
    4. 对照 `DESIGN.md` 与定稿原型 `.spec-dev/2026-12-07-02-agentcontroller-v1-core/spec/assets/v1-design-v16/index.html` 确认文字层级、留白与状态一致性，并确认 CI `xcode-27` 全步骤（含 `package-lint.sh` 与 `--snapshot`）全绿。

- [x] **步骤 6：提交**

  `git commit -m "feat(T08): add non-activating Secure Input tips across badge, hint bar, menubar, and settings"`

红转绿记录：有效红经 `xcode-27` CI Run `47839067004` 确认（`ui` 套件 7 条新断言全部精准报 `FAIL`）；实现后经 `xcode-27` CI Run `47840089034` 全量三作业全绿（`test` 4m33s、`ui-snapshots` 4m24s、`package-gate` 7m34s）。已下载 `ui-snapshots` 工件并逐张目检全部 6 张安全输入快照（`mapping-secure-input-{light,dark}`、`menubar-secure-input-{glass,fallback}-light`、`secure-input-tips-{light,dark}`）：顶部 `StatusBanner(.info)` + `lock.shield` 清晰无截断、侧栏无干扰行、菜单栏玻璃/回退两态精准显示 `已连接 · 安全输入（支持宏）`、右下角胶囊抬升至 `bottom: 68pt` 与屏底 `HintBarView` 零重叠且严格零 Emoji。

---

## 执行记录

- **隔离工作区**：`/Users/maverick/mi_remote_control/.worktrees/plan-agentcontroller-v1-core`
- **特性分支**：`plan/2026-12-07-02-agentcontroller-v1-core`（起点提交：`42a1f0c`）
- **用户预先决定**：GitHub 解除上游 Fork 关联采用方案 A（创建独立仓库 `FlameMida/AgentController` 并切换 `origin`）；收尾回归/验收/交付按计划头部「做完再问」。
- **偏差记录**：
  - 本地 macOS 27.2.1 仅安装 CLT 缺少 Xcode SwiftUI 宏插件，所有编译、模块化 `--self-test`、`package-lint.sh` 与 `--snapshot` 均在 `FlameMida/AgentController` GitHub Actions `xcode-27` runner 上完成实测验证；本地同步执行 `swiftc -parse`、`bash -n` 与零 Emoji 扫描。
  - 参照定稿原型 `v1-design-v16`（`.floating-badge { bottom: 68px }` / `.hintbar { bottom: 16px }`），在 `FloatingBadgeController` 当屏底提示条可见时将胶囊底部偏移设为 `68pt`，避免在 1024px 等窄屏上与屏底提示条重叠。
- **任务外发现**：独立只读审查发现并已在本分支一并修复：
  - `TapEngine` 跨队列映射形态切换竞态（改用 `modeTransitionLock` 原子更新并串行同步 `KeyRemapper.setMode` 与 `IOHIDOnlyFilter` 路由，并补并发交错测试）；
  - `FocusInput.perform()` 400ms 总预算前置覆盖所有 AX IPC 与单节点子节点查询，并补零遍历中止回归测试；
  - `AppServices.init` 提前执行 `ConfigStore.importLegacyIfNeeded()` 确保首轮会话生效；
  - `TapEngine` 在 `reinstallMapping`/`healthCheck` 重建 TAP 时复用 `syncSecureStateOnTapReadyLocked()` 启动 `secureTimer` 与状态同步；
  - `Macro.swift` 非 Shift ASCII 键显式清零 `CGEvent.flags` 防 Caps Lock / 修饰键污染；
  - `StatusItemController.tooltipText()` 与 `SecureInputTips.tooltipText(...)` 同源（修复暂停态 tooltip）；
  - `StatusIssue.banner(for:issue:.secureInput)` 扩展至设置窗全部 4 页；
  - `.github/workflows/ci.yml` 显式校验 `--self-test mapping` 退出码；
  - 清理 `VoicePage.swift` / `ATVVBridge.swift` / `feature_request.yml` / `CLAUDE.md` 零星旧品牌与模板 Emoji 残留。


