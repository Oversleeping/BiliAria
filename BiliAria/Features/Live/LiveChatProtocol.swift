import Compression
import Foundation

/// 直播弹幕/礼物/进场消息（展示用）。
struct LiveChatMessage: Identifiable, Equatable, Sendable {
    enum Kind: Equatable, Sendable {
        case danmaku
        case gift
        case enter
        case superChat
    }

    let id = UUID()
    let kind: Kind
    let user: String
    let text: String
    let color: UInt32?
}

/// 直播弹幕 WebSocket 二进制帧（16 字节大端头 + body）。
enum LivePacket {
    static let opHeartbeat = 2
    static let opMessage = 5
    static let opAuth = 7

    static func encode(operation: Int, body: Data = Data()) -> Data {
        var data = Data(capacity: 16 + body.count)
        appendUInt32(&data, UInt32(16 + body.count))
        appendUInt16(&data, 16)
        appendUInt16(&data, 1)
        appendUInt32(&data, UInt32(operation))
        appendUInt32(&data, 1)
        data.append(body)
        return data
    }

    static func auth(uid: Int64, roomID: Int64, token: String, buvid: String) -> Data {
        // protover 用 2：服务端会下发 zlib 帧；用 3 则改成 brotli，系统 Compression 无法解码
        let json: [String: Any] = [
            "uid": uid,
            "roomid": roomID,
            "protover": 2,
            "buvid": buvid,
            "platform": "web",
            "type": 2,
            "key": token,
        ]
        let body = (try? JSONSerialization.data(withJSONObject: json)) ?? Data()
        return encode(operation: opAuth, body: body)
    }

    static func heartbeat() -> Data {
        encode(operation: opHeartbeat)
    }

    static func appendUInt32(_ data: inout Data, _ value: UInt32) {
        data.append(UInt8((value >> 24) & 0xFF))
        data.append(UInt8((value >> 16) & 0xFF))
        data.append(UInt8((value >> 8) & 0xFF))
        data.append(UInt8(value & 0xFF))
    }

    static func appendUInt16(_ data: inout Data, _ value: UInt16) {
        data.append(UInt8((value >> 8) & 0xFF))
        data.append(UInt8(value & 0xFF))
    }
}

/// 解析后的一个帧。
struct LiveFrame: Equatable, Sendable {
    let operation: Int
    let protoVer: Int
    let body: Data
}

enum LiveFrameParser {
    /// 从流式缓冲中取出所有完整帧，并从 buffer 删掉已消费的字节。
    static func consume(from buffer: inout Data) -> [LiveFrame] {
        let bytes = [UInt8](buffer)
        var frames: [LiveFrame] = []
        var offset = 0
        while offset + 16 <= bytes.count {
            let total = Int(u32(bytes, offset))
            guard total >= 16 else {
                buffer.removeAll()
                return frames
            }
            guard offset + total <= bytes.count else { break }
            frames.append(frame(in: bytes, offset: offset, total: total))
            offset += total
        }
        if offset > 0 {
            buffer.removeFirst(offset)
        }
        return frames
    }

    /// 解析独立的数据包（如解压后的内嵌帧）。
    static func parse(_ data: Data) -> [LiveFrame] {
        let bytes = [UInt8](data)
        var frames: [LiveFrame] = []
        var offset = 0
        while offset + 16 <= bytes.count {
            let total = Int(u32(bytes, offset))
            guard total >= 16, offset + total <= bytes.count else { break }
            frames.append(frame(in: bytes, offset: offset, total: total))
            offset += total
        }
        return frames
    }

    /// 解压 protoVer=2 的 zlib 帧体（去 zlib 头尾后用 COMPRESSION_ZLIB 解 raw deflate）。
    static func inflate(_ data: Data) -> Data? {
        let raw = [UInt8](data)
        guard raw.count > 6 else { return nil }
        let zlibWrapped = raw[0] == 0x78
        let payload = zlibWrapped ? Array(raw[2..<(raw.count - 4)]) : raw
        var capacity = max(payload.count * 8, 256 * 1024)
        for _ in 0..<3 {
            var out = [UInt8](repeating: 0, count: capacity)
            let written = payload.withUnsafeBufferPointer { src -> Int in
                guard let base = src.baseAddress else { return 0 }
                return compression_decode_buffer(&out, capacity, base, payload.count, nil, COMPRESSION_ZLIB)
            }
            guard written > 0 else { return nil }
            if written < capacity {
                return Data(out.prefix(written))
            }
            capacity *= 4
        }
        return nil
    }

    private static func frame(in bytes: [UInt8], offset: Int, total: Int) -> LiveFrame {
        let headerLen = Int(u16(bytes, offset + 4))
        let protoVer = Int(u16(bytes, offset + 6))
        let operation = Int(u32(bytes, offset + 8))
        let bodyStart = offset + max(headerLen, 16)
        let body = Data(bytes[bodyStart..<(offset + total)])
        return LiveFrame(operation: operation, protoVer: protoVer, body: body)
    }

    private static func u16(_ bytes: [UInt8], _ offset: Int) -> UInt16 {
        (UInt16(bytes[offset]) << 8) | UInt16(bytes[offset + 1])
    }

    private static func u32(_ bytes: [UInt8], _ offset: Int) -> UInt32 {
        (UInt32(bytes[offset]) << 24)
            | (UInt32(bytes[offset + 1]) << 16)
            | (UInt32(bytes[offset + 2]) << 8)
            | UInt32(bytes[offset + 3])
    }
}

/// 把直播房间的 JSON 指令（DANMU_MSG / SEND_GIFT / INTERACT_WORD / SUPER_CHAT_MESSAGE）转成展示消息。
enum LiveMessageParser {
    static func messages(fromJSON body: Data) -> [LiveChatMessage] {
        guard let obj = try? JSONSerialization.jsonObject(with: body) as? [String: Any] else {
            return []
        }
        return messages(from: obj)
    }

    static func messages(from obj: [String: Any]) -> [LiveChatMessage] {
        let cmd = obj["cmd"] as? String ?? ""

        if cmd.hasPrefix("DANMU_MSG") {
            guard let info = obj["info"] as? [Any], info.count > 2,
                  let text = info[1] as? String, !text.isEmpty,
                  let userArr = info[2] as? [Any], userArr.count > 1,
                  let uname = userArr[1] as? String else { return [] }
            var color: UInt32?
            if let meta = info[0] as? [Any], meta.count > 3, let raw = meta[3] as? Int, raw != 0xFFFFFF {
                color = UInt32(truncatingIfNeeded: raw)
            }
            return [LiveChatMessage(kind: .danmaku, user: uname, text: text, color: color)]
        }

        if cmd == "SEND_GIFT", let data = obj["data"] as? [String: Any] {
            let uname = data["uname"] as? String ?? ""
            let gift = data["giftName"] as? String ?? "礼物"
            let num = data["num"] as? Int ?? 1
            return [LiveChatMessage(kind: .gift, user: uname, text: "送出 \(gift) ×\(num)", color: nil)]
        }

        if cmd.hasPrefix("INTERACT_WORD"), let data = obj["data"] as? [String: Any] {
            let uname = data["uname"] as? String ?? ""
            guard !uname.isEmpty else { return [] }
            // 普通进房（msg_type=1）量大且噪音高，只保留关注/分享
            let msgType = data["msg_type"] as? Int ?? 1
            let action: String
            switch msgType {
            case 2: action = "关注了主播"
            case 3: action = "分享了直播间"
            default: return []
            }
            return [LiveChatMessage(kind: .enter, user: uname, text: action, color: nil)]
        }

        if cmd == "SUPER_CHAT_MESSAGE", let data = obj["data"] as? [String: Any] {
            let uname = (data["user_info"] as? [String: Any])?["uname"] as? String ?? ""
            let text = data["message"] as? String ?? ""
            guard !text.isEmpty else { return [] }
            return [LiveChatMessage(kind: .superChat, user: uname, text: text, color: nil)]
        }

        return []
    }
}
