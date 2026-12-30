import SwiftUI

struct DynamicPage: View {
    private let client: BiliClient
    @State private var model: DynamicModel
    @State private var selectedVideo: DynamicVideo?
    @State private var userSpaceTarget: UserSpaceTarget?
    @State private var toastMessage: String?
    @State private var chromeHidden = false

    init(client: BiliClient) {
        self.client = client
        _model = State(initialValue: DynamicModel(client: client))
    }

    var body: some View {
        NavigationStack {
            content
                .navigationTitle("动态")
                .navigationBarTitleDisplayMode(.inline)
                .toolbar(chromeHidden ? .hidden : .visible, for: .navigationBar)
                .navigationDestination(item: $selectedVideo) { video in
                    PlayerPage(client: client, bvid: video.bvid, title: video.title)
                }
                .navigationDestination(item: $userSpaceTarget) { target in
                    UserSpacePage(
                        client: client,
                        mid: target.mid,
                        fallbackName: target.name,
                        fallbackAvatarURL: target.avatarURL
                    )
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
                .task {
                    await model.loadIfNeeded()
                    let env = ProcessInfo.processInfo.environment
                    if env["BILIARIA_LAUNCH_IMAGE_GALLERY"] == "1" {
                        try? await Task.sleep(for: .seconds(1))
                        if let images = model.items.first(where: { !$0.images.isEmpty })?.images {
                            ImageGalleryPresenter.shared.present(ImageGalleryTarget(images: images, index: 0))
                        }
                    }
                    if let raw = env["BILIARIA_LAUNCH_SAVE_IMAGE"], let url = URL(string: raw) {
                        try? await Task.sleep(for: .seconds(2))
                        await saveOriginal(url)
                    }
                }
                .toast($toastMessage)
        }
    }

    private func saveOriginal(_ url: URL) async {
        toastMessage = "正在保存原图…"
        do {
            try await BiliImageSaver.saveOriginal(from: url)
            toastMessage = "已保存原图到相册"
        } catch {
            toastMessage = "保存失败：\(error.localizedDescription)"
        }
    }

    @ViewBuilder
    private var content: some View {
        switch model.state {
        case .idle, .loading:
            DynamicSkeletonView()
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
            if model.requiresLogin {
                loginPrompt
            } else if model.items.isEmpty {
                ContentUnavailableView {
                    Label("还没有关注动态", systemImage: "person.2")
                } description: {
                    Text("去关注一些 UP 主吧")
                }
            } else {
                feedList
            }
        }
    }

    private var loginPrompt: some View {
        ContentUnavailableView {
            Label("登录后查看动态", systemImage: "person.crop.circle.badge.exclamationmark")
        } description: {
            Text("登录后可查看关注 UP 主的投稿与动态")
        } actions: {
            NavigationLink("去登录") {
                AccountPage(client: client)
            }
            .buttonStyle(.borderedProminent)
        }
    }

    private var feedList: some View {
        ScrollViewReader { proxy in
            List {
                ForEach(model.items) { item in
                    DynamicRow(
                        item: item,
                        onOpenVideo: { video in
                            selectedVideo = video
                        },
                        onOpenImage: { urls, index, frame in
                            ImageGalleryPresenter.shared.present(
                                ImageGalleryTarget(images: urls, index: index, sourceFrame: frame, cornerRadius: 10)
                            )
                        },
                        onSaveImage: { url in
                            Task { await saveOriginal(url) }
                        },
                        onTapUser: { mid, name, avatar in
                            guard mid > 0 else { return }
                            userSpaceTarget = UserSpaceTarget(mid: mid, name: name, avatarURL: avatar)
                        }
                    )
                    .id(item.id)
                    .frame(maxWidth: 760, alignment: .leading)
                    .frame(maxWidth: .infinity)
                    .listRowInsets(EdgeInsets(top: 12, leading: 12, bottom: 12, trailing: 12))
                    .alignmentGuide(.listRowSeparatorLeading) { _ in 60 }
                    .onAppear {
                        if item.id == model.items.last?.id {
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
            .task(id: model.items.count) {
                guard let target = ProcessInfo.processInfo.environment["BILIARIA_LAUNCH_DYNAMIC_SCROLL_TO"],
                      let index = Int(target), model.items.indices.contains(index) else { return }
                try? await Task.sleep(for: .seconds(1))
                withAnimation { proxy.scrollTo(model.items[index].id, anchor: .top) }
            }
        }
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
            Text("没有更多动态了")
                .font(.caption)
                .foregroundStyle(.tertiary)
                .frame(maxWidth: .infinity)
                .padding(.vertical, 10)
        }
    }
}

/// X 时间线语法：转发上下文行 → 作者行 → 正文 → 媒体/引用卡 → 均分互动行。
struct DynamicRow: View {
    let item: DynamicItem
    let onOpenVideo: (DynamicVideo) -> Void
    let onOpenImage: ([URL], Int, CGRect) -> Void
    let onSaveImage: (URL) -> Void
    var onTapUser: (Int64, String, URL?) -> Void = { _, _, _ in }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            if let forwarded = item.forwarded {
                repostContext
                if hasReposterNote {
                    authorHeader(name: item.authorName, avatarURL: item.avatarURL, meta: metaText, mid: item.authorMid)
                    if let content = item.content {
                        bodyText(content)
                    }
                    quoteCard(forwarded)
                } else {
                    let useForwarded = !forwarded.authorName.isEmpty
                    authorHeader(
                        name: useForwarded ? forwarded.authorName : item.authorName,
                        avatarURL: forwarded.avatarURL ?? item.avatarURL,
                        meta: forwarded.pubTime ?? item.pubTime ?? "",
                        mid: useForwarded && forwarded.authorMid > 0 ? forwarded.authorMid : item.authorMid
                    )
                    if let content = forwarded.content {
                        bodyText(content)
                    }
                    if let video = forwarded.video {
                        videoCard(video, filled: true)
                    } else if !forwarded.images.isEmpty {
                        mediaGrid(forwarded.images)
                    }
                }
            } else {
                authorHeader(name: item.authorName, avatarURL: item.avatarURL, meta: metaText, mid: item.authorMid)
                if let content = item.content {
                    bodyText(content)
                }
                if let video = item.video {
                    videoCard(video, filled: true)
                } else if !item.images.isEmpty {
                    mediaGrid(item.images)
                }
            }

            statsRow
        }
    }

    private var repostContext: some View {
        HStack(spacing: 5) {
            Image(systemName: "arrow.2.squarepath")
            Text("\(item.authorName) 转发")
        }
        .font(.caption)
        .foregroundStyle(.secondary)
        .lineLimit(1)
    }

    /// 转发者是否写了转发语（接口对无转发语的转发会给出占位文案「转发动态」）。
    private var hasReposterNote: Bool {
        guard let content = item.content, let forwarded = item.forwarded else { return false }
        if content == "转发动态" { return false }
        if let original = forwarded.content, original == content { return false }
        return true
    }

    private func authorHeader(name: String, avatarURL: URL?, meta: String, mid: Int64) -> some View {
        HStack(spacing: 8) {
            Button {
                onTapUser(mid, name, avatarURL)
            } label: {
                avatar(avatarURL, size: 38)
            }
            .buttonStyle(.plain)
            .disabled(mid <= 0)
            .accessibilityIdentifier("dynamicAuthorAvatar")
            .accessibilityLabel("进入 \(name) 的主页")
            VStack(alignment: .leading, spacing: 1) {
                Button {
                    onTapUser(mid, name, avatarURL)
                } label: {
                    Text(name)
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(.primary)
                        .lineLimit(1)
                }
                .buttonStyle(.plain)
                .disabled(mid <= 0)
                .accessibilityIdentifier("dynamicAuthorName")
                if !meta.isEmpty {
                    Text(meta)
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }
            }
            Spacer(minLength: 0)
        }
    }

    private func avatar(_ url: URL?, size: CGFloat) -> some View {
        AsyncImage(url: url) { phase in
            if case .success(let image) = phase {
                image.resizable().scaledToFill()
            } else {
                Color.secondary.opacity(0.15)
            }
        }
        .frame(width: size, height: size)
        .clipShape(Circle())
    }

    private func bodyText(_ content: String) -> some View {
        Text(content)
            .font(.subheadline)
            .foregroundStyle(.primary)
            .lineLimit(6)
            .multilineTextAlignment(.leading)
    }

    private func videoCard(_ video: DynamicVideo, filled: Bool) -> some View {
        Button {
            onOpenVideo(video)
        } label: {
            DynamicVideoCard(video: video, filled: filled)
        }
        .buttonStyle(.plain)
    }

    private func quoteCard(_ forwarded: DynamicForward) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 6) {
                Button {
                    onTapUser(forwarded.authorMid, forwarded.authorName, forwarded.avatarURL)
                } label: {
                    HStack(spacing: 6) {
                        avatar(forwarded.avatarURL, size: 20)
                        Text(forwarded.authorName)
                            .font(.footnote.weight(.semibold))
                            .foregroundStyle(.primary)
                            .lineLimit(1)
                    }
                }
                .buttonStyle(.plain)
                .disabled(forwarded.authorMid <= 0)
                .accessibilityLabel("进入 \(forwarded.authorName) 的主页")
                if let time = forwarded.pubTime, !time.isEmpty {
                    Spacer(minLength: 0)
                    Text(time)
                        .font(.caption2)
                        .foregroundStyle(.tertiary)
                        .lineLimit(1)
                }
            }
            if let content = forwarded.content {
                Text(content)
                    .font(.subheadline)
                    .foregroundStyle(.primary)
                    .lineLimit(5)
                    .multilineTextAlignment(.leading)
            }
            if let video = forwarded.video {
                videoCard(video, filled: false)
            } else if !forwarded.images.isEmpty {
                mediaGrid(forwarded.images)
            }
        }
        .padding(10)
        .frame(maxWidth: .infinity, alignment: .leading)
        .overlay(
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .strokeBorder(Color.secondary.opacity(0.25), lineWidth: 1)
        )
    }

    /// X 式图片网格：单图 16:10 大图，多图两列方格，最多 4 张。点按看大图，长按保存原图。
    private func mediaGrid(_ urls: [URL]) -> some View {
        let shown = Array(urls.prefix(4))
        let columns = shown.count == 1
            ? [GridItem(.flexible())]
            : [GridItem(.flexible(), spacing: 3), GridItem(.flexible(), spacing: 3)]
        return LazyVGrid(columns: columns, spacing: 3) {
            ForEach(Array(shown.enumerated()), id: \.offset) { offset, url in
                ImageSourceButton { frame in
                    onOpenImage(shown, offset, frame)
                } label: {
                    Color.clear
                        .aspectRatio(shown.count == 1 ? 16.0 / 10.0 : 1.0, contentMode: .fit)
                        .overlay {
                            BiliRemoteImage(url: url) {
                                Color.secondary.opacity(0.12)
                            }
                        }
                        .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
                        .contentShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
                }
                .contextMenu {
                    Button {
                        onSaveImage(url)
                    } label: {
                        Label("保存原图", systemImage: "arrow.down.to.line")
                    }
                }
                .accessibilityLabel("查看图片")
            }
        }
    }

    private var statsRow: some View {
        HStack(spacing: 0) {
            stat(count: item.forwardCount, icon: "arrow.2.squarepath")
            stat(count: item.commentCount, icon: "text.bubble")
            stat(count: item.likeCount, icon: "hand.thumbsup")
            ShareLink(item: shareURL) {
                Image(systemName: "square.and.arrow.up")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .contentShape(Rectangle())
            }
        }
        .padding(.leading, 48)
        .padding(.top, 2)
    }

    private func stat(count: Int64, icon: String) -> some View {
        HStack(spacing: 4) {
            Image(systemName: icon)
            if count > 0 {
                Text(BiliFormat.count(count))
                    .monospacedDigit()
            }
        }
        .font(.footnote)
        .foregroundStyle(.secondary)
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private var shareURL: URL {
        if let bvid = item.video?.bvid ?? item.forwarded?.video?.bvid, !bvid.isEmpty,
           let url = URL(string: "https://www.bilibili.com/video/\(bvid)") {
            return url
        }
        if let url = URL(string: "https://t.bilibili.com/\(item.id)") {
            return url
        }
        return URL(string: "https://t.bilibili.com")!
    }

    private var metaText: String {
        [item.pubAction, item.pubTime]
            .compactMap { $0 }
            .filter { !$0.isEmpty }
            .joined(separator: " · ")
    }
}

struct DynamicVideoCard: View {
    let video: DynamicVideo
    var filled: Bool = true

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
                .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))

                VideoDurationBadge(text: video.durationText)
            }

            VStack(alignment: .leading, spacing: 5) {
                Text(video.title)
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(.primary)
                    .lineLimit(2)
                    .multilineTextAlignment(.leading)
                if !videoMeta.isEmpty {
                    Text(videoMeta)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .padding(filled ? 8 : 0)
        .background {
            if filled {
                RoundedRectangle(cornerRadius: 12, style: .continuous)
                    .fill(Color.secondary.opacity(0.06))
            }
        }
        .contentShape(Rectangle())
    }

    private var videoMeta: String {
        var parts: [String] = []
        if let play = video.playText, !play.isEmpty {
            parts.append("\(play)播放")
        }
        if let danmaku = video.danmakuText, !danmaku.isEmpty {
            parts.append("\(danmaku)弹幕")
        }
        return parts.joined(separator: " · ")
    }
}
