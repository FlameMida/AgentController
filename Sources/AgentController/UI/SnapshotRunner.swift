import AppKit
import SwiftUI

// MARK: - 快照预设解析（all = CI 视觉回归全集；readme = 暗色黑曜石展台精选实拍图）

struct SnapshotPresetError: Error, Equatable, Sendable, CustomStringConvertible {
    let message: String
    var description: String { message }
}

enum SnapshotPreset: String, CaseIterable, Equatable, Sendable {
    case all
    case readme

    static func parse(_ args: [String]) -> Result<SnapshotPreset, SnapshotPresetError> {
        var idx = 0
        while idx < args.count {
            if args[idx] == "--snapshot-preset" {
                guard idx + 1 < args.count else {
                    return .failure(SnapshotPresetError(message: "--snapshot-preset 需要参数：all 或 readme"))
                }
                let raw = args[idx + 1]
                guard let preset = SnapshotPreset(rawValue: raw) else {
                    let valid = Self.allCases.map(\.rawValue).joined(separator: "|")
                    return .failure(SnapshotPresetError(message: "未知快照预设「\(raw)」，仅支持：\(valid)"))
                }
                return .success(preset)
            }
            idx += 1
        }
        return .success(.all)
    }
}

// MARK: - 隐藏的 --snapshot <outdir> [--snapshot-preset all|readme] 渲染模式（开发 / CI 视觉核对与 README 实图专用）

@MainActor
final class SnapshotRunner: NSObject, NSApplicationDelegate {
    nonisolated static let multiRemoteSnapshotNames: [String] = [
        "remote-3d-rc003-dpad-light",
        "remote-2d-gy3le-light",
        "remote-3d-g9n9n-side-dark",
        "remote-fs3d-rc003-dark",
    ]
    nonisolated static let voiceSnapshotNames: [String] = [
        "voice-probed-light",
        "voice-bh-missing-dark",
        "voice-narrow-light",
    ]
    nonisolated static let sceneSnapshotNames: [String] = [
        "profiles-all-light",
        "profiles-agent-light",
        "profiles-music-dark",
    ]
    /// V1 全量 UI 还原核验清单（CI 强门禁：全部非空 PNG 且 snapshot.log 零截图失败）。
    nonisolated static let v1UISnapshotNames: [String] = [
        "mapping-wide-1160-light",
        "mapping-wide-1160-dark",
        "mapping-narrow-800-light",
        "mapping-narrow-800-dark",
        "remote-fs3d-rc003-dark",
        "remote-2d-gy3le-light",
        "voice-probed-light",
        "profiles-all-light",
        "sheet-profile-modal-light",
        "sheet-profile-modal-dark",
        "general-v1-light",
        "general-v1-dark",
        "menubar-connected-glass-dark",
        "menubar-connected-fallback-dark",
        "ov-window-dark",
        "ov-appmode-hud-dark",
        "ov-system-danger-hold-dark",
        "ov-wheel-dark",
    ]
    /// README 方案 B（黑曜石暗色展台）精选实拍截图清单。
    nonisolated static let readmeSnapshotNames: [String] = [
        "mapping-wide-dark",
        "mapping-narrow-dark",
        "fullscreen-3d-dark",
        "profiles-modal-dark",
        "voice-studio-dark",
        "general-permissions-dark",
        "menubar-obsidian-dark",
        "overlay-window-picker-dark",
        "overlay-control-island-dark",
        "overlay-system-menu-hold-dark",
        "overlay-app-wheel-dark",
    ]

    private let outDir: URL
    private let preset: SnapshotPreset
    private var model: AppModel!
    private var nav: SettingsNav!
    private var permissions: PermissionStatus!
    private var assembly: SettingsWindowAssembly?
    private var backdrop: NSWindow?
    private var statusController: StatusItemController?
    private var badgeController: FloatingBadgeController?
    private var overlayCenter: OverlayCenter?
    private var logLines: [String] = []

    init(outDir: String, preset: SnapshotPreset = .all) {
        self.outDir = URL(fileURLWithPath: outDir, isDirectory: true)
        self.preset = preset
        super.init()
    }

    private struct Step {
        let name: String
        let delay: TimeInterval
        let setup: () -> Void
        let capture: () -> CGRect?
        var teardown: (() -> Void)? = nil
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        try? FileManager.default.createDirectory(at: outDir, withIntermediateDirectories: true)
        PermissionGate.suppressLaunchGate = true
        PermissionStatus.snapshotMode = true
        let env = ProcessInfo.processInfo.environment
        let keepRT = (env["AGENTCONTROLLER_SNAPSHOT_RT"] ?? env["MIREMOTE_SNAPSHOT_RT"]) == "1"
        GlassSurface.snapshotIgnoresReduceTransparency = !keepRT
        NSApp.setActivationPolicy(.regular)
        Prefs.registerDefaults()

        let tmp = FileManager.default.temporaryDirectory
            .appendingPathComponent("agentcontroller-snapshot-\(preset.rawValue)-\(getpid())")
        try? FileManager.default.createDirectory(at: tmp, withIntermediateDirectories: true)
        model = AppModel(configURL: tmp.appendingPathComponent("config.json"), services: nil)
        nav = SettingsNav()
        permissions = PermissionStatus()
        permissions.setSnapshotPermissions(
            accessibility: .granted,
            inputMonitoring: .granted,
            bluetooth: .granted,
            screenRecording: .denied
        )
        setConnected()

        showBackdrop()
        statusController = StatusItemController(model: model)
        badgeController = FloatingBadgeController(model: model, statusController: statusController)
        overlayCenter = OverlayCenter(model: model, services: nil)
        NSApp.activate(ignoringOtherApps: true)
        note("preset=\(preset.rawValue) glassAvailable=\(GlassSurface.glassAvailable) reduceTransparency=\(NSWorkspace.shared.accessibilityDisplayShouldReduceTransparency) screen=\(NSScreen.main?.frame ?? .zero)")
        let steps = preset == .readme ? makeReadmeSteps() : makeAllSteps()
        run(steps: steps, index: 0)
    }

    // MARK: 确定性状态与样例数据

    private func setConnected(battery: Int? = 86,
                              remoteModel: RemoteModel = .rc003,
                              activeSceneID: String = SceneCatalog.claudeCodeID) {
        model.connected = true
        let detected: DetectedRemote = {
            switch remoteModel {
            case .rc003:   return DetectedRemote(model: .rc003, vendorID: 0x2717, productID: 0x32B8, productName: "小米蓝牙语音遥控器")
            case .rc001:   return DetectedRemote(model: .rc001, vendorID: 0x2717, productID: 0x32B9, productName: "小米蓝牙遥控器 2")
            case .g9n9n:   return DetectedRemote(model: .g9n9n, vendorID: 0x18D1, productID: 0x9450, productName: "Chromecast Voice Remote")
            case .gy3le:   return DetectedRemote(model: .gy3le, vendorID: 0x18D1, productID: 0x9999, productName: "Google TV Streamer Remote")
            case .generic: return DetectedRemote(model: .generic, vendorID: 0x05AC, productID: 0x0001, productName: "Generic HID Remote")
            }
        }()
        model.noteDetectedRemote(detected)
        model.batteryPercent = battery
        model.degraded = false
        model.remoteSuspended = false
        model.secureInputActive = false
        model.activeLayer = 0
        nav.remoteViewMode = .threeD
        nav.remoteAnnotationLayer = .base
        nav.mappingLayerExpanded = false
        nav.generalAdvancedExpanded = false
        permissions.setSnapshotPermissions(
            accessibility: .granted,
            inputMonitoring: .granted,
            bluetooth: .granted,
            screenRecording: .denied
        )
        let desc = SceneCatalog.descriptor(for: activeSceneID)
        model.noteActiveScene(ResolvedScene(
            profileID: activeSceneID,
            matchedSceneID: activeSceneID == "global" ? nil : activeSceneID,
            displayName: desc?.displayName ?? profileDisplayName(activeSceneID),
            bundleID: desc?.primaryBundleID ?? (activeSceneID == SceneCatalog.claudeCodeID ? "com.mitchellh.ghostty" : nil)
        ))
        model.mappingViewScope = .activeScene
        seedVoiceSnapshotState()
    }

    private func seedVoiceSnapshotState(
        toolID: VoiceToolID = .chatterfly,
        blackHole: BlackHoleStatus = .ready(installedVersion: "0.7.1", bundledVersion: "0.7.1"),
        upstream: BlackHoleUpstreamStatus = .upToDate(bundledVersion: "0.7.1"),
        voiceMode: VoiceMode = .remoteMic,
        gainDb: Double = 6.0
    ) {
        model.voiceProbes = [
            .chatterfly: VoiceProbeResult(
                toolID: .chatterfly,
                installed: true,
                status: .probed,
                badgeText: "已从本机同步",
                shortcut: VoiceShortcut(keyName: "right_option"),
                mode: "hold",
                globalVoiceEnabled: true,
                sourcePath: "~/Library/Application Support/Chatterfly/InputMethod/ChatterflyPY.users/00000001/UserPreferences.plist",
                detailText: "已开启「非中文状态下支持语音输入」，按住语音键直接发送热键无需切换输入法"
            ),
            .doubao: VoiceProbeResult(
                toolID: .doubao,
                installed: true,
                status: .defaultFallback,
                badgeText: "已安装 · 默认热键",
                shortcut: VoiceShortcut(keyName: "right_option"),
                mode: "hold",
                globalVoiceEnabled: false,
                sourcePath: nil,
                detailText: "已检出豆包输入法，使用默认右侧 Option"
            ),
            .bageshuo: VoiceProbeResult(
                toolID: .bageshuo,
                installed: false,
                status: .defaultFallback,
                badgeText: "未安装 · 默认热键",
                shortcut: VoiceShortcut(keyName: "right_ctrl"),
                mode: "hold",
                globalVoiceEnabled: true,
                sourcePath: nil,
                detailText: "未检出网易叭哥说本地配置，使用默认热键（可随时录制覆盖）"
            ),
            .custom: VoiceProbeResult(
                toolID: .custom,
                installed: true,
                status: .systemDictation,
                badgeText: "已读取系统听写",
                shortcut: VoiceShortcut(keyName: "left_ctrl"),
                mode: "double",
                globalVoiceEnabled: true,
                sourcePath: "~/Library/Preferences/com.apple.symbolichotkeys.plist (ID 164)",
                detailText: "已从 macOS 系统听写快捷键配置读取修饰键双击触发"
            ),
        ]
        model.blackHoleStatus = blackHole
        model.blackHoleUpstream = upstream
        model.blackHoleBusy = false
        model.blackHoleActionMessage = nil
        model.voiceMode = voiceMode
        model.voiceGainDb = gainDb
        model.levelBars = [0.14, 0.28, 0.46, 0.68, 0.54, 0.74, 0.48, 0.36, 0.52, 0.64, 0.42, 0.24]
        model.selectVoiceTool(toolID, for: "global")
    }

    private func sampleWindowEntries() -> [WindowSwitcher.PickerEntry] {
        [
            WindowSwitcher.PickerEntry(
                window: WindowSwitcher.WindowInfo(pid: 1001, windowID: 1001, title: "claude — AgentController", isMinimized: false, onOtherSpace: false),
                appName: "Claude Code",
                bundleID: SceneCatalog.claudeCodeID
            ),
            WindowSwitcher.PickerEntry(
                window: WindowSwitcher.WindowInfo(pid: 1002, windowID: 1002, title: "v1-ui-redesign — Antigravity", isMinimized: false, onOtherSpace: false),
                appName: "Antigravity",
                bundleID: SceneCatalog.antigravityID
            ),
            WindowSwitcher.PickerEntry(
                window: WindowSwitcher.WindowInfo(pid: 1003, windowID: 1003, title: "Deep Focus — Lo-Fi Coding", isMinimized: false, onOtherSpace: true),
                appName: "Spotify",
                bundleID: SceneCatalog.spotifyID
            ),
            WindowSwitcher.PickerEntry(
                window: WindowSwitcher.WindowInfo(pid: 1004, windowID: 1004, title: "AgentController CI · GitHub Actions", isMinimized: true, onOtherSpace: false),
                appName: "Google Chrome",
                bundleID: SceneCatalog.chromeID
            ),
        ]
    }

    private func sampleWheelEntries() -> [AppWheelView.Entry] {
        let ids: [String] = [
            SceneCatalog.claudeCodeID,
            SceneCatalog.antigravityID,
            SceneCatalog.codexCLIID,
            SceneCatalog.claudeDesktopID,
            SceneCatalog.spotifyID,
            SceneCatalog.chromeID,
            SceneCatalog.feishuID,
            SceneCatalog.chatGPTAppID,
        ]
        return ids.map { pid in
            let desc = SceneCatalog.descriptor(for: pid)
            return AppWheelView.Entry(
                name: desc?.displayName ?? profileDisplayName(pid),
                bundleID: desc?.primaryBundleID ?? pid,
                profileID: pid,
                categoryBadge: desc?.badge
            )
        }
    }

    private func setTheme(dark: Bool) {
        NSApp.appearance = NSAppearance(named: dark ? .darkAqua : .aqua)
        backdrop?.contentView?.needsDisplay = true
    }

    private func openSettings(size requested: CGSize? = nil, sidebarHidden: Bool = false, page: SidebarItem) {
        let size = requested ?? SettingsWindowLayout.defaultSize
        model.sidebarHidden = sidebarHidden
        nav.page = page
        if assembly == nil {
            let a = SettingsWindowAssembly(model: model, nav: nav, permissions: permissions, size: size)
            assembly = a
        }
        guard let w = assembly?.window else { return }
        let targetFrameSize = w.frameRect(forContentRect: NSRect(origin: .zero, size: size)).size
        if w.frame.size != targetFrameSize {
            w.setContentSize(size)
        }
        w.center()
        if let sf = NSScreen.main?.visibleFrame {
            var origin = w.frame.origin
            if w.frame.width > sf.width { origin.x = sf.minX }
            if w.frame.height > sf.height { origin.y = sf.minY }
            w.setFrameOrigin(origin)
        }
        w.makeKeyAndOrderFront(nil)
        // 首次 makeKeyAndOrderFront 在 1024×768 CI 屏上会被系统 constrainFrameRect 夹窄；
        // 上屏后补一次 setContentSize 与侧栏重置，确保第 0 帧宽窗也稳定保持 1160px 全宽布局。
        if w.contentLayoutRect.width < size.width - 1 || w.frame.size != targetFrameSize {
            w.setContentSize(size)
            if let sf = NSScreen.main?.visibleFrame {
                var origin = w.frame.origin
                if w.frame.width > sf.width { origin.x = sf.minX }
                if w.frame.height > sf.height { origin.y = sf.minY }
                w.setFrameOrigin(origin)
            }
        }
        assembly?.split.resetSidebarWidth()
    }

    private func closeSheets() {
        nav.showOnboarding = false
        nav.showHealthCheck = false
        nav.showReauth = false
        nav.showFullscreen3D = false
        nav.editingProfileModalID = nil
    }

    private var windowRect: CGRect? {
        guard let w = assembly?.window else { return nil }
        return w.frame.insetBy(dx: -24, dy: -24)
    }

    // MARK: 全量 V1 视觉回归步骤（--snapshot-preset all）

    private func makeAllSteps() -> [Step] {
        var steps: [Step] = []
        func win(_ name: String, delay: TimeInterval = 1.4, _ setup: @escaping () -> Void) {
            steps.append(Step(name: name, delay: delay, setup: setup, capture: { [weak self] in self?.windowRect }))
        }

        // 1. 宽窗 1160×744 映射页（浅/深）
        for dark in [false, true] {
            win("mapping-wide-1160-\(dark ? "dark" : "light")", delay: 1.8) { [self] in
                closeSheets(); setTheme(dark: dark); setConnected()
                model.selectedKey = .ok
                openSettings(size: SettingsWindowLayout.defaultSize, page: .mapping)
            }
        }
        // 2. 窄窗 800×816 映射页（浅/深：左 172px 底座 + 右 2 列全键矩阵零滚动 + 下方满宽检查器）
        for dark in [false, true] {
            win("mapping-narrow-800-\(dark ? "dark" : "light")", delay: 1.8) { [self] in
                closeSheets(); setTheme(dark: dark); setConnected()
                model.selectedKey = .up
                openSettings(size: SettingsWindowLayout.narrowTargetSize, page: .mapping)
            }
        }
        // 3. 多遥控器真实 3D / 静态 2D / G9N9N 侧键 / 全屏 3D 交互预览（兼容 multiRemoteSnapshotNames）
        let multiSnaps = Self.multiRemoteSnapshotNames
        win(multiSnaps[0], delay: 2.0) { [self] in
            closeSheets(); setTheme(dark: false); setConnected(remoteModel: .rc003)
            nav.remoteAnnotationLayer = .base
            nav.remoteViewMode = .threeD
            model.selectedKey = .up
            openSettings(size: SettingsWindowLayout.defaultSize, page: .mapping)
        }
        win(multiSnaps[1], delay: 1.6) { [self] in
            closeSheets(); setTheme(dark: false); setConnected(remoteModel: .gy3le)
            nav.remoteAnnotationLayer = .base
            nav.remoteViewMode = .flat2D
            model.selectedKey = .star
            openSettings(size: SettingsWindowLayout.defaultSize, page: .mapping)
        }
        win(multiSnaps[2], delay: 2.0) { [self] in
            closeSheets(); setTheme(dark: true); setConnected(remoteModel: .g9n9n)
            nav.remoteAnnotationLayer = .base
            nav.remoteViewMode = .sideKeys
            model.selectedKey = .volUp
            openSettings(size: SettingsWindowLayout.defaultSize, page: .mapping)
        }
        steps.append(Step(name: multiSnaps[3], delay: 2.2, setup: { [self] in
            closeSheets(); setTheme(dark: true); setConnected(remoteModel: .rc003)
            nav.remoteAnnotationLayer = .base
            nav.remoteViewMode = .threeD
            model.selectedKey = .ok
            openSettings(size: SettingsWindowLayout.defaultSize, page: .mapping)
            nav.showFullscreen3D = true
        }, capture: { [weak self] in self?.windowRect }, teardown: { [self] in
            nav.showFullscreen3D = false
        }))
        // 4. 语音工作台（兼容 voiceSnapshotNames）
        let voiceSnaps = Self.voiceSnapshotNames
        win(voiceSnaps[0], delay: 1.6) { [self] in
            closeSheets(); setTheme(dark: false); setConnected()
            seedVoiceSnapshotState(toolID: .chatterfly,
                                   blackHole: .ready(installedVersion: "0.7.1", bundledVersion: "0.7.1"),
                                   upstream: .upToDate(bundledVersion: "0.7.1"),
                                   voiceMode: .remoteMic, gainDb: 6.0)
            openSettings(size: SettingsWindowLayout.defaultSize, page: .voice)
        }
        win(voiceSnaps[1], delay: 1.6) { [self] in
            closeSheets(); setTheme(dark: true); setConnected()
            seedVoiceSnapshotState(toolID: .bageshuo,
                                   blackHole: .notInstalled(bundledVersion: "0.7.1"),
                                   upstream: .upstreamNewer(latestVersion: "0.8.0", bundledVersion: "0.7.1",
                                                            releaseURL: URL(string: "https://github.com/ExistentialAudio/BlackHole/releases/tag/v0.8.0")!),
                                   voiceMode: .remoteMic, gainDb: 3.0)
            openSettings(size: SettingsWindowLayout.defaultSize, page: .voice)
        }
        win(voiceSnaps[2], delay: 1.6) { [self] in
            closeSheets(); setTheme(dark: false); setConnected()
            openSettings(size: SettingsWindowLayout.narrowTargetSize, page: .voice)
        }
        // 5. 场景配置页 + 非生效场景独立编辑弹窗（970×642）
        let sceneSnaps = Self.sceneSnapshotNames
        win(sceneSnaps[0], delay: 1.6) { [self] in
            closeSheets(); setTheme(dark: false); setConnected(activeSceneID: SceneCatalog.claudeCodeID)
            nav.profileFilter = .all
            openSettings(size: SettingsWindowLayout.defaultSize, page: .profile)
        }
        win(sceneSnaps[1], delay: 1.6) { [self] in
            closeSheets(); setTheme(dark: false); setConnected(activeSceneID: SceneCatalog.claudeCodeID)
            nav.profileFilter = .agent
            openSettings(size: SettingsWindowLayout.defaultSize, page: .profile)
        }
        win(sceneSnaps[2], delay: 1.6) { [self] in
            closeSheets(); setTheme(dark: true); setConnected(activeSceneID: SceneCatalog.spotifyID)
            nav.profileFilter = .music
            openSettings(size: SettingsWindowLayout.defaultSize, page: .profile)
        }
        for dark in [false, true] {
            win("sheet-profile-modal-\(dark ? "dark" : "light")", delay: 2.0) { [self] in
                closeSheets(); setTheme(dark: dark); setConnected(activeSceneID: SceneCatalog.claudeCodeID)
                nav.profileFilter = .all
                openSettings(size: SettingsWindowLayout.defaultSize, page: .profile)
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.45) {
                    self.nav.editingProfileModalID = SceneCatalog.spotifyID
                }
            }
        }
        // 6. 通用页（硬件护照 + 外观常驻 + 4 项实时权限授权卡 + 安全引擎）
        for dark in [false, true] {
            win("general-v1-\(dark ? "dark" : "light")", delay: 1.6) { [self] in
                closeSheets(); setTheme(dark: dark); setConnected()
                openSettings(size: SettingsWindowLayout.defaultSize, page: .general)
            }
        }
        // 7. 异常态与引导/体检回归
        win("mapping-secure-input-dark", delay: 1.4) { [self] in
            closeSheets(); setTheme(dark: true); setConnected()
            model.secureInputActive = true
            openSettings(size: SettingsWindowLayout.defaultSize, page: .mapping)
        }
        win("sheet-health-light", delay: 1.8) { [self] in
            closeSheets(); setTheme(dark: false); setConnected()
            permissions.setSnapshotMissing("输入监控")
            model.blackHoleStatus = .updateAvailable(installedVersion: "0.6.1", bundledVersion: "0.7.1")
            openSettings(size: SettingsWindowLayout.defaultSize, page: .general)
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.45) { self.nav.showHealthCheck = true }
        }
        // 8. 恒暗黑曜石菜单栏面板（玻璃态 / 不透明降级态）
        for glass in [true, false] {
            let name = "menubar-connected-\(glass ? "glass" : "fallback")-dark"
            var panel: NSWindow?
            steps.append(Step(name: name, delay: 1.2, setup: { [self] in
                closeSheets()
                assembly?.window.orderOut(nil)
                setTheme(dark: true)
                setConnected(activeSceneID: SceneCatalog.claudeCodeID)
                panel = statusController?.snapshotPanel(anchor: menubarAnchor(), glass: glass)
            }, capture: {
                guard let f = panel?.frame, let screen = NSScreen.main?.frame else { return nil }
                return CGRect(x: f.minX - 48, y: f.minY - 36, width: f.width + 96,
                              height: screen.maxY - (f.minY - 36))
            }, teardown: {
                panel?.orderOut(nil); panel = nil
            }))
        }
        // 9. 四套非空 V1 系统浮层（窗口选择器 / 控制模式顶部灵动岛三件套 / 系统菜单 62% 向上红底确认 / 8 节点液态玻璃轮盘）
        steps.append(Step(name: "ov-window-dark", delay: 1.4, setup: { [self] in
            closeSheets(); assembly?.window.orderOut(nil); setTheme(dark: true); setConnected()
            overlayCenter?.seedSnapshotWindowPicker(entries: sampleWindowEntries(),
                                                    selectedIndex: 1,
                                                    currentAppOnly: false,
                                                    frontAppName: "Claude Code",
                                                    showScreenRecordingReminder: true)
        }, capture: { NSScreen.main?.frame }, teardown: { [self] in overlayCenter?.close() }))

        steps.append(Step(name: "ov-appmode-hud-dark", delay: 1.4, setup: { [self] in
            closeSheets(); assembly?.window.orderOut(nil); setTheme(dark: true); setConnected()
            overlayCenter?.seedSnapshotControlModeHUD(profileID: SceneCatalog.claudeCodeID, sceneName: "Claude Code")
            badgeController?.refresh()
        }, capture: { NSScreen.main?.frame }, teardown: { [self] in
            model.activeLayer = 0
            overlayCenter?.noteLayer(0)
            badgeController?.refresh()
        }))

        steps.append(Step(name: "ov-system-danger-hold-dark", delay: 1.4, setup: { [self] in
            closeSheets(); assembly?.window.orderOut(nil); setTheme(dark: true); setConnected()
            overlayCenter?.seedSnapshotSystemMenuHold(selectedIndex: 10, holdProgress: 0.62)
        }, capture: { NSScreen.main?.frame }, teardown: { [self] in overlayCenter?.close() }))

        steps.append(Step(name: "ov-wheel-dark", delay: 1.4, setup: { [self] in
            closeSheets(); assembly?.window.orderOut(nil); setTheme(dark: true); setConnected()
            overlayCenter?.seedSnapshotAppWheel(entries: sampleWheelEntries(), selectedIndex: 1, idleFraction: 0.76)
        }, capture: { NSScreen.main?.frame }, teardown: { [self] in overlayCenter?.close() }))

        return steps
    }

    // MARK: README 暗色黑曜石展台精选实图步骤（--snapshot-preset readme）

    private func makeReadmeSteps() -> [Step] {
        var steps: [Step] = []
        func win(_ name: String, delay: TimeInterval = 1.6, _ setup: @escaping () -> Void) {
            steps.append(Step(name: name, delay: delay, setup: setup, capture: { [weak self] in self?.windowRect }))
        }
        let r = Self.readmeSnapshotNames
        // 0. 宽窗 3D 映射页（1160×744）
        win(r[0], delay: 2.0) { [self] in
            closeSheets(); setTheme(dark: true); setConnected(remoteModel: .rc003, activeSceneID: SceneCatalog.claudeCodeID)
            nav.remoteViewMode = .threeD; nav.remoteAnnotationLayer = .base; model.selectedKey = .ok
            openSettings(size: SettingsWindowLayout.defaultSize, page: .mapping)
        }
        // 1. 窄窗 2 列全键矩阵映射页（800×816）
        win(r[1], delay: 1.8) { [self] in
            closeSheets(); setTheme(dark: true); setConnected(remoteModel: .rc003, activeSceneID: SceneCatalog.claudeCodeID)
            nav.remoteViewMode = .threeD; nav.remoteAnnotationLayer = .base; model.selectedKey = .up
            openSettings(size: SettingsWindowLayout.narrowTargetSize, page: .mapping)
        }
        // 2. 全屏 3D 交互预览（显式 teardown 确保退出叠层并刷新窗口缓冲，避免遮挡后续步骤）
        steps.append(Step(name: r[2], delay: 2.2, setup: { [self] in
            closeSheets(); setTheme(dark: true); setConnected(remoteModel: .rc003, activeSceneID: SceneCatalog.claudeCodeID)
            nav.remoteViewMode = .threeD; nav.remoteAnnotationLayer = .base; model.selectedKey = .ok
            openSettings(size: SettingsWindowLayout.defaultSize, page: .mapping)
            nav.showFullscreen3D = true
        }, capture: { [weak self] in self?.windowRect }, teardown: { [self] in
            nav.showFullscreen3D = false
        }))
        // 4. 语音工作台（内置 BlackHole 2ch + 4 品牌输入法自动探测）
        win(r[4], delay: 1.6) { [self] in
            closeSheets(); setTheme(dark: true); setConnected()
            seedVoiceSnapshotState(toolID: .chatterfly,
                                   blackHole: .ready(installedVersion: "0.7.1", bundledVersion: "0.7.1"),
                                   upstream: .upToDate(bundledVersion: "0.7.1"),
                                   voiceMode: .remoteMic, gainDb: 6.0)
            openSettings(size: SettingsWindowLayout.defaultSize, page: .voice)
        }
        // 5. 通用页（硬件护照 + 4 项实时权限授权卡 + Dock 防孤儿策略）
        win(r[5], delay: 1.6) { [self] in
            closeSheets(); setTheme(dark: true); setConnected()
            openSettings(size: SettingsWindowLayout.defaultSize, page: .general)
        }
        // 3. 场景配置与非生效场景独立弹窗编辑（先切场景页，充分稳定后再唤起 Spotify 独立编辑 sheet）
        steps.append(Step(name: r[3], delay: 2.6, setup: { [self] in
            closeSheets(); setTheme(dark: true); setConnected(activeSceneID: SceneCatalog.claudeCodeID)
            nav.profileFilter = .all
            openSettings(size: SettingsWindowLayout.defaultSize, page: .profile)
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.70) {
                self.nav.editingProfileModalID = SceneCatalog.spotifyID
            }
        }, capture: { [weak self] in self?.windowRect }, teardown: { [self] in
            nav.editingProfileModalID = nil
        }))
        // 6. 恒暗黑曜石液态玻璃菜单栏面板
        do {
            var panel: NSWindow?
            steps.append(Step(name: r[6], delay: 1.2, setup: { [self] in
                closeSheets(); assembly?.window.orderOut(nil); setTheme(dark: true)
                setConnected(activeSceneID: SceneCatalog.claudeCodeID)
                panel = statusController?.snapshotPanel(anchor: menubarAnchor(), glass: true)
            }, capture: {
                guard let f = panel?.frame, let screen = NSScreen.main?.frame else { return nil }
                return CGRect(x: f.minX - 48, y: f.minY - 36, width: f.width + 96,
                              height: screen.maxY - (f.minY - 36))
            }, teardown: {
                panel?.orderOut(nil); panel = nil
            }))
        }
        // 7. 窗口选择器浮层
        steps.append(Step(name: r[7], delay: 1.4, setup: { [self] in
            closeSheets(); assembly?.window.orderOut(nil); setTheme(dark: true); setConnected()
            overlayCenter?.seedSnapshotWindowPicker(entries: sampleWindowEntries(),
                                                    selectedIndex: 1,
                                                    currentAppOnly: false,
                                                    frontAppName: "Claude Code",
                                                    showScreenRecordingReminder: true)
        }, capture: { NSScreen.main?.frame }, teardown: { [self] in overlayCenter?.close() }))
        // 8. App 控制模式顶部灵动岛三件套
        steps.append(Step(name: r[8], delay: 1.4, setup: { [self] in
            closeSheets(); assembly?.window.orderOut(nil); setTheme(dark: true); setConnected()
            overlayCenter?.seedSnapshotControlModeHUD(profileID: SceneCatalog.claudeCodeID, sceneName: "Claude Code")
            badgeController?.refresh()
        }, capture: { NSScreen.main?.frame }, teardown: { [self] in
            model.activeLayer = 0; overlayCenter?.noteLayer(0); badgeController?.refresh()
        }))
        // 9. 系统功能菜单（高危 62% 向上红底确认进行态）
        steps.append(Step(name: r[9], delay: 1.4, setup: { [self] in
            closeSheets(); assembly?.window.orderOut(nil); setTheme(dark: true); setConnected()
            overlayCenter?.seedSnapshotSystemMenuHold(selectedIndex: 10, holdProgress: 0.62)
        }, capture: { NSScreen.main?.frame }, teardown: { [self] in overlayCenter?.close() }))
        // 10. 8 节点悬浮液态玻璃 App 轮盘
        steps.append(Step(name: r[10], delay: 1.4, setup: { [self] in
            closeSheets(); assembly?.window.orderOut(nil); setTheme(dark: true); setConnected()
            overlayCenter?.seedSnapshotAppWheel(entries: sampleWheelEntries(), selectedIndex: 1, idleFraction: 0.76)
        }, capture: { NSScreen.main?.frame }, teardown: { [self] in overlayCenter?.close() }))

        return steps
    }

    /// 状态栏图标位置（取屏幕右上角假定位置）。
    private func menubarAnchor() -> CGRect {
        let screen = NSScreen.main?.frame ?? CGRect(x: 0, y: 0, width: 1440, height: 900)
        let barHeight = screen.maxY - (NSScreen.main?.visibleFrame.maxY ?? screen.maxY - 24)
        return CGRect(x: screen.maxX - 260, y: screen.maxY - max(barHeight, 24), width: 24, height: max(barHeight, 24))
    }

    private func run(steps: [Step], index: Int) {
        guard index < steps.count else { finish(); return }
        let step = steps[index]
        step.setup()
        DispatchQueue.main.asyncAfter(deadline: .now() + step.delay) { [weak self] in
            guard let self else { return }
            if let rect = step.capture() {
                self.capture(rect: rect, name: step.name)
            } else {
                self.note("\(step.name): 无可截图区域")
            }
            step.teardown?()
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.35) {
                self.run(steps: steps, index: index + 1)
            }
        }
    }

    // MARK: 截图（超屏宽/高自动切换 screencapture -l 整窗截防裁切；有附加 sheet 时优先区域或 sheet 截）

    private func capture(rect: CGRect, name: String) {
        guard let screen = NSScreen.screens.first?.frame else { return }
        if let win = assembly?.window, win.isVisible, rect == windowRect {
            let sheet = win.attachedSheet
            let winExceedsScreen = win.frame.width > screen.width || win.frame.height > screen.height || !screen.contains(win.frame)
            if let sheet, sheet.isVisible, (preset == .readme || !screen.contains(sheet.frame)) {
                if captureWindow(sheet, name: name) { return }
            } else if sheet == nil && (preset == .readme || winExceedsScreen) {
                if captureWindow(win, name: name) { return }
            }
        }
        let r = rect.intersection(screen)
        let x = Int(r.minX), y = Int(screen.maxY - r.maxY), w = Int(r.width), h = Int(r.height)
        let path = outDir.appendingPathComponent("\(name).png").path
        let p = Process()
        p.executableURL = URL(fileURLWithPath: "/usr/sbin/screencapture")
        p.arguments = ["-x", "-t", "png", "-R", "\(x),\(y),\(w),\(h)", path]
        var ok = false
        do {
            try p.run()
            p.waitUntilExit()
            let size = (try? FileManager.default.attributesOfItem(atPath: path)[.size] as? Int) ?? 0
            ok = p.terminationStatus == 0 && size > 2000
        } catch {
            note("\(name): screencapture 启动失败 \(error)")
        }
        if ok {
            note("\(name): screencapture \(w)x\(h)")
        } else if let win = assembly?.window, win.isVisible, cacheDisplay(window: win, path: path) {
            note("\(name): 回退 cacheDisplay（无系统玻璃）")
        } else {
            note("\(name): 截图失败")
        }
    }

    private func captureWindow(_ win: NSWindow, name: String) -> Bool {
        let path = outDir.appendingPathComponent("\(name).png").path
        let p = Process()
        p.executableURL = URL(fileURLWithPath: "/usr/sbin/screencapture")
        p.arguments = ["-x", "-t", "png", "-l\(win.windowNumber)", path]
        do {
            try p.run()
            p.waitUntilExit()
        } catch {
            note("\(name): screencapture -l 启动失败 \(error)")
            return false
        }
        let size = (try? FileManager.default.attributesOfItem(atPath: path)[.size] as? Int) ?? 0
        guard p.terminationStatus == 0, size > 2000 else { return false }
        note("\(name): screencapture -l 整窗 \(Int(win.frame.width))x\(Int(win.frame.height))")
        return true
    }

    private func cacheDisplay(window: NSWindow, path: String) -> Bool {
        guard let view = window.contentView?.superview ?? window.contentView,
              let rep = view.bitmapImageRepForCachingDisplay(in: view.bounds) else { return false }
        view.cacheDisplay(in: view.bounds, to: rep)
        guard let data = rep.representation(using: .png, properties: [:]) else { return false }
        return (try? data.write(to: URL(fileURLWithPath: path))) != nil
    }

    private func note(_ line: String) {
        print("[snapshot] \(line)")
        logLines.append(line)
    }

    private func finish() {
        let text = logLines.joined(separator: "\n") + "\n"
        try? text.write(to: outDir.appendingPathComponent("snapshot.log"), atomically: true, encoding: .utf8)
        print("[snapshot] done → \(outDir.path)")
        exit(0)
    }

    // MARK: 桌面展台背景（all 用原型彩色渐变衬托玻璃，readme 用方案 B 黑曜石暗色展台）

    private func showBackdrop() {
        guard let screen = NSScreen.main else { return }
        let w = NSWindow(contentRect: screen.frame, styleMask: [.borderless], backing: .buffered, defer: false)
        w.level = NSWindow.Level(rawValue: NSWindow.Level.normal.rawValue - 1)
        w.isReleasedWhenClosed = false
        w.collectionBehavior = [.stationary, .canJoinAllSpaces]
        if preset == .readme {
            w.contentView = NSHostingView(rootView: ObsidianSnapshotDesk())
        } else {
            w.contentView = NSHostingView(rootView: SnapshotDesk())
        }
        w.orderFront(nil)
        backdrop = w
    }
}

/// 暗色黑曜石展台（#0B0D12 暗夜棚拍背景，衬托 README 界面实拍截图与液态玻璃窗体）。
private struct ObsidianSnapshotDesk: View {
    var body: some View {
        GeometryReader { geo in
            ZStack {
                Color(hex: 0x0B0D12)
                RadialGradient(colors: [Color(hex: 0x1D4ED8).opacity(0.28), .clear],
                               center: UnitPoint(x: 0.18, y: 0.15), startRadius: 0,
                               endRadius: max(geo.size.width, geo.size.height) * 0.52)
                RadialGradient(colors: [Color(hex: 0x7C3AED).opacity(0.20), .clear],
                               center: UnitPoint(x: 0.85, y: 0.25), startRadius: 0,
                               endRadius: max(geo.size.width, geo.size.height) * 0.48)
                RadialGradient(colors: [Color(hex: 0xB45309).opacity(0.14), .clear],
                               center: UnitPoint(x: 0.55, y: 0.92), startRadius: 0,
                               endRadius: max(geo.size.width, geo.size.height) * 0.42)
            }
        }
        .ignoresSafeArea()
    }
}

private struct SnapshotDesk: View {
    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        let dark = colorScheme == .dark
        GeometryReader { geo in
            ZStack {
                Color(hex: dark ? 0x1E1428 : 0xF4B8D0)
                RadialGradient(colors: [Color(hex: dark ? 0x8A2F1A : 0xFF8A5C), .clear],
                               center: UnitPoint(x: 0.15, y: 0.1), startRadius: 0,
                               endRadius: max(geo.size.width, geo.size.height) * 0.55)
                RadialGradient(colors: [Color(hex: dark ? 0x2A1F8F : 0x6A5CFF), .clear],
                               center: UnitPoint(x: 0.9, y: 0.25), startRadius: 0,
                               endRadius: max(geo.size.width, geo.size.height) * 0.5)
                RadialGradient(colors: [Color(hex: dark ? 0x04685C : 0x14C7B0), .clear],
                               center: UnitPoint(x: 0.5, y: 1.0), startRadius: 0,
                               endRadius: max(geo.size.width, geo.size.height) * 0.45)
            }
        }
        .ignoresSafeArea()
    }
}

private extension Color {
    init(hex: UInt32) {
        self.init(red: Double((hex >> 16) & 0xFF) / 255,
                  green: Double((hex >> 8) & 0xFF) / 255,
                  blue: Double(hex & 0xFF) / 255)
    }
}
