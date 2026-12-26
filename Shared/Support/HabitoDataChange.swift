import Foundation

extension Notification.Name {
    nonisolated static let habitoDataDidChange = Notification.Name("habito.dataDidChange")
}

nonisolated enum HabitoDataChange {
    static func post() {
        NotificationCenter.default.post(name: .habitoDataDidChange, object: nil)
    }
}
