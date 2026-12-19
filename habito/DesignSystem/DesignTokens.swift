import SwiftUI

enum HabitoSpacing {
    static let xs: CGFloat = 4
    static let sm: CGFloat = 8
    static let md: CGFloat = 12
    static let lg: CGFloat = 16
    static let xl: CGFloat = 24
    static let xxl: CGFloat = 32
    static let xxxl: CGFloat = 48
}

enum HabitoRadius {
    static let sm: CGFloat = 8
    static let md: CGFloat = 12
    static let lg: CGFloat = 16
}

enum HabitoMetrics {
    static let minTapTarget: CGFloat = 44
}

extension HabitColor {
    var color: Color {
        switch self {
        case .teal: Color(.habitTeal)
        case .coral: Color(.habitCoral)
        case .amber: Color(.habitAmber)
        case .forest: Color(.habitForest)
        case .indigo: Color(.habitIndigo)
        case .plum: Color(.habitPlum)
        case .slate: Color(.habitSlate)
        case .rose: Color(.habitRose)
        }
    }
}

extension AppAppearance {
    var colorScheme: ColorScheme? {
        switch self {
        case .system: nil
        case .light: .light
        case .dark: .dark
        }
    }
}
