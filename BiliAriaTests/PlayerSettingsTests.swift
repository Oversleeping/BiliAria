import XCTest
@testable import BiliAria

@MainActor
final class PlayerSettingsTests: XCTestCase {
    func testDefaultsPersistenceAndReset() throws {
        let suite = "PlayerSettingsTests.\(UUID().uuidString)"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }

        let store = PlayerSettingsStore(defaults: defaults)
        XCTAssertTrue(store.showSubtitles)
        XCTAssertNil(store.subtitleTrackLanguage)
        XCTAssertEqual(store.subtitleSize, .standard)
        XCTAssertTrue(store.autoPlay)
        XCTAssertTrue(store.resumePlayback)
        XCTAssertEqual(store.defaultQuality, 80)
        XCTAssertEqual(store.defaultRate, 1.0, accuracy: 0.001)

        store.showSubtitles = false
        store.subtitleTrackLanguage = "en-US"
        store.subtitleSize = .large
        store.autoPlay = false
        store.resumePlayback = false
        store.defaultQuality = 64
        store.defaultRate = 1.5

        let reloaded = PlayerSettingsStore(defaults: defaults)
        XCTAssertFalse(reloaded.showSubtitles)
        XCTAssertEqual(reloaded.subtitleTrackLanguage, "en-US")
        XCTAssertEqual(reloaded.subtitleSize, .large)
        XCTAssertFalse(reloaded.autoPlay)
        XCTAssertFalse(reloaded.resumePlayback)
        XCTAssertEqual(reloaded.defaultQuality, 64)
        XCTAssertEqual(reloaded.defaultRate, 1.5, accuracy: 0.001)

        reloaded.reset()
        XCTAssertTrue(reloaded.showSubtitles)
        XCTAssertNil(reloaded.subtitleTrackLanguage)
        XCTAssertEqual(reloaded.subtitleSize, .standard)
        XCTAssertTrue(reloaded.autoPlay)
        XCTAssertTrue(reloaded.resumePlayback)
        XCTAssertEqual(reloaded.defaultQuality, 80)
        XCTAssertEqual(reloaded.defaultRate, 1.0, accuracy: 0.001)

        let afterReset = PlayerSettingsStore(defaults: defaults)
        XCTAssertEqual(afterReset.defaultQuality, 80)
        XCTAssertNil(afterReset.subtitleTrackLanguage)
    }

    func testInvalidStoredValuesFallBack() throws {
        let suite = "PlayerSettingsTests.\(UUID().uuidString)"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        defaults.set(999, forKey: "player.defaultQuality")
        defaults.set(9.9, forKey: "player.defaultRate")
        defaults.set("huge", forKey: "player.subtitleSize")
        let store = PlayerSettingsStore(defaults: defaults)
        XCTAssertEqual(store.defaultQuality, 80)
        XCTAssertEqual(store.defaultRate, 1.0, accuracy: 0.001)
        XCTAssertEqual(store.subtitleSize, .standard)
    }

    func testSubtitleSizesAndQualityOptions() {
        XCTAssertLessThan(SubtitleSize.small.scale, SubtitleSize.standard.scale)
        XCTAssertLessThan(SubtitleSize.standard.scale, SubtitleSize.large.scale)
        XCTAssertLessThan(SubtitleSize.large.scale, SubtitleSize.extraLarge.scale)
        XCTAssertEqual(DefaultQualityOption.allCases.map(\.rawValue), [80, 64, 32, 16])
        XCTAssertEqual(DefaultQualityOption.allCases.map(\.title), ["1080P", "720P", "480P", "360P"])
    }
}
