import XCTest
@testable import BiliAria

final class DashTrackTests: XCTestCase {
    private let sampleInfo = DashTrackInfo(codecs: "avc1.64001F", bandwidth: 321_663, width: 852, height: 480, qualityID: 32, codecid: 7)

    func testParseByteRange() {
        XCTAssertEqual(parseByteRange("0-934"), ByteRange(offset: 0, length: 935))
        XCTAssertEqual(parseByteRange("935-3278"), ByteRange(offset: 935, length: 2344))
        XCTAssertNil(parseByteRange("abc"))
        XCTAssertNil(parseByteRange("10-5"))
    }

    func testBuildDashTrackComputesSegmentOffsetsAndDurations() throws {
        let sidx = makeSidxBox(timescale: 16_000, firstOffset: 0, entries: [(100, 80_000), (200, 160_000)])
        var head = Data(repeating: 0, count: 32) // 模拟 ftyp + moov
        head.append(sidx)
        let indexRange = ByteRange(offset: 32, length: sidx.count)
        let track = try buildDashTrack(
            kind: "video",
            baseURLs: ["https://example.com/v.m4s"],
            initRange: ByteRange(offset: 0, length: 32),
            indexRange: indexRange,
            head: head,
            info: sampleInfo
        )
        let mediaStart = 32 + sidx.count
        XCTAssertEqual(track.segments.map(\.offset), [mediaStart, mediaStart + 100])
        XCTAssertEqual(track.segments.map(\.length), [100, 200])
        XCTAssertEqual(track.segments[0].duration, 5.0, accuracy: 0.0001)
        XCTAssertEqual(track.segments[1].duration, 10.0, accuracy: 0.0001)
        XCTAssertEqual(track.totalDuration, 15.0, accuracy: 0.0001)
        XCTAssertEqual(track.maxSegmentDuration, 10.0, accuracy: 0.0001)
        XCTAssertEqual(track.width, 852)
        XCTAssertEqual(track.height, 480)
        XCTAssertEqual(track.qualityID, 32)
        XCTAssertEqual(track.codecid, 7)
    }

    func testBuildDashTrackRespectsFirstOffset() throws {
        let sidx = makeSidxBox(timescale: 48_000, firstOffset: 64, entries: [(90, 240_640)])
        let head = sidx
        let track = try buildDashTrack(
            kind: "audio",
            baseURLs: ["https://example.com/a.m4s"],
            initRange: ByteRange(offset: 0, length: 16),
            indexRange: ByteRange(offset: 0, length: sidx.count),
            head: head,
            info: DashTrackInfo(codecs: "mp4a.40.2", bandwidth: 178_857, width: 0, height: 0, qualityID: 30_280, codecid: 0)
        )
        XCTAssertEqual(track.segments.first?.offset, sidx.count + 64)
        XCTAssertEqual(track.segments.first?.duration ?? 0, 240_640.0 / 48_000.0, accuracy: 0.0001)
    }

    func testBuildDashTrackThrowsWithoutSidx() {
        let head = Data(repeating: 0, count: 64)
        XCTAssertThrowsError(try buildDashTrack(
            kind: "video",
            baseURLs: ["x"],
            initRange: ByteRange(offset: 0, length: 32),
            indexRange: ByteRange(offset: 32, length: 32),
            head: head,
            info: sampleInfo
        ))
    }

    func testHLSPlaylistGeneration() throws {
        let video = DashTrack(
            kind: "video",
            baseURLs: ["https://v"],
            initRange: ByteRange(offset: 0, length: 935),
            segments: [
                DashSegment(offset: 935, length: 100, duration: 5.0),
                DashSegment(offset: 1035, length: 200, duration: 5.005),
            ],
            totalDuration: 10.005,
            maxSegmentDuration: 5.005,
            codecs: "avc1.64001F",
            bandwidth: 321_663,
            width: 852,
            height: 480,
            qualityID: 32,
            codecid: 7
        )
        let audio = DashTrack(
            kind: "audio",
            baseURLs: ["https://a"],
            initRange: ByteRange(offset: 0, length: 837),
            segments: [DashSegment(offset: 837, length: 90, duration: 5.0)],
            totalDuration: 5.0,
            maxSegmentDuration: 5.0,
            codecs: "mp4a.40.2",
            bandwidth: 178_857,
            width: 0,
            height: 0,
            qualityID: 30_280,
            codecid: 0
        )

        let base = "http://127.0.0.1:1234"
        let master = DashHLSPlaylist.master(base: base, video: video, audio: audio)
        XCTAssertTrue(master.contains("#EXT-X-MEDIA:TYPE=AUDIO,GROUP-ID=\"aud\"")
            )
        XCTAssertTrue(master.contains("BANDWIDTH=500520"))
        XCTAssertTrue(master.contains("RESOLUTION=852x480"))
        XCTAssertTrue(master.contains("CODECS=\"avc1.64001F,mp4a.40.2\""))
        XCTAssertTrue(master.contains("\(base)/video.m3u8"))

        let media = DashHLSPlaylist.media(base: base, track: video, prefix: "v")
        XCTAssertTrue(media.contains("#EXT-X-TARGETDURATION:6"))
        XCTAssertTrue(media.contains("#EXT-X-MAP:URI=\"\(base)/v/init\""))
        XCTAssertTrue(media.contains("#EXTINF:5.000000,\n\(base)/v/seg/0"))
        XCTAssertTrue(media.contains("#EXTINF:5.005000,\n\(base)/v/seg/1"))
        XCTAssertTrue(media.hasSuffix("#EXT-X-ENDLIST\n"))
    }

    // MARK: - 构造测试用 sidx box（version 1）

    private func makeSidxBox(timescale: UInt32, firstOffset: UInt64, entries: [(size: Int, ticks: UInt32)]) -> Data {
        var body = Data()
        func be32(_ value: UInt32) {
            var v = value.bigEndian
            withUnsafeBytes(of: &v) { body.append(contentsOf: $0) }
        }
        func be16(_ value: UInt16) {
            var v = value.bigEndian
            withUnsafeBytes(of: &v) { body.append(contentsOf: $0) }
        }
        func be64(_ value: UInt64) {
            var v = value.bigEndian
            withUnsafeBytes(of: &v) { body.append(contentsOf: $0) }
        }
        body.append(contentsOf: Array("sidx".utf8))
        be32(1 << 24) // version 1, flags 0
        be32(1) // reference_ID
        be32(timescale)
        be64(0) // earliest_presentation_time
        be64(firstOffset)
        be16(0) // reserved
        be16(UInt16(entries.count))
        for entry in entries {
            be32(UInt32(entry.size & 0x7fff_ffff))
            be32(entry.ticks)
            be32(0x9000_0000) // starts_with_SAP=1, SAP_type=1, delta=0
        }
        var box = Data()
        var size = UInt32(4 + body.count).bigEndian
        withUnsafeBytes(of: &size) { box.append(contentsOf: $0) }
        box.append(body)
        return box
    }
}
