import Foundation

/// 视频卡片（推荐流、热门等列表共用）。
struct BiliVideo: Identifiable, Hashable, Sendable, Decodable {
    let bvid: String
    let cid: Int64
    let aid: Int64
    let title: String
    let coverURL: URL?
    let durationSeconds: Int
    let ownerName: String
    let ownerMid: Int64
    let viewCount: Int64
    let danmakuCount: Int64
    /// 推荐流条目的类型：`av` 普通视频、`ad` 广告、`live` 直播等；热门接口无此字段。
    let goto: String

    var id: String { bvid }

    var durationText: String { BiliFormat.duration(seconds: durationSeconds) }

    var viewText: String { BiliFormat.count(viewCount) }

    init(
        bvid: String,
        cid: Int64 = 0,
        aid: Int64,
        title: String,
        coverURL: URL?,
        durationSeconds: Int,
        ownerName: String,
        ownerMid: Int64,
        viewCount: Int64,
        danmakuCount: Int64,
        goto: String = "av"
    ) {
        self.bvid = bvid
        self.cid = cid
        self.aid = aid
        self.title = title
        self.coverURL = coverURL
        self.durationSeconds = durationSeconds
        self.ownerName = ownerName
        self.ownerMid = ownerMid
        self.viewCount = viewCount
        self.danmakuCount = danmakuCount
        self.goto = goto
    }

    private enum CodingKeys: String, CodingKey {
        case bvid, cid, aid, id, title, pic, duration, owner, stat, goto
    }

    private struct Owner: Decodable {
        let mid: Int64?
        let name: String?
    }

    private struct Stat: Decodable {
        let view: Int64?
        let danmaku: Int64?
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        bvid = container.flexString(.bvid) ?? ""
        cid = container.flexInt64(.cid) ?? 0
        aid = container.flexInt64(.aid) ?? container.flexInt64(.id) ?? 0
        title = container.flexString(.title) ?? ""
        durationSeconds = container.flexInt(.duration) ?? 0
        goto = container.flexString(.goto) ?? ""

        let owner = try? container.decodeIfPresent(Owner.self, forKey: .owner)
        ownerName = owner?.name ?? ""
        ownerMid = owner?.mid ?? 0

        let stat = try? container.decodeIfPresent(Stat.self, forKey: .stat)
        viewCount = stat?.view ?? 0
        danmakuCount = stat?.danmaku ?? 0

        if let pic = container.flexString(.pic), !pic.isEmpty {
            let normalized: String
            if pic.hasPrefix("//") {
                normalized = "https:" + pic
            } else if pic.hasPrefix("http://") {
                normalized = "https://" + pic.dropFirst("http://".count)
            } else {
                normalized = pic
            }
            coverURL = URL(string: normalized)
        } else {
            coverURL = nil
        }
    }
}
