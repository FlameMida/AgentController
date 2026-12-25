import SwiftUI

// MARK: - 标注层（「示意图显示」分段；只切换标注取哪一层的值，不改编辑对象）

enum AnnotationLayer: Hashable, CaseIterable {
    case base, layer1, layer2, layer3

    /// 3D/2D 舞台顶栏固定 3 项直白层标签。
    static let stageCases: [AnnotationLayer] = [.base, .layer1, .layer2]

    var stageTitle: String {
        switch self {
        case .base:   return "日常直按"
        case .layer1: return "按住 OK 组合"
        case .layer2: return "TV 专属模式"
        case .layer3: return "App 导航"
        }
    }

    var slot: MappingSlot {
        switch self {
        case .base:   return .tap
        case .layer1: return .layer(1)
        case .layer2: return .layer(2)
        case .layer3: return .layer(3)
        }
    }

    var title: String {
        switch self {
        case .base:   return "短按"
        case .layer1: return "快捷控制"
        case .layer2: return "App 控制"
        case .layer3: return "App 导航"
        }
    }

    /// VoiceOver 第二段：基础层读「短按」，模式层读原模式名。
    var spokenName: String {
        switch self {
        case .base:   return "短按"
        case .layer1: return modeDisplayName(1)
        case .layer2: return modeDisplayName(2)
        case .layer3: return modeDisplayName(3)
        }
    }
}

// MARK: - 标注布局（纯函数；坐标取自定稿原型 KEYS / RC2PRO_POS）

enum RemoteAnnotationLayout {
    static let stage = CGSize(width: 500, height: 490)
    static let diagramOrigin = CGPoint(x: 160, y: 0)
    static let inspectorMinWidth: CGFloat = 260
    static let narrowScale: CGFloat = 0.86
    /// 原型 .rpanel 宽态定宽 520（padding 10 + 舞台 500 + 10），窄态 240；.mwrap 两栏间距 18
    static let panelWidth: CGFloat = 520
    static let panelPadding: CGFloat = 10
    static let narrowPanelWidth: CGFloat = 240
    static let columnGap: CGFloat = 18
    /// 面板放不下 520 时整体等比缩小标注舞台，缩到此比例以下才退回窄态（原型 1120 标准窗为 1.0）
    static let minAnnotatedScale: CGFloat = 0.7

    struct PanelLayout: Equatable {
        let annotated: Bool
        let panelWidth: CGFloat
        let scale: CGFloat
    }

    /// 内容宽（页面左右内边距之内）→ 遥控器面板宽度、是否显示标注、舞台缩放。
    /// 检查器取剩余宽（原型 .insp flex:1），至少 inspectorMinWidth。
    static func panelLayout(contentWidth: CGFloat) -> PanelLayout {
        let avail = contentWidth - columnGap - inspectorMinWidth
        let width = min(panelWidth, avail)
        let scale = (width - panelPadding * 2) / stage.width
        if scale >= minAnnotatedScale {
            return PanelLayout(annotated: true, panelWidth: width, scale: min(scale, 1))
        }
        return PanelLayout(annotated: false, panelWidth: narrowPanelWidth, scale: narrowScale)
    }

    enum Side { case left, right }

    struct Label {
        let key: RemoteKey
        let side: Side
        let labelY: CGFloat
        let labelX: CGFloat
        let elbowX: CGFloat
        let end: CGPoint
    }

    /// 键盘与标注顺序
    static let order: [RemoteKey] = [.power, .voice, .up, .left, .ok, .right, .down,
                                     .back, .volUp, .home, .volDown, .menu, .tv]

    private static let leftKeys: Set<RemoteKey> = [.power, .up, .left, .back, .home, .menu]

    private static let genericLabelY: [RemoteKey: CGFloat] = [
        .power: 46, .voice: 46, .up: 112, .ok: 112, .left: 168, .right: 168, .down: 222,
        .back: 271, .home: 317, .menu: 363, .volUp: 264, .volDown: 318, .tv: 372,
    ]

    static func radius(of key: RemoteKey, model: RemoteModel) -> CGFloat {
        _ = model
        switch key {
        case .power, .voice:              return 17
        case .up, .down, .left, .right:   return 6
        case .ok:                         return 33
        case .back, .home, .menu, .tv:    return 19
        case .volUp, .volDown:            return 22
        default:                          return 6
        }
    }

    static func showsAnnotations(panelWidth: CGFloat) -> Bool {
        panelWidth >= stage.width
    }

    static func side(of key: RemoteKey) -> Side {
        leftKeys.contains(key) ? .left : .right
    }

    static func labels(model: RemoteModel) -> [Label] {
        let ys = genericLabelY
        return order.map { key in
            let s = side(of: key)
            let a = RemoteDiagram.anchor(of: key, model: model)
            let r = radius(of: key, model: model)
            let end = CGPoint(x: a.x + diagramOrigin.x + (s == .left ? -r : r),
                              y: a.y + diagramOrigin.y)
            return Label(key: key, side: s, labelY: ys[key] ?? 0,
                         labelX: s == .left ? 158 : 342,
                         elbowX: s == .left ? 166 : 334,
                         end: end)
        }
    }

    /// 下 / 右前进，上 / 左后退，两端不回绕。
    static func next(after key: RemoteKey, direction: MoveCommandDirection) -> RemoteKey {
        next(after: key, direction: direction, in: order)
    }

    /// 通用多型号键列键盘导航（适配 13–15 键）。
    static func next(after key: RemoteKey, direction: MoveCommandDirection, in keys: [RemoteKey]) -> RemoteKey {
        guard !keys.isEmpty, let i = keys.firstIndex(of: key) else { return keys.first ?? key }
        switch direction {
        case .down, .right: return keys[min(i + 1, keys.count - 1)]
        case .up, .left:    return keys[max(i - 1, 0)]
        @unknown default:   return key
        }
    }

    static func sourceWord(_ source: SlotSource, profile: String) -> String {
        switch source {
        case .appOverride: return profile == "global" ? "已设置" : "App 覆盖"
        case .inherited:   return "继承全局"
        case .unset:       return "未设置"
        }
    }

    static func accessibilityText(key: RemoteKey, layer: AnnotationLayer,
                                  resolution: SlotResolution, profile: String) -> String {
        [KeyDisplay.name(key), layer.spokenName, ActionSummary.describe(resolution.action),
         sourceWord(resolution.source, profile: profile)].joined(separator: "，")
    }

    static func selfCheck() -> Bool {
        let ctx = TestContext(suite: "ui")
        selfCheck(into: ctx)
        return ctx.failedCount == 0
    }

    static func selfCheck(into ctx: TestContext) {
        ctx.expect(showsAnnotations(panelWidth: 499) == false && showsAnnotations(panelWidth: 500) == true,
                   "RemoteAnnotationLayout 标注显示阈值")
        ctx.expect(panelLayout(contentWidth: 856) == PanelLayout(annotated: true, panelWidth: 520, scale: 1),
                   "RemoteAnnotationLayout 1120 标准窗布局")
        let mid = panelLayout(contentWidth: 736)
        ctx.expect(mid.annotated && abs(mid.panelWidth - 458) <= 0.5
                   && panelLayout(contentWidth: 688).annotated
                   && !panelLayout(contentWidth: 520).annotated,
                   "RemoteAnnotationLayout 响应式缩放与窄窗回退")
        let model = RemoteModel.generic
        let ls = labels(model: model)
        ctx.expect(ls.count == 13 && Set(ls.map(\.key)).count == 13
                   && Set(ls.filter { $0.side == .left }.map(\.key)) == [.power, .up, .left, .back, .home, .menu],
                   "RemoteAnnotationLayout 13 键分组 (generic)")
        var geometryOK = true
        for l in ls {
            if let y = genericLabelY[l.key], abs(l.labelY - y) > 0.5 { geometryOK = false }
            if l.labelX != (l.side == .left ? 158 : 342) || l.elbowX != (l.side == .left ? 166 : 334) { geometryOK = false }
            let a = RemoteDiagram.anchor(of: l.key, model: model)
            let r = radius(of: l.key, model: model)
            let ex = a.x + diagramOrigin.x + (l.side == .left ? -r : r)
            if abs(l.end.x - ex) > 0.5 || abs(l.end.y - (a.y + diagramOrigin.y)) > 0.5 { geometryOK = false }
        }
        for s in [Side.left, .right] {
            let ys = ls.filter { $0.side == s }.map(\.labelY).sorted()
            for (a, b) in zip(ys, ys.dropFirst()) where b - a < 30 { geometryOK = false }
        }
        ctx.expect(geometryOK, "RemoteAnnotationLayout 坐标与间距无冲突 (generic)")
        if let p = labels(model: .generic).first(where: { $0.key == .power }) {
            ctx.expect(abs(p.end.x - 200) <= 0.5 && abs(p.end.y - 46) <= 0.5, "RemoteAnnotationLayout generic power 坐标")
        }
        ctx.expect(next(after: .power, direction: .down) == .voice
                   && next(after: .ok, direction: .up) == .left
                   && next(after: .tv, direction: .down) == .tv
                   && next(after: .power, direction: .left) == .power,
                   "RemoteAnnotationLayout 键盘导航顺序")
        let ghostty = "com.mitchellh.ghostty"
        let desk = Action.system("show_desktop")
        ctx.expect(accessibilityText(key: .home, layer: .base,
                                     resolution: SlotResolution(action: desk, source: .inherited), profile: ghostty)
                   == "主页键，短按，" + ActionSummary.describe(desk) + "，继承全局"
                   && accessibilityText(key: .home, layer: .layer2,
                                        resolution: SlotResolution(action: desk, source: .appOverride), profile: ghostty)
                   == "主页键，" + modeDisplayName(2) + "，" + ActionSummary.describe(desk) + "，App 覆盖"
                   && accessibilityText(key: .home, layer: .base,
                                        resolution: SlotResolution(action: desk, source: .appOverride), profile: "global")
                   == "主页键，短按，" + ActionSummary.describe(desk) + "，已设置"
                   && accessibilityText(key: .home, layer: .base,
                                        resolution: SlotResolution(action: nil, source: .unset), profile: "global")
                   == "主页键，短按，无，未设置",
                   "RemoteAnnotationLayout 辅助功能朗读文案")
    }
}

// MARK: - 遥控器面板舞台（示意图 + 引线 + 标注；窄态只留缩小的示意图）

@MainActor
struct RemoteAnnotationStage: View {
    @EnvironmentObject var model: AppModel
    @Binding var layer: AnnotationLayer
    let showsAnnotations: Bool
    /// 宽态舞台缩放（面板不足 520 时等比缩小，原型标准窗为 1）
    let scale: CGFloat
    var profile: String? = nil
    var selectedKeyBinding: Binding<RemoteKey>? = nil

    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private typealias L = RemoteAnnotationLayout

    init(layer: Binding<AnnotationLayer>,
         showsAnnotations: Bool,
         scale: CGFloat = 1,
         profile: String? = nil,
         selectedKeyBinding: Binding<RemoteKey>? = nil) {
        self._layer = layer
        self.showsAnnotations = showsAnnotations
        self.scale = scale
        self.profile = profile
        self.selectedKeyBinding = selectedKeyBinding
    }

    private var effectiveProfile: String { profile ?? model.displayedProfileID }
    private var activeSelectedBinding: Binding<RemoteKey> { selectedKeyBinding ?? $model.selectedKey }
    private var activeSelectedKey: RemoteKey { activeSelectedBinding.wrappedValue }

    private var diagram: RemoteDiagram {
        RemoteDiagram(selected: activeSelectedBinding,
                      flashing: model.lastPressedKey,
                      connected: model.connected,
                      model: model.remoteModel)
    }

    private func resolution(_ key: RemoteKey) -> SlotResolution {
        SlotResolver.resolve(config: model.config, profile: effectiveProfile, key: key, slot: layer.slot)
    }

    var body: some View {
        content
            .focusable()
            .focusEffectDisabled()   // 键盘方向键选键保留；不画系统蓝色焦点框（验收问题 3）
            .onMoveCommand { dir in
                let next = L.next(after: activeSelectedKey, direction: dir)
                if reduceMotion {
                    activeSelectedBinding.wrappedValue = next
                } else {
                    withAnimation(Motion.select) { activeSelectedBinding.wrappedValue = next }
                }
            }
            .accessibilityLabel("遥控器示意图")
    }

    @ViewBuilder
    private var content: some View {
        if showsAnnotations {
            let labels = L.labels(model: model.remoteModel)
            let selected = activeSelectedKey
            let sources = Dictionary(uniqueKeysWithValues: labels.map { ($0.key, resolution($0.key)) })
            ZStack(alignment: .topLeading) {
                Canvas { ctx, _ in
                    for l in labels {
                        var p = Path()
                        p.move(to: CGPoint(x: l.labelX, y: l.labelY))
                        p.addLine(to: CGPoint(x: l.elbowX, y: l.labelY))
                        p.addLine(to: l.end)
                        let isSel = l.key == selected
                        let src = sources[l.key]?.source ?? .unset
                        let dashed = src == .inherited || src == .unset
                        ctx.stroke(p, with: .color(isSel ? Palette.accent(colorScheme) : Color(nsColor: .tertiaryLabelColor)),
                                   style: StrokeStyle(lineWidth: isSel ? 1.4 : 0.8, dash: dashed ? [3, 3] : []))
                    }
                }
                .frame(width: L.stage.width, height: L.stage.height)
                .allowsHitTesting(false)

                diagram
                    .frame(width: 180, height: 480)
                    .offset(x: L.diagramOrigin.x, y: L.diagramOrigin.y)

                ForEach(labels, id: \.key) { l in
                    labelView(l, resolution: sources[l.key] ?? SlotResolution(action: nil, source: .unset),
                              selected: l.key == selected)
                }
            }
            .frame(width: L.stage.width, height: L.stage.height, alignment: .topLeading)
            .scaleEffect(scale, anchor: .topLeading)
            .frame(width: L.stage.width * scale, height: L.stage.height * scale, alignment: .topLeading)
        } else {
            diagram
                .frame(width: 180 * L.narrowScale, height: 480 * L.narrowScale)
        }
    }

    private func labelView(_ l: L.Label, resolution r: SlotResolution, selected: Bool) -> some View {
        let alignment: HorizontalAlignment = l.side == .left ? .trailing : .leading
        let isOverride = effectiveProfile != "global" && r.source == .appOverride
        let isUnset = r.source == .unset || r.action == nil || r.action == Action.none
        let accent = Palette.accent(colorScheme)
        let amber = Palette.overrideAmber(colorScheme)
        let action = Text(isUnset ? "未设置" : ActionSummary.describe(r.action))
            .font(.system(size: 11.5, weight: selected ? .semibold : .medium))
            .foregroundStyle(isUnset ? Palette.unsetInk(colorScheme) : Palette.onSurface(colorScheme))
        return VStack(alignment: alignment, spacing: 1) {
            HStack(spacing: 4) {
                if l.side == .left && isOverride {
                    Circle().fill(amber).frame(width: 6, height: 6)
                }
                Text(KeyDisplay.name(l.key))
                    .font(.system(size: 10, weight: selected ? .semibold : .medium))
                    .foregroundStyle(selected ? accent : Palette.onSurfaceMuted(colorScheme))
                    .lineLimit(1)
                if l.side == .right && isOverride {
                    Circle().fill(amber).frame(width: 6, height: 6)
                }
            }
            action
                .lineLimit(1)
                .truncationMode(.tail)
        }
        .padding(.horizontal, 7)
        .padding(.vertical, 3)
        .frame(width: 146, alignment: l.side == .left ? .trailing : .leading)
        .background(
            RoundedRectangle(cornerRadius: 7, style: .continuous)
                .fill(selected
                      ? accent.opacity(colorScheme == .dark ? 0.22 : 0.11)
                      : (colorScheme == .dark ? Color.white.opacity(0.06) : Color.white.opacity(0.90)))
        )
        .overlay(
            RoundedRectangle(cornerRadius: 7, style: .continuous)
                .stroke(selected ? accent : Color(nsColor: .separatorColor).opacity(0.75),
                        lineWidth: selected ? 1.35 : 0.85)
        )
        .contentShape(Rectangle())
        .onTapGesture {
            if reduceMotion { activeSelectedBinding.wrappedValue = l.key } else {
                withAnimation(Motion.select) { activeSelectedBinding.wrappedValue = l.key }
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(L.accessibilityText(key: l.key, layer: layer, resolution: r,
                                                profile: effectiveProfile))
        .accessibilityAddTraits(.isButton)
        .fixedSize(horizontal: false, vertical: true)
        .alignmentGuide(.top) { d in d[VerticalAlignment.center] - l.labelY }
        .alignmentGuide(.leading) { d in
            l.side == .left ? d[.trailing] - l.labelX : -l.labelX
        }
    }
}
