import Foundation
import SwiftData

#if canImport(WidgetKit)
import WidgetKit
#endif

nonisolated enum WidgetActionError: Error, Sendable, Equatable, LocalizedError {
    case unknownHabit
    case nonBinaryHabit
    case storeUnavailable
    case updateFailed

    var errorDescription: String? {
        switch self {
        case .unknownHabit:
            "This habit could not be found."
        case .nonBinaryHabit:
            "Only yes/no habits can be checked in from a widget."
        case .storeUnavailable:
            "Unable to open Habito data."
        case .updateFailed:
            "Unable to save this check-in."
        }
    }
}

nonisolated struct WidgetHabitItem: Sendable, Equatable, Identifiable {
    let id: UUID
    let displayTitle: String
    let kind: HabitKind
    let isCompleted: Bool
    let isWeeklyTargetMet: Bool
    let detailText: String?
    let iconName: String
    let colorName: String

    var canToggleInWidget: Bool {
        kind == .binary
    }
}

nonisolated struct WidgetSnapshot: Sendable, Equatable {
    static let todayDeepLinkURL = URL(string: "habito://today")!

    let dayKey: DayKey
    let date: Date
    let totalDue: Int
    let completedCount: Int
    let isContentPrivacyEnabled: Bool
    let items: [WidgetHabitItem]

    var remainingCount: Int {
        max(0, totalDue - completedCount)
    }

    var completionFraction: Double {
        guard totalDue > 0 else { return 0 }
        return min(1, max(0, Double(completedCount) / Double(totalDue)))
    }

    var progressLabel: String {
        ContentPrivacyRedactor.summaryText(
            completed: completedCount,
            total: totalDue,
            isRedacted: isContentPrivacyEnabled
        )
    }

    var remainingText: String {
        if totalDue == 0 {
            return "Nothing due"
        }
        return ContentPrivacyRedactor.remainingCountText(
            remaining: remainingCount,
            isRedacted: isContentPrivacyEnabled
        )
    }

    static func placeholder(now: Date = Date(), calendar: Calendar = DayKey.isoCalendar()) -> WidgetSnapshot {
        WidgetSnapshot(
            dayKey: DayKey.dayKey(for: now, calendar: calendar),
            date: now,
            totalDue: 0,
            completedCount: 0,
            isContentPrivacyEnabled: false,
            items: []
        )
    }
}

nonisolated enum WidgetSnapshotBuilder {
    static let maxMediumWidgetItems = 4

    static func build(
        habits: [HabitSnapshot],
        steps: [StepSnapshot] = [],
        checkIns: [CheckInSnapshot],
        stepCheckIns: [StepCheckInSnapshot] = [],
        dayKey: DayKey,
        date: Date,
        isContentPrivacyEnabled: Bool,
        calendar: Calendar = DayKey.isoCalendar()
    ) -> WidgetSnapshot {
        let dueHabits = ScheduleEngine.dueHabits(from: habits, on: dayKey, calendar: calendar)
        var completedCount = 0
        var items: [WidgetHabitItem] = []
        items.reserveCapacity(dueHabits.count)

        for habit in dueHabits {
            let isCompletedToday = ScheduleEngine.isHabitCompleted(
                habit: habit,
                steps: steps,
                checkIns: checkIns,
                stepCheckIns: stepCheckIns,
                on: dayKey
            )
            let isWeeklyMet = ScheduleEngine.isWeeklyTargetMet(
                habit: habit,
                steps: steps,
                checkIns: checkIns,
                stepCheckIns: stepCheckIns,
                weekContaining: dayKey,
                calendar: calendar
            )
            let isDone = isCompletedToday || isWeeklyMet
            if isDone {
                completedCount += 1
            }

            let title = ContentPrivacyRedactor.habitTitle(habit.name, isRedacted: isContentPrivacyEnabled)
            let detail: String? = isContentPrivacyEnabled
                ? nil
                : detailSummary(
                    for: habit,
                    steps: steps,
                    checkIns: checkIns,
                    stepCheckIns: stepCheckIns,
                    dayKey: dayKey
                )
            let iconName = isContentPrivacyEnabled
                ? (isDone ? "checkmark.circle.fill" : "circle")
                : habit.iconName
            let colorName = isContentPrivacyEnabled
                ? HabitColor.teal.rawValue
                : habit.colorName

            items.append(
                WidgetHabitItem(
                    id: habit.id,
                    displayTitle: title,
                    kind: habit.kind,
                    isCompleted: isDone,
                    isWeeklyTargetMet: isWeeklyMet,
                    detailText: detail,
                    iconName: iconName,
                    colorName: colorName
                )
            )
        }

        return WidgetSnapshot(
            dayKey: dayKey,
            date: date,
            totalDue: dueHabits.count,
            completedCount: completedCount,
            isContentPrivacyEnabled: isContentPrivacyEnabled,
            items: items
        )
    }

    static func midnightRolloverDate(from date: Date, calendar: Calendar = DayKey.isoCalendar()) -> Date {
        let startOfToday = calendar.startOfDay(for: date)
        return calendar.date(byAdding: .day, value: 1, to: startOfToday)
            ?? date.addingTimeInterval(24 * 60 * 60)
    }

    @MainActor
    static func loadFromStore(
        appGroupID: String,
        date: Date = Date(),
        calendar: Calendar = DayKey.isoCalendar()
    ) -> WidgetSnapshot {
        let privacyStore = PrivacySettingsStore(appGroupID: appGroupID)
        let isRedacted = privacyStore.isContentPrivacyEnabled
        let today = DayKey.dayKey(for: date, calendar: calendar)

        guard let storeResult = try? HabitoStore.makeContainer(appGroupID: appGroupID) else {
            return WidgetSnapshot(
                dayKey: today,
                date: date,
                totalDue: 0,
                completedCount: 0,
                isContentPrivacyEnabled: isRedacted,
                items: []
            )
        }

        let context = ModelContext(storeResult.container)
        let habitDescriptor = FetchDescriptor<Habit>(
            predicate: #Predicate { $0.deletedAt == nil },
            sortBy: [SortDescriptor(\.sortOrder), SortDescriptor(\.createdAt)]
        )
        let stepDescriptor = FetchDescriptor<RoutineStep>(
            predicate: #Predicate { $0.deletedAt == nil },
            sortBy: [SortDescriptor(\.sortOrder), SortDescriptor(\.createdAt)]
        )
        let weekKeys = Set(today.weekDays(calendar: calendar).map(\.rawValue))
        let minKey = weekKeys.min() ?? today.rawValue
        let maxKey = weekKeys.max() ?? today.rawValue

        let checkInDescriptor = FetchDescriptor<HabitCheckIn>(
            predicate: #Predicate { $0.deletedAt == nil && $0.dayKey >= minKey && $0.dayKey <= maxKey }
        )
        let stepCheckInDescriptor = FetchDescriptor<RoutineStepCheckIn>(
            predicate: #Predicate { $0.deletedAt == nil && $0.dayKey >= minKey && $0.dayKey <= maxKey }
        )

        let habits = ((try? context.fetch(habitDescriptor)) ?? []).map(\.snapshot)
        let steps = ((try? context.fetch(stepDescriptor)) ?? []).map(\.snapshot)
        let checkIns = ((try? context.fetch(checkInDescriptor)) ?? []).compactMap(\.snapshot)
        let stepCheckIns = ((try? context.fetch(stepCheckInDescriptor)) ?? []).compactMap(\.snapshot)

        return build(
            habits: habits,
            steps: steps,
            checkIns: checkIns,
            stepCheckIns: stepCheckIns,
            dayKey: today,
            date: date,
            isContentPrivacyEnabled: isRedacted,
            calendar: calendar
        )
    }

    private static func detailSummary(
        for habit: HabitSnapshot,
        steps: [StepSnapshot],
        checkIns: [CheckInSnapshot],
        stepCheckIns: [StepCheckInSnapshot],
        dayKey: DayKey
    ) -> String? {
        switch habit.kind {
        case .binary:
            return nil
        case .quantity:
            guard let target = habit.quantityTarget, target > 0 else { return nil }
            let value = checkIns.first {
                $0.deletedAt == nil && $0.habitID == habit.id && $0.dayKey == dayKey
            }?.value ?? 0
            let unit = habit.quantityUnit ?? ""
            return unit.isEmpty
                ? "\(formattedNumber(value)) / \(formattedNumber(target))"
                : "\(formattedNumber(value)) / \(formattedNumber(target)) \(unit)"
        case .quit:
            guard let state = ScheduleEngine.quitState(habitID: habit.id, checkIns: checkIns, on: dayKey) else {
                return nil
            }
            return state == .clean ? "Clean" : "Slip"
        case .routine:
            let activeSteps = steps.filter { $0.deletedAt == nil && $0.habitID == habit.id }
            guard !activeSteps.isEmpty else { return nil }
            let doneCount = activeSteps.filter { step in
                stepCheckIns.contains {
                    $0.deletedAt == nil
                        && $0.habitID == habit.id
                        && $0.stepID == step.id
                        && $0.dayKey == dayKey
                        && $0.done
                }
            }.count
            return "\(doneCount)/\(activeSteps.count) steps"
        }
    }

    private static func formattedNumber(_ value: Double) -> String {
        if value.rounded() == value {
            return String(Int(value))
        }
        return String(format: "%.1f", value)
    }
}

nonisolated enum WidgetReloadHelper {
    static func reloadAllTimelines() {
        #if canImport(WidgetKit)
        WidgetCenter.shared.reloadAllTimelines()
        #endif
    }
}
