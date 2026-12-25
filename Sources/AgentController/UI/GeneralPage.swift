import AppKit
import CoreBluetooth
import SwiftUI

// MARK: - 通用页 4 项系统权限实时模型（纯数据，便于自测与快照注入）

enum PermissionKind: String, CaseIterable, Identifiable, Equatable, Sendable {
    case accessibility
    case inputMonitoring
    case bluetooth
    case screenRecording

    var id: String { rawValue }
}

struct PermissionRowSnapshot: Identifiable, Equatable, Sendable {
    let kind: PermissionKind
    let title: String
    let subtitle: String
    let icon: String
    let isRequired: Bool
    let state: EnvCheckState
    let badgeText: String
    let actionTitle: String
    let guideURLString: String

    var id: PermissionKind { kind }
}

enum GeneralPermissionsModel {
    static func buildRows(accessibility: EnvCheckState,
                          inputMonitoring: EnvCheckState,
                          bluetooth: EnvCheckState,
                          screenRecording: EnvCheckState) -> [PermissionRowSnapshot] {
        [
            makeRow(
                kind: .accessibility,
                title: "辅助功能",
                subtitle: "把遥控器按键注入为快捷键与系统动作；勾选后若未生效请重启 App",
                icon: "accessibility",
                isRequired: true,
                state: accessibility,
                guideURLString: "x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility"
            ),
            makeRow(
                kind: .inputMonitoring,
                title: "输入监控",
                subtitle: "监听蓝牙遥控器实体键事件与安全输入下的功能键",
                icon: "keyboard",
                isRequired: true,
                state: inputMonitoring,
                guideURLString: "x-apple.systempreferences:com.apple.preference.security?Privacy_ListenEvent"
            ),
            makeRow(
                kind: .bluetooth,
                title: "蓝牙",
                subtitle: "自动识别遥控器型号、读取实时电量与接收 ATVV 语音",
                icon: "antenna.radiowaves.left.and.right",
                isRequired: true,
                state: bluetooth,
                guideURLString: "x-apple.systempreferences:com.apple.preference.security?Privacy_Bluetooth"
            ),
            makeRow(
                kind: .screenRecording,
                title: "屏幕录制（可选）",
                subtitle: "窗口选择器升级实时缩略图；不授权时使用原生窗口结构卡，零弹窗打扰",
                icon: "rectangle.inset.filled.and.person.filled",
                isRequired: false,
                state: screenRecording,
                guideURLString: "x-apple.systempreferences:com.apple.preference.security?Privacy_ScreenCapture"
            ),
        ]
    }

    private static func makeRow(kind: PermissionKind,
                                title: String,
                                subtitle: String,
                                icon: String,
                                isRequired: Bool,
                                state: EnvCheckState,
                                guideURLString: String) -> PermissionRowSnapshot {
        let badge: String
        let action: String
        switch state {
        case .granted:
            badge = "已授权"
            action = "前往设置"
        case .denied, .unknown:
            badge = isRequired ? "未授权" : "可选 · 未开启"
            action = "一键授权"
        }
        return PermissionRowSnapshot(
            kind: kind,
            title: title,
            subtitle: subtitle,
            icon: icon,
            isRequired: isRequired,
            state: state,
            badgeText: badge,
            actionTitle: action,
            guideURLString: guideURLString
        )
    }
}

// MARK: - 通用页（硬件护照 + 外观常驻 + 4 项实时权限授权 + 安全引擎 + 高级维护 + 版本页脚）

@MainActor
struct GeneralPage: View {
    nonisolated static let fallbackVersion = "1.1.0"
    nonisolated static var displayVersion: String {
        (Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String)
            .flatMap { $0.isEmpty ? nil : $0 } ?? fallbackVersion
    }

    nonisolated static let micExtendRowTexts: [String] = [
        "ATVV 长语音自动保活 (MIC_EXTEND)",
        "每 10 秒向遥控器续期，避免 15–30 秒断麦；单次最长 5 分钟自动停麦",
    ]

    /// 供自测核验通用页核心文案清单：零废弃术语（Seize / 独占按键 / (M5)），明确版本身份。
    nonisolated static let staticCopyManifest: [String] = [
        "硬件自动识别护照",
        "不在 Dock 栏常驻",
        "系统权限与授权",
        "Secure Input 混合安全接管与非抢焦提示",
        micExtendRowTexts[0],
        "AI Agent Hooks 审批联动 (events.sock)",
        "高级与维护",
        "AgentController v\(fallbackVersion)",
        "com.agentcontroller.app",
    ]

    @EnvironmentObject var model: AppModel
    @EnvironmentObject var nav: SettingsNav
    @EnvironmentObject var permissions: PermissionStatus
    @Environment(\.colorScheme) private var colorScheme
    var onShowOnboarding: () -> Void
    var onShowHealthCheck: () -> Void

    @State private var loginItemOn = false
    @State private var loginItemMessage: String?
    @State private var hooksInstalled = false
    @State private var hooksFeedback: String?
    @State private var bluetoothPromptManager: CBCentralManager?

    private var activeModel: RemoteModel { model.displayRemoteModel }

    private var permissionRows: [PermissionRowSnapshot] {
        GeneralPermissionsModel.buildRows(
            accessibility: permissions.accessibilityState,
            inputMonitoring: permissions.inputMonitoringState,
            bluetooth: permissions.bluetoothState,
            screenRecording: permissions.screenRecordingState
        )
    }

    private var hidSummaryChip: String {
        if let d = model.detectedRemote {
            return String(format: "VID 0x%04X · PID 0x%04X", d.vendorID, d.productID)
        }
        switch activeModel {
        case .rc003, .rc001: return "HID 0x2717 · Xiaomi"
        case .g9n9n, .gy3le: return "HID 0x18D1 · Google"
        case .generic:       return "Standard HID Consumer"
        }
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                headerSection
                PageStatusBanner(page: .general)
                hardwarePassportCard
                appearanceAndResidencyGroup
                permissionsGroup
                engineAndSecurityGroup
                advancedAndMaintenanceGroup
                versionFooterCard
            }
            .padding(.horizontal, Spacing.page)
            .padding(.vertical, 16)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .onAppear {
            loginItemOn = model.loginItems.isEnabled
            hooksInstalled = ClaudeHooks.installed()
            permissions.refresh()
        }
    }

    // MARK: 顶栏

    private var headerSection: some View {
        PageHeader(
            title: "通用",
            subtitle: "硬件自动识别护照、系统权限与授权复查、程序坞常驻控制与安全输入策略。"
        ) {
            Spacer(minLength: 12)
            Button(action: onShowHealthCheck) {
                Label("一键环境体检", systemImage: "stethoscope").noWrap()
            }
            .glassButton()
        }
    }

    // MARK: 区块 1：硬件自动识别护照卡

    private var hardwarePassportCard: some View {
        let shape = RoundedRectangle(cornerRadius: 14, style: .continuous)
        return HStack(alignment: .center, spacing: 14) {
            ZStack {
                RoundedRectangle(cornerRadius: 10, style: .continuous)
                    .fill(Color.primary.opacity(colorScheme == .dark ? 0.08 : 0.04))
                if activeModel.artworkDirectory != nil {
                    RemoteArtwork2DView(
                        model: activeModel,
                        selected: .constant(.ok),
                        interactive: false,
                        connected: model.connected
                    )
                    .padding(.vertical, 5)
                } else {
                    Image(systemName: "av.remote")
                        .font(.system(size: 28, weight: .medium))
                        .foregroundStyle(.secondary)
                }
            }
            .frame(width: 60, height: 96)
            .overlay(
                RoundedRectangle(cornerRadius: 10, style: .continuous)
                    .stroke(Color(nsColor: .separatorColor).opacity(0.6), lineWidth: 0.75)
            )

            VStack(alignment: .leading, spacing: 6) {
                HStack(spacing: 8) {
                    Text(activeModel.displayName)
                        .font(.system(size: 16.5, weight: .bold))
                        .foregroundStyle(Palette.onSurface(colorScheme))
                        .lineLimit(1)
                    Text(model.connected ? "HID 自动识别" : "待连接")
                        .font(.system(size: 10.5, weight: .semibold))
                        .foregroundStyle(model.connected ? Palette.success(colorScheme) : .secondary)
                        .padding(.horizontal, 7)
                        .padding(.vertical, 2)
                        .background(
                            (model.connected ? Palette.success(colorScheme) : Color.secondary).opacity(0.14),
                            in: Capsule()
                        )
                        .noWrap()
                    Text(activeModel.modelCode)
                        .font(.system(size: 10.5, weight: .medium, design: .monospaced))
                        .foregroundStyle(.secondary)
                        .padding(.horizontal, 7)
                        .padding(.vertical, 2)
                        .background(Color.secondary.opacity(0.12), in: Capsule())
                        .noWrap()
                }

                Text("蓝牙接入时自动读取 VID/PID 载入专属 SceneKit 3D 网格与键表，更换配对遥控器无需手动切换。")
                    .font(.system(size: 12))
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)

                ViewThatFits(in: .horizontal) {
                    HStack(spacing: 8) {
                        passportChips
                        Spacer(minLength: 4)
                        fullscreen3DButton
                    }
                    VStack(alignment: .leading, spacing: 6) {
                        HStack(spacing: 6) { passportChips }
                        fullscreen3DButton
                    }
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .padding(12)
        .cardBackground(in: shape)
        .clipShape(shape)
        .overlay(shape.stroke(Color(nsColor: .separatorColor).opacity(0.65), lineWidth: 1))
    }

    @ViewBuilder
    private var passportChips: some View {
        HStack(spacing: 5) {
            BatteryGlyph(percent: model.batteryPercent)
            Text(SidebarHeaderLayout.batteryText(percent: model.batteryPercent, connected: model.connected))
                .font(.system(size: 11, weight: .semibold).monospacedDigit())
                .foregroundStyle(Palette.onSurface(colorScheme))
                .noWrap()
        }
        .padding(.horizontal, 8)
        .padding(.vertical, 4)
        .background(Color.primary.opacity(colorScheme == .dark ? 0.08 : 0.045),
                    in: RoundedRectangle(cornerRadius: 7, style: .continuous))

        Text(hidSummaryChip)
            .font(.system(size: 11, design: .monospaced))
            .foregroundStyle(.secondary)
            .padding(.horizontal, 8)
            .padding(.vertical, 4)
            .background(Color.primary.opacity(colorScheme == .dark ? 0.08 : 0.045),
                        in: RoundedRectangle(cornerRadius: 7, style: .continuous))
            .noWrap()

        Text("\(activeModel.supportedKeys.count) 键专属布局")
            .font(.system(size: 11, weight: .medium))
            .foregroundStyle(.secondary)
            .padding(.horizontal, 8)
            .padding(.vertical, 4)
            .background(Color.primary.opacity(colorScheme == .dark ? 0.08 : 0.045),
                        in: RoundedRectangle(cornerRadius: 7, style: .continuous))
            .noWrap()
    }

    @ViewBuilder
    private var fullscreen3DButton: some View {
        if activeModel != .generic {
            Button {
                nav.showFullscreen3D = true
            } label: {
                HStack(spacing: 4) {
                    Image(systemName: "cube")
                        .font(.system(size: 11, weight: .medium))
                    Text("全屏 3D 预览")
                        .font(.system(size: 11.5, weight: .medium))
                        .noWrap()
                }
                .foregroundStyle(Palette.primary(colorScheme))
                .padding(.horizontal, 9)
                .padding(.vertical, 4.5)
                .background(Palette.primary(colorScheme).opacity(colorScheme == .dark ? 0.16 : 0.09),
                            in: RoundedRectangle(cornerRadius: 7, style: .continuous))
            }
            .buttonStyle(.plain)
        }
    }

    // MARK: 区块 2：外观与常驻行为

    private var appearanceAndResidencyGroup: some View {
        SettingsGroup(title: "外观与常驻行为") {
            generalRow(
                icon: "dock.rectangle",
                colors: [Color(red: 0.31, green: 0.27, blue: 0.90), Color(red: 0.22, green: 0.19, blue: 0.64)],
                title: "不在 Dock 栏常驻",
                badge: model.hideDockIcon ? "仅菜单栏运行" : "显示在 Dock",
                badgeTint: model.hideDockIcon ? Palette.success(colorScheme) : .secondary,
                subtitle: "开启后以 macOS Accessory 模式仅驻留顶部菜单栏，不占用程序坞空间；菜单栏入口将自动锁定防止失联"
            ) {
                Toggle("", isOn: $model.hideDockIcon)
                    .toggleStyle(.switch)
                    .controlSize(.small)
                    .tint(.green)
                    .labelsHidden()
            }
            RowDivider()
            generalRow(
                icon: "bolt.fill",
                colors: [Color(red: 0.01, green: 0.52, blue: 0.78), Color(red: 0.01, green: 0.41, blue: 0.63)],
                title: "登录时自动启动 AgentController",
                badge: nil,
                badgeTint: .secondary,
                subtitle: loginItemMessage ?? "通过原生 SMAppService 注册后台常驻代理（当前状态：\(LoginItem.statusDescription())）"
            ) {
                Toggle("", isOn: Binding(
                    get: { loginItemOn },
                    set: { desired in
                        let ok = model.loginItems.setEnabled(desired)
                        if ok {
                            loginItemOn = desired
                            loginItemMessage = nil
                        } else {
                            loginItemOn = model.loginItems.isEnabled
                            loginItemMessage = "当前环境无法修改登录项：\(LoginItem.statusDescription())"
                        }
                    }
                ))
                .toggleStyle(.switch)
                .controlSize(.small)
                .tint(.green)
                .labelsHidden()
            }
            RowDivider()
            generalRow(
                icon: "display",
                colors: [Color(red: 0.28, green: 0.33, blue: 0.41), Color(red: 0.20, green: 0.25, blue: 0.33)],
                title: "屏幕浮层与 HUD 显示位置",
                badge: nil,
                badgeTint: .secondary,
                subtitle: "控制模式灵动岛、窗口选择器、系统功能菜单与 App 轮盘的弹出显示器"
            ) {
                Picker("", selection: $model.hudDisplayMode) {
                    ForEach(HUDDisplayMode.allCases) { mode in
                        Text(mode.title).tag(mode)
                    }
                }
                .labelsHidden()
                .pickerStyle(.menu)
                .controlSize(.small)
                .frame(width: 150)
            }
        }
    }

    // MARK: 区块 3：系统权限与授权（4 项实时状态 + 一键跳转授权）

    private var permissionsGroup: some View {
        let rows = permissionRows
        let hasMissingCore = rows.contains { $0.isRequired && $0.state != .granted }
        return VStack(alignment: .leading, spacing: 6) {
            HStack {
                Text("系统权限与授权")
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(.secondary)
                    .padding(.leading, 4)
                Spacer()
                Button {
                    permissions.refresh()
                } label: {
                    Label("刷新状态", systemImage: "arrow.clockwise")
                        .font(.system(size: 11, weight: .medium))
                }
                .buttonStyle(.plain)
                .foregroundStyle(.secondary)
            }

            VStack(spacing: 0) {
                ForEach(Array(rows.enumerated()), id: \.element.id) { idx, row in
                    if idx != 0 { RowDivider() }
                    permissionRowView(row)
                }
                if hasMissingCore {
                    RowDivider()
                    HStack(spacing: 8) {
                        Image(systemName: "info.circle")
                            .font(.system(size: 12))
                            .foregroundStyle(.secondary)
                        Text("提示：在系统设置中勾选「辅助功能」或「输入监控」后，若按键通道未立即恢复，请退出并重新打开 AgentController。")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    .padding(.horizontal, Spacing.rowH)
                    .padding(.vertical, 9)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(Color.primary.opacity(colorScheme == .dark ? 0.03 : 0.02))
                }
            }
            .cardBackground(in: RoundedRectangle(cornerRadius: Radius.card))
            .clipShape(RoundedRectangle(cornerRadius: Radius.card))
            .overlay(
                RoundedRectangle(cornerRadius: Radius.card)
                    .stroke(Color(nsColor: .separatorColor).opacity(0.6), lineWidth: 1)
            )
        }
    }

    private func permissionRowView(_ row: PermissionRowSnapshot) -> some View {
        let badgeTint: Color = {
            if row.state == .granted { return Palette.success(colorScheme) }
            return row.isRequired ? Palette.danger(colorScheme) : .secondary
        }()
        let iconColors: [Color] = {
            if row.state == .granted {
                return [Color(red: 0.09, green: 0.64, blue: 0.29), Color(red: 0.06, green: 0.49, blue: 0.22)]
            }
            if row.isRequired {
                return [Color(red: 0.86, green: 0.15, blue: 0.15), Color(red: 0.65, green: 0.11, blue: 0.11)]
            }
            return [Color(red: 0.38, green: 0.43, blue: 0.51), Color(red: 0.28, green: 0.33, blue: 0.40)]
        }()
        return generalRow(
            icon: row.icon,
            colors: iconColors,
            title: row.title,
            badge: row.badgeText,
            badgeTint: badgeTint,
            subtitle: row.subtitle
        ) {
            if row.state == .granted {
                Button(row.actionTitle) { triggerPermissionAction(for: row) }
                    .controlSize(.small)
                    .glassButton()
                    .noWrap()
            } else if row.isRequired {
                Button(row.actionTitle) { triggerPermissionAction(for: row) }
                    .buttonStyle(.borderedProminent)
                    .controlSize(.small)
                    .noWrap()
            } else {
                Button(row.actionTitle) { triggerPermissionAction(for: row) }
                    .controlSize(.small)
                    .glassButton()
                    .noWrap()
            }
        }
    }

    private func triggerPermissionAction(for row: PermissionRowSnapshot) {
        switch row.kind {
        case .accessibility:
            if row.state != .granted { _ = EnvironmentCheck.requestAccessibility() }
        case .inputMonitoring:
            if row.state != .granted { _ = EnvironmentCheck.requestInputMonitoring() }
        case .bluetooth:
            if row.state == .unknown && CBCentralManager.authorization == .notDetermined {
                bluetoothPromptManager = CBCentralManager(delegate: nil, queue: .main)
            }
        case .screenRecording:
            break
        }
        if let url = URL(string: row.guideURLString) {
            NSWorkspace.shared.open(url)
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) {
            permissions.refresh()
        }
    }

    // MARK: 区块 4：智能控制与安全引擎

    private var engineAndSecurityGroup: some View {
        SettingsGroup(title: "智能控制与安全引擎") {
            generalRow(
                icon: "lock.shield",
                colors: [Color(red: 0.04, green: 0.40, blue: 0.84), Color(red: 0.02, green: 0.27, blue: 0.68)],
                title: "Secure Input 混合安全接管与非抢焦提示",
                badge: nil,
                badgeTint: .secondary,
                subtitle: "密码框与终端 sudo 下保留方向/OK 原生输入，功能键与 TV 专属模式经 IOHID 触发宏；关闭时安全输入期间全透传"
            ) {
                Toggle("", isOn: $model.secureInputTakeoverEnabled)
                    .toggleStyle(.switch)
                    .controlSize(.small)
                    .tint(.green)
                    .labelsHidden()
            }
            RowDivider()
            generalRow(
                icon: "waveform",
                colors: [Color(red: 0.49, green: 0.23, blue: 0.93), Color(red: 0.36, green: 0.13, blue: 0.71)],
                title: Self.micExtendRowTexts[0],
                badge: nil,
                badgeTint: .secondary,
                subtitle: Self.micExtendRowTexts[1]
            ) {
                Toggle("", isOn: Binding(
                    get: { model.config.settings.micExtendKeepAlive ?? true },
                    set: { enabled in
                        model.config.settings.micExtendKeepAlive = enabled
                        model.saveConfig()
                    }
                ))
                .toggleStyle(.switch)
                .controlSize(.small)
                .tint(.green)
                .labelsHidden()
            }
            RowDivider()
            generalRow(
                icon: "terminal",
                colors: [Color(red: 0.09, green: 0.64, blue: 0.29), Color(red: 0.08, green: 0.50, blue: 0.24)],
                title: "AI Agent Hooks 审批联动 (events.sock)",
                badge: model.agentHooksEnabled ? (hooksInstalled ? "已安装并监听" : "已监听") : "已停用",
                badgeTint: model.agentHooksEnabled ? Palette.success(colorScheme) : .secondary,
                subtitle: hooksFeedback ?? (hooksInstalled
                    ? "已接入 ~/.claude/settings.json，工具等待审批时角落非抢焦提醒（关闭不会中断多实例唤窗）"
                    : "本地 events.sock 已就绪；可按需点击右侧按钮写入 Claude Code Hooks，绝不在启动时自动改写外部配置")
            ) {
                HStack(spacing: 8) {
                    if model.agentHooksEnabled && !hooksInstalled {
                        Button("写入 Hooks") {
                            let res = ClaudeHooks.install()
                            hooksInstalled = ClaudeHooks.installed()
                            hooksFeedback = res.message
                        }
                        .controlSize(.small)
                        .glassButton()
                        .noWrap()
                    }
                    Toggle("", isOn: Binding(
                        get: { model.agentHooksEnabled },
                        set: { enabled in
                            model.agentHooksEnabled = enabled
                            if enabled {
                                let res = ClaudeHooks.install()
                                hooksInstalled = ClaudeHooks.installed()
                                hooksFeedback = res.message
                            } else if FileManager.default.fileExists(atPath: ClaudeHooks.settingsURL.path) {
                                let res = ClaudeHooks.uninstall()
                                hooksInstalled = ClaudeHooks.installed()
                                hooksFeedback = res.message
                            } else {
                                hooksInstalled = ClaudeHooks.installed()
                                hooksFeedback = nil
                            }
                        }
                    ))
                    .toggleStyle(.switch)
                    .controlSize(.small)
                    .tint(.green)
                    .labelsHidden()
                }
            }
        }
    }

    // MARK: 区块 5：默认折叠「高级与维护」（保留手感阈值与既有低频开关，彻底删除 dead seizeDevice）

    private var advancedAndMaintenanceGroup: some View {
        let shape = RoundedRectangle(cornerRadius: Radius.card)
        return PrototypeDisclosure(isExpanded: $nav.generalAdvancedExpanded) {
            VStack(spacing: 0) {
                Divider().padding(.top, 6)

                // 触发阈值滑杆
                VStack(spacing: 8) {
                    HStack {
                        Text("长按阈值").font(.callout)
                        Slider(value: Binding(
                            get: { Double(model.config.settings.holdMs) },
                            set: { model.config.settings.holdMs = Int($0) }),
                               in: 150...800, step: 50,
                               onEditingChanged: { editing in if !editing { model.saveConfig() } })
                        Text("\(model.config.settings.holdMs) ms")
                            .font(.caption.monospacedDigit()).foregroundStyle(.secondary)
                            .frame(width: 56, alignment: .trailing)
                        Button("恢复") {
                            model.config.settings = FeelDefaults.restoredHold(model.config.settings)
                            model.saveConfig()
                        }
                        .controlSize(.small)
                        .noWrap()
                        .disabled(model.config.settings.holdMs == FeelDefaults.holdMs)
                    }
                    HStack {
                        Text("双击窗口").font(.callout)
                        Slider(value: Binding(
                            get: { Double(model.config.settings.doubleMs) },
                            set: { model.config.settings.doubleMs = Int($0) }),
                               in: 0...500, step: 50,
                               onEditingChanged: { editing in if !editing { model.saveConfig() } })
                        Text(model.config.settings.doubleMs > 0 ? "\(model.config.settings.doubleMs) ms" : "关闭")
                            .font(.caption.monospacedDigit()).foregroundStyle(.secondary)
                            .frame(width: 56, alignment: .trailing)
                        Button("恢复") {
                            model.config.settings = FeelDefaults.restoredDouble(model.config.settings)
                            model.saveConfig()
                        }
                        .controlSize(.small)
                        .noWrap()
                        .disabled(model.config.settings.doubleMs == FeelDefaults.doubleMs)
                    }
                }
                .padding(.vertical, 10)

                Divider()
                SettingsRow(icon: "menubar.rectangle",
                            title: "显示菜单栏图标",
                            subtitle: model.hideDockIcon
                                ? "已开启「不在 Dock 栏常驻」，菜单栏图标已锁定常驻以防止应用失联"
                                : "开启后每次启动自动恢复菜单栏图标") {
                    Toggle("", isOn: $model.showStatusItem)
                        .toggleStyle(.switch).controlSize(.small).tint(.green)
                        .labelsHidden()
                        .disabled(model.hideDockIcon)
                }
                RowDivider()
                SettingsRow(icon: "circle.grid.2x1",
                            title: "菜单栏精简模式",
                            subtitle: "仅显示遥控器图标，不显示模式角标文字") {
                    Toggle("", isOn: $model.statusItemCompact)
                        .toggleStyle(.switch).controlSize(.small).tint(.green)
                        .labelsHidden()
                        .disabled(!model.showStatusItem)
                }
                RowDivider()
                SettingsRow(icon: "speaker.wave.2",
                            title: "功能模式切换提示音",
                            subtitle: "进入或退出第二功能时播放轻量提示音") {
                    Toggle("", isOn: $model.feedbackSound)
                        .toggleStyle(.switch).controlSize(.small).tint(.green).labelsHidden()
                }
                RowDivider()
                SettingsRow(icon: "rectangle.bottomthird.inset.filled",
                            title: "按键提示条",
                            subtitle: "模式或浮层激活时，屏幕底部显示各键当前作用") {
                    Toggle("", isOn: $model.showHintBar)
                        .toggleStyle(.switch).controlSize(.small).tint(.green).labelsHidden()
                }
                RowDivider()
                SettingsRow(icon: "questionmark.circle",
                            title: "退出确认",
                            subtitle: "退出前确认并提示将恢复真实键盘") {
                    Toggle("", isOn: $model.exitConfirm)
                        .toggleStyle(.switch).controlSize(.small).tint(.green).labelsHidden()
                }
                RowDivider()
                SettingsRow(icon: "delete.left",
                            title: "长按删除：清空输入",
                            subtitle: "开启后长按返回/删除键先全选再删除，短按始终是普通删除") {
                    Toggle("", isOn: Binding(
                        get: { model.config.settings.deleteAllOnHold == true },
                        set: { enabled in
                            model.config.settings.deleteAllOnHold = enabled ? true : nil
                            model.saveConfig()
                        }
                    ))
                    .toggleStyle(.switch).controlSize(.small).tint(.green).labelsHidden()
                }
                RowDivider()
                SettingsRow(icon: "sparkles",
                            title: "重新运行首次启动引导",
                            subtitle: "重新走一遍权限授权、内置 BlackHole 2ch 与蓝牙配对三步引导") {
                    Button("打开") { onShowOnboarding() }.controlSize(.small)
                }
                RowDivider()
                SettingsRow(icon: "stethoscope",
                            title: "一键体检与修复",
                            subtitle: "检查全部通道状态并按需自动修复") {
                    Button("打开") { onShowHealthCheck() }.controlSize(.small)
                }
                RowDivider()
                PrototypeDisclosure(isExpanded: $nav.generalUninstallExpanded) {
                    VStack(alignment: .leading, spacing: 6) {
                        Text("1. 先从菜单栏点击「退出 AgentController」——退出时会清空按键中转、恢复真实键盘。")
                        Text("2. 把 AgentController.app 拖到废纸篓。")
                        Text("3. 可选：删除配置目录 ~/Library/Application Support/AgentController/。")
                        Button("复制清理命令") {
                            let cmd = "rm -rf ~/Library/Application\\ Support/AgentController"
                            NSPasteboard.general.clearContents()
                            NSPasteboard.general.setString(cmd, forType: .string)
                        }
                        .controlSize(.small)
                    }
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .padding(.vertical, 6)
                } label: {
                    Label {
                        Text("彻底卸载指引").foregroundStyle(Palette.danger(colorScheme))
                    } icon: {
                        Image(systemName: "trash").foregroundStyle(Palette.danger(colorScheme))
                    }
                    .font(.callout)
                }
                .padding(.horizontal, Spacing.rowH)
                .padding(.vertical, 8)
            }
        } label: {
            HStack(spacing: 6) {
                Text("高级与维护")
                    .font(.system(size: 13, weight: .semibold))
                Text("触发阈值、菜单栏细节、提示音、首次引导与彻底卸载")
                    .font(.system(size: 11.5))
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }
        }
        .padding(.horizontal, Spacing.rowH)
        .padding(.vertical, 11)
        .cardBackground(in: shape)
        .clipShape(shape)
        .overlay(shape.stroke(Color(nsColor: .separatorColor).opacity(0.6), lineWidth: 1))
    }

    // MARK: 区块 6：版本身份与退出卡

    private var versionFooterCard: some View {
        let shape = RoundedRectangle(cornerRadius: Radius.card, style: .continuous)
        return HStack(spacing: 12) {
            if let appIcon = BrandAppIcons.appIconImage() {
                Image(nsImage: appIcon)
                    .resizable()
                    .interpolation(.high)
                    .frame(width: 34, height: 34)
            } else {
                medallion(
                    symbol: "av.remote",
                    colors: [Color(red: 0.14, green: 0.15, blue: 0.20), Color(red: 0.24, green: 0.26, blue: 0.34)],
                    size: 30
                )
            }
            VStack(alignment: .leading, spacing: 3) {
                HStack(spacing: 6) {
                    Text("AgentController v\(Self.displayVersion)")
                        .font(.system(size: 13.5, weight: .semibold))
                        .noWrap()
                    Text("com.agentcontroller.app")
                        .font(.system(size: 10.5, design: .monospaced))
                        .foregroundStyle(.secondary)
                        .padding(.horizontal, 6)
                        .padding(.vertical, 1.5)
                        .background(Color.secondary.opacity(0.11), in: Capsule())
                        .noWrap()
                    Text("BlackHole v\(model.blackHoleStatus.bundledVersion)")
                        .font(.system(size: 10.5, weight: .medium))
                        .foregroundStyle(.secondary)
                        .padding(.horizontal, 6)
                        .padding(.vertical, 1.5)
                        .background(Color.secondary.opacity(0.11), in: Capsule())
                        .noWrap()
                }
                Text("固定证书 AgentController Dev 签名锚定 · 关闭窗口仅转入后台，点击右侧彻底退出并恢复键盘")
                    .font(.system(size: 11.5))
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                    .truncationMode(.tail)
            }
            .frame(maxWidth: .infinity, alignment: .leading)

            Button("退出并恢复键盘", role: .destructive) {
                NSApp.terminate(nil)
            }
            .controlSize(.small)
            .noWrap()
        }
        .padding(.horizontal, Spacing.rowH)
        .padding(.vertical, 12)
        .cardBackground(in: shape)
        .clipShape(shape)
        .overlay(shape.stroke(Color(nsColor: .separatorColor).opacity(0.6), lineWidth: 1))
    }

    // MARK: 行模板辅助

    private func generalRow<Trailing: View>(icon: String,
                                            colors: [Color],
                                            title: String,
                                            badge: String?,
                                            badgeTint: Color,
                                            subtitle: String,
                                            @ViewBuilder trailing: () -> Trailing) -> some View {
        HStack(spacing: 11) {
            medallion(symbol: icon, colors: colors, size: 28)
            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: 6) {
                    Text(title)
                        .font(.system(size: 13, weight: .medium))
                        .foregroundStyle(Palette.onSurface(colorScheme))
                        .lineLimit(1)
                    if let badge {
                        Text(badge)
                            .font(.system(size: 10, weight: .semibold))
                            .foregroundStyle(badgeTint)
                            .padding(.horizontal, 6)
                            .padding(.vertical, 1.5)
                            .background(badgeTint.opacity(0.13), in: Capsule())
                            .noWrap()
                    }
                }
                Text(subtitle)
                    .font(.system(size: 11.5))
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .frame(maxWidth: .infinity, alignment: .leading)

            trailing()
        }
        .padding(.horizontal, Spacing.rowH)
        .padding(.vertical, 8)
        .frame(minHeight: 46)
    }

    private func medallion(symbol: String, colors: [Color], size: CGFloat) -> some View {
        ZStack {
            RoundedRectangle(cornerRadius: size * 0.28, style: .continuous)
                .fill(LinearGradient(colors: colors, startPoint: .topLeading, endPoint: .bottomTrailing))
            Image(systemName: symbol)
                .font(.system(size: size * 0.48, weight: .semibold))
                .foregroundStyle(.white)
        }
        .frame(width: size, height: size)
        .accessibilityHidden(true)
    }
}

// MARK: - 按键手感默认值与恢复（T14）

enum FeelDefaults {
    static let holdMs: Int = MappingConfig.Settings().holdMs
    static let doubleMs: Int = MappingConfig.Settings().doubleMs

    /// 只把长按阈值恢复为默认，其他设置原样保留。
    static func restoredHold(_ s: MappingConfig.Settings) -> MappingConfig.Settings {
        var copy = s
        copy.holdMs = holdMs
        return copy
    }

    /// 只把双击窗口恢复为默认（含「关闭」= 0 的情况），其他设置原样保留。
    static func restoredDouble(_ s: MappingConfig.Settings) -> MappingConfig.Settings {
        var copy = s
        copy.doubleMs = doubleMs
        return copy
    }

    static func selfCheck() -> Bool {
        let ctx = TestContext(suite: "ui")
        selfCheck(into: ctx)
        return ctx.failedCount == 0
    }

    static func selfCheck(into ctx: TestContext) {
        ctx.expect(holdMs == MappingConfig.Settings().holdMs && holdMs == 450
                   && doubleMs == MappingConfig.Settings().doubleMs && doubleMs == 250,
                   "FeelDefaults 默认阈值")
        var s = MappingConfig.Settings()
        s.holdMs = 500
        s.doubleMs = 100
        s.deleteAllOnHold = true
        let h = restoredHold(s)
        ctx.expect(h.holdMs == 450 && h.doubleMs == 100 && h.deleteAllOnHold == true, "FeelDefaults 恢复长按阈值")
        let d = restoredDouble(s)
        ctx.expect(d.doubleMs == 250 && d.holdMs == 500, "FeelDefaults 恢复双击阈值")
        var off = MappingConfig.Settings()
        off.doubleMs = 0
        ctx.expect(restoredDouble(off).doubleMs == 250, "FeelDefaults 关闭态恢复默认双击窗口")
    }
}
