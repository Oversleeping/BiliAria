import SwiftUI

struct CommentSection: View {
    @Environment(ThemeStore.self) private var theme
    private let client: BiliClient
    private let aid: Int64
    @Binding var composerTarget: ComposerTarget?
    @Binding var toastMessage: String?
    @State private var model: CommentModel
    @State private var replyThreadTarget: ReplyThreadTarget?
    @State private var userTarget: UserSpaceTarget?
    @State private var actionError: String?

    init(
        client: BiliClient,
        aid: Int64,
        totalCount: Int64,
        composerTarget: Binding<ComposerTarget?>,
        toastMessage: Binding<String?>
    ) {
        self.client = client
        self.aid = aid
        _composerTarget = composerTarget
        _toastMessage = toastMessage
        _model = State(initialValue: CommentModel(client: client, aid: aid, totalCount: totalCount))
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            header
            content
        }
        .task {
            await model.loadIfNeeded()
            let env = ProcessInfo.processInfo.environment
            if env["BILIARIA_LAUNCH_COMMENT_COMPOSER"] == "1", composerTarget == nil {
                composerTarget = ComposerTarget(replyTo: nil)
            } else if env["BILIARIA_LAUNCH_REPLY_THREAD"] == "1", replyThreadTarget == nil {
                try? await Task.sleep(for: .seconds(1))
                if let first = model.comments.first(where: { $0.replyCount > 0 }) {
                    replyThreadTarget = ReplyThreadTarget(comment: first)
                }
            }
        }
        .sheet(item: $composerTarget) { target in
            if let replyTo = target.replyTo {
                CommentComposerSheet(
                    title: "回复 @\(replyTo.authorName)",
                    placeholder: "回复 @\(replyTo.authorName)"
                ) { message in
                    try await model.postReply(to: replyTo.id, message: message)
                    toastMessage = "回复已发布"
                }
            } else {
                CommentComposerSheet(title: "发表评论", placeholder: "写下你的评论…") { message in
                    try await model.postComment(message: message)
                    toastMessage = "评论已发布"
                }
            }
        }
        .navigationDestination(item: $replyThreadTarget) { target in
            ReplyThreadView(client: client, aid: aid, root: target.comment)
        }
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

    private var header: some View {
        HStack(spacing: 12) {
            HStack(spacing: 6) {
                Text("评论")
                    .font(.headline)
                if model.totalCount > 0 {
                    Text(BiliFormat.count(model.totalCount))
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                }
            }
            Spacer()
            Menu {
                ForEach(CommentModel.Sort.allCases) { option in
                    Button {
                        Task { await model.setSort(option) }
                    } label: {
                        if option == model.sort {
                            Label(option.title, systemImage: "checkmark")
                        } else {
                            Text(option.title)
                        }
                    }
                }
            } label: {
                HStack(spacing: 4) {
                    Text(model.sort.title)
                    Image(systemName: "arrow.up.arrow.down")
                }
                .font(.caption.weight(.medium))
                .foregroundStyle(theme.accent)
                .padding(.horizontal, 10)
                .padding(.vertical, 5)
                .background(theme.accent.opacity(0.1), in: Capsule())
            }
        }
        .padding(.horizontal, 16)
    }

    @ViewBuilder
    private var content: some View {
        if model.comments.isEmpty {
            emptyState
        } else {
            LazyVStack(alignment: .leading, spacing: 18) {
                ForEach(model.comments) { comment in
                    CommentRow(
                        comment: comment,
                        onLike: {
                            Task { await like(comment) }
                        },
                        onReply: {
                            composerTarget = ComposerTarget(replyTo: comment)
                        },
                        onExpandReplies: {
                            replyThreadTarget = ReplyThreadTarget(comment: comment)
                        },
                        onTapUser: {
                            guard comment.authorMid > 0 else { return }
                            userTarget = UserSpaceTarget(
                                mid: comment.authorMid,
                                name: comment.authorName,
                                avatarURL: comment.authorAvatarURL
                            )
                        }
                    )
                }
            }
            .padding(.horizontal, 16)
            footer
        }
    }

    private func like(_ comment: BiliComment) async {
        do {
            try await model.toggleLike(commentID: comment.id)
        } catch {
            actionError = error.localizedDescription
        }
    }

    @ViewBuilder
    private var emptyState: some View {
        if model.isLoading {
            CommentSkeletonView(rows: 3)
                .padding(.horizontal, 16)
        } else if let message = model.errorMessage {
            VStack(spacing: 8) {
                Text(message)
                    .font(.footnote)
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)
                Button("重试") {
                    Task { await model.loadMore() }
                }
                .buttonStyle(.bordered)
            }
            .frame(maxWidth: .infinity)
            .padding(.vertical, 16)
        } else {
            Text("还没有评论")
                .font(.footnote)
                .foregroundStyle(.secondary)
                .frame(maxWidth: .infinity)
                .padding(.vertical, 16)
        }
    }

    @ViewBuilder
    private var footer: some View {
        if model.isLoading {
            ProgressView()
                .frame(maxWidth: .infinity)
                .padding(.vertical, 8)
        } else if model.errorMessage != nil {
            VStack(spacing: 6) {
                Text(model.errorMessage ?? "")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                Button("重试") {
                    Task { await model.loadMore() }
                }
                .font(.footnote)
            }
            .frame(maxWidth: .infinity)
            .padding(.vertical, 8)
        } else if model.hasMore {
            Button {
                Task { await model.loadMore() }
            } label: {
                Text("加载更多评论")
                    .font(.footnote.weight(.medium))
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 10)
            }
        } else {
            Text("没有更多评论了")
                .font(.caption)
                .foregroundStyle(.tertiary)
                .frame(maxWidth: .infinity)
                .padding(.vertical, 10)
        }
    }
}

struct ComposerTarget: Identifiable {
    let id = UUID()
    let replyTo: BiliComment?
}

private struct ReplyThreadTarget: Identifiable, Hashable {
    let id = UUID()
    let comment: BiliComment

    static func == (lhs: ReplyThreadTarget, rhs: ReplyThreadTarget) -> Bool {
        lhs.id == rhs.id
    }

    func hash(into hasher: inout Hasher) {
        hasher.combine(id)
    }
}
