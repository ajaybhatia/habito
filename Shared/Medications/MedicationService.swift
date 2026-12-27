import Foundation
import SwiftData

nonisolated struct DueDoseItem: Equatable, Sendable, Identifiable {
    let medication: MedicationSnapshot
    let dayKey: DayKey
    let timeMinutes: Int
    let status: MedicationDoseStatus
    let dose: MedicationDoseSnapshot?

    var id: String {
        "\(medication.id.uuidString)|\(dayKey.rawValue)|\(timeMinutes)"
    }
}

nonisolated struct MedicationAdherenceSummary: Equatable, Sendable {
    let medicationID: UUID?
    let days: Int
    let taken: Int
    let skipped: Int
    let due: Int

    var rate: Double? {
        guard due > 0 else { return nil }
        return Double(taken) / Double(due)
    }
}

nonisolated enum MedicationAdherenceEngine {
    static func adherence(
        for medication: MedicationSnapshot,
        doses: [MedicationDoseSnapshot],
        days: Int,
        endingAt now: Date,
        calendar: Calendar = DayKey.isoCalendar()
    ) -> MedicationAdherenceSummary {
        guard days > 0 else {
            return MedicationAdherenceSummary(
                medicationID: medication.id,
                days: days,
                taken: 0,
                skipped: 0,
                due: 0
            )
        }

        let endDay = DayKey.dayKey(for: now, calendar: calendar)
        let startDay = endDay.addingDays(-(days - 1), calendar: calendar)

        var doseLookup: [String: MedicationDoseSnapshot] = [:]
        for dose in doses where dose.deletedAt == nil && dose.medicationID == medication.id {
            let key = "\(dose.dayKey.rawValue)|\(dose.timeMinutes)"
            doseLookup[key] = dose
        }

        var dueCount = 0
        var takenCount = 0
        var skippedCount = 0

        for offset in 0..<days {
            let day = startDay.addingDays(offset, calendar: calendar)
            guard medication.isScheduled(on: day, calendar: calendar) else { continue }

            for timeMinutes in medication.timeMinutes {
                let occurrence = MedicationValidator.occurrenceDate(
                    dayKey: day,
                    timeMinutes: timeMinutes,
                    calendar: calendar
                )
                guard occurrence <= now else { continue }
                if let pausedAt = medication.pausedAt, occurrence >= pausedAt {
                    continue
                }
                if medication.pausedPeriods.contains(where: { occurrence >= $0.start && occurrence < $0.end }) {
                    continue
                }

                let key = "\(day.rawValue)|\(timeMinutes)"
                let logged = doseLookup[key]
                if logged == nil {
                    guard occurrence >= medication.createdAt else { continue }
                }

                dueCount += 1
                if let logged {
                    switch logged.state {
                    case .taken: takenCount += 1
                    case .skipped: skippedCount += 1
                    }
                }
            }
        }

        return MedicationAdherenceSummary(
            medicationID: medication.id,
            days: days,
            taken: takenCount,
            skipped: skippedCount,
            due: dueCount
        )
    }

    static func overallAdherence(
        medications: [MedicationSnapshot],
        doses: [MedicationDoseSnapshot],
        days: Int,
        endingAt now: Date,
        calendar: Calendar = DayKey.isoCalendar()
    ) -> MedicationAdherenceSummary {
        var totalDue = 0
        var totalTaken = 0
        var totalSkipped = 0

        for medication in medications where medication.deletedAt == nil {
            let summary = adherence(
                for: medication,
                doses: doses,
                days: days,
                endingAt: now,
                calendar: calendar
            )
            totalDue += summary.due
            totalTaken += summary.taken
            totalSkipped += summary.skipped
        }

        return MedicationAdherenceSummary(
            medicationID: nil,
            days: days,
            taken: totalTaken,
            skipped: totalSkipped,
            due: totalDue
        )
    }
}

/// Service managing medications, schedules, dose logs, and adherence summaries.
final class MedicationService {
    private let context: ModelContext
    private let clock: any Clock
    private let deviceID: String
    private let calendarProvider: () -> Calendar

    init(
        context: ModelContext,
        clock: any Clock = SystemClock(),
        deviceID: String,
        calendarProvider: @escaping () -> Calendar = { DayKey.isoCalendar() }
    ) {
        self.context = context
        self.clock = clock
        self.deviceID = deviceID
        self.calendarProvider = calendarProvider
    }

    // MARK: - Medication CRUD

    func medications(includeInactive: Bool = true) throws -> [Medication] {
        let descriptor = FetchDescriptor<Medication>(
            predicate: #Predicate { $0.deletedAt == nil },
            sortBy: [SortDescriptor(\.createdAt, order: .forward)]
        )
        let records = try context.fetch(descriptor)
        if includeInactive {
            return records
        }
        return records.filter(\.isActive)
    }

    func medication(id: UUID) throws -> Medication? {
        var descriptor = FetchDescriptor<Medication>(
            predicate: #Predicate { $0.id == id && $0.deletedAt == nil }
        )
        descriptor.fetchLimit = 1
        return try context.fetch(descriptor).first
    }

    @discardableResult
    func createMedication(_ draft: MedicationDraft) throws -> Medication {
        let validated = try MedicationValidator.validate(draft)
        let now = clock.now()
        let medication = Medication(
            name: validated.name,
            doseAmount: validated.doseAmount,
            doseUnitRaw: validated.doseUnit.rawValue,
            scheduleRaw: validated.schedule.rawValue,
            weekdays: validated.weekdays,
            timeMinutes: validated.timeMinutes,
            notes: validated.notes,
            isActive: true,
            pausedAt: nil,
            createdAt: now,
            updatedAt: now,
            deletedAt: nil,
            isDirty: true,
            modifiedByDeviceID: deviceID
        )
        context.insert(medication)
        try StoreHelpers.saveOrRollback(context)
        return medication
    }

    @discardableResult
    func updateMedication(id: UUID, _ draft: MedicationDraft) throws -> Medication {
        guard let existing = try medication(id: id) else {
            throw MedicationValidationError.notFound
        }
        let validated = try MedicationValidator.validate(draft)
        existing.name = validated.name
        existing.doseAmount = validated.doseAmount
        existing.doseUnitRaw = validated.doseUnit.rawValue
        existing.scheduleRaw = validated.schedule.rawValue
        existing.weekdays = validated.weekdays
        existing.timeMinutes = validated.timeMinutes
        existing.notes = validated.notes
        StoreHelpers.stamp(existing, at: clock.now(), deviceID: deviceID)
        try StoreHelpers.saveOrRollback(context)
        return existing
    }

    @discardableResult
    func pauseMedication(id: UUID) throws -> Medication {
        guard let existing = try medication(id: id) else {
            throw MedicationValidationError.notFound
        }
        let now = clock.now()
        existing.isActive = false
        if existing.pausedAt == nil {
            existing.pausedAt = now
        }
        StoreHelpers.stamp(existing, at: now, deviceID: deviceID)
        try StoreHelpers.saveOrRollback(context)
        return existing
    }

    @discardableResult
    func resumeMedication(id: UUID) throws -> Medication {
        guard let existing = try medication(id: id) else {
            throw MedicationValidationError.notFound
        }
        let now = clock.now()
        if let pausedAt = existing.pausedAt {
            existing.pausedPeriods.append(PausedPeriod(start: pausedAt, end: now))
        }
        existing.isActive = true
        existing.pausedAt = nil
        StoreHelpers.stamp(existing, at: now, deviceID: deviceID)
        try StoreHelpers.saveOrRollback(context)
        return existing
    }

    func deleteMedication(id: UUID) throws {
        guard let existing = try medication(id: id) else { return }
        let now = clock.now()
        StoreHelpers.softDelete(existing, at: now, deviceID: deviceID)

        let doseDescriptor = FetchDescriptor<MedicationDose>(
            predicate: #Predicate { $0.medicationID == id && $0.deletedAt == nil }
        )
        let doses = try context.fetch(doseDescriptor)
        for dose in doses {
            StoreHelpers.softDelete(dose, at: now, deviceID: deviceID)
        }
        try StoreHelpers.saveOrRollback(context)
    }

    // MARK: - Dose Logging

    @discardableResult
    func logDose(
        medicationID: UUID,
        dayKey: DayKey,
        timeMinutes: Int,
        state: MedicationDoseState,
        reason: MedicationSkipReason? = nil,
        note: String? = nil
    ) throws -> MedicationDose {
        guard try medication(id: medicationID) != nil else {
            throw MedicationValidationError.notFound
        }
        let validTime = try MedicationValidator.validateTimeMinutes(timeMinutes)
        let now = clock.now()
        try MedicationValidator.validateNotFutureDose(
            dayKey: dayKey,
            timeMinutes: validTime,
            now: now,
            calendar: calendarProvider()
        )
        let validNote = try MedicationValidator.validateOptionalDoseNote(note)
        let effectiveReason = state == .skipped ? reason?.rawValue : nil

        let targetID = MedicationDose.deterministicID(
            medicationID: medicationID,
            dayKey: dayKey,
            timeMinutes: validTime
        )
        var descriptor = FetchDescriptor<MedicationDose>(
            predicate: #Predicate { $0.id == targetID }
        )
        descriptor.fetchLimit = 1

        if let existing = try context.fetch(descriptor).first {
            existing.stateRaw = state.rawValue
            existing.reasonRaw = effectiveReason
            existing.note = validNote
            existing.deletedAt = nil
            StoreHelpers.stamp(existing, at: now, deviceID: deviceID)
            try StoreHelpers.saveOrRollback(context)
            return existing
        }

        let dose = MedicationDose(
            id: targetID,
            medicationID: medicationID,
            dayKey: dayKey.rawValue,
            timeMinutes: validTime,
            stateRaw: state.rawValue,
            reasonRaw: effectiveReason,
            note: validNote,
            updatedAt: now,
            deletedAt: nil,
            isDirty: true,
            modifiedByDeviceID: deviceID
        )
        context.insert(dose)
        try StoreHelpers.saveOrRollback(context)
        return dose
    }

    func deleteDose(medicationID: UUID, dayKey: DayKey, timeMinutes: Int) throws {
        let targetID = MedicationDose.deterministicID(
            medicationID: medicationID,
            dayKey: dayKey,
            timeMinutes: timeMinutes
        )
        var descriptor = FetchDescriptor<MedicationDose>(
            predicate: #Predicate { $0.id == targetID && $0.deletedAt == nil }
        )
        descriptor.fetchLimit = 1
        guard let existing = try context.fetch(descriptor).first else { return }
        StoreHelpers.softDelete(existing, at: clock.now(), deviceID: deviceID)
        try StoreHelpers.saveOrRollback(context)
    }

    // MARK: - Queries

    func dueDoses(on dayKey: DayKey) throws -> [DueDoseItem] {
        let calendar = calendarProvider()
        let activeMeds = try medications(includeInactive: false)
        let dayRaw = dayKey.rawValue
        let doseDescriptor = FetchDescriptor<MedicationDose>(
            predicate: #Predicate { $0.dayKey == dayRaw && $0.deletedAt == nil }
        )
        let doses = try context.fetch(doseDescriptor)
        var doseByKey: [String: MedicationDoseSnapshot] = [:]
        for dose in doses {
            guard let snap = dose.snapshot else { continue }
            doseByKey["\(snap.medicationID.uuidString)|\(snap.timeMinutes)"] = snap
        }

        var items: [DueDoseItem] = []
        for med in activeMeds where med.isScheduled(on: dayKey, calendar: calendar) {
            let medSnap = med.snapshot
            for timeMinutes in med.timeMinutes {
                let logged = doseByKey["\(med.id.uuidString)|\(timeMinutes)"]
                let status: MedicationDoseStatus
                if let logged {
                    status = logged.state == .taken ? .taken : .skipped
                } else {
                    status = .due
                }
                items.append(
                    DueDoseItem(
                        medication: medSnap,
                        dayKey: dayKey,
                        timeMinutes: timeMinutes,
                        status: status,
                        dose: logged
                    )
                )
            }
        }

        return items.sorted { lhs, rhs in
            if lhs.timeMinutes != rhs.timeMinutes {
                return lhs.timeMinutes < rhs.timeMinutes
            }
            return lhs.medication.name.localizedCaseInsensitiveCompare(rhs.medication.name) == .orderedAscending
        }
    }

    func adherence(days: Int, medicationID: UUID? = nil) throws -> MedicationAdherenceSummary {
        let now = clock.now()
        let calendar = calendarProvider()
        let endDay = DayKey.dayKey(for: now, calendar: calendar)
        let startDay = endDay.addingDays(-(max(days, 1) - 1), calendar: calendar)
        let startRaw = startDay.rawValue
        let endRaw = endDay.rawValue

        if let medicationID {
            guard let med = try medication(id: medicationID) else {
                throw MedicationValidationError.notFound
            }
            let doseDescriptor = FetchDescriptor<MedicationDose>(
                predicate: #Predicate {
                    $0.medicationID == medicationID
                        && $0.dayKey >= startRaw
                        && $0.dayKey <= endRaw
                        && $0.deletedAt == nil
                }
            )
            let doseSnapshots = try context.fetch(doseDescriptor).compactMap(\.snapshot)
            return MedicationAdherenceEngine.adherence(
                for: med.snapshot,
                doses: doseSnapshots,
                days: days,
                endingAt: now,
                calendar: calendar
            )
        }

        let meds = try medications(includeInactive: true).map(\.snapshot)
        let doseDescriptor = FetchDescriptor<MedicationDose>(
            predicate: #Predicate {
                $0.dayKey >= startRaw
                    && $0.dayKey <= endRaw
                    && $0.deletedAt == nil
            }
        )
        let doseSnapshots = try context.fetch(doseDescriptor).compactMap(\.snapshot)
        return MedicationAdherenceEngine.overallAdherence(
            medications: meds,
            doses: doseSnapshots,
            days: days,
            endingAt: now,
            calendar: calendar
        )
    }
}
