import Foundation

/// 搜索文本与时长解析的纯函数。
enum SearchText {
    /// 去除搜索结果标题里的高亮标签 `<em class="keyword">` 并解码常见 HTML 实体。
    static func cleanHTML(_ raw: String) -> String {
        guard !raw.isEmpty else { return "" }
        var text = raw.replacingOccurrences(of: "<[^>]+>", with: "", options: .regularExpression)
        let entities: [(String, String)] = [
            ("&amp;", "&"),
            ("&lt;", "<"),
            ("&gt;", ">"),
            ("&quot;", "\""),
            ("&#39;", "'"),
            ("&#x27;", "'"),
            ("&apos;", "'"),
            ("&nbsp;", " "),
        ]
        for (entity, replacement) in entities {
            text = text.replacingOccurrences(of: entity, with: replacement)
        }
        return text.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    /// "12:34" → 754，"1:02:03" → 3723，纯数字按秒处理。
    static func parseDuration(_ raw: String) -> Int {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return 0 }
        let parts = trimmed.split(separator: ":").map { Int($0) }
        guard parts.allSatisfy({ $0 != nil }) else { return Int(trimmed) ?? 0 }
        let values = parts.compactMap { $0 }
        switch values.count {
        case 2: return values[0] * 60 + values[1]
        case 3: return values[0] * 3600 + values[1] * 60 + values[2]
        default: return Int(trimmed) ?? 0
        }
    }

    /// 协议相对/HTTP 地址统一转 HTTPS。
    static func normalizedURL(_ raw: String) -> URL? {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }
        var value = trimmed
        if value.hasPrefix("//") {
            value = "https:" + value
        } else if value.hasPrefix("http://") {
            value = "https://" + value.dropFirst("http://".count)
        }
        return URL(string: value)
    }
}

/// 搜索建议词条。
struct SearchSuggestion: Decodable, Sendable, Equatable, Identifiable {
    let term: String

    var id: String { term }

    init(term: String) {
        self.term = term
    }

    private enum CodingKeys: String, CodingKey {
        case term, value
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        term = container.flexString(.term) ?? container.flexString(.value) ?? ""
    }
}

/// 热搜词条。
struct HotSearchItem: Decodable, Sendable, Equatable, Identifiable {
    let keyword: String
    let heatScore: Int64?

    var id: String { keyword }

    init(keyword: String, heatScore: Int64? = nil) {
        self.keyword = keyword
        self.heatScore = heatScore
    }

    private enum CodingKeys: String, CodingKey {
        case keyword, showName, heatScore
        case showNameSnake = "show_name"
        case heatScoreSnake = "heat_score"
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        keyword = container.flexString(.keyword)
            ?? container.flexString(.showName)
            ?? container.flexString(.showNameSnake)
            ?? ""
        heatScore = container.flexInt64(.heatScore) ?? container.flexInt64(.heatScoreSnake)
    }
}

/// 视频搜索结果条目。
struct SearchVideo: Decodable, Sendable, Equatable, Identifiable {
    let bvid: String
    let aid: Int64
    let title: String
    let author: String
    let coverURL: URL?
    let playCount: Int64
    let danmakuCount: Int64
    let durationSeconds: Int
    let description: String?

    var id: String { bvid.isEmpty ? "aid-\(aid)" : bvid }

    init(
        bvid: String,
        aid: Int64,
        title: String,
        author: String,
        coverURL: URL?,
        playCount: Int64,
        danmakuCount: Int64,
        durationSeconds: Int,
        description: String? = nil
    ) {
        self.bvid = bvid
        self.aid = aid
        self.title = title
        self.author = author
        self.coverURL = coverURL
        self.playCount = playCount
        self.danmakuCount = danmakuCount
        self.durationSeconds = durationSeconds
        self.description = description
    }

    private enum CodingKeys: String, CodingKey {
        case bvid, aid, title, author, pic, play, duration, description
        case videoReview = "video_review"
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        bvid = container.flexString(.bvid) ?? ""
        aid = container.flexInt64(.aid) ?? 0
        title = SearchText.cleanHTML(container.flexString(.title) ?? "")
        author = container.flexString(.author) ?? ""
        coverURL = SearchText.normalizedURL(container.flexString(.pic) ?? "")
        playCount = container.flexInt64(.play) ?? 0
        danmakuCount = container.flexInt64(.videoReview) ?? 0
        durationSeconds = SearchText.parseDuration(container.flexString(.duration) ?? "")
        let cleanedDescription = SearchText.cleanHTML(container.flexString(.description) ?? "")
        description = cleanedDescription.isEmpty ? nil : cleanedDescription
    }
}

/// 视频搜索单页结果。
struct SearchVideoPage: Sendable, Equatable {
    let items: [SearchVideo]
    let page: Int
    let totalCount: Int
    let hasMore: Bool
}
