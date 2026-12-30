import XCTest
@testable import BiliAria

private actor LoaderProbe {
    private(set) var calls: [Int] = []
    func record(_ segment: Int) { calls.append(segment) }
}

@MainActor
final class DanmakuLayoutTests: XCTestCase {
    private func ephemeralDefaults() -> UserDefaults {
        let suite = "BiliAriaTests.danmaku.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suite)!
        defaults.removePersistentDomain(forName: suite)
        return defaults
    }

    private func makeModel(duration: Double = 720, defaults: UserDefaults? = nil) -> DanmakuModel {
        DanmakuModel(
            client: BiliClient(),
            cid: 1,
            aid: 2,
            totalDuration: duration,
            loader: { _ -> [DanmakuRaw]? in [] },
            settingsDefaults: defaults ?? ephemeralDefaults()
        )
    }

    private func waitUntil(timeout: TimeInterval = 2.0, _ condition: @MainActor () -> Bool) async throws {
        let deadline = Date().addingTimeInterval(timeout)
        while !condition() {
            if Date() > deadline {
                XCTFail("等待条件超时")
                return
            }
            try await Task.sleep(for: .milliseconds(20))
        }
    }

    func testFixedDanmakuLayoutsTopAndBottom() {
        let model = makeModel()
        model.ingest([
            DanmakuRaw(progress: 1, mode: 5, fontSize: 25, color: 0xFFFFFF, content: "顶部弹幕"),
            DanmakuRaw(progress: 1, mode: 4, fontSize: 25, color: 0xFF0000, content: "底部弹幕"),
            DanmakuRaw(progress: 1, mode: 1, fontSize: 25, color: 0xFFFFFF, content: "滚动弹幕测试文本"),
            DanmakuRaw(progress: 1, mode: 7, fontSize: 25, color: 0, content: "高级弹幕应跳过")
        ])
        XCTAssertEqual(model.items.count, 3)

        let top = model.items.first { $0.content == "顶部弹幕" }
        let bottom = model.items.first { $0.content == "底部弹幕" }
        let scroll = model.items.first { $0.content == "滚动弹幕测试文本" }
        XCTAssertEqual(top?.kind, .top)
        XCTAssertEqual(top?.lane, 0)
        XCTAssertEqual(top?.duration ?? 0, DanmakuModel.fixedDuration, accuracy: 0.001)
        XCTAssertEqual(bottom?.kind, .bottom)
        XCTAssertEqual(bottom?.lane, 0)
        XCTAssertEqual(scroll?.kind, .scroll)
        XCTAssertEqual(scroll?.lane, 0)
        XCTAssertGreaterThan(scroll?.duration ?? 0, DanmakuModel.fixedDuration)

        XCTAssertEqual(
            Set(model.activeItems(at: 2).map(\.content)),
            ["顶部弹幕", "底部弹幕", "滚动弹幕测试文本"]
        )
        // 固定弹幕 4 秒后消失，滚动弹幕仍在
        XCTAssertEqual(model.activeItems(at: 5.2).map(\.content), ["滚动弹幕测试文本"])
        XCTAssertTrue(model.activeItems(at: 8).isEmpty)
    }

    func testSpeedAndFontScaleAffectLayout() {
        let model = makeModel()
        model.ingest([
            DanmakuRaw(progress: 5, mode: 1, fontSize: 25, color: 0, content: "速度测试弹幕啊")
        ])
        let base = model.items[0]
        model.speedScale = 2.0
        let fast = model.items[0]
        XCTAssertEqual(fast.duration, base.duration / 2, accuracy: 0.001)
        XCTAssertEqual(fast.textWidth, base.textWidth, accuracy: 0.001)

        model.fontScale = 1.5
        let big = model.items[0]
        XCTAssertEqual(big.textWidth, base.textWidth * 1.5, accuracy: 0.01)
        XCTAssertEqual(big.duration, (DanmakuModel.nominalWidth + big.textWidth) / (DanmakuModel.speed * 2), accuracy: 0.001)
        XCTAssertEqual(model.laneHeight, DanmakuModel.baseLaneHeight * 1.5, accuracy: 0.001)
        XCTAssertEqual(model.scaledFontSize, DanmakuModel.baseFontSize * 1.5, accuracy: 0.001)
    }

    func testSettingsPersistAndReset() {
        let defaults = ephemeralDefaults()
        let model = makeModel(defaults: defaults)
        model.opacity = 0.5
        model.fontScale = 1.2
        model.speedScale = 1.5
        model.area = .quarter

        let reloaded = makeModel(defaults: defaults)
        XCTAssertEqual(reloaded.opacity, 0.5, accuracy: 0.001)
        XCTAssertEqual(reloaded.fontScale, 1.2, accuracy: 0.001)
        XCTAssertEqual(reloaded.speedScale, 1.5, accuracy: 0.001)
        XCTAssertEqual(reloaded.area, .quarter)

        reloaded.resetSettings()
        XCTAssertEqual(reloaded.opacity, 1.0, accuracy: 0.001)
        XCTAssertEqual(reloaded.fontScale, 1.0, accuracy: 0.001)
        XCTAssertEqual(reloaded.speedScale, 1.0, accuracy: 0.001)
        XCTAssertEqual(reloaded.area, .full)
    }

    func testAreaLimitsVisibleLanes() {
        let model = makeModel()
        // 横屏全屏画布高度，laneHeight 默认 24
        let tall: Double = 400
        model.area = .oneLine
        XCTAssertEqual(model.visibleScrollLaneLimit(canvasHeight: tall), 1)
        model.area = .twoLines
        XCTAssertEqual(model.visibleScrollLaneLimit(canvasHeight: tall), 2)
        model.area = .quarter
        XCTAssertEqual(model.visibleScrollLaneLimit(canvasHeight: tall), 3)
        model.area = .half
        XCTAssertEqual(model.visibleScrollLaneLimit(canvasHeight: tall), 8)
        model.area = .full
        XCTAssertEqual(model.visibleScrollLaneLimit(canvasHeight: tall), 16)

        // 竖屏 16:9 画布（宽 390 → 高 219.375）
        let portrait = 390.0 * 9.0 / 16.0
        model.area = .quarter
        XCTAssertEqual(model.visibleScrollLaneLimit(canvasHeight: portrait), 2)
        model.area = .half
        XCTAssertEqual(model.visibleScrollLaneLimit(canvasHeight: portrait), 4)

        // 字号放大后每行更高，行数相应减少，但至少保留 1 行
        model.fontScale = 1.5
        model.area = .oneLine
        XCTAssertEqual(model.visibleScrollLaneLimit(canvasHeight: tall), 1)
        model.area = .half
        XCTAssertEqual(model.visibleScrollLaneLimit(canvasHeight: tall), 5)
    }

    func testLegacyStoredSettingsWithoutAreaFallBackToFull() throws {
        let defaults = ephemeralDefaults()
        let legacy = #"{"opacity":0.8,"fontScale":1.0,"speedScale":1.0}"#
        defaults.set(Data(legacy.utf8), forKey: "biliaria.danmaku.settings.v1")
        let model = makeModel(defaults: defaults)
        XCTAssertEqual(model.opacity, 0.8, accuracy: 0.001)
        XCTAssertEqual(model.area, .full)
    }

    func testLazySegmentLoadingAndPrefetch() async throws {
        let probe = LoaderProbe()
        let model = DanmakuModel(
            client: BiliClient(),
            cid: 1,
            aid: 2,
            totalDuration: 1000,
            loader: { segment in
                await probe.record(segment)
                return [DanmakuRaw(
                    progress: Double(segment - 1) * 360 + 5,
                    mode: 1,
                    fontSize: 25,
                    color: 0,
                    content: "seg\(segment)"
                )]
            },
            settingsDefaults: ephemeralDefaults()
        )

        model.start()
        try await waitUntil { model.loadedSegments.contains(1) && model.loadedSegments.contains(2) }
        XCTAssertEqual(Set(model.items.map(\.content)), ["seg1", "seg2"])
        XCTAssertEqual(model.activeItems(at: 6).map(\.content), ["seg1"])
        XCTAssertEqual(model.activeItems(at: 366).map(\.content), ["seg2"])

        // 播放推进到第 2 段（400s）时按需加载第 3 段
        model.advance(to: 400)
        try await waitUntil { model.loadedSegments.contains(3) }
        XCTAssertEqual(Set(model.items.map(\.content)), ["seg1", "seg2", "seg3"])

        // 同一分段不重复请求
        model.advance(to: 410)
        try await Task.sleep(for: .milliseconds(60))
        let calls = await probe.calls
        XCTAssertEqual(calls.count, 3)
        XCTAssertEqual(Set(calls), [1, 2, 3])
    }
}
