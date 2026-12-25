import SwiftUI

/// 零跳动单键检查器布局常量（DESIGN.md Zero-Jump Stability：固定 4 槽 + 固定 60px 说明槽）。
enum KeyInspectorLayout {
    static let primarySlots: [MappingSlot] = [.tap, .hold, .layer(2), .layer(1)]
    static let contextHintHeight: CGFloat = 60
    static let slotRowMinHeight: CGFloat = 52
}

/// 零跳动单键检查器：主映射页与非生效场景独立编辑弹窗共用，按 profile 与 selectedKey 参数化。
@MainActor
struct KeyInspectorView: View {
    let profile: String
    @Binding var selectedKey: RemoteKey
    @Binding var showsAdvanced: Bool
    var onOpenVoicePage: (() -> Void)? = nil

    @EnvironmentObject var model: AppModel
    @Environment(\.colorScheme) private var colorScheme

    private var ownBinding: KeyBinding {
        model.binding(for: selectedKey, in: profile)
    }

    private var guidance: BaseTapNote.InspectorGuidance {
        BaseTapNote.inspectorGuidance(key: selectedKey, profile: profile, ownTap: ownBinding.tap)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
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

    // MARK: - 固定 4 槽卡片（日常直按 / 长按动作 / TV 专属模式 / 按住 OK 组合）

    private var primarySlotsCard: some View {
        VStack(spacing: 0) {
            inspectorSlotRow(
                slot: .tap,
                title: "日常直按",
                subtitle: guidance.isProtected ? "基础态锁定原生输入（模式缺失时回退）" : "平时直接单击触发",
                isProtectedTap: guidance.isProtected
            ) { new in
                model.updateBinding(for: selectedKey, in: profile) { $0.tap = new }
            }
            RowDivider()
            inspectorSlotRow(
                slot: .hold,
                title: "长按动作",
                subtitle: "按住实体键 \(model.config.settings.holdMs)ms 触发",
                isProtectedTap: false
            ) { new in
                model.updateBinding(for: selectedKey, in: profile) { $0.hold = new }
            }
            RowDivider()
            inspectorSlotRow(
                slot: .layer(2),
                title: "TV 专属模式",
                subtitle: "单击 TV / 星号键进入当前 App 控制态",
                isProtectedTap: false
            ) { new in
                model.updateBinding(for: selectedKey, in: profile) { b in
                    var l = b.layers ?? [:]
                    if let new { l["2"] = new } else { l.removeValue(forKey: "2") }
                    b.layers = l.isEmpty ? nil : l
                }
            }
            RowDivider()
            if selectedKey == .ok {
                okComboTriggerRoleRow
            } else {
                inspectorSlotRow(
                    slot: .layer(1),
                    title: "按住 OK 组合",
                    subtitle: "按住 OK 键同时按下此键触发",
                    isProtectedTap: false
                ) { new in
                    model.updateBinding(for: selectedKey, in: profile) { b in
                        var l = b.layers ?? [:]
                        if let new { l["1"] = new } else { l.removeValue(forKey: "1") }
                        b.layers = l.isEmpty ? nil : l
                    }
                }
            }
        }
        .cardBackground(in: RoundedRectangle(cornerRadius: Radius.card, style: .continuous))
        .clipShape(RoundedRectangle(cornerRadius: Radius.card, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: Radius.card, style: .continuous)
                .stroke(Color(nsColor: .separatorColor).opacity(0.6), lineWidth: 1)
        )
    }

    /// 选中 OK 键时的第 4 槽占位行（保持相同行高零跳动）：说明 OK 本身是组合触发键，组合动作配在其他键上。
    private var okComboTriggerRoleRow: some View {
        HStack(spacing: 10) {
            VStack(alignment: .leading, spacing: 2) {
                Text("按住 OK 组合")
                    .font(.system(size: 13, weight: .medium))
                    .foregroundStyle(Palette.onSurface(colorScheme))
                    .noWrap()
                Text("OK 为组合触发键，请选择其他键配置组合动作")
                    .font(.system(size: 11))
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                    .truncationMode(.tail)
            }
            .frame(minWidth: 118, maxWidth: .infinity, alignment: .leading)

            Text("组合触发键")
                .font(.system(size: 11, weight: .medium))
                .foregroundStyle(Palette.unsetInk(colorScheme))
                .padding(.horizontal, 8)
                .padding(.vertical, 3)
                .background(Color.secondary.opacity(0.10), in: Capsule())
                .noWrap()
        }
        .padding(.horizontal, Spacing.rowH)
        .padding(.vertical, 8)
        .frame(minHeight: KeyInspectorLayout.slotRowMinHeight)
    }

    private func inspectorSlotRow(slot: MappingSlot,
                                  title: String,
                                  subtitle: String?,
                                  isProtectedTap: Bool,
                                  onChange: @escaping (Action?) -> Void) -> some View {
        let res = SlotResolver.resolve(config: model.config, profile: profile, key: selectedKey, slot: slot)
        let isUnset = res.source == .unset || res.action == nil || res.action == Action.none
        let isOverride = profile != "global" && res.source == .appOverride
        let amber = Palette.overrideAmber(colorScheme)

        return HStack(spacing: 10) {
            VStack(alignment: .leading, spacing: 2) {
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
                if let subtitle {
                    Text(subtitle)
                        .font(.system(size: 11))
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                        .truncationMode(.tail)
                }
            }
            .frame(minWidth: 118, maxWidth: .infinity, alignment: .leading)

            HStack(spacing: 6) {
                ShrinkToFitLayout {
                    ActionPicker(action: res.action, compact: true, onChange: onChange)
                }
                .foregroundStyle(isUnset ? Palette.unsetInk(colorScheme) : Palette.onSurface(colorScheme))

                if isOverride {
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
                }
            }
        }
        .padding(.horizontal, Spacing.rowH)
        .padding(.vertical, 8)
        .frame(minHeight: KeyInspectorLayout.slotRowMinHeight)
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

    // MARK: - 本场景语音策略卡（global 直达语音页，非 global 支持跟随全局或指定工具）

    private var voicePolicyCard: some View {
        let shape = RoundedRectangle(cornerRadius: Radius.card, style: .continuous)
        return HStack(spacing: 10) {
            VStack(alignment: .leading, spacing: 2) {
                Text(profile == "global" ? "全局语音输入工具" : "本场景语音策略")
                    .font(.system(size: 12.5, weight: .medium))
                    .foregroundStyle(Palette.onSurface(colorScheme))
                    .noWrap()
                Text(profile == "global"
                     ? "当前全局使用 \(model.activeVoiceToolDescriptor.name)"
                     : "在「\(profileDisplayName(profile))」内单独指定语音工具或沿用全局")
                    .font(.system(size: 11))
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                    .truncationMode(.tail)
            }
            .frame(maxWidth: .infinity, alignment: .leading)

            if profile == "global" {
                HStack(spacing: 6) {
                    VoiceBrandLogoView(toolID: model.activeVoiceToolID, size: 18)
                    KeycapSymbolsView(shortcut: model.voiceShortcut(for: "global"),
                                      probeSource: model.voiceProbe(for: model.activeVoiceToolID)?.sourcePath,
                                      compact: true)
                    if let onOpenVoicePage {
                        Button("前往语音页 ›", action: onOpenVoicePage)
                            .controlSize(.small)
                            .noWrap()
                    }
                }
            } else {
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
                .frame(maxWidth: 190)
            }
        }
        .padding(.horizontal, Spacing.rowH)
        .padding(.vertical, 10)
        .cardBackground(in: shape)
        .clipShape(shape)
        .overlay(shape.stroke(Color(nsColor: .separatorColor).opacity(0.6), lineWidth: 1))
    }

    // MARK: - 底部默认折叠：更多触发（双击 / 导航层 / OK 手势）

    private var advancedTriggersCard: some View {
        let shape = RoundedRectangle(cornerRadius: Radius.card, style: .continuous)
        return PrototypeDisclosure(isExpanded: $showsAdvanced) {
            VStack(spacing: 0) {
                Divider().padding(.vertical, 4)
                inspectorSlotRow(
                    slot: .double,
                    title: "双击动作",
                    subtitle: model.config.settings.doubleMs > 0
                        ? "\(model.config.settings.doubleMs)ms 窗口内连按两次"
                        : "已在通用页高级设置关闭双击窗口",
                    isProtectedTap: false
                ) { new in
                    model.updateBinding(for: selectedKey, in: profile) { $0.double = new }
                }
                RowDivider()
                inspectorSlotRow(
                    slot: .layer(3),
                    title: "App 导航模式",
                    subtitle: "功能层 3 激活时的按键动作",
                    isProtectedTap: false
                ) { new in
                    model.updateBinding(for: selectedKey, in: profile) { b in
                        var l = b.layers ?? [:]
                        if let new { l["3"] = new } else { l.removeValue(forKey: "3") }
                        b.layers = l.isEmpty ? nil : l
                    }
                }
            }
            .padding(.top, 2)
        } label: {
            Text("更多触发（双击 / 导航层）")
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
