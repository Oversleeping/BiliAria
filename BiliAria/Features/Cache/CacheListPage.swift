import SwiftUI

/// 「我的缓存」列表：展示已缓存视频（按清晰度），支持离线播放与删除。
struct CacheListPage: View {
    let client: BiliClient
    @State private var store = VideoCacheStore.shared

    var body: some View {
        Group {
            if store.items.isEmpty {
                ContentUnavailableView {
                    Label("还没有缓存", systemImage: "arrow.down.circle")
                } description: {
                    Text("在播放页点击「缓存」选择清晰度，离线也能看视频和弹幕")
                }
            } else {
                List {
                    Section {
                        ForEach(store.items) { item in
                            NavigationLink {
                                PlayerPage(
                                    client: client,
                                    bvid: item.bvid,
                                    title: item.title,
                                    initialCID: item.cid,
                                    cachedVideo: item
                                )
                            } label: {
                                CacheRow(item: item)
                            }
                            .swipeActions(edge: .trailing) {
                                Button(role: .destructive) {
                                    store.delete(id: item.id)
                                } label: {
                                    Label("删除", systemImage: "trash")
                                }
                            }
                        }
                        .onDelete { indexSet in
                            for index in indexSet {
                                guard store.items.indices.contains(index) else { continue }
                                store.delete(id: store.items[index].id)
                            }
                        }
                    } header: {
                        Text("共 \(store.items.count) 个缓存 · \(BiliFormat.bytes(store.totalBytes))")
                    } footer: {
                        Text("点击条目离线播放（含缓存弹幕）；左滑或点「编辑」可删除。")
                    }
                }
                .listStyle(.insetGrouped)
            }
        }
        .navigationTitle("我的缓存")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            if !store.items.isEmpty {
                ToolbarItem(placement: .topBarTrailing) {
                    EditButton()
                }
            }
        }
    }
}

private struct CacheRow: View {
    let item: CachedVideo

    var body: some View {
        HStack(alignment: .top, spacing: 10) {
            AsyncImage(url: item.coverURL.flatMap { URL(string: $0) }) { phase in
                switch phase {
                case .success(let image):
                    image.resizable().scaledToFill()
                default:
                    Color.secondary.opacity(0.12)
                }
            }
            .frame(width: 124, height: 70)
            .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))

            VStack(alignment: .leading, spacing: 4) {
                Text(item.title)
                    .font(.subheadline.weight(.semibold))
                    .lineLimit(2)
                    .multilineTextAlignment(.leading)
                Text("\(item.qualityTitle) · \(BiliFormat.bytes(item.totalBytes)) · 弹幕 \(item.danmakuCount) 条")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                Text(item.ownerName.isEmpty ? "离线缓存" : item.ownerName)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }
            Spacer(minLength: 0)
        }
        .padding(.vertical, 2)
    }
}
