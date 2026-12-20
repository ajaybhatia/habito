import Foundation

nonisolated enum HabitDayStatus: Sendable, Equatable {
    case completed
    case slipped
    case missed
    case notDue
    case pending
}

nonisolated enum CalendarDayStatus: Sendable, Equatable {
    case allDone
    case someDone
    case noneDone
    case nothingDue
}

nonisolated enum StreakUnit: Sendable, Equatable {
    case days
    case weeks
}

nonisolated struct CompletionRate: Sendable, Equatable {
    let completed: Int
    let due: Int

    var fraction: Double? {
        guard due > 0 else { return nil }
        return Double(completed) / Double(due)
    }
}

nonisolated struct ProgressCount: Sendable, Equatable {
    let done: Int
    let total: Int

    var fraction: Double? {
        guard total > 0 else { return nil }
        return Double(done) / Double(total)
    }
}

nonisolated struct HabitDayCell: Sendable, Equatable, Identifiable {
    let dayKey: DayKey
    let status: HabitDayStatus

    var id: DayKey { dayKey }
}

nonisolated struct HabitStats: Sendable, Equatable {
    let currentStreak: Int
    let bestStreak: Int
    let streakUnit: StreakUnit
    let rate7: CompletionRate
    let rate30: CompletionRate
    let last30Days: [HabitDayCell]
    let isCompletedToday: Bool
}

nonisolated enum HabitStatsEngine {
    static func stats(
        for habit: HabitSnapshot,
        steps: [StepSnapshot] = [],
        checkIns: [CheckInSnapshot],
        stepCheckIns: [StepCheckInSnapshot] = [],
        today: DayKey,
        calendar: Calendar = DayKey.isoCalendar()
    ) -> HabitStats {
        let _ = calendar // DayKey is already a local Gregorian YYYY-MM-DD date; ISO weeks run Mon–Sun.
        let streakUnit: StreakUnit = habit.schedule.kind == .timesPerWeek ? .weeks : .days
        let todaySerial = CivilDay.serial(of: today)
        let windowStartSerial = todaySerial - 29

        guard habit.deletedAt == nil else {
            return emptyStats(streakUnit: streakUnit, startSerial: windowStartSerial)
        }

        let index = HabitCompletionIndex(
            habit: habit,
            steps: steps,
            checkIns: checkIns,
            stepCheckIns: stepCheckIns,
            through: today
        )
        let isCompletedToday = index.completedSerials.contains(todaySerial)
        let isSlippedToday = index.slippedSerials.contains(todaySerial)

        switch habit.schedule {
        case .daily:
            let current = currentDailyStreak(
                completed: index.completedSerials,
                isQuit: habit.kind == .quit,
                isCompletedToday: isCompletedToday,
                isSlippedToday: isSlippedToday,
                todaySerial: todaySerial
            )
            let best = bestConsecutiveRun(in: index.completedSerials) { $0 - 1 }
            let rate30 = dailyRate(from: windowStartSerial, through: todaySerial, completed: index.completedSerials)
            let rate7 = dailyRate(from: todaySerial - 6, through: todaySerial, completed: index.completedSerials)
            let cells = (windowStartSerial...todaySerial).map { serial in
                HabitDayCell(
                    dayKey: CivilDay.dayKey(fromSerial: serial),
                    status: scheduledDayStatus(
                        serial: serial,
                        todaySerial: todaySerial,
                        isCompleted: index.completedSerials.contains(serial),
                        isSlipped: index.slippedSerials.contains(serial)
                    )
                )
            }
            return HabitStats(
                currentStreak: current,
                bestStreak: best,
                streakUnit: .days,
                rate7: rate7,
                rate30: rate30,
                last30Days: cells,
                isCompletedToday: isCompletedToday
            )

        case .weekdays(let weekdays):
            let mask = CivilDay.weekdayMask(weekdays)
            guard mask != 0 else {
                return emptyStats(streakUnit: .days, startSerial: windowStartSerial)
            }
            let scheduledCompleted = index.completedSerials.filter { CivilDay.matches(serial: $0, mask: mask) }
            let current = currentWeekdayStreak(
                scheduledCompleted: scheduledCompleted,
                mask: mask,
                isQuit: habit.kind == .quit,
                isCompletedToday: scheduledCompleted.contains(todaySerial),
                isSlippedToday: isSlippedToday,
                todaySerial: todaySerial
            )
            let best = bestConsecutiveRun(in: scheduledCompleted) {
                CivilDay.previousScheduledSerial(before: $0, mask: mask)
            }
            let rate30 = weekdayRate(from: windowStartSerial, through: todaySerial, mask: mask, completed: index.completedSerials)
            let rate7 = weekdayRate(from: todaySerial - 6, through: todaySerial, mask: mask, completed: index.completedSerials)
            let cells = (windowStartSerial...todaySerial).map { serial -> HabitDayCell in
                let day = CivilDay.dayKey(fromSerial: serial)
                guard CivilDay.matches(serial: serial, mask: mask) else {
                    return HabitDayCell(dayKey: day, status: .notDue)
                }
                return HabitDayCell(
                    dayKey: day,
                    status: scheduledDayStatus(
                        serial: serial,
                        todaySerial: todaySerial,
                        isCompleted: index.completedSerials.contains(serial),
                        isSlipped: index.slippedSerials.contains(serial)
                    )
                )
            }
            return HabitStats(
                currentStreak: current,
                bestStreak: best,
                streakUnit: .days,
                rate7: rate7,
                rate30: rate30,
                last30Days: cells,
                isCompletedToday: isCompletedToday
            )

        case .timesPerWeek(let target):
            guard target > 0 else {
                return emptyStats(streakUnit: .weeks, startSerial: windowStartSerial)
            }
            var weekCounts: [Int: Int] = [:]
            for serial in index.completedSerials {
                weekCounts[CivilDay.weekStartSerial(serial), default: 0] += 1
            }
            let currentWeekStart = CivilDay.weekStartSerial(todaySerial)
            let current = currentWeeklyStreak(
                weekCounts: weekCounts,
                target: target,
                currentWeekStart: currentWeekStart
            )
            let completedWeekStarts = Set(weekCounts.compactMap { $0.value >= target ? $0.key : nil })
            let best = bestConsecutiveRun(in: completedWeekStarts) { $0 - 7 }
            let rate30 = weeklyRate(from: windowStartSerial, through: todaySerial, completedWeekStarts: completedWeekStarts)
            let rate7 = weeklyRate(from: todaySerial - 6, through: todaySerial, completedWeekStarts: completedWeekStarts)
            let cells = (windowStartSerial...todaySerial).map { serial -> HabitDayCell in
                let day = CivilDay.dayKey(fromSerial: serial)
                if index.completedSerials.contains(serial) {
                    return HabitDayCell(dayKey: day, status: .completed)
                }
                if index.slippedSerials.contains(serial) {
                    return HabitDayCell(dayKey: day, status: .slipped)
                }
                let weekStart = CivilDay.weekStartSerial(serial)
                if completedWeekStarts.contains(weekStart) {
                    return HabitDayCell(dayKey: day, status: .notDue)
                }
                let status: HabitDayStatus = weekStart == currentWeekStart ? .pending : .missed
                return HabitDayCell(dayKey: day, status: status)
            }
            return HabitStats(
                currentStreak: current,
                bestStreak: best,
                streakUnit: .weeks,
                rate7: rate7,
                rate30: rate30,
                last30Days: cells,
                isCompletedToday: isCompletedToday
            )
        }
    }

    static func dayStatus(
        for habit: HabitSnapshot,
        steps: [StepSnapshot] = [],
        checkIns: [CheckInSnapshot],
        stepCheckIns: [StepCheckInSnapshot] = [],
        on dayKey: DayKey,
        today: DayKey,
        calendar: Calendar = DayKey.isoCalendar()
    ) -> HabitDayStatus {
        guard habit.deletedAt == nil, dayKey <= today,
              ScheduleEngine.isDue(habit: habit, on: dayKey, calendar: calendar)
        else {
            return .notDue
        }
        let isCompleted = ScheduleEngine.isHabitCompleted(
            habit: habit,
            steps: steps,
            checkIns: checkIns,
            stepCheckIns: stepCheckIns,
            on: dayKey
        )
        if isCompleted {
            return .completed
        }
        if habit.kind == .quit,
           ScheduleEngine.quitState(habitID: habit.id, checkIns: checkIns, on: dayKey) == .slipped
        {
            return .slipped
        }
        if case .timesPerWeek(let target) = habit.schedule {
            guard target > 0 else { return .notDue }
            let weekDays = dayKey.weekDays(calendar: calendar).filter { $0 <= today }
            let completedInWeek = weekDays.reduce(0) { count, day in
                count + (ScheduleEngine.isHabitCompleted(
                    habit: habit,
                    steps: steps,
                    checkIns: checkIns,
                    stepCheckIns: stepCheckIns,
                    on: day
                ) ? 1 : 0)
            }
            if completedInWeek >= target {
                return .notDue
            }
            return dayKey.weekStart(calendar: calendar) == today.weekStart(calendar: calendar) ? .pending : .missed
        }
        return dayKey == today ? .pending : .missed
    }

    static func dayProgress(
        habits: [HabitSnapshot],
        steps: [StepSnapshot] = [],
        checkIns: [CheckInSnapshot],
        stepCheckIns: [StepCheckInSnapshot] = [],
        on dayKey: DayKey,
        calendar: Calendar = DayKey.isoCalendar()
    ) -> ProgressCount {
        let due = ScheduleEngine.dueHabits(from: habits, on: dayKey, calendar: calendar)
        guard !due.isEmpty else {
            return ProgressCount(done: 0, total: 0)
        }
        let dayCheckIns = DayCheckInIndex(checkIns, on: dayKey)
        let activeStepsByHabit = groupActiveStepIDs(steps)
        let doneStepsByHabit = groupDoneStepIDs(stepCheckIns, on: dayKey)

        var done = 0
        for habit in due {
            if isCompletedOnIndexedDay(
                habit: habit,
                dayCheckIns: dayCheckIns,
                activeStepIDs: activeStepsByHabit[habit.id],
                doneStepIDs: doneStepsByHabit[habit.id]
            ) {
                done += 1
            }
        }
        return ProgressCount(done: done, total: due.count)
    }

    static func groupProgress(
        groupID: UUID?,
        habits: [HabitSnapshot],
        steps: [StepSnapshot] = [],
        checkIns: [CheckInSnapshot],
        stepCheckIns: [StepCheckInSnapshot] = [],
        on dayKey: DayKey,
        calendar: Calendar = DayKey.isoCalendar()
    ) -> ProgressCount? {
        let members = habits.filter { $0.deletedAt == nil && $0.groupID == groupID }
        let progress = dayProgress(
            habits: members,
            steps: steps,
            checkIns: checkIns,
            stepCheckIns: stepCheckIns,
            on: dayKey,
            calendar: calendar
        )
        return progress.total > 0 ? progress : nil
    }

    static func calendarDayStatus(
        habits: [HabitSnapshot],
        steps: [StepSnapshot] = [],
        checkIns: [CheckInSnapshot],
        stepCheckIns: [StepCheckInSnapshot] = [],
        on dayKey: DayKey,
        calendar: Calendar = DayKey.isoCalendar()
    ) -> CalendarDayStatus {
        calendarDayStatus(
            from: dayProgress(
                habits: habits,
                steps: steps,
                checkIns: checkIns,
                stepCheckIns: stepCheckIns,
                on: dayKey,
                calendar: calendar
            )
        )
    }

    static func calendarDayStatus(
        habits: [HabitSnapshot],
        stepsByHabit: [UUID: [StepSnapshot]] = [:],
        checkInsByHabit: [UUID: [CheckInSnapshot]],
        stepCheckInsByHabit: [UUID: [StepCheckInSnapshot]] = [:],
        on dayKey: DayKey,
        calendar: Calendar = DayKey.isoCalendar()
    ) -> CalendarDayStatus {
        let due = ScheduleEngine.dueHabits(from: habits, on: dayKey, calendar: calendar)
        guard !due.isEmpty else { return .nothingDue }
        var done = 0
        for habit in due {
            if ScheduleEngine.isHabitCompleted(
                habit: habit,
                steps: stepsByHabit[habit.id] ?? [],
                checkIns: checkInsByHabit[habit.id] ?? [],
                stepCheckIns: stepCheckInsByHabit[habit.id] ?? [],
                on: dayKey
            ) {
                done += 1
            }
        }
        return calendarDayStatus(from: ProgressCount(done: done, total: due.count))
    }

    // MARK: - Helpers

    private static func calendarDayStatus(from progress: ProgressCount) -> CalendarDayStatus {
        guard progress.total > 0 else { return .nothingDue }
        if progress.done == progress.total { return .allDone }
        if progress.done > 0 { return .someDone }
        return .noneDone
    }

    private static func emptyStats(streakUnit: StreakUnit, startSerial: Int) -> HabitStats {
        HabitStats(
            currentStreak: 0,
            bestStreak: 0,
            streakUnit: streakUnit,
            rate7: CompletionRate(completed: 0, due: 0),
            rate30: CompletionRate(completed: 0, due: 0),
            last30Days: (startSerial..<(startSerial + 30)).map {
                HabitDayCell(dayKey: CivilDay.dayKey(fromSerial: $0), status: .notDue)
            },
            isCompletedToday: false
        )
    }

    private static func scheduledDayStatus(
        serial: Int,
        todaySerial: Int,
        isCompleted: Bool,
        isSlipped: Bool
    ) -> HabitDayStatus {
        if isCompleted { return .completed }
        if isSlipped { return .slipped }
        return serial == todaySerial ? .pending : .missed
    }

    private static func currentDailyStreak(
        completed: Set<Int>,
        isQuit: Bool,
        isCompletedToday: Bool,
        isSlippedToday: Bool,
        todaySerial: Int
    ) -> Int {
        if isQuit && isSlippedToday {
            return 0
        }
        var cursor = isCompletedToday ? todaySerial : todaySerial - 1
        var streak = 0
        while completed.contains(cursor) {
            streak += 1
            cursor -= 1
        }
        return streak
    }

    private static func currentWeekdayStreak(
        scheduledCompleted: Set<Int>,
        mask: UInt8,
        isQuit: Bool,
        isCompletedToday: Bool,
        isSlippedToday: Bool,
        todaySerial: Int
    ) -> Int {
        let todayIsScheduled = CivilDay.matches(serial: todaySerial, mask: mask)
        if todayIsScheduled && isQuit && isSlippedToday {
            return 0
        }
        var cursor = (todayIsScheduled && isCompletedToday)
            ? todaySerial
            : CivilDay.previousScheduledSerial(before: todaySerial, mask: mask)
        var streak = 0
        while scheduledCompleted.contains(cursor) {
            streak += 1
            cursor = CivilDay.previousScheduledSerial(before: cursor, mask: mask)
        }
        return streak
    }

    private static func currentWeeklyStreak(
        weekCounts: [Int: Int],
        target: Int,
        currentWeekStart: Int
    ) -> Int {
        var cursor = (weekCounts[currentWeekStart] ?? 0) >= target
            ? currentWeekStart
            : currentWeekStart - 7
        var streak = 0
        while (weekCounts[cursor] ?? 0) >= target {
            streak += 1
            cursor -= 7
        }
        return streak
    }

    private static func bestConsecutiveRun(
        in values: Set<Int>,
        previous: (Int) -> Int
    ) -> Int {
        guard !values.isEmpty else { return 0 }
        let sorted = values.sorted()
        var best = 1
        var run = 1
        for i in 1..<sorted.count {
            if previous(sorted[i]) == sorted[i - 1] {
                run += 1
                if run > best { best = run }
            } else {
                run = 1
            }
        }
        return best
    }

    private static func dailyRate(
        from startSerial: Int,
        through endSerial: Int,
        completed: Set<Int>
    ) -> CompletionRate {
        var done = 0
        for serial in startSerial...endSerial where completed.contains(serial) {
            done += 1
        }
        return CompletionRate(completed: done, due: endSerial - startSerial + 1)
    }

    private static func weekdayRate(
        from startSerial: Int,
        through endSerial: Int,
        mask: UInt8,
        completed: Set<Int>
    ) -> CompletionRate {
        var due = 0
        var done = 0
        for serial in startSerial...endSerial where CivilDay.matches(serial: serial, mask: mask) {
            due += 1
            if completed.contains(serial) {
                done += 1
            }
        }
        return CompletionRate(completed: done, due: due)
    }

    private static func weeklyRate(
        from startSerial: Int,
        through endSerial: Int,
        completedWeekStarts: Set<Int>
    ) -> CompletionRate {
        let startWeekday = CivilDay.isoWeekday(startSerial)
        var monday = startWeekday == 1 ? startSerial : startSerial + (8 - startWeekday)
        var due = 0
        var done = 0
        while monday <= endSerial {
            due += 1
            if completedWeekStarts.contains(monday) {
                done += 1
            }
            monday += 7
        }
        return CompletionRate(completed: done, due: due)
    }

    private static func groupActiveStepIDs(_ steps: [StepSnapshot]) -> [UUID: Set<UUID>] {
        var byHabit: [UUID: Set<UUID>] = [:]
        for step in steps where step.deletedAt == nil {
            byHabit[step.habitID, default: []].insert(step.id)
        }
        return byHabit
    }

    private static func groupDoneStepIDs(
        _ stepCheckIns: [StepCheckInSnapshot],
        on dayKey: DayKey
    ) -> [UUID: Set<UUID>] {
        var byHabit: [UUID: Set<UUID>] = [:]
        for row in stepCheckIns where row.deletedAt == nil && row.dayKey == dayKey && row.done {
            byHabit[row.habitID, default: []].insert(row.stepID)
        }
        return byHabit
    }

    private static func isCompletedOnIndexedDay(
        habit: HabitSnapshot,
        dayCheckIns: DayCheckInIndex,
        activeStepIDs: Set<UUID>?,
        doneStepIDs: Set<UUID>?
    ) -> Bool {
        switch habit.kind {
        case .binary:
            return dayCheckIns.doneHabitIDs.contains(habit.id)
        case .quantity:
            guard let target = habit.quantityTarget, target > 0,
                  let value = dayCheckIns.firstValueByHabit[habit.id]
            else {
                return false
            }
            return value >= target
        case .quit:
            return dayCheckIns.cleanHabitIDs.contains(habit.id)
        case .routine:
            guard let activeStepIDs, !activeStepIDs.isEmpty, let doneStepIDs else { return false }
            return activeStepIDs.isSubset(of: doneStepIDs)
        }
    }
}

/// Pure Gregorian serial-day arithmetic for validated `DayKey` (`YYYY-MM-DD`) values.
/// Avoids ICU `Calendar` overhead inside streak and 30-day rate loops (local calendar
/// dates have no time-of-day or DST transitions once converted to `DayKey`).
private nonisolated enum CivilDay {
    static func serial(of dayKey: DayKey) -> Int {
        var it = dayKey.rawValue.utf8.makeIterator()
        func digit() -> Int { Int((it.next() ?? 48) - 48) }
        let year = digit() * 1000 + digit() * 100 + digit() * 10 + digit()
        _ = it.next()
        let month = digit() * 10 + digit()
        _ = it.next()
        let day = digit() * 10 + digit()
        let yr = month <= 2 ? year - 1 : year
        let era = (yr >= 0 ? yr : yr - 399) / 400
        let yoe = yr - era * 400
        let mp = month > 2 ? month - 3 : month + 9
        let doy = (153 * mp + 2) / 5 + day - 1
        let doe = yoe * 365 + yoe / 4 - yoe / 100 + doy
        return era * 146_097 + doe - 719_468
    }

    static func dayKey(fromSerial serial: Int) -> DayKey {
        let shifted = serial + 719_468
        let era = (shifted >= 0 ? shifted : shifted - 146_096) / 146_097
        let doe = shifted - era * 146_097
        let yoe = (doe - doe / 1_460 + doe / 36_524 - doe / 146_096) / 365
        let y = yoe + era * 400
        let doy = doe - (365 * yoe + yoe / 4 - yoe / 100)
        let mp = (5 * doy + 2) / 153
        let day = doy - (153 * mp + 2) / 5 + 1
        let month = mp < 10 ? mp + 3 : mp - 9
        let year = month <= 2 ? y + 1 : y
        return DayKey(year: year, month: month, day: day)
    }

    static func isoWeekday(_ serial: Int) -> Int {
        let rem = (serial + 3) % 7
        return (rem < 0 ? rem + 7 : rem) + 1
    }

    static func weekStartSerial(_ serial: Int) -> Int {
        serial - (isoWeekday(serial) - 1)
    }

    static func weekdayMask(_ weekdays: Set<Int>) -> UInt8 {
        var mask: UInt8 = 0
        for wd in weekdays where (1...7).contains(wd) {
            mask |= 1 << (wd - 1)
        }
        return mask
    }

    static func matches(serial: Int, mask: UInt8) -> Bool {
        (mask & (1 << (isoWeekday(serial) - 1))) != 0
    }

    static func previousScheduledSerial(before serial: Int, mask: UInt8) -> Int {
        var cursor = serial
        var wd = isoWeekday(serial)
        for _ in 0..<7 {
            cursor -= 1
            wd = wd == 1 ? 7 : wd - 1
            if (mask & (1 << (wd - 1))) != 0 {
                return cursor
            }
        }
        return serial
    }
}

private nonisolated struct DayCheckInIndex {
    let doneHabitIDs: Set<UUID>
    let cleanHabitIDs: Set<UUID>
    let firstValueByHabit: [UUID: Double]

    init(_ checkIns: [CheckInSnapshot], on dayKey: DayKey) {
        var done: Set<UUID> = []
        var clean: Set<UUID> = []
        var values: [UUID: Double] = [:]
        for row in checkIns where row.deletedAt == nil && row.dayKey == dayKey {
            if values[row.habitID] == nil {
                values[row.habitID] = row.value ?? 0
            }
            if row.state == .done {
                done.insert(row.habitID)
            } else if row.state == .clean {
                clean.insert(row.habitID)
            }
        }
        self.doneHabitIDs = done
        self.cleanHabitIDs = clean
        self.firstValueByHabit = values
    }
}

/// Pre-indexes a single habit's active check-ins through `today` as Gregorian serial
/// days so streak and 30-day rate evaluation runs in O(checkIns + days).
private nonisolated struct HabitCompletionIndex {
    let completedSerials: Set<Int>
    let slippedSerials: Set<Int>

    init(
        habit: HabitSnapshot,
        steps: [StepSnapshot],
        checkIns: [CheckInSnapshot],
        stepCheckIns: [StepCheckInSnapshot],
        through today: DayKey
    ) {
        var completed: Set<Int> = []
        var slipped: Set<Int> = []

        switch habit.kind {
        case .binary:
            for row in checkIns where row.deletedAt == nil && row.habitID == habit.id && row.dayKey <= today && row.state == .done {
                completed.insert(CivilDay.serial(of: row.dayKey))
            }

        case .quantity:
            if let target = habit.quantityTarget, target > 0 {
                var seen: Set<Int> = []
                for row in checkIns where row.deletedAt == nil && row.habitID == habit.id && row.dayKey <= today {
                    let s = CivilDay.serial(of: row.dayKey)
                    if seen.insert(s).inserted, (row.value ?? 0) >= target {
                        completed.insert(s)
                    }
                }
            }

        case .quit:
            var seen: Set<Int> = []
            for row in checkIns where row.deletedAt == nil && row.habitID == habit.id && row.dayKey <= today {
                let s = CivilDay.serial(of: row.dayKey)
                if seen.insert(s).inserted {
                    switch QuitState(rawValue: row.state.rawValue) {
                    case .clean:
                        completed.insert(s)
                    case .slipped:
                        slipped.insert(s)
                    case nil:
                        break
                    }
                }
            }

        case .routine:
            var activeStepIDs: Set<UUID> = []
            for step in steps where step.deletedAt == nil && step.habitID == habit.id {
                activeStepIDs.insert(step.id)
            }
            if !activeStepIDs.isEmpty {
                var doneByDay: [Int: Set<UUID>] = [:]
                for row in stepCheckIns where row.deletedAt == nil && row.habitID == habit.id && row.dayKey <= today && row.done && activeStepIDs.contains(row.stepID) {
                    doneByDay[CivilDay.serial(of: row.dayKey), default: []].insert(row.stepID)
                }
                for (daySerial, doneSteps) in doneByDay where doneSteps.count == activeStepIDs.count {
                    completed.insert(daySerial)
                }
            }
        }

        self.completedSerials = completed
        self.slippedSerials = slipped
    }
}
