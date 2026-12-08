import AppKit
import SwiftUI

/// 2D 立绘资源与 hotspots.json 内存缓存（避免 SwiftUI 每次重绘重复读盘）。
private enum RemoteArtworkCache {
    private static let lock = NSLock()
    nonisolated(unsafe) private static var hotspots: [String: RemoteArtworkHotspots] = [:]
    nonisolated(unsafe) private static var images: [String: NSImage] = [:]

    static func loadHotspots(directory: String) -> RemoteArtworkHotspots? {
        lock.lock()
        if let cached = hotspots[directory] {
            lock.unlock()
            return cached
        }
        lock.unlock()

        guard let loaded = RemoteAssetBundle.loadHotspots(directory: directory) else { return nil }
        lock.lock()
        hotspots[directory] = loaded
        lock.unlock()
        return loaded
    }

    static func loadImage(directory: String, dark: Bool, scale: Int) -> NSImage? {
        let key = "\(directory)|\(dark ? "dark" : "light")|\(scale)"
        lock.lock()
        if let cached = images[key] {
            lock.unlock()
            return cached
        }
        lock.unlock()

        guard let url = RemoteAssetBundle.artworkImageURL(directory: directory, dark: dark, scale: scale),
              let img = NSImage(contentsOf: url) else { return nil }
        lock.lock()
        images[key] = img
        lock.unlock()
        return img
    }
}

/// 静态正交 2D 遥控器立绘视图（严格不可拖拽，基于 hotspots.json 奇偶多边形精确命中与高亮）。
@MainActor
struct RemoteArtwork2DView: View {
    nonisolated static let allowsDrag: Bool = false
    nonisolated static let logicalCanvas = CGSize(width: 180, height: 480)
    nonisolated static let annotatedStage = CGSize(width: 480, height: 448)

    let model: RemoteModel
    @Binding var selected: RemoteKey
    var flashing: RemoteKey? = nil
    var emphasized: Set<RemoteKey> = []
    var interactive: Bool = true
    var connected: Bool = true
    var annotated: Bool = false
    var layer: AnnotationLayer = .base
    var resolveSlot: ((RemoteKey, MappingSlot) -> SlotResolution)? = nil
    var isNonGlobal: Bool = false
    var scale: CGFloat = 1.0

    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.displayScale) private var displayScale
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var pulseOn = false

    /// 纯函数：基于 hotspots.json 奇偶射线多边形命中测试逻辑坐标（180×480 pt）。
    nonisolated static func hitTestKey(model: RemoteModel, logicalPoint: CGPoint) -> RemoteKey? {
        guard let dir = model.artworkDirectory,
              let hs = RemoteArtworkCache.loadHotspots(directory: dir),
              let raw = hs.hitTest(point: logicalPoint) else {
            return nil
        }
        return RemoteKey(rawValue: raw)
    }

    var body: some View {
        if let dir = model.artworkDirectory,
           let hs = RemoteArtworkCache.loadHotspots(directory: dir),
           let img = artworkImage(directory: dir) {
            if annotated {
                annotatedStageView(image: img, hotspots: hs)
            } else {
                bareArtworkView(image: img, hotspots: hs)
            }
        } else {
            RemoteDiagram(selected: $selected,
                          flashing: flashing,
                          connected: connected,
                          emphasized: emphasized,
                          interactive: interactive,
                          model: .generic)
        }
    }

    private func artworkImage(directory: String) -> NSImage? {
        let preferredScale = displayScale >= 2.5 ? 3 : 2
        let dark = colorScheme == .dark
        return RemoteArtworkCache.loadImage(directory: directory, dark: dark, scale: preferredScale)
            ?? RemoteArtworkCache.loadImage(directory: directory, dark: dark, scale: 2)
    }

    // MARK: - 紧凑纯立绘（窄态 / 配对引导 / 学习模式 / 侧栏微缩图）

    private func bareArtworkView(image: NSImage, hotspots: RemoteArtworkHotspots) -> some View {
        let canvasW = CGFloat(hotspots.canvas.width > 0 ? hotspots.canvas.width : 180)
        let canvasH = CGFloat(hotspots.canvas.height > 0 ? hotspots.canvas.height : 480)
        return GeometryReader { geo in
            let s = min(geo.size.width / canvasW, geo.size.height / canvasH)
            let drawW = canvasW * s
            let drawH = canvasH * s
            ZStack(alignment: .topLeading) {
                Image(nsImage: image)
                    .resizable()
                    .interpolation(.high)
                    .frame(width: drawW, height: drawH)

                highlightOverlay(hotspots: hotspots, scale: s, emphasizedOnly: false)
                    .frame(width: drawW, height: drawH)
                    .allowsHitTesting(false)

                if !emphasized.isEmpty {
                    highlightOverlay(hotspots: hotspots, scale: s, emphasizedOnly: true)
                        .frame(width: drawW, height: drawH)
                        .opacity(reduceMotion ? 1.0 : (pulseOn ? 1.0 : 0.42))
                        .allowsHitTesting(false)
                }
            }
            .frame(width: drawW, height: drawH)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .contentShape(Rectangle())
            .onTapGesture { location in
                guard interactive else { return }
                let originX = (geo.size.width - drawW) * 0.5
                let originY = (geo.size.height - drawH) * 0.5
                let logical = CGPoint(x: (location.x - originX) / s, y: (location.y - originY) / s)
                if let hit = Self.hitTestKey(model: model, logicalPoint: logical) {
                    if reduceMotion {
                        selected = hit
                    } else {
                        withAnimation(Motion.select) { selected = hit }
                    }
                }
            }
        }
        .aspectRatio(canvasW / canvasH, contentMode: .fit)
        .onAppear { startPulseIfNeeded() }
        .onChange(of: emphasized) { startPulseIfNeeded() }
    }

    private func startPulseIfNeeded() {
        guard !emphasized.isEmpty, !reduceMotion else {
            pulseOn = false
            return
        }
        withAnimation(.easeInOut(duration: 0.9).repeatForever(autoreverses: true)) {
            pulseOn = true
        }
    }

    private func highlightOverlay(hotspots: RemoteArtworkHotspots, scale s: CGFloat, emphasizedOnly: Bool) -> some View {
        let accent = Palette.accent(colorScheme)
        return Canvas { ctx, _ in
            for spec in hotspots.keys {
                guard let key = RemoteKey(rawValue: spec.key) else { continue }
                let isEmph = emphasized.contains(key)
                let isBase = (interactive && selected == key) || flashing == key
                if emphasizedOnly {
                    guard isEmph else { continue }
                } else {
                    guard isBase && !isEmph else { continue }
                }
                let isFlash = flashing == key
                let fillOpacity: Double = isFlash ? 0.36 : (isEmph ? 0.32 : 0.24)
                let strokeWidth: CGFloat = isFlash ? 2.4 : (isEmph ? 2.2 : 1.8)

                for ring in spec.hitPaths where ring.count >= 3 {
                    var path = Path()
                    for (idx, pt) in ring.enumerated() where pt.count >= 2 {
                        let p = CGPoint(x: CGFloat(pt[0]) * s, y: CGFloat(pt[1]) * s)
                        if idx == 0 { path.move(to: p) }
                        else { path.addLine(to: p) }
                    }
                    path.closeSubpath()
                    ctx.fill(path, with: .color(accent.opacity(fillOpacity)))
                    ctx.stroke(path, with: .color(accent),
                               style: StrokeStyle(lineWidth: strokeWidth, lineCap: .round, lineJoin: .round))
                }
            }
        }
    }

    // MARK: - 宽态正交 2D 标注舞台（13–15 键动态防重叠，遵循 DESIGN.md 统一配色原则）

    private struct Placed2DLabel: Identifiable {
        var id: RemoteKey { key }
        let key: RemoteKey
        let side: CoplanarCalloutItem.Side
        let labelY: CGFloat
        let labelX: CGFloat
        let elbowX: CGFloat
        let anchor: CGPoint
        let resolution: SlotResolution
    }

    private func annotatedStageView(image: NSImage, hotspots: RemoteArtworkHotspots) -> some View {
        let stageW = Self.annotatedStage.width
        let stageH = Self.annotatedStage.height
        let diagramScale: CGFloat = 0.90
        let diagramW: CGFloat = 180 * diagramScale
        let diagramH: CGFloat = 480 * diagramScale
        let originX: CGFloat = (stageW - diagramW) * 0.5
        let originY: CGFloat = (stageH - diagramH) * 0.5
        let labels = compute2DLabels(hotspots: hotspots,
                                     originX: originX,
                                     originY: originY,
                                     diagramScale: diagramScale,
                                     stageH: stageH)
        let accent = Palette.accent(colorScheme)
        let normalLine = Color(nsColor: .tertiaryLabelColor)

        return ZStack(alignment: .topLeading) {
            // 1. 静态 2D 立绘居中
            bareArtworkView(image: image, hotspots: hotspots)
                .frame(width: diagramW, height: diagramH)
                .offset(x: originX, y: originY)

            // 2. 引线与锚点圆
            Canvas { ctx, _ in
                for l in labels {
                    let isSel = (interactive && l.key == selected) || l.key == flashing
                    var p = Path()
                    p.move(to: l.anchor)
                    p.addLine(to: CGPoint(x: l.elbowX, y: l.labelY))
                    p.addLine(to: CGPoint(x: l.labelX, y: l.labelY))
                    ctx.stroke(p,
                               with: .color(isSel ? accent : normalLine),
                               style: StrokeStyle(lineWidth: isSel ? 1.8 : 1.0, lineCap: .round, lineJoin: .round))
                    let r: CGFloat = isSel ? 3.2 : 2.2
                    let dot = CGRect(x: l.anchor.x - r, y: l.anchor.y - r, width: r * 2, height: r * 2)
                    ctx.fill(Path(ellipseIn: dot), with: .color(isSel ? accent : normalLine))
                }
            }
            .frame(width: stageW, height: stageH)
            .allowsHitTesting(false)

            // 3. 左右标注卡（统一配色：仅选中蓝、覆盖仅 6px 暖琥珀点、动作统一主文字色，带圆角卡片底与细边）
            ForEach(labels) { l in
                labelCardView(l)
            }
        }
        .frame(width: stageW, height: stageH, alignment: .topLeading)
        .scaleEffect(scale, anchor: .topLeading)
        .frame(width: stageW * scale, height: stageH * scale, alignment: .topLeading)
    }

    private func compute2DLabels(
        hotspots: RemoteArtworkHotspots,
        originX: CGFloat,
        originY: CGFloat,
        diagramScale: CGFloat,
        stageH: CGFloat
    ) -> [Placed2DLabel] {
        struct RawItem {
            let key: RemoteKey
            let side: CoplanarCalloutItem.Side
            let anchor: CGPoint
            let resolution: SlotResolution
        }
        var leftItems: [RawItem] = []
        var rightItems: [RawItem] = []

        for key in model.supportedKeys {
            guard let spec = hotspots.keySpec(for: key.rawValue) else { continue }
            let side = CoplanarAnnotationLayout.defaultSide(for: key, model: model)
            let rawAnchor = side == .left ? spec.leaderAnchors.left : spec.leaderAnchors.right
            guard rawAnchor.count >= 2 else { continue }
            let anchor = CGPoint(
                x: originX + CGFloat(rawAnchor[0]) * diagramScale,
                y: originY + CGFloat(rawAnchor[1]) * diagramScale
            )
            let res = resolveSlot?(key, layer.slot) ?? SlotResolution(action: nil, source: .unset)
            let entry = RawItem(key: key, side: side, anchor: anchor, resolution: res)
            if side == .left { leftItems.append(entry) }
            else { rightItems.append(entry) }
        }

        let maxCount = max(leftItems.count, rightItems.count, 6)
        let minGap = max(32, min(44, (stageH - 36) / CGFloat(maxCount)))
        let leftYs = CoplanarAnnotationLayout.relaxVertical(leftItems.map { $0.anchor.y },
                                                            minY: 22, maxY: stageH - 22, minGap: minGap)
        let rightYs = CoplanarAnnotationLayout.relaxVertical(rightItems.map { $0.anchor.y },
                                                             minY: 22, maxY: stageH - 22, minGap: minGap)

        var out: [Placed2DLabel] = []
        for (i, it) in leftItems.enumerated() {
            out.append(Placed2DLabel(key: it.key, side: .left, labelY: leftYs[i],
                                     labelX: 146, elbowX: 154, anchor: it.anchor, resolution: it.resolution))
        }
        for (i, it) in rightItems.enumerated() {
            out.append(Placed2DLabel(key: it.key, side: .right, labelY: rightYs[i],
                                     labelX: 334, elbowX: 326, anchor: it.anchor, resolution: it.resolution))
        }
        return out
    }

    private func labelCardView(_ l: Placed2DLabel) -> some View {
        let isSel = (interactive && l.key == selected) || l.key == flashing
        let isOverride = isNonGlobal && l.resolution.source == .appOverride
        let isUnset = l.resolution.source == .unset || l.resolution.action == nil || l.resolution.action == Action.none
        let accent = Palette.accent(colorScheme)
        let amber = Palette.overrideAmber(colorScheme)
        let cardW: CGFloat = 142

        return VStack(alignment: l.side == .left ? .trailing : .leading, spacing: 1) {
            HStack(spacing: 4) {
                if l.side == .left && isOverride {
                    Circle().fill(amber).frame(width: 6, height: 6)
                }
                Text(KeyDisplay.name(l.key))
                    .font(.system(size: 10, weight: isSel ? .semibold : .medium))
                    .foregroundStyle(isSel ? accent : Palette.onSurfaceMuted(colorScheme))
                    .lineLimit(1)
                if l.side == .right && isOverride {
                    Circle().fill(amber).frame(width: 6, height: 6)
                }
            }
            Text(isUnset ? "未设置" : ActionSummary.describe(l.resolution.action))
                .font(.system(size: 11.3, weight: isSel ? .semibold : .medium))
                .foregroundStyle(isUnset ? Palette.unsetInk(colorScheme) : Palette.onSurface(colorScheme))
                .lineLimit(1)
                .truncationMode(.tail)
        }
        .padding(.horizontal, 7)
        .padding(.vertical, 3.5)
        .frame(width: cardW, alignment: l.side == .left ? .trailing : .leading)
        .background(
            RoundedRectangle(cornerRadius: 8, style: .continuous)
                .fill(isSel
                      ? accent.opacity(colorScheme == .dark ? 0.24 : 0.11)
                      : (colorScheme == .dark ? Color.white.opacity(0.06) : Color.white.opacity(0.90)))
        )
        .overlay(
            RoundedRectangle(cornerRadius: 8, style: .continuous)
                .stroke(isSel
                        ? accent
                        : Color(nsColor: .separatorColor).opacity(colorScheme == .dark ? 0.55 : 0.85),
                        lineWidth: isSel ? 1.4 : 0.9)
        )
        .contentShape(Rectangle())
        .onTapGesture {
            guard interactive else { return }
            if reduceMotion { selected = l.key }
            else { withAnimation(Motion.select) { selected = l.key } }
        }
        .position(x: l.side == .left ? (l.labelX - cardW * 0.5) : (l.labelX + cardW * 0.5), y: l.labelY)
    }
}
