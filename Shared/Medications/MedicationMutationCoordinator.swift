import Foundation

/// Applies medication mutations and requests reminder reconciliation after each
/// successful change so scheduled MED_DOSE reminders follow the stored state.
@MainActor
struct MedicationMutationCoordinator {
    private let service: MedicationService
    private let reconcileReminders: @MainActor () -> Void

    init(
        service: MedicationService,
        reconcileReminders: @escaping @MainActor () -> Void
    ) {
        self.service = service
        self.reconcileReminders = reconcileReminders
    }

    @discardableResult
    func createMedication(_ draft: MedicationDraft) throws -> Medication {
        let medication = try service.createMedication(draft)
        reconcileReminders()
        return medication
    }

    /// Creates a medication, requests notification authorization if needed, then
    /// reconciles reminders so the first medication can schedule MED_DOSE alerts.
    @discardableResult
    func createMedicationAndRequestAuthorization(
        _ draft: MedicationDraft,
        requestAuthorization: @MainActor () async -> Bool
    ) async throws -> Medication {
        let medication = try service.createMedication(draft)
        _ = await requestAuthorization()
        reconcileReminders()
        return medication
    }

    @discardableResult
    func updateMedication(id: UUID, _ draft: MedicationDraft) throws -> Medication {
        let medication = try service.updateMedication(id: id, draft)
        reconcileReminders()
        return medication
    }

    @discardableResult
    func pauseMedication(id: UUID) throws -> Medication {
        let medication = try service.pauseMedication(id: id)
        reconcileReminders()
        return medication
    }

    @discardableResult
    func resumeMedication(id: UUID) throws -> Medication {
        let medication = try service.resumeMedication(id: id)
        reconcileReminders()
        return medication
    }

    func deleteMedication(id: UUID) throws {
        try service.deleteMedication(id: id)
        reconcileReminders()
    }

    @discardableResult
    func logDose(
        medicationID: UUID,
        dayKey: DayKey,
        timeMinutes: Int,
        state: MedicationDoseState,
        reason: MedicationSkipReason? = nil,
        note: String? = nil
    ) throws -> MedicationDose {
        let dose = try service.logDose(
            medicationID: medicationID,
            dayKey: dayKey,
            timeMinutes: timeMinutes,
            state: state,
            reason: reason,
            note: note
        )
        reconcileReminders()
        return dose
    }
}
