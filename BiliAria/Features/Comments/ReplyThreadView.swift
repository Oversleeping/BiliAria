import SwiftUI

/// 楼中楼线程页（push）：X 式头像列竖线串联根评论与全部回复。
struct ReplyThreadView: View {
    @Environment(ThemeStore.self) private var theme
    let client: BiliClient
    let aid: Int64
    let root: BiliComment
    @State private var replies: [BiliComment] = []
    @State private var isLoading = true
    @State private var isLoadingMore = false
    @State private var hasMore = false
    @State private var errorMessage: String?
    @State private var loadMoreError: String?
    @State private var actionError: String?
    @State private var userTarget: UserSpaceTarget?
    @State private var page = 0
    @State private var totalCount: Int64 = 0

    var body: some View {
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 0) {
                rootRow

                if isLoading {
                    CommentSkeletonView(rows: 4)
                        .padding(.horizontal, 16)
                        .padding(.top, 4)
                } else if let errorMessage, replies.isEmpty {
                    VStack(spacing: 8) {
                        Text(errorMessage)
                            .font(.footnote)
                            .foregroundStyle(.secondary)
                            .multilineTextAlignment(.center)
                        Button("重试") {
                            Task { await loadFirst() }
                        }
                        .buttonStyle(.borderedProminent)
                    }
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 24)
                } else if replies.isEmpty {
                    Text("还没有回复")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 24)
                } else {
                    ForEach(Array(replies.enumerated()), id: \.element.id) { index, reply in
                        ReplyThreadRow(
                            reply: reply,
                            root: root,
                            isLast: index == replies.count - 1 && !hasMore,
                            onTapUser: { openUser(reply) }
                        ) {
                            Task { await toggleLike(reply) }
                        }
                        .onAppear {
                            if reply.id == replies.last?.id {
                                Task { await loadMore() }
                            }
                        }
                    }
                    footer
                }
            }
            .padding(.top, 8)
            .padding(.bottom, 16)
        }
        .navigationTitle("回复")
        .navigationBarTitleDisplayMode(.inline)
        .task { await loadFirst() }
        .navigationDestination(item: $userTarget) { target in
            UserSpacePage(
                client: client,
                mid: target.mid,
                fallbackName: target.name,
                fallbackAvatarURL: target.avatarURL
            )
        }
        .alert("操作失败", isPresented: Binding(
            get: { actionError != nil },
            set: { if !$0 { actionError = nil } }
        )) {
            Button("好", role: .cancel) { actionError = nil }
        } message: {
            Text(actionError ?? "")
        }
    }

    private var rootRow: some View {
        ThreadRowLayout(avatarURL: root.authorAvatarURL, avatarSize: 36, onTapAvatar: { openUser(root) }) {
            VStack(alignment: .leading, spacing: 6) {
                HStack(spacing: 6) {
                    Button {
                        openUser(root)
                    } label: {
                        Text(root.authorName)
                            .font(.subheadline.weight(.semibold))
                            .lineLimit(1)
                    }
                    .buttonStyle(.plain)
                    Spacer(minLength: 0)
                    Text(RelativeTime.string(from: root.postedAt))
                        .font(.caption2)
                        .foregroundStyle(.tertiary)
                }
                Text(root.message)
                    .font(.subheadline)
                if !root.pictures.isEmpty {
                    CommentPicturesView(pictures: root.pictures) { index, frame in
                        let urls = root.pictures.map(\.url)
                        ImageGalleryPresenter.shared.present(
                            ImageGalleryTarget(images: urls, index: index, sourceFrame: frame, cornerRadius: 8)
                        )
                    }
                }
                HStack(spacing: 16) {
                    Label(
                        BiliFormat.count(root.likeCount),
                        systemImage: root.liked ? "hand.thumbsup.fill" : "hand.thumbsup"
                    )
                    .font(.caption)
                    .foregroundStyle(root.liked ? theme.accent : Color.secondary)
                    if totalCount > 0 {
                        Text("共 \(BiliFormat.count(totalCount)) 条回复")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                }
            }
        }
        .padding(.horizontal, 16)
    }

    @ViewBuilder
    private var footer: some View {
        if isLoadingMore {
            HStack {
                Spacer()
                ProgressView()
                Spacer()
            }
            .padding(.vertical, 10)
        } else if let loadMoreError {
            VStack(spacing: 4) {
                Text(loadMoreError)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)
                Button("重试") {
                    Task { await loadMore() }
                }
                .font(.footnote)
            }
            .frame(maxWidth: .infinity)
            .padding(.vertical, 10)
        } else if hasMore {
            Button {
                Task { await loadMore() }
            } label: {
                Text("加载更多回复")
                    .font(.footnote.weight(.medium))
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 10)
            }
            .padding(.leading, 46)
        } else {
            Text("没有更多回复了")
                .font(.caption)
                .foregroundStyle(.tertiary)
                .frame(maxWidth: .infinity)
                .padding(.vertical, 10)
        }
    }

    private func loadFirst() async {
        isLoading = true
        errorMessage = nil
        page = 0
        totalCount = max(totalCount, root.replyCount)
        do {
            let result = try await client.subReplies(aid: aid, root: root.id, page: 1, pageSize: 20)
            replies = result.items
            totalCount = max(result.totalCount, Int64(result.items.count), root.replyCount)
            hasMore = result.hasMore
            page = 1
        } catch {
            errorMessage = error.localizedDescription
        }
        isLoading = false
    }

    private func loadMore() async {
        guard hasMore, !isLoadingMore else { return }
        isLoadingMore = true
        loadMoreError = nil
        let nextPage = page + 1
        do {
            let result = try await client.subReplies(aid: aid, root: root.id, page: nextPage, pageSize: 20)
            let existing = Set(replies.map(\.id))
            replies.append(contentsOf: result.items.filter { !existing.contains($0.id) })
            totalCount = max(result.totalCount, Int64(replies.count))
            hasMore = result.hasMore
            page = nextPage
        } catch {
            loadMoreError = error.localizedDescription
        }
        isLoadingMore = false
    }

    private func openUser(_ comment: BiliComment) {
        guard comment.authorMid > 0 else { return }
        userTarget = UserSpaceTarget(
            mid: comment.authorMid,
            name: comment.authorName,
            avatarURL: comment.authorAvatarURL
        )
    }

    private func toggleLike(_ reply: BiliComment) async {
        guard let index = replies.firstIndex(where: { $0.id == reply.id }) else { return }
        let target = !replies[index].liked
        do {
            try await client.setReplyLike(aid: aid, rpid: reply.id, liked: target)
            guard let idx = replies.firstIndex(where: { $0.id == reply.id }) else { return }
            replies[idx].liked = target
            replies[idx].likeCount = max(0, replies[idx].likeCount + (target ? 1 : -1))
        } catch {
            actionError = error.localizedDescription
        }
    }
}

/// 线程行通用布局：左侧头像 + 向下延伸的连接竖线，右侧内容。
private struct ThreadRowLayout<Content: View>: View {
    let avatarURL: URL?
    let avatarSize: CGFloat
    var showConnector = true
    var onTapAvatar: (() -> Void)? = nil
    @ViewBuilder var content: () -> Content

    var body: some View {
        HStack(alignment: .top, spacing: 10) {
            VStack(spacing: 4) {
                Button {
                    onTapAvatar?()
                } label: {
                    AsyncImage(url: avatarURL) { phase in
                        if case .success(let image) = phase {
                            image.resizable().scaledToFill()
                        } else {
                            Color.secondary.opacity(0.15)
                        }
                    }
                    .frame(width: avatarSize, height: avatarSize)
                    .clipShape(Circle())
                }
                .buttonStyle(.plain)
                .disabled(onTapAvatar == nil)

                if showConnector {
                    Rectangle()
                        .fill(Color.secondary.opacity(0.22))
                        .frame(width: 2)
                        .frame(maxHeight: .infinity)
                }
            }
            .frame(width: avatarSize)

            content()
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.bottom, 16)
        }
    }
}

struct ReplyThreadRow: View {
    @Environment(ThemeStore.self) private var theme
    let reply: BiliComment
    let root: BiliComment
    let isLast: Bool
    let onTapUser: () -> Void
    let onLike: () -> Void

    var body: some View {
        ThreadRowLayout(avatarURL: reply.authorAvatarURL, avatarSize: 36, showConnector: !isLast, onTapAvatar: onTapUser) {
            VStack(alignment: .leading, spacing: 5) {
                HStack(spacing: 6) {
                    Button {
                        onTapUser()
                    } label: {
                        Text(reply.authorName)
                            .font(.footnote.weight(.semibold))
                            .lineLimit(1)
                    }
                    .buttonStyle(.plain)
                    Spacer(minLength: 0)
                    Text(RelativeTime.string(from: reply.postedAt))
                        .font(.caption2)
                        .foregroundStyle(.tertiary)
                }
                if reply.authorMid != root.authorMid {
                    Text("回复 @\(root.authorName)")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                Text(reply.message)
                    .font(.subheadline)
                if !reply.pictures.isEmpty {
                    CommentPicturesView(pictures: reply.pictures) { index, frame in
                        let urls = reply.pictures.map(\.url)
                        ImageGalleryPresenter.shared.present(
                            ImageGalleryTarget(images: urls, index: index, sourceFrame: frame, cornerRadius: 8)
                        )
                    }
                }
                Button(action: onLike) {
                    Label(
                        BiliFormat.count(reply.likeCount),
                        systemImage: reply.liked ? "hand.thumbsup.fill" : "hand.thumbsup"
                    )
                    .font(.caption)
                    .foregroundStyle(reply.liked ? theme.accent : Color.secondary)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
            }
        }
        .padding(.horizontal, 16)
    }
}
