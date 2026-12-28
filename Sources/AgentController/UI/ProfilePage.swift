import SwiftUI
import AppKit
import UniformTypeIdentifiers

/// 场景配置页点击编辑后的双路由策略：当前生效/全局默认跳转主映射页，其余非生效场景在独立弹窗中编辑。
enum ProfileEditRoute: Equatable, Sendable {
    case jumpToActiveMapping
    case jumpToGlobalMapping
    case openStandaloneModal(String)
}

@MainActor
struct ProfilePage: View {
    nonisolated static func editRoute(for profileID: String, activeSceneID: String) -> ProfileEditRoute {
        if profileID == activeSceneID {
            return .jumpToActiveMapping
        }
        if profileID == "global" {
            return .jumpToGlobalMapping
        }
        return .openStandaloneModal(profileID)
    }

    @EnvironmentObject var model: AppModel
    @EnvironmentObject var nav: SettingsNav
    @Binding var selection: SidebarItem
    @State private var showAddApp = false
    @State private var showPresets = false
    @State private var detailProfile: ProfileSheetID?
    @State private var hoveredProfile: String?

    private var filteredProfiles: [String] {
        ProfileSceneFilter.filteredProfileIDs(in: model.config.profiles, tab: nav.profileFilter)
    }

    private var groupTitle: String {
        switch nav.profileFilter {
        case .all:   return "场景列表"
        case .agent: return "主流 AI Agent（\(filteredProfiles.count)）"
        case .music: return "音乐播放器（\(filteredProfiles.count)）"
        case .work:  return "日常效率与自定义应用（\(filteredProfiles.count)）"
        }
    }

    private var modalSheetSelection: Binding<ProfileSheetID?> {
        Binding(
            get: { nav.editingProfileModalID.map(ProfileSheetID.init(id:)) },
            set: { nav.editingProfileModalID = $0?.id }
        )
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: Spacing.section) {
                PageHeader(title: "场景配置",
                           subtitle: "按前台应用与终端 CLI 进程自动切换映射。当前生效与全局默认跳转主映射页，其余场景以独立弹窗编辑且不打断当前实时场景。")
                PageStatusBanner(page: .profile)

                Picker("场景分类", selection: $nav.profileFilter) {
                    ForEach(ProfileFilterTab.allCases) { tab in
                        Text("\(tab.title) (\(ProfileSceneFilter.count(in: model.config.profiles, tab: tab)))")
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
                        .onTapGesture { openEditRoute(for: "global") }
                        .contextMenu {
                            Button("速查全表") { detailProfile = ProfileSheetID(id: "global") }
                        }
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
        .sheet(isPresented: $showAddApp) {
            AddRunningAppSheet { bundleID in
                openEditRoute(for: bundleID)
            }
        }
        .sheet(isPresented: $showPresets) { PresetLibrarySheet() }
        .sheet(item: modalSheetSelection) { selected in
            StandaloneProfileEditorSheet(profileID: selected.id)
        }
        .sheet(item: $detailProfile) { selected in
            MappingDetailView(config: model.config,
                              profile: selected.id,
                              model: model.displayRemoteModel,
                              onEdit: {
                                  let target = selected.id
                                  detailProfile = nil
                                  DispatchQueue.main.async {
                                      openEditRoute(for: target)
                                  }
                              })
                .frame(width: 900, height: 610)
        }
    }

    private func openEditRoute(for profileID: String) {
        switch Self.editRoute(for: profileID, activeSceneID: model.activeSceneID) {
        case .jumpToActiveMapping:
            model.mappingViewScope = .activeScene
            selection = .mapping
        case .jumpToGlobalMapping:
            model.mappingViewScope = .global
            selection = .mapping
        case .openStandaloneModal(let targetID):
            nav.editingProfileModalID = targetID
        }
    }

    /// 全局行与场景行共用：品牌图标 + 名称/徽标/匹配说明 + 实时生效标签 + 双路由按钮 + hover 删除 + chevron。
    private func sceneRow<Icon: View>(id: String,
                                      title: String,
                                      subtitle: String,
                                      badge: String?,
                                      hooksSupported: Bool,
                                      @ViewBuilder icon: () -> Icon) -> some View {
        let route = Self.editRoute(for: id, activeSceneID: model.activeSceneID)
        return HStack(spacing: Spacing.intra) {
            icon()
            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: 6) {
                    Text(title).font(.body.weight(.medium)).lineLimit(1)
                    if id == model.activeSceneID {
                        RowTag(kind: .front)
                    }
                    if let badge, !badge.isEmpty {
                        SceneMetaBadge(text: badge)
                    }
                    if hooksSupported {
                        SceneMetaBadge(text: "Hooks")
                    }
                }
                Text(subtitle)
                    .font(.caption).foregroundStyle(.secondary)
                    .lineLimit(1)
                    .truncationMode(.tail)
            }
            Spacer(minLength: 8)

            switch route {
            case .jumpToActiveMapping:
                Button("跳主映射页编辑") { openEditRoute(for: id) }
                    .buttonStyle(.borderedProminent)
                    .controlSize(.small)
                    .noWrap()
            case .jumpToGlobalMapping:
                Button("跳主映射页编辑") { openEditRoute(for: id) }
                    .glassButton()
                    .controlSize(.small)
                    .noWrap()
            case .openStandaloneModal:
                Button("弹窗编辑…") { openEditRoute(for: id) }
                    .glassButton()
                    .controlSize(.small)
                    .noWrap()
            }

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
        let overrideCount = SlotResolver.overrideKeyCount(config: model.config, profile: profileID)
        let desc = SceneCatalog.descriptor(for: profileID)
        let overrideText = overrideCount == 0 ? "全部继承全局" : "已覆盖 \(overrideCount) 个键 · 其余继承全局"
        let subtitle = desc.map { "\($0.matchSummary) · \(overrideText)" } ?? overrideText
        sceneRow(id: profileID,
                 title: profileDisplayName(profileID),
                 subtitle: subtitle,
                 badge: desc?.badge,
                 hooksSupported: desc?.hooksSupported ?? false) {
            SceneBrandLogoView(profileID: profileID, size: 28)
        }
        .onTapGesture { openEditRoute(for: profileID) }
        .onHover { hovering in
            withAnimation(Motion.select) { hoveredProfile = hovering ? profileID : nil }
        }
        .contextMenu {
            Button("速查全表") { detailProfile = ProfileSheetID(id: profileID) }
            Button("删除该场景专用方案", role: .destructive) { removeProfile(profileID) }
        }
    }

    private func removeProfile(_ bundle: String) {
        model.config.profiles.removeValue(forKey: bundle)
        if nav.editingProfileModalID == bundle {
            nav.editingProfileModalID = nil
        }
        if model.currentProfile == bundle {
            model.mappingViewScope = .activeScene
        }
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
            model.mappingViewScope = .activeScene
            model.saveConfig()
        } catch {
            showError(title: "无法导入配置", message: error.localizedDescription)
        }
    }

    private func exportJSON() {
        let panel = NSSavePanel()
        panel.allowedContentTypes = [.json]
        panel.nameFieldStringValue = "AgentController-config.json"
        panel.message = "导出当前全部映射与场景配置"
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

private struct ProfileSheetID: Identifiable {
    let id: String
}

// MARK: - 非生效场景独立编辑弹窗（970×642，维护本地 selectedKey/layer/viewMode，零污染主映射页）

@MainActor
struct StandaloneProfileEditorSheet: View {
    nonisolated static let idealSize = CGSize(width: 970, height: 642)

    /// 独立编辑弹窗的局部目标派生快照（保证标题/Logo/舞台/键矩阵/检查器/重置按钮统一绑定 activeEditingProfileID 且零污染主视图）。
    struct EditorScopeState: Equatable, Sendable {
        let originalProfileID: String
        var editingGlobal: Bool = false
        var selectedKey: RemoteKey = .ok

        var activeEditingProfileID: String {
            editingGlobal ? "global" : originalProfileID
        }

        var allowsEditGlobalShortcut: Bool {
            !editingGlobal && originalProfileID != "global"
        }

        var titleText: String {
            "编辑场景映射 · \(profileDisplayName(activeEditingProfileID))"
        }

        var subtitleText: String {
            if activeEditingProfileID == "global" {
                return "全局默认基线 · 适用于所有未单独配置专属映射的应用"
            }
            return SceneCatalog.descriptor(for: activeEditingProfileID)?.matchSummary
                ?? "Bundle ID: \(activeEditingProfileID)"
        }

        var returnButtonTitle: String {
            "返回「\(profileDisplayName(originalProfileID))」"
        }

        var canResetToPreset: Bool {
            StandaloneProfileEditorSheet.canResetToPreset(profileID: activeEditingProfileID)
        }

        mutating func switchToGlobal() {
            editingGlobal = true
        }

        mutating func returnToOriginalScene() {
            editingGlobal = false
        }
    }

    nonisolated static func canResetToPreset(profileID: String) -> Bool {
        AppModel.hasBuiltInPreset(for: profileID)
    }

    let profileID: String

    @EnvironmentObject var model: AppModel
    @EnvironmentObject var nav: SettingsNav
    @Environment(\.dismiss) private var dismiss
    @Environment(\.colorScheme) private var colorScheme

    @State private var selectedKey: RemoteKey = .ok
    @State private var editingGlobal = false
    @State private var layer: AnnotationLayer = .base
    @State private var viewMode: RemoteViewMode = .threeD
    @State private var showsAdvanced = false
    @State private var resetMessage: String?

    private var editorScope: EditorScopeState {
        EditorScopeState(originalProfileID: profileID, editingGlobal: editingGlobal, selectedKey: selectedKey)
    }

    private var activeEditingProfileID: String {
        editorScope.activeEditingProfileID
    }

    private var activeSceneLabel: String {
        profileDisplayName(model.activeSceneID)
    }

    var body: some View {
        SheetScaffold(
            title: editorScope.titleText,
            subtitle: editorScope.subtitleText,
            onClose: { closeModal() },
            closeHelp: "关闭独立编辑弹窗 (Esc)"
        ) {
            SceneBrandLogoView(profileID: activeEditingProfileID, size: 30)
        } headerBadge: {
            if editingGlobal {
                HStack(spacing: 6) {
                    Text("弹窗内编辑全局默认")
                        .font(.system(size: 10.5, weight: .medium))
                        .foregroundStyle(.secondary)
                        .padding(.horizontal, 7)
                        .padding(.vertical, 2.5)
                        .background(Color.secondary.opacity(0.12), in: Capsule())
                        .lineLimit(1)
                    Button(editorScope.returnButtonTitle) {
                        editingGlobal = false
                        resetMessage = nil
                    }
                    .controlSize(.small)
                    .noWrap()
                }
            } else {
                Text("独立弹窗编辑（不影响主映射页「\(activeSceneLabel)」）")
                    .font(.system(size: 10.5, weight: .medium))
                    .foregroundStyle(.secondary)
                    .padding(.horizontal, 7)
                    .padding(.vertical, 2.5)
                    .background(Color.secondary.opacity(0.12), in: Capsule())
                    .lineLimit(1)
            }
        } content: {
            GeometryReader { geo in
                let isCompact = geo.size.width < 760
                ScrollView {
                    if isCompact {
                        VStack(alignment: .leading, spacing: 14) {
                            narrowModalShowcase
                            KeyInspectorView(
                                profile: activeEditingProfileID,
                                selectedKey: $selectedKey,
                                showsAdvanced: $showsAdvanced,
                                onOpenVoicePage: nil,
                                onEditGlobal: editorScope.allowsEditGlobalShortcut ? {
                                    editingGlobal = true
                                    resetMessage = nil
                                } : nil
                            )
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)
                    } else {
                        let stageCardWidth = max(400, min(472, geo.size.width - 16 - 350))
                        let stageScale = max(0.76, min(0.95, (stageCardWidth - 20) / RemoteStageView.wideStageWidth))
                        HStack(alignment: .top, spacing: 16) {
                            RemoteStageView(
                                layer: $layer,
                                viewMode: $viewMode,
                                showsAnnotations: true,
                                scale: stageScale,
                                profile: activeEditingProfileID,
                                selectedKeyBinding: $selectedKey,
                                onOpenFullscreen3D: nil
                            )
                            .padding(.horizontal, 10)
                            .padding(.top, 10)
                            .padding(.bottom, 8)
                            .frame(width: stageCardWidth)
                            .cardBackground(in: RoundedRectangle(cornerRadius: Radius.card, style: .continuous))
                            .overlay(
                                RoundedRectangle(cornerRadius: Radius.card, style: .continuous)
                                    .stroke(Color(nsColor: .separatorColor).opacity(0.6), lineWidth: 1)
                            )

                            KeyInspectorView(
                                profile: activeEditingProfileID,
                                selectedKey: $selectedKey,
                                showsAdvanced: $showsAdvanced,
                                onOpenVoicePage: nil,
                                onEditGlobal: editorScope.allowsEditGlobalShortcut ? {
                                    editingGlobal = true
                                    resetMessage = nil
                                } : nil
                            )
                            .frame(minWidth: 0, maxWidth: .infinity, alignment: .topLeading)
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)
                    }
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        } footer: {
            if let resetMessage {
                Label(resetMessage, systemImage: "checkmark.circle.fill")
                    .font(.caption)
                    .foregroundStyle(Palette.success(colorScheme))
            } else {
                Text(editingGlobal
                     ? "改动即时写入全局默认基线；点击右上角可返回「\(profileDisplayName(profileID))」。"
                     : "改动即时写入配置；未覆盖槽位自动继承「全局默认」。")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }
            Spacer(minLength: 8)
            if editorScope.canResetToPreset {
                Button("重置为预设") {
                    if model.resetProfileToPreset(activeEditingProfileID) {
                        resetMessage = "已恢复「\(profileDisplayName(activeEditingProfileID))」官方推荐预设"
                    }
                }
                .controlSize(.small)
                .noWrap()
            }
            Button("完成") { closeModal() }
                .buttonStyle(.borderedProminent)
                .keyboardShortcut(.defaultAction)
                .controlSize(.small)
                .noWrap()
        }
        .frame(width: nav.narrowWindow ? 740 : Self.idealSize.width,
               height: Self.idealSize.height)
    }

    private var narrowModalShowcase: some View {
        let shape = RoundedRectangle(cornerRadius: Radius.card, style: .continuous)
        return VStack(alignment: .leading, spacing: 10) {
            RemoteStageToolbar(
                remoteModel: model.displayRemoteModel,
                layer: $layer,
                viewMode: $viewMode,
                compactFullscreenLabel: true,
                onOpenFullscreen3D: nil
            )
            HStack(alignment: .top, spacing: 12) {
                RemoteStageView(
                    layer: $layer,
                    viewMode: $viewMode,
                    showsAnnotations: false,
                    scale: 1.0,
                    profile: activeEditingProfileID,
                    selectedKeyBinding: $selectedKey,
                    compactPedestal: true,
                    onOpenFullscreen3D: nil
                )
                NarrowRemoteKeyMatrix(
                    remoteModel: model.displayRemoteModel,
                    config: model.config,
                    profile: activeEditingProfileID,
                    layer: layer,
                    selectedKey: $selectedKey
                )
                .frame(maxWidth: .infinity, alignment: .topLeading)
            }
        }
        .padding(12)
        .cardBackground(in: shape)
        .overlay(shape.stroke(Color(nsColor: .separatorColor).opacity(0.6), lineWidth: 1))
    }

    private func closeModal() {
        nav.editingProfileModalID = nil
        dismiss()
    }
}

/// 场景行实时状态标签：「当前生效」绿色实心点胶囊。
private struct RowTag: View {
    enum Kind { case front }
    let kind: Kind

    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        switch kind {
        case .front:
            HStack(spacing: 4) {
                Circle().fill(Palette.success(colorScheme)).frame(width: 6, height: 6)
                Text("当前生效")
                    .font(.system(size: 10, weight: .semibold))
                    .foregroundStyle(Palette.success(colorScheme))
                    .noWrap()
            }
            .padding(.horizontal, 6)
            .padding(.vertical, 1.5)
            .background(Palette.success(colorScheme).opacity(0.13), in: Capsule())
        }
    }
}

/// 场景类型与 Hooks 轻量胶囊标签（严守统一配色原则：静态标签一律中性灰底，系统蓝仅留给选中项与主按钮）。
private struct SceneMetaBadge: View {
    let text: String

    var body: some View {
        Text(text)
            .font(.system(size: 10, weight: .medium))
            .foregroundStyle(Color.secondary)
            .noWrap()
            .padding(.horizontal, 5)
            .padding(.vertical, 1)
            .background(
                Color.secondary.opacity(0.12),
                in: RoundedRectangle(cornerRadius: 4)
            )
    }
}

// MARK: - 从运行中的 App 添加（绝不覆盖主映射页当前生效场景）

@MainActor
struct AddRunningAppSheet: View {
    @EnvironmentObject var model: AppModel
    @Environment(\.dismiss) private var dismiss
    var onAdded: ((String) -> Void)? = nil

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
                    dismiss()
                    if let onAdded {
                        DispatchQueue.main.async { onAdded(bundle) }
                    }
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
        .cardBackground(in: RoundedRectangle(cornerRadius: Radius.card))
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
        for (layer, act) in (preset.layers ?? [:]).sorted(by: { $0.key < $1.key }) {
            add(modeDisplayName(Int(layer) ?? 0), act, current?.layers?[layer])
        }
        return rows
    }

    private func apply(_ preset: Preset, onlyFillEmpty: Bool) {
        model.applyPreset(preset, to: preset.bundleID, onlyFillEmpty: onlyFillEmpty)
        appliedMessage = "已套用「\(preset.displayName)」，可在场景配置页撤销本次套用"
    }
}
