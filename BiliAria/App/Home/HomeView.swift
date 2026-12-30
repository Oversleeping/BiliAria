import SwiftUI

enum HomeSegment: String, CaseIterable, Identifiable {
    case recommend = "推荐"
    case popular = "热门"
    case discover = "发现"
    case live = "直播"

    var id: String { rawValue }
}

/// 主页：顶部在 推荐 / 热门 / 发现 / 直播 之间切换；向下滚动时隐藏导航栏与顶部分段，专注内容。
struct HomeView: View {
    private let client: BiliClient
    @Environment(\.horizontalSizeClass) private var sizeClass
    @State private var segment: HomeSegment = .recommend
    @State private var homeModel: HomeFeedModel
    @State private var popularModel: PopularModel
    @State private var rankingModel: RankingModel
    @State private var liveModel: LiveListModel
    @State private var selectedVideo: BiliVideo?
    @State private var selectedRoom: LiveRoom?
    @State private var chromeHidden = false

    init(client: BiliClient) {
        self.client = client
        _homeModel = State(initialValue: HomeFeedModel(client: client))
        _popularModel = State(initialValue: PopularModel(client: client))
        _rankingModel = State(initialValue: RankingModel(client: client, rid: 0))
        _liveModel = State(initialValue: LiveListModel(client: client))
    }

    var body: some View {
        NavigationStack {
            VStack(spacing: 0) {
                if !chromeHidden {
                    Picker("内容", selection: $segment) {
                        ForEach(HomeSegment.allCases) { item in
                            Text(item.rawValue).tag(item)
                        }
                    }
                    .pickerStyle(.segmented)
                    .frame(maxWidth: sizeClass == .regular ? 480 : .infinity)
                    .padding(.horizontal, sizeClass == .regular ? 0 : 16)
                    .padding(.top, 4)
                    .padding(.bottom, 8)
                    .transition(.move(edge: .top).combined(with: .opacity))
                }

                segmentContent
            }
            .navigationTitle("主页")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar(chromeHidden ? .hidden : .visible, for: .navigationBar)
            .navigationDestination(item: $selectedVideo) { video in
                PlayerPage(client: client, bvid: video.bvid, title: video.title, initialCID: video.cid > 0 ? video.cid : nil)
            }
            .navigationDestination(item: $selectedRoom) { room in
                LiveRoomPage(client: client, room: room)
            }
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    NavigationLink {
                        AccountPage(client: client)
                    } label: {
                        Image(systemName: "person.crop.circle")
                    }
                    .accessibilityLabel("账号")
                }
                ToolbarItem(placement: .topBarTrailing) {
                    NavigationLink {
                        SearchPage(client: client)
                    } label: {
                        Image(systemName: "magnifyingglass")
                    }
                    .accessibilityLabel("搜索")
                }
            }
            .onChange(of: segment) { _, _ in
                if chromeHidden {
                    withAnimation(.snappy(duration: 0.25)) { chromeHidden = false }
                }
            }
            .task { await homeModel.loadIfNeeded() }
            .task {
                let env = ProcessInfo.processInfo.environment
                if let raw = env["BILIARIA_LAUNCH_HOME_SEGMENT"],
                   let target = HomeSegment(rawValue: raw), target != segment {
                    segment = target
                }
                if env["BILIARIA_LAUNCH_LIVE_FIRST"] == "1", selectedRoom == nil {
                    // 调试入口：切到直播分段并自动进入第一个直播间
                    segment = .live
                    for _ in 0..<40 {
                        if let first = liveModel.rooms.first {
                            selectedRoom = first
                            break
                        }
                        try? await Task.sleep(for: .milliseconds(250))
                    }
                }
                if env["BILIARIA_LAUNCH_FORCE_CHROME_HIDDEN"] == "1", segment == .recommend {
                    try? await Task.sleep(for: .seconds(3))
                    withAnimation(.snappy(duration: 0.25)) { chromeHidden = true }
                }
            }
        }
    }

    @ViewBuilder
    private var segmentContent: some View {
        switch segment {
        case .recommend:
            recommendContent
        case .popular:
            PopularFeedContent(model: popularModel, chromeHidden: $chromeHidden) { video in
                selectedVideo = video
            }
        case .discover:
            DiscoverContent(client: client, rankingModel: rankingModel, chromeHidden: $chromeHidden) { video in
                selectedVideo = video
            }
        case .live:
            LiveFeedContent(model: liveModel, chromeHidden: $chromeHidden) { room in
                selectedRoom = room
            }
        }
    }

    @ViewBuilder
    private var recommendContent: some View {
        switch homeModel.state {
        case .idle, .loading:
            FeedSkeletonView()
        case .failed(let message):
            ContentUnavailableView {
                Label("加载失败", systemImage: "wifi.exclamationmark")
            } description: {
                Text(message)
            } actions: {
                Button("重试") {
                    Task { await homeModel.reload() }
                }
                .buttonStyle(.borderedProminent)
            }
        case .loaded:
            ScrollViewReader { proxy in
                Group {
                    if sizeClass == .regular {
                        recommendGrid
                    } else {
                        recommendList
                    }
                }
                .task(id: homeModel.videos.count) {
                    let env = ProcessInfo.processInfo.environment
                    guard env["BILIARIA_LAUNCH_HOME_SCROLL"] == "1", homeModel.videos.count > 6 else { return }
                    try? await Task.sleep(for: .seconds(2))
                    withAnimation(.easeInOut(duration: 0.45)) {
                        proxy.scrollTo(homeModel.videos[5].id, anchor: .top)
                    }
                }
            }
        }
    }

    private var recommendList: some View {
        List {
            ForEach(homeModel.videos) { video in
                Button {
                    selectedVideo = video
                } label: {
                    VideoRow(video: video)
                }
                .buttonStyle(.plain)
                .listRowInsets(EdgeInsets(top: 10, leading: FeedMetrics.rowLeading, bottom: 10, trailing: 12))
                .alignmentGuide(.listRowSeparatorLeading) { _ in FeedMetrics.separatorLeading }
                .id(video.id)
                .onAppear {
                    if video.id == homeModel.videos.last?.id {
                        Task { await homeModel.loadMore() }
                    }
                }
            }
            recommendFooter
                .listRowSeparator(.hidden)
        }
        .listStyle(.plain)
        .refreshable { await homeModel.reload() }
        .hideChromeOnScroll($chromeHidden)
    }

    private var recommendGrid: some View {
        ScrollView {
            LazyVGrid(
                columns: [GridItem(.adaptive(minimum: AdaptiveMetrics.gridCardMinWidth), spacing: 16)],
                alignment: .leading,
                spacing: 18
            ) {
                ForEach(homeModel.videos) { video in
                    Button {
                        selectedVideo = video
                    } label: {
                        VideoGridCard(video: video)
                    }
                    .buttonStyle(.plain)
                    .id(video.id)
                    .onAppear {
                        if video.id == homeModel.videos.last?.id {
                            Task { await homeModel.loadMore() }
                        }
                    }
                }
            }
            .padding(.horizontal, 20)
            .padding(.top, 8)
            recommendFooter
        }
        .refreshable { await homeModel.reload() }
        .hideChromeOnScroll($chromeHidden)
    }

    @ViewBuilder
    private var recommendFooter: some View {
        if homeModel.isLoadingMore {
            HStack {
                Spacer()
                ProgressView()
                Spacer()
            }
            .padding(.vertical, 12)
        } else if let error = homeModel.loadMoreError {
            VStack(spacing: 6) {
                Text(error)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)
                Button("重试") {
                    Task { await homeModel.loadMore() }
                }
                .font(.footnote)
            }
            .frame(maxWidth: .infinity)
            .padding(.vertical, 12)
        } else if homeModel.hasMore {
            HStack(spacing: 8) {
                ProgressView()
                Text("加载新推荐…")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            .frame(maxWidth: .infinity)
            .padding(.vertical, 14)
        } else {
            Text("没有更多推荐了")
                .font(.caption)
                .foregroundStyle(.tertiary)
                .frame(maxWidth: .infinity)
                .padding(.vertical, 14)
        }
    }
}
