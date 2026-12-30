import AVFoundation
import Foundation
import Observation

/// 直播推荐列表模型（分页加载）。
@MainActor
@Observable
final class LiveListModel {
    enum State: Equatable {
        case idle
        case loading
        case loaded
        case failed(String)
    }

    private(set) var rooms: [LiveRoom] = []
    private(set) var state: State = .idle
    private(set) var isLoadingMore = false
    private(set) var hasMore = false
    private(set) var loadMoreError: String?

    private let client: BiliClient
    private let pageSize = 12
    private var page = 0
    private var started = false
    private var generation = 0

    init(client: BiliClient) {
        self.client = client
    }

    func loadIfNeeded() async {
        guard !started else { return }
        started = true
        await reload()
    }

    func reload() async {
        generation += 1
        let currentGeneration = generation
        page = 0
        hasMore = false
        loadMoreError = nil
        state = .loading
        do {
            let items = try await client.liveRooms(page: 1, pageSize: pageSize)
            guard currentGeneration == generation else { return }
            rooms = items
            page = 1
            hasMore = items.count >= pageSize
            state = .loaded
        } catch {
            guard currentGeneration == generation else { return }
            state = .failed(error.localizedDescription)
        }
    }

    func loadMore() async {
        guard state == .loaded, hasMore, !isLoadingMore else { return }
        let currentGeneration = generation
        let nextPage = page + 1
        isLoadingMore = true
        loadMoreError = nil
        do {
            let items = try await client.liveRooms(page: nextPage, pageSize: pageSize)
            guard currentGeneration == generation else {
                isLoadingMore = false
                return
            }
            let existing = Set(rooms.map(\.id))
            rooms.append(contentsOf: items.filter { !existing.contains($0.id) })
            page = nextPage
            hasMore = items.count >= pageSize
        } catch {
            guard currentGeneration == generation else {
                isLoadingMore = false
                return
            }
            loadMoreError = error.localizedDescription
        }
        isLoadingMore = false
    }
}

/// 直播间播放状态。
enum LivePlayState: Equatable {
    case idle
    case loading(String)
    case ready
    case offline(String)
    case failed(String)
}

/// 直播间模型：查开播状态 → 取 HLS 地址 → AVPlayer 播放（失败自动切换备用线路）。
@MainActor
@Observable
final class LiveRoomModel {
    let room: LiveRoom
    let player = AVPlayer()
    private(set) var state: LivePlayState = .idle
    private(set) var detail: LiveRoomDetail?
    private(set) var isPlaying = false
    private(set) var qualityOptions: [LiveQualityOption] = []
    private(set) var selectedQualityID = 10000
    private(set) var isSwitchingQuality = false

    private let client: BiliClient
    private var streamURLs: [URL] = []
    private var candidateIndex = 0
    private var candidateToken = 0
    private var runToken = 0
    private var statusObservation: NSKeyValueObservation?

    init(room: LiveRoom, client: BiliClient) {
        self.room = room
        self.client = client
    }

    var title: String {
        if let detail, !detail.title.isEmpty { return detail.title }
        return room.title
    }

    var ownerName: String {
        if !room.uname.isEmpty { return room.uname }
        return detail?.uid.description ?? ""
    }

    var onlineText: String {
        let value = detail?.online ?? room.online
        return value > 0 ? BiliFormat.count(value) : "—"
    }

    var areaText: String {
        let parent = detail?.parentAreaName.isEmpty == false ? (detail?.parentAreaName ?? "") : room.parentAreaName
        let area = detail?.areaName.isEmpty == false ? (detail?.areaName ?? "") : room.areaName
        return [parent, area].filter { !$0.isEmpty }.joined(separator: " · ")
    }

    var currentQualityTitle: String {
        qualityOptions.first { $0.id == selectedQualityID }?.title
            ?? LivePlayPayload.defaultQualityName(selectedQualityID)
    }

    func start() async {
        runToken += 1
        let token = runToken
        resetPlayer()
        state = .loading("连接直播间…")
        let roomID = room.roomID
        let preferredQN = selectedQualityID
        do {
            // 开播状态与播放地址并行请求，缩短进入直播间的等待
            async let infoTask = client.liveRoomDetail(roomID: roomID)
            async let playTask = client.livePlayInfo(roomID: roomID, qn: preferredQN)
            let info = try await infoTask
            guard token == runToken else { return }
            detail = info
            switch info.liveStatus {
            case 1:
                break
            case 2:
                state = .offline("主播暂未开播（轮播中）")
                return
            default:
                state = .offline("主播暂未开播")
                return
            }
            state = .loading("解析直播流…")
            let play = try await playTask
            guard token == runToken else { return }
            guard !play.urls.isEmpty else {
                state = .failed("暂时没有可用的直播流")
                return
            }
            apply(play)
            activateAudioSession()
            state = .ready
            playCandidate()
        } catch {
            guard token == runToken else { return }
            state = .failed(error.localizedDescription)
        }
    }

    private func apply(_ play: LivePlayInfo) {
        streamURLs = play.urls
        candidateIndex = 0
        if !play.qualities.isEmpty {
            qualityOptions = play.qualities
        }
        selectedQualityID = play.currentQN
    }

    /// 切换清晰度：重新拉取对应 qn 的直播流地址并保持当前播放状态。
    func setQuality(_ qn: Int) async {
        guard state == .ready, qn != selectedQualityID, !isSwitchingQuality else { return }
        isSwitchingQuality = true
        let token = runToken
        let wasPlaying = isPlaying
        do {
            let play = try await client.livePlayInfo(roomID: room.roomID, qn: qn)
            guard token == runToken, !play.urls.isEmpty else {
                isSwitchingQuality = false
                return
            }
            apply(play)
            isSwitchingQuality = false
            playCandidate(autoplay: wasPlaying)
        } catch {
            isSwitchingQuality = false
        }
    }

    func retry() async {
        await start()
    }

    func togglePlay() {
        guard state == .ready else { return }
        if isPlaying {
            player.pause()
            isPlaying = false
        } else {
            player.play()
            isPlaying = true
        }
    }

    func stop() {
        runToken += 1
        resetPlayer()
        try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation)
    }

    private func resetPlayer() {
        candidateToken += 1
        statusObservation?.invalidate()
        statusObservation = nil
        player.pause()
        player.replaceCurrentItem(with: nil)
        isPlaying = false
        streamURLs = []
        candidateIndex = 0
    }

    private func activateAudioSession() {
        let session = AVAudioSession.sharedInstance()
        try? session.setCategory(.playback, mode: .moviePlayback)
        try? session.setActive(true)
    }

    private func playCandidate(autoplay: Bool = true) {
        guard candidateIndex < streamURLs.count else {
            state = .failed("直播流播放失败，请重试")
            isPlaying = false
            return
        }
        candidateToken += 1
        let token = candidateToken
        let url = streamURLs[candidateIndex]
        let item = AVPlayerItem(url: url)
        statusObservation?.invalidate()
        statusObservation = item.observe(\.status, options: [.new]) { [weak self] observed, _ in
            let failed = observed.status == .failed
            Task { @MainActor [weak self] in
                self?.handleItemStatus(failed: failed, token: token)
            }
        }
        player.replaceCurrentItem(with: item)
        if autoplay {
            player.play()
            isPlaying = true
        } else {
            isPlaying = false
        }
    }

    private func handleItemStatus(failed: Bool, token: Int) {
        guard token == candidateToken, state == .ready, failed else { return }
        candidateIndex += 1
        if candidateIndex < streamURLs.count {
            playCandidate()
        } else {
            candidateToken += 1
            statusObservation?.invalidate()
            statusObservation = nil
            isPlaying = false
            state = .failed("直播流播放失败，请重试")
        }
    }
}
