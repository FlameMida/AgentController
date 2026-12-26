import Foundation
import AppKit
import SwiftUI
import Combine

// MARK: - resilience 模块适配

protocol LoginItemManaging {
    var isEnabled: Bool { get }
    /// 返回是否设置成功。
    @discardableResult func setEnabled(_ on: Bool) -> Bool
}

struct SystemLoginItemManager: LoginItemManaging {
    var isEnabled: Bool { LoginItem.isEnabled }
    @discardableResult func setEnabled(_ on: Bool) -> Bool {
        LoginItem.run(on ? .on : .off).code == 0
    }
}

// MARK: - App 级偏好（UserDefaults，ui-spec §7 字段归属表）

enum VoiceMode: String, CaseIterable {
    case remoteMic, macMic, off
}

/// 主映射页检视范围：当前实时生效场景（自动跟随前台）或全局默认基线。
enum MappingViewScope: String, CaseIterable, Sendable {
    case activeScene
    case global
}

enum Prefs {
    static let voiceMode      = "com.agentcontroller.pref.voiceMode"
    static let voiceGainDb    = "com.agentcontroller.pref.voiceGainDb"
    static let showStatusItem = "com.agentcontroller.pref.showStatusItem"
    static let feedbackSound  = "com.agentcontroller.pref.feedbackSound"
    static let exitConfirm    = "com.agentcontroller.pref.exitConfirm"
    static let showHintBar    = "com.agentcontroller.pref.showHintBar"
    static let statusItemCompact = "com.agentcontroller.pref.statusItemCompact"
    static let onboardingDone = "com.agentcontroller.pref.hasCompletedOnboarding"
    /// 不在 Dock 栏常驻（默认开启，走 .accessory；开启时锁定菜单栏图标常驻杜绝孤儿进程）。
    static let hideDockIcon = "com.agentcontroller.pref.hideDockIcon"
    /// 多显示器浮层与 HUD 显示位置偏好（activeScreen / primaryScreen）。
    static let hudDisplayMode = "com.agentcontroller.pref.hudDisplayMode"
    /// 窗口选择器「屏幕录制」一次性提醒是否已确认关闭。
    static let screenRecordingPromptDismissed = "com.agentcontroller.pref.screenRecordingPromptDismissed"
    /// 首次关窗「转后台不退出」说明是否已确认不再提示（N-10/25/27）
    static let closeNoticeAcknowledged = "com.agentcontroller.pref.closeNoticeAcknowledged"
    /// 上次运行结束时两项核心权限的授权快照（升级失权检测，ux-flows 旅程 7）
    static let lastAxGranted = "com.agentcontroller.pref.lastAxGranted"
    static let lastImGranted = "com.agentcontroller.pref.lastImGranted"
    /// 最近一次自动识别到的已知遥控器型号（蓝牙休眠断连时保持展示；首次安装默认 rc003）
    static let lastDetectedRemoteModel = "com.agentcontroller.pref.lastDetectedRemoteModel"

    static func registerDefaults() {
        UserDefaults.standard.register(defaults: [
            voiceMode: VoiceMode.remoteMic.rawValue,
            voiceGainDb: 0.0,
            showStatusItem: true,
            feedbackSound: false,
            exitConfirm: true,
            showHintBar: true,
            statusItemCompact: false,
            onboardingDone: false,
            hideDockIcon: true,
            hudDisplayMode: HUDDisplayMode.activeScreen.rawValue,
            screenRecordingPromptDismissed: false,
            closeNoticeAcknowledged: false,
            lastAxGranted: false,
            lastImGranted: false,
            lastDetectedRemoteModel: RemoteModel.rc003.rawValue,
        ])
    }
}

// MARK: - 遥控键展示元数据（映射页 KeyEditor / 学习模式）

enum KeyDisplay {
    /// (中文名, usage 说明, 徽标短名)
    static let info: [RemoteKey: (name: String, usage: String, badge: String)] = [
        .power:       ("电源键", "HID usage 0x66", "电源"),
        .voice:       ("语音键", "键盘页 F5 (0x3E)", "语音"),
        .up:          ("方向键 · 上", "HID usage 0x52", "↑"),
        .down:        ("方向键 · 下", "HID usage 0x51", "↓"),
        .left:        ("方向键 · 左", "HID usage 0x50", "←"),
        .right:       ("方向键 · 右", "HID usage 0x4F", "→"),
        .ok:          ("确认键（方向环中心）", "HID usage 0x28", "OK"),
        .back:        ("返回键", "HID usage 0xF1", "返回"),
        .menu:        ("菜单键", "HID usage 0x65", "菜单"),
        .home:        ("主页键", "HID usage 0x4A", "主页"),
        .tv:          ("TV 自定义键", "HID usage 0x35", "TV"),
        .volUp:       ("音量 ＋", "HID usage 0x80", "Vol+"),
        .volDown:     ("音量 －", "HID usage 0x81", "Vol−"),
        .mute:        ("静音键", "Consumer 0xE2", "静音"),
        .playPause:   ("播放/暂停键", "Consumer 0xCD", "播放"),
        .inputSource: ("信号源键", "Consumer 0x9C", "输入源"),
        .youtube:     ("YouTube 键", "Consumer 扩展", "YT"),
        .netflix:     ("Netflix 键", "Consumer 扩展", "NF"),
        .star:        ("自定义星标键", "Consumer 扩展", "星标"),
    ]
    static func name(_ k: RemoteKey) -> String { info[k]?.name ?? k.rawValue }
    static func badge(_ k: RemoteKey) -> String { info[k]?.badge ?? k.rawValue }
    static func usage(_ k: RemoteKey) -> String { info[k]?.usage ?? "" }

    /// 自测：全部 RemoteKey 元数据齐备。
    static func selfCheck() -> Bool {
        let ctx = TestContext(suite: "ui")
        selfCheck(into: ctx)
        return ctx.failedCount == 0
    }

    static func selfCheck(into ctx: TestContext) {
        for key in RemoteKey.allCases {
            ctx.expect(info[key] != nil, "KeyDisplay 元数据齐备: \(key.rawValue)")
        }
    }
}

// MARK: - Action 人类可读摘要（ActionPicker 关闭态 / 预设预览表共用，纯函数可测）

enum ActionSummary {

    private static let baseSystemNames: [(value: String, display: String)] = [
        ("app_mru_back", "回到上一个 App"),
        ("volume_up", "音量 ＋"), ("volume_down", "音量 －"), ("mute", "静音"),
        ("play_pause", "播放/暂停"), ("next", "下一曲"), ("prev", "上一曲"),
        ("mission_control", "调度中心"), ("launchpad", "启动台"), ("spotlight", "Spotlight"),
        ("display_sleep", "显示器睡眠"), ("lock_screen", "锁屏"), ("screenshot", "截图"),
    ] + SpotifyCommand.allCases.map { ($0.rawValue, $0.displayName) }
    static let systemNames: [(value: String, display: String)] = baseSystemNames
        + WorkspaceActions.descriptors
            .filter { !Set(baseSystemNames.map(\.value)).contains($0.action.rawValue) }
            .map { ($0.action.rawValue, $0.title) }
    static func systemDisplay(_ v: String) -> String {
        systemNames.first(where: { $0.value == v })?.display ?? v
    }

    /// 修饰键名 → 符号（右修饰追加「（右）」标注在整体摘要末尾）。
    private static let modSymbol: [String: String] = [
        "left_cmd": "⌘", "right_cmd": "⌘",
        "left_shift": "⇧", "right_shift": "⇧",
        "left_option": "⌥", "right_option": "⌥",
        "left_ctrl": "⌃", "right_ctrl": "⌃",
    ]
    private static let keyPretty: [String: String] = [
        "return": "Return ⏎", "enter": "Enter", "tab": "Tab ⇥", "space": "Space",
        "delete": "Delete ⌫", "escape": "Esc ⎋", "esc": "Esc ⎋",
        "up_arrow": "↑", "down_arrow": "↓", "left_arrow": "←", "right_arrow": "→",
    ]

    static func keyStrokeSummary(key: String, mods: [String]) -> String {
        // 顺序：⌃⌥⇧⌘ 的 mac 惯例
        let order = ["left_ctrl", "right_ctrl", "left_option", "right_option",
                     "left_shift", "right_shift", "left_cmd", "right_cmd"]
        let sorted = mods.sorted { (order.firstIndex(of: $0) ?? 99) < (order.firstIndex(of: $1) ?? 99) }
        let symbols = sorted.compactMap { modSymbol[$0] }.joined()
        let main = keyPretty[key.lowercased()] ?? key.uppercased()
        let rightMark = sorted.contains(where: { $0.hasPrefix("right_") }) ? "（右）" : ""
        return symbols + main + rightMark
    }

    static func describe(_ action: Action?) -> String {
        guard let action else { return "无" }
        switch action {
        case .none:                     return "无"
        case .keyStroke(let k, let m):  return "发送按键 · \(keyStrokeSummary(key: k, mods: m))"
        case .system(let v):            return systemDisplay(v)
        case .openApp(let bundle):
            if let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: bundle) {
                return "打开 \(FileManager.default.displayName(atPath: url.path))"
            }
            return "打开应用 · \(bundle)"
        case .shell(let cmd):           return "Shell · \(cmd.count > 24 ? String(cmd.prefix(24)) + "…" : cmd)"
        case .voice:                    return "语音输入"
        case .layerMomentary(let n):    return "按住进入\(modeDisplayName(n))"
        case .layerToggle(let n):       return "开关\(modeDisplayName(n))"
        case .windowCycle(let scope):   return scope == "global" ? "窗口循环（全局）" : "窗口循环（同应用）"
        case .tabJump(let dir, let idx):
            if let idx { return "跳到第 \(idx) 个标签页" }
            return (dir ?? 1) >= 0 ? "下一个标签页" : "上一个标签页"
        case .focusInput:               return "聚焦输入框"
        case .mouseMode:                return "鼠标模式开关"
        case .macro(let steps):         return "宏（\(steps.count) 步）"
        case .overlay(let name):        return overlayDisplay(name)
        }
    }

    /// 浮层名 → 中文显示（与 OverlayCenter.Kind 一致）。
    static let overlayNames: [(value: String, display: String)] = [
        ("window_picker", "窗口选择器浮层"),
        ("system_menu", "系统功能菜单浮层"),
        ("tutorial", "按键教程浮层"),
        ("app_wheel", "App 轮盘（最近使用）"),
        ("open_settings", "打开 AgentController 设置"),
    ]
    static func overlayDisplay(_ v: String) -> String {
        overlayNames.first(where: { $0.value == v })?.display ?? "浮层 · \(v)"
    }

    /// 自测（不依赖 AppKit 查询路径的分支）。
    static func selfCheck() -> Bool {
        let ctx = TestContext(suite: "ui")
        selfCheck(into: ctx)
        return ctx.failedCount == 0
    }

    static func selfCheck(into ctx: TestContext) {
        ctx.expect(describe(nil) == "无", "ActionSummary nil")
        ctx.expect(describe(.keyStroke(key: "return", mods: [])) == "发送按键 · Return ⏎", "ActionSummary return")
        ctx.expect(describe(.keyStroke(key: "k", mods: ["right_option"])) == "发送按键 · ⌥K（右）", "ActionSummary right_option")
        ctx.expect(describe(.system("mission_control")) == "调度中心", "ActionSummary mission_control")
        ctx.expect(describe(.layerMomentary(2)) == "按住进入App 控制模式", "ActionSummary layerMomentary")
        ctx.expect(describe(.tabJump(dir: -1, index: nil)) == "上一个标签页", "ActionSummary tabJump")
        ctx.expect(describe(.overlay("window_picker")) == "窗口选择器浮层", "ActionSummary overlay")
        ctx.expect(describe(.layerToggle(2)) == "开关App 控制模式", "ActionSummary layerToggle")
        ctx.expect(describe(.system("spotify_play_pause")) == SpotifyCommand.playPause.displayName, "ActionSummary spotify_play_pause")
    }
}

func modeDisplayName(_ number: Int) -> String {
    switch number {
    case 2: return "App 控制模式"   // v2：TV 单击进出，弹 HUD（原「AI 助手模式」）
    case 3: return "App 导航模式"
    default: return "自定义模式 \(number)"
    }
}

/// 层号 → 浮动角标/菜单栏 tooltip 用的语义名（P3/P9：显示名字而非数字）。
/// 层 2 附带当前前台 App 名（「App 控制 · Ghostty」）。
func layerBadgeText(_ number: Int, frontAppName: String? = nil) -> String {
    switch number {
    case 2: return frontAppName.map { "App 控制 · \($0)" } ?? "App 控制 · AI 批准"
    case 3: return "App 导航"
    default: return "自定义模式 \(number)"
    }
}

/// 菜单栏图标旁的超短层名（宽度受限，≤4 字）。
func layerShortText(_ number: Int) -> String {
    switch number {
    case 2: return "控制"
    case 3: return "导航"
    default: return "模式\(number)"
    }
}

// MARK: - AppModel

/// UI 数据中枢：MappingConfig 读写 + App 级偏好 + 运行时状态镜像。
/// 写回 config.json 后调用引擎 setConfig 热加载（UI 自己写自己知道，不做 FSEvents）。
@MainActor
final class AppModel: ObservableObject {

    // 映射配置
    @Published var config: MappingConfig
    @Published var selectedKey: RemoteKey = .ok
    @Published var currentProfile: String = "global"
    /// 主映射页检视范围：.activeScene 实时自动跟随前台生效场景，.global 固定检视全局基线。
    @Published var mappingViewScope: MappingViewScope = .activeScene {
        didSet { syncCurrentProfileWithScope() }
    }

    /// 主映射页当前正在展示的 profileID（由 mappingViewScope 与 activeSceneID 推导）。
    var displayedProfileID: String {
        mappingViewScope == .activeScene ? activeSceneID : "global"
    }

    private func syncCurrentProfileWithScope() {
        let target = displayedProfileID
        if currentProfile != target {
            currentProfile = target
        }
    }

    // 运行时状态（服务回调镜像，主线程更新）
    @Published var connected = false
    /// HID 通道接入态（不含 ATVV 的普通第三方 HID 遥控器也可独立触发连接/断开）。
    @Published private(set) var hidConnected = false
    @Published var deviceName: String?
    /// 当前活跃硬件识别型号（由 HID / BLE DIS 融合回推）。
    @Published var activeRemoteModel: RemoteModel = .rc003
    /// 最近一次已持久化的已知型号（休眠断连时保持展示，不落回通用模型）。
    @Published private(set) var persistedRemoteModel: RemoteModel = .rc003

    /// 纯函数：根据连接态、当前活跃型号与最近持久化型号解析展示型号。
    nonisolated static func resolveDisplayModel(connected: Bool,
                                                activeModel: RemoteModel,
                                                persistedModel: RemoteModel?) -> RemoteModel {
        if connected {
            return activeModel
        }
        if let persistedModel, persistedModel != .generic {
            return persistedModel
        }
        return .rc003
    }

    /// 界面展示型号（休眠断连保留最近已知型号；仅已连接未知第三方设备时返回 .generic）。
    var displayRemoteModel: RemoteModel {
        Self.resolveDisplayModel(connected: connected || hidConnected,
                                 activeModel: activeRemoteModel,
                                 persistedModel: persistedRemoteModel)
    }

    /// 兼容旧视图调用的别名。
    var remoteModel: RemoteModel { displayRemoteModel }

    /// 侧栏头 / 菜单栏状态卡显示的型号名。
    var displayDeviceName: String {
        if displayRemoteModel != .generic {
            return displayRemoteModel.displayName
        }
        if let deviceName, !deviceName.isEmpty {
            return deviceName
        }
        return RemoteModel.generic.displayName
    }
    /// 最近一次自动识别到的硬件身份（含真实 VID/PID，供通用页硬件护照展示）。
    @Published var detectedRemote: DetectedRemote? = nil
    @Published var activeLayer = 0
    @Published var layerState: MappingEngine.LayerState = .base
    @Published var voiceActive = false
    @Published var batteryPercent: Int?
    @Published var mouseModeActive = false
    @Published var degraded = false          // tap 失效等故障态
    @Published var levelBars: [Float] = Array(repeating: 0, count: 12)
    /// 暂停遥控（镜像 services.isRemoteSuspended，供菜单栏面板响应式显示）
    @Published var remoteSuspended = false
    /// 系统 Secure Input 是否激活（密码框 / 终端 sudo 等安全输入保护态）
    @Published var secureInputActive = false
    /// 权威生效场景（由 SceneMatcher / KeyMapperApp 推送，涵盖终端 CLI Agent 与浏览器标签场景）
    @Published var activeScene: ResolvedScene = .global
    /// 设置窗侧栏是否收起（不持久化）
    @Published var sidebarHidden = false
    /// 最近一次按下的遥控键（「按下即亮」回显），nil=无
    @Published var lastPressedKey: RemoteKey?
    /// inline「已保存」微提示（自增触发）
    @Published var savedTick = 0

    // 语音工作台与 BlackHole 2ch 运行时状态
    @Published var voiceProbes: [VoiceToolID: VoiceProbeResult] = [:]
    @Published var voiceProbeMessage: String?
    @Published var blackHoleStatus: BlackHoleStatus = .notInstalled(bundledVersion: BlackHoleManager.fallbackBundledVersion)
    @Published var blackHoleUpstream: BlackHoleUpstreamStatus = .idle
    @Published var blackHoleBusy = false
    @Published var blackHoleActionMessage: String?

    // App 级偏好（UserDefaults）
    @Published var voiceMode: VoiceMode { didSet { prefsChanged() } }
    @Published var voiceGainDb: Double { didSet { prefsChanged() } }
    @Published var showStatusItem: Bool {
        didSet {
            if hideDockIcon && !showStatusItem {
                showStatusItem = true
                return
            }
            prefsChanged()
        }
    }
    @Published var feedbackSound: Bool { didSet { prefsChanged() } }
    @Published var exitConfirm: Bool { didSet { prefsChanged() } }
    @Published var showHintBar: Bool {
        didSet {
            prefsChanged()
            onShowHintBarChanged?(showHintBar)
        }
    }
    var onShowHintBarChanged: ((Bool) -> Void)?
    @Published var statusItemCompact: Bool { didSet { prefsChanged() } }
    @Published var hasCompletedOnboarding: Bool { didSet { prefsChanged() } }
    @Published var hideDockIcon: Bool {
        didSet {
            if hideDockIcon && !showStatusItem {
                showStatusItem = true
            }
            prefsChanged()
        }
    }
    @Published var hudDisplayMode: HUDDisplayMode { didSet { prefsChanged() } }
    @Published var screenRecordingPromptDismissed: Bool { didSet { prefsChanged() } }

    /// Secure Input 混合安全接管与非抢焦提示开关（持久化于 MappingConfig.Settings，缺省为 true）。
    var secureInputTakeoverEnabled: Bool {
        get { config.settings.secureInputTakeoverEnabled ?? true }
        set {
            config.settings.secureInputTakeoverEnabled = newValue
            if !newValue && secureInputActive { secureInputActive = false }
            saveConfig()
        }
    }

    /// AI Agent Hooks 审批联动开关（持久化于 MappingConfig.Settings，缺省为 true）。
    var agentHooksEnabled: Bool {
        get { config.settings.agentHooksEnabled ?? true }
        set {
            config.settings.agentHooksEnabled = newValue
            saveConfig()
        }
    }

    // 依赖
    let configURL: URL
    weak var services: AppServices?
    let loginItems: LoginItemManaging

    /// 预设套用的一次 undo 快照
    private(set) var presetUndoSnapshot: MappingConfig?

    private var mousePollTimer: Timer?
    private var flashWork: DispatchWorkItem?

    init(configURL: URL = ConfigStore.defaultURL(),
         services: AppServices? = nil,
         loginItems: LoginItemManaging = SystemLoginItemManager()) {
        Prefs.registerDefaults()
        self.configURL = configURL
        self.services = services
        self.loginItems = loginItems
        let d = UserDefaults.standard
        self.voiceMode = VoiceMode(rawValue: d.string(forKey: Prefs.voiceMode) ?? "") ?? .remoteMic
        self.voiceGainDb = VoiceBridgeApp.clampedGainDB(d.double(forKey: Prefs.voiceGainDb))
        let hideDock = d.object(forKey: Prefs.hideDockIcon) == nil ? true : d.bool(forKey: Prefs.hideDockIcon)
        self.hideDockIcon = hideDock
        let storedStatusItem = d.object(forKey: Prefs.showStatusItem) == nil ? true : d.bool(forKey: Prefs.showStatusItem)
        self.showStatusItem = hideDock ? true : storedStatusItem
        self.feedbackSound = d.bool(forKey: Prefs.feedbackSound)
        self.exitConfirm = d.bool(forKey: Prefs.exitConfirm)
        self.showHintBar = d.object(forKey: Prefs.showHintBar) == nil ? true : d.bool(forKey: Prefs.showHintBar)
        self.statusItemCompact = d.bool(forKey: Prefs.statusItemCompact)
        self.hasCompletedOnboarding = d.bool(forKey: Prefs.onboardingDone)
        self.hudDisplayMode = HUDDisplayMode(rawValue: d.string(forKey: Prefs.hudDisplayMode) ?? "") ?? .activeScreen
        self.screenRecordingPromptDismissed = d.bool(forKey: Prefs.screenRecordingPromptDismissed)
        let restoredModel: RemoteModel
        if let rawModel = d.string(forKey: Prefs.lastDetectedRemoteModel),
           let stored = RemoteModel(rawValue: rawModel),
           stored != .generic {
            restoredModel = stored
        } else {
            restoredModel = .rc003
        }
        self.persistedRemoteModel = restoredModel
        self.activeRemoteModel = restoredModel
        if configURL == ConfigStore.defaultURL() {
            _ = ConfigStore.importLegacyIfNeeded(to: configURL)
        }
        if let loaded = ConfigStore.load(from: configURL) {
            let migrated = migrateConfigIfNeeded(loaded)
            self.config = migrated
            if migrated.version != loaded.version { _ = ConfigStore.save(migrated, to: configURL) }
        } else {
            self.config = defaultConfig()
        }

        if services != nil {
            self.blackHoleStatus = BlackHoleManager.inspect()
            let initialProbes = VoiceHotkeyProber.probeAll()
            self.voiceProbes = initialProbes
            services?.updateVoiceProbes(initialProbes)
        }

        // 鼠标模式无回调 API，0.5s 轮询 isActive（低频，可接受）。
        mousePollTimer = Timer.scheduledTimer(withTimeInterval: 0.5, repeats: true) { [weak self] _ in
            Task { @MainActor [weak self] in
                guard let self else { return }
                let active = MouseMode.shared.isActive
                if active != self.mouseModeActive { self.mouseModeActive = active }
            }
        }
    }

    deinit {
        mousePollTimer?.invalidate()
    }

    // MARK: 偏好写回

    private func prefsChanged() {
        let d = UserDefaults.standard
        let safeGain = VoiceBridgeApp.clampedGainDB(voiceGainDb)
        d.set(voiceMode.rawValue, forKey: Prefs.voiceMode)
        d.set(safeGain, forKey: Prefs.voiceGainDb)
        d.set(showStatusItem, forKey: Prefs.showStatusItem)
        d.set(feedbackSound, forKey: Prefs.feedbackSound)
        d.set(exitConfirm, forKey: Prefs.exitConfirm)
        d.set(showHintBar, forKey: Prefs.showHintBar)
        d.set(statusItemCompact, forKey: Prefs.statusItemCompact)
        d.set(hasCompletedOnboarding, forKey: Prefs.onboardingDone)
        d.set(hideDockIcon, forKey: Prefs.hideDockIcon)
        d.set(hudDisplayMode.rawValue, forKey: Prefs.hudDisplayMode)
        d.set(screenRecordingPromptDismissed, forKey: Prefs.screenRecordingPromptDismissed)
        applyVoiceMode()
    }

    /// 语音模式与输入增益 → VoiceBridgeApp 实时开关（remoteMic=转发+触发 / macMic=仅触发严禁转发 / off=全关）。
    func applyVoiceMode() {
        guard let voice = services?.voiceApp else { return }
        switch voiceMode {
        case .remoteMic: voice.applyVoiceMode(forwardAudio: true, triggerVoiceTool: true)
        case .macMic:    voice.applyVoiceMode(forwardAudio: false, triggerVoiceTool: true)
        case .off:       voice.applyVoiceMode(forwardAudio: false, triggerVoiceTool: false)
        }
        voice.setGain(dB: voiceGainDb)
    }

    // MARK: 映射配置读写

    /// 指定 profile 中某键的绑定（不存在返回空绑定）。
    func binding(for key: RemoteKey, in profile: String) -> KeyBinding {
        config.profiles[profile]?[key.rawValue] ?? KeyBinding()
    }

    /// 当前 profile 中某键的绑定（不存在返回空绑定）。
    func binding(for key: RemoteKey) -> KeyBinding {
        binding(for: key, in: currentProfile)
    }

    /// 修改指定 profile 中某键的绑定并立即写回 + 热加载（不污染 currentProfile / activeScene）。
    func updateBinding(for key: RemoteKey, in profile: String, _ mutate: (inout KeyBinding) -> Void) {
        var table = config.profiles[profile] ?? [:]
        var b = table[key.rawValue] ?? KeyBinding()
        mutate(&b)
        if b.layers?.isEmpty == true { b.layers = nil }
        let isEmpty = b.tap == nil
            && b.hold == nil
            && b.double == nil
            && b.layers == nil
        if isEmpty {
            table.removeValue(forKey: key.rawValue)
        } else {
            table[key.rawValue] = b
        }
        config.profiles[profile] = table
        saveConfig()
    }

    /// 修改当前 profile 中某键的绑定并立即写回 + 热加载。
    func updateBinding(for key: RemoteKey, _ mutate: (inout KeyBinding) -> Void) {
        updateBinding(for: key, in: currentProfile, mutate)
    }

    /// App 未单独配置语音快捷键时继承全局；全局缺失则使用安全默认值。
    func voiceRule(for profile: String) -> VoiceTriggerRule {
        config.voiceProfiles?[profile]
            ?? config.voiceProfiles?["global"]
            ?? VoiceTriggerRule()
    }

    func hasCustomVoiceRule(for profile: String) -> Bool {
        profile == "global" || config.voiceProfiles?[profile] != nil
    }

    func updateVoiceRule(for profile: String, _ mutate: (inout VoiceTriggerRule) -> Void) {
        var rules = config.voiceProfiles ?? [:]
        var rule = rules[profile] ?? rules["global"] ?? VoiceTriggerRule()
        mutate(&rule)
        rules[profile] = rule
        config.voiceProfiles = rules
        saveConfig()
    }

    func resetVoiceRuleToGlobal(for profile: String) {
        guard profile != "global" else { return }
        config.voiceProfiles?.removeValue(forKey: profile)
        saveConfig()
    }

    // MARK: 多语音工具探测与 BlackHole 2ch 管理

    func voiceToolID(for profile: String = "global") -> VoiceToolID {
        let rule = voiceRule(for: profile)
        if let raw = rule.toolID, let id = VoiceToolID(rawValue: raw) {
            return id
        }
        return VoiceToolRegistry.inferToolID(fromIMEBundlePrefix: rule.imeBundlePrefix)
    }

    var activeVoiceToolID: VoiceToolID {
        voiceToolID(for: "global")
    }

    var activeVoiceToolDescriptor: VoiceToolDescriptor {
        VoiceToolRegistry.descriptor(for: activeVoiceToolID)
    }

    func voiceShortcut(for profile: String = "global") -> VoiceShortcut {
        let rule = voiceRule(for: profile)
        return VoiceShortcut(keyName: rule.keyName, modifiers: rule.modifiers ?? [])
    }

    func voiceProbe(for toolID: VoiceToolID) -> VoiceProbeResult? {
        voiceProbes[toolID]
    }

    /// 判断语音工具在本机是否可用：.custom 恒可用；尚未执行探针时默认放行以兼容离线预览/单测。
    func isVoiceToolInstalled(_ toolID: VoiceToolID) -> Bool {
        if toolID == .custom { return true }
        guard let probe = voiceProbes[toolID] else { return true }
        return probe.installed
    }

    /// 切换指定场景的语音工具：写入工具 ID、输入法前缀、防短按阈值并自动填入探测热键。
    func selectVoiceTool(_ toolID: VoiceToolID, for profile: String = "global") {
        let desc = VoiceToolRegistry.descriptor(for: toolID)
        let probed = voiceProbes[toolID]
        let shortcut = (probed?.status == .probed || probed?.status == .systemDictation)
            ? (probed?.shortcut ?? desc.defaultShortcut)
            : desc.defaultShortcut
        let mode = (probed?.status == .probed || probed?.status == .systemDictation)
            ? (probed?.mode ?? desc.defaultMode)
            : desc.defaultMode
        updateVoiceRule(for: profile) { rule in
            rule.toolID = toolID.rawValue
            rule.keyName = shortcut.keyName
            rule.modifiers = shortcut.modifiers.isEmpty ? nil : shortcut.modifiers
            rule.mode = mode
            rule.imeBundlePrefix = desc.defaultIMEBundlePrefix
            rule.minHoldMs = desc.defaultMinHoldMs
            rule.autoProbed = true
        }
    }

    /// 写入用户手动录制的单键或组合快捷键，同时关闭 autoProbed 避免重探测覆盖。
    func applyRecordedVoiceShortcut(_ shortcut: VoiceShortcut, for profile: String = "global") {
        guard shortcut.isValid else { return }
        updateVoiceRule(for: profile) { rule in
            rule.keyName = shortcut.keyName
            rule.modifiers = shortcut.modifiers.isEmpty ? nil : shortcut.modifiers
            rule.autoProbed = false
        }
    }

    /// 重新扫描本机所有语音工具配置文件；仅对明确标记 autoProbed == true 的规则同步最新热键，
    /// 绝不覆盖 v10 -> v11 迁移保留（autoProbed == nil）或用户手动录制（autoProbed == false）的快捷键。
    func reprobeVoiceTools(applyAutoProbed: Bool = true,
                           overrideProbes: [VoiceToolID: VoiceProbeResult]? = nil) {
        let probes = overrideProbes ?? VoiceHotkeyProber.probeAll()
        voiceProbes = probes
        services?.updateVoiceProbes(probes)
        if applyAutoProbed {
            var rules = config.voiceProfiles ?? ["global": defaultVoiceRule(probes: probes)]
            var changed = false
            for (profile, var rule) in rules where rule.autoProbed == true {
                let id = rule.toolID.flatMap(VoiceToolID.init(rawValue:))
                    ?? VoiceToolRegistry.inferToolID(fromIMEBundlePrefix: rule.imeBundlePrefix)
                if let probed = probes[id], probed.installed,
                   probed.status != .defaultFallback, probed.status != .notInstalled {
                    let nextMods = probed.shortcut.modifiers.isEmpty ? nil : probed.shortcut.modifiers
                    if rule.keyName != probed.shortcut.keyName || rule.modifiers != nextMods || rule.mode != probed.mode {
                        rule.keyName = probed.shortcut.keyName
                        rule.modifiers = nextMods
                        rule.mode = probed.mode
                        rules[profile] = rule
                        changed = true
                    }
                }
            }
            if changed {
                config.voiceProfiles = rules
                saveConfig()
            }
        }
        let current = probes[activeVoiceToolID]
        if voiceRule(for: "global").autoProbed == false {
            voiceProbeMessage = "已刷新探针（保留当前手动录制快捷键）"
        } else {
            voiceProbeMessage = current?.badgeText ?? "探测完成"
        }
    }

    func refreshBlackHoleStatus() {
        blackHoleStatus = BlackHoleManager.inspect()
    }

    /// 主动重校验驱动并按实际结果更新提示，绝不在驱动缺失时误报成功。
    func reverifyBlackHoleStatus() {
        refreshBlackHoleStatus()
        switch blackHoleStatus {
        case .ready(let installed, _):
            blackHoleActionMessage = "驱动 v\(installed) 与 \(CoreAudioDevices.blackHole2chUID) 双向校验正常"
        case .needsReload(let installed, _):
            blackHoleActionMessage = "已装 v\(installed)，但 \(CoreAudioDevices.blackHole2chUID) 未加载，请重载音频服务"
        case .updateAvailable(let installed, let bundled):
            blackHoleActionMessage = "当前 v\(installed)，可一键升级至内置 v\(bundled)"
        case .notInstalled:
            blackHoleActionMessage = "未检测到 BlackHole 2ch 驱动，请点击一键安装"
        }
    }

    /// 按当前 BlackHoleStatus 执行对应主动作（收口三处 UI 重复分派）。
    func performPrimaryBlackHoleAction() {
        switch blackHoleStatus {
        case .needsReload:
            reloadBlackHoleCoreAudio()
        case .notInstalled, .updateAvailable:
            installOrUpgradeBlackHole()
        case .ready:
            reverifyBlackHoleStatus()
        }
    }

    func installOrUpgradeBlackHole() {
        guard !blackHoleBusy else { return }
        blackHoleBusy = true
        blackHoleActionMessage = "正在校验官方原签并提权安装…"
        BlackHoleManager.installBundled { [weak self] result in
            MainActor.assumeIsolated {
                guard let self else { return }
                self.blackHoleBusy = false
                self.refreshBlackHoleStatus()
                switch result {
                case .installed(let ver):
                    self.blackHoleActionMessage = "已安装并加载 BlackHole 2ch v\(ver)（\(CoreAudioDevices.blackHole2chUID) 就绪）"
                case .reloaded(let ver):
                    self.blackHoleActionMessage = "已重载音频服务，BlackHole 2ch v\(ver) 就绪"
                case .cancelled:
                    self.blackHoleActionMessage = "已取消管理员授权，可随时重试"
                case .verificationFailed(let reason):
                    self.blackHoleActionMessage = "安全校验未通过：\(reason)"
                case .failed(let reason):
                    self.blackHoleActionMessage = reason
                }
            }
        }
    }

    func reloadBlackHoleCoreAudio() {
        guard !blackHoleBusy else { return }
        blackHoleBusy = true
        blackHoleActionMessage = "正在重载音频服务 (coreaudiod)…"
        BlackHoleManager.reloadCoreAudio { [weak self] result in
            MainActor.assumeIsolated {
                guard let self else { return }
                self.blackHoleBusy = false
                self.refreshBlackHoleStatus()
                switch result {
                case .installed(let ver), .reloaded(let ver):
                    self.blackHoleActionMessage = "音频服务已重载，BlackHole 2ch v\(ver) 就绪"
                case .cancelled:
                    self.blackHoleActionMessage = "已取消管理员授权"
                case .verificationFailed(let reason), .failed(let reason):
                    self.blackHoleActionMessage = reason
                }
            }
        }
    }

    func checkBlackHoleUpstream() {
        if case .checking = blackHoleUpstream { return }
        blackHoleUpstream = .checking
        BlackHoleManager.checkUpstreamRelease { [weak self] status in
            MainActor.assumeIsolated {
                self?.blackHoleUpstream = status
            }
        }
    }

    /// 指定场景某槽位设置动作：选「无」时依 SlotResolver.hasEffectiveFallbackWhenUnset 决定写入 Action.none 或清理为 nil。
    func setSlotAction(_ action: Action?, for key: RemoteKey, slot: MappingSlot, in profile: String) {
        config = SlotResolver.setAction(action, config: config, profile: profile, key: key, slot: slot)
        saveConfig()
    }

    /// 指定场景某槽位「恢复继承」：移除该槽位的显式设置并落盘（不污染 currentProfile）。
    func restoreInherited(_ key: RemoteKey, slot: MappingSlot, in profile: String) {
        config = SlotResolver.removingOverride(config: config, profile: profile, key: key, slot: slot)
        saveConfig()
    }

    /// App 场景某槽位「恢复继承」：移除该槽位的显式设置并落盘（触发「已保存」）。
    func restoreInherited(_ key: RemoteKey, slot: MappingSlot) {
        restoreInherited(key, slot: slot, in: currentProfile)
    }

    /// 判断指定场景是否拥有官方/内置预设可供「重置为预设」。
    nonisolated static func hasBuiltInPreset(for profile: String) -> Bool {
        if profile == "global" { return true }
        return Presets.officialScenes.contains(where: { $0.bundleID == profile })
            || Presets.all.contains(where: { $0.bundleID == profile })
    }

    /// 将内置场景重置为其官方默认绑定并持久化；对无内置预设的自定义场景安全返回 false 且不改配置。
    @discardableResult
    func resetProfileToPreset(_ profile: String) -> Bool {
        if profile == "global" {
            let def = defaultConfig()
            guard let globalBindings = def.profiles["global"] else { return false }
            config.profiles["global"] = globalBindings
            saveConfig()
            return true
        }
        guard let preset = Presets.officialScenes.first(where: { $0.bundleID == profile })
            ?? Presets.all.first(where: { $0.bundleID == profile }) else {
            return false
        }
        config.profiles[profile] = preset.bindings
        saveConfig()
        return true
    }

    /// 写回 config.json → 引擎热加载 → inline「已保存」提示。
    func saveConfig() {
        // 启动时若 config.json 解析失败，config 是回退的默认值：先备份原文件，绝不静默覆盖。
        ConfigStore.backupIfUnreadable(at: configURL)
        if ConfigStore.save(config, to: configURL) {
            services?.applyConfig(config)
            savedTick += 1
        }
    }

    // MARK: 预设

    /// 套用预设（onlyFillEmpty=true 仅填空位）。保留一次 undo 快照。
    func applyPreset(_ preset: Preset, to profileName: String?, onlyFillEmpty: Bool) {
        presetUndoSnapshot = config
        var cfg = config
        if let profileName, preset.bundleID == nil, profileName != "global" {
            // 层类预设指定套到某 profile：复用 SlotResolver.mergeInto
            var p = cfg.profiles[profileName] ?? [:]
            for (k, b) in preset.bindings {
                var dst = p[k] ?? KeyBinding()
                SlotResolver.mergeInto(b, dst: &dst, force: !onlyFillEmpty)
                p[k] = dst
            }
            cfg.profiles[profileName] = p
        } else {
            Presets.apply(preset, to: &cfg, force: !onlyFillEmpty)
        }
        config = cfg
        saveConfig()
    }

    /// 撤销上一次预设套用。
    func undoPresetApply() {
        guard let snap = presetUndoSnapshot else { return }
        presetUndoSnapshot = nil
        config = snap
        saveConfig()
    }

    // MARK: 运行时事件（AppDelegate 接线调用，均已在主线程）

    func noteConnection(_ ok: Bool, name: String?) {
        connected = ok
        deviceName = ok ? name : deviceName
        if !ok { batteryPercent = nil }
    }

    /// 更新自动识别到的遥控器型号；仅 4 款已知硬件写入 UserDefaults 持久化。
    func noteDetectedRemote(_ detected: DetectedRemote) {
        hidConnected = true
        detectedRemote = detected
        activeRemoteModel = detected.model
        if detected.model != .generic {
            persistedRemoteModel = detected.model
            UserDefaults.standard.set(detected.model.rawValue, forKey: Prefs.lastDetectedRemoteModel)
        }
        if let name = detected.productName, !name.isEmpty {
            deviceName = name
        }
    }

    /// 全部已匹配 HID 遥控器移除时回落休眠保留态（非未知设备的持久化型号保持不变）。
    func noteHIDDisconnected() {
        hidConnected = false
        detectedRemote = nil
    }

    /// BLE DIS 先于 HID 到达时仅更新展示型号（不覆盖已连接设备的 VID/PID）。
    func noteDetectedModelOnly(_ model: RemoteModel) {
        activeRemoteModel = model
        if model != .generic {
            persistedRemoteModel = model
            UserDefaults.standard.set(model.rawValue, forKey: Prefs.lastDetectedRemoteModel)
        }
    }

    func noteLayer(_ layer: Int) {
        let entering = layer != 0
        activeLayer = layer
        if layerState.effectiveLayer != layer {
            layerState = MappingEngine.LayerState(effectiveLayer: layer, lockedLayer: layer, momentaryLayer: nil, momentaryOwner: nil)
        }
        if feedbackSound {
            NSSound(named: entering ? "Tink" : "Bottle")?.play()
        }
    }

    func noteLayerState(_ state: MappingEngine.LayerState) {
        let prevLayer = activeLayer
        layerState = state
        if state.effectiveLayer != prevLayer {
            noteLayer(state.effectiveLayer)
        }
    }

    func noteVoice(_ active: Bool) { voiceActive = active }
    func noteBattery(_ pct: Int) { batteryPercent = pct }

    /// 权威生效场景回推（主线程）：当主映射页处于 .activeScene 模式时自动同步 currentProfile。
    func noteActiveScene(_ scene: ResolvedScene) {
        if activeScene != scene { activeScene = scene }
        if mappingViewScope == .activeScene {
            syncCurrentProfileWithScope()
        }
    }

    /// 权威生效场景 ID（"global" / "scene:*" / 规范 Bundle ID）。
    var activeSceneID: String {
        activeScene.profileID
    }

    /// 层 2 角标/浮层展示用的权威场景名（优先复合/官方场景名，其次前台 App 名）。
    var frontAppNameForBadge: String? {
        if activeScene.profileID != "global" {
            return activeScene.displayName
        }
        if let name = services?.keyMapper?.lastExternalApplication?.localizedName, !name.isEmpty {
            return name
        }
        return activeScene.displayName == "全局默认" ? nil : activeScene.displayName
    }

    /// 场景配置页「当前生效」标记用的权威场景 ID（兼容既有命名，优先返回复合场景 ID）。
    var frontAppBundleID: String? {
        if activeScene.profileID != "global" {
            return activeScene.profileID
        }
        return services?.keyMapper?.lastExternalApplication?.bundleIdentifier
    }

    /// 暂停/恢复遥控（引擎侧幂等）。
    /// 引擎的 setSuspended 是异步投递到引擎 queue 的，此前这里紧接着同步读回
    /// isSuspended 拿到的是旧值，把刚拨动的开关立刻拨回（开关动画后弹回 = 用户看到的「抖动、状态不变」）。
    /// 现在先按用户意图更新，真实结果由引擎 onSuspendChanged 回推（noteRemoteSuspended）。
    func setRemoteSuspended(_ on: Bool) {
        guard canSuspendRemote else { return }
        remoteSuspended = on
        services?.setRemoteSuspended(on)
    }

    /// 进入或退出「识别按键」模式：屏蔽所有真实映射触发与语音收音，仅接收实体键按下事件定位键位。
    func setKeyLearnMode(_ active: Bool, onKey: ((RemoteKey) -> Void)? = nil) {
        services?.setKeyLearnMode(active) { ev in
            guard ev.isDown else { return }
            onKey?(ev.key)
        }
    }

    /// 引擎回推的真实暂停态（主线程）。
    func noteRemoteSuspended(_ on: Bool) {
        if remoteSuspended != on { remoteSuspended = on }
    }

    /// TapEngine 轮询回推的 Secure Input 激活态（主线程）。
    func noteSecureInput(_ active: Bool) {
        if secureInputActive != active { secureInputActive = active }
    }

    /// 按键服务未运行时暂停开关置灰（快照模式无 services，按可用处理）。
    var canSuspendRemote: Bool { services.map { $0.canSuspendRemote } ?? true }

    /// 面板出现时同步一次真实暂停态与 Secure Input 状态。
    func syncRemoteSuspended() {
        guard let services else { return }   // 快照模式由 SnapshotRunner 直接摆状态
        noteRemoteSuspended(services.isRemoteSuspended)
        noteSecureInput(services.isSecureInputActive)
    }

    func runHealthRepair() -> String {
        guard let report = services?.runRepair() else { return "引擎未运行，已跳过运行时修复" }
        return report.lines().joined(separator: "；")
    }

    func noteLevel(_ rms: Float) {
        var bars = levelBars
        bars.removeFirst()
        bars.append(rms)
        levelBars = bars
    }

    /// 「按下即亮」：按下立即点亮对应键，松开或短暂超时后熄灭，保证短按与长按均清晰可见。
    func noteButton(_ event: ButtonEvent) {
        if event.isDown {
            lastPressedKey = event.key
            flashWork?.cancel()
            let key = event.key
            let work = DispatchWorkItem { [weak self] in
                if self?.lastPressedKey == key { self?.lastPressedKey = nil }
            }
            flashWork = work
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.45, execute: work)
        } else if lastPressedKey == event.key {
            flashWork?.cancel()
            let key = event.key
            let work = DispatchWorkItem { [weak self] in
                if self?.lastPressedKey == key { self?.lastPressedKey = nil }
            }
            flashWork = work
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.18, execute: work)
        }
    }
}
