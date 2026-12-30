import XCTest
@testable import BiliAria

@MainActor
final class DanmakuCanvasTests: XCTestCase {
    private func makeItem(id: String = "0-1000", content: String = "测试弹幕") -> DanmakuDisplayItem {
        DanmakuDisplayItem(
            id: id,
            content: content,
            color: 16_711_680,
            kind: .scroll,
            startTime: 1.0,
            duration: 5.0,
            lane: 0,
            textWidth: 60
        )
    }

    func testRendererCachesBitmapByAppearance() {
        let renderer = DanmakuTextRenderer()
        let item = makeItem()
        renderer.setDisplayScale(2)
        renderer.prepare(items: [item], fontScale: 1.0, opacity: 1.0)
        let first = renderer.lookup(item: item, fontScale: 1.0, opacity: 1.0)
        XCTAssertNotNil(first)
        let second = renderer.lookup(item: item, fontScale: 1.0, opacity: 1.0)
        XCTAssertNotNil(second)
        if let first, let second {
            XCTAssertTrue(first.image === second.image, "相同外观应复用缓存的位图")
            XCTAssertGreaterThan(first.image.size.width, 60)
            XCTAssertGreaterThan(first.image.size.height, 14)
            XCTAssertEqual(first.padding, 4)
        }

        // 不透明度变化后需要重新预渲染
        XCTAssertNil(renderer.lookup(item: item, fontScale: 1.0, opacity: 0.5))
        renderer.prepare(items: [item], fontScale: 1.0, opacity: 0.5)
        let dimmed = renderer.lookup(item: item, fontScale: 1.0, opacity: 0.5)
        XCTAssertNotNil(dimmed)
        if let first, let dimmed {
            XCTAssertFalse(first.image === dimmed.image)
        }
    }

    func testReadableWidthLeavesCompactUntouched() {
        // 仅验证格式化函数与纯数据行为（布局本身由 UI 测试覆盖）
        XCTAssertEqual(AdaptiveMetrics.gridCardMinWidth, 300)
        XCTAssertGreaterThan(AdaptiveMetrics.wideMaxWidth, AdaptiveMetrics.readableMaxWidth)
    }
}
