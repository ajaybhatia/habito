import Foundation
import SwiftData
import Testing

struct CheckInServiceTests {
    private let utc = TimeZone(identifier: "UTC")!

    @Test func togglesSoftDeletesAndResurrectsBinaryCheckInWithDeterministicID() throws {
        let store = try HabitoStore.makeContainer(appGroupID: "group.test.binary", inMemory: true)
        let ctx = store.container.mainContext
        let t1 = Date(timeIntervalSince1970: 1_797_700_000)
        let clock = TestClock(t1)
        let calendar = DayKey.isoCalendar(timeZone: utc)
        let today = DayKey.dayKey(for: t1, calendar: calendar)

        let repo = HabitRepository(context: ctx, clock: clock, deviceID: "dev-1")
        let service = CheckInService(context: ctx, clock: clock, deviceID: "dev-1") { calendar }
        let habit = try repo.createHabit(HabitDraft(name: "Read", kind: .binary))
        let expectedID = DeterministicID.habitCheckInID(habitID: habit.id, dayKey: today)

        let first = try service.toggleBinary(habitID: habit.id, on: today)
        #expect(first.id == expectedID)
        #expect(first.stateRaw == CheckInState.done.rawValue)
        #expect(first.deletedAt == nil)
        try service.setNote(habitID: habit.id, on: today, note: "Great chapter")

        clock.current = t1.addingTimeInterval(30)
        let unchecked = try service.toggleBinary(habitID: habit.id, on: today)
        #expect(unchecked.id == expectedID)
        #expect(unchecked.deletedAt == clock.current)

        clock.current = t1.addingTimeInterval(60)
        let resurrected = try service.toggleBinary(habitID: habit.id, on: today)
        #expect(resurrected.id == expectedID)
        #expect(resurrected.deletedAt == nil)
        #expect(resurrected.updatedAt == clock.current)
        #expect(resurrected.note == "Great chapter")
        #expect(try ctx.fetchCount(FetchDescriptor<HabitCheckIn>()) == 1)
    }

    @Test func handlesQuantityIncrementsClampExactAndExceedingTarget() throws {
        let store = try HabitoStore.makeContainer(appGroupID: "group.test.qty", inMemory: true)
        let ctx = store.container.mainContext
        let t1 = Date(timeIntervalSince1970: 1_797_700_000)
        let clock = TestClock(t1)
        let calendar = DayKey.isoCalendar(timeZone: utc)
        let today = DayKey.dayKey(for: t1, calendar: calendar)

        let repo = HabitRepository(context: ctx, clock: clock, deviceID: "dev-1")
        let service = CheckInService(context: ctx, clock: clock, deviceID: "dev-1") { calendar }
        let habit = try repo.createHabit(
            HabitDraft(name: "Water", kind: .quantity, quantityTarget: 500, quantityUnit: "ml", quantityIncrement: 250)
        )

        #expect(try service.setQuantity(habitID: habit.id, on: today, add: -250) == nil)
        let added = try #require(try service.setQuantity(habitID: habit.id, on: today, add: 250))
        #expect(added.value == 250)

        let exceeded = try #require(try service.setQuantity(habitID: habit.id, on: today, add: 500))
        #expect(exceeded.value == 750)
        #expect(habit.quantityUnit == "ml")

        let zeroed = try #require(try service.setQuantity(habitID: habit.id, on: today, add: -1000))
        #expect(zeroed.value == 0)
        #expect(zeroed.deletedAt != nil)

        let exact = try #require(try service.setQuantity(habitID: habit.id, on: today, exact: 600))
        #expect(exact.deletedAt == nil)
        #expect(exact.value == 600)

        #expect(throws: ValidationError.invalidQuantityValue) {
            try service.setQuantity(habitID: habit.id, on: today, exact: -10)
        }
        #expect(throws: ValidationError.invalidQuantityValue) {
            try service.setQuantity(habitID: habit.id, on: today, exact: .nan)
        }
    }

    @Test func switchesQuitStateOnSameRowAndRejectsInvalidValues() throws {
        let store = try HabitoStore.makeContainer(appGroupID: "group.test.quit", inMemory: true)
        let ctx = store.container.mainContext
        let t1 = Date(timeIntervalSince1970: 1_797_700_000)
        let clock = TestClock(t1)
        let calendar = DayKey.isoCalendar(timeZone: utc)
        let today = DayKey.dayKey(for: t1, calendar: calendar)

        let repo = HabitRepository(context: ctx, clock: clock, deviceID: "dev-1")
        let service = CheckInService(context: ctx, clock: clock, deviceID: "dev-1") { calendar }
        let habit = try repo.createHabit(HabitDraft(name: "No Caffeine", kind: .quit))

        let clean = try service.logQuit(habitID: habit.id, on: today, state: .clean)
        clock.current = t1.addingTimeInterval(60)
        let slipped = try service.logQuit(habitID: habit.id, on: today, state: .slipped)
        #expect(clean.id == slipped.id)
        #expect(slipped.stateRaw == QuitState.slipped.rawValue)
        #expect(try ctx.fetchCount(FetchDescriptor<HabitCheckIn>()) == 1)

        #expect(throws: ValidationError.invalidQuitState) {
            try service.logQuit(habitID: habit.id, on: today, stateRaw: "done")
        }
    }

    @Test func togglesRoutineStepsAndSupportsMarkDoneAndNotDone() throws {
        let store = try HabitoStore.makeContainer(appGroupID: "group.test.routine", inMemory: true)
        let ctx = store.container.mainContext
        let t1 = Date(timeIntervalSince1970: 1_797_700_000)
        let clock = TestClock(t1)
        let calendar = DayKey.isoCalendar(timeZone: utc)
        let today = DayKey.dayKey(for: t1, calendar: calendar)
        let yesterday = today.addingDays(-1, calendar: calendar)

        let repo = HabitRepository(context: ctx, clock: clock, deviceID: "dev-1")
        let service = CheckInService(context: ctx, clock: clock, deviceID: "dev-1") { calendar }
        let routine = try repo.createHabit(HabitDraft(name: "Morning", kind: .routine, steps: ["One", "Two"]))
        let steps = try repo.activeSteps(for: routine.id)

        let toggled = try service.toggleStep(stepID: steps[0].id, on: today)
        #expect(toggled.id == DeterministicID.stepCheckInID(stepID: steps[0].id, dayKey: today))
        #expect(try ctx.fetchCount(FetchDescriptor<HabitCheckIn>()) == 0)

        try service.markRoutineDone(habitID: routine.id, on: yesterday)
        try service.markRoutineDone(habitID: routine.id, on: today)
        let todaySnapshots = try service.stepCheckIns(on: today).compactMap(\.snapshot)
        #expect(ScheduleEngine.isHabitCompleted(habit: routine.snapshot, steps: steps.map(\.snapshot), checkIns: [], stepCheckIns: todaySnapshots, on: today))
        #expect(try ctx.fetchCount(FetchDescriptor<HabitCheckIn>()) == 0)

        try service.markRoutineNotDone(habitID: routine.id, on: today)
        #expect(try service.stepCheckIns(on: today).isEmpty)
        #expect(try service.stepCheckIns(on: yesterday).count == 2)
    }

    @Test func storesClearsAndRejectsOversizedNotes() throws {
        let store = try HabitoStore.makeContainer(appGroupID: "group.test.notes", inMemory: true)
        let ctx = store.container.mainContext
        let t1 = Date(timeIntervalSince1970: 1_797_700_000)
        let clock = TestClock(t1)
        let calendar = DayKey.isoCalendar(timeZone: utc)
        let today = DayKey.dayKey(for: t1, calendar: calendar)

        let repo = HabitRepository(context: ctx, clock: clock, deviceID: "dev-1")
        let service = CheckInService(context: ctx, clock: clock, deviceID: "dev-1") { calendar }
        let habit = try repo.createHabit(HabitDraft(name: "Stretch", kind: .binary))

        #expect(throws: StoreError.notFound) {
            try service.setNote(habitID: habit.id, on: today, note: "Before check-in")
        }

        try service.toggleBinary(habitID: habit.id, on: today)
        let maxNote = String(repeating: "x", count: 280)
        let saved = try #require(try service.setNote(habitID: habit.id, on: today, note: maxNote))
        #expect(saved.note == maxNote)

        #expect(throws: ValidationError.noteTooLong) {
            try service.setNote(habitID: habit.id, on: today, note: maxNote + "!")
        }
        #expect(saved.note == maxNote)

        let cleared = try #require(try service.setNote(habitID: habit.id, on: today, note: "   "))
        #expect(cleared.note == nil)
    }

    @Test func rejectsFutureDatesAndAllowsPastDates() throws {
        let store = try HabitoStore.makeContainer(appGroupID: "group.test.future", inMemory: true)
        let ctx = store.container.mainContext
        let t1 = Date(timeIntervalSince1970: 1_797_700_000)
        let clock = TestClock(t1)
        let calendar = DayKey.isoCalendar(timeZone: utc)
        let today = DayKey.dayKey(for: t1, calendar: calendar)
        let tomorrow = today.addingDays(1, calendar: calendar)
        let yesterday = today.addingDays(-1, calendar: calendar)

        let repo = HabitRepository(context: ctx, clock: clock, deviceID: "dev-1")
        let service = CheckInService(context: ctx, clock: clock, deviceID: "dev-1") { calendar }
        let binary = try repo.createHabit(HabitDraft(name: "B", kind: .binary))
        let quantity = try repo.createHabit(HabitDraft(name: "Q", kind: .quantity, quantityTarget: 5, quantityUnit: "x", quantityIncrement: 1))
        let quit = try repo.createHabit(HabitDraft(name: "Quit", kind: .quit))
        let routine = try repo.createHabit(HabitDraft(name: "R", kind: .routine, steps: ["S"]))
        let step = try #require(try repo.activeSteps(for: routine.id).first)

        #expect(throws: ValidationError.futureDate) { try service.toggleBinary(habitID: binary.id, on: tomorrow) }
        #expect(throws: ValidationError.futureDate) { try service.setQuantity(habitID: quantity.id, on: tomorrow, add: 1) }
        #expect(throws: ValidationError.futureDate) { try service.logQuit(habitID: quit.id, on: tomorrow, state: .clean) }
        #expect(throws: ValidationError.futureDate) { try service.toggleStep(stepID: step.id, on: tomorrow) }
        #expect(throws: ValidationError.futureDate) { try service.markRoutineDone(habitID: routine.id, on: tomorrow) }
        #expect(throws: ValidationError.futureDate) { try service.markRoutineNotDone(habitID: routine.id, on: tomorrow) }
        #expect(throws: ValidationError.futureDate) { try service.setNote(habitID: binary.id, on: tomorrow, note: "hi") }

        #expect((try service.toggleBinary(habitID: binary.id, on: yesterday)).deletedAt == nil)
        #expect(try service.checkIns(on: tomorrow).isEmpty)
    }

    @Test func zeroQuantityUpdatesDoNotRetombstoneCleanDeletedRow() throws {
        let store = try HabitoStore.makeContainer(appGroupID: "group.test.qtyclean", inMemory: true)
        let ctx = store.container.mainContext
        let t1 = Date(timeIntervalSince1970: 1_797_700_000)
        let t2 = t1.addingTimeInterval(60)
        let clock = TestClock(t1)
        let calendar = DayKey.isoCalendar(timeZone: utc)
        let today = DayKey.dayKey(for: t1, calendar: calendar)

        let repo = HabitRepository(context: ctx, clock: clock, deviceID: "dev-1")
        let service = CheckInService(context: ctx, clock: clock, deviceID: "dev-1") { calendar }
        let qty = try repo.createHabit(
            HabitDraft(name: "Water", kind: .quantity, quantityTarget: 500, quantityUnit: "ml", quantityIncrement: 250)
        )

        let row = try #require(try service.setQuantity(habitID: qty.id, on: today, add: 250))
        _ = try service.setQuantity(habitID: qty.id, on: today, exact: 0)
        row.updatedAt = t1
        row.deletedAt = t1
        row.modifiedByDeviceID = "remote-dev"
        row.isDirty = false
        try ctx.save()

        clock.current = t2
        #expect(try service.setQuantity(habitID: qty.id, on: today, add: -250) == nil)
        #expect(try service.setQuantity(habitID: qty.id, on: today, add: 0) == nil)
        #expect(try service.setQuantity(habitID: qty.id, on: today, exact: 0) == nil)
        #expect(row.deletedAt == t1)
        #expect(row.updatedAt == t1)
        #expect(row.modifiedByDeviceID == "remote-dev")
        #expect(!row.isDirty)
    }

    @Test func quantityAccumulationOverflowThrowsWithoutCorruptingStoredValue() throws {
        let store = try HabitoStore.makeContainer(appGroupID: "group.test.qtyoverflow", inMemory: true)
        let ctx = store.container.mainContext
        let t1 = Date(timeIntervalSince1970: 1_797_700_000)
        let clock = TestClock(t1)
        let calendar = DayKey.isoCalendar(timeZone: utc)
        let today = DayKey.dayKey(for: t1, calendar: calendar)

        let repo = HabitRepository(context: ctx, clock: clock, deviceID: "dev-1")
        let service = CheckInService(context: ctx, clock: clock, deviceID: "dev-1") { calendar }
        let qty = try repo.createHabit(
            HabitDraft(name: "Steps", kind: .quantity, quantityTarget: 10, quantityUnit: "x", quantityIncrement: 1)
        )

        let row = try #require(try service.setQuantity(habitID: qty.id, on: today, exact: .greatestFiniteMagnitude))
        #expect(throws: ValidationError.invalidQuantityValue) {
            try service.setQuantity(habitID: qty.id, on: today, add: .greatestFiniteMagnitude)
        }
        #expect(row.value == .greatestFiniteMagnitude)
        #expect(row.value?.isFinite == true)
    }
}
