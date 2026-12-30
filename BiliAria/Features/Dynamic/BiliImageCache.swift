import SwiftUI
import UIKit

/// 缩略图内存缓存：列表缩略图与全屏查看器共用，点按打开时能立即拿到原缩略图做放大转场。
final class BiliImageCache: @unchecked Sendable {
    static let shared = BiliImageCache()

    private let cache = NSCache<NSURL, UIImage>()
    private let lock = NSLock()
    private var inflight: [URL: Task<UIImage?, Never>] = [:]

    nonisolated init() {
        cache.countLimit = 160
        cache.totalCostLimit = 96 * 1024 * 1024
    }

    func cachedImage(for url: URL) -> UIImage? {
        cache.object(forKey: url as NSURL)
    }

    func image(for url: URL) async -> UIImage? {
        if let cached = cachedImage(for: url) { return cached }
        let task: Task<UIImage?, Never> = lock.withLock {
            if let existing = inflight[url] { return existing }
            let created = Task<UIImage?, Never> { [cache] in
                guard let data = try? await BiliImageSaver.fetchData(from: url),
                      let image = UIImage(data: data) else { return nil }
                cache.setObject(image, forKey: url as NSURL, cost: data.count)
                return image
            }
            inflight[url] = created
            return created
        }
        let image = await task.value
        lock.withLock { inflight[url] = nil }
        return image
    }
}

/// 带内存缓存的远程图片视图（缩略图场景使用，尺寸由外层 frame 决定）。
struct BiliRemoteImage<Placeholder: View>: View {
    let url: URL
    @ViewBuilder var placeholder: () -> Placeholder
    @State private var image: UIImage?

    init(url: URL, @ViewBuilder placeholder: @escaping () -> Placeholder) {
        self.url = url
        self.placeholder = placeholder
        _image = State(initialValue: BiliImageCache.shared.cachedImage(for: url))
    }

    var body: some View {
        Group {
            if let image {
                Image(uiImage: image)
                    .resizable()
                    .scaledToFill()
            } else {
                placeholder()
            }
        }
        .task(id: url) {
            if let cached = BiliImageCache.shared.cachedImage(for: url) {
                image = cached
                return
            }
            let loaded = await BiliImageCache.shared.image(for: url)
            guard !Task.isCancelled, let loaded else { return }
            image = loaded
        }
    }
}
