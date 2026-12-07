import SwiftUI

@MainActor
struct GeneralPage: View {
    nonisolated static let micExtendRowTexts: [String] = [
        "ATVV 长语音自动保活 (MIC_EXTEND)",
        "每 10 秒向遥控器续期，避免 15–30 秒断麦；单次最长 5 分钟自动停麦",
    ]
    @EnvironmentObject var model: AppModel
    @EnvironmentObject var nav: SettingsNav
    var onShowOnboarding: () -> Void
    var onShowHealthCheck: () -> Void

    @State private var loginItemOn = false

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: Spacing.section) {
                PageHeader(title: "通用", subtitle: "调整触发阈值、开机行为与提示反馈。")
                PageStatusBanner(page: .general)

                SettingsGroup(title: "启动与显示") {
                    SettingsRow(icon: "power.circle", title: "登录时启动", subtitle: nil) {
                        Toggle("", isOn: $loginItemOn)
                            .toggleStyle(.switch).controlSize(.small).tint(.green)
                            .labelsHidden()
                            .onChange(of: loginItemOn) { _, new in
                                _ = model.loginItems.setEnabled(new)
                            }
                    }
                    RowDivider()
                    SettingsRow(icon: "menubar.rectangle", title: "显示菜单栏图标",
                                subtitle: "开启后每次启动都会恢复图标；无需单独系统授权") {
                        Toggle("", isOn: $model.showStatusItem)
                            .toggleStyle(.switch).controlSize(.small).tint(.green)
                            .labelsHidden()
                    }
                    RowDivider()
                    SettingsRow(icon: "circle.grid.2x1", title: "菜单栏精简模式",
                                subtitle: "仅显示图标，不显示模式角标文字") {
                        Toggle("", isOn: $model.statusItemCompact)
                            .toggleStyle(.switch).controlSize(.small).tint(.green)
                            .labelsHidden()
                            .disabled(!model.showStatusItem)
                    }
                    RowDivider()
                    SettingsRow(icon: "speaker.wave.2", title: "功能模式切换提示音", subtitle: "进入或退出第二功能时播放提示") {
                        Toggle("", isOn: $model.feedbackSound).toggleStyle(.switch).controlSize(.small).tint(.green).labelsHidden()
                    }
                    RowDivider()
                    SettingsRow(icon: "rectangle.bottomthird.inset.filled", title: "按键提示条",
                                subtitle: "模式或浮层激活时，屏幕底部实时显示每个键的当前作用") {
                        Toggle("", isOn: $model.showHintBar).toggleStyle(.switch).controlSize(.small).tint(.green).labelsHidden()
                    }
                    RowDivider()
                    SettingsRow(icon: "lock.shield", title: "独占按键（Seize）",
                                subtitle: "失败时自动降级为监听 + 事件抑制") {
                        Toggle("", isOn: $model.seizeDevice).toggleStyle(.switch).controlSize(.small).tint(.green).labelsHidden()
                    }
                    RowDivider()
                    SettingsRow(icon: "questionmark.circle", title: "退出确认",
                                subtitle: "退出前提示「已恢复真实键盘」") {
                        Toggle("", isOn: $model.exitConfirm).toggleStyle(.switch).controlSize(.small).tint(.green).labelsHidden()
                    }
                    RowDivider()
                    SettingsRow(icon: "delete.left", title: "长按删除：清空输入",
                                subtitle: "默认关闭；开启后长按删除会先全选再删除，短按始终是普通删除") {
                        Toggle("", isOn: Binding(
                            get: { model.config.settings.deleteAllOnHold == true },
                            set: { enabled in
                                model.config.settings.deleteAllOnHold = enabled ? true : nil
                                model.saveConfig()
                            }))
                            .toggleStyle(.switch).controlSize(.small).tint(.green)
                            .labelsHidden()
                    }
                    RowDivider()
                    SettingsRow(icon: "waveform.badge.mic",
                                title: Self.micExtendRowTexts[0],
                                subtitle: Self.micExtendRowTexts[1]) {
                        Toggle("", isOn: Binding(
                            get: { model.config.settings.micExtendKeepAlive ?? true },
                            set: { enabled in
                                model.config.settings.micExtendKeepAlive = enabled
                                model.saveConfig()
                            }))
                            .toggleStyle(.switch).controlSize(.small).tint(.green)
                            .labelsHidden()
                    }
                }

                SettingsGroup(title: "高级") {
                    PrototypeDisclosure(isExpanded: $nav.generalAdvancedExpanded) {
                        VStack(spacing: 8) {
                            HStack {
                                Text("长按阈值").font(.body)
                                Slider(value: Binding(
                                    get: { Double(model.config.settings.holdMs) },
                                    set: { model.config.settings.holdMs = Int($0) }),
                                       in: 150...800, step: 50,
                                       onEditingChanged: { editing in if !editing { model.saveConfig() } })
                                Text("\(model.config.settings.holdMs) ms")
                                    .font(.caption.monospacedDigit()).foregroundStyle(.secondary)
                                    .frame(width: 56, alignment: .trailing)
                                Text("默认 \(FeelDefaults.holdMs) ms")
                                    .font(.caption2).foregroundStyle(.tertiary).noWrap()
                                Button("恢复") {
                                    model.config.settings = FeelDefaults.restoredHold(model.config.settings)
                                    model.saveConfig()
                                }
                                .controlSize(.small)
                                .noWrap()
                                .disabled(model.config.settings.holdMs == FeelDefaults.holdMs)
                            }
                            Divider()
                            HStack {
                                Text("双击窗口").font(.body)
                                Slider(value: Binding(
                                    get: { Double(model.config.settings.doubleMs) },
                                    set: { model.config.settings.doubleMs = Int($0) }),
                                       in: 0...500, step: 50,
                                       onEditingChanged: { editing in if !editing { model.saveConfig() } })
                                Text(model.config.settings.doubleMs > 0 ? "\(model.config.settings.doubleMs) ms" : "关闭")
                                    .font(.caption.monospacedDigit()).foregroundStyle(.secondary)
                                    .frame(width: 56, alignment: .trailing)
                                Text("默认 \(FeelDefaults.doubleMs) ms")
                                    .font(.caption2).foregroundStyle(.tertiary).noWrap()
                                Button("恢复") {
                                    model.config.settings = FeelDefaults.restoredDouble(model.config.settings)
                                    model.saveConfig()
                                }
                                .controlSize(.small)
                                .noWrap()
                                .disabled(model.config.settings.doubleMs == FeelDefaults.doubleMs)
                            }
                            Text("默认 250 ms：只对配了双击动作的键生效（这类键短按需等窗口确认），未配双击的键短按始终零延迟；设为 0 完全关闭双击。")
                                .font(.footnote).foregroundStyle(.secondary)
                                .frame(maxWidth: .infinity, alignment: .leading)
                            Text("基础状态为文字输入：方向、确认、删除固定保持原生语义；App 快捷动作仅在第二功能、导航模式或明确组合手势中生效。")
                                .font(.footnote).foregroundStyle(.secondary)
                                .frame(maxWidth: .infinity, alignment: .leading)
                        }
                        .padding(.top, 8)
                    } label: {
                        Label("触发阈值", systemImage: "slider.horizontal.3")
                            .font(.body)
                    }
                    .padding(.horizontal, Spacing.rowH)
                    .padding(.vertical, Spacing.rowV)
                }

                SettingsGroup(title: "关于") {
                    SettingsRow(icon: "info.circle", title: "版本", subtitle: nil) {
                        Text("1.0.0 (M5)").font(.caption).foregroundStyle(.secondary)
                    }
                    RowDivider()
                    SettingsRow(icon: "sparkles", title: "重新运行首次启动引导", subtitle: nil) {
                        Button("打开") { onShowOnboarding() }.controlSize(.small)
                    }
                    RowDivider()
                    SettingsRow(icon: "stethoscope", title: "一键体检与修复", subtitle: nil) {
                        Button("打开") { onShowHealthCheck() }.controlSize(.small)
                    }
                    // 危险操作单独一段，与上方普通操作隔开
                    Divider()
                        .padding(.top, 8)
                    SettingsRow(icon: "escape", iconColor: .red, title: "退出 AgentController",
                                subtitle: "恢复按键中转后完全退出。点窗口关闭按钮只是转入后台") {
                        Button("退出", role: .destructive) { NSApp.terminate(nil) }.controlSize(.small)
                    }
                    RowDivider()
                    PrototypeDisclosure(isExpanded: $nav.generalUninstallExpanded) {
                        VStack(alignment: .leading, spacing: 6) {
                            Text("1. 先从菜单栏「退出 AgentController」——退出时会清空按键中转、恢复真实键盘。直接删 App 可能残留中转污染键盘。")
                            Text("2. 把 AgentController.app 拖到废纸篓。")
                            Text("3. 可选：删除配置目录 ~/Library/Application Support/AgentController/。")
                            HStack {
                                Button("复制清理命令") {
                                    let cmd = "rm -rf ~/Library/Application\\ Support/AgentController"
                                    NSPasteboard.general.clearContents()
                                    NSPasteboard.general.setString(cmd, forType: .string)
                                }
                                .controlSize(.small)
                            }
                        }
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .padding(.vertical, 6)
                    } label: {
                        Label {
                            Text("彻底卸载指引").foregroundStyle(.red)
                        } icon: {
                            Image(systemName: "trash").foregroundStyle(.red)
                        }
                        .font(.body)
                    }
                    .padding(.horizontal, Spacing.rowH)
                    .padding(.vertical, 6)
                }
            }
            .padding(.horizontal, Spacing.page)
            .padding(.vertical, 20)
            .frame(maxWidth: .infinity, alignment: .leading)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .onAppear { loginItemOn = model.loginItems.isEnabled }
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
        ctx.expect(holdMs == MappingConfig.Settings().holdMs && holdMs == 350
                   && doubleMs == MappingConfig.Settings().doubleMs && doubleMs == 250,
                   "FeelDefaults 默认阈值")
        var s = MappingConfig.Settings()
        s.holdMs = 500
        s.doubleMs = 100
        s.deleteAllOnHold = true
        let h = restoredHold(s)
        ctx.expect(h.holdMs == 350 && h.doubleMs == 100 && h.deleteAllOnHold == true, "FeelDefaults 恢复长按阈值")
        let d = restoredDouble(s)
        ctx.expect(d.doubleMs == 250 && d.holdMs == 500, "FeelDefaults 恢复双击阈值")
        var off = MappingConfig.Settings()
        off.doubleMs = 0
        ctx.expect(restoredDouble(off).doubleMs == 250, "FeelDefaults 关闭态恢复默认双击窗口")
    }
}
