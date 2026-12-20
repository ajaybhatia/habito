import Foundation
import Testing

struct ScheduleEngineTests {
    private let utc = TimeZone(identifier: "UTC")!

    @Test func evaluatesDailyWeekdaysAndTimesPerWeekDueRules() {
        let calendar = DayKey.isoCalendar(timeZone: utc)
        let monday = DayKey(year: 2026, month: 12, day: 14)
        let tuesday = DayKey(year: 2026, month: 12, day: 15)
        let sunday = DayKey(year: 2026, month: 12, day: 20)

        let daily = HabitSnapshot(id: UUID(), name: "Daily", kind: .binary, schedule: .daily)
        #expect(ScheduleEngine.isDue(habit: daily, on: monday, calendar: calendar))
        #expect(ScheduleEngine.isDue(habit: daily, on: sunday, calendar: calendar))

        let monWedFri = HabitSnapshot(id: UUID(), name: "MWF", kind: .binary, schedule: .weekdays([1, 3, 5]))
        #expect(ScheduleEngine.isDue(habit: monWedFri, on: monday, calendar: calendar))
        #expect(!ScheduleEngine.isDue(habit: monWedFri, on: tuesday, calendar: calendar))
        #expect(!ScheduleEngine.isDue(habit: monWedFri, on: sunday, calendar: calendar))

        let threePerWeek = HabitSnapshot(id: UUID(), name: "3x", kind: .binary, schedule: .timesPerWeek(3))
        #expect(ScheduleEngine.isDue(habit: threePerWeek, on: monday, calendar: calendar))
        #expect(ScheduleEngine.isDue(habit: threePerWeek, on: sunday, calendar: calendar))

        let deleted = HabitSnapshot(
            id: UUID(),
            name: "Deleted",
            kind: .binary,
            schedule: .daily,
            deletedAt: Date(timeIntervalSince1970: 100)
        )
        #expect(!ScheduleEngine.isDue(habit: deleted, on: monday, calendar: calendar))
    }

    @Test func computesWeeklyTargetAcrossMondayToSundayBoundary() {
        let calendar = DayKey.isoCalendar(timeZone: utc)
        let habitID = UUID()
        let habit = HabitSnapshot(id: habitID, name: "Run", kind: .binary, schedule: .timesPerWeek(3))

        // Week of 2026-12-14 (Mon) .. 2026-12-20 (Sun).
        let previousSunday = DayKey(year: 2026, month: 12, day: 13)
        let monday = DayKey(year: 2026, month: 12, day: 14)
        let wednesday = DayKey(year: 2026, month: 12, day: 16)
        let sunday = DayKey(year: 2026, month: 12, day: 20)
        let nextMonday = DayKey(year: 2026, month: 12, day: 21)

        func makeCheckIn(_ day: DayKey, deletedAt: Date? = nil) -> CheckInSnapshot {
            CheckInSnapshot(
                id: DeterministicID.habitCheckInID(habitID: habitID, dayKey: day),
                habitID: habitID,
                dayKey: day,
                state: .done,
                value: nil,
                note: nil,
                createdAt: Date(timeIntervalSince1970: 0),
                updatedAt: Date(timeIntervalSince1970: 0),
                deletedAt: deletedAt,
                isDirty: false,
                modifiedByDeviceID: "dev"
            )
        }

        let twoThisWeek = [
            makeCheckIn(previousSunday),
            makeCheckIn(monday),
            makeCheckIn(wednesday),
            makeCheckIn(sunday, deletedAt: Date(timeIntervalSince1970: 5)),
            makeCheckIn(nextMonday),
        ]
        #expect(ScheduleEngine.weeklyCompletedCount(habit: habit, checkIns: twoThisWeek, weekContaining: sunday, calendar: calendar) == 2)
        #expect(!ScheduleEngine.isWeeklyTargetMet(habit: habit, checkIns: twoThisWeek, weekContaining: sunday, calendar: calendar))

        let threeThisWeek = [
            makeCheckIn(monday),
            makeCheckIn(wednesday),
            makeCheckIn(sunday),
        ]
        #expect(ScheduleEngine.weeklyCompletedCount(habit: habit, checkIns: threeThisWeek, weekContaining: monday, calendar: calendar) == 3)
        #expect(ScheduleEngine.isWeeklyTargetMet(habit: habit, checkIns: threeThisWeek, weekContaining: monday, calendar: calendar))
    }

    @Test func evaluatesWeekdaysAcrossDSTTransitionsAndTimeZones() throws {
        let ny = try #require(TimeZone(identifier: "America/New_York"))
        let nyCal = DayKey.isoCalendar(timeZone: ny)
        let habit = HabitSnapshot(id: UUID(), name: "Sunday", kind: .binary, schedule: .weekdays([7]))

        // 2026-03-08 is US spring-forward Sunday; 2026-11-01 is fall-back Sunday.
        let springSunday = DayKey(year: 2026, month: 3, day: 8)
        let fallSunday = DayKey(year: 2026, month: 11, day: 1)
        let mondayAfterFall = fallSunday.addingDays(1, calendar: nyCal)
        #expect(ScheduleEngine.isDue(habit: habit, on: springSunday, calendar: nyCal))
        #expect(ScheduleEngine.isDue(habit: habit, on: fallSunday, calendar: nyCal))
        #expect(!ScheduleEngine.isDue(habit: habit, on: mondayAfterFall, calendar: nyCal))

        // Instant that is late Sunday UTC but already Monday in Asia/Kolkata (+05:30).
        let instant = Date(timeIntervalSince1970: 1_797_809_400) // 2026-12-20T23:30:00Z
        let ist = try #require(TimeZone(identifier: "Asia/Kolkata"))
        let istCal = DayKey.isoCalendar(timeZone: ist)
        #expect(DayKey.dayKey(for: instant, calendar: DayKey.isoCalendar(timeZone: utc)).rawValue == "2026-12-20")
        #expect(DayKey.dayKey(for: instant, calendar: istCal).rawValue == "2026-12-21")
        #expect(ScheduleEngine.isDue(habit: habit, on: DayKey.dayKey(for: instant, calendar: DayKey.isoCalendar(timeZone: utc)), calendar: DayKey.isoCalendar(timeZone: utc)))
        #expect(!ScheduleEngine.isDue(habit: habit, on: DayKey.dayKey(for: instant, calendar: istCal), calendar: istCal))
    }

    @Test func evaluatesCompletionForAllFourHabitKinds() {
        let day = DayKey(year: 2026, month: 12, day: 19)
        let now = Date(timeIntervalSince1970: 0)

        let quantityHabit = HabitSnapshot(
            id: UUID(),
            name: "Water",
            kind: .quantity,
            quantityTarget: 2000,
            quantityUnit: "ml",
            quantityIncrement: 250
        )
        let underTarget = CheckInSnapshot(
            id: UUID(), habitID: quantityHabit.id, dayKey: day, state: .done,
            value: 1750, note: nil, createdAt: now, updatedAt: now, deletedAt: nil, isDirty: false, modifiedByDeviceID: "d"
        )
        let atTarget = CheckInSnapshot(
            id: UUID(), habitID: quantityHabit.id, dayKey: day, state: .done,
            value: 2250, note: nil, createdAt: now, updatedAt: now, deletedAt: nil, isDirty: false, modifiedByDeviceID: "d"
        )
        #expect(!ScheduleEngine.isHabitCompleted(habit: quantityHabit, checkIns: [underTarget], on: day))
        #expect(ScheduleEngine.isHabitCompleted(habit: quantityHabit, checkIns: [atTarget], on: day))

        let quitHabit = HabitSnapshot(id: UUID(), name: "No Sugar", kind: .quit)
        let clean = CheckInSnapshot(
            id: UUID(), habitID: quitHabit.id, dayKey: day, state: .clean,
            value: nil, note: nil, createdAt: now, updatedAt: now, deletedAt: nil, isDirty: false, modifiedByDeviceID: "d"
        )
        let slipped = CheckInSnapshot(
            id: UUID(), habitID: quitHabit.id, dayKey: day, state: .slipped,
            value: nil, note: nil, createdAt: now, updatedAt: now, deletedAt: nil, isDirty: false, modifiedByDeviceID: "d"
        )
        #expect(ScheduleEngine.isHabitCompleted(habit: quitHabit, checkIns: [clean], on: day))
        #expect(!ScheduleEngine.isHabitCompleted(habit: quitHabit, checkIns: [slipped], on: day))
        #expect(ScheduleEngine.quitState(habitID: quitHabit.id, checkIns: [slipped], on: day) == .slipped)

        let routineHabit = HabitSnapshot(id: UUID(), name: "Morning", kind: .routine)
        let step1 = StepSnapshot(id: UUID(), habitID: routineHabit.id, title: "Stretch", sortOrder: 0, createdAt: now, updatedAt: now, deletedAt: nil, isDirty: false, modifiedByDeviceID: "d")
        let step2 = StepSnapshot(id: UUID(), habitID: routineHabit.id, title: "Breathe", sortOrder: 1, createdAt: now, updatedAt: now, deletedAt: nil, isDirty: false, modifiedByDeviceID: "d")
        let step1Done = StepCheckInSnapshot(id: UUID(), habitID: routineHabit.id, stepID: step1.id, dayKey: day, done: true, updatedAt: now, deletedAt: nil, isDirty: false, modifiedByDeviceID: "d")
        let step2Done = StepCheckInSnapshot(id: UUID(), habitID: routineHabit.id, stepID: step2.id, dayKey: day, done: true, updatedAt: now, deletedAt: nil, isDirty: false, modifiedByDeviceID: "d")
        #expect(!ScheduleEngine.isHabitCompleted(habit: routineHabit, steps: [step1, step2], checkIns: [], stepCheckIns: [step1Done], on: day))
        #expect(ScheduleEngine.isHabitCompleted(habit: routineHabit, steps: [step1, step2], checkIns: [], stepCheckIns: [step1Done, step2Done], on: day))
    }

    @Test func sortsDueHabitsBySortOrder() {
        let day = DayKey(year: 2026, month: 12, day: 19)
        let second = HabitSnapshot(id: UUID(), name: "B", kind: .binary, sortOrder: 2)
        let first = HabitSnapshot(id: UUID(), name: "A", kind: .binary, sortOrder: 0)
        let sorted = ScheduleEngine.dueHabits(from: [second, first], on: day)
        #expect(sorted.map(\.name) == ["A", "B"])
    }
}
