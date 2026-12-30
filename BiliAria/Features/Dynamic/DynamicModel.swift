import Foundation
import Observation

@MainActor
@Observable
final class DynamicModel {
    enum State: Equatable {
        case idle
        case loading
        case loaded
        case failed(String)
    }

    private(set) var items: [DynamicItem] = []
    private(set) var state: State = .idle
    private(set) var requiresLogin = false
    private(set) var isLoadingMore = false
    private(set) var hasMore = false
    private(set) var loadMoreError: String?

    private let client: BiliClient
    private var started = false
    private var offset: String?
    private var page = 0
    private var generation = 0

    init(client: BiliClient) {
        self.client = client
    }

    func loadIfNeeded() async {
        guard !started else { return }
        started = true
        await reload()
    }

    func reload() async {
        generation += 1
        let currentGeneration = generation
        state = .loading
        requiresLogin = false
        loadMoreError = nil
        offset = nil
        page = 0
        isLoadingMore = false
        do {
            let result = try await client.dynamicFeed(offset: nil, page: 1)
            guard currentGeneration == generation else { return }
            items = result.items
            offset = result.offset
            hasMore = result.hasMore
            page = 1
            state = .loaded
        } catch let error as BiliAPIError where error == .notLoggedIn {
            guard currentGeneration == generation else { return }
            items = []
            hasMore = false
            requiresLogin = true
            state = .loaded
        } catch {
            guard currentGeneration == generation else { return }
            state = .failed(error.localizedDescription)
        }
    }

    func loadMore() async {
        guard state == .loaded, !requiresLogin, hasMore, !isLoadingMore else { return }
        let currentGeneration = generation
        let nextPage = page + 1
        isLoadingMore = true
        loadMoreError = nil
        do {
            let result = try await client.dynamicFeed(offset: offset, page: nextPage)
            guard currentGeneration == generation else {
                isLoadingMore = false
                return
            }
            let existing = Set(items.map(\.id))
            items.append(contentsOf: result.items.filter { !existing.contains($0.id) })
            offset = result.offset
            hasMore = result.hasMore
            page = nextPage
        } catch {
            guard currentGeneration == generation else {
                isLoadingMore = false
                return
            }
            loadMoreError = error.localizedDescription
        }
        isLoadingMore = false
    }
}
