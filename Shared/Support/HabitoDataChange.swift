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
    static let senderKey = "sender"

    static func post(_ source: Source, sender: AnyObject? = nil) {
        var userInfo: [AnyHashable: Any] = [sourceKey: source.rawValue]
        if let sender {
            userInfo[senderKey] = String(describing: ObjectIdentifier(sender))
        }
        NotificationCenter.default.post(
            name: .habitoDataDidChange,
            object: nil,
            userInfo: userInfo
        )
    }
}
