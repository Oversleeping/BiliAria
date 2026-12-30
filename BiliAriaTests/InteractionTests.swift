import XCTest
@testable import BiliAria

final class InteractionTests: XCTestCase {
    func testLikeRequestParams() {
        let like = InteractionRequests.like(aid: 123, liked: true, csrf: "csrf1")
        XCTAssertEqual(like.path, "/x/web-interface/archive/like")
        XCTAssertEqual(like.params["aid"], "123")
        XCTAssertEqual(like.params["like"], "1")
        XCTAssertEqual(like.params["csrf"], "csrf1")
        XCTAssertEqual(like.body, "aid=123&csrf=csrf1&like=1")

        let unlike = InteractionRequests.like(aid: 123, liked: false, csrf: "csrf1")
        XCTAssertEqual(unlike.params["like"], "2")
    }

    func testCoinRequestClampsCountAndSelectLike() {
        let two = InteractionRequests.coin(aid: 9, count: 5, alsoLike: true, csrf: "c")
        XCTAssertEqual(two.path, "/x/web-interface/coin/add")
        XCTAssertEqual(two.params["aid"], "9")
        XCTAssertEqual(two.params["multiply"], "2")
        XCTAssertEqual(two.params["select_like"], "1")
        XCTAssertEqual(two.params["csrf"], "c")

        let one = InteractionRequests.coin(aid: 9, count: 0, alsoLike: false, csrf: "c")
        XCTAssertEqual(one.params["multiply"], "1")
        XCTAssertEqual(one.params["select_like"], "0")
    }

    func testFavoriteRequestAddAndDelete() {
        let add = InteractionRequests.favorite(aid: 99, folderIDs: [11, 22], add: true, csrf: "c")
        XCTAssertEqual(add.path, "/x/v3/fav/resource/deal")
        XCTAssertEqual(add.params["rid"], "99")
        XCTAssertEqual(add.params["type"], "2")
        XCTAssertEqual(add.params["add_media_ids"], "11,22")
        XCTAssertNil(add.params["del_media_ids"])

        let remove = InteractionRequests.favorite(aid: 99, folderIDs: [11], add: false, csrf: "c")
        XCTAssertEqual(remove.params["del_media_ids"], "11")
        XCTAssertNil(remove.params["add_media_ids"])
    }

    func testDanmakuRequestEncoding() {
        let request = InteractionRequests.danmaku(
            bvid: "BV1xx411c7mD",
            cid: 44696471536,
            message: "你好 世界&?",
            progress: 12.3456,
            mode: 5,
            color: 0xFFFFFF,
            csrf: "c"
        )
        XCTAssertEqual(request.path, "/x/v2/dm/post")
        XCTAssertEqual(request.params["type"], "1")
        XCTAssertEqual(request.params["oid"], "44696471536")
        XCTAssertEqual(request.params["bvid"], "BV1xx411c7mD")
        XCTAssertEqual(request.params["msg"], "你好 世界&?")
        XCTAssertEqual(request.params["progress"], "12346")
        XCTAssertEqual(request.params["mode"], "5")
        XCTAssertEqual(request.params["color"], "16777215")
        XCTAssertEqual(request.params["fontsize"], "25")
        XCTAssertEqual(request.params["csrf"], "c")
        XCTAssertTrue(request.body.contains("msg=%E4%BD%A0%E5%A5%BD%20%E4%B8%96%E7%95%8C%26%3F"))
    }

    func testFavoriteFolderDecoding() throws {
        let json = """
        [
          {"id": 123, "title": "默认收藏夹", "fav_state": 1, "media_count": 42},
          {"id": "456", "title": "学习", "fav_state": true, "mediaCount": "7"}
        ]
        """
        let folders = try JSONDecoder().decode([FavoriteFolder].self, from: Data(json.utf8))
        XCTAssertEqual(folders.count, 2)
        XCTAssertEqual(folders[0].id, 123)
        XCTAssertEqual(folders[0].title, "默认收藏夹")
        XCTAssertTrue(folders[0].favState)
        XCTAssertEqual(folders[0].mediaCount, 42)
        XCTAssertEqual(folders[1].id, 456)
        XCTAssertTrue(folders[1].favState)
        XCTAssertEqual(folders[1].mediaCount, 7)
    }

    func testSubtitleTrackDecodingAndPreference() throws {
        let json = """
        {"subtitle": {"subtitles": [
          {"lan": "en-US", "lan_doc": "English", "is_lock": 0, "subtitle_url": "//i0.hdslb.com/bfs/subtitle/en.json", "ai_type": 0},
          {"lan": "ai-zh", "lan_doc": "中文（自动生成）", "is_lock": 0, "subtitle_url": "//aisubtitle.hdslb.com/bfs/ai_subtitle/zh.json", "ai_type": 1},
          {"lan": "zh-CN", "lan_doc": "中文（中国）", "is_lock": 1, "subtitle_url": "http://i0.hdslb.com/bfs/subtitle/zh.json", "ai_type": 0}
        ]}}
        """
        struct Wrapper: Decodable {
            struct Subtitle: Decodable { let subtitles: [SubtitleTrack]? }
            let subtitle: Subtitle?
        }
        let wrapper = try JSONDecoder().decode(Wrapper.self, from: Data(json.utf8))
        let tracks = try XCTUnwrap(wrapper.subtitle?.subtitles)
        XCTAssertEqual(tracks.count, 3)
        XCTAssertEqual(tracks[0].url?.absoluteString, "https://i0.hdslb.com/bfs/subtitle/en.json")
        XCTAssertEqual(tracks[2].url?.absoluteString, "https://i0.hdslb.com/bfs/subtitle/zh.json")
        XCTAssertTrue(tracks[1].isAI)
        XCTAssertTrue(tracks[2].isLocked)
        XCTAssertFalse(tracks[0].isAI)

        // 人工中文优先
        XCTAssertEqual(SubtitleTimeline.preferredTrack(from: tracks)?.lan, "zh-CN")
        // 没有人工中文时选 AI 中文
        let noHuman = tracks.filter { $0.lan != "zh-CN" }
        XCTAssertEqual(SubtitleTimeline.preferredTrack(from: noHuman)?.lan, "ai-zh")
        // 没有中文时取第一个可用轨道
        let englishOnly = tracks.filter { $0.lan == "en-US" }
        XCTAssertEqual(SubtitleTimeline.preferredTrack(from: englishOnly)?.lan, "en-US")
        // 无可用 URL 返回 nil
        XCTAssertNil(SubtitleTimeline.preferredTrack(from: [SubtitleTrack(lan: "zh-CN", lanDoc: "中文", url: nil, isLocked: false, isAI: false)]))
    }

    func testSubtitleParseAndActiveCue() throws {
        let json = """
        {"body": [
          {"from": 5.0, "to": 7.5, "content": "第二句"},
          {"from": 0.0, "to": 2.0, "content": "第一句"},
          {"from": 2.5, "to": 2.5, "content": "空区间"},
          {"from": 8.0, "to": 9.0, "content": ""}
        ]}
        """
        let cues = try SubtitleTimeline.parse(Data(json.utf8))
        XCTAssertEqual(cues.map(\.content), ["第一句", "第二句"])

        XCTAssertEqual(SubtitleTimeline.activeCue(at: 0, in: cues)?.content, "第一句")
        XCTAssertEqual(SubtitleTimeline.activeCue(at: 1.999, in: cues)?.content, "第一句")
        XCTAssertNil(SubtitleTimeline.activeCue(at: 2.0, in: cues))
        XCTAssertNil(SubtitleTimeline.activeCue(at: 4.0, in: cues))
        XCTAssertEqual(SubtitleTimeline.activeCue(at: 5.0, in: cues)?.content, "第二句")
        XCTAssertEqual(SubtitleTimeline.activeCue(at: 7.0, in: cues)?.content, "第二句")
        XCTAssertNil(SubtitleTimeline.activeCue(at: 7.5, in: cues))
        XCTAssertNil(SubtitleTimeline.activeCue(at: .nan, in: cues))
    }
}
