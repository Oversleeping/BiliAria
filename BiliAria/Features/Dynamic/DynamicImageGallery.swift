import SwiftUI
import UIKit

struct ImageGalleryTarget: Identifiable, Hashable {
    let id = UUID()
    let images: [URL]
    let index: Int
    let sourceFrame: CGRect
    let cornerRadius: CGFloat
    let placeholder: UIImage?

    init(
        images: [URL],
        index: Int,
        sourceFrame: CGRect = .zero,
        cornerRadius: CGFloat = 10,
        placeholder: UIImage? = nil
    ) {
        let safeIndex = min(max(index, 0), max(images.count - 1, 0))
        self.images = images
        self.index = safeIndex
        self.sourceFrame = sourceFrame
        self.cornerRadius = cornerRadius
        self.placeholder = placeholder
            ?? (images.indices.contains(safeIndex) ? BiliImageCache.shared.cachedImage(for: images[safeIndex]) : nil)
    }

    static func == (lhs: ImageGalleryTarget, rhs: ImageGalleryTarget) -> Bool {
        lhs.id == rhs.id
    }

    func hash(into hasher: inout Hasher) {
        hasher.combine(id)
    }
}

/// 以非动画的 overFullScreen 方式承载全屏查看器：弹出/收回完全由 SwiftUI 驱动，
/// 避免系统默认的「从底部滑入」和加载前的黑屏。从当前最顶层控制器弹出，不依赖锚点视图的生命周期。
@MainActor
final class ImageGalleryPresenter {
    static let shared = ImageGalleryPresenter()

    private weak var host: UIViewController?

    func present(_ target: ImageGalleryTarget) {
        guard host == nil, let anchor = Self.topViewController() else { return }
        let gallery = DynamicImageGallery(
            images: target.images,
            initialIndex: target.index,
            sourceFrame: target.sourceFrame,
            sourceCornerRadius: target.cornerRadius,
            placeholder: target.placeholder
        ) { [weak self] in
            self?.finishDismiss()
        }
        let controller = GalleryHostingController(rootView: gallery)
        controller.view.backgroundColor = .clear
        controller.modalPresentationStyle = .overFullScreen
        controller.modalPresentationCapturesStatusBarAppearance = true
        host = controller
        anchor.present(controller, animated: false)
    }

    private func finishDismiss() {
        guard let host else { return }
        self.host = nil
        host.dismiss(animated: false)
    }

    private static func topViewController() -> UIViewController? {
        let scenes = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }
        let windows = scenes.flatMap(\.windows)
        let window = windows.first(where: \.isKeyWindow) ?? windows.first
        var top = window?.rootViewController
        while let presented = top?.presentedViewController {
            top = presented
        }
        return top
    }
}

private final class GalleryHostingController: UIHostingController<DynamicImageGallery> {
    override var prefersStatusBarHidden: Bool { true }
    override var preferredStatusBarUpdateAnimation: UIStatusBarAnimation { .fade }
}

/// 记录缩略图在屏幕中的位置，点按时交给全屏查看器做「从缩略图弹出 / 收回」转场。
struct ImageSourceButton<Label: View>: View {
    let action: (CGRect) -> Void
    @ViewBuilder let label: () -> Label
    @State private var frame: CGRect = .zero

    var body: some View {
        Button {
            action(frame)
        } label: {
            label()
        }
        .buttonStyle(.plain)
        .background {
            GeometryReader { proxy in
                let current = proxy.frame(in: .global)
                Color.clear
                    .onAppear { frame = current }
                    .onChange(of: current) { _, newValue in frame = newValue }
            }
        }
    }
}

/// 全屏图片查看器：
/// - 打开：图片从被点的缩略图位置/圆角/裁切状态放大到屏幕中的等比位置，背景模糊层同时淡入；
/// - 下滑 / 关闭：图片按当前缩放位置缩回缩略图，模糊层淡出露出下层清晰页面（模糊→清晰）；
/// - 支持双指捏合、双击放大、左右切换与保存原图。
struct DynamicImageGallery: View {
    let images: [URL]
    let sourceFrame: CGRect
    let sourceCornerRadius: CGFloat
    let onClose: () -> Void

    @State private var index: Int
    @State private var currentImage: UIImage?
    @State private var displayedURL: URL?
    @State private var expanded = false
    @State private var isOpen = false
    @State private var isClosing = false
    @State private var dragOffset: CGSize = .zero
    @State private var isSaving = false
    @State private var toastMessage: String?

    private let initialURL: URL?
    private let placeholder: UIImage?

    init(
        images: [URL],
        initialIndex: Int,
        sourceFrame: CGRect,
        sourceCornerRadius: CGFloat,
        placeholder: UIImage?,
        onClose: @escaping () -> Void
    ) {
        let safeIndex = min(max(initialIndex, 0), max(images.count - 1, 0))
        self.images = images
        self.sourceFrame = sourceFrame
        self.sourceCornerRadius = sourceCornerRadius
        self.onClose = onClose
        self.placeholder = placeholder
        self.initialURL = images.indices.contains(safeIndex) ? images[safeIndex] : nil
        _index = State(initialValue: safeIndex)
        _currentImage = State(initialValue: placeholder)
        _displayedURL = State(initialValue: images.indices.contains(safeIndex) ? images[safeIndex] : nil)
    }

    private var currentURL: URL? {
        images.indices.contains(index) ? images[index] : nil
    }

    private var progress: CGFloat {
        min(max(dragOffset.height, 0) / 260, 1)
    }

    private var isShowingZoom: Bool {
        isOpen && !isClosing
    }

    var body: some View {
        GeometryReader { geo in
            let size = geo.size
            let fit = fittedRect(for: currentImage, in: size)
            let origin = geo.frame(in: .global).origin
            let source = resolvedSourceFrame(fitRect: fit, origin: origin)
            let baseRect = expanded ? fit : source
            let transitionScale = expanded ? 1 - 0.16 * progress : 1
            let transitionCorner = expanded ? 0 : sourceCornerRadius
            let fade = expanded ? Double(1 - progress) : 0

            ZStack {
                blurredBackdrop(image: currentImage, size: size)
                    .opacity(fade)

                if let image = currentImage {
                    Image(uiImage: image)
                        .resizable()
                        .scaledToFill()
                        .frame(width: max(baseRect.width, 1), height: max(baseRect.height, 1))
                        .clipShape(RoundedRectangle(cornerRadius: transitionCorner, style: .continuous))
                        .scaleEffect(transitionScale)
                        .offset(dragOffset)
                        .position(x: baseRect.midX, y: baseRect.midY)
                        .opacity(isShowingZoom ? 0 : 1)
                        .allowsHitTesting(false)
                }

                if let currentURL {
                    ZoomableImageView(
                        image: currentImage,
                        isDragEnabled: isShowingZoom,
                        onDragChanged: { translation in
                            dragOffset = translation
                        },
                        onDragEnded: { translation, velocity in
                            handleDragEnded(translation: translation, velocity: velocity)
                        }
                    )
                    .id(index)
                    .frame(width: size.width, height: size.height)
                    .scaleEffect(1 - 0.16 * progress)
                    .offset(dragOffset)
                    .opacity(isShowingZoom ? 1 : 0)
                    .allowsHitTesting(isShowingZoom)
                    .contextMenu {
                        Button {
                            Task { await saveCurrent() }
                        } label: {
                            Label("保存原图", systemImage: "arrow.down.to.line")
                        }
                    }
                }

                if currentImage == nil {
                    ProgressView()
                        .tint(.white)
                }

                controls
                    .opacity(fade)
                    .allowsHitTesting(isShowingZoom && dragOffset == .zero)
            }
        }
        .ignoresSafeArea()
        .statusBarHidden(true)
        .toast($toastMessage)
        .task(id: index) {
            await loadCurrentImage()
        }
        .onAppear {
            beginEnter()
        }
    }

    private var controls: some View {
        VStack(spacing: 0) {
            HStack {
                Button {
                    close()
                } label: {
                    Image(systemName: "xmark")
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(.white)
                        .frame(width: 38, height: 38)
                        .background(.black.opacity(0.45), in: Circle())
                }
                .accessibilityLabel("关闭")

                Spacer()

                if images.count > 1 {
                    Text("\(index + 1) / \(images.count)")
                        .font(.footnote.weight(.medium).monospacedDigit())
                        .foregroundStyle(.white)
                        .padding(.horizontal, 10)
                        .padding(.vertical, 5)
                        .background(.black.opacity(0.45), in: Capsule())
                }

                Spacer()

                Button {
                    Task { await saveCurrent() }
                } label: {
                    Group {
                        if isSaving {
                            ProgressView()
                                .tint(.white)
                        } else {
                            Image(systemName: "arrow.down.to.line")
                                .font(.footnote.weight(.semibold))
                        }
                    }
                    .foregroundStyle(.white)
                    .frame(width: 38, height: 38)
                    .background(.black.opacity(0.45), in: Circle())
                }
                .disabled(isSaving || currentURL == nil)
                .accessibilityLabel("保存原图")
            }
            .padding(.horizontal, 16)
            .padding(.top, 8)

            Spacer()

            if images.count > 1 {
                HStack {
                    Button {
                        switchTo(index - 1)
                    } label: {
                        Image(systemName: "chevron.left")
                            .font(.title3.weight(.semibold))
                            .foregroundStyle(.white)
                            .frame(width: 44, height: 44)
                            .background(.black.opacity(0.45), in: Circle())
                    }
                    .disabled(index <= 0)
                    .opacity(index <= 0 ? 0.3 : 1)
                    .accessibilityLabel("上一张")

                    Spacer()

                    Button {
                        switchTo(index + 1)
                    } label: {
                        Image(systemName: "chevron.right")
                            .font(.title3.weight(.semibold))
                            .foregroundStyle(.white)
                            .frame(width: 44, height: 44)
                            .background(.black.opacity(0.45), in: Circle())
                    }
                    .disabled(index >= images.count - 1)
                    .opacity(index >= images.count - 1 ? 0.3 : 1)
                    .accessibilityLabel("下一张")
                }
                .padding(.horizontal, 20)
                .padding(.bottom, 16)
            }
        }
    }

    /// 留白区域：当前图片铺满 + 高斯模糊 + 轻微压暗；随打开/下滑/关闭进度淡入淡出，露出下层清晰页面。
    @ViewBuilder
    private func blurredBackdrop(image: UIImage?, size: CGSize) -> some View {
        ZStack {
            Color.black.opacity(0.6)
            if let image {
                // 背景比屏幕四周大一圈再模糊，避免模糊在边缘衰减出黑边
                Image(uiImage: image)
                    .resizable()
                    .scaledToFill()
                    .frame(width: size.width + 120, height: size.height + 120)
                    .clipped()
                    .blur(radius: 32, opaque: true)
                    .overlay(Color.black.opacity(0.3))
                    .frame(width: size.width, height: size.height)
                    .clipped()
            }
        }
        .frame(width: size.width, height: size.height)
        .ignoresSafeArea()
        .allowsHitTesting(false)
    }

    /// 图片按比例完整显示在屏幕中的矩形。
    private func fittedRect(for image: UIImage?, in size: CGSize) -> CGRect {
        guard size.width > 0, size.height > 0 else { return .zero }
        guard let image, image.size.width > 0, image.size.height > 0 else {
            return CGRect(x: size.width * 0.1, y: size.height * 0.1, width: size.width * 0.8, height: size.height * 0.8)
        }
        let scale = min(size.width / image.size.width, size.height / image.size.height)
        let width = image.size.width * scale
        let height = image.size.height * scale
        return CGRect(x: (size.width - width) / 2, y: (size.height - height) / 2, width: width, height: height)
    }

    /// 缩略图位置（转换到本视图坐标）；没有有效来源时退化为从屏幕中心附近弹出。
    private func resolvedSourceFrame(fitRect: CGRect, origin: CGPoint) -> CGRect {
        let rect = sourceFrame.offsetBy(dx: -origin.x, dy: -origin.y)
        if rect.width > 2, rect.height > 2, rect.origin.x.isFinite, rect.origin.y.isFinite {
            return rect
        }
        return fitRect.insetBy(dx: fitRect.width * 0.25, dy: fitRect.height * 0.25)
    }

    private func beginEnter() {
        // 先让首帧停在缩略图位置（与页面上的缩略图重合），下一帧再开始弹出动画
        DispatchQueue.main.async {
            guard !expanded, !isClosing else { return }
            withAnimation(.spring(response: 0.38, dampingFraction: 0.86), completionCriteria: .logicallyComplete) {
                expanded = true
            } completion: {
                guard expanded, !isClosing else { return }
                isOpen = true
            }
        }
    }

    private func beginClose() {
        guard !isClosing else { return }
        isClosing = true
        // 先无动画切到转场图层（与当前缩放/偏移后的图片完全重合），下一帧再动画缩回缩略图
        isOpen = false
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.016) {
            withAnimation(.easeOut(duration: 0.26)) {
                expanded = false
                dragOffset = .zero
            }
        }
        Task { @MainActor in
            try? await Task.sleep(for: .milliseconds(320))
            onClose()
        }
    }

    private func loadCurrentImage() async {
        guard let url = currentURL else { return }
        if displayedURL != url {
            displayedURL = url
            currentImage = BiliImageCache.shared.cachedImage(for: url) ?? (url == initialURL ? placeholder : nil)
        }
        guard let data = try? await BiliImageSaver.fetchOriginalData(from: url),
              !Task.isCancelled, let image = UIImage(data: data) else { return }
        guard currentURL == url else { return }
        withAnimation(.easeOut(duration: 0.16)) {
            currentImage = image
        }
    }

    private func switchTo(_ newIndex: Int) {
        guard images.indices.contains(newIndex), !isClosing else { return }
        dragOffset = .zero
        withAnimation(.easeInOut(duration: 0.15)) { index = newIndex }
    }

    private func handleDragEnded(translation: CGSize, velocity: CGPoint) {
        guard !isClosing else { return }
        if translation.height > 110 || velocity.y > 900 {
            beginClose()
        } else {
            withAnimation(.spring(response: 0.32, dampingFraction: 0.82)) {
                dragOffset = .zero
            }
        }
    }

    private func close() {
        guard isShowingZoom, dragOffset == .zero else { return }
        beginClose()
    }

    private func saveCurrent() async {
        guard let url = currentURL, !isSaving else { return }
        isSaving = true
        toastMessage = "正在保存原图…"
        do {
            try await BiliImageSaver.saveOriginal(from: url)
            toastMessage = "已保存原图到相册"
        } catch {
            toastMessage = "保存失败：\(error.localizedDescription)"
        }
        isSaving = false
    }
}

/// 支持双指捏合、双击放大与下滑退出的图片视图（背景透明，露出后方模糊层）。
struct ZoomableImageView: UIViewRepresentable {
    let image: UIImage?
    var isDragEnabled: Bool = true
    var onDragChanged: (CGSize) -> Void = { _ in }
    var onDragEnded: (CGSize, CGPoint) -> Void = { _, _ in }

    func makeCoordinator() -> Coordinator {
        let coordinator = Coordinator()
        coordinator.isDragEnabled = isDragEnabled
        coordinator.onDragChanged = onDragChanged
        coordinator.onDragEnded = onDragEnded
        return coordinator
    }

    func makeUIView(context: Context) -> UIScrollView {
        let scrollView = UIScrollView()
        scrollView.delegate = context.coordinator
        scrollView.minimumZoomScale = 1
        scrollView.maximumZoomScale = 4
        scrollView.bouncesZoom = true
        scrollView.bounces = false
        scrollView.showsVerticalScrollIndicator = false
        scrollView.showsHorizontalScrollIndicator = false
        scrollView.backgroundColor = .clear
        scrollView.contentInsetAdjustmentBehavior = .never

        let imageView = UIImageView()
        imageView.contentMode = .scaleAspectFit
        imageView.backgroundColor = .clear
        imageView.frame = scrollView.bounds
        imageView.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        imageView.image = image
        scrollView.addSubview(imageView)

        context.coordinator.imageView = imageView
        context.coordinator.scrollView = scrollView

        let doubleTap = UITapGestureRecognizer(
            target: context.coordinator,
            action: #selector(Coordinator.handleDoubleTap(_:))
        )
        doubleTap.numberOfTapsRequired = 2
        scrollView.addGestureRecognizer(doubleTap)

        // 未放大时单指下滑退出查看器；放大后交给 UIScrollView 自身拖动浏览
        let pan = UIPanGestureRecognizer(
            target: context.coordinator,
            action: #selector(Coordinator.handleDismissPan(_:))
        )
        pan.maximumNumberOfTouches = 1
        pan.delegate = context.coordinator
        scrollView.addGestureRecognizer(pan)
        context.coordinator.dismissPan = pan

        return scrollView
    }

    func updateUIView(_ uiView: UIScrollView, context: Context) {
        context.coordinator.isDragEnabled = isDragEnabled
        context.coordinator.onDragChanged = onDragChanged
        context.coordinator.onDragEnded = onDragEnded
        context.coordinator.apply(image: image)
    }

    @MainActor
    final class Coordinator: NSObject, UIScrollViewDelegate, UIGestureRecognizerDelegate {
        weak var imageView: UIImageView?
        weak var scrollView: UIScrollView?
        weak var dismissPan: UIPanGestureRecognizer?
        var isDragEnabled = true
        var onDragChanged: (CGSize) -> Void = { _ in }
        var onDragEnded: (CGSize, CGPoint) -> Void = { _, _ in }

        func apply(image: UIImage?) {
            guard let imageView, imageView.image !== image else { return }
            imageView.image = image
        }

        func viewForZooming(in scrollView: UIScrollView) -> UIView? {
            imageView
        }

        @objc func handleDoubleTap(_ gesture: UITapGestureRecognizer) {
            guard let scrollView, let imageView else { return }
            if scrollView.zoomScale > 1.01 {
                scrollView.setZoomScale(1, animated: true)
            } else {
                let point = gesture.location(in: imageView)
                let width = scrollView.bounds.width / 2.5
                let height = scrollView.bounds.height / 2.5
                let rect = CGRect(
                    x: point.x - width / 2,
                    y: point.y - height / 2,
                    width: width,
                    height: height
                )
                scrollView.zoom(to: rect, animated: true)
            }
        }

        @objc func handleDismissPan(_ gesture: UIPanGestureRecognizer) {
            guard let scrollView else { return }
            switch gesture.state {
            case .began:
                // 停掉 UIScrollView 自身的 pan，避免图片被带动两次
                scrollView.panGestureRecognizer.isEnabled = false
                scrollView.panGestureRecognizer.isEnabled = true
            case .changed:
                onDragChanged(Self.dragOffset(translation: gesture.translation(in: scrollView)))
            case .ended, .cancelled, .failed:
                let translation = Self.dragOffset(translation: gesture.translation(in: scrollView))
                let velocity = gesture.velocity(in: scrollView)
                onDragEnded(translation, velocity)
            default:
                break
            }
        }

        /// 下滑跟手 1:1，上滑加阻尼（仅轻微跟手）。
        private static func dragOffset(translation: CGPoint) -> CGSize {
            let height = translation.y >= 0 ? translation.y : translation.y * 0.2
            return CGSize(width: translation.x * 0.35, height: height)
        }

        func gestureRecognizerShouldBegin(_ gestureRecognizer: UIGestureRecognizer) -> Bool {
            guard gestureRecognizer === dismissPan else { return true }
            guard let scrollView else { return false }
            return isDragEnabled && scrollView.zoomScale <= 1.01
        }

        func gestureRecognizer(
            _ gestureRecognizer: UIGestureRecognizer,
            shouldRecognizeSimultaneouslyWith otherGestureRecognizer: UIGestureRecognizer
        ) -> Bool {
            gestureRecognizer === dismissPan
        }
    }
}
