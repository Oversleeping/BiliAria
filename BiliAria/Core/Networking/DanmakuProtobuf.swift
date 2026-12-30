import Foundation

enum ProtoError: Error {
    case truncated
    case invalidVarint
    case invalidWireType
}

/// 极简 protobuf 读取器（只支持 varint / 定长跳过 / length-delimited）。
struct ProtoReader {
    private let bytes: [UInt8]
    private var index = 0

    init(data: Data) {
        bytes = [UInt8](data)
    }

    var isAtEnd: Bool { index >= bytes.count }

    mutating func nextField() throws -> (field: Int, wire: Int)? {
        if isAtEnd { return nil }
        let key = try readVarint()
        return (Int(key >> 3), Int(key & 0x7))
    }

    mutating func readVarint() throws -> UInt64 {
        var result: UInt64 = 0
        var shift: UInt64 = 0
        while true {
            guard index < bytes.count else { throw ProtoError.truncated }
            let byte = bytes[index]
            index += 1
            result |= UInt64(byte & 0x7F) << shift
            if byte & 0x80 == 0 { return result }
            shift += 7
            if shift >= 64 { throw ProtoError.invalidVarint }
        }
    }

    mutating func skip(wire: Int) throws {
        switch wire {
        case 0:
            _ = try readVarint()
        case 1:
            guard index + 8 <= bytes.count else { throw ProtoError.truncated }
            index += 8
        case 2:
            _ = try readLengthDelimited()
        case 5:
            guard index + 4 <= bytes.count else { throw ProtoError.truncated }
            index += 4
        default:
            throw ProtoError.invalidWireType
        }
    }

    mutating func readLengthDelimited() throws -> Data {
        let length = try readVarint()
        guard length <= UInt64(bytes.count - index) else { throw ProtoError.truncated }
        let count = Int(length)
        let slice = Data(bytes[index..<(index + count)])
        index += count
        return slice
    }
}

/// 解析弹幕分段响应（DmSegMobileReply）：
/// 顶层 field 1 = elems（repeated DanmakuElem）；elem 内取 progress(2, ms) / mode(3) / fontsize(4) / color(5) / content(7)。
enum DanmakuProtobuf {
    static func parse(_ data: Data) throws -> [DanmakuRaw] {
        var reader = ProtoReader(data: data)
        var items: [DanmakuRaw] = []
        while let (field, wire) = try reader.nextField() {
            if field == 1, wire == 2 {
                let messageData = try reader.readLengthDelimited()
                if let item = parseElem(messageData) {
                    items.append(item)
                }
            } else {
                try reader.skip(wire: wire)
            }
        }
        return items
    }

    private static func parseElem(_ data: Data) -> DanmakuRaw? {
        var reader = ProtoReader(data: data)
        var progressMs: Int64 = 0
        var mode = 1
        var fontSize = 25
        var color: UInt32 = 0xFFFFFF
        var content = ""
        do {
            while let (field, wire) = try reader.nextField() {
                switch (field, wire) {
                case (2, 0):
                    progressMs = Int64(try reader.readVarint())
                case (3, 0):
                    mode = Int(try reader.readVarint())
                case (4, 0):
                    fontSize = Int(try reader.readVarint())
                case (5, 0):
                    color = UInt32(truncatingIfNeeded: try reader.readVarint())
                case (7, 2):
                    let bytes = try reader.readLengthDelimited()
                    content = String(decoding: bytes, as: UTF8.self)
                default:
                    try reader.skip(wire: wire)
                }
            }
        } catch {
            return nil
        }
        guard !content.isEmpty else { return nil }
        return DanmakuRaw(
            progress: Double(progressMs) / 1000.0,
            mode: mode,
            fontSize: fontSize,
            color: color,
            content: content
        )
    }
}
