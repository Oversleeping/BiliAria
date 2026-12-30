import SwiftUI

struct SearchPage: View {
    private let client: BiliClient
    private let initialQuery: String?
    private let prefillQuery: String?
    @State private var model: SearchModel
    @FocusState private var searchFocused: Bool

    init(
        client: BiliClient,
        initialQuery: String? = nil,
        prefillQuery: String? = nil,
        historyStore: SearchHistoryStore = .shared
    ) {
        self.client = client
        self.initialQuery = initialQuery
        self.prefillQuery = prefillQuery
        _model = State(initialValue: SearchModel(client: client, historyStore: historyStore))
    }

    var body: some View {
        VStack(spacing: 0) {
            searchBar
            Divider()
            content
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .navigationTitle("搜索")
        .navigationBarTitleDisplayMode(.inline)
        .task {
            await model.loadLanding()
            if let initialQuery, !initialQuery.isEmpty, model.submittedKeyword == nil {
                model.submit(initialQuery)
            } else if let prefillQuery, !prefillQuery.isEmpty, model.submittedKeyword == nil, model.query.isEmpty {
                model.queryChanged(prefillQuery)
            }
        }
    }

    // MARK: - 搜索栏

    private var searchBar: some View {
        HStack(spacing: 10) {
            HStack(spacing: 6) {
                Image(systemName: "magnifyingglass")
                    .foregroundStyle(.secondary)
                TextField(
                    "搜索视频、UP 主",
                    text: Binding(
                        get: { model.query },
                        set: { model.queryChanged($0) }
                    )
                )
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()
                .submitLabel(.search)
                .focused($searchFocused)
                .onSubmit {
                    submit(model.query)
                }
                if !model.query.isEmpty {
                    Button {
                        model.queryChanged("")
                    } label: {
                        Image(systemName: "xmark.circle.fill")
                            .foregroundStyle(.secondary)
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("清空搜索词")
                }
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 8)
            .background(Color.secondary.opacity(0.12), in: RoundedRectangle(cornerRadius: 10, style: .continuous))

            Button("搜索") {
                submit(model.query)
            }
            .font(.subheadline.weight(.medium))
            .disabled(model.query.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 8)
    }

    private func submit(_ keyword: String) {
        searchFocused = false
        model.submit(keyword)
    }

    // MARK: - 内容区

    @ViewBuilder
    private var content: some View {
        if model.showingResults {
            resultsContent
        } else if !model.suggestions.isEmpty {
            suggestionList
        } else {
            landingContent
        }
    }

    private var suggestionList: some View {
        List(model.suggestions) { suggestion in
            Button {
                submit(suggestion.term)
            } label: {
                HStack(spacing: 10) {
                    Image(systemName: "magnifyingglass")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                    Text(suggestion.term)
                        .font(.subheadline)
                        .foregroundStyle(.primary)
                        .lineLimit(1)
                    Spacer()
                    Image(systemName: "arrow.up.left")
                        .font(.caption2)
                        .foregroundStyle(.tertiary)
                }
                .padding(.vertical, 3)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
        }
        .listStyle(.plain)
    }

    private var landingContent: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 22) {
                if !model.history.isEmpty {
                    historySection
                }
                hotSection
            }
            .padding(16)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    private var historySection: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text("搜索历史")
                    .font(.subheadline.weight(.semibold))
                Spacer()
                Button("清空") {
                    model.clearHistory()
                }
                .font(.footnote)
                .foregroundStyle(.secondary)
            }
            LazyVGrid(
                columns: [GridItem(.adaptive(minimum: 96), spacing: 8, alignment: .leading)],
                alignment: .leading,
                spacing: 8
            ) {
                ForEach(model.history, id: \.self) { keyword in
                    Button {
                        submit(keyword)
                    } label: {
                        Text(keyword)
                            .font(.footnote)
                            .lineLimit(1)
                            .foregroundStyle(.primary)
                            .padding(.horizontal, 10)
                            .padding(.vertical, 6)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .background(Color.secondary.opacity(0.1), in: Capsule())
                    }
                    .buttonStyle(.plain)
                    .contextMenu {
                        Button("删除", role: .destructive) {
                            model.removeHistory(keyword)
                        }
                    }
                }
            }
        }
    }

    private var hotSection: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text("bilibili 热搜")
                .font(.subheadline.weight(.semibold))
                .padding(.bottom, 4)
            if model.isLoadingHot {
                ProgressView()
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 24)
            } else if model.hotSearches.isEmpty {
                Text("热搜加载失败，下拉刷新或搜索关键词")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
                    .padding(.vertical, 12)
            } else {
                ForEach(Array(model.hotSearches.prefix(15).enumerated()), id: \.element.id) { index, item in
                    Button {
                        submit(item.keyword)
                    } label: {
                        HStack(spacing: 10) {
                            Text("\(index + 1)")
                                .font(.subheadline.weight(.bold).monospacedDigit())
                                .foregroundStyle(hotRankColor(index))
                                .frame(width: 22, alignment: .leading)
                            Text(item.keyword)
                                .font(.subheadline)
                                .foregroundStyle(.primary)
                                .lineLimit(1)
                            Spacer()
                            if let heat = item.heatScore, heat > 0 {
                                Text(BiliFormat.count(heat))
                                    .font(.caption2.monospacedDigit())
                                    .foregroundStyle(.tertiary)
                            }
                        }
                        .padding(.vertical, 8)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                }
            }
        }
    }

    private func hotRankColor(_ index: Int) -> Color {
        switch index {
        case 0: return .red
        case 1: return .orange
        case 2: return .yellow
        default: return .secondary
        }
    }

    @ViewBuilder
    private var resultsContent: some View {
        switch model.resultsState {
        case .idle, .loading:
            VStack(spacing: 10) {
                ProgressView()
                Text("正在搜索「\(model.submittedKeyword ?? "")」…")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        case .failed(let message):
            ContentUnavailableView {
                Label("搜索失败", systemImage: "exclamationmark.triangle")
            } description: {
                Text(message)
            } actions: {
                Button("重试") { model.retry() }
                    .buttonStyle(.borderedProminent)
            }
        case .loaded:
            if model.results.isEmpty {
                ContentUnavailableView {
                    Label("没有找到相关视频", systemImage: "magnifyingglass")
                } description: {
                    Text("换个关键词试试")
                }
            } else {
                resultsList
            }
        }
    }

    private var resultsList: some View {
        List {
            if model.totalCount > 0 {
                Text("共找到约 \(BiliFormat.count(Int64(model.totalCount))) 个相关视频")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .listRowSeparator(.hidden)
            }
            ForEach(model.results) { video in
                NavigationLink {
                    PlayerPage(client: client, bvid: video.bvid, title: video.title)
                } label: {
                    SearchVideoRow(video: video)
                }
                .listRowInsets(EdgeInsets(top: 8, leading: 12, bottom: 8, trailing: 12))
                .onAppear {
                    if video.id == model.results.last?.id {
                        Task { await model.loadMore() }
                    }
                }
            }
            resultsFooter
                .listRowSeparator(.hidden)
        }
        .listStyle(.plain)
    }

    @ViewBuilder
    private var resultsFooter: some View {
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
            Text("没有更多结果了")
                .font(.caption)
                .foregroundStyle(.tertiary)
                .frame(maxWidth: .infinity)
                .padding(.vertical, 10)
        }
    }
}

struct SearchVideoRow: View {
    let video: SearchVideo

    var body: some View {
        HStack(alignment: .top, spacing: 10) {
            ZStack(alignment: .bottomTrailing) {
                AsyncImage(url: video.coverURL) { phase in
                    if case .success(let image) = phase {
                        image.resizable().scaledToFill()
                    } else {
                        Color.secondary.opacity(0.15)
                    }
                }
                .frame(width: 140, height: 84)
                .clipShape(RoundedRectangle(cornerRadius: 6, style: .continuous))

                if video.durationSeconds > 0 {
                    Text(BiliFormat.duration(seconds: video.durationSeconds))
                        .font(.caption2.monospacedDigit())
                        .foregroundStyle(.white)
                        .padding(.horizontal, 5)
                        .padding(.vertical, 2)
                        .background(.black.opacity(0.65), in: RoundedRectangle(cornerRadius: 3, style: .continuous))
                        .padding(4)
                }
            }

            VStack(alignment: .leading, spacing: 5) {
                Text(video.title)
                    .font(.subheadline.weight(.medium))
                    .lineLimit(2)
                    .multilineTextAlignment(.leading)
                HStack(spacing: 4) {
                    Image(systemName: "person")
                        .font(.caption2)
                    Text(video.author)
                        .lineLimit(1)
                }
                .font(.caption)
                .foregroundStyle(.secondary)
                HStack(spacing: 10) {
                    Label(BiliFormat.count(video.playCount), systemImage: "play.square")
                    Label(BiliFormat.count(video.danmakuCount), systemImage: "text.bubble")
                }
                .font(.caption2)
                .foregroundStyle(.secondary)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }
}
