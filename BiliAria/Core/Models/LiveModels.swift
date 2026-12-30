import Foundation

/// 直播列表里的一个直播间（`webMain/getMoreRecList`）。
struct LiveRoom: Identifiable, Hashable, Sendable, Decodable {
    let roomID: Int64
    let uid: Int64
    let title: String
    let uname: String
    let faceURL: URL?
    let coverURL: URL?
    let keyframeURL: URL?
    let areaName: String
    let parentAreaName: String
    let online: Int64
    let isAd: Bool

    var id: Int64 { roomID }

    init(
        roomID: Int64,
        uid: Int64 = 0,
        title: String,
        uname: String = "",
        faceURL: URL? = nil,
        coverURL: URL? = nil,
        keyframeURL: URL? = nil,
        areaName: String = "",
        parentAreaName: String = "",
        online: Int64 = 0,
        isAd: Bool = false
    ) {
        self.roomID = roomID
        self.uid = uid
        self.title = title
        self.uname = uname
        self.faceURL = faceURL
        self.coverURL = coverURL
        self.keyframeURL = keyframeURL
        self.areaName = areaName
        self.parentAreaName = parentAreaName
        self.online = online
        self.isAd = isAd
    }

    private enum CodingKeys: String, CodingKey {
        case roomID = "roomid"
        case uid, title, uname, face, cover, online, keyframe
        case areaName = "area_v2_name"
        case parentAreaName = "area_v2_parent_name"
        case isAd = "is_ad"
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        roomID = container.flexInt64(.roomID) ?? 0
        uid = container.flexInt64(.uid) ?? 0
        title = container.flexString(.title) ?? ""
        uname = container.flexString(.uname) ?? ""
        faceURL = SearchText.normalizedURL(container.flexString(.face) ?? "")
        coverURL = SearchText.normalizedURL(container.flexString(.cover) ?? "")
        keyframeURL = SearchText.normalizedURL(container.flexString(.keyframe) ?? "")
        areaName = container.flexString(.areaName) ?? ""
        parentAreaName = container.flexString(.parentAreaName) ?? ""
        online = container.flexInt64(.online) ?? 0
        if let flag = try? container.decodeIfPresent(Bool.self, forKey: .isAd) {
            isAd = flag
        } else {
            isAd = (container.flexInt(.isAd) ?? 0) != 0
        }
    }
}

/// 直播间详情（`/room/v1/Room/get_info`）。
struct LiveRoomDetail: Sendable, Equatable, Decodable {
    let roomID: Int64
    let uid: Int64
    let title: String
    let coverURL: URL?
    let keyframeURL: URL?
    let online: Int64
    /// 1 直播中，0 未开播，2 轮播。
    let liveStatus: Int
    let areaName: String
    let parentAreaName: String

    private enum CodingKeys: String, CodingKey {
        case roomID = "room_id"
        case uid, title, online
        case coverURL = "user_cover"
        case keyframeURL = "keyframe"
        case liveStatus = "live_status"
        case areaName = "area_name"
        case parentAreaName = "parent_area_name"
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        roomID = container.flexInt64(.roomID) ?? 0
        uid = container.flexInt64(.uid) ?? 0
        title = container.flexString(.title) ?? ""
        coverURL = SearchText.normalizedURL(container.flexString(.coverURL) ?? "")
        keyframeURL = SearchText.normalizedURL(container.flexString(.keyframeURL) ?? "")
        online = container.flexInt64(.online) ?? 0
        liveStatus = container.flexInt(.liveStatus) ?? 0
        areaName = container.flexString(.areaName) ?? ""
        parentAreaName = container.flexString(.parentAreaName) ?? ""
    }
}

/// `webMain/getMoreRecList` 的 `data` 部分。
struct LiveRoomListPayload: Decodable, Sendable {
    let recommendRoomList: [LiveRoom]?

    private enum CodingKeys: String, CodingKey {
        case recommendRoomList = "recommend_room_list"
    }
}

/// 直播清晰度选项。
struct LiveQualityOption: Identifiable, Hashable, Sendable {
    let id: Int
    let title: String
}

/// 直播间播放信息：HLS 候选地址 + 可用清晰度 + 当前实际清晰度。
struct LivePlayInfo: Sendable, Equatable {
    let urls: [URL]
    let qualities: [LiveQualityOption]
    let currentQN: Int
}

/// `getRoomPlayInfo` 的 `data` 部分，提取 AVPlayer 可播的 HLS 地址与清晰度列表。
struct LivePlayPayload: Decodable, Sendable {
    struct PlayurlInfo: Decodable, Sendable {
        let playurl: Playurl?
    }

    struct Playurl: Decodable, Sendable {
        let stream: [Stream]?
        let gQnDesc: [QnDesc]?

        private enum CodingKeys: String, CodingKey {
            case stream
            case gQnDesc = "g_qn_desc"
        }
    }

    struct QnDesc: Decodable, Sendable {
        let qn: Int?
        let desc: String?

        init(from decoder: Decoder) throws {
            let container = try decoder.container(keyedBy: CodingKeys.self)
            qn = container.flexInt(.qn)
            desc = container.flexString(.desc)
        }

        private enum CodingKeys: String, CodingKey {
            case qn, desc
        }
    }

    struct Stream: Decodable, Sendable {
        let protocolName: String?
        let format: [Format]?

        private enum CodingKeys: String, CodingKey {
            case protocolName = "protocol_name"
            case format
        }
    }

    struct Format: Decodable, Sendable {
        let formatName: String?
        let codec: [Codec]?

        private enum CodingKeys: String, CodingKey {
            case formatName = "format_name"
            case codec
        }
    }

    struct Codec: Decodable, Sendable {
        let baseURL: String?
        let urlInfo: [URLInfo]?
        let currentQN: Int?
        let acceptQN: [Int]?

        private enum CodingKeys: String, CodingKey {
            case baseURL = "base_url"
            case urlInfo = "url_info"
            case currentQN = "current_qn"
            case acceptQN = "accept_qn"
        }
    }

    struct URLInfo: Decodable, Sendable {
        let host: String?
        let extra: String?
    }

    let playurlInfo: PlayurlInfo?

    private enum CodingKeys: String, CodingKey {
        case playurlInfo = "playurl_info"
    }

    /// AVPlayer 能直接播的 HLS 候选地址（含备用线路），http 自动升级为 https。
    var hlsURLs: [URL] {
        var urls: [URL] = []
        for stream in (playurlInfo?.playurl?.stream ?? []) where stream.protocolName == "http_hls" {
            for format in stream.format ?? [] {
                for codec in format.codec ?? [] {
                    guard let base = codec.baseURL, !base.isEmpty else { continue }
                    for info in codec.urlInfo ?? [] {
                        guard let host = info.host, !host.isEmpty else { continue }
                        var raw = host + base + (info.extra ?? "")
                        if raw.hasPrefix("http://") {
                            raw = "https://" + raw.dropFirst("http://".count)
                        }
                        if let url = URL(string: raw), !urls.contains(url) {
                            urls.append(url)
                        }
                    }
                }
            }
        }
        return urls
    }

    /// 解析 HLS 地址 + 清晰度选项（按码率档位从高到低）。
    var playInfo: LivePlayInfo {
        let streams = playurlInfo?.playurl?.stream ?? []
        let hlsCodecs = streams.filter { $0.protocolName == "http_hls" }
            .flatMap { $0.format ?? [] }
            .flatMap { $0.codec ?? [] }
        let allCodecs = streams.flatMap { $0.format ?? [] }.flatMap { $0.codec ?? [] }
        let primary = hlsCodecs.first { !($0.acceptQN ?? []).isEmpty }
            ?? allCodecs.first { !($0.acceptQN ?? []).isEmpty }
        let accepted = primary?.acceptQN ?? []
        var descMap: [Int: String] = [:]
        for item in playurlInfo?.playurl?.gQnDesc ?? [] {
            if let qn = item.qn, let desc = item.desc, !desc.isEmpty {
                descMap[qn] = desc
            }
        }
        let options = accepted
            .map { qn in LiveQualityOption(id: qn, title: descMap[qn] ?? Self.defaultQualityName(qn)) }
            .sorted { $0.id > $1.id }
        let current = hlsCodecs.first?.currentQN ?? primary?.currentQN ?? accepted.first ?? 10000
        return LivePlayInfo(urls: hlsURLs, qualities: options, currentQN: current)
    }

    static func defaultQualityName(_ qn: Int) -> String {
        switch qn {
        case 30000: return "杜比"
        case 20000: return "4K"
        case 15000: return "2K"
        case 10000: return "原画"
        case 400: return "蓝光"
        case 250: return "超清"
        case 150: return "高清"
        case 80: return "流畅"
        default: return "\(qn)P"
        }
    }
}

/// `getDanmuInfo` 的 `data` 部分（需 WBI 签名）。
struct LiveDanmakuPayload: Decodable, Sendable {
    struct Host: Decodable, Sendable {
        let host: String?
        let wssPort: Int?

        private enum CodingKeys: String, CodingKey {
            case host
            case wssPort = "wss_port"
        }
    }

    let token: String?
    let hostList: [Host]?

    private enum CodingKeys: String, CodingKey {
        case token
        case hostList = "host_list"
    }
}

/// 直播弹幕 WebSocket 连接配置。
struct LiveDanmakuConfig: Sendable {
    let token: String
    let websocketURL: URL?
    let uid: Int64
    let buvid3: String
    let cookieHeader: String
}
