import SwiftUI

enum AdaptiveMetrics {
    static let readableMaxWidth: CGFloat = 860
    static let wideMaxWidth: CGFloat = 960
    static let gridCardMinWidth: CGFloat = 300
}

private struct ReadableWidthModifier: ViewModifier {
    @Environment(\.horizontalSizeClass) private var sizeClass
    let maxWidth: CGFloat

    func body(content: Content) -> some View {
        if sizeClass == .regular {
            content
                .frame(maxWidth: maxWidth)
                .frame(maxWidth: .infinity)
        } else {
            content
        }
    }
}

extension View {
    /// iPad 常规宽度下限制内容最大宽度并居中，手机（compact）保持不变。
    func readableWidth(_ maxWidth: CGFloat = AdaptiveMetrics.readableMaxWidth) -> some View {
        modifier(ReadableWidthModifier(maxWidth: maxWidth))
    }
}
