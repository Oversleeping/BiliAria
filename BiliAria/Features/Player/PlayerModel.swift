import AVFoundation
import Foundation
import Observation

enum PlayerError: Error, LocalizedError {
    case noDashStream
    case invalidURL
    case itemFailed(String)

    var errorDescription: String? {
        switch self {
        case .noDashStream: return "该视频没有可用的 DASH 流"
        case .invalidURL: return "播放地址无效"
        case .itemFailed(let reason): return "播放器加载失败：\(reason)"
        }
    }
}

@MainActor
@Observable
final class PlayerModel {
    enum State: Equatable {
        case idle
        case loading(String)
        case ready
        case failed(String)
    }

    static let availableRates: [Double] = [0.5, 0.75, 1.0, 1.25, 1.5, 2.0]

    let bvid: String
    let player = AVPlayer()

    private(set) var state: State = .idle
    private(set) var title: String
    private(set) var ownerName = ""
    private(set) var ownerMid: Int64 = 0
    private(set) var ownerAvatarURL: URL?
    private(set) var coverURL: URL?
    private(set) var viewText = ""
    private(set) var qualityText = ""
    private(set) var qualityOptions: [QualityOption] = []
    private(set) var selectedQualityID = 0
    private(set) var aid: Int64 = 0
    private(set) var cid: Int64 = 0
    private(set) var pages: [VideoDetail.Page] = []
    private(set) var videoDurationSeconds = 0
    private(set) var replyCount: Int64 = 0
    private(set) var currentTime: Double = 0
    private(set) var duration: Double = 0
    private(set) var isPlaying = false
    private(set) var playbackRate: Double = 1.0
    private(set) var likeCount: Int64 = 0
    private(set) var favoriteCount: Int64 = 0
    private(set) var liked = false
    private(set) var coined = 0
    private(set) var favorited = false
    private(set) var subtitleTracks: [SubtitleTrack] = []
    private(set) var subtitleCues: [SubtitleCue] = []
    private(set) var selectedSubtitleLan: String?
    var subtitlesEnabled = true
    /// 设置面板选中的字幕轨道语言；nil 表示自动选择。
    var preferredSubtitleLanguage: String?

    /// 当前时间应显示的字幕文本。
    var currentSubtitleText: String? {
        guard subtitlesEnabled, !subtitleCues.isEmpty else { return nil }
        return SubtitleTimeline.activeCue(at: currentTime, in: subtitleCues)?.content
    }

    var currentPage: VideoDetail.Page? {
        pages.first { $0.cid == cid }
    }

    /// 当前分 P 时长（单 P 视频回退到详情时长）。
    var currentPageDuration: Int {
        currentPage?.duration ?? videoDurationSeconds
    }

    private let client: BiliClient
    private let initialCID: Int64?
    private let history: WatchHistoryStore
    private let initialQuality: Int
    private let autoPlay: Bool
    private let resumePlayback: Bool
    private let defaultSubtitlesVisible: Bool
    private let mediaHTTP = BiliHTTP()
    private let offlineVideo: CachedVideo?
    private var server: DashProxyServer?
    private var timeObserver: Any?
    private var runToken = 0
    private var playInfo: PlayInfo?
    private var lastHistoryRecordAt = Date.distantPast
    private var interactionTask: Task<Void, Never>?
    private var subtitleTask: Task<Void, Never>?

    init(
        client: BiliClient,
        bvid: String,
        title: String = "",
        initialCID: Int64? = nil,
        history: WatchHistoryStore = .shared,
        initialQuality: Int = PlaybackStreamSelection.defaultQualityID,
        initialRate: Double = 1.0,
        autoPlay: Bool = true,
        resumePlayback: Bool = true,
        subtitlesVisible: Bool = true,
        preferredSubtitleLanguage: String? = nil,
        offlineVideo: CachedVideo? = nil
    ) {
        self.client = client
        self.bvid = bvid
        self.title = title
        self.initialCID = initialCID
        self.history = history
        self.initialQuality = initialQuality
        self.autoPlay = autoPlay
        self.resumePlayback = resumePlayback
        self.defaultSubtitlesVisible = subtitlesVisible
        self.preferredSubtitleLanguage = preferredSubtitleLanguage
        self.offlineVideo = offlineVideo
        self.selectedQualityID = initialQuality
        self.subtitlesEnabled = subtitlesVisible
        self.playbackRate = initialRate
        player.automaticallyWaitsToMinimizeStalling = false
    }

    var offlineCacheID: String? { offlineVideo?.id }
    var isOfflinePlayback: Bool { offlineVideo != nil }
    var cacheClient: BiliClient { client }

    // MARK: - 生命周期

    func start() async {
        runToken += 1
        let token = runToken
        resetPlayer()
        lastHistoryRecordAt = .distantPast
        state = .loading("获取视频信息…")

        // 提前激活音频会话，避免播放流就绪后再等待系统音频通道初始化
        try? AVAudioSession.sharedInstance().setCategory(.playback, mode: .moviePlayback)
        try? AVAudioSession.sharedInstance().setActive(true)

        if let offlineVideo {
            await startOffline(offlineVideo, token: token)
            return
        }

        // 列表页已知 cid 时，详情与播放地址并行请求；否则等详情返回 cid 后再请求播放地址
        let knownCID = (initialCID ?? 0) > 0 ? initialCID : nil
        let earlyPlayTask: Task<PlayInfo, Error>? = knownCID.map { cid in
            Task { [client, bvid, initialQuality] in
                try await client.playURL(bvid: bvid, cid: cid, quality: initialQuality)
            }
        }
        do {
            let detail = try await client.videoDetail(bvid: bvid)
            guard token == runToken else { return }
            title = detail.title
            ownerName = detail.owner.name
            ownerMid = detail.owner.mid
            ownerAvatarURL = SearchText.normalizedURL(detail.owner.face ?? "")
            coverURL = SearchText.normalizedURL(detail.pic ?? "")
            aid = detail.aid
            pages = detail.pageList
            videoDurationSeconds = detail.duration
            replyCount = detail.stat?.reply ?? 0
            likeCount = detail.stat?.like ?? 0
            favoriteCount = detail.stat?.favorite ?? 0
            liked = false
            coined = 0
            favorited = false
            interactionTask?.cancel()
            resetSubtitleState()
            if let view = detail.stat?.view { viewText = BiliFormat.count(view) }

            let requestedCID = initialCID.flatMap { wanted in pages.first { $0.cid == wanted }?.cid }
            let detailCID = requestedCID ?? (detail.cid > 0 ? detail.cid : (pages.first?.cid ?? 0))
            guard detailCID > 0 else {
                earlyPlayTask?.cancel()
                throw PlayerError.noDashStream
            }
            cid = detailCID
            loadInteractionState()
            loadSubtitles(for: detailCID)

            state = .loading("解析播放地址…")
            let info: PlayInfo
            if let earlyPlayTask, detailCID == knownCID {
                info = try await earlyPlayTask.value
            } else {
                earlyPlayTask?.cancel()
                info = try await client.playURL(bvid: bvid, cid: detailCID, quality: initialQuality)
            }
            guard token == runToken else { return }
            playInfo = info
            qualityOptions = PlaybackStreamSelection.qualityOptions(from: info)
            guard let dash = info.dash,
                  let stream = PlaybackStreamSelection.pickVideoStream(dash: dash, preferredQuality: selectedQualityID) else {
                throw PlayerError.noDashStream
            }
            selectedQualityID = stream.id
            let resume = resumePlayback ? history.progress(bvid: bvid, cid: detailCID) : nil
            try await loadAndPlay(info: info, videoStream: stream, token: token, resumeAt: resume)
        } catch {
            earlyPlayTask?.cancel()
            guard token == runToken else { return }
            state = .failed(error.localizedDescription)
        }
    }

    /// 从缓存文件离线起播：不访问网络详情/播放地址/弹幕接口。
    private func startOffline(_ item: CachedVideo, token: Int) async {
        title = item.title
        ownerName = item.ownerName
        ownerMid = item.ownerMid
        ownerAvatarURL = nil
        coverURL = item.coverURL.flatMap { URL(string: $0) }
        aid = item.aid
        cid = item.cid
        pages = [VideoDetail.Page(cid: item.cid, page: 1, part: item.pageTitle ?? "P1", duration: Int(item.duration.rounded()))]
        videoDurationSeconds = Int(item.duration.rounded())
        replyCount = 0
        likeCount = 0
        favoriteCount = 0
        liked = false
        coined = 0
        favorited = false
        viewText = ""
        qualityOptions = [QualityOption(id: item.qualityID, title: item.qualityTitle)]
        selectedQualityID = item.qualityID
        qualityText = item.qualityText
        resetSubtitleState()
        state = .loading("读取缓存…")

        let directory = VideoCacheStore.shared.directory(for: item.id)
        let tracks: (video: DashTrack, audio: DashTrack)
        do {
            tracks = try VideoCacheStore.loadTracks(directory: directory)
        } catch {
            guard token == runToken else { return }
            state = .failed(CacheError.missingFiles.localizedDescription)
            return
        }
        let resume = resumePlayback ? history.progress(bvid: bvid, cid: item.cid) : nil
        do {
            try await loadAndPlayOffline(
                videoTrack: tracks.video,
                audioTrack: tracks.audio,
                directory: directory,
                token: token,
                resumeAt: resume
            )
        } catch {
            guard token == runToken else { return }
            state = .failed(error.localizedDescription)
        }
    }

    /// 当前视频是否已有完整缓存（用于详情页缓存入口展示）。
    func cachedItem() -> CachedVideo? {
        VideoCacheStore.shared.cachedItem(bvid: bvid, cid: cid)
    }

    func cacheRequest() -> CacheDownloadRequest {
        CacheDownloadRequest(
            bvid: bvid,
            cid: cid,
            aid: aid,
            title: title,
            coverURL: coverURL?.absoluteString,
            ownerName: ownerName,
            ownerMid: ownerMid,
            duration: max(duration, Double(videoDurationSeconds)),
            pageTitle: pages.count > 1 ? currentPage?.part : nil
        )
    }

    /// 按所选清晰度开始缓存（含视频、音频与弹幕）。
    func startCacheDownload(qualityID: Int, qualityTitle: String) {
        guard cid > 0, aid > 0 else { return }
        VideoCacheStore.shared.startDownload(
            request: cacheRequest(),
            qualityID: qualityID,
            qualityTitle: qualityTitle,
            client: client
        )
    }

    /// 切换清晰度：复用已获取的播放地址列表，从当前进度继续播放。
    func selectQuality(_ qualityID: Int) async {
        guard offlineVideo == nil,
              state == .ready, qualityID != selectedQualityID,
              let info = playInfo, let dash = info.dash,
              let stream = PlaybackStreamSelection.pickVideoStream(dash: dash, preferredQuality: qualityID) else {
            return
        }
        let resume = currentTime
        recordHistory(force: true)
        runToken += 1
        let token = runToken
        resetPlayer()
        selectedQualityID = stream.id
        state = .loading("切换清晰度…")
        do {
            try await loadAndPlay(info: info, videoStream: stream, token: token, resumeAt: resume)
        } catch {
            guard token == runToken else { return }
            state = .failed(error.localizedDescription)
        }
    }

    /// 切换分 P：重新解析该分 P 的播放地址并恢复其观看进度。
    func selectPage(_ newCID: Int64) async {
        guard newCID != cid, pages.contains(where: { $0.cid == newCID }) else { return }
        recordHistory(force: true)
        let resume = resumePlayback ? history.progress(bvid: bvid, cid: newCID) : nil
        runToken += 1
        let token = runToken
        resetPlayer()
        lastHistoryRecordAt = .distantPast
        cid = newCID
        resetSubtitleState()
        loadSubtitles(for: newCID)
        state = .loading("切换分P…")
        do {
            let quality = selectedQualityID > 0 ? selectedQualityID : initialQuality
            let info = try await client.playURL(bvid: bvid, cid: newCID, quality: quality)
            guard token == runToken else { return }
            playInfo = info
            qualityOptions = PlaybackStreamSelection.qualityOptions(from: info)
            guard let dash = info.dash,
                  let stream = PlaybackStreamSelection.pickVideoStream(dash: dash, preferredQuality: selectedQualityID) else {
                throw PlayerError.noDashStream
            }
            selectedQualityID = stream.id
            try await loadAndPlay(info: info, videoStream: stream, token: token, resumeAt: resume)
        } catch {
            guard token == runToken else { return }
            state = .failed(error.localizedDescription)
        }
    }

    func stop() {
        saveProgress()
        runToken += 1
        interactionTask?.cancel()
        subtitleTask?.cancel()
        resetPlayer()
        try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation)
    }

    func saveProgress() {
        recordHistory(force: true)
    }

    // MARK: - 互动与字幕

    func toggleLike() async throws {
        guard aid > 0 else { return }
        let target = !liked
        try await client.setLike(aid: aid, liked: target)
        liked = target
        likeCount = max(0, likeCount + (target ? 1 : -1))
    }

    func giveCoin(count: Int) async throws {
        guard aid > 0 else { return }
        let clamped = min(max(count, 1), 2)
        try await client.addCoin(aid: aid, count: clamped)
        coined = max(coined, clamped)
    }

    func updateFavoriteState(_ favorited: Bool) {
        guard favorited != self.favorited else { return }
        self.favorited = favorited
        favoriteCount = max(0, favoriteCount + (favorited ? 1 : -1))
    }

    func sendDanmaku(message: String, mode: Int) async throws {
        guard aid > 0, cid > 0 else { return }
        try await client.sendDanmaku(
            bvid: bvid,
            cid: cid,
            message: message,
            progress: currentTime,
            mode: mode
        )
    }

    private func loadInteractionState() {
        let targetAid = aid
        interactionTask?.cancel()
        interactionTask = Task { [weak self] in
            guard let self else { return }
            guard let state = try? await self.client.interactionState(aid: targetAid) else { return }
            guard !Task.isCancelled, self.aid == targetAid else { return }
            self.liked = state.liked
            self.coined = state.coined
            self.favorited = state.favorited
        }
    }

    private func resetSubtitleState() {
        subtitleTask?.cancel()
        subtitleTask = nil
        subtitleTracks = []
        subtitleCues = []
        selectedSubtitleLan = nil
        subtitlesEnabled = defaultSubtitlesVisible
    }

    private func loadSubtitles(for targetCID: Int64) {
        subtitleTask?.cancel()
        let targetAid = aid
        let targetBvid = bvid
        let preferred = preferredSubtitleLanguage
        subtitleTask = Task { [weak self] in
            guard let self else { return }
            let tracks = (try? await self.client.subtitles(aid: targetAid, cid: targetCID, bvid: targetBvid)) ?? []
            guard !Task.isCancelled, self.cid == targetCID else { return }
            self.subtitleTracks = tracks
            await self.fetchSubtitleCues(tracks: tracks, preferred: preferred, targetCID: targetCID)
        }
    }

    /// 切换字幕轨道（nil 为自动）：复用已拉取的轨道列表，只重新加载对应字幕内容。
    func selectSubtitleLanguage(_ language: String?) {
        preferredSubtitleLanguage = language
        subtitleTask?.cancel()
        let tracks = subtitleTracks
        let targetCID = cid
        guard targetCID > 0 else { return }
        subtitleTask = Task { [weak self] in
            guard let self else { return }
            await self.fetchSubtitleCues(tracks: tracks, preferred: language, targetCID: targetCID)
        }
    }

    private func fetchSubtitleCues(tracks: [SubtitleTrack], preferred: String?, targetCID: Int64) async {
        let usable = tracks.filter { $0.url != nil }
        let chosen: SubtitleTrack?
        if let preferred, let match = usable.first(where: { $0.lan == preferred }) {
            chosen = match
        } else {
            chosen = SubtitleTimeline.preferredTrack(from: usable)
        }
        guard let chosen, let url = chosen.url else {
            guard !Task.isCancelled, cid == targetCID else { return }
            selectedSubtitleLan = nil
            subtitleCues = []
            return
        }
        let cues = (try? await client.subtitleCues(url: url)) ?? []
        guard !Task.isCancelled, cid == targetCID else { return }
        selectedSubtitleLan = chosen.lan
        subtitleCues = cues
    }

    // MARK: - 播放控制

    func setPlaybackRate(_ rate: Double) {
        guard rate > 0, rate.isFinite else { return }
        playbackRate = rate
        player.defaultRate = Float(rate)
        if isPlaying {
            player.rate = Float(rate)
        }
    }

    func togglePlay() {
        guard state == .ready else { return }
        if player.timeControlStatus == .playing {
            player.pause()
            isPlaying = false
            saveProgress()
            return
        }
        if duration > 0, currentTime >= duration - 0.5 {
            player.seek(to: CMTime(seconds: 0, preferredTimescale: 600), toleranceBefore: .zero, toleranceAfter: .zero) { _ in }
            currentTime = 0
        }
        player.defaultRate = Float(playbackRate)
        player.play()
        isPlaying = true
    }

    func seek(to seconds: Double) {
        guard duration > 0 else { return }
        let clamped = min(max(0, seconds), max(0, duration - 0.2))
        player.seek(to: CMTime(seconds: clamped, preferredTimescale: 600), toleranceBefore: .zero, toleranceAfter: .zero) { [weak self] _ in
            Task { @MainActor in
                self?.currentTime = clamped
            }
        }
    }

    func seek(by delta: Double) {
        seek(to: currentTime + delta)
    }

    // MARK: - 内部

    private func loadAndPlay(info: PlayInfo, videoStream: PlayInfo.Stream, token: Int, resumeAt: Double?) async throws {
        guard let dash = info.dash, let audioStream = PlaybackStreamSelection.pickAudioStream(dash: dash) else {
            throw PlayerError.noDashStream
        }
        qualityText = PlaybackStreamSelection.qualityLabel(playInfo: info, stream: videoStream)
        state = .loading("准备播放流…")

        // 本地代理监听与轨道解析并行，省去串行等待端口就绪
        let server = DashProxyServer(http: mediaHTTP)
        self.server = server
        let portTask = Task { try await server.start() }
        async let videoTrackTask = DashTrack.load(stream: videoStream, kind: "video", http: mediaHTTP)
        async let audioTrackTask = DashTrack.load(stream: audioStream, kind: "audio", http: mediaHTTP)
        let (videoTrack, audioTrack): (DashTrack, DashTrack)
        do {
            (videoTrack, audioTrack) = try await (videoTrackTask, audioTrackTask)
        } catch {
            portTask.cancel()
            server.stop()
            throw error
        }
        guard token == runToken else {
            portTask.cancel()
            server.stop()
            return
        }
        try await startPlayback(
            videoTrack: videoTrack,
            audioTrack: audioTrack,
            dashDuration: dash.duration,
            server: server,
            portTask: portTask,
            localDirectory: nil,
            token: token,
            resumeAt: resumeAt
        )
    }

    private func loadAndPlayOffline(
        videoTrack: DashTrack,
        audioTrack: DashTrack,
        directory: URL,
        token: Int,
        resumeAt: Double?
    ) async throws {
        state = .loading("准备缓存播放…")
        let server = DashProxyServer(http: mediaHTTP)
        self.server = server
        let portTask = Task { try await server.start() }
        try await startPlayback(
            videoTrack: videoTrack,
            audioTrack: audioTrack,
            dashDuration: nil,
            server: server,
            portTask: portTask,
            localDirectory: directory,
            token: token,
            resumeAt: resumeAt
        )
    }

    /// 轨道就绪后的公共起播流程：本地代理 HLS → AVPlayer 就绪 → 恢复进度 → 按设置自动播放。
    private func startPlayback(
        videoTrack: DashTrack,
        audioTrack: DashTrack,
        dashDuration: Int?,
        server: DashProxyServer,
        portTask: Task<UInt16, Error>,
        localDirectory: URL?,
        token: Int,
        resumeAt: Double?
    ) async throws {
        server.configure(video: videoTrack, audio: audioTrack, localDirectory: localDirectory)
        // 在 AVPlayer 加载 HLS 之前，先并发预取恢复点（或开头）的 init 与首批分片（离线缓存直接读文件，无需预取）
        if localDirectory == nil {
            server.warmUp(startTime: resumeAt ?? 0)
        }
        let port = try await portTask.value
        guard token == runToken else {
            server.stop()
            return
        }
        guard let masterURL = URL(string: "http://127.0.0.1:\(port)/master.m3u8") else {
            throw PlayerError.invalidURL
        }

        let item = AVPlayerItem(url: masterURL)
        player.replaceCurrentItem(with: item)
        for _ in 0..<150 {
            if item.status == .readyToPlay || item.status == .failed { break }
            try? await Task.sleep(for: .milliseconds(100))
        }
        guard token == runToken else { return }
        guard item.status == .readyToPlay else {
            throw PlayerError.itemFailed(item.error?.localizedDescription ?? "加载超时")
        }

        let loadedDuration = (try? await item.asset.load(.duration))?.seconds ?? 0
        if loadedDuration.isFinite, loadedDuration > 0 {
            duration = loadedDuration
        } else if videoTrack.totalDuration > 0 {
            duration = videoTrack.totalDuration
        } else {
            duration = Double(dashDuration ?? 0)
        }

        installTimeObserver()
        state = .ready

        if let resumeAt, resumeAt > 0.5 {
            let target = min(resumeAt, max(0, duration - 0.5))
            await withCheckedContinuation { (continuation: CheckedContinuation<Void, Never>) in
                player.seek(to: CMTime(seconds: target, preferredTimescale: 600), toleranceBefore: .zero, toleranceAfter: .zero) { _ in
                    continuation.resume()
                }
            }
            guard token == runToken else { return }
            currentTime = target
        }
        player.defaultRate = Float(playbackRate)
        if autoPlay {
            player.playImmediately(atRate: Float(playbackRate))
            isPlaying = true
        } else {
            isPlaying = false
        }
    }

    private func recordHistory(force: Bool) {
        guard cid > 0, duration > 0, currentTime > 0 else { return }
        let now = Date()
        guard force || now.timeIntervalSince(lastHistoryRecordAt) >= 2 else { return }
        lastHistoryRecordAt = now
        let partTitle = pages.count > 1 ? currentPage?.part : nil
        history.record(
            bvid: bvid,
            cid: cid,
            title: title,
            partTitle: partTitle,
            progress: currentTime,
            duration: duration
        )
    }

    private func resetPlayer() {
        if let timeObserver {
            player.removeTimeObserver(timeObserver)
            self.timeObserver = nil
        }
        player.pause()
        player.replaceCurrentItem(with: nil)
        isPlaying = false
        currentTime = 0
        duration = 0
        server?.stop()
        server = nil
    }

    private func installTimeObserver() {
        if let timeObserver {
            player.removeTimeObserver(timeObserver)
            self.timeObserver = nil
        }
        let interval = CMTime(seconds: 0.5, preferredTimescale: 600)
        timeObserver = player.addPeriodicTimeObserver(forInterval: interval, queue: .main) { [weak self] time in
            let seconds = time.seconds
            Task { @MainActor in
                guard let self else { return }
                if seconds.isFinite, seconds >= 0 {
                    self.currentTime = seconds
                    self.recordHistory(force: false)
                }
                self.isPlaying = self.player.timeControlStatus == .playing
                if let itemError = self.player.currentItem?.error {
                    self.state = .failed(itemError.localizedDescription)
                    self.isPlaying = false
                }
            }
        }
    }
}
