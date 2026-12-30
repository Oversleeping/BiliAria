import SwiftUI

enum RelativeTime {
    static func string(from date: Date, now: Date = Date()) -> String {
        let delta = max(0, now.timeIntervalSince(date))
        if delta < 60 { return "刚刚" }
        if delta < 3600 { return "\(Int(delta / 60))分钟前" }
        if delta < 86400 { return "\(Int(delta / 3600))小时前" }
        if delta < 86400 * 30 { return "\(Int(delta / 86400))天前" }
        let formatter = DateFormatter()
        formatter.dateFormat = "yyyy-MM-dd"
        return formatter.string(from: date)
    }
}

struct CommentRow: View {
    @Environment(ThemeStore.self) private var theme
    let comment: BiliComment
    var onLike: (() -> Void)? = nil
    var onReply: (() -> Void)? = nil
    var onExpandReplies: (() -> Void)? = nil
    var onTapUser: (() -> Void)? = nil

    var body: some View {
        HStack(alignment: .top, spacing: 10) {
            Button {
                onTapUser?()
            } label: {
                AsyncImage(url: comment.authorAvatarURL) { phase in
                    if case .success(let image) = phase {
                        image.resizable().scaledToFill()
                    } else {
                        Color.secondary.opacity(0.15)
                    }
                }
                .frame(width: 36, height: 36)
                .clipShape(Circle())
            }
            .buttonStyle(.plain)
            .disabled(onTapUser == nil)
            .accessibilityIdentifier("commentAuthorAvatar")

            VStack(alignment: .leading, spacing: 5) {
                HStack(spacing: 6) {
                    Button {
                        onTapUser?()
                    } label: {
                        Text(comment.authorName)
                            .font(.footnote.weight(.medium))
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                    }
                    .buttonStyle(.plain)
                    .disabled(onTapUser == nil)
                    .accessibilityIdentifier("commentAuthorName")
                    Spacer(minLength: 0)
                    Text(RelativeTime.string(from: comment.postedAt))
                        .font(.caption2)
                        .foregroundStyle(.tertiary)
                }
                if !comment.message.isEmpty {
                    Text(comment.message)
                        .font(.subheadline)
                        .lineLimit(6)
                }

                if !comment.pictures.isEmpty {
                    picturesView
                }

                actionsRow

                if !comment.previewReplies.isEmpty {
                    previewBox
                } else if comment.replyCount > 0, let onExpandReplies {
                    Button {
                        onExpandReplies()
                    } label: {
                        Label("共 \(comment.replyCount) 条回复", systemImage: "text.bubble")
                            .font(.caption.weight(.medium))
                            .foregroundStyle(theme.accent)
                    }
                    .buttonStyle(.plain)
                }
            }
        }
    }

    // MARK: - 评论图片

    private var picturesView: some View {
        CommentPicturesView(pictures: comment.pictures) { index, frame in
            let urls = comment.pictures.map(\.url)
            ImageGalleryPresenter.shared.present(
                ImageGalleryTarget(images: urls, index: index, sourceFrame: frame, cornerRadius: 8)
            )
        }
    }

    private var actionsRow: some View {
        HStack(spacing: 18) {
            Button {
                onLike?()
            } label: {
                Label(
                    BiliFormat.count(comment.likeCount),
                    systemImage: comment.liked ? "hand.thumbsup.fill" : "hand.thumbsup"
                )
                .font(.caption)
                .foregroundStyle(comment.liked ? theme.accent : Color.secondary)
            }
            .buttonStyle(.plain)
            .disabled(onLike == nil)

            Button {
                onReply?()
            } label: {
                Label("回复", systemImage: "arrowshape.turn.up.left")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            .buttonStyle(.plain)
            .disabled(onReply == nil)
        }
    }

    private var previewBox: some View {
        VStack(alignment: .leading, spacing: 5) {
            ForEach(comment.previewReplies.prefix(3)) { reply in
                Text("\(reply.authorName)：\(reply.message)\(reply.pictures.isEmpty ? "" : " [图片]")")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .lineLimit(2)
            }
            if let onExpandReplies, comment.replyCount > 0,
               Int64(min(comment.previewReplies.count, 3)) < comment.replyCount {
                Button {
                    onExpandReplies()
                } label: {
                    Text("查看全部 \(comment.replyCount) 条回复")
                        .font(.caption.weight(.medium))
                        .foregroundStyle(theme.accent)
                }
                .buttonStyle(.plain)
            }
        }
        .padding(8)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color.secondary.opacity(0.08), in: RoundedRectangle(cornerRadius: 8, style: .continuous))
    }
}

/// 评论图片网格：单图按比例展示（限制高度），多图三列缩略图（最多 9 张，超出显示 +N）。
struct CommentPicturesView: View {
    let pictures: [CommentPicture]
    let onTap: (Int, CGRect) -> Void

    var body: some View {
        if pictures.count == 1, let single = pictures.first {
            let width: CGFloat = 190
            let ratio: CGFloat = single.width > 0 && single.height > 0 ? CGFloat(single.height) / CGFloat(single.width) : 1
            let height = min(max(width * ratio, 72), 250)
            ImageSourceButton { frame in
                onTap(0, frame)
            } label: {
                CommentPictureThumb(url: single.url)
                    .frame(width: width, height: height)
                    .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
                    .contentShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
            }
            .accessibilityLabel("查看评论图片")
        } else {
            let shown = Array(pictures.prefix(9))
            let rows = stride(from: 0, to: shown.count, by: 3).map {
                Array(shown[$0..<min($0 + 3, shown.count)])
            }
            VStack(alignment: .leading, spacing: 6) {
                ForEach(rows.indices, id: \.self) { rowIndex in
                    HStack(spacing: 6) {
                        ForEach(Array(rows[rowIndex].enumerated()), id: \.offset) { column, picture in
                            let index = rowIndex * 3 + column
                            ImageSourceButton { frame in
                                onTap(index, frame)
                            } label: {
                                CommentPictureThumb(url: picture.url)
                                    .frame(width: 86, height: 86)
                                    .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
                                    .contentShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
                                    .overlay(alignment: .bottomTrailing) {
                                        if index == 8, pictures.count > 9 {
                                            Text("+\(pictures.count - 9)")
                                                .font(.caption.weight(.bold))
                                                .foregroundStyle(.white)
                                                .padding(.horizontal, 6)
                                                .padding(.vertical, 2)
                                                .background(.black.opacity(0.55), in: Capsule())
                                                .padding(4)
                                        }
                                    }
                            }
                            .accessibilityLabel("查看评论图片 \(index + 1)")
                        }
                    }
                }
            }
        }
    }
}

/// 评论图片缩略图：用 Color.clear 固定布局尺寸，图片在 overlay 中裁切填充，避免超长图溢出遮住其他内容。
struct CommentPictureThumb: View {
    let url: URL

    var body: some View {
        Color.clear
            .overlay {
                BiliRemoteImage(url: url) {
                    Color.secondary.opacity(0.1)
                        .overlay {
                            Image(systemName: "photo")
                                .foregroundStyle(.secondary)
                        }
                }
            }
            .clipped()
    }
}
