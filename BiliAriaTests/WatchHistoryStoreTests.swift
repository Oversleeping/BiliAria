import XCTest
@testable import BiliAria

@MainActor
final class WatchHistoryStoreTests: XCTestCase {
    private func makeStore() -> (store: WatchHistoryStore, defaults: UserDefaults) {
        let suite = "BiliAriaTests.watchHistory.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suite)!
        defaults.removePersistentDomain(forName: suite)
        return (WatchHistoryStore(defaults: defaults, storageKey: "history"), defaults)
    }

    func testRecordAndResume() throws {
        let (store, _) = makeStore()
        store.record(bvid: "BV1", cid: 100, title: "测试视频", partTitle: nil, progress: 42, duration: 952)
        XCTAssertEqual(store.items.count, 1)
        XCTAssertEqual(store.items.first?.title, "测试视频")
        let resume = try XCTUnwrap(store.progress(bvid: "BV1", cid: 100))
        XCTAssertEqual(resume, 42, accuracy: 0.001)
        XCTAssertEqual(store.items.first?.isFinished, false)
    }

    func testFinishedAndTooShortAreNotResumed() {
        let (store, _) = makeStore()
        store.record(bvid: "BV1", cid: 1, title: "已看完", partTitle: nil, progress: 950, duration: 952)
        XCTAssertNil(store.progress(bvid: "BV1", cid: 1))
        XCTAssertEqual(store.items.first?.isFinished, true)

        store.record(bvid: "BV2", cid: 2, title: "刚打开", partTitle: nil, progress: 2, duration: 100)
        XCTAssertNil(store.progress(bvid: "BV2", cid: 2))
        XCTAssertEqual(store.items.first?.isFinished, false)
    }

    func testOverwriteAndPersistence() throws {
        let (store, defaults) = makeStore()
        store.record(bvid: "BV1", cid: 1, title: "多P", partTitle: "第一集", progress: 10, duration: 100)
        store.record(bvid: "BV1", cid: 1, title: "多P", partTitle: "第一集", progress: 55, duration: 100)
        XCTAssertEqual(store.items.count, 1)

        let reloaded = WatchHistoryStore(defaults: defaults, storageKey: "history")
        XCTAssertEqual(reloaded.items.count, 1)
        XCTAssertEqual(reloaded.items.first?.partTitle, "第一集")
        let resume = try XCTUnwrap(reloaded.progress(bvid: "BV1", cid: 1))
        XCTAssertEqual(resume, 55, accuracy: 0.001)
    }

    func testRemoveAndClear() {
        let (store, defaults) = makeStore()
        store.record(bvid: "BV1", cid: 1, title: "A", partTitle: nil, progress: 20, duration: 100)
        store.record(bvid: "BV2", cid: 2, title: "B", partTitle: nil, progress: 30, duration: 100)
        XCTAssertEqual(store.items.map(\.bvid), ["BV2", "BV1"])

        store.remove(store.items[0])
        XCTAssertEqual(store.items.map(\.bvid), ["BV1"])
        XCTAssertNotNil(store.progress(bvid: "BV1", cid: 1))

        store.clear()
        XCTAssertTrue(store.items.isEmpty)
        let reloaded = WatchHistoryStore(defaults: defaults, storageKey: "history")
        XCTAssertTrue(reloaded.items.isEmpty)
    }
}
