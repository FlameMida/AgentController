import AppKit
import SwiftUI

// MARK: - 全局设计常量（HIG 对齐：统一间距 / 圆角 / 动效，消灭散落的魔法数字）

/// 间距体系：页面 24 / 组间 20 / 组内 10 / 行内 14×8。
enum Spacing {
    /// 页面内容四周留白
    static let page: CGFloat = 24
    /// 分组（卡片）之间的垂直距离
    static let section: CGFloat = 20
    /// 组内元素间距（图标与文字、标题与卡片）
    static let intra: CGFloat = 10
    /// 行左右内边距
    static let rowH: CGFloat = 14
    /// 行上下内边距
    static let rowV: CGFloat = 8
    /// 表单行最小高度
    static let rowMinHeight: CGFloat = 38
    /// 卡片内自由布局的内边距
    static let cardPadding: CGFloat = 14
    /// sheet / 浮层容器的内边距
    static let sheetPadding: CGFloat = 20
}

/// 圆角体系：小微章 6 / 控件徽标 7 / 卡片 10 / HUD 12 / 浮层 16。
/// 原型色板（index.html :root / [data-theme=dark]）中需要固定取值的颜色。
/// 选中态文字与单选圈用原型 --accent：浅 #0a66ff、深 #3d8bff。系统强调色在深色玻璃侧栏上
/// 解析为偏暗的蓝（实测约 #0a60ff），在 14% 白选中底上几乎看不清。
/// 原型 .disc 展开组：三角 .15s 旋转，内容直接显隐（CSS display 切换，无高度动画）。
/// 替代系统 DisclosureGroup：后者在 macOS 上展开时做高度 + 透明度过渡，带动外层重排
/// （通用页「触发阈值」抖动闪烁、映射页检查器整体上移）。这里结构固定、只向下增长，
/// 内容插入不参与任何动画；标签行高度两态一致，上方布局不动。
struct PrototypeDisclosure<Label: View, Content: View>: View {
    @Binding var isExpanded: Bool
    @ViewBuilder var content: () -> Content
    @ViewBuilder var label: () -> Label

    init(isExpanded: Binding<Bool>, @ViewBuilder content: @escaping () -> Content,
         @ViewBuilder label: @escaping () -> Label) {
        self._isExpanded = isExpanded
        self.content = content
        self.label = label
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Button {
                var t = Transaction()
                t.disablesAnimations = true
                withTransaction(t) { isExpanded.toggle() }
            } label: {
                HStack(spacing: 6) {
                    Image(systemName: "chevron.right")
                        .font(.system(size: 10, weight: .semibold))
                        .foregroundStyle(.secondary)
                        .rotationEffect(.degrees(isExpanded ? 90 : 0))
                        .animation(.easeOut(duration: 0.15), value: isExpanded)
                        .frame(width: 12, height: 12)
                    label()
                    Spacer(minLength: 0)
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityAddTraits(.isButton)
            .accessibilityValue(isExpanded ? "已展开" : "已收起")
            if isExpanded {
                content()
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .transition(.identity)
                    .transaction { $0.animation = nil }
            }
        }
        .frame(maxWidth: .infinity, alignment: .topLeading)
    }
}

enum Palette {
    /// 主强调蓝（DESIGN.md primary）：浅 #0066D6、深 #3D8BFF。仅限当前选中键、焦点环与主操作按钮。
    static func primary(_ scheme: ColorScheme) -> Color {
        scheme == .dark
            ? Color(.sRGB, red: 0x3D / 255.0, green: 0x8B / 255.0, blue: 1.0, opacity: 1)
            : Color(.sRGB, red: 0x00 / 255.0, green: 0x66 / 255.0, blue: 0xD6 / 255.0, opacity: 1)
    }

    /// 兼容旧调用方别名，统一指向 V1 主强调蓝。
    static func accent(_ scheme: ColorScheme) -> Color { primary(scheme) }

    /// 主操作悬停蓝（DESIGN.md primary-hover）：浅 #0052AD、深 #5CA0FF。
    static func primaryHover(_ scheme: ColorScheme) -> Color {
        scheme == .dark
            ? Color(.sRGB, red: 0x5C / 255.0, green: 0xA0 / 255.0, blue: 1.0, opacity: 1)
            : Color(.sRGB, red: 0x00 / 255.0, green: 0x52 / 255.0, blue: 0xAD / 255.0, opacity: 1)
    }

    /// 场景专属覆盖暖琥珀（DESIGN.md tertiary / warning）：浅 #B45309、深 #F59E0B。
    static func overrideAmber(_ scheme: ColorScheme) -> Color {
        scheme == .dark
            ? Color(.sRGB, red: 0xF5 / 255.0, green: 0x9E / 255.0, blue: 0x0B / 255.0, opacity: 1)
            : Color(.sRGB, red: 0xB4 / 255.0, green: 0x53 / 255.0, blue: 0x09 / 255.0, opacity: 1)
    }

    /// 未设置槽位灰（DESIGN.md unset-ink）：浅 #6E6E73、深 #8E8E93。
    static func unsetInk(_ scheme: ColorScheme) -> Color {
        scheme == .dark
            ? Color(.sRGB, red: 0x8E / 255.0, green: 0x8E / 255.0, blue: 0x93 / 255.0, opacity: 1)
            : Color(.sRGB, red: 0x6E / 255.0, green: 0x6E / 255.0, blue: 0x73 / 255.0, opacity: 1)
    }

    /// 常规表面主文字色（DESIGN.md on-surface / on-glass-dark）：浅 #1D1D1F、深 #F8FAFC。
    static func onSurface(_ scheme: ColorScheme) -> Color {
        scheme == .dark ? onGlassDark : Color(.sRGB, red: 0x1D / 255.0, green: 0x1D / 255.0, blue: 0x1F / 255.0, opacity: 1)
    }

    /// 常规表面次级文字色（DESIGN.md on-surface-muted / on-glass-dark-muted）：浅 #52525B、深 #CBD5E1。
    static func onSurfaceMuted(_ scheme: ColorScheme) -> Color {
        scheme == .dark ? onGlassDarkMuted : Color(.sRGB, red: 0x52 / 255.0, green: 0x52 / 255.0, blue: 0x5B / 255.0, opacity: 1)
    }

    /// 成功态绿（DESIGN.md success）：浅 #15803D、深 #22C55E。
    static func success(_ scheme: ColorScheme) -> Color {
        scheme == .dark
            ? Color(.sRGB, red: 0x22 / 255.0, green: 0xC5 / 255.0, blue: 0x5E / 255.0, opacity: 1)
            : Color(.sRGB, red: 0x15 / 255.0, green: 0x80 / 255.0, blue: 0x3D / 255.0, opacity: 1)
    }

    /// 警告态琥珀（DESIGN.md warning）：浅 #B45309、深 #F59E0B。
    static func warning(_ scheme: ColorScheme) -> Color { overrideAmber(scheme) }

    /// 错误态红（DESIGN.md error）：浅 #B91C1C、深 #EF4444。
    static func error(_ scheme: ColorScheme) -> Color {
        scheme == .dark
            ? Color(.sRGB, red: 0xEF / 255.0, green: 0x44 / 255.0, blue: 0x44 / 255.0, opacity: 1)
            : Color(.sRGB, red: 0xB9 / 255.0, green: 0x1C / 255.0, blue: 0x1C / 255.0, opacity: 1)
    }

    /// 高危/破坏操作红别名（与 error 同源）。
    static func danger(_ scheme: ColorScheme) -> Color { error(scheme) }

    /// 恒暗黑曜石底色（DESIGN.md surface-glass-dark）：#161923。
    static let surfaceGlassDark = Color(.sRGB, red: 0x16 / 255.0, green: 0x19 / 255.0, blue: 0x23 / 255.0, opacity: 1)
    /// 恒暗面板主文字（DESIGN.md on-glass-dark）：#F8FAFC。
    static let onGlassDark = Color(.sRGB, red: 0xF8 / 255.0, green: 0xFA / 255.0, blue: 0xFC / 255.0, opacity: 1)
    /// 恒暗面板次级文字（DESIGN.md on-glass-dark-muted）：#CBD5E1。
    static let onGlassDarkMuted = Color(.sRGB, red: 0xCB / 255.0, green: 0xD5 / 255.0, blue: 0xE1 / 255.0, opacity: 1)
    /// 恒暗面板内框发丝线：#272D3F。
    static let glassDarkBorder = Color(.sRGB, red: 0x27 / 255.0, green: 0x2D / 255.0, blue: 0x3F / 255.0, opacity: 1)
    /// 高危按住 3.0s 填满红（DESIGN.md danger-fill）：#DC2626。
    static let dangerFill = Color(.sRGB, red: 0xDC / 255.0, green: 0x26 / 255.0, blue: 0x26 / 255.0, opacity: 1)

    /// 原型 --line2（单选圈未选中描边）：浅 #D2D2D7、深 #48484E。
    static func line2(_ scheme: ColorScheme) -> Color {
        scheme == .dark
            ? Color(.sRGB, red: 0x48 / 255.0, green: 0x48 / 255.0, blue: 0x4E / 255.0, opacity: 1)
            : Color(.sRGB, red: 0xD2 / 255.0, green: 0xD2 / 255.0, blue: 0xD7 / 255.0, opacity: 1)
    }
}

/// 原型 .rdo：14×14 圆，未选 1.5 描边 --line2；选中 4.5 粗 --accent 环（内留 5 的空心）。
struct RadioDot: View {
    let on: Bool
    @Environment(\.colorScheme) private var colorScheme
    var body: some View {
        Circle()
            .strokeBorder(on ? Palette.accent(colorScheme) : Palette.line2(colorScheme),
                          lineWidth: on ? 4.5 : 1.5)
            .frame(width: 14, height: 14)
            .accessibilityHidden(true)
    }
}

enum Radius {
    static let xs: CGFloat = 5
    static let sm: CGFloat = 7
    static let md: CGFloat = 10
    static let lg: CGFloat = 14
    static let xl: CGFloat = 20
    static let full: CGFloat = 9999

    static let small: CGFloat = 6
    static let badge: CGFloat = sm
    static let card: CGFloat = lg
    static let hud: CGFloat = 12
    static let overlay: CGFloat = xl
}

/// 动效体系：浮层弹入用 spring，选中/焦点切换用 0.15s 缓动；
/// AppKit 侧（NSAnimationContext）淡入/淡出统一走这两个时长。
enum Motion {
    static let overlay = Animation.spring(response: 0.3, dampingFraction: 0.85)
    static let select = Animation.easeInOut(duration: 0.15)
    static let focus = Animation.easeInOut(duration: 0.2)
    static let fadeInDuration: TimeInterval = 0.18
    static let fadeOutDuration: TimeInterval = 0.2
    /// 微提示出现 / 退场（「已保存」一类 toast）
    static let quickFade = Animation.easeIn(duration: 0.1)
    static let toastFade = Animation.easeOut(duration: 0.4)
    /// 实时电平表刷新
    static let meter = Animation.linear(duration: 0.08)
}

/// 每页统一的大标题 + 副标题（复刻系统设置左对齐版式）。
/// 标题行可带右侧附件（如「已保存」「识别按键」），副标题单独一行占满宽度，
/// 不被右侧按钮挤压（spec「短标签不断行与标题区排版」）。
struct PageHeader<Accessory: View>: View {
    let title: String
    let subtitle: String?
    let accessory: Accessory

    init(title: String, subtitle: String?, @ViewBuilder accessory: () -> Accessory) {
        self.title = title
        self.subtitle = subtitle
        self.accessory = accessory()
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 3) {
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                Text(title).font(.title2.weight(.semibold)).noWrap()
                accessory
            }
            if let subtitle {
                Text(subtitle)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }
}

extension PageHeader where Accessory == EmptyView {
    init(title: String, subtitle: String?) {
        self.init(title: title, subtitle: subtitle) { EmptyView() }
    }
}

// MARK: - 玻璃表面（macOS 26 液态玻璃 + 回退）
//
// 玻璃判断的唯一落点：窗体不各自判断系统版本（spec「macOS 26 液态玻璃与回退」）。
// 侧栏与工具栏交给系统（NavigationSplitView + 桥接工具栏），这里只处理需要手工上材质的表面。

enum GlassKind {
    case sheet, panel, overlay, darkOverlay
}

enum GlassAppearance: Equatable {
    case liquidGlass, material, opaque, opaqueDark
}

enum GlassSurface {
    /// 仅隐藏的 --snapshot 模式使用：CI runner 默认开启「降低透明度」，
    /// 置 true 后按未开启处理，以便截到玻璃外观。产品路径永不设置。
    nonisolated(unsafe) static var snapshotIgnoresReduceTransparency = false

    /// 外观选择规则（纯函数）：降低透明度时恒暗表面退化为不透明黑曜石 #161923（.opaqueDark），
    /// 其余表面退化为不透明窗口底（.opaque）；有玻璃 API 用液态玻璃；
    /// 否则菜单栏旧面板保持不透明，其余用 material。
    static func appearance(kind: GlassKind, glassAvailable: Bool, reduceTransparency: Bool) -> GlassAppearance {
        if reduceTransparency && !snapshotIgnoresReduceTransparency {
            return kind == .darkOverlay ? .opaqueDark : .opaque
        }
        if glassAvailable { return .liquidGlass }
        return kind == .panel ? .opaque : .material
    }

    /// 运行时是否可用液态玻璃：需要 Swift 6.2（Xcode 26 SDK）编译且运行在 macOS 26+。
    static var glassAvailable: Bool {
        #if compiler(>=6.2)
        if #available(macOS 26, *) { return true }
        #endif
        return false
    }

    static func selfCheck() -> Bool {
        let ctx = TestContext(suite: "ui")
        selfCheck(into: ctx)
        return ctx.failedCount == 0
    }

    static func selfCheck(into ctx: TestContext) {
        func check(_ cond: Bool, _ msg: String, file: StaticString = #filePath, line: UInt = #line) {
            ctx.expect(cond, "GlassSurface: \(msg)", file: file, line: line)
        }
        check(appearance(kind: .overlay, glassAvailable: true, reduceTransparency: false) == .liquidGlass,
              "overlay + glass = liquidGlass")
        check(appearance(kind: .darkOverlay, glassAvailable: true, reduceTransparency: false) == .liquidGlass,
              "darkOverlay + glass = liquidGlass")
        check(appearance(kind: .darkOverlay, glassAvailable: false, reduceTransparency: false) == .material,
              "darkOverlay fallback = material")
        check(appearance(kind: .darkOverlay, glassAvailable: true, reduceTransparency: true) == .opaqueDark,
              "darkOverlay + reduceTransparency (glass) = opaqueDark")
        check(appearance(kind: .darkOverlay, glassAvailable: false, reduceTransparency: true) == .opaqueDark,
              "darkOverlay + reduceTransparency (no glass) = opaqueDark")
        check(appearance(kind: .sheet, glassAvailable: false, reduceTransparency: false) == .material,
              "sheet fallback = material")
        check(appearance(kind: .panel, glassAvailable: false, reduceTransparency: false) == .opaque,
              "panel fallback = opaque")
        for kind in [GlassKind.sheet, .panel, .overlay] {
            for glass in [true, false] {
                check(appearance(kind: kind, glassAvailable: glass, reduceTransparency: true) == .opaque,
                      "reduceTransparency = opaque (\(kind), glass=\(glass))")
            }
        }
        check(Radius.card == 14 && Radius.overlay == 20 && Radius.md == 10 && Radius.sm == 7,
              "DESIGN.md V1 圆角令牌")
    }
}

/// 实时监听 macOS 辅助功能「降低透明度」设置变化，确保无边框浮动 NSPanel 也能立即跟随系统透明度开关切换。
@MainActor
final class SystemTransparencyObserver: ObservableObject {
    static let shared = SystemTransparencyObserver()

    @Published private(set) var reduceTransparency: Bool

    private var observer: NSObjectProtocol?

    private init() {
        self.reduceTransparency = NSWorkspace.shared.accessibilityDisplayShouldReduceTransparency
        self.observer = NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.accessibilityDisplayOptionsDidChangeNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated {
                guard let self else { return }
                let next = NSWorkspace.shared.accessibilityDisplayShouldReduceTransparency
                if self.reduceTransparency != next {
                    self.reduceTransparency = next
                }
            }
        }
    }

    deinit {
        if let observer {
            NSWorkspace.shared.notificationCenter.removeObserver(observer)
        }
    }
}

/// 四种外观只改背景与边框，不改 padding / frame，保证信息、布局与命中区一致。
private struct GlassSurfaceModifier<S: Shape>: ViewModifier {
    let kind: GlassKind
    let shape: S
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency
    @ObservedObject private var systemTransparency = SystemTransparencyObserver.shared

    private var effectiveReduceTransparency: Bool {
        reduceTransparency || systemTransparency.reduceTransparency
    }

    func body(content: Content) -> some View {
        switch GlassSurface.appearance(kind: kind,
                                       glassAvailable: GlassSurface.glassAvailable,
                                       reduceTransparency: effectiveReduceTransparency) {
        case .liquidGlass:
            if kind == .darkOverlay {
                darkLiquidGlass(content)
            } else {
                liquidGlass(content)
            }
        case .material:
            if kind == .darkOverlay {
                content
                    .background(.ultraThinMaterial, in: shape)
                    .background(Palette.surfaceGlassDark.opacity(0.62), in: shape)
                    .overlay(shape.stroke(Color.white.opacity(0.16), lineWidth: 0.75))
            } else {
                content
                    .background(.regularMaterial, in: shape)
            }
        case .opaque:
            content
                .background(Color(nsColor: .windowBackgroundColor), in: shape)
                .overlay(shape.stroke(Color(nsColor: .separatorColor)))
        case .opaqueDark:
            content
                .background(Palette.surfaceGlassDark, in: shape)
                .overlay(shape.stroke(Palette.glassDarkBorder, lineWidth: 1))
        }
    }

    @ViewBuilder
    private func liquidGlass(_ content: Content) -> some View {
        #if compiler(>=6.2)
        if #available(macOS 26, *) {
            content.glassEffect(.regular, in: shape)
        } else {
            content.background(.regularMaterial, in: shape)
        }
        #else
        content.background(.regularMaterial, in: shape)
        #endif
    }

    @ViewBuilder
    private func darkLiquidGlass(_ content: Content) -> some View {
        #if compiler(>=6.2)
        if #available(macOS 26, *) {
            // 直接使用原生 .glassEffect(.regular.tint(...)) 渲染通透的暗色液态玻璃，
            // 不叠高不透明底框与多余实线描边，保留原生折射高光且实时跟随系统透明度开关。
            content
                .glassEffect(.regular.tint(Palette.surfaceGlassDark.opacity(0.28)), in: shape)
        } else {
            content
                .background(.ultraThinMaterial, in: shape)
                .background(Palette.surfaceGlassDark.opacity(0.62), in: shape)
                .overlay(shape.stroke(Color.white.opacity(0.16), lineWidth: 0.75))
        }
        #else
        content
            .background(.ultraThinMaterial, in: shape)
            .background(Palette.surfaceGlassDark.opacity(0.62), in: shape)
            .overlay(shape.stroke(Color.white.opacity(0.16), lineWidth: 0.75))
        #endif
    }
}

/// 浮层阴影修饰器：在原生 macOS 26 液态玻璃开启时交由 .glassEffect 自身渲染物理景深，
/// 避免叠加 SwiftUI .shadow 导致玻璃发浑或在无边框 NSPanel 上出现矩形暗色杂边；
/// 回退材质或开启系统「降低透明度」时恢复常规投影层次。
private struct GlassOverlayShadowModifier: ViewModifier {
    let color: Color
    let radius: CGFloat
    let y: CGFloat
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency
    @ObservedObject private var systemTransparency = SystemTransparencyObserver.shared

    func body(content: Content) -> some View {
        let appearance = GlassSurface.appearance(
            kind: .darkOverlay,
            glassAvailable: GlassSurface.glassAvailable,
            reduceTransparency: reduceTransparency || systemTransparency.reduceTransparency
        )
        if appearance == .liquidGlass {
            content
        } else {
            content.shadow(color: color, radius: radius, y: y)
        }
    }
}

private struct GlassSheetBackgroundModifier: ViewModifier {
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency
    @ObservedObject private var systemTransparency = SystemTransparencyObserver.shared

    func body(content: Content) -> some View {
        switch GlassSurface.appearance(kind: .sheet,
                                       glassAvailable: GlassSurface.glassAvailable,
                                       reduceTransparency: reduceTransparency || systemTransparency.reduceTransparency) {
        case .liquidGlass:
            // 系统 sheet 在 macOS 26 自带玻璃
            content
        case .material:
            content.presentationBackground(.regularMaterial)
        case .opaque:
            content.presentationBackground(Color(nsColor: .windowBackgroundColor))
        case .opaqueDark:
            content.presentationBackground(Palette.surfaceGlassDark)
        }
    }
}

/// 窗内卡片底（原型 .group / .rpanel）：玻璃开启时为半透明白（浅 62% / 深 5%），透出半透明窗底；
/// 否则为系统控件底色（原版不透明外观）。
private struct CardBackgroundModifier<S: Shape>: ViewModifier {
    let shape: S
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency
    @ObservedObject private var systemTransparency = SystemTransparencyObserver.shared

    func body(content: Content) -> some View {
        let glass = GlassSurface.appearance(kind: .panel, glassAvailable: GlassSurface.glassAvailable,
                                            reduceTransparency: reduceTransparency || systemTransparency.reduceTransparency) == .liquidGlass
        content.background(glass
                           ? Color.white.opacity(colorScheme == .dark ? 0.05 : 0.62)
                           : Color(nsColor: .controlBackgroundColor),
                           in: shape)
    }
}

extension View {
    /// 窗内卡片底，见 CardBackgroundModifier。
    func cardBackground<S: Shape>(in shape: S) -> some View {
        modifier(CardBackgroundModifier(shape: shape))
    }

    /// 按 GlassSurface 规则给表面上玻璃 / 材质 / 不透明背景。
    func glassSurface<S: Shape>(_ kind: GlassKind, in shape: S) -> some View {
        modifier(GlassSurfaceModifier(kind: kind, shape: shape))
    }

    /// 浮层阴影：液态玻璃开启时交由原生 .glassEffect 景深阴影，回退态与降低透明度态保留显式投影。
    func glassOverlayShadow(color: Color = .black.opacity(0.32), radius: CGFloat = 20, y: CGFloat = 8) -> some View {
        modifier(GlassOverlayShadowModifier(color: color, radius: radius, y: y))
    }

    /// sheet 背景：macOS 26 交给系统玻璃，回退时用材质或不透明窗口背景。
    func glassSheetBackground() -> some View {
        modifier(GlassSheetBackgroundModifier())
    }

    /// 短标签不在词中断行（「已保存」「识别按键」「电量 82%」）。
    func noWrap() -> some View {
        lineLimit(1).fixedSize(horizontal: true, vertical: false)
    }
}

// MARK: - 页内横幅

/// 统一的状态横幅：线条图标（非填充、非 emoji）+ 标题（可换行，左缘对齐文字列）+ 可选按钮。
struct StatusBanner: View {
    enum Kind { case warning, error, info }

    let kind: Kind
    let title: String
    /// 可选补充说明：与标题同行显示，标题加粗、说明常规字重（「标题 · 说明」）。
    let detail: String?
    /// 可选自定义 SF Symbol 覆盖默认图标（如 Secure Input 使用 `lock.shield`）。
    let customSymbol: String?
    let actionTitle: String?
    let action: (() -> Void)?

    init(kind: Kind, title: String, detail: String? = nil, symbol: String? = nil,
         actionTitle: String? = nil, action: (() -> Void)? = nil) {
        self.kind = kind
        self.title = title
        self.detail = detail
        self.customSymbol = symbol
        self.actionTitle = actionTitle
        self.action = action
    }

    private var symbol: String {
        if let customSymbol, !customSymbol.isEmpty { return customSymbol }
        switch kind {
        case .warning: return "exclamationmark.triangle"
        case .error:   return "xmark.octagon"
        case .info:    return "info.circle"
        }
    }

    private var tint: Color {
        switch kind {
        case .warning: return .orange
        case .error:   return .red
        case .info:    return .accentColor
        }
    }

    private var message: Text {
        if let detail, !detail.isEmpty {
            return Text("\(Text(title).bold()) · \(detail)")
        }
        return Text(title)
    }

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 8) {
            Image(systemName: symbol)
                .foregroundStyle(tint)
                .accessibilityHidden(true)
            message
                .font(.callout)
                .frame(maxWidth: .infinity, alignment: .leading)
                .fixedSize(horizontal: false, vertical: true)
            if let actionTitle, let action {
                Button(actionTitle, action: action)
                    .controlSize(.small)
                    .noWrap()
            }
        }
        .padding(.horizontal, Spacing.cardPadding)
        .padding(.vertical, Spacing.rowV + 2)
        .glassSurface(.overlay, in: RoundedRectangle(cornerRadius: Radius.card))
        .overlay(RoundedRectangle(cornerRadius: Radius.card)
            .fill(tint.opacity(0.10))
            .allowsHitTesting(false))
        .accessibilityElement(children: .combine)
    }
}

// MARK: - 玻璃按钮

/// 原型 glass-on .btn：胶囊玻璃按钮。玻璃开启时用系统 .glass 样式，否则保持 .bordered（原版外观）。
private struct GlassButtonModifier: ViewModifier {
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency
    @ObservedObject private var systemTransparency = SystemTransparencyObserver.shared

    func body(content: Content) -> some View {
        let glass = GlassSurface.appearance(kind: .panel, glassAvailable: GlassSurface.glassAvailable,
                                            reduceTransparency: reduceTransparency || systemTransparency.reduceTransparency) == .liquidGlass
        #if compiler(>=6.2)
        if glass, #available(macOS 26, *) {
            content.buttonStyle(.glass)
        } else {
            content.buttonStyle(.bordered)
        }
        #else
        content.buttonStyle(.bordered)
        #endif
    }
}

extension View {
    /// 胶囊玻璃按钮，见 GlassButtonModifier。
    func glassButton() -> some View { modifier(GlassButtonModifier()) }
}
