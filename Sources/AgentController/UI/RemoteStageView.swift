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

/// 舞台顶栏（3 项直白层标签 + 3D/静态平面/侧键切换 + 全屏入口），供宽窗舞台、独立弹窗与窄窗展示卡共用。
@MainActor
struct RemoteStageToolbar: View {
    let remoteModel: RemoteModel
    @Binding var layer: AnnotationLayer
    @Binding var viewMode: RemoteViewMode
    var compactFullscreenLabel: Bool = false
    var onPresetTriggered: (() -> Void)? = nil
    var onOpenFullscreen3D: (() -> Void)? = nil

    @Environment(\.colorScheme) private var colorScheme

    private var effectiveMode: RemoteViewMode {
        let allowed = RemoteStageView.availableViewModes(for: remoteModel)
        if allowed.contains(viewMode) { return viewMode }
        return allowed.first ?? .flat2D
    }

    var body: some View {
        ViewThatFits(in: .horizontal) {
            HStack(spacing: 8) {
                layerTabBar(compact: false)
                Spacer(minLength: 4)
                viewModeBar
            }
            VStack(alignment: .leading, spacing: 6) {
                layerTabBar(compact: true)
                if remoteModel != .generic {
                    HStack {
                        viewModeBar
                        Spacer(minLength: 0)
                    }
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
                        .padding(.horizontal, compact ? 6 : 8)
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
        let modes = RemoteStageView.availableViewModes(for: remoteModel)
        if remoteModel != .generic {
            HStack(spacing: 5) {
                HStack(spacing: 2) {
                    ForEach(modes, id: \.self) { m in
                        let isSelected = effectiveMode == m
                        Button {
                            viewMode = m
                            if m == .threeD || m == .sideKeys {
                                onPresetTriggered?()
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
                        HStack(spacing: 4) {
                            Image(systemName: "arrow.up.left.and.arrow.down.right")
                                .font(.system(size: 10.5, weight: .medium))
                            Text(compactFullscreenLabel ? "全屏" : "全屏预览")
                                .font(.system(size: 11, weight: .medium))
                                .noWrap()
                        }
                        .foregroundStyle(Palette.onSurface(colorScheme))
                        .padding(.horizontal, 8)
                        .padding(.vertical, 4.5)
                        .background(
                            RoundedRectangle(cornerRadius: 7, style: .continuous)
                                .fill(Color.primary.opacity(colorScheme == .dark ? 0.10 : 0.06))
                        )
                        .overlay(
                            RoundedRectangle(cornerRadius: 7, style: .continuous)
                                .stroke(Color(nsColor: .separatorColor).opacity(0.65), lineWidth: 0.75)
                        )
                    }
                    .buttonStyle(.plain)
                    .help("全屏 3D 交互预览（支持自由旋转、缩放与实时跟随标注）")
                    .accessibilityLabel("全屏 3D 预览")
                }
            }
        }
    }
}

/// 映射页与独立弹窗可复用遥控器舞台：支持宽窗标注舞台与窄窗 172px 底座两种形态，3D/2D 严格等高无跳动。
@MainActor
struct RemoteStageView: View {
    nonisolated static let unifiedStageHeight: CGFloat = 448
    nonisolated static let wideStageWidth: CGFloat = 480
    nonisolated static let compactPedestalWidth: CGFloat = 172

    /// 3D / 静态平面 / 侧键统一内舞台高度，确保视图模式切换零垂直跳动。
    nonisolated static func stageHeight(scale: CGFloat, mode: RemoteViewMode) -> CGFloat {
        _ = mode
        return unifiedStageHeight * scale
    }

    @EnvironmentObject var model: AppModel
    @Binding var layer: AnnotationLayer
    @Binding var viewMode: RemoteViewMode
    let showsAnnotations: Bool
    let scale: CGFloat
    var profile: String? = nil
    var selectedKeyBinding: Binding<RemoteKey>? = nil
    var compactPedestal: Bool = false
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
    private var effectiveProfile: String { profile ?? model.displayedProfileID }
    private var activeSelectedBinding: Binding<RemoteKey> { selectedKeyBinding ?? $model.selectedKey }
    private var activeSelectedKey: RemoteKey { activeSelectedBinding.wrappedValue }

    private var effectiveMode: RemoteViewMode {
        let allowed = Self.availableViewModes(for: activeModel)
        if allowed.contains(viewMode) { return viewMode }
        return allowed.first ?? .flat2D
    }

    private var calloutItems: [CoplanarCalloutItem] {
        Self.buildCalloutItems(model: activeModel,
                               config: model.config,
                               profile: effectiveProfile,
                               layer: layer)
    }

    var body: some View {
        Group {
            if compactPedestal {
                compactPedestalView
            } else {
                VStack(alignment: showsAnnotations ? .leading : .center, spacing: 8) {
                    RemoteStageToolbar(
                        remoteModel: activeModel,
                        layer: $layer,
                        viewMode: $viewMode,
                        compactFullscreenLabel: !showsAnnotations,
                        onPresetTriggered: { presetTrigger += 1 },
                        onOpenFullscreen3D: onOpenFullscreen3D
                    )
                    stageBody
                        .focusable()
                        .focusEffectDisabled()
                        .onMoveCommand { dir in
                            moveSelectedKey(direction: dir)
                        }
                    footerHint
                }
            }
        }
        .onChange(of: activeModel) { _, nextModel in
            let allowed = Self.availableViewModes(for: nextModel)
            if !allowed.contains(viewMode) {
                viewMode = allowed.first ?? .flat2D
            }
            if !nextModel.supportedKeys.contains(activeSelectedKey) {
                activeSelectedBinding.wrappedValue = .ok
            }
        }
    }

    private func moveSelectedKey(direction dir: MoveCommandDirection) {
        let next = RemoteAnnotationLayout.next(
            after: activeSelectedKey,
            direction: dir,
            in: activeModel.supportedKeys
        )
        if reduceMotion { activeSelectedBinding.wrappedValue = next }
        else { withAnimation(Motion.select) { activeSelectedBinding.wrappedValue = next } }
    }

    // MARK: - 窄窗 172px 底座（无重复顶栏与左右文字引线，与右侧 2 列全键矩阵联动）

    private var compactPedestalView: some View {
        let shape = RoundedRectangle(cornerRadius: Radius.card, style: .continuous)
        return VStack(spacing: 6) {
            ZStack {
                shape.fill(stageBackdropGradient)
                if Self.usesVectorFallback(for: activeModel) {
                    RemoteDiagram(
                        selected: activeSelectedBinding,
                        flashing: model.lastPressedKey,
                        connected: model.connected,
                        model: .generic
                    )
                    .padding(10)
                } else if effectiveMode == .threeD || effectiveMode == .sideKeys {
                    Remote3DSceneView(
                        model: activeModel,
                        selected: activeSelectedBinding,
                        flashing: model.lastPressedKey,
                        preset: effectiveMode == .sideKeys ? .side : .threeQuarter,
                        presetTrigger: presetTrigger,
                        enableZoom: false,
                        coplanarAnnotations: false,
                        isFullscreen: false,
                        darkAppearance: colorScheme == .dark,
                        showAllAnnotations: false,
                        calloutItems: []
                    )
                } else {
                    RemoteArtwork2DView(
                        model: activeModel,
                        selected: activeSelectedBinding,
                        flashing: model.lastPressedKey,
                        interactive: true,
                        connected: model.connected,
                        annotated: false
                    )
                    .padding(.vertical, 10)
                }
            }
            .frame(width: Self.compactPedestalWidth, height: 286)
            .clipShape(shape)
            .overlay(shape.stroke(Color(nsColor: .separatorColor).opacity(0.45), lineWidth: 0.75))

            Text(effectiveMode == .flat2D || activeModel == .generic ? "静态平面 · 点击选键" : "实模 3D 旋转 · 点击选键")
                .font(.system(size: 10))
                .foregroundStyle(.secondary)
                .lineLimit(1)
        }
        .frame(width: Self.compactPedestalWidth)
        .focusable()
        .focusEffectDisabled()
        .onMoveCommand { dir in moveSelectedKey(direction: dir) }
    }

    // MARK: - 宽窗 / 弹窗舞台主体（3D 与静态平面统一高度 448 * scale，切换零垂直跳动）

    @ViewBuilder
    private var stageBody: some View {
        let stageW = showsAnnotations ? Self.wideStageWidth * scale : 210
        let stageH = showsAnnotations ? Self.stageHeight(scale: scale, mode: effectiveMode) : 396
        let shape = RoundedRectangle(cornerRadius: Radius.card, style: .continuous)

        ZStack {
            shape.fill(stageBackdropGradient)

            if Self.usesVectorFallback(for: activeModel) {
                let vectorScale = showsAnnotations
                    ? min(stageW / RemoteAnnotationLayout.stage.width,
                          stageH / RemoteAnnotationLayout.stage.height)
                    : 0.80
                RemoteAnnotationStage(
                    layer: $layer,
                    showsAnnotations: showsAnnotations,
                    scale: vectorScale,
                    profile: effectiveProfile,
                    selectedKeyBinding: activeSelectedBinding
                )
            } else if effectiveMode == .threeD || effectiveMode == .sideKeys {
                Remote3DSceneView(
                    model: activeModel,
                    selected: activeSelectedBinding,
                    flashing: model.lastPressedKey,
                    preset: effectiveMode == .sideKeys ? .side : .threeQuarter,
                    presetTrigger: presetTrigger,
                    enableZoom: false,
                    coplanarAnnotations: showsAnnotations,
                    isFullscreen: false,
                    darkAppearance: colorScheme == .dark,
                    showAllAnnotations: true,
                    calloutItems: calloutItems
                )
            } else {
                RemoteArtwork2DView(
                    model: activeModel,
                    selected: activeSelectedBinding,
                    flashing: model.lastPressedKey,
                    interactive: true,
                    connected: model.connected,
                    annotated: showsAnnotations,
                    layer: layer,
                    resolveSlot: { key, slot in
                        SlotResolver.resolve(config: model.config, profile: effectiveProfile, key: key, slot: slot)
                    },
                    isNonGlobal: effectiveProfile != "global",
                    scale: scale
                )
            }
        }
        .frame(width: stageW, height: stageH)
        .clipShape(shape)
        .overlay(shape.stroke(Color(nsColor: .separatorColor).opacity(0.4), lineWidth: 0.75))
        .frame(maxWidth: .infinity)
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
                return "通用遥控器矢量示意 · 点击按键或标注即可配置"
            }
            if effectiveMode == .flat2D {
                return "静态正交平面 · 不可拖拽 · 点击按键或标注配置"
            }
            return "同平面 3D 实模 · 标注随遥控器同步旋转 · 点击按键或标注选键"
        }()
        return HStack(spacing: 10) {
            Text(text)
                .font(.caption2)
                .foregroundStyle(.secondary)
                .lineLimit(1)
                .truncationMode(.tail)
            Spacer(minLength: 4)
            HStack(spacing: 10) {
                if effectiveProfile != "global" {
                    HStack(spacing: 4) {
                        Circle()
                            .fill(Palette.overrideAmber(colorScheme))
                            .frame(width: 6, height: 6)
                        Text("场景专属")
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                            .noWrap()
                    }
                }
                HStack(spacing: 4) {
                    RoundedRectangle(cornerRadius: 2, style: .continuous)
                        .fill(Palette.primary(colorScheme))
                        .frame(width: 7, height: 7)
                    Text("当前选中")
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                        .noWrap()
                }
            }
        }
        .padding(.horizontal, 4)
    }
}
