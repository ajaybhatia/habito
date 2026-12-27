import Foundation

actor ReminderScheduler {
    static let snoozeInterval: TimeInterval = 3600

    private let notificationCenter: any NotificationCenterProtocol
    private let settingsStore: ReminderSettingsStore
    private let clock: any Clock
    private let calendarProvider: @Sendable () -> Calendar

    init(
        notificationCenter: any NotificationCenterProtocol,
        settingsStore: ReminderSettingsStore,
        clock: any Clock = SystemClock(),
        calendarProvider: @escaping @Sendable () -> Calendar = { DayKey.isoCalendar() }
    ) {
        self.notificationCenter = notificationCenter
        self.settingsStore = settingsStore
        self.clock = clock
        self.calendarProvider = calendarProvider
    }

    func registerCategories() async {
        await notificationCenter.registerCategories()
    }

    func requestAuthorization() async -> Bool {
        do {
            return try await notificationCenter.requestAuthorization()
        } catch {
            return false
        }
    }

    func reconcile(
        habits: [HabitSnapshot],
        steps: [StepSnapshot] = [],
        checkIns: [CheckInSnapshot],
        stepCheckIns: [StepCheckInSnapshot] = [],
        medications: [MedicationSnapshot] = [],
        medicationDoses: [MedicationDoseSnapshot] = [],
        isContentPrivacyEnabled: Bool? = nil
    ) async throws {
        let status = await notificationCenter.authorizationStatus()
        guard status.canDeliver else {
            await notificationCenter.removeAllPending()
            return
        }

        let digestSettings = settingsStore.digestSettings
        let timesByHabit = settingsStore.allHabitReminderTimes()
        let pending = await notificationCenter.pendingReminders()
        let existingSnoozes = pending.filter(\.isSnooze)
        let hasActiveMedications = medications.contains {
            $0.deletedAt == nil && $0.isActive && $0.pausedAt == nil && !$0.timeMinutes.isEmpty
        }

        if !digestSettings.isAnyEnabled && timesByHabit.isEmpty && existingSnoozes.isEmpty && !hasActiveMedications {
            await notificationCenter.removeAllPending()
            return
        }

        let now = clock.now()
        let calendar = calendarProvider()
        let privacy = isContentPrivacyEnabled ?? settingsStore.isContentPrivacyEnabled

        let desired = ReminderPlanBuilder.buildPlan(
            habits: habits,
            steps: steps,
            checkIns: checkIns,
            stepCheckIns: stepCheckIns,
            medications: medications,
            medicationDoses: medicationDoses,
            reminderTimesByHabit: timesByHabit,
            digestSettings: digestSettings,
            existingSnoozes: existingSnoozes,
            now: now,
            calendar: calendar,
            isContentPrivacyEnabled: privacy
        )

        let desiredIDs = Set(desired.map(\.id))
        let toRemove = pending.map(\.id).filter { !desiredIDs.contains($0) }
        if !toRemove.isEmpty {
            await notificationCenter.removePending(withIdentifiers: toRemove)
        }
        for reminder in desired {
            try await notificationCenter.add(reminder)
        }
    }

    @discardableResult
    func scheduleSnooze(
        habit: HabitSnapshot,
        dayKey: DayKey,
        steps: [StepSnapshot] = [],
        stepCheckIns: [StepCheckInSnapshot] = [],
        isContentPrivacyEnabled: Bool? = nil
    ) async throws -> ScheduledReminder? {
        let status = await notificationCenter.authorizationStatus()
        guard status.canDeliver else { return nil }

        let fireDate = clock.now().addingTimeInterval(Self.snoozeInterval)
        let privacy = isContentPrivacyEnabled ?? settingsStore.isContentPrivacyEnabled
        let content = ReminderPlanBuilder.habitContent(
            for: habit,
            steps: steps,
            stepCheckIns: stepCheckIns,
            on: dayKey,
            isContentPrivacyEnabled: privacy
        )
        let reminder = ScheduledReminder(
            id: ReminderIdentifiers.snoozeID(habitID: habit.id, dayKey: dayKey, timestamp: fireDate),
            title: content.title,
            body: content.body,
            fireDate: fireDate,
            categoryIdentifier: ReminderIdentifiers.categoryID(for: habit.kind),
            userInfo: [
                ReminderIdentifiers.userInfoHabitID: habit.id.uuidString,
                ReminderIdentifiers.userInfoDayKey: dayKey.rawValue,
                ReminderIdentifiers.userInfoKind: habit.kind.rawValue,
                ReminderIdentifiers.userInfoIsSnooze: "true",
            ],
            isSnooze: true
        )
        try await notificationCenter.add(reminder)
        return reminder
    }

    func cancelSnoozes(for habitID: UUID, on dayKey: DayKey? = nil) async {
        let prefix = ReminderIdentifiers.snoozePrefix(habitID: habitID, dayKey: dayKey)
        let pending = await notificationCenter.pendingReminders()
        let ids = pending.map(\.id).filter { $0.hasPrefix(prefix) }
        if !ids.isEmpty {
            await notificationCenter.removePending(withIdentifiers: ids)
        }
    }

    @discardableResult
    func scheduleMedicationSnooze(
        medication: MedicationSnapshot,
        dayKey: DayKey,
        timeMinutes: Int,
        isContentPrivacyEnabled: Bool? = nil
    ) async throws -> ScheduledReminder? {
        let status = await notificationCenter.authorizationStatus()
        guard status.canDeliver else { return nil }

        let fireDate = clock.now().addingTimeInterval(Self.snoozeInterval)
        let privacy = isContentPrivacyEnabled ?? settingsStore.isContentPrivacyEnabled
        let content = ReminderPlanBuilder.medicationContent(
            for: medication,
            isContentPrivacyEnabled: privacy
        )
        let reminder = ScheduledReminder(
            id: ReminderIdentifiers.medicationSnoozeID(
                medicationID: medication.id,
                dayKey: dayKey,
                timeMinutes: timeMinutes,
                timestamp: fireDate
            ),
            title: content.title,
            body: content.body,
            fireDate: fireDate,
            categoryIdentifier: ReminderIdentifiers.medicationCategoryID,
            userInfo: [
                ReminderIdentifiers.userInfoMedicationID: medication.id.uuidString,
                ReminderIdentifiers.userInfoDayKey: dayKey.rawValue,
                ReminderIdentifiers.userInfoTimeMinutes: String(timeMinutes),
                ReminderIdentifiers.userInfoIsSnooze: "true",
            ],
            isSnooze: true
        )
        try await notificationCenter.add(reminder)
        return reminder
    }

    func cancelMedicationSnoozes(
        for medicationID: UUID,
        on dayKey: DayKey? = nil,
        timeMinutes: Int? = nil
    ) async {
        let prefix = ReminderIdentifiers.medicationSnoozePrefix(
            medicationID: medicationID,
            dayKey: dayKey,
            timeMinutes: timeMinutes
        )
        let pending = await notificationCenter.pendingReminders()
        let ids = pending.map(\.id).filter { $0.hasPrefix(prefix) }
        if !ids.isEmpty {
            await notificationCenter.removePending(withIdentifiers: ids)
        }
    }

    func cancelAll() async {
        await notificationCenter.removeAllPending()
    }
}
