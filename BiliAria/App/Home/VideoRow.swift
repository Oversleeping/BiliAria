import SwiftUI

/// 封面右下角时长胶囊（X 式黑底白字）。
struct VideoDurationBadge: View {
    let text: String

    var body: some View {
        if !text.isEmpty {
            Text(text)
                .font(.caption2.weight(.medium).monospacedDigit())
                .foregroundStyle(.white)
                .padding(.horizontal, 5)
                .padding(.vertical, 2)
                .background(.black.opacity(0.65), in: RoundedRectangle(cornerRadius: 4, style: .continuous))
                .padding(4)
        }
    }
}

/// X 式信息流条目：封面 + 粗体标题 + 一行灰色元信息，无 chevron、无卡片框。
struct VideoRow: View {
    let video: BiliVideo

    var body: some View {
        HStack(alignment: .top, spacing: 10) {
            ZStack(alignment: .bottomTrailing) {
                AsyncImage(url: video.coverURL) { phase in
                    switch phase {
                    case .success(let image):
                        image.resizable().scaledToFill()
                    default:
                        Color.secondary.opacity(0.12)
                    }
                }
                .frame(width: 146, height: 82)
                .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))

                VideoDurationBadge(text: video.durationText)
            }

            VStack(alignment: .leading, spacing: 4) {
                Text(video.title)
                    .font(.subheadline.weight(.semibold))
                    .lineLimit(2)
                    .multilineTextAlignment(.leading)
                Text(metaText)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }
            .padding(.top, 1)
            Spacer(minLength: 0)
        }
        .contentShape(Rectangle())
    }

    private var metaText: String {
        [video.ownerName, "\(video.viewText)播放"]
            .filter { !$0.isEmpty }
            .joined(separator: " · ")
    }
}

/// iPad 宽屏网格卡片：16:9 封面 + 两行标题 + 元信息。
struct VideoGridCard: View {
    let video: BiliVideo

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Color.clear
                .aspectRatio(16.0 / 9.0, contentMode: .fit)
                .overlay {
                    AsyncImage(url: video.coverURL) { phase in
                        switch phase {
                        case .success(let image):
                            image.resizable().scaledToFill()
                        default:
                            Color.secondary.opacity(0.12)
                        }
                    }
                }
                .overlay(alignment: .bottomTrailing) {
                    VideoDurationBadge(text: video.durationText)
                }
                .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))

            Text(video.title)
                .font(.subheadline.weight(.semibold))
                .lineLimit(2)
                .multilineTextAlignment(.leading)
                .frame(maxWidth: .infinity, alignment: .leading)

            Text(metaText)
                .font(.caption)
                .foregroundStyle(.secondary)
                .lineLimit(1)
        }
        .contentShape(Rectangle())
    }

    private var metaText: String {
        [video.ownerName, "\(video.viewText)播放"]
            .filter { !$0.isEmpty }
            .joined(separator: " · ")
    }
}

/// 信息流行：内容列起始缩进（封面 146 + 间距 10 + 行前距 12）。
enum FeedMetrics {
    static let rowLeading: CGFloat = 12
    static let coverWidth: CGFloat = 146
    static let coverSpacing: CGFloat = 10
    static var separatorLeading: CGFloat { rowLeading + coverWidth + coverSpacing }
}
