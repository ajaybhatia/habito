import SwiftUI

extension EnvironmentValues {
    @Entry var appEnvironment = AppEnvironment()
}

@main
struct HabitoApp: App {
    private let environment: AppEnvironment
    @State private var appearanceStore: AppearanceStore

    init() {
        let env = AppEnvironment.fromBundle()
        self.environment = env
        let defaults = AppGroup.userDefaults(for: env.appGroupID)
        _appearanceStore = State(initialValue: AppearanceStore(defaults: defaults))
    }

    var body: some Scene {
        WindowGroup {
            RootView()
                .environment(\.appEnvironment, environment)
                .environment(appearanceStore)
                .preferredColorScheme(appearanceStore.appearance.colorScheme)
        }
    }
}
