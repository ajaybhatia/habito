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
    private let medicationService: MedicationService?
    private let scheduler: ReminderScheduler
    private let onDataChanged: (@MainActor () -> Void)?

    init(
        context: ModelContext,
        checkInService: CheckInService,
        medicationService: MedicationService? = nil,
        scheduler: ReminderScheduler,
        onDataChanged: (@MainActor () -> Void)? = nil
    ) {
        self.context = context
        self.checkInService = checkInService
        self.medicationService = medicationService
        self.scheduler = scheduler
        self.onDataChanged = onDataChanged
    }

    func handle(
        actionIdentifier: String,
        userInfo: [String: String],
        isContentPrivacyEnabled: Bool? = nil
    ) async throws -> ActionResult {
        if userInfo[ReminderIdentifiers.userInfoMedicationID] != nil {
            return try await handleMedicationAction(
                actionIdentifier: actionIdentifier,
                userInfo: userInfo,
                isContentPrivacyEnabled: isContentPrivacyEnabled
            )
        }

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
                try checkInService.setQuantity(habitID: habitID, on: dayKey, exact: target)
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

    private func handleMedicationAction(
        actionIdentifier: String,
        userInfo: [String: String],
        isContentPrivacyEnabled: Bool?
    ) async throws -> ActionResult {
        guard let medicationService,
              let medIDString = userInfo[ReminderIdentifiers.userInfoMedicationID],
              let medicationID = UUID(uuidString: medIDString),
              let dayKeyString = userInfo[ReminderIdentifiers.userInfoDayKey],
              let dayKey = DayKey(rawValue: dayKeyString),
              let timeString = userInfo[ReminderIdentifiers.userInfoTimeMinutes],
              let timeMinutes = Int(timeString)
        else {
            return .ignored
        }

        guard let medication = try medicationService.medication(id: medicationID),
              medication.isActive,
              medication.timeMinutes.contains(timeMinutes)
        else {
            return .ignored
        }

        let doseID = MedicationDose.deterministicID(
            medicationID: medicationID,
            dayKey: dayKey,
            timeMinutes: timeMinutes
        )
        var existingDescriptor = FetchDescriptor<MedicationDose>(
            predicate: #Predicate { $0.id == doseID && $0.deletedAt == nil }
        )
        existingDescriptor.fetchLimit = 1
        let alreadyLogged = (try context.fetch(existingDescriptor).first) != nil

        switch actionIdentifier {
        case ReminderIdentifiers.medTakenActionID:
            if alreadyLogged {
                await scheduler.cancelMedicationSnoozes(
                    for: medicationID,
                    on: dayKey,
                    timeMinutes: timeMinutes
                )
                return .ignored
            }
            try medicationService.logDose(
                medicationID: medicationID,
                dayKey: dayKey,
                timeMinutes: timeMinutes,
                state: .taken
            )
            await scheduler.cancelMedicationSnoozes(
                for: medicationID,
                on: dayKey,
                timeMinutes: timeMinutes
            )
            onDataChanged?()
            return .completed

        case ReminderIdentifiers.medSkippedActionID:
            if alreadyLogged {
                await scheduler.cancelMedicationSnoozes(
                    for: medicationID,
                    on: dayKey,
                    timeMinutes: timeMinutes
                )
                return .ignored
            }
            try medicationService.logDose(
                medicationID: medicationID,
                dayKey: dayKey,
                timeMinutes: timeMinutes,
                state: .skipped
            )
            await scheduler.cancelMedicationSnoozes(
                for: medicationID,
                on: dayKey,
                timeMinutes: timeMinutes
            )
            onDataChanged?()
            return .completed

        case ReminderIdentifiers.snoozeOneHourActionID:
            if alreadyLogged {
                await scheduler.cancelMedicationSnoozes(
                    for: medicationID,
                    on: dayKey,
                    timeMinutes: timeMinutes
                )
                return .ignored
            }
            let scheduled = try await scheduler.scheduleMedicationSnooze(
                medication: medication.snapshot,
                dayKey: dayKey,
                timeMinutes: timeMinutes,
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
