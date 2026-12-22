import Foundation

nonisolated enum ReminderPlanBuilder {
    static let maxPendingNotifications = 60
    static let horizonDays = 7

    static func buildPlan(
        habits: [HabitSnapshot],
        steps: [StepSnapshot] = [],
        checkIns: [CheckInSnapshot],
        stepCheckIns: [StepCheckInSnapshot] = [],
        medications: [MedicationSnapshot] = [],
        medicationDoses: [MedicationDoseSnapshot] = [],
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
        let activeMedications = medications.filter {
            $0.deletedAt == nil && $0.isActive && $0.pausedAt == nil
        }
        let medicationsByID = Dictionary(uniqueKeysWithValues: activeMedications.map { ($0.id, $0) })
        let loggedDoseKeys = Set(
            medicationDoses
                .filter { $0.deletedAt == nil }
                .map { "\($0.medicationID.uuidString)|\($0.dayKey.rawValue)|\($0.timeMinutes)" }
        )

        var planned: [ScheduledReminder] = []

        // Retain future snoozes only for active, still-incomplete habits and medications.
        for snooze in existingSnoozes where snooze.isSnooze && snooze.fireDate > now {
            if let medIDString = snooze.userInfo[ReminderIdentifiers.userInfoMedicationID],
               let medID = UUID(uuidString: medIDString),
               let dayString = snooze.userInfo[ReminderIdentifiers.userInfoDayKey],
               let dayKey = DayKey(rawValue: dayString),
               let timeString = snooze.userInfo[ReminderIdentifiers.userInfoTimeMinutes],
               let timeMinutes = Int(timeString)
            {
                guard let medication = medicationsByID[medID],
                      medication.isScheduled(on: dayKey, calendar: calendar),
                      !loggedDoseKeys.contains("\(medID.uuidString)|\(dayKey.rawValue)|\(timeMinutes)")
                else {
                    continue
                }
                let content = medicationContent(
                    for: medication,
                    isContentPrivacyEnabled: isContentPrivacyEnabled
                )
                planned.append(
                    ScheduledReminder(
                        id: snooze.id,
                        title: content.title,
                        body: content.body,
                        fireDate: snooze.fireDate,
                        categoryIdentifier: snooze.categoryIdentifier,
                        userInfo: snooze.userInfo,
                        isSnooze: true
                    )
                )
                continue
            }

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
            let content = habitContent(
                for: habit,
                steps: steps,
                stepCheckIns: stepCheckIns,
                on: dayKey,
                isContentPrivacyEnabled: isContentPrivacyEnabled
            )
            planned.append(
                ScheduledReminder(
                    id: snooze.id,
                    title: content.title,
                    body: content.body,
                    fireDate: snooze.fireDate,
                    categoryIdentifier: snooze.categoryIdentifier,
                    userInfo: snooze.userInfo,
                    isSnooze: true
                )
            )
        }

        for dayOffset in 0..<horizonDays {
            let dayKey = today.addingDays(dayOffset, calendar: calendar)
            let dueHabits = ScheduleEngine.dueHabits(from: activeHabits, on: dayKey, calendar: calendar)
            let remainingHabits = dueHabits.filter { habit in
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
            }

            for habit in remainingHabits {
                let times = Array(Set(reminderTimesByHabit[habit.id] ?? [])).sorted()
                guard !times.isEmpty else { continue }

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

            var medicationDueCount = 0
            var medicationRemainingCount = 0

            for medication in activeMedications where medication.isScheduled(on: dayKey, calendar: calendar) {
                let uniqueTimes = Array(Set(medication.timeMinutes)).sorted()
                for timeMinutes in uniqueTimes {
                    medicationDueCount += 1
                    let key = "\(medication.id.uuidString)|\(dayKey.rawValue)|\(timeMinutes)"
                    guard !loggedDoseKeys.contains(key) else { continue }
                    medicationRemainingCount += 1

                    let fireDate = MedicationValidator.occurrenceDate(
                        dayKey: dayKey,
                        timeMinutes: timeMinutes,
                        calendar: calendar
                    )
                    guard fireDate > now else { continue }

                    let content = medicationContent(
                        for: medication,
                        isContentPrivacyEnabled: isContentPrivacyEnabled
                    )
                    planned.append(
                        ScheduledReminder(
                            id: ReminderIdentifiers.medicationID(
                                medicationID: medication.id,
                                dayKey: dayKey,
                                timeMinutes: timeMinutes
                            ),
                            title: content.title,
                            body: content.body,
                            fireDate: fireDate,
                            categoryIdentifier: ReminderIdentifiers.medicationCategoryID,
                            userInfo: [
                                ReminderIdentifiers.userInfoMedicationID: medication.id.uuidString,
                                ReminderIdentifiers.userInfoDayKey: dayKey.rawValue,
                                ReminderIdentifiers.userInfoTimeMinutes: String(timeMinutes),
                                ReminderIdentifiers.userInfoIsSnooze: "false",
                            ],
                            isSnooze: false
                        )
                    )
                }
            }

            if digestSettings.isAnyEnabled {
                let dueCount = dueHabits.count
                let remainingCount = remainingHabits.count

                if digestSettings.morningEnabled {
                    let fireDate = digestSettings.morningTime.date(on: dayKey, calendar: calendar)
                    if fireDate > now {
                        let content = digestContent(
                            period: "Morning digest",
                            dueCount: dueCount,
                            remainingCount: remainingCount,
                            medicationDueCount: medicationDueCount,
                            medicationRemainingCount: medicationRemainingCount,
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
                            medicationDueCount: medicationDueCount,
                            medicationRemainingCount: medicationRemainingCount,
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
                let formatted = target.formatted(.number.precision(.fractionLength(0...1)))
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

    static func medicationContent(
        for medication: MedicationSnapshot,
        isContentPrivacyEnabled: Bool
    ) -> (title: String, body: String) {
        if isContentPrivacyEnabled {
            return (
                ContentPrivacyRedactor.genericNotificationTitle,
                ContentPrivacyRedactor.genericNotificationBody
            )
        }
        let formattedDose = medication.doseAmount.formatted(.number.precision(.fractionLength(0...2)))
        return (
            medication.name,
            "Time for your dose: \(formattedDose) \(medication.doseUnit.displayName)."
        )
    }

    static func digestContent(
        period: String,
        dueCount: Int,
        remainingCount: Int,
        medicationDueCount: Int = 0,
        medicationRemainingCount: Int = 0,
        isContentPrivacyEnabled: Bool
    ) -> (title: String, body: String) {
        let title = isContentPrivacyEnabled ? "Daily check-in" : period
        if medicationDueCount == 0 {
            if dueCount == 0 || remainingCount == 0 {
                return (title, "All clear — nothing remaining today.")
            }
            let itemWord = dueCount == 1 ? "item" : "items"
            return (title, "\(remainingCount) of \(dueCount) \(itemWord) remaining today.")
        }

        if isContentPrivacyEnabled {
            let totalDue = dueCount + medicationDueCount
            let totalRemaining = remainingCount + medicationRemainingCount
            if totalDue == 0 || totalRemaining == 0 {
                return (title, "All clear — nothing remaining today.")
            }
            let itemWord = totalDue == 1 ? "item" : "items"
            return (title, "\(totalRemaining) of \(totalDue) \(itemWord) remaining today.")
        }

        if remainingCount == 0 && medicationRemainingCount == 0 {
            return (title, "All clear — nothing remaining today.")
        }
        let medWord = medicationDueCount == 1 ? "medication dose" : "medication doses"
        if dueCount == 0 {
            return (title, "\(medicationRemainingCount) of \(medicationDueCount) \(medWord) due today.")
        }
        let itemWord = dueCount == 1 ? "item" : "items"
        return (
            title,
            "\(remainingCount) of \(dueCount) \(itemWord) remaining; \(medicationRemainingCount) of \(medicationDueCount) \(medWord) due today."
        )
    }
}
