import Foundation
import SwiftData

/// Synced collection identifiers matching `public.records.collection` (ADR 0004).
nonisolated enum SyncCollection: String, CaseIterable, Codable, Sendable {
    case habitGroups = "habit_groups"
    case habits = "habits"
    case routineSteps = "routine_steps"
    case habitCheckIns = "habit_check_ins"
    case routineStepCheckIns = "routine_step_check_ins"
    case customFoods = "custom_foods"
    case foodEntries = "food_entries"
    case foodGoals = "food_goals"
    case bodyMetrics = "body_metrics"
    case bodyGoals = "body_goals"
    case workouts = "workouts"
    case cycleDays = "cycle_days"
    case medications = "medications"
    case medicationDoses = "medication_doses"
    case journalEntries = "journal_entries"
    case journalTags = "journal_tags"
}

/// Shared ISO-8601 date codec with fractional-seconds support.
nonisolated enum SyncDateCodec {
    static func string(from date: Date) -> String {
        let formatter = ISO8601DateFormatter()
        formatter.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        return formatter.string(from: date)
    }

    static func date(from string: String) -> Date? {
        let withFractional = ISO8601DateFormatter()
        withFractional.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        if let parsed = withFractional.date(from: string) {
            return parsed
        }
        let standard = ISO8601DateFormatter()
        standard.formatOptions = [.withInternetDateTime]
        return standard.date(from: string)
    }

    static func makeEncoder() -> JSONEncoder {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        encoder.dateEncodingStrategy = .custom { date, encoder in
            var container = encoder.singleValueContainer()
            try container.encode(Self.string(from: date))
        }
        return encoder
    }

    static func makeDecoder() -> JSONDecoder {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .custom { decoder in
            let container = try decoder.singleValueContainer()
            let raw = try container.decode(String.self)
            guard let parsed = Self.date(from: raw) else {
                throw DecodingError.dataCorruptedError(
                    in: container,
                    debugDescription: "Invalid ISO-8601 date string."
                )
            }
            return parsed
        }
        return decoder
    }
}

// MARK: - Collection Payloads (excluding sync metadata: id, updatedAt, deletedAt, isDirty, modifiedByDeviceID)

nonisolated struct HabitGroupPayload: Codable, Equatable, Sendable {
    let name: String
    let sortOrder: Int
    let createdAt: Date

    init(name: String, sortOrder: Int, createdAt: Date) {
        self.name = name
        self.sortOrder = sortOrder
        self.createdAt = createdAt
    }
}

nonisolated struct HabitPayload: Codable, Equatable, Sendable {
    let name: String
    let iconName: String
    let colorName: String
    let kindRaw: String
    let scheduleRaw: String
    let weekdays: [Int]
    let timesPerWeek: Int
    let quantityTarget: Double?
    let quantityUnit: String?
    let quantityIncrement: Double?
    let groupID: UUID?
    let sortOrder: Int
    let createdAt: Date

    init(
        name: String,
        iconName: String,
        colorName: String,
        kindRaw: String,
        scheduleRaw: String,
        weekdays: [Int] = [],
        timesPerWeek: Int = 0,
        quantityTarget: Double? = nil,
        quantityUnit: String? = nil,
        quantityIncrement: Double? = nil,
        groupID: UUID? = nil,
        sortOrder: Int,
        createdAt: Date
    ) {
        self.name = name
        self.iconName = iconName
        self.colorName = colorName
        self.kindRaw = kindRaw
        self.scheduleRaw = scheduleRaw
        self.weekdays = weekdays
        self.timesPerWeek = timesPerWeek
        self.quantityTarget = quantityTarget
        self.quantityUnit = quantityUnit
        self.quantityIncrement = quantityIncrement
        self.groupID = groupID
        self.sortOrder = sortOrder
        self.createdAt = createdAt
    }
}

nonisolated struct RoutineStepPayload: Codable, Equatable, Sendable {
    let habitID: UUID
    let title: String
    let sortOrder: Int
    let createdAt: Date

    init(habitID: UUID, title: String, sortOrder: Int, createdAt: Date) {
        self.habitID = habitID
        self.title = title
        self.sortOrder = sortOrder
        self.createdAt = createdAt
    }
}

nonisolated struct HabitCheckInPayload: Codable, Equatable, Sendable {
    let habitID: UUID
    let dayKey: String
    let stateRaw: String
    let value: Double?
    let note: String?
    let createdAt: Date

    init(
        habitID: UUID,
        dayKey: String,
        stateRaw: String,
        value: Double? = nil,
        note: String? = nil,
        createdAt: Date
    ) {
        self.habitID = habitID
        self.dayKey = dayKey
        self.stateRaw = stateRaw
        self.value = value
        self.note = note
        self.createdAt = createdAt
    }
}

/// Note: `HabitoSchemaV1.RoutineStepCheckIn` has no `createdAt` field.
nonisolated struct RoutineStepCheckInPayload: Codable, Equatable, Sendable {
    let habitID: UUID
    let stepID: UUID
    let dayKey: String
    let done: Bool

    init(habitID: UUID, stepID: UUID, dayKey: String, done: Bool) {
        self.habitID = habitID
        self.stepID = stepID
        self.dayKey = dayKey
        self.done = done
    }
}

nonisolated struct CustomFoodPayload: Codable, Equatable, Sendable {
    let name: String
    let brand: String?
    let servingName: String
    let servingGrams: Double
    let kcal: Double
    let protein: Double
    let carbs: Double
    let fat: Double

    init(
        name: String,
        brand: String? = nil,
        servingName: String,
        servingGrams: Double,
        kcal: Double,
        protein: Double,
        carbs: Double,
        fat: Double
    ) {
        self.name = name
        self.brand = brand
        self.servingName = servingName
        self.servingGrams = servingGrams
        self.kcal = kcal
        self.protein = protein
        self.carbs = carbs
        self.fat = fat
    }
}

nonisolated struct FoodEntryPayload: Codable, Equatable, Sendable {
    let dayKey: String
    let mealRaw: String
    let name: String
    let sourceRaw: String
    let sourceRef: String?
    let grams: Double
    let quantityText: String
    let kcal: Double
    let protein: Double
    let carbs: Double
    let fat: Double
    let loggedAt: Date

    init(
        dayKey: String,
        mealRaw: String,
        name: String,
        sourceRaw: String,
        sourceRef: String? = nil,
        grams: Double,
        quantityText: String,
        kcal: Double,
        protein: Double,
        carbs: Double,
        fat: Double,
        loggedAt: Date
    ) {
        self.dayKey = dayKey
        self.mealRaw = mealRaw
        self.name = name
        self.sourceRaw = sourceRaw
        self.sourceRef = sourceRef
        self.grams = grams
        self.quantityText = quantityText
        self.kcal = kcal
        self.protein = protein
        self.carbs = carbs
        self.fat = fat
        self.loggedAt = loggedAt
    }
}

nonisolated struct FoodGoalPayload: Codable, Equatable, Sendable {
    let kcal: Double?
    let protein: Double?
    let carbs: Double?
    let fat: Double?

    init(kcal: Double? = nil, protein: Double? = nil, carbs: Double? = nil, fat: Double? = nil) {
        self.kcal = kcal
        self.protein = protein
        self.carbs = carbs
        self.fat = fat
    }
}

nonisolated struct BodyMetricPayload: Codable, Equatable, Sendable {
    let kindRaw: String
    let dayKey: String
    let value: Double

    init(kindRaw: String, dayKey: String, value: Double) {
        self.kindRaw = kindRaw
        self.dayKey = dayKey
        self.value = value
    }
}

nonisolated struct BodyGoalPayload: Codable, Equatable, Sendable {
    let waterMl: Double?

    init(waterMl: Double? = nil) {
        self.waterMl = waterMl
    }
}

nonisolated struct WorkoutPayload: Codable, Equatable, Sendable {
    let typeRaw: String
    let startedAt: Date
    let durationMinutes: Int
    let intensityRaw: String
    let distanceKm: Double?
    let calories: Double?
    let notes: String?

    init(
        typeRaw: String,
        startedAt: Date,
        durationMinutes: Int,
        intensityRaw: String,
        distanceKm: Double? = nil,
        calories: Double? = nil,
        notes: String? = nil
    ) {
        self.typeRaw = typeRaw
        self.startedAt = startedAt
        self.durationMinutes = durationMinutes
        self.intensityRaw = intensityRaw
        self.distanceKm = distanceKm
        self.calories = calories
        self.notes = notes
    }
}

nonisolated struct CycleDayPayload: Codable, Equatable, Sendable {
    let dayKey: String
    let flowRaw: String
    let symptoms: [String]
    let note: String?

    init(
        dayKey: String,
        flowRaw: String,
        symptoms: [String] = [],
        note: String? = nil
    ) {
        self.dayKey = dayKey
        self.flowRaw = flowRaw
        self.symptoms = symptoms
        self.note = note
    }
}

nonisolated struct MedicationPayload: Codable, Equatable, Sendable {
    let name: String
    let doseAmount: Double
    let doseUnitRaw: String
    let scheduleRaw: String
    let weekdays: [Int]
    let timeMinutes: [Int]
    let notes: String?
    let isActive: Bool
    let pausedAt: Date?
    let pausedPeriods: [PausedPeriod]
    let createdAt: Date

    private enum CodingKeys: String, CodingKey {
        case name
        case doseAmount
        case doseUnitRaw
        case scheduleRaw
        case weekdays
        case timeMinutes
        case notes
        case isActive
        case pausedAt
        case pausedPeriods
        case createdAt
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        self.init(
            name: try container.decode(String.self, forKey: .name),
            doseAmount: try container.decode(Double.self, forKey: .doseAmount),
            doseUnitRaw: try container.decode(String.self, forKey: .doseUnitRaw),
            scheduleRaw: try container.decode(String.self, forKey: .scheduleRaw),
            weekdays: try container.decode([Int].self, forKey: .weekdays),
            timeMinutes: try container.decode([Int].self, forKey: .timeMinutes),
            notes: try container.decodeIfPresent(String.self, forKey: .notes),
            isActive: try container.decode(Bool.self, forKey: .isActive),
            pausedAt: try container.decodeIfPresent(Date.self, forKey: .pausedAt),
            pausedPeriods: try container.decodeIfPresent([PausedPeriod].self, forKey: .pausedPeriods) ?? [],
            createdAt: try container.decode(Date.self, forKey: .createdAt)
        )
    }

    init(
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
        createdAt: Date
    ) {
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
    }
}

nonisolated struct MedicationDosePayload: Codable, Equatable, Sendable {
    let medicationID: UUID
    let dayKey: String
    let timeMinutes: Int
    let stateRaw: String
    let reasonRaw: String?
    let note: String?

    init(
        medicationID: UUID,
        dayKey: String,
        timeMinutes: Int,
        stateRaw: String,
        reasonRaw: String? = nil,
        note: String? = nil
    ) {
        self.medicationID = medicationID
        self.dayKey = dayKey
        self.timeMinutes = timeMinutes
        self.stateRaw = stateRaw
        self.reasonRaw = reasonRaw
        self.note = note
    }
}

nonisolated struct JournalEntryPayload: Codable, Equatable, Sendable {
    let dayKey: String
    let bodyMarkdown: String
    let tagIDs: [UUID]
    let createdAt: Date

    init(
        dayKey: String,
        bodyMarkdown: String = "",
        tagIDs: [UUID] = [],
        createdAt: Date
    ) {
        self.dayKey = dayKey
        self.bodyMarkdown = bodyMarkdown
        self.tagIDs = tagIDs
        self.createdAt = createdAt
    }
}

nonisolated struct JournalTagPayload: Codable, Equatable, Sendable {
    let name: String
    let normalizedName: String
    let createdAt: Date

    init(name: String, normalizedName: String, createdAt: Date) {
        self.name = name
        self.normalizedName = normalizedName
        self.createdAt = createdAt
    }
}

/// Medication & journal payload errors surfaced when a payload names an unknown enum case.
nonisolated enum Inc6PayloadError: Error, Equatable, Sendable, LocalizedError {
    case invalidDayKey
    case invalidDoseUnit
    case invalidSchedule
    case invalidDoseState
    case invalidSkipReason
    case invalidPausedPeriods

    var errorDescription: String? {
        switch self {
        case .invalidDayKey:
            "Date is not valid."
        case .invalidDoseUnit:
            "Medication dose unit is not valid."
        case .invalidSchedule:
            "Medication schedule is not valid."
        case .invalidDoseState:
            "Medication dose state is not valid."
        case .invalidSkipReason:
            "Medication skip reason is not valid."
        case .invalidPausedPeriods:
            "Medication paused periods are not valid."
        }
    }
}

/// Diet payload errors surfaced when a payload names an unknown enum case.
nonisolated enum DietPayloadError: Error, Equatable, Sendable, LocalizedError {
    case invalidDayKey
    case invalidMealType
    case invalidFoodSource

    var errorDescription: String? {
        switch self {
        case .invalidDayKey:
            "Date is not valid."
        case .invalidMealType:
            "Meal must be breakfast, lunch, dinner, or snacks."
        case .invalidFoodSource:
            "Food source must be IFCT, Open Food Facts, or custom."
        }
    }
}

/// Body, workout, and cycle payload errors surfaced when a payload names an unknown enum case.
nonisolated enum BodyPayloadError: Error, Equatable, Sendable, LocalizedError {
    case invalidDayKey
    case invalidMetricKind
    case invalidWorkoutType
    case invalidWorkoutIntensity
    case invalidCycleFlow
    case invalidCycleSymptom

    var errorDescription: String? {
        switch self {
        case .invalidDayKey:
            "Date is not valid."
        case .invalidMetricKind:
            "Metric kind must be weight, water, sleep, or mood."
        case .invalidWorkoutType:
            "Workout type is not valid."
        case .invalidWorkoutIntensity:
            "Workout intensity must be easy, moderate, or hard."
        case .invalidCycleFlow:
            "Cycle flow must be light, medium, or heavy."
        case .invalidCycleSymptom:
            "Cycle symptom is not valid."
        }
    }
}

// MARK: - Diet Payload Validation

nonisolated extension CustomFoodPayload {
    /// Validates and normalizes with `DietValidator`, matching what local writes store.
    func validated() throws -> CustomFoodPayload {
        let draft = try DietValidator.validateCustomFood(
            CustomFoodDraft(
                name: name,
                brand: brand,
                servingName: servingName,
                servingGrams: servingGrams,
                kcal: kcal,
                protein: protein,
                carbs: carbs,
                fat: fat
            )
        )
        return CustomFoodPayload(
            name: draft.name,
            brand: draft.brand,
            servingName: draft.servingName,
            servingGrams: draft.servingGrams,
            kcal: draft.kcal,
            protein: draft.protein,
            carbs: draft.carbs,
            fat: draft.fat
        )
    }
}

nonisolated extension FoodEntryPayload {
    /// Validates and normalizes with `DietValidator`, matching what local writes store.
    func validated() throws -> FoodEntryPayload {
        guard DayKey(rawValue: dayKey) != nil else {
            throw DietPayloadError.invalidDayKey
        }
        guard let meal = MealType(rawValue: mealRaw) else {
            throw DietPayloadError.invalidMealType
        }
        guard let source = FoodSource(rawValue: sourceRaw) else {
            throw DietPayloadError.invalidFoodSource
        }
        let draft = try DietValidator.validateFoodEntry(
            FoodEntryDraft(
                meal: meal,
                name: name,
                source: source,
                sourceRef: sourceRef,
                grams: grams,
                quantityText: quantityText,
                nutrition: NutritionTotals(kcal: kcal, protein: protein, carbs: carbs, fat: fat)
            )
        )
        return FoodEntryPayload(
            dayKey: dayKey,
            mealRaw: draft.meal.rawValue,
            name: draft.name,
            sourceRaw: draft.source.rawValue,
            sourceRef: draft.sourceRef,
            grams: draft.grams,
            quantityText: draft.quantityText,
            kcal: draft.nutrition.kcal,
            protein: draft.nutrition.protein,
            carbs: draft.nutrition.carbs,
            fat: draft.nutrition.fat,
            loggedAt: loggedAt
        )
    }
}

nonisolated extension FoodGoalPayload {
    /// Validates with `DietValidator`.
    func validated() throws -> FoodGoalPayload {
        let draft = try DietValidator.validateGoal(
            FoodGoalDraft(kcal: kcal, protein: protein, carbs: carbs, fat: fat)
        )
        return FoodGoalPayload(kcal: draft.kcal, protein: draft.protein, carbs: draft.carbs, fat: draft.fat)
    }
}

// MARK: - Medication & Journal Payload Validation

nonisolated extension MedicationPayload {
    /// Validates and normalizes with `MedicationValidator`, matching what local writes store.
    func validated() throws -> MedicationPayload {
        guard let doseUnit = MedicationDoseUnit(rawValue: doseUnitRaw) else {
            throw Inc6PayloadError.invalidDoseUnit
        }
        guard let schedule = MedicationSchedule(rawValue: scheduleRaw) else {
            throw Inc6PayloadError.invalidSchedule
        }
        let draft = try MedicationValidator.validate(
            MedicationDraft(
                name: name,
                doseAmount: doseAmount,
                doseUnit: doseUnit,
                schedule: schedule,
                weekdays: weekdays,
                timeMinutes: timeMinutes,
                notes: notes
            )
        )
        guard pausedPeriods.count <= 400,
              pausedPeriods.allSatisfy({ $0.start <= $0.end }) else {
            throw Inc6PayloadError.invalidPausedPeriods
        }
        return MedicationPayload(
            name: draft.name,
            doseAmount: draft.doseAmount,
            doseUnitRaw: draft.doseUnit.rawValue,
            scheduleRaw: draft.schedule.rawValue,
            weekdays: draft.weekdays,
            timeMinutes: draft.timeMinutes,
            notes: draft.notes,
            isActive: isActive,
            pausedAt: pausedAt,
            pausedPeriods: pausedPeriods,
            createdAt: createdAt
        )
    }
}

nonisolated extension MedicationDosePayload {
    /// Validates and normalizes with `MedicationValidator`, matching what local writes store.
    func validated() throws -> MedicationDosePayload {
        guard DayKey(rawValue: dayKey) != nil else {
            throw Inc6PayloadError.invalidDayKey
        }
        guard let state = MedicationDoseState(rawValue: stateRaw) else {
            throw Inc6PayloadError.invalidDoseState
        }
        let parsedReason: MedicationSkipReason?
        if let reasonRaw {
            guard let reason = MedicationSkipReason(rawValue: reasonRaw) else {
                throw Inc6PayloadError.invalidSkipReason
            }
            parsedReason = reason
        } else {
            parsedReason = nil
        }
        let validatedTime = try MedicationValidator.validateTimeMinutes(timeMinutes)
        let validatedNote = try MedicationValidator.validateOptionalDoseNote(note)
        let normalizedReason = state == .taken ? nil : parsedReason
        return MedicationDosePayload(
            medicationID: medicationID,
            dayKey: dayKey,
            timeMinutes: validatedTime,
            stateRaw: state.rawValue,
            reasonRaw: normalizedReason?.rawValue,
            note: validatedNote
        )
    }
}

nonisolated extension JournalEntryPayload {
    /// Validates and normalizes with `JournalValidator`, matching what local writes store.
    func validated() throws -> JournalEntryPayload {
        guard DayKey(rawValue: dayKey) != nil else {
            throw Inc6PayloadError.invalidDayKey
        }
        let validatedBody = try JournalValidator.validateBody(bodyMarkdown)
        return JournalEntryPayload(
            dayKey: dayKey,
            bodyMarkdown: validatedBody,
            tagIDs: tagIDs,
            createdAt: createdAt
        )
    }
}

nonisolated extension JournalTagPayload {
    /// Validates and normalizes with `JournalValidator`, matching what local writes store.
    func validated() throws -> JournalTagPayload {
        let validated = try JournalValidator.validateTagName(name)
        return JournalTagPayload(name: validated.name, normalizedName: validated.normalized, createdAt: createdAt)
    }
}

// MARK: - Body, Workout & Cycle Payload Validation

nonisolated extension BodyMetricPayload {
    /// Validates with `BodyValidator`, matching what local writes store.
    func validated() throws -> BodyMetricPayload {
        guard DayKey(rawValue: dayKey) != nil else {
            throw BodyPayloadError.invalidDayKey
        }
        guard let kind = BodyMetricKind(rawValue: kindRaw) else {
            throw BodyPayloadError.invalidMetricKind
        }
        let validatedValue = try BodyValidator.validateMetric(kind: kind, value: value)
        return BodyMetricPayload(kindRaw: kind.rawValue, dayKey: dayKey, value: validatedValue)
    }
}

nonisolated extension BodyGoalPayload {
    /// Validates with `BodyValidator`.
    func validated() throws -> BodyGoalPayload {
        if let waterMl {
            let validatedWater = try BodyValidator.validateWaterGoal(waterMl)
            return BodyGoalPayload(waterMl: validatedWater)
        }
        return BodyGoalPayload(waterMl: nil)
    }
}

nonisolated extension WorkoutPayload {
    /// Validates and normalizes with `WorkoutValidator`, matching what local writes store.
    func validated(now: Date = .distantFuture) throws -> WorkoutPayload {
        guard let type = WorkoutType(rawValue: typeRaw) else {
            throw BodyPayloadError.invalidWorkoutType
        }
        guard let intensity = WorkoutIntensity(rawValue: intensityRaw) else {
            throw BodyPayloadError.invalidWorkoutIntensity
        }
        let draft = try WorkoutValidator.validate(
            WorkoutDraft(
                type: type,
                startedAt: startedAt,
                durationMinutes: durationMinutes,
                intensity: intensity,
                distanceKm: distanceKm,
                calories: calories,
                notes: notes
            ),
            now: now
        )
        return WorkoutPayload(
            typeRaw: draft.type.rawValue,
            startedAt: draft.startedAt,
            durationMinutes: draft.durationMinutes,
            intensityRaw: draft.intensity.rawValue,
            distanceKm: draft.distanceKm,
            calories: draft.calories,
            notes: draft.notes
        )
    }
}

nonisolated extension CycleDayPayload {
    /// Validates and normalizes with `CycleValidator`, matching what local writes store.
    func validated() throws -> CycleDayPayload {
        guard DayKey(rawValue: dayKey) != nil else {
            throw BodyPayloadError.invalidDayKey
        }
        guard let flow = CycleFlow(rawValue: flowRaw) else {
            throw BodyPayloadError.invalidCycleFlow
        }
        var parsedSymptoms: [CycleSymptom] = []
        parsedSymptoms.reserveCapacity(symptoms.count)
        for rawSymptom in symptoms {
            guard let symptom = CycleSymptom(rawValue: rawSymptom) else {
                throw BodyPayloadError.invalidCycleSymptom
            }
            parsedSymptoms.append(symptom)
        }
        let normalizedSymptoms = CycleValidator.normalizeSymptoms(parsedSymptoms)
        let validatedNote = try CycleValidator.validateNote(note)
        return CycleDayPayload(
            dayKey: dayKey,
            flowRaw: flow.rawValue,
            symptoms: normalizedSymptoms,
            note: validatedNote
        )
    }
}

// MARK: - Unified Payload & Envelope

nonisolated enum SyncRecordPayload: Equatable, Sendable {
    case habitGroup(HabitGroupPayload)
    case habit(HabitPayload)
    case routineStep(RoutineStepPayload)
    case habitCheckIn(HabitCheckInPayload)
    case routineStepCheckIn(RoutineStepCheckInPayload)
    case customFood(CustomFoodPayload)
    case foodEntry(FoodEntryPayload)
    case foodGoal(FoodGoalPayload)
    case bodyMetric(BodyMetricPayload)
    case bodyGoal(BodyGoalPayload)
    case workout(WorkoutPayload)
    case cycleDay(CycleDayPayload)
    case medication(MedicationPayload)
    case medicationDose(MedicationDosePayload)
    case journalEntry(JournalEntryPayload)
    case journalTag(JournalTagPayload)

    var collection: SyncCollection {
        switch self {
        case .habitGroup: .habitGroups
        case .habit: .habits
        case .routineStep: .routineSteps
        case .habitCheckIn: .habitCheckIns
        case .routineStepCheckIn: .routineStepCheckIns
        case .customFood: .customFoods
        case .foodEntry: .foodEntries
        case .foodGoal: .foodGoals
        case .bodyMetric: .bodyMetrics
        case .bodyGoal: .bodyGoals
        case .workout: .workouts
        case .cycleDay: .cycleDays
        case .medication: .medications
        case .medicationDose: .medicationDoses
        case .journalEntry: .journalEntries
        case .journalTag: .journalTags
        }
    }

    func encode(to encoder: Encoder) throws {
        switch self {
        case .habitGroup(let payload): try payload.encode(to: encoder)
        case .habit(let payload): try payload.encode(to: encoder)
        case .routineStep(let payload): try payload.encode(to: encoder)
        case .habitCheckIn(let payload): try payload.encode(to: encoder)
        case .routineStepCheckIn(let payload): try payload.encode(to: encoder)
        case .customFood(let payload): try payload.encode(to: encoder)
        case .foodEntry(let payload): try payload.encode(to: encoder)
        case .foodGoal(let payload): try payload.encode(to: encoder)
        case .bodyMetric(let payload): try payload.encode(to: encoder)
        case .bodyGoal(let payload): try payload.encode(to: encoder)
        case .workout(let payload): try payload.encode(to: encoder)
        case .cycleDay(let payload): try payload.encode(to: encoder)
        case .medication(let payload): try payload.encode(to: encoder)
        case .medicationDose(let payload): try payload.encode(to: encoder)
        case .journalEntry(let payload): try payload.encode(to: encoder)
        case .journalTag(let payload): try payload.encode(to: encoder)
        }
    }

    static func decode(collection: SyncCollection, from decoder: Decoder) throws -> SyncRecordPayload {
        switch collection {
        case .habitGroups:
            .habitGroup(try HabitGroupPayload(from: decoder))
        case .habits:
            .habit(try HabitPayload(from: decoder))
        case .routineSteps:
            .routineStep(try RoutineStepPayload(from: decoder))
        case .habitCheckIns:
            .habitCheckIn(try HabitCheckInPayload(from: decoder))
        case .routineStepCheckIns:
            .routineStepCheckIn(try RoutineStepCheckInPayload(from: decoder))
        case .customFoods:
            .customFood(try CustomFoodPayload(from: decoder))
        case .foodEntries:
            .foodEntry(try FoodEntryPayload(from: decoder))
        case .foodGoals:
            .foodGoal(try FoodGoalPayload(from: decoder))
        case .bodyMetrics:
            .bodyMetric(try BodyMetricPayload(from: decoder))
        case .bodyGoals:
            .bodyGoal(try BodyGoalPayload(from: decoder))
        case .workouts:
            .workout(try WorkoutPayload(from: decoder))
        case .cycleDays:
            .cycleDay(try CycleDayPayload(from: decoder))
        case .medications:
            .medication(try MedicationPayload(from: decoder))
        case .medicationDoses:
            .medicationDose(try MedicationDosePayload(from: decoder))
        case .journalEntries:
            .journalEntry(try JournalEntryPayload(from: decoder))
        case .journalTags:
            .journalTag(try JournalTagPayload(from: decoder))
        }
    }

    /// Validates diet, body, workout, cycle, medication, and journal payloads before they are applied to the local store.
    func validatedForApply() throws -> SyncRecordPayload {
        switch self {
        case .habitGroup, .habit, .routineStep, .habitCheckIn, .routineStepCheckIn:
            return self
        case .customFood(let payload):
            return .customFood(try payload.validated())
        case .foodEntry(let payload):
            return .foodEntry(try payload.validated())
        case .foodGoal(let payload):
            return .foodGoal(try payload.validated())
        case .bodyMetric(let payload):
            return .bodyMetric(try payload.validated())
        case .bodyGoal(let payload):
            return .bodyGoal(try payload.validated())
        case .workout(let payload):
            return .workout(try payload.validated())
        case .cycleDay(let payload):
            return .cycleDay(try payload.validated())
        case .medication(let payload):
            return .medication(try payload.validated())
        case .medicationDose(let payload):
            return .medicationDose(try payload.validated())
        case .journalEntry(let payload):
            return .journalEntry(try payload.validated())
        case .journalTag(let payload):
            return .journalTag(try payload.validated())
        }
    }
}

/// Wire envelope mirroring `public.records` (ADR 0004).
nonisolated struct SyncRecordEnvelope: Codable, Equatable, Sendable {
    let collection: SyncCollection
    let id: UUID
    let data: SyncRecordPayload
    let updatedAt: Date
    let deviceID: String
    let deletedAt: Date?
    let serverSeq: Int64?

    private enum CodingKeys: String, CodingKey {
        case collection
        case id
        case data
        case updatedAt
        case deviceID
        case deletedAt
        case serverSeq
    }

    init(
        collection: SyncCollection,
        id: UUID,
        data: SyncRecordPayload,
        updatedAt: Date,
        deviceID: String,
        deletedAt: Date? = nil,
        serverSeq: Int64? = nil
    ) {
        self.collection = collection
        self.id = id
        self.data = data
        self.updatedAt = updatedAt
        self.deviceID = deviceID
        self.deletedAt = deletedAt
        self.serverSeq = serverSeq
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        let collection = try container.decode(SyncCollection.self, forKey: .collection)
        let id = try container.decode(UUID.self, forKey: .id)
        let dataDecoder = try container.superDecoder(forKey: .data)
        let data = try SyncRecordPayload.decode(collection: collection, from: dataDecoder)
        let updatedAt = try container.decode(Date.self, forKey: .updatedAt)
        let deviceID = try container.decode(String.self, forKey: .deviceID)
        let deletedAt = try container.decodeIfPresent(Date.self, forKey: .deletedAt)
        let serverSeq = try container.decodeIfPresent(Int64.self, forKey: .serverSeq)

        self.collection = collection
        self.id = id
        self.data = data
        self.updatedAt = updatedAt
        self.deviceID = deviceID
        self.deletedAt = deletedAt
        self.serverSeq = serverSeq
    }

    func encode(to encoder: Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(collection, forKey: .collection)
        try container.encode(id, forKey: .id)
        try data.encode(to: container.superEncoder(forKey: .data))
        try container.encode(updatedAt, forKey: .updatedAt)
        try container.encode(deviceID, forKey: .deviceID)
        try container.encodeIfPresent(deletedAt, forKey: .deletedAt)
        try container.encodeIfPresent(serverSeq, forKey: .serverSeq)
    }
}

// MARK: - HabitoSchemaV1 Converters

nonisolated extension HabitGroupPayload {
    init(model: HabitGroup) {
        self.init(
            name: model.name,
            sortOrder: model.sortOrder,
            createdAt: model.createdAt
        )
    }

    func toModel(
        id: UUID,
        updatedAt: Date,
        deletedAt: Date? = nil,
        isDirty: Bool,
        modifiedByDeviceID: String
    ) -> HabitGroup {
        HabitGroup(
            id: id,
            name: name,
            sortOrder: sortOrder,
            createdAt: createdAt,
            updatedAt: updatedAt,
            deletedAt: deletedAt,
            isDirty: isDirty,
            modifiedByDeviceID: modifiedByDeviceID
        )
    }

    func apply(
        to model: HabitGroup,
        updatedAt: Date,
        deletedAt: Date?,
        isDirty: Bool,
        modifiedByDeviceID: String
    ) {
        model.name = name
        model.sortOrder = sortOrder
        model.createdAt = createdAt
        model.updatedAt = updatedAt
        model.deletedAt = deletedAt
        model.isDirty = isDirty
        model.modifiedByDeviceID = modifiedByDeviceID
    }
}

nonisolated extension HabitPayload {
    init(model: Habit) {
        self.init(
            name: model.name,
            iconName: model.iconName,
            colorName: model.colorName,
            kindRaw: model.kindRaw,
            scheduleRaw: model.scheduleRaw,
            weekdays: model.weekdays,
            timesPerWeek: model.timesPerWeek,
            quantityTarget: model.quantityTarget,
            quantityUnit: model.quantityUnit,
            quantityIncrement: model.quantityIncrement,
            groupID: model.groupID,
            sortOrder: model.sortOrder,
            createdAt: model.createdAt
        )
    }

    func toModel(
        id: UUID,
        updatedAt: Date,
        deletedAt: Date? = nil,
        isDirty: Bool,
        modifiedByDeviceID: String
    ) -> Habit {
        Habit(
            id: id,
            name: name,
            iconName: iconName,
            colorName: colorName,
            kindRaw: kindRaw,
            scheduleRaw: scheduleRaw,
            weekdays: weekdays,
            timesPerWeek: timesPerWeek,
            quantityTarget: quantityTarget,
            quantityUnit: quantityUnit,
            quantityIncrement: quantityIncrement,
            groupID: groupID,
            sortOrder: sortOrder,
            createdAt: createdAt,
            updatedAt: updatedAt,
            deletedAt: deletedAt,
            isDirty: isDirty,
            modifiedByDeviceID: modifiedByDeviceID
        )
    }

    func apply(
        to model: Habit,
        updatedAt: Date,
        deletedAt: Date?,
        isDirty: Bool,
        modifiedByDeviceID: String
    ) {
        model.name = name
        model.iconName = iconName
        model.colorName = colorName
        model.kindRaw = kindRaw
        model.scheduleRaw = scheduleRaw
        model.weekdays = weekdays
        model.timesPerWeek = timesPerWeek
        model.quantityTarget = quantityTarget
        model.quantityUnit = quantityUnit
        model.quantityIncrement = quantityIncrement
        model.groupID = groupID
        model.sortOrder = sortOrder
        model.createdAt = createdAt
        model.updatedAt = updatedAt
        model.deletedAt = deletedAt
        model.isDirty = isDirty
        model.modifiedByDeviceID = modifiedByDeviceID
    }
}

nonisolated extension RoutineStepPayload {
    init(model: RoutineStep) {
        self.init(
            habitID: model.habitID,
            title: model.title,
            sortOrder: model.sortOrder,
            createdAt: model.createdAt
        )
    }

    func toModel(
        id: UUID,
        updatedAt: Date,
        deletedAt: Date? = nil,
        isDirty: Bool,
        modifiedByDeviceID: String
    ) -> RoutineStep {
        RoutineStep(
            id: id,
            habitID: habitID,
            title: title,
            sortOrder: sortOrder,
            createdAt: createdAt,
            updatedAt: updatedAt,
            deletedAt: deletedAt,
            isDirty: isDirty,
            modifiedByDeviceID: modifiedByDeviceID
        )
    }

    func apply(
        to model: RoutineStep,
        updatedAt: Date,
        deletedAt: Date?,
        isDirty: Bool,
        modifiedByDeviceID: String
    ) {
        model.habitID = habitID
        model.title = title
        model.sortOrder = sortOrder
        model.createdAt = createdAt
        model.updatedAt = updatedAt
        model.deletedAt = deletedAt
        model.isDirty = isDirty
        model.modifiedByDeviceID = modifiedByDeviceID
    }
}

nonisolated extension HabitCheckInPayload {
    init(model: HabitCheckIn) {
        self.init(
            habitID: model.habitID,
            dayKey: model.dayKey,
            stateRaw: model.stateRaw,
            value: model.value,
            note: model.note,
            createdAt: model.createdAt
        )
    }

    func toModel(
        id: UUID,
        updatedAt: Date,
        deletedAt: Date? = nil,
        isDirty: Bool,
        modifiedByDeviceID: String
    ) -> HabitCheckIn {
        HabitCheckIn(
            id: id,
            habitID: habitID,
            dayKey: dayKey,
            stateRaw: stateRaw,
            value: value,
            note: note,
            createdAt: createdAt,
            updatedAt: updatedAt,
            deletedAt: deletedAt,
            isDirty: isDirty,
            modifiedByDeviceID: modifiedByDeviceID
        )
    }

    func apply(
        to model: HabitCheckIn,
        updatedAt: Date,
        deletedAt: Date?,
        isDirty: Bool,
        modifiedByDeviceID: String
    ) {
        model.habitID = habitID
        model.dayKey = dayKey
        model.stateRaw = stateRaw
        model.value = value
        model.note = note
        model.createdAt = createdAt
        model.updatedAt = updatedAt
        model.deletedAt = deletedAt
        model.isDirty = isDirty
        model.modifiedByDeviceID = modifiedByDeviceID
    }
}

nonisolated extension RoutineStepCheckInPayload {
    init(model: RoutineStepCheckIn) {
        self.init(
            habitID: model.habitID,
            stepID: model.stepID,
            dayKey: model.dayKey,
            done: model.done
        )
    }

    func toModel(
        id: UUID,
        updatedAt: Date,
        deletedAt: Date? = nil,
        isDirty: Bool,
        modifiedByDeviceID: String
    ) -> RoutineStepCheckIn {
        RoutineStepCheckIn(
            id: id,
            habitID: habitID,
            stepID: stepID,
            dayKey: dayKey,
            done: done,
            updatedAt: updatedAt,
            deletedAt: deletedAt,
            isDirty: isDirty,
            modifiedByDeviceID: modifiedByDeviceID
        )
    }

    func apply(
        to model: RoutineStepCheckIn,
        updatedAt: Date,
        deletedAt: Date?,
        isDirty: Bool,
        modifiedByDeviceID: String
    ) {
        model.habitID = habitID
        model.stepID = stepID
        model.dayKey = dayKey
        model.done = done
        model.updatedAt = updatedAt
        model.deletedAt = deletedAt
        model.isDirty = isDirty
        model.modifiedByDeviceID = modifiedByDeviceID
    }
}

nonisolated extension CustomFoodPayload {
    init(model: CustomFood) {
        self.init(
            name: model.name,
            brand: model.brand,
            servingName: model.servingName,
            servingGrams: model.servingGrams,
            kcal: model.kcal,
            protein: model.protein,
            carbs: model.carbs,
            fat: model.fat
        )
    }

    func toModel(
        id: UUID,
        updatedAt: Date,
        deletedAt: Date? = nil,
        isDirty: Bool,
        modifiedByDeviceID: String
    ) -> CustomFood {
        CustomFood(
            id: id,
            name: name,
            brand: brand,
            servingName: servingName,
            servingGrams: servingGrams,
            kcal: kcal,
            protein: protein,
            carbs: carbs,
            fat: fat,
            updatedAt: updatedAt,
            deletedAt: deletedAt,
            isDirty: isDirty,
            modifiedByDeviceID: modifiedByDeviceID
        )
    }

    func apply(
        to model: CustomFood,
        updatedAt: Date,
        deletedAt: Date?,
        isDirty: Bool,
        modifiedByDeviceID: String
    ) {
        model.name = name
        model.brand = brand
        model.servingName = servingName
        model.servingGrams = servingGrams
        model.kcal = kcal
        model.protein = protein
        model.carbs = carbs
        model.fat = fat
        model.updatedAt = updatedAt
        model.deletedAt = deletedAt
        model.isDirty = isDirty
        model.modifiedByDeviceID = modifiedByDeviceID
    }
}

nonisolated extension FoodEntryPayload {
    init(model: FoodEntry) {
        self.init(
            dayKey: model.dayKey,
            mealRaw: model.mealRaw,
            name: model.name,
            sourceRaw: model.sourceRaw,
            sourceRef: model.sourceRef,
            grams: model.grams,
            quantityText: model.quantityText,
            kcal: model.kcal,
            protein: model.protein,
            carbs: model.carbs,
            fat: model.fat,
            loggedAt: model.loggedAt
        )
    }

    func toModel(
        id: UUID,
        updatedAt: Date,
        deletedAt: Date? = nil,
        isDirty: Bool,
        modifiedByDeviceID: String
    ) -> FoodEntry {
        FoodEntry(
            id: id,
            dayKey: dayKey,
            mealRaw: mealRaw,
            name: name,
            sourceRaw: sourceRaw,
            sourceRef: sourceRef,
            grams: grams,
            quantityText: quantityText,
            kcal: kcal,
            protein: protein,
            carbs: carbs,
            fat: fat,
            loggedAt: loggedAt,
            updatedAt: updatedAt,
            deletedAt: deletedAt,
            isDirty: isDirty,
            modifiedByDeviceID: modifiedByDeviceID
        )
    }

    func apply(
        to model: FoodEntry,
        updatedAt: Date,
        deletedAt: Date?,
        isDirty: Bool,
        modifiedByDeviceID: String
    ) {
        model.dayKey = dayKey
        model.mealRaw = mealRaw
        model.name = name
        model.sourceRaw = sourceRaw
        model.sourceRef = sourceRef
        model.grams = grams
        model.quantityText = quantityText
        model.kcal = kcal
        model.protein = protein
        model.carbs = carbs
        model.fat = fat
        model.loggedAt = loggedAt
        model.updatedAt = updatedAt
        model.deletedAt = deletedAt
        model.isDirty = isDirty
        model.modifiedByDeviceID = modifiedByDeviceID
    }
}

nonisolated extension FoodGoalPayload {
    init(model: FoodGoal) {
        self.init(
            kcal: model.kcal,
            protein: model.protein,
            carbs: model.carbs,
            fat: model.fat
        )
    }

    func toModel(
        id: UUID,
        updatedAt: Date,
        deletedAt: Date? = nil,
        isDirty: Bool,
        modifiedByDeviceID: String
    ) -> FoodGoal {
        FoodGoal(
            id: id,
            kcal: kcal,
            protein: protein,
            carbs: carbs,
            fat: fat,
            updatedAt: updatedAt,
            deletedAt: deletedAt,
            isDirty: isDirty,
            modifiedByDeviceID: modifiedByDeviceID
        )
    }

    func apply(
        to model: FoodGoal,
        updatedAt: Date,
        deletedAt: Date?,
        isDirty: Bool,
        modifiedByDeviceID: String
    ) {
        model.kcal = kcal
        model.protein = protein
        model.carbs = carbs
        model.fat = fat
        model.updatedAt = updatedAt
        model.deletedAt = deletedAt
        model.isDirty = isDirty
        model.modifiedByDeviceID = modifiedByDeviceID
    }
}

nonisolated extension BodyMetricPayload {
    init(model: BodyMetric) {
        self.init(
            kindRaw: model.kindRaw,
            dayKey: model.dayKey,
            value: model.value
        )
    }

    func toModel(
        id: UUID,
        updatedAt: Date,
        deletedAt: Date? = nil,
        isDirty: Bool,
        modifiedByDeviceID: String
    ) -> BodyMetric {
        BodyMetric(
            id: id,
            kindRaw: kindRaw,
            dayKey: dayKey,
            value: value,
            updatedAt: updatedAt,
            deletedAt: deletedAt,
            isDirty: isDirty,
            modifiedByDeviceID: modifiedByDeviceID
        )
    }

    func apply(
        to model: BodyMetric,
        updatedAt: Date,
        deletedAt: Date?,
        isDirty: Bool,
        modifiedByDeviceID: String
    ) {
        model.kindRaw = kindRaw
        model.dayKey = dayKey
        model.value = value
        model.updatedAt = updatedAt
        model.deletedAt = deletedAt
        model.isDirty = isDirty
        model.modifiedByDeviceID = modifiedByDeviceID
    }
}

nonisolated extension BodyGoalPayload {
    init(model: BodyGoal) {
        self.init(waterMl: model.waterMl)
    }

    func toModel(
        id: UUID,
        updatedAt: Date,
        deletedAt: Date? = nil,
        isDirty: Bool,
        modifiedByDeviceID: String
    ) -> BodyGoal {
        BodyGoal(
            id: id,
            waterMl: waterMl,
            updatedAt: updatedAt,
            deletedAt: deletedAt,
            isDirty: isDirty,
            modifiedByDeviceID: modifiedByDeviceID
        )
    }

    func apply(
        to model: BodyGoal,
        updatedAt: Date,
        deletedAt: Date?,
        isDirty: Bool,
        modifiedByDeviceID: String
    ) {
        model.waterMl = waterMl
        model.updatedAt = updatedAt
        model.deletedAt = deletedAt
        model.isDirty = isDirty
        model.modifiedByDeviceID = modifiedByDeviceID
    }
}

nonisolated extension WorkoutPayload {
    init(model: Workout) {
        self.init(
            typeRaw: model.typeRaw,
            startedAt: model.startedAt,
            durationMinutes: model.durationMinutes,
            intensityRaw: model.intensityRaw,
            distanceKm: model.distanceKm,
            calories: model.calories,
            notes: model.notes
        )
    }

    func toModel(
        id: UUID,
        updatedAt: Date,
        deletedAt: Date? = nil,
        isDirty: Bool,
        modifiedByDeviceID: String
    ) -> Workout {
        Workout(
            id: id,
            typeRaw: typeRaw,
            startedAt: startedAt,
            durationMinutes: durationMinutes,
            intensityRaw: intensityRaw,
            distanceKm: distanceKm,
            calories: calories,
            notes: notes,
            updatedAt: updatedAt,
            deletedAt: deletedAt,
            isDirty: isDirty,
            modifiedByDeviceID: modifiedByDeviceID
        )
    }

    func apply(
        to model: Workout,
        updatedAt: Date,
        deletedAt: Date?,
        isDirty: Bool,
        modifiedByDeviceID: String
    ) {
        model.typeRaw = typeRaw
        model.startedAt = startedAt
        model.durationMinutes = durationMinutes
        model.intensityRaw = intensityRaw
        model.distanceKm = distanceKm
        model.calories = calories
        model.notes = notes
        model.updatedAt = updatedAt
        model.deletedAt = deletedAt
        model.isDirty = isDirty
        model.modifiedByDeviceID = modifiedByDeviceID
    }
}

nonisolated extension CycleDayPayload {
    init(model: CycleDay) {
        self.init(
            dayKey: model.dayKey,
            flowRaw: model.flowRaw,
            symptoms: model.symptoms,
            note: model.note
        )
    }

    func toModel(
        id: UUID,
        updatedAt: Date,
        deletedAt: Date? = nil,
        isDirty: Bool,
        modifiedByDeviceID: String
    ) -> CycleDay {
        CycleDay(
            id: id,
            dayKey: dayKey,
            flowRaw: flowRaw,
            symptoms: symptoms,
            note: note,
            updatedAt: updatedAt,
            deletedAt: deletedAt,
            isDirty: isDirty,
            modifiedByDeviceID: modifiedByDeviceID
        )
    }

    func apply(
        to model: CycleDay,
        updatedAt: Date,
        deletedAt: Date?,
        isDirty: Bool,
        modifiedByDeviceID: String
    ) {
        model.dayKey = dayKey
        model.flowRaw = flowRaw
        model.symptoms = symptoms
        model.note = note
        model.updatedAt = updatedAt
        model.deletedAt = deletedAt
        model.isDirty = isDirty
        model.modifiedByDeviceID = modifiedByDeviceID
    }
}

nonisolated extension MedicationPayload {
    init(model: Medication) {
        self.init(
            name: model.name,
            doseAmount: model.doseAmount,
            doseUnitRaw: model.doseUnitRaw,
            scheduleRaw: model.scheduleRaw,
            weekdays: model.weekdays,
            timeMinutes: model.timeMinutes,
            notes: model.notes,
            isActive: model.isActive,
            pausedAt: model.pausedAt,
            pausedPeriods: model.pausedPeriods,
            createdAt: model.createdAt
        )
    }

    func toModel(
        id: UUID,
        updatedAt: Date,
        deletedAt: Date? = nil,
        isDirty: Bool,
        modifiedByDeviceID: String
    ) -> Medication {
        Medication(
            id: id,
            name: name,
            doseAmount: doseAmount,
            doseUnitRaw: doseUnitRaw,
            scheduleRaw: scheduleRaw,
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

    func apply(
        to model: Medication,
        updatedAt: Date,
        deletedAt: Date?,
        isDirty: Bool,
        modifiedByDeviceID: String
    ) {
        model.name = name
        model.doseAmount = doseAmount
        model.doseUnitRaw = doseUnitRaw
        model.scheduleRaw = scheduleRaw
        model.weekdays = weekdays
        model.timeMinutes = timeMinutes
        model.notes = notes
        model.isActive = isActive
        model.pausedAt = pausedAt
        model.pausedPeriods = pausedPeriods
        model.createdAt = createdAt
        model.updatedAt = updatedAt
        model.deletedAt = deletedAt
        model.isDirty = isDirty
        model.modifiedByDeviceID = modifiedByDeviceID
    }
}

nonisolated extension MedicationDosePayload {
    init(model: MedicationDose) {
        self.init(
            medicationID: model.medicationID,
            dayKey: model.dayKey,
            timeMinutes: model.timeMinutes,
            stateRaw: model.stateRaw,
            reasonRaw: model.reasonRaw,
            note: model.note
        )
    }

    func toModel(
        id: UUID,
        updatedAt: Date,
        deletedAt: Date? = nil,
        isDirty: Bool,
        modifiedByDeviceID: String
    ) -> MedicationDose {
        MedicationDose(
            id: id,
            medicationID: medicationID,
            dayKey: dayKey,
            timeMinutes: timeMinutes,
            stateRaw: stateRaw,
            reasonRaw: reasonRaw,
            note: note,
            updatedAt: updatedAt,
            deletedAt: deletedAt,
            isDirty: isDirty,
            modifiedByDeviceID: modifiedByDeviceID
        )
    }

    func apply(
        to model: MedicationDose,
        updatedAt: Date,
        deletedAt: Date?,
        isDirty: Bool,
        modifiedByDeviceID: String
    ) {
        model.medicationID = medicationID
        model.dayKey = dayKey
        model.timeMinutes = timeMinutes
        model.stateRaw = stateRaw
        model.reasonRaw = reasonRaw
        model.note = note
        model.updatedAt = updatedAt
        model.deletedAt = deletedAt
        model.isDirty = isDirty
        model.modifiedByDeviceID = modifiedByDeviceID
    }
}

nonisolated extension JournalEntryPayload {
    init(model: JournalEntry) {
        self.init(
            dayKey: model.dayKey,
            bodyMarkdown: model.bodyMarkdown,
            tagIDs: model.tagIDs,
            createdAt: model.createdAt
        )
    }

    func toModel(
        id: UUID,
        updatedAt: Date,
        deletedAt: Date? = nil,
        isDirty: Bool,
        modifiedByDeviceID: String
    ) -> JournalEntry {
        JournalEntry(
            id: id,
            dayKey: dayKey,
            bodyMarkdown: bodyMarkdown,
            tagIDs: tagIDs,
            createdAt: createdAt,
            updatedAt: updatedAt,
            deletedAt: deletedAt,
            isDirty: isDirty,
            modifiedByDeviceID: modifiedByDeviceID
        )
    }

    func apply(
        to model: JournalEntry,
        updatedAt: Date,
        deletedAt: Date?,
        isDirty: Bool,
        modifiedByDeviceID: String
    ) {
        model.dayKey = dayKey
        model.bodyMarkdown = bodyMarkdown
        model.tagIDs = tagIDs
        model.createdAt = createdAt
        model.updatedAt = updatedAt
        model.deletedAt = deletedAt
        model.isDirty = isDirty
        model.modifiedByDeviceID = modifiedByDeviceID
    }
}

nonisolated extension JournalTagPayload {
    init(model: JournalTag) {
        self.init(name: model.name, normalizedName: model.normalizedName, createdAt: model.createdAt)
    }

    func toModel(
        id: UUID,
        updatedAt: Date,
        deletedAt: Date? = nil,
        isDirty: Bool,
        modifiedByDeviceID: String
    ) -> JournalTag {
        JournalTag(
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

    func apply(
        to model: JournalTag,
        updatedAt: Date,
        deletedAt: Date?,
        isDirty: Bool,
        modifiedByDeviceID: String
    ) {
        model.name = name
        model.normalizedName = normalizedName
        model.createdAt = createdAt
        model.updatedAt = updatedAt
        model.deletedAt = deletedAt
        model.isDirty = isDirty
        model.modifiedByDeviceID = modifiedByDeviceID
    }
}

nonisolated extension SyncRecordEnvelope {
    init(model: HabitGroup, serverSeq: Int64? = nil) {
        self.init(
            collection: .habitGroups,
            id: model.id,
            data: .habitGroup(HabitGroupPayload(model: model)),
            updatedAt: model.updatedAt,
            deviceID: model.modifiedByDeviceID,
            deletedAt: model.deletedAt,
            serverSeq: serverSeq
        )
    }

    init(model: Habit, serverSeq: Int64? = nil) {
        self.init(
            collection: .habits,
            id: model.id,
            data: .habit(HabitPayload(model: model)),
            updatedAt: model.updatedAt,
            deviceID: model.modifiedByDeviceID,
            deletedAt: model.deletedAt,
            serverSeq: serverSeq
        )
    }

    init(model: RoutineStep, serverSeq: Int64? = nil) {
        self.init(
            collection: .routineSteps,
            id: model.id,
            data: .routineStep(RoutineStepPayload(model: model)),
            updatedAt: model.updatedAt,
            deviceID: model.modifiedByDeviceID,
            deletedAt: model.deletedAt,
            serverSeq: serverSeq
        )
    }

    init(model: HabitCheckIn, serverSeq: Int64? = nil) {
        self.init(
            collection: .habitCheckIns,
            id: model.id,
            data: .habitCheckIn(HabitCheckInPayload(model: model)),
            updatedAt: model.updatedAt,
            deviceID: model.modifiedByDeviceID,
            deletedAt: model.deletedAt,
            serverSeq: serverSeq
        )
    }

    init(model: RoutineStepCheckIn, serverSeq: Int64? = nil) {
        self.init(
            collection: .routineStepCheckIns,
            id: model.id,
            data: .routineStepCheckIn(RoutineStepCheckInPayload(model: model)),
            updatedAt: model.updatedAt,
            deviceID: model.modifiedByDeviceID,
            deletedAt: model.deletedAt,
            serverSeq: serverSeq
        )
    }

    init(model: CustomFood, serverSeq: Int64? = nil) {
        self.init(
            collection: .customFoods,
            id: model.id,
            data: .customFood(CustomFoodPayload(model: model)),
            updatedAt: model.updatedAt,
            deviceID: model.modifiedByDeviceID,
            deletedAt: model.deletedAt,
            serverSeq: serverSeq
        )
    }

    init(model: FoodEntry, serverSeq: Int64? = nil) {
        self.init(
            collection: .foodEntries,
            id: model.id,
            data: .foodEntry(FoodEntryPayload(model: model)),
            updatedAt: model.updatedAt,
            deviceID: model.modifiedByDeviceID,
            deletedAt: model.deletedAt,
            serverSeq: serverSeq
        )
    }

    init(model: FoodGoal, serverSeq: Int64? = nil) {
        self.init(
            collection: .foodGoals,
            id: model.id,
            data: .foodGoal(FoodGoalPayload(model: model)),
            updatedAt: model.updatedAt,
            deviceID: model.modifiedByDeviceID,
            deletedAt: model.deletedAt,
            serverSeq: serverSeq
        )
    }

    init(model: BodyMetric, serverSeq: Int64? = nil) {
        self.init(
            collection: .bodyMetrics,
            id: model.id,
            data: .bodyMetric(BodyMetricPayload(model: model)),
            updatedAt: model.updatedAt,
            deviceID: model.modifiedByDeviceID,
            deletedAt: model.deletedAt,
            serverSeq: serverSeq
        )
    }

    init(model: BodyGoal, serverSeq: Int64? = nil) {
        self.init(
            collection: .bodyGoals,
            id: model.id,
            data: .bodyGoal(BodyGoalPayload(model: model)),
            updatedAt: model.updatedAt,
            deviceID: model.modifiedByDeviceID,
            deletedAt: model.deletedAt,
            serverSeq: serverSeq
        )
    }

    init(model: Workout, serverSeq: Int64? = nil) {
        self.init(
            collection: .workouts,
            id: model.id,
            data: .workout(WorkoutPayload(model: model)),
            updatedAt: model.updatedAt,
            deviceID: model.modifiedByDeviceID,
            deletedAt: model.deletedAt,
            serverSeq: serverSeq
        )
    }

    init(model: CycleDay, serverSeq: Int64? = nil) {
        self.init(
            collection: .cycleDays,
            id: model.id,
            data: .cycleDay(CycleDayPayload(model: model)),
            updatedAt: model.updatedAt,
            deviceID: model.modifiedByDeviceID,
            deletedAt: model.deletedAt,
            serverSeq: serverSeq
        )
    }

    init(model: Medication, serverSeq: Int64? = nil) {
        self.init(
            collection: .medications,
            id: model.id,
            data: .medication(MedicationPayload(model: model)),
            updatedAt: model.updatedAt,
            deviceID: model.modifiedByDeviceID,
            deletedAt: model.deletedAt,
            serverSeq: serverSeq
        )
    }

    init(model: MedicationDose, serverSeq: Int64? = nil) {
        self.init(
            collection: .medicationDoses,
            id: model.id,
            data: .medicationDose(MedicationDosePayload(model: model)),
            updatedAt: model.updatedAt,
            deviceID: model.modifiedByDeviceID,
            deletedAt: model.deletedAt,
            serverSeq: serverSeq
        )
    }

    init(model: JournalEntry, serverSeq: Int64? = nil) {
        self.init(
            collection: .journalEntries,
            id: model.id,
            data: .journalEntry(JournalEntryPayload(model: model)),
            updatedAt: model.updatedAt,
            deviceID: model.modifiedByDeviceID,
            deletedAt: model.deletedAt,
            serverSeq: serverSeq
        )
    }

    init(model: JournalTag, serverSeq: Int64? = nil) {
        self.init(
            collection: .journalTags,
            id: model.id,
            data: .journalTag(JournalTagPayload(model: model)),
            updatedAt: model.updatedAt,
            deviceID: model.modifiedByDeviceID,
            deletedAt: model.deletedAt,
            serverSeq: serverSeq
        )
    }
}
