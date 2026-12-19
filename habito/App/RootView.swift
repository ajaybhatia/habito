import SwiftUI

struct RootView: View {
    @Environment(\.horizontalSizeClass) private var horizontalSizeClass
    @State private var selectedSection: AppSection? = .today
    @State private var columnVisibility: NavigationSplitViewVisibility = .all

    private var activeSection: AppSection {
        selectedSection ?? .today
    }

    var body: some View {
        if horizontalSizeClass == .regular {
            splitShell
        } else {
            tabShell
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
    RootView()
        .environment(AppearanceStore(defaults: .standard))
}
