import Foundation
import SwiftData
import Testing

struct BodyExportImportTests {
    private let utc = TimeZone(identifier: "UTC")!
    private let t0 = Date(timeIntervalSince1970: 1_797_700_000)
    private let userID = UUID(uuidString: "00000000-0000-0000-0000-0000000000b5")!

    private var calendar: Calendar {
        DayKey.isoCalendar(timeZone: utc)
    }

    private func makeStore(_ tag: String) throws -> ModelContainer {
        try HabitoStore.makeContainer(appGroupID: "group.test.bodyexport.\(tag)", inMemory: true).container
    }

    private func makeDefaults(_ tag: String) -> UserDefaults {
        let suiteName = "habito.bodysync.tests.\(tag).\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suiteName)!
        defaults.removePersistentDomain(forName: suiteName)
        return defaults
    }

    // MARK: - Export / Import

    @Test func exportThenReplaceRoundTripsBodyWorkoutAndCycleCollections() throws {
        let sourceContainer = try makeStore("body-src")
        let sourceCtx = sourceContainer.mainContext
        let today = DayKey.dayKey(for: t0, calendar: calendar)
        let yesterday = today.addingDays(-1, calendar: calendar)

        let weightID = BodyMetric.deterministicID(kind: .weight, dayKey: today)
        let waterID = BodyMetric.deterministicID(kind: .water, dayKey: today)
        let deletedMetricID = BodyMetric.deterministicID(kind: .sleep, dayKey: yesterday)
        let workoutID = UUID()
        let cycleID = CycleDay.deterministicID(dayKey: today)

        sourceCtx.insert(BodyMetric(
            id: weightID,
            kindRaw: BodyMetricKind.weight.rawValue,
            dayKey: today.rawValue,
            value: 72.4,
            updatedAt: t0,
            isDirty: true,
            modifiedByDeviceID: "device-a"
        ))
        sourceCtx.insert(BodyMetric(
            id: waterID,
            kindRaw: BodyMetricKind.water.rawValue,
            dayKey: today.rawValue,
            value: 1750,
            updatedAt: t0.addingTimeInterval(30),
            isDirty: true,
            modifiedByDeviceID: "device-a"
        ))
        // Tombstoned metric must not be exported.
        sourceCtx.insert(BodyMetric(
            id: deletedMetricID,
            kindRaw: BodyMetricKind.sleep.rawValue,
            dayKey: yesterday.rawValue,
            value: 420,
            updatedAt: t0.addingTimeInterval(40),
            deletedAt: t0.addingTimeInterval(50),
            isDirty: true,
            modifiedByDeviceID: "device-a"
        ))
        sourceCtx.insert(BodyGoal(
            id: BodyGoal.dailyID,
            waterMl: 2500,
            updatedAt: t0.addingTimeInterval(60),
            isDirty: true,
            modifiedByDeviceID: "device-a"
        ))
        sourceCtx.insert(Workout(
            id: workoutID,
            typeRaw: WorkoutType.run.rawValue,
            startedAt: t0.addingTimeInterval(-3600),
            durationMinutes: 45,
            intensityRaw: WorkoutIntensity.hard.rawValue,
            distanceKm: 8.2,
            calories: 520,
            notes: "Morning tempo run",
            updatedAt: t0.addingTimeInterval(90),
            isDirty: true,
            modifiedByDeviceID: "device-a"
        ))
        sourceCtx.insert(CycleDay(
            id: cycleID,
            dayKey: today.rawValue,
            flowRaw: CycleFlow.medium.rawValue,
            symptoms: [CycleSymptom.cramps.rawValue, CycleSymptom.fatigue.rawValue],
            note: "Low energy afternoon",
            updatedAt: t0.addingTimeInterval(120),
            isDirty: true,
            modifiedByDeviceID: "device-a"
        ))
        try sourceCtx.save()

        let exportTime = t0.addingTimeInterval(300)
        let data = try ExportArchiveService.exportData(from: sourceCtx, appVersion: "1.0.0 (1)", now: exportTime)

        let jsonObject = try #require(try JSONSerialization.jsonObject(with: data) as? [String: Any])
        #expect(jsonObject["format"] as? String == "habito-export")
        #expect(jsonObject["schemaVersion"] as? Int == 1)
        let collections = try #require(jsonObject["collections"] as? [String: [[String: Any]]])

        let exportedMetrics = try #require(collections[SyncCollection.bodyMetrics.rawValue])
        let exportedGoals = try #require(collections[SyncCollection.bodyGoals.rawValue])
        let exportedWorkouts = try #require(collections[SyncCollection.workouts.rawValue])
        let exportedCycleDays = try #require(collections[SyncCollection.cycleDays.rawValue])

        let expectedMetricIDs = [weightID.uuidString, waterID.uuidString]
            .sorted { $0.lowercased() < $1.lowercased() }
        #expect(exportedMetrics.compactMap { $0["id"] as? String } == expectedMetricIDs)
        #expect(exportedGoals.compactMap { $0["id"] as? String } == [BodyGoal.dailyID.uuidString])
        #expect(exportedWorkouts.compactMap { $0["id"] as? String } == [workoutID.uuidString])
        #expect(exportedCycleDays.compactMap { $0["id"] as? String } == [cycleID.uuidString])

        for records in [exportedMetrics, exportedGoals, exportedWorkouts, exportedCycleDays] {
            for record in records {
                #expect(record["deletedAt"] == nil)
                #expect(record["isDirty"] == nil)
                #expect(record["modifiedByDeviceID"] == nil)
            }
        }

        // Destination starts with a local-only workout that Replace must soft-delete.
        let destContainer = try makeStore("body-dst")
        let destCtx = destContainer.mainContext
        let localOnlyWorkoutID = UUID()
        destCtx.insert(Workout(
            id: localOnlyWorkoutID,
            typeRaw: WorkoutType.walk.rawValue,
            startedAt: t0.addingTimeInterval(-7200),
            durationMinutes: 20,
            intensityRaw: WorkoutIntensity.easy.rawValue,
            updatedAt: t0,
            isDirty: false,
            modifiedByDeviceID: "device-b"
        ))
        try destCtx.save()

        let importTime = t0.addingTimeInterval(600)
        let summary = try ExportArchiveService.importArchive(
            data: data,
            mode: .replace,
            into: destCtx,
            deviceID: "device-b",
            now: importTime
        )

        #expect(summary.mode == .replace)
        #expect(summary.insertedCount == 5)
        #expect(summary.updatedCount == 0)
        #expect(summary.softDeletedCount == 1)

        let localWorkout = try #require(
            try destCtx.fetch(FetchDescriptor<Workout>(predicate: #Predicate { $0.id == localOnlyWorkoutID })).first
        )
        #expect(localWorkout.deletedAt == importTime)
        #expect(localWorkout.isDirty)
        #expect(localWorkout.modifiedByDeviceID == "device-b")

        let activeMetrics = try destCtx.fetch(FetchDescriptor<BodyMetric>(predicate: #Predicate { $0.deletedAt == nil }))
        let activeGoals = try destCtx.fetch(FetchDescriptor<BodyGoal>(predicate: #Predicate { $0.deletedAt == nil }))
        let activeWorkouts = try destCtx.fetch(FetchDescriptor<Workout>(predicate: #Predicate { $0.deletedAt == nil }))
        let activeCycleDays = try destCtx.fetch(FetchDescriptor<CycleDay>(predicate: #Predicate { $0.deletedAt == nil }))

        #expect(Set(activeMetrics.map(\.id)) == [weightID, waterID])
        #expect(activeMetrics.first(where: { $0.id == weightID })?.value == 72.4)
        #expect(activeMetrics.first(where: { $0.id == waterID })?.value == 1750)
        #expect(activeGoals.map(\.id) == [BodyGoal.dailyID])
        #expect(activeGoals.first?.waterMl == 2500)
        #expect(activeWorkouts.map(\.id) == [workoutID])
        #expect(activeWorkouts.first?.distanceKm == 8.2)
        #expect(activeWorkouts.first?.calories == 520)
        #expect(activeWorkouts.first?.notes == "Morning tempo run")
        #expect(activeCycleDays.map(\.id) == [cycleID])
        #expect(activeCycleDays.first?.flowRaw == CycleFlow.medium.rawValue)
        #expect(activeCycleDays.first?.symptoms == [CycleSymptom.cramps.rawValue, CycleSymptom.fatigue.rawValue])
        #expect(activeCycleDays.first?.note == "Low energy afternoon")

        // The source tombstone was not resurrected by import.
        #expect(try destCtx.fetch(FetchDescriptor<BodyMetric>()).count == 2)
    }

    @Test func mergeOnBodyCollectionsIsIdempotentRespectsLWWAndNormalizesPayloads() throws {
        let today = DayKey.dayKey(for: t0, calendar: calendar)
        let metricID = BodyMetric.deterministicID(kind: .weight, dayKey: today)
        let workoutID = UUID()
        let cycleID = CycleDay.deterministicID(dayKey: today)
        let recordTimestamp = SyncDateCodec.string(from: t0)

        let data = try archiveJSON(collections: [
            SyncCollection.bodyMetrics.rawValue: [
                validBodyMetricRecord(id: metricID, dayKey: today.rawValue, kindRaw: "weight", value: 70.0, updatedAt: recordTimestamp),
            ],
            SyncCollection.bodyGoals.rawValue: [
                validBodyGoalRecord(id: BodyGoal.dailyID, waterMl: 2200, updatedAt: recordTimestamp),
            ],
            SyncCollection.workouts.rawValue: [
                [
                    "id": workoutID.uuidString,
                    "updatedAt": recordTimestamp,
                    "typeRaw": WorkoutType.strength.rawValue,
                    "startedAt": recordTimestamp,
                    "durationMinutes": 50,
                    "intensityRaw": WorkoutIntensity.moderate.rawValue,
                    "distanceKm": 5.0,
                    "notes": "  Upper body  ",
                    "unknownFutureField": "ignored",
                ],
            ],
            SyncCollection.cycleDays.rawValue: [
                [
                    "id": cycleID.uuidString,
                    "updatedAt": recordTimestamp,
                    "dayKey": today.rawValue,
                    "flowRaw": CycleFlow.light.rawValue,
                    "symptoms": ["cramps", "cramps", "fatigue"],
                    "note": "  Mild day  ",
                ],
            ],
        ])

        let destContainer = try makeStore("body-merge")
        let destCtx = destContainer.mainContext

        let firstMerge = try ExportArchiveService.importArchive(
            data: data,
            mode: .merge,
            into: destCtx,
            deviceID: "device-b",
            now: t0
        )
        #expect(firstMerge.insertedCount == 4)
        #expect(firstMerge.updatedCount == 0)

        // Normalization applied on import.
        let workout = try #require(
            try destCtx.fetch(FetchDescriptor<Workout>(predicate: #Predicate { $0.id == workoutID })).first
        )
        #expect(workout.distanceKm == nil)
        #expect(workout.notes == "Upper body")

        let cycleDay = try #require(
            try destCtx.fetch(FetchDescriptor<CycleDay>(predicate: #Predicate { $0.id == cycleID })).first
        )
        #expect(cycleDay.symptoms == ["cramps", "fatigue"])
        #expect(cycleDay.note == "Mild day")

        // Second merge is idempotent.
        let secondMerge = try ExportArchiveService.importArchive(
            data: data,
            mode: .merge,
            into: destCtx,
            deviceID: "device-b",
            now: t0
        )
        #expect(secondMerge.insertedCount == 0)
        #expect(secondMerge.updatedCount == 0)
        #expect(secondMerge.skippedCount == 4)

        // Newer local destination record survives a stale merge.
        let t2 = t0.addingTimeInterval(6000)
        let metric = try #require(
            try destCtx.fetch(FetchDescriptor<BodyMetric>(predicate: #Predicate { $0.id == metricID })).first
        )
        metric.value = 71.5
        metric.updatedAt = t2
        metric.isDirty = false
        try destCtx.save()

        let staleMerge = try ExportArchiveService.importArchive(
            data: data,
            mode: .merge,
            into: destCtx,
            deviceID: "device-b",
            now: t2
        )
        #expect(staleMerge.skippedCount == 4)
        #expect(metric.value == 71.5)
        #expect(!metric.isDirty)
    }

    @Test func invalidBodyWorkoutAndCycleArchivesRejectAtomically() throws {
        let container = try makeStore("body-invalid")
        let ctx = container.mainContext
        let today = DayKey.dayKey(for: t0, calendar: calendar)

        let existingMetricID = BodyMetric.deterministicID(kind: .weight, dayKey: today)
        let existingWorkoutID = UUID()
        let existingCycleID = CycleDay.deterministicID(dayKey: today)

        ctx.insert(BodyMetric(
            id: existingMetricID,
            kindRaw: BodyMetricKind.weight.rawValue,
            dayKey: today.rawValue,
            value: 68.0,
            updatedAt: t0,
            isDirty: true,
            modifiedByDeviceID: "device-1"
        ))
        ctx.insert(BodyGoal(
            id: BodyGoal.dailyID,
            waterMl: 2000,
            updatedAt: t0,
            isDirty: true,
            modifiedByDeviceID: "device-1"
        ))
        ctx.insert(Workout(
            id: existingWorkoutID,
            typeRaw: WorkoutType.run.rawValue,
            startedAt: t0,
            durationMinutes: 30,
            intensityRaw: WorkoutIntensity.moderate.rawValue,
            updatedAt: t0,
            isDirty: true,
            modifiedByDeviceID: "device-1"
        ))
        ctx.insert(CycleDay(
            id: existingCycleID,
            dayKey: today.rawValue,
            flowRaw: CycleFlow.light.rawValue,
            symptoms: [],
            updatedAt: t0,
            isDirty: true,
            modifiedByDeviceID: "device-1"
        ))
        try ctx.save()

        let invalidArchives: [(collection: String, collections: [String: [[String: Any]]])] = [
            ("body_metrics", ["body_metrics": [
                validBodyMetricRecord(id: UUID(), dayKey: today.rawValue),
                validBodyMetricRecord(id: UUID(), dayKey: today.rawValue, kindRaw: "height", value: 180),
            ]]),
            ("body_metrics", ["body_metrics": [
                validBodyMetricRecord(id: UUID(), dayKey: today.rawValue),
                validBodyMetricRecord(id: UUID(), dayKey: "2026-02-30", kindRaw: "weight", value: 70),
            ]]),
            ("body_metrics", ["body_metrics": [
                validBodyMetricRecord(id: UUID(), dayKey: today.rawValue),
                validBodyMetricRecord(id: UUID(), dayKey: today.rawValue, kindRaw: "weight", value: 999),
            ]]),
            ("body_metrics", ["body_metrics": [
                validBodyMetricRecord(id: UUID(), dayKey: today.rawValue),
                validBodyMetricRecord(id: UUID(), dayKey: today.rawValue, kindRaw: "mood", value: 3.5),
            ]]),
            ("body_goals", ["body_goals": [
                validBodyGoalRecord(id: UUID(), waterMl: 2000),
                validBodyGoalRecord(id: UUID(), waterMl: 50),
            ]]),
            ("workouts", ["workouts": [
                validWorkoutRecord(id: UUID()),
                invalidWorkoutRecord(typeRaw: "parkour"),
            ]]),
            ("workouts", ["workouts": [
                validWorkoutRecord(id: UUID()),
                invalidWorkoutRecord(intensityRaw: "extreme"),
            ]]),
            ("workouts", ["workouts": [
                validWorkoutRecord(id: UUID()),
                invalidWorkoutRecord(durationMinutes: 0),
            ]]),
            ("workouts", ["workouts": [
                validWorkoutRecord(id: UUID()),
                invalidWorkoutRecord(distanceKm: 5000),
            ]]),
            ("workouts", ["workouts": [
                validWorkoutRecord(id: UUID()),
                invalidWorkoutRecord(notes: String(repeating: "a", count: 501)),
            ]]),
            ("cycle_days", ["cycle_days": [
                validCycleDayRecord(id: UUID(), dayKey: today.rawValue),
                invalidCycleDayRecord(dayKey: "2026-02-30"),
            ]]),
            ("cycle_days", ["cycle_days": [
                validCycleDayRecord(id: UUID(), dayKey: today.rawValue),
                invalidCycleDayRecord(flowRaw: "extreme"),
            ]]),
            ("cycle_days", ["cycle_days": [
                validCycleDayRecord(id: UUID(), dayKey: today.rawValue),
                invalidCycleDayRecord(symptoms: ["unknown_symptom"]),
            ]]),
        ]

        for (expectedCollection, collections) in invalidArchives {
            let data = try archiveJSON(collections: collections)

            var caughtErrors: [ArchiveValidationError] = []
            do {
                _ = try ExportArchiveService.importArchive(
                    data: data,
                    mode: .replace,
                    into: ctx,
                    deviceID: "device-1",
                    now: t0.addingTimeInterval(600)
                )
            } catch ExportArchiveError.validationFailed(let errors) {
                caughtErrors = errors
            }
            #expect(caughtErrors.count == 1)
            #expect(caughtErrors.first?.code == .invalidRecordData)
            #expect(caughtErrors.first?.collection == expectedCollection)

            // Zero partial writes and the existing store is untouched.
            #expect(try ctx.fetchCount(FetchDescriptor<BodyMetric>()) == 1)
            #expect(try ctx.fetchCount(FetchDescriptor<BodyGoal>()) == 1)
            #expect(try ctx.fetchCount(FetchDescriptor<Workout>()) == 1)
            #expect(try ctx.fetchCount(FetchDescriptor<CycleDay>()) == 1)
            #expect(try ctx.fetch(FetchDescriptor<BodyMetric>()).first?.deletedAt == nil)
            #expect(try ctx.fetch(FetchDescriptor<BodyMetric>()).first?.value == 68.0)
            #expect(try ctx.fetch(FetchDescriptor<BodyGoal>()).first?.waterMl == 2000)
            #expect(try ctx.fetch(FetchDescriptor<Workout>()).first?.id == existingWorkoutID)
            #expect(try ctx.fetch(FetchDescriptor<CycleDay>()).first?.id == existingCycleID)
        }
    }

    // MARK: - Sync Payloads

    @Test func bodyWorkoutAndCycleSyncPayloadsRoundTrip() throws {
        #expect(SyncCollection.bodyMetrics.rawValue == "body_metrics")
        #expect(SyncCollection.bodyGoals.rawValue == "body_goals")
        #expect(SyncCollection.workouts.rawValue == "workouts")
        #expect(SyncCollection.cycleDays.rawValue == "cycle_days")

        let payloads: [(SyncCollection, SyncRecordPayload)] = [
            (.bodyMetrics, .bodyMetric(BodyMetricPayload(
                kindRaw: BodyMetricKind.weight.rawValue,
                dayKey: "2026-12-20",
                value: 71.2
            ))),
            (.bodyGoals, .bodyGoal(BodyGoalPayload(waterMl: 2500))),
            (.workouts, .workout(WorkoutPayload(
                typeRaw: WorkoutType.cycle.rawValue,
                startedAt: t0,
                durationMinutes: 60,
                intensityRaw: WorkoutIntensity.moderate.rawValue,
                distanceKm: 20.5,
                calories: 640,
                notes: "Evening ride"
            ))),
            (.cycleDays, .cycleDay(CycleDayPayload(
                dayKey: "2026-12-20",
                flowRaw: CycleFlow.heavy.rawValue,
                symptoms: [CycleSymptom.cramps.rawValue, CycleSymptom.backache.rawValue],
                note: "Rest day"
            ))),
        ]

        let encoder = SyncDateCodec.makeEncoder()
        let decoder = SyncDateCodec.makeDecoder()
        for (collection, payload) in payloads {
            #expect(payload.collection == collection)

            let envelope = SyncRecordEnvelope(
                collection: collection,
                id: UUID(),
                data: payload,
                updatedAt: t0,
                deviceID: "dev-1",
                deletedAt: nil,
                serverSeq: 9
            )
            let encoded = try encoder.encode(envelope)
            let decoded = try decoder.decode(SyncRecordEnvelope.self, from: encoded)
            #expect(decoded == envelope)

            let dto = try SyncRecordDTO(userID: userID, envelope: envelope)
            #expect(dto.collection == collection.rawValue)
            #expect(try dto.decodePayload(for: collection) == payload)
        }
    }

    @Test func bodyWorkoutAndCycleSyncConvergesWithLWWAndTombstones() async throws {
        let transport = InMemorySyncTransport()
        let containerA = try makeStore("bodySyncA")
        let containerB = try makeStore("bodySyncB")
        let cursorA = SyncCursorStore(defaults: makeDefaults("bodySyncA"))
        let cursorB = SyncCursorStore(defaults: makeDefaults("bodySyncB"))

        let today = DayKey.dayKey(for: t0, calendar: calendar)
        let metricID = BodyMetric.deterministicID(kind: .water, dayKey: today)
        let workoutID = UUID()
        let cycleID = CycleDay.deterministicID(dayKey: today)

        let ctxA = ModelContext(containerA)
        ctxA.insert(BodyMetric(
            id: metricID,
            kindRaw: BodyMetricKind.water.rawValue,
            dayKey: today.rawValue,
            value: 1000,
            updatedAt: t0,
            isDirty: true,
            modifiedByDeviceID: "dev-a"
        ))
        ctxA.insert(BodyGoal(
            id: BodyGoal.dailyID,
            waterMl: 2500,
            updatedAt: t0,
            isDirty: true,
            modifiedByDeviceID: "dev-a"
        ))
        ctxA.insert(Workout(
            id: workoutID,
            typeRaw: WorkoutType.run.rawValue,
            startedAt: t0,
            durationMinutes: 40,
            intensityRaw: WorkoutIntensity.moderate.rawValue,
            distanceKm: 6.5,
            calories: 400,
            notes: "Easy 6.5k",
            updatedAt: t0,
            isDirty: true,
            modifiedByDeviceID: "dev-a"
        ))
        ctxA.insert(CycleDay(
            id: cycleID,
            dayKey: today.rawValue,
            flowRaw: CycleFlow.medium.rawValue,
            symptoms: [CycleSymptom.cramps.rawValue],
            note: "Day 1",
            updatedAt: t0,
            isDirty: true,
            modifiedByDeviceID: "dev-a"
        ))
        try ctxA.save()

        let engineA = SyncEngine(modelContainer: containerA, transport: transport, cursorStore: cursorA, userID: userID)
        let engineB = SyncEngine(modelContainer: containerB, transport: transport, cursorStore: cursorB, userID: userID)

        let pushResult = await engineA.syncNow()
        #expect(pushResult?.pushedCount == 4)
        let batches = await transport.recordedPushBatches()
        #expect(batches.count == 1)
        #expect(batches[0].map(\.collection) == [
            SyncCollection.bodyMetrics.rawValue,
            SyncCollection.bodyGoals.rawValue,
            SyncCollection.workouts.rawValue,
            SyncCollection.cycleDays.rawValue,
        ])

        let pullResult = await engineB.syncNow()
        #expect(pullResult?.pulledCount == 4)
        #expect(pullResult?.appliedCount == 4)

        let readB = ModelContext(containerB)
        #expect(try readB.fetch(FetchDescriptor<BodyMetric>()).first?.value == 1000)
        #expect(try readB.fetch(FetchDescriptor<BodyGoal>()).first?.waterMl == 2500)
        #expect(try readB.fetch(FetchDescriptor<Workout>()).first?.distanceKm == 6.5)
        #expect(try readB.fetch(FetchDescriptor<CycleDay>()).first?.note == "Day 1")
        #expect(try readB.fetch(FetchDescriptor<BodyMetric>()).first?.isDirty == false)
        #expect(try readB.fetch(FetchDescriptor<BodyGoal>()).first?.isDirty == false)
        #expect(try readB.fetch(FetchDescriptor<Workout>()).first?.isDirty == false)
        #expect(try readB.fetch(FetchDescriptor<CycleDay>()).first?.isDirty == false)

        // LWW: newer edit on B beats stale edit on A.
        let tStale = t0.addingTimeInterval(5)
        let tNewer = t0.addingTimeInterval(60)
        do {
            let editCtxA = ModelContext(containerA)
            let metricA = try #require(try editCtxA.fetch(FetchDescriptor<BodyMetric>()).first)
            metricA.value = 1200
            metricA.updatedAt = tStale
            metricA.modifiedByDeviceID = "dev-a"
            metricA.isDirty = true
            try editCtxA.save()

            let editCtxB = ModelContext(containerB)
            let metricB = try #require(try editCtxB.fetch(FetchDescriptor<BodyMetric>()).first)
            metricB.value = 1800
            metricB.updatedAt = tNewer
            metricB.modifiedByDeviceID = "dev-b"
            metricB.isDirty = true
            try editCtxB.save()
        }

        _ = await engineA.syncNow()
        _ = await engineB.syncNow()
        _ = await engineA.syncNow()

        let readA = ModelContext(containerA)
        let readBFinal = ModelContext(containerB)
        #expect(try readA.fetch(FetchDescriptor<BodyMetric>()).first?.value == 1800)
        #expect(try readBFinal.fetch(FetchDescriptor<BodyMetric>()).first?.value == 1800)

        // Tombstones propagate for workouts and cycle days.
        let tDelete = tNewer.addingTimeInterval(60)
        do {
            let deleteCtx = ModelContext(containerA)
            let workout = try #require(try deleteCtx.fetch(FetchDescriptor<Workout>()).first)
            workout.deletedAt = tDelete
            workout.updatedAt = tDelete
            workout.modifiedByDeviceID = "dev-a"
            workout.isDirty = true
            let cycleDay = try #require(try deleteCtx.fetch(FetchDescriptor<CycleDay>()).first)
            cycleDay.deletedAt = tDelete
            cycleDay.updatedAt = tDelete
            cycleDay.modifiedByDeviceID = "dev-a"
            cycleDay.isDirty = true
            try deleteCtx.save()
        }
        _ = await engineA.syncNow()
        _ = await engineB.syncNow()

        let tombstoneCtxB = ModelContext(containerB)
        #expect(try tombstoneCtxB.fetch(FetchDescriptor<Workout>()).first?.deletedAt == tDelete)
        #expect(try tombstoneCtxB.fetch(FetchDescriptor<CycleDay>()).first?.deletedAt == tDelete)
    }

    @Test func syncPullSkipsInvalidBodyPayloadsAndNormalizesValidOnes() async throws {
        let transport = InMemorySyncTransport()
        let container = try makeStore("bodyPullValidation")
        let cursor = SyncCursorStore(defaults: makeDefaults("bodyPullValidation"))
        let dayKey = "2026-12-20"

        var records: [SyncRecordDTO] = []

        func append(_ collection: SyncCollection, _ payload: SyncRecordPayload) throws {
            let data = try SyncRecordDTO.encodePayloadJSON(payload)
            records.append(SyncRecordDTO(
                userID: userID,
                collection: collection.rawValue,
                id: UUID(),
                data: data,
                updatedAt: t0,
                deviceID: "dev-remote"
            ))
        }

        // Invalid records.
        try append(.bodyMetrics, .bodyMetric(BodyMetricPayload(kindRaw: "height", dayKey: dayKey, value: 175)))
        try append(.bodyMetrics, .bodyMetric(BodyMetricPayload(kindRaw: "weight", dayKey: dayKey, value: 600)))
        try append(.bodyMetrics, .bodyMetric(BodyMetricPayload(kindRaw: "mood", dayKey: dayKey, value: 2.5)))
        try append(.bodyGoals, .bodyGoal(BodyGoalPayload(waterMl: 50)))
        try append(.workouts, .workout(WorkoutPayload(typeRaw: "parkour", startedAt: t0, durationMinutes: 30, intensityRaw: "easy")))
        try append(.workouts, .workout(WorkoutPayload(typeRaw: "run", startedAt: t0, durationMinutes: 0, intensityRaw: "easy")))
        try append(.cycleDays, .cycleDay(CycleDayPayload(dayKey: "2026-02-30", flowRaw: "light")))
        try append(.cycleDays, .cycleDay(CycleDayPayload(dayKey: dayKey, flowRaw: "light", symptoms: ["not_real"])))

        // Valid records requiring normalization.
        try append(.bodyMetrics, .bodyMetric(BodyMetricPayload(kindRaw: "weight", dayKey: dayKey, value: 70.5)))
        try append(.bodyGoals, .bodyGoal(BodyGoalPayload(waterMl: 2500)))
        try append(.workouts, .workout(WorkoutPayload(
            typeRaw: WorkoutType.strength.rawValue,
            startedAt: t0,
            durationMinutes: 45,
            intensityRaw: WorkoutIntensity.hard.rawValue,
            distanceKm: 3.0,
            notes: "  Leg day  "
        )))
        try append(.cycleDays, .cycleDay(CycleDayPayload(
            dayKey: dayKey,
            flowRaw: CycleFlow.medium.rawValue,
            symptoms: ["cramps", "cramps", "headache"],
            note: "  Hydrate  "
        )))

        await transport.seed(records)
        let engine = SyncEngine(modelContainer: container, transport: transport, cursorStore: cursor, userID: userID)
        let result = await engine.syncNow()

        #expect(result?.pulledCount == 12)
        #expect(result?.appliedCount == 4)
        #expect(result?.skippedMalformedCount == 8)
        #expect(await engine.skippedMalformedCount == 8)

        let ctx = ModelContext(container)
        #expect(try ctx.fetchCount(FetchDescriptor<BodyMetric>()) == 1)
        #expect(try ctx.fetchCount(FetchDescriptor<BodyGoal>()) == 1)

        let workout = try #require(try ctx.fetch(FetchDescriptor<Workout>()).first)
        #expect(workout.distanceKm == nil)
        #expect(workout.notes == "Leg day")

        let cycleDay = try #require(try ctx.fetch(FetchDescriptor<CycleDay>()).first)
        #expect(cycleDay.symptoms == ["cramps", "headache"])
        #expect(cycleDay.note == "Hydrate")
    }

    @Test func wipeAllUserDataRemovesBodyWorkoutAndCycleRecords() throws {
        let container = try makeStore("body-wipe")
        let ctx = container.mainContext
        let cursor = SyncCursorStore(defaults: makeDefaults("body-wipe"))
        let today = DayKey.dayKey(for: t0, calendar: calendar)

        ctx.insert(BodyMetric(
            id: BodyMetric.deterministicID(kind: .weight, dayKey: today),
            kindRaw: BodyMetricKind.weight.rawValue,
            dayKey: today.rawValue,
            value: 70,
            updatedAt: t0,
            modifiedByDeviceID: "device-1"
        ))
        ctx.insert(BodyGoal(id: BodyGoal.dailyID, waterMl: 2500, updatedAt: t0, modifiedByDeviceID: "device-1"))
        ctx.insert(Workout(
            typeRaw: WorkoutType.run.rawValue,
            startedAt: t0,
            durationMinutes: 30,
            intensityRaw: WorkoutIntensity.moderate.rawValue,
            updatedAt: t0,
            modifiedByDeviceID: "device-1"
        ))
        ctx.insert(CycleDay(
            id: CycleDay.deterministicID(dayKey: today),
            dayKey: today.rawValue,
            flowRaw: CycleFlow.light.rawValue,
            updatedAt: t0,
            modifiedByDeviceID: "device-1"
        ))
        try ctx.save()

        try HabitoStore.wipeAllUserData(in: ctx, cursorStore: cursor)

        #expect(try ctx.fetchCount(FetchDescriptor<BodyMetric>()) == 0)
        #expect(try ctx.fetchCount(FetchDescriptor<BodyGoal>()) == 0)
        #expect(try ctx.fetchCount(FetchDescriptor<Workout>()) == 0)
        #expect(try ctx.fetchCount(FetchDescriptor<CycleDay>()) == 0)
    }

    // MARK: - Archive Fixtures

    private func archiveJSON(collections: [String: [[String: Any]]]) throws -> Data {
        let root: [String: Any] = [
            "format": "habito-export",
            "schemaVersion": 1,
            "exportedAt": "2026-12-20T12:00:00Z",
            "appVersion": "1.0.0 (1)",
            "collections": collections,
        ]
        return try JSONSerialization.data(withJSONObject: root)
    }

    private func validBodyMetricRecord(
        id: UUID,
        dayKey: String,
        kindRaw: String = BodyMetricKind.weight.rawValue,
        value: Double = 70.0,
        updatedAt: String = "2026-12-20T12:00:00Z"
    ) -> [String: Any] {
        [
            "id": id.uuidString,
            "updatedAt": updatedAt,
            "kindRaw": kindRaw,
            "dayKey": dayKey,
            "value": value,
        ]
    }

    private func validBodyGoalRecord(
        id: UUID,
        waterMl: Double? = 2500,
        updatedAt: String = "2026-12-20T12:00:00Z"
    ) -> [String: Any] {
        var record: [String: Any] = [
            "id": id.uuidString,
            "updatedAt": updatedAt,
        ]
        if let waterMl {
            record["waterMl"] = waterMl
        }
        return record
    }

    private func validWorkoutRecord(id: UUID) -> [String: Any] {
        [
            "id": id.uuidString,
            "updatedAt": "2026-12-20T12:00:00Z",
            "typeRaw": WorkoutType.run.rawValue,
            "startedAt": "2026-12-20T09:00:00Z",
            "durationMinutes": 45,
            "intensityRaw": WorkoutIntensity.moderate.rawValue,
            "distanceKm": 7.5,
            "calories": 480,
            "notes": "Steady run",
        ]
    }

    private func invalidWorkoutRecord(
        typeRaw: String = WorkoutType.run.rawValue,
        durationMinutes: Int = 45,
        intensityRaw: String = WorkoutIntensity.moderate.rawValue,
        distanceKm: Double? = 7.5,
        notes: String? = "Steady run"
    ) -> [String: Any] {
        var record = validWorkoutRecord(id: UUID())
        record["typeRaw"] = typeRaw
        record["durationMinutes"] = durationMinutes
        record["intensityRaw"] = intensityRaw
        record["distanceKm"] = distanceKm
        record["notes"] = notes
        return record
    }

    private func validCycleDayRecord(id: UUID, dayKey: String) -> [String: Any] {
        [
            "id": id.uuidString,
            "updatedAt": "2026-12-20T12:00:00Z",
            "dayKey": dayKey,
            "flowRaw": CycleFlow.medium.rawValue,
            "symptoms": [CycleSymptom.cramps.rawValue],
            "note": "Normal day",
        ]
    }

    private func invalidCycleDayRecord(
        dayKey: String = "2026-12-20",
        flowRaw: String = CycleFlow.medium.rawValue,
        symptoms: [String] = [CycleSymptom.cramps.rawValue]
    ) -> [String: Any] {
        var record = validCycleDayRecord(id: UUID(), dayKey: dayKey)
        record["flowRaw"] = flowRaw
        record["symptoms"] = symptoms
        return record
    }
}
