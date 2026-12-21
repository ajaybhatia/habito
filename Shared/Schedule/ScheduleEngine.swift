import Foundation

nonisolated enum ScheduleEngine {
    static func isDue(
        habit: HabitSnapshot,
        on dayKey: DayKey,
        calendar: Calendar = DayKey.isoCalendar()
    ) -> Bool {
        guard habit.deletedAt == nil else { return false }
        switch habit.schedule {
        case .daily, .timesPerWeek:
            return true
        case .weekdays(let days):
            return days.contains(dayKey.isoWeekday(calendar: calendar))
        }
    }

    static func dueHabits(
        from habits: [HabitSnapshot],
        on dayKey: DayKey,
        calendar: Calendar = DayKey.isoCalendar()
    ) -> [HabitSnapshot] {
        let weekday = dayKey.isoWeekday(calendar: calendar)
        return habits
            .filter { habit in
                guard habit.deletedAt == nil else { return false }
                switch habit.schedule {
                case .daily, .timesPerWeek:
                    return true
                case .weekdays(let days):
                    return days.contains(weekday)
                }
            }
            .sorted { lhs, rhs in
                if lhs.sortOrder != rhs.sortOrder { return lhs.sortOrder < rhs.sortOrder }
                if lhs.createdAt != rhs.createdAt { return lhs.createdAt < rhs.createdAt }
                return lhs.id.uuidString < rhs.id.uuidString
            }
    }

    static func quitState(
        habitID: UUID,
        checkIns: [CheckInSnapshot],
        on dayKey: DayKey
    ) -> QuitState? {
        guard let row = checkIns.first(where: {
            $0.deletedAt == nil && $0.habitID == habitID && $0.dayKey == dayKey
        }) else {
            return nil
        }
        return QuitState(rawValue: row.state.rawValue)
    }

    static func isHabitCompleted(
        habit: HabitSnapshot,
        steps: [StepSnapshot] = [],
        checkIns: [CheckInSnapshot],
        stepCheckIns: [StepCheckInSnapshot] = [],
        on dayKey: DayKey
    ) -> Bool {
        guard habit.deletedAt == nil else { return false }
        switch habit.kind {
        case .binary:
            return checkIns.contains {
                $0.deletedAt == nil
                    && $0.habitID == habit.id
                    && $0.dayKey == dayKey
                    && $0.state == .done
            }
        case .quantity:
            guard let target = habit.quantityTarget, target > 0 else { return false }
            guard let row = checkIns.first(where: {
                $0.deletedAt == nil && $0.habitID == habit.id && $0.dayKey == dayKey
            }) else {
                return false
            }
            return (row.value ?? 0) >= target
        case .quit:
            return checkIns.contains {
                $0.deletedAt == nil
                    && $0.habitID == habit.id
                    && $0.dayKey == dayKey
                    && $0.state == .clean
            }
        case .routine:
            let activeSteps = steps.filter { $0.deletedAt == nil && $0.habitID == habit.id }
            guard !activeSteps.isEmpty else { return false }
            let completedStepIDs = Set(
                stepCheckIns
                    .filter {
                        $0.deletedAt == nil
                            && $0.habitID == habit.id
                            && $0.dayKey == dayKey
                            && $0.done
                    }
                    .map(\.stepID)
            )
            return activeSteps.allSatisfy { completedStepIDs.contains($0.id) }
        }
    }

    static func weeklyCompletedCount(
        habit: HabitSnapshot,
        steps: [StepSnapshot] = [],
        checkIns: [CheckInSnapshot],
        stepCheckIns: [StepCheckInSnapshot] = [],
        weekContaining dayKey: DayKey,
        calendar: Calendar = DayKey.isoCalendar()
    ) -> Int {
        guard habit.deletedAt == nil else { return 0 }
        let weekDays = dayKey.weekDays(calendar: calendar)
        return weekDays.reduce(0) { count, day in
            count + (isHabitCompleted(
                habit: habit,
                steps: steps,
                checkIns: checkIns,
                stepCheckIns: stepCheckIns,
                on: day
            ) ? 1 : 0)
        }
    }

    static func isWeeklyTargetMet(
        habit: HabitSnapshot,
        steps: [StepSnapshot] = [],
        checkIns: [CheckInSnapshot],
        stepCheckIns: [StepCheckInSnapshot] = [],
        weekContaining dayKey: DayKey,
        calendar: Calendar = DayKey.isoCalendar()
    ) -> Bool {
        guard case .timesPerWeek(let target) = habit.schedule, target > 0 else {
            return false
        }
        return weeklyCompletedCount(
            habit: habit,
            steps: steps,
            checkIns: checkIns,
            stepCheckIns: stepCheckIns,
            weekContaining: dayKey,
            calendar: calendar
        ) >= target
    }
}
