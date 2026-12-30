import Foundation

/// `/x/web-interface/view` 返回的视频详情。
struct VideoDetail: Decodable, Sendable {
    struct Owner: Decodable, Sendable {
        let mid: Int64
        let name: String
        let face: String?
    }

    struct Stat: Decodable, Sendable {
        let view: Int64?
        let danmaku: Int64?
        let reply: Int64?
        let favorite: Int64?
        let coin: Int64?
        let share: Int64?
        let like: Int64?
    }

    struct Page: Decodable, Sendable, Identifiable {
        let cid: Int64
        let page: Int
        let part: String
        let duration: Int

        var id: Int64 { cid }
    }

    let bvid: String
    let aid: Int64
    let cid: Int64
    let title: String
    let desc: String?
    let pic: String?
    let duration: Int
    let owner: Owner
    let stat: Stat?
    let pages: [Page]?

    var pageList: [Page] { pages ?? [] }
}
