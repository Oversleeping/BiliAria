import Foundation

/// UP 主/用户资料（`/x/web-interface/card`）。
struct UserProfile: Equatable, Sendable {
    let mid: Int64
    let name: String
    let faceURL: URL?
    let sign: String
    let fans: Int64
    let level: Int
    let archiveCount: Int64
}

/// `/x/web-interface/card` 的 data 部分。
struct UserCardPayload: Decodable, Sendable {
    struct Card: Decodable, Sendable {
        struct LevelInfo: Decodable, Sendable {
            let currentLevel: Int?

            private enum CodingKeys: String, CodingKey {
                case currentLevel = "current_level"
            }
        }

        let mid: Int64
        let name: String
        let face: String?
        let sign: String?
        let fans: Int64?
        let levelInfo: LevelInfo?

        private enum CodingKeys: String, CodingKey {
            case mid, name, face, sign, fans
            case levelInfo = "level_info"
        }

        init(from decoder: Decoder) throws {
            let container = try decoder.container(keyedBy: CodingKeys.self)
            mid = container.flexInt64(.mid) ?? 0
            name = container.flexString(.name) ?? ""
            face = container.flexString(.face)
            sign = container.flexString(.sign)
            fans = container.flexInt64(.fans)
            levelInfo = try? container.decodeIfPresent(LevelInfo.self, forKey: .levelInfo)
        }
    }

    let card: Card?
    let archiveCount: Int64?

    private enum CodingKeys: String, CodingKey {
        case card
        case archiveCount = "archive_count"
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        card = try? container.decodeIfPresent(Card.self, forKey: .card)
        archiveCount = container.flexInt64(.archiveCount)
    }

    func profile(fallbackMid: Int64) -> UserProfile? {
        guard let card else { return nil }
        return UserProfile(
            mid: card.mid > 0 ? card.mid : fallbackMid,
            name: card.name,
            faceURL: SearchText.normalizedURL(card.face ?? ""),
            sign: card.sign ?? "",
            fans: card.fans ?? 0,
            level: card.levelInfo?.currentLevel ?? 0,
            archiveCount: archiveCount ?? 0
        )
    }
}

/// 用户投稿视频分页结果。
struct UserVideoPage: Sendable, Equatable {
    let items: [BiliVideo]
    let pageNumber: Int
    let totalCount: Int64
    let hasMore: Bool
}

/// `/x/space/arc/search`（以及 WBI 版 `/x/space/wbi/arc/search`）的 data 部分。
struct SpaceArcPayload: Decodable, Sendable {
    struct ListPayload: Decodable, Sendable {
        let vlist: [Item]?
    }

    struct Page: Decodable, Sendable {
        let pn: Int?
        let ps: Int?
        let count: Int?
    }

    struct Item: Decodable, Sendable {
        let bvid: String?
        let aid: Int64?
        let title: String?
        let pic: String?
        let length: String?
        let play: Int64?
        let videoReview: Int64?
        let author: String?
        let mid: Int64?
        let created: Int64?
        let description: String?

        private enum CodingKeys: String, CodingKey {
            case bvid, aid, title, pic, length, play, author, mid, created, description
            case videoReview = "video_review"
        }

        init(from decoder: Decoder) throws {
            let container = try decoder.container(keyedBy: CodingKeys.self)
            bvid = container.flexString(.bvid)
            aid = container.flexInt64(.aid)
            title = container.flexString(.title)
            pic = container.flexString(.pic)
            length = container.flexString(.length)
            play = container.flexInt64(.play)
            videoReview = container.flexInt64(.videoReview)
            author = container.flexString(.author)
            mid = container.flexInt64(.mid)
            created = container.flexInt64(.created)
            description = container.flexString(.description)
        }
    }

    let list: ListPayload?
    let page: Page?

    func videoPage(mid: Int64, requestedPage: Int, pageSize: Int) -> UserVideoPage {
        let items: [BiliVideo] = (list?.vlist ?? []).compactMap { item in
            guard let bvid = item.bvid, !bvid.isEmpty else { return nil }
            return BiliVideo(
                bvid: bvid,
                cid: 0,
                aid: item.aid ?? 0,
                title: SearchText.cleanHTML(item.title ?? ""),
                coverURL: SearchText.normalizedURL(item.pic ?? ""),
                durationSeconds: SearchText.parseDuration(item.length ?? ""),
                ownerName: item.author ?? "",
                ownerMid: item.mid ?? mid,
                viewCount: item.play ?? 0,
                danmakuCount: item.videoReview ?? 0,
                goto: "av"
            )
        }
        let total = Int64(page?.count ?? 0)
        let current = page?.pn ?? requestedPage
        let size = page?.ps ?? pageSize
        let hasMore = !items.isEmpty && (total > 0 ? Int64(current * size) < total : items.count >= size)
        return UserVideoPage(
            items: items,
            pageNumber: current,
            totalCount: max(total, Int64(items.count)),
            hasMore: hasMore
        )
    }
}
