import Foundation
import SwiftData
import Testing

@Suite("Inc 6 Medication & Journal Domain")
struct Inc6DomainTests {
    private static var utcCalendar: Calendar {
        DayKey.isoCalendar(timeZone: TimeZone(identifier: "UTC")!)
    }

    private static func makeDate(year: Int, month: Int, day: Int, hour: Int = 12, minute: Int = 0) -> Date {
        let dayKey = DayKey(year: year, month: month, day: day)
        return MedicationValidator.occurrenceDate(
            dayKey: dayKey,
            timeMinutes: hour * 60 + minute,
            calendar: utcCalendar
        )
    }

    private static let fixedNow = makeDate(year: 2026, month: 6, day: 15, hour: 12, minute: 0)

    private func makeContainer() throws -> ModelContainer {
        let schema = Schema(HabitoSchemaV1.models + Inc6Schema.models)
        let config = ModelConfiguration(schema: schema, isStoredInMemoryOnly: true)
        return try ModelContainer(for: schema, configurations: [config])
    }

    // MARK: - Deterministic IDs & Namespaces

    @Test("Deterministic IDs are stable and all 8 UUIDv5 namespaces are distinct")
    func deterministicIDsAndNamespaces() {
        let namespaces: Set<UUID> = [
            DeterministicID.habitCheckInNamespace,
            DeterministicID.stepCheckInNamespace,
            FoodGoal.namespace,
            BodyMetric.namespace,
            BodyGoal.namespace,
            CycleDay.namespace,
            MedicationDose.namespace,
            JournalEntry.namespace,
        ]
        #expect(namespaces.count == 8)

        let medID = UUID()
        let day1 = DayKey(year: 2026, month: 6, day: 10)
        let day2 = DayKey(year: 2026, month: 6, day: 11)

        let dose1 = MedicationDose.deterministicID(medicationID: medID, dayKey: day1, timeMinutes: 480)
        let dose1Again = MedicationDose.deterministicID(medicationID: medID, dayKey: day1, timeMinutes: 480)
        let dose2 = MedicationDose.deterministicID(medicationID: medID, dayKey: day1, timeMinutes: 1_200)
        let dose3 = MedicationDose.deterministicID(medicationID: medID, dayKey: day2, timeMinutes: 480)
        #expect(dose1 == dose1Again)
        #expect(dose1 != dose2)
        #expect(dose1 != dose3)

        let entry1 = JournalEntry.deterministicID(dayKey: day1)
        let entry1Again = JournalEntry.deterministicID(dayKey: day1)
        let entry2 = JournalEntry.deterministicID(dayKey: day2)
        #expect(entry1 == entry1Again)
        #expect(entry1 != entry2)
        #expect(entry1 != CycleDay.deterministicID(dayKey: day1))
        #expect(entry1 != BodyMetric.deterministicID(kind: .mood, dayKey: day1))
    }

    // MARK: - Medication CRUD & Dose Logging

    @Test("Medication CRUD, pause/resume, delete cascade, and due doses")
    func medicationCRUDAndCascade() throws {
        let container = try makeContainer()
        let context = ModelContext(container)
        var currentNow = Self.makeDate(year: 2026, month: 6, day: 15, hour: 12, minute: 0)
        let clock = MutableClock(currentNow)
        let service = MedicationService(
            context: context,
            clock: clock,
            deviceID: "dev-1",
            calendarProvider: { Self.utcCalendar }
        )

        let med = try service.createMedication(
            MedicationDraft(
                name: "Vitamin D",
                doseAmount: 2_000,
                doseUnit: .iu,
                schedule: .daily,
                timeMinutes: [1_200, 480, 480],
                notes: "With breakfast"
            )
        )
        #expect(med.timeMinutes == [480, 1_200])
        #expect(med.isActive)
        #expect(med.pausedAt == nil)

        let today = DayKey(year: 2026, month: 6, day: 15)
        let initialDue = try service.dueDoses(on: today)
        #expect(initialDue.count == 2)
        #expect(initialDue.allSatisfy { $0.status == .due })

        // Log morning dose as taken
        let dose = try service.logDose(
            medicationID: med.id,
            dayKey: today,
            timeMinutes: 480,
            state: .taken,
            note: "Taken after meal"
        )
        #expect(dose.id == MedicationDose.deterministicID(medicationID: med.id, dayKey: today, timeMinutes: 480))
        #expect(dose.state == .taken)

        // Update same dose to skipped with reason (idempotent deterministic ID)
        let updatedDose = try service.logDose(
            medicationID: med.id,
            dayKey: today,
            timeMinutes: 480,
            state: .skipped,
            reason: .sideEffect,
            note: "Mild nausea"
        )
        #expect(updatedDose.id == dose.id)
        #expect(updatedDose.state == .skipped)
        #expect(updatedDose.reason == .sideEffect)

        let afterLog = try service.dueDoses(on: today)
        #expect(afterLog[0].status == .skipped)
        #expect(afterLog[1].status == .due)

        // Update medication
        let renamed = try service.updateMedication(
            id: med.id,
            MedicationDraft(
                name: "Vitamin D3",
                doseAmount: 4_000,
                doseUnit: .iu,
                schedule: .daily,
                timeMinutes: [480],
                notes: nil
            )
        )
        #expect(renamed.name == "Vitamin D3")
        #expect(renamed.doseAmount == 4_000)

        // Pause & resume
        currentNow = Self.makeDate(year: 2026, month: 6, day: 15, hour: 13, minute: 0)
        clock.set(currentNow)
        let paused = try service.pauseMedication(id: med.id)
        #expect(!paused.isActive)
        #expect(paused.pausedAt == currentNow)
        #expect(try service.dueDoses(on: today).isEmpty)

        let resumed = try service.resumeMedication(id: med.id)
        #expect(resumed.isActive)
        #expect(resumed.pausedAt == nil)
        #expect(try service.dueDoses(on: today).count == 1)

        // Delete cascades soft-delete to dose logs
        try service.deleteMedication(id: med.id)
        #expect(try service.medication(id: med.id) == nil)
        let activeDoses = try context.fetch(
            FetchDescriptor<MedicationDose>(predicate: #Predicate { $0.deletedAt == nil })
        )
        #expect(activeDoses.isEmpty)
    }

    @Test("Future dose date or time is blocked and tombstones are resurrected")
    func futureDoseBlockedAndResurrection() throws {
        let container = try makeContainer()
        let context = ModelContext(container)
        let clock = MutableClock(Self.fixedNow) // 2026-06-15 12:00 UTC
        let service = MedicationService(
            context: context,
            clock: clock,
            deviceID: "dev-1",
            calendarProvider: { Self.utcCalendar }
        )

        let med = try service.createMedication(
            MedicationDraft(
                name: "Magnesium",
                doseAmount: 200,
                doseUnit: .mg,
                schedule: .daily,
                timeMinutes: [480, 1_200]
            )
        )
        let today = DayKey(year: 2026, month: 6, day: 15)
        let tomorrow = DayKey(year: 2026, month: 6, day: 16)

        #expect(throws: MedicationValidationError.futureDate) {
            try service.logDose(medicationID: med.id, dayKey: tomorrow, timeMinutes: 480, state: .taken)
        }
        #expect(throws: MedicationValidationError.futureDate) {
            try service.logDose(medicationID: med.id, dayKey: today, timeMinutes: 1_200, state: .taken)
        }

        let first = try service.logDose(medicationID: med.id, dayKey: today, timeMinutes: 480, state: .taken)
        try service.deleteDose(medicationID: med.id, dayKey: today, timeMinutes: 480)
        #expect(first.deletedAt != nil)

        let resurrected = try service.logDose(medicationID: med.id, dayKey: today, timeMinutes: 480, state: .taken)
        #expect(resurrected.id == first.id)
        #expect(resurrected.deletedAt == nil)
    }

    // MARK: - Adherence Engine

    @Test("Adherence engine computes 7-day and 30-day rates respecting createdAt, pausedAt, and now")
    func adherenceMath() throws {
        let createdAt = Self.makeDate(year: 2026, month: 6, day: 10, hour: 0, minute: 0)
        let now = Self.makeDate(year: 2026, month: 6, day: 15, hour: 12, minute: 0)
        // Days 10, 11, 12, 13, 14, 15 (at 12:00) -> 08:00 (480) due on all 6 days = 6 due
        // 20:00 (1200) due on days 10..14 only (future on day 15) = 5 due
        // Total if active entire time = 11 due.
        let med = MedicationSnapshot(
            id: UUID(),
            name: "Iron",
            doseAmount: 18,
            doseUnit: .mg,
            schedule: .daily,
            weekdays: [],
            timeMinutes: [480, 1_200],
            notes: nil,
            isActive: true,
            pausedAt: nil,
            createdAt: createdAt,
            updatedAt: createdAt,
            deletedAt: nil,
            isDirty: false,
            modifiedByDeviceID: "dev-1"
        )

        var doses: [MedicationDoseSnapshot] = []
        // 4 taken, 2 skipped, 5 missed
        for d in 10...13 {
            doses.append(
                MedicationDoseSnapshot(
                    id: UUID(),
                    medicationID: med.id,
                    dayKey: DayKey(year: 2026, month: 6, day: d),
                    timeMinutes: 480,
                    state: .taken,
                    reason: nil,
                    note: nil,
                    updatedAt: now,
                    deletedAt: nil,
                    isDirty: false,
                    modifiedByDeviceID: "dev-1"
                )
            )
        }
        for d in 10...11 {
            doses.append(
                MedicationDoseSnapshot(
                    id: UUID(),
                    medicationID: med.id,
                    dayKey: DayKey(year: 2026, month: 6, day: d),
                    timeMinutes: 1_200,
                    state: .skipped,
                    reason: .forgot,
                    note: nil,
                    updatedAt: now,
                    deletedAt: nil,
                    isDirty: false,
                    modifiedByDeviceID: "dev-1"
                )
            )
        }

        let summary7 = MedicationAdherenceEngine.adherence(
            for: med,
            doses: doses,
            days: 7,
            endingAt: now,
            calendar: Self.utcCalendar
        )
        #expect(summary7.due == 11)
        #expect(summary7.taken == 4)
        #expect(summary7.skipped == 2)
        #expect(abs((summary7.rate ?? 0) - (4.0 / 11.0)) < 1e-9)

        let summary30 = MedicationAdherenceEngine.adherence(
            for: med,
            doses: doses,
            days: 30,
            endingAt: now,
            calendar: Self.utcCalendar
        )
        #expect(summary30.due == 11)
        #expect(summary30.taken == 4)

        // With pausedAt on June 12 00:00 -> only days 10 and 11 count (4 due)
        let pausedMed = MedicationSnapshot(
            id: med.id,
            name: med.name,
            doseAmount: med.doseAmount,
            doseUnit: med.doseUnit,
            schedule: .daily,
            weekdays: [],
            timeMinutes: med.timeMinutes,
            notes: nil,
            isActive: false,
            pausedAt: Self.makeDate(year: 2026, month: 6, day: 12, hour: 0, minute: 0),
            createdAt: createdAt,
            updatedAt: now,
            deletedAt: nil,
            isDirty: false,
            modifiedByDeviceID: "dev-1"
        )
        let pausedSummary = MedicationAdherenceEngine.adherence(
            for: pausedMed,
            doses: doses,
            days: 7,
            endingAt: now,
            calendar: Self.utcCalendar
        )
        #expect(pausedSummary.due == 4)
        #expect(pausedSummary.taken == 2)
        #expect(pausedSummary.skipped == 2)
        #expect(pausedSummary.rate == 0.5)
    }

    @Test("Adherence includes explicitly logged doses before createdAt while excluding unlogged ones")
    func adherenceIncludesLoggedDosesBeforeCreatedAt() throws {
        let createdAt = Self.makeDate(year: 2026, month: 6, day: 15, hour: 12, minute: 7)
        let now = Self.makeDate(year: 2026, month: 6, day: 15, hour: 15, minute: 0)
        let today = DayKey(year: 2026, month: 6, day: 15)

        let med = MedicationSnapshot(
            id: UUID(),
            name: "Omega-3",
            doseAmount: 1_000,
            doseUnit: .mg,
            schedule: .daily,
            weekdays: [],
            timeMinutes: [5, 480, 600], // 00:05, 08:00, 10:00 — all before createdAt (12:07)
            notes: nil,
            isActive: true,
            pausedAt: nil,
            createdAt: createdAt,
            updatedAt: createdAt,
            deletedAt: nil,
            isDirty: false,
            modifiedByDeviceID: "dev-1"
        )

        // 00:05 taken, 08:00 skipped, 10:00 unlogged (must stay excluded)
        let doses: [MedicationDoseSnapshot] = [
            MedicationDoseSnapshot(
                id: UUID(),
                medicationID: med.id,
                dayKey: today,
                timeMinutes: 5,
                state: .taken,
                reason: nil,
                note: nil,
                updatedAt: now,
                deletedAt: nil,
                isDirty: false,
                modifiedByDeviceID: "dev-1"
            ),
            MedicationDoseSnapshot(
                id: UUID(),
                medicationID: med.id,
                dayKey: today,
                timeMinutes: 480,
                state: .skipped,
                reason: .forgot,
                note: nil,
                updatedAt: now,
                deletedAt: nil,
                isDirty: false,
                modifiedByDeviceID: "dev-1"
            ),
        ]

        let summary = MedicationAdherenceEngine.adherence(
            for: med,
            doses: doses,
            days: 7,
            endingAt: now,
            calendar: Self.utcCalendar
        )
        #expect(summary.due == 2)
        #expect(summary.taken == 1)
        #expect(summary.skipped == 1)
        #expect(summary.rate == 0.5)
    }

    // MARK: - Journal, Tags, Mood & Search

    @Test("Journal save, shared mood round-trip with BodyService, and delete-when-empty")
    func journalSaveMoodAndDeleteWhenEmpty() throws {
        let container = try makeContainer()
        let context = ModelContext(container)
        let clock = MutableClock(Self.fixedNow)
        let bodyService = BodyService(
            context: context,
            clock: clock,
            deviceID: "dev-1",
            calendarProvider: { Self.utcCalendar }
        )
        let journal = JournalService(
            context: context,
            bodyService: bodyService,
            clock: clock,
            deviceID: "dev-1",
            calendarProvider: { Self.utcCalendar }
        )
        let today = DayKey(year: 2026, month: 6, day: 15)
        let tomorrow = DayKey(year: 2026, month: 6, day: 16)

        // Future date blocked
        #expect(throws: JournalValidationError.futureDate) {
            try journal.saveEntry(dayKey: tomorrow, bodyMarkdown: "No", tagIDs: [])
        }

        // Empty with no mood does not create entry
        let empty = try journal.saveEntry(dayKey: today, bodyMarkdown: "   ", tagIDs: [])
        #expect(empty == nil)

        // Save with body & mood -> writes mood to BodyService
        let saved = try journal.saveEntry(
            dayKey: today,
            bodyMarkdown: "Great café visit today",
            tagIDs: [],
            mood: 4
        )
        #expect(saved != nil)
        #expect(try bodyService.metric(kind: .mood, on: today)?.value == 4)

        // Clearing body/tags while keeping mood keeps entry
        let moodOnly = try journal.saveEntry(
            dayKey: today,
            bodyMarkdown: "",
            tagIDs: [],
            mood: nil,
            clearMoodIfNil: false
        )
        #expect(moodOnly != nil)

        // Clearing body, tags, AND mood soft-deletes entry
        let deleted = try journal.saveEntry(
            dayKey: today,
            bodyMarkdown: "",
            tagIDs: [],
            mood: nil,
            clearMoodIfNil: true
        )
        #expect(deleted == nil)
        #expect(try journal.entry(on: today) == nil)
        #expect(try bodyService.metric(kind: .mood, on: today) == nil)
    }

    @Test("Journal appendText respects boundaries and 20,000-character limit")
    func journalAppendTextLimits() throws {
        let container = try makeContainer()
        let context = ModelContext(container)
        let clock = MutableClock(Self.fixedNow)
        let journal = JournalService(
            context: context,
            clock: clock,
            deviceID: "dev-1",
            calendarProvider: { Self.utcCalendar }
        )
        let today = DayKey(year: 2026, month: 6, day: 15)

        let first = try journal.appendText("First thought", on: today)
        #expect(first.bodyMarkdown == "First thought")

        let second = try journal.appendText("Second thought", on: today)
        #expect(second.bodyMarkdown == "First thought\n\nSecond thought")

        #expect(throws: JournalValidationError.emptyAppendText) {
            try journal.appendText("   ", on: today)
        }

        let maxBody = String(repeating: "a", count: JournalValidator.bodyMaxLength)
        let exact = try journal.saveEntry(dayKey: today, bodyMarkdown: maxBody, tagIDs: [])
        #expect(exact?.bodyMarkdown.count == JournalValidator.bodyMaxLength)

        #expect(throws: JournalValidationError.bodyTooLong) {
            try journal.appendText("x", on: today)
        }
    }

    @Test("Journal tags enforce case/diacritic uniqueness, delete cleans entries, and search matches")
    func journalTagsAndSearch() throws {
        let container = try makeContainer()
        let context = ModelContext(container)
        let clock = MutableClock(Self.fixedNow)
        let journal = JournalService(
            context: context,
            clock: clock,
            deviceID: "dev-1",
            calendarProvider: { Self.utcCalendar }
        )

        let cafe1 = try journal.createOrFetchTag(name: "  Café  ")
        let cafe2 = try journal.createOrFetchTag(name: "cafe")
        #expect(cafe1.id == cafe2.id)
        #expect(cafe1.name == "Café")

        let work = try journal.createOrFetchTag(name: "Work")

        let d1 = DayKey(year: 2026, month: 6, day: 10)
        let d2 = DayKey(year: 2026, month: 6, day: 14)
        try journal.saveEntry(dayKey: d1, bodyMarkdown: "Morning espresso at résumé review", tagIDs: [cafe1.id])
        try journal.saveEntry(dayKey: d2, bodyMarkdown: "Shipped the sprint milestone", tagIDs: [work.id])

        // Diacritic/case-insensitive body search
        let resumeMatches = try journal.searchEntries(query: "RESUME")
        #expect(resumeMatches.count == 1)
        #expect(resumeMatches[0].dayKey == d1)
        #expect(resumeMatches[0].matchedBody)

        // Tag name search
        let tagMatches = try journal.searchEntries(query: "CAFE")
        #expect(tagMatches.count == 1)
        #expect(tagMatches[0].dayKey == d1)
        #expect(tagMatches[0].matchedTagNames == ["Café"])

        // Filter by tagID
        let workMatches = try journal.searchEntries(query: "", tagID: work.id)
        #expect(workMatches.count == 1)
        #expect(workMatches[0].dayKey == d2)

        // Unmatched query -> empty
        #expect(try journal.searchEntries(query: "zzznomatch").isEmpty)

        // Calendar markers
        let markers = try journal.entryDayKeys(year: 2026, month: 6)
        #expect(markers == [d1, d2])

        // Delete tag removes from entries
        try journal.deleteTag(id: cafe1.id)
        #expect(try journal.allTags().map(\.id) == [work.id])
        #expect(try journal.entry(on: d1)?.tagIDs.isEmpty == true)
    }

    // MARK: - Validation Bounds & Container Reopen Persistence

    @Test("Validation rejects NaN/Inf/negative dose, control characters, and oversized notes")
    func validationBounds() {
        #expect(throws: MedicationValidationError.invalidDoseAmount) {
            try MedicationValidator.validate(
                MedicationDraft(name: "X", doseAmount: .nan, doseUnit: .mg, timeMinutes: [480])
            )
        }
        #expect(throws: MedicationValidationError.invalidDoseAmount) {
            try MedicationValidator.validate(
                MedicationDraft(name: "X", doseAmount: .infinity, doseUnit: .mg, timeMinutes: [480])
            )
        }
        #expect(throws: MedicationValidationError.invalidDoseAmount) {
            try MedicationValidator.validate(
                MedicationDraft(name: "X", doseAmount: -5, doseUnit: .mg, timeMinutes: [480])
            )
        }
        #expect(throws: MedicationValidationError.invalidCharacters) {
            try MedicationValidator.validate(
                MedicationDraft(name: "Bad\u{0007}Name", doseAmount: 1, doseUnit: .mg, timeMinutes: [480])
            )
        }
        #expect(throws: MedicationValidationError.invalidCharacters) {
            try MedicationValidator.validate(
                MedicationDraft(name: "Bad\u{202E}Bidi", doseAmount: 1, doseUnit: .mg, timeMinutes: [480])
            )
        }
        #expect(throws: MedicationValidationError.notesTooLong) {
            try MedicationValidator.validate(
                MedicationDraft(
                    name: "Med",
                    doseAmount: 1,
                    doseUnit: .mg,
                    timeMinutes: [480],
                    notes: String(repeating: "n", count: 501)
                )
            )
        }
        #expect(throws: MedicationValidationError.doseNoteTooLong) {
            try MedicationValidator.validateOptionalDoseNote(String(repeating: "d", count: 201))
        }
        #expect(throws: JournalValidationError.tagNameTooLong) {
            try JournalValidator.validateTagName(String(repeating: "t", count: 25))
        }
        #expect(throws: JournalValidationError.invalidCharacters) {
            try JournalValidator.validateBody("Hi\u{FEFF}there")
        }
    }

    @Test("On-disk ModelContainer persists medications, doses, journal entries, and tags across reopen")
    func containerReopenPersistence() throws {
        let dir = FileManager.default.temporaryDirectory
            .appendingPathComponent("habito-inc6-test-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: dir) }

        let storeURL = dir.appendingPathComponent("test.store")
        let schema = Schema(HabitoSchemaV1.models + Inc6Schema.models)
        let today = DayKey(year: 2026, month: 6, day: 15)
        let clock = MutableClock(Self.fixedNow)

        let medID: UUID
        do {
            let config = ModelConfiguration(schema: schema, url: storeURL)
            let container = try ModelContainer(for: schema, configurations: [config])
            let context = ModelContext(container)
            let meds = MedicationService(
                context: context,
                clock: clock,
                deviceID: "dev-1",
                calendarProvider: { Self.utcCalendar }
            )
            let journal = JournalService(
                context: context,
                clock: clock,
                deviceID: "dev-1",
                calendarProvider: { Self.utcCalendar }
            )

            let med = try meds.createMedication(
                MedicationDraft(name: "Omega-3", doseAmount: 1, doseUnit: .capsule, timeMinutes: [480])
            )
            medID = med.id
            try meds.logDose(medicationID: med.id, dayKey: today, timeMinutes: 480, state: .taken)

            let tag = try journal.createOrFetchTag(name: "Health")
            try journal.saveEntry(dayKey: today, bodyMarkdown: "Feeling steady", tagIDs: [tag.id], mood: 5)
        }

        // Reopen container from disk
        let reopenedConfig = ModelConfiguration(schema: schema, url: storeURL)
        let reopened = try ModelContainer(for: schema, configurations: [reopenedConfig])
        let context = ModelContext(reopened)
        let meds = MedicationService(
            context: context,
            clock: clock,
            deviceID: "dev-1",
            calendarProvider: { Self.utcCalendar }
        )
        let journal = JournalService(
            context: context,
            clock: clock,
            deviceID: "dev-1",
            calendarProvider: { Self.utcCalendar }
        )

        #expect(try meds.medication(id: medID)?.name == "Omega-3")
        #expect(try meds.dueDoses(on: today).first?.status == .taken)
        #expect(try journal.entry(on: today)?.bodyMarkdown == "Feeling steady")
        #expect(try journal.allTags().map(\.name) == ["Health"])
    }
    // MARK: - QA Edge Cases (T-45)

    @Test("Medication validation rejects invalid dose amounts, times, weekdays, and dose notes")
    func medicationValidationEdgeCases() throws {
        // doseAmount: 0 / negative / NaN / Inf rejected
        #expect(throws: MedicationValidationError.invalidDoseAmount) {
            try MedicationValidator.validate(
                MedicationDraft(name: "Med", doseAmount: 0, doseUnit: .mg, timeMinutes: [480])
            )
        }
        #expect(throws: MedicationValidationError.invalidDoseAmount) {
            try MedicationValidator.validate(
                MedicationDraft(name: "Med", doseAmount: -1, doseUnit: .mg, timeMinutes: [480])
            )
        }
        #expect(throws: MedicationValidationError.invalidDoseAmount) {
            try MedicationValidator.validate(
                MedicationDraft(name: "Med", doseAmount: .nan, doseUnit: .mg, timeMinutes: [480])
            )
        }
        #expect(throws: MedicationValidationError.invalidDoseAmount) {
            try MedicationValidator.validate(
                MedicationDraft(name: "Med", doseAmount: .infinity, doseUnit: .mg, timeMinutes: [480])
            )
        }
        #expect(throws: MedicationValidationError.invalidDoseAmount) {
            try MedicationValidator.validate(
                MedicationDraft(name: "Med", doseAmount: -.infinity, doseUnit: .mg, timeMinutes: [480])
            )
        }

        // timeMinutes: 0 and 1439 accepted, -1 and 1440 rejected; duplicates normalized
        let atMidnight = try MedicationValidator.validate(
            MedicationDraft(name: "Med", doseAmount: 1, doseUnit: .mg, timeMinutes: [0])
        )
        #expect(atMidnight.timeMinutes == [0])

        let atEndOfDay = try MedicationValidator.validate(
            MedicationDraft(name: "Med", doseAmount: 1, doseUnit: .mg, timeMinutes: [1439])
        )
        #expect(atEndOfDay.timeMinutes == [1439])

        let deduped = try MedicationValidator.validate(
            MedicationDraft(name: "Med", doseAmount: 1, doseUnit: .mg, timeMinutes: [480, 480, 0, 1439])
        )
        #expect(deduped.timeMinutes == [0, 480, 1439])

        #expect(throws: MedicationValidationError.invalidTimes) {
            try MedicationValidator.validate(
                MedicationDraft(name: "Med", doseAmount: 1, doseUnit: .mg, timeMinutes: [-1])
            )
        }
        #expect(throws: MedicationValidationError.invalidTimes) {
            try MedicationValidator.validate(
                MedicationDraft(name: "Med", doseAmount: 1, doseUnit: .mg, timeMinutes: [1440])
            )
        }
        #expect(throws: MedicationValidationError.invalidTimes) {
            try MedicationValidator.validate(
                MedicationDraft(name: "Med", doseAmount: 1, doseUnit: .mg, timeMinutes: [])
            )
        }

        // weekdays schedule: empty weekdays rejected; out-of-range rejected
        #expect(throws: MedicationValidationError.invalidWeekdays) {
            try MedicationValidator.validate(
                MedicationDraft(
                    name: "Med",
                    doseAmount: 1,
                    doseUnit: .mg,
                    schedule: .weekdays,
                    weekdays: [],
                    timeMinutes: [480]
                )
            )
        }
        #expect(throws: MedicationValidationError.invalidWeekdays) {
            try MedicationValidator.validate(
                MedicationDraft(
                    name: "Med",
                    doseAmount: 1,
                    doseUnit: .mg,
                    schedule: .weekdays,
                    weekdays: [0],
                    timeMinutes: [480]
                )
            )
        }
        #expect(throws: MedicationValidationError.invalidWeekdays) {
            try MedicationValidator.validate(
                MedicationDraft(
                    name: "Med",
                    doseAmount: 1,
                    doseUnit: .mg,
                    schedule: .weekdays,
                    weekdays: [8],
                    timeMinutes: [480]
                )
            )
        }
        let validWeekdays = try MedicationValidator.validate(
            MedicationDraft(
                name: "Med",
                doseAmount: 1,
                doseUnit: .mg,
                schedule: .weekdays,
                weekdays: [2, 2, 6],
                timeMinutes: [480]
            )
        )
        #expect(validWeekdays.weekdays == [2, 6])

        // dose note: > 200 chars rejected, control chars rejected, 200 chars accepted
        let note200 = String(repeating: "n", count: 200)
        #expect(try MedicationValidator.validateOptionalDoseNote(note200) == note200)
        #expect(throws: MedicationValidationError.doseNoteTooLong) {
            try MedicationValidator.validateOptionalDoseNote(String(repeating: "n", count: 201))
        }
        #expect(throws: MedicationValidationError.invalidCharacters) {
            try MedicationValidator.validateOptionalDoseNote("ok\u{0000}bad")
        }
        #expect(throws: MedicationValidationError.invalidCharacters) {
            try MedicationValidator.validateOptionalDoseNote("ok\u{0007}bad")
        }
    }

    @Test("Adherence handles DST boundaries, zero-due, and paused-mid-day exclusions")
    func adherenceDstAndEdgeCases() throws {
        let nyTZ = TimeZone(identifier: "America/New_York")!
        var nyCal = Calendar(identifier: .gregorian)
        nyCal.timeZone = nyTZ

        func nyDate(_ year: Int, _ month: Int, _ day: Int, _ hour: Int, _ minute: Int) -> Date {
            var comps = DateComponents()
            comps.year = year
            comps.month = month
            comps.day = day
            comps.hour = hour
            comps.minute = minute
            comps.second = 0
            comps.timeZone = nyTZ
            return nyCal.date(from: comps)!
        }

        // DST spring-forward (2026-03-08 in US): day exists, 02:30 is invalid but 08:00 is fine.
        let springCreated = nyDate(2026, 3, 7, 0, 0)
        let springNow = nyDate(2026, 3, 9, 12, 0)
        let springMed = MedicationSnapshot(
            id: UUID(),
            name: "Spring",
            doseAmount: 1,
            doseUnit: .mg,
            schedule: .daily,
            weekdays: [],
            timeMinutes: [480], // 08:00
            notes: nil,
            isActive: true,
            pausedAt: nil,
            createdAt: springCreated,
            updatedAt: springCreated,
            deletedAt: nil,
            isDirty: false,
            modifiedByDeviceID: "dev-1"
        )
        let springSummary = MedicationAdherenceEngine.adherence(
            for: springMed,
            doses: [],
            days: 3, // Mar 7,8,9
            endingAt: springNow,
            calendar: nyCal
        )
        #expect(springSummary.due == 3)
        #expect(springSummary.taken == 0)
        #expect(springSummary.skipped == 0)
        #expect(springSummary.rate == 0.0)

        // DST fall-back (2026-11-01 in US): 08:00 occurs once; day should be counted once.
        let fallCreated = nyDate(2026, 10, 31, 0, 0)
        let fallNow = nyDate(2026, 11, 2, 12, 0)
        let fallMed = MedicationSnapshot(
            id: UUID(),
            name: "Fall",
            doseAmount: 1,
            doseUnit: .mg,
            schedule: .daily,
            weekdays: [],
            timeMinutes: [480],
            notes: nil,
            isActive: true,
            pausedAt: nil,
            createdAt: fallCreated,
            updatedAt: fallCreated,
            deletedAt: nil,
            isDirty: false,
            modifiedByDeviceID: "dev-1"
        )
        let fallSummary = MedicationAdherenceEngine.adherence(
            for: fallMed,
            doses: [],
            days: 3, // Oct 31, Nov 1, Nov 2
            endingAt: fallNow,
            calendar: nyCal
        )
        #expect(fallSummary.due == 3)
        #expect(fallSummary.taken == 0)
        #expect(fallSummary.rate == 0.0)

        // Zero due doses returns nil rate / 0 counts cleanly (no NaN / divide-by-zero)
        let futureCreated = nyDate(2026, 6, 20, 0, 0)
        let zeroNow = nyDate(2026, 6, 15, 12, 0) // now before createdAt
        let zeroMed = MedicationSnapshot(
            id: UUID(),
            name: "Zero",
            doseAmount: 1,
            doseUnit: .mg,
            schedule: .daily,
            weekdays: [],
            timeMinutes: [480],
            notes: nil,
            isActive: true,
            pausedAt: nil,
            createdAt: futureCreated,
            updatedAt: futureCreated,
            deletedAt: nil,
            isDirty: false,
            modifiedByDeviceID: "dev-1"
        )
        let zeroSummary = MedicationAdherenceEngine.adherence(
            for: zeroMed,
            doses: [],
            days: 7,
            endingAt: zeroNow,
            calendar: nyCal
        )
        #expect(zeroSummary.due == 0)
        #expect(zeroSummary.taken == 0)
        #expect(zeroSummary.skipped == 0)
        #expect(zeroSummary.rate == nil)

        let overallZero = MedicationAdherenceEngine.overallAdherence(
            medications: [zeroMed],
            doses: [],
            days: 7,
            endingAt: zeroNow,
            calendar: nyCal
        )
        #expect(overallZero.due == 0)
        #expect(overallZero.rate == nil)

        // Paused mid-day excludes later doses only (dose before pause counts, after pause excluded)
        let pauseCreated = nyDate(2026, 6, 15, 0, 0)
        let pauseAt = nyDate(2026, 6, 15, 13, 0) // paused at 13:00
        let pauseNow = nyDate(2026, 6, 15, 20, 0)
        let pausedMed = MedicationSnapshot(
            id: UUID(),
            name: "PausedMidDay",
            doseAmount: 1,
            doseUnit: .mg,
            schedule: .daily,
            weekdays: [],
            timeMinutes: [480, 1_200], // 08:00 and 20:00
            notes: nil,
            isActive: false,
            pausedAt: pauseAt,
            createdAt: pauseCreated,
            updatedAt: pauseNow,
            deletedAt: nil,
            isDirty: false,
            modifiedByDeviceID: "dev-1"
        )
        let morningTaken = MedicationDoseSnapshot(
            id: UUID(),
            medicationID: pausedMed.id,
            dayKey: DayKey(year: 2026, month: 6, day: 15),
            timeMinutes: 480,
            state: .taken,
            reason: nil,
            note: nil,
            updatedAt: pauseNow,
            deletedAt: nil,
            isDirty: false,
            modifiedByDeviceID: "dev-1"
        )
        let pausedSummary = MedicationAdherenceEngine.adherence(
            for: pausedMed,
            doses: [morningTaken],
            days: 1,
            endingAt: pauseNow,
            calendar: nyCal
        )
        #expect(pausedSummary.due == 1) // only 08:00 due; 20:00 excluded (>= pausedAt)
        #expect(pausedSummary.taken == 1)
        #expect(pausedSummary.skipped == 0)
        #expect(pausedSummary.rate == 1.0)
    }

    @Test("Journal body/tag boundaries and delete-empty mood semantics")
    func journalBoundaryAndMoodEdgeCases() throws {
        // Body exact 20,000 accepted, 20,001 rejected
        let exact = String(repeating: "b", count: JournalValidator.bodyMaxLength)
        #expect(try JournalValidator.validateBody(exact).count == 20_000)
        #expect(throws: JournalValidationError.bodyTooLong) {
            try JournalValidator.validateBody(String(repeating: "b", count: JournalValidator.bodyMaxLength + 1))
        }

        // appendText hitting exact 20,000 boundary (combined)
        let container = try makeContainer()
        let context = ModelContext(container)
        let clock = MutableClock(Self.fixedNow)
        let journal = JournalService(
            context: context,
            clock: clock,
            deviceID: "dev-1",
            calendarProvider: { Self.utcCalendar }
        )
        let today = DayKey(year: 2026, month: 6, day: 15)

        // Build up to exactly 20,000 via save + append boundary check
        let prefix = String(repeating: "a", count: 19_998)
        try journal.saveEntry(dayKey: today, bodyMarkdown: prefix, tagIDs: [])
        // Append "x" -> combined becomes prefix + "\n\n" + "x" = 19998 + 2 + 1 = 20001, should fail
        #expect(throws: JournalValidationError.bodyTooLong) {
            try journal.appendText("x", on: today)
        }
        // Ensure original preserved
        #expect(try journal.entry(on: today)?.bodyMarkdown.count == 19_998)

        // Exact boundary: fill to 20,000 total by saving exact-length body
        let exactBody = String(repeating: "c", count: 20_000)
        let savedExact = try journal.saveEntry(dayKey: today, bodyMarkdown: exactBody, tagIDs: [])
        #expect(savedExact?.bodyMarkdown.count == 20_000)
        // Any append now must fail (would exceed)
        #expect(throws: JournalValidationError.bodyTooLong) {
            try journal.appendText("z", on: today)
        }

        // Tag name: 1 and 24 chars accepted, 25 rejected, diacritic-folding uniqueness
        let oneChar = try JournalValidator.validateTagName("a")
        #expect(oneChar.name == "a")
        #expect(oneChar.normalized == "a")

        let twentyFour = String(repeating: "t", count: 24)
        let tag24 = try JournalValidator.validateTagName(twentyFour)
        #expect(tag24.name.count == 24)

        #expect(throws: JournalValidationError.tagNameTooLong) {
            try JournalValidator.validateTagName(String(repeating: "t", count: 25))
        }

        // Diacritic-folding uniqueness via service (Café == cafe)
        let container2 = try makeContainer()
        let context2 = ModelContext(container2)
        let clock2 = MutableClock(Self.fixedNow)
        let journal2 = JournalService(
            context: context2,
            clock: clock2,
            deviceID: "dev-1",
            calendarProvider: { Self.utcCalendar }
        )
        let cafe = try journal2.createOrFetchTag(name: "Café")
        let cafeAscii = try journal2.createOrFetchTag(name: "cafe")
        let cafeUpper = try journal2.createOrFetchTag(name: "CAFE")
        #expect(cafe.id == cafeAscii.id)
        #expect(cafe.id == cafeUpper.id)
        #expect(try journal2.allTags().count == 1)

        // delete-empty when body/tags/mood all cleared vs kept when ONLY mood exists
        let container3 = try makeContainer()
        let context3 = ModelContext(container3)
        let clock3 = MutableClock(Self.fixedNow)
        let body3 = BodyService(
            context: context3,
            clock: clock3,
            deviceID: "dev-1",
            calendarProvider: { Self.utcCalendar }
        )
        let journal3 = JournalService(
            context: context3,
            bodyService: body3,
            clock: clock3,
            deviceID: "dev-1",
            calendarProvider: { Self.utcCalendar }
        )
        let day = DayKey(year: 2026, month: 6, day: 15)

        // Save with mood only (empty body, no tags) -> entry should exist (kept because mood exists)
        let moodOnly = try journal3.saveEntry(dayKey: day, bodyMarkdown: "", tagIDs: [], mood: 3)
        #expect(moodOnly != nil)
        #expect(try journal3.entry(on: day) != nil)
        #expect(try body3.metric(kind: .mood, on: day)?.value == 3)

        // Clear mood too -> entry soft-deleted
        let cleared = try journal3.saveEntry(
            dayKey: day,
            bodyMarkdown: "",
            tagIDs: [],
            mood: nil,
            clearMoodIfNil: true
        )
        #expect(cleared == nil)
        #expect(try journal3.entry(on: day) == nil)
        #expect(try body3.metric(kind: .mood, on: day) == nil)

        // Also verify: body+tags cleared but mood still exists keeps entry
        let day2 = DayKey(year: 2026, month: 6, day: 14)
        try journal3.saveEntry(dayKey: day2, bodyMarkdown: "hello", tagIDs: [], mood: 5)
        let kept = try journal3.saveEntry(
            dayKey: day2,
            bodyMarkdown: "",
            tagIDs: [],
            mood: nil,
            clearMoodIfNil: false
        )
        #expect(kept != nil)
        #expect(try body3.metric(kind: .mood, on: day2)?.value == 5)
    }

    @Test("Journal search snippet bounds with long body and Unicode")
    func journalSearchSnippetBoundsUnicode() throws {
        let container = try makeContainer()
        let context = ModelContext(container)
        let clock = MutableClock(Self.fixedNow)
        let journal = JournalService(
            context: context,
            clock: clock,
            deviceID: "dev-1",
            calendarProvider: { Self.utcCalendar }
        )

        // Long ASCII body: match near middle should produce bounded snippet with ellipses
        let longPrefix = String(repeating: "a", count: 200)
        let longSuffix = String(repeating: "b", count: 200)
        let longBody = longPrefix + " NEEDLE " + longSuffix
        let dayLong = DayKey(year: 2026, month: 6, day: 10)
        try journal.saveEntry(dayKey: dayLong, bodyMarkdown: longBody, tagIDs: [])

        let longMatches = try journal.searchEntries(query: "needle")
        #expect(longMatches.count == 1)
        let snippet = longMatches[0].snippet
        #expect(longMatches[0].matchedBody)
        #expect(snippet.contains("NEEDLE"))
        // Snippet should be bounded (prefix "…" + up to 120 chars + suffix "…")
        #expect(snippet.count <= 122) // 120 + 2 ellipsis chars max
        #expect(snippet.hasPrefix("…"))
        #expect(snippet.hasSuffix("…"))

        // Unicode body with diacritics: search should fold diacritics and return bounded snippet
        let unicodeBody = String(repeating: "🌞", count: 30) + " café résumé naïve " + String(repeating: "文字", count: 60)
        let dayUnicode = DayKey(year: 2026, month: 6, day: 11)
        try journal.saveEntry(dayKey: dayUnicode, bodyMarkdown: unicodeBody, tagIDs: [])

        let unicodeMatches = try journal.searchEntries(query: "RESUME")
        #expect(unicodeMatches.count == 1)
        let uSnippet = unicodeMatches[0].snippet
        #expect(unicodeMatches[0].matchedBody)
        // Folded match means snippet should include the original "résumé"
        #expect(uSnippet.localizedCaseInsensitiveContains("resume") || uSnippet.contains("résumé"))
        #expect(uSnippet.count <= 140) // bounded; allow some slack for unicode grapheme counting

        // No-query match (filter by tag) returns prefix snippet bounded for long body
        let tag = try journal.createOrFetchTag(name: "Long")
        let dayTagged = DayKey(year: 2026, month: 6, day: 12)
        let veryLong = String(repeating: "x", count: 200)
        try journal.saveEntry(dayKey: dayTagged, bodyMarkdown: veryLong, tagIDs: [tag.id])
        let tagFiltered = try journal.searchEntries(query: "", tagID: tag.id)
        #expect(tagFiltered.count == 1)
        #expect(tagFiltered[0].snippet.count == 121) // 120 chars + "…"
        #expect(tagFiltered[0].snippet.hasSuffix("…"))

        // Empty query on short body returns full body
        let shortDay = DayKey(year: 2026, month: 6, day: 13)
        try journal.saveEntry(dayKey: shortDay, bodyMarkdown: "short", tagIDs: [tag.id])
        let shortMatches = try journal.searchEntries(query: "", tagID: tag.id).filter { $0.dayKey == shortDay }
        #expect(shortMatches.count == 1)
        #expect(shortMatches[0].snippet == "short")
    }

    // MARK: - Paused Periods & Adherence

    @Test("Paused period across resume excludes paused days from due doses while active days count")
    func pauseResumeAdherenceExcludesPausedPeriod() throws {
        let container = try makeContainer()
        let context = ModelContext(container)
        let clock = MutableClock(Self.makeDate(year: 2026, month: 6, day: 10, hour: 0, minute: 0))
        let service = MedicationService(
            context: context,
            clock: clock,
            deviceID: "dev-1",
            calendarProvider: { Self.utcCalendar }
        )

        let med = try service.createMedication(
            MedicationDraft(name: "Metformin", doseAmount: 500, doseUnit: .mg, schedule: .daily, timeMinutes: [480])
        )

        let pauseTime = Self.makeDate(year: 2026, month: 6, day: 12, hour: 13, minute: 0)
        clock.set(pauseTime)
        try service.pauseMedication(id: med.id)

        let resumeTime = Self.makeDate(year: 2026, month: 6, day: 15, hour: 13, minute: 0)
        clock.set(resumeTime)
        let resumed = try service.resumeMedication(id: med.id)
        #expect(resumed.pausedPeriods == [PausedPeriod(start: pauseTime, end: resumeTime)])

        // 08:00 doses on June 11, 12 (before pause), 16, 17 (after resume) are due; June 13, 14, 15 fall in the pause.
        clock.set(Self.makeDate(year: 2026, month: 6, day: 17, hour: 12, minute: 0))
        try service.logDose(
            medicationID: med.id,
            dayKey: DayKey(year: 2026, month: 6, day: 11),
            timeMinutes: 480,
            state: .taken
        )
        try service.logDose(
            medicationID: med.id,
            dayKey: DayKey(year: 2026, month: 6, day: 16),
            timeMinutes: 480,
            state: .taken
        )

        let summary = try service.adherence(days: 7, medicationID: med.id)
        #expect(summary.due == 4)
        #expect(summary.taken == 2)
        #expect(summary.skipped == 0)
        #expect(summary.rate == 0.5)
    }

    @Test("Calendar markers include mood-only journal entries")
    func entryDayKeysIncludesMoodOnlyEntry() throws {
        let container = try makeContainer()
        let context = ModelContext(container)
        let clock = MutableClock(Self.fixedNow)
        let journal = JournalService(
            context: context,
            clock: clock,
            deviceID: "dev-1",
            calendarProvider: { Self.utcCalendar }
        )

        let bodyDay = DayKey(year: 2026, month: 6, day: 12)
        let moodDay = DayKey(year: 2026, month: 6, day: 13)
        try journal.saveEntry(dayKey: bodyDay, bodyMarkdown: "Had a walk", tagIDs: [])
        let savedMood = try journal.saveEntry(dayKey: moodDay, bodyMarkdown: "", tagIDs: [], mood: 4)
        #expect(savedMood != nil)

        let markers = try journal.entryDayKeys(year: 2026, month: 6)
        #expect(markers == [bodyDay, moodDay])
    }

    @Test("Deleting a tag prunes empty entries and keeps entries with body or mood")
    func deleteTagPrunesEmptyEntriesAndKeepsNonEmpty() throws {
        let container = try makeContainer()
        let context = ModelContext(container)
        let clock = MutableClock(Self.fixedNow)
        let journal = JournalService(
            context: context,
            clock: clock,
            deviceID: "dev-1",
            calendarProvider: { Self.utcCalendar }
        )

        let tag = try journal.createOrFetchTag(name: "Temp")
        let emptyDay = DayKey(year: 2026, month: 6, day: 12)
        let bodyDay = DayKey(year: 2026, month: 6, day: 13)
        let moodDay = DayKey(year: 2026, month: 6, day: 14)
        try journal.saveEntry(dayKey: emptyDay, bodyMarkdown: "   ", tagIDs: [tag.id])
        try journal.saveEntry(dayKey: bodyDay, bodyMarkdown: "Keeps entry", tagIDs: [tag.id])
        try journal.saveEntry(dayKey: moodDay, bodyMarkdown: "", tagIDs: [tag.id], mood: 5)
        #expect(try journal.entry(on: emptyDay)?.tagIDs == [tag.id])

        try journal.deleteTag(id: tag.id)

        #expect(try journal.entry(on: emptyDay) == nil)
        #expect(try journal.entry(on: bodyDay)?.tagIDs.isEmpty == true)
        #expect(try journal.entry(on: bodyDay)?.bodyMarkdown == "Keeps entry")
        #expect(try journal.entry(on: moodDay)?.tagIDs.isEmpty == true)
        #expect(try journal.searchEntries(query: "").map(\.dayKey) == [moodDay, bodyDay])
        #expect(try journal.entryDayKeys(year: 2026, month: 6) == [bodyDay, moodDay])
    }

    @Test("JournalValidator boolean helpers accept valid and reject invalid inputs")
    func journalValidatorBooleanHelpers() {
        #expect(JournalValidator.isValidBody(""))
        #expect(JournalValidator.isValidBody("   "))
        #expect(JournalValidator.isValidBody("Morning notes"))
        #expect(JournalValidator.isValidBody(String(repeating: "a", count: JournalValidator.bodyMaxLength)))
        #expect(!JournalValidator.isValidBody(String(repeating: "a", count: JournalValidator.bodyMaxLength + 1)))
        #expect(!JournalValidator.isValidBody("Bad\u{FEFF}body"))
        #expect(!JournalValidator.isValidBody("Bad\u{0007}body"))

        #expect(JournalValidator.isValidTagName("Work"))
        #expect(JournalValidator.isValidTagName("Café"))
        #expect(JournalValidator.isValidTagName(String(repeating: "t", count: JournalValidator.tagNameMaxLength)))
        #expect(!JournalValidator.isValidTagName(""))
        #expect(!JournalValidator.isValidTagName("   "))
        #expect(!JournalValidator.isValidTagName(String(repeating: "t", count: JournalValidator.tagNameMaxLength + 1)))
        #expect(!JournalValidator.isValidTagName("Bad\u{0007}tag"))
    }

    // MARK: - Export/Import & On-Disk Round Trips

    @Test("Adherence respects multiple pause/resume cycles, exact occurrence boundaries, and doses logged while paused")
    func adherenceMultiplePauseCyclesAndBoundaries() throws {
        let container = try makeContainer()
        let context = ModelContext(container)
        let clock = MutableClock(Self.makeDate(year: 2026, month: 6, day: 10, hour: 0, minute: 0))
        let service = MedicationService(
            context: context,
            clock: clock,
            deviceID: "dev-1",
            calendarProvider: { Self.utcCalendar }
        )

        let med = try service.createMedication(
            MedicationDraft(name: "Levothyroxine", doseAmount: 50, doseUnit: .mcg, schedule: .daily, timeMinutes: [480])
        )

        // Cycle 1: paused exactly at the 08:00 occurrence on June 12, resumed exactly at 08:00 on June 14.
        clock.set(Self.makeDate(year: 2026, month: 6, day: 12, hour: 8, minute: 0))
        _ = try service.pauseMedication(id: med.id)
        clock.set(Self.makeDate(year: 2026, month: 6, day: 14, hour: 8, minute: 0))
        _ = try service.resumeMedication(id: med.id)

        // Cycle 2: paused one minute before 08:00 on June 15, resumed one minute after 08:00 on June 17.
        clock.set(Self.makeDate(year: 2026, month: 6, day: 15, hour: 7, minute: 59))
        _ = try service.pauseMedication(id: med.id)
        clock.set(Self.makeDate(year: 2026, month: 6, day: 17, hour: 8, minute: 1))
        let resumed = try service.resumeMedication(id: med.id)

        let cycle1 = PausedPeriod(
            start: Self.makeDate(year: 2026, month: 6, day: 12, hour: 8, minute: 0),
            end: Self.makeDate(year: 2026, month: 6, day: 14, hour: 8, minute: 0)
        )
        let cycle2 = PausedPeriod(
            start: Self.makeDate(year: 2026, month: 6, day: 15, hour: 7, minute: 59),
            end: Self.makeDate(year: 2026, month: 6, day: 17, hour: 8, minute: 1)
        )
        #expect(resumed.pausedPeriods == [cycle1, cycle2])
        #expect(resumed.snapshot.pausedPeriods == [cycle1, cycle2])

        clock.set(Self.makeDate(year: 2026, month: 6, day: 20, hour: 12, minute: 0))

        // Active days in Jun 10..20: 10, 11, 14 (resume boundary), 18, 19, 20 = 6 due.
        // 12, 13, 15, 16, 17 fall in paused periods; logged doses inside them are excluded.
        for (day, state) in [
            (10, MedicationDoseState.taken),
            (11, .skipped),
            (14, .taken),
            (18, .taken),
            (13, .skipped),
            (15, .taken),
        ] {
            try service.logDose(
                medicationID: med.id,
                dayKey: DayKey(year: 2026, month: 6, day: day),
                timeMinutes: 480,
                state: state,
                reason: state == .skipped ? .forgot : nil
            )
        }

        // 7-day window (Jun 14..20): 14, 18, 19, 20 due; 14 and 18 taken.
        let weekly = try service.adherence(days: 7, medicationID: med.id)
        #expect(weekly.due == 4)
        #expect(weekly.taken == 2)
        #expect(weekly.skipped == 0)
        #expect(weekly.rate == 0.5)

        // 30-day window includes Jun 10, 11 as well.
        let monthly = try service.adherence(days: 30, medicationID: med.id)
        #expect(monthly.due == 6)
        #expect(monthly.taken == 3)
        #expect(monthly.skipped == 1)
        #expect(monthly.rate == 0.5)
    }

    @Test("Pause and resume are idempotent and update preserves pause state")
    func pauseResumeIdempotency() throws {
        let container = try makeContainer()
        let context = ModelContext(container)
        let clock = MutableClock(Self.makeDate(year: 2026, month: 6, day: 10, hour: 0, minute: 0))
        let service = MedicationService(
            context: context,
            clock: clock,
            deviceID: "dev-1",
            calendarProvider: { Self.utcCalendar }
        )
        let med = try service.createMedication(
            MedicationDraft(name: "Med", doseAmount: 10, doseUnit: .mg, schedule: .daily, timeMinutes: [480])
        )

        // Resume while active records nothing.
        let activeResume = try service.resumeMedication(id: med.id)
        #expect(activeResume.isActive)
        #expect(activeResume.pausedAt == nil)
        #expect(activeResume.pausedPeriods.isEmpty)

        // Pausing twice keeps the first pausedAt.
        let firstPause = Self.makeDate(year: 2026, month: 6, day: 11, hour: 9, minute: 0)
        clock.set(firstPause)
        _ = try service.pauseMedication(id: med.id)
        clock.set(Self.makeDate(year: 2026, month: 6, day: 11, hour: 10, minute: 0))
        let pausedAgain = try service.pauseMedication(id: med.id)
        #expect(pausedAgain.pausedAt == firstPause)
        #expect(pausedAgain.pausedPeriods.isEmpty)
        #expect(!pausedAgain.isActive)

        // Update while paused keeps the pause state.
        let renamed = try service.updateMedication(
            id: med.id,
            MedicationDraft(name: "Renamed", doseAmount: 20, doseUnit: .mg, schedule: .daily, timeMinutes: [600])
        )
        #expect(renamed.pausedAt == firstPause)
        #expect(!renamed.isActive)
        #expect(renamed.pausedPeriods.isEmpty)

        let resumeTime = Self.makeDate(year: 2026, month: 6, day: 12, hour: 9, minute: 0)
        clock.set(resumeTime)
        let resumed = try service.resumeMedication(id: med.id)
        #expect(resumed.isActive)
        #expect(resumed.pausedAt == nil)
        #expect(resumed.pausedPeriods == [PausedPeriod(start: firstPause, end: resumeTime)])

        // Second resume while active adds nothing.
        clock.set(Self.makeDate(year: 2026, month: 6, day: 12, hour: 10, minute: 0))
        let secondResume = try service.resumeMedication(id: med.id)
        #expect(secondResume.pausedPeriods == [PausedPeriod(start: firstPause, end: resumeTime)])
    }

    @Test("Paused periods persist across on-disk reopen and keep adherence excluding paused days")
    func pausedPeriodsPersistAcrossReopen() throws {
        let dir = FileManager.default.temporaryDirectory
            .appendingPathComponent("habito-inc6-qa-paused-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: dir) }

        let storeURL = dir.appendingPathComponent("test.store")
        let schema = Schema(HabitoSchemaV1.models + Inc6Schema.models)
        let clock = MutableClock(Self.makeDate(year: 2026, month: 6, day: 10, hour: 0, minute: 0))
        let pauseTime = Self.makeDate(year: 2026, month: 6, day: 12, hour: 8, minute: 0)
        let resumeTime = Self.makeDate(year: 2026, month: 6, day: 15, hour: 8, minute: 0)
        let medID: UUID

        do {
            let config = ModelConfiguration(schema: schema, url: storeURL)
            let container = try ModelContainer(for: schema, configurations: [config])
            let context = ModelContext(container)
            let service = MedicationService(
                context: context,
                clock: clock,
                deviceID: "dev-1",
                calendarProvider: { Self.utcCalendar }
            )
            let med = try service.createMedication(
                MedicationDraft(name: "Metformin", doseAmount: 500, doseUnit: .mg, schedule: .daily, timeMinutes: [480])
            )
            medID = med.id
            clock.set(pauseTime)
            _ = try service.pauseMedication(id: med.id)
            clock.set(resumeTime)
            _ = try service.resumeMedication(id: med.id)
            clock.set(Self.makeDate(year: 2026, month: 6, day: 17, hour: 12, minute: 0))
            for day in [10, 11, 16, 17] {
                try service.logDose(
                    medicationID: med.id,
                    dayKey: DayKey(year: 2026, month: 6, day: day),
                    timeMinutes: 480,
                    state: .taken
                )
            }
        }

        let reopenedConfig = ModelConfiguration(schema: schema, url: storeURL)
        let reopened = try ModelContainer(for: schema, configurations: [reopenedConfig])
        let context = ModelContext(reopened)
        let service = MedicationService(
            context: context,
            clock: clock,
            deviceID: "dev-1",
            calendarProvider: { Self.utcCalendar }
        )

        let med = try #require(try service.medication(id: medID))
        let period = PausedPeriod(start: pauseTime, end: resumeTime)
        #expect(med.pausedPeriods == [period])
        #expect(med.snapshot.pausedPeriods == [period])

        try service.logDose(
            medicationID: medID,
            dayKey: DayKey(year: 2026, month: 6, day: 15),
            timeMinutes: 480,
            state: .skipped,
            reason: .forgot
        )

        // Jun 10, 11 active; 12, 13, 14 paused (the 08:00 dose on 12 sits at the pause
        // moment and is excluded, matching adherenceMultiplePauseCyclesAndBoundaries);
        // 15 (resume boundary), 16, 17 active = 5 due.
        let summary = try service.adherence(days: 8, medicationID: medID)
        #expect(summary.due == 5)
        #expect(summary.taken == 4)
        #expect(summary.skipped == 1)
        #expect(abs((summary.rate ?? 0) - (4.0 / 5.0)) < 1e-9)
    }

    @Test("Overall adherence combines active, paused-history, and currently-paused medications")
    func overallAdherencePausedMedications() throws {
        let container = try makeContainer()
        let context = ModelContext(container)
        let clock = MutableClock(Self.makeDate(year: 2026, month: 6, day: 10, hour: 0, minute: 0))
        let service = MedicationService(
            context: context,
            clock: clock,
            deviceID: "dev-1",
            calendarProvider: { Self.utcCalendar }
        )

        let medA = try service.createMedication(
            MedicationDraft(name: "A", doseAmount: 1, doseUnit: .mg, schedule: .daily, timeMinutes: [480])
        )
        let medB = try service.createMedication(
            MedicationDraft(name: "B", doseAmount: 1, doseUnit: .mg, schedule: .daily, timeMinutes: [480])
        )
        let medC = try service.createMedication(
            MedicationDraft(name: "C", doseAmount: 1, doseUnit: .mg, schedule: .daily, timeMinutes: [480])
        )

        clock.set(Self.makeDate(year: 2026, month: 6, day: 12, hour: 8, minute: 0))
        _ = try service.pauseMedication(id: medA.id)
        clock.set(Self.makeDate(year: 2026, month: 6, day: 14, hour: 0, minute: 0))
        _ = try service.pauseMedication(id: medC.id)
        clock.set(Self.makeDate(year: 2026, month: 6, day: 15, hour: 0, minute: 0))
        _ = try service.resumeMedication(id: medA.id)
        clock.set(Self.makeDate(year: 2026, month: 6, day: 16, hour: 12, minute: 0))

        for (med, days) in [(medA, [10]), (medB, [10, 16]), (medC, [10, 11])] {
            for day in days {
                try service.logDose(
                    medicationID: med.id,
                    dayKey: DayKey(year: 2026, month: 6, day: day),
                    timeMinutes: 480,
                    state: .taken
                )
            }
        }

        // A: Jun 10, 11, 15, 16 due = 4, taken 1.
        let summaryA = try service.adherence(days: 7, medicationID: medA.id)
        #expect(summaryA.due == 4)
        #expect(summaryA.taken == 1)
        // B: Jun 10..16 due = 7, taken 2.
        let summaryB = try service.adherence(days: 7, medicationID: medB.id)
        #expect(summaryB.due == 7)
        #expect(summaryB.taken == 2)
        // C: paused from Jun 14 00:00, so Jun 10..13 due = 4, taken 2.
        let summaryC = try service.adherence(days: 7, medicationID: medC.id)
        #expect(summaryC.due == 4)
        #expect(summaryC.taken == 2)

        let overall = try service.adherence(days: 7)
        #expect(overall.medicationID == nil)
        #expect(overall.days == 7)
        #expect(overall.due == 15)
        #expect(overall.taken == 5)
        #expect(overall.skipped == 0)
        #expect(abs((overall.rate ?? 0) - (5.0 / 15.0)) < 1e-9)

        // The currently paused medication does not appear in today's dose list.
        let dueToday = try service.dueDoses(on: DayKey(year: 2026, month: 6, day: 16))
        #expect(dueToday.map(\.medication.name) == ["A", "B"])
    }

    @Test("Calendar markers cover tag-only, mood-only, and append entries, exclude pruned and other months")
    func entryDayKeysEdgeCases() throws {
        let container = try makeContainer()
        let context = ModelContext(container)
        let clock = MutableClock(Self.makeDate(year: 2026, month: 7, day: 2, hour: 12, minute: 0))
        let journal = JournalService(
            context: context,
            clock: clock,
            deviceID: "dev-1",
            calendarProvider: { Self.utcCalendar }
        )
        let tag = try journal.createOrFetchTag(name: "Marker")

        let tagOnlyDay = DayKey(year: 2026, month: 6, day: 1)
        let bodyDay = DayKey(year: 2026, month: 6, day: 2)
        let appendDay = DayKey(year: 2026, month: 6, day: 3)
        let moodDay = DayKey(year: 2026, month: 6, day: 4)
        let clearedDay = DayKey(year: 2026, month: 6, day: 5)
        let prunedDay = DayKey(year: 2026, month: 6, day: 6)
        let mayDay = DayKey(year: 2026, month: 5, day: 31)
        let julyDay = DayKey(year: 2026, month: 7, day: 1)

        try journal.saveEntry(dayKey: bodyDay, bodyMarkdown: "Body", tagIDs: [])
        try journal.saveEntry(dayKey: tagOnlyDay, bodyMarkdown: "   ", tagIDs: [tag.id])
        _ = try journal.appendText("Appended", on: appendDay)
        _ = try journal.saveEntry(dayKey: moodDay, bodyMarkdown: "", tagIDs: [], mood: 4)
        _ = try journal.saveEntry(dayKey: clearedDay, bodyMarkdown: "Temporary", tagIDs: [], mood: 2)
        let cleared = try journal.saveEntry(
            dayKey: clearedDay,
            bodyMarkdown: "",
            tagIDs: [],
            mood: nil,
            clearMoodIfNil: true
        )
        #expect(cleared == nil)
        try journal.saveEntry(dayKey: prunedDay, bodyMarkdown: "", tagIDs: [tag.id])
        try journal.saveEntry(dayKey: mayDay, bodyMarkdown: "May", tagIDs: [])
        try journal.saveEntry(dayKey: julyDay, bodyMarkdown: "July", tagIDs: [])

        #expect(try journal.entryDayKeys(year: 2026, month: 6) == [tagOnlyDay, bodyDay, appendDay, moodDay, prunedDay])

        try journal.deleteTag(id: tag.id)
        #expect(try journal.entryDayKeys(year: 2026, month: 6) == [bodyDay, appendDay, moodDay])
        #expect(try journal.entryDayKeys(year: 2026, month: 5) == [mayDay])
        #expect(try journal.entryDayKeys(year: 2026, month: 7) == [julyDay])
        #expect(try journal.entryDayKeys(year: 2026, month: 0).isEmpty)
        #expect(try journal.entryDayKeys(year: 2026, month: 13).isEmpty)
        #expect(try journal.entryDayKeys(year: 0, month: 6).isEmpty)
        #expect(try journal.entryDayKeys(year: 10_000, month: 6).isEmpty)
        #expect(try journal.entryDayKeys(year: 2026, month: 8).isEmpty)
    }

    @Test("Deleting one of several tags keeps the entry until the last tag goes, then prunes only empty entries")
    func deleteMultipleTagsPruneRules() throws {
        let container = try makeContainer()
        let context = ModelContext(container)
        let clock = MutableClock(Self.makeDate(year: 2026, month: 7, day: 2, hour: 12, minute: 0))
        let bodyService = BodyService(
            context: context,
            clock: clock,
            deviceID: "dev-1",
            calendarProvider: { Self.utcCalendar }
        )
        let journal = JournalService(
            context: context,
            bodyService: bodyService,
            clock: clock,
            deviceID: "dev-1",
            calendarProvider: { Self.utcCalendar }
        )
        let tagA = try journal.createOrFetchTag(name: "Alpha")
        let tagB = try journal.createOrFetchTag(name: "Beta")

        let multiEmptyDay = DayKey(year: 2026, month: 6, day: 10)
        let multiMoodDay = DayKey(year: 2026, month: 6, day: 11)
        let multiBodyDay = DayKey(year: 2026, month: 6, day: 12)
        let singleMoodDay = DayKey(year: 2026, month: 6, day: 13)
        let singleEmptyDay = DayKey(year: 2026, month: 6, day: 14)

        try journal.saveEntry(dayKey: multiEmptyDay, bodyMarkdown: "", tagIDs: [tagA.id, tagB.id])
        _ = try journal.saveEntry(dayKey: multiMoodDay, bodyMarkdown: "", tagIDs: [tagA.id, tagB.id], mood: 3)
        try journal.saveEntry(dayKey: multiBodyDay, bodyMarkdown: "Kept", tagIDs: [tagA.id, tagB.id])
        _ = try journal.saveEntry(dayKey: singleMoodDay, bodyMarkdown: "  ", tagIDs: [tagA.id], mood: 5)
        _ = try journal.saveEntry(dayKey: singleEmptyDay, bodyMarkdown: "  ", tagIDs: [tagA.id])

        // Deleting an unknown tag leaves everything untouched.
        try journal.deleteTag(id: UUID())
        #expect(Set(try journal.allTags().map(\.id)) == [tagA.id, tagB.id])
        #expect(try journal.entryDayKeys(year: 2026, month: 6).count == 5)

        try journal.deleteTag(id: tagA.id)
        #expect(try journal.entry(on: singleEmptyDay) == nil)
        #expect(try journal.entry(on: singleMoodDay)?.tagIDs.isEmpty == true)
        #expect(try journal.entry(on: singleMoodDay)?.bodyMarkdown == "")
        #expect(try bodyService.metric(kind: .mood, on: singleMoodDay)?.value == 5)
        #expect(try journal.entry(on: multiEmptyDay)?.tagIDs == [tagB.id])
        #expect(try journal.entry(on: multiMoodDay)?.tagIDs == [tagB.id])
        #expect(try journal.entry(on: multiBodyDay)?.tagIDs == [tagB.id])
        #expect(try journal.entryDayKeys(year: 2026, month: 6) == [multiEmptyDay, multiMoodDay, multiBodyDay, singleMoodDay])
        #expect(Set(try journal.searchEntries(query: "").map(\.dayKey)) == [multiEmptyDay, multiMoodDay, multiBodyDay, singleMoodDay])

        try journal.deleteTag(id: tagB.id)
        #expect(try journal.entry(on: multiEmptyDay) == nil)
        #expect(try journal.entry(on: multiMoodDay)?.tagIDs.isEmpty == true)
        #expect(try journal.entry(on: multiMoodDay)?.bodyMarkdown == "")
        #expect(try journal.entry(on: multiBodyDay)?.tagIDs.isEmpty == true)
        #expect(try journal.entry(on: multiBodyDay)?.bodyMarkdown == "Kept")
        #expect(try journal.entry(on: singleMoodDay)?.tagIDs.isEmpty == true)
        #expect(try journal.entryDayKeys(year: 2026, month: 6) == [multiMoodDay, multiBodyDay, singleMoodDay])
        #expect(try journal.allTags().isEmpty)
    }

    @Test("Clearing tags via saveEntry prunes empty entries, keeps mood/body, and later saves resurrect")
    func saveEntryPruneAndResurrect() throws {
        let container = try makeContainer()
        let context = ModelContext(container)
        let clock = MutableClock(Self.fixedNow)
        let bodyService = BodyService(
            context: context,
            clock: clock,
            deviceID: "dev-1",
            calendarProvider: { Self.utcCalendar }
        )
        let journal = JournalService(
            context: context,
            bodyService: bodyService,
            clock: clock,
            deviceID: "dev-1",
            calendarProvider: { Self.utcCalendar }
        )
        let tag = try journal.createOrFetchTag(name: "Temp")
        let tagDay = DayKey(year: 2026, month: 6, day: 10)
        let bodyDay = DayKey(year: 2026, month: 6, day: 11)
        let moodDay = DayKey(year: 2026, month: 6, day: 12)
        let emptyDay = DayKey(year: 2026, month: 6, day: 13)

        // Tag-only entry is pruned when tags are cleared with no body or mood.
        try journal.saveEntry(dayKey: tagDay, bodyMarkdown: "  ", tagIDs: [tag.id])
        #expect(try journal.entry(on: tagDay) != nil)
        let pruned = try journal.saveEntry(dayKey: tagDay, bodyMarkdown: "", tagIDs: [], mood: nil, clearMoodIfNil: true)
        #expect(pruned == nil)
        #expect(try journal.entry(on: tagDay) == nil)
        #expect(try journal.entryDayKeys(year: 2026, month: 6).contains(tagDay) == false)

        // A later save resurrects the same deterministic ID.
        let resurrected = try journal.saveEntry(dayKey: tagDay, bodyMarkdown: "Back again", tagIDs: [])
        #expect(resurrected?.id == JournalEntry.deterministicID(dayKey: tagDay))
        #expect(try journal.entry(on: tagDay)?.bodyMarkdown == "Back again")

        // Empty save on a day with no entry creates nothing.
        let emptySaved = try journal.saveEntry(dayKey: emptyDay, bodyMarkdown: "", tagIDs: [])
        #expect(emptySaved == nil)
        #expect(try journal.entry(on: emptyDay) == nil)

        // Clearing body and tags on an entry without mood prunes it.
        try journal.saveEntry(dayKey: bodyDay, bodyMarkdown: "Some body", tagIDs: [tag.id])
        let clearedBody = try journal.saveEntry(dayKey: bodyDay, bodyMarkdown: "", tagIDs: [], mood: nil, clearMoodIfNil: true)
        #expect(clearedBody == nil)
        #expect(try journal.entry(on: bodyDay) == nil)

        // Clearing body and tags but keeping mood preserves the entry and mood.
        _ = try journal.saveEntry(dayKey: moodDay, bodyMarkdown: "Mood day", tagIDs: [tag.id], mood: 4)
        let kept = try journal.saveEntry(dayKey: moodDay, bodyMarkdown: "", tagIDs: [], mood: nil, clearMoodIfNil: false)
        #expect(kept != nil)
        #expect(try journal.entry(on: moodDay)?.tagIDs.isEmpty == true)
        #expect(try journal.entry(on: moodDay)?.bodyMarkdown == "")
        #expect(try bodyService.metric(kind: .mood, on: moodDay)?.value == 4)
        #expect(try journal.entryDayKeys(year: 2026, month: 6) == [tagDay, moodDay])

        // Clearing mood afterwards removes the entry.
        let removed = try journal.saveEntry(dayKey: moodDay, bodyMarkdown: "", tagIDs: [], mood: nil, clearMoodIfNil: true)
        #expect(removed == nil)
        #expect(try journal.entry(on: moodDay) == nil)
        #expect(try bodyService.metric(kind: .mood, on: moodDay) == nil)
        #expect(try journal.entryDayKeys(year: 2026, month: 6) == [tagDay])
    }

    @Test("Clearing mood from the body editor prunes empty journal entries and keeps body or tag entries")
    func clearMoodFromBodyEditorPrunesAndKeeps() throws {
        let container = try makeContainer()
        let context = ModelContext(container)
        let clock = MutableClock(Self.fixedNow)
        let bodyService = BodyService(
            context: context,
            clock: clock,
            deviceID: "dev-1",
            calendarProvider: { Self.utcCalendar }
        )
        let journal = JournalService(
            context: context,
            bodyService: bodyService,
            clock: clock,
            deviceID: "dev-1",
            calendarProvider: { Self.utcCalendar }
        )
        let tag = try journal.createOrFetchTag(name: "Mood Tag")

        let emptyMoodDay = DayKey(year: 2026, month: 6, day: 10)
        let whitespaceMoodDay = DayKey(year: 2026, month: 6, day: 11)
        let bodyMoodDay = DayKey(year: 2026, month: 6, day: 12)
        let tagMoodDay = DayKey(year: 2026, month: 6, day: 13)
        let metricOnlyMoodDay = DayKey(year: 2026, month: 6, day: 14)

        _ = try journal.saveEntry(dayKey: emptyMoodDay, bodyMarkdown: "", tagIDs: [], mood: 4)
        _ = try journal.saveEntry(dayKey: whitespaceMoodDay, bodyMarkdown: " \n ", tagIDs: [], mood: 2)
        _ = try journal.saveEntry(dayKey: bodyMoodDay, bodyMarkdown: "Kept body", tagIDs: [], mood: 3)
        _ = try journal.saveEntry(dayKey: tagMoodDay, bodyMarkdown: "", tagIDs: [tag.id], mood: 5)
        try bodyService.setMetric(kind: .mood, value: 3, on: metricOnlyMoodDay)

        for day in [emptyMoodDay, whitespaceMoodDay] {
            try journal.clearMood(on: day)
            #expect(try journal.entry(on: day) == nil)
            #expect(try bodyService.metric(kind: .mood, on: day) == nil)
        }

        try journal.clearMood(on: bodyMoodDay)
        #expect(try journal.entry(on: bodyMoodDay)?.bodyMarkdown == "Kept body")
        #expect(try journal.entry(on: bodyMoodDay)?.tagIDs.isEmpty == true)
        #expect(try bodyService.metric(kind: .mood, on: bodyMoodDay) == nil)

        try journal.clearMood(on: tagMoodDay)
        #expect(try journal.entry(on: tagMoodDay)?.bodyMarkdown == "")
        #expect(try journal.entry(on: tagMoodDay)?.tagIDs == [tag.id])
        #expect(try bodyService.metric(kind: .mood, on: tagMoodDay) == nil)

        try journal.clearMood(on: metricOnlyMoodDay)
        #expect(try bodyService.metric(kind: .mood, on: metricOnlyMoodDay) == nil)
        #expect(try journal.entry(on: metricOnlyMoodDay) == nil)

        #expect(try journal.entryDayKeys(year: 2026, month: 6) == [bodyMoodDay, tagMoodDay])
        #expect(Set(try journal.searchEntries(query: "").map(\.dayKey)) == [bodyMoodDay, tagMoodDay])
    }

    @Test("JournalValidator boolean helpers match throwing validators at every boundary")
    func journalValidatorHelperBoundaries() {
        let bodyAtLimit = String(repeating: "😀", count: JournalValidator.bodyMaxLength)
        let bodyOverLimit = String(repeating: "😀", count: JournalValidator.bodyMaxLength + 1)
        #expect(JournalValidator.isValidBody(bodyAtLimit))
        #expect(!JournalValidator.isValidBody(bodyOverLimit))

        for valid in ["", "   ", "\n\n", "line1\nline2", "line1\r\nline2", "a" + String(repeating: "b", count: 19_999)] {
            #expect(JournalValidator.isValidBody(valid))
        }
        #expect(!JournalValidator.isValidBody("a" + String(repeating: "b", count: 20_000)))
        #expect(!JournalValidator.isValidBody("a\rb"))
        for scalar in UInt32(0)...UInt32(9) {
            #expect(!JournalValidator.isValidBody("a" + String(Character(UnicodeScalar(scalar)!)) + "b"))
        }
        for invalid in ["bad\u{001F}", "bad\u{007F}", "bad\u{0085}", "bad\u{FEFF}"] {
            #expect(!JournalValidator.isValidBody(invalid))
        }
        for scalar: UInt32 in [0x202A, 0x202B, 0x202C, 0x202D, 0x202E, 0x2066, 0x2067, 0x2068, 0x2069] {
            #expect(!JournalValidator.isValidBody("a" + String(Character(UnicodeScalar(scalar)!)) + "b"))
        }

        let tag24 = String(repeating: "é", count: JournalValidator.tagNameMaxLength)
        let tag25 = String(repeating: "é", count: JournalValidator.tagNameMaxLength + 1)
        #expect(JournalValidator.isValidTagName("Work"))
        #expect(JournalValidator.isValidTagName("Café"))
        #expect(JournalValidator.isValidTagName(" 🌞 "))
        #expect(JournalValidator.isValidTagName(" " + tag24 + " "))
        #expect(!JournalValidator.isValidTagName(tag25))
        for invalid in ["", "   ", "\n", "a\nb", "a\tb", "a\u{0000}b", "a\u{FEFF}b", "a\u{202E}b"] {
            #expect(!JournalValidator.isValidTagName(invalid))
        }

        let bodies = ["", "   ", "ok", "bad\u{0007}", String(repeating: "a", count: 20_000), String(repeating: "a", count: 20_001)]
        for body in bodies {
            #expect(JournalValidator.isValidBody(body) == ((try? JournalValidator.validateBody(body)) != nil))
        }
        let tags = ["", " ", "ok", "Café", String(repeating: "t", count: 24), String(repeating: "t", count: 25), "bad\u{0007}"]
        for tag in tags {
            #expect(JournalValidator.isValidTagName(tag) == ((try? JournalValidator.validateTagName(tag)) != nil))
        }
    }

    @Test("Export and import preserve paused periods and paused-day adherence")
    func exportImportPreservesPausedPeriods() throws {
        let sourceContainer = try HabitoStore.makeContainer(
            appGroupID: "group.test.inc6qa.\(UUID().uuidString)",
            inMemory: true
        ).container
        let sourceCtx = ModelContext(sourceContainer)
        let clock = MutableClock(Self.makeDate(year: 2026, month: 6, day: 10, hour: 0, minute: 0))
        let sourceService = MedicationService(
            context: sourceCtx,
            clock: clock,
            deviceID: "device-a",
            calendarProvider: { Self.utcCalendar }
        )

        let med = try sourceService.createMedication(
            MedicationDraft(name: "Metformin", doseAmount: 500, doseUnit: .mg, schedule: .daily, timeMinutes: [480])
        )
        let pauseTime = Self.makeDate(year: 2026, month: 6, day: 12, hour: 8, minute: 0)
        let resumeTime = Self.makeDate(year: 2026, month: 6, day: 15, hour: 8, minute: 0)
        clock.set(pauseTime)
        _ = try sourceService.pauseMedication(id: med.id)
        clock.set(resumeTime)
        _ = try sourceService.resumeMedication(id: med.id)
        clock.set(Self.makeDate(year: 2026, month: 6, day: 17, hour: 12, minute: 0))
        for day in [10, 11, 16, 17] {
            try sourceService.logDose(
                medicationID: med.id,
                dayKey: DayKey(year: 2026, month: 6, day: day),
                timeMinutes: 480,
                state: .taken
            )
        }
        try sourceService.logDose(
            medicationID: med.id,
            dayKey: DayKey(year: 2026, month: 6, day: 15),
            timeMinutes: 480,
            state: .skipped,
            reason: .forgot
        )

        let exportTime = Self.makeDate(year: 2026, month: 6, day: 17, hour: 13, minute: 0)
        let data = try ExportArchiveService.exportData(from: sourceCtx, appVersion: "1.0.0 (1)", now: exportTime)

        let destContainer = try HabitoStore.makeContainer(
            appGroupID: "group.test.inc6qa.\(UUID().uuidString)",
            inMemory: true
        ).container
        let destCtx = ModelContext(destContainer)
        _ = try ExportArchiveService.importArchive(
            data: data,
            mode: .replace,
            into: destCtx,
            deviceID: "device-b",
            now: exportTime.addingTimeInterval(60)
        )

        let destService = MedicationService(
            context: destCtx,
            clock: clock,
            deviceID: "device-b",
            calendarProvider: { Self.utcCalendar }
        )
        let imported = try #require(try destService.medication(id: med.id))
        let period = PausedPeriod(start: pauseTime, end: resumeTime)
        #expect(imported.pausedPeriods == [period])
        #expect(imported.snapshot.pausedPeriods == [period])

        let summary = try destService.adherence(days: 8, medicationID: med.id)
        #expect(summary.due == 5)
        #expect(summary.taken == 4)
        #expect(summary.skipped == 1)
    }

    // MARK: - Payload Hardening & Store Migration

    @Test("MedicationPayload decodes legacy records without pausedPeriods and validates paused periods")
    func medicationPayloadLegacyDecodeAndPausedPeriodValidation() throws {
        let legacyJSON = """
        {
          "name": "Magnesium",
          "doseAmount": 200,
          "doseUnitRaw": "mg",
          "scheduleRaw": "daily",
          "weekdays": [],
          "timeMinutes": [540],
          "notes": null,
          "isActive": true,
          "pausedAt": null,
          "createdAt": "2026-06-10T00:00:00.000Z"
        }
        """
        let decoded = try SyncDateCodec.makeDecoder().decode(
            MedicationPayload.self,
            from: Data(legacyJSON.utf8)
        )
        #expect(decoded.pausedPeriods.isEmpty)
        #expect(try decoded.validated().pausedPeriods.isEmpty)

        let start = Self.makeDate(year: 2026, month: 6, day: 12, hour: 8, minute: 0)
        let end = Self.makeDate(year: 2026, month: 6, day: 15, hour: 8, minute: 0)
        func payload(periods: [PausedPeriod]) -> MedicationPayload {
            MedicationPayload(
                name: "Magnesium",
                doseAmount: 200,
                doseUnitRaw: MedicationDoseUnit.mg.rawValue,
                scheduleRaw: MedicationSchedule.daily.rawValue,
                weekdays: [],
                timeMinutes: [540],
                notes: nil,
                isActive: true,
                pausedAt: nil,
                pausedPeriods: periods,
                createdAt: start
            )
        }

        let valid = payload(periods: [PausedPeriod(start: start, end: end)])
        #expect(try valid.validated().pausedPeriods == [PausedPeriod(start: start, end: end)])

        #expect(throws: Inc6PayloadError.invalidPausedPeriods) {
            try payload(periods: [PausedPeriod(start: end, end: start)]).validated()
        }
        #expect(throws: Inc6PayloadError.invalidPausedPeriods) {
            try payload(periods: Array(repeating: PausedPeriod(start: start, end: end), count: 401)).validated()
        }
        #expect(try payload(periods: Array(repeating: PausedPeriod(start: start, end: end), count: 400))
            .validated().pausedPeriods.count == 400)
    }

    @Test("An existing on-disk store without pausedPeriods migrates and keeps its medications")
    func legacyStoreWithoutPausedPeriodsMigrates() throws {
        let dir = FileManager.default.temporaryDirectory
            .appendingPathComponent("habito-inc6-legacy-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: dir) }

        let storeURL = dir.appendingPathComponent("legacy.store")
        let medicationID = UUID()
        let createdAt = Self.makeDate(year: 2026, month: 6, day: 10, hour: 0, minute: 0)
        let legacySchema = Schema([LegacyMedicationStoreSchema.Medication.self])
        do {
            let configuration = ModelConfiguration(
                "Habito",
                schema: legacySchema,
                url: storeURL,
                cloudKitDatabase: .none
            )
            let container = try ModelContainer(for: legacySchema, configurations: [configuration])
            let context = ModelContext(container)
            context.insert(
                LegacyMedicationStoreSchema.Medication(
                    id: medicationID,
                    name: "Legacy Med",
                    doseAmount: 50,
                    doseUnitRaw: MedicationDoseUnit.mg.rawValue,
                    scheduleRaw: MedicationSchedule.daily.rawValue,
                    weekdays: [],
                    timeMinutes: [480],
                    notes: nil,
                    isActive: true,
                    pausedAt: nil,
                    createdAt: createdAt,
                    updatedAt: createdAt,
                    deletedAt: nil,
                    isDirty: false,
                    modifiedByDeviceID: "legacy-device"
                )
            )
            try context.save()
        }

        let reopened = try HabitoStore.makeContainer(
            appGroupID: "group.test.inc6legacy.\(UUID().uuidString)",
            storeURL: storeURL
        )
        let context = ModelContext(reopened.container)
        let service = MedicationService(
            context: context,
            clock: MutableClock(createdAt),
            deviceID: "dev-1",
            calendarProvider: { Self.utcCalendar }
        )
        let medication = try #require(try service.medication(id: medicationID))
        #expect(medication.name == "Legacy Med")
        #expect(medication.pausedPeriods.isEmpty)
        #expect(medication.snapshot.pausedPeriods.isEmpty)
    }
}

/// The `Medication` entity as stored before `pausedPeriods` existed. The nested
/// class name matches the entity name so SwiftData migrates the legacy store in place.
private enum LegacyMedicationStoreSchema {
    @Model
    final class Medication {
        var id: UUID
        var name: String
        var doseAmount: Double
        var doseUnitRaw: String
        var scheduleRaw: String
        var weekdays: [Int]
        var timeMinutes: [Int]
        var notes: String?
        var isActive: Bool
        var pausedAt: Date?
        var createdAt: Date
        var updatedAt: Date
        var deletedAt: Date?
        var isDirty: Bool
        var modifiedByDeviceID: String

        init(
            id: UUID,
            name: String,
            doseAmount: Double,
            doseUnitRaw: String,
            scheduleRaw: String,
            weekdays: [Int],
            timeMinutes: [Int],
            notes: String?,
            isActive: Bool,
            pausedAt: Date?,
            createdAt: Date,
            updatedAt: Date,
            deletedAt: Date?,
            isDirty: Bool,
            modifiedByDeviceID: String
        ) {
            self.id = id
            self.name = name
            self.doseAmount = doseAmount
            self.doseUnitRaw = doseUnitRaw
            self.scheduleRaw = scheduleRaw
            self.weekdays = weekdays
            self.timeMinutes = timeMinutes
            self.notes = notes
            self.isActive = isActive
            self.pausedAt = pausedAt
            self.createdAt = createdAt
            self.updatedAt = updatedAt
            self.deletedAt = deletedAt
            self.isDirty = isDirty
            self.modifiedByDeviceID = modifiedByDeviceID
        }
    }
}

private final class MutableClock: Clock, @unchecked Sendable {
    private var current: Date

    init(_ initial: Date) {
        self.current = initial
    }

    func now() -> Date {
        current
    }

    func set(_ date: Date) {
        current = date
    }

}
