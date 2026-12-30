import SwiftUI

struct ScrollChromeMetrics: Equatable {
    var offset: CGFloat
    var contentHeight: CGFloat
    var containerHeight: CGFloat
}

extension View {
    /// 挂在 ScrollView / List 上：向下滚动隐藏顶部 chrome，向上滚动或回到顶部时恢复。
    func hideChromeOnScroll(_ hidden: Binding<Bool>, threshold: CGFloat = 24) -> some View {
        modifier(ScrollChromeHider(hidden: hidden, threshold: threshold))
    }
}

private struct ScrollChromeHider: ViewModifier {
    @Binding var hidden: Bool
    let threshold: CGFloat
    @State private var lastOffset: CGFloat?
    @State private var travel: CGFloat = 0
    @State private var suppressUntil = Date.distantPast

    func body(content: Content) -> some View {
        content
            .onScrollGeometryChange(for: ScrollChromeMetrics.self) { geo in
                ScrollChromeMetrics(
                    offset: geo.contentOffset.y + geo.contentInsets.top,
                    contentHeight: geo.contentSize.height,
                    containerHeight: geo.containerSize.height
                )
            } action: { _, new in
                // 回到顶部始终恢复
                if new.offset <= 4 {
                    if hidden {
                        withAnimation(.snappy(duration: 0.25)) { hidden = false }
                        suppressUntil = Date().addingTimeInterval(0.45)
                        lastOffset = new.offset
                        travel = 0
                    }
                    return
                }
                // chrome 显隐会改变安全区与列表位置，随之而来的偏移跳变不参与方向判断
                if Date() < suppressUntil {
                    lastOffset = new.offset
                    travel = 0
                    return
                }
                // 内容不足一屏时不隐藏
                guard new.contentHeight > new.containerHeight + 40 else { return }
                let previous = lastOffset ?? new.offset
                lastOffset = new.offset
                let delta = new.offset - previous
                guard delta != 0 else { return }
                if travel != 0, (delta > 0) != (travel > 0) {
                    travel = 0
                }
                travel += delta
                if travel > threshold, !hidden, new.offset > 56 {
                    withAnimation(.snappy(duration: 0.25)) { hidden = true }
                    suppressUntil = Date().addingTimeInterval(0.45)
                    lastOffset = new.offset
                    travel = 0
                } else if travel < -threshold, hidden {
                    withAnimation(.snappy(duration: 0.25)) { hidden = false }
                    suppressUntil = Date().addingTimeInterval(0.45)
                    lastOffset = new.offset
                    travel = 0
                }
            }
    }
}
