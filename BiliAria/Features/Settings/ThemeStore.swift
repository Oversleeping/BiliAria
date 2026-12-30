import Observation
import SwiftUI

/// 皮肤主题色。
enum AccentSkin: String, CaseIterable, Identifiable {
    case pink, blue, purple, green, orange

    var id: String { rawValue }

    var title: String {
        switch self {
        case .pink: return "樱花粉"
        case .blue: return "晴空蓝"
        case .purple: return "暮光紫"
        case .green: return "抹茶绿"
        case .orange: return "落日橙"
        }
    }

    var color: Color {
        switch self {
        case .pink: return Color(red: 0.984, green: 0.447, blue: 0.600)
        case .blue: return Color(red: 0.114, green: 0.612, blue: 0.941)
        case .purple: return Color(red: 0.545, green: 0.361, blue: 0.965)
        case .green: return Color(red: 0.204, green: 0.678, blue: 0.420)
        case .orange: return Color(red: 0.980, green: 0.549, blue: 0.200)
        }
    }
}

/// 外观明暗模式。
enum AppearanceMode: String, CaseIterable, Identifiable {
    case system, light, dark

    var id: String { rawValue }

    var title: String {
        switch self {
        case .system: return "跟随系统"
        case .light: return "浅色"
        case .dark: return "深色"
        }
    }

    var symbol: String {
        switch self {
        case .system: return "circle.lefthalf.filled"
        case .light: return "sun.max"
        case .dark: return "moon"
        }
    }

    var colorScheme: ColorScheme? {
        switch self {
        case .system: return nil
        case .light: return .light
        case .dark: return .dark
        }
    }
}

/// 皮肤设置：主题色 + 明暗外观，持久化到 UserDefaults。
@MainActor
@Observable
final class ThemeStore {
    private enum Keys {
        static let skin = "theme.skin"
        static let appearance = "theme.appearance"
    }

    var skin: AccentSkin {
        didSet { defaults.set(skin.rawValue, forKey: Keys.skin) }
    }

    var appearance: AppearanceMode {
        didSet { defaults.set(appearance.rawValue, forKey: Keys.appearance) }
    }

    var accent: Color { skin.color }

    private let defaults: UserDefaults

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        skin = AccentSkin(rawValue: defaults.string(forKey: Keys.skin) ?? "") ?? .pink
        appearance = AppearanceMode(rawValue: defaults.string(forKey: Keys.appearance) ?? "") ?? .system
    }
}
