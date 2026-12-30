import SwiftUI

struct HistoryPage: View {
    private let client: BiliClient
    private let store: WatchHistoryStore
    @State private var items: [WatchHistoryItem] = []

    init(client: BiliClient, store: WatchHistoryStore = .shared) {
        self.client = client
        self.store = store
    }

    var body: some View {
        Group {
            if items.isEmpty {
                ContentUnavailableView {
                    Label("还没有观看记录", systemImage: "clock.arrow.circlepath")
                } description: {
                    Text("看过的视频会出现在这里，并自动续播")
                }
            } else {
                List {
                    ForEach(items) { item in
                        NavigationLink {
                            PlayerPage(client: client, bvid: item.bvid, title: item.title, initialCID: item.cid)
                        } label: {
                            row(item)
                        }
                    }
                    .onDelete { offsets in
                        for index in offsets {
                            store.remove(items[index])
                        }
                        items = store.items
                    }
                }
                .listStyle(.plain)
            }
        }
        .navigationTitle("观看历史")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            if !items.isEmpty {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("清空", role: .destructive) {
                        store.clear()
                        items = store.items
                    }
                }
            }
        }
        .onAppear { items = store.items }
    }

    private func row(_ item: WatchHistoryItem) -> some View {
        VStack(alignment: .leading, spacing: 5) {
            Text(item.title)
                .font(.subheadline.weight(.medium))
                .lineLimit(2)
            if let partTitle = item.partTitle, !partTitle.isEmpty {
                Text(partTitle)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }
            if item.isFinished {
                Text("已看完")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            } else if item.duration > 0 {
                let fraction = min(max(item.progress / item.duration, 0), 1)
                HStack(spacing: 8) {
                    ProgressView(value: fraction)
                        .frame(width: 130)
                    Text("看到 \(Self.timeText(item.progress)) / \(Self.timeText(item.duration))")
                        .font(.caption.monospacedDigit())
                        .foregroundStyle(.secondary)
                }
            }
            Text(RelativeTime.string(from: item.updatedAt))
                .font(.caption2)
                .foregroundStyle(.tertiary)
        }
        .padding(.vertical, 2)
    }

    private static func timeText(_ seconds: Double) -> String {
        guard seconds.isFinite, seconds >= 0 else { return "0:00" }
        let total = Int(seconds)
        let hours = total / 3600
        let minutes = (total % 3600) / 60
        let secs = total % 60
        return hours > 0
            ? String(format: "%d:%02d:%02d", hours, minutes, secs)
            : String(format: "%d:%02d", minutes, secs)
    }
}
