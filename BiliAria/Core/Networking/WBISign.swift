import Foundation
import CryptoKit

enum WBISign {
    private static let mixinKeyEncTab: [Int] = [
        46, 47, 18, 2, 53, 8, 23, 32, 15, 50, 10, 31, 58, 3, 45, 35,
        27, 43, 5, 49, 33, 9, 42, 19, 29, 28, 14, 39, 12, 38, 41, 13,
        37, 48, 7, 16, 24, 55, 40, 61, 26, 17, 0, 1, 60, 51, 30, 4,
        22, 25, 54, 21, 56, 59, 6, 63, 57, 62, 11, 36, 20, 34, 44, 52,
    ]

    static func key(fromWbiURL url: String) -> String {
        let base = (url as NSString).lastPathComponent
        return (base as NSString).deletingPathExtension
    }

    static func mixinKey(imgKey: String, subKey: String) -> String {
        let chars = Array(imgKey + subKey)
        var out = ""
        for index in mixinKeyEncTab where index < chars.count {
            out.append(chars[index])
        }
        return String(out.prefix(32))
    }

    static func sign(_ params: [String: String], mixinKey: String, now: Date = Date()) -> [String: String] {
        var signed = params
        signed["wts"] = String(Int(now.timeIntervalSince1970))
        for (key, value) in signed {
            signed[key] = value.filter { !"!'()*".contains($0) }
        }
        signed["w_rid"] = md5Hex(queryString(signed) + mixinKey)
        return signed
    }

    static func signedQuery(_ params: [String: String], mixinKey: String, now: Date = Date()) -> String {
        queryString(sign(params, mixinKey: mixinKey, now: now))
    }

    static func queryString(_ params: [String: String]) -> String {
        params.keys.sorted()
            .map { "\(encode($0))=\(encode(params[$0] ?? ""))" }
            .joined(separator: "&")
    }

    static func encode(_ value: String) -> String {
        var allowed = CharacterSet.alphanumerics
        allowed.insert(charactersIn: "-_.~")
        return value.addingPercentEncoding(withAllowedCharacters: allowed) ?? value
    }

    private static func md5Hex(_ string: String) -> String {
        Insecure.MD5.hash(data: Data(string.utf8))
            .map { String(format: "%02x", $0) }
            .joined()
    }
}
