import SwiftUI

/// 皮肤页：主题色与明暗外观。
struct ThemePage: View {
    @Environment(ThemeStore.self) private var theme

    var body: some View {
        List {
            Section {
                skinPreview
                    .listRowInsets(EdgeInsets(top: 12, leading: 16, bottom: 12, trailing: 16))
            }

            Section("主题色") {
                ForEach(AccentSkin.allCases) { skin in
                    Button {
                        theme.skin = skin
                    } label: {
                        HStack(spacing: 12) {
                            Circle()
                                .fill(skin.color)
                                .frame(width: 26, height: 26)
                            Text(skin.title)
                                .foregroundStyle(.primary)
                            Spacer()
                            if theme.skin == skin {
                                Image(systemName: "checkmark")
                                    .font(.subheadline.weight(.semibold))
                                    .foregroundStyle(theme.accent)
                            }
                        }
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                }
            }

            Section("外观") {
                ForEach(AppearanceMode.allCases) { mode in
                    Button {
                        theme.appearance = mode
                    } label: {
                        HStack(spacing: 12) {
                            Image(systemName: mode.symbol)
                                .foregroundStyle(theme.accent)
                                .frame(width: 26)
                            Text(mode.title)
                                .foregroundStyle(.primary)
                            Spacer()
                            if theme.appearance == mode {
                                Image(systemName: "checkmark")
                                    .font(.subheadline.weight(.semibold))
                                    .foregroundStyle(theme.accent)
                            }
                        }
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                }
            }
        }
        .navigationTitle("皮肤")
        .navigationBarTitleDisplayMode(.inline)
    }

    /// 迷你底栏预览，实时反映当前主题色。
    private var skinPreview: some View {
        HStack(spacing: 0) {
            ForEach([BottomTab.recommend, .popular, .discover, .live, .dynamic]) { tab in
                VStack(spacing: 4) {
                    Image(systemName: tab.systemImage)
                        .font(.body)
                    Text(tab.title)
                        .font(.caption2)
                }
                .foregroundStyle(tab == .recommend ? theme.accent : Color.secondary)
                .frame(maxWidth: .infinity)
            }
        }
        .padding(.vertical, 10)
        .padding(.horizontal, 8)
        .background(Color.secondary.opacity(0.1), in: RoundedRectangle(cornerRadius: 16, style: .continuous))
    }
}
