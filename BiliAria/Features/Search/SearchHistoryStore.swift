import Foundation
import Observation

/// 本地搜索历史（最近 20 条）。
@MainActor
@Observable
final class SearchHistoryStore {
    static let shared = SearchHistoryStore()

    private(set) var keywords: [String] = []
    private let defaults: UserDefaults
    private let storageKey: String
    private let limit = 20

    init(defaults: UserDefaults = .standard, storageKey: String = "biliaria.searchHistory.v1") {
        self.defaults = defaults
        self.storageKey = storageKey
        if let saved = defaults.stringArray(forKey: storageKey) {
            keywords = saved
        }
    }

    func add(_ keyword: String) {
        let trimmed = keyword.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        keywords.removeAll { $0 == trimmed }
        keywords.insert(trimmed, at: 0)
        if keywords.count > limit {
            keywords.removeLast(keywords.count - limit)
        }
        persist()
    }

    func remove(_ keyword: String) {
        keywords.removeAll { $0 == keyword }
        persist()
    }

    func clear() {
        keywords = []
        persist()
    }

    private func persist() {
        defaults.set(keywords, forKey: storageKey)
    }
}
