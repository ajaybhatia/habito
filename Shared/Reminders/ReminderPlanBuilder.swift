import Foundation

nonisolated enum ReminderPlanBuilder {
    static let maxPendingNotifications = 60
    static let horizonDays = 7

    static func buildPlan(
        habits: [HabitSnapshot],
        steps: [StepSnapshot] = [],
        checkIns: [CheckInSnapshot],
        stepCheckIns: [StepCheckInSnapshot] = [],
        reminderTimesByHabit: [UUID: [ReminderTime]],
        digestSettings: DigestSettings,
        existingSnoozes: [ScheduledReminder] = [],
        now: Date,
        calendar: Calendar = DayKey.isoCalendar(),
        isContentPrivacyEnabled: Bool = false
    ) -> [ScheduledReminder] {
        let today = DayKey.dayKey(for: now, calendar: calendar)
        let activeHabits = habits.filter { $0.deletedAt == nil }
        let habitsByID = Dictionary(uniqueKeysWithValues: activeHabits.map { ($0.id, $0) })

        var planned: [ScheduledReminder] = []

        // Retain future snoozes only for active, still-incomplete habits.
        for snooze in existingSnoozes where snooze.isSnooze && snooze.fireDate > now {
            guard let idString = snooze.userInfo[ReminderIdentifiers.userInfoHabitID],
                  let habitID = UUID(uuidString: idString),
                  let habit = habitsByID[habitID],
                  let dayString = snooze.userInfo[ReminderIdentifiers.userInfoDayKey],
                  let dayKey = DayKey(rawValue: dayString)
            else {
                continue
            }
            if ScheduleEngine.isHabitCompleted(
                habit: habit,
                steps: steps,
                checkIns: checkIns,
                stepCheckIns: stepCheckIns,
                on: dayKey
            ) {
                continue
            }
            planned.append(snooze)
        }

        for dayOffset in 0..<horizonDays {
            let dayKey = today.addingDays(dayOffset, calendar: calendar)
            let dueHabits = ScheduleEngine.dueHabits(from: activeHabits, on: dayKey, calendar: calendar)

            for habit in dueHabits {
                let times = Array(Set(reminderTimesByHabit[habit.id] ?? [])).sorted()
                guard !times.isEmpty else { continue }

                if ScheduleEngine.isHabitCompleted(
                    habit: habit,
                    steps: steps,
                    checkIns: checkIns,
                    stepCheckIns: stepCheckIns,
                    on: dayKey
                ) {
                    continue
                }

                if ScheduleEngine.isWeeklyTargetMet(
                    habit: habit,
                    steps: steps,
                    checkIns: checkIns,
                    stepCheckIns: stepCheckIns,
                    weekContaining: dayKey,
                    calendar: calendar
                ) {
                    continue
                }

                for (index, time) in times.enumerated() {
                    let fireDate = time.date(on: dayKey, calendar: calendar)
                    guard fireDate > now else { continue }

                    let content = habitContent(
                        for: habit,
                        steps: steps,
                        stepCheckIns: stepCheckIns,
                        on: dayKey,
                        isContentPrivacyEnabled: isContentPrivacyEnabled
                    )
                    let reminder = ScheduledReminder(
                        id: ReminderIdentifiers.habitID(habitID: habit.id, dayKey: dayKey, index: index),
                        title: content.title,
                        body: content.body,
                        fireDate: fireDate,
                        categoryIdentifier: ReminderIdentifiers.categoryID(for: habit.kind),
                        userInfo: [
                            ReminderIdentifiers.userInfoHabitID: habit.id.uuidString,
                            ReminderIdentifiers.userInfoDayKey: dayKey.rawValue,
                            ReminderIdentifiers.userInfoKind: habit.kind.rawValue,
                            ReminderIdentifiers.userInfoIsSnooze: "false",
                        ],
                        isSnooze: false
                    )
                    planned.append(reminder)
                }
            }

            if digestSettings.isAnyEnabled {
                let dueCount = dueHabits.count
                let remainingCount = dueHabits.filter { habit in
                    if ScheduleEngine.isHabitCompleted(
                        habit: habit,
                        steps: steps,
                        checkIns: checkIns,
                        stepCheckIns: stepCheckIns,
                        on: dayKey
                    ) {
                        return false
                    }
                    if ScheduleEngine.isWeeklyTargetMet(
                        habit: habit,
                        steps: steps,
                        checkIns: checkIns,
                        stepCheckIns: stepCheckIns,
                        weekContaining: dayKey,
                        calendar: calendar
                    ) {
                        return false
                    }
                    return true
                }.count

                if digestSettings.morningEnabled {
                    let fireDate = digestSettings.morningTime.date(on: dayKey, calendar: calendar)
                    if fireDate > now {
                        let content = digestContent(
                            period: "Morning digest",
                            dueCount: dueCount,
                            remainingCount: remainingCount,
                            isContentPrivacyEnabled: isContentPrivacyEnabled
                        )
                        planned.append(
                            ScheduledReminder(
                                id: ReminderIdentifiers.digestMorningID(dayKey: dayKey),
                                title: content.title,
                                body: content.body,
                                fireDate: fireDate,
                                categoryIdentifier: ReminderIdentifiers.digestCategoryID,
                                userInfo: [
                                    ReminderIdentifiers.userInfoDayKey: dayKey.rawValue,
                                    ReminderIdentifiers.userInfoIsSnooze: "false",
                                ],
                                isSnooze: false
                            )
                        )
                    }
                }

                if digestSettings.eveningEnabled {
                    let fireDate = digestSettings.eveningTime.date(on: dayKey, calendar: calendar)
                    if fireDate > now {
                        let content = digestContent(
                            period: "Evening digest",
                            dueCount: dueCount,
                            remainingCount: remainingCount,
                            isContentPrivacyEnabled: isContentPrivacyEnabled
                        )
                        planned.append(
                            ScheduledReminder(
                                id: ReminderIdentifiers.digestEveningID(dayKey: dayKey),
                                title: content.title,
                                body: content.body,
                                fireDate: fireDate,
                                categoryIdentifier: ReminderIdentifiers.digestCategoryID,
                                userInfo: [
                                    ReminderIdentifiers.userInfoDayKey: dayKey.rawValue,
                                    ReminderIdentifiers.userInfoIsSnooze: "false",
                                ],
                                isSnooze: false
                            )
                        )
                    }
                }
            }
        }

        // Snoozes take priority so far-future scheduled reminders cannot evict them;
        // remaining slots fill chronologically with deterministic ID tie-breaking.
        let sorted = planned.sorted { lhs, rhs in
            if lhs.isSnooze != rhs.isSnooze { return lhs.isSnooze }
            if lhs.fireDate != rhs.fireDate { return lhs.fireDate < rhs.fireDate }
            return lhs.id < rhs.id
        }
        return Array(sorted.prefix(maxPendingNotifications))
    }

    static func habitContent(
        for habit: HabitSnapshot,
        steps: [StepSnapshot] = [],
        stepCheckIns: [StepCheckInSnapshot] = [],
        on dayKey: DayKey,
        isContentPrivacyEnabled: Bool
    ) -> (title: String, body: String) {
        if isContentPrivacyEnabled {
            return ("Reminder", "You have a scheduled item due.")
        }
        let body: String
        switch habit.kind {
        case .binary:
            body = "Time to check in."
        case .quantity:
            if let target = habit.quantityTarget, let unit = habit.quantityUnit, !unit.isEmpty {
                let formatted = target.truncatingRemainder(dividingBy: 1) == 0
                    ? String(Int(target))
                    : String(format: "%.1f", target)
                body = "Target: \(formatted) \(unit)."
            } else {
                body = "Log your progress."
            }
        case .quit:
            body = "Mark today clean."
        case .routine:
            let activeSteps = steps.filter { $0.deletedAt == nil && $0.habitID == habit.id }
            let completedIDs = Set(
                stepCheckIns
                    .filter { $0.deletedAt == nil && $0.habitID == habit.id && $0.dayKey == dayKey && $0.done }
                    .map(\.stepID)
            )
            let remaining = activeSteps.filter { !completedIDs.contains($0.id) }.count
            if remaining == 1 {
                body = "1 step remaining."
            } else if remaining > 1 {
                body = "\(remaining) steps remaining."
            } else {
                body = "Complete your routine."
            }
        }
        return (habit.name, body)
    }

    static func digestContent(
        period: String,
        dueCount: Int,
        remainingCount: Int,
        isContentPrivacyEnabled: Bool
    ) -> (title: String, body: String) {
        let title = isContentPrivacyEnabled ? "Daily check-in" : period
        if dueCount == 0 || remainingCount == 0 {
            return (title, "All clear — nothing remaining today.")
        }
        let itemWord = dueCount == 1 ? "item" : "items"
        return (title, "\(remainingCount) of \(dueCount) \(itemWord) remaining today.")
    }
}
