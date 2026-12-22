import Foundation

enum AppSection: String, CaseIterable, Identifiable, Hashable, Sendable {
    case today
    case health
    case journal
    case insights
    case settings

    var id: String { rawValue }

    /// Sections appear as their increments ship (Health in Inc 4, Journal in Inc 6).
    var isAvailable: Bool {
        switch self {
        case .today, .health, .insights, .settings:
            true
        case .journal:
            false
        }
    }

    static var availableCases: [AppSection] {
        allCases.filter(\.isAvailable)
    }

    var title: String {
        switch self {
        case .today: "Today"
        case .health: "Health"
        case .journal: "Journal"
        case .insights: "Insights"
        case .settings: "Settings"
        }
    }

    var systemImage: String {
        switch self {
        case .today: "checkmark.circle"
        case .health: "heart"
        case .journal: "book"
        case .insights: "chart.bar"
        case .settings: "gearshape"
        }
    }

    var accessibilityIdentifier: String {
        "nav.\(rawValue)"
    }
}
