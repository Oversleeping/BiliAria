import Observation

@MainActor
@Observable
final class AppContainer {
    let client = BiliClient()
}
