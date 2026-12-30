import Foundation
import Observation

@MainActor
@Observable
final class SearchModel {
    enum ResultsState: Equatable {
        case idle
        case loading
        case loaded
        case failed(String)
    }

    var query: String = ""
    private(set) var suggestions: [SearchSuggestion] = []
    private(set) var hotSearches: [HotSearchItem] = []
    private(set) var isLoadingHot = false
    private(set) var history: [String] = []
    private(set) var results: [SearchVideo] = []
    private(set) var resultsState: ResultsState = .idle
    private(set) var totalCount = 0
    private(set) var hasMore = false
    private(set) var isLoadingMore = false
    private(set) var loadMoreError: String?
    private(set) var submittedKeyword: String?

    private let client: BiliClient
    private let historyStore: SearchHistoryStore
    private let pageSize = 20
    private var suggestionTask: Task<Void, Never>?
    private var searchTask: Task<Void, Never>?
    private var nextPage = 1
    private var searchGeneration = 0

    init(client: BiliClient, historyStore: SearchHistoryStore = .shared) {
        self.client = client
        self.historyStore = historyStore
        self.history = historyStore.keywords
    }

    var showingResults: Bool { submittedKeyword != nil }

    func loadLanding() async {
        history = historyStore.keywords
        guard hotSearches.isEmpty, !isLoadingHot else { return }
        isLoadingHot = true
        do {
            hotSearches = try await client.hotSearches(limit: 20)
        } catch {
            hotSearches = []
        }
        isLoadingHot = false
    }

    /// 输入变化：清空已提交状态并防抖拉取搜索建议。
    func queryChanged(_ newValue: String) {
        query = newValue
        if submittedKeyword != nil, newValue != submittedKeyword {
            submittedKeyword = nil
            resultsState = .idle
            results = []
            totalCount = 0
            hasMore = false
            loadMoreError = nil
            nextPage = 1
            searchGeneration += 1
            searchTask?.cancel()
        }
        let trimmed = newValue.trimmingCharacters(in: .whitespacesAndNewlines)
        suggestionTask?.cancel()
        guard !trimmed.isEmpty else {
            suggestions = []
            return
        }
        suggestionTask = Task { [weak self] in
            try? await Task.sleep(for: .milliseconds(250))
            guard !Task.isCancelled, let self else { return }
            let items = (try? await self.client.searchSuggestions(term: trimmed)) ?? []
            guard !Task.isCancelled,
                  self.submittedKeyword == nil,
                  self.query.trimmingCharacters(in: .whitespacesAndNewlines) == trimmed else { return }
            self.suggestions = items
        }
    }

    func submit(_ rawKeyword: String) {
        let keyword = rawKeyword.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !keyword.isEmpty else { return }
        suggestionTask?.cancel()
        suggestions = []
        query = keyword
        submittedKeyword = keyword
        historyStore.add(keyword)
        history = historyStore.keywords
        loadFirstPage(keyword: keyword)
    }

    func retry() {
        guard let submittedKeyword else { return }
        loadFirstPage(keyword: submittedKeyword)
    }

    func loadMore() async {
        guard let keyword = submittedKeyword, resultsState == .loaded, hasMore, !isLoadingMore else { return }
        let pageNumber = nextPage
        let generation = searchGeneration
        isLoadingMore = true
        loadMoreError = nil
        do {
            let page = try await client.searchVideos(keyword: keyword, page: pageNumber, pageSize: pageSize)
            guard generation == searchGeneration else {
                isLoadingMore = false
                return
            }
            let existing = Set(results.map(\.id))
            results.append(contentsOf: page.items.filter { !existing.contains($0.id) })
            totalCount = max(totalCount, page.totalCount)
            hasMore = page.hasMore
            nextPage = pageNumber + 1
        } catch {
            guard generation == searchGeneration else {
                isLoadingMore = false
                return
            }
            loadMoreError = error.localizedDescription
        }
        isLoadingMore = false
    }

    func removeHistory(_ keyword: String) {
        historyStore.remove(keyword)
        history = historyStore.keywords
    }

    func clearHistory() {
        historyStore.clear()
        history = historyStore.keywords
    }

    private func loadFirstPage(keyword: String) {
        searchTask?.cancel()
        searchGeneration += 1
        let generation = searchGeneration
        nextPage = 1
        results = []
        totalCount = 0
        hasMore = false
        isLoadingMore = false
        loadMoreError = nil
        resultsState = .loading
        let pageSize = self.pageSize
        searchTask = Task { [weak self] in
            guard let self else { return }
            do {
                let page = try await self.client.searchVideos(keyword: keyword, page: 1, pageSize: pageSize)
                guard !Task.isCancelled, generation == self.searchGeneration else { return }
                self.results = page.items
                self.totalCount = page.totalCount
                self.hasMore = page.hasMore
                self.nextPage = 2
                self.resultsState = .loaded
            } catch {
                guard !Task.isCancelled, generation == self.searchGeneration else { return }
                self.resultsState = .failed(error.localizedDescription)
            }
        }
    }
}
