import Foundation
import SwiftData

final class CheckInService {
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

    // MARK: - Date-scoped queries

    func checkIns(on dayKey: DayKey) throws -> [HabitCheckIn] {
        let key = dayKey.rawValue
        let descriptor = FetchDescriptor<HabitCheckIn>(
            predicate: #Predicate { $0.dayKey == key && $0.deletedAt == nil }
        )
        return try context.fetch(descriptor)
    }

    func stepCheckIns(on dayKey: DayKey) throws -> [RoutineStepCheckIn] {
        let key = dayKey.rawValue
        let descriptor = FetchDescriptor<RoutineStepCheckIn>(
            predicate: #Predicate { $0.dayKey == key && $0.deletedAt == nil }
        )
        return try context.fetch(descriptor)
    }

    // MARK: - Binary

    @discardableResult
    func toggleBinary(habitID: UUID, on dayKey: DayKey) throws -> HabitCheckIn {
        let now = try validateDateAndNow(dayKey)
        let habit = try requireActiveHabit(id: habitID)
        guard habit.kind == .binary else {
            throw ValidationError.invalidHabitKind
        }
        let id = DeterministicID.habitCheckInID(habitID: habitID, dayKey: dayKey)
        let row: HabitCheckIn
        if let existing = try fetchCheckIn(id: id) {
            existing.stateRaw = CheckInState.done.rawValue
            if existing.deletedAt == nil {
                softDelete(existing, at: now)
            } else {
                existing.deletedAt = nil
                stamp(existing, at: now)
            }
            row = existing
        } else {
            row = HabitCheckIn(
                id: id,
                habitID: habitID,
                dayKey: dayKey.rawValue,
                stateRaw: CheckInState.done.rawValue,
                value: nil,
                note: nil,
                createdAt: now,
                updatedAt: now,
                deletedAt: nil,
                isDirty: true,
                modifiedByDeviceID: deviceID
            )
            context.insert(row)
        }
        try saveOrRollback()
        return row
    }

    // MARK: - Quantity

    @discardableResult
    func setQuantity(habitID: UUID, on dayKey: DayKey, add delta: Double) throws -> HabitCheckIn? {
        guard delta.isFinite else {
            throw ValidationError.invalidQuantityValue
        }
        let now = try validateDateAndNow(dayKey)
        let habit = try requireActiveHabit(id: habitID)
        guard habit.kind == .quantity else {
            throw ValidationError.invalidHabitKind
        }
        let id = DeterministicID.habitCheckInID(habitID: habitID, dayKey: dayKey)
        let existing = try fetchCheckIn(id: id)
        let current = (existing?.deletedAt == nil ? existing?.value : 0) ?? 0
        let next = max(0, current + delta)
        return try writeQuantity(
            habitID: habitID,
            dayKey: dayKey,
            id: id,
            existing: existing,
            total: next,
            at: now
        )
    }

    @discardableResult
    func setQuantity(habitID: UUID, on dayKey: DayKey, exact value: Double) throws -> HabitCheckIn? {
        guard value.isFinite, value >= 0 else {
            throw ValidationError.invalidQuantityValue
        }
        let now = try validateDateAndNow(dayKey)
        let habit = try requireActiveHabit(id: habitID)
        guard habit.kind == .quantity else {
            throw ValidationError.invalidHabitKind
        }
        let id = DeterministicID.habitCheckInID(habitID: habitID, dayKey: dayKey)
        let existing = try fetchCheckIn(id: id)
        return try writeQuantity(
            habitID: habitID,
            dayKey: dayKey,
            id: id,
            existing: existing,
            total: value,
            at: now
        )
    }

    // MARK: - Quit

    @discardableResult
    func logQuit(habitID: UUID, on dayKey: DayKey, state: QuitState) throws -> HabitCheckIn {
        let now = try validateDateAndNow(dayKey)
        let habit = try requireActiveHabit(id: habitID)
        guard habit.kind == .quit else {
            throw ValidationError.invalidHabitKind
        }
        let id = DeterministicID.habitCheckInID(habitID: habitID, dayKey: dayKey)
        let row: HabitCheckIn
        if let existing = try fetchCheckIn(id: id) {
            existing.stateRaw = state.checkInState.rawValue
            existing.deletedAt = nil
            stamp(existing, at: now)
            row = existing
        } else {
            row = HabitCheckIn(
                id: id,
                habitID: habitID,
                dayKey: dayKey.rawValue,
                stateRaw: state.checkInState.rawValue,
                value: nil,
                note: nil,
                createdAt: now,
                updatedAt: now,
                deletedAt: nil,
                isDirty: true,
                modifiedByDeviceID: deviceID
            )
            context.insert(row)
        }
        try saveOrRollback()
        return row
    }

    @discardableResult
    func logQuit(habitID: UUID, on dayKey: DayKey, stateRaw: String) throws -> HabitCheckIn {
        let state = try HabitValidator.validateQuitState(stateRaw)
        return try logQuit(habitID: habitID, on: dayKey, state: state)
    }

    // MARK: - Routine steps

    @discardableResult
    func toggleStep(stepID: UUID, on dayKey: DayKey) throws -> RoutineStepCheckIn {
        let now = try validateDateAndNow(dayKey)
        let step = try requireActiveStep(id: stepID)
        let habit = try requireActiveHabit(id: step.habitID)
        guard habit.kind == .routine else {
            throw ValidationError.invalidHabitKind
        }
        let id = DeterministicID.stepCheckInID(stepID: stepID, dayKey: dayKey)
        let row: RoutineStepCheckIn
        if let existing = try fetchStepCheckIn(id: id) {
            if existing.deletedAt == nil {
                existing.done = false
                softDelete(existing, at: now)
            } else {
                existing.done = true
                existing.deletedAt = nil
                stamp(existing, at: now)
            }
            row = existing
        } else {
            row = RoutineStepCheckIn(
                id: id,
                habitID: habit.id,
                stepID: step.id,
                dayKey: dayKey.rawValue,
                done: true,
                updatedAt: now,
                deletedAt: nil,
                isDirty: true,
                modifiedByDeviceID: deviceID
            )
            context.insert(row)
        }
        try saveOrRollback()
        return row
    }

    func markRoutineDone(habitID: UUID, on dayKey: DayKey) throws {
        let now = try validateDateAndNow(dayKey)
        let habit = try requireActiveHabit(id: habitID)
        guard habit.kind == .routine else {
            throw ValidationError.invalidHabitKind
        }
        let steps = try context.fetch(
            FetchDescriptor<RoutineStep>(
                predicate: #Predicate { $0.habitID == habitID && $0.deletedAt == nil },
                sortBy: [SortDescriptor(\.sortOrder)]
            )
        )
        guard !steps.isEmpty else {
            throw ValidationError.routineRequiresStep
        }
        for step in steps {
            let id = DeterministicID.stepCheckInID(stepID: step.id, dayKey: dayKey)
            if let existing = try fetchStepCheckIn(id: id) {
                existing.done = true
                existing.deletedAt = nil
                stamp(existing, at: now)
            } else {
                context.insert(
                    RoutineStepCheckIn(
                        id: id,
                        habitID: habitID,
                        stepID: step.id,
                        dayKey: dayKey.rawValue,
                        done: true,
                        updatedAt: now,
                        deletedAt: nil,
                        isDirty: true,
                        modifiedByDeviceID: deviceID
                    )
                )
            }
        }
        try saveOrRollback()
    }

    func markRoutineNotDone(habitID: UUID, on dayKey: DayKey) throws {
        let now = try validateDateAndNow(dayKey)
        let habit = try requireActiveHabit(id: habitID)
        guard habit.kind == .routine else {
            throw ValidationError.invalidHabitKind
        }
        let key = dayKey.rawValue
        let rows = try context.fetch(
            FetchDescriptor<RoutineStepCheckIn>(
                predicate: #Predicate {
                    $0.habitID == habitID && $0.dayKey == key && $0.deletedAt == nil
                }
            )
        )
        guard !rows.isEmpty else { return }
        for row in rows {
            row.done = false
            softDelete(row, at: now)
        }
        try saveOrRollback()
    }

    // MARK: - Notes

    @discardableResult
    func setNote(habitID: UUID, on dayKey: DayKey, note: String?) throws -> HabitCheckIn? {
        let normalizedNote = try HabitValidator.validateNote(note)
        let now = try validateDateAndNow(dayKey)
        _ = try requireActiveHabit(id: habitID)
        let id = DeterministicID.habitCheckInID(habitID: habitID, dayKey: dayKey)
        guard let existing = try fetchCheckIn(id: id), existing.deletedAt == nil else {
            if normalizedNote == nil {
                return nil
            }
            throw StoreError.notFound
        }
        existing.note = normalizedNote
        stamp(existing, at: now)
        try saveOrRollback()
        return existing
    }

    // MARK: - Helpers

    private func writeQuantity(
        habitID: UUID,
        dayKey: DayKey,
        id: UUID,
        existing: HabitCheckIn?,
        total: Double,
        at now: Date
    ) throws -> HabitCheckIn? {
        if total == 0 {
            guard let existing else { return nil }
            existing.value = 0
            softDelete(existing, at: now)
            try saveOrRollback()
            return existing
        }

        let row: HabitCheckIn
        if let existing {
            existing.stateRaw = CheckInState.done.rawValue
            existing.value = total
            existing.deletedAt = nil
            stamp(existing, at: now)
            row = existing
        } else {
            row = HabitCheckIn(
                id: id,
                habitID: habitID,
                dayKey: dayKey.rawValue,
                stateRaw: CheckInState.done.rawValue,
                value: total,
                note: nil,
                createdAt: now,
                updatedAt: now,
                deletedAt: nil,
                isDirty: true,
                modifiedByDeviceID: deviceID
            )
            context.insert(row)
        }
        try saveOrRollback()
        return row
    }

    private func validateDateAndNow(_ dayKey: DayKey) throws -> Date {
        let now = clock.now()
        let today = DayKey.dayKey(for: now, calendar: calendarProvider())
        try HabitValidator.validateNotFuture(dayKey, today: today)
        return now
    }

    private func requireActiveHabit(id: UUID) throws -> Habit {
        var descriptor = FetchDescriptor<Habit>(
            predicate: #Predicate { $0.id == id && $0.deletedAt == nil }
        )
        descriptor.fetchLimit = 1
        guard let habit = try context.fetch(descriptor).first else {
            throw StoreError.notFound
        }
        return habit
    }

    private func requireActiveStep(id: UUID) throws -> RoutineStep {
        var descriptor = FetchDescriptor<RoutineStep>(
            predicate: #Predicate { $0.id == id && $0.deletedAt == nil }
        )
        descriptor.fetchLimit = 1
        guard let step = try context.fetch(descriptor).first else {
            throw StoreError.notFound
        }
        return step
    }

    private func fetchCheckIn(id: UUID) throws -> HabitCheckIn? {
        var descriptor = FetchDescriptor<HabitCheckIn>(
            predicate: #Predicate { $0.id == id }
        )
        descriptor.fetchLimit = 1
        return try context.fetch(descriptor).first
    }

    private func fetchStepCheckIn(id: UUID) throws -> RoutineStepCheckIn? {
        var descriptor = FetchDescriptor<RoutineStepCheckIn>(
            predicate: #Predicate { $0.id == id }
        )
        descriptor.fetchLimit = 1
        return try context.fetch(descriptor).first
    }

    private func stamp(_ record: any SyncRecord, at now: Date) {
        record.updatedAt = now
        record.isDirty = true
        record.modifiedByDeviceID = deviceID
    }

    private func softDelete(_ record: any SyncRecord, at now: Date) {
        record.deletedAt = now
        stamp(record, at: now)
    }

    private func saveOrRollback() throws {
        do {
            try context.save()
        } catch {
            context.rollback()
            throw StoreError.saveFailed
        }
    }
}
