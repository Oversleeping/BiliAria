import Foundation
import Security

/// 登录 Cookie 持久化：优先 Keychain；无签名环境（如未签名的模拟器构建）Keychain 不可用时退回沙盒文件。
struct BiliCredentialStore {
    private let service = "com.elsterlee.BiliAria.credentials"
    private let account = "bilibili-cookies"

    private var fallbackFileURL: URL? {
        guard let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first else {
            return nil
        }
        return base
            .appendingPathComponent("BiliAria", isDirectory: true)
            .appendingPathComponent("session.json")
    }

    func load() -> [String: String]? {
        if let data = keychainLoad(), let cookies = try? JSONDecoder().decode([String: String].self, from: data) {
            return cookies
        }
        if let url = fallbackFileURL, let data = try? Data(contentsOf: url),
           let cookies = try? JSONDecoder().decode([String: String].self, from: data) {
            return cookies
        }
        return nil
    }

    func save(_ cookies: [String: String]) {
        guard let data = try? JSONEncoder().encode(cookies) else { return }
        let status = keychainSave(data)
        if status == errSecSuccess {
            removeFallback()
            return
        }
        print("[BiliCredentialStore] Keychain 写入失败 status=\(status)，退回沙盒文件存储")
        guard let url = fallbackFileURL else { return }
        do {
            try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
            try data.write(to: url, options: [.atomic, .completeFileProtection])
        } catch {
            print("[BiliCredentialStore] 沙盒文件写入失败: \(error.localizedDescription)")
        }
    }

    func clear() {
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account,
        ]
        SecItemDelete(query as CFDictionary)
        removeFallback()
    }

    private func removeFallback() {
        guard let url = fallbackFileURL else { return }
        try? FileManager.default.removeItem(at: url)
    }

    private func keychainLoad() -> Data? {
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account,
            kSecReturnData as String: true,
            kSecMatchLimit as String: kSecMatchLimitOne,
        ]
        var item: CFTypeRef?
        let status = SecItemCopyMatching(query as CFDictionary, &item)
        guard status == errSecSuccess, let data = item as? Data else { return nil }
        return data
    }

    private func keychainSave(_ data: Data) -> OSStatus {
        let baseQuery: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account,
        ]
        SecItemDelete(baseQuery as CFDictionary)
        var attributes = baseQuery
        attributes[kSecValueData as String] = data
        attributes[kSecAttrAccessible as String] = kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly
        return SecItemAdd(attributes as CFDictionary, nil)
    }
}
