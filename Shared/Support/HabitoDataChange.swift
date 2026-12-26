import Foundation

extension Notification.Name {
    nonisolated static let habitoDataDidChange = Notification.Name("habito.dataDidChange")
}

nonisolated enum HabitoDataChange {
    enum Source: String, Sendable {
        case checkIn
        case syncPull
        case importArchive
        case deleteAccount
        case merge
        case discardLocal
    }

    static let sourceKey = "source"

    static func post(_ source: Source) {
        NotificationCenter.default.post(
            name: .habitoDataDidChange,
            object: nil,
            userInfo: [sourceKey: source.rawValue]
        )
    }
}
