import SwiftUI

/// 横屏全屏播放：顶部控件（清晰度/弹幕/设置/退出）与底部进度条 + 播放开关一起点按显隐、3 秒自动隐藏；双击播放/暂停。
/// 作为播放页内的全屏覆盖层使用，横竖屏切换由 PlayerPage 统一控制以保证转场顺滑。
struct FullscreenPlayerView: View {
    @Environment(ThemeStore.self) private var theme
    @Environment(PlayerSettingsStore.self) private var playerSettings
    let model: PlayerModel
    let danmaku: DanmakuModel?
    let onExit: () -> Void
    @State private var scrubValue: Double?
    @State private var chromeVisible = true
    @State private var hideTask: Task<Void, Never>?
    @State private var flashSymbol: String?
    @State private var flashToken = UUID()
    @State private var showQualityPicker = false
    @State private var viewWidth: CGFloat = 0
    @State private var viewHeight: CGFloat = 0
    @State private var seekTracker = SwipeSeekTracker()
    @State private var adjustTracker = SwipeAdjustTracker()
    @State private var adjustHUD: AdjustHUDState?
    @State private var adjustHUDTask: Task<Void, Never>?
    @State private var showSettings = false

    var body: some View {
        ZStack {
            Color.black.ignoresSafeArea()
            VideoSurface(player: model.player)
                .ignoresSafeArea()
            if let danmaku {
                DanmakuCanvas(player: model.player, model: danmaku)
                    .ignoresSafeArea()
            }
            if let subtitle = model.currentSubtitleText {
                Text(subtitle)
                    .font(.system(size: 18 * playerSettings.subtitleSize.scale, weight: .semibold))
                    .foregroundStyle(.white)
                    .multilineTextAlignment(.center)
                    .lineLimit(2)
                    .padding(.horizontal, 10)
                    .padding(.vertical, 4)
                    .background(.black.opacity(0.5), in: RoundedRectangle(cornerRadius: 4, style: .continuous))
                    .padding(.horizontal, 60)
                    .padding(.bottom, 72)
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottom)
                    .allowsHitTesting(false)
            }

            // 点按层：双击播放/暂停，单击显隐控件，左/右半区上下调亮度/音量，横向拖动调节进度
            Color.clear
                .contentShape(Rectangle())
                .ignoresSafeArea()
                .onTapGesture(count: 2) {
                    handleDoubleTap()
                }
                .onTapGesture {
                    toggleChrome()
                }
                .simultaneousGesture(fullscreenVideoGesture)

            if let preview = seekTracker.preview {
                SeekHUD(target: preview, base: seekTracker.startTime, duration: model.duration)
                    .allowsHitTesting(false)
                    .transition(.opacity)
            }
            if let adjustHUD {
                SwipeAdjustHUD(kind: adjustHUD.kind, value: adjustHUD.value)
                    .allowsHitTesting(false)
                    .transition(.opacity)
            }

            if let flashSymbol {
                Image(systemName: flashSymbol)
                    .font(.system(size: 40, weight: .semibold))
                    .foregroundStyle(.white.opacity(0.92))
                    .frame(width: 84, height: 84)
                    .background(.black.opacity(0.42), in: Circle())
                    .transition(.opacity)
                    .allowsHitTesting(false)
            }

            if chromeVisible {
                topChrome
                    .transition(.opacity)
                bottomBar
                    .transition(.opacity)
            }
        }
        .animation(.easeOut(duration: 0.18), value: flashSymbol)
        .animation(.easeOut(duration: 0.12), value: seekTracker.isSeeking)
        .animation(.easeOut(duration: 0.15), value: adjustHUD)
        .onGeometryChange(for: CGSize.self) { proxy in
            proxy.size
        } action: { _, newValue in
            if abs(newValue.width - viewWidth) > 0.5 {
                viewWidth = newValue.width
            }
            if abs(newValue.height - viewHeight) > 0.5 {
                viewHeight = newValue.height
            }
        }
        .background(Color.black)
        .statusBarHidden(true)
        .persistentSystemOverlays(.hidden)
        .onAppear {
            let env = ProcessInfo.processInfo.environment
            if env["BILIARIA_LAUNCH_FULLSCREEN_QUALITY"] == "1" {
                Task { @MainActor in
                    try? await Task.sleep(for: .seconds(1))
                    showQualityPicker = true
                }
            } else {
                scheduleHide(after: 2.5)
            }
        }
        .onDisappear {
            hideTask?.cancel()
            adjustHUDTask?.cancel()
            model.saveProgress()
        }
        .sheet(isPresented: $showSettings, onDismiss: { scheduleHide() }) {
            PlayerSettingsSheet(model: model, danmaku: danmaku)
        }
        .confirmationDialog("清晰度", isPresented: $showQualityPicker, titleVisibility: .visible) {
            ForEach(model.qualityOptions) { option in
                Button(option.id == model.selectedQualityID ? "✓ \(option.title)" : option.title) {
                    Task { await model.selectQuality(option.id) }
                    scheduleHide()
                }
            }
            Button("取消", role: .cancel) {
                scheduleHide()
            }
        }
    }

    // MARK: - 顶部控件（自动隐藏）

    private var topChrome: some View {
        VStack(spacing: 0) {
            HStack(spacing: 10) {
                Button {
                    onExit()
                } label: {
                    Image(systemName: "chevron.down")
                        .font(.headline.weight(.semibold))
                        .foregroundStyle(.white)
                        .frame(width: 36, height: 36)
                        .background(.black.opacity(0.45), in: Circle())
                }
                .accessibilityLabel("退出全屏")

                Spacer()

                Button {
                    showQualityPicker = true
                } label: {
                    HStack(spacing: 3) {
                        Text(selectedQualityTitle)
                            .font(.footnote.weight(.medium))
                        Image(systemName: "chevron.up.chevron.down")
                            .font(.caption2)
                    }
                    .foregroundStyle(.white)
                    .padding(.horizontal, 12)
                    .frame(height: 32)
                    .background(.black.opacity(0.45), in: Capsule())
                }
                .disabled(model.state != .ready || model.qualityOptions.isEmpty)
                .accessibilityLabel("清晰度")

                if let danmaku {
                    Button {
                        danmaku.toggleEnabled()
                        scheduleHide()
                    } label: {
                        Text("弹")
                            .font(.footnote.weight(.semibold))
                            .foregroundStyle(danmaku.isEnabled ? Color.white : Color.white.opacity(0.55))
                            .frame(width: 32, height: 32)
                            .background(
                                danmaku.isEnabled ? AnyShapeStyle(theme.accent) : AnyShapeStyle(Color.black.opacity(0.45)),
                                in: Circle()
                            )
                    }
                    .accessibilityLabel(danmaku.isEnabled ? "关闭弹幕" : "开启弹幕")
                }

                Button {
                    hideTask?.cancel()
                    showSettings = true
                } label: {
                    Image(systemName: "gearshape")
                        .font(.footnote.weight(.semibold))
                        .foregroundStyle(.white)
                        .frame(width: 32, height: 32)
                        .background(.black.opacity(0.45), in: Circle())
                }
                .accessibilityLabel("播放设置")
                .accessibilityIdentifier("fullscreenSettingsButton")
            }
            .padding(.horizontal, 16)
            .padding(.top, 10)
            .padding(.bottom, 28)
            .background(
                LinearGradient(colors: [.black.opacity(0.55), .clear], startPoint: .top, endPoint: .bottom)
            )

            Spacer(minLength: 0)
        }
    }

    // MARK: - 底部常驻进度条 + 播放开关

    private var bottomBar: some View {
        VStack(spacing: 0) {
            Spacer(minLength: 0)

            VStack(spacing: 4) {
                if let scrubValue {
                    Text("\(Self.timeText(scrubValue)) / \(Self.timeText(model.duration))")
                        .font(.footnote.monospacedDigit())
                        .foregroundStyle(.white)
                        .padding(.horizontal, 10)
                        .padding(.vertical, 4)
                        .background(.black.opacity(0.55), in: Capsule())
                        .allowsHitTesting(false)
                }

                HStack(spacing: 10) {
                    scrubber

                    Button {
                        guard model.state == .ready else { return }
                        model.togglePlay()
                        flash(model.isPlaying ? "play.fill" : "pause.fill")
                        scheduleHide()
                    } label: {
                        Image(systemName: model.isPlaying ? "pause.fill" : "play.fill")
                            .font(.system(size: 17, weight: .semibold))
                            .foregroundStyle(.white)
                            .frame(width: 36, height: 36)
                            .contentShape(Rectangle())
                    }
                    .disabled(model.state != .ready)
                    .accessibilityLabel(model.isPlaying ? "暂停" : "播放")
                    .accessibilityIdentifier("fullscreenPlayToggle")
                }
                .padding(.leading, 20)
                .padding(.trailing, 12)
            }
            .padding(.top, 6)
            .padding(.bottom, 6)
            .background(
                LinearGradient(colors: [.clear, .black.opacity(0.6)], startPoint: .top, endPoint: .bottom)
                    .ignoresSafeArea(edges: .bottom)
            )
        }
    }

    private var scrubber: some View {
        GeometryReader { geo in
            let width = max(geo.size.width, 1)
            let total = max(model.duration, 1)
            let progress = min(max((scrubValue ?? model.currentTime) / total, 0), 1)
            let scrubbing = scrubValue != nil
            let knob: CGFloat = scrubbing ? 16 : 11

            ZStack(alignment: .leading) {
                Capsule()
                    .fill(.white.opacity(0.32))
                    .frame(height: scrubbing ? 4 : 3)
                Capsule()
                    .fill(.white)
                    .frame(width: max(4, width * progress), height: scrubbing ? 4 : 3)
                Circle()
                    .fill(.white)
                    .frame(width: knob, height: knob)
                    .offset(x: min(max(0, width * progress - knob / 2), width - knob))
            }
            .frame(maxHeight: .infinity)
            .contentShape(Rectangle())
            .gesture(
                DragGesture(minimumDistance: 0)
                    .onChanged { value in
                        guard model.state == .ready, model.duration > 0 else { return }
                        hideTask?.cancel()
                        scrubValue = min(max(value.location.x / width, 0), 1) * model.duration
                    }
                    .onEnded { value in
                        guard model.state == .ready, model.duration > 0 else {
                            scrubValue = nil
                            return
                        }
                        let target = min(max(value.location.x / width, 0), 1) * model.duration
                        model.seek(to: target)
                        scrubValue = nil
                        scheduleHide()
                    }
            )
            .opacity(model.state == .ready ? 1 : 0.4)
        }
        .frame(height: 32)
    }

    // MARK: - 交互

    private var fullscreenVideoGesture: some Gesture {
        DragGesture(minimumDistance: 12, coordinateSpace: .local)
            .onChanged { value in
                handleSeekChanged(value)
                handleAdjustChanged(value)
            }
            .onEnded { value in
                handleSeekEnded(value)
                handleAdjustEnded()
            }
    }

    private func handleAdjustChanged(_ value: DragGesture.Value) {
        guard model.state == .ready, viewWidth > 0, viewHeight > 0 else { return }
        let wasAdjusting = adjustTracker.isActive
        let current = PlaybackAdjustment.currentValues()
        adjustTracker.update(
            translation: value.translation,
            startX: value.startLocation.x,
            width: viewWidth,
            height: viewHeight,
            brightness: current.brightness,
            volume: current.volume
        )
        if !wasAdjusting, adjustTracker.isActive {
            hideTask?.cancel()
        }
        if let kind = adjustTracker.kind, let preview = adjustTracker.preview {
            adjustHUDTask?.cancel()
            adjustHUD = AdjustHUDState(kind: kind, value: preview)
            PlaybackAdjustment.apply(kind: kind, value: preview)
        }
    }

    private func handleAdjustEnded() {
        guard let result = adjustTracker.finish() else { return }
        PlaybackAdjustment.apply(kind: result.kind, value: result.value)
        adjustHUD = AdjustHUDState(kind: result.kind, value: result.value)
        adjustHUDTask?.cancel()
        adjustHUDTask = Task { @MainActor in
            try? await Task.sleep(for: .milliseconds(900))
            guard !Task.isCancelled else { return }
            adjustHUD = nil
        }
        scheduleHide()
    }

    private func handleSeekChanged(_ value: DragGesture.Value) {
        guard model.state == .ready, model.duration > 0, viewWidth > 0 else { return }
        let wasSeeking = seekTracker.isSeeking
        seekTracker.update(
            translation: value.translation,
            currentTime: model.currentTime,
            duration: model.duration,
            width: viewWidth
        )
        if !wasSeeking, seekTracker.isSeeking {
            hideTask?.cancel()
        }
    }

    private func handleSeekEnded(_ value: DragGesture.Value) {
        let target = seekTracker.finish(
            translation: value.translation,
            currentTime: model.currentTime,
            duration: model.duration,
            width: viewWidth
        )
        if let target, model.state == .ready, model.duration > 0 {
            model.seek(to: target)
            scheduleHide()
        }
    }

    private var selectedQualityTitle: String {
        model.qualityOptions.first { $0.id == model.selectedQualityID }?.title ?? "清晰度"
    }

    private func handleDoubleTap() {
        guard model.state == .ready else { return }
        model.togglePlay()
        flash(model.isPlaying ? "play.fill" : "pause.fill")
        scheduleHide()
    }

    private func flash(_ symbol: String) {
        let token = UUID()
        flashToken = token
        flashSymbol = symbol
        Task { @MainActor in
            try? await Task.sleep(for: .milliseconds(550))
            guard flashToken == token else { return }
            flashSymbol = nil
        }
    }

    private func toggleChrome() {
        if chromeVisible {
            hideTask?.cancel()
            withAnimation(.easeInOut(duration: 0.2)) {
                chromeVisible = false
            }
        } else {
            withAnimation(.easeInOut(duration: 0.2)) {
                chromeVisible = true
            }
            scheduleHide()
        }
    }

    private func scheduleHide(after seconds: Double = 3) {
        hideTask?.cancel()
        hideTask = Task { @MainActor in
            try? await Task.sleep(for: .seconds(seconds))
            guard !Task.isCancelled, model.isPlaying else { return }
            withAnimation(.easeInOut(duration: 0.25)) {
                chromeVisible = false
            }
        }
    }

    private static func timeText(_ seconds: Double) -> String {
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
