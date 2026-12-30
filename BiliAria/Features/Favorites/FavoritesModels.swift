import Foundation
import Observation

@MainActor
@Observable
final class FavoritesModel {
    private(set) var folders: [FavoriteFolder] = []
    private(set) var isLoading = false
    private(set) var requiresLogin = false
    private(set) var errorMessage: String?

    private let client: BiliClient
    private var started = false

    init(client: BiliClient) {
        self.client = client
    }

    func loadIfNeeded() async {
        guard !started else { return }
        started = true
        await reload()
    }

    func reload() async {
        isLoading = true
        errorMessage = nil
        requiresLogin = false
        do {
            guard let user = await client.currentUser() else {
                requiresLogin = true
                folders = []
                isLoading = false
                return
            }
            folders = try await client.favoriteFolders(mid: user.mid, aid: 0)
        } catch {
            errorMessage = error.localizedDescription
        }
        isLoading = false
    }
}

@MainActor
@Observable
final class FavoriteFolderVideosModel {
    private(set) var videos: [BiliVideo] = []
    private(set) var isLoading = false
    private(set) var isLoadingMore = false
    private(set) var hasMore = false
    private(set) var errorMessage: String?
    private(set) var loadMoreError: String?

    private let client: BiliClient
    private let mediaID: Int64
    private let pageSize = 20
    private var page = 0
    private var started = false

    init(client: BiliClient, mediaID: Int64) {
        self.client = client
        self.mediaID = mediaID
    }

    func loadIfNeeded() async {
        guard !started else { return }
        started = true
        await loadMore()
    }

    func reload() async {
        page = 0
        hasMore = false
        videos = []
        await loadMore()
    }

    func loadMore() async {
        if page > 0 {
            guard hasMore, !isLoadingMore else { return }
            guard !isLoading else { return }
        } else if isLoading {
            return
        }
        let firstPage = page == 0
        if firstPage {
            isLoading = true
            errorMessage = nil
        } else {
            isLoadingMore = true
            loadMoreError = nil
        }
        let nextPage = page + 1
        do {
            let result = try await client.favoriteVideos(mediaID: mediaID, page: nextPage, pageSize: pageSize)
            let existing = Set(videos.map(\.id))
            videos.append(contentsOf: result.items.filter { !existing.contains($0.id) })
            page = nextPage
            hasMore = result.hasMore
        } catch {
            if firstPage {
                errorMessage = error.localizedDescription
            } else {
                loadMoreError = error.localizedDescription
            }
        }
        isLoading = false
        isLoadingMore = false
    }
}
