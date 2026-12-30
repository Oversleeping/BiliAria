import Foundation

/// 播放页互动状态（是否点赞/投币数量/是否收藏/收藏数）。
struct VideoInteractionState: Sendable, Equatable {
    var liked: Bool
    var coined: Int
    var favorited: Bool
    var favoriteCount: Int
}

/// 收藏夹（`/x/v3/fav/folder/created/list-all` 的列表项）。
struct FavoriteFolder: Decodable, Sendable, Identifiable, Equatable, Hashable {
    let id: Int64
    let title: String
    let favState: Bool
    let mediaCount: Int?

    init(id: Int64, title: String, favState: Bool, mediaCount: Int? = nil) {
        self.id = id
        self.title = title
        self.favState = favState
        self.mediaCount = mediaCount
    }

    private enum CodingKeys: String, CodingKey {
        case id, title
        case favState, favStateSnake = "fav_state"
        case mediaCount, mediaCountSnake = "media_count"
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        id = container.flexInt64(.id) ?? 0
        title = container.flexString(.title) ?? "收藏夹"
        if let flag = try? container.decodeIfPresent(Bool.self, forKey: .favState) {
            favState = flag
        } else if let flag = try? container.decodeIfPresent(Bool.self, forKey: .favStateSnake) {
            favState = flag
        } else {
            favState = (container.flexInt(.favState) ?? container.flexInt(.favStateSnake) ?? 0) != 0
        }
        mediaCount = container.flexInt(.mediaCount) ?? container.flexInt(.mediaCountSnake)
    }
}

/// 互动类 POST 请求的参数构造（纯函数，便于单测）。
enum InteractionRequests {
    struct Request: Equatable, Sendable {
        let path: String
        let params: [String: String]

        /// application/x-www-form-urlencoded 请求体（按键名排序，保证确定性）。
        var body: String { WBISign.queryString(params) }
    }

    static func like(aid: Int64, liked: Bool, csrf: String) -> Request {
        Request(path: "/x/web-interface/archive/like", params: [
            "aid": "\(aid)",
            "like": liked ? "1" : "2",
            "csrf": csrf,
        ])
    }

    static func coin(aid: Int64, count: Int, alsoLike: Bool, csrf: String) -> Request {
        let clamped = min(max(count, 1), 2)
        return Request(path: "/x/web-interface/coin/add", params: [
            "aid": "\(aid)",
            "multiply": "\(clamped)",
            "select_like": alsoLike ? "1" : "0",
            "csrf": csrf,
        ])
    }

    static func favorite(aid: Int64, folderIDs: [Int64], add: Bool, csrf: String) -> Request {
        var params: [String: String] = [
            "rid": "\(aid)",
            "type": "2",
            "csrf": csrf,
        ]
        let ids = folderIDs.map(String.init).joined(separator: ",")
        if add {
            params["add_media_ids"] = ids
        } else {
            params["del_media_ids"] = ids
        }
        return Request(path: "/x/v3/fav/resource/deal", params: params)
    }

    static func danmaku(
        bvid: String,
        cid: Int64,
        message: String,
        progress: Double,
        mode: Int,
        color: UInt32,
        csrf: String
    ) -> Request {
        let milliseconds = max(0, Int((progress * 1000).rounded()))
        return Request(path: "/x/v2/dm/post", params: [
            "type": "1",
            "oid": "\(cid)",
            "msg": message,
            "bvid": bvid,
            "progress": "\(milliseconds)",
            "mode": "\(mode)",
            "fontsize": "25",
            "pool": "0",
            "color": "\(color)",
            "csrf": csrf,
        ])
    }
}

/// 评论互动（点赞/发表/回复）的 POST 参数构造。
enum CommentRequests {
    static func like(aid: Int64, rpid: Int64, liked: Bool, csrf: String) -> InteractionRequests.Request {
        InteractionRequests.Request(path: "/x/v2/reply/action", params: [
            "type": "1",
            "oid": "\(aid)",
            "rpid": "\(rpid)",
            "action": liked ? "1" : "0",
            "csrf": csrf,
        ])
    }

    static func add(
        aid: Int64,
        message: String,
        root: Int64?,
        parent: Int64?,
        csrf: String
    ) -> InteractionRequests.Request {
        var params: [String: String] = [
            "type": "1",
            "oid": "\(aid)",
            "message": message,
            "plat": "1",
            "csrf": csrf,
        ]
        if let root {
            params["root"] = "\(root)"
        }
        if let parent {
            params["parent"] = "\(parent)"
        }
        return InteractionRequests.Request(path: "/x/v2/reply/add", params: params)
    }
}

/// `/x/player/v2` 返回的字幕轨道。
struct SubtitleTrack: Decodable, Sendable, Equatable, Identifiable {
    let lan: String
    let lanDoc: String
    let url: URL?
    let isLocked: Bool
    let isAI: Bool

    var id: String { "\(lan)|\(url?.absoluteString ?? "")" }

    init(lan: String, lanDoc: String, url: URL?, isLocked: Bool, isAI: Bool) {
        self.lan = lan
        self.lanDoc = lanDoc
        self.url = url
        self.isLocked = isLocked
        self.isAI = isAI
    }

    private enum CodingKeys: String, CodingKey {
        case lan, url, isAI
        case lanDocSnake = "lan_doc"
        case isLockSnake = "is_lock"
        case urlSnake = "subtitle_url"
        case urlV2Snake = "subtitle_url_v2"
        case aiType = "ai_type"
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        lan = container.flexString(.lan) ?? ""
        lanDoc = container.flexString(.lanDocSnake) ?? lan
        let aiType = container.flexInt(.aiType) ?? 0
        isAI = aiType != 0 || lan.hasPrefix("ai-")
        isLocked = (container.flexInt(.isLockSnake) ?? 0) != 0
        let raw = container.flexString(.urlSnake) ?? container.flexString(.urlV2Snake) ?? ""
        url = Self.normalizedURL(raw)
    }

    private static func normalizedURL(_ raw: String) -> URL? {
        guard !raw.isEmpty else { return nil }
        var value = raw
        if value.hasPrefix("//") {
            value = "https:" + value
        } else if value.hasPrefix("http://") {
            value = "https://" + value.dropFirst("http://".count)
        }
        return URL(string: value)
    }
}

/// 一条字幕（时间单位为秒）。
struct SubtitleCue: Decodable, Sendable, Equatable {
    let from: Double
    let to: Double
    let content: String

    init(from: Double, to: Double, content: String) {
        self.from = from
        self.to = to
        self.content = content
    }

    private enum CodingKeys: String, CodingKey {
        case from, to, content
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        from = container.flexDouble(.from) ?? 0
        to = container.flexDouble(.to) ?? 0
        content = container.flexString(.content) ?? ""
    }
}

/// 字幕时间轴与轨道选择的纯函数。
enum SubtitleTimeline {
    private struct SubtitleDocument: Decodable {
        let body: [SubtitleCue]?
    }

    /// 解析字幕 JSON（`{ "body": [ { from, to, content } ] }`），按开始时间排序。
    static func parse(_ data: Data) throws -> [SubtitleCue] {
        let document = try JSONDecoder().decode(SubtitleDocument.self, from: data)
        return (document.body ?? [])
            .filter { !$0.content.isEmpty && $0.to > $0.from && $0.from >= 0 }
            .sorted { $0.from < $1.from }
    }

    /// 优先人工中文轨道，其次其他中文/AI 中文，最后任一可用轨道。
    static func preferredTrack(from tracks: [SubtitleTrack]) -> SubtitleTrack? {
        let usable = tracks.filter { $0.url != nil }
        guard !usable.isEmpty else { return nil }
        let humanChinese = ["zh-CN", "zh-Hans", "zh"]
        if let track = usable.first(where: { humanChinese.contains($0.lan) && !$0.isAI }) {
            return track
        }
        if let track = usable.first(where: {
            let lan = $0.lan.lowercased()
            return lan.hasPrefix("zh") || lan.hasPrefix("ai-zh")
        }) {
            return track
        }
        return usable.first
    }

    /// 指定时间正在显示的字幕（cues 需按 from 升序）。
    static func activeCue(at time: Double, in cues: [SubtitleCue]) -> SubtitleCue? {
        guard !cues.isEmpty, time.isFinite else { return nil }
        var lo = 0
        var hi = cues.count - 1
        var candidate: SubtitleCue?
        while lo <= hi {
            let mid = (lo + hi) / 2
            if cues[mid].from <= time {
                candidate = cues[mid]
                lo = mid + 1
            } else {
                hi = mid - 1
            }
        }
        guard let candidate, time < candidate.to else { return nil }
        return candidate
    }
}
