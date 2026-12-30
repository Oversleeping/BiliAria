import Foundation
import Observation

/// 字幕字号档位。
enum SubtitleSize: String, CaseIterable, Identifiable, Codable, Sendable {
    case small
    case standard
    case large
    case extraLarge

    var id: String { rawValue }

    var title: String {
        switch self {
        case .small: return "小"
        case .standard: return "标准"
        case .large: return "大"
        case .extraLarge: return "特大"
        }
    }

    var scale: Double {
        switch self {
        case .small: return 0.8
        case .standard: return 1.0
        case .large: return 1.25
        case .extraLarge: return 1.5
        }
    }
}

/// 默认清晰度选项。
enum DefaultQualityOption: Int, CaseIterable, Identifiable, Sendable {
    case q1080 = 80
    case q720 = 64
    case q480 = 32
    case q360 = 16

    var id: Int { rawValue }

    var title: String {
        switch self {
        case .q1080: return "1080P"
        case .q720: return "720P"
        case .q480: return "480P"
        case .q360: return "360P"
        }
    }
}

/// 播放设置（字幕、自动播放、记忆进度、默认清晰度/倍速），持久化到 UserDefaults。
@MainActor
@Observable
final class PlayerSettingsStore {
    private enum Keys {
        static let showSubtitles = "player.showSubtitles"
        static let subtitleLanguage = "player.subtitleLanguage"
        static let subtitleSize = "player.subtitleSize"
        static let autoPlay = "player.autoPlay"
        static let resumePlayback = "player.resumePlayback"
        static let defaultQuality = "player.defaultQuality"
        static let defaultRate = "player.defaultRate"
    }

    var showSubtitles: Bool {
        didSet { defaults.set(showSubtitles, forKey: Keys.showSubtitles) }
    }

    /// 字幕轨道语言代码（如 zh-CN）；nil 表示自动选择。
    var subtitleTrackLanguage: String? {
        didSet {
            if let subtitleTrackLanguage, !subtitleTrackLanguage.isEmpty {
                defaults.set(subtitleTrackLanguage, forKey: Keys.subtitleLanguage)
            } else {
                defaults.removeObject(forKey: Keys.subtitleLanguage)
            }
        }
    }

    var subtitleSize: SubtitleSize {
        didSet { defaults.set(subtitleSize.rawValue, forKey: Keys.subtitleSize) }
    }

    var autoPlay: Bool {
        didSet { defaults.set(autoPlay, forKey: Keys.autoPlay) }
    }

    var resumePlayback: Bool {
        didSet { defaults.set(resumePlayback, forKey: Keys.resumePlayback) }
    }

    var defaultQuality: Int {
        didSet { defaults.set(defaultQuality, forKey: Keys.defaultQuality) }
    }

    var defaultRate: Double {
        didSet { defaults.set(defaultRate, forKey: Keys.defaultRate) }
    }

    private let defaults: UserDefaults

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        showSubtitles = defaults.object(forKey: Keys.showSubtitles) == nil
            ? true
            : defaults.bool(forKey: Keys.showSubtitles)
        let language = defaults.string(forKey: Keys.subtitleLanguage)
        subtitleTrackLanguage = (language?.isEmpty ?? true) ? nil : language
        subtitleSize = defaults.string(forKey: Keys.subtitleSize)
            .flatMap(SubtitleSize.init(rawValue:)) ?? .standard
        autoPlay = defaults.object(forKey: Keys.autoPlay) == nil
            ? true
            : defaults.bool(forKey: Keys.autoPlay)
        resumePlayback = defaults.object(forKey: Keys.resumePlayback) == nil
            ? true
            : defaults.bool(forKey: Keys.resumePlayback)
        let quality = defaults.object(forKey: Keys.defaultQuality) as? Int
        defaultQuality = DefaultQualityOption(rawValue: quality ?? 80)?.rawValue ?? DefaultQualityOption.q1080.rawValue
        let rate = defaults.object(forKey: Keys.defaultRate) as? Double
        defaultRate = (rate.map { PlayerModel.availableRates.contains($0) } ?? false) ? (rate ?? 1.0) : 1.0
    }

    func reset() {
        showSubtitles = true
        subtitleTrackLanguage = nil
        subtitleSize = .standard
        autoPlay = true
        resumePlayback = true
        defaultQuality = DefaultQualityOption.q1080.rawValue
        defaultRate = 1.0
    }
}
