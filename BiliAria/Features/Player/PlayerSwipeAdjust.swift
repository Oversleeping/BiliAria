import AVFoundation
import MediaPlayer
import SwiftUI
import UIKit

enum SwipeAdjustKind: Equatable, Sendable {
    case brightness
    case volume

    var title: String {
        switch self {
        case .brightness: return "亮度"
        case .volume: return "音量"
        }
    }
}

struct AdjustHUDState: Equatable {
    let kind: SwipeAdjustKind
    var value: Double
}

/// 竖向滑动调节亮度（左半区）/ 音量（右半区）的累加器；横向为主的拖动会拒绝，交给进度手势。
struct SwipeAdjustTracker {
    private(set) var kind: SwipeAdjustKind?
    private(set) var preview: Double?
    private var startValue: Double = 0
    private var fullRangePoints: Double = 1
    private var decided = false
    private var rejected = false

    var isActive: Bool { preview != nil }

    mutating func update(
        translation: CGSize,
        startX: CGFloat,
        width: CGFloat,
        height: CGFloat,
        brightness: Double,
        volume: Double
    ) {
        if !decided {
            decided = true
            guard abs(translation.height) > abs(translation.width), width > 0, height > 0 else {
                rejected = true
                return
            }
            let picked: SwipeAdjustKind = startX < width / 2 ? .brightness : .volume
            kind = picked
            let initial = picked == .brightness ? brightness : volume
            startValue = min(max(initial, 0), 1)
            fullRangePoints = Double(max(height * 0.65, 120))
            preview = startValue
        }
        guard !rejected, kind != nil else { return }
        let delta = -Double(translation.height) / fullRangePoints
        preview = min(max(startValue + delta, 0), 1)
    }

    mutating func finish() -> (kind: SwipeAdjustKind, value: Double)? {
        defer { reset() }
        guard let kind, let preview else { return nil }
        return (kind, preview)
    }

    mutating func reset() {
        kind = nil
        preview = nil
        startValue = 0
        fullRangePoints = 1
        decided = false
        rejected = false
    }
}

/// 亮度读取/写入当前屏幕，音量通过离屏 MPVolumeView 调节系统音量。
@MainActor
enum PlaybackAdjustment {
    static func currentValues() -> (brightness: Double, volume: Double) {
        (Double(activeScreen?.brightness ?? 0.5), SystemVolumeController.shared.currentVolume)
    }

    static func apply(kind: SwipeAdjustKind, value: Double) {
        let clamped = min(max(value, 0), 1)
        switch kind {
        case .brightness:
            activeScreen?.brightness = CGFloat(clamped)
        case .volume:
            SystemVolumeController.shared.setVolume(clamped)
        }
    }

    private static var activeScreen: UIScreen? {
        let scenes = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }
        return scenes.first { $0.activationState == .foregroundActive }?.screen ?? scenes.first?.screen
    }
}

@MainActor
final class SystemVolumeController {
    static let shared = SystemVolumeController()

    private let volumeView = MPVolumeView()
    private weak var hostWindow: UIWindow?

    private init() {}

    var currentVolume: Double {
        attachIfNeeded()
        if let slider = volumeSlider {
            return Double(slider.value)
        }
        return Double(AVAudioSession.sharedInstance().outputVolume)
    }

    func setVolume(_ value: Double) {
        let target = Float(min(max(value, 0), 1))
        attachIfNeeded()
        guard let slider = volumeSlider else { return }
        guard abs(slider.value - target) > 0.001 else { return }
        slider.value = target
        slider.sendActions(for: .touchUpInside)
    }

    private var volumeSlider: UISlider? {
        findSlider(in: volumeView)
    }

    private func findSlider(in view: UIView) -> UISlider? {
        if let slider = view as? UISlider { return slider }
        for subview in view.subviews {
            if let found = findSlider(in: subview) { return found }
        }
        return nil
    }

    private func attachIfNeeded() {
        guard let window = keyWindow else { return }
        if hostWindow === window, volumeView.superview === window { return }
        volumeView.removeFromSuperview()
        volumeView.frame = CGRect(x: -1200, y: -1200, width: 120, height: 40)
        volumeView.alpha = 0.01
        window.addSubview(volumeView)
        window.layoutIfNeeded()
        hostWindow = window
    }

    private var keyWindow: UIWindow? {
        UIApplication.shared.connectedScenes
            .compactMap { $0 as? UIWindowScene }
            .flatMap(\.windows)
            .first { $0.isKeyWindow }
    }
}

/// 亮度/音量调节时画面中央的提示。
struct SwipeAdjustHUD: View {
    let kind: SwipeAdjustKind
    let value: Double

    private var percent: Int {
        Int((min(max(value, 0), 1) * 100).rounded())
    }

    private var iconName: String {
        switch kind {
        case .brightness:
            return "sun.max.fill"
        case .volume:
            switch value {
            case ..<0.001: return "speaker.slash.fill"
            case ..<0.34: return "speaker.wave.1.fill"
            case ..<0.67: return "speaker.wave.2.fill"
            default: return "speaker.wave.3.fill"
            }
        }
    }

    var body: some View {
        VStack(spacing: 8) {
            HStack(spacing: 8) {
                Image(systemName: iconName)
                    .font(.system(size: 16, weight: .semibold))
                    .frame(width: 22)
                Text("\(kind.title) \(percent)%")
                    .font(.footnote.weight(.semibold).monospacedDigit())
            }
            .foregroundStyle(.white)
            GeometryReader { geo in
                ZStack(alignment: .leading) {
                    Capsule().fill(.white.opacity(0.3))
                    Capsule()
                        .fill(.white)
                        .frame(width: max(3, geo.size.width * min(max(value, 0), 1)))
                }
            }
            .frame(width: 128, height: 4)
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 10)
        .background(.black.opacity(0.62), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
        .accessibilityElement(children: .ignore)
        .accessibilityIdentifier(kind == .brightness ? "brightnessHUD" : "volumeHUD")
        .accessibilityLabel("\(kind.title) \(percent)%")
    }
}
