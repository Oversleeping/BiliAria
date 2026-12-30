import SwiftUI

/// 我的收藏：收藏夹列表。
struct FavoritesPage: View {
    private let client: BiliClient
    @State private var model: FavoritesModel
    @State private var folderTarget: FavoriteFolder?

    init(client: BiliClient) {
        self.client = client
        _model = State(initialValue: FavoritesModel(client: client))
    }

    var body: some View {
        Group {
            if model.isLoading && model.folders.isEmpty {
                ProgressView("加载收藏夹…")
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else if model.requiresLogin {
                ContentUnavailableView {
                    Label("登录后查看收藏", systemImage: "star")
                } description: {
                    Text("在「我的」扫码登录后可查看收藏夹")
                }
            } else if let message = model.errorMessage, model.folders.isEmpty {
                ContentUnavailableView {
                    Label("加载失败", systemImage: "exclamationmark.triangle")
                } description: {
                    Text(message)
                } actions: {
                    Button("重试") {
                        Task { await model.reload() }
                    }
                    .buttonStyle(.borderedProminent)
                }
            } else if model.folders.isEmpty {
                ContentUnavailableView("还没有收藏夹", systemImage: "star")
            } else {
                List(model.folders) { folder in
                    Button {
                        folderTarget = folder
                    } label: {
                        HStack(spacing: 12) {
                            Image(systemName: "star.fill")
                                .font(.subheadline)
                                .foregroundStyle(.orange)
                                .frame(width: 28)
                            VStack(alignment: .leading, spacing: 2) {
                                Text(folder.title)
                                    .font(.subheadline.weight(.medium))
                                    .foregroundStyle(.primary)
                                if let count = folder.mediaCount {
                                    Text("\(count) 个内容")
                                        .font(.caption)
                                        .foregroundStyle(.secondary)
                                }
                            }
                            Spacer(minLength: 0)
                            Image(systemName: "chevron.right")
                                .font(.caption.weight(.semibold))
                                .foregroundStyle(.tertiary)
                        }
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                }
                .listStyle(.plain)
                .refreshable { await model.reload() }
            }
        }
        .navigationTitle("我的收藏")
        .navigationBarTitleDisplayMode(.inline)
        .navigationDestination(item: $folderTarget) { folder in
            FavoriteFolderDetailPage(client: client, folder: folder)
        }
        .task {
            await model.loadIfNeeded()
            if ProcessInfo.processInfo.environment["BILIARIA_LAUNCH_FAVORITE_FIRST"] == "1", folderTarget == nil {
                try? await Task.sleep(for: .seconds(1))
                folderTarget = model.folders.first
            }
        }
    }
}

/// 单个收藏夹内的视频列表。
struct FavoriteFolderDetailPage: View {
    let client: BiliClient
    let folder: FavoriteFolder
    @State private var model: FavoriteFolderVideosModel
    @State private var selectedVideo: BiliVideo?

    init(client: BiliClient, folder: FavoriteFolder) {
        self.client = client
        self.folder = folder
        _model = State(initialValue: FavoriteFolderVideosModel(client: client, mediaID: folder.id))
    }

    var body: some View {
        Group {
            if model.videos.isEmpty {
                if model.isLoading {
                    FeedSkeletonView()
                } else if let message = model.errorMessage {
                    ContentUnavailableView {
                        Label("加载失败", systemImage: "exclamationmark.triangle")
                    } description: {
                        Text(message)
                    } actions: {
                        Button("重试") {
                            Task { await model.reload() }
                        }
                        .buttonStyle(.borderedProminent)
                    }
                } else {
                    ContentUnavailableView("收藏夹是空的", systemImage: "star")
                }
            } else {
                List {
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
                    footer
                        .listRowSeparator(.hidden)
                }
                .listStyle(.plain)
                .refreshable { await model.reload() }
            }
        }
        .navigationTitle(folder.title)
        .navigationBarTitleDisplayMode(.inline)
        .navigationDestination(item: $selectedVideo) { video in
            PlayerPage(client: client, bvid: video.bvid, title: video.title, initialCID: video.cid > 0 ? video.cid : nil)
        }
        .task { await model.loadIfNeeded() }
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
