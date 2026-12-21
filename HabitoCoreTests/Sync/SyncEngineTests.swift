import Foundation
import SwiftData
import Testing

struct SyncEngineTests {
    private let userID = UUID(uuidString: "00000000-0000-0000-0000-0000000000a1")!
    private let t0 = Date(timeIntervalSince1970: 1_797_700_000)

    private func makeDefaults(_ name: String = UUID().uuidString) -> UserDefaults {
        let suiteName = "habito.sync.tests.\(name)"
        let defaults = UserDefaults(suiteName: suiteName)!
        defaults.removePersistentDomain(forName: suiteName)
        return defaults
    }

    private func makeContainer(_ tag: String) throws -> ModelContainer {
        try HabitoStore.makeContainer(appGroupID: "group.test.sync.\(tag)", inMemory: true).container
    }

    @Test func twoDeviceConvergenceAcrossAllFiveCollections() async throws {
        let transport = InMemorySyncTransport()
        let containerA = try makeContainer("convA")
        let containerB = try makeContainer("convB")
        let cursorA = SyncCursorStore(defaults: makeDefaults("convA"))
        let cursorB = SyncCursorStore(defaults: makeDefaults("convB"))

        let ctxA = ModelContext(containerA)
        let groupID = UUID()
        let habitID = UUID()
        let stepID = UUID()
        let dayKey = "2026-12-20"
        let checkInID = DeterministicID.habitCheckInID(habitID: habitID, dayKey: DayKey(rawValue: dayKey)!)
        let stepCheckInID = DeterministicID.routineStepCheckInID(stepID: stepID, dayKey: DayKey(rawValue: dayKey)!)

        ctxA.insert(HabitGroup(
            id: groupID,
            name: "Morning",
            sortOrder: 0,
            createdAt: t0,
            updatedAt: t0,
            isDirty: true,
            modifiedByDeviceID: "dev-a"
        ))
        ctxA.insert(Habit(
            id: habitID,
            name: "Routine",
            iconName: "checklist",
            colorName: "teal",
            kindRaw: HabitKind.routine.rawValue,
            scheduleRaw: HabitScheduleKind.daily.rawValue,
            groupID: groupID,
            sortOrder: 0,
            createdAt: t0,
            updatedAt: t0,
            isDirty: true,
            modifiedByDeviceID: "dev-a"
        ))
        ctxA.insert(RoutineStep(
            id: stepID,
            habitID: habitID,
            title: "Stretch",
            sortOrder: 0,
            createdAt: t0,
            updatedAt: t0,
            isDirty: true,
            modifiedByDeviceID: "dev-a"
        ))
        ctxA.insert(HabitCheckIn(
            id: checkInID,
            habitID: habitID,
            dayKey: dayKey,
            stateRaw: CheckInState.done.rawValue,
            createdAt: t0,
            updatedAt: t0,
            isDirty: true,
            modifiedByDeviceID: "dev-a"
        ))
        ctxA.insert(RoutineStepCheckIn(
            id: stepCheckInID,
            habitID: habitID,
            stepID: stepID,
            dayKey: dayKey,
            done: true,
            updatedAt: t0,
            isDirty: true,
            modifiedByDeviceID: "dev-a"
        ))
        try ctxA.save()

        let engineA = SyncEngine(modelContainer: containerA, transport: transport, cursorStore: cursorA, userID: userID)
        let engineB = SyncEngine(modelContainer: containerB, transport: transport, cursorStore: cursorB, userID: userID)

        let pushResult = await engineA.syncNow()
        #expect(pushResult?.pushedCount == 5)

        // Verify FK-safe push ordering.
        let batches = await transport.recordedPushBatches()
        #expect(batches.count == 1)
        let order = batches[0].map(\.collection)
        #expect(order == [
            SyncCollection.habitGroups.rawValue,
            SyncCollection.habits.rawValue,
            SyncCollection.routineSteps.rawValue,
            SyncCollection.habitCheckIns.rawValue,
            SyncCollection.routineStepCheckIns.rawValue,
        ])

        let pullResult = await engineB.syncNow()
        #expect(pullResult?.pulledCount == 5)
        #expect(pullResult?.appliedCount == 5)
        #expect(cursorB.lastPulledSeq == 5)

        let ctxB = ModelContext(containerB)
        #expect(try ctxB.fetch(FetchDescriptor<HabitGroup>()).first?.name == "Morning")
        #expect(try ctxB.fetch(FetchDescriptor<Habit>()).first?.name == "Routine")
        #expect(try ctxB.fetch(FetchDescriptor<RoutineStep>()).first?.title == "Stretch")
        #expect(try ctxB.fetch(FetchDescriptor<HabitCheckIn>()).first?.stateRaw == CheckInState.done.rawValue)
        #expect(try ctxB.fetch(FetchDescriptor<RoutineStepCheckIn>()).first?.done == true)

        // Applied remote rows must be clean.
        #expect(try ctxB.fetch(FetchDescriptor<Habit>()).first?.isDirty == false)
    }

    @Test func lwwConflictResolutionAndDeviceIDTieBreak() async throws {
        let transport = InMemorySyncTransport()
        let containerA = try makeContainer("lwwA")
        let containerB = try makeContainer("lwwB")
        let cursorA = SyncCursorStore(defaults: makeDefaults("lwwA"))
        let cursorB = SyncCursorStore(defaults: makeDefaults("lwwB"))

        let habitID = UUID()
        let ctxA = ModelContext(containerA)
        ctxA.insert(Habit(
            id: habitID,
            name: "From A (tie loses)",
            iconName: "star.fill",
            colorName: "blue",
            kindRaw: HabitKind.binary.rawValue,
            scheduleRaw: HabitScheduleKind.daily.rawValue,
            sortOrder: 0,
            createdAt: t0,
            updatedAt: t0,
            isDirty: true,
            modifiedByDeviceID: "dev-a"
        ))
        try ctxA.save()

        let ctxB = ModelContext(containerB)
        ctxB.insert(Habit(
            id: habitID,
            name: "From B (tie wins)",
            iconName: "star.fill",
            colorName: "blue",
            kindRaw: HabitKind.binary.rawValue,
            scheduleRaw: HabitScheduleKind.daily.rawValue,
            sortOrder: 0,
            createdAt: t0,
            updatedAt: t0,
            isDirty: true,
            modifiedByDeviceID: "dev-b"
        ))
        try ctxB.save()

        let engineA = SyncEngine(modelContainer: containerA, transport: transport, cursorStore: cursorA, userID: userID)
        let engineB = SyncEngine(modelContainer: containerB, transport: transport, cursorStore: cursorB, userID: userID)

        _ = await engineA.syncNow()
        _ = await engineB.syncNow()
        _ = await engineA.syncNow()

        let readA = ModelContext(containerA)
        let readB = ModelContext(containerB)
        #expect(try readA.fetch(FetchDescriptor<Habit>()).first?.name == "From B (tie wins)")
        #expect(try readB.fetch(FetchDescriptor<Habit>()).first?.name == "From B (tie wins)")

        // Higher timestamp from dev-a beats earlier timestamp from dev-b.
        let t1 = t0.addingTimeInterval(10)
        let editA = try readA.fetch(FetchDescriptor<Habit>()).first!
        editA.name = "Newer from A"
        editA.updatedAt = t1
        editA.modifiedByDeviceID = "dev-a"
        editA.isDirty = true
        try readA.save()

        _ = await engineA.syncNow()
        _ = await engineB.syncNow()

        let finalB = ModelContext(containerB)
        #expect(try finalB.fetch(FetchDescriptor<Habit>()).first?.name == "Newer from A")
    }

    @Test func tombstonePropagationAndNewerResurrection() async throws {
        let transport = InMemorySyncTransport()
        let containerA = try makeContainer("tombA")
        let containerB = try makeContainer("tombB")
        let cursorA = SyncCursorStore(defaults: makeDefaults("tombA"))
        let cursorB = SyncCursorStore(defaults: makeDefaults("tombB"))

        let habitID = UUID()
        let ctxA = ModelContext(containerA)
        ctxA.insert(Habit(
            id: habitID,
            name: "Alive",
            iconName: "drop.fill",
            colorName: "teal",
            kindRaw: HabitKind.binary.rawValue,
            scheduleRaw: HabitScheduleKind.daily.rawValue,
            sortOrder: 0,
            createdAt: t0,
            updatedAt: t0,
            isDirty: true,
            modifiedByDeviceID: "dev-a"
        ))
        try ctxA.save()

        let engineA = SyncEngine(modelContainer: containerA, transport: transport, cursorStore: cursorA, userID: userID)
        let engineB = SyncEngine(modelContainer: containerB, transport: transport, cursorStore: cursorB, userID: userID)

        _ = await engineA.syncNow()
        _ = await engineB.syncNow()

        // Tombstone on A.
        let tDelete = t0.addingTimeInterval(5)
        let localA = try ctxA.fetch(FetchDescriptor<Habit>()).first!
        localA.deletedAt = tDelete
        localA.updatedAt = tDelete
        localA.isDirty = true
        try ctxA.save()

        _ = await engineA.syncNow()
        _ = await engineB.syncNow()

        let readB = ModelContext(containerB)
        #expect(try readB.fetch(FetchDescriptor<Habit>()).first?.deletedAt == tDelete)

        // Newer resurrection on B.
        let tResurrect = t0.addingTimeInterval(15)
        let localB = try readB.fetch(FetchDescriptor<Habit>()).first!
        localB.deletedAt = nil
        localB.updatedAt = tResurrect
        localB.modifiedByDeviceID = "dev-b"
        localB.isDirty = true
        try readB.save()

        _ = await engineB.syncNow()
        _ = await engineA.syncNow()

        let finalA = ModelContext(containerA)
        #expect(try finalA.fetch(FetchDescriptor<Habit>()).first?.deletedAt == nil)
        #expect(try finalA.fetch(FetchDescriptor<Habit>()).first?.updatedAt == tResurrect)
    }

    @Test func markCleanSnapshotGuardPreservesConcurrentInFlightEdit() async throws {
        let container = try makeContainer("snapshotGuard")
        let cursor = SyncCursorStore(defaults: makeDefaults("snapshotGuard"))
        let habitID = UUID()

        let ctx = ModelContext(container)
        ctx.insert(Habit(
            id: habitID,
            name: "Initial",
            iconName: "flame.fill",
            colorName: "orange",
            kindRaw: HabitKind.binary.rawValue,
            scheduleRaw: HabitScheduleKind.daily.rawValue,
            sortOrder: 0,
            createdAt: t0,
            updatedAt: t0,
            isDirty: true,
            modifiedByDeviceID: "dev-a"
        ))
        try ctx.save()

        let concurrentTransport = ConcurrentEditTransport(container: container, updatedAt: t0.addingTimeInterval(30))

        let engine = SyncEngine(modelContainer: container, transport: concurrentTransport, cursorStore: cursor, userID: userID)
        _ = try await engine.pushDirtyRecords()

        let verifyCtx = ModelContext(container)
        let reloaded = try verifyCtx.fetch(FetchDescriptor<Habit>()).first!
        #expect(reloaded.name == "Concurrent Edit")
        #expect(reloaded.isDirty == true)
    }

    @Test func unauthorizedPausesSyncAndPreservesCursorAndDirtyFlags() async throws {
        let transport = InMemorySyncTransport()
        let container = try makeContainer("unauth")
        let cursor = SyncCursorStore(defaults: makeDefaults("unauth"))
        cursor.lastPulledSeq = 42

        let ctx = ModelContext(container)
        ctx.insert(Habit(
            id: UUID(),
            name: "Pending",
            iconName: "book.fill",
            colorName: "purple",
            kindRaw: HabitKind.binary.rawValue,
            scheduleRaw: HabitScheduleKind.daily.rawValue,
            sortOrder: 0,
            createdAt: t0,
            updatedAt: t0,
            isDirty: true,
            modifiedByDeviceID: "dev-a"
        ))
        try ctx.save()

        await transport.setNextPushError(.unauthorized)
        let engine = SyncEngine(modelContainer: container, transport: transport, cursorStore: cursor, userID: userID)

        let firstResult = await engine.syncNow()
        #expect(firstResult == nil)
        #expect(await engine.status == .pausedUnauthorized)
        #expect(cursor.lastPulledSeq == 42)
        #expect(try ModelContext(container).fetch(FetchDescriptor<Habit>()).first?.isDirty == true)

        // Subsequent syncNow while paused is a no-op (no retry loop).
        let secondResult = await engine.syncNow()
        #expect(secondResult == nil)
        #expect(await transport.recordedPushBatches().isEmpty)

        // After reauth, sync resumes and clears dirty flag.
        await engine.resumeAfterReauth()
        #expect(await engine.status == .idle)
        let resumed = await engine.syncNow()
        #expect(resumed?.pushedCount == 1)
        #expect(try ModelContext(container).fetch(FetchDescriptor<Habit>()).first?.isDirty == false)
    }

    @Test func unknownCollectionIsIgnoredAndCounted() async throws {
        let transport = InMemorySyncTransport()
        let container = try makeContainer("unknown")
        let cursor = SyncCursorStore(defaults: makeDefaults("unknown"))

        await transport.seed([
            SyncRecordDTO(
                userID: userID,
                collection: "future_foods",
                id: UUID(),
                data: .object(["name": .string("Apple")]),
                updatedAt: t0,
                deviceID: "dev-future"
            ),
            SyncRecordDTO(
                userID: userID,
                collection: SyncCollection.habitGroups.rawValue,
                id: UUID(),
                data: .object(["malformed": .bool(true)]),
                updatedAt: t0,
                deviceID: "dev-bad"
            ),
        ])

        let engine = SyncEngine(modelContainer: container, transport: transport, cursorStore: cursor, userID: userID)
        let result = await engine.syncNow()
        #expect(result?.pulledCount == 2)
        #expect(result?.appliedCount == 0)
        #expect(result?.unknownCollectionCount == 1)
        #expect(result?.skippedMalformedCount == 1)
        #expect(await engine.unknownCollectionCount == 1)
        #expect(await engine.skippedMalformedCount == 1)
        #expect(cursor.lastPulledSeq == 2)
    }

    @Test func wipeAllUserDataClearsAllTablesAndCursorPreservingDeviceID() throws {
        let defaults = makeDefaults("wipe")
        defaults.set("device-keep-me", forKey: DeviceIdentifier.defaultsKey)
        let cursor = SyncCursorStore(defaults: defaults)
        cursor.lastPulledSeq = 99
        cursor.lastAccountID = userID.uuidString.lowercased()
        cursor.lastSyncedAt = t0

        let container = try makeContainer("wipe")
        let ctx = ModelContext(container)
        let groupID = UUID()
        let habitID = UUID()
        let stepID = UUID()
        let dayKey = "2026-12-20"
        ctx.insert(HabitGroup(id: groupID, name: "G", sortOrder: 0, createdAt: t0, updatedAt: t0, modifiedByDeviceID: "d"))
        ctx.insert(Habit(id: habitID, name: "H", iconName: "star.fill", colorName: "blue", kindRaw: HabitKind.routine.rawValue, scheduleRaw: HabitScheduleKind.daily.rawValue, groupID: groupID, sortOrder: 0, createdAt: t0, updatedAt: t0, modifiedByDeviceID: "d"))
        ctx.insert(RoutineStep(id: stepID, habitID: habitID, title: "S", sortOrder: 0, createdAt: t0, updatedAt: t0, modifiedByDeviceID: "d"))
        ctx.insert(HabitCheckIn(id: UUID(), habitID: habitID, dayKey: dayKey, stateRaw: CheckInState.done.rawValue, createdAt: t0, updatedAt: t0, modifiedByDeviceID: "d"))
        ctx.insert(RoutineStepCheckIn(id: UUID(), habitID: habitID, stepID: stepID, dayKey: dayKey, done: true, updatedAt: t0, modifiedByDeviceID: "d"))
        try ctx.save()

        try HabitoStore.wipeAllUserData(in: ctx, cursorStore: cursor)

        #expect(try ctx.fetchCount(FetchDescriptor<HabitGroup>()) == 0)
        #expect(try ctx.fetchCount(FetchDescriptor<Habit>()) == 0)
        #expect(try ctx.fetchCount(FetchDescriptor<RoutineStep>()) == 0)
        #expect(try ctx.fetchCount(FetchDescriptor<HabitCheckIn>()) == 0)
        #expect(try ctx.fetchCount(FetchDescriptor<RoutineStepCheckIn>()) == 0)
        #expect(cursor.lastPulledSeq == 0)
        #expect(cursor.lastAccountID == nil)
        #expect(cursor.lastSyncedAt == nil)
        #expect(defaults.string(forKey: DeviceIdentifier.defaultsKey) == "device-keep-me")
    }

    @Test func appEnvironmentSupabaseURLAndPartialPlaceholderRejection() {
        #expect(AppEnvironment(supabaseHost: "https://$(PROJECT).supabase.co").supabaseHost == nil)
        #expect(AppEnvironment(supabaseHost: "prefix$(VAR)suffix").supabaseURL == nil)

        #expect(AppEnvironment(supabaseHost: "example.supabase.co/").supabaseURL?.absoluteString == "https://example.supabase.co")
        #expect(AppEnvironment(supabaseHost: "https://example.supabase.co///").supabaseURL?.absoluteString == "https://example.supabase.co")
        #expect(AppEnvironment(supabaseHost: "http://localhost:54321/").supabaseURL?.absoluteString == "http://localhost:54321")
        #expect(AppEnvironment(supabaseHost: "http://127.0.0.1:54321").supabaseURL?.absoluteString == "http://127.0.0.1:54321")
        #expect(AppEnvironment(supabaseHost: "http://[::1]:54321/").supabaseURL?.absoluteString == "http://[::1]:54321")

        #expect(AppEnvironment(supabaseHost: "http://example.supabase.co").supabaseURL == nil)
        #expect(AppEnvironment(supabaseHost: "https://user:pass@example.supabase.co").supabaseURL == nil)
        #expect(AppEnvironment(supabaseHost: "https://example.supabase.co?a=1").supabaseURL == nil)
        #expect(AppEnvironment(supabaseHost: "https://example.supabase.co#frag").supabaseURL == nil)
    }

    @Test func thousandRecordSyncTimingAgainstInMemoryTransport() async throws {
        let transport = InMemorySyncTransport()
        let containerA = try makeContainer("perfA")
        let containerB = try makeContainer("perfB")
        let cursorA = SyncCursorStore(defaults: makeDefaults("perfA"))
        let cursorB = SyncCursorStore(defaults: makeDefaults("perfB"))

        let ctxA = ModelContext(containerA)
        let habitID = UUID()
        ctxA.insert(Habit(
            id: habitID,
            name: "Daily Walk",
            iconName: "figure.walk",
            colorName: "green",
            kindRaw: HabitKind.binary.rawValue,
            scheduleRaw: HabitScheduleKind.daily.rawValue,
            sortOrder: 0,
            createdAt: t0,
            updatedAt: t0,
            isDirty: true,
            modifiedByDeviceID: "dev-a"
        ))

        let calendar = DayKey.isoCalendar(timeZone: TimeZone(identifier: "UTC")!)
        let startDay = DayKey.dayKey(for: t0, calendar: calendar)
        for offset in 0..<999 {
            let day = startDay.addingDays(-offset, calendar: calendar)
            ctxA.insert(HabitCheckIn(
                id: DeterministicID.habitCheckInID(habitID: habitID, dayKey: day),
                habitID: habitID,
                dayKey: day.rawValue,
                stateRaw: CheckInState.done.rawValue,
                createdAt: t0,
                updatedAt: t0,
                isDirty: true,
                modifiedByDeviceID: "dev-a"
            ))
        }
        try ctxA.save()

        let engineA = SyncEngine(modelContainer: containerA, transport: transport, cursorStore: cursorA, userID: userID)
        let engineB = SyncEngine(modelContainer: containerB, transport: transport, cursorStore: cursorB, userID: userID)

        let clock = ContinuousClock()
        let start = clock.now
        let pushResult = await engineA.syncNow()
        let pullResult = await engineB.syncNow()
        let elapsed = clock.now - start

        let ms = Double(elapsed.components.seconds) * 1_000.0
            + Double(elapsed.components.attoseconds) / 1_000_000_000_000_000.0
        Attachment.record("PERF_SYNC_1000_MS=\(String(format: "%.3f", ms))", named: "sync-1000-timing.txt")

        #expect(pushResult?.pushedCount == 1_000)
        #expect(pullResult?.pulledCount == 1_000)
        #expect(pullResult?.appliedCount == 1_000)
        #expect(try ModelContext(containerB).fetchCount(FetchDescriptor<HabitCheckIn>()) == 999)
    }
}

private actor ConcurrentEditTransport: SyncTransport {
    private let container: ModelContainer
    private let updatedAt: Date
    private var didRun = false

    init(container: ModelContainer, updatedAt: Date) {
        self.container = container
        self.updatedAt = updatedAt
    }

    func push(records: [SyncRecordDTO]) async throws {
        if !didRun {
            didRun = true
            let editCtx = ModelContext(container)
            if let habit = try editCtx.fetch(FetchDescriptor<Habit>()).first {
                habit.name = "Concurrent Edit"
                habit.updatedAt = updatedAt
                habit.isDirty = true
                try editCtx.save()
            }
        }
    }

    func pull(after serverSeq: Int64, limit: Int) async throws -> SyncPullPage {
        SyncPullPage(records: [], hasMore: false)
    }
}
