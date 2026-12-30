import SwiftUI

/// 设置页：控制底部导航栏显示哪些标签。
struct SettingsPage: View {
    @Environment(TabSettingsStore.self) private var tabSettings

    var body: some View {
        @Bindable var tabSettings = tabSettings
        List {
            Section {
                LabeledContent {
                    Text("固定显示")
                } label: {
                    Label("主页", systemImage: BottomTab.recommend.systemImage)
                }

                Toggle(isOn: $tabSettings.showPopular) {
                    Label("热门（独立标签页）", systemImage: BottomTab.popular.systemImage)
                }

                Toggle(isOn: $tabSettings.showDiscover) {
                    Label("发现（独立标签页）", systemImage: BottomTab.discover.systemImage)
                }

                Toggle(isOn: $tabSettings.showLive) {
                    Label("直播（独立标签页）", systemImage: BottomTab.live.systemImage)
                }

                Toggle(isOn: $tabSettings.showDynamic) {
                    Label("动态", systemImage: BottomTab.dynamic.systemImage)
                }
            } header: {
                Text("底部导航栏")
            } footer: {
                Text("主页顶部已内置「推荐 / 热门 / 发现 / 直播」切换，也可打开上面的开关在底部导航栏额外显示独立的标签页。「我的」入口在页面左上角头像。")
            }
        }
        .navigationTitle("设置")
        .navigationBarTitleDisplayMode(.inline)
    }
}
