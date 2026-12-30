import XCTest
@testable import BiliAria

@MainActor
final class VideoCacheStoreTests: XCTestCase {
    private func makeTempDir() -> URL {
        let url = FileManager.default.temporaryDirectory
            .appendingPathComponent("BiliAriaCacheTests-\(UUID().uuidString)", isDirectory: true)
        try? FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        return url
    }

    private func sampleCached(id: String, bvid: String = "BV1test") -> CachedVideo {
        CachedVideo(
            id: id,
            bvid: bvid,
            cid: 123,
            aid: 456,
            title: "测试视频",
            coverURL: nil,
            ownerName: "UP",
            ownerMid: 1,
            duration: 12,
            qualityID: 64,
            qualityTitle: "高清 720P",
            qualityText: "高清 720P · AVC · 1280×720",
            pageTitle: nil,
            createdAt: Date(timeIntervalSince1970: 1_700_000_000),
            totalBytes: 1_048_576,
            danmakuSegments: 1,
            danmakuCount: 12
        )
    }

    func testCacheIDFormat() {
        XCTAssertEqual(VideoCacheStore.cacheID(bvid: "BV1xx", cid: 42, qualityID: 80), "BV1xx-42-80")
    }

    func testLoadIndexDropsMissingItemsAndCleansPartialOrphans() throws {
        let base = makeTempDir()
        defer { try? FileManager.default.removeItem(at: base) }
        let existing = sampleCached(id: "BV1test-123-64")
        let missing = sampleCached(id: "BV1missing-123-80", bvid: "BV1missing")
        try FileManager.default.createDirectory(
            at: base.appendingPathComponent(existing.id, isDirectory: true),
            withIntermediateDirectories: true
        )
        try FileManager.default.createDirectory(
            at: base.appendingPathComponent("BV1orphan-1-80", isDirectory: true),
            withIntermediateDirectories: true
        )
        try FileManager.default.createDirectory(
            at: base.appendingPathComponent("BV1test-123-80.partial", isDirectory: true),
            withIntermediateDirectories: true
        )
        let indexData = try JSONEncoder().encode([existing, missing])
        try indexData.write(to: base.appendingPathComponent("index.json"))

        let store = VideoCacheStore(baseDirectory: base)
        XCTAssertEqual(store.items.map(\.id), [existing.id])
        XCTAssertEqual(store.totalBytes, existing.totalBytes)
        let fm = FileManager.default
        XCTAssertFalse(fm.fileExists(atPath: base.appendingPathComponent("BV1orphan-1-80").path))
        XCTAssertFalse(fm.fileExists(atPath: base.appendingPathComponent("BV1test-123-80.partial").path))
        XCTAssertTrue(fm.fileExists(atPath: base.appendingPathComponent(existing.id).path))

        store.delete(id: existing.id)
        XCTAssertTrue(store.items.isEmpty)
        XCTAssertFalse(fm.fileExists(atPath: base.appendingPathComponent(existing.id).path))
        let reloaded = VideoCacheStore(baseDirectory: base)
        XCTAssertTrue(reloaded.items.isEmpty)
    }

    func testLoadTracksAndDanmakuRoundTrip() throws {
        let dir = makeTempDir()
        defer { try? FileManager.default.removeItem(at: dir) }
        let video = DashTrack(
            kind: "video",
            baseURLs: ["https://example.com/v.m4s"],
            initRange: ByteRange(offset: 0, length: 10),
            segments: [
                DashSegment(offset: 11, length: 100, duration: 1.5),
                DashSegment(offset: 111, length: 120, duration: 1.5),
            ],
            totalDuration: 3.0,
            maxSegmentDuration: 1.5,
            codecs: "avc1.640028",
            bandwidth: 2_000_000,
            width: 1920,
            height: 1080,
            qualityID: 80,
            codecid: 7
        )
        let audio = DashTrack(
            kind: "audio",
            baseURLs: ["https://example.com/a.m4s"],
            initRange: ByteRange(offset: 0, length: 8),
            segments: [DashSegment(offset: 9, length: 60, duration: 3.0)],
            totalDuration: 3.0,
            maxSegmentDuration: 3.0,
            codecs: "mp4a.40.2",
            bandwidth: 128_000,
            width: 0,
            height: 0,
            qualityID: 30280,
            codecid: 0
        )
        try JSONEncoder().encode(video).write(to: dir.appendingPathComponent("video.json"))
        try JSONEncoder().encode(audio).write(to: dir.appendingPathComponent("audio.json"))
        let danmaku: [[DanmakuRaw]] = [
            [DanmakuRaw(progress: 1.25, mode: 1, fontSize: 25, color: 16_711_680, content: "弹幕A")],
            [DanmakuRaw(progress: 361.0, mode: 5, fontSize: 25, color: 0, content: "顶部弹幕")],
        ]
        try JSONEncoder().encode(danmaku).write(to: dir.appendingPathComponent("danmaku.json"))

        let tracks = try VideoCacheStore.loadTracks(directory: dir)
        XCTAssertEqual(tracks.video.kind, "video")
        XCTAssertEqual(tracks.video.segments.count, 2)
        XCTAssertEqual(tracks.video.qualityID, 80)
        XCTAssertEqual(tracks.audio.segments.count, 1)
        XCTAssertEqual(tracks.audio.bandwidth, 128_000)

        let segments = VideoCacheStore.loadDanmakuSegments(directory: dir)
        XCTAssertEqual(segments.count, 2)
        XCTAssertEqual(segments[0].first?.content, "弹幕A")
        XCTAssertEqual(segments[1].first?.mode, 5)
    }

    func testBytesFormatter() {
        XCTAssertEqual(BiliFormat.bytes(512), "512B")
        XCTAssertEqual(BiliFormat.bytes(2048), "2KB")
        XCTAssertEqual(BiliFormat.bytes(1_048_576), "1.0MB")
        XCTAssertEqual(BiliFormat.bytes(2_147_483_648), "2.00GB")
    }
}
