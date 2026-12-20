import Foundation
import SwiftData
import Testing

struct HabitRepositoryTests {
    private let utc = TimeZone(identifier: "UTC")!

    @Test func createsUpdatesAndPersistsAllHabitKindsAcrossReopen() throws {
        let dir = FileManager.default.temporaryDirectory
            .appendingPathComponent("habito-persist-\(UUID().uuidString)", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: dir) }
        let storeURL = dir.appendingPathComponent("Habito.store")

        let t1 = Date(timeIntervalSince1970: 1_797_700_000)
        let clock = TestClock(t1)
        let deviceID = "device-alpha"

        do {
            let store = try HabitoStore.makeContainer(appGroupID: "group.test.persist", storeURL: storeURL)
            let repo = HabitRepository(context: store.container.mainContext, clock: clock, deviceID: deviceID)

            let group = try repo.createGroup(name: "Wellness")
            let binary = try repo.createHabit(HabitDraft(name: "Meditate", iconName: HabitIcon.brain.rawValue, colorName: HabitColor.teal.rawValue, kind: .binary, groupID: group.id))
            _ = try repo.createHabit(HabitDraft(name: "Water", iconName: HabitIcon.drop.rawValue, colorName: HabitColor.indigo.rawValue, kind: .quantity, quantityTarget: 2000, quantityUnit: "ml", quantityIncrement: 250))
            _ = try repo.createHabit(HabitDraft(name: "No Sugar", iconName: HabitIcon.nosign.rawValue, colorName: HabitColor.coral.rawValue, kind: .quit))
            let routine = try repo.createHabit(HabitDraft(name: "Morning", iconName: HabitIcon.sunMax.rawValue, colorName: HabitColor.amber.rawValue, kind: .routine, steps: ["Hydrate", "Stretch"]))

            #expect(binary.updatedAt == t1)
            #expect(binary.modifiedByDeviceID == deviceID)
            #expect(binary.isDirty)
            #expect(routine.kind == .routine)
        }

        // Reopen a brand-new container on the exact same store URL.
        let reopened = try HabitoStore.makeContainer(appGroupID: "group.test.persist", storeURL: storeURL)
        let repo = HabitRepository(context: reopened.container.mainContext, clock: clock, deviceID: deviceID)
        let habits = try repo.activeHabits()
        #expect(habits.count == 4)
        #expect(Set(habits.map(\.kind)) == [.binary, .quantity, .quit, .routine])
        #expect(try repo.activeGroups().map(\.name) == ["Wellness"])
        let routine = try #require(habits.first { $0.kind == .routine })
        #expect(try repo.activeSteps(for: routine.id).map(\.title) == ["Hydrate", "Stretch"])
    }

    @Test func deletingHabitCascadesSoftDeletesWithOneTimestamp() throws {
        let store = try HabitoStore.makeContainer(appGroupID: "group.test.cascade", inMemory: true)
        let ctx = store.container.mainContext
        let t1 = Date(timeIntervalSince1970: 1_797_700_000)
        let t2 = t1.addingTimeInterval(600)
        let clock = TestClock(t1)
        let day = DayKey.dayKey(for: t1, calendar: DayKey.isoCalendar(timeZone: utc))

        let repo = HabitRepository(context: ctx, clock: clock, deviceID: "dev-1")
        let checkIns = CheckInService(context: ctx, clock: clock, deviceID: "dev-1") {
            DayKey.isoCalendar(timeZone: self.utc)
        }

        let routine = try repo.createHabit(HabitDraft(name: "Routine", kind: .routine, steps: ["A", "B"]))
        let other = try repo.createHabit(HabitDraft(name: "Other", kind: .binary))
        let steps = try repo.activeSteps(for: routine.id)

        try checkIns.toggleStep(stepID: steps[0].id, on: day)
        try checkIns.toggleBinary(habitID: other.id, on: day)

        // Manually attach a HabitCheckIn to the routine ID to verify cascade covers HabitCheckIn too.
        let orphanCheckIn = HabitCheckIn(
            id: DeterministicID.habitCheckInID(habitID: routine.id, dayKey: day),
            habitID: routine.id,
            dayKey: day.rawValue,
            stateRaw: CheckInState.done.rawValue,
            createdAt: t1,
            updatedAt: t1,
            isDirty: true,
            modifiedByDeviceID: "dev-1"
        )
        ctx.insert(orphanCheckIn)
        try ctx.save()

        clock.current = t2
        try repo.deleteHabit(id: routine.id)

        #expect(routine.deletedAt == t2)
        #expect(routine.updatedAt == t2)
        #expect(routine.isDirty)
        let allSteps = try ctx.fetch(FetchDescriptor<RoutineStep>())
        #expect(allSteps.count == 2)
        #expect(allSteps.allSatisfy { $0.deletedAt == t2 && $0.updatedAt == t2 && $0.isDirty })
        let allStepCheckIns = try ctx.fetch(FetchDescriptor<RoutineStepCheckIn>())
        #expect(allStepCheckIns.count == 1)
        #expect(allStepCheckIns[0].deletedAt == t2)
        #expect(orphanCheckIn.deletedAt == t2)

        // Other habit and its check-in are untouched.
        #expect(other.deletedAt == nil)
        #expect(try checkIns.checkIns(on: day).map(\.habitID) == [other.id])
    }

    @Test func editingHabitKeepsHistoryAndReevaluatesSchedule() throws {
        let store = try HabitoStore.makeContainer(appGroupID: "group.test.edit", inMemory: true)
        let ctx = store.container.mainContext
        let t1 = Date(timeIntervalSince1970: 1_797_700_000) // Saturday 2026-12-19 UTC
        let t2 = t1.addingTimeInterval(300)
        let clock = TestClock(t1)
        let calendar = DayKey.isoCalendar(timeZone: utc)
        let saturday = DayKey.dayKey(for: t1, calendar: calendar)

        let repo = HabitRepository(context: ctx, clock: clock, deviceID: "dev-1")
        let checkIns = CheckInService(context: ctx, clock: clock, deviceID: "dev-1") { calendar }

        let habit = try repo.createHabit(HabitDraft(name: "Walk", kind: .binary, schedule: .daily))
        try checkIns.toggleBinary(habitID: habit.id, on: saturday)
        #expect(ScheduleEngine.isDue(habit: habit.snapshot, on: saturday, calendar: calendar))

        clock.current = t2
        try repo.updateHabit(
            id: habit.id,
            with: HabitDraft(
                name: "Walk",
                kind: .quantity,
                schedule: .weekdays([1]), // Monday only
                quantityTarget: 5000,
                quantityUnit: "steps",
                quantityIncrement: 1000
            )
        )

        #expect(habit.updatedAt == t2)
        #expect(habit.kind == .quantity)
        #expect(!ScheduleEngine.isDue(habit: habit.snapshot, on: saturday, calendar: calendar))
        #expect(try checkIns.checkIns(on: saturday).count == 1)
    }

    @Test func managesStepsAndPreservesRemainingHistoryOnDelete() throws {
        let store = try HabitoStore.makeContainer(appGroupID: "group.test.steps", inMemory: true)
        let ctx = store.container.mainContext
        let now = Date(timeIntervalSince1970: 1_797_700_000)
        let clock = TestClock(now)
        let day = DayKey.dayKey(for: now, calendar: DayKey.isoCalendar(timeZone: utc))

        let repo = HabitRepository(context: ctx, clock: clock, deviceID: "dev-1")
        let checkIns = CheckInService(context: ctx, clock: clock, deviceID: "dev-1") {
            DayKey.isoCalendar(timeZone: self.utc)
        }

        let routine = try repo.createHabit(HabitDraft(name: "Evening", kind: .routine, steps: ["Read", "Journal"]))
        let added = try repo.addStep(habitID: routine.id, title: "Sleep")
        try repo.updateStep(stepID: added.id, title: "Lights out")

        let beforeReorder = try repo.activeSteps(for: routine.id)
        try repo.reorderSteps(habitID: routine.id, orderedIDs: [beforeReorder[2].id, beforeReorder[0].id, beforeReorder[1].id])
        #expect(try repo.activeSteps(for: routine.id).map(\.title) == ["Lights out", "Read", "Journal"])

        try checkIns.toggleStep(stepID: beforeReorder[0].id, on: day)
        try checkIns.toggleStep(stepID: beforeReorder[1].id, on: day)

        try repo.deleteStep(stepID: beforeReorder[1].id)
        let remainingCheckIns = try checkIns.stepCheckIns(on: day)
        #expect(remainingCheckIns.map(\.stepID) == [beforeReorder[0].id])

        // Deleting one more leaves 1 step; deleting that final step must be rejected.
        try repo.deleteStep(stepID: beforeReorder[2].id)
        #expect(throws: ValidationError.routineRequiresStep) {
            try repo.deleteStep(stepID: beforeReorder[0].id)
        }
    }

    @Test func managesGroupsMembershipAndReordering() throws {
        let store = try HabitoStore.makeContainer(appGroupID: "group.test.groups", inMemory: true)
        let t1 = Date(timeIntervalSince1970: 1_797_700_000)
        let t2 = t1.addingTimeInterval(120)
        let clock = TestClock(t1)
        let repo = HabitRepository(context: store.container.mainContext, clock: clock, deviceID: "dev-1")

        let g1 = try repo.createGroup(name: "Morning")
        let g2 = try repo.createGroup(name: "Evening")
        let h1 = try repo.createHabit(HabitDraft(name: "H1", kind: .binary, groupID: g1.id))
        let h2 = try repo.createHabit(HabitDraft(name: "H2", kind: .binary, groupID: g2.id))

        try repo.reorderGroups(orderedIDs: [g2.id, g1.id])
        #expect(try repo.activeGroups().map(\.id) == [g2.id, g1.id])

        try repo.reorderHabits(orderedIDs: [h2.id, h1.id])
        #expect(try repo.activeHabits().map(\.id) == [h2.id, h1.id])

        // Move h1 to g2, then remove h2 from any group.
        try repo.setGroupMembership(habitID: h1.id, groupID: g2.id)
        try repo.setGroupMembership(habitID: h2.id, groupID: nil)
        #expect(h1.groupID == g2.id)
        #expect(h2.groupID == nil)

        // Deleting g2 clears h1's groupID, keeps h1 active, bumps updatedAt.
        clock.current = t2
        try repo.deleteGroup(id: g2.id)
        #expect(h1.groupID == nil)
        #expect(h1.deletedAt == nil)
        #expect(h1.updatedAt == t2)
        #expect(h1.isDirty)
        #expect(try repo.activeGroups().map(\.id) == [g1.id])
    }

    @Test func rejectsPartialReorderListsAndUpdateHabitStepsWhenStepsExist() throws {
        let store = try HabitoStore.makeContainer(appGroupID: "group.test.reorder", inMemory: true)
        let repo = HabitRepository(context: store.container.mainContext, clock: TestClock(Date(timeIntervalSince1970: 1_797_700_000)), deviceID: "dev-1")

        let g1 = try repo.createGroup(name: "G1")
        _ = try repo.createGroup(name: "G2")
        #expect(throws: ValidationError.invalidReorderIDs) {
            try repo.reorderGroups(orderedIDs: [g1.id])
        }

        let r1 = try repo.createHabit(HabitDraft(name: "R1", kind: .routine, steps: ["S1", "S2"]))
        _ = try repo.createHabit(HabitDraft(name: "R2", kind: .binary))
        #expect(throws: ValidationError.invalidReorderIDs) {
            try repo.reorderHabits(orderedIDs: [r1.id])
        }

        let steps = try repo.activeSteps(for: r1.id)
        #expect(throws: ValidationError.invalidReorderIDs) {
            try repo.reorderSteps(habitID: r1.id, orderedIDs: [steps[0].id])
        }

        // Updating a routine that already has active steps must pass steps: nil.
        #expect(throws: ValidationError.stepsManagedSeparately) {
            try repo.updateHabit(id: r1.id, with: HabitDraft(name: "R1", kind: .routine, steps: ["New"]))
        }
        #expect(try repo.activeSteps(for: r1.id).map(\.title) == ["S1", "S2"])
    }

    @Test func updateStepRejectsOrphanedStepWhoseHabitWasDeleted() throws {
        let store = try HabitoStore.makeContainer(appGroupID: "group.test.orphanstep", inMemory: true)
        let ctx = store.container.mainContext
        let now = Date(timeIntervalSince1970: 1_797_700_000)
        let repo = HabitRepository(context: ctx, clock: TestClock(now), deviceID: "dev-1")

        let habit = try repo.createHabit(HabitDraft(name: "R", kind: .routine, steps: ["S1"]))
        let orphanStep = RoutineStep(
            habitID: habit.id,
            title: "Orphan",
            sortOrder: 1,
            createdAt: now,
            updatedAt: now,
            deletedAt: nil,
            isDirty: false,
            modifiedByDeviceID: "remote"
        )
        ctx.insert(orphanStep)
        habit.deletedAt = now
        try ctx.save()

        #expect(throws: StoreError.notFound) {
            try repo.updateStep(stepID: orphanStep.id, title: "Renamed")
        }
        #expect(orphanStep.title == "Orphan")
    }
}
