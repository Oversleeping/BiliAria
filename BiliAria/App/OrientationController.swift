import UIKit

/// 控制应用支持的屏幕方向：iPhone 默认竖屏，进入全屏播放时临时允许横屏；iPad 自由旋转。
@MainActor
final class AppOrientationDelegate: NSObject, UIApplicationDelegate {
    static var orientationLock: UIInterfaceOrientationMask?

    func application(_ application: UIApplication, supportedInterfaceOrientationsFor window: UIWindow?) -> UIInterfaceOrientationMask {
        if let lock = Self.orientationLock { return lock }
        return UIDevice.current.userInterfaceIdiom == .pad ? .all : .portrait
    }
}

@MainActor
enum OrientationController {
    static var isPad: Bool {
        UIDevice.current.userInterfaceIdiom == .pad
    }

    static func lock(_ mask: UIInterfaceOrientationMask) {
        if isPad {
            // iPad 保持自由旋转（台前调度/分屏下强制旋转会失败）
            AppOrientationDelegate.orientationLock = .all
            return
        }
        AppOrientationDelegate.orientationLock = mask
        let scenes = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }
        guard let scene = scenes.first(where: { $0.activationState == .foregroundActive }) ?? scenes.first else {
            return
        }
        scene.requestGeometryUpdate(.iOS(interfaceOrientations: mask)) { _ in }
        for window in scene.windows {
            window.rootViewController?.setNeedsUpdateOfSupportedInterfaceOrientations()
            window.rootViewController?.presentedViewController?.setNeedsUpdateOfSupportedInterfaceOrientations()
        }
    }
}
