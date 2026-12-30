import XCTest
@testable import BiliAria

final class WBISignTests: XCTestCase {
    // 2026-12-27 实测 nav 接口返回的 img_key / sub_key 对应的 mixin key。
    private let observedMixinKey = "ea1db124af3c7062474693fa704f4ff8"

    func testMixinKeyFromObservedNavKeys() {
        let mixin = WBISign.mixinKey(
            imgKey: "7cd084941338484aae1ad9425b84077c",
            subKey: "4932caff0ff746eab6f01bf08b70ac45"
        )
        XCTAssertEqual(mixin, observedMixinKey)
    }

    func testKeyFromWbiURL() {
        XCTAssertEqual(
            WBISign.key(fromWbiURL: "https://i0.hdslb.com/bfs/wbi/7cd084941338484aae1ad9425b84077c.png"),
            "7cd084941338484aae1ad9425b84077c"
        )
    }

    func testSignSortsAddsWtsAndHashes() {
        let fixed = Date(timeIntervalSince1970: 1_700_000_000)
        let signed = WBISign.sign(["foo": "114", "bar": "514", "zab": "1919810"], mixinKey: observedMixinKey, now: fixed)
        XCTAssertEqual(signed["wts"], "1700000000")
        XCTAssertEqual(signed["w_rid"], "8ae2d96aa0a4f8c5afa194a6ecca1bf9")
    }

    func testSignStripsReservedCharactersAndPercentEncodes() {
        let fixed = Date(timeIntervalSince1970: 1_700_000_000)
        let signed = WBISign.sign(["q": "hello world!"], mixinKey: observedMixinKey, now: fixed)
        XCTAssertEqual(signed["q"], "hello world")
        XCTAssertEqual(signed["w_rid"], "6ee2504f6073a96426d3f660e0bfcdbe")
    }
}
