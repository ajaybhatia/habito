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
        try StoreHelpers.saveOrRollback(context)
        return group
    }

    func updateGroup(id: UUID, name: String) throws {
        let validatedName = try HabitValidator.validateGroupName(name)
        let group = try requireActiveGroup(id: id)
        group.name = validatedName
        StoreHelpers.stamp(group, at: clock.now(), deviceID: deviceID)
        try StoreHelpers.saveOrRollback(context)
    }

    func deleteGroup(id: UUID) throws {
        let group = try requireActiveGroup(id: id)
        let now = clock.now()
        StoreHelpers.softDelete(group, at: now, deviceID: deviceID)

        let members = try context.fetch(
            FetchDescriptor<Habit>(predicate: #Predicate { $0.groupID == id && $0.deletedAt == nil })
        )
        for habit in members {
            habit.groupID = nil
            StoreHelpers.stamp(habit, at: now, deviceID: deviceID)
        }
        try StoreHelpers.saveOrRollback(context)
    }

    func reorderGroups(orderedIDs: [UUID]) throws {
        try reorder(try activeGroups(), orderedIDs: orderedIDs, at: clock.now()) { group, index in
            group.sortOrder = index
        }
        try StoreHelpers.saveOrRollback(context)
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
        try StoreHelpers.saveOrRollback(context)
        return habit
    }

    func updateHabit(id: UUID, with draft: HabitDraft) throws {
        let habit = try StoreHelpers.requireActiveHabit(id: id, in: context)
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
        StoreHelpers.stamp(habit, at: now, deviceID: deviceID)

        if draft.kind == .routine, existingSteps.isEmpty, let steps = validated.steps {
            insertSteps(steps, for: habit.id, startingOrder: 0, at: now)
        }
        try StoreHelpers.saveOrRollback(context)
    }

    func deleteHabit(id: UUID) throws {
        let habit = try StoreHelpers.requireActiveHabit(id: id, in: context)
        let now = clock.now()
        StoreHelpers.softDelete(habit, at: now, deviceID: deviceID)

        let steps = try context.fetch(
            FetchDescriptor<RoutineStep>(predicate: #Predicate { $0.habitID == id && $0.deletedAt == nil })
        )
        for step in steps {
            StoreHelpers.softDelete(step, at: now, deviceID: deviceID)
        }

        let checkIns = try context.fetch(
            FetchDescriptor<HabitCheckIn>(predicate: #Predicate { $0.habitID == id && $0.deletedAt == nil })
        )
        for checkIn in checkIns {
            StoreHelpers.softDelete(checkIn, at: now, deviceID: deviceID)
        }

        let stepCheckIns = try context.fetch(
            FetchDescriptor<RoutineStepCheckIn>(predicate: #Predicate { $0.habitID == id && $0.deletedAt == nil })
        )
        for stepCheckIn in stepCheckIns {
            StoreHelpers.softDelete(stepCheckIn, at: now, deviceID: deviceID)
        }

        try StoreHelpers.saveOrRollback(context)
    }

    func setGroupMembership(habitID: UUID, groupID: UUID?) throws {
        let habit = try StoreHelpers.requireActiveHabit(id: habitID, in: context)
        if let groupID {
            _ = try requireActiveGroup(id: groupID)
        }
        habit.groupID = groupID
        StoreHelpers.stamp(habit, at: clock.now(), deviceID: deviceID)
        try StoreHelpers.saveOrRollback(context)
    }

    func reorderHabits(orderedIDs: [UUID]) throws {
        try reorder(try activeHabits(), orderedIDs: orderedIDs, at: clock.now()) { habit, index in
            habit.sortOrder = index
        }
        try StoreHelpers.saveOrRollback(context)
    }

    // MARK: - Routine steps

    @discardableResult
    func addStep(habitID: UUID, title: String) throws -> RoutineStep {
        let habit = try StoreHelpers.requireActiveHabit(id: habitID, in: context)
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
        StoreHelpers.stamp(habit, at: now, deviceID: deviceID)
        try StoreHelpers.saveOrRollback(context)
        return step
    }

    func updateStep(stepID: UUID, title: String) throws {
        let validatedTitle = try HabitValidator.validateStepTitle(title)
        let step = try StoreHelpers.requireActiveStep(id: stepID, in: context)
        _ = try StoreHelpers.requireActiveHabit(id: step.habitID, in: context)
        step.title = validatedTitle
        StoreHelpers.stamp(step, at: clock.now(), deviceID: deviceID)
        try StoreHelpers.saveOrRollback(context)
    }

    func deleteStep(stepID: UUID) throws {
        let step = try StoreHelpers.requireActiveStep(id: stepID, in: context)
        let habit = try StoreHelpers.requireActiveHabit(id: step.habitID, in: context)
        if habit.kind == .routine {
            let activeCount = try activeSteps(for: habit.id).count
            guard activeCount > 1 else {
                throw ValidationError.routineRequiresStep
            }
        }
        let now = clock.now()
        StoreHelpers.softDelete(step, at: now, deviceID: deviceID)
        StoreHelpers.stamp(habit, at: now, deviceID: deviceID)

        let stepCheckIns = try context.fetch(
            FetchDescriptor<RoutineStepCheckIn>(
                predicate: #Predicate { $0.stepID == stepID && $0.deletedAt == nil }
            )
        )
        for checkIn in stepCheckIns {
            StoreHelpers.softDelete(checkIn, at: now, deviceID: deviceID)
        }
        try StoreHelpers.saveOrRollback(context)
    }

    func reorderSteps(habitID: UUID, orderedIDs: [UUID]) throws {
        let habit = try StoreHelpers.requireActiveHabit(id: habitID, in: context)
        let now = clock.now()
        try reorder(try activeSteps(for: habitID), orderedIDs: orderedIDs, at: now) { step, index in
            step.sortOrder = index
        }
        StoreHelpers.stamp(habit, at: now, deviceID: deviceID)
        try StoreHelpers.saveOrRollback(context)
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
                guard existingStepsCount == 0 else {
                    throw ValidationError.stepsManagedSeparately
                }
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

    private func reorder<T: SyncRecord>(
        _ active: [T],
        orderedIDs: [UUID],
        at now: Date,
        setOrder: (T, Int) -> Void
    ) throws {
        let byID = Dictionary(uniqueKeysWithValues: active.map { ($0.id, $0) })
        guard orderedIDs.count == byID.count,
              Set(orderedIDs).count == orderedIDs.count
        else {
            throw ValidationError.invalidReorderIDs
        }
        let targets = try orderedIDs.map { id -> T in
            guard let record = byID[id] else { throw ValidationError.invalidReorderIDs }
            return record
        }
        for (index, record) in targets.enumerated() {
            setOrder(record, index)
            StoreHelpers.stamp(record, at: now, deviceID: deviceID)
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
}
