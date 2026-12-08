import SwiftUI

// MARK: - 统一 sheet 骨架（V1 扩展可选 headerLeading 图标与 headerBadge 同行徽标）

/// 标题 + 可选前置图标 + 可选同行徽标 + 可选副标题 + 可选右上角关闭、正文、底部操作区；背景走 `glassSheetBackground()`。
/// 宽高不在骨架里定，由各调用方原样保留。底部左侧说明与 `Spacer` 由调用方放，主按钮在最右。
struct SheetScaffold<HeaderLeading: View, HeaderBadge: View, Content: View, Footer: View>: View {
    let title: String
    let subtitle: String?
    let onClose: (() -> Void)?
    let closeHelp: String
    let headerLeading: HeaderLeading
    let headerBadge: HeaderBadge
    let content: Content
    let footer: Footer

    init(title: String,
         subtitle: String?,
         onClose: (() -> Void)?,
         closeHelp: String = "关闭",
         @ViewBuilder headerLeading: () -> HeaderLeading,
         @ViewBuilder headerBadge: () -> HeaderBadge,
         @ViewBuilder content: () -> Content,
         @ViewBuilder footer: () -> Footer) {
        self.title = title
        self.subtitle = subtitle
        self.onClose = onClose
        self.closeHelp = closeHelp
        self.headerLeading = headerLeading()
        self.headerBadge = headerBadge()
        self.content = content()
        self.footer = footer()
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(alignment: .top, spacing: 10) {
                headerLeading
                VStack(alignment: .leading, spacing: 3) {
                    HStack(spacing: 8) {
                        Text(title)
                            .font(.headline)
                            .lineLimit(2)
                        headerBadge
                    }
                    if let subtitle {
                        Text(subtitle)
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
                Spacer(minLength: 8)
                if let onClose {
                    Button(action: onClose) {
                        Image(systemName: "xmark.circle.fill")
                            .font(.system(size: 16))
                            .foregroundStyle(.secondary)
                    }
                    .buttonStyle(.plain)
                    .keyboardShortcut(.cancelAction)
                    .help(closeHelp)
                    .accessibilityLabel("关闭")
                }
            }
            content
            HStack(spacing: 8) { footer }
        }
        .padding(Spacing.sheetPadding)
        .glassSheetBackground()
    }
}

extension SheetScaffold where HeaderLeading == EmptyView, HeaderBadge == EmptyView {
    init(title: String,
         subtitle: String?,
         onClose: (() -> Void)?,
         closeHelp: String = "关闭",
         @ViewBuilder content: () -> Content,
         @ViewBuilder footer: () -> Footer) {
        self.init(title: title,
                  subtitle: subtitle,
                  onClose: onClose,
                  closeHelp: closeHelp,
                  headerLeading: { EmptyView() },
                  headerBadge: { EmptyView() },
                  content: content,
                  footer: footer)
    }
}

extension SheetScaffold where HeaderLeading == EmptyView, HeaderBadge == EmptyView, Footer == EmptyView {
    init(title: String,
         subtitle: String?,
         onClose: (() -> Void)?,
         closeHelp: String = "关闭",
         @ViewBuilder content: () -> Content) {
        self.init(title: title,
                  subtitle: subtitle,
                  onClose: onClose,
                  closeHelp: closeHelp,
                  headerLeading: { EmptyView() },
                  headerBadge: { EmptyView() },
                  content: content,
                  footer: { EmptyView() })
    }
}

extension SheetScaffold where HeaderBadge == EmptyView {
    init(title: String,
         subtitle: String?,
         onClose: (() -> Void)?,
         closeHelp: String = "关闭",
         @ViewBuilder headerLeading: () -> HeaderLeading,
         @ViewBuilder content: () -> Content,
         @ViewBuilder footer: () -> Footer) {
        self.init(title: title,
                  subtitle: subtitle,
                  onClose: onClose,
                  closeHelp: closeHelp,
                  headerLeading: headerLeading,
                  headerBadge: { EmptyView() },
                  content: content,
                  footer: footer)
    }
}
