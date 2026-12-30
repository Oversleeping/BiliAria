import SwiftUI

/// X 式底部提示胶囊：自动消失，深色底白字在明暗模式下都一致。
private struct ToastModifier: ViewModifier {
    @Binding var message: String?

    func body(content: Content) -> some View {
        content
            .overlay(alignment: .bottom) {
                if let message {
                    Text(message)
                        .font(.subheadline.weight(.medium))
                        .foregroundStyle(.white)
                        .padding(.horizontal, 18)
                        .padding(.vertical, 11)
                        .background(.black.opacity(0.82), in: Capsule())
                        .shadow(color: .black.opacity(0.18), radius: 12, y: 4)
                        .padding(.bottom, 64)
                        .transition(.move(edge: .bottom).combined(with: .opacity))
                        .task(id: message) {
                            try? await Task.sleep(for: .seconds(1.8))
                            if self.message == message {
                                withAnimation(.snappy(duration: 0.25)) {
                                    self.message = nil
                                }
                            }
                        }
                }
            }
            .animation(.snappy(duration: 0.25), value: message)
    }
}

extension View {
    /// 绑定一个可选文案，非 nil 时在底部弹出 toast 并自动消失。
    func toast(_ message: Binding<String?>) -> some View {
        modifier(ToastModifier(message: message))
    }
}
