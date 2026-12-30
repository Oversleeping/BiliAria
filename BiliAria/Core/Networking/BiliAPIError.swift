import Foundation

enum BiliAPIError: Error, LocalizedError, Sendable, Equatable {
    case invalidURL
    case transport(String)
    case httpStatus(Int)
    case api(code: Int, message: String)
    case riskControl(code: Int)
    case notLoggedIn
    case decoding(String)
    case missingData

    static func from(code: Int, message: String) -> BiliAPIError {
        switch code {
        case -101: return .notLoggedIn
        case -352, -412: return .riskControl(code: code)
        default: return .api(code: code, message: message)
        }
    }

    var errorDescription: String? {
        switch self {
        case .invalidURL: return "请求地址无效"
        case .transport(let message): return "网络错误：\(message)"
        case .httpStatus(let status): return "HTTP 状态异常：\(status)"
        case .api(let code, let message): return "接口错误 \(code)：\(message)"
        case .riskControl(let code): return "触发风控（\(code)），请稍后再试"
        case .notLoggedIn: return "账号未登录"
        case .decoding(let detail): return "响应解析失败：\(detail)"
        case .missingData: return "接口未返回数据"
        }
    }
}
