import Foundation
import Observation
import SwiftData
import UserNotifications

extension ReminderTime {
    var pickerDate: Date {
        var components = Calendar.current.dateComponents([.year, .month, .day], from: .now)
        components.hour = hour
        components.minute = minute
        components.second = 0
        return Calendar.current.date(from: components) ?? .now
    }

    init(pickerDate: Date, calendar: Calendar = .current) {
        let components = calendar.dateComponents([.hour, .minute], from: pickerDate)
        self.init(hour: components.hour ?? 8, minute: components.minute ?? 0)
    }
}

@Observable
@MainActor
final class RemindersCoordinator: NSObject, UNUserNotificationCenterDelegate {
    let settingsStore: ReminderSettingsStore
    let scheduler: ReminderScheduler

    private let notificationCenter: any NotificationCenterProtocol
    private let authorizationController: ReminderAuthorizationController
    private let modelContainer: ModelContainer
    private let deviceID: String
    private var isConfigured = false

    private(set) var authorizationStatus: NotificationAuthorizationStatus = .notDetermined
    private(set) var digestSettings: DigestSettings

    init(
        modelContainer: ModelContainer,
        settingsStore: ReminderSettingsStore,
        deviceID: String,
        notificationCenter: any NotificationCenterProtocol = SystemNotificationCenter()
    ) {
        self.modelContainer = modelContainer
        self.settingsStore = settingsStore
        self.deviceID = deviceID
        self.notificationCenter = notificationCenter
        let scheduler = ReminderScheduler(
            notificationCenter: notificationCenter,
            settingsStore: settingsStore
        )
        self.scheduler = scheduler
        self.authorizationController = ReminderAuthorizationController(
            notificationCenter: notificationCenter,
            scheduler: scheduler
        )
        self.digestSettings = settingsStore.digestSettings
        super.init()
    }

    func configure() async {
        guard !isConfigured else {
            await refreshAuthorizationStatus()
            await reconcile()
            return
        }
        isConfigured = true
        if notificationCenter is SystemNotificationCenter {
            UNUserNotificationCenter.current().delegate = self
        }
        await scheduler.registerCategories()
        await refreshAuthorizationStatus()
        await reconcile()
    }

    func refreshAuthorizationStatus() async {
        await authorizationController.refreshStatus()
        authorizationStatus = authorizationController.status
    }

    @discardableResult
    func requestAuthorizationIfNeeded() async -> Bool {
        let granted = await authorizationController.requestAuthorizationIfNeeded()
        authorizationStatus = authorizationController.status
        return granted
    }

    func updateDigestSettings(_ newSettings: DigestSettings) async {
        if newSettings.isAnyEnabled {
            let enablingNewDigest = (newSettings.morningEnabled && !digestSettings.morningEnabled)
                || (newSettings.eveningEnabled && !digestSettings.eveningEnabled)
            if enablingNewDigest {
                _ = await requestAuthorizationIfNeeded()
            }
        }
        digestSettings = newSettings
        settingsStore.digestSettings = newSettings
        await reconcile()
    }

    func setContentPrivacyEnabled(_ enabled: Bool) async {
        settingsStore.isContentPrivacyEnabled = enabled
        WidgetReloadHelper.reloadAllTimelines()
        await reconcile()
    }

    func reminderTimes(for habitID: UUID) -> [ReminderTime] {
        settingsStore.reminderTimes(for: habitID)
    }

    func setReminderTimes(_ times: [ReminderTime], for habitID: UUID) async {
        let normalized = Array(Set(times)).sorted()
        if !normalized.isEmpty {
            _ = await requestAuthorizationIfNeeded()
        }
        settingsStore.setReminderTimes(normalized, for: habitID)
        await reconcile()
    }

    func removeReminderTimes(for habitID: UUID) async {
        settingsStore.removeReminderTimes(for: habitID)
        await reconcile()
    }

    func reconcile() async {
        await refreshAuthorizationStatus()
        let context = modelContainer.mainContext
        let habits = ((try? context.fetch(
            FetchDescriptor<Habit>(predicate: #Predicate { $0.deletedAt == nil })
        )) ?? []).map(\.snapshot)
        let steps = ((try? context.fetch(
            FetchDescriptor<RoutineStep>(predicate: #Predicate { $0.deletedAt == nil })
        )) ?? []).map(\.snapshot)
        let checkIns = ((try? context.fetch(
            FetchDescriptor<HabitCheckIn>(predicate: #Predicate { $0.deletedAt == nil })
        )) ?? []).compactMap(\.snapshot)
        let stepCheckIns = ((try? context.fetch(
            FetchDescriptor<RoutineStepCheckIn>(predicate: #Predicate { $0.deletedAt == nil })
        )) ?? []).compactMap(\.snapshot)
        let medications = ((try? context.fetch(
            FetchDescriptor<Medication>(predicate: #Predicate { $0.deletedAt == nil })
        )) ?? []).map(\.snapshot)
        let medicationDoses = ((try? context.fetch(
            FetchDescriptor<MedicationDose>(predicate: #Predicate { $0.deletedAt == nil })
        )) ?? []).compactMap(\.snapshot)

        try? await scheduler.reconcile(
            habits: habits,
            steps: steps,
            checkIns: checkIns,
            stepCheckIns: stepCheckIns,
            medications: medications,
            medicationDoses: medicationDoses
        )
    }

    func handleNotificationResponse(
        actionIdentifier: String,
        userInfo: [String: String]
    ) async {
        let checkInService = CheckInService(
            context: modelContainer.mainContext,
            deviceID: deviceID
        )
        let medicationService = MedicationService(
            context: modelContainer.mainContext,
            deviceID: deviceID
        )
        let handler = ReminderActionHandler(
            context: modelContainer.mainContext,
            checkInService: checkInService,
            medicationService: medicationService,
            scheduler: scheduler
        )
        if let result = try? await handler.handle(
            actionIdentifier: actionIdentifier,
            userInfo: userInfo
        ), result != .ignored {
            WidgetReloadHelper.reloadAllTimelines()
            await reconcile()
        }
    }

    nonisolated func userNotificationCenter(
        _ center: UNUserNotificationCenter,
        willPresent notification: UNNotification
    ) async -> UNNotificationPresentationOptions {
        [.banner, .list, .sound]
    }

    nonisolated func userNotificationCenter(
        _ center: UNUserNotificationCenter,
        didReceive response: UNNotificationResponse
    ) async {
        let actionIdentifier = response.actionIdentifier
        let userInfo = response.notification.request.content.userInfo.reduce(into: [String: String]()) { partial, entry in
            if let key = entry.key as? String, let value = entry.value as? String {
                partial[key] = value
            }
        }
        await handleNotificationResponse(actionIdentifier: actionIdentifier, userInfo: userInfo)
    }
}
