import Foundation
import SwiftData
import Testing

struct Inc6ExportImportTests {
    private let utc = TimeZone(identifier: "UTC")!
    private let t0 = Date(timeIntervalSince1970: 1_797_700_000)
    private let userID = UUID(uuidString: "00000000-0000-0000-0000-0000000000c6")!

    private var calendar: Calendar {
        DayKey.isoCalendar(timeZone: utc)
    }

    private func makeStore(_ tag: String) throws -> ModelContainer {
        try HabitoStore.makeContainer(appGroupID: "group.test.inc6export.\(tag)", inMemory: true).container
    }

    private func makeDefaults(_ tag: String) -> UserDefaults {
        let suiteName = "habito.inc6sync.tests.\(tag).\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suiteName)!
        defaults.removePersistentDomain(forName: suiteName)
        return defaults
    }

    @Test func exportThenReplaceRoundTripsMedicationAndJournalPreservingDeterministicIDs() throws {
        let sourceContainer = try makeStore("inc6-src")
        let sourceCtx = sourceContainer.mainContext
        let today = DayKey.dayKey(for: t0, calendar: calendar)

        let medicationID = UUID()
        let doseID = MedicationDose.deterministicID(medicationID: medicationID, dayKey: today, timeMinutes: 8 * 60)
        let journalID = JournalEntry.deterministicID(dayKey: today)
        let tagID = UUID()
        let deletedDoseID = MedicationDose.deterministicID(medicationID: medicationID, dayKey: today, timeMinutes: 20 * 60)

        sourceCtx.insert(Medication(
            id: medicationID,
            name: "Vitamin D",
            doseAmount: 1000,
            doseUnitRaw: MedicationDoseUnit.iu.rawValue,
            scheduleRaw: MedicationSchedule.daily.rawValue,
            weekdays: [],
            timeMinutes: [8 * 60, 20 * 60],
            notes: "With food",
            isActive: true,
            pausedAt: nil,
            createdAt: t0,
            updatedAt: t0,
            isDirty: true,
            modifiedByDeviceID: "device-a"
        ))
        sourceCtx.insert(MedicationDose(
            id: doseID,
            medicationID: medicationID,
            dayKey: today.rawValue,
            timeMinutes: 8 * 60,
            stateRaw: MedicationDoseState.taken.rawValue,
            reasonRaw: nil,
            note: "Morning",
            updatedAt: t0.addingTimeInterval(10),
            isDirty: true,
            modifiedByDeviceID: "device-a"
        ))
        // Tombstoned dose must not be exported.
        sourceCtx.insert(MedicationDose(
            id: deletedDoseID,
            medicationID: medicationID,
            dayKey: today.rawValue,
            timeMinutes: 20 * 60,
            stateRaw: MedicationDoseState.skipped.rawValue,
            reasonRaw: MedicationSkipReason.forgot.rawValue,
            note: nil,
            updatedAt: t0.addingTimeInterval(20),
            deletedAt: t0.addingTimeInterval(30),
            isDirty: true,
            modifiedByDeviceID: "device-a"
        ))
        sourceCtx.insert(JournalTag(
            id: tagID,
            name: "Focus",
            normalizedName: "focus",
            createdAt: t0,
            updatedAt: t0.addingTimeInterval(40),
            isDirty: true,
            modifiedByDeviceID: "device-a"
        ))
        sourceCtx.insert(JournalEntry(
            id: journalID,
            dayKey: today.rawValue,
            bodyMarkdown: "Felt steady today.",
            tagIDs: [tagID],
            createdAt: t0,
            updatedAt: t0.addingTimeInterval(50),
            isDirty: true,
            modifiedByDeviceID: "device-a"
        ))
        try sourceCtx.save()

        let data = try ExportArchiveService.exportData(from: sourceCtx, appVersion: "1.0.0 (1)", now: t0.addingTimeInterval(100))

        let jsonObject = try #require(try JSONSerialization.jsonObject(with: data) as? [String: Any])
        let collections = try #require(jsonObject["collections"] as? [String: [[String: Any]]])
        let meds = try #require(collections[SyncCollection.medications.rawValue])
        let doses = try #require(collections[SyncCollection.medicationDoses.rawValue])
        let entries = try #require(collections[SyncCollection.journalEntries.rawValue])
        let tags = try #require(collections[SyncCollection.journalTags.rawValue])

        #expect(meds.compactMap { $0["id"] as? String } == [medicationID.uuidString])
        #expect(doses.compactMap { $0["id"] as? String } == [doseID.uuidString])
        #expect(entries.compactMap { $0["id"] as? String } == [journalID.uuidString])
        #expect(tags.compactMap { $0["id"] as? String } == [tagID.uuidString])

        for records in [meds, doses, entries, tags] {
            for record in records {
                #expect(record["deletedAt"] == nil)
                #expect(record["isDirty"] == nil)
                #expect(record["modifiedByDeviceID"] == nil)
            }
        }

        // Destination has local-only records that Replace must soft-delete.
        let destContainer = try makeStore("inc6-dst")
        let destCtx = destContainer.mainContext
        let localOnlyMedID = UUID()
        destCtx.insert(Medication(
            id: localOnlyMedID,
            name: "Old med",
            doseAmount: 5,
            doseUnitRaw: MedicationDoseUnit.mg.rawValue,
            scheduleRaw: MedicationSchedule.daily.rawValue,
            weekdays: [],
            timeMinutes: [9 * 60],
            notes: nil,
            isActive: true,
            pausedAt: nil,
            createdAt: t0,
            updatedAt: t0,
            isDirty: false,
            modifiedByDeviceID: "device-b"
        ))
        try destCtx.save()

        let importTime = t0.addingTimeInterval(200)
        let summary = try ExportArchiveService.importArchive(
            data: data,
            mode: .replace,
            into: destCtx,
            deviceID: "device-b",
            now: importTime
        )

        #expect(summary.mode == .replace)
        #expect(summary.insertedCount == 4)
        #expect(summary.softDeletedCount == 1)

        let localMed = try #require(try destCtx.fetch(FetchDescriptor<Medication>(predicate: #Predicate { $0.id == localOnlyMedID })).first)
        #expect(localMed.deletedAt == importTime)
        #expect(localMed.isDirty)
        #expect(localMed.modifiedByDeviceID == "device-b")

        let activeMeds = try destCtx.fetch(FetchDescriptor<Medication>(predicate: #Predicate { $0.deletedAt == nil }))
        let activeDoses = try destCtx.fetch(FetchDescriptor<MedicationDose>(predicate: #Predicate { $0.deletedAt == nil }))
        let activeEntries = try destCtx.fetch(FetchDescriptor<JournalEntry>(predicate: #Predicate { $0.deletedAt == nil }))
        let activeTags = try destCtx.fetch(FetchDescriptor<JournalTag>(predicate: #Predicate { $0.deletedAt == nil }))

        #expect(activeMeds.map(\.id) == [medicationID])
        #expect(activeDoses.map(\.id) == [doseID])
        #expect(activeEntries.map(\.id) == [journalID])
        #expect(activeTags.map(\.id) == [tagID])

        // Deterministic IDs preserved.
        #expect(activeDoses.first?.id == MedicationDose.deterministicID(medicationID: medicationID, dayKey: today, timeMinutes: 8 * 60))
        #expect(activeEntries.first?.id == JournalEntry.deterministicID(dayKey: today))

        // Fields round-tripped.
        #expect(activeMeds.first?.name == "Vitamin D")
        #expect(activeMeds.first?.doseUnitRaw == MedicationDoseUnit.iu.rawValue)
        #expect(activeDoses.first?.stateRaw == MedicationDoseState.taken.rawValue)
        #expect(activeDoses.first?.note == "Morning")
        #expect(activeEntries.first?.bodyMarkdown == "Felt steady today.")
        #expect(activeEntries.first?.tagIDs == [tagID])
        #expect(activeTags.first?.normalizedName == "focus")

        // Tombstoned source dose was not resurrected.
        #expect(try destCtx.fetch(FetchDescriptor<MedicationDose>()).count == 1)
    }

    @Test func mergeIsIdempotentAndRespectsLWWForMedicationAndJournal() throws {
        let today = DayKey.dayKey(for: t0, calendar: calendar)
        let medicationID = UUID()
        let doseID = MedicationDose.deterministicID(medicationID: medicationID, dayKey: today, timeMinutes: 9 * 60)
        let journalID = JournalEntry.deterministicID(dayKey: today)
        let tagID = UUID()
        let ts = SyncDateCodec.string(from: t0)

        let data = try archiveJSON(collections: [
            SyncCollection.medications.rawValue: [[
                "id": medicationID.uuidString,
                "updatedAt": ts,
                "name": "Magnesium",
                "doseAmount": 200.0,
                "doseUnitRaw": MedicationDoseUnit.mg.rawValue,
                "scheduleRaw": MedicationSchedule.daily.rawValue,
                "weekdays": [Int](),
                "timeMinutes": [9 * 60],
                "notes": NSNull(),
                "isActive": true,
                "pausedAt": NSNull(),
                "createdAt": ts,
            ]],
            SyncCollection.medicationDoses.rawValue: [[
                "id": doseID.uuidString,
                "updatedAt": ts,
                "medicationID": medicationID.uuidString,
                "dayKey": today.rawValue,
                "timeMinutes": 9 * 60,
                "stateRaw": MedicationDoseState.taken.rawValue,
                "reasonRaw": NSNull(),
                "note": NSNull(),
            ]],
            SyncCollection.journalTags.rawValue: [[
                "id": tagID.uuidString,
                "updatedAt": ts,
                "name": "Focus",
                "normalizedName": "focus",
                "createdAt": ts,
            ]],
            SyncCollection.journalEntries.rawValue: [[
                "id": journalID.uuidString,
                "updatedAt": ts,
                "dayKey": today.rawValue,
                "bodyMarkdown": "First body",
                "tagIDs": [tagID.uuidString],
                "createdAt": ts,
            ]],
        ])

        let destContainer = try makeStore("inc6-merge")
        let destCtx = destContainer.mainContext

        let first = try ExportArchiveService.importArchive(data: data, mode: .merge, into: destCtx, deviceID: "device-b", now: t0)
        #expect(first.insertedCount == 4)
        #expect(first.updatedCount == 0)

        let second = try ExportArchiveService.importArchive(data: data, mode: .merge, into: destCtx, deviceID: "device-b", now: t0)
        #expect(second.insertedCount == 0)
        #expect(second.updatedCount == 0)
        #expect(second.skippedCount == 4)

        // Older incoming record is skipped (LWW by updatedAt).
        let olderData = try archiveJSON(collections: [
            SyncCollection.journalEntries.rawValue: [[
                "id": journalID.uuidString,
                "updatedAt": SyncDateCodec.string(from: t0.addingTimeInterval(-60)),
                "dayKey": today.rawValue,
                "bodyMarkdown": "Older body",
                "tagIDs": [String](),
                "createdAt": ts,
            ]],
        ])
        let older = try ExportArchiveService.importArchive(data: olderData, mode: .merge, into: destCtx, deviceID: "device-b", now: t0)
        #expect(older.skippedCount == 1)
        let entry = try #require(try destCtx.fetch(FetchDescriptor<JournalEntry>(predicate: #Predicate { $0.id == journalID })).first)
        #expect(entry.bodyMarkdown == "First body")

        // Newer incoming record updates.
        let newerData = try archiveJSON(collections: [
            SyncCollection.journalEntries.rawValue: [[
                "id": journalID.uuidString,
                "updatedAt": SyncDateCodec.string(from: t0.addingTimeInterval(60)),
                "dayKey": today.rawValue,
                "bodyMarkdown": "Newer body",
                "tagIDs": [tagID.uuidString],
                "createdAt": ts,
            ]],
        ])
        let newer = try ExportArchiveService.importArchive(data: newerData, mode: .merge, into: destCtx, deviceID: "device-b", now: t0)
        #expect(newer.updatedCount == 1)
        let updated = try #require(try destCtx.fetch(FetchDescriptor<JournalEntry>(predicate: #Predicate { $0.id == journalID })).first)
        #expect(updated.bodyMarkdown == "Newer body")
        #expect(updated.isDirty)
        #expect(updated.modifiedByDeviceID == "device-b")
    }

    @Test func invalidArchiveIsRejectedAtomically() throws {
        let container = try makeStore("inc6-invalid")
        let ctx = container.mainContext
        let today = DayKey.dayKey(for: t0, calendar: calendar)
        let existingID = UUID()
        ctx.insert(Medication(
            id: existingID,
            name: "Existing",
            doseAmount: 1,
            doseUnitRaw: MedicationDoseUnit.mg.rawValue,
            scheduleRaw: MedicationSchedule.daily.rawValue,
            weekdays: [],
            timeMinutes: [8 * 60],
            notes: nil,
            isActive: true,
            pausedAt: nil,
            createdAt: t0,
            updatedAt: t0,
            isDirty: false,
            modifiedByDeviceID: "device-a"
        ))
        try ctx.save()

        // Invalid: bad doseUnit enum.
        let badData = try archiveJSON(collections: [
            SyncCollection.medications.rawValue: [[
                "id": UUID().uuidString,
                "updatedAt": SyncDateCodec.string(from: t0),
                "name": "Bad",
                "doseAmount": 1.0,
                "doseUnitRaw": "not-a-unit",
                "scheduleRaw": MedicationSchedule.daily.rawValue,
                "weekdays": [Int](),
                "timeMinutes": [8 * 60],
                "notes": NSNull(),
                "isActive": true,
                "pausedAt": NSNull(),
                "createdAt": SyncDateCodec.string(from: t0),
            ]],
        ])

        #expect(throws: ExportArchiveError.self) {
            try ExportArchiveService.importArchive(data: badData, mode: .replace, into: ctx, deviceID: "device-b", now: t0)
        }

        // Existing data unchanged (atomic rejection).
        let meds = try ctx.fetch(FetchDescriptor<Medication>())
        #expect(meds.count == 1)
        #expect(meds.first?.id == existingID)
        #expect(meds.first?.name == "Existing")
        #expect(meds.first?.deletedAt == nil)
    }

    @Test func syncPayloadRoundTripForMedicationAndJournal() throws {
        let today = DayKey.dayKey(for: t0, calendar: calendar)
        let medID = UUID()
        let doseID = MedicationDose.deterministicID(medicationID: medID, dayKey: today, timeMinutes: 480)
        let tagID = UUID()
        let entryID = JournalEntry.deterministicID(dayKey: today)

        let med = Medication(id: medID, name: "Vit C", doseAmount: 500, doseUnitRaw: MedicationDoseUnit.mg.rawValue, scheduleRaw: MedicationSchedule.weekdays.rawValue, weekdays: [1,3,5], timeMinutes: [480], notes: "note", isActive: true, pausedAt: nil, createdAt: t0, updatedAt: t0, isDirty: true, modifiedByDeviceID: "d1")
        let dose = MedicationDose(id: doseID, medicationID: medID, dayKey: today.rawValue, timeMinutes: 480, stateRaw: MedicationDoseState.skipped.rawValue, reasonRaw: MedicationSkipReason.ranOut.rawValue, note: "n", updatedAt: t0, isDirty: true, modifiedByDeviceID: "d1")
        let tag = JournalTag(id: tagID, name: "Focus", normalizedName: "focus", createdAt: t0, updatedAt: t0, isDirty: true, modifiedByDeviceID: "d1")
        let entry = JournalEntry(id: entryID, dayKey: today.rawValue, bodyMarkdown: "Body", tagIDs: [tagID], createdAt: t0, updatedAt: t0, isDirty: true, modifiedByDeviceID: "d1")

        for (collection, envelope) in [
            (SyncCollection.medications, SyncRecordEnvelope(model: med)),
            (SyncCollection.medicationDoses, SyncRecordEnvelope(model: dose)),
            (SyncCollection.journalTags, SyncRecordEnvelope(model: tag)),
            (SyncCollection.journalEntries, SyncRecordEnvelope(model: entry)),
        ] {
            let data = try SyncDateCodec.makeEncoder().encode(envelope)
            let decoded = try SyncDateCodec.makeDecoder().decode(SyncRecordEnvelope.self, from: data)
            #expect(decoded.collection == collection)
            #expect(decoded.id == envelope.id)
            #expect(decoded.updatedAt == envelope.updatedAt)
            #expect(decoded.deviceID == "d1")
            // Re-encode to ensure payload round-trips stably.
            let redata = try SyncDateCodec.makeEncoder().encode(decoded)
            let redecoded = try SyncDateCodec.makeDecoder().decode(SyncRecordEnvelope.self, from: redata)
            #expect(redecoded == decoded)
        }
    }

    @Test func twoDeviceSyncLWWTombstonesAndMalformedPullSkip() async throws {
        let transport = InMemorySyncTransport()
        let now = t0
        let day = DayKey.dayKey(for: now, calendar: calendar)

        let containerA = try makeStore("inc6-sync-a")
        let containerB = try makeStore("inc6-sync-b")
        let cursorA = SyncCursorStore(defaults: makeDefaults("inc6-sync-a"))
        let cursorB = SyncCursorStore(defaults: makeDefaults("inc6-sync-b"))
        let engineA = SyncEngine(modelContainer: containerA, transport: transport, cursorStore: cursorA, userID: userID)
        let engineB = SyncEngine(modelContainer: containerB, transport: transport, cursorStore: cursorB, userID: userID)

        let medID = UUID()
        let doseID = MedicationDose.deterministicID(medicationID: medID, dayKey: day, timeMinutes: 8 * 60)
        let journalID = JournalEntry.deterministicID(dayKey: day)

        // Device A creates records.
        let ctxA = ModelContext(containerA)
        ctxA.insert(Medication(
            id: medID,
            name: "Med A",
            doseAmount: 10,
            doseUnitRaw: MedicationDoseUnit.mg.rawValue,
            scheduleRaw: MedicationSchedule.daily.rawValue,
            weekdays: [],
            timeMinutes: [8 * 60],
            notes: nil,
            isActive: true,
            pausedAt: nil,
            createdAt: now,
            updatedAt: now,
            isDirty: true,
            modifiedByDeviceID: "device-a"
        ))
        ctxA.insert(MedicationDose(
            id: doseID,
            medicationID: medID,
            dayKey: day.rawValue,
            timeMinutes: 8 * 60,
            stateRaw: MedicationDoseState.taken.rawValue,
            reasonRaw: nil,
            note: nil,
            updatedAt: now,
            isDirty: true,
            modifiedByDeviceID: "device-a"
        ))
        ctxA.insert(JournalEntry(
            id: journalID,
            dayKey: day.rawValue,
            bodyMarkdown: "A version",
            tagIDs: [],
            createdAt: now,
            updatedAt: now,
            isDirty: true,
            modifiedByDeviceID: "device-a"
        ))
        try ctxA.save()

        let resultA = try await engineA.syncNow()
        #expect(resultA?.pushedCount == 3)

        // Device B pulls.
        let resultB1 = try await engineB.syncNow()
        #expect((resultB1?.pulledCount ?? 0) >= 3)
        #expect((resultB1?.appliedCount ?? 0) >= 3)

        let ctxB = ModelContext(containerB)
        let medB = try #require(try ctxB.fetch(FetchDescriptor<Medication>(predicate: #Predicate { $0.id == medID })).first)
        #expect(medB.name == "Med A")
        let journalB = try #require(try ctxB.fetch(FetchDescriptor<JournalEntry>(predicate: #Predicate { $0.id == journalID })).first)
        #expect(journalB.bodyMarkdown == "A version")

        // LWW: Device B updates journal later -> wins after sync.
        journalB.bodyMarkdown = "B version"
        journalB.updatedAt = now.addingTimeInterval(60)
        journalB.isDirty = true
        journalB.modifiedByDeviceID = "device-b"
        try ctxB.save()
        _ = try await engineB.syncNow()
        _ = try await engineA.syncNow()

        let ctxA2 = ModelContext(containerA)
        let journalA2 = try #require(try ctxA2.fetch(FetchDescriptor<JournalEntry>(predicate: #Predicate { $0.id == journalID })).first)
        #expect(journalA2.bodyMarkdown == "B version")
        #expect(journalA2.isDirty == false)

        // Tombstone propagates: Device A deletes dose.
        let doseA2 = try #require(try ctxA2.fetch(FetchDescriptor<MedicationDose>(predicate: #Predicate { $0.id == doseID })).first)
        doseA2.deletedAt = now.addingTimeInterval(120)
        doseA2.updatedAt = now.addingTimeInterval(120)
        doseA2.isDirty = true
        doseA2.modifiedByDeviceID = "device-a"
        try ctxA2.save()
        _ = try await engineA.syncNow()
        _ = try await engineB.syncNow()

        let ctxB2 = ModelContext(containerB)
        let doseB2 = try #require(try ctxB2.fetch(FetchDescriptor<MedicationDose>(predicate: #Predicate { $0.id == doseID })).first)
        #expect(doseB2.deletedAt != nil)

        // Malformed pull payload is skipped (does not block other records).
        let badDTO = SyncRecordDTO(
            userID: userID,
            collection: SyncCollection.medications.rawValue,
            id: UUID(),
            data: .object(["name": .int(123)]), // invalid type
            updatedAt: now.addingTimeInterval(200),
            deviceID: "device-x",
            deletedAt: nil,
            serverSeq: nil
        )
        let goodMedID = UUID()
        let goodDTO = try SyncRecordDTO(
            userID: userID,
            envelope: SyncRecordEnvelope(model: Medication(
                id: goodMedID,
                name: "Good Med",
                doseAmount: 1,
                doseUnitRaw: MedicationDoseUnit.g.rawValue,
                scheduleRaw: MedicationSchedule.daily.rawValue,
                weekdays: [],
                timeMinutes: [600],
                notes: nil,
                isActive: true,
                pausedAt: nil,
                createdAt: now,
                updatedAt: now.addingTimeInterval(201),
                isDirty: true,
                modifiedByDeviceID: "device-x"
            ))
        )
        await transport.seed([badDTO, goodDTO])
        let resultB2 = try await engineB.syncNow()
        #expect((resultB2?.skippedMalformedCount ?? 0) >= 1)
        let ctxB3 = ModelContext(containerB)
        let goodMed = try ctxB3.fetch(FetchDescriptor<Medication>(predicate: #Predicate { $0.id == goodMedID })).first
        #expect(goodMed?.name == "Good Med")
    }

    @Test func wipeAllUserDataClearsMedicationAndJournal() throws {
        let container = try makeStore("inc6-wipe")
        let ctx = container.mainContext
        let today = DayKey.dayKey(for: t0, calendar: calendar)
        let defaults = makeDefaults("inc6-wipe")
        let cursor = SyncCursorStore(defaults: defaults)
        cursor.lastPulledSeq = 42
        cursor.lastSyncedAt = t0

        ctx.insert(Medication(id: UUID(), name: "M", doseAmount: 1, doseUnitRaw: MedicationDoseUnit.mg.rawValue, scheduleRaw: MedicationSchedule.daily.rawValue, weekdays: [], timeMinutes: [480], notes: nil, isActive: true, pausedAt: nil, createdAt: t0, updatedAt: t0, isDirty: true, modifiedByDeviceID: "d"))
        ctx.insert(MedicationDose(id: UUID(), medicationID: UUID(), dayKey: today.rawValue, timeMinutes: 480, stateRaw: MedicationDoseState.taken.rawValue, reasonRaw: nil, note: nil, updatedAt: t0, isDirty: true, modifiedByDeviceID: "d"))
        ctx.insert(JournalEntry(id: JournalEntry.deterministicID(dayKey: today), dayKey: today.rawValue, bodyMarkdown: "x", tagIDs: [], createdAt: t0, updatedAt: t0, isDirty: true, modifiedByDeviceID: "d"))
        ctx.insert(JournalTag(id: UUID(), name: "t", normalizedName: "t", createdAt: t0, updatedAt: t0, isDirty: true, modifiedByDeviceID: "d"))
        try ctx.save()

        try HabitoStore.wipeAllUserData(in: ctx, cursorStore: cursor)

        #expect(try ctx.fetch(FetchDescriptor<Medication>()).isEmpty)
        #expect(try ctx.fetch(FetchDescriptor<MedicationDose>()).isEmpty)
        #expect(try ctx.fetch(FetchDescriptor<JournalEntry>()).isEmpty)
        #expect(try ctx.fetch(FetchDescriptor<JournalTag>()).isEmpty)
        #expect(cursor.lastPulledSeq == 0)
        #expect(cursor.lastSyncedAt == nil)
    }

    private func archiveJSON(collections: [String: [[String: Any]]]) throws -> Data {
        let payload: [String: Any] = [
            "format": "habito-export",
            "schemaVersion": 1,
            "exportedAt": SyncDateCodec.string(from: t0),
            "appVersion": "test",
            "collections": collections,
        ]
        return try JSONSerialization.data(withJSONObject: payload, options: [.sortedKeys])
    }
}
