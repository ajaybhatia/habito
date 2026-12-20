import Foundation
import SwiftData

final class HabitRepository {
    private let context: ModelContext
    private let clock: any Clock
    private let deviceID: String

    init(
        context: ModelContext,
        clock: any Clock = SystemClock(),
        deviceID: String
    ) {
        self.context = context
        self.clock = clock
        self.deviceID = deviceID
    }

    // MARK: - Queries

    func activeGroups() throws -> [HabitGroup] {
        let descriptor = FetchDescriptor<HabitGroup>(
            predicate: #Predicate { $0.deletedAt == nil },
            sortBy: [SortDescriptor(\.sortOrder), SortDescriptor(\.createdAt)]
        )
        return try context.fetch(descriptor)
    }

    func activeHabits() throws -> [Habit] {
        let descriptor = FetchDescriptor<Habit>(
            predicate: #Predicate { $0.deletedAt == nil },
            sortBy: [SortDescriptor(\.sortOrder), SortDescriptor(\.createdAt)]
        )
        return try context.fetch(descriptor)
    }

    func activeSteps(for habitID: UUID) throws -> [RoutineStep] {
        let descriptor = FetchDescriptor<RoutineStep>(
            predicate: #Predicate { $0.habitID == habitID && $0.deletedAt == nil },
            sortBy: [SortDescriptor(\.sortOrder), SortDescriptor(\.createdAt)]
        )
        return try context.fetch(descriptor)
    }

    // MARK: - Groups

    @discardableResult
    func createGroup(name: String) throws -> HabitGroup {
        let validatedName = try HabitValidator.validateGroupName(name)
        let now = clock.now()
        let nextOrder = (try activeGroups().map(\.sortOrder).max() ?? -1) + 1
        let group = HabitGroup(
            name: validatedName,
            sortOrder: nextOrder,
            createdAt: now,
            updatedAt: now,
            deletedAt: nil,
            isDirty: true,
            modifiedByDeviceID: deviceID
        )
        context.insert(group)
        try saveOrRollback()
        return group
    }

    func updateGroup(id: UUID, name: String) throws {
        let validatedName = try HabitValidator.validateGroupName(name)
        let group = try requireActiveGroup(id: id)
        group.name = validatedName
        stamp(group, at: clock.now())
        try saveOrRollback()
    }

    func deleteGroup(id: UUID) throws {
        let group = try requireActiveGroup(id: id)
        let now = clock.now()
        softDelete(group, at: now)

        let members = try context.fetch(
            FetchDescriptor<Habit>(predicate: #Predicate { $0.groupID == id && $0.deletedAt == nil })
        )
        for habit in members {
            habit.groupID = nil
            stamp(habit, at: now)
        }
        try saveOrRollback()
    }

    func reorderGroups(orderedIDs: [UUID]) throws {
        guard Set(orderedIDs).count == orderedIDs.count else {
            throw ValidationError.invalidReorderIDs
        }
        let groupsByID = Dictionary(uniqueKeysWithValues: try activeGroups().map { ($0.id, $0) })
        let targets = try orderedIDs.map { id -> HabitGroup in
            guard let group = groupsByID[id] else { throw ValidationError.invalidReorderIDs }
            return group
        }
        let now = clock.now()
        for (index, group) in targets.enumerated() {
            group.sortOrder = index
            stamp(group, at: now)
        }
        try saveOrRollback()
    }

    // MARK: - Habits

    @discardableResult
    func createHabit(_ draft: HabitDraft) throws -> Habit {
        let validated = try validateDraft(draft, existingStepsCount: 0, isCreate: true)
        let now = clock.now()
        let nextOrder = (try activeHabits().map(\.sortOrder).max() ?? -1) + 1

        let habit = Habit(
            name: validated.name,
            iconName: validated.iconName,
            colorName: validated.colorName,
            kindRaw: draft.kind.rawValue,
            scheduleRaw: validated.schedule.kind.rawValue,
            weekdays: validated.schedule.sortedWeekdays,
            timesPerWeek: validated.schedule.timesPerWeekValue,
            quantityTarget: validated.quantity?.target,
            quantityUnit: validated.quantity?.unit,
            quantityIncrement: validated.quantity?.increment,
            groupID: validated.groupID,
            sortOrder: nextOrder,
            createdAt: now,
            updatedAt: now,
            deletedAt: nil,
            isDirty: true,
            modifiedByDeviceID: deviceID
        )
        context.insert(habit)

        if draft.kind == .routine, let steps = validated.steps {
            insertSteps(steps, for: habit.id, startingOrder: 0, at: now)
        }
        try saveOrRollback()
        return habit
    }

    func updateHabit(id: UUID, with draft: HabitDraft) throws {
        let habit = try requireActiveHabit(id: id)
        let existingSteps = try activeSteps(for: id)
        let validated = try validateDraft(draft, existingStepsCount: existingSteps.count, isCreate: false)
        let now = clock.now()

        habit.name = validated.name
        habit.iconName = validated.iconName
        habit.colorName = validated.colorName
        habit.kindRaw = draft.kind.rawValue
        habit.scheduleRaw = validated.schedule.kind.rawValue
        habit.weekdays = validated.schedule.sortedWeekdays
        habit.timesPerWeek = validated.schedule.timesPerWeekValue
        habit.quantityTarget = validated.quantity?.target
        habit.quantityUnit = validated.quantity?.unit
        habit.quantityIncrement = validated.quantity?.increment
        habit.groupID = validated.groupID
        stamp(habit, at: now)

        if draft.kind == .routine, existingSteps.isEmpty, let steps = validated.steps {
            insertSteps(steps, for: habit.id, startingOrder: 0, at: now)
        }
        try saveOrRollback()
    }

    func deleteHabit(id: UUID) throws {
        let habit = try requireActiveHabit(id: id)
        let now = clock.now()
        softDelete(habit, at: now)

        let steps = try context.fetch(
            FetchDescriptor<RoutineStep>(predicate: #Predicate { $0.habitID == id && $0.deletedAt == nil })
        )
        for step in steps {
            softDelete(step, at: now)
        }

        let checkIns = try context.fetch(
            FetchDescriptor<HabitCheckIn>(predicate: #Predicate { $0.habitID == id && $0.deletedAt == nil })
        )
        for checkIn in checkIns {
            softDelete(checkIn, at: now)
        }

        let stepCheckIns = try context.fetch(
            FetchDescriptor<RoutineStepCheckIn>(predicate: #Predicate { $0.habitID == id && $0.deletedAt == nil })
        )
        for stepCheckIn in stepCheckIns {
            softDelete(stepCheckIn, at: now)
        }

        try saveOrRollback()
    }

    func setGroupMembership(habitID: UUID, groupID: UUID?) throws {
        let habit = try requireActiveHabit(id: habitID)
        if let groupID {
            _ = try requireActiveGroup(id: groupID)
        }
        habit.groupID = groupID
        stamp(habit, at: clock.now())
        try saveOrRollback()
    }

    func reorderHabits(orderedIDs: [UUID]) throws {
        guard Set(orderedIDs).count == orderedIDs.count else {
            throw ValidationError.invalidReorderIDs
        }
        let habitsByID = Dictionary(uniqueKeysWithValues: try activeHabits().map { ($0.id, $0) })
        let targets = try orderedIDs.map { id -> Habit in
            guard let habit = habitsByID[id] else { throw ValidationError.invalidReorderIDs }
            return habit
        }
        let now = clock.now()
        for (index, habit) in targets.enumerated() {
            habit.sortOrder = index
            stamp(habit, at: now)
        }
        try saveOrRollback()
    }

    // MARK: - Routine steps

    @discardableResult
    func addStep(habitID: UUID, title: String) throws -> RoutineStep {
        let habit = try requireActiveHabit(id: habitID)
        guard habit.kind == .routine else {
            throw ValidationError.invalidHabitKind
        }
        let validatedTitle = try HabitValidator.validateStepTitle(title)
        let existing = try activeSteps(for: habitID)
        guard existing.count < ValidationLimits.maxRoutineSteps else {
            throw ValidationError.tooManyRoutineSteps
        }
        let now = clock.now()
        let nextOrder = (existing.map(\.sortOrder).max() ?? -1) + 1
        let step = RoutineStep(
            habitID: habitID,
            title: validatedTitle,
            sortOrder: nextOrder,
            createdAt: now,
            updatedAt: now,
            deletedAt: nil,
            isDirty: true,
            modifiedByDeviceID: deviceID
        )
        context.insert(step)
        stamp(habit, at: now)
        try saveOrRollback()
        return step
    }

    func updateStep(stepID: UUID, title: String) throws {
        let validatedTitle = try HabitValidator.validateStepTitle(title)
        let step = try requireActiveStep(id: stepID)
        let now = clock.now()
        step.title = validatedTitle
        stamp(step, at: now)
        try saveOrRollback()
    }

    func deleteStep(stepID: UUID) throws {
        let step = try requireActiveStep(id: stepID)
        let habit = try requireActiveHabit(id: step.habitID)
        if habit.kind == .routine {
            let activeCount = try activeSteps(for: habit.id).count
            guard activeCount > 1 else {
                throw ValidationError.routineRequiresStep
            }
        }
        let now = clock.now()
        softDelete(step, at: now)
        stamp(habit, at: now)

        let stepCheckIns = try context.fetch(
            FetchDescriptor<RoutineStepCheckIn>(
                predicate: #Predicate { $0.stepID == stepID && $0.deletedAt == nil }
            )
        )
        for checkIn in stepCheckIns {
            softDelete(checkIn, at: now)
        }
        try saveOrRollback()
    }

    func reorderSteps(habitID: UUID, orderedIDs: [UUID]) throws {
        let habit = try requireActiveHabit(id: habitID)
        guard Set(orderedIDs).count == orderedIDs.count else {
            throw ValidationError.invalidReorderIDs
        }
        let stepsByID = Dictionary(uniqueKeysWithValues: try activeSteps(for: habitID).map { ($0.id, $0) })
        let targets = try orderedIDs.map { id -> RoutineStep in
            guard let step = stepsByID[id] else { throw ValidationError.invalidReorderIDs }
            return step
        }
        let now = clock.now()
        for (index, step) in targets.enumerated() {
            step.sortOrder = index
            stamp(step, at: now)
        }
        stamp(habit, at: now)
        try saveOrRollback()
    }

    // MARK: - Helpers

    private struct ValidatedDraft {
        let name: String
        let iconName: String
        let colorName: String
        let schedule: HabitSchedule
        let quantity: (target: Double, unit: String, increment: Double)?
        let groupID: UUID?
        let steps: [String]?
    }

    private func validateDraft(
        _ draft: HabitDraft,
        existingStepsCount: Int,
        isCreate: Bool
    ) throws -> ValidatedDraft {
        let name = try HabitValidator.validateHabitName(draft.name)
        let iconName = try HabitValidator.validateIcon(draft.iconName)
        let colorName = try HabitValidator.validateColor(draft.colorName)
        let schedule = try HabitValidator.validateSchedule(draft.schedule)

        let quantity: (target: Double, unit: String, increment: Double)?
        if draft.kind == .quantity {
            quantity = try HabitValidator.validateQuantity(
                target: draft.quantityTarget,
                unit: draft.quantityUnit,
                increment: draft.quantityIncrement
            )
        } else {
            quantity = nil
        }

        if let groupID = draft.groupID {
            _ = try requireActiveGroup(id: groupID)
        }

        let steps: [String]?
        if draft.kind == .routine {
            if isCreate {
                steps = try HabitValidator.validateSteps(draft.steps ?? [])
            } else if let draftSteps = draft.steps {
                steps = try HabitValidator.validateSteps(draftSteps)
            } else if existingStepsCount == 0 {
                throw ValidationError.routineRequiresStep
            } else {
                steps = nil
            }
        } else {
            steps = nil
        }

        return ValidatedDraft(
            name: name,
            iconName: iconName,
            colorName: colorName,
            schedule: schedule,
            quantity: quantity,
            groupID: draft.groupID,
            steps: steps
        )
    }

    private func insertSteps(_ titles: [String], for habitID: UUID, startingOrder: Int, at now: Date) {
        for (offset, title) in titles.enumerated() {
            context.insert(
                RoutineStep(
                    habitID: habitID,
                    title: title,
                    sortOrder: startingOrder + offset,
                    createdAt: now,
                    updatedAt: now,
                    deletedAt: nil,
                    isDirty: true,
                    modifiedByDeviceID: deviceID
                )
            )
        }
    }

    private func requireActiveGroup(id: UUID) throws -> HabitGroup {
        var descriptor = FetchDescriptor<HabitGroup>(
            predicate: #Predicate { $0.id == id && $0.deletedAt == nil }
        )
        descriptor.fetchLimit = 1
        guard let group = try context.fetch(descriptor).first else {
            throw StoreError.notFound
        }
        return group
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
