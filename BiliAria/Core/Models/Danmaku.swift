import Foundation

/// 弹幕分段接口返回的单条原始弹幕。
struct DanmakuRaw: Codable, Sendable, Equatable {
    /// 出现时间（秒）。
    let progress: Double
    /// 1/2/3 滚动弹幕，4 底部固定，5 顶部固定。
    let mode: Int
    let fontSize: Int
    let color: UInt32
    let content: String
}
