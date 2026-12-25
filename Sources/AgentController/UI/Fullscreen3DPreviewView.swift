import AppKit
import SwiftUI

/// 全屏 3D 交互预览叠层（恒暗黑曜毛玻璃幕布 + 场景 Logo + 4 视角预设 + 标注过滤 + 自适应 4 槽底栏 + 空白短点/Esc 退出）。
@MainActor
struct Fullscreen3DPreviewView: View {
    struct SlotSummaryItem: Equatable, Sendable {
        let title: String
        let slot: MappingSlot
        let text: String
        let isUnset: Bool
        let isOverride: Bool
    }

    nonisolated static let cameraPresets: [Remote3DCameraPreset] = [
        .threeQuarter, .front, .side, .back,
    ]

    /// 空白背景短点退出判定：拖拽距离严格小于 4pt 且射线未命中遥控器实体网格时关闭全屏预览。
    nonisolated static func shouldDismissBackdrop(dragDistance: CGFloat, hitRemoteNode: Bool) -> Bool {
        dragDistance < 4 && !hitRemoteNode
    }

    /// 底部 4 槽摘要固定顺序：日常直按 / 长按动作 / TV 专属模式 / 按住 OK 组合。
    nonisolated static func slotSummary(config: MappingConfig,
                                        profile: String,
                                        key: RemoteKey) -> [SlotSummaryItem] {
        let isNonGlobal = profile != "global"
        let specs: [(String, MappingSlot)] = [
            ("日常直按", .tap),
            ("长按动作", .hold),
            ("TV 专属模式", .layer(2)),
            ("按住 OK 组合", .layer(1)),
        ]
        return specs.map { title, slot in
            if key == .ok, slot == .layer(1) {
                return SlotSummaryItem(
                    title: title,
                    slot: slot,
                    text: "组合触发键",
                    isUnset: true,
                    isOverride: false
                )
            }
            let res = SlotResolver.resolve(config: config, profile: profile, key: key, slot: slot)
            let isUnset = res.source == .unset || res.action == nil || res.action == Action.none
            let desc = isUnset ? "未设置" : ActionSummary.describe(res.action)
            return SlotSummaryItem(
                title: title,
                slot: slot,
                text: desc,
                isUnset: isUnset,
                isOverride: isNonGlobal && res.source == .appOverride
            )
        }
    }

    @EnvironmentObject var model: AppModel
    @Binding var isPresented: Bool
    @Binding var layer: AnnotationLayer
    var profile: String? = nil
    var selectedKeyBinding: Binding<RemoteKey>? = nil

    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency
    @State private var activePreset: Remote3DCameraPreset = .threeQuarter
    @State private var presetTrigger = 0
    @State private var showAllAnnotations = true

    private var activeModel: RemoteModel { model.displayRemoteModel }
    private var effectiveProfile: String { profile ?? model.displayedProfileID }
    private var activeSelectedBinding: Binding<RemoteKey> { selectedKeyBinding ?? $model.selectedKey }
    private var activeSelectedKey: RemoteKey { activeSelectedBinding.wrappedValue }

    private var dimensionBadgeText: String? {
        guard let key = activeModel.manifestKey,
              let entry = RemoteAssetBundle.loadManifest()?[key],
              entry.size.count >= 3 else {
            return nil
        }
        return String(format: "%.0f × %.0f × %.1f mm", entry.size[0], entry.size[1], entry.size[2])
    }

    private var calloutItems: [CoplanarCalloutItem] {
        RemoteStageView.buildCalloutItems(model: activeModel,
                                          config: model.config,
                                          profile: effectiveProfile,
                                          layer: layer)
    }

    var body: some View {
        ZStack {
            // 恒暗黑曜毛玻璃全视口幕布（降低透明度时切换纯实底 #161923）
            backdropLayer
                .ignoresSafeArea()

            VStack(spacing: 0) {
                topBar
                Remote3DSceneView(
                    model: activeModel,
                    selected: activeSelectedBinding,
                    flashing: model.lastPressedKey,
                    preset: activePreset,
                    presetTrigger: presetTrigger,
                    enableZoom: true,
                    coplanarAnnotations: true,
                    isFullscreen: true,
                    darkAppearance: true,
                    showAllAnnotations: showAllAnnotations,
                    calloutItems: calloutItems,
                    onEmptyBackdropClick: { isPresented = false }
                )
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                bottomBar
            }
        }
        .preferredColorScheme(.dark)
        .onExitCommand { isPresented = false }
    }

    @ViewBuilder
    private var backdropLayer: some View {
        let mode = GlassSurface.appearance(
            kind: .darkOverlay,
            glassAvailable: GlassSurface.glassAvailable,
            reduceTransparency: reduceTransparency
        )
        if mode == .opaqueDark {
            Palette.surfaceGlassDark
        } else {
            ZStack {
                Color.clear
                    .glassSurface(.darkOverlay, in: Rectangle())
                RadialGradient(
                    colors: [
                        Color(red: 0.22, green: 0.30, blue: 0.48, opacity: 0.22),
                        Color.clear,
                    ],
                    center: .center,
                    startRadius: 36,
                    endRadius: 520
                )
            }
        }
    }

    // MARK: - 顶栏（宽窗单行，中等/窄窗自动折为身份行 + 控件行防裁切）

    private var topBar: some View {
        ViewThatFits(in: .horizontal) {
            HStack(spacing: 12) {
                identityBadges
                Spacer(minLength: 8)
                layerControl
                presetControl
                annotationToggleButton
                exitButton
            }
            VStack(alignment: .leading, spacing: 8) {
                HStack(spacing: 10) {
                    identityBadges
                    Spacer(minLength: 8)
                    annotationToggleButton
                    exitButton
                }
                HStack(spacing: 8) {
                    layerControl
                    Spacer(minLength: 6)
                    presetControl
                }
            }
        }
        .padding(.horizontal, 18)
        .padding(.vertical, 12)
        .background(Color.black.opacity(0.32))
        .overlay(alignment: .bottom) {
            Rectangle().fill(Color.white.opacity(0.10)).frame(height: 1)
        }
    }

    private var identityBadges: some View {
        // 型号身份 + 当前场景官方 Logo（严格零电池化学文案、无手动切型号下拉）
        HStack(spacing: 10) {
            SceneBrandLogoView(profileID: effectiveProfile, size: 24)
            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: 7) {
                    Text(activeModel.displayName)
                        .font(.system(size: 13.5, weight: .semibold))
                        .foregroundStyle(.white)
                        .noWrap()
                    Text(activeModel.modelCode)
                        .font(.system(size: 10.5, weight: .medium, design: .monospaced))
                        .foregroundStyle(Color.white.opacity(0.80))
                        .padding(.horizontal, 6)
                        .padding(.vertical, 1.5)
                        .background(Color.white.opacity(0.11), in: Capsule())
                        .noWrap()
                    if let dims = dimensionBadgeText {
                        Text(dims)
                            .font(.system(size: 10.5, weight: .regular, design: .monospaced))
                            .foregroundStyle(Color.white.opacity(0.62))
                            .noWrap()
                    }
                }
                Text("当前场景：\(profileDisplayName(effectiveProfile)) · 拖拽 360° 旋转 · 点击空白区域或按 Esc 退出")
                    .font(.system(size: 10.5))
                    .foregroundStyle(Color.white.opacity(0.58))
                    .lineLimit(1)
                    .truncationMode(.tail)
            }
        }
    }

    private var layerControl: some View {
        HStack(spacing: 2) {
            ForEach(AnnotationLayer.stageCases, id: \.self) { item in
                let isSel = layer == item
                Button {
                    layer = item
                } label: {
                    Text(item.stageTitle)
                        .font(.system(size: 11, weight: isSel ? .semibold : .regular))
                        .foregroundStyle(isSel ? .white : Color.white.opacity(0.65))
                        .padding(.horizontal, 8)
                        .padding(.vertical, 4)
                        .background(
                            RoundedRectangle(cornerRadius: 6, style: .continuous)
                                .fill(isSel ? Color.white.opacity(0.16) : Color.clear)
                        )
                        .noWrap()
                }
                .buttonStyle(.plain)
            }
        }
        .padding(2)
        .background(Color.white.opacity(0.07), in: RoundedRectangle(cornerRadius: 8, style: .continuous))
    }

    private var presetControl: some View {
        HStack(spacing: 2) {
            ForEach(Self.cameraPresets, id: \.self) { preset in
                let isSel = activePreset == preset
                Button {
                    activePreset = preset
                    presetTrigger += 1
                } label: {
                    Text(preset.title)
                        .font(.system(size: 11, weight: isSel ? .semibold : .regular))
                        .foregroundStyle(isSel ? .white : Color.white.opacity(0.68))
                        .padding(.horizontal, 8)
                        .padding(.vertical, 4)
                        .background(
                            RoundedRectangle(cornerRadius: 6, style: .continuous)
                                .fill(isSel ? Palette.primary(.dark) : Color.clear)
                        )
                        .noWrap()
                }
                .buttonStyle(.plain)
            }
        }
        .padding(2)
        .background(Color.white.opacity(0.07), in: RoundedRectangle(cornerRadius: 8, style: .continuous))
    }

    private var annotationToggleButton: some View {
        Button {
            showAllAnnotations.toggle()
        } label: {
            Text(showAllAnnotations ? "显示全部标注" : "仅显当前键")
                .font(.system(size: 11, weight: .medium))
                .foregroundStyle(Color.white.opacity(0.88))
                .padding(.horizontal, 9)
                .padding(.vertical, 5)
                .background(Color.white.opacity(0.10), in: RoundedRectangle(cornerRadius: 7, style: .continuous))
                .overlay(
                    RoundedRectangle(cornerRadius: 7, style: .continuous)
                        .stroke(Color.white.opacity(0.14), lineWidth: 0.75)
                )
                .noWrap()
        }
        .buttonStyle(.plain)
    }

    private var exitButton: some View {
        Button {
            isPresented = false
        } label: {
            HStack(spacing: 4) {
                Image(systemName: "arrow.down.right.and.arrow.up.left")
                    .font(.system(size: 10, weight: .semibold))
                Text("退出全屏 (Esc)")
                    .font(.system(size: 11, weight: .semibold))
                    .noWrap()
            }
            .foregroundStyle(.white)
            .padding(.horizontal, 10)
            .padding(.vertical, 5)
            .background(Palette.primary(.dark), in: RoundedRectangle(cornerRadius: 7, style: .continuous))
        }
        .buttonStyle(.plain)
    }

    // MARK: - 底栏（宽窗单行、窄窗自动折行，零截断）

    private var bottomBar: some View {
        let key = activeSelectedKey
        let slots = Self.slotSummary(config: model.config, profile: effectiveProfile, key: key)
        return ViewThatFits(in: .horizontal) {
            HStack(spacing: 14) {
                keySummaryHeader(key: key)
                Spacer(minLength: 10)
                HStack(spacing: 8) {
                    ForEach(slots, id: \.title) { item in
                        slotPill(item)
                            .frame(minWidth: 112, maxWidth: 156, alignment: .leading)
                    }
                }
            }
            VStack(alignment: .leading, spacing: 8) {
                keySummaryHeader(key: key)
                LazyVGrid(columns: [GridItem(.flexible(), spacing: 8), GridItem(.flexible(), spacing: 8)], spacing: 8) {
                    ForEach(slots, id: \.title) { item in
                        slotPill(item)
                            .frame(maxWidth: .infinity, alignment: .leading)
                    }
                }
            }
        }
        .padding(.horizontal, 18)
        .padding(.vertical, 11)
        .background(Color.black.opacity(0.36))
        .overlay(alignment: .top) {
            Rectangle().fill(Color.white.opacity(0.10)).frame(height: 1)
        }
    }

    private func keySummaryHeader(key: RemoteKey) -> some View {
        HStack(spacing: 10) {
            Text(KeyDisplay.badge(key))
                .font(.system(size: 12, weight: .bold))
                .foregroundStyle(.white)
                .frame(minWidth: 34, minHeight: 30)
                .padding(.horizontal, 6)
                .background(Palette.primary(.dark),
                            in: RoundedRectangle(cornerRadius: 7, style: .continuous))
            VStack(alignment: .leading, spacing: 2) {
                Text(KeyDisplay.name(key))
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(.white)
                    .noWrap()
                HStack(spacing: 6) {
                    Text(KeyDisplay.usage(key))
                        .font(.system(size: 10.5))
                        .foregroundStyle(Color.white.opacity(0.60))
                        .noWrap()
                    Text("Key_\(key.rawValue)")
                        .font(.system(size: 10, design: .monospaced))
                        .foregroundStyle(Color.white.opacity(0.75))
                        .padding(.horizontal, 5)
                        .padding(.vertical, 1)
                        .background(Color.white.opacity(0.09), in: RoundedRectangle(cornerRadius: 4))
                        .noWrap()
                }
            }
        }
    }

    private func slotPill(_ item: SlotSummaryItem) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            HStack(spacing: 4) {
                if item.isOverride {
                    Circle()
                        .fill(Palette.overrideAmber(.dark))
                        .frame(width: 6, height: 6)
                }
                Text(item.title)
                    .font(.system(size: 10, weight: .medium))
                    .foregroundStyle(Color.white.opacity(0.62))
                    .noWrap()
            }
            Text(item.text)
                .font(.system(size: 11.5, weight: .semibold))
                .foregroundStyle(item.isUnset ? Color.white.opacity(0.45) : .white)
                .lineLimit(1)
                .truncationMode(.tail)
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 6)
        .background(Color.white.opacity(0.08),
                    in: RoundedRectangle(cornerRadius: 8, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 8, style: .continuous)
                .stroke(Color.white.opacity(0.11), lineWidth: 1)
        )
    }
}
