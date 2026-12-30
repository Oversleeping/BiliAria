import Foundation

/// 动态里附带的视频卡片。
struct DynamicVideo: Identifiable, Hashable, Sendable {
    let bvid: String
    let aid: Int64
    let title: String
    let coverURL: URL?
    let durationText: String
    let playText: String?
    let danmakuText: String?

    var id: String { bvid }
}

/// 转发动态里被转发的原动态摘要。
struct DynamicForward: Sendable, Equatable {
    let authorName: String
    let authorMid: Int64
    let avatarURL: URL?
    let pubTime: String?
    let content: String?
    let video: DynamicVideo?
    let images: [URL]

    var isEmpty: Bool {
        authorName.isEmpty && content == nil && video == nil && images.isEmpty
    }
}

/// 一条关注动态（视频、图文、纯文本或转发）。
struct DynamicItem: Identifiable, Sendable, Equatable, Decodable {
    let id: String
    let authorName: String
    let authorMid: Int64
    let avatarURL: URL?
    let pubAction: String?
    let pubTime: String?
    let content: String?
    let video: DynamicVideo?
    let images: [URL]
    let forwarded: DynamicForward?
    let likeCount: Int64
    let commentCount: Int64
    let forwardCount: Int64

    init(
        id: String,
        authorName: String,
        authorMid: Int64 = 0,
        avatarURL: URL?,
        pubAction: String?,
        pubTime: String?,
        content: String?,
        video: DynamicVideo?,
        images: [URL] = [],
        forwarded: DynamicForward? = nil,
        likeCount: Int64 = 0,
        commentCount: Int64 = 0,
        forwardCount: Int64 = 0
    ) {
        self.id = id
        self.authorName = authorName
        self.authorMid = authorMid
        self.avatarURL = avatarURL
        self.pubAction = pubAction
        self.pubTime = pubTime
        self.content = content
        self.video = video
        self.images = images
        self.forwarded = forwarded
        self.likeCount = likeCount
        self.commentCount = commentCount
        self.forwardCount = forwardCount
    }

    private enum CodingKeys: String, CodingKey {
        case modules, id, orig
        case idStr = "id_str"
    }

    private struct Modules: Decodable {
        let author: Author?
        let dynamic: Dynamic?
        let stat: Stat?

        private enum CodingKeys: String, CodingKey {
            case author = "module_author"
            case dynamic = "module_dynamic"
            case stat = "module_stat"
        }
    }

    private struct Author: Decodable {
        let mid: Int64?
        let name: String?
        let face: String?
        let pubTime: String?
        let pubTs: Int64?
        let pubAction: String?

        private enum CodingKeys: String, CodingKey {
            case mid, name, face
            case pubTime = "pub_time"
            case pubTs = "pub_ts"
            case pubAction = "pub_action"
        }

        init(from decoder: Decoder) throws {
            let container = try decoder.container(keyedBy: CodingKeys.self)
            mid = container.flexInt64(.mid)
            name = container.flexString(.name)
            face = container.flexString(.face)
            pubTime = container.flexString(.pubTime)
            pubTs = container.flexInt64(.pubTs)
            pubAction = container.flexString(.pubAction)
        }
    }

    private struct Dynamic: Decodable {
        let desc: Desc?
        let major: Major?
        let orig: Orig?
    }

    /// 被转发的原动态：真实接口里位于 item 顶层（与 modules 同级），结构同 modules。
    private struct Orig: Decodable {
        let modules: OrigModules?
    }

    private struct OrigModules: Decodable {
        let author: Author?
        let dynamic: DynamicBody?
        let stat: Stat?

        private enum CodingKeys: String, CodingKey {
            case author = "module_author"
            case dynamic = "module_dynamic"
            case stat = "module_stat"
        }
    }

    private struct DynamicBody: Decodable {
        let desc: Desc?
        let major: Major?
    }

    private struct Desc: Decodable {
        let text: String?
    }

    private struct Major: Decodable {
        let archive: Archive?
        let draw: Draw?
        let opus: Opus?
    }

    /// 新版图文动态（itemOpusStyle）：正文在 opus.summary.text，图片在 opus.pics。
    private struct Opus: Decodable {
        let summary: Summary?
        let pics: [OpusPicture]?
    }

    private struct Summary: Decodable {
        let text: String?
    }

    private struct OpusPicture: Decodable {
        let url: String?

        private enum CodingKeys: String, CodingKey {
            case url
        }

        init(from decoder: Decoder) throws {
            let container = try decoder.container(keyedBy: CodingKeys.self)
            url = container.flexString(.url)
        }
    }

    private struct Draw: Decodable {
        let items: [DrawItem]?
    }

    private struct DrawItem: Decodable {
        let src: String?

        private enum CodingKeys: String, CodingKey {
            case src
        }

        init(from decoder: Decoder) throws {
            let container = try decoder.container(keyedBy: CodingKeys.self)
            src = container.flexString(.src)
        }
    }

    private struct Archive: Decodable {
        let aid: Int64?
        let bvid: String?
        let title: String?
        let cover: String?
        let durationText: String?
        let stat: ArchiveStat?

        private enum CodingKeys: String, CodingKey {
            case aid, bvid, title, cover, stat
            case durationText = "duration_text"
        }

        init(from decoder: Decoder) throws {
            let container = try decoder.container(keyedBy: CodingKeys.self)
            aid = container.flexInt64(.aid)
            bvid = container.flexString(.bvid)
            title = container.flexString(.title)
            cover = container.flexString(.cover)
            durationText = container.flexString(.durationText)
            stat = try? container.decodeIfPresent(ArchiveStat.self, forKey: .stat)
        }
    }

    private struct ArchiveStat: Decodable {
        let play: String?
        let danmaku: String?

        init(from decoder: Decoder) throws {
            let container = try decoder.container(keyedBy: CodingKeys.self)
            play = container.flexString(.play)
            danmaku = container.flexString(.danmaku)
        }

        private enum CodingKeys: String, CodingKey {
            case play, danmaku
        }
    }

    private struct Stat: Decodable {
        struct Field: Decodable {
            let count: Int64?

            init(from decoder: Decoder) throws {
                let container = try decoder.container(keyedBy: FieldKeys.self)
                count = container.flexInt64(.count)
            }

            private enum FieldKeys: String, CodingKey {
                case count
            }
        }

        let comment: Field?
        let forward: Field?
        let like: Field?
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        let resolvedID = container.flexString(.idStr) ?? container.flexString(.id) ?? ""
        let modules = try? container.decodeIfPresent(Modules.self, forKey: .modules)

        authorName = modules?.author?.name ?? ""
        authorMid = modules?.author?.mid ?? 0
        avatarURL = SearchText.normalizedURL(modules?.author?.face ?? "")
        pubAction = modules?.author?.pubAction
        pubTime = modules?.author?.pubTime

        let dynamic = modules?.dynamic
        content = Self.parseText(dynamic?.desc?.text) ?? Self.parseText(dynamic?.major?.opus?.summary?.text)
        video = Self.parseVideo(from: dynamic?.major?.archive)
        images = Self.parseImages(from: dynamic?.major)

        let origModules = (try? container.decodeIfPresent(Orig.self, forKey: .orig))?.modules ?? dynamic?.orig?.modules
        if let origModules {
            let forwardedItem = DynamicForward(
                authorName: origModules.author?.name ?? "",
                authorMid: origModules.author?.mid ?? 0,
                avatarURL: SearchText.normalizedURL(origModules.author?.face ?? ""),
                pubTime: Self.timeText(origModules.author),
                content: Self.parseText(origModules.dynamic?.desc?.text) ?? Self.parseText(origModules.dynamic?.major?.opus?.summary?.text),
                video: Self.parseVideo(from: origModules.dynamic?.major?.archive),
                images: Self.parseImages(from: origModules.dynamic?.major)
            )
            forwarded = forwardedItem.isEmpty ? nil : forwardedItem
        } else {
            forwarded = nil
        }

        likeCount = modules?.stat?.like?.count ?? 0
        commentCount = modules?.stat?.comment?.count ?? 0
        forwardCount = modules?.stat?.forward?.count ?? 0
        id = resolvedID.isEmpty
            ? "\(authorName)-\(pubTime ?? "")-\(video?.bvid ?? images.first?.absoluteString ?? String((content ?? "").prefix(16)))"
            : resolvedID
    }

    private static func parseText(_ raw: String?) -> String? {
        let trimmed = (raw ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? nil : trimmed
    }

    private static func parseVideo(from archive: Archive?) -> DynamicVideo? {
        guard let archive, let bvid = archive.bvid, !bvid.isEmpty else { return nil }
        return DynamicVideo(
            bvid: bvid,
            aid: archive.aid ?? 0,
            title: SearchText.cleanHTML(archive.title ?? ""),
            coverURL: SearchText.normalizedURL(archive.cover ?? ""),
            durationText: archive.durationText ?? "",
            playText: archive.stat?.play,
            danmakuText: archive.stat?.danmaku
        )
    }

    private static func parseImages(from major: Major?) -> [URL] {
        let drawURLs: [URL] = (major?.draw?.items ?? []).compactMap { item in
            guard let src = item.src, !src.isEmpty else { return nil }
            return SearchText.normalizedURL(src)
        }
        if !drawURLs.isEmpty { return drawURLs }
        return (major?.opus?.pics ?? []).compactMap { pic in
            guard let url = pic.url, !url.isEmpty else { return nil }
            return SearchText.normalizedURL(url)
        }
    }

    /// 原动态的 pub_time 常为空串，此时退回 pub_ts 换算相对时间。
    private static func timeText(_ author: Author?) -> String? {
        if let time = author?.pubTime, !time.trimmingCharacters(in: .whitespaces).isEmpty {
            return time
        }
        if let ts = author?.pubTs, ts > 0 {
            return RelativeTime.string(from: Date(timeIntervalSince1970: TimeInterval(ts)))
        }
        return nil
    }
}

/// 关注动态单页结果。
struct DynamicFeedPage: Sendable, Equatable {
    let items: [DynamicItem]
    let offset: String?
    let hasMore: Bool
}
