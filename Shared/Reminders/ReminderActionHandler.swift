import Foundation
import SwiftData

@MainActor
final class ReminderActionHandler {
    enum ActionResult: Equatable, Sendable {
        case completed
        case snoozed
        case ignored
    }

    private let context: ModelContext
    private let checkInService: CheckInService
    private let scheduler: ReminderScheduler
    private let onDataChanged: (@MainActor () -> Void)?

    init(
        context: ModelContext,
        checkInService: CheckInService,
        scheduler: ReminderScheduler,
        onDataChanged: (@MainActor () -> Void)? = nil
    ) {
        self.context = context
        self.checkInService = checkInService
        self.scheduler = scheduler
        self.onDataChanged = onDataChanged
    }

    func handle(
        actionIdentifier: String,
        userInfo: [String: String],
        isContentPrivacyEnabled: Bool? = nil
    ) async throws -> ActionResult {
        guard let habitIDString = userInfo[ReminderIdentifiers.userInfoHabitID],
              let habitID = UUID(uuidString: habitIDString),
              let dayKeyString = userInfo[ReminderIdentifiers.userInfoDayKey],
              let dayKey = DayKey(rawValue: dayKeyString)
        else {
            return .ignored
        }

        let habit: Habit
        do {
            habit = try StoreHelpers.requireActiveHabit(id: habitID, in: context)
        } catch StoreError.notFound {
            return .ignored
        }

        let habitSnapshot = habit.snapshot
        let checkIns = try checkInService.checkIns(on: dayKey).compactMap(\.snapshot)
        let steps = try fetchActiveSteps(for: habitID).map(\.snapshot)
        let stepCheckIns = try checkInService.stepCheckIns(on: dayKey).compactMap(\.snapshot)

        let alreadyCompleted = ScheduleEngine.isHabitCompleted(
            habit: habitSnapshot,
            steps: steps,
            checkIns: checkIns,
            stepCheckIns: stepCheckIns,
            on: dayKey
        )

        switch actionIdentifier {
        case ReminderIdentifiers.markDoneActionID, ReminderIdentifiers.markCleanActionID:
            if alreadyCompleted {
                await scheduler.cancelSnoozes(for: habitID, on: dayKey)
                return .ignored
            }
            switch habitSnapshot.kind {
            case .binary:
                guard actionIdentifier == ReminderIdentifiers.markDoneActionID else { return .ignored }
                try checkInService.toggleBinary(habitID: habitID, on: dayKey)
            case .quantity:
                guard actionIdentifier == ReminderIdentifiers.markDoneActionID,
                      let target = habitSnapshot.quantityTarget, target > 0
                else {
                    return .ignored
                }
                let current = checkIns
                    .first(where: { $0.deletedAt == nil && $0.habitID == habitID && $0.dayKey == dayKey })?
                    .value ?? 0
                try checkInService.setQuantity(habitID: habitID, on: dayKey, exact: max(current, target))
            case .quit:
                guard actionIdentifier == ReminderIdentifiers.markCleanActionID else { return .ignored }
                try checkInService.logQuit(habitID: habitID, on: dayKey, state: .clean)
            case .routine:
                guard actionIdentifier == ReminderIdentifiers.markDoneActionID else { return .ignored }
                try checkInService.markRoutineDone(habitID: habitID, on: dayKey)
            }
            await scheduler.cancelSnoozes(for: habitID, on: dayKey)
            onDataChanged?()
            return .completed

        case ReminderIdentifiers.snoozeOneHourActionID:
            if alreadyCompleted {
                await scheduler.cancelSnoozes(for: habitID, on: dayKey)
                return .ignored
            }
            let scheduled = try await scheduler.scheduleSnooze(
                habit: habitSnapshot,
                dayKey: dayKey,
                steps: steps,
                stepCheckIns: stepCheckIns,
                isContentPrivacyEnabled: isContentPrivacyEnabled
            )
            return scheduled == nil ? .ignored : .snoozed

        default:
            return .ignored
        }
    }

    private func fetchActiveSteps(for habitID: UUID) throws -> [RoutineStep] {
        try context.fetch(
            FetchDescriptor<RoutineStep>(
                predicate: #Predicate { $0.habitID == habitID && $0.deletedAt == nil },
                sortBy: [SortDescriptor(\.sortOrder)]
            )
        )
    }
}
