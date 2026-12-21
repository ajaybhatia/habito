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
    @State private var appLock: AppLockController
    @State private var reminders: RemindersCoordinator?

    init() {
        let env = AppEnvironment.fromBundle()
        self.environment = env
        let defaults = AppGroup.userDefaults(for: env.appGroupID)
        _appearanceStore = State(initialValue: AppearanceStore(defaults: defaults))
        _appLock = State(initialValue: AppLockController(settings: PrivacySettingsStore(defaults: defaults)))

        do {
            let store = try HabitoStore.makeContainer(appGroupID: env.appGroupID)
            let deviceID = DeviceIdentifier.loadOrCreate(defaults: defaults)
            #if DEBUG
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
            _reminders = State(
                initialValue: RemindersCoordinator(
                    modelContainer: store.container,
                    settingsStore: ReminderSettingsStore(defaults: defaults),
                    deviceID: deviceID
                )
            )
        } catch {
            self.modelContainer = nil
            self.storeError = (error as? StoreError) ?? .containerCreationFailed
            _accountSync = State(initialValue: nil)
            _reminders = State(initialValue: nil)
        }
    }

    var body: some Scene {
        WindowGroup {
            if let modelContainer, let accountSync, let reminders {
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
                .environment(appLock)
                .environment(reminders)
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
