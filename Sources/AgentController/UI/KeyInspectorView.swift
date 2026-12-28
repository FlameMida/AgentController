import SwiftUI

/// 零跳动单键检查器布局常量（DESIGN.md Zero-Jump Stability：固定 4 槽 + 固定 60px 说明槽）。
enum KeyInspectorLayout {
    static let primarySlots: [MappingSlot] = [.tap, .double, .hold, .layer(2)]
    static let contextHintHeight: CGFloat = 60
    static let slotRowMinHeight: CGFloat = 54
}

/// 零跳动单键检查器：主映射页与非生效场景独立编辑弹窗共用，按 profile 与 selectedKey 参数化。
@MainActor
struct KeyInspectorView: View {
    enum TrailingSlotAction: Equatable, Sendable {
        case none
        case restoreInherited
        case editGlobal
    }

    nonisolated static func trailingAction(profile: String, source: SlotSource, hasEditGlobal: Bool) -> TrailingSlotAction {
        guard profile != "global" else { return .none }
        switch source {
        case .appOverride: return .restoreInherited
        case .inherited:   return hasEditGlobal ? .editGlobal : .none
        case .unset:       return .none
        }
    }

    let profile: String
    @Binding var selectedKey: RemoteKey
    @Binding var showsAdvanced: Bool
    var onOpenVoicePage: (() -> Void)? = nil
    var onEditGlobal: (() -> Void)? = nil

    @EnvironmentObject var model: AppModel
    @Environment(\.colorScheme) private var colorScheme

    private var ownBinding: KeyBinding {
        model.binding(for: selectedKey, in: profile)
    }

    private var guidance: BaseTapNote.InspectorGuidance {
        BaseTapNote.inspectorGuidance(key: selectedKey, profile: profile, ownTap: ownBinding.tap)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            keyHeroHeader
            primarySlotsCard
            fixedContextHintCard
            voicePolicyCard
            advancedTriggersCard
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    // MARK: - 键头信息（零闪动切换）

    private var keyHeroHeader: some View {
        HStack(spacing: 11) {
            Text(KeyDisplay.badge(selectedKey))
                .font(.system(size: 12.5, weight: .bold))
                .foregroundStyle(.white)
                .frame(minWidth: 38, minHeight: 38)
                .padding(.horizontal, 6)
                .background(Palette.primary(colorScheme),
                            in: RoundedRectangle(cornerRadius: Radius.md, style: .continuous))
            VStack(alignment: .leading, spacing: 2) {
                Text(KeyDisplay.name(selectedKey))
                    .font(.system(size: 15.5, weight: .semibold))
                    .foregroundStyle(Palette.onSurface(colorScheme))
                    .lineLimit(1)
                Text("\(KeyDisplay.usage(selectedKey)) · \(model.displayRemoteModel.displayName)")
                    .font(.system(size: 11.5))
                    .foregroundStyle(Palette.onSurfaceMuted(colorScheme))
                    .lineLimit(1)
                    .truncationMode(.tail)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    // MARK: - 固定 4 槽卡片（日常直按 / 双击动作 / 长按动作 / APP控制）

    private var primarySlotsCard: some View {
        VStack(spacing: 0) {
            inspectorSlotRow(
                slot: .tap,
                title: "日常直按",
                subtitle: guidance.isProtected ? "基础态锁定原生输入，功能层未设时回退" : "平时直接单击触发",
                isProtectedTap: guidance.isProtected
            ) { new in
                model.setSlotAction(new, for: selectedKey, slot: .tap, in: profile)
            }
            RowDivider()
            inspectorSlotRow(
                slot: .double,
                title: "双击动作",
                subtitle: model.config.settings.doubleMs > 0
                    ? "\(model.config.settings.doubleMs)ms 内连按两次"
                    : "双击窗口已关闭（可在通用页开启）",
                isProtectedTap: false
            ) { new in
                model.setSlotAction(new, for: selectedKey, slot: .double, in: profile)
            }
            RowDivider()
            inspectorSlotRow(
                slot: .hold,
                title: "长按动作",
                subtitle: "按住 \(model.config.settings.holdMs)ms 触发",
                isProtectedTap: false
            ) { new in
                model.setSlotAction(new, for: selectedKey, slot: .hold, in: profile)
            }
            RowDivider()
            inspectorSlotRow(
                slot: .layer(2),
                title: "APP控制",
                subtitle: "按 TV / 星号键切入当前 APP控制",
                isProtectedTap: false
            ) { new in
                model.setSlotAction(new, for: selectedKey, slot: .layer(2), in: profile)
            }
        }
        .cardBackground(in: RoundedRectangle(cornerRadius: Radius.card, style: .continuous))
        .clipShape(RoundedRectangle(cornerRadius: Radius.card, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: Radius.card, style: .continuous)
                .stroke(Color(nsColor: .separatorColor).opacity(0.6), lineWidth: 1)
        )
    }

    /// 两层舒展行布局：首行左标题/来源徽标 + 右动作选择器，次行满宽展示简介，杜绝窄栏双侧截断。
    private func inspectorSlotRow(slot: MappingSlot,
                                  title: String,
                                  subtitle: String?,
                                  isProtectedTap: Bool,
                                  onChange: @escaping (Action?) -> Void) -> some View {
        let res = SlotResolver.resolve(config: model.config, profile: profile, key: selectedKey, slot: slot)
        let isUnset = res.source == .unset || res.action == nil || res.action == Action.none
        let isOverride = profile != "global" && res.source == .appOverride
        let amber = Palette.overrideAmber(colorScheme)

        return VStack(alignment: .leading, spacing: 4) {
            HStack(spacing: 8) {
                HStack(spacing: 5) {
                    Text(title)
                        .font(.system(size: 13, weight: .medium))
                        .foregroundStyle(Palette.onSurface(colorScheme))
                        .noWrap()
                    if isProtectedTap {
                        Text("原生保护")
                            .font(.system(size: 10, weight: .medium))
                            .foregroundStyle(Palette.onSurfaceMuted(colorScheme))
                            .padding(.horizontal, 5)
                            .padding(.vertical, 1)
                            .background(Color.secondary.opacity(0.14),
                                        in: RoundedRectangle(cornerRadius: 4, style: .continuous))
                            .noWrap()
                    } else if isOverride {
                        HStack(spacing: 3) {
                            Circle().fill(amber).frame(width: 6, height: 6)
                            Text("专属")
                                .font(.system(size: 10, weight: .semibold))
                                .foregroundStyle(amber)
                                .noWrap()
                        }
                        .padding(.horizontal, 5)
                        .padding(.vertical, 1)
                        .background(amber.opacity(0.13),
                                    in: RoundedRectangle(cornerRadius: 4, style: .continuous))
                    } else if profile != "global", res.source == .inherited {
                        Text("继承")
                            .font(.system(size: 10, weight: .medium))
                            .foregroundStyle(.secondary)
                            .padding(.horizontal, 5)
                            .padding(.vertical, 1)
                            .background(Color.secondary.opacity(0.10),
                                        in: RoundedRectangle(cornerRadius: 4, style: .continuous))
                            .noWrap()
                    }
                }
                .layoutPriority(1)

                Spacer(minLength: 6)

                HStack(spacing: 6) {
                    ShrinkToFitLayout {
                        ActionPicker(action: res.action, compact: true, onChange: onChange)
                    }
                    .foregroundStyle(isUnset ? Palette.unsetInk(colorScheme) : Palette.onSurface(colorScheme))
                    .padding(.horizontal, 7)
                    .padding(.vertical, 3)
                    .background(
                        Color.primary.opacity(colorScheme == .dark ? 0.07 : 0.045),
                        in: RoundedRectangle(cornerRadius: 6, style: .continuous)
                    )

                    switch Self.trailingAction(profile: profile, source: res.source, hasEditGlobal: onEditGlobal != nil) {
                    case .restoreInherited:
                        Button {
                            model.restoreInherited(selectedKey, slot: slot, in: profile)
                        } label: {
                            Image(systemName: "arrow.counterclockwise")
                                .font(.system(size: 11, weight: .medium))
                                .foregroundStyle(.secondary)
                                .frame(width: 22, height: 22)
                                .background(Color.secondary.opacity(0.10),
                                            in: RoundedRectangle(cornerRadius: 5, style: .continuous))
                        }
                        .buttonStyle(.plain)
                        .help("恢复继承全局默认")
                        .accessibilityLabel("恢复继承全局默认")
                    case .editGlobal:
                        if let onEditGlobal {
                            Button(action: onEditGlobal) {
                                Image(systemName: "globe")
                                    .font(.system(size: 11, weight: .medium))
                                    .foregroundStyle(.secondary)
                                    .frame(width: 22, height: 22)
                                    .background(Color.secondary.opacity(0.10),
                                                in: RoundedRectangle(cornerRadius: 5, style: .continuous))
                            }
                            .buttonStyle(.plain)
                            .help("编辑全局默认")
                            .accessibilityLabel("编辑全局默认")
                        }
                    case .none:
                        EmptyView()
                    }
                }
            }

            if let subtitle {
                Text(subtitle)
                    .font(.system(size: 11))
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .padding(.horizontal, Spacing.rowH)
        .padding(.vertical, 9)
        .frame(maxWidth: .infinity, minHeight: KeyInspectorLayout.slotRowMinHeight, alignment: .leading)
    }

    // MARK: - 固定 60px 上下文说明槽（切键 0.0px 垂直位移）

    private var fixedContextHintCard: some View {
        let g = guidance
        let tint = g.isProtected ? Palette.overrideAmber(colorScheme) : Palette.onSurfaceMuted(colorScheme)
        let shape = RoundedRectangle(cornerRadius: Radius.md, style: .continuous)
        return HStack(alignment: .center, spacing: 9) {
            Image(systemName: g.isProtected ? "shield.lefthalf.filled" : "info.circle")
                .font(.system(size: 14, weight: .medium))
                .foregroundStyle(tint)
                .frame(width: 18)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 2) {
                Text(g.title)
                    .font(.system(size: 11.5, weight: .semibold))
                    .foregroundStyle(Palette.onSurface(colorScheme))
                    .lineLimit(1)
                Text(g.detail)
                    .font(.system(size: 11))
                    .foregroundStyle(Palette.onSurfaceMuted(colorScheme))
                    .lineLimit(2)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .padding(.horizontal, 12)
        .frame(height: KeyInspectorLayout.contextHintHeight, alignment: .leading)
        .background(
            g.isProtected
                ? Palette.overrideAmber(colorScheme).opacity(colorScheme == .dark ? 0.12 : 0.07)
                : Color.primary.opacity(colorScheme == .dark ? 0.05 : 0.035),
            in: shape
        )
        .overlay(
            shape.stroke(
                g.isProtected
                    ? Palette.overrideAmber(colorScheme).opacity(0.32)
                    : Color(nsColor: .separatorColor).opacity(0.55),
                lineWidth: 1
            )
        )
    }

    // MARK: - 本场景语音策略卡（两行舒展布局，杜绝场景名与语音工具下拉框互相挤压截断）

    private var voicePolicyCard: some View {
        let shape = RoundedRectangle(cornerRadius: Radius.card, style: .continuous)
        return VStack(alignment: .leading, spacing: 8) {
            if profile == "global" {
                HStack(spacing: 8) {
                    Text("全局语音输入工具")
                        .font(.system(size: 12.5, weight: .medium))
                        .foregroundStyle(Palette.onSurface(colorScheme))
                        .noWrap()
                    Spacer(minLength: 6)
                    if let onOpenVoicePage {
                        Button("前往语音页 ›", action: onOpenVoicePage)
                            .controlSize(.small)
                            .noWrap()
                    }
                }
                HStack(spacing: 7) {
                    VoiceBrandLogoView(toolID: model.activeVoiceToolID, size: 18)
                    Text(model.activeVoiceToolDescriptor.name)
                        .font(.system(size: 12, weight: .medium))
                        .foregroundStyle(Palette.onSurface(colorScheme))
                        .lineLimit(1)
                    Spacer(minLength: 6)
                    KeycapSymbolsView(shortcut: model.voiceShortcut(for: "global"),
                                      probeSource: model.voiceProbe(for: model.activeVoiceToolID)?.sourcePath,
                                      compact: true)
                }
            } else {
                VStack(alignment: .leading, spacing: 2) {
                    Text("本场景语音策略")
                        .font(.system(size: 12.5, weight: .medium))
                        .foregroundStyle(Palette.onSurface(colorScheme))
                        .noWrap()
                    Text("作用于「\(profileDisplayName(profile))」，默认跟随全局")
                        .font(.system(size: 11))
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }

                let selectionBinding = Binding<String>(
                    get: {
                        guard model.config.voiceProfiles?[profile] != nil else { return "follow_global" }
                        return model.voiceToolID(for: profile).rawValue
                    },
                    set: { value in
                        if value == "follow_global" {
                            model.resetVoiceRuleToGlobal(for: profile)
                        } else if let toolID = VoiceToolID(rawValue: value),
                                  model.isVoiceToolInstalled(toolID) {
                            model.selectVoiceTool(toolID, for: profile)
                        }
                    }
                )
                Picker("本场景语音策略", selection: selectionBinding) {
                    Text("跟随全局（\(model.activeVoiceToolDescriptor.name)）").tag("follow_global")
                    Divider()
                    ForEach(VoiceToolID.allCases) { tool in
                        let desc = VoiceToolRegistry.descriptor(for: tool)
                        let installed = model.isVoiceToolInstalled(tool)
                        Text(installed ? desc.name : "\(desc.name)（未安装）").tag(tool.rawValue)
                    }
                }
                .labelsHidden()
                .pickerStyle(.menu)
                .controlSize(.small)
                .frame(maxWidth: .infinity, alignment: .leading)
            }
        }
        .padding(.horizontal, Spacing.rowH)
        .padding(.vertical, 10)
        .frame(maxWidth: .infinity, alignment: .leading)
        .cardBackground(in: shape)
        .clipShape(shape)
        .overlay(shape.stroke(Color(nsColor: .separatorColor).opacity(0.6), lineWidth: 1))
    }

    // MARK: - 底部默认折叠：更多触发（App 导航层）

    private var advancedTriggersCard: some View {
        let shape = RoundedRectangle(cornerRadius: Radius.card, style: .continuous)
        return PrototypeDisclosure(isExpanded: $showsAdvanced) {
            VStack(spacing: 0) {
                Divider().padding(.vertical, 4)
                inspectorSlotRow(
                    slot: .layer(3),
                    title: "App 导航模式",
                    subtitle: "功能层 3 激活时触发",
                    isProtectedTap: false
                ) { new in
                    model.setSlotAction(new, for: selectedKey, slot: .layer(3), in: profile)
                }
            }
            .padding(.top, 2)
        } label: {
            Text("更多触发（App 导航层）")
                .font(.system(size: 12.5, weight: .medium))
                .foregroundStyle(.secondary)
        }
        .padding(.horizontal, Spacing.rowH)
        .padding(.vertical, 10)
        .cardBackground(in: shape)
        .clipShape(shape)
        .overlay(shape.stroke(Color(nsColor: .separatorColor).opacity(0.6), lineWidth: 1))
    }
}
