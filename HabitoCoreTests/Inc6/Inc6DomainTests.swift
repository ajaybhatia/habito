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
