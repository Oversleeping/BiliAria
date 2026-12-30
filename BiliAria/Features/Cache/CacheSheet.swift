import SwiftUI

/// 播放页缓存面板：选择清晰度，下载视频/音频/弹幕，查看进度或删除已有缓存。
struct CacheSheet: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(ThemeStore.self) private var theme
    let model: PlayerModel
    @State private var store = VideoCacheStore.shared
    @State private var selectedQualityID = 0
    @State private var didInitSelection = false
    @State private var detent: PresentationDetent = .large

    private var options: [QualityOption] { model.qualityOptions }

    private var selectedOption: QualityOption? {
        options.first { $0.id == selectedQualityID } ?? options.first
    }

    private var selectedID: String? {
        selectedOption.map { VideoCacheStore.cacheID(bvid: model.bvid, cid: model.cid, qualityID: $0.id) }
    }

    private var cachedItem: CachedVideo? {
        guard let option = selectedOption else { return nil }
        return store.cachedItem(bvid: model.bvid, cid: model.cid, qualityID: option.id)
    }

    var body: some View {
        NavigationStack {
            Form {
                if model.isOfflinePlayback {
                    Section {
                        Label("正在离线播放缓存：\(model.qualityText)", systemImage: "arrow.down.circle.fill")
                            .foregroundStyle(.primary)
                    }
                }

                Section {
                    if options.isEmpty {
                        Label("当前视频暂无可选清晰度", systemImage: "exclamationmark.triangle")
                            .foregroundStyle(.secondary)
                    } else {
                        ForEach(options) { option in
                            Button {
                                selectedQualityID = option.id
                            } label: {
                                qualityRow(option)
                            }
                            .buttonStyle(.plain)
                            .accessibilityIdentifier("cacheQualityOption_\(option.id)")
                        }
                    }
                } header: {
                    Text("选择缓存清晰度")
                } footer: {
                    Text("缓存时会同时保存视频、音频和完整弹幕；完成后可在「我的 → 我的缓存」离线播放。")
                }

                if let option = selectedOption, !model.isOfflinePlayback {
                    Section {
                        statusContent(option: option)
                    } header: {
                        Text("缓存状态 · \(option.title)")
                    }
                }
            }
            .navigationTitle("缓存视频")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("完成") { dismiss() }
                        .accessibilityIdentifier("cacheSheetDone")
                }
            }
        }
        .presentationDetents([.medium, .large], selection: $detent)
        .onAppear {
            guard !didInitSelection else { return }
            didInitSelection = true
            selectedQualityID = options.contains { $0.id == model.selectedQualityID }
                ? model.selectedQualityID
                : (options.first?.id ?? 0)
        }
    }

    private func qualityRow(_ option: QualityOption) -> some View {
        let id = VideoCacheStore.cacheID(bvid: model.bvid, cid: model.cid, qualityID: option.id)
        let cached = store.items.contains { $0.id == id }
        let downloading = store.states[id] != nil
        let selected = selectedQualityID == option.id
        return HStack(spacing: 10) {
            Image(systemName: selected ? "checkmark.circle.fill" : "circle")
                .foregroundStyle(selected ? theme.accent : Color.secondary)
            Text(option.title)
                .foregroundStyle(.primary)
            Spacer(minLength: 6)
            if cached {
                Text("已缓存")
                    .font(.caption)
                    .foregroundStyle(.green)
            } else if downloading {
                Text("缓存中…")
                    .font(.caption)
                    .foregroundStyle(theme.accent)
            }
        }
        .contentShape(Rectangle())
    }

    @ViewBuilder
    private func statusContent(option: QualityOption) -> some View {
        let id = VideoCacheStore.cacheID(bvid: model.bvid, cid: model.cid, qualityID: option.id)
        if let cached = cachedItem {
            Label("已缓存 · \(BiliFormat.bytes(cached.totalBytes)) · 弹幕 \(cached.danmakuCount) 条 / \(cached.danmakuSegments) 段", systemImage: "checkmark.circle.fill")
                .foregroundStyle(.green)
                .accessibilityIdentifier("cacheDoneHint")
            Button("删除该清晰度缓存", role: .destructive) {
                store.delete(id: cached.id)
            }
            .accessibilityIdentifier("cacheDeleteButton")
        } else if let state = store.states[id] {
            switch state.phase {
            case .downloading, .fetchingDanmaku:
                VStack(alignment: .leading, spacing: 8) {
                    HStack {
                        Text(state.phase == .fetchingDanmaku ? "正在缓存弹幕…" : "正在缓存…")
                        Spacer()
                        if state.phase == .downloading {
                            Text("\(Int((state.fraction * 100).rounded()))% · \(BiliFormat.bytes(state.receivedBytes)) / \(BiliFormat.bytes(state.totalBytes))")
                                .font(.footnote.monospacedDigit())
                                .foregroundStyle(.secondary)
                        }
                    }
                    ProgressView(value: state.phase == .fetchingDanmaku ? 1 : state.fraction)
                }
                .accessibilityIdentifier("cacheProgressView")
                Button("取消缓存", role: .destructive) {
                    store.cancelDownload(id: id)
                }
                .accessibilityIdentifier("cacheCancelButton")
            case .failed(let message):
                Label("缓存失败：\(message)", systemImage: "exclamationmark.triangle.fill")
                    .foregroundStyle(.orange)
                Button("重试") {
                    store.startDownload(request: model.cacheRequest(), qualityID: option.id, qualityTitle: option.title, client: model.cacheClient)
                }
                .accessibilityIdentifier("cacheRetryButton")
                Button("清除失败状态") {
                    store.dismissFailure(id: id)
                }
            }
        } else {
            Button {
                store.startDownload(request: model.cacheRequest(), qualityID: option.id, qualityTitle: option.title, client: model.cacheClient)
            } label: {
                Label("缓存 \(option.title)（含弹幕）", systemImage: "arrow.down.circle")
            }
            .accessibilityIdentifier("cacheStartButton")
        }
    }
}
