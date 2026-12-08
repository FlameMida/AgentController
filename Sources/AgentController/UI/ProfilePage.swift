import SwiftUI
import AppKit
import UniformTypeIdentifiers

@MainActor
struct ProfilePage: View {
    @EnvironmentObject var model: AppModel
    @EnvironmentObject var nav: SettingsNav
    @Binding var selection: SidebarItem
    @State private var showAddApp = false
    @State private var showPresets = false
    @State private var detailProfile: ProfileDetailSelection?
    @State private var hoveredProfile: String?

    private var filteredProfiles: [String] {
        SceneBrandLogoResolver.filteredProfileIDs(in: model.config.profiles, tab: nav.profileFilter)
    }

    private var groupTitle: String {
        switch nav.profileFilter {
        case .all:   return "场景列表"
        case .agent: return "主流 AI Agent（7 款内置）"
        case .music: return "音乐播放器（4 款内置）"
        case .work:  return "日常效率与自定义应用"
        }
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: Spacing.section) {
                PageHeader(title: "场景配置",
                           subtitle: "按前台应用与终端 CLI 进程自动切换映射。采用本机原生图标与官网实采品牌 Logo，未覆盖槽位继承全局默认。")
                PageStatusBanner(page: .profile)

                Picker("场景分类", selection: $nav.profileFilter) {
                    ForEach(ProfileFilterTab.allCases) { tab in
                        Text("\(tab.title) (\(SceneBrandLogoResolver.count(in: model.config.profiles, tab: tab)))")
                            .tag(tab)
                    }
                }
                .pickerStyle(.segmented)
                .labelsHidden()

                if nav.profileFilter == .all {
                    SettingsGroup(title: "全局") {
                        sceneRow(id: "global",
                                 title: "全局默认（Global）",
                                 subtitle: "所有未单独覆盖槽位的基线默认（V1 单手防误触语义）",
                                 badge: nil,
                                 hooksSupported: false) {
                            SceneBrandLogoView(profileID: "global", size: 28)
                        }
                        .onTapGesture { detailProfile = ProfileDetailSelection(id: "global") }
                    }
                }

                SettingsGroup(title: groupTitle) {
                    if filteredProfiles.isEmpty {
                        VStack(alignment: .leading, spacing: 6) {
                            Text("当前分类暂无专用场景").font(.callout.weight(.semibold))
                            Text("未单独配置的应用都将继承全局默认。")
                                .font(.caption).foregroundStyle(.secondary)
                            HStack(spacing: 8) {
                                Button("从运行中的 App 添加") { showAddApp = true }.noWrap()
                                Button("浏览预设库") { showPresets = true }.noWrap()
                            }
                            .padding(.top, 4)
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(14)
                    }
                    ForEach(Array(filteredProfiles.enumerated()), id: \.element) { idx, profileID in
                        if idx != 0 { RowDivider() }
                        profileRow(profileID)
                    }
                }

                HStack(spacing: 10) {
                    Button {
                        showAddApp = true
                    } label: {
                        Label("从运行中的 App 添加", systemImage: "plus").noWrap()
                    }

                    Button("导入预设") { showPresets = true }.noWrap()

                    if model.presetUndoSnapshot != nil {
                        Button("撤销本次套用") { model.undoPresetApply() }
                            .foregroundStyle(.orange)
                            .noWrap()
                    }

                    // 原型：添加 / 预设靠左，JSON 导入导出靠右
                    Spacer(minLength: 10)
                    Button("导入 JSON 文件") { importJSON() }.noWrap()
                    Button("导出 JSON") { exportJSON() }.noWrap()
                }
                .glassButton()
            }
            .padding(.horizontal, Spacing.page)
            .padding(.vertical, 20)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .sheet(isPresented: $showAddApp) { AddRunningAppSheet() }
        .sheet(isPresented: $showPresets) { PresetLibrarySheet() }
        .sheet(item: $detailProfile) { selected in
            MappingDetailView(config: model.config, profile: selected.id,
                              model: model.displayRemoteModel,
                              onEdit: {
                                  detailProfile = nil
                                  model.currentProfile = selected.id
                                  selection = .mapping
                              })
                .frame(width: 900, height: 610)
        }
    }

    /// 全局行与场景行共用：品牌图标 + 名称/徽标/匹配说明 + 生效/编辑标签 + 编辑映射 + hover 删除 + chevron。
    private func sceneRow<Icon: View>(id: String,
                                      title: String,
                                      subtitle: String,
                                      badge: String?,
                                      hooksSupported: Bool,
                                      @ViewBuilder icon: () -> Icon) -> some View {
        HStack(spacing: Spacing.intra) {
            icon()
            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: 6) {
                    Text(title).font(.body.weight(.medium)).lineLimit(1)
                    if let badge, !badge.isEmpty {
                        SceneMetaBadge(text: badge, style: .neutral)
                    }
                    if hooksSupported {
                        SceneMetaBadge(text: "Hooks", style: .accent)
                    }
                }
                Text(subtitle)
                    .font(.caption).foregroundStyle(.secondary)
                    .lineLimit(1)
                    .truncationMode(.tail)
            }
            Spacer(minLength: 8)
            if id == model.frontAppBundleID {
                RowTag(kind: .front)
            }
            if id == model.currentProfile {
                RowTag(kind: .editing)
            }
            Button("编辑映射") {
                model.currentProfile = id
                selection = .mapping
            }
            .foregroundStyle(Color.accentColor)
            .glassButton()
            .controlSize(.small)
            .noWrap()
            if id != "global", hoveredProfile == id {
                Button {
                    removeProfile(id)
                } label: {
                    Image(systemName: "trash").foregroundStyle(.secondary).font(.caption)
                }
                .buttonStyle(.plain)
                .help("删除该场景专用方案")
                .transition(.opacity)
            }
            Image(systemName: "chevron.right").foregroundStyle(.secondary).font(.caption)
        }
        .padding(.horizontal, Spacing.rowH)
        .padding(.vertical, Spacing.rowV)
        .frame(minHeight: Spacing.rowMinHeight)
        .contentShape(Rectangle())
    }

    @ViewBuilder
    private func profileRow(_ profileID: String) -> some View {
        let overrides = model.config.profiles[profileID] ?? [:]
        let desc = SceneCatalog.descriptor(for: profileID)
        let overrideText = overrides.isEmpty ? "全部继承全局" : "已覆盖 \(overrides.count) 个键 · 其余继承全局"
        let subtitle = desc.map { "\($0.matchSummary) · \(overrideText)" } ?? overrideText
        // 整行可点进详情；删除只在 hover 时出现（系统设置语汇：行尾只留 chevron），也可右键删除
        sceneRow(id: profileID,
                 title: profileDisplayName(profileID),
                 subtitle: subtitle,
                 badge: desc?.badge,
                 hooksSupported: desc?.hooksSupported ?? false) {
            SceneBrandLogoView(profileID: profileID, size: 28)
        }
        .onTapGesture { detailProfile = ProfileDetailSelection(id: profileID) }
        .onHover { hovering in
            withAnimation(Motion.select) { hoveredProfile = hovering ? profileID : nil }
        }
        .contextMenu {
            Button("查看详情") { detailProfile = ProfileDetailSelection(id: profileID) }
            Button("删除该场景专用方案", role: .destructive) { removeProfile(profileID) }
        }
    }

    private func removeProfile(_ bundle: String) {
        model.config.profiles.removeValue(forKey: bundle)
        if model.currentProfile == bundle { model.currentProfile = "global" }
        model.saveConfig()
    }

    private func importJSON() {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.json]
        panel.allowsMultipleSelection = false
        panel.message = "选择 AgentController 映射配置"
        guard panel.runModal() == .OK, let url = panel.url else { return }
        do {
            let imported = try JSONDecoder().decode(MappingConfig.self, from: Data(contentsOf: url))
            guard (1...MappingConfig.currentVersion).contains(imported.version) else {
                throw NSError(domain: "AgentController", code: 1,
                              userInfo: [NSLocalizedDescriptionKey: "不支持配置版本 \(imported.version)，当前最高支持版本 \(MappingConfig.currentVersion)"])
            }
            model.config = migrateConfigIfNeeded(imported)
            if model.config.profiles["global"] == nil { model.config.profiles["global"] = [:] }
            model.currentProfile = "global"
            model.saveConfig()
        } catch {
            showError(title: "无法导入配置", message: error.localizedDescription)
        }
    }

    private func exportJSON() {
        let panel = NSSavePanel()
        panel.allowedContentTypes = [.json]
        panel.nameFieldStringValue = "AgentController-config.json"
        panel.message = "导出当前全部映射与 Profile"
        guard panel.runModal() == .OK, let url = panel.url else { return }
        guard ConfigStore.save(model.config, to: url) else {
            showError(title: "无法导出配置", message: "请检查目标文件夹权限后重试。")
            return
        }
    }

    private func showError(title: String, message: String) {
        let alert = NSAlert()
        alert.alertStyle = .warning
        alert.messageText = title
        alert.informativeText = message
        alert.runModal()
    }
}

private struct ProfileDetailSelection: Identifiable {
    let id: String
}

/// 场景行标签：「当前生效」带绿点、「正在编辑」强调色胶囊。
private struct RowTag: View {
    enum Kind { case front, editing }
    let kind: Kind

    var body: some View {
        switch kind {
        case .front:
            HStack(spacing: 4) {
                Circle().fill(Color.green).frame(width: 6, height: 6)
                Text("当前生效").font(.caption2).foregroundStyle(.secondary).noWrap()
            }
        case .editing:
            // 原型 .tag.edit：实心强调色、白字、圆角 5
            Text("正在编辑")
                .font(.system(size: 10.5, weight: .medium))
                .foregroundStyle(.white)
                .noWrap()
                .padding(.horizontal, 6)
                .padding(.vertical, 1)
                .background(Color.accentColor, in: RoundedRectangle(cornerRadius: 5))
        }
    }
}

/// 场景类型与 Hooks 轻量胶囊标签（遵循统一配色原则：克制中性底，避免多余蓝/杂色）。
private struct SceneMetaBadge: View {
    enum Style { case neutral, accent }
    let text: String
    let style: Style

    var body: some View {
        Text(text)
            .font(.system(size: 10, weight: .medium))
            .foregroundStyle(style == .accent ? Color.accentColor : Color.secondary)
            .noWrap()
            .padding(.horizontal, 5)
            .padding(.vertical, 1)
            .background(
                style == .accent ? Color.accentColor.opacity(0.12) : Color.secondary.opacity(0.12),
                in: RoundedRectangle(cornerRadius: 4)
            )
    }
}

// MARK: - 从运行中的 App 添加

@MainActor
struct AddRunningAppSheet: View {
    @EnvironmentObject var model: AppModel
    @Environment(\.dismiss) private var dismiss

    private var apps: [NSRunningApplication] {
        NSWorkspace.shared.runningApplications
            .filter { $0.activationPolicy == .regular && $0.bundleIdentifier != nil }
            .sorted { ($0.localizedName ?? "") < ($1.localizedName ?? "") }
    }

    var body: some View {
        SheetScaffold(title: "选择要添加专用按键方案的 App", subtitle: nil, onClose: nil) {
            List(apps, id: \.processIdentifier) { app in
                Button {
                    guard let bundle = app.bundleIdentifier else { return }
                    if model.config.profiles[bundle] == nil {
                        model.config.profiles[bundle] = [:]
                        model.saveConfig()
                    }
                    model.currentProfile = bundle
                    dismiss()
                } label: {
                    HStack {
                        if let icon = app.icon {
                            Image(nsImage: icon).resizable().frame(width: 20, height: 20)
                        }
                        Text(app.localizedName ?? app.bundleIdentifier ?? "?")
                        Spacer()
                        if model.config.profiles[app.bundleIdentifier ?? ""] != nil {
                            Text("已存在").font(.caption).foregroundStyle(.secondary)
                        }
                    }
                }
                .buttonStyle(.plain)
            }
            .frame(width: 360, height: 300)
        } footer: {
            Spacer()
            Button("取消") { dismiss() }.keyboardShortcut(.cancelAction)
        }
    }
}

// MARK: - 预设库 sheet（浏览 / 预览改动 / 冲突处理 / 套用）

@MainActor
struct PresetLibrarySheet: View {
    @EnvironmentObject var model: AppModel
    @Environment(\.dismiss) private var dismiss

    @State private var previewing: String?    // preset.id
    @State private var appliedMessage: String?

    var body: some View {
        SheetScaffold(title: "预设库", subtitle: nil, onClose: { dismiss() }) {
            if let msg = appliedMessage {
                Label(msg, systemImage: "checkmark.circle.fill")
                    .font(.caption).foregroundStyle(.green)
            }
            ScrollView {
                VStack(spacing: 10) {
                    ForEach(Presets.all, id: \.id) { preset in
                        presetCard(preset)
                    }
                }
            }
            .frame(width: 480, height: 420)
        }
    }

    @ViewBuilder
    private func presetCard(_ preset: Preset) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 8) {
                if let bundle = preset.bundleID {
                    SceneBrandLogoView(profileID: bundle, size: 24)
                }
                VStack(alignment: .leading, spacing: 2) {
                    Text(preset.displayName).font(.headline)
                    if let bundle = preset.bundleID {
                        Text("建议应用到：\(profileDisplayName(bundle))")
                            .font(.caption2).foregroundStyle(.secondary)
                    } else {
                        Text("功能模式 · 适用于所有 App").font(.caption2).foregroundStyle(.secondary)
                    }
                }
                Spacer()
                Button(previewing == preset.id ? "收起" : "预览") {
                    previewing = previewing == preset.id ? nil : preset.id
                }
                .controlSize(.small)
                Menu("应用") {
                    Button("仅填空位（推荐，保护已有绑定）") { apply(preset, onlyFillEmpty: true) }
                    Button("全部覆盖（预设优先）") { apply(preset, onlyFillEmpty: false) }
                }
                .controlSize(.small)
                .fixedSize()
            }
            Text(preset.note).font(.caption).foregroundStyle(.secondary)
            if previewing == preset.id {
                previewTable(preset)
            }
        }
        .padding(12)
        .background(Color(nsColor: .controlBackgroundColor))
        .clipShape(RoundedRectangle(cornerRadius: Radius.card))
        .overlay(RoundedRectangle(cornerRadius: Radius.card).stroke(Color(nsColor: .separatorColor), lineWidth: 1))
    }

    /// 改动清单表：键 / 当前绑定 / 预设将改成；冲突行标黄。
    @ViewBuilder
    private func previewTable(_ preset: Preset) -> some View {
        let target = preset.bundleID ?? "global"
        let existing = model.config.profiles[target] ?? [:]
        VStack(spacing: 4) {
            ForEach(preset.bindings.keys.sorted(), id: \.self) { keyName in
                let presetBinding = preset.bindings[keyName]!
                let curBinding = existing[keyName]
                let rows = diffRows(preset: presetBinding, current: curBinding)
                ForEach(rows, id: \.slot) { row in
                    HStack {
                        Text("\(RemoteKey(rawValue: keyName).map(KeyDisplay.name) ?? keyName) · \(row.slot)")
                            .font(.caption)
                            .frame(width: 150, alignment: .leading)
                        Text(row.current ?? "—")
                            .font(.caption).foregroundStyle(.secondary)
                            .frame(maxWidth: .infinity, alignment: .leading)
                        Image(systemName: "arrow.right").font(.caption2).foregroundStyle(.secondary)
                        Text(row.new)
                            .font(.caption)
                            .frame(maxWidth: .infinity, alignment: .leading)
                    }
                    .padding(.vertical, 2)
                    .padding(.horizontal, 6)
                    .background(row.conflict ? Color.yellow.opacity(0.15) : Color.clear)
                    .clipShape(RoundedRectangle(cornerRadius: Radius.small))
                }
            }
        }
        .padding(.top, 4)
    }

    private struct DiffRow { let slot: String; let current: String?; let new: String; let conflict: Bool }

    private func diffRows(preset: KeyBinding, current: KeyBinding?) -> [DiffRow] {
        var rows: [DiffRow] = []
        func add(_ slot: String, _ p: Action?, _ c: Action?) {
            guard let p else { return }
            rows.append(DiffRow(slot: slot,
                                current: c.map { ActionSummary.describe($0) },
                                new: ActionSummary.describe(p),
                                conflict: c != nil && c != p))
        }
        add("短按", preset.tap, current?.tap)
        add("长按", preset.hold, current?.hold)
        add("双击", preset.double, current?.double)
        for (dir, act) in preset.gesture ?? [:] {
            add("手势·\(dir)", act, current?.gesture?[dir])
        }
        for (layer, act) in (preset.layers ?? [:]).sorted(by: { $0.key < $1.key }) {
            add(modeDisplayName(Int(layer) ?? 0), act, current?.layers?[layer])
        }
        return rows
    }

    private func apply(_ preset: Preset, onlyFillEmpty: Bool) {
        model.applyPreset(preset, to: preset.bundleID, onlyFillEmpty: onlyFillEmpty)
        appliedMessage = "已套用「\(preset.displayName)」，可在 Profile 页撤销本次套用"
    }
}
