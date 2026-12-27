import Foundation
import SwiftData
import Testing

struct Inc6RemindersAndIntentTests {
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

    private func makeFixture() throws -> (
        container: ModelContainer,
        context: ModelContext,
        clock: TestClock,
        calendar: Calendar,
        now: Date,
        today: DayKey,
        medService: MedicationService,
        journalService: JournalService
    ) {
        let schema = Schema(HabitoSchemaV1.models + Inc6Schema.models)
        let config = ModelConfiguration(isStoredInMemoryOnly: true)
        let container = try ModelContainer(for: schema, configurations: [config])
        let context = container.mainContext
        // Monday 2026-12-21 10:00 UTC
        let now = makeDate(year: 2026, month: 12, day: 21, hour: 10, minute: 0)
        let clock = TestClock(now)
        let calendar = DayKey.isoCalendar(timeZone: utc)
        let today = DayKey.dayKey(for: now, calendar: calendar)
        let medService = MedicationService(context: context, clock: clock, deviceID: "dev-inc6") { calendar }
        let journalService = JournalService(context: context, clock: clock, deviceID: "dev-inc6") { calendar }
        return (container, context, clock, calendar, now, today, medService, journalService)
    }

    private func makeDefaults() throws -> (UserDefaults, String) {
        let suite = "com.ajaybhatia.habito.tests.inc6reminders.\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: suite))
        return (defaults, suite)
    }

    private func makeMedicationSnapshot(
        id: UUID = UUID(),
        name: String = "Vitamin D3",
        doseAmount: Double = 2000,
        doseUnit: MedicationDoseUnit = .iu,
        schedule: MedicationSchedule = .daily,
        weekdays: [Int] = [],
        timeMinutes: [Int] = [9 * 60],
        isActive: Bool = true,
        pausedAt: Date? = nil,
        createdAt: Date,
        deletedAt: Date? = nil
    ) -> MedicationSnapshot {
        MedicationSnapshot(
            id: id,
            name: name,
            doseAmount: doseAmount,
            doseUnit: doseUnit,
            schedule: schedule,
            weekdays: weekdays,
            timeMinutes: timeMinutes,
            notes: nil,
            isActive: isActive,
            pausedAt: pausedAt,
            createdAt: createdAt,
            updatedAt: createdAt,
            deletedAt: deletedAt,
            isDirty: false,
            modifiedByDeviceID: "dev-inc6"
        )
    }

    // MARK: - Medication Reminders

    @Test func medicationIdentifierFormattingAndSnoozePrefix() {
        let medID = UUID()
        let dayKey = DayKey(rawValue: "2026-12-21")!
        let timeMinutes = 8 * 60 + 30
        let ts = Date(timeIntervalSince1970: 1_797_843_600)

        #expect(
            ReminderIdentifiers.medicationID(medicationID: medID, dayKey: dayKey, timeMinutes: timeMinutes)
                == "med-\(medID.uuidString)-2026-12-21-510"
        )
        #expect(
            ReminderIdentifiers.medicationSnoozeID(
                medicationID: medID,
                dayKey: dayKey,
                timeMinutes: timeMinutes,
                timestamp: ts
            ) == "med-snooze-\(medID.uuidString)-2026-12-21-510-1797843600"
        )
        #expect(
            ReminderIdentifiers.medicationSnoozePrefix(medicationID: medID, dayKey: dayKey, timeMinutes: timeMinutes)
                == "med-snooze-\(medID.uuidString)-2026-12-21-510-"
        )
        #expect(
            ReminderIdentifiers.medicationSnoozePrefix(medicationID: medID, dayKey: dayKey)
                == "med-snooze-\(medID.uuidString)-2026-12-21-"
        )
        #expect(
            ReminderIdentifiers.medicationSnoozePrefix(medicationID: medID)
                == "med-snooze-\(medID.uuidString)-"
        )
    }

    @Test func planBuilderSchedulesActiveMedicationsRespectsPausedDeletedAndWeekdays() {
        let calendar = DayKey.isoCalendar(timeZone: utc)
        let now = makeDate(year: 2026, month: 12, day: 21, hour: 6, minute: 0) // Monday
        let monday = DayKey.dayKey(for: now, calendar: calendar)
        let tuesday = monday.addingDays(1, calendar: calendar)

        let dailyMed = makeMedicationSnapshot(
            name: "Omega-3",
            doseAmount: 1000,
            doseUnit: .mg,
            schedule: .daily,
            timeMinutes: [8 * 60, 20 * 60],
            createdAt: now
        )
        let tuesdayMed = makeMedicationSnapshot(
            name: "B12",
            doseAmount: 500,
            doseUnit: .mcg,
            schedule: .weekdays,
            weekdays: [2],
            timeMinutes: [9 * 60],
            createdAt: now
        )
        let pausedMed = makeMedicationSnapshot(
            name: "Paused Med",
            isActive: false,
            pausedAt: now,
            createdAt: now
        )
        let deletedMed = makeMedicationSnapshot(
            name: "Deleted Med",
            createdAt: now,
            deletedAt: now
        )

        let loggedMorning = MedicationDoseSnapshot(
            id: MedicationDose.deterministicID(medicationID: dailyMed.id, dayKey: monday, timeMinutes: 8 * 60),
            medicationID: dailyMed.id,
            dayKey: monday,
            timeMinutes: 8 * 60,
            state: .taken,
            reason: nil,
            note: nil,
            updatedAt: now,
            deletedAt: nil,
            isDirty: false,
            modifiedByDeviceID: "dev-inc6"
        )

        let plan = ReminderPlanBuilder.buildPlan(
            habits: [],
            checkIns: [],
            medications: [dailyMed, tuesdayMed, pausedMed, deletedMed],
            medicationDoses: [loggedMorning],
            reminderTimesByHabit: [:],
            digestSettings: DigestSettings(),
            now: now,
            calendar: calendar
        )

        let ids = Set(plan.map(\.id))
        // Logged morning dose skipped; evening dose scheduled.
        #expect(!ids.contains(ReminderIdentifiers.medicationID(medicationID: dailyMed.id, dayKey: monday, timeMinutes: 8 * 60)))
        #expect(ids.contains(ReminderIdentifiers.medicationID(medicationID: dailyMed.id, dayKey: monday, timeMinutes: 20 * 60)))
        // Weekday-only med skipped Monday, scheduled Tuesday.
        #expect(!ids.contains(ReminderIdentifiers.medicationID(medicationID: tuesdayMed.id, dayKey: monday, timeMinutes: 9 * 60)))
        #expect(ids.contains(ReminderIdentifiers.medicationID(medicationID: tuesdayMed.id, dayKey: tuesday, timeMinutes: 9 * 60)))
        // Paused and deleted never scheduled.
        #expect(!ids.contains { $0.contains(pausedMed.id.uuidString) })
        #expect(!ids.contains { $0.contains(deletedMed.id.uuidString) })
        // Category & userInfo verified.
        let sample = plan.first { $0.id == ReminderIdentifiers.medicationID(medicationID: dailyMed.id, dayKey: monday, timeMinutes: 20 * 60) }
        #expect(sample?.categoryIdentifier == ReminderIdentifiers.medicationCategoryID)
        #expect(sample?.userInfo[ReminderIdentifiers.userInfoMedicationID] == dailyMed.id.uuidString)
        #expect(sample?.userInfo[ReminderIdentifiers.userInfoDayKey] == monday.rawValue)
        #expect(sample?.userInfo[ReminderIdentifiers.userInfoTimeMinutes] == "1200")
    }

    @Test func planBuilderEnforcesSixtyRequestCapAndPrioritizesMedicationSnooze() {
        let calendar = DayKey.isoCalendar(timeZone: utc)
        let now = makeDate(year: 2026, month: 12, day: 21, hour: 6, minute: 0)
        let today = DayKey.dayKey(for: now, calendar: calendar)

        let meds = (0..<12).map { index in
            makeMedicationSnapshot(
                name: "Med \(index)",
                timeMinutes: [9 * 60],
                createdAt: now
            )
        }
        let snoozeDate = now.addingTimeInterval(3600)
        let snooze = ScheduledReminder(
            id: ReminderIdentifiers.medicationSnoozeID(
                medicationID: meds[0].id,
                dayKey: today,
                timeMinutes: 9 * 60,
                timestamp: snoozeDate
            ),
            title: meds[0].name,
            body: "dose",
            fireDate: snoozeDate,
            categoryIdentifier: ReminderIdentifiers.medicationCategoryID,
            userInfo: [
                ReminderIdentifiers.userInfoMedicationID: meds[0].id.uuidString,
                ReminderIdentifiers.userInfoDayKey: today.rawValue,
                ReminderIdentifiers.userInfoTimeMinutes: String(9 * 60),
                ReminderIdentifiers.userInfoIsSnooze: "true",
            ],
            isSnooze: true
        )

        let plan = ReminderPlanBuilder.buildPlan(
            habits: [],
            checkIns: [],
            medications: meds,
            reminderTimesByHabit: [:],
            digestSettings: DigestSettings(),
            existingSnoozes: [snooze],
            now: now,
            calendar: calendar
        )

        // 12 meds * 7 days = 84 + 1 snooze = 85 -> capped at 60.
        #expect(plan.count == ReminderPlanBuilder.maxPendingNotifications)
        #expect(plan.first?.id == snooze.id)
    }

    @Test func medicationNotificationAndDigestRespectPrivacyRedaction() {
        let calendar = DayKey.isoCalendar(timeZone: utc)
        let now = makeDate(year: 2026, month: 12, day: 21, hour: 6, minute: 0)
        let today = DayKey.dayKey(for: now, calendar: calendar)
        let digest = DigestSettings(morningEnabled: true, eveningEnabled: false)

        let secretMed = makeMedicationSnapshot(
            name: "SecretRx",
            doseAmount: 42,
            doseUnit: .mg,
            timeMinutes: [9 * 60, 21 * 60],
            createdAt: now
        )
        let habit = HabitSnapshot(id: UUID(), name: "Walk", kind: .binary, schedule: .daily)

        let publicPlan = ReminderPlanBuilder.buildPlan(
            habits: [habit],
            checkIns: [],
            medications: [secretMed],
            reminderTimesByHabit: [:],
            digestSettings: digest,
            now: now,
            calendar: calendar,
            isContentPrivacyEnabled: false
        )
        let publicMed = publicPlan.first {
            $0.id == ReminderIdentifiers.medicationID(medicationID: secretMed.id, dayKey: today, timeMinutes: 9 * 60)
        }
        #expect(publicMed?.title == "SecretRx")
        #expect(publicMed?.body.contains("42") == true)
        #expect(publicMed?.body.contains("mg") == true)

        let publicDigest = publicPlan.first { $0.id == ReminderIdentifiers.digestMorningID(dayKey: today) }
        #expect(publicDigest?.body.contains("2 of 2 medication doses due today") == true)
        #expect(publicDigest?.body.contains("1 of 1 item remaining") == true)

        let privatePlan = ReminderPlanBuilder.buildPlan(
            habits: [habit],
            checkIns: [],
            medications: [secretMed],
            reminderTimesByHabit: [:],
            digestSettings: digest,
            now: now,
            calendar: calendar,
            isContentPrivacyEnabled: true
        )
        let privateMed = privatePlan.first {
            $0.id == ReminderIdentifiers.medicationID(medicationID: secretMed.id, dayKey: today, timeMinutes: 9 * 60)
        }
        #expect(privateMed?.title == ContentPrivacyRedactor.genericNotificationTitle)
        #expect(privateMed?.body == ContentPrivacyRedactor.genericNotificationBody)
        #expect(privateMed?.title.contains("SecretRx") == false)
        #expect(privateMed?.body.contains("42") == false)
        #expect(privateMed?.body.contains("mg") == false)

        let privateDigest = privatePlan.first { $0.id == ReminderIdentifiers.digestMorningID(dayKey: today) }
        #expect(privateDigest?.body.contains("SecretRx") == false)
        #expect(privateDigest?.body.localizedCaseInsensitiveContains("medication") == false)
        #expect(privateDigest?.body.localizedCaseInsensitiveContains("dose") == false)
        #expect(privateDigest?.body == "3 of 3 items remaining today.")
    }

    @Test func schedulerReconcilesMedicationsCancelsPausedAndHandlesActions() async throws {
        let fx = try makeFixture()
        let (defaults, suite) = try makeDefaults()
        defer { defaults.removePersistentDomain(forName: suite) }

        let center = InMemoryNotificationCenter(status: .authorized)
        let settings = ReminderSettingsStore(defaults: defaults)
        let calendar = fx.calendar
        let scheduler = ReminderScheduler(
            notificationCenter: center,
            settingsStore: settings,
            clock: fx.clock,
            calendarProvider: { calendar }
        )

        let med = try fx.medService.createMedication(
            MedicationDraft(
                name: "Magnesium",
                doseAmount: 400,
                doseUnit: .mg,
                schedule: .daily,
                timeMinutes: [8 * 60, 12 * 60]
            )
        )

        try await scheduler.reconcile(
            habits: [],
            checkIns: [],
            medications: [med.snapshot]
        )
        var pending = await center.pendingReminders()
        #expect(pending.contains { $0.id == ReminderIdentifiers.medicationID(medicationID: med.id, dayKey: fx.today, timeMinutes: 12 * 60) })

        // Schedule snooze then handle TAKEN action for the 08:00 dose (in the past relative to 10:00).
        let snooze = try await scheduler.scheduleMedicationSnooze(
            medication: med.snapshot,
            dayKey: fx.today,
            timeMinutes: 8 * 60
        )
        #expect(snooze != nil)

        let checkInService = CheckInService(context: fx.context, clock: fx.clock, deviceID: "dev-inc6") { fx.calendar }
        var changedCount = 0
        let handler = ReminderActionHandler(
            context: fx.context,
            checkInService: checkInService,
            medicationService: fx.medService,
            scheduler: scheduler,
            onDataChanged: { changedCount += 1 }
        )
        let actionUserInfo = [
            ReminderIdentifiers.userInfoMedicationID: med.id.uuidString,
            ReminderIdentifiers.userInfoDayKey: fx.today.rawValue,
            ReminderIdentifiers.userInfoTimeMinutes: String(8 * 60),
        ]

        let takenResult = try await handler.handle(
            actionIdentifier: ReminderIdentifiers.medTakenActionID,
            userInfo: actionUserInfo
        )
        #expect(takenResult == .completed)
        #expect(changedCount == 1)

        let dueItems = try fx.medService.dueDoses(on: fx.today)
        let morningDose = dueItems.first { $0.timeMinutes == 8 * 60 }
        #expect(morningDose?.status == .taken)

        pending = await center.pendingReminders()
        #expect(!pending.contains { $0.id.hasPrefix(ReminderIdentifiers.medicationSnoozePrefix(medicationID: med.id, dayKey: fx.today, timeMinutes: 8 * 60)) })

        // Repeated action on already logged dose is ignored.
        let duplicateResult = try await handler.handle(
            actionIdentifier: ReminderIdentifiers.medSkippedActionID,
            userInfo: actionUserInfo
        )
        #expect(duplicateResult == .ignored)

        // Pausing cancels all medication reminders cleanly.
        let paused = try fx.medService.pauseMedication(id: med.id)
        try await scheduler.reconcile(
            habits: [],
            checkIns: [],
            medications: [paused.snapshot]
        )
        pending = await center.pendingReminders()
        #expect(pending.isEmpty)
    }

    @Test func staleMedicationActionsIgnoredForPausedOrRemovedTimes() async throws {
        let fx = try makeFixture()
        let calendar = fx.calendar
        let (defaults, suite) = try makeDefaults()
        defer { defaults.removePersistentDomain(forName: suite) }

        let center = InMemoryNotificationCenter(status: .authorized)
        let settings = ReminderSettingsStore(defaults: defaults)
        let scheduler = ReminderScheduler(
            notificationCenter: center,
            settingsStore: settings,
            clock: fx.clock,
            calendarProvider: { calendar }
        )
        let checkInService = CheckInService(context: fx.context, clock: fx.clock, deviceID: "dev-inc6") { calendar }
        var changedCount = 0
        let handler = ReminderActionHandler(
            context: fx.context,
            checkInService: checkInService,
            medicationService: fx.medService,
            scheduler: scheduler,
            onDataChanged: { changedCount += 1 }
        )
        let med = try fx.medService.createMedication(
            MedicationDraft(
                name: "Magnesium",
                doseAmount: 400,
                doseUnit: .mg,
                schedule: .daily,
                timeMinutes: [8 * 60, 12 * 60]
            )
        )
        let userInfo: (Int) -> [String: String] = { timeMinutes in
            [
                ReminderIdentifiers.userInfoMedicationID: med.id.uuidString,
                ReminderIdentifiers.userInfoDayKey: fx.today.rawValue,
                ReminderIdentifiers.userInfoTimeMinutes: String(timeMinutes),
            ]
        }
        let doseCount: (Int) throws -> Int = { timeMinutes in
            let doseID = MedicationDose.deterministicID(
                medicationID: med.id,
                dayKey: fx.today,
                timeMinutes: timeMinutes
            )
            var descriptor = FetchDescriptor<MedicationDose>(
                predicate: #Predicate { $0.id == doseID && $0.deletedAt == nil }
            )
            descriptor.fetchLimit = 1
            return try fx.context.fetch(descriptor).isEmpty ? 0 : 1
        }

        // A delivered action for a paused medication is ignored and logs no dose.
        _ = try fx.medService.pauseMedication(id: med.id)
        let pausedResult = try await handler.handle(
            actionIdentifier: ReminderIdentifiers.medTakenActionID,
            userInfo: userInfo(12 * 60)
        )
        #expect(pausedResult == .ignored)
        #expect(try doseCount(12 * 60) == 0)
        #expect(changedCount == 0)

        // A delivered action whose time was removed from the schedule is ignored.
        _ = try fx.medService.resumeMedication(id: med.id)
        _ = try fx.medService.updateMedication(
            id: med.id,
            MedicationDraft(
                name: "Magnesium",
                doseAmount: 400,
                doseUnit: .mg,
                schedule: .daily,
                timeMinutes: [8 * 60]
            )
        )
        let removedTimeResult = try await handler.handle(
            actionIdentifier: ReminderIdentifiers.medTakenActionID,
            userInfo: userInfo(12 * 60)
        )
        #expect(removedTimeResult == .ignored)
        #expect(try doseCount(12 * 60) == 0)
        #expect(changedCount == 0)

        // An active medication at a scheduled time still logs the dose.
        let validResult = try await handler.handle(
            actionIdentifier: ReminderIdentifiers.medTakenActionID,
            userInfo: userInfo(8 * 60)
        )
        #expect(validResult == .completed)
        #expect(try doseCount(8 * 60) == 1)
        #expect(changedCount == 1)
    }

    @Test func medicationDoseFormattingNeverGroupsAndDrivesReminderContent() {
        #expect(MedicationDoseFormatting.amount(1000) == "1000")
        #expect(MedicationDoseFormatting.amount(2.5) == "2.5")
        #expect(MedicationDoseFormatting.amount(0.25) == "0.25")

        let now = makeDate(year: 2026, month: 12, day: 21, hour: 6, minute: 0)
        let med = makeMedicationSnapshot(
            name: "Vitamin D",
            doseAmount: 1000,
            doseUnit: .mg,
            createdAt: now
        )
        let content = ReminderPlanBuilder.medicationContent(for: med, isContentPrivacyEnabled: false)
        #expect(content.body.contains("1000 mg"))
        #expect(!content.body.contains("1,000"))
    }

    // MARK: - AppendJournalIntent Service

    @Test func appendJournalAppendsAndReloadsWidgets() throws {
        let fx = try makeFixture()
        var reloads = 0

        let first = try JournalIntentService.appendJournal(
            text: "Morning reflection",
            on: fx.today,
            context: fx.context,
            clock: fx.clock,
            deviceID: "dev-inc6",
            calendarProvider: { fx.calendar },
            reloadWidgets: { reloads += 1 }
        )
        #expect(first.totalLength == "Morning reflection".count)
        #expect(first.dialogText == "Appended to today's journal.")
        #expect(!first.dialogText.contains("Morning reflection"))
        #expect(reloads == 1)

        let second = try JournalIntentService.appendJournal(
            text: "Evening gratitude",
            on: fx.today,
            context: fx.context,
            clock: fx.clock,
            deviceID: "dev-inc6",
            calendarProvider: { fx.calendar },
            reloadWidgets: { reloads += 1 }
        )
        let entry = try fx.journalService.entry(on: fx.today)
        #expect(entry?.bodyMarkdown == "Morning reflection\n\nEvening gratitude")
        #expect(second.totalLength == "Morning reflection\n\nEvening gratitude".count)
        #expect(reloads == 2)
    }

    @Test func appendJournalAcceptsExactBoundaryAndRejectsBlankControlOverflowAndFuture() throws {
        let fx = try makeFixture()
        var reloads = 0

        // Blank / whitespace rejected.
        for bad in ["", "   ", "\n\t "] {
            #expect(throws: JournalIntentError.emptyText) {
                try JournalIntentService.appendJournal(
                    text: bad,
                    on: fx.today,
                    context: fx.context,
                    clock: fx.clock,
                    deviceID: "dev-inc6",
                    calendarProvider: { fx.calendar },
                    reloadWidgets: { reloads += 1 }
                )
            }
        }

        // Control character rejected.
        #expect(throws: JournalIntentError.invalidCharacters) {
            try JournalIntentService.appendJournal(
                text: "Hello\u{0000}World",
                on: fx.today,
                context: fx.context,
                clock: fx.clock,
                deviceID: "dev-inc6",
                calendarProvider: { fx.calendar },
                reloadWidgets: { reloads += 1 }
            )
        }

        // Future date rejected.
        let tomorrow = fx.today.addingDays(1, calendar: fx.calendar)
        #expect(throws: JournalIntentError.futureDateNotAllowed) {
            try JournalIntentService.appendJournal(
                text: "Tomorrow note",
                on: tomorrow,
                context: fx.context,
                clock: fx.clock,
                deviceID: "dev-inc6",
                calendarProvider: { fx.calendar },
                reloadWidgets: { reloads += 1 }
            )
        }
        #expect(reloads == 0)

        // Exact 20,000-character boundary succeeds.
        let maxText = String(repeating: "a", count: JournalValidator.bodyMaxLength)
        let exact = try JournalIntentService.appendJournal(
            text: maxText,
            on: fx.today,
            context: fx.context,
            clock: fx.clock,
            deviceID: "dev-inc6",
            calendarProvider: { fx.calendar },
            reloadWidgets: { reloads += 1 }
        )
        #expect(exact.totalLength == JournalValidator.bodyMaxLength)
        #expect(reloads == 1)

        // Overflow rejected without mutating existing entry.
        #expect(throws: JournalIntentError.bodyTooLong) {
            try JournalIntentService.appendJournal(
                text: "one more line",
                on: fx.today,
                context: fx.context,
                clock: fx.clock,
                deviceID: "dev-inc6",
                calendarProvider: { fx.calendar },
                reloadWidgets: { reloads += 1 }
            )
        }
        #expect(try fx.journalService.entry(on: fx.today)?.bodyMarkdown.count == JournalValidator.bodyMaxLength)
        #expect(reloads == 1)
    }

    @Test func appendJournalPrivacyRedactionHidesJournalTextAndLabel() throws {
        let fx = try makeFixture()
        let secretText = "Private therapy note about anxiety"

        let result = try JournalIntentService.appendJournal(
            text: secretText,
            on: fx.today,
            isContentPrivacyEnabled: true,
            context: fx.context,
            clock: fx.clock,
            deviceID: "dev-inc6",
            calendarProvider: { fx.calendar },
            reloadWidgets: {}
        )
        #expect(result.isContentPrivacyEnabled == true)
        #expect(result.dialogText == "Updated Habit.")
        #expect(!result.dialogText.localizedCaseInsensitiveContains("journal"))
        #expect(!result.dialogText.localizedCaseInsensitiveContains("therapy"))
        #expect(!result.dialogText.localizedCaseInsensitiveContains("anxiety"))
    }
}
