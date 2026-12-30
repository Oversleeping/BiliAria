import XCTest
@testable import BiliAria

final class BiliModelsTests: XCTestCase {
    private func decode<T: Decodable>(_ type: T.Type, from json: String) throws -> T {
        try JSONDecoder().decode(T.self, from: Data(json.utf8))
    }

    func testBiliVideoDecodesAvItem() throws {
        let json = """
        {"id": 117834659141182, "bvid": "BV1ocUQzVEa3", "cid": 44696471536, "goto": "av",
         "title": "电影里的菜都是真的吗？", "pic": "https://i0.hdslb.com/bfs/archive/cover.jpg",
         "duration": 952, "owner": {"mid": 946974, "name": "影视飓风"},
         "stat": {"view": 5474605, "danmaku": 12000, "like": 300000}}
        """
        let video = try decode(BiliVideo.self, from: json)
        XCTAssertEqual(video.bvid, "BV1ocUQzVEa3")
        XCTAssertEqual(video.cid, 44696471536)
        XCTAssertEqual(video.aid, 117834659141182)
        XCTAssertEqual(video.goto, "av")
        XCTAssertEqual(video.ownerName, "影视飓风")
        XCTAssertEqual(video.durationSeconds, 952)
        XCTAssertEqual(video.durationText, "15:52")
        XCTAssertEqual(video.viewText, "547.5万")
        XCTAssertEqual(video.coverURL?.absoluteString, "https://i0.hdslb.com/bfs/archive/cover.jpg")
    }

    func testBiliVideoToleratesAdPlaceholderItem() throws {
        let video = try decode(BiliVideo.self, from: #"{"goto": "ad", "title": ""}"#)
        XCTAssertEqual(video.goto, "ad")
        XCTAssertEqual(video.bvid, "")
        XCTAssertEqual(video.cid, 0)
        XCTAssertNil(video.coverURL)
    }

    func testBiliVideoUpgradesCoverURLToHTTPS() throws {
        let video = try decode(BiliVideo.self, from: #"{"pic": "http://i0.hdslb.com/bfs/archive/cover.jpg"}"#)
        XCTAssertEqual(video.coverURL?.absoluteString, "https://i0.hdslb.com/bfs/archive/cover.jpg")

        let protocolRelative = try decode(BiliVideo.self, from: #"{"pic": "//i2.hdslb.com/bfs/archive/cover.jpg"}"#)
        XCTAssertEqual(protocolRelative.coverURL?.absoluteString, "https://i2.hdslb.com/bfs/archive/cover.jpg")
    }

    func testPlayInfoDecodesDashStreams() throws {
        let json = """
        {"quality": 64, "format": "flv720", "timelength": 951808,
         "accept_quality": [64, 32, 16], "accept_description": ["高清 720P", "清晰 480P", "流畅 360P"],
         "dash": {"duration": 952, "video": [
            {"id": 32, "baseUrl": "https://example.com/v.m4s", "backupUrl": ["https://backup.example.com/v.m4s"],
             "bandwidth": 321663, "mimeType": "video/mp4", "codecs": "avc1.64001F", "width": 852, "height": 480,
             "codecid": 7, "frameRate": "29.970",
             "segment_base": {"initialization": "0-934", "index_range": "935-3278"}}
         ], "audio": [
            {"id": 30280, "base_url": "https://example.com/a.m4s", "bandwidth": 178857,
             "mime_type": "audio/mp4", "codecs": "mp4a.40.2", "codecid": 0,
             "SegmentBase": {"Initialization": "0-836", "indexRange": "837-3156"}}
         ]}}
        """
        let info = try decode(PlayInfo.self, from: json)
        XCTAssertEqual(info.quality, 64)
        XCTAssertEqual(info.format, "flv720")
        XCTAssertEqual(info.acceptQuality, [64, 32, 16])
        XCTAssertEqual(info.acceptDescription, ["高清 720P", "清晰 480P", "流畅 360P"])

        let video = try XCTUnwrap(info.dash?.video.first)
        XCTAssertEqual(video.baseURL, "https://example.com/v.m4s")
        XCTAssertEqual(video.backupURLs, ["https://backup.example.com/v.m4s"])
        XCTAssertEqual(video.width, 852)
        XCTAssertEqual(video.height, 480)
        XCTAssertEqual(video.codecid, 7)
        XCTAssertEqual(video.segmentBase?.initialization, "0-934")
        XCTAssertEqual(video.segmentBase?.indexRange, "935-3278")

        let audio = try XCTUnwrap(info.dash?.audio.first)
        XCTAssertEqual(audio.baseURL, "https://example.com/a.m4s")
        XCTAssertEqual(audio.mimeType, "audio/mp4")
        XCTAssertEqual(audio.segmentBase?.initialization, "0-836")
        XCTAssertEqual(audio.segmentBase?.indexRange, "837-3156")
    }

    func testEnvelopeMapsBusinessCodesToErrors() {
        XCTAssertThrowsError(try decode(BiliEnvelope<PlayInfo>.self, from: #"{"code": -352, "message": "风控校验失败"}"#)) { error in
            XCTAssertEqual(error as? BiliAPIError, .riskControl(code: -352))
        }
        XCTAssertThrowsError(try decode(BiliEnvelope<PlayInfo>.self, from: #"{"code": -101, "message": "账号未登录"}"#)) { error in
            XCTAssertEqual(error as? BiliAPIError, .notLoggedIn)
        }
        XCTAssertThrowsError(try decode(BiliEnvelope<PlayInfo>.self, from: #"{"code": -400, "msg": "请求错误"}"#)) { error in
            XCTAssertEqual(error as? BiliAPIError, .api(code: -400, message: "请求错误"))
        }
    }
}
