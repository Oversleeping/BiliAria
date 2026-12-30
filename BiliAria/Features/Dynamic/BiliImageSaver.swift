import Foundation
import Photos
import UIKit

enum ImageSaveError: LocalizedError {
    case downloadFailed
    case invalidImage
    case permissionDenied
    case saveFailed

    var errorDescription: String? {
        switch self {
        case .downloadFailed: return "原图下载失败"
        case .invalidImage: return "图片数据无效"
        case .permissionDenied: return "没有相册写入权限"
        case .saveFailed: return "写入相册失败"
        }
    }
}

/// 动态图片下载与保存：始终按原图地址下载原始字节，不重新编码直接写入相册。
enum BiliImageSaver {
    /// 去掉 B 站图片 URL 最后一段路径里的缩放后缀（如 `@672w_378h_1c.webp`），得到原图地址。
    static func originalURL(from url: URL) -> URL {
        guard var components = URLComponents(url: url, resolvingAgainstBaseURL: false) else { return url }
        let path = components.path
        if let at = path.lastIndex(of: "@") {
            let suffix = path[at...]
            if !suffix.contains("/") {
                components.path = String(path[..<at])
                return components.url ?? url
            }
        }
        return url
    }

    static func fetchOriginalData(from url: URL) async throws -> Data {
        try await fetchData(from: originalURL(from: url))
    }

    static func fetchData(from url: URL) async throws -> Data {
        var request = URLRequest(url: url)
        request.setValue("https://www.bilibili.com/", forHTTPHeaderField: "Referer")
        request.setValue(
            "Mozilla/5.0 (iPhone; CPU iPhone OS 18_0 like Mac OS X) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/18.0 Mobile/15E148 Safari/604.1",
            forHTTPHeaderField: "User-Agent"
        )
        request.timeoutInterval = 30
        let (data, response) = try await URLSession.shared.data(for: request)
        guard let http = response as? HTTPURLResponse, (200..<300).contains(http.statusCode), !data.isEmpty else {
            throw ImageSaveError.downloadFailed
        }
        return data
    }

    /// 下载原图并写入系统相册（仅需「添加照片」权限）。
    static func saveOriginal(from url: URL) async throws {
        let data = try await fetchOriginalData(from: url)
        guard UIImage(data: data) != nil else { throw ImageSaveError.invalidImage }
        let status = await PHPhotoLibrary.requestAuthorization(for: .addOnly)
        guard status == .authorized || status == .limited else {
            throw ImageSaveError.permissionDenied
        }
        try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<Void, Error>) in
            PHPhotoLibrary.shared().performChanges {
                let request = PHAssetCreationRequest.forAsset()
                request.addResource(with: .photo, data: data, options: nil)
            } completionHandler: { success, error in
                if success {
                    continuation.resume()
                } else {
                    continuation.resume(throwing: error ?? ImageSaveError.saveFailed)
                }
            }
        }
    }
}
