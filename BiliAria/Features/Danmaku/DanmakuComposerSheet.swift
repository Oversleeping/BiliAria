import SwiftUI

/// 发弹幕面板：输入文本、选择模式，发送到当前播放位置。
struct DanmakuComposerSheet: View {
    let model: PlayerModel
    let danmaku: DanmakuModel?
    @Environment(\.dismiss) private var dismiss
    @State private var text = ""
    @State private var mode = 1
    @State private var isSending = false
    @State private var errorMessage: String?
    @FocusState private var focused: Bool

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    TextField("发一条友善的弹幕", text: $text, axis: .vertical)
                        .lineLimit(1...3)
                        .focused($focused)
                        .onChange(of: text) { _, newValue in
                            if newValue.count > 100 {
                                text = String(newValue.prefix(100))
                            }
                        }
                } footer: {
                    Text("\(text.count)/100 · 将发送在当前播放位置 \(Self.timeText(model.currentTime))")
                }
                Section("弹幕模式") {
                    Picker("弹幕模式", selection: $mode) {
                        Text("滚动").tag(1)
                        Text("顶部").tag(5)
                        Text("底部").tag(4)
                    }
                    .pickerStyle(.segmented)
                    .labelsHidden()
                }
                if let errorMessage {
                    Section {
                        Text(errorMessage)
                            .font(.footnote)
                            .foregroundStyle(.red)
                    }
                }
            }
            .navigationTitle("发送弹幕")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("取消") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    if isSending {
                        ProgressView()
                    } else {
                        Button("发送") {
                            Task { await send() }
                        }
                        .disabled(trimmedText.isEmpty)
                    }
                }
            }
        }
        .presentationDetents([.medium, .large])
        .onAppear { focused = true }
    }

    private var trimmedText: String {
        text.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private func send() async {
        let message = trimmedText
        guard !message.isEmpty, !isSending else { return }
        isSending = true
        errorMessage = nil
        do {
            let progress = model.currentTime
            try await model.sendDanmaku(message: message, mode: mode)
            danmaku?.ingest([DanmakuRaw(
                progress: progress,
                mode: mode,
                fontSize: 25,
                color: 0xFFFFFF,
                content: message
            )])
            dismiss()
        } catch {
            errorMessage = error.localizedDescription
        }
        isSending = false
    }

    private static func timeText(_ seconds: Double) -> String {
        guard seconds.isFinite, seconds >= 0 else { return "0:00" }
        let total = Int(seconds)
        return String(format: "%d:%02d", total / 60, total % 60)
    }
}
