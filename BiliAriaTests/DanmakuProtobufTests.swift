import XCTest
@testable import BiliAria

final class DanmakuProtobufTests: XCTestCase {
    func testParseSingleScrollingDanmaku() throws {
        let elem = makeElem(progressMs: 5000, mode: 1, fontSize: 25, color: 0xFFFFFF, content: "前方高能")
        let items = try DanmakuProtobuf.parse(wrapElems([elem]))
        XCTAssertEqual(items.count, 1)
        XCTAssertEqual(items[0].progress, 5.0, accuracy: 0.0001)
        XCTAssertEqual(items[0].mode, 1)
        XCTAssertEqual(items[0].fontSize, 25)
        XCTAssertEqual(items[0].color, 0xFFFFFF)
        XCTAssertEqual(items[0].content, "前方高能")
    }

    func testParseMultipleAndSkipsUnknownFields() throws {
        let elem1 = makeElem(progressMs: 1200, mode: 1, fontSize: 18, color: 0xFF0000, content: "2333", extraFields: true)
        let elem2 = makeElem(progressMs: 9800, mode: 5, fontSize: 25, color: 0, content: "顶部弹幕")
        let items = try DanmakuProtobuf.parse(wrapElems([elem1, elem2]))
        XCTAssertEqual(items.map(\.content), ["2333", "顶部弹幕"])
        XCTAssertEqual(items[0].color, 0xFF0000)
        XCTAssertEqual(items[1].mode, 5)
        XCTAssertEqual(items[1].color, 0)
    }

    func testParseTruncatedDataThrows() {
        // 声称 field 1 长 16 字节，但数据不足
        XCTAssertThrowsError(try DanmakuProtobuf.parse(Data([0x0A, 0x10, 0x08])))
    }

    // MARK: - 构造测试用 protobuf

    private func appendVarint(_ value: UInt64, to data: inout Data) {
        var remaining = value
        while true {
            var byte = UInt8(remaining & 0x7F)
            remaining >>= 7
            if remaining != 0 { byte |= 0x80 }
            data.append(byte)
            if remaining == 0 { break }
        }
    }

    private func makeElem(
        progressMs: UInt64,
        mode: UInt64,
        fontSize: UInt64,
        color: UInt64,
        content: String,
        extraFields: Bool = false
    ) -> Data {
        var body = Data()
        body.append(0x08) // field 1: id（应被跳过）
        appendVarint(123456789, to: &body)
        body.append(0x10) // field 2: progress
        appendVarint(progressMs, to: &body)
        body.append(0x18) // field 3: mode
        appendVarint(mode, to: &body)
        body.append(0x20) // field 4: fontsize
        appendVarint(fontSize, to: &body)
        body.append(0x28) // field 5: color
        appendVarint(color, to: &body)
        let hash = Data("abc123".utf8)
        body.append(0x32) // field 6: midHash
        appendVarint(UInt64(hash.count), to: &body)
        body.append(hash)
        let contentData = Data(content.utf8)
        body.append(0x3A) // field 7: content
        appendVarint(UInt64(contentData.count), to: &body)
        body.append(contentData)
        if extraFields {
            body.append(0x40) // field 8: ctime
            appendVarint(1_798_023_441, to: &body)
            let idStr = Data("123456789".utf8)
            body.append(0x62) // field 12: idStr
            appendVarint(UInt64(idStr.count), to: &body)
            body.append(idStr)
            body.append(0x68) // field 13: attr
            appendVarint(0, to: &body)
        }
        return body
    }

    private func wrapElems(_ elems: [Data]) -> Data {
        var data = Data()
        for elem in elems {
            data.append(0x0A) // field 1, wire type 2
            appendVarint(UInt64(elem.count), to: &data)
            data.append(elem)
        }
        return data
    }
}
