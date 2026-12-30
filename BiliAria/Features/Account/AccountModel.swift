import Foundation
import Observation

@MainActor
@Observable
final class AccountModel {
    enum QRStatus: Equatable {
        case idle
        case loading
        case waiting
        case scanned
        case expired
        case failed(String)
    }

    private(set) var user: BiliUser?
    private(set) var didCheckLogin = false
    private(set) var qrStatus: QRStatus = .idle
    private(set) var qrPayload: String?

    private let client: BiliClient
    private var pollTask: Task<Void, Never>?
    private var runToken = 0

    init(client: BiliClient) {
        self.client = client
    }

    func load() async {
        guard !didCheckLogin else { return }
        user = await client.currentUser()
        didCheckLogin = true
        if user == nil {
            await startQRLogin()
        }
    }

    func startQRLogin() async {
        runToken += 1
        let token = runToken
        pollTask?.cancel()
        pollTask = nil
        qrPayload = nil
        qrStatus = .loading
        do {
            let code = try await client.generateQRLogin()
            guard token == runToken else { return }
            qrPayload = code.url
            qrStatus = .waiting
            print("[AccountModel] QR waiting key=\(code.key)")
            pollTask = Task { [weak self] in
                await self?.pollLoop(key: code.key, token: token)
            }
        } catch {
            guard token == runToken else { return }
            qrStatus = .failed(error.localizedDescription)
        }
    }

    func logout() async {
        pollTask?.cancel()
        pollTask = nil
        runToken += 1
        await client.logout()
        user = nil
        await startQRLogin()
    }

    func stop() {
        pollTask?.cancel()
        pollTask = nil
        runToken += 1
    }

    private func pollLoop(key initialKey: String, token: Int) async {
        var key = initialKey
        // 最多存活约 3 分钟；过期自动换新二维码并重新计时
        var attempts = 0
        while attempts < 120 {
            attempts += 1
            if Task.isCancelled || token != runToken { return }
            try? await Task.sleep(for: .milliseconds(1500))
            if Task.isCancelled || token != runToken { return }
            do {
                let status = try await client.pollQRLogin(key: key)
                guard token == runToken else { return }
                switch status {
                case .pending:
                    continue
                case .scanned:
                    qrStatus = .scanned
                    print("[AccountModel] QR scanned, waiting confirm")
                case .confirmed:
                    user = await client.currentUser()
                    qrPayload = nil
                    qrStatus = .idle
                    print("[AccountModel] login confirmed user=\(user?.name ?? "nil")")
                    return
                case .expired:
                    qrStatus = .loading
                    let newCode = try await client.generateQRLogin()
                    guard token == runToken else { return }
                    key = newCode.key
                    qrPayload = newCode.url
                    qrStatus = .waiting
                    attempts = 0
                    print("[AccountModel] QR expired, refreshed key=\(newCode.key)")
                case .failed(let message):
                    qrStatus = .failed(message)
                    print("[AccountModel] login failed: \(message)")
                    return
                }
            } catch {
                // 网络抖动：继续重试，直到超时或取消
                continue
            }
        }
        if token == runToken, qrStatus == .waiting || qrStatus == .scanned {
            qrStatus = .expired
        }
    }
}
