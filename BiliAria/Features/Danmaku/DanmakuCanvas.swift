import AVFoundation
import Combine
import SwiftUI
import UIKit

struct DanmakuTextImage {
    let image: UIImage
    let padding: CGFloat
}

/// 弹幕文字位图缓存：每条弹幕按（id、颜色、字号、不透明度、屏幕缩放）预渲染一次，绘制帧只做位图贴图。
@MainActor
final class DanmakuTextRenderer {
    private var cache: [String: DanmakuTextImage] = [:]
    private var displayScale: CGFloat = 2

    func setDisplayScale(_ scale: CGFloat) {
        let clamped = max(scale, 1)
        if abs(clamped - displayScale) > 0.01 {
            displayScale = clamped
            cache.removeAll()
        }
    }

    func prepare(items: [DanmakuDisplayItem], fontScale: Double, opacity: Double) {
        for item in items where lookup(item: item, fontScale: fontScale, opacity: opacity) == nil {
            _ = render(item: item, fontScale: fontScale, opacity: opacity)
        }
        if cache.count > 1800 {
            cache.removeAll()
        }
    }

    func lookup(item: DanmakuDisplayItem, fontScale: Double, opacity: Double) -> DanmakuTextImage? {
        cache[cacheKey(item: item, fontScale: fontScale, opacity: opacity)]
    }

    private func render(item: DanmakuDisplayItem, fontScale: Double, opacity: Double) -> DanmakuTextImage {
        let key = cacheKey(item: item, fontScale: fontScale, opacity: opacity)
        let font = UIFont.systemFont(ofSize: DanmakuModel.baseFontSize * fontScale, weight: .medium)
        let shadow = NSShadow()
        shadow.shadowColor = UIColor.black.withAlphaComponent(0.78)
        shadow.shadowBlurRadius = 1.5
        shadow.shadowOffset = CGSize(width: 0, height: 1)
        let attributed = NSAttributedString(
            string: item.content,
            attributes: [
                .font: font,
                .foregroundColor: Self.uiColor(item.color, opacity: opacity),
                .shadow: shadow,
            ]
        )
        let textSize = attributed.size()
        let padding: CGFloat = 4
        let canvasSize = CGSize(
            width: ceil(textSize.width) + padding * 2,
            height: ceil(textSize.height) + padding * 2
        )
        let format = UIGraphicsImageRendererFormat()
        format.scale = displayScale
        format.opaque = false
        let image = UIGraphicsImageRenderer(size: canvasSize, format: format).image { _ in
            attributed.draw(at: CGPoint(x: padding, y: padding))
        }
        let rendered = DanmakuTextImage(image: image, padding: padding)
        cache[key] = rendered
        return rendered
    }

    private func cacheKey(item: DanmakuDisplayItem, fontScale: Double, opacity: Double) -> String {
        "\(item.id)|\(item.color)|\(Int((fontScale * 1000).rounded()))|\(Int((opacity * 1000).rounded()))|\(Int((displayScale * 100).rounded()))"
    }

    static func uiColor(_ rgb: UInt32, opacity: Double) -> UIColor {
        let value = rgb == 0 ? 0xFFFFFF : rgb
        return UIColor(
            red: CGFloat((value >> 16) & 0xFF) / 255,
            green: CGFloat((value >> 8) & 0xFF) / 255,
            blue: CGFloat(value & 0xFF) / 255,
            alpha: CGFloat(min(max(opacity, 0.05), 1.0))
        )
    }
}

/// 弹幕绘制层：由 60fps 定时器驱动重绘，以 AVPlayer 当前时间计算滚动/顶部/底部弹幕的位置；
/// 文字预先渲染成位图并缓存，帧内只做位图贴图，避免每帧解析 Text 与阴影滤镜。
struct DanmakuCanvas: View {
    let player: AVPlayer
    let model: DanmakuModel

    @Environment(\.displayScale) private var displayScale
    @State private var tick = 0
    @State private var renderer = DanmakuTextRenderer()
    @State private var lastTime: Double = .nan
    @State private var needsRedraw = true
    private static let timer = Timer.publish(every: 1.0 / 60.0, on: .main, in: .common).autoconnect()

    var body: some View {
        Canvas { context, size in
            _ = tick
            let time = player.currentTime().seconds
            guard model.isEnabled, time.isFinite else { return }
            let active = model.activeItems(at: time)
            guard !active.isEmpty else { return }
            let laneHeight = model.laneHeight
            let laneLimit = model.visibleScrollLaneLimit(canvasHeight: Double(size.height))
            let showsBottom = model.area == .full
            for item in active {
                switch item.kind {
                case .scroll:
                    guard item.lane < laneLimit else { continue }
                case .top:
                    guard item.lane < min(laneLimit, DanmakuModel.fixedLaneCount) else { continue }
                case .bottom:
                    guard showsBottom else { continue }
                }
                guard let textImage = renderer.lookup(item: item, fontScale: model.fontScale, opacity: model.opacity) else {
                    continue
                }
                let origin: CGPoint
                switch item.kind {
                case .scroll:
                    let x = size.width - (time - item.startTime) * model.scrollSpeed
                    let y = DanmakuModel.topInset + Double(item.lane) * laneHeight
                    origin = CGPoint(x: x, y: y)
                case .top:
                    let x = (size.width - item.textWidth) / 2
                    let y = DanmakuModel.topInset + Double(item.lane) * laneHeight
                    origin = CGPoint(x: x, y: y)
                case .bottom:
                    let x = (size.width - item.textWidth) / 2
                    let y = size.height - DanmakuModel.bottomInset - Double(item.lane + 1) * laneHeight
                    origin = CGPoint(x: x, y: y)
                }
                let padding = textImage.padding
                let rect = CGRect(
                    x: origin.x - padding,
                    y: origin.y - padding,
                    width: textImage.image.size.width,
                    height: textImage.image.size.height
                )
                context.draw(Image(uiImage: textImage.image), in: rect)
            }
        }
        .onReceive(Self.timer) { _ in
            let time = player.currentTime().seconds
            if time.isFinite {
                model.advance(to: time)
                if model.isEnabled {
                    renderer.setDisplayScale(displayScale)
                    renderer.prepare(
                        items: model.activeItems(at: time),
                        fontScale: model.fontScale,
                        opacity: model.opacity
                    )
                }
            }
            let playing = player.timeControlStatus == .playing
            if playing || needsRedraw || time != lastTime {
                needsRedraw = false
                lastTime = time
                tick &+= 1
            }
        }
        .onChange(of: model.items.count) { _, _ in needsRedraw = true }
        .onChange(of: model.fontScale) { _, _ in needsRedraw = true }
        .onChange(of: model.opacity) { _, _ in needsRedraw = true }
        .onChange(of: model.area) { _, _ in needsRedraw = true }
        .onChange(of: model.speedScale) { _, _ in needsRedraw = true }
        .onChange(of: model.isEnabled) { _, _ in needsRedraw = true }
        .allowsHitTesting(false)
    }
}
