import Foundation

struct BiliUser: Equatable, Sendable {
    let mid: Int64
    let name: String
    let faceURL: URL?
    let isVIP: Bool
    let level: Int
}
