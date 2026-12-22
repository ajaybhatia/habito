import Foundation
import SwiftData

nonisolated enum BodySchema {
    static var models: [any PersistentModel.Type] {
        [
            BodyMetric.self,
            BodyGoal.self,
            Workout.self,
            CycleDay.self,
        ]
    }
}

nonisolated enum BodyMetricKind: String, CaseIterable, Codable, Sendable, Identifiable {
    case weight
    case water
    case sleep
    case mood

    var id: String { rawValue }

    var displayName: String {
        switch self {
        case .weight: "Weight"
        case .water: "Water"
        case .sleep: "Sleep"
        case .mood: "Mood"
        }
    }
}

nonisolated enum WorkoutType: String, CaseIterable, Codable, Sendable, Identifiable {
    case strength
    case run
    case walk
    case cycle
    case swim
    case yoga
    case other

    var id: String { rawValue }

    var displayName: String {
        switch self {
        case .strength: "Strength"
        case .run: "Run"
        case .walk: "Walk"
        case .cycle: "Cycle"
        case .swim: "Swim"
        case .yoga: "Yoga"
        case .other: "Other"
        }
    }

    var supportsDistance: Bool {
        switch self {
        case .run, .walk, .cycle, .swim: true
        case .strength, .yoga, .other: false
        }
    }
}

nonisolated enum WorkoutIntensity: String, CaseIterable, Codable, Sendable, Identifiable {
    case easy
    case moderate
    case hard

    var id: String { rawValue }

    var displayName: String {
        switch self {
        case .easy: "Easy"
        case .moderate: "Moderate"
        case .hard: "Hard"
        }
    }
}

nonisolated enum CycleFlow: String, CaseIterable, Codable, Sendable, Identifiable {
    case light
    case medium
    case heavy

    var id: String { rawValue }

    var displayName: String {
        switch self {
        case .light: "Light"
        case .medium: "Medium"
        case .heavy: "Heavy"
        }
    }
}

nonisolated enum CycleSymptom: String, CaseIterable, Codable, Sendable, Identifiable {
    case cramps
    case headache
    case fatigue
    case bloating
    case moodChanges
    case tenderBreasts
    case backache
    case nausea

    var id: String { rawValue }

    var displayName: String {
        switch self {
        case .cramps: "Cramps"
        case .headache: "Headache"
        case .fatigue: "Fatigue"
        case .bloating: "Bloating"
        case .moodChanges: "Mood Changes"
        case .tenderBreasts: "Tender Breasts"
        case .backache: "Backache"
        case .nausea: "Nausea"
        }
    }
}

@Model
final class BodyMetric: SyncRecord {
    #Index<BodyMetric>([\.id], [\.kindRaw, \.dayKey])

    var id: UUID
    var kindRaw: String
    var dayKey: String
    var value: Double
    var updatedAt: Date
    var deletedAt: Date?
    var isDirty: Bool
    var modifiedByDeviceID: String

    init(
        id: UUID,
        kindRaw: String,
        dayKey: String,
        value: Double,
        updatedAt: Date,
        deletedAt: Date? = nil,
        isDirty: Bool = true,
        modifiedByDeviceID: String
    ) {
        self.id = id
        self.kindRaw = kindRaw
        self.dayKey = dayKey
        self.value = value
        self.updatedAt = updatedAt
        self.deletedAt = deletedAt
        self.isDirty = isDirty
        self.modifiedByDeviceID = modifiedByDeviceID
    }

    static let namespace = UUID(uuidString: "d603f145-807a-4bc2-9e4d-427b901fcd04")!

    static func deterministicID(kind: BodyMetricKind, dayKey: DayKey) -> UUID {
        DeterministicID.uuidV5(
            namespace: namespace,
            name: "\(kind.rawValue)|\(dayKey.rawValue)"
        )
    }

    var kind: BodyMetricKind {
        BodyMetricKind(rawValue: kindRaw) ?? .weight
    }

    var snapshot: BodyMetricSnapshot? {
        guard let parsedDay = DayKey(rawValue: dayKey),
              let parsedKind = BodyMetricKind(rawValue: kindRaw)
        else {
            return nil
        }
        return BodyMetricSnapshot(
            id: id,
            kind: parsedKind,
            dayKey: parsedDay,
            value: value,
            updatedAt: updatedAt,
            deletedAt: deletedAt,
            isDirty: isDirty,
            modifiedByDeviceID: modifiedByDeviceID
        )
    }
}

@Model
final class BodyGoal: SyncRecord {
    #Index<BodyGoal>([\.id])

    var id: UUID
    var waterMl: Double?
    var updatedAt: Date
    var deletedAt: Date?
    var isDirty: Bool
    var modifiedByDeviceID: String

    init(
        id: UUID = BodyGoal.dailyID,
        waterMl: Double? = nil,
        updatedAt: Date,
        deletedAt: Date? = nil,
        isDirty: Bool = true,
        modifiedByDeviceID: String
    ) {
        self.id = id
        self.waterMl = waterMl
        self.updatedAt = updatedAt
        self.deletedAt = deletedAt
        self.isDirty = isDirty
        self.modifiedByDeviceID = modifiedByDeviceID
    }

    static let namespace = UUID(uuidString: "e7140256-918b-4cd3-af5e-538ca12ede05")!
    static let dailyID: UUID = DeterministicID.uuidV5(namespace: namespace, name: "daily")

    var snapshot: BodyGoalSnapshot {
        BodyGoalSnapshot(
            id: id,
            waterMl: waterMl,
            updatedAt: updatedAt,
            deletedAt: deletedAt,
            isDirty: isDirty,
            modifiedByDeviceID: modifiedByDeviceID
        )
    }
}

@Model
final class Workout: SyncRecord {
    #Index<Workout>([\.id], [\.startedAt])

    var id: UUID
    var typeRaw: String
    var startedAt: Date
    var durationMinutes: Int
    var intensityRaw: String
    var distanceKm: Double?
    var calories: Double?
    var notes: String?
    var updatedAt: Date
    var deletedAt: Date?
    var isDirty: Bool
    var modifiedByDeviceID: String

    init(
        id: UUID = UUID(),
        typeRaw: String,
        startedAt: Date,
        durationMinutes: Int,
        intensityRaw: String,
        distanceKm: Double? = nil,
        calories: Double? = nil,
        notes: String? = nil,
        updatedAt: Date,
        deletedAt: Date? = nil,
        isDirty: Bool = true,
        modifiedByDeviceID: String
    ) {
        self.id = id
        self.typeRaw = typeRaw
        self.startedAt = startedAt
        self.durationMinutes = durationMinutes
        self.intensityRaw = intensityRaw
        self.distanceKm = distanceKm
        self.calories = calories
        self.notes = notes
        self.updatedAt = updatedAt
        self.deletedAt = deletedAt
        self.isDirty = isDirty
        self.modifiedByDeviceID = modifiedByDeviceID
    }

    var type: WorkoutType {
        WorkoutType(rawValue: typeRaw) ?? .other
    }

    var intensity: WorkoutIntensity {
        WorkoutIntensity(rawValue: intensityRaw) ?? .moderate
    }

    var snapshot: WorkoutSnapshot {
        WorkoutSnapshot(
            id: id,
            type: type,
            startedAt: startedAt,
            durationMinutes: durationMinutes,
            intensity: intensity,
            distanceKm: distanceKm,
            calories: calories,
            notes: notes,
            updatedAt: updatedAt,
            deletedAt: deletedAt,
            isDirty: isDirty,
            modifiedByDeviceID: modifiedByDeviceID
        )
    }
}

@Model
final class CycleDay: SyncRecord {
    #Index<CycleDay>([\.id], [\.dayKey])

    var id: UUID
    var dayKey: String
    var flowRaw: String
    var symptoms: [String]
    var note: String?
    var updatedAt: Date
    var deletedAt: Date?
    var isDirty: Bool
    var modifiedByDeviceID: String

    init(
        id: UUID,
        dayKey: String,
        flowRaw: String,
        symptoms: [String] = [],
        note: String? = nil,
        updatedAt: Date,
        deletedAt: Date? = nil,
        isDirty: Bool = true,
        modifiedByDeviceID: String
    ) {
        self.id = id
        self.dayKey = dayKey
        self.flowRaw = flowRaw
        self.symptoms = symptoms
        self.note = note
        self.updatedAt = updatedAt
        self.deletedAt = deletedAt
        self.isDirty = isDirty
        self.modifiedByDeviceID = modifiedByDeviceID
    }

    static let namespace = UUID(uuidString: "f8251367-a29c-4de4-b06f-649db23fef06")!

    static func deterministicID(dayKey: DayKey) -> UUID {
        DeterministicID.uuidV5(namespace: namespace, name: dayKey.rawValue)
    }

    var flow: CycleFlow {
        CycleFlow(rawValue: flowRaw) ?? .medium
    }

    var cycleSymptoms: [CycleSymptom] {
        symptoms.compactMap { CycleSymptom(rawValue: $0) }
    }

    var snapshot: CycleDaySnapshot? {
        guard let parsedDay = DayKey(rawValue: dayKey),
              let parsedFlow = CycleFlow(rawValue: flowRaw)
        else {
            return nil
        }
        return CycleDaySnapshot(
            id: id,
            dayKey: parsedDay,
            flow: parsedFlow,
            symptoms: cycleSymptoms,
            note: note,
            updatedAt: updatedAt,
            deletedAt: deletedAt,
            isDirty: isDirty,
            modifiedByDeviceID: modifiedByDeviceID
        )
    }
}

// MARK: - Snapshots

nonisolated struct BodyMetricSnapshot: Sendable, Equatable, Identifiable {
    let id: UUID
    let kind: BodyMetricKind
    let dayKey: DayKey
    let value: Double
    let updatedAt: Date
    let deletedAt: Date?
    let isDirty: Bool
    let modifiedByDeviceID: String
}

nonisolated struct BodyGoalSnapshot: Sendable, Equatable, Identifiable {
    let id: UUID
    let waterMl: Double?
    let updatedAt: Date
    let deletedAt: Date?
    let isDirty: Bool
    let modifiedByDeviceID: String
}

nonisolated struct WorkoutSnapshot: Sendable, Equatable, Identifiable {
    let id: UUID
    let type: WorkoutType
    let startedAt: Date
    let durationMinutes: Int
    let intensity: WorkoutIntensity
    let distanceKm: Double?
    let calories: Double?
    let notes: String?
    let updatedAt: Date
    let deletedAt: Date?
    let isDirty: Bool
    let modifiedByDeviceID: String
}

nonisolated struct CycleDaySnapshot: Sendable, Equatable, Identifiable {
    let id: UUID
    let dayKey: DayKey
    let flow: CycleFlow
    let symptoms: [CycleSymptom]
    let note: String?
    let updatedAt: Date
    let deletedAt: Date?
    let isDirty: Bool
    let modifiedByDeviceID: String
}

// MARK: - Drafts

nonisolated struct WorkoutDraft: Sendable, Equatable {
    var type: WorkoutType
    var startedAt: Date
    var durationMinutes: Int
    var intensity: WorkoutIntensity
    var distanceKm: Double?
    var calories: Double?
    var notes: String?

    init(
        type: WorkoutType,
        startedAt: Date,
        durationMinutes: Int,
        intensity: WorkoutIntensity = .moderate,
        distanceKm: Double? = nil,
        calories: Double? = nil,
        notes: String? = nil
    ) {
        self.type = type
        self.startedAt = startedAt
        self.durationMinutes = durationMinutes
        self.intensity = intensity
        self.distanceKm = distanceKm
        self.calories = calories
        self.notes = notes
    }
}

// MARK: - Validation

nonisolated enum BodyValidationError: Error, Sendable, Equatable, LocalizedError {
    case invalidWeight
    case invalidWater
    case invalidSleep
    case invalidMood
    case invalidWaterGoal
    case futureDate
    case invalidDayKey

    var errorDescription: String? {
        switch self {
        case .invalidWeight:
            "Weight must be a finite number between 1 and 500 kg."
        case .invalidWater:
            "Water intake must be a finite number between 0 and 25,000 ml."
        case .invalidSleep:
            "Sleep duration must be a finite number between 0 and 1,440 minutes."
        case .invalidMood:
            "Mood must be a whole number between 1 and 5."
        case .invalidWaterGoal:
            "Daily water goal must be a finite number between 100 and 25,000 ml."
        case .futureDate:
            "Cannot record entries for a future date."
        case .invalidDayKey:
            "Date is not valid."
        }
    }
}

nonisolated enum WorkoutValidationError: Error, Sendable, Equatable, LocalizedError {
    case invalidDuration
    case invalidDistance
    case invalidCalories
    case notesTooLong
    case invalidCharacters
    case futureDate

    var errorDescription: String? {
        switch self {
        case .invalidDuration:
            "Workout duration must be between 1 and 1,440 minutes."
        case .invalidDistance:
            "Distance must be a finite number between 0 and 1,000 km."
        case .invalidCalories:
            "Calories must be a finite number between 0 and 25,000."
        case .notesTooLong:
            "Workout notes must be 500 characters or fewer."
        case .invalidCharacters:
            "Text contains unsupported control characters."
        case .futureDate:
            "Cannot log a workout in the future."
        }
    }
}

nonisolated enum CycleValidationError: Error, Sendable, Equatable, LocalizedError {
    case noteTooLong
    case invalidCharacters
    case futureDate
    case invalidDayKey

    var errorDescription: String? {
        switch self {
        case .noteTooLong:
            "Note must be 500 characters or fewer."
        case .invalidCharacters:
            "Text contains unsupported control characters."
        case .futureDate:
            "Cannot log a cycle day in the future."
        case .invalidDayKey:
            "Date is not valid."
        }
    }
}

private nonisolated enum BodyTextValidation {
    static let notesMaxLength = 500

    static func validateOptionalNote(_ raw: String?) throws -> (text: String?, error: TextFailure?) {
        guard let raw else { return (nil, nil) }
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return (nil, nil) }
        let maxBytes = notesMaxLength * ValidationLimits.maxBytesPerGrapheme
        guard trimmed.utf8.count <= maxBytes, trimmed.count <= notesMaxLength else {
            return (nil, .tooLong)
        }
        for scalar in trimmed.unicodeScalars {
            let value = scalar.value
            if value == 0x0A {
                continue
            }
            let isControl = value <= 0x1F || (0x7F...0x9F).contains(value)
            let isBOM = value == 0xFEFF
            let isBidiOverrideOrIsolate = (0x202A...0x202E).contains(value) || (0x2066...0x2069).contains(value)
            if isControl || isBOM || isBidiOverrideOrIsolate {
                return (nil, .invalidCharacters)
            }
        }
        return (trimmed, nil)
    }

    enum TextFailure {
        case tooLong
        case invalidCharacters
    }
}

nonisolated enum BodyValidator {
    static let weightRangeKg: ClosedRange<Double> = 1...500
    static let waterRangeMl: ClosedRange<Double> = 0...25_000
    static let sleepRangeMinutes: ClosedRange<Double> = 0...1_440
    static let moodRange: ClosedRange<Double> = 1...5
    static let waterGoalRangeMl: ClosedRange<Double> = 100...25_000

    static func validateMetric(kind: BodyMetricKind, value: Double) throws -> Double {
        guard value.isFinite else {
            throw error(for: kind)
        }
        switch kind {
        case .weight:
            guard weightRangeKg.contains(value) else { throw BodyValidationError.invalidWeight }
        case .water:
            guard waterRangeMl.contains(value) else { throw BodyValidationError.invalidWater }
        case .sleep:
            guard sleepRangeMinutes.contains(value) else { throw BodyValidationError.invalidSleep }
        case .mood:
            guard moodRange.contains(value), value.rounded() == value else {
                throw BodyValidationError.invalidMood
            }
        }
        return value
    }

    static func validateWaterAddition(current: Double, delta: Double) throws -> Double {
        guard current.isFinite, current >= waterRangeMl.lowerBound,
              delta.isFinite, delta >= 0, delta <= waterRangeMl.upperBound
        else {
            throw BodyValidationError.invalidWater
        }
        let maxRemaining = waterRangeMl.upperBound - current
        guard delta <= maxRemaining else {
            throw BodyValidationError.invalidWater
        }
        let total = current + delta
        guard total.isFinite, waterRangeMl.contains(total) else {
            throw BodyValidationError.invalidWater
        }
        return total
    }

    static func validateWaterGoal(_ ml: Double) throws -> Double {
        guard ml.isFinite, waterGoalRangeMl.contains(ml) else {
            throw BodyValidationError.invalidWaterGoal
        }
        return ml
    }

    static func validateNotFuture(_ dayKey: DayKey, today: DayKey) throws {
        guard DayKey(rawValue: dayKey.rawValue) != nil,
              DayKey(rawValue: today.rawValue) != nil
        else {
            throw BodyValidationError.invalidDayKey
        }
        guard dayKey <= today else {
            throw BodyValidationError.futureDate
        }
    }

    private static func error(for kind: BodyMetricKind) -> BodyValidationError {
        switch kind {
        case .weight: .invalidWeight
        case .water: .invalidWater
        case .sleep: .invalidSleep
        case .mood: .invalidMood
        }
    }
}

nonisolated enum WorkoutValidator {
    static let durationRangeMinutes: ClosedRange<Int> = 1...1_440
    static let distanceRangeKm: ClosedRange<Double> = 0...1_000
    static let caloriesRange: ClosedRange<Double> = 0...25_000
    static let notesMaxLength = BodyTextValidation.notesMaxLength

    static func validate(_ draft: WorkoutDraft, now: Date) throws -> WorkoutDraft {
        guard draft.startedAt <= now else {
            throw WorkoutValidationError.futureDate
        }
        guard durationRangeMinutes.contains(draft.durationMinutes) else {
            throw WorkoutValidationError.invalidDuration
        }

        let validatedDistance: Double?
        if let distance = draft.distanceKm {
            guard distance.isFinite, distanceRangeKm.contains(distance) else {
                throw WorkoutValidationError.invalidDistance
            }
            validatedDistance = draft.type.supportsDistance ? distance : nil
        } else {
            validatedDistance = nil
        }

        if let calories = draft.calories {
            guard calories.isFinite, caloriesRange.contains(calories) else {
                throw WorkoutValidationError.invalidCalories
            }
        }

        let noteResult = try BodyTextValidation.validateOptionalNote(draft.notes)
        if let failure = noteResult.error {
            switch failure {
            case .tooLong: throw WorkoutValidationError.notesTooLong
            case .invalidCharacters: throw WorkoutValidationError.invalidCharacters
            }
        }

        return WorkoutDraft(
            type: draft.type,
            startedAt: draft.startedAt,
            durationMinutes: draft.durationMinutes,
            intensity: draft.intensity,
            distanceKm: validatedDistance,
            calories: draft.calories,
            notes: noteResult.text
        )
    }
}

nonisolated enum CycleValidator {
    static let noteMaxLength = BodyTextValidation.notesMaxLength

    static func validateNote(_ raw: String?) throws -> String? {
        let noteResult = try BodyTextValidation.validateOptionalNote(raw)
        if let failure = noteResult.error {
            switch failure {
            case .tooLong: throw CycleValidationError.noteTooLong
            case .invalidCharacters: throw CycleValidationError.invalidCharacters
            }
        }
        return noteResult.text
    }

    static func normalizeSymptoms(_ symptoms: [CycleSymptom]) -> [String] {
        var seen: Set<CycleSymptom> = []
        var result: [String] = []
        for symptom in symptoms where seen.insert(symptom).inserted {
            result.append(symptom.rawValue)
        }
        return result
    }

    static func validateNotFuture(_ dayKey: DayKey, today: DayKey) throws {
        guard DayKey(rawValue: dayKey.rawValue) != nil,
              DayKey(rawValue: today.rawValue) != nil
        else {
            throw CycleValidationError.invalidDayKey
        }
        guard dayKey <= today else {
            throw CycleValidationError.futureDate
        }
    }
}
