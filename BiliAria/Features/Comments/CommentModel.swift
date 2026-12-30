import Foundation
import Observation

@MainActor
@Observable
final class CommentModel {
    enum Sort: Int, CaseIterable, Identifiable {
        case hot = 2
        case time = 0

        var id: Int { rawValue }
        var title: String { self == .hot ? "热度" : "时间" }
    }

    private(set) var comments: [BiliComment] = []
    private(set) var totalCount: Int64
    private(set) var isLoading = false
    private(set) var hasMore = false
    private(set) var errorMessage: String?
    private(set) var sort: Sort = .hot
    let aid: Int64

    private let client: BiliClient
    private let pageSize = 20
    private var page = 0
    private var started = false
    private var generation = 0

    init(client: BiliClient, aid: Int64, totalCount: Int64) {
        self.client = client
        self.aid = aid
        self.totalCount = totalCount
    }

    func loadIfNeeded() async {
        guard !started else { return }
        started = true
        await loadMore()
    }

    func loadMore() async {
        guard !isLoading, page == 0 || hasMore else { return }
        let currentGeneration = generation
        let currentSort = sort
        let nextPage = page + 1
        isLoading = true
        errorMessage = nil
        do {
            let result = try await client.comments(aid: aid, page: nextPage, pageSize: pageSize, sort: currentSort.rawValue)
            guard currentGeneration == generation else { return }
            if result.totalCount > 0 {
                totalCount = result.totalCount
            }
            let existing = Set(comments.map(\.id))
            comments.append(contentsOf: result.items.filter { !existing.contains($0.id) })
            page = nextPage
            hasMore = result.hasMore
            isLoading = false
        } catch {
            guard currentGeneration == generation else { return }
            errorMessage = error.localizedDescription
            isLoading = false
        }
    }

    func setSort(_ newSort: Sort) async {
        guard newSort != sort else { return }
        sort = newSort
        generation += 1
        isLoading = false
        comments = []
        page = 0
        hasMore = false
        errorMessage = nil
        started = true
        await loadMore()
    }

    /// 点赞/取消点赞顶层评论，成功后更新本地状态与计数。
    func toggleLike(commentID: Int64) async throws {
        guard let index = comments.firstIndex(where: { $0.id == commentID }) else { return }
        let target = !comments[index].liked
        try await client.setReplyLike(aid: aid, rpid: commentID, liked: target)
        guard let updatedIndex = comments.firstIndex(where: { $0.id == commentID }) else { return }
        comments[updatedIndex].liked = target
        comments[updatedIndex].likeCount = max(0, comments[updatedIndex].likeCount + (target ? 1 : -1))
    }

    /// 发表顶层评论，成功后插入列表顶部。
    func postComment(message: String) async throws {
        let rpid = try await client.addComment(aid: aid, message: message)
        let user = await client.currentUser()
        let newComment = BiliComment(
            id: rpid > 0 ? rpid : Self.fallbackID(),
            authorMid: user?.mid ?? 0,
            authorName: user?.name ?? "我",
            authorAvatarURL: user?.faceURL,
            message: message,
            likeCount: 0,
            replyCount: 0,
            postedAt: Date(),
            previewReplies: [],
            liked: false
        )
        comments.insert(newComment, at: 0)
        totalCount += 1
    }

    /// 回复某条评论，成功后追加到楼中楼预览并更新回复数。
    func postReply(to commentID: Int64, message: String) async throws {
        let rpid = try await client.addComment(aid: aid, message: message, root: commentID, parent: commentID)
        let user = await client.currentUser()
        let reply = BiliComment(
            id: rpid > 0 ? rpid : Self.fallbackID(),
            authorMid: user?.mid ?? 0,
            authorName: user?.name ?? "我",
            authorAvatarURL: user?.faceURL,
            message: message,
            likeCount: 0,
            replyCount: 0,
            postedAt: Date(),
            previewReplies: [],
            liked: false
        )
        guard let index = comments.firstIndex(where: { $0.id == commentID }) else { return }
        comments[index].previewReplies.append(reply)
        comments[index].replyCount += 1
    }

    private static func fallbackID() -> Int64 {
        Int64(Date().timeIntervalSince1970 * 1000)
    }
}
