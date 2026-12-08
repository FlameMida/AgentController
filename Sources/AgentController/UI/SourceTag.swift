import SwiftUI

/// App 场景中槽位来源标签：「场景专属」（暖琥珀 6px 点 + 琥珀胶囊）/「继承全局」（中性虚线描边胶囊）。
/// 严守 DESIGN.md 统一配色原则：系统蓝仅用于选中态，场景覆盖使用暖琥珀。
struct SourceTag: View {
    nonisolated static let usesAmberOverrideTint = true
    let source: SlotSource
    let profile: String
    @Environment(\.colorScheme) private var colorScheme

    init(source: SlotSource, profile: String) {
        self.source = source
        self.profile = profile
    }

    var body: some View {
        if profile == "global" || source == .unset {
            EmptyView()
        } else if source == .appOverride {
            let amber = Palette.overrideAmber(colorScheme)
            HStack(spacing: 4) {
                Circle().fill(amber).frame(width: 6, height: 6)
                Text("场景专属")
                    .font(.caption2.weight(.medium))
                    .foregroundStyle(amber)
            }
            .padding(.horizontal, 6)
            .padding(.vertical, 1)
            .background(Capsule().fill(amber.opacity(0.14)))
            .lineLimit(1)
            .fixedSize()
            .accessibilityLabel("场景专属覆盖")
        } else {
            Text("继承全局")
                .font(.caption2)
                .foregroundStyle(.secondary)
                .padding(.horizontal, 6)
                .padding(.vertical, 1)
                .overlay(Capsule().strokeBorder(Color.secondary.opacity(0.6),
                                                style: StrokeStyle(lineWidth: 1, dash: [3, 2])))
                .lineLimit(1)
                .fixedSize()
                .accessibilityLabel("继承全局")
        }
    }
}
