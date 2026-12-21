import Foundation
import SwiftData
import Testing

struct DietExportImportTests {
    private let utc = TimeZone(identifier: "UTC")!
    private let t0 = Date(timeIntervalSince1970: 1_797_700_000)
    private let userID = UUID(uuidString: "00000000-0000-0000-0000-0000000000d2")!

    private var calendar: Calendar {
        DayKey.isoCalendar(timeZone: utc)
    }

    private func makeStore(_ tag: String) throws -> ModelContainer {
        try HabitoStore.makeContainer(appGroupID: "group.test.dietexport.\(tag)", inMemory: true).container
    }

    private func makeDefaults(_ tag: String) -> UserDefaults {
        let suiteName = "habito.dietsync.tests.\(tag).\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suiteName)!
        defaults.removePersistentDomain(forName: suiteName)
        return defaults
    }

    // MARK: - Export / Import

    @Test func exportThenReplaceRoundTripsDietCollections() throws {
        let sourceContainer = try makeStore("diet-src")
        let sourceCtx = sourceContainer.mainContext
        let sourceClock = TestClock(t0)
        let sourceService = DietService(
            context: sourceCtx,
            clock: sourceClock,
            deviceID: "device-a",
            calendarProvider: { self.calendar }
        )
        let today = DayKey.dayKey(for: t0, calendar: calendar)

        let food = try sourceService.createCustomFood(
            CustomFoodDraft(
                name: "Ghar Dal",
                brand: "Home",
                servingName: "1 katori",
                servingGrams: 150,
                kcal: 180,
                protein: 10,
                carbs: 26,
                fat: 4
            )
        )
        let entry = try sourceService.logCustomFood(food, meal: .lunch, grams: 150, quantityText: "1 katori", on: today)

        // Editing the custom food after logging must not change the entry's snapshot.
        sourceClock.current = t0.addingTimeInterval(60)
        _ = try sourceService.updateCustomFood(
            id: food.id,
            draft: CustomFoodDraft(
                name: "Ghar Dal",
                brand: "Home",
                servingName: "1 katori",
                servingGrams: 150,
                kcal: 400,
                protein: 20,
                carbs: 60,
                fat: 10
            )
        )

        sourceClock.current = t0.addingTimeInterval(120)
        let goal = try sourceService.setGoal(FoodGoalDraft(kcal: 2000, protein: 100, carbs: 250, fat: 60))
        #expect(goal.id == FoodGoal.dailyID)

        // A tombstoned custom food must not be exported.
        sourceClock.current = t0.addingTimeInterval(130)
        let deletedFood = try sourceService.createCustomFood(
            CustomFoodDraft(name: "Deleted Food", servingName: "1 piece", servingGrams: 20, kcal: 50, protein: 1, carbs: 9, fat: 1)
        )
        try sourceService.deleteCustomFood(id: deletedFood.id)

        let exportTime = t0.addingTimeInterval(300)
        let data = try ExportArchiveService.exportData(from: sourceCtx, appVersion: "1.0.0 (1)", now: exportTime)

        let jsonObject = try #require(try JSONSerialization.jsonObject(with: data) as? [String: Any])
        #expect(jsonObject["format"] as? String == "habito-export")
        #expect(jsonObject["schemaVersion"] as? Int == 1)
        let collections = try #require(jsonObject["collections"] as? [String: [[String: Any]]])

        let exportedFoods = try #require(collections[SyncCollection.customFoods.rawValue])
        let exportedEntries = try #require(collections[SyncCollection.foodEntries.rawValue])
        let exportedGoals = try #require(collections[SyncCollection.foodGoals.rawValue])
        #expect(exportedFoods.compactMap { $0["id"] as? String } == [food.id.uuidString])
        #expect(exportedEntries.compactMap { $0["id"] as? String } == [entry.id.uuidString])
        #expect(exportedGoals.compactMap { $0["id"] as? String } == [FoodGoal.dailyID.uuidString])

        // Entry payload keeps the original logged snapshot, not the updated custom food values.
        #expect(exportedEntries.first?["kcal"] as? Double == 180)
        #expect(exportedEntries.first?["loggedAt"] as? String != nil)
        #expect(exportedFoods.first?["kcal"] as? Double == 400)

        for records in [exportedFoods, exportedEntries, exportedGoals] {
            for record in records {
                #expect(record["deletedAt"] == nil)
                #expect(record["isDirty"] == nil)
                #expect(record["modifiedByDeviceID"] == nil)
            }
        }

        // Destination starts with a local-only custom food that Replace must soft-delete.
        let destContainer = try makeStore("diet-dst")
        let destCtx = destContainer.mainContext
        let destService = DietService(
            context: destCtx,
            clock: TestClock(t0),
            deviceID: "device-b",
            calendarProvider: { self.calendar }
        )
        let localOnly = try destService.createCustomFood(
            CustomFoodDraft(name: "Local Only", servingName: "1 cup", servingGrams: 240, kcal: 90, protein: 3, carbs: 12, fat: 2)
        )

        let importTime = t0.addingTimeInterval(600)
        let summary = try ExportArchiveService.importArchive(
            data: data,
            mode: .replace,
            into: destCtx,
            deviceID: "device-b",
            now: importTime
        )

        #expect(summary.mode == .replace)
        #expect(summary.insertedCount == 3)
        #expect(summary.updatedCount == 0)
        #expect(summary.softDeletedCount == 1)

        let localFoodID = localOnly.id
        let localFood = try #require(
            try destCtx.fetch(FetchDescriptor<CustomFood>(predicate: #Predicate { $0.id == localFoodID })).first
        )
        #expect(localFood.deletedAt == importTime)
        #expect(localFood.isDirty)
        #expect(localFood.modifiedByDeviceID == "device-b")

        let activeFoods = try destCtx.fetch(FetchDescriptor<CustomFood>(predicate: #Predicate { $0.deletedAt == nil }))
        let activeEntries = try destCtx.fetch(FetchDescriptor<FoodEntry>(predicate: #Predicate { $0.deletedAt == nil }))
        let activeGoals = try destCtx.fetch(FetchDescriptor<FoodGoal>(predicate: #Predicate { $0.deletedAt == nil }))

        #expect(activeFoods.map(\.id) == [food.id])
        let importedFood = try #require(activeFoods.first)
        #expect(importedFood.name == "Ghar Dal")
        #expect(importedFood.brand == "Home")
        #expect(importedFood.servingName == "1 katori")
        #expect(importedFood.servingGrams == 150)
        #expect(importedFood.kcal == 400)
        #expect(importedFood.protein == 20)
        #expect(importedFood.carbs == 60)
        #expect(importedFood.fat == 10)
        #expect(importedFood.updatedAt == t0.addingTimeInterval(60))
        #expect(importedFood.isDirty)
        #expect(importedFood.modifiedByDeviceID == "device-b")

        #expect(activeEntries.map(\.id) == [entry.id])
        let importedEntry = try #require(activeEntries.first)
        #expect(importedEntry.dayKey == today.rawValue)
        #expect(importedEntry.mealRaw == MealType.lunch.rawValue)
        #expect(importedEntry.name == "Ghar Dal")
        #expect(importedEntry.sourceRaw == FoodSource.custom.rawValue)
        #expect(importedEntry.sourceRef == food.id.uuidString)
        #expect(importedEntry.grams == 150)
        #expect(importedEntry.quantityText == "1 katori")
        #expect(importedEntry.kcal == 180)
        #expect(importedEntry.protein == 10)
        #expect(importedEntry.carbs == 26)
        #expect(importedEntry.fat == 4)
        #expect(importedEntry.loggedAt == t0)
        #expect(importedEntry.isDirty)
        #expect(importedEntry.modifiedByDeviceID == "device-b")

        #expect(activeGoals.map(\.id) == [FoodGoal.dailyID])
        let importedGoal = try #require(activeGoals.first)
        #expect(importedGoal.kcal == 2000)
        #expect(importedGoal.protein == 100)
        #expect(importedGoal.carbs == 250)
        #expect(importedGoal.fat == 60)
        #expect(try destService.currentGoal()?.id == FoodGoal.dailyID)

        // The source tombstone was not resurrected by import.
        #expect(try destCtx.fetch(FetchDescriptor<CustomFood>()).count == 2)
    }

    @Test func mergeOnDietCollectionsIsIdempotentAndRespectsNewerUpdatedAt() throws {
        let sourceContainer = try makeStore("diet-merge-src")
        let sourceCtx = sourceContainer.mainContext
        let sourceClock = TestClock(t0)
        let sourceService = DietService(
            context: sourceCtx,
            clock: sourceClock,
            deviceID: "device-a",
            calendarProvider: { self.calendar }
        )
        let today = DayKey.dayKey(for: t0, calendar: calendar)
        let food = try sourceService.createCustomFood(
            CustomFoodDraft(name: "Poha", servingName: "1 bowl", servingGrams: 200, kcal: 250, protein: 6, carbs: 45, fat: 5)
        )
        _ = try sourceService.logCustomFood(food, meal: .breakfast, grams: 200, quantityText: "1 bowl", on: today)
        _ = try sourceService.setGoal(FoodGoalDraft(kcal: 1800))

        let archiveV1 = try ExportArchiveService.exportData(from: sourceCtx, appVersion: "1.0.0 (1)", now: t0)

        let destContainer = try makeStore("diet-merge-dst")
        let destCtx = destContainer.mainContext
        let firstMerge = try ExportArchiveService.importArchive(
            data: archiveV1,
            mode: .merge,
            into: destCtx,
            deviceID: "device-b",
            now: t0
        )
        #expect(firstMerge.insertedCount == 3)
        #expect(firstMerge.updatedCount == 0)

        let secondMerge = try ExportArchiveService.importArchive(
            data: archiveV1,
            mode: .merge,
            into: destCtx,
            deviceID: "device-b",
            now: t0
        )
        #expect(secondMerge.insertedCount == 0)
        #expect(secondMerge.updatedCount == 0)
        #expect(secondMerge.skippedCount == 3)

        // Newer local destination value survives a stale merge.
        let t2 = t0.addingTimeInterval(600)
        let foodID = food.id
        let destFood = try #require(
            try destCtx.fetch(FetchDescriptor<CustomFood>(predicate: #Predicate { $0.id == foodID })).first
        )
        destFood.kcal = 300
        destFood.updatedAt = t2
        destFood.isDirty = false
        try destCtx.save()

        let staleMerge = try ExportArchiveService.importArchive(
            data: archiveV1,
            mode: .merge,
            into: destCtx,
            deviceID: "device-b",
            now: t2
        )
        #expect(staleMerge.skippedCount == 3)
        #expect(destFood.kcal == 300)
        #expect(!destFood.isDirty)
    }

    @Test func invalidDietArchivesRejectAtomicallyWithoutCorruptingExistingStore() throws {
        let container = try makeStore("diet-invalid")
        let ctx = container.mainContext
        let service = DietService(
            context: ctx,
            clock: TestClock(t0),
            deviceID: "device-1",
            calendarProvider: { self.calendar }
        )
        let today = DayKey.dayKey(for: t0, calendar: calendar)

        let existingFood = try service.createCustomFood(
            CustomFoodDraft(name: "Keep Me", brand: "Home", servingName: "1 cup", servingGrams: 240, kcal: 90, protein: 3, carbs: 12, fat: 2)
        )
        let existingEntry = try service.logCustomFood(existingFood, meal: .snacks, grams: 240, quantityText: "1 cup", on: today)
        let existingGoal = try service.setGoal(FoodGoalDraft(kcal: 1900, protein: 90))
        try ctx.save()

        let foodCountBefore = try ctx.fetchCount(FetchDescriptor<CustomFood>())
        let entryCountBefore = try ctx.fetchCount(FetchDescriptor<FoodEntry>())
        let goalCountBefore = try ctx.fetchCount(FetchDescriptor<FoodGoal>())

        let validFoodID = UUID()
        let validEntryID = UUID()
        let validGoalRecordID = UUID()

        let invalidArchives: [(collection: String, collections: [String: [[String: Any]]])] = [
            ("custom_foods", ["custom_foods": [
                validCustomFoodRecord(id: validFoodID),
                invalidCustomFoodRecord(name: "   "),
            ]]),
            ("custom_foods", ["custom_foods": [
                validCustomFoodRecord(id: validFoodID),
                invalidCustomFoodRecord(kcal: -1),
            ]]),
            ("custom_foods", ["custom_foods": [
                validCustomFoodRecord(id: validFoodID),
                invalidCustomFoodRecord(servingGrams: 0),
            ]]),
            ("food_entries", ["food_entries": [
                validFoodEntryRecord(id: validEntryID, dayKey: today.rawValue),
                invalidFoodEntryRecord(dayKey: "2026-02-30"),
            ]]),
            ("food_entries", ["food_entries": [
                validFoodEntryRecord(id: validEntryID, dayKey: today.rawValue),
                invalidFoodEntryRecord(mealRaw: "brunch"),
            ]]),
            ("food_entries", ["food_entries": [
                validFoodEntryRecord(id: validEntryID, dayKey: today.rawValue),
                invalidFoodEntryRecord(sourceRaw: "mystery"),
            ]]),
            ("food_entries", ["food_entries": [
                validFoodEntryRecord(id: validEntryID, dayKey: today.rawValue),
                invalidFoodEntryRecord(grams: 0),
            ]]),
            ("food_entries", ["food_entries": [
                validFoodEntryRecord(id: validEntryID, dayKey: today.rawValue),
                invalidFoodEntryRecord(kcal: 200_000),
            ]]),
            ("food_goals", ["food_goals": [
                validFoodGoalRecord(id: validGoalRecordID),
                invalidFoodGoalRecord(kcal: 0),
            ]]),
            ("food_goals", ["food_goals": [
                validFoodGoalRecord(id: validGoalRecordID),
                invalidFoodGoalRecord(protein: 150_000),
            ]]),
            ("food_goals", ["food_goals": [
                validFoodGoalRecord(id: validGoalRecordID),
                invalidFoodGoalRecord(fat: -5),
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
            #expect(try ctx.fetchCount(FetchDescriptor<CustomFood>()) == foodCountBefore)
            #expect(try ctx.fetchCount(FetchDescriptor<FoodEntry>()) == entryCountBefore)
            #expect(try ctx.fetchCount(FetchDescriptor<FoodGoal>()) == goalCountBefore)

            let activeFoods = try ctx.fetch(FetchDescriptor<CustomFood>(predicate: #Predicate { $0.deletedAt == nil }))
            let activeEntries = try ctx.fetch(FetchDescriptor<FoodEntry>(predicate: #Predicate { $0.deletedAt == nil }))
            let activeGoals = try ctx.fetch(FetchDescriptor<FoodGoal>(predicate: #Predicate { $0.deletedAt == nil }))
            #expect(activeFoods.map(\.id) == [existingFood.id])
            #expect(activeFoods.first?.name == "Keep Me")
            #expect(activeFoods.first?.kcal == 90)
            #expect(activeFoods.first?.isDirty == true)
            #expect(activeFoods.first?.modifiedByDeviceID == "device-1")
            #expect(activeEntries.map(\.id) == [existingEntry.id])
            #expect(activeEntries.first?.kcal == 90)
            #expect(activeGoals.map(\.id) == [existingGoal.id])
            #expect(activeGoals.first?.kcal == 1900)

            let validFoodIDCopy = validFoodID
            let validEntryIDCopy = validEntryID
            let validGoalRecordIDCopy = validGoalRecordID
            #expect(try ctx.fetch(FetchDescriptor<CustomFood>(predicate: #Predicate { $0.id == validFoodIDCopy })).isEmpty)
            #expect(try ctx.fetch(FetchDescriptor<FoodEntry>(predicate: #Predicate { $0.id == validEntryIDCopy })).isEmpty)
            #expect(try ctx.fetch(FetchDescriptor<FoodGoal>(predicate: #Predicate { $0.id == validGoalRecordIDCopy })).isEmpty)
        }
    }

    // MARK: - Sync Payloads

    @Test func dietSyncPayloadsRoundTrip() throws {
        #expect(SyncCollection.customFoods.rawValue == "custom_foods")
        #expect(SyncCollection.foodEntries.rawValue == "food_entries")
        #expect(SyncCollection.foodGoals.rawValue == "food_goals")

        let payloads: [(SyncCollection, SyncRecordPayload)] = [
            (.customFoods, .customFood(CustomFoodPayload(
                name: "Whey",
                brand: "Acme",
                servingName: "1 scoop",
                servingGrams: 30,
                kcal: 120,
                protein: 24,
                carbs: 3,
                fat: 1
            ))),
            (.foodEntries, .foodEntry(FoodEntryPayload(
                dayKey: "2026-12-20",
                mealRaw: MealType.breakfast.rawValue,
                name: "Idli",
                sourceRaw: FoodSource.ifct.rawValue,
                sourceRef: "X001",
                grams: 80,
                quantityText: "2 idli",
                kcal: 120,
                protein: 4,
                carbs: 24,
                fat: 0.4,
                loggedAt: t0
            ))),
            (.foodGoals, .foodGoal(FoodGoalPayload(kcal: 2000, protein: 100, carbs: 250, fat: 60))),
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
                serverSeq: 7
            )
            let encoded = try encoder.encode(envelope)
            let decoded = try decoder.decode(SyncRecordEnvelope.self, from: encoded)
            #expect(decoded == envelope)

            let dto = try SyncRecordDTO(userID: userID, envelope: envelope)
            #expect(dto.collection == collection.rawValue)
            #expect(try dto.decodePayload(for: collection) == payload)
        }
    }

    @Test func dietSyncConvergesWithLWWAndTombstones() async throws {
        let transport = InMemorySyncTransport()
        let containerA = try makeStore("dietSyncA")
        let containerB = try makeStore("dietSyncB")
        let cursorA = SyncCursorStore(defaults: makeDefaults("dietSyncA"))
        let cursorB = SyncCursorStore(defaults: makeDefaults("dietSyncB"))

        let foodID = UUID()
        let entryID = UUID()
        let dayKey = "2026-12-20"

        let ctxA = ModelContext(containerA)
        ctxA.insert(CustomFood(
            id: foodID,
            name: "Dal",
            brand: "Home",
            servingName: "1 katori",
            servingGrams: 150,
            kcal: 180,
            protein: 10,
            carbs: 26,
            fat: 4,
            updatedAt: t0,
            isDirty: true,
            modifiedByDeviceID: "dev-a"
        ))
        ctxA.insert(FoodEntry(
            id: entryID,
            dayKey: dayKey,
            mealRaw: MealType.lunch.rawValue,
            name: "Dal",
            sourceRaw: FoodSource.custom.rawValue,
            sourceRef: foodID.uuidString,
            grams: 150,
            quantityText: "1 katori",
            kcal: 180,
            protein: 10,
            carbs: 26,
            fat: 4,
            loggedAt: t0,
            updatedAt: t0,
            isDirty: true,
            modifiedByDeviceID: "dev-a"
        ))
        ctxA.insert(FoodGoal(
            id: FoodGoal.dailyID,
            kcal: 2000,
            protein: 100,
            carbs: 250,
            fat: 60,
            updatedAt: t0,
            isDirty: true,
            modifiedByDeviceID: "dev-a"
        ))
        try ctxA.save()

        let engineA = SyncEngine(modelContainer: containerA, transport: transport, cursorStore: cursorA, userID: userID)
        let engineB = SyncEngine(modelContainer: containerB, transport: transport, cursorStore: cursorB, userID: userID)

        let pushResult = await engineA.syncNow()
        #expect(pushResult?.pushedCount == 3)
        let batches = await transport.recordedPushBatches()
        #expect(batches.count == 1)
        #expect(batches[0].map(\.collection) == [
            SyncCollection.customFoods.rawValue,
            SyncCollection.foodEntries.rawValue,
            SyncCollection.foodGoals.rawValue,
        ])

        let pullResult = await engineB.syncNow()
        #expect(pullResult?.pulledCount == 3)
        #expect(pullResult?.appliedCount == 3)

        let readB = ModelContext(containerB)
        let syncedFood = try #require(try readB.fetch(FetchDescriptor<CustomFood>()).first)
        let syncedEntry = try #require(try readB.fetch(FetchDescriptor<FoodEntry>()).first)
        let syncedGoal = try #require(try readB.fetch(FetchDescriptor<FoodGoal>()).first)
        #expect(syncedFood.name == "Dal")
        #expect(syncedFood.brand == "Home")
        #expect(syncedEntry.kcal == 180)
        #expect(syncedEntry.sourceRef == foodID.uuidString)
        #expect(syncedGoal.id == FoodGoal.dailyID)
        #expect(syncedGoal.kcal == 2000)
        #expect(!syncedFood.isDirty)
        #expect(!syncedEntry.isDirty)
        #expect(!syncedGoal.isDirty)

        // LWW: a stale edit on A loses to a newer edit on B.
        let tStale = t0.addingTimeInterval(5)
        let tNewer = t0.addingTimeInterval(60)
        let editCtxA = ModelContext(containerA)
        let editFoodA = try #require(try editCtxA.fetch(FetchDescriptor<CustomFood>()).first)
        editFoodA.name = "Stale A"
        editFoodA.updatedAt = tStale
        editFoodA.modifiedByDeviceID = "dev-a"
        editFoodA.isDirty = true
        let editGoalA = try #require(try editCtxA.fetch(FetchDescriptor<FoodGoal>()).first)
        editGoalA.kcal = 2100
        editGoalA.updatedAt = tStale
        editGoalA.modifiedByDeviceID = "dev-a"
        editGoalA.isDirty = true
        try editCtxA.save()

        let editCtxB = ModelContext(containerB)
        let editFoodB = try #require(try editCtxB.fetch(FetchDescriptor<CustomFood>()).first)
        editFoodB.name = "Fresh B"
        editFoodB.updatedAt = tNewer
        editFoodB.modifiedByDeviceID = "dev-b"
        editFoodB.isDirty = true
        let editGoalB = try #require(try editCtxB.fetch(FetchDescriptor<FoodGoal>()).first)
        editGoalB.kcal = 2200
        editGoalB.updatedAt = tNewer
        editGoalB.modifiedByDeviceID = "dev-b"
        editGoalB.isDirty = true
        try editCtxB.save()

        _ = await engineA.syncNow()
        _ = await engineB.syncNow()
        _ = await engineA.syncNow()

        let readA = ModelContext(containerA)
        let readBFinal = ModelContext(containerB)
        #expect(try readA.fetch(FetchDescriptor<CustomFood>()).first?.name == "Fresh B")
        #expect(try readA.fetch(FetchDescriptor<CustomFood>()).first?.updatedAt == tNewer)
        #expect(try readBFinal.fetch(FetchDescriptor<CustomFood>()).first?.name == "Fresh B")
        #expect(try readA.fetch(FetchDescriptor<FoodGoal>()).first?.kcal == 2200)
        #expect(try readBFinal.fetch(FetchDescriptor<FoodGoal>()).first?.kcal == 2200)

        // Tombstones propagate for food entries and goals.
        let tDelete = tNewer.addingTimeInterval(60)
        do {
            let deleteCtx = ModelContext(containerA)
            let entry = try #require(try deleteCtx.fetch(FetchDescriptor<FoodEntry>()).first)
            entry.deletedAt = tDelete
            entry.updatedAt = tDelete
            entry.modifiedByDeviceID = "dev-a"
            entry.isDirty = true
            let goal = try #require(try deleteCtx.fetch(FetchDescriptor<FoodGoal>()).first)
            goal.deletedAt = tDelete
            goal.updatedAt = tDelete
            goal.modifiedByDeviceID = "dev-a"
            goal.isDirty = true
            try deleteCtx.save()
        }
        _ = await engineA.syncNow()
        _ = await engineB.syncNow()

        let tombstoneCtxB = ModelContext(containerB)
        let tombstonedEntry = try #require(try tombstoneCtxB.fetch(FetchDescriptor<FoodEntry>()).first)
        let tombstonedGoal = try #require(try tombstoneCtxB.fetch(FetchDescriptor<FoodGoal>()).first)
        #expect(tombstonedEntry.deletedAt == tDelete)
        #expect(tombstonedEntry.updatedAt == tDelete)
        #expect(tombstonedGoal.deletedAt == tDelete)

        // A newer resurrection on B wins over the tombstone on A.
        let tResurrect = tDelete.addingTimeInterval(60)
        do {
            let resurrectCtx = ModelContext(containerB)
            let goal = try #require(try resurrectCtx.fetch(FetchDescriptor<FoodGoal>()).first)
            goal.deletedAt = nil
            goal.updatedAt = tResurrect
            goal.kcal = 1800
            goal.modifiedByDeviceID = "dev-b"
            goal.isDirty = true
            try resurrectCtx.save()
        }
        _ = await engineB.syncNow()
        _ = await engineA.syncNow()

        let revivedCtxA = ModelContext(containerA)
        let revivedGoal = try #require(try revivedCtxA.fetch(FetchDescriptor<FoodGoal>()).first)
        #expect(revivedGoal.deletedAt == nil)
        #expect(revivedGoal.updatedAt == tResurrect)
        #expect(revivedGoal.kcal == 1800)

        // Custom food tombstone propagates too.
        let tDeleteFood = tResurrect.addingTimeInterval(60)
        do {
            let deleteCtx = ModelContext(containerA)
            let food = try #require(try deleteCtx.fetch(FetchDescriptor<CustomFood>()).first)
            food.deletedAt = tDeleteFood
            food.updatedAt = tDeleteFood
            food.modifiedByDeviceID = "dev-a"
            food.isDirty = true
            try deleteCtx.save()
        }
        _ = await engineA.syncNow()
        _ = await engineB.syncNow()

        let finalCtxB = ModelContext(containerB)
        #expect(try finalCtxB.fetch(FetchDescriptor<CustomFood>()).first?.deletedAt == tDeleteFood)
    }

    @Test func syncPullSkipsInvalidDietPayloadsAndNormalizesValidOnes() async throws {
        let transport = InMemorySyncTransport()
        let container = try makeStore("dietPullValidation")
        let cursor = SyncCursorStore(defaults: makeDefaults("dietPullValidation"))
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

        // Invalid custom foods.
        try append(.customFoods, .customFood(CustomFoodPayload(name: "   ", servingName: "1 scoop", servingGrams: 30, kcal: 120, protein: 24, carbs: 3, fat: 1)))
        try append(.customFoods, .customFood(CustomFoodPayload(name: "Bad Serving", servingName: "1 scoop", servingGrams: 0, kcal: 120, protein: 24, carbs: 3, fat: 1)))
        // Invalid food entries.
        try append(.foodEntries, .foodEntry(FoodEntryPayload(dayKey: "2026-02-30", mealRaw: MealType.lunch.rawValue, name: "Dal", sourceRaw: FoodSource.custom.rawValue, grams: 100, quantityText: "1 bowl", kcal: 180, protein: 10, carbs: 26, fat: 4, loggedAt: t0)))
        try append(.foodEntries, .foodEntry(FoodEntryPayload(dayKey: dayKey, mealRaw: "brunch", name: "Dal", sourceRaw: FoodSource.custom.rawValue, grams: 100, quantityText: "1 bowl", kcal: 180, protein: 10, carbs: 26, fat: 4, loggedAt: t0)))
        try append(.foodEntries, .foodEntry(FoodEntryPayload(dayKey: dayKey, mealRaw: MealType.lunch.rawValue, name: "Dal", sourceRaw: "mystery", grams: 100, quantityText: "1 bowl", kcal: 180, protein: 10, carbs: 26, fat: 4, loggedAt: t0)))
        try append(.foodEntries, .foodEntry(FoodEntryPayload(dayKey: dayKey, mealRaw: MealType.lunch.rawValue, name: "Dal", sourceRaw: FoodSource.custom.rawValue, grams: 0, quantityText: "1 bowl", kcal: 180, protein: 10, carbs: 26, fat: 4, loggedAt: t0)))
        // Invalid food goals.
        try append(.foodGoals, .foodGoal(FoodGoalPayload(kcal: 0)))
        try append(.foodGoals, .foodGoal(FoodGoalPayload(protein: 200_000)))
        // Valid records.
        try append(.customFoods, .customFood(CustomFoodPayload(name: "  Trimmed Food  ", servingName: "1 scoop", servingGrams: 30, kcal: 120, protein: 24, carbs: 3, fat: 1)))
        try append(.foodEntries, .foodEntry(FoodEntryPayload(dayKey: dayKey, mealRaw: MealType.lunch.rawValue, name: "Dal", sourceRaw: FoodSource.custom.rawValue, grams: 150, quantityText: "1 katori", kcal: 180, protein: 10, carbs: 26, fat: 4, loggedAt: t0)))
        try append(.foodGoals, .foodGoal(FoodGoalPayload(kcal: 2000)))

        await transport.seed(records)
        let engine = SyncEngine(modelContainer: container, transport: transport, cursorStore: cursor, userID: userID)
        let result = await engine.syncNow()

        #expect(result?.pulledCount == 11)
        #expect(result?.appliedCount == 3)
        #expect(result?.skippedMalformedCount == 8)
        #expect(await engine.skippedMalformedCount == 8)

        let ctx = ModelContext(container)
        let foods = try ctx.fetch(FetchDescriptor<CustomFood>())
        let entries = try ctx.fetch(FetchDescriptor<FoodEntry>())
        let goals = try ctx.fetch(FetchDescriptor<FoodGoal>())
        #expect(foods.count == 1)
        #expect(foods.first?.name == "Trimmed Food")
        #expect(entries.count == 1)
        #expect(entries.first?.grams == 150)
        #expect(goals.count == 1)
        #expect(goals.first?.kcal == 2000)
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

    private func validCustomFoodRecord(id: UUID) -> [String: Any] {
        [
            "id": id.uuidString,
            "updatedAt": "2026-12-20T12:00:00Z",
            "name": "Valid Food",
            "brand": "Home",
            "servingName": "1 scoop",
            "servingGrams": 30,
            "kcal": 120,
            "protein": 24,
            "carbs": 3,
            "fat": 1,
        ]
    }

    private func invalidCustomFoodRecord(
        name: String = "Valid Food",
        servingGrams: Double = 30,
        kcal: Double = 120
    ) -> [String: Any] {
        var record = validCustomFoodRecord(id: UUID())
        record["name"] = name
        record["servingGrams"] = servingGrams
        record["kcal"] = kcal
        return record
    }

    private func validFoodEntryRecord(id: UUID, dayKey: String) -> [String: Any] {
        [
            "id": id.uuidString,
            "updatedAt": "2026-12-20T12:00:00Z",
            "dayKey": dayKey,
            "mealRaw": MealType.lunch.rawValue,
            "name": "Dal",
            "sourceRaw": FoodSource.custom.rawValue,
            "sourceRef": UUID().uuidString,
            "grams": 150,
            "quantityText": "1 katori",
            "kcal": 180,
            "protein": 10,
            "carbs": 26,
            "fat": 4,
            "loggedAt": "2026-12-20T10:00:00Z",
        ]
    }

    private func invalidFoodEntryRecord(
        dayKey: String = "2026-12-20",
        mealRaw: String = MealType.lunch.rawValue,
        sourceRaw: String = FoodSource.custom.rawValue,
        grams: Double = 150,
        kcal: Double = 180
    ) -> [String: Any] {
        var record = validFoodEntryRecord(id: UUID(), dayKey: dayKey)
        record["mealRaw"] = mealRaw
        record["sourceRaw"] = sourceRaw
        record["grams"] = grams
        record["kcal"] = kcal
        return record
    }

    private func validFoodGoalRecord(id: UUID) -> [String: Any] {
        [
            "id": id.uuidString,
            "updatedAt": "2026-12-20T12:00:00Z",
            "kcal": 2000,
            "protein": 100,
            "carbs": 250,
            "fat": 60,
        ]
    }

    private func invalidFoodGoalRecord(
        kcal: Double? = 2000,
        protein: Double? = 100,
        fat: Double? = 60
    ) -> [String: Any] {
        var record = validFoodGoalRecord(id: UUID())
        if let kcal { record["kcal"] = kcal }
        if let protein { record["protein"] = protein }
        if let fat { record["fat"] = fat }
        return record
    }
}
