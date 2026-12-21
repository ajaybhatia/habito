import Foundation

nonisolated final class SyncCursorStore: @unchecked Sendable {
    static let lastPulledSeqKey = "sync.lastPulledSeq"
    static let lastAccountIDKey = "sync.lastAccountID"
    static let lastSyncedAtKey = "sync.lastSyncedAt"

    private let defaults: UserDefaults

    init(defaults: UserDefaults) {
        self.defaults = defaults
    }

    convenience init(appGroupID: String = AppEnvironment.defaultAppGroupID) {
        self.init(defaults: UserDefaults(suiteName: appGroupID) ?? .standard)
    }

    var lastPulledSeq: Int64 {
        get {
            guard defaults.object(forKey: Self.lastPulledSeqKey) != nil else {
                return 0
            }
            return Int64(defaults.integer(forKey: Self.lastPulledSeqKey))
        }
        set {
            defaults.set(NSNumber(value: newValue), forKey: Self.lastPulledSeqKey)
        }
    }

    var lastAccountID: String? {
        get { defaults.string(forKey: Self.lastAccountIDKey) }
        set {
            if let newValue {
                defaults.set(newValue, forKey: Self.lastAccountIDKey)
            } else {
                defaults.removeObject(forKey: Self.lastAccountIDKey)
            }
        }
    }

    var lastSyncedAt: Date? {
        get { defaults.object(forKey: Self.lastSyncedAtKey) as? Date }
        set {
            if let newValue {
                defaults.set(newValue, forKey: Self.lastSyncedAtKey)
            } else {
                defaults.removeObject(forKey: Self.lastSyncedAtKey)
            }
        }
    }

    func reset() {
        defaults.removeObject(forKey: Self.lastPulledSeqKey)
        defaults.removeObject(forKey: Self.lastAccountIDKey)
        defaults.removeObject(forKey: Self.lastSyncedAtKey)
    }
}
