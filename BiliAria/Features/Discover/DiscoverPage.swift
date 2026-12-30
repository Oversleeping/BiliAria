import SwiftUI

/// 发现内容（分区网格 + 全站排行榜），供「主页」分段与独立发现标签页复用。
struct DiscoverContent: View {
    let client: BiliClient
    let rankingModel: RankingModel
    let onOpenVideo: (BiliVideo) -> Void
    @Binding var chromeHidden: Bool
    @Environment(ThemeStore.self) private var theme

    init(client: BiliClient, rankingModel: RankingModel, chromeHidden: Binding<Bool>, onOpenVideo: @escaping (BiliVideo) -> Void) {
        self.client = client
        self.rankingModel = rankingModel
        self._chromeHidden = chromeHidden
        self.onOpenVideo = onOpenVideo
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 22) {
                regionSection
                rankingSection
            }
            .padding(.horizontal, 16)
            .padding(.top, 8)
            .padding(.bottom, 16)
            .readableWidth(AdaptiveMetrics.wideMaxWidth)
        }
        .hideChromeOnScroll($chromeHidden)
        .task { await rankingModel.loadIfNeeded() }
    }

    private var regionSection: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("分区")
                .font(.headline)
            LazyVGrid(
                columns: [GridItem(.adaptive(minimum: 82), spacing: 10)],
                spacing: 16
            ) {
                ForEach(VideoRegions.all) { region in
                    NavigationLink {
                        RankingListView(client: client, rid: region.id, title: region.name)
                    } label: {
                        VStack(spacing: 6) {
                            ZStack {
                                Circle()
                                    .fill(theme.accent.opacity(0.12))
                                    .frame(width: 46, height: 46)
                                Image(systemName: region.symbol)
                                    .font(.title3)
                                    .foregroundStyle(theme.accent)
                            }
                            Text(region.name)
                                .font(.caption)
                                .foregroundStyle(.primary)
                                .lineLimit(1)
                        }
                    }
                    .buttonStyle(.plain)
                }
            }
        }
    }

    private var rankingSection: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text("全站排行榜")
                    .font(.headline)
                Spacer()
                NavigationLink {
                    RankingListView(client: client, rid: 0, title: "全站排行榜")
                } label: {
                    Text("完整榜单")
                        .font(.footnote.weight(.medium))
                        .foregroundStyle(theme.accent)
                }
            }

            switch rankingModel.state {
            case .idle, .loading:
                RankingSkeletonView(rows: 4)
            case .failed(let message):
                VStack(spacing: 8) {
                    Text(message)
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                    Button("重试") {
                        Task { await rankingModel.reload() }
                    }
                    .buttonStyle(.bordered)
                }
                .frame(maxWidth: .infinity)
                .padding(.vertical, 16)
            case .loaded:
                if rankingModel.videos.isEmpty {
                    Text("暂无榜单数据")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 16)
                } else {
                    VStack(spacing: 0) {
                        ForEach(Array(rankingModel.videos.prefix(10).enumerated()), id: \.element.id) { index, video in
                            Button {
                                onOpenVideo(video)
                            } label: {
                                RankingRow(rank: index + 1, video: video)
                                    .padding(.vertical, 8)
                            }
                            .buttonStyle(.plain)
                            if index < min(rankingModel.videos.count, 10) - 1 {
                                Divider()
                                    .padding(.leading, RankingRow.separatorLeading)
                            }
                        }
                    }
                }
            }
        }
    }
}

/// 独立「发现」标签页（可在设置中开启）。
struct DiscoverPage: View {
    private let client: BiliClient
    @State private var rankingModel: RankingModel
    @State private var selectedVideo: BiliVideo?
    @State private var chromeHidden = false

    init(client: BiliClient) {
        self.client = client
        _rankingModel = State(initialValue: RankingModel(client: client, rid: 0))
    }

    var body: some View {
        NavigationStack {
            DiscoverContent(client: client, rankingModel: rankingModel, chromeHidden: $chromeHidden) { video in
                selectedVideo = video
            }
            .navigationTitle("发现")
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
            }
        }
    }
}

/// 分区榜单 / 全站榜单列表页。
struct RankingListView: View {
    private let client: BiliClient
    private let title: String
    @State private var model: RankingModel
    @State private var selectedVideo: BiliVideo?

    init(client: BiliClient, rid: Int, title: String) {
        self.client = client
        self.title = title
        _model = State(initialValue: RankingModel(client: client, rid: rid))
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
                if model.videos.isEmpty {
                    ContentUnavailableView("暂无榜单数据", systemImage: "list.number")
                } else {
                    List {
                        ForEach(Array(model.videos.enumerated()), id: \.element.id) { index, video in
                            Button {
                                selectedVideo = video
                            } label: {
                                RankingRow(rank: index + 1, video: video)
                            }
                            .buttonStyle(.plain)
                            .listRowInsets(EdgeInsets(top: 10, leading: 12, bottom: 10, trailing: 12))
                            .alignmentGuide(.listRowSeparatorLeading) { _ in RankingRow.separatorLeading }
                        }
                    }
                    .listStyle(.plain)
                    .refreshable { await model.reload() }
                }
            }
        }
        .navigationTitle(title)
        .navigationBarTitleDisplayMode(.inline)
        .navigationDestination(item: $selectedVideo) { video in
            PlayerPage(client: client, bvid: video.bvid, title: video.title, initialCID: video.cid > 0 ? video.cid : nil)
        }
        .task { await model.loadIfNeeded() }
    }
}

struct RankingRow: View {
    let rank: Int
    let video: BiliVideo

    /// 内容列起始缩进：名次 26 + 间距 8 + 封面 118 + 间距 8。
    static let separatorLeading: CGFloat = 160

    var body: some View {
        HStack(alignment: .center, spacing: 8) {
            Text("\(rank)")
                .font(.headline.weight(.bold).monospacedDigit())
                .foregroundStyle(rankColor)
                .frame(width: 26, alignment: .leading)

            ZStack(alignment: .bottomTrailing) {
                AsyncImage(url: video.coverURL) { phase in
                    if case .success(let image) = phase {
                        image.resizable().scaledToFill()
                    } else {
                        Color.secondary.opacity(0.15)
                    }
                }
                .frame(width: 118, height: 66)
                .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))

                VideoDurationBadge(text: video.durationText)
            }

            VStack(alignment: .leading, spacing: 3) {
                Text(video.title)
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(.primary)
                    .lineLimit(2)
                    .multilineTextAlignment(.leading)
                Text(video.ownerName)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                Text("\(video.viewText)播放 · \(BiliFormat.count(video.danmakuCount))弹幕")
                    .font(.caption2)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }
            Spacer(minLength: 0)
        }
        .contentShape(Rectangle())
    }

    private var rankColor: Color {
        switch rank {
        case 1: return .red
        case 2: return .orange
        case 3: return .yellow
        default: return .secondary
        }
    }
}
