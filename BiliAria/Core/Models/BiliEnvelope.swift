import Foundation

/// 统一的 B 站响应信封 `{ code, message, data }`：`code != 0` 时直接抛出对应错误。
struct BiliEnvelope<Payload: Decodable & Sendable>: Decodable, Sendable {
    let data: Payload

    private enum CodingKeys: String, CodingKey {
        case code, message, msg, data
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        let code = try container.decode(Int.self, forKey: .code)
        let message: String
        if let value = try container.decodeIfPresent(String.self, forKey: .message) {
            message = value
        } else if let value = try container.decodeIfPresent(String.self, forKey: .msg) {
            message = value
        } else {
            message = ""
        }
        guard code == 0 else {
            throw BiliAPIError.from(code: code, message: message)
        }
        guard let data = try container.decodeIfPresent(Payload.self, forKey: .data) else {
            throw BiliAPIError.missingData
        }
        self.data = data
    }
}
