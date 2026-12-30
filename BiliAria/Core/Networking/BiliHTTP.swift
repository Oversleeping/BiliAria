import Foundation

/// 底层 HTTP 传输：统一请求头，手动维护 Cookie 罐。
/// ephemeral 的 URLSession 不会可靠使用自定义 HTTPCookieStorage，所以 Cookie 由这里自己收发。
actor BiliHTTP {
    static let userAgent = "Mozilla/5.0 (Macintosh; Intel Mac OS X 10_15_7) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/143.0.0.0 Safari/537.36"

    private var cookies: [String: String] = [:]
    private let session: URLSession

    init(resourceTimeout: TimeInterval = 30) {
        let config = URLSessionConfiguration.ephemeral
        config.httpShouldSetCookies = false
        config.httpCookieAcceptPolicy = .never
        config.httpAdditionalHeaders = [
            "User-Agent": Self.userAgent,
            "Referer": "https://www.bilibili.com/",
            "Origin": "https://www.bilibili.com",
            "Accept": "application/json, text/plain, */*",
            "Accept-Language": "zh-CN,zh;q=0.9",
        ]
        config.timeoutIntervalForRequest = 15
        config.timeoutIntervalForResource = resourceTimeout
        session = URLSession(configuration: config)
    }

    var cookieNames: [String] { cookies.keys.sorted() }

    func setCookie(name: String, value: String) {
        cookies[name] = value
    }

    func setCookieIfMissing(name: String, value: String) {
        if cookies[name] == nil { cookies[name] = value }
    }

    func cookie(named name: String) -> String? {
        cookies[name]
    }

    func snapshotCookies() -> [String: String] {
        cookies
    }

    func restoreCookies(_ saved: [String: String]) {
        for (name, value) in saved {
            cookies[name] = value
        }
    }

    func removeCookies(named names: Set<String>) {
        for name in names {
            cookies.removeValue(forKey: name)
        }
    }

    func data(for url: URL, headers: [String: String] = [:]) async throws -> Data {
        var request = URLRequest(url: url)
        if !cookies.isEmpty {
            request.setValue(cookieHeader, forHTTPHeaderField: "Cookie")
        }
        for (name, value) in headers {
            request.setValue(value, forHTTPHeaderField: name)
        }
        return try await send(request)
    }

    /// 表单 POST（application/x-www-form-urlencoded），用于点赞/投币/收藏/发弹幕等写操作。
    func postForm(for url: URL, params: [String: String], headers: [String: String] = [:]) async throws -> Data {
        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        request.setValue("application/x-www-form-urlencoded", forHTTPHeaderField: "Content-Type")
        if !cookies.isEmpty {
            request.setValue(cookieHeader, forHTTPHeaderField: "Cookie")
        }
        for (name, value) in headers {
            request.setValue(value, forHTTPHeaderField: name)
        }
        request.httpBody = Data(WBISign.queryString(params).utf8)
        return try await send(request)
    }

    private func send(_ request: URLRequest) async throws -> Data {
        let url = request.url ?? URL(string: "https://api.bilibili.com")!
        let data: Data
        let response: URLResponse
        do {
            (data, response) = try await session.data(for: request)
        } catch {
            throw BiliAPIError.transport(error.localizedDescription)
        }
        let http = response as? HTTPURLResponse
        absorbCookies(from: http, url: response.url ?? url)
        if let status = http?.statusCode, !(200..<300).contains(status) {
            throw BiliAPIError.httpStatus(status)
        }
        return data
    }

    private var cookieHeader: String {
        cookies.keys.sorted().map { "\($0)=\(cookies[$0] ?? "")" }.joined(separator: "; ")
    }

    private func absorbCookies(from response: HTTPURLResponse?, url: URL) {
        guard let response else { return }
        var fields: [String: String] = [:]
        for (key, value) in response.allHeaderFields {
            fields[String(describing: key)] = String(describing: value)
        }
        for cookie in HTTPCookie.cookies(withResponseHeaderFields: fields, for: url) {
            if let expires = cookie.expiresDate, expires < Date() { continue }
            cookies[cookie.name] = cookie.value
        }
    }
}
