import SwiftUI

/// 热门信息流内容（不带导航容器，供「主页」分段与独立热门标签页复用）。
struct PopularFeedContent: View {
    @Environment(\.horizontalSizeClass) private var sizeClass
    let model: PopularModel
    let onOpenVideo: (BiliVideo) -> Void
    @Binding var chromeHidden: Bool

    init(model: PopularModel, chromeHidden: Binding<Bool>, onOpenVideo: @escaping (BiliVideo) -> Void) {
        self.model = model
        self._chromeHidden = chromeHidden
        self.onOpenVideo = onOpenVideo
    }

    var body: some View {
        Group {
            switch model.state {
            case .idle, .loading:
                FeedSkeletonView()
            case .failed(let message):
                ContentUnavailableView {
                    Label("加载失败", systemImage: "wifi.exclamationmark")
                } description: {
                    Text(message)
                } actions: {
                    Button("重试") {
                        Task { await model.reload() }
                    }
                    .buttonStyle(.borderedProminent)
                }
            case .loaded:
                if sizeClass == .regular {
                    grid
                } else {
                    list
                }
            }
        }
        .task { await model.loadIfNeeded() }
    }

    private var list: some View {
        List {
            ForEach(model.videos) { video in
                Button {
                    onOpenVideo(video)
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
            footer
                .listRowSeparator(.hidden)
        }
        .listStyle(.plain)
        .refreshable { await model.reload() }
        .hideChromeOnScroll($chromeHidden)
    }

    private var grid: some View {
        ScrollView {
            LazyVGrid(
                columns: [GridItem(.adaptive(minimum: AdaptiveMetrics.gridCardMinWidth), spacing: 16)],
                alignment: .leading,
                spacing: 18
            ) {
                ForEach(model.videos) { video in
                    Button {
                        onOpenVideo(video)
                    } label: {
                        VideoGridCard(video: video)
                    }
                    .buttonStyle(.plain)
                    .onAppear {
                        if video.id == model.videos.last?.id {
                            Task { await model.loadMore() }
                        }
                    }
                }
            }
            .padding(.horizontal, 20)
            .padding(.top, 8)
            footer
        }
        .refreshable { await model.reload() }
        .hideChromeOnScroll($chromeHidden)
    }

    @ViewBuilder
    private var footer: some View {
        if model.isLoadingMore {
            HStack {
                Spacer()
                ProgressView()
                Spacer()
            }
            .padding(.vertical, 8)
        } else if let error = model.loadMoreError {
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
            .padding(.vertical, 8)
        } else if model.hasMore {
            Button {
                Task { await model.loadMore() }
            } label: {
                Text("加载更多")
                    .font(.footnote.weight(.medium))
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 10)
            }
        } else {
            Text("没有更多了")
                .font(.caption)
                .foregroundStyle(.tertiary)
                .frame(maxWidth: .infinity)
                .padding(.vertical, 10)
        }
    }
}

/// 独立「热门」标签页（可在设置中开启）。
struct PopularPage: View {
    private let client: BiliClient
    @State private var model: PopularModel
    @State private var selectedVideo: BiliVideo?
    @State private var chromeHidden = false

    init(client: BiliClient) {
        self.client = client
        _model = State(initialValue: PopularModel(client: client))
    }

    var body: some View {
        NavigationStack {
            PopularFeedContent(model: model, chromeHidden: $chromeHidden) { video in
                selectedVideo = video
            }
            .navigationTitle("热门")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar(chromeHidden ? .hidden : .visible, for: .navigationBar)
            .navigationDestination(item: $selectedVideo) { video in
                PlayerPage(client: client, bvid: video.bvid, title: video.title, initialCID: video.cid > 0 ? video.cid : nil)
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
        }
    }
}
