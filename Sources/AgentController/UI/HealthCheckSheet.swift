import SwiftUI

// MARK: - 一键体检与修复（ux-flows 旅程 6）

@MainActor
struct HealthCheckSheet: View {
    @EnvironmentObject var model: AppModel
    @Environment(\.dismiss) private var dismiss

    enum ItemState { case checking, ok, bad, warn }

    nonisolated static func blackHoleCheckPresentation(for status: BlackHoleStatus)
        -> (state: ItemState, detail: String, actionTitle: String?) {
        switch status {
        case .ready(let installed, _):
            return (.ok, "v\(installed) · \(CoreAudioDevices.blackHole2chUID) 双向流就绪", nil)
        case .updateAvailable(let installed, let bundled):
            return (.warn, "当前 v\(installed)，随包内置官方原签 v\(bundled) 可一键升级", "一键升级至内置 v\(bundled)")
        case .needsReload(let installed, _):
            return (.warn, "已安装 v\(installed)，但 \(CoreAudioDevices.blackHole2chUID) 尚未加载，需重载音频服务", "重载音频服务")
        case .notInstalled(let bundled):
            return (.warn, "未安装（随包内置官方原签 v\(bundled)，不用语音可忽略）", "一键安装 BlackHole 2ch")
        }
    }

    struct Item: Identifiable {
        let id: String
        let name: String
        var state: ItemState = .checking
        var detail: String = ""
        var actionTitle: String?
        var action: (() -> Void)?
    }

    @State private var items: [Item] = []
    @State private var checked = false

    private var problems: Int { items.filter { $0.state == .bad || $0.state == .warn }.count }
    private var permissionsNeedRestart: Bool {
        items.contains { ($0.id == "ax" || $0.id == "im") && $0.state != .ok }
    }

    var body: some View {
        SheetScaffold(title: "一键体检与修复", subtitle: nil, onClose: { dismiss() }) {
            // 总结横幅
            if checked {
                if problems == 0 {
                    Label("全部正常", systemImage: "checkmark.seal.fill")
                        .font(.callout).foregroundStyle(.green)
                } else {
                    Label("发现 \(problems) 个问题，按右侧按钮逐项处理", systemImage: "exclamationmark.triangle.fill")
                        .font(.callout).foregroundStyle(.orange)
                }
            }

            VStack(spacing: 0) {
                ForEach(Array(items.enumerated()), id: \.element.id) { idx, item in
                    if idx != 0 { Divider().padding(.leading, 36) }
                    HStack(spacing: 10) {
                        stateIcon(item.state)
                        VStack(alignment: .leading, spacing: 1) {
                            Text(item.name).font(.callout)
                            if !item.detail.isEmpty {
                                Text(item.detail).font(.caption).foregroundStyle(.secondary)
                            }
                        }
                        Spacer()
                        if item.state != .ok && item.state != .checking,
                           let title = item.actionTitle, let act = item.action {
                            Button(title) { act() }
                                .controlSize(.small)
                                .noWrap()
                        }
                    }
                    .padding(.horizontal, 14)
                    .padding(.vertical, 8)
                }
            }
            .background(Color(nsColor: .controlBackgroundColor))
            .clipShape(RoundedRectangle(cornerRadius: Radius.card))
            .overlay(RoundedRectangle(cornerRadius: Radius.card).stroke(Color(nsColor: .separatorColor), lineWidth: 1))
        } footer: {
                Button("重新体检") { runChecks() }
                Spacer()
                if permissionsNeedRestart {
                    Button("退出并重新打开") { AppLifecycle.quitAndRelaunch(model) }
                        .buttonStyle(.borderedProminent)
                        .help("授权后重启 App，让新权限进入按键通道")
                }
                Button("尝试自动修复") {
                    let msg = model.runHealthRepair()
                    log("体检修复: \(msg)")
                    runChecks()
                }
        }
        .frame(width: 510)
        .onAppear { runChecks() }
        .onChange(of: model.blackHoleStatus) { _, _ in syncBlackHoleItem() }
        .onChange(of: model.blackHoleBusy) { _, _ in syncBlackHoleItem() }
        .onChange(of: model.blackHoleActionMessage) { _, _ in syncBlackHoleItem() }
    }

    @ViewBuilder
    private func stateIcon(_ s: ItemState) -> some View {
        switch s {
        case .checking: ProgressView().controlSize(.small).frame(width: 20)
        case .ok:   Image(systemName: "checkmark.circle.fill").foregroundStyle(.green).frame(width: 20)
        case .bad:  Image(systemName: "xmark.circle.fill").foregroundStyle(.red).frame(width: 20)
        case .warn: Image(systemName: "exclamationmark.triangle.fill").foregroundStyle(.yellow).frame(width: 20)
        }
    }

    private func runChecks() {
        checked = false
        items = [
            Item(id: "ax", name: "辅助功能权限"),
            Item(id: "im", name: "输入监控权限"),
            Item(id: "remote", name: "遥控器连接"),
            Item(id: "blackhole", name: "BlackHole 虚拟声卡"),
            Item(id: "tap", name: "事件注入通道"),
            Item(id: "config", name: "配置文件"),
        ]
        // 逐项点亮（有节奏，让用户感到"在认真检查"）
        let checks: [(String, () -> (ItemState, String, String?, (() -> Void)?))] = [
            ("ax", {
                let r = EnvironmentCheck.accessibility()
                return r.state == .granted
                    ? (.ok, "", nil, nil)
                    : (.bad, "按键无法注入。去系统设置勾选 AgentController", "去授权",
                       { if let u = r.guideURL { NSWorkspace.shared.open(u) } })
            }),
            ("im", {
                let r = EnvironmentCheck.inputMonitoring()
                return r.state == .granted
                    ? (.ok, "", nil, nil)
                    : (.bad, "无法读取遥控器按键。去系统设置勾选 AgentController", "去授权",
                       { if let u = r.guideURL { NSWorkspace.shared.open(u) } })
            }),
            ("remote", {
                let r = EnvironmentCheck.remoteConnected()
                return r.state == .granted
                    ? (.ok, "", nil, nil)
                    : (.bad, "检查电量、靠近 Mac，或在蓝牙面板重连", "打开蓝牙设置",
                       { if let u = r.guideURL { NSWorkspace.shared.open(u) } })
            }),
            ("blackhole", { [weak model] in
                guard let model else { return (.warn, "", nil, nil) }
                if !PermissionStatus.snapshotMode && !model.blackHoleBusy {
                    model.refreshBlackHoleStatus()
                }
                return makeBlackHoleRowTuple(for: model)
            }),
            ("tap", { [weak model] in
                guard let model, let services = model.services, services.started else {
                    return (.warn, "引擎未运行（预览模式）", nil, nil)
                }
                return model.degraded
                    ? (.bad, "按键注入通道已断开", "重建通道", { services.reinstallMapping() })
                    : (.ok, "", nil, nil)
            }),
            ("config", { [weak model] in
                guard let model else { return (.warn, "", nil, nil) }
                if !FileManager.default.fileExists(atPath: model.configURL.path) {
                    return (.warn, "配置文件不存在，将在首次修改时生成", nil, nil)
                }
                if ConfigStore.load(from: model.configURL) != nil {
                    return (.ok, "", nil, nil)
                }
                return (.bad, "配置文件解析失败，当前使用默认配置", "恢复默认配置（备份旧文件）", {
                    let broken = model.configURL.deletingLastPathComponent()
                        .appendingPathComponent("config.broken.json")
                    try? FileManager.default.removeItem(at: broken)
                    try? FileManager.default.moveItem(at: model.configURL, to: broken)
                    model.config = defaultConfig()
                    model.saveConfig()
                })
            }),
        ]
        for (i, (id, check)) in checks.enumerated() {
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.25 * Double(i)) {
                let (state, detail, actionTitle, action) = check()
                if let idx = items.firstIndex(where: { $0.id == id }) {
                    items[idx].state = state
                    items[idx].detail = detail
                    items[idx].actionTitle = actionTitle
                    items[idx].action = action
                }
                if i == checks.count - 1 { checked = true }
            }
        }
    }

    private func makeBlackHoleRowTuple(for model: AppModel)
        -> (ItemState, String, String?, (() -> Void)?) {
        if model.blackHoleBusy {
            return (.checking, model.blackHoleActionMessage ?? "正在校验并处理 BlackHole 2ch…", nil, nil)
        }
        let status = model.blackHoleStatus
        let pres = Self.blackHoleCheckPresentation(for: status)
        let detail: String
        if !status.isReady, let msg = model.blackHoleActionMessage, !msg.isEmpty {
            detail = "\(pres.detail)（\(msg)）"
        } else {
            detail = pres.detail
        }
        let action: (() -> Void)?
        switch status {
        case .ready:
            action = nil
        case .needsReload:
            action = { model.reloadBlackHoleCoreAudio() }
        case .notInstalled, .updateAvailable:
            action = { model.installOrUpgradeBlackHole() }
        }
        return (pres.state, detail, pres.actionTitle, action)
    }

    private func syncBlackHoleItem() {
        guard let idx = items.firstIndex(where: { $0.id == "blackhole" }) else { return }
        let (state, detail, actionTitle, action) = makeBlackHoleRowTuple(for: model)
        items[idx].state = state
        items[idx].detail = detail
        items[idx].actionTitle = actionTitle
        items[idx].action = action
    }
}
