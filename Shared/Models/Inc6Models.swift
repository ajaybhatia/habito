import Foundation
import SwiftData

nonisolated enum Inc6Schema {
    static var models: [any PersistentModel.Type] {
        [
            Medication.self,
            MedicationDose.self,
            JournalEntry.self,
            JournalTag.self,
        ]
    }
}

// MARK: - Medication Enums

nonisolated enum MedicationDoseUnit: String, CaseIterable, Codable, Sendable, Identifiable {
    case mg
    case mcg
    case g
    case ml
    case tablet
    case capsule
    case drop
    case puff
    case iu = "IU"

    var id: String { rawValue }

    var displayName: String { rawValue }
}

nonisolated enum MedicationSchedule: String, CaseIterable, Codable, Sendable, Identifiable {
    case daily
    case weekdays

    var id: String { rawValue }

    var displayName: String {
        switch self {
        case .daily: "Daily"
        case .weekdays: "Specific Days"
        }
    }
}

nonisolated enum MedicationDoseState: String, CaseIterable, Codable, Sendable, Identifiable {
    case taken
    case skipped

    var id: String { rawValue }

    var displayName: String {
        switch self {
        case .taken: "Taken"
        case .skipped: "Skipped"
        }
    }
}

nonisolated enum MedicationSkipReason: String, CaseIterable, Codable, Sendable, Identifiable {
    case forgot
    case sideEffect
    case ranOut
    case other

    var id: String { rawValue }

    var displayName: String {
        switch self {
        case .forgot: "Forgot"
        case .sideEffect: "Side Effect"
        case .ranOut: "Ran Out"
        case .other: "Other"
        }
    }
}

nonisolated enum MedicationDoseStatus: String, CaseIterable, Codable, Sendable, Identifiable {
    case due
    case taken
    case skipped

    var id: String { rawValue }
}

nonisolated struct PausedPeriod: Codable, Equatable, Sendable {
    let start: Date
    let end: Date
}

// MARK: - Models

@Model
final class Medication: SyncRecord {
    #Index<Medication>([\.id])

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
    // Default at the declaration, not only in init: SwiftData's lightweight
    // migration needs the default to add this attribute to existing stores.
    var pausedPeriods: [PausedPeriod] = []
    var createdAt: Date
    var updatedAt: Date
    var deletedAt: Date?
    var isDirty: Bool
    var modifiedByDeviceID: String

    init(
        id: UUID = UUID(),
        name: String,
        doseAmount: Double,
        doseUnitRaw: String,
        scheduleRaw: String = MedicationSchedule.daily.rawValue,
        weekdays: [Int] = [],
        timeMinutes: [Int],
        notes: String? = nil,
        isActive: Bool = true,
        pausedAt: Date? = nil,
        pausedPeriods: [PausedPeriod] = [],
        createdAt: Date,
        updatedAt: Date,
        deletedAt: Date? = nil,
        isDirty: Bool = true,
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
        self.pausedPeriods = pausedPeriods
        self.createdAt = createdAt
        self.updatedAt = updatedAt
        self.deletedAt = deletedAt
        self.isDirty = isDirty
        self.modifiedByDeviceID = modifiedByDeviceID
    }

    var doseUnit: MedicationDoseUnit {
        MedicationDoseUnit(rawValue: doseUnitRaw) ?? .mg
    }

    var schedule: MedicationSchedule {
        MedicationSchedule(rawValue: scheduleRaw) ?? .daily
    }

    func isScheduled(on dayKey: DayKey, calendar: Calendar = DayKey.isoCalendar()) -> Bool {
        switch schedule {
        case .daily:
            true
        case .weekdays:
            weekdays.contains(dayKey.isoWeekday(calendar: calendar))
        }
    }

    var snapshot: MedicationSnapshot {
        MedicationSnapshot(
            id: id,
            name: name,
            doseAmount: doseAmount,
            doseUnit: doseUnit,
            schedule: schedule,
            weekdays: weekdays,
            timeMinutes: timeMinutes,
            notes: notes,
            isActive: isActive,
            pausedAt: pausedAt,
            pausedPeriods: pausedPeriods,
            createdAt: createdAt,
            updatedAt: updatedAt,
            deletedAt: deletedAt,
            isDirty: isDirty,
            modifiedByDeviceID: modifiedByDeviceID
        )
    }
}

@Model
final class MedicationDose: SyncRecord {
    #Index<MedicationDose>([\.id], [\.dayKey])

    var id: UUID
    var medicationID: UUID
    var dayKey: String
    var timeMinutes: Int
    var stateRaw: String
    var reasonRaw: String?
    var note: String?
    var updatedAt: Date
    var deletedAt: Date?
    var isDirty: Bool
    var modifiedByDeviceID: String

    init(
        id: UUID,
        medicationID: UUID,
        dayKey: String,
        timeMinutes: Int,
        stateRaw: String,
        reasonRaw: String? = nil,
        note: String? = nil,
        updatedAt: Date,
        deletedAt: Date? = nil,
        isDirty: Bool = true,
        modifiedByDeviceID: String
    ) {
        self.id = id
        self.medicationID = medicationID
        self.dayKey = dayKey
        self.timeMinutes = timeMinutes
        self.stateRaw = stateRaw
        self.reasonRaw = reasonRaw
        self.note = note
        self.updatedAt = updatedAt
        self.deletedAt = deletedAt
        self.isDirty = isDirty
        self.modifiedByDeviceID = modifiedByDeviceID
    }

    static let namespace = UUID(uuidString: "19362478-b30d-4ef5-8170-75aec340fa07")!

    static func deterministicID(
        medicationID: UUID,
        dayKey: DayKey,
        timeMinutes: Int
    ) -> UUID {
        DeterministicID.uuidV5(
            namespace: namespace,
            name: "\(medicationID.uuidString)|\(dayKey.rawValue)|\(timeMinutes)"
        )
    }

    var state: MedicationDoseState {
        MedicationDoseState(rawValue: stateRaw) ?? .taken
    }

    var reason: MedicationSkipReason? {
        reasonRaw.flatMap(MedicationSkipReason.init(rawValue:))
    }

    var snapshot: MedicationDoseSnapshot? {
        guard let parsedDay = DayKey(rawValue: dayKey),
              let parsedState = MedicationDoseState(rawValue: stateRaw)
        else {
            return nil
        }
        return MedicationDoseSnapshot(
            id: id,
            medicationID: medicationID,
            dayKey: parsedDay,
            timeMinutes: timeMinutes,
            state: parsedState,
            reason: reasonRaw.flatMap(MedicationSkipReason.init(rawValue:)),
            note: note,
            updatedAt: updatedAt,
            deletedAt: deletedAt,
            isDirty: isDirty,
            modifiedByDeviceID: modifiedByDeviceID
        )
    }
}

@Model
final class JournalEntry: SyncRecord {
    #Index<JournalEntry>([\.id], [\.dayKey])

    var id: UUID
    var dayKey: String
    var bodyMarkdown: String
    var tagIDs: [UUID]
    var createdAt: Date
    var updatedAt: Date
    var deletedAt: Date?
    var isDirty: Bool
    var modifiedByDeviceID: String

    init(
        id: UUID,
        dayKey: String,
        bodyMarkdown: String = "",
        tagIDs: [UUID] = [],
        createdAt: Date,
        updatedAt: Date,
        deletedAt: Date? = nil,
        isDirty: Bool = true,
        modifiedByDeviceID: String
    ) {
        self.id = id
        self.dayKey = dayKey
        self.bodyMarkdown = bodyMarkdown
        self.tagIDs = tagIDs
        self.createdAt = createdAt
        self.updatedAt = updatedAt
        self.deletedAt = deletedAt
        self.isDirty = isDirty
        self.modifiedByDeviceID = modifiedByDeviceID
    }

    static let namespace = UUID(uuidString: "2a473589-c41e-4f06-9281-86bfd4510b08")!

    static func deterministicID(dayKey: DayKey) -> UUID {
        DeterministicID.uuidV5(namespace: namespace, name: dayKey.rawValue)
    }

    var snapshot: JournalEntrySnapshot? {
        guard let parsedDay = DayKey(rawValue: dayKey) else {
            return nil
        }
        return JournalEntrySnapshot(
            id: id,
            dayKey: parsedDay,
            bodyMarkdown: bodyMarkdown,
            tagIDs: tagIDs,
            createdAt: createdAt,
            updatedAt: updatedAt,
            deletedAt: deletedAt,
            isDirty: isDirty,
            modifiedByDeviceID: modifiedByDeviceID
        )
    }
}

@Model
final class JournalTag: SyncRecord {
    #Index<JournalTag>([\.id], [\.normalizedName])

    var id: UUID
    var name: String
    var normalizedName: String
    var createdAt: Date
    var updatedAt: Date
    var deletedAt: Date?
    var isDirty: Bool
    var modifiedByDeviceID: String

    init(
        id: UUID = UUID(),
        name: String,
        normalizedName: String,
        createdAt: Date,
        updatedAt: Date,
        deletedAt: Date? = nil,
        isDirty: Bool = true,
        modifiedByDeviceID: String
    ) {
        self.id = id
        self.name = name
        self.normalizedName = normalizedName
        self.createdAt = createdAt
        self.updatedAt = updatedAt
        self.deletedAt = deletedAt
        self.isDirty = isDirty
        self.modifiedByDeviceID = modifiedByDeviceID
    }

    static func normalizeName(_ raw: String) -> String {
        raw.trimmingCharacters(in: .whitespacesAndNewlines)
            .folding(options: [.caseInsensitive, .diacriticInsensitive], locale: Locale(identifier: "en_US_POSIX"))
    }

    var snapshot: JournalTagSnapshot {
        JournalTagSnapshot(
            id: id,
            name: name,
            normalizedName: normalizedName,
            createdAt: createdAt,
            updatedAt: updatedAt,
            deletedAt: deletedAt,
            isDirty: isDirty,
            modifiedByDeviceID: modifiedByDeviceID
        )
    }
}

// MARK: - Snapshots

nonisolated struct MedicationSnapshot: Sendable, Equatable, Identifiable {
    let id: UUID
    let name: String
    let doseAmount: Double
    let doseUnit: MedicationDoseUnit
    let schedule: MedicationSchedule
    let weekdays: [Int]
    let timeMinutes: [Int]
    let notes: String?
    let isActive: Bool
    let pausedAt: Date?
    let pausedPeriods: [PausedPeriod]
    let createdAt: Date
    let updatedAt: Date
    let deletedAt: Date?
    let isDirty: Bool
    let modifiedByDeviceID: String

    init(
        id: UUID,
        name: String,
        doseAmount: Double,
        doseUnit: MedicationDoseUnit,
        schedule: MedicationSchedule,
        weekdays: [Int],
        timeMinutes: [Int],
        notes: String?,
        isActive: Bool,
        pausedAt: Date?,
        pausedPeriods: [PausedPeriod] = [],
        createdAt: Date,
        updatedAt: Date,
        deletedAt: Date?,
        isDirty: Bool,
        modifiedByDeviceID: String
    ) {
        self.id = id
        self.name = name
        self.doseAmount = doseAmount
        self.doseUnit = doseUnit
        self.schedule = schedule
        self.weekdays = weekdays
        self.timeMinutes = timeMinutes
        self.notes = notes
        self.isActive = isActive
        self.pausedAt = pausedAt
        self.pausedPeriods = pausedPeriods
        self.createdAt = createdAt
        self.updatedAt = updatedAt
        self.deletedAt = deletedAt
        self.isDirty = isDirty
        self.modifiedByDeviceID = modifiedByDeviceID
    }

    func isScheduled(on dayKey: DayKey, calendar: Calendar = DayKey.isoCalendar()) -> Bool {
        switch schedule {
        case .daily:
            true
        case .weekdays:
            weekdays.contains(dayKey.isoWeekday(calendar: calendar))
        }
    }
}

nonisolated struct MedicationDoseSnapshot: Sendable, Equatable, Identifiable {
    let id: UUID
    let medicationID: UUID
    let dayKey: DayKey
    let timeMinutes: Int
    let state: MedicationDoseState
    let reason: MedicationSkipReason?
    let note: String?
    let updatedAt: Date
    let deletedAt: Date?
    let isDirty: Bool
    let modifiedByDeviceID: String
}

nonisolated struct JournalEntrySnapshot: Sendable, Equatable, Identifiable {
    let id: UUID
    let dayKey: DayKey
    let bodyMarkdown: String
    let tagIDs: [UUID]
    let createdAt: Date
    let updatedAt: Date
    let deletedAt: Date?
    let isDirty: Bool
    let modifiedByDeviceID: String
}

nonisolated struct JournalTagSnapshot: Sendable, Equatable, Identifiable {
    let id: UUID
    let name: String
    let normalizedName: String
    let createdAt: Date
    let updatedAt: Date
    let deletedAt: Date?
    let isDirty: Bool
    let modifiedByDeviceID: String
}

// MARK: - Drafts

nonisolated struct MedicationDraft: Sendable, Equatable {
    var name: String
    var doseAmount: Double
    var doseUnit: MedicationDoseUnit
    var schedule: MedicationSchedule
    var weekdays: [Int]
    var timeMinutes: [Int]
    var notes: String?

    init(
        name: String,
        doseAmount: Double,
        doseUnit: MedicationDoseUnit,
        schedule: MedicationSchedule = .daily,
        weekdays: [Int] = [],
        timeMinutes: [Int],
        notes: String? = nil
    ) {
        self.name = name
        self.doseAmount = doseAmount
        self.doseUnit = doseUnit
        self.schedule = schedule
        self.weekdays = weekdays
        self.timeMinutes = timeMinutes
        self.notes = notes
    }
}

// MARK: - Shared Text Validation

private nonisolated enum Inc6TextValidation {
    enum Failure: Error {
        case empty
        case tooLong
        case invalidCharacters
    }

    static func validate(
        _ raw: String,
        maxLength: Int,
        allowEmpty: Bool,
        allowNewlines: Bool
    ) -> Result<String, Failure> {
        let normalizedLineEndings = allowNewlines
            ? raw.replacingOccurrences(of: "\r\n", with: "\n")
            : raw
        // Trim whitespace and line endings, but not NEL (U+0085): it is a newline
        // per CharacterSet.newlines yet a control character the scalar check rejects,
        // so trimming it would silently accept a value the validator must refuse.
        let trimSet = CharacterSet.whitespacesAndNewlines
            .subtracting(CharacterSet(charactersIn: "\u{0085}"))
        let trimmed = normalizedLineEndings.trimmingCharacters(in: trimSet)
        if trimmed.isEmpty {
            return allowEmpty ? .success("") : .failure(.empty)
        }
        let maxBytes = maxLength * ValidationLimits.maxBytesPerGrapheme
        guard trimmed.utf8.count <= maxBytes, trimmed.count <= maxLength else {
            return .failure(.tooLong)
        }
        for scalar in trimmed.unicodeScalars {
            let value = scalar.value
            if allowNewlines && value == 0x0A {
                continue
            }
            let isControl = value <= 0x1F || (0x7F...0x9F).contains(value)
            let isBOM = value == 0xFEFF
            let isBidiOverrideOrIsolate = (0x202A...0x202E).contains(value) || (0x2066...0x2069).contains(value)
            if isControl || isBOM || isBidiOverrideOrIsolate {
                return .failure(.invalidCharacters)
            }
        }
        return .success(trimmed)
    }
}

// MARK: - Validation

nonisolated enum MedicationValidationError: Error, Sendable, Equatable, LocalizedError {
    case emptyName
    case nameTooLong
    case invalidDoseAmount
    case invalidWeekdays
    case invalidTimes
    case notesTooLong
    case doseNoteTooLong
    case invalidCharacters
    case futureDate
    case notFound

    var errorDescription: String? {
        switch self {
        case .emptyName:
            "Medication name cannot be empty."
        case .nameTooLong:
            "Medication name must be 80 characters or fewer."
        case .invalidDoseAmount:
            "Dose amount must be a positive finite number."
        case .invalidWeekdays:
            "Choose at least one valid weekday."
        case .invalidTimes:
            "Add at least one valid reminder time."
        case .notesTooLong:
            "Medication notes must be 500 characters or fewer."
        case .doseNoteTooLong:
            "Dose note must be 200 characters or fewer."
        case .invalidCharacters:
            "Text contains unsupported control characters."
        case .futureDate:
            "Cannot log a dose in the future."
        case .notFound:
            "Medication could not be found."
        }
    }
}

nonisolated enum MedicationValidator {
    static let nameMaxLength = 80
    static let notesMaxLength = 500
    static let doseNoteMaxLength = 200
    static let timeRange: ClosedRange<Int> = 0...1_439
    static let weekdayRange: ClosedRange<Int> = 1...7

    static func validate(_ draft: MedicationDraft) throws -> MedicationDraft {
        let name: String
        switch Inc6TextValidation.validate(
            draft.name,
            maxLength: nameMaxLength,
            allowEmpty: false,
            allowNewlines: false
        ) {
        case .success(let value):
            name = value
        case .failure(.empty):
            throw MedicationValidationError.emptyName
        case .failure(.tooLong):
            throw MedicationValidationError.nameTooLong
        case .failure(.invalidCharacters):
            throw MedicationValidationError.invalidCharacters
        }

        guard draft.doseAmount.isFinite, draft.doseAmount > 0 else {
            throw MedicationValidationError.invalidDoseAmount
        }

        let normalizedWeekdays: [Int]
        switch draft.schedule {
        case .daily:
            normalizedWeekdays = []
        case .weekdays:
            let unique = Set(draft.weekdays)
            guard !unique.isEmpty, unique.allSatisfy({ weekdayRange.contains($0) }) else {
                throw MedicationValidationError.invalidWeekdays
            }
            normalizedWeekdays = unique.sorted()
        }

        let uniqueTimes = Set(draft.timeMinutes)
        guard !uniqueTimes.isEmpty, uniqueTimes.allSatisfy({ timeRange.contains($0) }) else {
            throw MedicationValidationError.invalidTimes
        }

        let validatedNotes = try validateOptionalNotes(draft.notes)

        return MedicationDraft(
            name: name,
            doseAmount: draft.doseAmount,
            doseUnit: draft.doseUnit,
            schedule: draft.schedule,
            weekdays: normalizedWeekdays,
            timeMinutes: uniqueTimes.sorted(),
            notes: validatedNotes
        )
    }

    static func validateOptionalNotes(_ raw: String?) throws -> String? {
        guard let raw else { return nil }
        switch Inc6TextValidation.validate(
            raw,
            maxLength: notesMaxLength,
            allowEmpty: true,
            allowNewlines: true
        ) {
        case .success(let value):
            return value.isEmpty ? nil : value
        case .failure(.tooLong):
            throw MedicationValidationError.notesTooLong
        case .failure(.invalidCharacters):
            throw MedicationValidationError.invalidCharacters
        case .failure(.empty):
            return nil
        }
    }

    static func validateOptionalDoseNote(_ raw: String?) throws -> String? {
        guard let raw else { return nil }
        switch Inc6TextValidation.validate(
            raw,
            maxLength: doseNoteMaxLength,
            allowEmpty: true,
            allowNewlines: true
        ) {
        case .success(let value):
            return value.isEmpty ? nil : value
        case .failure(.tooLong):
            throw MedicationValidationError.doseNoteTooLong
        case .failure(.invalidCharacters):
            throw MedicationValidationError.invalidCharacters
        case .failure(.empty):
            return nil
        }
    }

    static func validateTimeMinutes(_ timeMinutes: Int) throws -> Int {
        guard timeRange.contains(timeMinutes) else {
            throw MedicationValidationError.invalidTimes
        }
        return timeMinutes
    }

    static func occurrenceDate(
        dayKey: DayKey,
        timeMinutes: Int,
        calendar: Calendar = DayKey.isoCalendar()
    ) -> Date {
        let startOfDay = dayKey.date(calendar: calendar)
        var components = calendar.dateComponents([.year, .month, .day], from: startOfDay)
        components.hour = timeMinutes / 60
        components.minute = timeMinutes % 60
        components.second = 0
        return calendar.date(from: components) ?? startOfDay
    }

    static func validateNotFutureDose(
        dayKey: DayKey,
        timeMinutes: Int,
        now: Date,
        calendar: Calendar = DayKey.isoCalendar()
    ) throws {
        let today = DayKey.dayKey(for: now, calendar: calendar)
        guard dayKey <= today else {
            throw MedicationValidationError.futureDate
        }
        let scheduled = occurrenceDate(dayKey: dayKey, timeMinutes: timeMinutes, calendar: calendar)
        guard scheduled <= now else {
            throw MedicationValidationError.futureDate
        }
    }
}

nonisolated enum JournalValidationError: Error, Sendable, Equatable, LocalizedError {
    case bodyTooLong
    case emptyAppendText
    case emptyTagName
    case tagNameTooLong
    case invalidCharacters
    case futureDate
    case tagNotFound

    var errorDescription: String? {
        switch self {
        case .bodyTooLong:
            "Journal entry must be 20,000 characters or fewer."
        case .emptyAppendText:
            "Text to append cannot be empty."
        case .emptyTagName:
            "Tag name cannot be empty."
        case .tagNameTooLong:
            "Tag name must be 24 characters or fewer."
        case .invalidCharacters:
            "Text contains unsupported control characters."
        case .futureDate:
            "Cannot write a journal entry for a future date."
        case .tagNotFound:
            "Tag could not be found."
        }
    }
}

nonisolated enum JournalValidator {
    static let bodyMaxLength = 20_000
    static let tagNameMaxLength = 24

    static func validateBody(_ raw: String) throws -> String {
        switch Inc6TextValidation.validate(
            raw,
            maxLength: bodyMaxLength,
            allowEmpty: true,
            allowNewlines: true
        ) {
        case .success(let value):
            return value
        case .failure(.tooLong):
            throw JournalValidationError.bodyTooLong
        case .failure(.invalidCharacters):
            throw JournalValidationError.invalidCharacters
        case .failure(.empty):
            return ""
        }
    }

    static func validateAppendText(_ raw: String) throws -> String {
        switch Inc6TextValidation.validate(
            raw,
            maxLength: bodyMaxLength,
            allowEmpty: false,
            allowNewlines: true
        ) {
        case .success(let value):
            return value
        case .failure(.empty):
            throw JournalValidationError.emptyAppendText
        case .failure(.tooLong):
            throw JournalValidationError.bodyTooLong
        case .failure(.invalidCharacters):
            throw JournalValidationError.invalidCharacters
        }
    }

    static func validateTagName(_ raw: String) throws -> (name: String, normalized: String) {
        switch Inc6TextValidation.validate(
            raw,
            maxLength: tagNameMaxLength,
            allowEmpty: false,
            allowNewlines: false
        ) {
        case .success(let value):
            let normalized = JournalTag.normalizeName(value)
            guard !normalized.isEmpty else {
                throw JournalValidationError.emptyTagName
            }
            return (value, normalized)
        case .failure(.empty):
            throw JournalValidationError.emptyTagName
        case .failure(.tooLong):
            throw JournalValidationError.tagNameTooLong
        case .failure(.invalidCharacters):
            throw JournalValidationError.invalidCharacters
        }
    }

    static func validateNotFuture(_ dayKey: DayKey, today: DayKey) throws {
        guard dayKey <= today else {
            throw JournalValidationError.futureDate
        }
    }

    static func isValidBody(_ raw: String) -> Bool {
        (try? validateBody(raw)) != nil
    }

    static func isValidTagName(_ raw: String) -> Bool {
        (try? validateTagName(raw)) != nil
    }
}
