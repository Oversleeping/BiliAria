import SwiftUI

/// 骨架屏呼吸动画：灰色占位块在 0.45~1.0 透明度之间往复。
extension View {
    func skeletonPulse() -> some View {
        modifier(SkeletonPulseModifier())
    }
}

private struct SkeletonPulseModifier: ViewModifier {
    @State private var dimmed = false

    func body(content: Content) -> some View {
        content
            .opacity(dimmed ? 0.45 : 1)
            .onAppear {
                withAnimation(.easeInOut(duration: 0.85).repeatForever(autoreverses: true)) {
                    dimmed = true
                }
            }
    }
}

struct SkeletonBlock: View {
    var height: CGFloat
    var cornerRadius: CGFloat = 4

    var body: some View {
        RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
            .fill(Color.secondary.opacity(0.16))
            .frame(height: height)
    }
}

/// 推荐 / 热门 / 榜单信息流骨架：封面块 + 两条标题 + 一条元信息。
struct FeedSkeletonView: View {
    var rows = 7

    var body: some View {
        VStack(spacing: 0) {
            ForEach(0..<rows, id: \.self) { index in
                HStack(alignment: .top, spacing: FeedMetrics.coverSpacing) {
                    SkeletonBlock(height: 82, cornerRadius: 12)
                        .frame(width: FeedMetrics.coverWidth)
                    VStack(alignment: .leading, spacing: 7) {
                        SkeletonBlock(height: 13)
                        SkeletonBlock(height: 13)
                            .padding(.trailing, 56)
                        SkeletonBlock(height: 10)
                            .padding(.trailing, 110)
                    }
                    .padding(.top, 2)
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
                .padding(.horizontal, FeedMetrics.rowLeading)
                .padding(.vertical, 10)

                if index < rows - 1 {
                    Divider()
                        .padding(.leading, FeedMetrics.separatorLeading)
                }
            }
        }
        .skeletonPulse()
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}

/// 榜单行骨架：名次块 + 小封面 + 文案条。
struct RankingSkeletonView: View {
    var rows = 4

    var body: some View {
        VStack(spacing: 0) {
            ForEach(0..<rows, id: \.self) { index in
                HStack(alignment: .center, spacing: 8) {
                    SkeletonBlock(height: 16)
                        .frame(width: 16)
                    SkeletonBlock(height: 66, cornerRadius: 10)
                        .frame(width: 118)
                    VStack(alignment: .leading, spacing: 6) {
                        SkeletonBlock(height: 12)
                        SkeletonBlock(height: 12)
                            .padding(.trailing, 48)
                        SkeletonBlock(height: 9)
                            .padding(.trailing, 110)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
                .padding(.vertical, 8)

                if index < rows - 1 {
                    Divider()
                        .padding(.leading, RankingRow.separatorLeading)
                }
            }
        }
        .skeletonPulse()
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}

/// 动态流骨架：头像 + 作者条 + 正文条 + 媒体块。
struct DynamicSkeletonView: View {
    var rows = 4

    var body: some View {
        VStack(spacing: 0) {
            ForEach(0..<rows, id: \.self) { index in
                VStack(alignment: .leading, spacing: 10) {
                    HStack(spacing: 8) {
                        SkeletonBlock(height: 38, cornerRadius: 19)
                            .frame(width: 38)
                        VStack(alignment: .leading, spacing: 6) {
                            SkeletonBlock(height: 12)
                                .frame(width: 110)
                            SkeletonBlock(height: 9)
                                .frame(width: 64)
                        }
                    }
                    SkeletonBlock(height: 12)
                    SkeletonBlock(height: 12)
                        .padding(.trailing, 80)
                    SkeletonBlock(height: 12)
                        .padding(.trailing, 160)
                    SkeletonBlock(height: 84, cornerRadius: 12)
                }
                .padding(.horizontal, 12)
                .padding(.vertical, 12)

                if index < rows - 1 {
                    Divider()
                        .padding(.leading, 60)
                }
            }
        }
        .skeletonPulse()
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}

/// 评论 / 回复列表骨架：头像 + 作者条 + 两行正文。
struct CommentSkeletonView: View {
    var rows = 3

    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            ForEach(0..<rows, id: \.self) { _ in
                HStack(alignment: .top, spacing: 10) {
                    SkeletonBlock(height: 36, cornerRadius: 18)
                        .frame(width: 36)
                    VStack(alignment: .leading, spacing: 7) {
                        SkeletonBlock(height: 10)
                            .frame(width: 96)
                        SkeletonBlock(height: 12)
                        SkeletonBlock(height: 12)
                            .padding(.trailing, 72)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
            }
        }
        .skeletonPulse()
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}
