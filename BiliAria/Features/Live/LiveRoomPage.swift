import AVFoundation
import SwiftUI

/// 直播间页：竖屏 HLS 播放 + 主播信息 + 实时弹幕互动面板。
struct LiveRoomPage: View {
    @Environment(ThemeStore.self) private var theme
    private let client: BiliClient
    private let room: LiveRoom
    @State private var model: LiveRoomModel
    @State private var chat: LiveChatModel
    @State private var showFullscreen = false

    init(client: BiliClient, room: LiveRoom) {
        self.client = client
        self.room = room
        _model = State(initialValue: LiveRoomModel(room: room, client: client))
        _chat = State(initialValue: LiveChatModel())
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                videoArea
                infoArea
                Divider()
                    .padding(.horizontal, 16)
                chatPanel
            }
            .padding(.bottom, 16)
            .readableWidth(AdaptiveMetrics.wideMaxWidth)
        }
        .navigationBarTitleDisplayMode(.inline)
        .task {
            if chat.state == .idle || chat.state == .disconnected {
                chat.connect(roomID: room.roomID, client: client)
            }
            if model.state == .idle {
                await model.start()
            }
            let env = ProcessInfo.processInfo.environment
            if env["BILIARIA_LAUNCH_LIVE_FULLSCREEN"] == "1" {
                try? await Task.sleep(for: .seconds(4))
                if model.state == .ready {
                    showFullscreen = true
                }
            }
        }
        .onDisappear {
            if !showFullscreen {
                chat.disconnect()
                model.stop()
            }
        }
        .fullScreenCover(isPresented: $showFullscreen) {
            FullscreenLiveView(model: model, chat: chat)
        }
    }

    // MARK: - 播放区域

    @ViewBuilder
    private var videoArea: some View {
        ZStack {
            Color.black
            VideoSurface(player: model.player)
            if model.state == .ready && !model.isPlaying {
                Image(systemName: "play.circle.fill")
                    .font(.system(size: 46))
                    .foregroundStyle(.white.opacity(0.85))
                    .allowsHitTesting(false)
            }
            switch model.state {
            case .idle:
                loadingOverlay("加载中…")
            case .loading(let step):
                loadingOverlay(step.isEmpty ? "加载中…" : step)
            case .offline(let message):
                VStack(spacing: 10) {
                    Image(systemName: "moon.zzz")
                        .font(.title2)
                        .foregroundStyle(.white)
                    Text(message)
                        .font(.footnote)
                        .foregroundStyle(.white.opacity(0.9))
                    Button("重试") {
                        Task { await model.retry() }
                    }
                    .buttonStyle(.borderedProminent)
                }
            case .failed(let message):
                VStack(spacing: 10) {
                    Image(systemName: "exclamationmark.triangle")
                        .font(.title2)
                        .foregroundStyle(.white)
                    Text(message)
                        .font(.footnote)
                        .foregroundStyle(.white.opacity(0.9))
                        .multilineTextAlignment(.center)
                        .padding(.horizontal, 24)
                    Button("重试") {
                        Task { await model.retry() }
                    }
                    .buttonStyle(.borderedProminent)
                }
            case .ready:
                Button {
                    showFullscreen = true
                } label: {
                    Image(systemName: "arrow.up.left.and.arrow.down.right")
                        .font(.caption.weight(.bold))
                        .foregroundStyle(.white)
                        .frame(width: 32, height: 32)
                        .background(.black.opacity(0.45), in: Circle())
                }
                .accessibilityLabel("全屏观看")
                .padding(8)
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topTrailing)
            }
        }
        .aspectRatio(16.0 / 9.0, contentMode: .fit)
        .frame(maxWidth: .infinity)
        .background(Color.black)
        .clipped()
        .contentShape(Rectangle())
        .onTapGesture {
            guard model.state == .ready else { return }
            model.togglePlay()
        }
    }

    private func loadingOverlay(_ text: String) -> some View {
        VStack(spacing: 10) {
            ProgressView()
                .tint(.white)
            Text(text)
                .font(.footnote)
                .foregroundStyle(.white.opacity(0.9))
        }
    }

    // MARK: - 主播信息

    private var infoArea: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .top, spacing: 8) {
                if model.state == .ready {
                    HStack(spacing: 4) {
                        Circle()
                            .fill(theme.accent)
                            .frame(width: 5, height: 5)
                        Text("直播中")
                            .font(.caption2.weight(.semibold))
                    }
                    .foregroundStyle(theme.accent)
                    .padding(.horizontal, 7)
                    .padding(.vertical, 4)
                    .background(theme.accent.opacity(0.12), in: Capsule())
                    .padding(.top, 1)
                }
                Text(model.title)
                    .font(.headline)
                    .lineLimit(3)
            }

            HStack(spacing: 10) {
                AsyncImage(url: room.faceURL) { phase in
                    if case .success(let image) = phase {
                        image.resizable().scaledToFill()
                    } else {
                        Image(systemName: "person.crop.circle.fill")
                            .resizable()
                            .foregroundStyle(Color.secondary.opacity(0.5))
                    }
                }
                .frame(width: 34, height: 34)
                .clipShape(Circle())

                VStack(alignment: .leading, spacing: 2) {
                    Text(model.ownerName.isEmpty ? "未知主播" : model.ownerName)
                        .font(.subheadline.weight(.semibold))
                        .lineLimit(1)
                    HStack(spacing: 6) {
                        Label("\(model.onlineText) 人气", systemImage: "person.2.fill")
                        if !model.areaText.isEmpty {
                            Text("· \(model.areaText)")
                                .lineLimit(1)
                        }
                    }
                    .font(.caption)
                    .foregroundStyle(.secondary)
                }
                Spacer(minLength: 0)
            }
        }
        .padding(.horizontal, 16)
    }

    // MARK: - 弹幕面板

    private var chatPanel: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 8) {
                Text("弹幕互动")
                    .font(.headline)
                Spacer()
                HStack(spacing: 5) {
                    Circle()
                        .fill(chatStatusColor)
                        .frame(width: 6, height: 6)
                    Text(chatStatusText)
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                }
            }
            .padding(.horizontal, 16)

            chatBody
        }
    }

    private var chatBody: some View {
        ScrollViewReader { proxy in
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 8) {
                    if chat.messages.isEmpty {
                        Text(chatEmptyText)
                            .font(.footnote)
                            .foregroundStyle(.secondary)
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 32)
                    } else {
                        ForEach(chat.messages) { message in
                            LiveChatLine(message: message, accent: theme.accent)
                                .id(message.id)
                        }
                    }
                }
                .padding(.horizontal, 12)
                .padding(.vertical, 10)
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .frame(height: 320)
            .background(Color.secondary.opacity(0.07), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
            .padding(.horizontal, 12)
            .onChange(of: chat.messages.last?.id) { _, _ in
                guard let last = chat.messages.last else { return }
                withAnimation(.easeOut(duration: 0.15)) {
                    proxy.scrollTo(last.id, anchor: .bottom)
                }
            }
        }
    }

    private var chatStatusText: String {
        switch chat.state {
        case .idle, .connecting: return "连接中…"
        case .connected: return "已连接"
        case .disconnected: return "已断开"
        }
    }

    private var chatStatusColor: Color {
        switch chat.state {
        case .connected: return .green
        case .idle, .connecting: return .orange
        case .disconnected: return .secondary
        }
    }

    private var chatEmptyText: String {
        switch chat.state {
        case .idle, .connecting: return "正在连接弹幕服务器…"
        case .connected: return "还没有收到弹幕，先看会儿直播吧"
        case .disconnected: return "弹幕未连接"
        }
    }
}

private struct LiveChatLine: View {
    let message: LiveChatMessage
    let accent: Color

    @ViewBuilder
    var body: some View {
        switch message.kind {
        case .danmaku:
            HStack(alignment: .firstTextBaseline, spacing: 0) {
                Text("\(message.user)：")
                    .font(.footnote.weight(.medium))
                    .foregroundStyle(.secondary)
                Text(message.text)
                    .font(.footnote)
                    .foregroundStyle(textColor)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        case .gift:
            HStack(alignment: .firstTextBaseline, spacing: 4) {
                Image(systemName: "gift.fill")
                    .font(.caption2)
                Text("\(message.user) \(message.text)")
                    .font(.footnote.weight(.medium))
                    .foregroundStyle(accent)
                Spacer(minLength: 0)
            }
            .padding(.horizontal, 8)
            .padding(.vertical, 5)
            .background(accent.opacity(0.1), in: RoundedRectangle(cornerRadius: 8, style: .continuous))
        case .superChat:
            VStack(alignment: .leading, spacing: 2) {
                Text(message.user)
                    .font(.caption.weight(.semibold))
                Text(message.text)
                    .font(.footnote)
            }
            .foregroundStyle(.white)
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, 10)
            .padding(.vertical, 7)
            .background(accent, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
        case .enter:
            Text("\(message.user) \(message.text)")
                .font(.caption)
                .foregroundStyle(.tertiary)
                .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    private var textColor: Color {
        guard let raw = message.color else { return .primary }
        return Color(
            red: Double((raw >> 16) & 0xFF) / 255,
            green: Double((raw >> 8) & 0xFF) / 255,
            blue: Double(raw & 0xFF) / 255
        )
    }
}

/// 横屏全屏看直播：实时弹幕滚动在画面上半部分，点按显隐控件，3 秒自动隐藏。
private struct FullscreenLiveView: View {
    let model: LiveRoomModel
    let chat: LiveChatModel
    @Environment(\.dismiss) private var dismiss
    @Environment(ThemeStore.self) private var theme
    @State private var chromeVisible = true
    @State private var showQualityPicker = false
    @State private var hideTask: Task<Void, Never>?

    var body: some View {
        ZStack {
            Color.black.ignoresSafeArea()
            VideoSurface(player: model.player)
                .ignoresSafeArea()

            LiveDanmakuOverlay(chat: chat)
                .ignoresSafeArea()

            Color.clear
                .contentShape(Rectangle())
                .ignoresSafeArea()
                .onTapGesture {
                    if showQualityPicker {
                        withAnimation(.easeOut(duration: 0.15)) { showQualityPicker = false }
                        scheduleHide()
                        return
                    }
                    withAnimation(.easeOut(duration: 0.2)) {
                        chromeVisible.toggle()
                    }
                    if chromeVisible {
                        scheduleHide()
                    } else {
                        hideTask?.cancel()
                    }
                }

            if showQualityPicker {
                VStack {
                    HStack {
                        Spacer()
                        qualityPicker
                    }
                    Spacer()
                }
                .padding(.top, 54)
                .padding(.trailing, 16)
                .transition(.opacity.combined(with: .scale(scale: 0.94, anchor: .topTrailing)))
            }

            if chromeVisible {
                VStack {
                    HStack(spacing: 10) {
                        Button {
                            dismiss()
                        } label: {
                            Image(systemName: "chevron.down")
                                .font(.title3.weight(.semibold))
                                .foregroundStyle(.white)
                                .frame(width: 40, height: 40)
                                .background(.black.opacity(0.45), in: Circle())
                        }
                        .accessibilityLabel("退出全屏")
                        Spacer()
                        qualityButton
                        Button {
                            model.togglePlay()
                        } label: {
                            HStack(spacing: 5) {
                                Image(systemName: model.isPlaying ? "pause.fill" : "play.fill")
                                    .font(.caption.weight(.bold))
                                Text(model.isPlaying ? "直播中" : "已暂停")
                                    .font(.footnote.weight(.medium))
                            }
                            .foregroundStyle(.white)
                            .padding(.horizontal, 12)
                            .padding(.vertical, 7)
                            .background(.black.opacity(0.45), in: Capsule())
                        }
                        .accessibilityLabel(model.isPlaying ? "暂停" : "播放")
                    }
                    .padding(.horizontal, 16)
                    .padding(.top, 8)

                    Spacer()

                    VStack(alignment: .leading, spacing: 2) {
                        Text(model.title)
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(.white)
                            .lineLimit(1)
                        Text("\(model.ownerName) · \(model.onlineText) 人气")
                            .font(.caption)
                            .foregroundStyle(.white.opacity(0.8))
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.horizontal, 16)
                    .padding(.bottom, 14)
                }
                .transition(.opacity)
            }
        }
        .statusBarHidden(true)
        .persistentSystemOverlays(.hidden)
        .onAppear {
            OrientationController.lock(.landscape)
            scheduleHide()
        }
        .onDisappear {
            hideTask?.cancel()
            OrientationController.lock(.portrait)
        }
    }

    @ViewBuilder
    private var qualityButton: some View {
        if !model.qualityOptions.isEmpty {
            Button {
                hideTask?.cancel()
                withAnimation(.easeOut(duration: 0.15)) {
                    showQualityPicker.toggle()
                }
            } label: {
                HStack(spacing: 3) {
                    if model.isSwitchingQuality {
                        ProgressView()
                            .tint(.white)
                            .scaleEffect(0.7)
                    } else {
                        Text(model.currentQualityTitle)
                            .font(.footnote.weight(.medium))
                        Image(systemName: "chevron.up.chevron.down")
                            .font(.caption2)
                    }
                }
                .foregroundStyle(.white)
                .padding(.horizontal, 12)
                .frame(height: 32)
                .background(.black.opacity(0.45), in: Capsule())
            }
            .buttonStyle(.plain)
            .accessibilityLabel("清晰度")
            .accessibilityIdentifier("liveQualityButton")
        }
    }

    /// 自定义清晰度弹层（不用系统 Menu，避免 3 秒自动隐藏控件时连带把菜单关掉）。
    private var qualityPicker: some View {
        VStack(alignment: .leading, spacing: 0) {
            ForEach(model.qualityOptions) { option in
                Button {
                    if option.id != model.selectedQualityID {
                        Task { await model.setQuality(option.id) }
                    }
                    withAnimation(.easeOut(duration: 0.15)) { showQualityPicker = false }
                    scheduleHide()
                } label: {
                    HStack(spacing: 14) {
                        Text(option.title)
                            .font(.subheadline.weight(option.id == model.selectedQualityID ? .semibold : .regular))
                        Spacer(minLength: 10)
                        if option.id == model.selectedQualityID {
                            Image(systemName: "checkmark")
                                .font(.caption.weight(.bold))
                                .foregroundStyle(theme.accent)
                        }
                    }
                    .foregroundStyle(.white)
                    .padding(.horizontal, 14)
                    .frame(height: 40)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityIdentifier("liveQualityOption_\(option.id)")
                if option.id != model.qualityOptions.last?.id {
                    Rectangle()
                        .fill(.white.opacity(0.14))
                        .frame(height: 0.5)
                        .padding(.horizontal, 10)
                }
            }
        }
        .frame(width: 150)
        .background(.black.opacity(0.78), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .strokeBorder(.white.opacity(0.14), lineWidth: 0.5)
        )
    }

    private func scheduleHide() {
        hideTask?.cancel()
        hideTask = Task { @MainActor in
            try? await Task.sleep(for: .seconds(3))
            guard !Task.isCancelled else { return }
            withAnimation(.easeOut(duration: 0.25)) {
                showQualityPicker = false
                chromeVisible = false
            }
        }
    }
}
