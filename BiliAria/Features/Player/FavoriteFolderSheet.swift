import SwiftUI

/// 收藏夹选择：点击收藏夹即加入/移出，仅影响所选收藏夹。
struct FavoriteFolderSheet: View {
    @Environment(ThemeStore.self) private var theme
    let client: BiliClient
    let aid: Int64
    let onStateChanged: (Bool) -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var folders: [FavoriteFolder] = []
    @State private var isLoading = true
    @State private var loadError: String?
    @State private var actionError: String?
    @State private var busyFolderID: Int64?

    var body: some View {
        NavigationStack {
            Group {
                if isLoading {
                    ProgressView("加载收藏夹…")
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                } else if let loadError {
                    ContentUnavailableView {
                        Label("加载失败", systemImage: "exclamationmark.triangle")
                    } description: {
                        Text(loadError)
                    } actions: {
                        Button("重试") {
                            Task { await load() }
                        }
                        .buttonStyle(.borderedProminent)
                    }
                } else if folders.isEmpty {
                    ContentUnavailableView {
                        Label("还没有收藏夹", systemImage: "star")
                    } description: {
                        Text("请先在 B 站创建收藏夹")
                    }
                } else {
                    List(folders) { folder in
                        Button {
                            Task { await toggle(folder) }
                        } label: {
                            HStack(spacing: 10) {
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(folder.title)
                                        .font(.subheadline.weight(.medium))
                                    if let count = folder.mediaCount {
                                        Text("\(count) 个内容")
                                            .font(.caption)
                                            .foregroundStyle(.secondary)
                                    }
                                }
                                Spacer()
                                if busyFolderID == folder.id {
                                    ProgressView()
                                } else if folder.favState {
                                    Image(systemName: "checkmark.circle.fill")
                                        .foregroundStyle(theme.accent)
                                } else {
                                    Image(systemName: "plus.circle")
                                        .foregroundStyle(.secondary)
                                }
                            }
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .disabled(busyFolderID != nil)
                    }
                    .listStyle(.plain)
                }
            }
            .navigationTitle("收藏到")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("关闭") { dismiss() }
                }
            }
        }
        .presentationDetents([.medium, .large])
        .task { await load() }
        .alert("操作失败", isPresented: Binding(
            get: { actionError != nil },
            set: { if !$0 { actionError = nil } }
        )) {
            Button("好", role: .cancel) { actionError = nil }
        } message: {
            Text(actionError ?? "")
        }
    }

    private func load() async {
        isLoading = true
        loadError = nil
        do {
            guard let user = await client.currentUser() else {
                throw BiliAPIError.notLoggedIn
            }
            folders = try await client.favoriteFolders(mid: user.mid, aid: aid)
        } catch {
            loadError = error.localizedDescription
        }
        isLoading = false
    }

    private func toggle(_ folder: FavoriteFolder) async {
        guard busyFolderID == nil else { return }
        busyFolderID = folder.id
        actionError = nil
        do {
            let adding = !folder.favState
            try await client.setFavorite(aid: aid, folderIDs: [folder.id], add: adding)
            if let index = folders.firstIndex(where: { $0.id == folder.id }) {
                let old = folders[index]
                folders[index] = FavoriteFolder(
                    id: old.id,
                    title: old.title,
                    favState: adding,
                    mediaCount: old.mediaCount
                )
            }
            onStateChanged(folders.contains(where: { $0.favState }))
        } catch {
            actionError = error.localizedDescription
        }
        busyFolderID = nil
    }
}
