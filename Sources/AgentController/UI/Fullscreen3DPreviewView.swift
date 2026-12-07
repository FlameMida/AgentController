import AppKit
import SwiftUI

/// 全屏 3D 交互预览叠层（深色玻璃背景 + 4 视角预设 + 标注过滤 + 4 槽底栏 + Esc 退出）。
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

    /// 底部 4 槽摘要固定顺序：日常直按 / 长按动作 / TV 专属模式 / 按住 OK+方向。
    nonisolated static func slotSummary(config: MappingConfig,
                                        profile: String,
                                        key: RemoteKey) -> [SlotSummaryItem] {
        let isNonGlobal = profile != "global"
        let specs: [(String, MappingSlot)] = [
            ("日常直按", .tap),
            ("长按动作", .hold),
            ("TV 专属模式", .layer(2)),
            ("按住 OK+方向", .layer(1)),
        ]
        return specs.map { title, slot in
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

    @State private var activePreset: Remote3DCameraPreset = .threeQuarter
    @State private var presetTrigger = 0
    @State private var showAllAnnotations = true
    @State private var escMonitor: Any?

    private var activeModel: RemoteModel { model.displayRemoteModel }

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
                                          profile: model.currentProfile,
                                          layer: layer)
    }

    var body: some View {
        ZStack {
            // 深色玻璃全视口背景（#161923 + 棚拍径向微光）
            RadialGradient(
                colors: [
                    Color(red: 0.133, green: 0.157, blue: 0.220),
                    Color(red: 0.086, green: 0.098, blue: 0.137),
                ],
                center: .center,
                startRadius: 40,
                endRadius: 560
            )
            .ignoresSafeArea()

            VStack(spacing: 0) {
                topBar
                Remote3DSceneView(
                    model: activeModel,
                    selected: $model.selectedKey,
                    flashing: model.lastPressedKey,
                    preset: activePreset,
                    presetTrigger: presetTrigger,
                    enableZoom: true,
                    coplanarAnnotations: true,
                    darkSheet: true,
                    showAllAnnotations: showAllAnnotations,
                    calloutItems: calloutItems
                )
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                bottomBar
            }
        }
        .preferredColorScheme(.dark)
        .onExitCommand { isPresented = false }
        .onAppear { installEscMonitor() }
        .onDisappear { removeEscMonitor() }
    }

    // MARK: - 顶栏

    private var topBar: some View {
        HStack(spacing: 12) {
            // 型号身份（严格零电池化学文案、无手动切型号下拉）
            HStack(spacing: 8) {
                Text(activeModel.displayName)
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(.white)
                    .noWrap()
                Text(activeModel.modelCode)
                    .font(.system(size: 10.5, weight: .medium, design: .monospaced))
                    .foregroundStyle(Color.white.opacity(0.75))
                    .padding(.horizontal, 6)
                    .padding(.vertical, 2)
                    .background(Color.white.opacity(0.10), in: Capsule())
                    .noWrap()
                if let dims = dimensionBadgeText {
                    Text(dims)
                        .font(.system(size: 10.5, weight: .regular, design: .monospaced))
                        .foregroundStyle(Color.white.opacity(0.60))
                        .noWrap()
                }
            }

            Spacer(minLength: 8)

            // 3 项直白层切换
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

            // 4 组相机视角预设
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
                                    .fill(isSel ? Color(red: 0.0, green: 0.40, blue: 0.84) : Color.clear)
                            )
                            .noWrap()
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(2)
            .background(Color.white.opacity(0.07), in: RoundedRectangle(cornerRadius: 8, style: .continuous))

            // 标注过滤开关
            Button {
                showAllAnnotations.toggle()
            } label: {
                Text(showAllAnnotations ? "显示全部标注" : "仅显当前键")
                    .font(.system(size: 11, weight: .medium))
                    .foregroundStyle(Color.white.opacity(0.85))
                    .padding(.horizontal, 9)
                    .padding(.vertical, 5)
                    .background(Color.white.opacity(0.10), in: RoundedRectangle(cornerRadius: 7, style: .continuous))
                    .noWrap()
            }
            .buttonStyle(.plain)

            // 退出全屏
            Button {
                isPresented = false
            } label: {
                HStack(spacing: 4) {
                    Image(systemName: "xmark")
                        .font(.system(size: 10, weight: .bold))
                    Text("退出全屏 (Esc)")
                        .font(.system(size: 11, weight: .medium))
                        .noWrap()
                }
                .foregroundStyle(.white)
                .padding(.horizontal, 10)
                .padding(.vertical, 5)
                .background(Color.white.opacity(0.14), in: RoundedRectangle(cornerRadius: 7, style: .continuous))
            }
            .buttonStyle(.plain)
        }
        .padding(.horizontal, 18)
        .padding(.vertical, 12)
        .background(Color.black.opacity(0.28))
        .overlay(alignment: .bottom) {
            Rectangle().fill(Color.white.opacity(0.09)).frame(height: 1)
        }
    }

    // MARK: - 底栏（选中键信息 + 4 槽摘要胶囊）

    private var bottomBar: some View {
        let key = model.selectedKey
        let slots = Self.slotSummary(config: model.config, profile: model.currentProfile, key: key)
        return HStack(spacing: 14) {
            HStack(spacing: 10) {
                Text(KeyDisplay.badge(key))
                    .font(.system(size: 12, weight: .bold))
                    .foregroundStyle(.white)
                    .frame(minWidth: 34, minHeight: 30)
                    .padding(.horizontal, 6)
                    .background(Color(red: 0.0, green: 0.40, blue: 0.84),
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
                            .foregroundStyle(Color(red: 0.58, green: 0.77, blue: 1.0))
                            .padding(.horizontal, 5)
                            .padding(.vertical, 1)
                            .background(Color.white.opacity(0.08), in: RoundedRectangle(cornerRadius: 4))
                            .noWrap()
                    }
                }
            }

            Spacer(minLength: 10)

            HStack(spacing: 8) {
                ForEach(slots, id: \.title) { item in
                    VStack(alignment: .leading, spacing: 2) {
                        HStack(spacing: 4) {
                            if item.isOverride {
                                Circle()
                                    .fill(Color(red: 0.96, green: 0.62, blue: 0.04))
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
                    .frame(minWidth: 112, maxWidth: 156, alignment: .leading)
                    .background(Color.white.opacity(0.08),
                                in: RoundedRectangle(cornerRadius: 8, style: .continuous))
                    .overlay(
                        RoundedRectangle(cornerRadius: 8, style: .continuous)
                            .stroke(Color.white.opacity(0.10), lineWidth: 1)
                    )
                }
            }
        }
        .padding(.horizontal, 18)
        .padding(.vertical, 11)
        .background(Color.black.opacity(0.32))
        .overlay(alignment: .top) {
            Rectangle().fill(Color.white.opacity(0.09)).frame(height: 1)
        }
    }

    private func installEscMonitor() {
        removeEscMonitor()
        escMonitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { event in
            if event.keyCode == 53 {
                DispatchQueue.main.async { isPresented = false }
                return nil
            }
            return event
        }
    }

    private func removeEscMonitor() {
        if let escMonitor {
            NSEvent.removeMonitor(escMonitor)
            self.escMonitor = nil
        }
    }
}
