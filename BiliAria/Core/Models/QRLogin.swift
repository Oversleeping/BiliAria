import Foundation

struct QRLoginCode: Sendable, Equatable {
    /// 二维码内容（用哔哩哔哩客户端扫码的 URL）。
    let url: String
    let key: String
}

enum QRLoginStatus: Sendable, Equatable {
    case pending
    case scanned
    case confirmed
    case expired
    case failed(String)
}

enum BiliLoginCookieParser {
    static let loginCookieNames: Set<String> = ["SESSDATA", "bili_jct", "DedeUserID", "DedeUserID__ckMd5", "sid"]

    /// 从扫码成功后的跨域跳转 URL 中提取登录 Cookie（仅作为 Set-Cookie 的兜底）。
    static func cookies(fromCrossDomainURL urlString: String) -> [String: String] {
        guard let components = URLComponents(string: urlString), let items = components.queryItems else { return [:] }
        var result: [String: String] = [:]
        for item in items where loginCookieNames.contains(item.name) {
            if let value = item.value, !value.isEmpty {
                result[item.name] = value
            }
        }
        return result
    }
}
