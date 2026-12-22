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
        }
    }

    /// Validates diet, body, workout, and cycle payloads before they are applied to the local store.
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
}
