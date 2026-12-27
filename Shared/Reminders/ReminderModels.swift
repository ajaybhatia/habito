import Foundation
import UserNotifications

nonisolated struct ReminderTime: Codable, Hashable, Comparable, Sendable {
    let hour: Int
    let minute: Int

    init(hour: Int, minute: Int) {
        self.hour = min(max(hour, 0), 23)
        self.minute = min(max(minute, 0), 59)
    }

    static func < (lhs: ReminderTime, rhs: ReminderTime) -> Bool {
        if lhs.hour != rhs.hour { return lhs.hour < rhs.hour }
        return lhs.minute < rhs.minute
    }

    func date(on dayKey: DayKey, calendar: Calendar = DayKey.isoCalendar()) -> Date {
        let base = dayKey.date(calendar: calendar)
        var components = calendar.dateComponents([.year, .month, .day], from: base)
        components.hour = hour
        components.minute = minute
        components.second = 0
        return calendar.date(from: components) ?? base
    }
}

nonisolated struct DigestSettings: Codable, Equatable, Sendable {
    static let defaultMorningTime = ReminderTime(hour: 8, minute: 0)
    static let defaultEveningTime = ReminderTime(hour: 20, minute: 0)

    var morningEnabled: Bool
    var morningTime: ReminderTime
    var eveningEnabled: Bool
    var eveningTime: ReminderTime

    init(
        morningEnabled: Bool = false,
        morningTime: ReminderTime = DigestSettings.defaultMorningTime,
        eveningEnabled: Bool = false,
        eveningTime: ReminderTime = DigestSettings.defaultEveningTime
    ) {
        self.morningEnabled = morningEnabled
        self.morningTime = morningTime
        self.eveningEnabled = eveningEnabled
        self.eveningTime = eveningTime
    }

    var isAnyEnabled: Bool {
        morningEnabled || eveningEnabled
    }
}

nonisolated final class ReminderSettingsStore: @unchecked Sendable {
    static let digestKey = "reminders.digestSettings"
    static let habitTimesKey = "reminders.habitTimes"
    static let contentPrivacyKey = "privacy.contentPrivacyEnabled"

    private let defaults: UserDefaults
    private let lock = NSLock()

    init(defaults: UserDefaults) {
        self.defaults = defaults
    }

    convenience init(appGroupID: String) {
        self.init(defaults: AppGroup.userDefaults(for: appGroupID))
    }

    var digestSettings: DigestSettings {
        get {
            lock.withLock {
                guard let data = defaults.data(forKey: Self.digestKey),
                      let decoded = try? JSONDecoder().decode(DigestSettings.self, from: data)
                else {
                    return DigestSettings()
                }
                return decoded
            }
        }
        set {
            lock.withLock {
                guard let data = try? JSONEncoder().encode(newValue) else { return }
                defaults.set(data, forKey: Self.digestKey)
            }
        }
    }

    var isContentPrivacyEnabled: Bool {
        get { lock.withLock { defaults.bool(forKey: Self.contentPrivacyKey) } }
        set { lock.withLock { defaults.set(newValue, forKey: Self.contentPrivacyKey) } }
    }

    func reminderTimes(for habitID: UUID) -> [ReminderTime] {
        allHabitReminderTimes()[habitID] ?? []
    }

    func setReminderTimes(_ times: [ReminderTime], for habitID: UUID) {
        lock.withLock {
            var map = loadRawHabitTimes()
            let normalized = Array(Set(times)).sorted()
            if normalized.isEmpty {
                map.removeValue(forKey: habitID.uuidString)
            } else {
                map[habitID.uuidString] = normalized
            }
            saveRawHabitTimes(map)
        }
    }

    func removeReminderTimes(for habitID: UUID) {
        lock.withLock {
            var map = loadRawHabitTimes()
            map.removeValue(forKey: habitID.uuidString)
            saveRawHabitTimes(map)
        }
    }

    func allHabitReminderTimes() -> [UUID: [ReminderTime]] {
        let raw = lock.withLock { loadRawHabitTimes() }
        var result: [UUID: [ReminderTime]] = [:]
        result.reserveCapacity(raw.count)
        for (key, times) in raw {
            guard let id = UUID(uuidString: key), !times.isEmpty else { continue }
            result[id] = Array(Set(times)).sorted()
        }
        return result
    }

    private func loadRawHabitTimes() -> [String: [ReminderTime]] {
        guard let data = defaults.data(forKey: Self.habitTimesKey),
              let decoded = try? JSONDecoder().decode([String: [ReminderTime]].self, from: data)
        else {
            return [:]
        }
        return decoded
    }

    private func saveRawHabitTimes(_ map: [String: [ReminderTime]]) {
        guard let data = try? JSONEncoder().encode(map) else { return }
        defaults.set(data, forKey: Self.habitTimesKey)
    }
}

nonisolated enum ReminderIdentifiers {
    static let habitCategoryID = "HABITO_HABIT_ACTIONABLE"
    static let quitCategoryID = "HABITO_QUIT_ACTIONABLE"
    static let digestCategoryID = "HABITO_DIGEST"
    static let medicationCategoryID = "MED_DOSE"

    static let markDoneActionID = "HABITO_ACTION_MARK_DONE"
    static let markCleanActionID = "HABITO_ACTION_MARK_CLEAN"
    static let snoozeOneHourActionID = "HABITO_ACTION_SNOOZE_1H"
    static let medTakenActionID = "HABITO_MED_TAKEN"
    static let medSkippedActionID = "HABITO_MED_SKIPPED"

    static let userInfoHabitID = "habitID"
    static let userInfoDayKey = "dayKey"
    static let userInfoKind = "kind"
    static let userInfoIsSnooze = "isSnooze"
    static let userInfoMedicationID = "medicationID"
    static let userInfoTimeMinutes = "timeMinutes"

    static func habitID(habitID: UUID, dayKey: DayKey, index: Int) -> String {
        "habit-\(habitID.uuidString)-\(dayKey.rawValue)-\(index)"
    }

    static func digestMorningID(dayKey: DayKey) -> String {
        "digest-morning-\(dayKey.rawValue)"
    }

    static func digestEveningID(dayKey: DayKey) -> String {
        "digest-evening-\(dayKey.rawValue)"
    }

    static func snoozeID(habitID: UUID, dayKey: DayKey, timestamp: Date) -> String {
        "snooze-\(habitID.uuidString)-\(dayKey.rawValue)-\(Int(timestamp.timeIntervalSince1970))"
    }

    static func snoozePrefix(habitID: UUID, dayKey: DayKey? = nil) -> String {
        if let dayKey {
            return "snooze-\(habitID.uuidString)-\(dayKey.rawValue)-"
        }
        return "snooze-\(habitID.uuidString)-"
    }

    static func medicationID(medicationID: UUID, dayKey: DayKey, timeMinutes: Int) -> String {
        "med-\(medicationID.uuidString)-\(dayKey.rawValue)-\(timeMinutes)"
    }

    static func medicationSnoozeID(
        medicationID: UUID,
        dayKey: DayKey,
        timeMinutes: Int,
        timestamp: Date
    ) -> String {
        "med-snooze-\(medicationID.uuidString)-\(dayKey.rawValue)-\(timeMinutes)-\(Int(timestamp.timeIntervalSince1970))"
    }

    static func medicationSnoozePrefix(
        medicationID: UUID,
        dayKey: DayKey? = nil,
        timeMinutes: Int? = nil
    ) -> String {
        if let dayKey, let timeMinutes {
            return "med-snooze-\(medicationID.uuidString)-\(dayKey.rawValue)-\(timeMinutes)-"
        }
        if let dayKey {
            return "med-snooze-\(medicationID.uuidString)-\(dayKey.rawValue)-"
        }
        return "med-snooze-\(medicationID.uuidString)-"
    }

    static func categoryID(for kind: HabitKind) -> String {
        kind == .quit ? quitCategoryID : habitCategoryID
    }
}

nonisolated struct ScheduledReminder: Sendable, Equatable, Identifiable {
    let id: String
    let title: String
    let body: String
    let fireDate: Date
    let categoryIdentifier: String
    let userInfo: [String: String]
    let isSnooze: Bool

    init(
        id: String,
        title: String,
        body: String,
        fireDate: Date,
        categoryIdentifier: String,
        userInfo: [String: String] = [:],
        isSnooze: Bool = false
    ) {
        self.id = id
        self.title = title
        self.body = body
        self.fireDate = fireDate
        self.categoryIdentifier = categoryIdentifier
        self.userInfo = userInfo
        self.isSnooze = isSnooze
    }
}

nonisolated enum NotificationAuthorizationStatus: Sendable, Equatable {
    case notDetermined
    case denied
    case authorized
    case provisional
    case ephemeral

    var canDeliver: Bool {
        switch self {
        case .authorized, .provisional, .ephemeral:
            true
        case .notDetermined, .denied:
            false
        }
    }
}

protocol NotificationCenterProtocol: Sendable {
    func authorizationStatus() async -> NotificationAuthorizationStatus
    func requestAuthorization() async throws -> Bool
    func registerCategories() async
    func pendingReminders() async -> [ScheduledReminder]
    func add(_ reminder: ScheduledReminder) async throws
    func removePending(withIdentifiers identifiers: [String]) async
    func removeAllPending() async
}

struct SystemNotificationCenter: NotificationCenterProtocol {
    init() {}

    func authorizationStatus() async -> NotificationAuthorizationStatus {
        let settings = await UNUserNotificationCenter.current().notificationSettings()
        switch settings.authorizationStatus {
        case .notDetermined:
            return .notDetermined
        case .denied:
            return .denied
        case .authorized:
            return .authorized
        case .provisional:
            return .provisional
        case .ephemeral:
            return .ephemeral
        @unknown default:
            return .denied
        }
    }

    func requestAuthorization() async throws -> Bool {
        try await UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound, .badge])
    }

    func registerCategories() async {
        let markDone = UNNotificationAction(
            identifier: ReminderIdentifiers.markDoneActionID,
            title: "Mark done",
            options: []
        )
        let markClean = UNNotificationAction(
            identifier: ReminderIdentifiers.markCleanActionID,
            title: "Mark clean",
            options: []
        )
        let snooze = UNNotificationAction(
            identifier: ReminderIdentifiers.snoozeOneHourActionID,
            title: "Snooze 1 hour",
            options: []
        )
        let habitCategory = UNNotificationCategory(
            identifier: ReminderIdentifiers.habitCategoryID,
            actions: [markDone, snooze],
            intentIdentifiers: [],
            options: []
        )
        let quitCategory = UNNotificationCategory(
            identifier: ReminderIdentifiers.quitCategoryID,
            actions: [markClean, snooze],
            intentIdentifiers: [],
            options: []
        )
        let medTaken = UNNotificationAction(
            identifier: ReminderIdentifiers.medTakenActionID,
            title: "Taken",
            options: []
        )
        let medSkipped = UNNotificationAction(
            identifier: ReminderIdentifiers.medSkippedActionID,
            title: "Skipped",
            options: []
        )
        let digestCategory = UNNotificationCategory(
            identifier: ReminderIdentifiers.digestCategoryID,
            actions: [],
            intentIdentifiers: [],
            options: []
        )
        let medCategory = UNNotificationCategory(
            identifier: ReminderIdentifiers.medicationCategoryID,
            actions: [medTaken, medSkipped, snooze],
            intentIdentifiers: [],
            options: []
        )
        UNUserNotificationCenter.current().setNotificationCategories([
            habitCategory,
            quitCategory,
            digestCategory,
            medCategory,
        ])
    }

    func pendingReminders() async -> [ScheduledReminder] {
        let requests = await UNUserNotificationCenter.current().pendingNotificationRequests()
        return requests.compactMap { request in
            let fireDate: Date
            if let calendarTrigger = request.trigger as? UNCalendarNotificationTrigger,
               let next = calendarTrigger.nextTriggerDate()
            {
                fireDate = next
            } else if let intervalTrigger = request.trigger as? UNTimeIntervalNotificationTrigger,
                      let next = intervalTrigger.nextTriggerDate()
            {
                fireDate = next
            } else {
                return nil
            }
            let stringInfo = request.content.userInfo.reduce(into: [String: String]()) { partial, entry in
                if let key = entry.key as? String, let value = entry.value as? String {
                    partial[key] = value
                }
            }
            let isSnooze = stringInfo[ReminderIdentifiers.userInfoIsSnooze] == "true"
            return ScheduledReminder(
                id: request.identifier,
                title: request.content.title,
                body: request.content.body,
                fireDate: fireDate,
                categoryIdentifier: request.content.categoryIdentifier,
                userInfo: stringInfo,
                isSnooze: isSnooze
            )
        }
    }

    func add(_ reminder: ScheduledReminder) async throws {
        let content = UNMutableNotificationContent()
        content.title = reminder.title
        content.body = reminder.body
        content.sound = .default
        content.categoryIdentifier = reminder.categoryIdentifier
        content.userInfo = reminder.userInfo

        let calendar = DayKey.isoCalendar()
        let components = calendar.dateComponents(
            [.year, .month, .day, .hour, .minute, .second],
            from: reminder.fireDate
        )
        let trigger = UNCalendarNotificationTrigger(dateMatching: components, repeats: false)
        let request = UNNotificationRequest(identifier: reminder.id, content: content, trigger: trigger)
        try await UNUserNotificationCenter.current().add(request)
    }

    func removePending(withIdentifiers identifiers: [String]) async {
        guard !identifiers.isEmpty else { return }
        UNUserNotificationCenter.current().removePendingNotificationRequests(withIdentifiers: identifiers)
    }

    func removeAllPending() async {
        UNUserNotificationCenter.current().removeAllPendingNotificationRequests()
    }
}

actor InMemoryNotificationCenter: NotificationCenterProtocol {
    var status: NotificationAuthorizationStatus
    var requestAuthorizationResult: Bool
    private(set) var didRegisterCategories = false
    private var storage: [String: ScheduledReminder] = [:]

    init(
        status: NotificationAuthorizationStatus = .authorized,
        requestAuthorizationResult: Bool = true
    ) {
        self.status = status
        self.requestAuthorizationResult = requestAuthorizationResult
    }

    func setStatus(_ newStatus: NotificationAuthorizationStatus) {
        status = newStatus
    }

    func authorizationStatus() async -> NotificationAuthorizationStatus {
        status
    }

    func requestAuthorization() async throws -> Bool {
        status = requestAuthorizationResult ? .authorized : .denied
        return requestAuthorizationResult
    }

    func registerCategories() async {
        didRegisterCategories = true
    }

    func pendingReminders() async -> [ScheduledReminder] {
        storage.values.sorted { lhs, rhs in
            if lhs.fireDate != rhs.fireDate { return lhs.fireDate < rhs.fireDate }
            return lhs.id < rhs.id
        }
    }

    func add(_ reminder: ScheduledReminder) async throws {
        storage[reminder.id] = reminder
    }

    func removePending(withIdentifiers identifiers: [String]) async {
        for id in identifiers {
            storage.removeValue(forKey: id)
        }
    }

    func removeAllPending() async {
        storage.removeAll()
    }
}
