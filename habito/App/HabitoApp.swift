import SwiftData
import SwiftUI

extension EnvironmentValues {
    @Entry var appEnvironment = AppEnvironment()
}

@main
struct HabitoApp: App {
    private let environment: AppEnvironment
    private let modelContainer: ModelContainer?
    private let storeError: StoreError?
    @State private var appearanceStore: AppearanceStore
    @State private var accountSync: AccountSyncCoordinator?

    init() {
        let env = AppEnvironment.fromBundle()
        self.environment = env
        let defaults = AppGroup.userDefaults(for: env.appGroupID)
        _appearanceStore = State(initialValue: AppearanceStore(defaults: defaults))

        do {
            let store = try HabitoStore.makeContainer(appGroupID: env.appGroupID)
            #if DEBUG
            let deviceID = DeviceIdentifier.loadOrCreate(defaults: defaults)
            try? HabitoPerfSeeder.seedIfRequested(in: store.container.mainContext, deviceID: deviceID)
            #endif
            self.modelContainer = store.container
            self.storeError = nil
            _accountSync = State(
                initialValue: AccountSyncCoordinator(
                    environment: env,
                    modelContainer: store.container
                )
            )
        } catch {
            self.modelContainer = nil
            self.storeError = (error as? StoreError) ?? .containerCreationFailed
            _accountSync = State(initialValue: nil)
        }
    }

    var body: some Scene {
        WindowGroup {
            if let modelContainer, let accountSync {
                Group {
                    #if DEBUG
                    if ProcessInfo.processInfo.arguments.contains("-habitoDebugHabitsView") {
                        NavigationStack {
                            HabitsView()
                        }
                    } else {
                        RootView()
                    }
                    #else
                    RootView()
                    #endif
                }
                .modelContainer(modelContainer)
                .environment(\.appEnvironment, environment)
                .environment(appearanceStore)
                .environment(accountSync)
                .preferredColorScheme(appearanceStore.appearance.colorScheme)
            } else {
                ContentUnavailableView(
                    "Storage Unavailable",
                    systemImage: "externaldrive.badge.exclamationmark",
                    description: Text(storeError?.localizedDescription ?? StoreError.containerCreationFailed.localizedDescription)
                )
                .preferredColorScheme(appearanceStore.appearance.colorScheme)
            }
        }
    }
}
