import SwiftUI
import AppKit

/// 设置窗当前最需要处理的一个问题。优先级：通道故障 > 缺权限 > 未连接 > 已暂停 > 安全输入。
/// 侧栏问题行与四页横幅共用同一判定，保证两处说的是同一件事。
enum StatusIssue: Equatable {
    case degraded
    case permission(String)
    case disconnected
    case paused
    case secureInput

    static func current(degraded: Bool, missingPermission: String?,
                        connected: Bool, suspended: Bool,
                        secureInput: Bool = false) -> StatusIssue? {
        if degraded { return .degraded }
        if let missingPermission { return .permission(missingPermission) }
        if !connected { return .disconnected }
        if suspended { return .paused }
        if secureInput { return .secureInput }
        return nil
    }

    /// 页内横幅过滤：映射 / 场景显示全部；安全输入在全部页面顶部显示；语音另显示未连接、已暂停；通用另显示缺权限、通道故障。
    static func banner(for page: SidebarItem, issue: StatusIssue?) -> StatusIssue? {
        guard let issue else { return nil }
        if issue == .secureInput { return issue }
        switch page {
        case .mapping, .profile:
            return issue
        case .voice:
            switch issue {
            case .disconnected, .paused: return issue
            default: return nil
            }
        case .general:
            switch issue {
            case .permission, .degraded: return issue
            default: return nil
            }
        }
    }

    /// 侧栏问题行：已暂停与安全输入不占侧栏（菜单栏与顶部横幅已说明）。
    static func sidebarRow(_ issue: StatusIssue?) -> StatusIssue? {
        guard let issue, issue != .paused, issue != .secureInput else { return nil }
        return issue
    }

    var rowText: String {
        switch self {
        case .permission(let name): return "缺少\(name)权限"
        case .degraded:             return "按键通道异常"
        case .disconnected:         return "遥控器未连接"
        case .paused:               return "遥控已暂停"
        case .secureInput:          return "安全输入"
        }
    }

    var rowAction: String {
        switch self {
        case .permission:   return "修复"
        case .degraded:     return "体检"
        case .disconnected: return "配对"
        case .paused, .secureInput: return ""
        }
    }

    var rowSymbol: String {
        switch self {
        case .permission:   return "exclamationmark.triangle"
        case .degraded:     return "xmark.octagon"
        case .disconnected: return "antenna.radiowaves.left.and.right.slash"
        case .paused:       return "pause.circle"
        case .secureInput:  return "lock.shield"
        }
    }

    /// 侧栏问题行底色：故障为红，其余为警示橙（原型 .issue / .issue.err）。
    var isError: Bool {
        if case .degraded = self { return true }
        return false
    }

    var rowTint: Color {
        switch self {
        case .degraded:   return .red
        case .permission: return .orange
        default:          return .secondary
        }
    }

    var bannerTitle: String {
        switch self {
        case .permission(let name): return "缺少\(name)权限"
        case .degraded:             return "按键通道异常"
        case .disconnected:         return "遥控器未连接"
        case .paused:               return "遥控已暂停"
        case .secureInput:          return "安全输入保护中"
        }
    }

    var bannerDetail: String {
        switch self {
        case .permission:   return "遥控器按键暂时无法被接管。"
        case .degraded:     return "事件注入通道失效，映射暂不生效。"
        case .disconnected: return "可以继续编辑映射，连上后即时生效。长按「主页 + 返回」进入配对。"
        case .paused:       return "按键与手势暂不生效，真实键盘不受影响。"
        case .secureInput:  return "方向/OK/音量维持系统原生，功能键与 TV 控制层可执行宏，退出密码框后自动恢复。"
        }
    }

    var bannerAction: String? {
        switch self {
        case .permission:   return "一键体检与修复"
        case .degraded:     return "打开体检"
        case .disconnected: return "配对引导"
        case .paused, .secureInput: return nil
        }
    }

    var bannerKind: StatusBanner.Kind {
        switch self {
        case .degraded:                   return .error
        case .permission, .disconnected:  return .warning
        case .paused, .secureInput:       return .info
        }
    }

    var bannerSymbol: String {
        switch self {
        case .degraded:                  return "xmark.octagon"
        case .permission, .disconnected: return "exclamationmark.triangle"
        case .paused:                    return "info.circle"
        case .secureInput:               return "lock.shield"
        }
    }

    static func selfCheck() -> Bool {
        let ctx = TestContext(suite: "ui")
        selfCheck(into: ctx)
        return ctx.failedCount == 0
    }

    static func selfCheck(into ctx: TestContext) {
        func check(_ c: Bool, _ msg: String = "StatusIssue", file: StaticString = #filePath, line: UInt = #line) {
            ctx.expect(c, msg, file: file, line: line)
        }

        check(current(degraded: true, missingPermission: "输入监控", connected: false, suspended: true) == .degraded)
        check(current(degraded: false, missingPermission: "输入监控", connected: false, suspended: false) == .permission("输入监控"))
        check(current(degraded: false, missingPermission: nil, connected: false, suspended: true) == .disconnected)
        check(current(degraded: false, missingPermission: nil, connected: true, suspended: true) == .paused)
        check(current(degraded: false, missingPermission: nil, connected: true, suspended: false) == nil)

        let all: [StatusIssue] = [.degraded, .permission("输入监控"), .disconnected, .paused, .secureInput]
        for issue in all {
            check(banner(for: .mapping, issue: issue) == issue)
            check(banner(for: .profile, issue: issue) == issue)
            let voiceShows = issue == .disconnected || issue == .paused || issue == .secureInput
            check(banner(for: .voice, issue: issue) == (voiceShows ? issue : nil))
            let generalShows: Bool
            if case .permission = issue { generalShows = true } else {
                generalShows = issue == .degraded || issue == .secureInput
            }
            check(banner(for: .general, issue: issue) == (generalShows ? issue : nil))
            let hidesSidebar = issue == .paused || issue == .secureInput
            check(sidebarRow(issue) == (hidesSidebar ? nil : issue))
        }
        for page in SidebarItem.allCases { check(banner(for: page, issue: nil) == nil) }
        check(sidebarRow(nil) == nil)

        let p = StatusIssue.permission("输入监控")
        check(p.rowText == "缺少输入监控权限" && p.rowAction == "修复"
              && p.bannerTitle == "缺少输入监控权限" && p.bannerDetail == "遥控器按键暂时无法被接管。"
              && p.bannerAction == "一键体检与修复")
        let d = StatusIssue.degraded
        check(d.rowText == "按键通道异常" && d.rowAction == "体检"
              && d.bannerTitle == "按键通道异常" && d.bannerDetail == "事件注入通道失效，映射暂不生效。"
              && d.bannerAction == "打开体检")
        let n = StatusIssue.disconnected
        check(n.rowText == "遥控器未连接" && n.rowAction == "配对"
              && n.bannerTitle == "遥控器未连接"
              && n.bannerDetail == "可以继续编辑映射，连上后即时生效。长按「主页 + 返回」进入配对。"
              && n.bannerAction == "配对引导")
        let s = StatusIssue.paused
        check(s.bannerTitle == "遥控已暂停" && s.bannerDetail == "按键与手势暂不生效，真实键盘不受影响。"
              && s.bannerAction == nil)
    }
}

// MARK: - 环境值

private struct StatusIssueKey: EnvironmentKey {
    static let defaultValue: StatusIssue? = nil
}

private struct StatusFixKey: EnvironmentKey {
    static let defaultValue: (StatusIssue) -> Void = { _ in }
}

extension EnvironmentValues {
    var statusIssue: StatusIssue? {
        get { self[StatusIssueKey.self] }
        set { self[StatusIssueKey.self] = newValue }
    }
    var statusFix: (StatusIssue) -> Void {
        get { self[StatusFixKey.self] }
        set { self[StatusFixKey.self] = newValue }
    }
}

// MARK: - 视图

/// 页标题下的问题横幅；按页过滤，侧栏隐藏时同样显示。
struct PageStatusBanner: View {
    let page: SidebarItem
    @Environment(\.statusIssue) private var statusIssue
    @Environment(\.statusFix) private var statusFix

    var body: some View {
        if let issue = StatusIssue.banner(for: page, issue: statusIssue) {
            StatusBanner(kind: issue.bannerKind,
                         title: issue.bannerTitle,
                         detail: issue.bannerDetail,
                         symbol: issue.bannerSymbol,
                         actionTitle: issue.bannerAction,
                         action: { statusFix(issue) })
        }
    }
}

/// 侧栏头下方的一行问题提示：图标 + 文案 + 右侧动作，整行可点。
struct SidebarIssueRow: View {
    @Environment(\.statusIssue) private var statusIssue
    @Environment(\.statusFix) private var statusFix
    /// 原型 .win.narrow .issue：11 号字，不显示前置图标
    var narrow: Bool = false

    var body: some View {
        if let issue = StatusIssue.sidebarRow(statusIssue) {
            Button {
                statusFix(issue)
            } label: {
                HStack(spacing: 6) {
                    if !narrow {
                        Image(systemName: issue.rowSymbol)
                            .foregroundStyle(issue.rowTint)
                            .accessibilityHidden(true)
                    }
                    Text(issue.rowText)
                        .font(.system(size: narrow ? 11 : 11.5))
                        .noWrap()
                    Spacer(minLength: 4)
                    Text(issue.rowAction)
                        .font(.system(size: narrow ? 11 : 11.5, weight: .semibold))
                        .foregroundStyle(Color.accentColor)
                        .noWrap()
                }
                .padding(.vertical, 7)
                .padding(.horizontal, 8)
                // 原型 .issue：故障 err-soft，其余 warn-soft 底，圆角 8
                .background((issue.isError ? Color.red : Color.orange).opacity(0.12),
                            in: RoundedRectangle(cornerRadius: 8))
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel("\(issue.rowText)，\(issue.rowAction)")
        }
    }
}

/// 输入监控 / 辅助功能 / 蓝牙 / 屏幕录制实时授权状态。系统不推送变化，启动与 App 激活时只读刷新。
@MainActor
final class PermissionStatus: ObservableObject {
    @Published private(set) var missing: String?
    @Published private(set) var accessibilityState: EnvCheckState = .unknown
    @Published private(set) var inputMonitoringState: EnvCheckState = .unknown
    @Published private(set) var bluetoothState: EnvCheckState = .unknown
    @Published private(set) var screenRecordingState: EnvCheckState = .unknown
    nonisolated(unsafe) private var observer: NSObjectProtocol?

    init() {
        refresh()
        observer = NotificationCenter.default.addObserver(
            forName: NSApplication.didBecomeActiveNotification, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.refresh() }
        }
    }

    deinit {
        if let observer { NotificationCenter.default.removeObserver(observer) }
    }

    /// 仅隐藏的 --snapshot 渲染模式：固定权限状态，不读系统 TCC。
    nonisolated(unsafe) static var snapshotMode = false

    func setSnapshotMissing(_ value: String?) {
        missing = value
        if value == nil {
            accessibilityState = .granted
            inputMonitoringState = .granted
            bluetoothState = .granted
            screenRecordingState = .denied
        } else if value == "输入监控" {
            inputMonitoringState = .denied
            accessibilityState = .granted
            bluetoothState = .granted
            screenRecordingState = .denied
        } else if value == "辅助功能" {
            accessibilityState = .denied
            inputMonitoringState = .granted
            bluetoothState = .granted
            screenRecordingState = .denied
        }
    }

    func setSnapshotPermissions(accessibility: EnvCheckState,
                                inputMonitoring: EnvCheckState,
                                bluetooth: EnvCheckState,
                                screenRecording: EnvCheckState) {
        accessibilityState = accessibility
        inputMonitoringState = inputMonitoring
        bluetoothState = bluetooth
        screenRecordingState = screenRecording
        if inputMonitoring != .granted {
            missing = "输入监控"
        } else if accessibility != .granted {
            missing = "辅助功能"
        } else {
            missing = nil
        }
    }

    func refresh() {
        guard !Self.snapshotMode else { return }
        let ax = EnvironmentCheck.accessibility().state
        let im = EnvironmentCheck.inputMonitoring().state
        let bt = EnvironmentCheck.bluetooth().state
        let sr = EnvironmentCheck.screenRecording().state
        if ax != accessibilityState { accessibilityState = ax }
        if im != inputMonitoringState { inputMonitoringState = im }
        if bt != bluetoothState { bluetoothState = bt }
        if sr != screenRecordingState { screenRecordingState = sr }
        let value: String?
        if im != .granted {
            value = "输入监控"
        } else if ax != .granted {
            value = "辅助功能"
        } else {
            value = nil
        }
        if value != missing { missing = value }
    }
}
