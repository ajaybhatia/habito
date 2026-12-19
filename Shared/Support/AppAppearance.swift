import Foundation

nonisolated enum AppAppearance: String, CaseIterable, Identifiable, Codable, Sendable {
    static let storageKey = "appearance"

    case system
    case light
    case dark

    var id: String { rawValue }

    var title: String {
        switch self {
        case .system: "System"
        case .light: "Light"
        case .dark: "Dark"
        }
    }

    static func load(from defaults: UserDefaults) -> AppAppearance {
        guard let raw = defaults.string(forKey: storageKey),
              let value = AppAppearance(rawValue: raw)
        else {
            return .system
        }
        return value
    }

    func save(to defaults: UserDefaults) {
        defaults.set(rawValue, forKey: Self.storageKey)
    }
}
