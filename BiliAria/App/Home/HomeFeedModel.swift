import Foundation
import Observation

@MainActor
@Observable
final class HomeFeedModel {
    enum LoadState: Equatable {
        case idle
        case loading
        case loaded
        case failed(String)
    }

    private(set) var videos: [BiliVideo] = []
    private(set) var state: LoadState = .idle
    private(set) var isLoadingMore = false
    private(set) var hasMore = true
    private(set) var loadMoreError: String?

    private let load: @Sendable (Int) async throws -> [BiliVideo]
    private var freshIdx = 0
    private var generation = 0
    private var emptyStreak = 0

    init(client: BiliClient = BiliClient()) {
        self.load = { freshIdx in
            try await client.recommendFeed(freshIdx: freshIdx)
        }
    }

    init(loader: @escaping @Sendable (Int) async throws -> [BiliVideo]) {
        self.load = loader
    }

    func loadIfNeeded() async {
        guard state == .idle else { return }
        await reload()
    }

    func reload() async {
        generation += 1
        let current = generation
        freshIdx = 0
        hasMore = true
        loadMoreError = nil
        isLoadingMore = false
        emptyStreak = 0
        state = .loading
        do {
            let items = try await load(1)
            guard current == generation else { return }
            videos = items
            freshIdx = 1
            hasMore = !items.isEmpty
            state = .loaded
        } catch {
            guard current == generation else { return }
            state = .failed(error.localizedDescription)
        }
    }

    /// 触底加载下一批推荐（fresh_idx 递增），按 bvid 去重；连续两页没有新内容后停止。
    func loadMore() async {
        guard state == .loaded, hasMore, !isLoadingMore else { return }
        let current = generation
        isLoadingMore = true
        loadMoreError = nil
        let nextIdx = freshIdx + 1
        do {
            let items = try await load(nextIdx)
            guard current == generation else {
                isLoadingMore = false
                return
            }
            freshIdx = nextIdx
            var existing = Set(videos.map(\.id))
            let fresh = items.filter { existing.insert($0.id).inserted }
            if fresh.isEmpty {
                emptyStreak += 1
                if items.isEmpty || emptyStreak >= 2 {
                    hasMore = false
                }
            } else {
                emptyStreak = 0
                videos.append(contentsOf: fresh)
            }
        } catch {
            guard current == generation else {
                isLoadingMore = false
                return
            }
            loadMoreError = error.localizedDescription
        }
        isLoadingMore = false
    }
}
