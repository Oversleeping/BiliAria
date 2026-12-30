import XCTest
@testable import BiliAria

final class PlayerAdjustTests: XCTestCase {
    private func dragUpLeft(brightness: Double = 0.4, volume: Double = 0.4, dy: CGFloat = -65) -> SwipeAdjustTracker {
        var tracker = SwipeAdjustTracker()
        let width: CGFloat = 400
        let height: CGFloat = 200
        // 上半段位移触发方向判定，之后同一手势继续累加
        tracker.update(
            translation: CGSize(width: 0, height: dy / 2),
            startX: width * 0.25,
            width: width,
            height: height,
            brightness: brightness,
            volume: volume
        )
        tracker.update(
            translation: CGSize(width: 0, height: dy),
            startX: width * 0.25,
            width: width,
            height: height,
            brightness: brightness,
            volume: volume
        )
        return tracker
    }

    func testLeftHalfVerticalUpRaisesBrightness() {
        var tracker = dragUpLeft()
        XCTAssertEqual(tracker.kind, .brightness)
        XCTAssertEqual(tracker.preview ?? -1, 0.9, accuracy: 0.001)
        let result = tracker.finish()
        XCTAssertEqual(result?.kind, .brightness)
        XCTAssertEqual(result?.value ?? -1, 0.9, accuracy: 0.001)
        XCTAssertFalse(tracker.isActive)
    }

    func testRightHalfVerticalDownLowersVolume() {
        var tracker = SwipeAdjustTracker()
        tracker.update(
            translation: CGSize(width: 2, height: 60),
            startX: 300,
            width: 400,
            height: 200,
            brightness: 0.5,
            volume: 0.8
        )
        tracker.update(
            translation: CGSize(width: 2, height: 120),
            startX: 300,
            width: 400,
            height: 200,
            brightness: 0.5,
            volume: 0.8
        )
        XCTAssertEqual(tracker.kind, .volume)
        // 120 / (200 * 0.65) ≈ 0.923，向下拖到底并被钳制在 0
        XCTAssertEqual(tracker.finish()?.value ?? -1, 0, accuracy: 0.001)
    }

    func testClampsToUnitRange() {
        var up = dragUpLeft(brightness: 0.95, dy: -120)
        XCTAssertEqual(up.finish()?.value ?? -1, 1.0, accuracy: 0.001)
        var down = dragUpLeft(brightness: 0.05, dy: 120)
        XCTAssertEqual(down.finish()?.value ?? -1, 0.0, accuracy: 0.001)
    }

    func testHorizontalDragIsRejected() {
        var tracker = SwipeAdjustTracker()
        tracker.update(
            translation: CGSize(width: 60, height: 8),
            startX: 40,
            width: 400,
            height: 200,
            brightness: 0.5,
            volume: 0.5
        )
        XCTAssertNil(tracker.kind)
        XCTAssertNil(tracker.preview)
        XCTAssertNil(tracker.finish())
    }
}
