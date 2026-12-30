import Compression
import XCTest
@testable import BiliAria

final class LiveTests: XCTestCase {
    func testLiveRoomListDecoding() throws {
        let json = """
        {"recommend_room_list": [
            {"roomid": 12345, "uid": 678, "title": "深夜唱歌", "uname": "主播A",
             "face": "//i0.hdslb.com/face.jpg", "cover": "http://i0.hdslb.com/cover.jpg",
             "keyframe": "https://i0.hdslb.com/key.jpg", "online": 32100,
             "area_v2_name": "虚拟主播", "area_v2_parent_name": "虚拟主播", "is_ad": 0},
            {"roomid": 54321, "uid": 1, "title": "广告位", "uname": "AD", "online": 0, "is_ad": true}
        ]}
        """
        let payload = try JSONDecoder().decode(LiveRoomListPayload.self, from: Data(json.utf8))
        let rooms = payload.recommendRoomList ?? []
        XCTAssertEqual(rooms.count, 2)

        let room = rooms[0]
        XCTAssertEqual(room.id, 12345)
        XCTAssertEqual(room.uid, 678)
        XCTAssertEqual(room.title, "深夜唱歌")
        XCTAssertEqual(room.uname, "主播A")
        XCTAssertEqual(room.faceURL?.absoluteString, "https://i0.hdslb.com/face.jpg")
        XCTAssertEqual(room.coverURL?.absoluteString, "https://i0.hdslb.com/cover.jpg")
        XCTAssertEqual(room.keyframeURL?.absoluteString, "https://i0.hdslb.com/key.jpg")
        XCTAssertEqual(room.online, 32100)
        XCTAssertEqual(room.areaName, "虚拟主播")
        XCTAssertEqual(room.parentAreaName, "虚拟主播")
        XCTAssertFalse(room.isAd)

        XCTAssertTrue(rooms[1].isAd)
    }

    func testLivePlayPayloadHLSURLs() throws {
        let json = """
        {"playurl_info": {"playurl": {"stream": [
            {"protocol_name": "http_stream", "format": [
                {"format_name": "flv", "codec": [
                    {"base_url": "/live-bvc/1/live_1_2.flv", "url_info": [{"host": "http://flv.example.com", "extra": "?k=1"}]}
                ]}
            ]},
            {"protocol_name": "http_hls", "format": [
                {"format_name": "ts", "codec": [
                    {"base_url": "/live-bvc/1/live_1_2.m3u8", "url_info": [
                        {"host": "https://a.example.com", "extra": "?k=1&t=2"},
                        {"host": "http://b.example.com", "extra": "?k=1&t=2"},
                        {"host": "https://a.example.com", "extra": "?k=1&t=2"}
                    ]},
                    {"base_url": "/live-bvc/1/live_1_2_second.m3u8", "url_info": [
                        {"host": "https://c.example.com", "extra": ""}
                    ]}
                ]}
            ]}
        ]}}}
        """
        let payload = try JSONDecoder().decode(LivePlayPayload.self, from: Data(json.utf8))
        let urls = payload.hlsURLs.map(\.absoluteString)
        XCTAssertEqual(urls, [
            "https://a.example.com/live-bvc/1/live_1_2.m3u8?k=1&t=2",
            "https://b.example.com/live-bvc/1/live_1_2.m3u8?k=1&t=2",
            "https://c.example.com/live-bvc/1/live_1_2_second.m3u8",
        ])
    }

    func testLivePlayPayloadWithoutPlayURL() throws {
        let payload = try JSONDecoder().decode(LivePlayPayload.self, from: Data("{}".utf8))
        XCTAssertTrue(payload.hlsURLs.isEmpty)
        let info = payload.playInfo
        XCTAssertTrue(info.urls.isEmpty)
        XCTAssertTrue(info.qualities.isEmpty)
    }

    func testLivePlayInfoQualitiesAndCurrentQN() throws {
        let json = """
        {"playurl_info": {"playurl": {
            "g_qn_desc": [
                {"qn": 10000, "desc": "原画"},
                {"qn": 400, "desc": "蓝光"},
                {"qn": 250, "desc": "超清"},
                {"qn": 150, "desc": "高清"}
            ],
            "stream": [
                {"protocol_name": "http_stream", "format": [
                    {"format_name": "flv", "codec": [
                        {"base_url": "/live-bvc/1/live_1.flv", "current_qn": 250, "accept_qn": [10000, 400, 250, 150],
                         "url_info": [{"host": "https://flv.example.com", "extra": "?k=1"}]}
                    ]}
                ]},
                {"protocol_name": "http_hls", "format": [
                    {"format_name": "ts", "codec": [
                        {"base_url": "/live-bvc/1/live_1.m3u8", "current_qn": 250, "accept_qn": [10000, 400, 250],
                         "url_info": [{"host": "https://a.example.com", "extra": "?k=2"}]}
                    ]}
                ]}
            ]
        }}}
        """
        let payload = try JSONDecoder().decode(LivePlayPayload.self, from: Data(json.utf8))
        let info = payload.playInfo
        XCTAssertEqual(info.urls.map(\.absoluteString), ["https://a.example.com/live-bvc/1/live_1.m3u8?k=2"])
        XCTAssertEqual(info.currentQN, 250)
        XCTAssertEqual(info.qualities.map(\.id), [10000, 400, 250])
        XCTAssertEqual(info.qualities.map(\.title), ["原画", "蓝光", "超清"])
    }

    func testLivePlayInfoFallsBackToDefaultNames() throws {
        let json = """
        {"playurl_info": {"playurl": {"stream": [
            {"protocol_name": "http_hls", "format": [
                {"format_name": "ts", "codec": [
                    {"base_url": "/live-bvc/1/live_1.m3u8", "current_qn": 10000, "accept_qn": [10000, 80, 999],
                     "url_info": [{"host": "https://a.example.com", "extra": ""}]}
                ]}
            ]}
        ]}}}
        """
        let payload = try JSONDecoder().decode(LivePlayPayload.self, from: Data(json.utf8))
        let info = payload.playInfo
        XCTAssertEqual(info.qualities.map(\.id), [10000, 999, 80])
        XCTAssertEqual(info.qualities.map(\.title), ["原画", "999P", "流畅"])
        XCTAssertEqual(info.currentQN, 10000)
    }

    func testLivePacketAuthHeader() throws {
        let packet = LivePacket.auth(uid: 1001, roomID: 223344, token: "tok-abc", buvid: "BUVID-XYZ")
        let bytes = [UInt8](packet)
        XCTAssertEqual(bytes.count, 16 + packet.count - 16)
        // 大端头：totalLen = 16 + body, headerLen = 16, protoVer = 1, op = 7, seq = 1
        let total = Int(bytes[0]) << 24 | Int(bytes[1]) << 16 | Int(bytes[2]) << 8 | Int(bytes[3])
        XCTAssertEqual(total, bytes.count)
        XCTAssertEqual(bytes[4], 0)
        XCTAssertEqual(bytes[5], 16)
        XCTAssertEqual(bytes[6], 0)
        XCTAssertEqual(bytes[7], 1)
        XCTAssertEqual(bytes[8], 0)
        XCTAssertEqual(bytes[9], 0)
        XCTAssertEqual(bytes[10], 0)
        XCTAssertEqual(bytes[11], 7)
        XCTAssertEqual(bytes[15], 1)

        let frames = LiveFrameParser.parse(packet)
        XCTAssertEqual(frames.count, 1)
        XCTAssertEqual(frames[0].operation, 7)
        XCTAssertEqual(frames[0].protoVer, 1)
        let json = try XCTUnwrap(JSONSerialization.jsonObject(with: frames[0].body) as? [String: Any])
        XCTAssertEqual(json["uid"] as? Int, 1001)
        XCTAssertEqual(json["roomid"] as? Int, 223344)
        XCTAssertEqual(json["protover"] as? Int, 2)
        XCTAssertEqual(json["buvid"] as? String, "BUVID-XYZ")
        XCTAssertEqual(json["platform"] as? String, "web")
        XCTAssertEqual(json["type"] as? Int, 2)
        XCTAssertEqual(json["key"] as? String, "tok-abc")
    }

    func testLiveFrameParserConsumePartialBuffer() {
        let first = LivePacket.encode(operation: 5, body: Data("{\"cmd\":\"A\"}".utf8))
        let second = LivePacket.encode(operation: 8, body: Data("{}".utf8))
        var buffer = Data()
        buffer.append(first.prefix(8))
        XCTAssertTrue(LiveFrameParser.consume(from: &buffer).isEmpty)
        XCTAssertEqual(buffer.count, 8)

        buffer.append(first.dropFirst(8))
        buffer.append(second)
        let frames = LiveFrameParser.consume(from: &buffer)
        XCTAssertEqual(frames.count, 2)
        XCTAssertEqual(frames[0].operation, 5)
        XCTAssertEqual(String(data: frames[0].body, encoding: .utf8), "{\"cmd\":\"A\"}")
        XCTAssertEqual(frames[1].operation, 8)
        XCTAssertTrue(buffer.isEmpty)
    }

    func testLivePacketHeartbeat() {
        var buffer = Data()
        buffer.append(LivePacket.heartbeat())
        let frames = LiveFrameParser.consume(from: &buffer)
        XCTAssertEqual(frames.count, 1)
        XCTAssertEqual(frames[0].operation, 2)
        XCTAssertTrue(frames[0].body.isEmpty)
    }

    func testLiveInflateZlibWrappedFrame() throws {
        let inner = LivePacket.encode(operation: 5, body: Data("{\"cmd\":\"DANMU_MSG\"}".utf8))
        let payload = [UInt8](inner)
        var compressed = [UInt8](repeating: 0, count: payload.count * 4 + 256)
        let written = payload.withUnsafeBufferPointer { src -> Int in
            compression_encode_buffer(&compressed, compressed.count, src.baseAddress!, payload.count, nil, COMPRESSION_ZLIB)
        }
        XCTAssertGreaterThan(written, 0)
        // 模拟直播帧：0x78 头 + raw deflate + 4 字节 adler 尾
        var wrapped = Data([0x78, 0x9C])
        wrapped.append(contentsOf: compressed.prefix(written))
        wrapped.append(contentsOf: [0, 0, 0, 0])

        let inflated = try XCTUnwrap(LiveFrameParser.inflate(wrapped))
        let frames = LiveFrameParser.parse(inflated)
        XCTAssertEqual(frames.count, 1)
        XCTAssertEqual(frames[0].operation, 5)
        XCTAssertEqual(String(data: frames[0].body, encoding: .utf8), "{\"cmd\":\"DANMU_MSG\"}")
    }

    func testLiveMessageParserDanmaku() throws {
        let json = """
        {"cmd": "DANMU_MSG:4:0:2:2:2:0", "info": [
            [0, 1, 25, 16711680, 1700000000, 0, 0, "", 0, 0, 0, "", 0, 0, 0, ""],
            "666 好听",
            [12345, "小明", 0, 0, 0, 10000, 1, ""]
        ]}
        """
        let messages = LiveMessageParser.messages(fromJSON: Data(json.utf8))
        XCTAssertEqual(messages.count, 1)
        XCTAssertEqual(messages[0].kind, .danmaku)
        XCTAssertEqual(messages[0].user, "小明")
        XCTAssertEqual(messages[0].text, "666 好听")
        XCTAssertEqual(messages[0].color, 0xFF0000)

        let white = """
        {"cmd": "DANMU_MSG", "info": [[0, 1, 25, 16777215], "普通弹幕", [1, "路人", 0]]}
        """
        let plain = LiveMessageParser.messages(fromJSON: Data(white.utf8))
        XCTAssertEqual(plain.count, 1)
        XCTAssertNil(plain[0].color)
        XCTAssertEqual(plain[0].text, "普通弹幕")
    }

    func testLiveMessageParserGiftInteractSuperChat() throws {
        let gift = """
        {"cmd": "SEND_GIFT", "data": {"uname": "小红", "giftName": "辣条", "num": 5}}
        """
        let gifts = LiveMessageParser.messages(fromJSON: Data(gift.utf8))
        XCTAssertEqual(gifts.count, 1)
        XCTAssertEqual(gifts[0].kind, .gift)
        XCTAssertEqual(gifts[0].user, "小红")
        XCTAssertEqual(gifts[0].text, "送出 辣条 ×5")

        let follow = """
        {"cmd": "INTERACT_WORD", "data": {"uname": "阿强", "msg_type": 2}}
        """
        let follows = LiveMessageParser.messages(fromJSON: Data(follow.utf8))
        XCTAssertEqual(follows.count, 1)
        XCTAssertEqual(follows[0].kind, .enter)
        XCTAssertEqual(follows[0].text, "关注了主播")

        let enter = """
        {"cmd": "INTERACT_WORD", "data": {"uname": "路人甲", "msg_type": 1}}
        """
        XCTAssertTrue(LiveMessageParser.messages(fromJSON: Data(enter.utf8)).isEmpty)

        let sc = """
        {"cmd": "SUPER_CHAT_MESSAGE", "data": {"message": "加油！", "user_info": {"uname": "土豪"}}}
        """
        let scs = LiveMessageParser.messages(fromJSON: Data(sc.utf8))
        XCTAssertEqual(scs.count, 1)
        XCTAssertEqual(scs[0].kind, .superChat)
        XCTAssertEqual(scs[0].user, "土豪")
        XCTAssertEqual(scs[0].text, "加油！")
    }
}
