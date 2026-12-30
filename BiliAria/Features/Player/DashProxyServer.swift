import Foundation
import Network
import os

struct DashProxyError: Error, CustomStringConvertible {
    let message: String
    init(_ message: String) { self.message = message }
    var description: String { message }
}

private struct RangeFetchFailure: Error, Sendable {
    let message: String
}

/// 本地 HLS 代理：AVPlayer 从 127.0.0.1 拉 m3u8 与分片，代理带 Range 向 B 站 CDN 取字节。
/// - 预取恢复点附近的 init / 分片，与 AVPlayer 加载 HLS 重叠，缩短起播与恢复进度等待；
/// - 最近分片内存缓存 + 同分片请求合并，避免重复回源；
/// - 主 CDN 迟迟不返回时并行向备用地址兜底，避免被个别慢节点卡住。
@MainActor
final class DashProxyServer {
    private let http: BiliHTTP
    private var video: DashTrack?
    private var audio: DashTrack?
    private var localDirectory: URL?
    private var listener: NWListener?
    private(set) var port: UInt16 = 0
    private let queue = DispatchQueue(label: "biliaria.dash.proxy")

    private var cache: [String: Data] = [:]
    private var cacheOrder: [String] = []
    private var cacheBytes = 0
    private let cacheLimitBytes = 32 * 1024 * 1024
    private var inflight: [String: Task<Data, Error>] = [:]
    private var warmTasks: [Task<Void, Never>] = []

    init(http: BiliHTTP) {
        self.http = http
    }

    /// 轨道解析完成后注入；可在监听端口启动之后再调用。传入 localDirectory 时直接从缓存文件读取，不再回源。
    func configure(video: DashTrack, audio: DashTrack, localDirectory: URL? = nil) {
        self.video = video
        self.audio = audio
        self.localDirectory = localDirectory
    }

    func start() async throws -> UInt16 {
        let listener = try NWListener(using: .tcp, on: .any)
        self.listener = listener
        listener.newConnectionHandler = { [weak self] connection in
            Task { @MainActor in
                await self?.handle(connection)
            }
        }
        let resumed = OSAllocatedUnfairLock(initialState: false)
        let assignedPort: UInt16 = try await withCheckedThrowingContinuation { continuation in
            listener.stateUpdateHandler = { state in
                func claim() -> Bool {
                    resumed.withLock { done in
                        if done { return false }
                        done = true
                        return true
                    }
                }
                switch state {
                case .ready:
                    guard claim() else { return }
                    if let port = listener.port?.rawValue {
                        continuation.resume(returning: port)
                    } else {
                        continuation.resume(throwing: DashProxyError("listener ready without port"))
                    }
                case .failed(let error):
                    guard claim() else { return }
                    continuation.resume(throwing: error)
                case .cancelled:
                    guard claim() else { return }
                    continuation.resume(throwing: CancellationError())
                default:
                    break
                }
            }
            listener.start(queue: queue)
        }
        port = assignedPort
        return assignedPort
    }

    func stop() {
        listener?.cancel()
        listener = nil
        warmTasks.forEach { $0.cancel() }
        warmTasks.removeAll()
        inflight.values.forEach { $0.cancel() }
        inflight.removeAll()
        cache.removeAll()
        cacheOrder.removeAll()
        cacheBytes = 0
        localDirectory = nil
    }

    /// 立即在后台并发预取恢复点（或开头）的 init 与后续若干分片。
    func warmUp(startTime: Double) {
        guard localDirectory == nil, let video, let audio else { return }
        let resume = max(startTime, 0)
        prefetch(kind: "v", track: video, startTime: resume, ahead: 6)
        prefetch(kind: "a", track: audio, startTime: resume, ahead: 8)
    }

    private func prefetch(kind: String, track: DashTrack, startTime: Double, ahead: Int) {
        let startIndex = Self.segmentIndex(at: startTime, in: track)
        let end = min(startIndex + ahead, track.segments.count)
        guard startIndex < end else { return }
        let task = Task { [weak self] in
            guard let self else { return }
            await withTaskGroup(of: Void.self) { group in
                group.addTask { _ = try? await self.initBytes(kind: kind, track: track) }
                for index in startIndex..<end {
                    group.addTask { _ = try? await self.segmentBytes(kind: kind, track: track, index: index) }
                }
            }
        }
        warmTasks.append(task)
    }

    static func segmentIndex(at time: Double, in track: DashTrack) -> Int {
        guard !track.segments.isEmpty else { return 0 }
        let target = max(time, 0)
        var accumulated = 0.0
        for (index, segment) in track.segments.enumerated() {
            accumulated += segment.duration
            if target < accumulated { return index }
        }
        return track.segments.count - 1
    }

    private func handle(_ connection: NWConnection) async {
        connection.start(queue: queue)
        do {
            let head = try await readHead(connection)
            let path = requestPath(from: head)
            let (contentType, body) = try await route(path)
            try await sendResponse(connection, contentType: contentType, body: body)
        } catch {
            connection.cancel()
        }
    }

    private func readHead(_ connection: NWConnection) async throws -> String {
        var buffer = Data()
        let terminator = Data("\r\n\r\n".utf8)
        while buffer.count < 65536 {
            let chunk: Data = try await withCheckedThrowingContinuation { continuation in
                connection.receive(minimumIncompleteLength: 1, maximumLength: 65536) { data, _, _, error in
                    if let error {
                        continuation.resume(throwing: error)
                    } else {
                        continuation.resume(returning: data ?? Data())
                    }
                }
            }
            if chunk.isEmpty { break }
            buffer.append(chunk)
            if let range = buffer.range(of: terminator) {
                return String(data: buffer.subdata(in: 0..<range.lowerBound), encoding: .utf8) ?? ""
            }
        }
        return String(data: buffer, encoding: .utf8) ?? ""
    }

    private func requestPath(from head: String) -> String {
        guard let line = head.split(separator: "\r\n").first else { return "" }
        let parts = line.split(separator: " ")
        guard parts.count >= 2 else { return "" }
        return String(parts[1])
    }

    private func route(_ rawPath: String) async throws -> (String, Data) {
        let path = rawPath.split(separator: "?").first.map(String.init) ?? rawPath
        let base = "http://127.0.0.1:\(port)"
        guard let video, let audio else {
            throw DashProxyError("tracks not ready")
        }
        switch path {
        case "/master.m3u8":
            return ("application/vnd.apple.mpegurl", Data(DashHLSPlaylist.master(base: base, video: video, audio: audio).utf8))
        case "/video.m3u8":
            return ("application/vnd.apple.mpegurl", Data(DashHLSPlaylist.media(base: base, track: video, prefix: "v").utf8))
        case "/audio.m3u8":
            return ("application/vnd.apple.mpegurl", Data(DashHLSPlaylist.media(base: base, track: audio, prefix: "a").utf8))
        case "/v/init":
            return ("video/mp4", try await initBytes(kind: "v", track: video))
        case "/a/init":
            return ("audio/mp4", try await initBytes(kind: "a", track: audio))
        default:
            break
        }
        if path.hasPrefix("/v/seg/"), let index = Int(path.dropFirst("/v/seg/".count)), video.segments.indices.contains(index) {
            return ("video/mp4", try await segmentBytes(kind: "v", track: video, index: index))
        }
        if path.hasPrefix("/a/seg/"), let index = Int(path.dropFirst("/a/seg/".count)), audio.segments.indices.contains(index) {
            return ("audio/mp4", try await segmentBytes(kind: "a", track: audio, index: index))
        }
        throw DashProxyError("404 \(path)")
    }

    // MARK: - 缓存与回源

    private func initBytes(kind: String, track: DashTrack) async throws -> Data {
        if let file = localFileURL(kind: kind, name: "init") {
            return try await cached(key: "/\(kind)/init") {
                try Data(contentsOf: file, options: .mappedIfSafe)
            }
        }
        return try await cached(key: "/\(kind)/init") {
            try await self.fetchRange(track: track, offset: track.initRange.offset, length: track.initRange.length)
        }
    }

    private func segmentBytes(kind: String, track: DashTrack, index: Int) async throws -> Data {
        if let file = localFileURL(kind: kind, name: "seg-\(index)") {
            return try await cached(key: "/\(kind)/seg/\(index)") {
                try Data(contentsOf: file, options: .mappedIfSafe)
            }
        }
        let segment = track.segments[index]
        return try await cached(key: "/\(kind)/seg/\(index)") {
            try await self.fetchRange(track: track, offset: segment.offset, length: segment.length)
        }
    }

    private func localFileURL(kind: String, name: String) -> URL? {
        guard let localDirectory else { return nil }
        let prefix = kind == "v" ? "video" : "audio"
        return localDirectory.appendingPathComponent("\(prefix)-\(name).bin")
    }

    private func cached(key: String, load: @escaping @MainActor () async throws -> Data) async throws -> Data {
        if let data = cache[key] { return data }
        if let task = inflight[key] { return try await task.value }
        let task = Task { @MainActor in try await load() }
        inflight[key] = task
        do {
            let data = try await task.value
            inflight[key] = nil
            storeCache(key: key, data: data)
            return data
        } catch {
            inflight[key] = nil
            throw error
        }
    }

    private func storeCache(key: String, data: Data) {
        guard data.count <= cacheLimitBytes, cache[key] == nil else { return }
        cache[key] = data
        cacheOrder.append(key)
        cacheBytes += data.count
        while cacheBytes > cacheLimitBytes, let oldest = cacheOrder.first {
            cacheOrder.removeFirst()
            if let removed = cache.removeValue(forKey: oldest) {
                cacheBytes -= removed.count
            }
        }
    }

    private func fetchRange(track: DashTrack, offset: Int, length: Int) async throws -> Data {
        let urls = track.baseURLs.compactMap { URL(string: $0) }
        guard let primary = urls.first else {
            throw DashProxyError("\(track.kind): no base url")
        }
        let backups = Array(urls.dropFirst())
        if backups.isEmpty {
            return try await attemptFetch(track: track, url: primary, offset: offset, length: length)
        }
        // 主地址 500ms 内没完成就并行启动备用地址；任一成功即返回，避免被个别慢节点长时间卡住
        return try await withThrowingTaskGroup(of: Result<Data, RangeFetchFailure>.self) { group in
            group.addTask {
                do {
                    return .success(try await self.attemptFetch(track: track, url: primary, offset: offset, length: length))
                } catch {
                    return .failure(RangeFetchFailure(message: String(describing: error)))
                }
            }
            group.addTask {
                try? await Task.sleep(for: .milliseconds(500))
                guard !Task.isCancelled else {
                    return .failure(RangeFetchFailure(message: "cancelled"))
                }
                var lastFailure = RangeFetchFailure(message: "\(track.kind): backup failed")
                for url in backups {
                    guard !Task.isCancelled else { break }
                    do {
                        return .success(try await self.attemptFetch(track: track, url: url, offset: offset, length: length))
                    } catch {
                        lastFailure = RangeFetchFailure(message: String(describing: error))
                    }
                }
                return .failure(lastFailure)
            }
            var firstFailure: RangeFetchFailure?
            while let result = try await group.next() {
                switch result {
                case .success(let data):
                    group.cancelAll()
                    return data
                case .failure(let failure):
                    if firstFailure == nil { firstFailure = failure }
                }
            }
            throw DashProxyError(firstFailure?.message ?? "\(track.kind): range fetch failed")
        }
    }

    private func attemptFetch(track: DashTrack, url: URL, offset: Int, length: Int) async throws -> Data {
        let data = try await http.data(for: url, headers: ["Range": "bytes=\(offset)-\(offset + length - 1)"])
        if data.count == length { return data }
        if data.count >= offset + length { return data.subdata(in: offset..<(offset + length)) }
        throw DashProxyError("\(track.kind): range \(offset)+\(length) short response \(data.count)")
    }

    private func sendResponse(_ connection: NWConnection, contentType: String, body: Data) async throws {
        let header = "HTTP/1.1 200 OK\r\nContent-Type: \(contentType)\r\nContent-Length: \(body.count)\r\nConnection: close\r\n\r\n"
        var payload = Data(header.utf8)
        payload.append(body)
        try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<Void, Error>) in
            connection.send(content: payload, contentContext: .defaultMessage, isComplete: false, completion: .contentProcessed { error in
                if let error {
                    continuation.resume(throwing: error)
                    return
                }
                connection.send(content: nil, contentContext: .finalMessage, isComplete: true, completion: .contentProcessed { _ in
                    connection.cancel()
                    continuation.resume()
                })
            })
        }
    }
}
