import Combine
import SwiftUI
import UIKit

/// 直播全屏弹幕层：把实时收到的弹幕绘制成从右向左滚动的弹幕，集中在画面上半部分。
struct LiveDanmakuOverlay: View {
    let chat: LiveChatModel
    @State private var items: [Item] = []
    @State private var seenIDs: Set<UUID> = []
    @State private var tick = 0
    @State private var canvasSize: CGSize = .zero
    private static let timer = Timer.publish(every: 1.0 / 30.0, on: .main, in: .common).autoconnect()

    private static let fontSize: CGFloat = 17
    private static let speed: CGFloat = 92
    private static let laneHeight: CGFloat = 30
    private static let topInset: CGFloat = 12

    struct Item: Identifiable {
        let id = UUID()
        let text: String
        let color: UInt32?
        let start: Date
        let lane: Int
        let textWidth: CGFloat
    }

    var body: some View {
        Canvas { context, size in
            _ = tick
            let now = Date()
            var layer = context
            layer.addFilter(.shadow(color: .black.opacity(0.8), radius: 1.5, x: 0, y: 1))
            let font = Font.system(size: Self.fontSize, weight: .semibold)
            for item in items {
                let elapsed = now.timeIntervalSince(item.start)
                let x = size.width - CGFloat(elapsed) * Self.speed
                if x + item.textWidth < 0 { continue }
                let y = Self.topInset + CGFloat(item.lane) * Self.laneHeight
                let text = Text(item.text)
                    .font(font)
                    .foregroundStyle(Color(uiColor: Self.uiColor(item.color)))
                layer.draw(layer.resolve(text), at: CGPoint(x: x, y: y), anchor: .topLeading)
            }
        }
        .onGeometryChange(for: CGSize.self) { proxy in
            proxy.size
        } action: { _, newValue in
            if newValue != canvasSize {
                canvasSize = newValue
            }
        }
        .onReceive(Self.timer) { _ in
            tick &+= 1
            let now = Date()
            spawnNewMessages(now: now)
            let width = canvasSize.width > 0 ? canvasSize.width : 844
            items.removeAll { item in
                now.timeIntervalSince(item.start) > Double((width + item.textWidth) / Self.speed) + 0.5
            }
        }
        .onAppear {
            seenIDs = Set(chat.messages.map(\.id))
        }
        .allowsHitTesting(false)
    }

    private func spawnNewMessages(now: Date) {
        let fresh = chat.messages.filter { !seenIDs.contains($0.id) && $0.kind == .danmaku }
        guard !fresh.isEmpty else { return }
        for message in fresh {
            seenIDs.insert(message.id)
            enqueue(text: message.text, color: message.color, now: now)
        }
        if seenIDs.count > 400 {
            seenIDs = Set(chat.messages.map(\.id))
        }
    }

    private func enqueue(text: String, color: UInt32?, now: Date) {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        let width = canvasSize.width > 0 ? canvasSize.width : 844
        let height = canvasSize.height > 0 ? canvasSize.height : 390
        // 只占画面上半部分（约 45% 高度）
        let laneCount = max(2, min(6, Int((height * 0.45) / Self.laneHeight)))
        let textWidth = ceil(CGFloat(trimmed.count) * Self.fontSize * 1.02) + 12
        var lane = -1
        for candidate in 0..<laneCount {
            let busy = items.contains { item in
                guard item.lane == candidate else { return false }
                // 前一条弹幕完全进入画面（尾巴离开右边缘）后即可复用该车道
                let enterDuration = Double((item.textWidth + 28) / Self.speed)
                return now.timeIntervalSince(item.start) < enterDuration
            }
            if !busy {
                lane = candidate
                break
            }
        }
        guard lane >= 0 else { return }
        items.append(Item(text: trimmed, color: color, start: now, lane: lane, textWidth: textWidth))
    }

    private static func uiColor(_ rgb: UInt32?) -> UIColor {
        guard let rgb, rgb != 0 else { return .white }
        return UIColor(
            red: CGFloat((rgb >> 16) & 0xFF) / 255,
            green: CGFloat((rgb >> 8) & 0xFF) / 255,
            blue: CGFloat(rgb & 0xFF) / 255,
            alpha: 1
        )
    }
}
