import Foundation

/// 收藏夹视频分页结果。
struct FavoriteVideoPage: Sendable, Equatable {
    let items: [BiliVideo]
    let hasMore: Bool
}

/// `/x/v3/fav/resource/list` 响应体，把视频条目映射为 `BiliVideo`。
struct FavoriteResourcePayload: Decodable, Sendable {
    struct Upper: Decodable, Sendable {
        let mid: Int64?
        let name: String?
    }

    struct CntInfo: Decodable, Sendable {
        let play: Int64?
        let danmaku: Int64?
    }

    struct Media: Decodable, Sendable {
        let type: Int?
        let id: Int64?
        let bvid: String?
        let title: String?
        let cover: String?
        let duration: Int?
        let upper: Upper?
        let cntInfo: CntInfo?

        private enum CodingKeys: String, CodingKey {
            case type, id, bvid, title, cover, duration, upper
            case cntInfo = "cnt_info"
        }

        init(from decoder: Decoder) throws {
            let container = try decoder.container(keyedBy: CodingKeys.self)
            type = container.flexInt(.type)
            id = container.flexInt64(.id)
            bvid = container.flexString(.bvid)
            title = container.flexString(.title)
            cover = container.flexString(.cover)
            duration = container.flexInt(.duration)
            upper = try? container.decodeIfPresent(Upper.self, forKey: .upper)
            cntInfo = try? container.decodeIfPresent(CntInfo.self, forKey: .cntInfo)
        }

        var video: BiliVideo? {
            guard type == 2, let bvid, !bvid.isEmpty else { return nil }
            let cleaned = SearchText.cleanHTML(title ?? "")
            return BiliVideo(
                bvid: bvid,
                aid: id ?? 0,
                title: cleaned.isEmpty ? "已失效视频" : cleaned,
                coverURL: SearchText.normalizedURL(cover ?? ""),
                durationSeconds: duration ?? 0,
                ownerName: upper?.name ?? "",
                ownerMid: upper?.mid ?? 0,
                viewCount: cntInfo?.play ?? 0,
                danmakuCount: cntInfo?.danmaku ?? 0,
                goto: "av"
            )
        }
    }

    let medias: [Media]?
    let hasMore: Bool?

    private enum CodingKeys: String, CodingKey {
        case medias
        case hasMore = "has_more"
    }

    var page: FavoriteVideoPage {
        FavoriteVideoPage(
            items: (medias ?? []).compactMap(\.video),
            hasMore: hasMore ?? false
        )
    }
}
