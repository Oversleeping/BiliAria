import Foundation
import Observation

/// 直播弹幕连接模型：WBI 取 token → WebSocket 握手鉴权 → 心跳 + 解压收包。
@MainActor
@Observable
final class LiveChatModel {
    enum ConnectionState: Equatable {
        case idle
        case connecting
        case connected
        case disconnected
    }

    private(set) var messages: [LiveChatMessage] = []
    private(set) var state: ConnectionState = .idle

    private var socket: URLSessionWebSocketTask?
    private var receiveTask: Task<Void, Never>?
    private var heartbeatTask: Task<Void, Never>?
    private var generation = 0
    private var buffer = Data()
    private let maxMessages = 150

    func connect(roomID: Int64, client: BiliClient) {
        disconnect()
        generation += 1
        let gen = generation
        state = .connecting
        receiveTask = Task { [weak self] in
            guard let self else { return }
            do {
                let config = try await client.liveDanmakuConfig(roomID: roomID)
                guard !Task.isCancelled, self.generation == gen else { return }
                guard let url = config.websocketURL else {
                    self.state = .disconnected
                    return
                }
                var request = URLRequest(url: url)
                request.setValue(BiliHTTP.userAgent, forHTTPHeaderField: "User-Agent")
                request.setValue("https://live.bilibili.com", forHTTPHeaderField: "Origin")
                if !config.cookieHeader.isEmpty {
                    request.setValue(config.cookieHeader, forHTTPHeaderField: "Cookie")
                }
                let task = URLSession.shared.webSocketTask(with: request)
                self.socket = task
                task.resume()
                let auth = LivePacket.auth(uid: config.uid, roomID: roomID, token: config.token, buvid: config.buvid3)
                try await task.send(.data(auth))
                guard !Task.isCancelled, self.generation == gen else { return }
                self.state = .connected
                self.startHeartbeat(task: task, gen: gen)
                await self.receiveLoop(task: task, gen: gen)
            } catch {
                guard self.generation == gen else { return }
                self.state = .disconnected
            }
        }
    }

    func disconnect() {
        generation += 1
        receiveTask?.cancel()
        receiveTask = nil
        heartbeatTask?.cancel()
        heartbeatTask = nil
        socket?.cancel(with: .goingAway, reason: nil)
        socket = nil
        buffer.removeAll()
        if state != .idle {
            state = .disconnected
        }
    }

    private func startHeartbeat(task: URLSessionWebSocketTask, gen: Int) {
        heartbeatTask?.cancel()
        heartbeatTask = Task { [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(for: .seconds(25))
                guard !Task.isCancelled, let self, self.generation == gen else { return }
                do {
                    try await task.send(.data(LivePacket.heartbeat()))
                } catch {
                    return
                }
            }
        }
    }

    private func receiveLoop(task: URLSessionWebSocketTask, gen: Int) async {
        while !Task.isCancelled, generation == gen {
            do {
                let message = try await task.receive()
                guard generation == gen else { return }
                let data: Data
                switch message {
                case .data(let payload):
                    data = payload
                case .string(let text):
                    data = Data(text.utf8)
                @unknown default:
                    continue
                }
                buffer.append(data)
                let frames = LiveFrameParser.consume(from: &buffer)
                for frame in frames {
                    process(frame: frame)
                }
            } catch {
                break
            }
        }
        guard generation == gen else { return }
        state = .disconnected
        socket = nil
    }

    private func process(frame: LiveFrame) {
        guard frame.operation == LivePacket.opMessage else { return }
        if frame.protoVer >= 2 {
            guard let inflated = LiveFrameParser.inflate(frame.body) else { return }
            for item in LiveFrameParser.parse(inflated) where item.operation == LivePacket.opMessage {
                process(frame: item)
            }
        } else {
            let parsed = LiveMessageParser.messages(fromJSON: frame.body)
            if !parsed.isEmpty {
                append(parsed)
            }
        }
    }

    private func append(_ new: [LiveChatMessage]) {
        messages.append(contentsOf: new)
        if messages.count > maxMessages {
            messages.removeFirst(messages.count - maxMessages)
        }
    }
}
