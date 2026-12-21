import Foundation
import SwiftData
import Testing

struct HabitIntentServiceTests {
    private let utc = TimeZone(identifier: "UTC")!

    private func makeFixture(appGroupID: String) throws -> (
        store: HabitoStoreResult,
        context: ModelContext,
        clock: TestClock,
        calendar: Calendar,
        today: DayKey,
        repo: HabitRepository,
        checkIns: CheckInService
    ) {
        let store = try HabitoStore.makeContainer(appGroupID: appGroupID, inMemory: true)
        let context = store.container.mainContext
        let now = Date(timeIntervalSince1970: 1_797_700_000)
        let clock = TestClock(now)
        let calendar = DayKey.isoCalendar(timeZone: utc)
        let today = DayKey.dayKey(for: now, calendar: calendar)
        let repo = HabitRepository(context: context, clock: clock, deviceID: "dev-intents")
        let checkIns = CheckInService(context: context, clock: clock, deviceID: "dev-intents") { calendar }
        return (store, context, clock, calendar, today, repo, checkIns)
    }

    @Test func checkInAndUndoBinaryHabitAreIdempotentAndReloadWidgets() throws {
        let fx = try makeFixture(appGroupID: "group.test.intents.binary")
        let habit = try fx.repo.createHabit(HabitDraft(name: "Meditate", kind: .binary))
        var reloads = 0

        try HabitIntentService.checkInHabit(
            habitID: habit.id,
            on: fx.today,
            context: fx.context,
            clock: fx.clock,
            deviceID: "dev-intents",
            calendarProvider: { fx.calendar },
            reloadWidgets: { reloads += 1 }
        )
        #expect(reloads == 1)
        #expect(try fx.checkIns.checkIns(on: fx.today).count == 1)

        // Repeated check-in keeps binary habit done rather than toggling it off.
        try HabitIntentService.checkInHabit(
            habitID: habit.id,
            on: fx.today,
            context: fx.context,
            clock: fx.clock,
            deviceID: "dev-intents",
            calendarProvider: { fx.calendar },
            reloadWidgets: { reloads += 1 }
        )
        #expect(reloads == 2)
        #expect(try fx.checkIns.checkIns(on: fx.today).count == 1)

        try HabitIntentService.undoCheckIn(
            habitID: habit.id,
            on: fx.today,
            context: fx.context,
            clock: fx.clock,
            deviceID: "dev-intents",
            calendarProvider: { fx.calendar },
            reloadWidgets: { reloads += 1 }
        )
        #expect(reloads == 3)
        #expect(try fx.checkIns.checkIns(on: fx.today).isEmpty)

        // Repeated undo is a no-op with zero active check-ins.
        try HabitIntentService.undoCheckIn(
            habitID: habit.id,
            on: fx.today,
            context: fx.context,
            clock: fx.clock,
            deviceID: "dev-intents",
            calendarProvider: { fx.calendar },
            reloadWidgets: { reloads += 1 }
        )
        #expect(reloads == 4)
        #expect(try fx.checkIns.checkIns(on: fx.today).isEmpty)
    }

    @Test func checkInAndUndoQuantityHabitReachesTargetPreservesExcessAndClears() throws {
        let fx = try makeFixture(appGroupID: "group.test.intents.quantity")
        let habit = try fx.repo.createHabit(
            HabitDraft(name: "Water", kind: .quantity, quantityTarget: 2000, quantityUnit: "ml", quantityIncrement: 250)
        )
        var reloads = 0

        try HabitIntentService.checkInHabit(
            habitID: habit.id,
            on: fx.today,
            context: fx.context,
            clock: fx.clock,
            deviceID: "dev-intents",
            calendarProvider: { fx.calendar },
            reloadWidgets: { reloads += 1 }
        )
        let afterCheckIn = try fx.checkIns.checkIns(on: fx.today)
        #expect(afterCheckIn.count == 1)
        #expect(afterCheckIn.first?.value == 2000)

        try fx.checkIns.setQuantity(habitID: habit.id, on: fx.today, exact: 2500)
        try HabitIntentService.checkInHabit(
            habitID: habit.id,
            on: fx.today,
            context: fx.context,
            clock: fx.clock,
            deviceID: "dev-intents",
            calendarProvider: { fx.calendar },
            reloadWidgets: { reloads += 1 }
        )
        #expect(try fx.checkIns.checkIns(on: fx.today).first?.value == 2500)

        try HabitIntentService.undoCheckIn(
            habitID: habit.id,
            on: fx.today,
            context: fx.context,
            clock: fx.clock,
            deviceID: "dev-intents",
            calendarProvider: { fx.calendar },
            reloadWidgets: { reloads += 1 }
        )
        #expect(reloads == 3)
        #expect(try fx.checkIns.checkIns(on: fx.today).isEmpty)
    }

    @Test func checkInAndUndoQuitHabitLogsCleanAndClears() throws {
        let fx = try makeFixture(appGroupID: "group.test.intents.quit")
        let habit = try fx.repo.createHabit(HabitDraft(name: "No Sugar", kind: .quit))
        var reloads = 0

        try HabitIntentService.checkInHabit(
            habitID: habit.id,
            on: fx.today,
            context: fx.context,
            clock: fx.clock,
            deviceID: "dev-intents",
            calendarProvider: { fx.calendar },
            reloadWidgets: { reloads += 1 }
        )
        let logged = try fx.checkIns.checkIns(on: fx.today)
        #expect(logged.count == 1)
        #expect(logged.first?.stateRaw == CheckInState.clean.rawValue)

        try HabitIntentService.undoCheckIn(
            habitID: habit.id,
            on: fx.today,
            context: fx.context,
            clock: fx.clock,
            deviceID: "dev-intents",
            calendarProvider: { fx.calendar },
            reloadWidgets: { reloads += 1 }
        )
        #expect(reloads == 2)
        #expect(try fx.checkIns.checkIns(on: fx.today).isEmpty)
    }

    @Test func checkInAndUndoRoutineMarksAndClearsEveryCurrentStep() throws {
        let fx = try makeFixture(appGroupID: "group.test.intents.routine")
        let habit = try fx.repo.createHabit(
            HabitDraft(name: "Morning Routine", kind: .routine, steps: ["Stretch", "Journal", "Walk"])
        )
        let steps = try fx.repo.activeSteps(for: habit.id)
        #expect(steps.count == 3)
        var reloads = 0

        try HabitIntentService.checkInHabit(
            habitID: habit.id,
            on: fx.today,
            context: fx.context,
            clock: fx.clock,
            deviceID: "dev-intents",
            calendarProvider: { fx.calendar },
            reloadWidgets: { reloads += 1 }
        )
        let doneRows = try fx.checkIns.stepCheckIns(on: fx.today)
        #expect(doneRows.count == 3)
        #expect(Set(doneRows.map(\.stepID)) == Set(steps.map(\.id)))
        #expect(doneRows.allSatisfy { $0.done })

        try HabitIntentService.undoCheckIn(
            habitID: habit.id,
            on: fx.today,
            context: fx.context,
            clock: fx.clock,
            deviceID: "dev-intents",
            calendarProvider: { fx.calendar },
            reloadWidgets: { reloads += 1 }
        )
        #expect(reloads == 2)
        #expect(try fx.checkIns.stepCheckIns(on: fx.today).isEmpty)
    }

    @Test func unknownAndDeletedHabitThrowErrorWithoutMutatingStoreOrReloading() throws {
        let fx = try makeFixture(appGroupID: "group.test.intents.unknown")
        let keptHabit = try fx.repo.createHabit(HabitDraft(name: "Read", kind: .binary))
        let deletedHabit = try fx.repo.createHabit(HabitDraft(name: "Old Habit", kind: .binary))
        try fx.repo.deleteHabit(id: deletedHabit.id)
        let unknownID = UUID()
        var reloads = 0

        for targetID in [unknownID, deletedHabit.id] {
            #expect(throws: HabitIntentError.unknownHabit) {
                try HabitIntentService.checkInHabit(
                    habitID: targetID,
                    on: fx.today,
                    context: fx.context,
                    clock: fx.clock,
                    deviceID: "dev-intents",
                    calendarProvider: { fx.calendar },
                    reloadWidgets: { reloads += 1 }
                )
            }
            #expect(throws: HabitIntentError.unknownHabit) {
                try HabitIntentService.undoCheckIn(
                    habitID: targetID,
                    on: fx.today,
                    context: fx.context,
                    clock: fx.clock,
                    deviceID: "dev-intents",
                    calendarProvider: { fx.calendar },
                    reloadWidgets: { reloads += 1 }
                )
            }
        }

        #expect(reloads == 0)
        #expect(try fx.checkIns.checkIns(on: fx.today).isEmpty)
        #expect(try HabitIntentService.activeHabits(in: fx.context).map(\.id) == [keptHabit.id])
    }

    @Test func todaySummaryCountsAccuratelyAndRedactsNamesWhenPrivacyEnabled() throws {
        let fx = try makeFixture(appGroupID: "group.test.intents.summary")
        let read = try fx.repo.createHabit(HabitDraft(name: "Read 10 min", kind: .binary))
        let walk = try fx.repo.createHabit(HabitDraft(name: "Walk 20 min", kind: .binary))
        let otherWeekday = fx.today.isoWeekday(calendar: fx.calendar) == 1 ? 2 : 1
        _ = try fx.repo.createHabit(HabitDraft(name: "Off Day Habit", kind: .binary, schedule: .weekdays([otherWeekday])))

        try HabitIntentService.checkInHabit(
            habitID: read.id,
            on: fx.today,
            context: fx.context,
            clock: fx.clock,
            deviceID: "dev-intents",
            calendarProvider: { fx.calendar },
            reloadWidgets: {}
        )

        let unredacted = try HabitIntentService.todaySummary(
            on: fx.today,
            isContentPrivacyEnabled: false,
            context: fx.context,
            calendar: fx.calendar
        )
        #expect(unredacted.totalDue == 2)
        #expect(unredacted.completedCount == 1)
        #expect(unredacted.remainingCount == 1)
        #expect(unredacted.isContentPrivacyEnabled == false)
        #expect(unredacted.itemNames == [read.name, walk.name])
        #expect(unredacted.summaryText.contains(read.name))
        #expect(unredacted.summaryText.contains(walk.name))
        #expect(!unredacted.summaryText.contains("Off Day Habit"))

        let redacted = try HabitIntentService.todaySummary(
            on: fx.today,
            isContentPrivacyEnabled: true,
            context: fx.context,
            calendar: fx.calendar
        )
        #expect(redacted.totalDue == 2)
        #expect(redacted.completedCount == 1)
        #expect(redacted.remainingCount == 1)
        #expect(redacted.isContentPrivacyEnabled == true)
        #expect(redacted.itemNames.isEmpty)
        #expect(redacted.summaryText == "1 of 2 done. 1 remaining.")
        #expect(!redacted.summaryText.contains(read.name))
        #expect(!redacted.summaryText.contains(walk.name))
    }

    @Test func todaySummaryHandlesNothingDue() throws {
        let fx = try makeFixture(appGroupID: "group.test.intents.empty")
        let summary = try HabitIntentService.todaySummary(
            on: fx.today,
            isContentPrivacyEnabled: false,
            context: fx.context,
            calendar: fx.calendar
        )
        #expect(summary.totalDue == 0)
        #expect(summary.completedCount == 0)
        #expect(summary.remainingCount == 0)
        #expect(summary.itemNames.isEmpty)
        #expect(summary.summaryText == "Nothing due today.")
    }
}
