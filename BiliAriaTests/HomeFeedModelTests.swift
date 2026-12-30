import XCTest
@testable import BiliAria

private actor PageStore {
    private var pages: [Int: [BiliVideo]] = [:]
    private var failures: Set<Int> = []
    private(set) var requested: [Int] = []

    func setPage(_ idx: Int, _ items: [BiliVideo]) {
        pages[idx] = items
    }

    func setFailure(_ idx: Int) {
        failures.insert(idx)
    }

    func clearFailure(_ idx: Int) {
        failures.remove(idx)
    }

    func load(_ idx: Int) throws -> [BiliVideo] {
        requested.append(idx)
        if failures.contains(idx) {
            throw URLError(.notConnectedToInternet)
        }
        return pages[idx] ?? []
    }
}

@MainActor
final class HomeFeedModelTests: XCTestCase {
    private func video(_ n: Int) -> BiliVideo {
        BiliVideo(
            bvid: "BV\(n)",
            cid: 0,
            aid: Int64(n),
            title: "视频\(n)",
            coverURL: nil,
            durationSeconds: 60,
            ownerName: "UP",
            ownerMid: 1,
            viewCount: 1,
            danmakuCount: 0
        )
    }

    private func makeStore() async -> PageStore {
        let store = PageStore()
        await store.setPage(1, [video(1), video(2)])
        await store.setPage(2, [video(3), video(4)])
        await store.setPage(3, [video(5), video(6)])
        return store
    }

    func testLoadIfNeededThenLoadMoreIncrementsFreshIdx() async {
        let store = await makeStore()
        let model = HomeFeedModel(loader: { idx in try await store.load(idx) })
        await model.loadIfNeeded()
        XCTAssertEqual(model.state, .loaded)
        XCTAssertEqual(model.videos.map(\.bvid), ["BV1", "BV2"])
        XCTAssertTrue(model.hasMore)

        await model.loadMore()
        XCTAssertEqual(model.videos.map(\.bvid), ["BV1", "BV2", "BV3", "BV4"])
        XCTAssertTrue(model.hasMore)
        XCTAssertNil(model.loadMoreError)
        XCTAssertFalse(model.isLoadingMore)

        await model.loadMore()
        XCTAssertEqual(model.videos.map(\.bvid), ["BV1", "BV2", "BV3", "BV4", "BV5", "BV6"])
        let requested = await store.requested
        XCTAssertEqual(requested, [1, 2, 3])
    }

    func testLoadMoreDeduplicatesByBVID() async {
        let store = PageStore()
        await store.setPage(1, [video(1), video(2)])
        await store.setPage(2, [video(2), video(3)])
        let model = HomeFeedModel(loader: { idx in try await store.load(idx) })
        await model.reload()
        await model.loadMore()
        XCTAssertEqual(model.videos.map(\.bvid), ["BV1", "BV2", "BV3"])
        XCTAssertTrue(model.hasMore)
    }

    func testLoadMoreStopsAfterConsecutiveNoNewPages() async {
        let store = PageStore()
        await store.setPage(1, [video(1), video(2)])
        await store.setPage(2, [video(1), video(2)])
        await store.setPage(3, [video(1), video(2)])
        let model = HomeFeedModel(loader: { idx in try await store.load(idx) })
        await model.reload()

        await model.loadMore()
        XCTAssertTrue(model.hasMore, "偶发一页无新内容不应直接停止")

        await model.loadMore()
        XCTAssertFalse(model.hasMore, "连续两页无新内容后应停止加载")

        await model.loadMore()
        let requested = await store.requested
        XCTAssertEqual(requested, [1, 2, 3], "hasMore 为 false 后不应再请求")
        XCTAssertEqual(model.videos.map(\.bvid), ["BV1", "BV2"])
    }

    func testLoadMoreStopsOnEmptyPage() async {
        let store = PageStore()
        await store.setPage(1, [video(1)])
        await store.setPage(2, [])
        let model = HomeFeedModel(loader: { idx in try await store.load(idx) })
        await model.reload()
        await model.loadMore()
        XCTAssertFalse(model.hasMore, "空页后不再继续加载")
        XCTAssertEqual(model.videos.map(\.bvid), ["BV1"])
    }

    func testEmptyFirstPageHasNoMore() async {
        let store = PageStore()
        let model = HomeFeedModel(loader: { idx in try await store.load(idx) })
        await model.reload()
        XCTAssertEqual(model.state, .loaded)
        XCTAssertTrue(model.videos.isEmpty)
        XCTAssertFalse(model.hasMore)
    }

    func testLoadMoreFailureSetsErrorAndCanRetry() async {
        let store = await makeStore()
        await store.setFailure(2)
        let model = HomeFeedModel(loader: { idx in try await store.load(idx) })
        await model.reload()

        await model.loadMore()
        XCTAssertNotNil(model.loadMoreError)
        XCTAssertFalse(model.isLoadingMore)
        XCTAssertTrue(model.hasMore)
        XCTAssertEqual(model.videos.map(\.bvid), ["BV1", "BV2"])

        await store.setPage(2, [video(3), video(4)])
        await store.clearFailure(2)
        await model.loadMore()
        XCTAssertNil(model.loadMoreError)
        XCTAssertEqual(model.videos.map(\.bvid), ["BV1", "BV2", "BV3", "BV4"])
    }

    func testReloadResetsPagination() async {
        let store = await makeStore()
        let model = HomeFeedModel(loader: { idx in try await store.load(idx) })
        await model.reload()
        await model.loadMore()
        XCTAssertEqual(model.videos.count, 4)

        await model.reload()
        XCTAssertEqual(model.state, .loaded)
        XCTAssertEqual(model.videos.map(\.bvid), ["BV1", "BV2"])
        XCTAssertTrue(model.hasMore)
        await model.loadMore()
        XCTAssertEqual(model.videos.map(\.bvid), ["BV1", "BV2", "BV3", "BV4"])
        let requested = await store.requested
        XCTAssertEqual(requested, [1, 2, 1, 2], "重新加载后 fresh_idx 应从 1 重新开始")
    }

    func testReloadFailureKeepsStateFailed() async {
        let store = PageStore()
        await store.setFailure(1)
        let model = HomeFeedModel(loader: { idx in try await store.load(idx) })
        await model.reload()
        guard case .failed = model.state else {
            return XCTFail("应进入 failed 状态")
        }
    }

    func testConcurrentLoadMoreOnlyRequestsOnce() async {
        let store = PageStore()
        await store.setPage(1, [video(1)])
        await store.setPage(2, [video(2)])
        let model = HomeFeedModel(loader: { idx in
            try await Task.sleep(for: .milliseconds(150))
            return try await store.load(idx)
        })
        await model.reload()

        let first = Task { await model.loadMore() }
        try? await Task.sleep(for: .milliseconds(40))
        await model.loadMore()
        await first.value

        let requested = await store.requested
        XCTAssertEqual(requested, [1, 2], "加载中再次触底不应重复请求")
        XCTAssertEqual(model.videos.map(\.bvid), ["BV1", "BV2"])
    }
}
