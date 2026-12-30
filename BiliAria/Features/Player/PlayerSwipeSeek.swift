import QuartzCore
import SwiftUI

/// 横向滑动调节播放进度：位移决定方向，手速决定幅度（慢拖精细、快滑放大）。
enum SwipeSeekMath {
    /// 中速滑满整个视频宽度对应的秒数：按时长 20% 自适应，限制在 20~180 秒。
    static func fullWidthSeconds(duration: Double) -> Double {
        guard duration > 0 else { return 0 }
        return min(max(duration * 0.2, 20), 180)
    }

    static func secondsPerPoint(duration: Double, width: CGFloat) -> Double {
        guard duration > 0, width > 0 else { return 0 }
        return fullWidthSeconds(duration: duration) / Double(width)
    }

    /// 手速倍率：慢拖约 0.35x 精细调节，快速滑动最多放大到 2.5x。
    static func speedMultiplier(pointsPerSecond: Double) -> Double {
        min(max(0.35 + abs(pointsPerSecond) / 800, 0.35), 2.5)
    }

    static func advance(
        preview: Double,
        deltaX: Double,
        deltaTime: Double,
        duration: Double,
        width: CGFloat
    ) -> Double {
        guard deltaX != 0, deltaTime > 0, duration > 0, width > 0 else { return preview }
        let speed = deltaX / deltaTime
        let delta = deltaX * secondsPerPoint(duration: duration, width: width) * speedMultiplier(pointsPerSecond: speed)
        return min(max(preview + delta, 0), duration)
    }

    static func timeText(_ seconds: Double) -> String {
        guard seconds.isFinite, seconds >= 0 else { return "0:00" }
        let total = Int(seconds)
        let hours = total / 3600
        let minutes = (total % 3600) / 60
        let secs = total % 60
        return hours > 0
            ? String(format: "%d:%02d:%02d", hours, minutes, secs)
            : String(format: "%d:%02d", minutes, secs)
    }
}

/// 渐进式位移 + 瞬时手速倍率累加器；竖向为主的拖动会自动放弃，交还给外层滚动/点击。
struct SwipeSeekTracker {
    private(set) var preview: Double?
    private(set) var startTime: Double = 0
    private var lastX: CGFloat = 0
    private var lastTime: CFTimeInterval = 0
    private var decided = false
    private var rejected = false

    var isSeeking: Bool { preview != nil }

    mutating func update(
        translation: CGSize,
        currentTime: Double,
        duration: Double,
        width: CGFloat,
        now: CFTimeInterval = CACurrentMediaTime()
    ) {
        if !decided {
            decided = true
            rejected = abs(translation.height) > abs(translation.width)
            guard !rejected, duration > 0, width > 0 else { return }
            startTime = currentTime
            preview = currentTime
            lastX = translation.width
            lastTime = now
            return
        }
        guard !rejected, let current = preview else { return }
        let dx = Double(translation.width - lastX)
        let dt = max(now - lastTime, 0.008)
        preview = SwipeSeekMath.advance(
            preview: current,
            deltaX: dx,
            deltaTime: dt,
            duration: duration,
            width: width
        )
        lastX = translation.width
        lastTime = now
    }

    /// 结束手势并返回最终目标进度；竖向被忽略的手势返回 nil。
    mutating func finish(
        translation: CGSize,
        currentTime: Double,
        duration: Double,
        width: CGFloat,
        now: CFTimeInterval = CACurrentMediaTime()
    ) -> Double? {
        defer { reset() }
        guard !rejected, let current = preview else { return nil }
        let dx = Double(translation.width - lastX)
        guard dx != 0, duration > 0, width > 0 else { return current }
        let dt = max(now - lastTime, 0.008)
        return SwipeSeekMath.advance(
            preview: current,
            deltaX: dx,
            deltaTime: dt,
            duration: duration,
            width: width
        )
    }

    mutating func reset() {
        preview = nil
        decided = false
        rejected = false
    }
}

/// 横向调进度时画面中央的进度提示。
struct SeekHUD: View {
    let target: Double
    let base: Double
    let duration: Double

    var body: some View {
        HStack(spacing: 6) {
            Image(systemName: target >= base ? "forward.end.fill" : "backward.end.fill")
                .font(.caption.weight(.bold))
            Text("\(SwipeSeekMath.timeText(target)) / \(SwipeSeekMath.timeText(duration))")
                .font(.footnote.weight(.semibold).monospacedDigit())
            if delta != 0 {
                Text(delta > 0 ? "+\(delta)s" : "\(delta)s")
                    .font(.caption2.monospacedDigit())
                    .foregroundStyle(.white.opacity(0.78))
            }
        }
        .foregroundStyle(.white)
        .padding(.horizontal, 12)
        .padding(.vertical, 8)
        .background(.black.opacity(0.62), in: Capsule())
        .accessibilityIdentifier("seekHUD")
        .accessibilityLabel("进度 \(SwipeSeekMath.timeText(target))，共 \(SwipeSeekMath.timeText(duration))")
    }

    private var delta: Int {
        Int((target - base).rounded())
    }
}
