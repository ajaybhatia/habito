import SwiftData
import SwiftUI

struct RootView: View {
    @Environment(\.horizontalSizeClass) private var horizontalSizeClass
    @Environment(\.scenePhase) private var scenePhase
    @Environment(AccountSyncCoordinator.self) private var accountSync
    @Environment(AppLockController.self) private var appLock
    @Environment(RemindersCoordinator.self) private var reminders
    @State private var selectedSection: AppSection? = .today
    @State private var columnVisibility: NavigationSplitViewVisibility = .all

    private var activeSection: AppSection {
        selectedSection ?? .today
    }

    private var displayedSections: [AppSection] {
        AppSection.allCases.filter { $0.isAvailable || $0 == .health }
    }

    private var presentedAuthSheet: Binding<AuthSheetRoute?> {
        Binding(
            get: { (appLock.isLocked || appLock.showAppSwitcherCover) ? nil : accountSync.activeAuthSheet },
            set: { newValue in
                if !appLock.isLocked && !appLock.showAppSwitcherCover {
                    accountSync.activeAuthSheet = newValue
                }
            }
        )
    }

    var body: some View {
        ZStack {
            if appLock.isLocked {
                PrivacyLockCoverView()
            } else if appLock.showAppSwitcherCover {
                AppSwitcherCoverView()
            } else {
                mainShell
            }
        }
        .onOpenURL { url in
            Task {
                if let section = await accountSync.handleDeepLink(url) {
                    selectedSection = section
                }
            }
        }
        .task {
            await reminders.configure()
        }
        .onChange(of: scenePhase) { _, newPhase in
            appLock.handleScenePhase(newPhase)
            if newPhase == .active {
                appLock.refreshAvailability()
                Task {
                    await reminders.reconcile()
                }
            }
        }
    }

    private var mainShell: some View {
        Group {
            if horizontalSizeClass == .regular {
                splitShell
            } else {
                tabShell
            }
        }
        .safeAreaInset(edge: .top) {
            if accountSync.showSignedOutBanner {
                SignedOutBanner(
                    onSignIn: { accountSync.activeAuthSheet = .signIn },
                    onDismiss: { accountSync.dismissSignedOutBanner() }
                )
            }
        }
        .sheet(item: presentedAuthSheet) { sheet in
            switch sheet {
            case .signIn:
                AuthSheet()
            case .resetRequest:
                PasswordResetSheet(mode: .request)
            case .passwordReset:
                PasswordResetSheet(mode: .update)
            case .merge(let prompt):
                SignInMergeSheet(prompt: prompt)
            }
        }
    }

    private var tabShell: some View {
        TabView(selection: $selectedSection) {
            ForEach(displayedSections) { section in
                Tab(value: section) {
                    NavigationStack {
                        destinationView(for: section)
                    }
                } label: {
                    Label(section.title, systemImage: section.systemImage)
                }
                .accessibilityIdentifier(section.accessibilityIdentifier)
            }
        }
    }

    private var splitShell: some View {
        NavigationSplitView(columnVisibility: $columnVisibility) {
            List(displayedSections, selection: $selectedSection) { section in
                NavigationLink(value: section) {
                    Label(section.title, systemImage: section.systemImage)
                }
                .frame(minHeight: HabitoMetrics.minTapTarget, alignment: .leading)
                .accessibilityIdentifier(section.accessibilityIdentifier)
            }
            .navigationTitle("Habito")
            .accessibilityIdentifier("nav.sidebar")
        } detail: {
            NavigationStack {
                destinationView(for: activeSection)
            }
            .id(activeSection)
        }
        .navigationSplitViewStyle(.balanced)
    }

    @ViewBuilder
    private func destinationView(for section: AppSection) -> some View {
        switch section {
        case .today:
            TodayView()
        case .health:
            HealthView()
        case .insights:
            InsightsView()
        case .settings:
            SettingsView()
        case .journal:
            // Unshipped sections are filtered out by displayedSections.
            TodayView()
        }
    }
}

#Preview {
    if let store = try? HabitoStore.makeContainer(
        appGroupID: AppEnvironment.defaultAppGroupID,
        inMemory: true
    ) {
        let environment = AppEnvironment()
        RootView()
            .modelContainer(store.container)
            .environment(\.appEnvironment, environment)
            .environment(AppearanceStore(defaults: .standard))
            .environment(AccountSyncCoordinator(environment: environment, modelContainer: store.container))
            .environment(AppLockController(settings: PrivacySettingsStore(defaults: .standard)))
            .environment(
                RemindersCoordinator(
                    modelContainer: store.container,
                    settingsStore: ReminderSettingsStore(defaults: .standard),
                    deviceID: "preview",
                    notificationCenter: InMemoryNotificationCenter()
                )
            )
    }
}
