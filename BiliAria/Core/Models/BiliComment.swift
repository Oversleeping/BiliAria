import Foundation

/// 评论附带的图片。
struct CommentPicture: Sendable, Equatable, Hashable {
    let url: URL
    let width: Int
    let height: Int
}

/// 一条评论（含楼中楼预览）。
struct BiliComment: Identifiable, Sendable, Equatable {
    let id: Int64
    let authorMid: Int64
    let authorName: String
    let authorAvatarURL: URL?
    let message: String
    var likeCount: Int64
    var replyCount: Int64
    let postedAt: Date
    var previewReplies: [BiliComment]
    let pictures: [CommentPicture]
    var liked: Bool

    init(
        id: Int64,
        authorMid: Int64,
        authorName: String,
        authorAvatarURL: URL?,
        message: String,
        likeCount: Int64,
        replyCount: Int64,
        postedAt: Date,
        previewReplies: [BiliComment],
        pictures: [CommentPicture] = [],
        liked: Bool = false
    ) {
        self.id = id
        self.authorMid = authorMid
        self.authorName = authorName
        self.authorAvatarURL = authorAvatarURL
        self.message = message
        self.likeCount = likeCount
        self.replyCount = replyCount
        self.postedAt = postedAt
        self.previewReplies = previewReplies
        self.pictures = pictures
        self.liked = liked
    }
}

extension BiliComment: Decodable {
    private enum CodingKeys: String, CodingKey {
        case id = "rpid"
        case member, content, like, rcount, ctime, replies, action
    }

    private struct Member: Decodable {
        let mid: Int64?
        let uname: String?
        let avatar: String?
        let face: String?

        private enum CodingKeys: String, CodingKey {
            case mid, uname, avatar, face
        }

        init(from decoder: Decoder) throws {
            let container = try decoder.container(keyedBy: CodingKeys.self)
            mid = container.flexInt64(.mid)
            uname = container.flexString(.uname)
            avatar = container.flexString(.avatar)
            face = container.flexString(.face)
        }
    }

    private struct Content: Decodable {
        struct Picture: Decodable {
            let imgSrc: String?
            let width: Int?
            let height: Int?

            private enum CodingKeys: String, CodingKey {
                case imgSrc = "img_src"
                case width = "img_width"
                case height = "img_height"
            }

            init(from decoder: Decoder) throws {
                let container = try decoder.container(keyedBy: CodingKeys.self)
                imgSrc = container.flexString(.imgSrc)
                width = container.flexInt(.width)
                height = container.flexInt(.height)
            }
        }

        let message: String?
        let pictures: [Picture]?
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        id = container.flexInt64(.id) ?? 0
        let member = try? container.decodeIfPresent(Member.self, forKey: .member)
        authorMid = member?.mid ?? 0
        authorName = member?.uname ?? ""
        if let avatar = (member?.avatar ?? member?.face), !avatar.isEmpty {
            let normalized: String
            if avatar.hasPrefix("//") {
                normalized = "https:" + avatar
            } else if avatar.hasPrefix("http://") {
                normalized = "https://" + avatar.dropFirst("http://".count)
            } else {
                normalized = avatar
            }
            authorAvatarURL = URL(string: normalized)
        } else {
            authorAvatarURL = nil
        }
        let content = try? container.decodeIfPresent(Content.self, forKey: .content)
        message = content?.message ?? ""
        pictures = (content?.pictures ?? []).compactMap { picture in
            guard let raw = picture.imgSrc,
                  let url = SearchText.normalizedURL(raw) else { return nil }
            return CommentPicture(url: url, width: picture.width ?? 0, height: picture.height ?? 0)
        }
        likeCount = container.flexInt64(.like) ?? 0
        replyCount = container.flexInt64(.rcount) ?? 0
        postedAt = Date(timeIntervalSince1970: TimeInterval(container.flexInt64(.ctime) ?? 0))
        previewReplies = (try? container.decodeIfPresent([BiliComment].self, forKey: .replies)) ?? []
        liked = (container.flexInt(.action) ?? 0) == 1
    }
}

/// 评论分页结果。
struct CommentPage: Sendable, Equatable {
    let items: [BiliComment]
    let totalCount: Int64
    let pageNumber: Int
    let hasMore: Bool
}
