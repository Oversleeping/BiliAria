import SwiftUI

/// 播放设置面板：字幕、自动播放/记忆进度/默认清晰度/默认倍速，以及弹幕设置。
struct PlayerSettingsSheet: View {
    @Environment(PlayerSettingsStore.self) private var settings
    @Environment(\.dismiss) private var dismiss
    @State private var detent: PresentationDetent = .large
    let model: PlayerModel
    let danmaku: DanmakuModel?

    private var usableTracks: [SubtitleTrack] {
        model.subtitleTracks.filter { $0.url != nil }
    }

    var body: some View {
        NavigationStack {
            Form {
                subtitleSection
                playbackSection
                if let danmaku {
                    danmakuSections(danmaku)
                }
                Section {
                    Button("恢复全部默认设置", role: .destructive) {
                        resetAll()
                    }
                    .accessibilityIdentifier("resetAllPlayerSettings")
                }
            }
            .navigationTitle("播放设置")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("完成") { dismiss() }
                        .accessibilityIdentifier("playerSettingsDone")
                }
            }
        }
        .presentationDetents([.medium, .large], selection: $detent)
    }

    private func binding<Value>(_ keyPath: ReferenceWritableKeyPath<PlayerSettingsStore, Value>) -> Binding<Value> {
        Binding(
            get: { settings[keyPath: keyPath] },
            set: { settings[keyPath: keyPath] = $0 }
        )
    }

    // MARK: - 字幕

    @ViewBuilder
    private var subtitleSection: some View {
        Section {
            if usableTracks.isEmpty {
                Label("当前视频暂无可用字幕", systemImage: "captions.bubble")
                    .foregroundStyle(.secondary)
                    .accessibilityIdentifier("noSubtitlesHint")
            } else {
                Toggle("显示字幕", isOn: Binding(
                    get: { model.subtitlesEnabled },
                    set: { newValue in
                        model.subtitlesEnabled = newValue
                        settings.showSubtitles = newValue
                    }
                ))
                .accessibilityIdentifier("subtitleVisibleToggle")

                Picker("字幕轨道", selection: Binding(
                    get: { settings.subtitleTrackLanguage ?? "" },
                    set: { raw in
                        let language = raw.isEmpty ? nil : raw
                        settings.subtitleTrackLanguage = language
                        model.selectSubtitleLanguage(language)
                    }
                )) {
                    Text("自动").tag("")
                    ForEach(usableTracks) { track in
                        Text(trackTitle(track)).tag(track.lan)
                    }
                }
                .accessibilityIdentifier("subtitleTrackPicker")
            }

            Picker("字幕大小", selection: binding(\.subtitleSize)) {
                ForEach(SubtitleSize.allCases) { size in
                    Text(size.title).tag(size)
                }
            }
            .pickerStyle(.segmented)
            .accessibilityIdentifier("subtitleSizePicker")
        } header: {
            Text("字幕")
        } footer: {
            Text("字幕开关与轨道只影响当前视频；字幕大小对所有视频生效。")
        }
    }

    private func trackTitle(_ track: SubtitleTrack) -> String {
        let name = track.lanDoc.isEmpty ? track.lan : track.lanDoc
        return track.isAI ? "\(name)（AI）" : name
    }

    // MARK: - 播放

    @ViewBuilder
    private var playbackSection: some View {
        Section {
            Toggle("进入页面自动播放", isOn: binding(\.autoPlay))
                .accessibilityIdentifier("autoPlayToggle")
            Toggle("记忆上次播放进度", isOn: binding(\.resumePlayback))
                .accessibilityIdentifier("resumePlaybackToggle")
            Picker("默认清晰度", selection: binding(\.defaultQuality)) {
                ForEach(DefaultQualityOption.allCases) { option in
                    Text(option.title).tag(option.rawValue)
                }
            }
            .accessibilityIdentifier("defaultQualityPicker")
            Picker("默认倍速", selection: binding(\.defaultRate)) {
                ForEach(PlayerModel.availableRates, id: \.self) { rate in
                    Text(Self.rateText(rate)).tag(rate)
                }
            }
            .accessibilityIdentifier("defaultRatePicker")
        } header: {
            Text("播放")
        } footer: {
            Text("自动播放、默认清晰度与默认倍速在下次进入播放页时生效。")
        }
    }

    // MARK: - 弹幕

    @ViewBuilder
    private func danmakuSections(_ danmaku: DanmakuModel) -> some View {
        Section {
            Toggle("显示弹幕", isOn: Binding(
                get: { danmaku.isEnabled },
                set: { newValue in
                    if danmaku.isEnabled != newValue {
                        danmaku.toggleEnabled()
                    }
                }
            ))
            .accessibilityIdentifier("danmakuVisibleToggle")

            Picker("显示区域", selection: Binding(
                get: { danmaku.area },
                set: { danmaku.area = $0 }
            )) {
                ForEach(DanmakuArea.allCases) { item in
                    Text(item.title).tag(item)
                }
            }
            .pickerStyle(.segmented)
        } header: {
            Text("弹幕 · 显示区域")
        } footer: {
            Text("限制弹幕出现的范围，从视频顶部往下算；行数越少越不挡画面。底部弹幕仅在全屏模式下显示。")
        }

        Section("弹幕 · 不透明度") {
            HStack(spacing: 10) {
                Image(systemName: "circle.lefthalf.filled")
                    .foregroundStyle(.secondary)
                Slider(value: Binding(get: { danmaku.opacity }, set: { danmaku.opacity = $0 }), in: 0.1...1.0, step: 0.05)
                Text("\(Int((danmaku.opacity * 100).rounded()))%")
                    .font(.footnote.monospacedDigit())
                    .foregroundStyle(.secondary)
                    .frame(width: 44, alignment: .trailing)
            }
        }
        Section("弹幕 · 字号") {
            HStack(spacing: 10) {
                Image(systemName: "textformat.size")
                    .foregroundStyle(.secondary)
                Slider(value: Binding(get: { danmaku.fontScale }, set: { danmaku.fontScale = $0 }), in: 0.75...1.5, step: 0.05)
                Text("\(Int((danmaku.fontScale * 100).rounded()))%")
                    .font(.footnote.monospacedDigit())
                    .foregroundStyle(.secondary)
                    .frame(width: 44, alignment: .trailing)
            }
        }
        Section("弹幕 · 滚动速度") {
            HStack(spacing: 10) {
                Image(systemName: "speedometer")
                    .foregroundStyle(.secondary)
                Slider(value: Binding(get: { danmaku.speedScale }, set: { danmaku.speedScale = $0 }), in: 0.5...2.0, step: 0.1)
                Text(String(format: "%.1fx", danmaku.speedScale))
                    .font(.footnote.monospacedDigit())
                    .foregroundStyle(.secondary)
                    .frame(width: 44, alignment: .trailing)
            }
        }
        Section {
            Button("恢复弹幕默认") {
                danmaku.resetSettings()
            }
        }
    }

    private func resetAll() {
        settings.reset()
        model.subtitlesEnabled = true
        model.selectSubtitleLanguage(nil)
        danmaku?.resetSettings()
        if let danmaku, danmaku.isEnabled == false {
            danmaku.toggleEnabled()
        }
    }

    private static func rateText(_ rate: Double) -> String {
        if abs(rate.rounded() - rate) < 0.001 {
            return "\(Int(rate.rounded()))x"
        }
        if abs(rate * 10 - (rate * 10).rounded()) < 0.001 {
            return String(format: "%.1fx", rate)
        }
        return String(format: "%.2fx", rate)
    }
}
