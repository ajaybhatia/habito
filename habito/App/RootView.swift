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
                    .zIndex(2)
            } else {
                mainShell
                    .opacity(appLock.showAppSwitcherCover ? 0 : 1)
                    .allowsHitTesting(!appLock.showAppSwitcherCover)
                    .accessibilityHidden(appLock.showAppSwitcherCover)

                if appLock.showAppSwitcherCover {
                    AppSwitcherCoverView()
                        .zIndex(1)
                }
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
            ForEach(AppSection.availableCases) { section in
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
            List(AppSection.availableCases, selection: $selectedSection) { section in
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
        case .insights:
            InsightsView()
        case .settings:
            SettingsView()
        case .health, .journal:
            // Unshipped sections are filtered out by AppSection.availableCases.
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
