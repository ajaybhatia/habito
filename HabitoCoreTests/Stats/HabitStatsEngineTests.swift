import Foundation
import Testing

struct HabitStatsEngineTests {
    private let utc = TimeZone(identifier: "UTC")!
    private let epoch = Date(timeIntervalSince1970: 0)

    private func makeCheckIn(
        habitID: UUID,
        day: DayKey,
        state: CheckInState = .done,
        value: Double? = nil,
        deletedAt: Date? = nil
    ) -> CheckInSnapshot {
        CheckInSnapshot(
            id: UUID(),
            habitID: habitID,
            dayKey: day,
            state: state,
            value: value,
            note: nil,
            createdAt: epoch,
            updatedAt: epoch,
            deletedAt: deletedAt,
            isDirty: false,
            modifiedByDeviceID: "test"
        )
    }

    private func makeStep(habitID: UUID, title: String, sortOrder: Int = 0, deletedAt: Date? = nil) -> StepSnapshot {
        StepSnapshot(
            id: UUID(),
            habitID: habitID,
            title: title,
            sortOrder: sortOrder,
            createdAt: epoch,
            updatedAt: epoch,
            deletedAt: deletedAt,
            isDirty: false,
            modifiedByDeviceID: "test"
        )
    }

    private func makeStepCheckIn(
        habitID: UUID,
        stepID: UUID,
        day: DayKey,
        done: Bool = true,
        deletedAt: Date? = nil
    ) -> StepCheckInSnapshot {
        StepCheckInSnapshot(
            id: UUID(),
            habitID: habitID,
            stepID: stepID,
            dayKey: day,
            done: done,
            updatedAt: epoch,
            deletedAt: deletedAt,
            isDirty: false,
            modifiedByDeviceID: "test"
        )
    }

    // MARK: - AC-7.1 Daily habits

    @Test func dailyHabitEmptyHistoryHasZeroStreaksAndFullDueDenominators() {
        let cal = DayKey.isoCalendar(timeZone: utc)
        let today = DayKey(year: 2026, month: 12, day: 20)
        let habit = HabitSnapshot(id: UUID(), name: "Read", kind: .binary, schedule: .daily)

        let stats = HabitStatsEngine.stats(for: habit, checkIns: [], today: today)

        #expect(stats.currentStreak == 0)
        #expect(stats.bestStreak == 0)
        #expect(stats.streakUnit == .days)
        #expect(stats.isCompletedToday == false)
        #expect(stats.rate7 == CompletionRate(completed: 0, due: 7))
        #expect(stats.rate7.fraction == 0.0)
        #expect(stats.rate30 == CompletionRate(completed: 0, due: 30))
        #expect(stats.rate30.fraction == 0.0)
        #expect(stats.last30Days.count == 30)
        #expect(stats.last30Days.first?.dayKey == today.addingDays(-29, calendar: cal))
        #expect(stats.last30Days.last?.dayKey == today)
        #expect(stats.last30Days.last?.status == .pending)
        #expect(stats.last30Days.dropLast().allSatisfy { $0.status == .missed })
    }

    @Test func dailyHabitCountsCurrentStreakEndingTodayOrYesterdayAndPreservesBest() {
        let cal = DayKey.isoCalendar(timeZone: utc)
        let today = DayKey(year: 2026, month: 12, day: 20)
        let habit = HabitSnapshot(id: UUID(), name: "Meditate", kind: .binary, schedule: .daily)

        // Past 5-day run (days -14 ... -10), gap, then yesterday and day before (-2, -1).
        var checkIns = (-14 ... -10).map { makeCheckIn(habitID: habit.id, day: today.addingDays($0, calendar: cal)) }
        checkIns.append(makeCheckIn(habitID: habit.id, day: today.addingDays(-2, calendar: cal)))
        checkIns.append(makeCheckIn(habitID: habit.id, day: today.addingDays(-1, calendar: cal)))
        // Ignored rows: deleted check-in on -3 and future check-in on +1.
        checkIns.append(makeCheckIn(habitID: habit.id, day: today.addingDays(-3, calendar: cal), deletedAt: Date(timeIntervalSince1970: 5)))
        checkIns.append(makeCheckIn(habitID: habit.id, day: today.addingDays(1, calendar: cal)))

        let graceStats = HabitStatsEngine.stats(for: habit, checkIns: checkIns, today: today)
        #expect(graceStats.isCompletedToday == false)
        #expect(graceStats.currentStreak == 2)
        #expect(graceStats.bestStreak == 5)
        #expect(graceStats.rate7 == CompletionRate(completed: 2, due: 7))
        #expect(graceStats.rate30 == CompletionRate(completed: 7, due: 30))
        #expect(graceStats.last30Days.last?.status == .pending)

        // Completing today extends current streak to 3.
        checkIns.append(makeCheckIn(habitID: habit.id, day: today))
        let doneTodayStats = HabitStatsEngine.stats(for: habit, checkIns: checkIns, today: today)
        #expect(doneTodayStats.isCompletedToday == true)
        #expect(doneTodayStats.currentStreak == 3)
        #expect(doneTodayStats.bestStreak == 5)
        #expect(doneTodayStats.rate7 == CompletionRate(completed: 3, due: 7))
        #expect(doneTodayStats.rate30 == CompletionRate(completed: 8, due: 30))
        #expect(doneTodayStats.last30Days.last?.status == .completed)

        // Missing yesterday resets current streak to 0 when today is incomplete.
        let missedYesterday = checkIns.filter { $0.dayKey != today && $0.dayKey != today.addingDays(-1, calendar: cal) }
        let brokenStats = HabitStatsEngine.stats(for: habit, checkIns: missedYesterday, today: today)
        #expect(brokenStats.currentStreak == 0)
        #expect(brokenStats.bestStreak == 5)
    }

    // MARK: - AC-7.2 Specific-weekday habits

    @Test func weekdayHabitIgnoresUnscheduledDaysInStreaksRatesAndGrid() {
        // 2026-12-20 is Sunday; Mon/Wed/Fri = [1, 3, 5].
        let sunday = DayKey(year: 2026, month: 12, day: 20)
        let habit = HabitSnapshot(id: UUID(), name: "Lift", kind: .binary, schedule: .weekdays([1, 3, 5]))

        let checkIns = [
            // Prior week Mon/Wed/Fri
            makeCheckIn(habitID: habit.id, day: DayKey(year: 2026, month: 12, day: 7)),
            makeCheckIn(habitID: habit.id, day: DayKey(year: 2026, month: 12, day: 9)),
            makeCheckIn(habitID: habit.id, day: DayKey(year: 2026, month: 12, day: 11)),
            // Current week Mon/Wed/Fri
            makeCheckIn(habitID: habit.id, day: DayKey(year: 2026, month: 12, day: 14)),
            makeCheckIn(habitID: habit.id, day: DayKey(year: 2026, month: 12, day: 16)),
            makeCheckIn(habitID: habit.id, day: DayKey(year: 2026, month: 12, day: 18)),
            // Extra unscheduled Saturday check-in must neither extend streak nor raise rate.
            makeCheckIn(habitID: habit.id, day: DayKey(year: 2026, month: 12, day: 19)),
        ]

        let stats = HabitStatsEngine.stats(for: habit, checkIns: checkIns, today: sunday)
        #expect(stats.currentStreak == 6)
        #expect(stats.bestStreak == 6)
        #expect(stats.streakUnit == .days)
        // 7-day window: Mon Dec 14 .. Sun Dec 20 has 3 MWF days.
        #expect(stats.rate7 == CompletionRate(completed: 3, due: 3))
        #expect(stats.last30Days.last?.status == .notDue) // Sunday
        let saturdayCell = stats.last30Days.first { $0.dayKey == DayKey(year: 2026, month: 12, day: 19) }
        #expect(saturdayCell?.status == .notDue)
        let fridayCell = stats.last30Days.first { $0.dayKey == DayKey(year: 2026, month: 12, day: 18) }
        #expect(fridayCell?.status == .completed)

        // On scheduled Monday Dec 21 with today still incomplete, grace preserves streak of 6.
        let monday = DayKey(year: 2026, month: 12, day: 21)
        let mondayStats = HabitStatsEngine.stats(for: habit, checkIns: checkIns, today: monday)
        #expect(mondayStats.currentStreak == 6)
        #expect(mondayStats.bestStreak == 6)
        #expect(mondayStats.last30Days.last?.status == .pending)
        // Today (Monday Dec 21) counts as due in rate7 [Dec 15 .. Dec 21]: Wed/Fri/Mon = 3 due, 2 completed.
        #expect(mondayStats.rate7 == CompletionRate(completed: 2, due: 3))

        // On Wednesday Dec 23 after missing Monday Dec 21, current streak resets to 0.
        let wednesday = DayKey(year: 2026, month: 12, day: 23)
        let wedStats = HabitStatsEngine.stats(for: habit, checkIns: checkIns, today: wednesday)
        #expect(wedStats.currentStreak == 0)
        #expect(wedStats.bestStreak == 6)
    }

    @Test func weekdayHabitWithEmptyScheduleYieldsNilRatesAndZeroStreaks() {
        let today = DayKey(year: 2026, month: 12, day: 20)
        let habit = HabitSnapshot(id: UUID(), name: "Empty", kind: .binary, schedule: .weekdays([]))

        let stats = HabitStatsEngine.stats(for: habit, checkIns: [makeCheckIn(habitID: habit.id, day: today)], today: today)
        #expect(stats.currentStreak == 0)
        #expect(stats.bestStreak == 0)
        #expect(stats.rate7 == CompletionRate(completed: 0, due: 0))
        #expect(stats.rate7.fraction == nil)
        #expect(stats.rate30 == CompletionRate(completed: 0, due: 0))
        #expect(stats.rate30.fraction == nil)
        #expect(stats.last30Days.allSatisfy { $0.status == .notDue })
    }

    // MARK: - AC-7.3 X-times-per-week habits

    @Test func timesPerWeekHabitTracksMondayToSundayStreaksAndRates() {
        let habit = HabitSnapshot(id: UUID(), name: "Run", kind: .binary, schedule: .timesPerWeek(2))

        // Weeks:
        // W-3: Mon 2026-11-30 .. Sun 2026-12-06 -> 2 check-ins (met)
        // W-2: Mon 2026-12-07 .. Sun 2026-12-13 -> 2 check-ins (met)
        // W-1 (current as of Sun 2026-12-20): Mon 2026-12-14 .. Sun 2026-12-20 -> 1 check-in (not yet met)
        var checkIns = [
            makeCheckIn(habitID: habit.id, day: DayKey(year: 2026, month: 11, day: 30)),
            makeCheckIn(habitID: habit.id, day: DayKey(year: 2026, month: 12, day: 6)),
            makeCheckIn(habitID: habit.id, day: DayKey(year: 2026, month: 12, day: 8)),
            makeCheckIn(habitID: habit.id, day: DayKey(year: 2026, month: 12, day: 12)),
            makeCheckIn(habitID: habit.id, day: DayKey(year: 2026, month: 12, day: 15)),
        ]
        // Historical 3-week streak broken by an empty week (2026-11-23).
        checkIns.append(contentsOf: [
            makeCheckIn(habitID: habit.id, day: DayKey(year: 2026, month: 11, day: 2)),
            makeCheckIn(habitID: habit.id, day: DayKey(year: 2026, month: 11, day: 3)),
            makeCheckIn(habitID: habit.id, day: DayKey(year: 2026, month: 11, day: 9)),
            makeCheckIn(habitID: habit.id, day: DayKey(year: 2026, month: 11, day: 10)),
            makeCheckIn(habitID: habit.id, day: DayKey(year: 2026, month: 11, day: 16)),
            makeCheckIn(habitID: habit.id, day: DayKey(year: 2026, month: 11, day: 17)),
        ])

        let sunday = DayKey(year: 2026, month: 12, day: 20)
        let inProgressStats = HabitStatsEngine.stats(for: habit, checkIns: checkIns, today: sunday)
        #expect(inProgressStats.streakUnit == .weeks)
        // Current week not yet met -> preserves completed prior 2-week streak without extending it.
        #expect(inProgressStats.currentStreak == 2)
        #expect(inProgressStats.bestStreak == 3)
        // 7-day window [Dec 14 .. Dec 20]: 1 Monday (Dec 14), not met -> 0/1.
        #expect(inProgressStats.rate7 == CompletionRate(completed: 0, due: 1))
        // 30-day window [Nov 21 .. Dec 20]: Mondays are Nov 23, Nov 30, Dec 7, Dec 14 (4 Mondays); 2 met -> 2/4.
        #expect(inProgressStats.rate30 == CompletionRate(completed: 2, due: 4))
        // Uncompleted day in current unfinished week is pending; in completed past week is notDue; in missed past week is missed.
        #expect(inProgressStats.last30Days.first { $0.dayKey == DayKey(year: 2026, month: 12, day: 20) }?.status == .pending)
        #expect(inProgressStats.last30Days.first { $0.dayKey == DayKey(year: 2026, month: 12, day: 9) }?.status == .notDue)
        #expect(inProgressStats.last30Days.first { $0.dayKey == DayKey(year: 2026, month: 11, day: 25) }?.status == .missed)

        // Meeting current week target on Sunday extends streak to 3.
        checkIns.append(makeCheckIn(habitID: habit.id, day: sunday))
        let metStats = HabitStatsEngine.stats(for: habit, checkIns: checkIns, today: sunday)
        #expect(metStats.currentStreak == 3)
        #expect(metStats.bestStreak == 3)
        #expect(metStats.rate7 == CompletionRate(completed: 1, due: 1))
        #expect(metStats.rate30 == CompletionRate(completed: 3, due: 4))

        // On Monday Dec 21, 30-day window [Nov 22 .. Dec 21] contains 5 Mondays (Nov 23 .. Dec 21).
        let monday = DayKey(year: 2026, month: 12, day: 21)
        let mondayStats = HabitStatsEngine.stats(for: habit, checkIns: checkIns, today: monday)
        #expect(mondayStats.currentStreak == 3) // new week in progress preserves 3
        #expect(mondayStats.rate30 == CompletionRate(completed: 3, due: 5))
    }

    // MARK: - AC-7.4 Quit habits

    @Test func quitHabitBreaksOnSlipOrUnmarkedPastDayAndAllowsUnmarkedTodayGrace() {
        let cal = DayKey.isoCalendar(timeZone: utc)
        let today = DayKey(year: 2026, month: 12, day: 20)
        let habit = HabitSnapshot(id: UUID(), name: "No Sugar", kind: .quit, schedule: .daily)

        // Past clean run of 4 days (-10..-7), slip on -6, unmarked -5..-4, clean -3..-1, unmarked today.
        var checkIns = (-10 ... -7).map { makeCheckIn(habitID: habit.id, day: today.addingDays($0, calendar: cal), state: .clean) }
        checkIns.append(makeCheckIn(habitID: habit.id, day: today.addingDays(-6, calendar: cal), state: .slipped))
        checkIns.append(contentsOf: (-3 ... -1).map { makeCheckIn(habitID: habit.id, day: today.addingDays($0, calendar: cal), state: .clean) })

        let graceStats = HabitStatsEngine.stats(for: habit, checkIns: checkIns, today: today)
        #expect(graceStats.currentStreak == 3)
        #expect(graceStats.bestStreak == 4)
        #expect(graceStats.rate7 == CompletionRate(completed: 3, due: 7))
        #expect(graceStats.last30Days.last?.status == .pending)
        #expect(graceStats.last30Days.first { $0.dayKey == today.addingDays(-6, calendar: cal) }?.status == .slipped)
        #expect(graceStats.last30Days.first { $0.dayKey == today.addingDays(-5, calendar: cal) }?.status == .missed)

        // Slipping today immediately resets current streak to 0.
        var slippedToday = checkIns
        slippedToday.append(makeCheckIn(habitID: habit.id, day: today, state: .slipped))
        let slipStats = HabitStatsEngine.stats(for: habit, checkIns: slippedToday, today: today)
        #expect(slipStats.currentStreak == 0)
        #expect(slipStats.bestStreak == 4)
        #expect(slipStats.last30Days.last?.status == .slipped)

        // Unmarked yesterday breaks current streak even when today is unmarked.
        let unmarkedYesterday = checkIns.filter { $0.dayKey != today.addingDays(-1, calendar: cal) }
        let gapStats = HabitStatsEngine.stats(for: habit, checkIns: unmarkedYesterday, today: today)
        #expect(gapStats.currentStreak == 0)
        #expect(gapStats.bestStreak == 4)

        // Clean today extends current streak to 4 and matches best.
        var cleanToday = checkIns
        cleanToday.append(makeCheckIn(habitID: habit.id, day: today, state: .clean))
        let cleanStats = HabitStatsEngine.stats(for: habit, checkIns: cleanToday, today: today)
        #expect(cleanStats.currentStreak == 4)
        #expect(cleanStats.bestStreak == 4)
        #expect(cleanStats.isCompletedToday == true)
    }

    // MARK: - AC-7.5 Completion predicates & parity with ScheduleEngine

    @Test func completionPredicatesMatchScheduleEngineAcrossAllKinds() {
        let cal = DayKey.isoCalendar(timeZone: utc)
        let today = DayKey(year: 2026, month: 12, day: 20)

        let binary = HabitSnapshot(id: UUID(), name: "Binary", kind: .binary)
        let quantity = HabitSnapshot(id: UUID(), name: "Water", kind: .quantity, quantityTarget: 2000, quantityUnit: "ml", quantityIncrement: 250)
        let quit = HabitSnapshot(id: UUID(), name: "Quit", kind: .quit)
        let routine = HabitSnapshot(id: UUID(), name: "Routine", kind: .routine)
        let s1 = makeStep(habitID: routine.id, title: "Stretch", sortOrder: 0)
        let s2 = makeStep(habitID: routine.id, title: "Journal", sortOrder: 1)
        let deletedStep = makeStep(habitID: routine.id, title: "Old", sortOrder: 2, deletedAt: Date(timeIntervalSince1970: 1))

        let checkIns = [
            makeCheckIn(habitID: binary.id, day: today, state: .done),
            makeCheckIn(habitID: quantity.id, day: today, state: .done, value: 2000),
            makeCheckIn(habitID: quantity.id, day: today.addingDays(-1, calendar: cal), state: .done, value: 1999),
            makeCheckIn(habitID: quit.id, day: today, state: .clean),
            makeCheckIn(habitID: quit.id, day: today.addingDays(-1, calendar: cal), state: .slipped),
        ]
        let stepCheckIns = [
            makeStepCheckIn(habitID: routine.id, stepID: s1.id, day: today, done: true),
            makeStepCheckIn(habitID: routine.id, stepID: s2.id, day: today, done: true),
            makeStepCheckIn(habitID: routine.id, stepID: s1.id, day: today.addingDays(-1, calendar: cal), done: true),
            makeStepCheckIn(habitID: routine.id, stepID: s2.id, day: today.addingDays(-1, calendar: cal), done: false),
        ]

        for habit in [binary, quantity, quit, routine] {
            let steps = habit.id == routine.id ? [s1, s2, deletedStep] : []
            let stats = HabitStatsEngine.stats(for: habit, steps: steps, checkIns: checkIns, stepCheckIns: stepCheckIns, today: today)
            for offset in -2 ... 0 {
                let day = today.addingDays(offset, calendar: cal)
                let expected = ScheduleEngine.isHabitCompleted(habit: habit, steps: steps, checkIns: checkIns, stepCheckIns: stepCheckIns, on: day)
                let cellStatus = stats.last30Days.first { $0.dayKey == day }?.status
                #expect((cellStatus == .completed) == expected)
            }
        }

        // Routine with zero active steps is never completed.
        let emptyRoutineStats = HabitStatsEngine.stats(
            for: routine,
            steps: [deletedStep],
            checkIns: [],
            stepCheckIns: stepCheckIns,
            today: today
        )
        #expect(emptyRoutineStats.currentStreak == 0)
        #expect(emptyRoutineStats.isCompletedToday == false)

        // Quantity with missing value (nil) is incomplete.
        let nilQuantity = [makeCheckIn(habitID: quantity.id, day: today, state: .done, value: nil)]
        #expect(!HabitStatsEngine.stats(for: quantity, checkIns: nilQuantity, today: today).isCompletedToday)
    }

    // MARK: - AC-7.8 Re-evaluation after edits

    @Test func reevaluatesHistoryWhenScheduleTargetOrStepsChange() {
        let cal = DayKey.isoCalendar(timeZone: utc)
        let today = DayKey(year: 2026, month: 12, day: 20)

        // Target change on quantity habit
        let waterID = UUID()
        let waterCheckIns = [
            makeCheckIn(habitID: waterID, day: today.addingDays(-2, calendar: cal), value: 2000),
            makeCheckIn(habitID: waterID, day: today.addingDays(-1, calendar: cal), value: 1500),
            makeCheckIn(habitID: waterID, day: today, value: 2000),
        ]
        let water1500 = HabitSnapshot(id: waterID, name: "Water", kind: .quantity, quantityTarget: 1500, quantityUnit: "ml", quantityIncrement: 250)
        let water2000 = HabitSnapshot(id: waterID, name: "Water", kind: .quantity, quantityTarget: 2000, quantityUnit: "ml", quantityIncrement: 250)
        #expect(HabitStatsEngine.stats(for: water1500, checkIns: waterCheckIns, today: today).currentStreak == 3)
        #expect(HabitStatsEngine.stats(for: water2000, checkIns: waterCheckIns, today: today).currentStreak == 1)

        // Schedule change on binary habit
        let runID = UUID()
        let runCheckIns = [
            makeCheckIn(habitID: runID, day: DayKey(year: 2026, month: 12, day: 14)), // Mon
            makeCheckIn(habitID: runID, day: DayKey(year: 2026, month: 12, day: 16)), // Wed
            makeCheckIn(habitID: runID, day: DayKey(year: 2026, month: 12, day: 18)), // Fri
        ]
        let dailyRun = HabitSnapshot(id: runID, name: "Run", kind: .binary, schedule: .daily)
        let mwfRun = HabitSnapshot(id: runID, name: "Run", kind: .binary, schedule: .weekdays([1, 3, 5]))
        #expect(HabitStatsEngine.stats(for: dailyRun, checkIns: runCheckIns, today: today).currentStreak == 0)
        #expect(HabitStatsEngine.stats(for: mwfRun, checkIns: runCheckIns, today: today).currentStreak == 3)

        // Adding a step to a routine invalidates prior full completion until that step is done.
        let routine = HabitSnapshot(id: UUID(), name: "Morning", kind: .routine)
        let s1 = makeStep(habitID: routine.id, title: "S1")
        let s2 = makeStep(habitID: routine.id, title: "S2")
        let s1Done = [makeStepCheckIn(habitID: routine.id, stepID: s1.id, day: today, done: true)]
        #expect(HabitStatsEngine.stats(for: routine, steps: [s1], checkIns: [], stepCheckIns: s1Done, today: today).currentStreak == 1)
        #expect(HabitStatsEngine.stats(for: routine, steps: [s1, s2], checkIns: [], stepCheckIns: s1Done, today: today).currentStreak == 0)
    }

    // MARK: - Calendar day status, day progress, group progress

    @Test func computesCalendarDayStatusDayProgressAndGroupProgress() {
        let cal = DayKey.isoCalendar(timeZone: utc)
        let sunday = DayKey(year: 2026, month: 12, day: 20)
        let monday = DayKey(year: 2026, month: 12, day: 21)
        let healthGroup = UUID()
        let emptyGroup = UUID()
        let weekdayGroup = UUID()

        let h1 = HabitSnapshot(id: UUID(), name: "Water", kind: .quantity, quantityTarget: 1000, quantityUnit: "ml", quantityIncrement: 250, groupID: healthGroup)
        let h2 = HabitSnapshot(id: UUID(), name: "Read", kind: .binary, schedule: .weekdays([1, 7]), groupID: weekdayGroup)
        let h3 = HabitSnapshot(id: UUID(), name: "Quit", kind: .quit, groupID: healthGroup)
        let deleted = HabitSnapshot(id: UUID(), name: "Deleted", kind: .binary, groupID: healthGroup, deletedAt: Date(timeIntervalSince1970: 1))

        let habits = [h1, h2, h3, deleted]
        let allCheckIns = [
            makeCheckIn(habitID: h1.id, day: sunday, value: 1000),
            makeCheckIn(habitID: h2.id, day: sunday, state: .done),
            makeCheckIn(habitID: h3.id, day: sunday, state: .clean),
            // Duplicate quantity check-in on Monday: first row has nil value (0), second has 1000 -> must stay incomplete.
            makeCheckIn(habitID: h1.id, day: monday, value: nil),
            makeCheckIn(habitID: h1.id, day: monday, value: 1000),
        ]

        // Sunday: all 3 active due habits done.
        #expect(HabitStatsEngine.dayProgress(habits: habits, checkIns: allCheckIns, on: sunday, calendar: cal) == ProgressCount(done: 3, total: 3))
        #expect(HabitStatsEngine.calendarDayStatus(habits: habits, checkIns: allCheckIns, on: sunday, calendar: cal) == .allDone)
        #expect(HabitStatsEngine.groupProgress(groupID: healthGroup, habits: habits, checkIns: allCheckIns, on: sunday, calendar: cal) == ProgressCount(done: 2, total: 2))
        #expect(HabitStatsEngine.groupProgress(groupID: emptyGroup, habits: habits, checkIns: allCheckIns, on: sunday, calendar: cal) == nil)

        // Monday: none done (first quantity row has nil value).
        #expect(HabitStatsEngine.dayProgress(habits: habits, checkIns: allCheckIns, on: monday, calendar: cal) == ProgressCount(done: 0, total: 3))
        #expect(HabitStatsEngine.calendarDayStatus(habits: habits, checkIns: allCheckIns, on: monday, calendar: cal) == .noneDone)

        // Some done when only h2 is checked in on Monday.
        let partial = [makeCheckIn(habitID: h2.id, day: monday, state: .done)]
        #expect(HabitStatsEngine.calendarDayStatus(habits: habits, checkIns: partial, on: monday, calendar: cal) == .someDone)

        // Nothing due on Tuesday for weekday-only habit.
        let tuesday = DayKey(year: 2026, month: 12, day: 22)
        #expect(HabitStatsEngine.calendarDayStatus(habits: [h2], checkIns: [], on: tuesday, calendar: cal) == .nothingDue)
        #expect(HabitStatsEngine.groupProgress(groupID: weekdayGroup, habits: [h2], checkIns: [], on: tuesday, calendar: cal) == nil)
    }

    @Test func dayStatusMatchesLast30DaysAndWorksOutsideWindow() {
        let cal = DayKey.isoCalendar(timeZone: utc)
        let today = DayKey(year: 2026, month: 12, day: 20)
        let habit = HabitSnapshot(id: UUID(), name: "Walk", kind: .binary, schedule: .daily)
        let oldDay = today.addingDays(-45, calendar: cal)
        let futureDay = today.addingDays(1, calendar: cal)
        let checkIns = [
            makeCheckIn(habitID: habit.id, day: oldDay),
            makeCheckIn(habitID: habit.id, day: today.addingDays(-1, calendar: cal)),
        ]

        let stats = HabitStatsEngine.stats(for: habit, checkIns: checkIns, today: today)
        for cell in stats.last30Days {
            let single = HabitStatsEngine.dayStatus(for: habit, checkIns: checkIns, on: cell.dayKey, today: today, calendar: cal)
            #expect(single == cell.status)
        }
        #expect(HabitStatsEngine.dayStatus(for: habit, checkIns: checkIns, on: oldDay, today: today, calendar: cal) == .completed)
        #expect(HabitStatsEngine.dayStatus(for: habit, checkIns: checkIns, on: oldDay.addingDays(-1, calendar: cal), today: today, calendar: cal) == .missed)
        #expect(HabitStatsEngine.dayStatus(for: habit, checkIns: checkIns, on: futureDay, today: today, calendar: cal) == .notDue)
    }

    // MARK: - DST and time zones

    @Test func handlesDSTTransitionsAndLocalTimeZoneBoundaries() throws {
        let ny = try #require(TimeZone(identifier: "America/New_York"))
        let nyCal = DayKey.isoCalendar(timeZone: ny)
        let habit = HabitSnapshot(id: UUID(), name: "Journal", kind: .binary, schedule: .daily)

        // Spring forward (2026-03-08) and fall back (2026-11-01) must not break consecutive streaks.
        let springStart = DayKey(year: 2026, month: 3, day: 7)
        let springDays = (0...2).map { springStart.addingDays($0, calendar: nyCal) }
        let springStats = HabitStatsEngine.stats(
            for: habit,
            checkIns: springDays.map { makeCheckIn(habitID: habit.id, day: $0) },
            today: springDays[2]
        )
        #expect(springStats.currentStreak == 3)
        #expect(springStats.bestStreak == 3)

        let fallStart = DayKey(year: 2026, month: 10, day: 31)
        let fallDays = (0...2).map { fallStart.addingDays($0, calendar: nyCal) }
        let fallStats = HabitStatsEngine.stats(
            for: habit,
            checkIns: fallDays.map { makeCheckIn(habitID: habit.id, day: $0) },
            today: fallDays[2]
        )
        #expect(fallStats.currentStreak == 3)
        #expect(fallStats.bestStreak == 3)

        // 2026-12-20T23:30:00Z is Sunday in UTC but Monday 2026-12-21 in Asia/Kolkata (+05:30).
        let instant = Date(timeIntervalSince1970: 1_797_809_400)
        let utcCal = DayKey.isoCalendar(timeZone: utc)
        let istCal = DayKey.isoCalendar(timeZone: try #require(TimeZone(identifier: "Asia/Kolkata")))
        let weekly = HabitSnapshot(id: UUID(), name: "Swim", kind: .binary, schedule: .timesPerWeek(2))
        let weeklyChecks = [
            makeCheckIn(habitID: weekly.id, day: DayKey(year: 2026, month: 12, day: 14)),
            makeCheckIn(habitID: weekly.id, day: DayKey(year: 2026, month: 12, day: 20)),
        ]
        // UTC evaluates on Sunday Dec 20 (week of Dec 14, 4 Mondays in 30d window); IST on Monday Dec 21 (week of Dec 21, 5 Mondays).
        let utcStats = HabitStatsEngine.stats(for: weekly, checkIns: weeklyChecks, today: DayKey.dayKey(for: instant, calendar: utcCal))
        let istStats = HabitStatsEngine.stats(for: weekly, checkIns: weeklyChecks, today: DayKey.dayKey(for: instant, calendar: istCal))
        #expect(utcStats.rate30 == CompletionRate(completed: 1, due: 4))
        #expect(istStats.rate30 == CompletionRate(completed: 1, due: 5))
    }

    // MARK: - Review edge cases

    @Test func clampsRollingWindowAtMinimumValidDayKey() {
        let habit = HabitSnapshot(id: UUID(), name: "Ancient", kind: .binary, schedule: .daily)
        let jan1 = DayKey(year: 1, month: 1, day: 1)
        let jan10 = DayKey(year: 1, month: 1, day: 10)
        let checkIns = [makeCheckIn(habitID: habit.id, day: jan1)]

        let day1Stats = HabitStatsEngine.stats(for: habit, checkIns: checkIns, today: jan1)
        #expect(day1Stats.last30Days.count == 1)
        #expect(day1Stats.last30Days.first == HabitDayCell(dayKey: jan1, status: .completed))
        #expect(day1Stats.rate7 == CompletionRate(completed: 1, due: 1))
        #expect(day1Stats.rate30 == CompletionRate(completed: 1, due: 1))
        #expect(day1Stats.currentStreak == 1)

        let day10Stats = HabitStatsEngine.stats(for: habit, checkIns: checkIns, today: jan10)
        #expect(day10Stats.last30Days.count == 10)
        #expect(day10Stats.last30Days.first?.dayKey == jan1)
        #expect(day10Stats.last30Days.last?.dayKey == jan10)
        #expect(day10Stats.rate7 == CompletionRate(completed: 0, due: 7))
        #expect(day10Stats.rate30 == CompletionRate(completed: 1, due: 10))
    }

    @Test func timesPerWeekZeroTargetReturnsNotDueInBothStatsAndDayStatus() {
        let cal = DayKey.isoCalendar(timeZone: utc)
        let today = DayKey(year: 2026, month: 12, day: 20)
        let habit = HabitSnapshot(id: UUID(), name: "Zero", kind: .binary, schedule: .timesPerWeek(0))
        let checkIns = [makeCheckIn(habitID: habit.id, day: today, state: .done)]

        let stats = HabitStatsEngine.stats(for: habit, checkIns: checkIns, today: today)
        #expect(stats.last30Days.allSatisfy { $0.status == .notDue })
        #expect(HabitStatsEngine.dayStatus(for: habit, checkIns: checkIns, on: today, today: today, calendar: cal) == .notDue)
    }

    @Test func duplicateActiveQuitRowsUseFirstRowConsistentlyAcrossAllAPIs() {
        let cal = DayKey.isoCalendar(timeZone: utc)
        let today = DayKey(year: 2026, month: 12, day: 20)
        let habit = HabitSnapshot(id: UUID(), name: "No Sugar", kind: .quit, schedule: .daily)
        let duplicateRows = [
            makeCheckIn(habitID: habit.id, day: today, state: .slipped),
            makeCheckIn(habitID: habit.id, day: today, state: .clean),
        ]

        let stats = HabitStatsEngine.stats(for: habit, checkIns: duplicateRows, today: today)
        #expect(stats.isCompletedToday == false)
        #expect(stats.currentStreak == 0)
        #expect(stats.last30Days.last?.status == .slipped)
        #expect(HabitStatsEngine.dayStatus(for: habit, checkIns: duplicateRows, on: today, today: today, calendar: cal) == .slipped)
        #expect(HabitStatsEngine.dayProgress(habits: [habit], checkIns: duplicateRows, on: today, calendar: cal) == ProgressCount(done: 0, total: 1))
        #expect(HabitStatsEngine.calendarDayStatus(habits: [habit], checkIns: duplicateRows, on: today, calendar: cal) == .noneDone)
    }

    @Test func weekdayHabitIsCompletedTodayIsFalseForUnscheduledDayCheckIn() {
        // 2026-12-20 is Sunday; habit is scheduled Mon/Wed/Fri.
        let sunday = DayKey(year: 2026, month: 12, day: 20)
        let habit = HabitSnapshot(id: UUID(), name: "Lift", kind: .binary, schedule: .weekdays([1, 3, 5]))
        let checkIns = [makeCheckIn(habitID: habit.id, day: sunday, state: .done)]

        let stats = HabitStatsEngine.stats(for: habit, checkIns: checkIns, today: sunday)
        #expect(stats.isCompletedToday == false)
        #expect(stats.last30Days.last?.status == .notDue)
        #expect(stats.currentStreak == 0)
    }
}
