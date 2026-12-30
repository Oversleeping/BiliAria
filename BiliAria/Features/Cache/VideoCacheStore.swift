import Foundation
import Observation

struct CachedVideo: Codable, Identifiable, Sendable, Equatable {
    let id: String
    let bvid: String
    let cid: Int64
    let aid: Int64
    let title: String
    let coverURL: String?
    let ownerName: String
    let ownerMid: Int64
    let duration: Double
    let qualityID: Int
    let qualityTitle: String
    let qualityText: String
    let pageTitle: String?
    let createdAt: Date
    let totalBytes: Int64
    let danmakuSegments: Int
    let danmakuCount: Int
}

struct CacheDownloadRequest: Sendable {
    let bvid: String
    let cid: Int64
    let aid: Int64
    let title: String
    let coverURL: String?
    let ownerName: String
    let ownerMid: Int64
    let duration: Double
    let pageTitle: String?
}

struct CacheDownloadState: Equatable {
    enum Phase: Equatable {
        case downloading
        case fetchingDanmaku
        case failed(String)
    }

    var phase: Phase
    var receivedBytes: Int64
    var totalBytes: Int64

    var fraction: Double {
        guard totalBytes > 0 else { return 0 }
        return min(max(Double(receivedBytes) / Double(totalBytes), 0), 1)
    }
}

enum CacheError: LocalizedError {
    case noStream
    case rangeFailed
    case rangeShort(length: Int, got: Int)
    case missingFiles

    var errorDescription: String? {
        switch self {
        case .noStream: return "没有可下载的 DASH 流"
        case .rangeFailed: return "分片下载失败"
        case .rangeShort(let length, let got): return "分片长度异常（应为 \(length)，实际 \(got)）"
        case .missingFiles: return "缓存文件缺失或已损坏"
        }
    }
}

/// 离线缓存：按清晰度下载 DASH 音视频分片（原始 fMP4 分片文件）+ 弹幕分段，
/// 保存索引供「我的缓存」展示，并供播放器通过本地 HLS 代理离线播放。
@MainActor
@Observable
final class VideoCacheStore {
    static let shared = VideoCacheStore()

    private(set) var items: [CachedVideo] = []
    private(set) var states: [String: CacheDownloadState] = [:]

    private let fileManager = FileManager.default
    private let baseDirectory: URL
    private let indexURL: URL
    private let mediaHTTP = BiliHTTP(resourceTimeout: 120)
    private var tasks: [String: Task<Void, Never>] = [:]

    init(baseDirectory: URL? = nil) {
        let root = baseDirectory ?? Self.defaultBaseDirectory()
        self.baseDirectory = root
        self.indexURL = root.appendingPathComponent("index.json")
        try? fileManager.createDirectory(at: root, withIntermediateDirectories: true)
        loadIndex()
    }

    private static func defaultBaseDirectory() -> URL {
        let support = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
            ?? FileManager.default.temporaryDirectory
        return support.appendingPathComponent("VideoCache", isDirectory: true)
    }

    // MARK: - 查询

    static func cacheID(bvid: String, cid: Int64, qualityID: Int) -> String {
        "\(bvid)-\(cid)-\(qualityID)"
    }

    func directory(for id: String) -> URL {
        baseDirectory.appendingPathComponent(id, isDirectory: true)
    }

    func cachedItem(bvid: String, cid: Int64) -> CachedVideo? {
        items.first { $0.bvid == bvid && $0.cid == cid }
    }

    func cachedItem(bvid: String, cid: Int64, qualityID: Int) -> CachedVideo? {
        let id = Self.cacheID(bvid: bvid, cid: cid, qualityID: qualityID)
        return items.first { $0.id == id }
    }

    var totalBytes: Int64 {
        items.reduce(0) { $0 + $1.totalBytes }
    }

    // MARK: - 下载

    func startDownload(
        request: CacheDownloadRequest,
        qualityID: Int,
        qualityTitle: String,
        client: BiliClient
    ) {
        let id = Self.cacheID(bvid: request.bvid, cid: request.cid, qualityID: qualityID)
        guard tasks[id] == nil, !items.contains(where: { $0.id == id }) else { return }
        states[id] = CacheDownloadState(phase: .downloading, receivedBytes: 0, totalBytes: 0)
        let task = Task { @MainActor [weak self] in
            guard let self else { return }
            await self.performDownload(
                id: id,
                request: request,
                qualityID: qualityID,
                qualityTitle: qualityTitle,
                client: client
            )
        }
        tasks[id] = task
    }

    func cancelDownload(id: String) {
        tasks[id]?.cancel()
        tasks[id] = nil
        states[id] = nil
        try? fileManager.removeItem(at: baseDirectory.appendingPathComponent(id + ".partial", isDirectory: true))
    }

    func dismissFailure(id: String) {
        if case .failed = states[id]?.phase {
            states[id] = nil
        }
    }

    func delete(id: String) {
        tasks[id]?.cancel()
        tasks[id] = nil
        states[id] = nil
        try? fileManager.removeItem(at: directory(for: id))
        try? fileManager.removeItem(at: baseDirectory.appendingPathComponent(id + ".partial", isDirectory: true))
        let before = items.count
        items.removeAll { $0.id == id }
        if items.count != before {
            persistIndex()
        }
    }

    private func performDownload(
        id: String,
        request: CacheDownloadRequest,
        qualityID: Int,
        qualityTitle: String,
        client: BiliClient
    ) async {
        let partial = baseDirectory.appendingPathComponent(id + ".partial", isDirectory: true)
        let final = directory(for: id)
        do {
            try? fileManager.removeItem(at: partial)
            try fileManager.createDirectory(at: partial, withIntermediateDirectories: true)

            let info = try await client.playURL(bvid: request.bvid, cid: request.cid, quality: qualityID)
            guard let dash = info.dash,
                  let videoStream = PlaybackStreamSelection.pickVideoStream(dash: dash, preferredQuality: qualityID),
                  let audioStream = PlaybackStreamSelection.pickAudioStream(dash: dash) else {
                throw CacheError.noStream
            }
            let actualQualityTitle = PlaybackStreamSelection.qualityTitle(in: info, qualityID: videoStream.id)
            let http = mediaHTTP
            async let videoTrackTask = DashTrack.load(stream: videoStream, kind: "video", http: http)
            async let audioTrackTask = DashTrack.load(stream: audioStream, kind: "audio", http: http)
            var (videoTrack, audioTrack) = try await (videoTrackTask, audioTrackTask)
            try Task.checkCancellation()

            // 自动化测试可用环境变量截取前几个分片，验证下载与离线播放链路
            if let limit = ProcessInfo.processInfo.environment["BILIARIA_CACHE_LIMIT_SEGMENTS"].flatMap(Int.init), limit > 0 {
                videoTrack = Self.truncated(videoTrack, maxSegments: limit)
                audioTrack = Self.truncated(audioTrack, maxSegments: limit)
            }

            let jobs = Self.makeJobs(videoTrack: videoTrack, audioTrack: audioTrack)
            let totalBytes = jobs.reduce(Int64(0)) { $0 + Int64($1.length) }
            states[id] = CacheDownloadState(phase: .downloading, receivedBytes: 0, totalBytes: totalBytes)

            try JSONEncoder().encode(videoTrack).write(to: partial.appendingPathComponent("video.json"), options: .atomic)
            try JSONEncoder().encode(audioTrack).write(to: partial.appendingPathComponent("audio.json"), options: .atomic)

            _ = try await Self.downloadJobs(jobs, directory: partial, http: http) { [weak self] completed in
                await self?.setProgress(id: id, received: completed)
            }
            try Task.checkCancellation()

            if var state = states[id] {
                state.phase = .fetchingDanmaku
                state.receivedBytes = state.totalBytes
                states[id] = state
            }
            let duration = videoTrack.totalDuration > 0 ? videoTrack.totalDuration : max(request.duration, 1)
            let segmentCount = max(1, Int(ceil(duration / DanmakuModel.segmentLength)))
            var danmakuSegments: [[DanmakuRaw]] = []
            for index in 1...segmentCount {
                try Task.checkCancellation()
                let segment = (try? await client.danmakuSegment(cid: request.cid, aid: request.aid, segmentIndex: index)) ?? []
                danmakuSegments.append(segment)
            }
            try JSONEncoder().encode(danmakuSegments).write(
                to: partial.appendingPathComponent("danmaku.json"),
                options: .atomic
            )
            try Task.checkCancellation()

            let item = CachedVideo(
                id: id,
                bvid: request.bvid,
                cid: request.cid,
                aid: request.aid,
                title: request.title.isEmpty ? "未命名视频" : request.title,
                coverURL: request.coverURL,
                ownerName: request.ownerName,
                ownerMid: request.ownerMid,
                duration: duration,
                qualityID: videoStream.id,
                qualityTitle: actualQualityTitle.isEmpty ? qualityTitle : actualQualityTitle,
                qualityText: PlaybackStreamSelection.qualityLabel(playInfo: info, stream: videoStream),
                pageTitle: request.pageTitle,
                createdAt: Date(),
                totalBytes: totalBytes,
                danmakuSegments: danmakuSegments.count,
                danmakuCount: danmakuSegments.reduce(0) { $0 + $1.count }
            )
            try? fileManager.removeItem(at: final)
            try fileManager.moveItem(at: partial, to: final)
            items.removeAll { $0.id == id }
            items.insert(item, at: 0)
            persistIndex()
            states[id] = nil
            tasks[id] = nil
        } catch is CancellationError {
            try? fileManager.removeItem(at: partial)
            states[id] = nil
            tasks[id] = nil
        } catch {
            try? fileManager.removeItem(at: partial)
            if Task.isCancelled {
                states[id] = nil
            } else {
                states[id] = CacheDownloadState(
                    phase: .failed(error.localizedDescription),
                    receivedBytes: 0,
                    totalBytes: 0
                )
            }
            tasks[id] = nil
        }
    }

    private func setProgress(id: String, received: Int64) {
        guard var state = states[id] else { return }
        state.receivedBytes = min(received, state.totalBytes > 0 ? state.totalBytes : received)
        states[id] = state
    }

    private static func truncated(_ track: DashTrack, maxSegments: Int) -> DashTrack {
        let picked = Array(track.segments.prefix(max(1, maxSegments)))
        let total = picked.reduce(0.0) { $0 + $1.duration }
        return DashTrack(
            kind: track.kind,
            baseURLs: track.baseURLs,
            initRange: track.initRange,
            segments: picked,
            totalDuration: total,
            maxSegmentDuration: picked.map(\.duration).max() ?? track.maxSegmentDuration,
            codecs: track.codecs,
            bandwidth: track.bandwidth,
            width: track.width,
            height: track.height,
            qualityID: track.qualityID,
            codecid: track.codecid
        )
    }

    // MARK: - 索引持久化

    private func loadIndex() {
        if let data = try? Data(contentsOf: indexURL),
           let decoded = try? JSONDecoder().decode([CachedVideo].self, from: data) {
            items = decoded.filter { fileManager.fileExists(atPath: directory(for: $0.id).path) }
        } else {
            items = []
        }
        cleanupOrphans()
    }

    private func persistIndex() {
        if let data = try? JSONEncoder().encode(items) {
            try? data.write(to: indexURL, options: .atomic)
        }
    }

    /// 清理未完成/损坏的缓存目录（例如下载中途 App 被退出留下的 .partial）。
    private func cleanupOrphans() {
        let keep = Set(items.map(\.id))
        guard let entries = try? fileManager.contentsOfDirectory(at: baseDirectory, includingPropertiesForKeys: nil) else {
            return
        }
        for entry in entries {
            let name = entry.lastPathComponent
            if name == "index.json" { continue }
            if name.hasSuffix(".partial") || !keep.contains(name) {
                try? fileManager.removeItem(at: entry)
            }
        }
    }

    // MARK: - 离线读取（非隔离，供播放器与弹幕加载）

    nonisolated static func loadTracks(directory: URL) throws -> (video: DashTrack, audio: DashTrack) {
        let decoder = JSONDecoder()
        let videoData = try Data(contentsOf: directory.appendingPathComponent("video.json"))
        let audioData = try Data(contentsOf: directory.appendingPathComponent("audio.json"))
        return (try decoder.decode(DashTrack.self, from: videoData), try decoder.decode(DashTrack.self, from: audioData))
    }

    nonisolated static func loadDanmakuSegments(directory: URL) -> [[DanmakuRaw]] {
        guard let data = try? Data(contentsOf: directory.appendingPathComponent("danmaku.json")),
              let segments = try? JSONDecoder().decode([[DanmakuRaw]].self, from: data) else {
            return []
        }
        return segments
    }

    // MARK: - 分片下载

    private struct DownloadJob: Sendable {
        let fileName: String
        let urls: [String]
        let offset: Int
        let length: Int

        func run(in directory: URL, http: BiliHTTP) async throws -> Int64 {
            let data = try await Self.fetchRange(urls: urls, offset: offset, length: length, http: http)
            try data.write(to: directory.appendingPathComponent(fileName), options: .atomic)
            return Int64(data.count)
        }

        static func fetchRange(urls: [String], offset: Int, length: Int, http: BiliHTTP) async throws -> Data {
            let candidates = urls.compactMap { URL(string: $0) }
            guard !candidates.isEmpty else { throw CacheError.noStream }
            var lastError: Error = CacheError.rangeFailed
            for attempt in 0..<2 {
                for url in candidates {
                    try Task.checkCancellation()
                    do {
                        let data = try await http.data(
                            for: url,
                            headers: ["Range": "bytes=\(offset)-\(offset + length - 1)"]
                        )
                        if data.count == length { return data }
                        if data.count >= offset + length { return data.subdata(in: offset..<(offset + length)) }
                        lastError = CacheError.rangeShort(length: length, got: data.count)
                    } catch is CancellationError {
                        throw CancellationError()
                    } catch {
                        lastError = error
                    }
                }
                if attempt == 0 {
                    try? await Task.sleep(for: .milliseconds(300))
                }
            }
            throw lastError
        }
    }

    private nonisolated static func makeJobs(videoTrack: DashTrack, audioTrack: DashTrack) -> [DownloadJob] {
        var jobs: [DownloadJob] = []
        jobs.append(DownloadJob(
            fileName: "video-init.bin",
            urls: videoTrack.baseURLs,
            offset: videoTrack.initRange.offset,
            length: videoTrack.initRange.length
        ))
        for (index, segment) in videoTrack.segments.enumerated() {
            jobs.append(DownloadJob(
                fileName: "video-seg-\(index).bin",
                urls: videoTrack.baseURLs,
                offset: segment.offset,
                length: segment.length
            ))
        }
        jobs.append(DownloadJob(
            fileName: "audio-init.bin",
            urls: audioTrack.baseURLs,
            offset: audioTrack.initRange.offset,
            length: audioTrack.initRange.length
        ))
        for (index, segment) in audioTrack.segments.enumerated() {
            jobs.append(DownloadJob(
                fileName: "audio-seg-\(index).bin",
                urls: audioTrack.baseURLs,
                offset: segment.offset,
                length: segment.length
            ))
        }
        return jobs
    }

    private nonisolated static func downloadJobs(
        _ jobs: [DownloadJob],
        directory: URL,
        http: BiliHTTP,
        onProgress: @escaping @Sendable (Int64) async -> Void
    ) async throws -> Int64 {
        try await withThrowingTaskGroup(of: Int64.self) { group in
            let maxConcurrent = 4
            var nextIndex = 0
            var completed: Int64 = 0
            while nextIndex < min(maxConcurrent, jobs.count) {
                let job = jobs[nextIndex]
                nextIndex += 1
                group.addTask { try await job.run(in: directory, http: http) }
            }
            while let bytes = try await group.next() {
                completed += bytes
                await onProgress(completed)
                if Task.isCancelled {
                    group.cancelAll()
                    throw CancellationError()
                }
                if nextIndex < jobs.count {
                    let job = jobs[nextIndex]
                    nextIndex += 1
                    group.addTask { try await job.run(in: directory, http: http) }
                }
            }
            return completed
        }
    }
}
