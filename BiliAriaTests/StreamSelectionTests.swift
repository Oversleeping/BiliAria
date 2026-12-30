import XCTest
@testable import BiliAria

final class StreamSelectionTests: XCTestCase {
    private func makePlayInfo() throws -> PlayInfo {
        let json = """
        {"quality": 80, "accept_quality": [120, 80, 64, 32],
         "accept_description": ["超清 4K", "高清 1080P", "高清 720P", "清晰 480P"],
         "dash": {"duration": 100, "video": [
            {"id": 120, "baseUrl": "https://v/4k-avc.m4s", "bandwidth": 5000000, "codecid": 7, "width": 3840, "height": 2160, "codecs": "avc1.640033", "segment_base": {"initialization": "0-10", "index_range": "11-20"}},
            {"id": 120, "baseUrl": "https://v/4k-hevc.m4s", "bandwidth": 3000000, "codecid": 12, "width": 3840, "height": 2160, "codecs": "hvc1", "segment_base": {"initialization": "0-10", "index_range": "11-20"}},
            {"id": 80, "baseUrl": "https://v/1080p-avc.m4s", "bandwidth": 2000000, "codecid": 7, "width": 1920, "height": 1080, "codecs": "avc1.640028", "segment_base": {"initialization": "0-10", "index_range": "11-20"}},
            {"id": 64, "baseUrl": "https://v/720p-avc.m4s", "bandwidth": 1000000, "codecid": 7, "width": 1280, "height": 720, "codecs": "avc1.64001F", "segment_base": {"initialization": "0-10", "index_range": "11-20"}},
            {"id": 32, "baseUrl": "https://v/480p-noseg.m4s", "bandwidth": 500000, "codecid": 7, "width": 852, "height": 480, "codecs": "avc1.64001F"}
         ], "audio": [
            {"id": 30280, "baseUrl": "https://a/1.m4s", "bandwidth": 178857, "codecid": 0, "codecs": "mp4a.40.2"},
            {"id": 30232, "baseUrl": "https://a/2.m4s", "bandwidth": 96258, "codecid": 0, "codecs": "mp4a.40.2", "segment_base": {"initialization": "0-10", "index_range": "11-20"}}
         ]}}
        """
        return try JSONDecoder().decode(PlayInfo.self, from: Data(json.utf8))
    }

    func testDefaultsTo1080PAVC() throws {
        let info = try makePlayInfo()
        let dash = try XCTUnwrap(info.dash)
        let stream = try XCTUnwrap(PlaybackStreamSelection.pickVideoStream(dash: dash, preferredQuality: 0))
        XCTAssertEqual(stream.id, 80)
        XCTAssertEqual(stream.baseURL, "https://v/1080p-avc.m4s")
    }

    func testPreferredQualityExactMatch() throws {
        let info = try makePlayInfo()
        let dash = try XCTUnwrap(info.dash)
        let stream = try XCTUnwrap(PlaybackStreamSelection.pickVideoStream(dash: dash, preferredQuality: 80))
        XCTAssertEqual(stream.id, 80)
        XCTAssertEqual(stream.baseURL, "https://v/1080p-avc.m4s")
    }

    func testPreferredQualityFallsBackToLowerAvailable() throws {
        let info = try makePlayInfo()
        let dash = try XCTUnwrap(info.dash)
        let stream = try XCTUnwrap(PlaybackStreamSelection.pickVideoStream(dash: dash, preferredQuality: 112))
        XCTAssertEqual(stream.id, 80)
    }

    func testQualityOptionsAndLabels() throws {
        let info = try makePlayInfo()
        let options = PlaybackStreamSelection.qualityOptions(from: info)
        XCTAssertEqual(options.map(\.id), [120, 80, 64])
        XCTAssertEqual(options.map(\.title), ["超清 4K", "高清 1080P", "高清 720P"])

        let dash = try XCTUnwrap(info.dash)
        let stream = try XCTUnwrap(PlaybackStreamSelection.pickVideoStream(dash: dash, preferredQuality: 64))
        XCTAssertEqual(PlaybackStreamSelection.qualityLabel(playInfo: info, stream: stream), "高清 720P · AVC · 1280×720")

        let audio = try XCTUnwrap(PlaybackStreamSelection.pickAudioStream(dash: dash))
        XCTAssertEqual(audio.id, 30232) // 30280 缺少 segment_base 被过滤
    }
}
