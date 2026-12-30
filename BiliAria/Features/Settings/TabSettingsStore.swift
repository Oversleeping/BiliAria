import Foundation
import Observation

/// 底部导航栏可出现的标签（「我的」入口固定在每个页面的左上角头像）。
enum BottomTab: String, CaseIterable, Identifiable {
    case recommend, popular, discover, live, dynamic

    var id: String { rawValue }

    var title: String {
        switch self {
        case .recommend: return "主页"
        case .popular: return "热门"
        case .discover: return "发现"
        case .live: return "直播"
        case .dynamic: return "动态"
        }
    }

    var systemImage: String {
        switch self {
        case .recommend: return "house"
        case .popular: return "flame"
        case .discover: return "safari"
        case .live: return "dot.radiowaves.left.and.right"
        case .dynamic: return "list.bullet.rectangle"
        }
    }
}

/// 底部导航栏配置：「主页」固定显示；热门/发现默认并入主页顶部，可在此开关独立标签页；直播/动态可开关。
@MainActor
@Observable
final class TabSettingsStore {
    private enum Keys {
        static let popular = "tab.show.popular"
        static let discover = "tab.show.discover"
        static let live = "tab.show.live"
        static let dynamic = "tab.show.dynamic"
    }

    var showPopular: Bool {
        didSet { defaults.set(showPopular, forKey: Keys.popular) }
    }

    var showDiscover: Bool {
        didSet { defaults.set(showDiscover, forKey: Keys.discover) }
    }

    var showLive: Bool {
        didSet { defaults.set(showLive, forKey: Keys.live) }
    }

    var showDynamic: Bool {
        didSet { defaults.set(showDynamic, forKey: Keys.dynamic) }
    }

    private let defaults: UserDefaults

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        showPopular = defaults.bool(forKey: Keys.popular)
        showDiscover = defaults.bool(forKey: Keys.discover)
        showLive = defaults.bool(forKey: Keys.live)
        if defaults.object(forKey: Keys.dynamic) == nil {
            showDynamic = true
        } else {
            showDynamic = defaults.bool(forKey: Keys.dynamic)
        }
    }

    var enabledTabs: [BottomTab] {
        var tabs: [BottomTab] = [.recommend]
        if showPopular { tabs.append(.popular) }
        if showDiscover { tabs.append(.discover) }
        if showLive { tabs.append(.live) }
        if showDynamic { tabs.append(.dynamic) }
        return tabs
    }
}
