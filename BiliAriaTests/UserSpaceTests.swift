import XCTest
@testable import BiliAria

final class UserSpaceTests: XCTestCase {
    func testUserCardPayloadDecoding() throws {
        let json = """
        {"card": {"mid": "208259", "name": "哔哩哔哩", "face": "http://i0.hdslb.com/bfs/face/a.jpg",
                  "sign": "你感兴趣的视频都在B站", "fans": 5000000,
                  "level_info": {"current_level": 6}},
         "archive_count": 1234}
        """
        let payload = try JSONDecoder().decode(UserCardPayload.self, from: Data(json.utf8))
        let profile = try XCTUnwrap(payload.profile(fallbackMid: 1))
        XCTAssertEqual(profile.mid, 208259)
        XCTAssertEqual(profile.name, "哔哩哔哩")
        XCTAssertEqual(profile.faceURL?.absoluteString, "https://i0.hdslb.com/bfs/face/a.jpg")
        XCTAssertEqual(profile.sign, "你感兴趣的视频都在B站")
        XCTAssertEqual(profile.fans, 5000000)
        XCTAssertEqual(profile.level, 6)
        XCTAssertEqual(profile.archiveCount, 1234)
    }

    func testUserCardPayloadMissingCardReturnsNil() throws {
        let payload = try JSONDecoder().decode(UserCardPayload.self, from: Data("{}".utf8))
        XCTAssertNil(payload.profile(fallbackMid: 42))
    }

    func testSpaceArcPayloadMapsVideosAndPagination() throws {
        let json = """
        {"list": {"vlist": [
            {"bvid": "BV1xx411c7mD", "aid": 100, "title": "第一 &amp; 集", "pic": "//i0.hdslb.com/a.jpg",
             "length": "12:34", "play": 5678, "video_review": 90, "author": "UP", "mid": 7,
             "created": 1700000000, "description": "desc"},
            {"bvid": "", "aid": 101, "title": "无 bvid 应丢弃"},
            {"bvid": "BV1yy411c7mE", "aid": 102, "title": "第二集", "pic": "http://i0.hdslb.com/b.jpg",
             "length": "3:05", "play": "12", "video_review": 3, "author": "UP", "mid": 7}
         ]},
         "page": {"pn": 1, "ps": 2, "count": 5}}
        """
        let payload = try JSONDecoder().decode(SpaceArcPayload.self, from: Data(json.utf8))
        let page = payload.videoPage(mid: 7, requestedPage: 1, pageSize: 2)
        XCTAssertEqual(page.items.count, 2)
        XCTAssertEqual(page.pageNumber, 1)
        XCTAssertEqual(page.totalCount, 5)
        XCTAssertTrue(page.hasMore)

        let first = page.items[0]
        XCTAssertEqual(first.bvid, "BV1xx411c7mD")
        XCTAssertEqual(first.aid, 100)
        XCTAssertEqual(first.title, "第一 & 集")
        XCTAssertEqual(first.coverURL?.absoluteString, "https://i0.hdslb.com/a.jpg")
        XCTAssertEqual(first.durationSeconds, 754)
        XCTAssertEqual(first.ownerName, "UP")
        XCTAssertEqual(first.ownerMid, 7)
        XCTAssertEqual(first.viewCount, 5678)
        XCTAssertEqual(first.danmakuCount, 90)
        XCTAssertEqual(first.goto, "av")

        let second = page.items[1]
        XCTAssertEqual(second.bvid, "BV1yy411c7mE")
        XCTAssertEqual(second.durationSeconds, 185)
        XCTAssertEqual(second.viewCount, 12)
    }

    func testSpaceArcPayloadLastPageHasNoMore() throws {
        let json = """
        {"list": {"vlist": [{"bvid": "BV1", "aid": 1, "title": "t", "length": "01:00"}]},
         "page": {"pn": 3, "ps": 2, "count": 5}}
        """
        let payload = try JSONDecoder().decode(SpaceArcPayload.self, from: Data(json.utf8))
        let page = payload.videoPage(mid: 7, requestedPage: 3, pageSize: 2)
        XCTAssertEqual(page.items.count, 1)
        XCTAssertFalse(page.hasMore)
        XCTAssertEqual(page.totalCount, 5)
    }

    func testSpaceArcPayloadEmptyList() throws {
        let payload = try JSONDecoder().decode(SpaceArcPayload.self, from: Data("{}".utf8))
        let page = payload.videoPage(mid: 7, requestedPage: 1, pageSize: 20)
        XCTAssertTrue(page.items.isEmpty)
        XCTAssertFalse(page.hasMore)
        XCTAssertEqual(page.pageNumber, 1)
    }
}
