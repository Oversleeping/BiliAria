import SwiftUI

/// 跳转个人空间（UP 主主页）的目标。
struct UserSpaceTarget: Identifiable, Hashable {
    let id = UUID()
    let mid: Int64
    let name: String
    let avatarURL: URL?

    static func == (lhs: UserSpaceTarget, rhs: UserSpaceTarget) -> Bool {
        lhs.id == rhs.id
    }

    func hash(into hasher: inout Hasher) {
        hasher.combine(id)
    }
}

/// 个人空间模型：并发加载资料卡（/x/web-interface/card）与投稿视频列表（/x/space/arc/search）。
@MainActor
@Observable
final class UserSpaceModel {
    enum LoadState: Equatable {
        case idle
        case loading
        case loaded
        case failed(String)
    }

    private(set) var profile: UserProfile?
    private(set) var videos: [BiliVideo] = []
    private(set) var state: LoadState = .idle
    private(set) var videosLoading = false
    private(set) var videosError: String?
    private(set) var hasMore = false
    private(set) var dynamics: [DynamicItem] = []
    private(set) var dynamicsLoaded = false
    private(set) var dynamicsLoading = false
    private(set) var dynamicsError: String?
    private(set) var dynamicsHasMore = false
    let mid: Int64

    private let client: BiliClient
    private let pageSize = 20
    private var page = 0
    private var generation = 0
    private var dynamicsOffset: String?
    private var dynamicsGeneration = 0

    init(client: BiliClient, mid: Int64) {
        self.client = client
        self.mid = mid
    }

    func loadIfNeeded() async {
        guard state == .idle else { return }
        await reload()
    }

    func reload() async {
        generation += 1
        let gen = generation
        page = 0
        hasMore = false
        videosError = nil
        videosLoading = true
        state = .loading

        let client = self.client
        let mid = self.mid
        let pageSize = self.pageSize
        async let cardResult = Self.capture { try await client.userCard(mid: mid) }
        async let videosResult = Self.capture { try await client.userVideos(mid: mid, page: 1, pageSize: pageSize) }
        let card = await cardResult
        let firstPage = await videosResult
        guard gen == generation else { return }
        videosLoading = false

        if let payload = card.value {
            profile = payload.profile(fallbackMid: mid)
            if profile == nil {
                profile = UserProfile(mid: mid, name: "", faceURL: nil, sign: "", fans: 0, level: 0, archiveCount: payload.archiveCount ?? 0)
            }
            state = .loaded
        } else {
            state = .failed(card.error ?? "加载失败")
        }

        if let result = firstPage.value {
            videos = result.items
            page = result.pageNumber
            hasMore = result.hasMore
            videosError = nil
        } else {
            videosError = firstPage.error ?? "投稿加载失败"
        }
    }

    func loadMore() async {
        guard state == .loaded, hasMore, !videosLoading else { return }
        let gen = generation
        let nextPage = page + 1
        videosLoading = true
        videosError = nil
        do {
            let result = try await client.userVideos(mid: mid, page: nextPage, pageSize: pageSize)
            guard gen == generation else {
                videosLoading = false
                return
            }
            var existing = Set(videos.map(\.id))
            videos.append(contentsOf: result.items.filter { existing.insert($0.id).inserted })
            page = nextPage
            hasMore = result.hasMore
        } catch {
            guard gen == generation else {
                videosLoading = false
                return
            }
            videosError = error.localizedDescription
        }
        videosLoading = false
    }

    private nonisolated static func capture<T: Sendable>(
        _ operation: @Sendable () async throws -> T
    ) async -> (value: T?, error: String?) {
        do {
            return (try await operation(), nil)
        } catch {
            return (nil, error.localizedDescription)
        }
    }

    // MARK: - 动态

    func loadDynamicsIfNeeded() async {
        guard !dynamicsLoaded, !dynamicsLoading else { return }
        await reloadDynamics()
    }

    func reloadDynamics() async {
        dynamicsGeneration += 1
        let gen = dynamicsGeneration
        dynamicsLoading = true
        dynamicsError = nil
        do {
            let result = try await client.userDynamics(mid: mid, offset: nil)
            guard gen == dynamicsGeneration else {
                dynamicsLoading = false
                return
            }
            dynamics = result.items
            dynamicsOffset = result.offset
            dynamicsHasMore = result.hasMore
            dynamicsLoaded = true
        } catch {
            guard gen == dynamicsGeneration else {
                dynamicsLoading = false
                return
            }
            dynamicsError = error.localizedDescription
            dynamicsLoaded = true
        }
        dynamicsLoading = false
    }

    func loadMoreDynamics() async {
        guard dynamicsLoaded, dynamicsHasMore, !dynamicsLoading else { return }
        let gen = dynamicsGeneration
        dynamicsLoading = true
        dynamicsError = nil
        do {
            let result = try await client.userDynamics(mid: mid, offset: dynamicsOffset)
            guard gen == dynamicsGeneration else {
                dynamicsLoading = false
                return
            }
            var existing = Set(dynamics.map(\.id))
            dynamics.append(contentsOf: result.items.filter { existing.insert($0.id).inserted })
            dynamicsOffset = result.offset
            dynamicsHasMore = result.hasMore
        } catch {
            guard gen == dynamicsGeneration else {
                dynamicsLoading = false
                return
            }
            dynamicsError = error.localizedDescription
        }
        dynamicsLoading = false
    }
}

/// 个人主页的两个分栏。
enum UserSpaceTab: String, CaseIterable, Identifiable {
    case videos = "视频"
    case dynamics = "动态"

    var id: String { rawValue }
}

/// 用户主页：资料卡（头像/昵称/等级/签名/投稿·粉丝数）+ 「视频 / 动态」两栏。
struct UserSpacePage: View {
    @Environment(ThemeStore.self) private var theme
    private let client: BiliClient
    private let fallbackName: String
    private let fallbackAvatarURL: URL?
    @State private var model: UserSpaceModel
    @State private var selectedTab: UserSpaceTab = .videos
    @State private var selectedVideo: BiliVideo?
    @State private var selectedDynamicVideo: DynamicVideo?
    @State private var userSpaceTarget: UserSpaceTarget?
    @State private var toastMessage: String?

    init(client: BiliClient, mid: Int64, fallbackName: String = "", fallbackAvatarURL: URL? = nil) {
        self.client = client
        self.fallbackName = fallbackName
        self.fallbackAvatarURL = fallbackAvatarURL
        _model = State(initialValue: UserSpaceModel(client: client, mid: mid))
    }

    var body: some View {
        Group {
            switch model.state {
            case .idle, .loading:
                ScrollView {
                    FeedSkeletonView()
                }
            case .failed(let message):
                ContentUnavailableView {
                    Label("加载失败", systemImage: "person.crop.circle.badge.exclamationmark")
                } description: {
                    Text(message)
                } actions: {
                    Button("重试") {
                        Task { await model.reload() }
                    }
                    .buttonStyle(.borderedProminent)
                }
            case .loaded:
                loadedList
            }
        }
        .navigationTitle(displayName.isEmpty ? "个人主页" : displayName)
        .navigationBarTitleDisplayMode(.inline)
        .toolbar(.visible, for: .navigationBar)
        .toolbar(.hidden, for: .tabBar)
        .navigationDestination(item: $selectedVideo) { video in
            PlayerPage(client: client, bvid: video.bvid, title: video.title, initialCID: video.cid > 0 ? video.cid : nil)
        }
        .navigationDestination(item: $selectedDynamicVideo) { video in
            PlayerPage(client: client, bvid: video.bvid, title: video.title)
        }
        .navigationDestination(item: $userSpaceTarget) { target in
            UserSpacePage(
                client: client,
                mid: target.mid,
                fallbackName: target.name,
                fallbackAvatarURL: target.avatarURL
            )
        }
        .toast($toastMessage)
        .task { await model.loadIfNeeded() }
    }

    private var displayName: String {
        if let name = model.profile?.name, !name.isEmpty { return name }
        return fallbackName
    }

    private var loadedList: some View {
        List {
            Section {
                header
                    .listRowSeparator(.hidden)
                    .listRowInsets(EdgeInsets(top: 8, leading: 16, bottom: 4, trailing: 16))
            }
            Section {
                switch selectedTab {
                case .videos:
                    videosContent
                case .dynamics:
                    dynamicsContent
                }
            } header: {
                tabBar
            }
        }
        .listStyle(.plain)
        .refreshable {
            await model.reload()
            if selectedTab == .dynamics {
                await model.reloadDynamics()
            }
        }
        .task(id: selectedTab) {
            if selectedTab == .dynamics {
                await model.loadDynamicsIfNeeded()
            }
        }
    }

    /// 顶部两栏切换（视频 / 动态），随列表吸顶。
    private var tabBar: some View {
        HStack(spacing: 0) {
            ForEach(UserSpaceTab.allCases) { tab in
                Button {
                    guard selectedTab != tab else { return }
                    selectedTab = tab
                } label: {
                    VStack(spacing: 6) {
                        Text(tab.rawValue)
                            .font(.subheadline.weight(selectedTab == tab ? .semibold : .regular))
                            .foregroundStyle(selectedTab == tab ? Color.primary : Color.secondary)
                        Capsule()
                            .fill(selectedTab == tab ? theme.accent : Color.clear)
                            .frame(width: 28, height: 3)
                    }
                    .frame(maxWidth: .infinity)
                    .padding(.top, 6)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityIdentifier(tab == .videos ? "userSpaceVideosTab" : "userSpaceDynamicsTab")
                .accessibilityAddTraits(selectedTab == tab ? [.isSelected] : [])
            }
        }
        .padding(.horizontal, 8)
        .background(Color(.systemBackground))
    }

    // MARK: - 视频栏

    @ViewBuilder
    private var videosContent: some View {
        if let error = model.videosError, model.videos.isEmpty {
            VStack(spacing: 8) {
                Text(error)
                    .font(.footnote)
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)
                Button("重试") {
                    Task { await model.reload() }
                }
                .buttonStyle(.bordered)
            }
            .frame(maxWidth: .infinity)
            .padding(.vertical, 20)
            .listRowSeparator(.hidden)
        } else if model.videos.isEmpty {
            if model.videosLoading {
                HStack {
                    Spacer()
                    ProgressView()
                    Spacer()
                }
                .padding(.vertical, 20)
                .listRowSeparator(.hidden)
            } else {
                Text("还没有发布视频")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 24)
                    .listRowSeparator(.hidden)
            }
        } else {
            ForEach(model.videos) { video in
                Button {
                    selectedVideo = video
                } label: {
                    VideoRow(video: video)
                }
                .buttonStyle(.plain)
                .listRowInsets(EdgeInsets(top: 10, leading: FeedMetrics.rowLeading, bottom: 10, trailing: 12))
                .alignmentGuide(.listRowSeparatorLeading) { _ in FeedMetrics.separatorLeading }
                .onAppear {
                    if video.id == model.videos.last?.id {
                        Task { await model.loadMore() }
                    }
                }
            }
            videosFooter
                .listRowSeparator(.hidden)
        }
    }

    // MARK: - 动态栏

    @ViewBuilder
    private var dynamicsContent: some View {
        if let error = model.dynamicsError, model.dynamics.isEmpty {
            VStack(spacing: 8) {
                Text(error)
                    .font(.footnote)
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)
                Button("重试") {
                    Task { await model.reloadDynamics() }
                }
                .buttonStyle(.bordered)
            }
            .frame(maxWidth: .infinity)
            .padding(.vertical, 20)
            .listRowSeparator(.hidden)
        } else if model.dynamics.isEmpty {
            if model.dynamicsLoading || !model.dynamicsLoaded {
                HStack {
                    Spacer()
                    ProgressView()
                    Spacer()
                }
                .padding(.vertical, 20)
                .listRowSeparator(.hidden)
            } else {
                Text("还没有发布动态")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 24)
                    .listRowSeparator(.hidden)
            }
        } else {
            ForEach(model.dynamics) { item in
                DynamicRow(
                    item: item,
                    onOpenVideo: { video in
                        selectedDynamicVideo = video
                    },
                    onOpenImage: { urls, index, frame in
                        ImageGalleryPresenter.shared.present(
                            ImageGalleryTarget(images: urls, index: index, sourceFrame: frame, cornerRadius: 10)
                        )
                    },
                    onSaveImage: { url in
                        Task { await saveOriginal(url) }
                    },
                    onTapUser: { mid, name, avatar in
                        guard mid > 0, mid != model.mid else { return }
                        userSpaceTarget = UserSpaceTarget(mid: mid, name: name, avatarURL: avatar)
                    }
                )
                .listRowInsets(EdgeInsets(top: 12, leading: 12, bottom: 12, trailing: 12))
                .alignmentGuide(.listRowSeparatorLeading) { _ in 56 }
                .onAppear {
                    if item.id == model.dynamics.last?.id {
                        Task { await model.loadMoreDynamics() }
                    }
                }
            }
            dynamicsFooter
                .listRowSeparator(.hidden)
        }
    }

    private func saveOriginal(_ url: URL) async {
        toastMessage = "正在保存原图…"
        do {
            try await BiliImageSaver.saveOriginal(from: url)
            toastMessage = "已保存原图到相册"
        } catch {
            toastMessage = "保存失败：\(error.localizedDescription)"
        }
    }

    // MARK: - 资料头

    private var header: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(alignment: .center, spacing: 14) {
                AsyncImage(url: model.profile?.faceURL ?? fallbackAvatarURL) { phase in
                    if case .success(let image) = phase {
                        image.resizable().scaledToFill()
                    } else {
                        Image(systemName: "person.crop.circle.fill")
                            .resizable()
                            .foregroundStyle(Color.secondary.opacity(0.45))
                    }
                }
                .frame(width: 64, height: 64)
                .clipShape(Circle())
                .accessibilityIdentifier("userSpaceAvatar")

                VStack(alignment: .leading, spacing: 5) {
                    HStack(spacing: 6) {
                        Text(displayName.isEmpty ? "未知用户" : displayName)
                            .font(.title3.weight(.bold))
                            .lineLimit(1)
                        if let level = model.profile?.level, level > 0 {
                            Text("LV\(level)")
                                .font(.caption2.weight(.bold))
                                .foregroundStyle(.white)
                                .padding(.horizontal, 5)
                                .padding(.vertical, 2)
                                .background(theme.accent, in: RoundedRectangle(cornerRadius: 4, style: .continuous))
                        }
                    }
                    HStack(spacing: 14) {
                        statItem(title: "投稿", value: model.profile?.archiveCount ?? Int64(model.videos.count))
                        statItem(title: "粉丝", value: model.profile?.fans ?? 0)
                    }
                }
                Spacer(minLength: 0)
            }
            if let sign = model.profile?.sign, !sign.isEmpty {
                Text(sign)
                    .font(.footnote)
                    .foregroundStyle(.secondary)
                    .lineLimit(3)
            }
        }
    }

    private func statItem(title: String, value: Int64) -> some View {
        HStack(spacing: 4) {
            Text(BiliFormat.count(value))
                .font(.footnote.weight(.semibold).monospacedDigit())
            Text(title)
                .font(.caption)
                .foregroundStyle(.secondary)
        }
    }

    @ViewBuilder
    private var videosFooter: some View {
        if model.videosLoading {
            HStack {
                Spacer()
                ProgressView()
                Spacer()
            }
            .padding(.vertical, 12)
        } else if let error = model.videosError {
            VStack(spacing: 6) {
                Text(error)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)
                Button("重试") {
                    Task { await model.loadMore() }
                }
                .font(.footnote)
            }
            .frame(maxWidth: .infinity)
            .padding(.vertical, 12)
        } else if model.hasMore {
            Button {
                Task { await model.loadMore() }
            } label: {
                Text("加载更多视频")
                    .font(.footnote.weight(.medium))
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 12)
            }
        } else {
            Text("没有更多视频了")
                .font(.caption)
                .foregroundStyle(.tertiary)
                .frame(maxWidth: .infinity)
                .padding(.vertical, 14)
        }
    }

    @ViewBuilder
    private var dynamicsFooter: some View {
        if model.dynamicsLoading {
            HStack {
                Spacer()
                ProgressView()
                Spacer()
            }
            .padding(.vertical, 12)
        } else if let error = model.dynamicsError {
            VStack(spacing: 6) {
                Text(error)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)
                Button("重试") {
                    Task { await model.loadMoreDynamics() }
                }
                .font(.footnote)
            }
            .frame(maxWidth: .infinity)
            .padding(.vertical, 12)
        } else if model.dynamicsHasMore {
            Button {
                Task { await model.loadMoreDynamics() }
            } label: {
                Text("加载更多动态")
                    .font(.footnote.weight(.medium))
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 12)
            }
        } else {
            Text("没有更多动态了")
                .font(.caption)
                .foregroundStyle(.tertiary)
                .frame(maxWidth: .infinity)
                .padding(.vertical, 14)
        }
    }
}
