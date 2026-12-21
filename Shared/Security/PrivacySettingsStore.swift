import Foundation

nonisolated struct PrivacySettingsStore: @unchecked Sendable {
    static let appLockEnabledKey = "privacy.appLockEnabled"
    static let contentPrivacyEnabledKey = "privacy.contentPrivacyEnabled"

    private let defaults: UserDefaults

    init(defaults: UserDefaults) {
        self.defaults = defaults
    }

    init(appGroupID: String) {
        self.defaults = AppGroup.userDefaults(for: appGroupID)
    }

    var isAppLockEnabled: Bool {
        get { defaults.bool(forKey: Self.appLockEnabledKey) }
        nonmutating set { defaults.set(newValue, forKey: Self.appLockEnabledKey) }
    }

    var isContentPrivacyEnabled: Bool {
        get { defaults.bool(forKey: Self.contentPrivacyEnabledKey) }
        nonmutating set { defaults.set(newValue, forKey: Self.contentPrivacyEnabledKey) }
    }
}

nonisolated enum ContentPrivacyRedactor {
    static let genericHabitLabel = "Habit"
    static let genericNotificationTitle = "Habito"
    static let genericNotificationBody = "You have a reminder waiting."

    static func habitTitle(_ title: String, isRedacted: Bool) -> String {
        isRedacted ? genericHabitLabel : title
    }

    static func notificationTitle(_ title: String, isRedacted: Bool) -> String {
        isRedacted ? genericNotificationTitle : title
    }

    static func notificationBody(_ body: String, isRedacted: Bool) -> String {
        isRedacted ? genericNotificationBody : body
    }

    static func remainingCountText(remaining: Int, isRedacted _: Bool) -> String {
        remaining <= 0 ? "All done" : "\(remaining) remaining"
    }

    static func summaryText(completed: Int, total: Int, isRedacted _: Bool) -> String {
        "\(completed) of \(total) done"
    }
}
