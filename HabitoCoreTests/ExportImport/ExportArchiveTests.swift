import Foundation
import SwiftData
import Testing

struct ExportArchiveTests {
    private let utc = TimeZone(identifier: "UTC")!

    private func makeInMemoryStore(name: String) throws -> ModelContainer {
        try HabitoStore.makeContainer(appGroupID: "group.test.export.\(name)", inMemory: true).container
    }

    private func seedAllFiveCollections(
        in context: ModelContext,
        clock: TestClock,
        deviceID: String
    ) throws -> (group: HabitGroup, habit: Habit, routine: Habit, step: RoutineStep, checkIn: HabitCheckIn, stepCheckIn: RoutineStepCheckIn) {
        let repo = HabitRepository(context: context, clock: clock, deviceID: deviceID)
        let checkIns = CheckInService(context: context, clock: clock, deviceID: deviceID) {
            DayKey.isoCalendar(timeZone: self.utc)
        }
        let day = DayKey.dayKey(for: clock.now(), calendar: DayKey.isoCalendar(timeZone: utc))

        let group = try repo.createGroup(name: "Wellness")
        let habit = try repo.createHabit(
            HabitDraft(
                name: "Water",
                iconName: HabitIcon.drop.rawValue,
                colorName: HabitColor.indigo.rawValue,
                kind: .quantity,
                schedule: .weekdays([1, 3, 5]),
                quantityTarget: 2000,
                quantityUnit: "ml",
                quantityIncrement: 250,
                groupID: group.id
            )
        )
        let routine = try repo.createHabit(
            HabitDraft(
                name: "Morning",
                iconName: HabitIcon.sunMax.rawValue,
                colorName: HabitColor.amber.rawValue,
                kind: .routine,
                schedule: .daily,
                steps: ["Stretch", "Hydrate"]
            )
        )
        let steps = try repo.activeSteps(for: routine.id)
        try checkIns.setQuantity(habitID: habit.id, on: day, exact: 1500)
        try checkIns.toggleStep(stepID: steps[0].id, on: day)

        let checkIn = try #require(
            try context.fetch(FetchDescriptor<HabitCheckIn>(predicate: #Predicate { $0.deletedAt == nil })).first
        )
        let stepCheckIn = try #require(
            try context.fetch(FetchDescriptor<RoutineStepCheckIn>(predicate: #Predicate { $0.deletedAt == nil })).first
        )
        return (group, habit, routine, steps[0], checkIn, stepCheckIn)
    }

    @Test func exportExcludesTombstonesAndSyncMetadataAndUsesExpectedHeader() throws {
        let container = try makeInMemoryStore(name: "header")
        let ctx = container.mainContext
        let t1 = Date(timeIntervalSince1970: 1_797_700_000)
        let clock = TestClock(t1)

        let seeded = try seedAllFiveCollections(in: ctx, clock: clock, deviceID: "device-source")

        // Create and soft-delete a habit so a tombstone exists in the store.
        let repo = HabitRepository(context: ctx, clock: clock, deviceID: "device-source")
        let tombstoned = try repo.createHabit(HabitDraft(name: "Deleted Habit", kind: .binary))
        clock.current = t1.addingTimeInterval(60)
        try repo.deleteHabit(id: tombstoned.id)

        let data = try ExportArchiveService.exportData(from: ctx, appVersion: "1.0.0 (1)", now: t1.addingTimeInterval(120))
        let jsonObject = try #require(try JSONSerialization.jsonObject(with: data) as? [String: Any])

        #expect(jsonObject["format"] as? String == "habito-export")
        #expect(jsonObject["schemaVersion"] as? Int == 1)
        #expect(jsonObject["appVersion"] as? String == "1.0.0 (1)")
        #expect(jsonObject["exportedAt"] as? String != nil)

        let collections = try #require(jsonObject["collections"] as? [String: [[String: Any]]])
        #expect(collections[SyncCollection.habitGroups.rawValue]?.count == 1)
        #expect(collections[SyncCollection.habits.rawValue]?.count == 2)
        #expect(collections[SyncCollection.routineSteps.rawValue]?.count == 2)
        #expect(collections[SyncCollection.habitCheckIns.rawValue]?.count == 1)
        #expect(collections[SyncCollection.routineStepCheckIns.rawValue]?.count == 1)

        // Ensure tombstoned habit is absent and metadata keys are excluded from exported records.
        let exportedHabits = try #require(collections[SyncCollection.habits.rawValue])
        let exportedHabitIDs = Set(exportedHabits.compactMap { $0["id"] as? String })
        #expect(!exportedHabitIDs.contains(tombstoned.id.uuidString))
        #expect(exportedHabitIDs.contains(seeded.habit.id.uuidString))

        for records in collections.values {
            for record in records {
                #expect(record["deletedAt"] == nil)
                #expect(record["isDirty"] == nil)
                #expect(record["modifiedByDeviceID"] == nil)
            }
        }
    }

    @Test func exportThenReplaceRoundTripsAllFiveCollections() throws {
        let sourceContainer = try makeInMemoryStore(name: "replace-src")
        let sourceCtx = sourceContainer.mainContext
        let t1 = Date(timeIntervalSince1970: 1_797_700_000)
        let sourceClock = TestClock(t1)
        let seeded = try seedAllFiveCollections(in: sourceCtx, clock: sourceClock, deviceID: "device-a")

        let data = try ExportArchiveService.exportData(from: sourceCtx, appVersion: "1.0.0 (1)", now: t1.addingTimeInterval(30))

        // Destination has an unrelated active habit that should be soft-deleted on Replace.
        let destContainer = try makeInMemoryStore(name: "replace-dst")
        let destCtx = destContainer.mainContext
        let destRepo = HabitRepository(context: destCtx, clock: TestClock(t1), deviceID: "device-b")
        let localOnly = try destRepo.createHabit(HabitDraft(name: "Local Only", kind: .binary))

        let importTime = t1.addingTimeInterval(300)
        let summary = try ExportArchiveService.importArchive(
            data: data,
            mode: .replace,
            into: destCtx,
            deviceID: "device-b",
            now: importTime
        )

        #expect(summary.mode == .replace)
        #expect(summary.softDeletedCount == 1)
        #expect(summary.insertedCount == 7)

        let localOnlyID = localOnly.id
        let localOnlyFetched = try #require(
            try destCtx.fetch(FetchDescriptor<Habit>(predicate: #Predicate { $0.id == localOnlyID })).first
        )
        #expect(localOnlyFetched.deletedAt == importTime)
        #expect(localOnlyFetched.isDirty)
        #expect(localOnlyFetched.modifiedByDeviceID == "device-b")

        let activeGroups = try destCtx.fetch(FetchDescriptor<HabitGroup>(predicate: #Predicate { $0.deletedAt == nil }))
        let activeHabits = try destCtx.fetch(FetchDescriptor<Habit>(predicate: #Predicate { $0.deletedAt == nil }))
        let activeSteps = try destCtx.fetch(FetchDescriptor<RoutineStep>(predicate: #Predicate { $0.deletedAt == nil }))
        let activeCheckIns = try destCtx.fetch(FetchDescriptor<HabitCheckIn>(predicate: #Predicate { $0.deletedAt == nil }))
        let activeStepCheckIns = try destCtx.fetch(FetchDescriptor<RoutineStepCheckIn>(predicate: #Predicate { $0.deletedAt == nil }))

        #expect(activeGroups.map(\.id) == [seeded.group.id])
        #expect(Set(activeHabits.map(\.id)) == Set([seeded.habit.id, seeded.routine.id]))
        #expect(activeSteps.count == 2)
        #expect(activeCheckIns.map(\.id) == [seeded.checkIn.id])
        #expect(activeCheckIns.first?.value == 1500)
        #expect(activeStepCheckIns.map(\.id) == [seeded.stepCheckIn.id])
        #expect(activeStepCheckIns.first?.done == true)

        // All imported rows are marked dirty with the importing device id.
        #expect(activeGroups.allSatisfy { $0.isDirty && $0.modifiedByDeviceID == "device-b" })
        #expect(activeHabits.allSatisfy { $0.isDirty && $0.modifiedByDeviceID == "device-b" })
        #expect(activeSteps.allSatisfy { $0.isDirty && $0.modifiedByDeviceID == "device-b" })
        #expect(activeCheckIns.allSatisfy { $0.isDirty && $0.modifiedByDeviceID == "device-b" })
        #expect(activeStepCheckIns.allSatisfy { $0.isDirty && $0.modifiedByDeviceID == "device-b" })
    }

    @Test func mergeIsIdempotentAndRespectsNewerUpdatedAt() throws {
        let sourceContainer = try makeInMemoryStore(name: "merge-src")
        let sourceCtx = sourceContainer.mainContext
        let t1 = Date(timeIntervalSince1970: 1_797_700_000)
        let t2 = t1.addingTimeInterval(600)
        let t3 = t1.addingTimeInterval(1200)

        let sourceRepo = HabitRepository(context: sourceCtx, clock: TestClock(t1), deviceID: "device-a")
        let shared = try sourceRepo.createHabit(HabitDraft(name: "Original", kind: .binary))
        let archiveV1 = try ExportArchiveService.exportData(from: sourceCtx, appVersion: "1.0.0 (1)", now: t1)

        // Destination starts by merging archiveV1.
        let destContainer = try makeInMemoryStore(name: "merge-dst")
        let destCtx = destContainer.mainContext
        let destRepo = HabitRepository(context: destCtx, clock: TestClock(t1), deviceID: "device-b")
        let keptLocal = try destRepo.createHabit(HabitDraft(name: "Kept Local", kind: .binary))

        let firstMerge = try ExportArchiveService.importArchive(
            data: archiveV1,
            mode: .merge,
            into: destCtx,
            deviceID: "device-b",
            now: t1
        )
        #expect(firstMerge.insertedCount == 1)
        #expect(firstMerge.updatedCount == 0)

        // Re-importing the exact same archive is idempotent.
        let secondMerge = try ExportArchiveService.importArchive(
            data: archiveV1,
            mode: .merge,
            into: destCtx,
            deviceID: "device-b",
            now: t1
        )
        #expect(secondMerge.insertedCount == 0)
        #expect(secondMerge.updatedCount == 0)
        #expect(secondMerge.skippedCount == 1)

        // Update destination locally at t2; re-merging older archiveV1 (t1) keeps t2 value.
        let sharedID = shared.id
        let destShared = try #require(
            try destCtx.fetch(FetchDescriptor<Habit>(predicate: #Predicate { $0.id == sharedID })).first
        )
        destShared.name = "Newer Local"
        destShared.updatedAt = t2
        destShared.isDirty = false
        try destCtx.save()

        let staleMerge = try ExportArchiveService.importArchive(
            data: archiveV1,
            mode: .merge,
            into: destCtx,
            deviceID: "device-b",
            now: t2
        )
        #expect(staleMerge.skippedCount == 1)
        #expect(destShared.name == "Newer Local")
        #expect(!destShared.isDirty)

        // Update source at t3; merging newer archiveV2 overwrites destination and marks dirty.
        shared.name = "Newest Remote"
        shared.updatedAt = t3
        try sourceCtx.save()
        let archiveV2 = try ExportArchiveService.exportData(from: sourceCtx, appVersion: "1.0.0 (1)", now: t3)

        let newerMerge = try ExportArchiveService.importArchive(
            data: archiveV2,
            mode: .merge,
            into: destCtx,
            deviceID: "device-b",
            now: t3
        )
        #expect(newerMerge.updatedCount == 1)
        #expect(destShared.name == "Newest Remote")
        #expect(destShared.updatedAt == t3)
        #expect(destShared.isDirty)
        #expect(destShared.modifiedByDeviceID == "device-b")

        // Absent local record is preserved.
        let activeIDs = Set(try destCtx.fetch(FetchDescriptor<Habit>(predicate: #Predicate { $0.deletedAt == nil })).map(\.id))
        #expect(activeIDs == Set([shared.id, keptLocal.id]))
    }

    @Test func invalidArchivesRejectAtomicallyWithZeroPartialWrites() throws {
        let container = try makeInMemoryStore(name: "invalid")
        let ctx = container.mainContext
        let t1 = Date(timeIntervalSince1970: 1_797_700_000)
        let repo = HabitRepository(context: ctx, clock: TestClock(t1), deviceID: "device-1")
        let existing = try repo.createHabit(HabitDraft(name: "Keep Me", kind: .binary))

        let corruptJSON = Data("{ not valid json".utf8)
        let wrongFormat = Data(#"""
        {"format":"other","schemaVersion":1,"exportedAt":"2026-12-20T00:00:00Z","appVersion":"1.0 (1)","collections":{}}
        """#.utf8)
        let wrongVersion = Data(#"""
        {"format":"habito-export","schemaVersion":2,"exportedAt":"2026-12-20T00:00:00Z","appVersion":"1.0 (1)","collections":{}}
        """#.utf8)
        let invalidField = Data(#"""
        {
          "format": "habito-export",
          "schemaVersion": 1,
          "exportedAt": "2026-12-20T00:00:00Z",
          "appVersion": "1.0 (1)",
          "collections": {
            "habit_groups": [
              {
                "id": "11111111-1111-1111-1111-111111111111",
                "updatedAt": "2026-12-20T00:00:00Z",
                "name": "Valid Group",
                "sortOrder": 0,
                "createdAt": "2026-12-20T00:00:00Z"
              }
            ],
            "habits": [
              {
                "id": "22222222-2222-2222-2222-222222222222",
                "updatedAt": "2026-12-20T00:00:00Z",
                "name": "   ",
                "iconName": "checkmark.circle.fill",
                "colorName": "teal",
                "kindRaw": "binary",
                "scheduleRaw": "daily",
                "weekdays": [],
                "timesPerWeek": 0,
                "sortOrder": 0,
                "createdAt": "2026-12-20T00:00:00Z"
              }
            ]
          }
        }
        """#.utf8)

        for payload in [corruptJSON, wrongFormat, wrongVersion, invalidField] {
            var caughtValidationError = false
            do {
                _ = try ExportArchiveService.importArchive(
                    data: payload,
                    mode: .replace,
                    into: ctx,
                    deviceID: "device-1",
                    now: t1
                )
            } catch ExportArchiveError.validationFailed(let errors) {
                caughtValidationError = !errors.isEmpty
            }
            #expect(caughtValidationError)
        }

        // Zero partial writes: existing habit still active, valid group from invalidField was NOT inserted.
        let groups = try ctx.fetch(FetchDescriptor<HabitGroup>())
        let habits = try ctx.fetch(FetchDescriptor<Habit>(predicate: #Predicate { $0.deletedAt == nil }))
        #expect(groups.isEmpty)
        #expect(habits.map(\.id) == [existing.id])
    }

    @Test func unknownExtraJSONFieldsAreIgnoredSafely() throws {
        let data = Data(#"""
        {
          "format": "habito-export",
          "schemaVersion": 1,
          "exportedAt": "2026-12-20T12:00:00Z",
          "appVersion": "2.0.0 (99)",
          "futureRootField": { "nested": true },
          "collections": {
            "habit_groups": [
              {
                "id": "11111111-1111-1111-1111-111111111111",
                "updatedAt": "2026-12-20T12:00:00Z",
                "name": "Focus",
                "sortOrder": 0,
                "createdAt": "2026-12-20T11:00:00Z",
                "unknownExtraField": "ignored"
              }
            ],
            "routine_step_check_ins": [
              {
                "id": "33333333-3333-3333-3333-333333333333",
                "updatedAt": "2026-12-20T12:00:00Z",
                "habitID": "44444444-4444-4444-4444-444444444444",
                "stepID": "55555555-5555-5555-5555-555555555555",
                "dayKey": "2026-12-20",
                "done": true,
                "anotherFutureField": 42
              }
            ]
          }
        }
        """#.utf8)

        let result = ExportArchiveService.validateAndDecode(data)
        switch result {
        case .failure(let errors):
            Issue.record("Expected valid archive, got errors: \(errors)")
        case .success(let archive):
            #expect(archive.records(for: .habitGroups).count == 1)
            #expect(archive.records(for: .routineStepCheckIns).count == 1)
        }
    }

    @Test func syncRecordEnvelopeRoundTripsAllFiveCollections() throws {
        let t1 = Date(timeIntervalSince1970: 1_797_700_000)
        let id = UUID()
        let habitID = UUID()
        let stepID = UUID()

        let envelopes: [SyncRecordEnvelope] = [
            SyncRecordEnvelope(
                collection: .habitGroups,
                id: id,
                data: .habitGroup(HabitGroupPayload(name: "Health", sortOrder: 0, createdAt: t1)),
                updatedAt: t1,
                deviceID: "dev-1",
                deletedAt: nil,
                serverSeq: 1
            ),
            SyncRecordEnvelope(
                collection: .habits,
                id: habitID,
                data: .habit(HabitPayload(
                    name: "Run",
                    iconName: HabitIcon.figureRun.rawValue,
                    colorName: HabitColor.teal.rawValue,
                    kindRaw: HabitKind.binary.rawValue,
                    scheduleRaw: HabitScheduleKind.daily.rawValue,
                    sortOrder: 0,
                    createdAt: t1
                )),
                updatedAt: t1,
                deviceID: "dev-1",
                deletedAt: nil,
                serverSeq: 2
            ),
            SyncRecordEnvelope(
                collection: .routineSteps,
                id: stepID,
                data: .routineStep(RoutineStepPayload(habitID: habitID, title: "Warmup", sortOrder: 0, createdAt: t1)),
                updatedAt: t1,
                deviceID: "dev-1",
                deletedAt: nil,
                serverSeq: 3
            ),
            SyncRecordEnvelope(
                collection: .habitCheckIns,
                id: UUID(),
                data: .habitCheckIn(HabitCheckInPayload(
                    habitID: habitID,
                    dayKey: "2026-12-20",
                    stateRaw: CheckInState.done.rawValue,
                    value: nil,
                    note: "Good run",
                    createdAt: t1
                )),
                updatedAt: t1,
                deviceID: "dev-1",
                deletedAt: nil,
                serverSeq: 4
            ),
            SyncRecordEnvelope(
                collection: .routineStepCheckIns,
                id: UUID(),
                data: .routineStepCheckIn(RoutineStepCheckInPayload(
                    habitID: habitID,
                    stepID: stepID,
                    dayKey: "2026-12-20",
                    done: true
                )),
                updatedAt: t1,
                deviceID: "dev-1",
                deletedAt: nil,
                serverSeq: 5
            ),
        ]

        let encoder = SyncDateCodec.makeEncoder()
        let decoder = SyncDateCodec.makeDecoder()
        for envelope in envelopes {
            let encoded = try encoder.encode(envelope)
            let decoded = try decoder.decode(SyncRecordEnvelope.self, from: encoded)
            #expect(decoded == envelope)
        }
    }
}
