import SwiftUI

/// 遥控器舞台视图模式。
enum RemoteViewMode: String, Equatable, CaseIterable, Sendable {
    case threeD
    case flat2D
    case sideKeys

    var title: String {
        switch self {
        case .threeD:   return "3D"
        case .flat2D:   return "静态平面"
        case .sideKeys: return "侧键"
        }
    }

    var systemImage: String {
        switch self {
        case .threeD:   return "cube"
        case .flat2D:   return "square.on.square"
        case .sideKeys: return "sidebar.right"
        }
    }
}

/// 映射页可复用遥控器舞台：3 项直白层标签 + 3D / 静态平面 / G9N9N 侧键切换 + 全屏预览入口。
@MainActor
struct RemoteStageView: View {
    @EnvironmentObject var model: AppModel
    @Binding var layer: AnnotationLayer
    @Binding var viewMode: RemoteViewMode
    let showsAnnotations: Bool
    let scale: CGFloat
    var onOpenFullscreen3D: (() -> Void)? = nil

    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var presetTrigger = 0

    /// .generic 未知第三方遥控器自动回退至通用矢量示意图。
    nonisolated static func usesVectorFallback(for model: RemoteModel) -> Bool {
        model == .generic
    }

    /// 按遥控器型号返回允许的视图模式（仅 G9N9N 暴露侧键视角，.generic 仅静态矢量）。
    nonisolated static func availableViewModes(for model: RemoteModel) -> [RemoteViewMode] {
        switch model {
        case .g9n9n:
            return [.threeD, .flat2D, .sideKeys]
        case .rc003, .rc001, .gy3le:
            return [.threeD, .flat2D]
        case .generic:
            return [.flat2D]
        }
    }

    /// 构造 3D 共面标注数据项（供内嵌舞台与全屏 3D 预览共用同一事实源）。
    nonisolated static func buildCalloutItems(
        model: RemoteModel,
        config: MappingConfig,
        profile: String,
        layer: AnnotationLayer
    ) -> [CoplanarCalloutItem] {
        let isNonGlobal = profile != "global"
        return model.supportedKeys.map { key in
            let res = SlotResolver.resolve(config: config, profile: profile, key: key, slot: layer.slot)
            let isUnset = res.source == .unset || res.action == nil || res.action == Action.none
            let valueText = isUnset ? "未设置" : ActionSummary.describe(res.action)
            return CoplanarCalloutItem(
                key: key,
                side: CoplanarAnnotationLayout.defaultSide(for: key, model: model),
                name: KeyDisplay.name(key),
                value: valueText,
                isUnset: isUnset,
                isOverride: isNonGlobal && res.source == .appOverride
            )
        }
    }

    private var activeModel: RemoteModel { model.displayRemoteModel }

    private var effectiveMode: RemoteViewMode {
        let allowed = Self.availableViewModes(for: activeModel)
        if allowed.contains(viewMode) { return viewMode }
        return allowed.first ?? .flat2D
    }

    private var calloutItems: [CoplanarCalloutItem] {
        Self.buildCalloutItems(model: activeModel,
                               config: model.config,
                               profile: model.currentProfile,
                               layer: layer)
    }

    var body: some View {
        VStack(alignment: showsAnnotations ? .leading : .center, spacing: 8) {
            toolbar
            stageBody
                .focusable()
                .focusEffectDisabled()
                .onMoveCommand { dir in
                    let next = RemoteAnnotationLayout.next(
                        after: model.selectedKey,
                        direction: dir,
                        in: activeModel.supportedKeys
                    )
                    if reduceMotion { model.selectedKey = next }
                    else { withAnimation(Motion.select) { model.selectedKey = next } }
                }
            footerHint
        }
        .onChange(of: activeModel) { _, nextModel in
            let allowed = Self.availableViewModes(for: nextModel)
            if !allowed.contains(viewMode) {
                viewMode = allowed.first ?? .flat2D
            }
            if !nextModel.supportedKeys.contains(model.selectedKey) {
                model.selectedKey = .ok
            }
        }
    }

    // MARK: - 顶栏（3 项直白层标签 + 视图切换 + 全屏入口，零弹跳平滑切换）

    @ViewBuilder
    private var toolbar: some View {
        if showsAnnotations {
            ViewThatFits(in: .horizontal) {
                HStack(spacing: 8) {
                    layerTabBar(compact: false)
                    Spacer(minLength: 4)
                    viewModeBar
                }
                VStack(alignment: .leading, spacing: 6) {
                    layerTabBar(compact: false)
                    if activeModel != .generic {
                        viewModeBar
                    }
                }
            }
        } else {
            VStack(spacing: 6) {
                layerTabBar(compact: true)
                if activeModel != .generic {
                    viewModeBar
                }
            }
        }
    }

    private func layerTabBar(compact: Bool) -> some View {
        HStack(spacing: 2) {
            ForEach(AnnotationLayer.stageCases, id: \.self) { item in
                let isSelected = layer == item
                Button {
                    layer = item
                } label: {
                    Text(item.stageTitle)
                        .font(.system(size: compact ? 10.5 : 11.5, weight: isSelected ? .semibold : .regular))
                        .foregroundStyle(isSelected ? .primary : .secondary)
                        .padding(.horizontal, compact ? 5.5 : 8)
                        .padding(.vertical, 4)
                        .background(
                            RoundedRectangle(cornerRadius: 6, style: .continuous)
                                .fill(isSelected ? Color(nsColor: .controlBackgroundColor) : Color.clear)
                        )
                        .noWrap()
                }
                .buttonStyle(.plain)
            }
        }
        .padding(2)
        .background(
            RoundedRectangle(cornerRadius: 8, style: .continuous)
                .fill(Color.primary.opacity(colorScheme == .dark ? 0.09 : 0.055))
        )
        .animation(.easeOut(duration: 0.14), value: layer)
    }

    @ViewBuilder
    private var viewModeBar: some View {
        let modes = Self.availableViewModes(for: activeModel)
        if activeModel != .generic {
            HStack(spacing: 4) {
                HStack(spacing: 2) {
                    ForEach(modes, id: \.self) { m in
                        let isSelected = effectiveMode == m
                        Button {
                            viewMode = m
                            if m == .threeD || m == .sideKeys {
                                presetTrigger += 1
                            }
                        } label: {
                            HStack(spacing: 3) {
                                Image(systemName: m.systemImage)
                                    .font(.system(size: 10, weight: .medium))
                                Text(m.title)
                                    .font(.system(size: 11, weight: isSelected ? .semibold : .regular))
                                    .noWrap()
                            }
                            .foregroundStyle(isSelected ? .primary : .secondary)
                            .padding(.horizontal, 7)
                            .padding(.vertical, 4)
                            .background(
                                RoundedRectangle(cornerRadius: 6, style: .continuous)
                                    .fill(isSelected ? Color(nsColor: .controlBackgroundColor) : Color.clear)
                            )
                        }
                        .buttonStyle(.plain)
                    }
                }
                .padding(2)
                .background(
                    RoundedRectangle(cornerRadius: 8, style: .continuous)
                        .fill(Color.primary.opacity(colorScheme == .dark ? 0.09 : 0.055))
                )
                .animation(.easeOut(duration: 0.14), value: effectiveMode)

                if let onOpenFullscreen3D {
                    Button(action: onOpenFullscreen3D) {
                        Image(systemName: "arrow.up.left.and.arrow.down.right")
                            .font(.system(size: 11, weight: .medium))
                            .foregroundStyle(.secondary)
                            .frame(width: 24, height: 24)
                            .background(
                                RoundedRectangle(cornerRadius: 6, style: .continuous)
                                    .fill(Color.primary.opacity(colorScheme == .dark ? 0.09 : 0.055))
                            )
                    }
                    .buttonStyle(.plain)
                    .help("全屏 3D 预览")
                    .accessibilityLabel("全屏 3D 预览")
                }
            }
        }
    }

    // MARK: - 舞台主体（3D 实模 / 静态 2D 立绘 / 通用矢量兜底）

    @ViewBuilder
    private var stageBody: some View {
        if Self.usesVectorFallback(for: activeModel) {
            RemoteAnnotationStage(layer: $layer, showsAnnotations: showsAnnotations, scale: scale)
                .frame(maxWidth: .infinity)
        } else if effectiveMode == .threeD || effectiveMode == .sideKeys {
            let stageW = showsAnnotations ? RemoteAnnotationLayout.stage.width * scale : 210
            let stageH = showsAnnotations ? 468 * scale : 400
            ZStack {
                RoundedRectangle(cornerRadius: Radius.card, style: .continuous)
                    .fill(stageBackdropGradient)
                Remote3DSceneView(
                    model: activeModel,
                    selected: $model.selectedKey,
                    flashing: model.lastPressedKey,
                    preset: effectiveMode == .sideKeys ? .side : .threeQuarter,
                    presetTrigger: presetTrigger,
                    enableZoom: false,
                    coplanarAnnotations: showsAnnotations,
                    darkSheet: colorScheme == .dark,
                    showAllAnnotations: true,
                    calloutItems: calloutItems
                )
            }
            .frame(width: stageW, height: stageH)
            .clipShape(RoundedRectangle(cornerRadius: Radius.card, style: .continuous))
            .frame(maxWidth: .infinity)
        } else {
            RemoteArtwork2DView(
                model: activeModel,
                selected: $model.selectedKey,
                flashing: model.lastPressedKey,
                interactive: true,
                annotated: showsAnnotations,
                layer: layer,
                resolveSlot: { key, slot in
                    SlotResolver.resolve(config: model.config, profile: model.currentProfile, key: key, slot: slot)
                },
                isNonGlobal: model.currentProfile != "global",
                scale: scale
            )
            .frame(maxWidth: .infinity)
            .frame(height: showsAnnotations ? RemoteAnnotationLayout.stage.height * scale : 400)
        }
    }

    private var stageBackdropGradient: RadialGradient {
        if colorScheme == .dark {
            return RadialGradient(
                colors: [
                    Color(red: 0.14, green: 0.16, blue: 0.22),
                    Color(red: 0.09, green: 0.10, blue: 0.14),
                ],
                center: .center,
                startRadius: 20,
                endRadius: 320
            )
        }
        return RadialGradient(
            colors: [
                Color(red: 0.985, green: 0.988, blue: 0.996),
                Color(red: 0.945, green: 0.953, blue: 0.972),
            ],
            center: .center,
            startRadius: 20,
            endRadius: 320
        )
    }

    private var footerHint: some View {
        let text: String = {
            if activeModel == .generic {
                return "通用遥控器矢量示意，点击按键或标注即可编辑"
            }
            if effectiveMode == .flat2D {
                return "静态正交平面 · 点击按键实体轮廓选键"
            }
            return "左键拖拽自由旋转 3D 实模 · 点击按键或共面标注即可选键"
        }()
        return HStack(spacing: 12) {
            Text(text)
                .font(.caption2)
                .foregroundStyle(.secondary)
                .lineLimit(1)
            Spacer(minLength: 4)
            if model.currentProfile != "global" {
                HStack(spacing: 4) {
                    Circle()
                        .fill(colorScheme == .dark
                              ? Color(.sRGB, red: 0.96, green: 0.62, blue: 0.04, opacity: 1)
                              : Color(.sRGB, red: 0.71, green: 0.33, blue: 0.04, opacity: 1))
                        .frame(width: 6, height: 6)
                    Text("场景覆盖")
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                        .noWrap()
                }
            }
        }
        .padding(.horizontal, 4)
    }
}
