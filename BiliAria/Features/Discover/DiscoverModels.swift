import Foundation
import Observation

/// 视频分区（排行榜 rid）。
struct VideoRegion: Identifiable, Hashable, Sendable {
    let id: Int
    let name: String
    let symbol: String
}

enum VideoRegions {
    static let all: [VideoRegion] = [
        VideoRegion(id: 1, name: "动画", symbol: "sparkles.tv"),
        VideoRegion(id: 3, name: "音乐", symbol: "music.note"),
        VideoRegion(id: 129, name: "舞蹈", symbol: "figure.dance"),
        VideoRegion(id: 4, name: "游戏", symbol: "gamecontroller"),
        VideoRegion(id: 36, name: "知识", symbol: "book"),
        VideoRegion(id: 188, name: "科技", symbol: "cpu"),
        VideoRegion(id: 234, name: "运动", symbol: "figure.run"),
        VideoRegion(id: 223, name: "汽车", symbol: "car"),
        VideoRegion(id: 160, name: "生活", symbol: "house"),
        VideoRegion(id: 211, name: "美食", symbol: "fork.knife"),
        VideoRegion(id: 217, name: "动物圈", symbol: "pawprint"),
        VideoRegion(id: 119, name: "鬼畜", symbol: "face.smiling"),
        VideoRegion(id: 155, name: "时尚", symbol: "tshirt"),
        VideoRegion(id: 5, name: "娱乐", symbol: "theatermasks"),
        VideoRegion(id: 181, name: "影视", symbol: "film"),
        VideoRegion(id: 177, name: "纪录片", symbol: "globe"),
    ]
}

@MainActor
@Observable
final class RankingModel {
    enum State: Equatable {
        case idle
        case loading
        case loaded
        case failed(String)
    }

    let rid: Int
    private(set) var videos: [BiliVideo] = []
    private(set) var state: State = .idle
    private let client: BiliClient
    private var started = false

    init(client: BiliClient, rid: Int) {
        self.client = client
        self.rid = rid
    }

    func loadIfNeeded() async {
        guard !started else { return }
        started = true
        await reload()
    }

    func reload() async {
        state = .loading
        do {
            videos = try await client.ranking(rid: rid)
            state = .loaded
        } catch {
            state = .failed(error.localizedDescription)
        }
    }
}

@MainActor
@Observable
final class PopularModel {
    enum State: Equatable {
        case idle
        case loading
        case loaded
        case failed(String)
    }

    private(set) var videos: [BiliVideo] = []
    private(set) var state: State = .idle
    private(set) var isLoadingMore = false
    private(set) var hasMore = false
    private(set) var loadMoreError: String?

    private let client: BiliClient
    private let pageSize = 20
    private var page = 0
    private var started = false
    private var generation = 0

    init(client: BiliClient) {
        self.client = client
    }

    func loadIfNeeded() async {
        guard !started else { return }
        started = true
        await reload()
    }

    func reload() async {
        generation += 1
        let currentGeneration = generation
        page = 0
        hasMore = false
        loadMoreError = nil
        state = .loading
        do {
            let items = try await client.popular(page: 1, pageSize: pageSize)
            guard currentGeneration == generation else { return }
            videos = items
            page = 1
            hasMore = items.count >= pageSize
            state = .loaded
        } catch {
            guard currentGeneration == generation else { return }
            state = .failed(error.localizedDescription)
        }
    }

    func loadMore() async {
        guard state == .loaded, hasMore, !isLoadingMore else { return }
        let currentGeneration = generation
        let nextPage = page + 1
        isLoadingMore = true
        loadMoreError = nil
        do {
            let items = try await client.popular(page: nextPage, pageSize: pageSize)
            guard currentGeneration == generation else {
                isLoadingMore = false
                return
            }
            let existing = Set(videos.map(\.id))
            videos.append(contentsOf: items.filter { !existing.contains($0.id) })
            page = nextPage
            hasMore = items.count >= pageSize
        } catch {
            guard currentGeneration == generation else {
                isLoadingMore = false
                return
            }
            loadMoreError = error.localizedDescription
        }
        isLoadingMore = false
    }
}
