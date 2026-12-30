import SwiftUI
import UIKit

/// 让隐藏了导航栏外观的播放页也支持系统原生「左边缘右滑返回」。
///
/// iOS 27 的 `_UIParallaxTransitionPanGestureRecognizer` 只在导航栏处于 UIKit 可见状态时触发
/// （隐藏导航栏或隐藏返回键都会让它直接失效，接管 delegate 也不会再被询问）。
/// 因此这里保留导航栏在 UIKit 层的存在，但把它的视觉设为透明（alpha = 0）并对无障碍隐藏；
/// 播放页自己显式处理顶部状态栏留白（见 PlayerPage），右滑由系统原生交互式转场驱动。
///
/// 额外策略：
/// - `isPopEnabled == false`（全屏播放）时关闭系统返回手势，横滑全部交给进度调节；
/// - `blockedFrame` 内的触摸（播放器视频区域）不触发返回手势，横滑用于调进度；
///   评论区等视频以外的区域仍保留系统原生左边缘右滑返回。
struct InteractivePopGestureEnabler: UIViewControllerRepresentable {
    var isPopEnabled: Bool = true
    var blockedFrame: CGRect = .zero

    func makeUIViewController(context: Context) -> ProbeController {
        let controller = ProbeController()
        controller.isPopEnabled = isPopEnabled
        controller.blockedFrame = blockedFrame
        return controller
    }

    func updateUIViewController(_ uiViewController: ProbeController, context: Context) {
        uiViewController.isPopEnabled = isPopEnabled
        uiViewController.blockedFrame = blockedFrame
        uiViewController.refresh()
    }

    @MainActor
    final class ProbeController: UIViewController, UIGestureRecognizerDelegate {
        var isPopEnabled = true
        var blockedFrame: CGRect = .zero

        private weak var hiddenNav: UINavigationController?
        private weak var configuredGesture: UIGestureRecognizer?
        private weak var savedGestureDelegate: UIGestureRecognizerDelegate?
        private var savedBarAlpha: CGFloat = 1
        private var savedBarA11yHidden: Bool?
        private var didDeferAttach = false

        override func viewWillAppear(_ animated: Bool) {
            super.viewWillAppear(animated)
            configure()
        }

        override func viewDidAppear(_ animated: Bool) {
            super.viewDidAppear(animated)
            configure()
            if !didDeferAttach {
                didDeferAttach = true
                DispatchQueue.main.async { [weak self] in self?.configure() }
            }
        }

        override func viewWillDisappear(_ animated: Bool) {
            super.viewWillDisappear(animated)
            // 仅 push/pop 时恢复导航栏外观；全屏播放等模态覆盖层出现时保持隐藏
            let isModalPresentation = presentedViewController != nil
                || navigationController?.presentedViewController != nil
                || navigationController?.topViewController?.presentedViewController != nil
            if !isModalPresentation {
                restore()
            }
        }

        override func viewDidLayoutSubviews() {
            super.viewDidLayoutSubviews()
            // 旋转屏幕 / 进入全屏时系统可能重置导航栏 alpha，这里重新压回隐藏
            guard let nav = hiddenNav, nav === navigationController else { return }
            configure()
        }

        func refresh() {
            configure()
        }

        private func configure() {
            guard let nav = navigationController else { return }
            if hiddenNav !== nav {
                restore()
                hiddenNav = nav
                savedBarAlpha = nav.navigationBar.alpha
                savedBarA11yHidden = nav.navigationBar.accessibilityElementsHidden
            }
            nav.navigationBar.alpha = 0
            nav.navigationBar.accessibilityElementsHidden = true
            if let gesture = nav.interactivePopGestureRecognizer {
                if gesture.delegate !== self {
                    savedGestureDelegate = gesture.delegate
                    gesture.delegate = self
                }
                configuredGesture = gesture
                gesture.isEnabled = isPopEnabled
            }
        }

        private func restore() {
            if let hiddenNav {
                hiddenNav.navigationBar.alpha = savedBarAlpha
                if let savedBarA11yHidden {
                    hiddenNav.navigationBar.accessibilityElementsHidden = savedBarA11yHidden
                }
            }
            if let configuredGesture, configuredGesture.delegate === self {
                configuredGesture.delegate = savedGestureDelegate
            }
            configuredGesture = nil
            savedGestureDelegate = nil
            hiddenNav = nil
            savedBarA11yHidden = nil
        }

        // MARK: - UIGestureRecognizerDelegate

        func gestureRecognizerShouldBegin(_ gestureRecognizer: UIGestureRecognizer) -> Bool {
            guard isPopEnabled else { return false }
            guard let nav = hiddenNav ?? navigationController, nav.viewControllers.count > 1 else { return false }
            let location = gestureRecognizer.location(in: nav.view)
            return !isInsideBlockedFrame(location, nav: nav)
        }

        func gestureRecognizer(_ gestureRecognizer: UIGestureRecognizer, shouldReceive touch: UITouch) -> Bool {
            guard isPopEnabled else { return false }
            guard let nav = hiddenNav ?? navigationController else { return true }
            let location = touch.location(in: nav.view)
            return !isInsideBlockedFrame(location, nav: nav)
        }

        private func isInsideBlockedFrame(_ point: CGPoint, nav: UINavigationController) -> Bool {
            guard blockedFrame.width > 1, blockedFrame.height > 1 else { return false }
            let frame = nav.view.convert(blockedFrame, from: nil)
            return frame.contains(point)
        }
    }
}
