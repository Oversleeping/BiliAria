import AVFoundation
import SwiftUI
import UIKit

final class PlayerHostView: UIView {
    override class var layerClass: AnyClass { AVPlayerLayer.self }
    var playerLayer: AVPlayerLayer { layer as! AVPlayerLayer }
}

struct VideoSurface: UIViewRepresentable {
    let player: AVPlayer

    func makeUIView(context: Context) -> PlayerHostView {
        let view = PlayerHostView()
        view.backgroundColor = .black
        view.playerLayer.player = player
        view.playerLayer.videoGravity = .resizeAspect
        return view
    }

    func updateUIView(_ uiView: PlayerHostView, context: Context) {
        uiView.playerLayer.player = player
    }
}

struct PlayerPage: View {
    @Environment(ThemeStore.self) private var theme
    @Environment(PlayerSettingsStore.self) private var playerSettings
    @Environment(\.dismiss) private var dismiss
    private let client: BiliClient
    private let videoBVID: String
    private let videoTitle: String
    private let initialCID: Int64?
    private let cachedVideo: CachedVideo?
    @State private var model: PlayerModel?
    @State private var danmaku: DanmakuModel?
    @State private var store = VideoCacheStore.shared
    @State private var scrubValue: Double?
    @State private var showFullscreen = false
    @State private var showPlayerSettings = false
    @State private var showCacheSheet = false
    @State private var showPagePicker = false
    @State private var showFavoriteSheet = false
    @State private var showDanmakuComposer = false
    @State private var showCoinDialog = false
    @State private var actionError: String?
    @State private var composerTarget: ComposerTarget?
    @State private var toastMessage: String?
    @State private var myAvatarURL: URL?
    @State private var scrollOffset: CGFloat = 0
    @State private var playerHeight: CGFloat = 0
    @State private var scrollPosition = ScrollPosition(idType: Int.self)
    @State private var playerPinned = true
    @State private var chromeVisible = true
    @State private var chromeHideTask: Task<Void, Never>?
    @State private var statusBarHeight: CGFloat = 62
    @State private var userSpaceTarget: UserSpaceTarget?
    @State private var inlineMenu: InlineMenu?
    @State private var playerFrame: CGRect = .zero
    @State private var videoWidth: CGFloat = 0
    @State private var seekTracker = SwipeSeekTracker()
    @State private var adjustTracker = SwipeAdjustTracker()
    @State private var adjustHUD: AdjustHUDState?
    @State private var adjustHUDTask: Task<Void, Never>?

    /// 视频周围控件里的自定义弹层（不用系统 Menu：3 秒自动隐藏会把系统菜单一起关掉）。
    enum InlineMenu: Equatable {
        case quality
        case speed
    }

    init(
        client: BiliClient,
        bvid: String,
        title: String = "",
        initialCID: Int64? = nil,
        cachedVideo: CachedVideo? = nil
    ) {
        self.client = client
        self.videoBVID = bvid
        self.videoTitle = title
        self.initialCID = initialCID
        self.cachedVideo = cachedVideo
    }

    var body: some View {
        // 显式布局顶部：整个页面忽略容器顶部安全区（导航栏被隐藏后各系统版本给出的安全区不一致），
        // 用窗口的状态栏高度作为顶部主题色条高度，视频紧贴灵动岛下方约 4pt。
        ZStack(alignment: .top) {
            Color(.systemBackground)
            theme.accent
                .frame(maxWidth: .infinity)
                .frame(height: statusBarHeight)
            ScrollViewReader { proxy in
                ScrollView {
                    // 播放中或暂停未滑动：播放头作为 pinned Section Header 固定在顶部；
                    // 暂停后用户向下滑动：取消固定，播放头随内容划走，滚出后顶部出现「继续播放」胶囊。
                    LazyVStack(spacing: 0, pinnedViews: playerPinned ? [.sectionHeaders] : []) {
                        Section {
                            VStack(alignment: .leading, spacing: 14) {
                                infoArea
                                if let model, model.aid > 0, !model.isOfflinePlayback {
                                    interactionBar(model)
                                }
                                if let model, model.aid > 0, !model.isOfflinePlayback {
                                    Divider()
                                        .padding(.horizontal, 16)
                                    CommentSection(
                                        client: client,
                                        aid: model.aid,
                                        totalCount: model.replyCount,
                                        composerTarget: $composerTarget,
                                        toastMessage: $toastMessage
                                    )
                                    .id("comments")
                                }
                            }
                            .padding(.top, 12)
                            .padding(.bottom, 24)
                            .readableWidth(AdaptiveMetrics.readableMaxWidth)
                        } header: {
                            playerBlock
                        }
                    }
                }
                .scrollPosition($scrollPosition)
                .scrollDisabled(adjustTracker.isActive)
                .onScrollGeometryChange(for: CGFloat.self) { geo in
                    geo.contentOffset.y + geo.contentInsets.top
                } action: { _, newValue in
                    guard abs(newValue - scrollOffset) > 0.5 else { return }
                    let previous = scrollOffset
                    scrollOffset = newValue
                    // 暂停时保持固定，只有用户主动向下滑动才把视频收缩成顶部播放键
                    if playerPinned,
                       newValue > 16,
                       newValue > previous + 0.5,
                       model?.state == .ready,
                       model?.isPlaying == false {
                        playerPinned = false
                    }
                }
                .safeAreaInset(edge: .bottom, spacing: 0) {
                    commentDockBar
                }
                // 全屏覆盖层显示时，隐藏底层内容并禁止点击，避免无障碍/触摸穿透
                .accessibilityHidden(showFullscreen)
                .allowsHitTesting(!showFullscreen)
                .background(InteractivePopGestureEnabler(isPopEnabled: !showFullscreen, blockedFrame: playerFrame))
                .overlay(alignment: .top) {
                    ZStack {
                        if showResumeBar, !showFullscreen {
                            resumeBar
                                .transition(.opacity.combined(with: .move(edge: .top)))
                        }
                    }
                    .animation(.snappy(duration: 0.25), value: showResumeBar)
                }
                .overlay(alignment: .topLeading) {
                    if !showFullscreen, showResumeBar {
                        backButton
                    }
                }
                .padding(.top, statusBarHeight)
                .onReceive(NotificationCenter.default.publisher(for: UIDevice.orientationDidChangeNotification)) { _ in
                    refreshStatusBarHeight()
                }
                .task {
                    refreshStatusBarHeight()
                    await runOnAppearTasks(proxy: proxy)
                }
            }
        }
        .ignoresSafeArea(.container, edges: .top)
        .onAppear {
            refreshStatusBarHeight()
        }
        // iOS 27 的系统边缘右滑返回(parallax)要求导航栏在 UIKit 层可见；
        // 这里保留导航栏但设为透明（由 InteractivePopGestureEnabler 隐藏视觉）。
        .toolbarBackground(.hidden, for: .navigationBar)
        .navigationTitle("")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar(.hidden, for: .tabBar)
        .statusBarHidden(showFullscreen)
        .persistentSystemOverlays(showFullscreen ? .hidden : .automatic)
        .overlay {
            if showFullscreen, let model {
                FullscreenPlayerView(model: model, danmaku: danmaku) {
                    exitFullscreen()
                }
            }
        }
        .navigationDestination(item: $userSpaceTarget) { target in
            UserSpacePage(
                client: client,
                mid: target.mid,
                fallbackName: target.name,
                fallbackAvatarURL: target.avatarURL
            )
        }
        .toast($toastMessage)
        .onChange(of: model?.state) { _, state in
            guard state == .ready, !showFullscreen else { return }
            syncChromeForPlayback()
        }
        .onChange(of: model?.isPlaying) { _, playing in
            guard !showFullscreen else { return }
            if playing == true, !playerPinned {
                // 从顶部播放键恢复播放：固定播放头并回到顶部，确保视频重新固定在上半区
                playerPinned = true
                scrollPosition.scrollTo(y: 0)
            }
            syncChromeForPlayback()
        }
        .task(id: model?.cid ?? 0) {
            guard let model, model.cid > 0 else { return }
            let offlineLoader: (@Sendable (Int) async -> [DanmakuRaw]?)?
            if let cacheID = model.offlineCacheID {
                let segments = VideoCacheStore.loadDanmakuSegments(directory: store.directory(for: cacheID))
                offlineLoader = { segment in
                    guard segment >= 1, segments.indices.contains(segment - 1) else { return nil }
                    return segments[segment - 1]
                }
            } else {
                offlineLoader = nil
            }
            let created = DanmakuModel(
                client: client,
                cid: model.cid,
                aid: model.aid,
                totalDuration: Double(max(model.currentPageDuration, 1)),
                loader: offlineLoader
            )
            if let raw = ProcessInfo.processInfo.environment["BILIARIA_LAUNCH_DANMAKU_AREA"],
               let area = DanmakuArea(rawValue: raw) {
                created.area = area
            }
            danmaku = created
            created.start()
        }
        .onDisappear {
            chromeHideTask?.cancel()
            adjustHUDTask?.cancel()
            adjustTracker.reset()
            seekTracker.reset()
            if showFullscreen {
                showFullscreen = false
                OrientationController.lock(.portrait)
            }
            model?.stop()
        }
        .sheet(isPresented: $showPlayerSettings, onDismiss: { syncChromeForPlayback() }) {
            if let model {
                PlayerSettingsSheet(model: model, danmaku: danmaku)
            }
        }
        .sheet(isPresented: $showCacheSheet, onDismiss: { syncChromeForPlayback() }) {
            if let model {
                CacheSheet(model: model)
            }
        }
        .sheet(isPresented: $showPagePicker) {
            pagePicker
        }
        .sheet(isPresented: $showFavoriteSheet) {
            if let model {
                FavoriteFolderSheet(client: client, aid: model.aid) { favorited in
                    model.updateFavoriteState(favorited)
                    toastMessage = favorited ? "已收藏" : "已取消收藏"
                }
            }
        }
        .sheet(isPresented: $showDanmakuComposer, onDismiss: { syncChromeForPlayback() }) {
            if let model {
                DanmakuComposerSheet(model: model, danmaku: danmaku)
            }
        }
        .confirmationDialog("给这个视频投币", isPresented: $showCoinDialog, titleVisibility: .visible) {
            if let model {
                Button("投 1 币") {
                    Task { await runAction(toast: "已投 1 币") { try await model.giveCoin(count: 1) } }
                }
                Button("投 2 币") {
                    Task { await runAction(toast: "已投 2 币") { try await model.giveCoin(count: 2) } }
                }
            }
            Button("取消", role: .cancel) {}
        } message: {
            Text("投币会消耗账号硬币，且不可撤销")
        }
        .alert("操作失败", isPresented: Binding(
            get: { actionError != nil },
            set: { if !$0 { actionError = nil } }
        )) {
            Button("好", role: .cancel) { actionError = nil }
        } message: {
            Text(actionError ?? "")
        }
    }

    // MARK: - 顶部状态栏留白

    /// 直接读窗口的状态栏安全区高度（不受导航栏显示/隐藏影响，模拟器与真机一致）。
    private func refreshStatusBarHeight() {
        let height = UIApplication.shared.connectedScenes
            .compactMap { $0 as? UIWindowScene }
            .flatMap(\.windows)
            .first { $0.isKeyWindow }?
            .safeAreaInsets.top ?? 0
        if height > 0, abs(height - statusBarHeight) > 0.5 {
            statusBarHeight = height
        }
    }

    private func runOnAppearTasks(proxy: ScrollViewProxy) async {
        guard model == nil else { return }
        let created = PlayerModel(
            client: client,
            bvid: videoBVID,
            title: videoTitle,
            initialCID: initialCID,
            initialQuality: playerSettings.defaultQuality,
            initialRate: playerSettings.defaultRate,
            autoPlay: playerSettings.autoPlay,
            resumePlayback: playerSettings.resumePlayback,
            subtitlesVisible: playerSettings.showSubtitles,
            preferredSubtitleLanguage: playerSettings.subtitleTrackLanguage,
            offlineVideo: cachedVideo
        )
        model = created
        await created.start()
        if !created.isOfflinePlayback, let user = await client.currentUser() {
            myAvatarURL = user.faceURL
        }
        let env = ProcessInfo.processInfo.environment
        if let rate = env["BILIARIA_LAUNCH_RATE"].flatMap(Double.init) {
            created.setPlaybackRate(rate)
        }
        if let quality = env["BILIARIA_LAUNCH_QUALITY"].flatMap(Int.init) {
            try? await Task.sleep(for: .seconds(8))
            await created.selectQuality(quality)
        }
        if let pageNo = env["BILIARIA_LAUNCH_PAGE"].flatMap(Int.init),
           let page = created.pages.first(where: { $0.page == pageNo }) {
            try? await Task.sleep(for: .seconds(5))
            await created.selectPage(page.cid)
        }
        if env["BILIARIA_LAUNCH_FULLSCREEN"] == "1" {
            try? await Task.sleep(for: .seconds(4))
            enterFullscreen()
        }
        if env["BILIARIA_LAUNCH_FAVORITE_SHEET"] == "1" {
            try? await Task.sleep(for: .seconds(4))
            showFavoriteSheet = true
        }
        if env["BILIARIA_LAUNCH_DANMAKU_COMPOSER"] == "1" {
            try? await Task.sleep(for: .seconds(4))
            showDanmakuComposer = true
        }
        if env["BILIARIA_LAUNCH_DANMAKU_SETTINGS"] == "1" || env["BILIARIA_LAUNCH_PLAYER_SETTINGS"] == "1" {
            try? await Task.sleep(for: .seconds(5))
            showPlayerSettings = true
        }
        if env["BILIARIA_LAUNCH_CACHE_SHEET"] == "1" {
            try? await Task.sleep(for: .seconds(5))
            showCacheSheet = true
        }
        if env["BILIARIA_LAUNCH_SCROLL_COMMENTS"] == "1" {
            try? await Task.sleep(for: .seconds(4))
            withAnimation { proxy.scrollTo("comments", anchor: .top) }
        }
        if let raw = env["BILIARIA_LAUNCH_PLAYER_SCROLL_Y"], let y = Double(raw) {
            try? await Task.sleep(for: .seconds(5))
            scrollPosition.scrollTo(y: CGFloat(y))
        }
        if let flow = env["BILIARIA_LAUNCH_PLAYER_FLOW"] {
            // 调试入口：paused_scrolled = 暂停后滚走；resume = 再点顶部播放键恢复固定
            try? await Task.sleep(for: .seconds(5))
            if created.isPlaying {
                created.togglePlay()
            }
            try? await Task.sleep(for: .milliseconds(800))
            if let raw = env["BILIARIA_LAUNCH_PLAYER_SCROLL_Y"], let y = Double(raw) {
                scrollPosition.scrollTo(y: CGFloat(y))
            }
            if flow == "resume" {
                try? await Task.sleep(for: .seconds(3))
                resumePlayback()
            }
        }
        if let toast = env["BILIARIA_LAUNCH_TOAST"], !toast.isEmpty {
            try? await Task.sleep(for: .seconds(5))
            withAnimation { toastMessage = toast }
        }
    }

    // MARK: - 固定播放头 / 继续播放 / 控件显隐

    private var showResumeBar: Bool {
        guard let model, model.state == .ready, !model.isPlaying, !playerPinned, playerHeight > 0 else { return false }
        return scrollOffset > playerHeight - 8
    }

    private var playerBlock: some View {
        VStack(spacing: 0) {
            videoArea
            Divider()
        }
        .background(Color(.systemBackground))
        .onGeometryChange(for: CGFloat.self) { proxy in
            proxy.size.height
        } action: { _, newValue in
            if abs(newValue - playerHeight) > 0.5 {
                playerHeight = newValue
            }
        }
        .onGeometryChange(for: CGRect.self) { proxy in
            proxy.frame(in: .global)
        } action: { _, newValue in
            if newValue != playerFrame {
                playerFrame = newValue
            }
        }
    }

    private var resumeBar: some View {
        Button {
            resumePlayback()
        } label: {
            HStack(spacing: 8) {
                Image(systemName: "play.fill")
                    .font(.system(size: 10, weight: .bold))
                    .foregroundStyle(.white)
                    .frame(width: 26, height: 26)
                    .background(theme.accent, in: Circle())
                Text(model?.title ?? videoTitle)
                    .font(.footnote.weight(.medium))
                    .foregroundStyle(.primary)
                    .lineLimit(1)
                Spacer(minLength: 0)
            }
            .padding(.leading, 6)
            .padding(.trailing, 12)
            .padding(.vertical, 6)
            .background(.regularMaterial, in: Capsule())
            .shadow(color: .black.opacity(0.14), radius: 10, y: 2)
            .padding(.leading, 56)
            .padding(.trailing, 16)
        }
        .buttonStyle(.plain)
        .padding(.top, 6)
        .accessibilityLabel("继续播放")
    }

    /// 暂停收缩后悬浮在顶部左侧的返回按钮（与「继续播放」胶囊同行）。
    private var backButton: some View {
        Button {
            model?.saveProgress()
            dismiss()
        } label: {
            Image(systemName: "chevron.backward")
                .font(.headline.weight(.semibold))
                .foregroundStyle(.white)
                .frame(width: 36, height: 36)
                .background(.black.opacity(0.42), in: Circle())
        }
        .accessibilityLabel("返回")
        .padding(.leading, 10)
        .padding(.top, 4)
    }

    private func resumePlayback() {
        guard let model, model.state == .ready else { return }
        if !model.isPlaying {
            model.togglePlay()
        }
    }

    /// 播放中 3 秒后自动隐藏控件；暂停时控件常显。
    private func scheduleChromeHide(after seconds: Double = 3) {
        chromeHideTask?.cancel()
        chromeHideTask = Task { @MainActor in
            try? await Task.sleep(for: .seconds(seconds))
            guard !Task.isCancelled, model?.isPlaying == true, inlineMenu == nil else { return }
            inlineMenu = nil
            withAnimation(.easeInOut(duration: 0.25)) { chromeVisible = false }
        }
    }

    private func syncChromeForPlayback() {
        if model?.isPlaying == true {
            if !chromeVisible {
                withAnimation(.easeInOut(duration: 0.2)) { chromeVisible = true }
            }
            scheduleChromeHide()
        } else {
            chromeHideTask?.cancel()
            if !chromeVisible {
                withAnimation(.easeInOut(duration: 0.2)) { chromeVisible = true }
            }
        }
    }

    private func toggleChrome() {
        if inlineMenu != nil {
            withAnimation(.easeOut(duration: 0.15)) { inlineMenu = nil }
            if model?.isPlaying == true { scheduleChromeHide() }
            return
        }
        if chromeVisible {
            chromeHideTask?.cancel()
            withAnimation(.easeInOut(duration: 0.2)) { chromeVisible = false }
        } else {
            withAnimation(.easeInOut(duration: 0.2)) { chromeVisible = true }
            if model?.isPlaying == true { scheduleChromeHide() }
        }
    }

    private func handleVideoDoubleTap() {
        guard let model, model.state == .ready else { return }
        inlineMenu = nil
        model.togglePlay()
    }

    private func enterFullscreen() {
        guard model != nil else { return }
        chromeHideTask?.cancel()
        inlineMenu = nil
        showFullscreen = true
        OrientationController.lock(.landscape)
    }

    private func exitFullscreen() {
        OrientationController.lock(.portrait)
        withAnimation(.easeOut(duration: 0.18)) {
            showFullscreen = false
        }
        if model?.isPlaying == true {
            playerPinned = true
        }
        chromeVisible = true
        syncChromeForPlayback()
    }

    // MARK: - 播放区域

    @ViewBuilder
    private var videoArea: some View {
        ZStack {
            Color.black
            if let model {
                VideoSurface(player: model.player)
                if let danmaku {
                    DanmakuCanvas(player: model.player, model: danmaku)
                }
                if let subtitle = model.currentSubtitleText {
                    Text(subtitle)
                        .font(.system(size: 15 * playerSettings.subtitleSize.scale, weight: .semibold))
                        .foregroundStyle(.white)
                        .multilineTextAlignment(.center)
                        .lineLimit(2)
                        .padding(.horizontal, 8)
                        .padding(.vertical, 4)
                        .background(.black.opacity(0.55), in: RoundedRectangle(cornerRadius: 4, style: .continuous))
                        .padding(.horizontal, 24)
                        .padding(.bottom, chromeVisible ? 78 : 14)
                        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottom)
                        .allowsHitTesting(false)
                        .animation(.easeInOut(duration: 0.2), value: chromeVisible)
                }
                if model.state == .ready {
                    // 点按层：双击播放/暂停，单击显隐四周控件，左/右半区上下滑动调亮度/音量，横向拖动调节进度
                    Color.clear
                        .contentShape(Rectangle())
                        .onTapGesture(count: 2) { handleVideoDoubleTap() }
                        .onTapGesture { toggleChrome() }
                        .simultaneousGesture(inlineVideoGesture)
                    if let preview = seekTracker.preview {
                        SeekHUD(target: preview, base: seekTracker.startTime, duration: model.duration)
                            .allowsHitTesting(false)
                            .transition(.opacity)
                    }
                    if let adjustHUD {
                        SwipeAdjustHUD(kind: adjustHUD.kind, value: adjustHUD.value)
                            .allowsHitTesting(false)
                            .transition(.opacity)
                    }
                    if chromeVisible {
                        inlineTopChrome(model)
                            .transition(.opacity)
                        inlineBottomChrome(model)
                            .transition(.opacity)
                    }
                    if let inlineMenu, chromeVisible, let model = self.model {
                        inlineMenuCard(inlineMenu, model: model)
                            .padding(.trailing, 10)
                            .padding(.top, 46)
                            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topTrailing)
                            .transition(.opacity.combined(with: .scale(scale: 0.95, anchor: .topTrailing)))
                    }
                }
            }
            switch model?.state ?? .idle {
            case .idle:
                progressOverlay("准备中…")
            case .loading(let step):
                progressOverlay(step)
            case .failed(let message):
                failureOverlay(message)
            case .ready:
                EmptyView()
            }
        }
        .animation(.easeInOut(duration: 0.2), value: chromeVisible)
        .animation(.easeOut(duration: 0.12), value: seekTracker.isSeeking)
        .animation(.easeOut(duration: 0.15), value: adjustHUD)
        .aspectRatio(16.0 / 9.0, contentMode: .fit)
        .frame(maxWidth: .infinity)
        .background(Color.black)
        .clipped()
        .onGeometryChange(for: CGFloat.self) { proxy in
            proxy.size.width
        } action: { _, newValue in
            if abs(newValue - videoWidth) > 0.5 {
                videoWidth = newValue
            }
        }
    }

    // MARK: - 视频区域手势：横向调进度，左半区上下调亮度，右半区上下调音量

    private var inlineVideoGesture: some Gesture {
        DragGesture(minimumDistance: 12, coordinateSpace: .local)
            .onChanged { value in
                handleInlineSeekChanged(value)
                handleInlineAdjustChanged(value)
            }
            .onEnded { value in
                handleInlineSeekEnded(value)
                handleInlineAdjustEnded()
            }
    }

    private var inlineVideoHeight: CGFloat {
        videoWidth > 0 ? videoWidth * 9.0 / 16.0 : 0
    }

    private func handleInlineAdjustChanged(_ value: DragGesture.Value) {
        guard model?.state == .ready, videoWidth > 0, inlineVideoHeight > 0 else { return }
        let wasAdjusting = adjustTracker.isActive
        let current = PlaybackAdjustment.currentValues()
        adjustTracker.update(
            translation: value.translation,
            startX: value.startLocation.x,
            width: videoWidth,
            height: inlineVideoHeight,
            brightness: current.brightness,
            volume: current.volume
        )
        if !wasAdjusting, adjustTracker.isActive {
            chromeHideTask?.cancel()
            inlineMenu = nil
        }
        if let kind = adjustTracker.kind, let preview = adjustTracker.preview {
            adjustHUDTask?.cancel()
            adjustHUD = AdjustHUDState(kind: kind, value: preview)
            PlaybackAdjustment.apply(kind: kind, value: preview)
        }
    }

    private func handleInlineAdjustEnded() {
        guard let result = adjustTracker.finish() else { return }
        PlaybackAdjustment.apply(kind: result.kind, value: result.value)
        adjustHUD = AdjustHUDState(kind: result.kind, value: result.value)
        adjustHUDTask?.cancel()
        adjustHUDTask = Task { @MainActor in
            try? await Task.sleep(for: .milliseconds(900))
            guard !Task.isCancelled else { return }
            adjustHUD = nil
        }
        if model?.isPlaying == true {
            scheduleChromeHide()
        }
    }

    private func handleInlineSeekChanged(_ value: DragGesture.Value) {
        guard let model, model.state == .ready, model.duration > 0, videoWidth > 0 else { return }
        let wasSeeking = seekTracker.isSeeking
        seekTracker.update(
            translation: value.translation,
            currentTime: model.currentTime,
            duration: model.duration,
            width: videoWidth
        )
        if !wasSeeking, seekTracker.isSeeking {
            chromeHideTask?.cancel()
            inlineMenu = nil
        }
    }

    private func handleInlineSeekEnded(_ value: DragGesture.Value) {
        guard let model else {
            seekTracker.reset()
            return
        }
        let target = seekTracker.finish(
            translation: value.translation,
            currentTime: model.currentTime,
            duration: model.duration,
            width: videoWidth
        )
        if let target, model.state == .ready, model.duration > 0 {
            model.seek(to: target)
            if model.isPlaying {
                scheduleChromeHide()
            }
        }
    }

    // MARK: - 视频内嵌控件（非全屏，播放中 3 秒自动隐藏）

    private func inlineTopChrome(_ model: PlayerModel) -> some View {
        HStack(spacing: 8) {
            Button {
                model.saveProgress()
                dismiss()
            } label: {
                Image(systemName: "chevron.backward")
                    .font(.headline.weight(.semibold))
                    .foregroundStyle(.white)
                    .frame(width: 34, height: 34)
                    .background(.black.opacity(0.42), in: Circle())
            }
            .accessibilityLabel("返回")

            Spacer(minLength: 0)

            qualityMenu
            speedMenu
            danmakuToggle
            playerSettingsButton
        }
        .padding(.horizontal, 10)
        .padding(.top, 8)
        .padding(.bottom, 24)
        .background(alignment: .top) {
            LinearGradient(colors: [.black.opacity(0.55), .clear], startPoint: .top, endPoint: .bottom)
                .allowsHitTesting(false)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
    }

    private func inlineBottomChrome(_ model: PlayerModel) -> some View {
        VStack(spacing: 6) {
            HStack(spacing: 6) {
                // 低频功能（发弹幕）保持低对比幽灵按钮，随控件一起显隐
                Button {
                    showDanmakuComposer = true
                    chromeHideTask?.cancel()
                } label: {
                    HStack(spacing: 3) {
                        Image(systemName: "plus.bubble")
                        Text("发弹幕")
                    }
                    .font(.caption2.weight(.medium))
                    .foregroundStyle(.white.opacity(0.62))
                    .padding(.horizontal, 7)
                    .padding(.vertical, 4)
                    .background(.black.opacity(0.2), in: Capsule())
                }
                .buttonStyle(.plain)
                .accessibilityLabel("发弹幕")

                Spacer(minLength: 0)
            }

            HStack(spacing: 10) {
                Button {
                    model.togglePlay()
                } label: {
                    Image(systemName: model.isPlaying ? "pause.fill" : "play.fill")
                        .font(.system(size: 16, weight: .semibold))
                        .foregroundStyle(.white)
                        .frame(width: 32, height: 32)
                        .contentShape(Rectangle())
                }
                .disabled(model.state != .ready)
                .accessibilityLabel(model.isPlaying ? "暂停" : "播放")

                Text(Self.timeText(scrubValue ?? model.currentTime))
                    .font(.caption2.monospacedDigit())
                    .foregroundStyle(.white.opacity(0.9))
                    .frame(minWidth: 30, alignment: .leading)
                    .accessibilityIdentifier("inlineCurrentTime")

                inlineScrubber(model)

                Text(Self.timeText(model.duration))
                    .font(.caption2.monospacedDigit())
                    .foregroundStyle(.white.opacity(0.9))
                    .frame(minWidth: 30, alignment: .trailing)

                Button {
                    enterFullscreen()
                } label: {
                    Image(systemName: "arrow.up.left.and.arrow.down.right")
                        .font(.footnote.weight(.bold))
                        .foregroundStyle(.white)
                        .frame(width: 32, height: 32)
                        .contentShape(Rectangle())
                }
                .accessibilityLabel("全屏播放")
            }
        }
        .buttonStyle(.plain)
        .padding(.horizontal, 10)
        .padding(.bottom, 8)
        .background(alignment: .bottom) {
            LinearGradient(colors: [.clear, .black.opacity(0.6)], startPoint: .top, endPoint: .bottom)
                .allowsHitTesting(false)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottom)
    }

    /// 细进度条（自绘，避免系统 Slider 在深色覆盖层上过粗）。
    private func inlineScrubber(_ model: PlayerModel) -> some View {
        GeometryReader { geo in
            let width = max(geo.size.width, 1)
            let total = max(model.duration, 1)
            let progress = min(max((scrubValue ?? model.currentTime) / total, 0), 1)
            let scrubbing = scrubValue != nil
            let knob: CGFloat = scrubbing ? 12 : 8

            ZStack(alignment: .leading) {
                Capsule()
                    .fill(.white.opacity(0.32))
                    .frame(height: scrubbing ? 4 : 3)
                Capsule()
                    .fill(.white)
                    .frame(width: max(3, width * progress), height: scrubbing ? 4 : 3)
                Circle()
                    .fill(.white)
                    .frame(width: knob, height: knob)
                    .offset(x: min(max(0, width * progress - knob / 2), width - knob))
            }
            .frame(maxHeight: .infinity)
            .contentShape(Rectangle())
            .gesture(
                DragGesture(minimumDistance: 0)
                    .onChanged { value in
                        guard model.state == .ready, model.duration > 0 else { return }
                        chromeHideTask?.cancel()
                        scrubValue = min(max(value.location.x / width, 0), 1) * model.duration
                    }
                    .onEnded { value in
                        guard model.state == .ready, model.duration > 0 else {
                            scrubValue = nil
                            return
                        }
                        model.seek(to: min(max(value.location.x / width, 0), 1) * model.duration)
                        scrubValue = nil
                        scheduleChromeHide()
                    }
            )
            .opacity(model.state == .ready ? 1 : 0.4)
        }
        .frame(height: 28)
    }

    private func progressOverlay(_ text: String) -> some View {
        VStack(spacing: 10) {
            ProgressView()
                .tint(.white)
            Text(text)
                .font(.footnote)
                .foregroundStyle(.white.opacity(0.9))
        }
    }

    private func failureOverlay(_ message: String) -> some View {
        VStack(spacing: 10) {
            Image(systemName: "exclamationmark.triangle")
                .font(.title2)
                .foregroundStyle(.white)
            Text(message)
                .font(.footnote)
                .foregroundStyle(.white.opacity(0.9))
                .multilineTextAlignment(.center)
                .padding(.horizontal, 24)
            Button("重试") {
                Task { await model?.start() }
            }
            .buttonStyle(.borderedProminent)
        }
    }

    // MARK: - 信息与操作

    private var infoArea: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(model?.title ?? videoTitle)
                .font(.headline)
                .lineLimit(3)
            if model?.isOfflinePlayback == true {
                Label("离线缓存播放", systemImage: "arrow.down.circle.fill")
                    .font(.caption.weight(.medium))
                    .foregroundStyle(theme.accent)
            }
            authorRow
            if let model, model.pages.count > 1, let page = model.currentPage {
                Button {
                    showPagePicker = true
                } label: {
                    HStack(spacing: 4) {
                        Text("P\(page.page)/\(model.pages.count)")
                            .font(.caption.weight(.semibold))
                        Text(page.part)
                            .font(.caption)
                            .lineLimit(1)
                        Image(systemName: "chevron.down")
                            .font(.caption2)
                    }
                    .foregroundStyle(theme.accent)
                    .padding(.horizontal, 10)
                    .padding(.vertical, 5)
                    .background(theme.accent.opacity(0.12), in: Capsule())
                }
                .buttonStyle(.plain)
            }
        }
        .padding(.horizontal, 16)
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    /// UP 主头像 + 昵称 + 播放量/清晰度，点击进入 UP 主主页。
    private var authorRow: some View {
        Button {
            guard let model, model.ownerMid > 0 else { return }
            userSpaceTarget = UserSpaceTarget(
                mid: model.ownerMid,
                name: model.ownerName,
                avatarURL: model.ownerAvatarURL
            )
        } label: {
            HStack(spacing: 8) {
                AsyncImage(url: model?.ownerAvatarURL) { phase in
                    if case .success(let image) = phase {
                        image.resizable().scaledToFill()
                    } else {
                        Image(systemName: "person.crop.circle.fill")
                            .resizable()
                            .foregroundStyle(Color.secondary.opacity(0.45))
                    }
                }
                .frame(width: 30, height: 30)
                .clipShape(Circle())

                VStack(alignment: .leading, spacing: 2) {
                    Text(ownerDisplayName)
                        .font(.subheadline.weight(.medium))
                        .foregroundStyle(.primary)
                        .lineLimit(1)
                    HStack(spacing: 4) {
                        if let model, !model.viewText.isEmpty {
                            Text("\(model.viewText)播放")
                        }
                        if let model, !model.qualityText.isEmpty {
                            Text("· \(model.qualityText)")
                        }
                    }
                    .font(.caption)
                    .foregroundStyle(.secondary)
                }
                Spacer(minLength: 0)
                Image(systemName: "chevron.right")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.tertiary)
            }
            .padding(.vertical, 6)
            .padding(.horizontal, 10)
            .background(Color.secondary.opacity(0.07), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .disabled((model?.ownerMid ?? 0) <= 0)
        .accessibilityIdentifier("playerUpButton")
        .accessibilityLabel("UP主 \(ownerDisplayName)")
    }

    private var ownerDisplayName: String {
        if let name = model?.ownerName, !name.isEmpty { return name }
        return "UP主"
    }

    private func interactionBar(_ model: PlayerModel) -> some View {
        HStack(spacing: 10) {
            interactionButton(
                icon: model.liked ? "hand.thumbsup.fill" : "hand.thumbsup",
                title: BiliFormat.count(model.likeCount),
                active: model.liked
            ) {
                Task { await runAction { try await model.toggleLike() } }
            }
            interactionButton(
                icon: model.coined > 0 ? "bitcoinsign.circle.fill" : "bitcoinsign.circle",
                title: model.coined > 0 ? "已投 \(model.coined) 币" : "投币",
                active: model.coined > 0
            ) {
                showCoinDialog = true
            }
            interactionButton(
                icon: model.favorited ? "star.fill" : "star",
                title: BiliFormat.count(model.favoriteCount),
                active: model.favorited
            ) {
                showFavoriteSheet = true
            }
            let cached = store.cachedItem(bvid: model.bvid, cid: model.cid)
            interactionButton(
                icon: cached == nil ? "arrow.down.circle" : "checkmark.circle.fill",
                title: cached == nil ? "缓存" : "已缓存",
                active: cached != nil
            ) {
                showCacheSheet = true
            }
            .accessibilityIdentifier("playerCacheButton")
        }
        .padding(.horizontal, 16)
    }

    private func interactionButton(icon: String, title: String, active: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 5) {
                Image(systemName: icon)
                Text(title)
                    .font(.footnote.weight(.medium))
                    .monospacedDigit()
            }
            .foregroundStyle(active ? theme.accent : Color.primary)
            .frame(maxWidth: .infinity)
            .padding(.vertical, 9)
            .background(
                active ? theme.accent.opacity(0.12) : Color.secondary.opacity(0.08),
                in: RoundedRectangle(cornerRadius: 10, style: .continuous)
            )
        }
        .buttonStyle(.plain)
    }

    private func runAction(toast: String? = nil, _ operation: @escaping () async throws -> Void) async {
        do {
            try await operation()
            if let toast {
                withAnimation { toastMessage = toast }
            }
        } catch {
            actionError = error.localizedDescription
        }
    }

    @ViewBuilder
    private var commentDockBar: some View {
        if let model, model.aid > 0, !model.isOfflinePlayback {
            VStack(spacing: 0) {
                Divider()
                HStack(spacing: 10) {
                    AsyncImage(url: myAvatarURL) { phase in
                        if case .success(let image) = phase {
                            image.resizable().scaledToFill()
                        } else {
                            Image(systemName: "person.crop.circle.fill")
                                .resizable()
                                .foregroundStyle(Color.secondary.opacity(0.5))
                        }
                    }
                    .frame(width: 30, height: 30)
                    .clipShape(Circle())

                    Button {
                        composerTarget = ComposerTarget(replyTo: nil)
                    } label: {
                        HStack {
                            Text("写评论…")
                                .font(.footnote)
                                .foregroundStyle(.secondary)
                            Spacer()
                        }
                        .padding(.horizontal, 14)
                        .padding(.vertical, 8)
                        .background(Color.secondary.opacity(0.1), in: Capsule())
                        .contentShape(Capsule())
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("写评论")
                }
                .padding(.horizontal, 16)
                .padding(.vertical, 8)
                .readableWidth(AdaptiveMetrics.readableMaxWidth)
            }
            .background(.bar)
        }
    }

    private func pillLabel(_ text: String) -> some View {
        HStack(spacing: 3) {
            Text(text)
                .font(.caption.weight(.medium))
            Image(systemName: "chevron.up.chevron.down")
                .font(.system(size: 9, weight: .semibold))
        }
        .foregroundStyle(.white)
        .padding(.horizontal, 10)
        .padding(.vertical, 6)
        .background(.black.opacity(0.45), in: Capsule())
    }

    @ViewBuilder
    private var qualityMenu: some View {
        if let model, !model.qualityOptions.isEmpty {
            Button {
                toggleInlineMenu(.quality)
            } label: {
                pillLabel(currentQualityTitle)
            }
            .buttonStyle(.plain)
            .disabled(model.state != .ready)
            .accessibilityLabel("清晰度")
        }
    }

    @ViewBuilder
    private var speedMenu: some View {
        if let model {
            Button {
                toggleInlineMenu(.speed)
            } label: {
                pillLabel(Self.rateText(model.playbackRate))
            }
            .buttonStyle(.plain)
            .disabled(model.state != .ready)
            .accessibilityLabel("倍速")
        }
    }

    private func toggleInlineMenu(_ menu: InlineMenu) {
        chromeHideTask?.cancel()
        withAnimation(.easeOut(duration: 0.15)) {
            inlineMenu = inlineMenu == menu ? nil : menu
        }
        if inlineMenu == nil, model?.isPlaying == true {
            scheduleChromeHide()
        }
    }

    private func inlineMenuCard(_ menu: InlineMenu, model: PlayerModel) -> some View {
        VStack(spacing: 0) {
            switch menu {
            case .quality:
                ForEach(model.qualityOptions) { option in
                    inlineMenuRow(
                        title: option.title,
                        selected: option.id == model.selectedQualityID,
                        identifier: "inlineQualityOption_\(option.id)"
                    ) {
                        inlineMenu = nil
                        Task { await model.selectQuality(option.id) }
                        if model.isPlaying { scheduleChromeHide() }
                    }
                }
            case .speed:
                ForEach(PlayerModel.availableRates, id: \.self) { rate in
                    inlineMenuRow(
                        title: Self.rateText(rate),
                        selected: abs(model.playbackRate - rate) < 0.001,
                        identifier: "inlineSpeedOption_\(rate)"
                    ) {
                        inlineMenu = nil
                        model.setPlaybackRate(rate)
                        if model.isPlaying { scheduleChromeHide() }
                    }
                }
            }
        }
        .frame(width: 116)
        .background(.black.opacity(0.78), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .strokeBorder(.white.opacity(0.14), lineWidth: 0.5)
        )
    }

    private func inlineMenuRow(title: String, selected: Bool, identifier: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 8) {
                Text(title)
                    .font(.footnote.weight(selected ? .semibold : .regular))
                Spacer(minLength: 4)
                if selected {
                    Image(systemName: "checkmark")
                        .font(.caption2.weight(.bold))
                        .foregroundStyle(theme.accent)
                }
            }
            .foregroundStyle(.white)
            .padding(.horizontal, 12)
            .frame(height: 34)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier(identifier)
    }

    private var currentQualityTitle: String {
        guard let model else { return "清晰度" }
        return model.qualityOptions.first { $0.id == model.selectedQualityID }?.title ?? "清晰度"
    }

    @ViewBuilder
    private var danmakuToggle: some View {
        if let danmaku {
            Button {
                danmaku.toggleEnabled()
                scheduleChromeHide()
            } label: {
                Text("弹")
                    .font(.footnote.weight(.semibold))
                    .foregroundStyle(danmaku.isEnabled ? Color.white : Color.white.opacity(0.6))
                    .frame(width: 30, height: 30)
                    .background(
                        danmaku.isEnabled ? AnyShapeStyle(theme.accent) : AnyShapeStyle(Color.black.opacity(0.45)),
                        in: Circle()
                    )
            }
            .accessibilityLabel(danmaku.isEnabled ? "关闭弹幕" : "开启弹幕")
        }
    }

    private var playerSettingsButton: some View {
        Button {
            showPlayerSettings = true
            chromeHideTask?.cancel()
        } label: {
            Image(systemName: "gearshape")
                .font(.footnote.weight(.semibold))
                .foregroundStyle(.white)
                .frame(width: 30, height: 30)
                .background(.black.opacity(0.45), in: Circle())
        }
        .accessibilityLabel("播放设置")
        .accessibilityIdentifier("playerSettingsButton")
    }

    private var pagePicker: some View {
        NavigationStack {
            List {
                if let model {
                    ForEach(model.pages) { page in
                        Button {
                            showPagePicker = false
                            guard page.cid != model.cid else { return }
                            Task { await model.selectPage(page.cid) }
                        } label: {
                            HStack(spacing: 8) {
                                Text("P\(page.page)")
                                    .font(.subheadline.monospacedDigit())
                                    .foregroundStyle(.secondary)
                                Text(page.part)
                                    .font(.subheadline)
                                    .lineLimit(2)
                                    .multilineTextAlignment(.leading)
                                Spacer()
                                if page.cid == model.cid {
                                    Image(systemName: "checkmark")
                                        .font(.subheadline.weight(.semibold))
                                        .foregroundStyle(theme.accent)
                                }
                            }
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                    }
                }
            }
            .listStyle(.plain)
            .navigationTitle("选集（\(model?.pages.count ?? 0) P）")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("关闭") { showPagePicker = false }
                }
            }
        }
        .presentationDetents([.medium, .large])
    }

    private static func rateText(_ rate: Double) -> String {
        if abs(rate.rounded() - rate) < 0.001 {
            return "\(Int(rate.rounded()))x"
        }
        if abs(rate * 10 - (rate * 10).rounded()) < 0.001 {
            return String(format: "%.1fx", rate)
        }
        return String(format: "%.2fx", rate)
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
