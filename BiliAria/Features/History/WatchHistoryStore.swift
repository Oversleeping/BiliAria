import Foundation
import Observation

/// 一条观看历史记录。
struct WatchHistoryItem: Codable, Identifiable, Sendable, Equatable {
    let bvid: String
    let cid: Int64
    var title: String
    var partTitle: String?
    var progress: Double
    var duration: Double
    var updatedAt: Date

    var id: String { "\(bvid)-\(cid)" }

    var isFinished: Bool {
        duration > 0 && progress >= max(0, duration - 3)
    }

    /// 可续播位置：太靠前或已接近结尾时不续播。
    var resumeTime: Double? {
        guard duration > 0, progress > 3, progress < duration - 3 else { return nil }
        return progress
    }
}

/// 观看历史与续播进度存储（UserDefaults + JSON）。
@MainActor
@Observable
final class WatchHistoryStore {
    static let shared = WatchHistoryStore()

    private(set) var items: [WatchHistoryItem] = []
    private let defaults: UserDefaults
    private let storageKey: String
    private let limit = 100

    init(defaults: UserDefaults = .standard, storageKey: String = "biliaria.watchHistory.v1") {
        self.defaults = defaults
        self.storageKey = storageKey
        if let data = defaults.data(forKey: storageKey),
           let decoded = try? JSONDecoder().decode([WatchHistoryItem].self, from: data) {
            items = decoded
        }
    }

    /// 指定视频/分 P 的续播位置（秒）。
    func progress(bvid: String, cid: Int64) -> Double? {
        items.first { $0.bvid == bvid && $0.cid == cid }?.resumeTime
    }

    func record(bvid: String, cid: Int64, title: String, partTitle: String?, progress: Double, duration: Double) {
        guard !bvid.isEmpty, cid > 0, duration > 0, progress.isFinite, duration.isFinite else { return }
        let clamped = min(max(0, progress), duration)
        let item = WatchHistoryItem(
            bvid: bvid,
            cid: cid,
            title: title,
            partTitle: partTitle,
            progress: clamped,
            duration: duration,
            updatedAt: Date()
        )
        items.removeAll { $0.bvid == bvid && $0.cid == cid }
        items.insert(item, at: 0)
        if items.count > limit {
            items.removeLast(items.count - limit)
        }
        persist()
    }

    func remove(_ item: WatchHistoryItem) {
        items.removeAll { $0.id == item.id }
        persist()
    }

    func clear() {
        items = []
        persist()
    }

    private func persist() {
        if let data = try? JSONEncoder().encode(items) {
            defaults.set(data, forKey: storageKey)
        }
    }
}
