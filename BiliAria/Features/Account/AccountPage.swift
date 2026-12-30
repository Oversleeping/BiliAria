import SwiftUI

struct AccountPage: View {
    private let client: BiliClient
    @State private var model: AccountModel
    @Environment(ThemeStore.self) private var theme

    init(client: BiliClient) {
        self.client = client
        _model = State(initialValue: AccountModel(client: client))
    }

    var body: some View {
        Group {
            if let user = model.user {
                profileList(user)
            } else if model.didCheckLogin {
                loginList
            } else {
                ProgressView("检查登录状态…")
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        }
        .navigationTitle("我的")
        .navigationBarTitleDisplayMode(.inline)
        .task { await model.load() }
        .onDisappear { model.stop() }
    }

    private func profileList(_ user: BiliUser) -> some View {
        List {
            Section {
                HStack(spacing: 14) {
                    AsyncImage(url: user.faceURL) { phase in
                        if case .success(let image) = phase {
                            image.resizable().scaledToFill()
                        } else {
                            Color.secondary.opacity(0.2)
                        }
                    }
                    .frame(width: 64, height: 64)
                    .clipShape(Circle())

                    VStack(alignment: .leading, spacing: 4) {
                        Text(user.name)
                            .font(.title3.weight(.semibold))
                        HStack(spacing: 6) {
                            Text("UID \(user.mid)")
                            if user.level > 0 { Text("· LV\(user.level)") }
                            if user.isVIP { Text("· 大会员") }
                        }
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                    }
                }
                .padding(.vertical, 4)
            }

            menuSection

            Section {
                Button("退出登录", role: .destructive) {
                    Task { await model.logout() }
                }
            }
        }
        .listStyle(.insetGrouped)
    }

    private var loginList: some View {
        List {
            Section {
                loginContent
                    .listRowInsets(EdgeInsets(top: 8, leading: 8, bottom: 8, trailing: 8))
            }

            menuSection
        }
        .listStyle(.insetGrouped)
    }

    private var menuSection: some View {
        Section {
            NavigationLink {
                HistoryPage(client: client)
            } label: {
                menuLabel("历史观看", systemImage: "clock.arrow.circlepath")
            }

            NavigationLink {
                CacheListPage(client: client)
            } label: {
                menuLabel("我的缓存", systemImage: "arrow.down.circle")
            }

            NavigationLink {
                FavoritesPage(client: client)
            } label: {
                menuLabel("我的收藏", systemImage: "star")
            }

            NavigationLink {
                ThemePage()
            } label: {
                menuLabel("皮肤", systemImage: "paintbrush")
            }

            NavigationLink {
                SettingsPage()
            } label: {
                menuLabel("设置", systemImage: "gearshape")
            }
        }
    }

    private func menuLabel(_ title: String, systemImage: String) -> some View {
        Label {
            Text(title)
        } icon: {
            Image(systemName: systemImage)
                .foregroundStyle(theme.accent)
        }
    }

    private var loginContent: some View {
        VStack(spacing: 16) {
            Text("扫码登录")
                .font(.title3.weight(.semibold))

            ZStack {
                RoundedRectangle(cornerRadius: 16, style: .continuous)
                    .fill(Color.white)
                    .frame(width: 220, height: 220)
                    .shadow(color: .black.opacity(0.08), radius: 12, y: 4)

                if let payload = model.qrPayload, let image = QRCodeRenderer.image(from: payload) {
                    Image(uiImage: image)
                        .interpolation(.none)
                        .resizable()
                        .scaledToFit()
                        .frame(width: 188, height: 188)
                        .opacity(isQRDimmed ? 0.25 : 1)
                }

                switch model.qrStatus {
                case .idle, .loading:
                    ProgressView()
                case .scanned:
                    VStack(spacing: 6) {
                        Image(systemName: "checkmark.circle.fill")
                            .font(.largeTitle)
                            .foregroundStyle(.green)
                        Text("已扫码，请在手机上确认")
                            .font(.footnote)
                            .foregroundStyle(.primary)
                    }
                    .padding(14)
                    .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                case .expired, .failed:
                    VStack(spacing: 8) {
                        Image(systemName: "qrcode.viewfinder")
                            .font(.largeTitle)
                            .foregroundStyle(.secondary)
                        Button("刷新二维码") {
                            Task { await model.startQRLogin() }
                        }
                        .buttonStyle(.borderedProminent)
                    }
                    .padding(14)
                    .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                case .waiting:
                    EmptyView()
                }
            }
            .frame(height: 220)

            statusText

            Text("使用哔哩哔哩客户端扫一扫\n登录后播放页将自动解锁更高清晰度")
                .font(.footnote)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
        }
        .padding(.vertical, 12)
        .frame(maxWidth: .infinity)
    }

    private var isQRDimmed: Bool {
        switch model.qrStatus {
        case .expired, .failed:
            return true
        default:
            return false
        }
    }

    @ViewBuilder
    private var statusText: some View {
        switch model.qrStatus {
        case .waiting:
            Text("请使用哔哩哔哩客户端扫码")
                .font(.subheadline)
                .foregroundStyle(.secondary)
        case .scanned:
            Text("已扫码，请在手机上确认登录")
                .font(.subheadline)
                .foregroundStyle(.secondary)
        case .expired:
            Text("二维码已失效，请刷新")
                .font(.subheadline)
                .foregroundStyle(.orange)
        case .failed(let message):
            Text(message)
                .font(.footnote)
                .foregroundStyle(.red)
                .multilineTextAlignment(.center)
        case .loading:
            Text("正在获取二维码…")
                .font(.subheadline)
                .foregroundStyle(.secondary)
        case .idle:
            EmptyView()
        }
    }
}
