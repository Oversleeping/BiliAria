import SwiftUI

/// 直播推荐 2 列网格（不带导航容器，供「主页」分段与独立直播标签页复用）。
struct LiveFeedContent: View {
    @Environment(\.horizontalSizeClass) private var sizeClass
    let model: LiveListModel
    @Binding var chromeHidden: Bool
    let onOpenRoom: (LiveRoom) -> Void

    init(model: LiveListModel, chromeHidden: Binding<Bool>, onOpenRoom: @escaping (LiveRoom) -> Void) {
        self.model = model
        self._chromeHidden = chromeHidden
        self.onOpenRoom = onOpenRoom
    }

    private var columns: [GridItem] {
        if sizeClass == .regular {
            return [GridItem(.adaptive(minimum: 220), spacing: 12)]
        }
        return [
            GridItem(.flexible(), spacing: 12),
            GridItem(.flexible(), spacing: 12),
        ]
    }

    var body: some View {
        Group {
            switch model.state {
            case .idle, .loading:
                LiveGridSkeletonView()
            case .failed(let message):
                ContentUnavailableView {
                    Label("直播加载失败", systemImage: "wifi.exclamationmark")
                } description: {
                    Text(message)
                } actions: {
                    Button("重试") {
                        Task { await model.reload() }
                    }
                    .buttonStyle(.borderedProminent)
                }
            case .loaded:
                if model.rooms.isEmpty {
                    ContentUnavailableView {
                        Label("暂时没有直播", systemImage: "tv")
                    } description: {
                        Text("稍后再来看看吧")
                    }
                } else {
                    grid
                }
            }
        }
        .task { await model.loadIfNeeded() }
    }

    private var grid: some View {
        ScrollView {
            LazyVGrid(columns: columns, alignment: .leading, spacing: 18) {
                ForEach(model.rooms) { room in
                    Button {
                        onOpenRoom(room)
                    } label: {
                        LiveRoomCard(room: room)
                    }
                    .buttonStyle(.plain)
                    .onAppear {
                        if room.id == model.rooms.last?.id {
                            Task { await model.loadMore() }
                        }
                    }
                }
            }
            .padding(.horizontal, 12)
            .padding(.top, 6)

            footer
        }
        .refreshable { await model.reload() }
        .hideChromeOnScroll($chromeHidden)
    }

    @ViewBuilder
    private var footer: some View {
        if model.isLoadingMore {
            ProgressView()
                .padding(.vertical, 14)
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
            .padding(.vertical, 12)
        } else if model.hasMore {
            Button {
                Task { await model.loadMore() }
            } label: {
                Text("加载更多")
                    .font(.footnote.weight(.medium))
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 12)
            }
        } else {
            Text("没有更多直播了")
                .font(.caption)
                .foregroundStyle(.tertiary)
                .frame(maxWidth: .infinity)
                .padding(.vertical, 14)
        }
    }
}

private struct LiveRoomCard: View {
    @Environment(ThemeStore.self) private var theme
    let room: LiveRoom

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            ZStack(alignment: .topLeading) {
                Color.clear
                    .frame(height: 104)
                    .frame(maxWidth: .infinity)
                    .overlay {
                        AsyncImage(url: room.coverURL ?? room.keyframeURL) { phase in
                            if case .success(let image) = phase {
                                image
                                    .resizable()
                                    .scaledToFill()
                            } else {
                                Color.secondary.opacity(0.14)
                                    .overlay {
                                        Image(systemName: "tv")
                                            .font(.title3)
                                            .foregroundStyle(.secondary)
                                    }
                            }
                        }
                    }
                    .clipped()
                    .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))

                HStack(spacing: 4) {
                    Circle()
                        .fill(theme.accent)
                        .frame(width: 5, height: 5)
                    Text("直播中")
                        .font(.caption2.weight(.semibold))
                        .foregroundStyle(.white)
                }
                .padding(.horizontal, 7)
                .padding(.vertical, 4)
                .background(.black.opacity(0.55), in: Capsule())
                .padding(6)

                if room.online > 0 {
                    HStack(spacing: 3) {
                        Image(systemName: "person.2.fill")
                            .font(.system(size: 9, weight: .semibold))
                        Text(BiliFormat.count(room.online))
                            .font(.caption2.weight(.medium))
                            .monospacedDigit()
                    }
                    .foregroundStyle(.white)
                    .padding(.horizontal, 7)
                    .padding(.vertical, 4)
                    .background(.black.opacity(0.55), in: Capsule())
                    .padding(6)
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottomTrailing)
                }
            }

            Text(room.title)
                .font(.footnote.weight(.semibold))
                .lineLimit(2)
                .multilineTextAlignment(.leading)
                .foregroundStyle(.primary)
                .frame(maxWidth: .infinity, alignment: .leading)

            HStack(spacing: 4) {
                Text(room.uname)
                    .font(.caption2)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                if !room.areaName.isEmpty {
                    Text("·")
                        .font(.caption2)
                        .foregroundStyle(.tertiary)
                    Text(room.areaName)
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .contentShape(Rectangle())
    }
}

/// 直播网格骨架：两列封面块 + 标题条。
private struct LiveGridSkeletonView: View {
    private let columns = [
        GridItem(.flexible(), spacing: 12),
        GridItem(.flexible(), spacing: 12),
    ]

    var body: some View {
        ScrollView {
            LazyVGrid(columns: columns, alignment: .leading, spacing: 18) {
                ForEach(0..<6, id: \.self) { _ in
                    VStack(alignment: .leading, spacing: 7) {
                        SkeletonBlock(height: 104, cornerRadius: 12)
                        SkeletonBlock(height: 11)
                        SkeletonBlock(height: 11)
                            .padding(.trailing, 44)
                        SkeletonBlock(height: 9)
                            .padding(.trailing, 70)
                    }
                }
            }
            .padding(.horizontal, 12)
            .padding(.top, 6)
        }
        .skeletonPulse()
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}

/// 独立「直播」标签页（可在设置中开启）。
struct LivePage: View {
    private let client: BiliClient
    @State private var model: LiveListModel
    @State private var selectedRoom: LiveRoom?
    @State private var chromeHidden = false

    init(client: BiliClient) {
        self.client = client
        _model = State(initialValue: LiveListModel(client: client))
    }

    var body: some View {
        NavigationStack {
            LiveFeedContent(model: model, chromeHidden: $chromeHidden) { room in
                selectedRoom = room
            }
            .navigationTitle("直播")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar(chromeHidden ? .hidden : .visible, for: .navigationBar)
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
        }
    }
}
