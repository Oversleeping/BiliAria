import SwiftUI

@main
struct BiliAriaApp: App {
    @UIApplicationDelegateAdaptor(AppOrientationDelegate.self) private var orientationDelegate
    @State private var container = AppContainer()
    @State private var theme: ThemeStore
    @State private var tabSettings: TabSettingsStore
    @State private var playerSettings: PlayerSettingsStore

    init() {
        let theme = ThemeStore()
        let tabs = TabSettingsStore()
        let env = ProcessInfo.processInfo.environment
        if let raw = env["BILIARIA_LAUNCH_SKIN"], let skin = AccentSkin(rawValue: raw) {
            theme.skin = skin
        }
        if let raw = env["BILIARIA_LAUNCH_APPEARANCE"], let mode = AppearanceMode(rawValue: raw) {
            theme.appearance = mode
        }
        if let raw = env["BILIARIA_LAUNCH_SHOW_POPULAR_TAB"] {
            tabs.showPopular = raw == "1"
        }
        if let raw = env["BILIARIA_LAUNCH_SHOW_DISCOVER_TAB"] {
            tabs.showDiscover = raw == "1"
        }
        if let raw = env["BILIARIA_LAUNCH_SHOW_LIVE_TAB"] {
            tabs.showLive = raw == "1"
        }
        if let raw = env["BILIARIA_LAUNCH_SHOW_DYNAMIC_TAB"] {
            tabs.showDynamic = raw == "1"
        }
        _theme = State(initialValue: theme)
        _tabSettings = State(initialValue: tabs)
        _playerSettings = State(initialValue: PlayerSettingsStore())
    }

    var body: some Scene {
        WindowGroup {
            RootThemeContainer {
                rootContent
            }
            .environment(theme)
            .environment(tabSettings)
            .environment(playerSettings)
        }
    }

    @ViewBuilder
    private var rootContent: some View {
        let env = ProcessInfo.processInfo.environment
        if let bvid = env["BILIARIA_LAUNCH_BVID"], !bvid.isEmpty {
            // 调试入口：以指定 bvid 直接启动播放页（方便模拟器/真机自动化验证）
            NavigationStack {
                PlayerPage(client: container.client, bvid: bvid)
            }
        } else if let keyword = env["BILIARIA_LAUNCH_SEARCH"], !keyword.isEmpty {
            // 调试入口：直接搜索指定关键词
            NavigationStack {
                SearchPage(client: container.client, initialQuery: keyword)
            }
        } else if let query = env["BILIARIA_LAUNCH_SEARCH_QUERY"], !query.isEmpty {
            // 调试入口：预填搜索词以展示搜索建议
            NavigationStack {
                SearchPage(client: container.client, prefillQuery: query)
            }
        } else if env["BILIARIA_LAUNCH_SEARCH_LANDING"] == "1" {
            // 调试入口：直接打开搜索首页（热搜/历史）
            NavigationStack {
                SearchPage(client: container.client)
            }
        } else if env["BILIARIA_LAUNCH_POPULAR"] == "1" {
            // 调试入口：直接启动热门页
            PopularPage(client: container.client)
        } else if env["BILIARIA_LAUNCH_DISCOVER"] == "1" {
            // 调试入口：直接启动发现页
            DiscoverPage(client: container.client)
        } else if env["BILIARIA_LAUNCH_DYNAMIC"] == "1" {
            // 调试入口：直接启动动态页
            DynamicPage(client: container.client)
        } else if env["BILIARIA_LAUNCH_LIVE"] == "1" {
            // 调试入口：直接启动直播页
            LivePage(client: container.client)
        } else if let roomText = env["BILIARIA_LAUNCH_LIVE_ROOM"], let roomID = Int64(roomText), roomID > 0 {
            // 调试入口：直接进入指定直播间
            NavigationStack {
                LiveRoomPage(client: container.client, room: LiveRoom(roomID: roomID, title: ""))
            }
        } else if let midText = env["BILIARIA_LAUNCH_USER_MID"], let mid = Int64(midText), mid > 0 {
            // 调试入口：直接进入指定用户的个人主页
            NavigationStack {
                UserSpacePage(client: container.client, mid: mid)
            }
        } else if env["BILIARIA_LAUNCH_HISTORY"] == "1" {
            // 调试入口：直接启动观看历史页
            NavigationStack {
                HistoryPage(client: container.client)
            }
        } else if env["BILIARIA_LAUNCH_CACHE_LIST"] == "1" {
            // 调试入口：直接启动我的缓存页
            NavigationStack {
                CacheListPage(client: container.client)
            }
        } else if env["BILIARIA_LAUNCH_FAVORITES"] == "1" {
            // 调试入口：直接启动收藏页
            NavigationStack {
                FavoritesPage(client: container.client)
            }
        } else if env["BILIARIA_LAUNCH_SETTINGS"] == "1" {
            // 调试入口：直接启动设置页
            NavigationStack {
                SettingsPage()
            }
        } else if env["BILIARIA_LAUNCH_THEME"] == "1" {
            // 调试入口：直接启动皮肤页
            NavigationStack {
                ThemePage()
            }
        } else if env["BILIARIA_LAUNCH_ACCOUNT"] == "1" {
            // 调试入口：直接启动我的页
            NavigationStack {
                AccountPage(client: container.client)
            }
        } else {
            RootTabView(client: container.client)
        }
    }
}

/// 读取皮肤设置，应用到整棵视图树（主题色 + 明暗外观）。
private struct RootThemeContainer<Content: View>: View {
    @Environment(ThemeStore.self) private var theme
    @ViewBuilder let content: () -> Content

    var body: some View {
        content()
            .tint(theme.accent)
            .preferredColorScheme(theme.appearance.colorScheme)
    }
}
