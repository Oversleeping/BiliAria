import XCTest
@testable import BiliAria

@MainActor
final class SettingsTests: XCTestCase {
    private func makeDefaults() -> UserDefaults {
        let suite = "SettingsTests-\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suite)!
        defaults.removePersistentDomain(forName: suite)
        return defaults
    }

    func testTabSettingsDefaults() {
        let store = TabSettingsStore(defaults: makeDefaults())
        XCTAssertEqual(store.enabledTabs, [.recommend, .dynamic])
        XCTAssertEqual(BottomTab.recommend.title, "主页")
        XCTAssertFalse(store.showPopular)
        XCTAssertFalse(store.showDiscover)
        XCTAssertFalse(store.showLive)
        XCTAssertTrue(store.showDynamic)
    }

    func testTabSettingsToggleAndPersist() {
        let defaults = makeDefaults()
        let store = TabSettingsStore(defaults: defaults)
        store.showPopular = true
        store.showDiscover = true
        store.showLive = true
        XCTAssertEqual(store.enabledTabs, [.recommend, .popular, .discover, .live, .dynamic])

        store.showDynamic = false
        XCTAssertEqual(store.enabledTabs, [.recommend, .popular, .discover, .live])

        let reloaded = TabSettingsStore(defaults: defaults)
        XCTAssertEqual(reloaded.enabledTabs, [.recommend, .popular, .discover, .live])
        XCTAssertTrue(reloaded.showLive)
        XCTAssertFalse(reloaded.showDynamic)
    }

    func testThemeDefaultsAndPersist() {
        let defaults = makeDefaults()
        let store = ThemeStore(defaults: defaults)
        XCTAssertEqual(store.skin, .pink)
        XCTAssertEqual(store.appearance, .system)

        store.skin = .blue
        store.appearance = .dark

        let reloaded = ThemeStore(defaults: defaults)
        XCTAssertEqual(reloaded.skin, .blue)
        XCTAssertEqual(reloaded.appearance, .dark)
        XCTAssertEqual(reloaded.accent, AccentSkin.blue.color)
        XCTAssertEqual(AppearanceMode.dark.colorScheme, .dark)
        XCTAssertEqual(AppearanceMode.light.colorScheme, .light)
        XCTAssertNil(AppearanceMode.system.colorScheme)
    }

    func testFavoriteResourceDecoding() throws {
        let json = """
        {"medias": [
           {"id": 100, "type": 2, "bvid": "BV1fav", "title": "收藏视频", "cover": "//i0.hdslb.com/a.jpg", "duration": 125,
            "upper": {"mid": 7, "name": "UP"}, "cnt_info": {"play": 1234, "danmaku": 56}},
           {"id": 101, "type": 1, "bvid": "", "title": "非视频条目"}
         ], "has_more": true}
        """
        let payload = try JSONDecoder().decode(FavoriteResourcePayload.self, from: Data(json.utf8))
        let page = payload.page
        XCTAssertTrue(page.hasMore)
        XCTAssertEqual(page.items.count, 1)
        let video = page.items[0]
        XCTAssertEqual(video.bvid, "BV1fav")
        XCTAssertEqual(video.aid, 100)
        XCTAssertEqual(video.title, "收藏视频")
        XCTAssertEqual(video.coverURL?.absoluteString, "https://i0.hdslb.com/a.jpg")
        XCTAssertEqual(video.durationSeconds, 125)
        XCTAssertEqual(video.ownerName, "UP")
        XCTAssertEqual(video.ownerMid, 7)
        XCTAssertEqual(video.viewCount, 1234)
        XCTAssertEqual(video.danmakuCount, 56)
        XCTAssertEqual(video.durationText, "2:05")
    }
}
