import XCTest
@testable import BiliAria

@MainActor
final class SearchTests: XCTestCase {
    func testSearchVideoDecodingCleansTitleAndCover() throws {
        let json = """
        {"bvid":"BV1xx411c7mD","aid":"12345","title":"<em class=\\"keyword\\">电影</em>解说 &amp; 推荐","author":"测试UP","pic":"//i1.hdslb.com/bfs/archive/abc.jpg","play":"123456","video_review":789,"duration":"12:34","description":"简介 &lt;tag&gt;"}
        """
        let video = try JSONDecoder().decode(SearchVideo.self, from: Data(json.utf8))
        XCTAssertEqual(video.bvid, "BV1xx411c7mD")
        XCTAssertEqual(video.aid, 12345)
        XCTAssertEqual(video.title, "电影解说 & 推荐")
        XCTAssertEqual(video.author, "测试UP")
        XCTAssertEqual(video.coverURL?.absoluteString, "https://i1.hdslb.com/bfs/archive/abc.jpg")
        XCTAssertEqual(video.playCount, 123456)
        XCTAssertEqual(video.danmakuCount, 789)
        XCTAssertEqual(video.durationSeconds, 754)
        XCTAssertEqual(video.description, "简介 <tag>")
    }

    func testCleanHTMLStripsTagsAndEntities() {
        XCTAssertEqual(SearchText.cleanHTML("  <em class=\"keyword\">测试</em> &amp; 标题&lt;1&gt; "), "测试 & 标题<1>")
        XCTAssertEqual(SearchText.cleanHTML("&#39;引号&#39; &quot;双&quot;&nbsp;尾"), "'引号' \"双\" 尾")
        XCTAssertEqual(SearchText.cleanHTML(""), "")
    }

    func testParseDuration() {
        XCTAssertEqual(SearchText.parseDuration("12:34"), 754)
        XCTAssertEqual(SearchText.parseDuration("1:02:03"), 3723)
        XCTAssertEqual(SearchText.parseDuration("0:59"), 59)
        XCTAssertEqual(SearchText.parseDuration("123"), 123)
        XCTAssertEqual(SearchText.parseDuration(""), 0)
        XCTAssertEqual(SearchText.parseDuration("abc"), 0)
    }

    func testHotSearchAndSuggestionDecoding() throws {
        let hotJSON = """
        {"keyword":"内存市场反转","show_name":"内存市场反转买方开始出货","heat_score":1220419}
        """
        let hot = try JSONDecoder().decode(HotSearchItem.self, from: Data(hotJSON.utf8))
        XCTAssertEqual(hot.keyword, "内存市场反转")
        XCTAssertEqual(hot.heatScore, 1220419)

        let suggestJSON = """
        {"term":"电影解说","value":"电影解说"}
        """
        let suggestion = try JSONDecoder().decode(SearchSuggestion.self, from: Data(suggestJSON.utf8))
        XCTAssertEqual(suggestion.term, "电影解说")
    }

    func testSearchHistoryStore() {
        let suite = "BiliAriaTests.searchHistory.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suite)!
        defaults.removePersistentDomain(forName: suite)
        let store = SearchHistoryStore(defaults: defaults, storageKey: "history")

        store.add("  电影  ")
        store.add("纪录片")
        store.add("电影")
        XCTAssertEqual(store.keywords, ["电影", "纪录片"])
        store.add("   ")
        XCTAssertEqual(store.keywords, ["电影", "纪录片"])

        for index in 0..<25 {
            store.add("词\(index)")
        }
        XCTAssertEqual(store.keywords.count, 20)
        XCTAssertEqual(store.keywords.first, "词24")
        XCTAssertFalse(store.keywords.contains("电影"))

        store.remove("词24")
        XCTAssertEqual(store.keywords.first, "词23")

        let reloaded = SearchHistoryStore(defaults: defaults, storageKey: "history")
        XCTAssertEqual(reloaded.keywords.first, "词23")
        XCTAssertEqual(reloaded.keywords.count, 19)

        store.clear()
        XCTAssertTrue(store.keywords.isEmpty)
        XCTAssertTrue(SearchHistoryStore(defaults: defaults, storageKey: "history").keywords.isEmpty)
    }
}
