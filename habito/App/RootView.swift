import SwiftData
import SwiftUI

struct RootView: View {
    @Environment(\.horizontalSizeClass) private var horizontalSizeClass
    @Environment(AccountSyncCoordinator.self) private var accountSync
    @State private var selectedSection: AppSection? = .today
    @State private var columnVisibility: NavigationSplitViewVisibility = .all

    private var activeSection: AppSection {
        selectedSection ?? .today
    }

    var body: some View {
        @Bindable var accountSync = accountSync
        Group {
            if horizontalSizeClass == .regular {
                splitShell
            } else {
                tabShell
            }
        }
        .onOpenURL { url in
            Task {
                if let section = await accountSync.handleDeepLink(url) {
                    selectedSection = section
                }
            }
        }
        .sheet(item: $accountSync.activeAuthSheet) { sheet in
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
        .safeAreaInset(edge: .top) {
            if accountSync.showSignedOutBanner {
                SignedOutBanner(
                    onSignIn: { accountSync.activeAuthSheet = .signIn },
                    onDismiss: { accountSync.dismissSignedOutBanner() }
                )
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
        .safeAreaInset(edge: .top) {
            if accountSync.showSignedOutBanner {
                SignedOutBanner(
                    onSignIn: { accountSync.activeAuthSheet = .signIn },
                    onDismiss: { accountSync.dismissSignedOutBanner() }
                )
            }
        }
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
    let container = try! HabitoStore.makeContainer(
        appGroupID: AppEnvironment.defaultAppGroupID,
        inMemory: true
    ).container
    let environment = AppEnvironment()
    RootView()
        .modelContainer(container)
        .environment(\.appEnvironment, environment)
        .environment(AppearanceStore(defaults: .standard))
        .environment(AccountSyncCoordinator(environment: environment, modelContainer: container))
}
