import Foundation
import SwiftData
import Testing

struct ReminderPlanAndSchedulerTests {
    private let utc = TimeZone(identifier: "UTC")!

    private func makeDate(year: Int, month: Int, day: Int, hour: Int, minute: Int) -> Date {
        let calendar = DayKey.isoCalendar(timeZone: utc)
        var comps = DateComponents()
        comps.year = year
        comps.month = month
        comps.day = day
        comps.hour = hour
        comps.minute = minute
        comps.second = 0
        return calendar.date(from: comps)!
    }

    private func makeDefaults() throws -> (UserDefaults, String) {
        let suite = "com.ajaybhatia.habito.tests.reminders.\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: suite))
        return (defaults, suite)
    }

    @Test func settingsStorePersistsDigestDefaultsHabitTimesAndContentPrivacy() throws {
        let (defaults, suite) = try makeDefaults()
        defer { defaults.removePersistentDomain(forName: suite) }

        let store = ReminderSettingsStore(defaults: defaults)
        #expect(store.digestSettings == DigestSettings(
            morningEnabled: false,
            morningTime: ReminderTime(hour: 8, minute: 0),
            eveningEnabled: false,
            eveningTime: ReminderTime(hour: 20, minute: 0)
        ))
        #expect(store.isContentPrivacyEnabled == false)

        let habitID = UUID()
        store.setReminderTimes([ReminderTime(hour: 18, minute: 30), ReminderTime(hour: 9, minute: 0), ReminderTime(hour: 9, minute: 0)], for: habitID)
        #expect(store.reminderTimes(for: habitID) == [ReminderTime(hour: 9, minute: 0), ReminderTime(hour: 18, minute: 30)])

        var digest = store.digestSettings
        digest.morningEnabled = true
        digest.eveningEnabled = true
        digest.morningTime = ReminderTime(hour: 7, minute: 15)
        store.digestSettings = digest
        store.isContentPrivacyEnabled = true

        let reloaded = ReminderSettingsStore(defaults: defaults)
        #expect(reloaded.digestSettings.morningEnabled)
        #expect(reloaded.digestSettings.morningTime == ReminderTime(hour: 7, minute: 15))
        #expect(reloaded.digestSettings.eveningEnabled)
        #expect(reloaded.digestSettings.eveningTime == ReminderTime(hour: 20, minute: 0))
        #expect(reloaded.isContentPrivacyEnabled)
        #expect(reloaded.reminderTimes(for: habitID).count == 2)

        reloaded.removeReminderTimes(for: habitID)
        #expect(reloaded.reminderTimes(for: habitID).isEmpty)
    }

    @Test func planBuilderBuilds7DayHorizonRespectsCapAndPrioritizesSnoozes() {
        let calendar = DayKey.isoCalendar(timeZone: utc)
        let now = makeDate(year: 2026, month: 12, day: 21, hour: 6, minute: 0) // Monday
        let today = DayKey.dayKey(for: now, calendar: calendar)

        var habits: [HabitSnapshot] = []
        var times: [UUID: [ReminderTime]] = [:]
        for index in 0..<12 {
            let habit = HabitSnapshot(id: UUID(), name: "Habit \(index)", kind: .binary, schedule: .daily)
            habits.append(habit)
            times[habit.id] = [ReminderTime(hour: 9, minute: 0)]
        }

        let snoozedHabit = habits[0]
        let snoozeDate = now.addingTimeInterval(3600)
        let snooze = ScheduledReminder(
            id: ReminderIdentifiers.snoozeID(habitID: snoozedHabit.id, dayKey: today, timestamp: snoozeDate),
            title: snoozedHabit.name,
            body: "Time to check in.",
            fireDate: snoozeDate,
            categoryIdentifier: ReminderIdentifiers.habitCategoryID,
            userInfo: [
                ReminderIdentifiers.userInfoHabitID: snoozedHabit.id.uuidString,
                ReminderIdentifiers.userInfoDayKey: today.rawValue,
                ReminderIdentifiers.userInfoKind: HabitKind.binary.rawValue,
                ReminderIdentifiers.userInfoIsSnooze: "true",
            ],
            isSnooze: true
        )

        let plan = ReminderPlanBuilder.buildPlan(
            habits: habits,
            checkIns: [],
            reminderTimesByHabit: times,
            digestSettings: DigestSettings(),
            existingSnoozes: [snooze],
            now: now,
            calendar: calendar
        )

        // 12 habits * 7 days = 84 + 1 snooze = 85 -> capped at 60
        #expect(plan.count == ReminderPlanBuilder.maxPendingNotifications)
        #expect(plan.first?.id == snooze.id)
        #expect(plan.dropFirst().allSatisfy { $0.fireDate > now })
    }

    @Test func planBuilderHandlesSchedulesWeeklyTargetQuitAndCompletedOrArchivedHabits() {
        let calendar = DayKey.isoCalendar(timeZone: utc)
        // Monday 2026-12-21 06:00 UTC
        let now = makeDate(year: 2026, month: 12, day: 21, hour: 6, minute: 0)
        let monday = DayKey.dayKey(for: now, calendar: calendar)
        let tuesday = monday.addingDays(1, calendar: calendar)

        let weeklyMet = HabitSnapshot(id: UUID(), name: "Gym", kind: .binary, schedule: .timesPerWeek(2))
        let weeklyUnmet = HabitSnapshot(id: UUID(), name: "Run", kind: .binary, schedule: .timesPerWeek(3))
        let quitHabit = HabitSnapshot(id: UUID(), name: "No sugar", kind: .quit, schedule: .daily)
        let weekdayOnly = HabitSnapshot(id: UUID(), name: "Piano", kind: .binary, schedule: .weekdays([2])) // Tuesday
        let completedToday = HabitSnapshot(id: UUID(), name: "Read", kind: .binary, schedule: .daily)
        let archived = HabitSnapshot(id: UUID(), name: "Old", kind: .binary, schedule: .daily, deletedAt: now)

        let checkIns: [CheckInSnapshot] = [
            CheckInSnapshot(id: UUID(), habitID: weeklyMet.id, dayKey: monday, state: .done, value: nil, note: nil, createdAt: now, updatedAt: now, deletedAt: nil, isDirty: false, modifiedByDeviceID: "d"),
            CheckInSnapshot(id: UUID(), habitID: weeklyMet.id, dayKey: tuesday, state: .done, value: nil, note: nil, createdAt: now, updatedAt: now, deletedAt: nil, isDirty: false, modifiedByDeviceID: "d"),
            CheckInSnapshot(id: UUID(), habitID: weeklyUnmet.id, dayKey: monday, state: .done, value: nil, note: nil, createdAt: now, updatedAt: now, deletedAt: nil, isDirty: false, modifiedByDeviceID: "d"),
            CheckInSnapshot(id: UUID(), habitID: completedToday.id, dayKey: monday, state: .done, value: nil, note: nil, createdAt: now, updatedAt: now, deletedAt: nil, isDirty: false, modifiedByDeviceID: "d"),
        ]

        let time = [ReminderTime(hour: 9, minute: 0)]
        let times: [UUID: [ReminderTime]] = [
            weeklyMet.id: time,
            weeklyUnmet.id: time,
            quitHabit.id: time,
            weekdayOnly.id: time,
            completedToday.id: time,
            archived.id: time,
        ]

        let plan = ReminderPlanBuilder.buildPlan(
            habits: [weeklyMet, weeklyUnmet, quitHabit, weekdayOnly, completedToday, archived],
            checkIns: checkIns,
            reminderTimesByHabit: times,
            digestSettings: DigestSettings(),
            now: now,
            calendar: calendar
        )

        let ids = Set(plan.map(\.id))
        // Weekly target met -> skipped all 7 days in this Mon-Sun week
        #expect(!ids.contains { $0.contains(weeklyMet.id.uuidString) })
        // Weekly target unmet -> skipped on Monday (done), scheduled Tue-Sun (6 days)
        #expect(!ids.contains(ReminderIdentifiers.habitID(habitID: weeklyUnmet.id, dayKey: monday, index: 0)))
        #expect(ids.contains(ReminderIdentifiers.habitID(habitID: weeklyUnmet.id, dayKey: tuesday, index: 0)))
        // Quit habit -> daily with quit category
        let quitReminder = plan.first { $0.id == ReminderIdentifiers.habitID(habitID: quitHabit.id, dayKey: monday, index: 0) }
        #expect(quitReminder?.categoryIdentifier == ReminderIdentifiers.quitCategoryID)
        // Weekday only (Tuesday) -> not Monday, yes Tuesday
        #expect(!ids.contains(ReminderIdentifiers.habitID(habitID: weekdayOnly.id, dayKey: monday, index: 0)))
        #expect(ids.contains(ReminderIdentifiers.habitID(habitID: weekdayOnly.id, dayKey: tuesday, index: 0)))
        // Completed today -> skipped Monday, scheduled Tuesday
        #expect(!ids.contains(ReminderIdentifiers.habitID(habitID: completedToday.id, dayKey: monday, index: 0)))
        #expect(ids.contains(ReminderIdentifiers.habitID(habitID: completedToday.id, dayKey: tuesday, index: 0)))
        // Archived -> never scheduled
        #expect(!ids.contains { $0.contains(archived.id.uuidString) })
    }

    @Test func planBuilderDigestAllClearAndContentPrivacyRedaction() {
        let calendar = DayKey.isoCalendar(timeZone: utc)
        let now = makeDate(year: 2026, month: 12, day: 21, hour: 6, minute: 0)
        let today = DayKey.dayKey(for: now, calendar: calendar)
        let digest = DigestSettings(morningEnabled: true, eveningEnabled: true)

        let emptyPlan = ReminderPlanBuilder.buildPlan(
            habits: [],
            checkIns: [],
            reminderTimesByHabit: [:],
            digestSettings: digest,
            now: now,
            calendar: calendar
        )
        let morning = emptyPlan.first { $0.id == ReminderIdentifiers.digestMorningID(dayKey: today) }
        let evening = emptyPlan.first { $0.id == ReminderIdentifiers.digestEveningID(dayKey: today) }
        #expect(morning?.body.localizedCaseInsensitiveContains("all clear") == true)
        #expect(evening?.body.localizedCaseInsensitiveContains("all clear") == true)

        let secretHabit = HabitSnapshot(id: UUID(), name: "Take secret vitamin", kind: .binary, schedule: .daily)
        let privatePlan = ReminderPlanBuilder.buildPlan(
            habits: [secretHabit],
            checkIns: [],
            reminderTimesByHabit: [secretHabit.id: [ReminderTime(hour: 9, minute: 0)]],
            digestSettings: digest,
            now: now,
            calendar: calendar,
            isContentPrivacyEnabled: true
        )
        let habitReminder = privatePlan.first { $0.id == ReminderIdentifiers.habitID(habitID: secretHabit.id, dayKey: today, index: 0) }
        #expect(habitReminder != nil)
        #expect(habitReminder?.title.contains("secret") == false)
        #expect(habitReminder?.body.contains("secret") == false)
        let privateMorning = privatePlan.first { $0.id == ReminderIdentifiers.digestMorningID(dayKey: today) }
        #expect(privateMorning?.body.contains("1 of 1") == true)
    }

    @Test func retainedSnoozeIsRedactedWhenContentPrivacyIsEnabled() async throws {
        let (defaults, suite) = try makeDefaults()
        defer { defaults.removePersistentDomain(forName: suite) }

        let calendar = DayKey.isoCalendar(timeZone: utc)
        let now = makeDate(year: 2026, month: 12, day: 21, hour: 9, minute: 0)
        let today = DayKey.dayKey(for: now, calendar: calendar)
        let clock = TestClock(now)
        let settings = ReminderSettingsStore(defaults: defaults)
        let center = InMemoryNotificationCenter(status: .authorized)
        let scheduler = ReminderScheduler(
            notificationCenter: center,
            settingsStore: settings,
            clock: clock,
            calendarProvider: { calendar }
        )

        let secretHabit = HabitSnapshot(id: UUID(), name: "Take secret medication", kind: .binary, schedule: .daily)
        let snooze = try await scheduler.scheduleSnooze(habit: secretHabit, dayKey: today, isContentPrivacyEnabled: false)
        let snoozeID = try #require(snooze?.id)
        #expect(snooze?.title == "Take secret medication")

        settings.isContentPrivacyEnabled = true
        try await scheduler.reconcile(habits: [secretHabit], checkIns: [])

        let pending = await center.pendingReminders()
        let retained = try #require(pending.first { $0.id == snoozeID })
        #expect(retained.isSnooze)
        #expect(retained.title == "Reminder")
        #expect(retained.body == "You have a scheduled item due.")
        #expect(!retained.title.contains("secret"))
        #expect(!retained.body.contains("secret"))
    }

    @Test func schedulerReconcilesAndClearsWhenDeniedOrDisabled() async throws {
        let (defaults, suite) = try makeDefaults()
        defer { defaults.removePersistentDomain(forName: suite) }

        let calendar = DayKey.isoCalendar(timeZone: utc)
        let now = makeDate(year: 2026, month: 12, day: 21, hour: 6, minute: 0)
        let clock = TestClock(now)
        let settings = ReminderSettingsStore(defaults: defaults)
        let center = InMemoryNotificationCenter(status: .authorized)
        let scheduler = ReminderScheduler(
            notificationCenter: center,
            settingsStore: settings,
            clock: clock,
            calendarProvider: { calendar }
        )

        let habit = HabitSnapshot(id: UUID(), name: "Meditate", kind: .binary, schedule: .daily)
        settings.setReminderTimes([ReminderTime(hour: 9, minute: 0)], for: habit.id)

        try await scheduler.reconcile(habits: [habit], checkIns: [])
        #expect(await center.pendingReminders().count == 7)

        // Denied clears pending notifications
        await center.setStatus(.denied)
        try await scheduler.reconcile(habits: [habit], checkIns: [])
        #expect(await center.pendingReminders().isEmpty)

        // Re-authorized restores, then disabling removes all pending
        await center.setStatus(.authorized)
        try await scheduler.reconcile(habits: [habit], checkIns: [])
        #expect(await center.pendingReminders().count == 7)

        settings.removeReminderTimes(for: habit.id)
        try await scheduler.reconcile(habits: [habit], checkIns: [])
        #expect(await center.pendingReminders().isEmpty)
    }

    @MainActor
    @Test func actionHandlerSnoozesCancelsOnCompleteAndIsIdempotent() async throws {
        let (defaults, suite) = try makeDefaults()
        defer { defaults.removePersistentDomain(forName: suite) }

        let store = try HabitoStore.makeContainer(appGroupID: "group.test.reminders.actions", inMemory: true)
        let ctx = store.container.mainContext
        let calendar = DayKey.isoCalendar(timeZone: utc)
        let now = makeDate(year: 2026, month: 12, day: 21, hour: 9, minute: 0)
        let today = DayKey.dayKey(for: now, calendar: calendar)
        let clock = TestClock(now)

        let repo = HabitRepository(context: ctx, clock: clock, deviceID: "dev-1")
        let checkInService = CheckInService(context: ctx, clock: clock, deviceID: "dev-1") { calendar }
        let settings = ReminderSettingsStore(defaults: defaults)
        let center = InMemoryNotificationCenter(status: .authorized)
        let scheduler = ReminderScheduler(
            notificationCenter: center,
            settingsStore: settings,
            clock: clock,
            calendarProvider: { calendar }
        )

        var dataChangedCount = 0
        let handler = ReminderActionHandler(
            context: ctx,
            checkInService: checkInService,
            scheduler: scheduler,
            onDataChanged: { dataChangedCount += 1 }
        )

        let binary = try repo.createHabit(HabitDraft(name: "Stretch", kind: .binary))
        let userInfo = [
            ReminderIdentifiers.userInfoHabitID: binary.id.uuidString,
            ReminderIdentifiers.userInfoDayKey: today.rawValue,
            ReminderIdentifiers.userInfoKind: HabitKind.binary.rawValue,
        ]

        // Snooze schedules one-off +1 hour with same category
        let snoozeResult = try await handler.handle(
            actionIdentifier: ReminderIdentifiers.snoozeOneHourActionID,
            userInfo: userInfo
        )
        #expect(snoozeResult == .snoozed)
        let pendingAfterSnooze = await center.pendingReminders()
        #expect(pendingAfterSnooze.count == 1)
        #expect(pendingAfterSnooze.first?.fireDate == now.addingTimeInterval(3600))
        #expect(pendingAfterSnooze.first?.categoryIdentifier == ReminderIdentifiers.habitCategoryID)

        // Mark done completes habit, cancels pending snooze, notifies caller
        let doneResult = try await handler.handle(
            actionIdentifier: ReminderIdentifiers.markDoneActionID,
            userInfo: userInfo
        )
        #expect(doneResult == .completed)
        #expect(await center.pendingReminders().isEmpty)
        #expect(dataChangedCount == 1)

        // Repeating mark done or snooze on already-completed item does nothing
        let repeatDone = try await handler.handle(
            actionIdentifier: ReminderIdentifiers.markDoneActionID,
            userInfo: userInfo
        )
        let repeatSnooze = try await handler.handle(
            actionIdentifier: ReminderIdentifiers.snoozeOneHourActionID,
            userInfo: userInfo
        )
        #expect(repeatDone == .ignored)
        #expect(repeatSnooze == .ignored)
        #expect(dataChangedCount == 1)
        #expect(await center.pendingReminders().isEmpty)
    }

    @MainActor
    @Test func actionHandlerMarksRoutineStepsQuitCleanAndQuantityTarget() async throws {
        let (defaults, suite) = try makeDefaults()
        defer { defaults.removePersistentDomain(forName: suite) }

        let store = try HabitoStore.makeContainer(appGroupID: "group.test.reminders.kinds", inMemory: true)
        let ctx = store.container.mainContext
        let calendar = DayKey.isoCalendar(timeZone: utc)
        let now = makeDate(year: 2026, month: 12, day: 21, hour: 9, minute: 0)
        let today = DayKey.dayKey(for: now, calendar: calendar)
        let clock = TestClock(now)

        let repo = HabitRepository(context: ctx, clock: clock, deviceID: "dev-1")
        let checkInService = CheckInService(context: ctx, clock: clock, deviceID: "dev-1") { calendar }
        let scheduler = ReminderScheduler(
            notificationCenter: InMemoryNotificationCenter(status: .authorized),
            settingsStore: ReminderSettingsStore(defaults: defaults),
            clock: clock,
            calendarProvider: { calendar }
        )
        let handler = ReminderActionHandler(context: ctx, checkInService: checkInService, scheduler: scheduler)

        // AC-5.8: Routine mark done marks every current step done
        let routine = try repo.createHabit(
            HabitDraft(name: "Morning routine", kind: .routine, steps: ["Hydrate", "Stretch", "Journal"])
        )
        let routineResult = try await handler.handle(
            actionIdentifier: ReminderIdentifiers.markDoneActionID,
            userInfo: [
                ReminderIdentifiers.userInfoHabitID: routine.id.uuidString,
                ReminderIdentifiers.userInfoDayKey: today.rawValue,
            ]
        )
        #expect(routineResult == .completed)
        let steps = try repo.activeSteps(for: routine.id).map(\.snapshot)
        let stepCheckIns = try checkInService.stepCheckIns(on: today).compactMap(\.snapshot)
        #expect(steps.count == 3)
        #expect(ScheduleEngine.isHabitCompleted(
            habit: routine.snapshot,
            steps: steps,
            checkIns: [],
            stepCheckIns: stepCheckIns,
            on: today
        ))

        // Quit mark clean
        let quit = try repo.createHabit(HabitDraft(name: "No smoking", kind: .quit))
        let quitResult = try await handler.handle(
            actionIdentifier: ReminderIdentifiers.markCleanActionID,
            userInfo: [
                ReminderIdentifiers.userInfoHabitID: quit.id.uuidString,
                ReminderIdentifiers.userInfoDayKey: today.rawValue,
            ]
        )
        #expect(quitResult == .completed)
        let checkIns = try checkInService.checkIns(on: today).compactMap(\.snapshot)
        #expect(ScheduleEngine.quitState(habitID: quit.id, checkIns: checkIns, on: today) == .clean)

        // Quantity mark done hits target
        let water = try repo.createHabit(
            HabitDraft(name: "Water", kind: .quantity, quantityTarget: 2000, quantityUnit: "ml", quantityIncrement: 250)
        )
        let waterResult = try await handler.handle(
            actionIdentifier: ReminderIdentifiers.markDoneActionID,
            userInfo: [
                ReminderIdentifiers.userInfoHabitID: water.id.uuidString,
                ReminderIdentifiers.userInfoDayKey: today.rawValue,
            ]
        )
        #expect(waterResult == .completed)
        let waterCheckIn = try checkInService.checkIns(on: today).first { $0.habitID == water.id }
        #expect(waterCheckIn?.value == 2000)

        // Unknown habit ignored
        let unknownResult = try await handler.handle(
            actionIdentifier: ReminderIdentifiers.markDoneActionID,
            userInfo: [
                ReminderIdentifiers.userInfoHabitID: UUID().uuidString,
                ReminderIdentifiers.userInfoDayKey: today.rawValue,
            ]
        )
        #expect(unknownResult == .ignored)
    }
}
