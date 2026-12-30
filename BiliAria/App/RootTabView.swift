import SwiftUI

struct RootTabView: View {
    let client: BiliClient
    @Environment(TabSettingsStore.self) private var tabSettings
    @State private var selection: BottomTab = .recommend

    var body: some View {
        TabView(selection: $selection) {
            HomeView(client: client)
                .tabItem { Label(BottomTab.recommend.title, systemImage: BottomTab.recommend.systemImage) }
                .tag(BottomTab.recommend)

            if tabSettings.showPopular {
                PopularPage(client: client)
                    .tabItem { Label(BottomTab.popular.title, systemImage: BottomTab.popular.systemImage) }
                    .tag(BottomTab.popular)
            }

            if tabSettings.showDiscover {
                DiscoverPage(client: client)
                    .tabItem { Label(BottomTab.discover.title, systemImage: BottomTab.discover.systemImage) }
                    .tag(BottomTab.discover)
            }

            if tabSettings.showLive {
                LivePage(client: client)
                    .tabItem { Label(BottomTab.live.title, systemImage: BottomTab.live.systemImage) }
                    .tag(BottomTab.live)
            }

            if tabSettings.showDynamic {
                DynamicPage(client: client)
                    .tabItem { Label(BottomTab.dynamic.title, systemImage: BottomTab.dynamic.systemImage) }
                    .tag(BottomTab.dynamic)
            }
        }
        .tabBarMinimizeBehavior(.onScrollDown)
        .onChange(of: tabSettings.enabledTabs) { _, tabs in
            if !tabs.contains(selection), let first = tabs.first {
                selection = first
            }
        }
    }
}
