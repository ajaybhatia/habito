import Foundation
import SwiftData

nonisolated enum MealType: String, CaseIterable, Codable, Sendable, Identifiable {
    case breakfast
    case lunch
    case dinner
    case snacks

    var id: String { rawValue }

    var displayName: String {
        switch self {
        case .breakfast: "Breakfast"
        case .lunch: "Lunch"
        case .dinner: "Dinner"
        case .snacks: "Snacks"
        }
    }

    var sortOrder: Int {
        switch self {
        case .breakfast: 0
        case .lunch: 1
        case .dinner: 2
        case .snacks: 3
        }
    }
}

nonisolated enum FoodSource: String, CaseIterable, Codable, Sendable, Identifiable {
    case ifct
    case off
    case custom

    var id: String { rawValue }

    var displayName: String {
        switch self {
        case .ifct: "IFCT 2017"
        case .off: "Open Food Facts"
        case .custom: "Custom"
        }
    }
}

nonisolated struct NutritionTotals: Equatable, Codable, Sendable {
    var kcal: Double
    var protein: Double
    var carbs: Double
    var fat: Double

    static let zero = NutritionTotals(kcal: 0, protein: 0, carbs: 0, fat: 0)

    init(kcal: Double, protein: Double, carbs: Double, fat: Double) {
        self.kcal = kcal
        self.protein = protein
        self.carbs = carbs
        self.fat = fat
    }

    static func + (lhs: NutritionTotals, rhs: NutritionTotals) -> NutritionTotals {
        NutritionTotals(
            kcal: lhs.kcal + rhs.kcal,
            protein: lhs.protein + rhs.protein,
            carbs: lhs.carbs + rhs.carbs,
            fat: lhs.fat + rhs.fat
        )
    }

    static func += (lhs: inout NutritionTotals, rhs: NutritionTotals) {
        lhs = lhs + rhs
    }

    func scaled(by factor: Double) -> NutritionTotals {
        NutritionTotals(
            kcal: kcal * factor,
            protein: protein * factor,
            carbs: carbs * factor,
            fat: fat * factor
        )
    }

    /// AC-16.2: kcal rounded to whole numbers, macros rounded to 0.1 g.
    var roundedForDisplay: NutritionTotals {
        NutritionTotals(
            kcal: kcal.rounded(),
            protein: (protein * 10).rounded() / 10,
            carbs: (carbs * 10).rounded() / 10,
            fat: (fat * 10).rounded() / 10
        )
    }

    func progress(against goal: FoodGoalSnapshot?) -> NutritionGoalProgress {
        NutritionGoalProgress(
            kcal: goal?.kcal.map { GoalProgress(actual: kcal, target: $0) },
            protein: goal?.protein.map { GoalProgress(actual: protein, target: $0) },
            carbs: goal?.carbs.map { GoalProgress(actual: carbs, target: $0) },
            fat: goal?.fat.map { GoalProgress(actual: fat, target: $0) }
        )
    }
}

nonisolated struct GoalProgress: Equatable, Sendable {
    let actual: Double
    let target: Double

    var fraction: Double {
        guard target > 0 else { return 0 }
        return actual / target
    }

    var clampedFraction: Double {
        min(max(fraction, 0), 1)
    }

    var isOverGoal: Bool {
        target > 0 && actual > target
    }
}

nonisolated struct NutritionGoalProgress: Equatable, Sendable {
    let kcal: GoalProgress?
    let protein: GoalProgress?
    let carbs: GoalProgress?
    let fat: GoalProgress?

    var hasAnyOverGoal: Bool {
        (kcal?.isOverGoal ?? false)
            || (protein?.isOverGoal ?? false)
            || (carbs?.isOverGoal ?? false)
            || (fat?.isOverGoal ?? false)
    }
}

nonisolated enum DietSchema {
    static var models: [any PersistentModel.Type] {
        [
            CustomFood.self,
            FoodEntry.self,
            FoodGoal.self,
        ]
    }
}

@Model
final class CustomFood: SyncRecord {
    #Index<CustomFood>([\.id])

    var id: UUID
    var name: String
    var brand: String?
    var servingName: String
    var servingGrams: Double
    var kcal: Double
    var protein: Double
    var carbs: Double
    var fat: Double
    var updatedAt: Date
    var deletedAt: Date?
    var isDirty: Bool
    var modifiedByDeviceID: String

    init(
        id: UUID = UUID(),
        name: String,
        brand: String? = nil,
        servingName: String,
        servingGrams: Double,
        kcal: Double,
        protein: Double,
        carbs: Double,
        fat: Double,
        updatedAt: Date,
        deletedAt: Date? = nil,
        isDirty: Bool = true,
        modifiedByDeviceID: String
    ) {
        self.id = id
        self.name = name
        self.brand = brand
        self.servingName = servingName
        self.servingGrams = servingGrams
        self.kcal = kcal
        self.protein = protein
        self.carbs = carbs
        self.fat = fat
        self.updatedAt = updatedAt
        self.deletedAt = deletedAt
        self.isDirty = isDirty
        self.modifiedByDeviceID = modifiedByDeviceID
    }

    var nutritionPerServing: NutritionTotals {
        NutritionTotals(kcal: kcal, protein: protein, carbs: carbs, fat: fat)
    }

    func nutrition(forGrams grams: Double) -> NutritionTotals {
        guard grams.isFinite, grams > 0, servingGrams.isFinite, servingGrams > 0 else { return .zero }
        return nutritionPerServing.scaled(by: grams / servingGrams)
    }

    var snapshot: CustomFoodSnapshot {
        CustomFoodSnapshot(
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
}

@Model
final class FoodEntry: SyncRecord {
    #Index<FoodEntry>([\.id], [\.dayKey])

    var id: UUID
    var dayKey: String
    var mealRaw: String
    var name: String
    var sourceRaw: String
    var sourceRef: String?
    var grams: Double
    var quantityText: String
    var kcal: Double
    var protein: Double
    var carbs: Double
    var fat: Double
    var loggedAt: Date
    var updatedAt: Date
    var deletedAt: Date?
    var isDirty: Bool
    var modifiedByDeviceID: String

    init(
        id: UUID = UUID(),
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
        loggedAt: Date,
        updatedAt: Date,
        deletedAt: Date? = nil,
        isDirty: Bool = true,
        modifiedByDeviceID: String
    ) {
        self.id = id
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
        self.updatedAt = updatedAt
        self.deletedAt = deletedAt
        self.isDirty = isDirty
        self.modifiedByDeviceID = modifiedByDeviceID
    }

    var meal: MealType {
        MealType(rawValue: mealRaw) ?? .snacks
    }

    var source: FoodSource {
        FoodSource(rawValue: sourceRaw) ?? .custom
    }

    var nutrition: NutritionTotals {
        NutritionTotals(kcal: kcal, protein: protein, carbs: carbs, fat: fat)
    }

    var snapshot: FoodEntrySnapshot? {
        guard let parsedDay = DayKey(rawValue: dayKey) else {
            return nil
        }
        return FoodEntrySnapshot(
            id: id,
            dayKey: parsedDay,
            meal: meal,
            name: name,
            source: source,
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
}

@Model
final class FoodGoal: SyncRecord {
    #Index<FoodGoal>([\.id])

    var id: UUID
    var kcal: Double?
    var protein: Double?
    var carbs: Double?
    var fat: Double?
    var updatedAt: Date
    var deletedAt: Date?
    var isDirty: Bool
    var modifiedByDeviceID: String

    init(
        id: UUID = FoodGoal.dailyID,
        kcal: Double? = nil,
        protein: Double? = nil,
        carbs: Double? = nil,
        fat: Double? = nil,
        updatedAt: Date,
        deletedAt: Date? = nil,
        isDirty: Bool = true,
        modifiedByDeviceID: String
    ) {
        self.id = id
        self.kcal = kcal
        self.protein = protein
        self.carbs = carbs
        self.fat = fat
        self.updatedAt = updatedAt
        self.deletedAt = deletedAt
        self.isDirty = isDirty
        self.modifiedByDeviceID = modifiedByDeviceID
    }

    static let namespace = UUID(uuidString: "c5f2e034-7f69-4ab1-8d3c-316a8f0ebc03")!
    static let dailyID: UUID = DeterministicID.uuidV5(namespace: namespace, name: "daily")

    var snapshot: FoodGoalSnapshot {
        FoodGoalSnapshot(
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
}

nonisolated struct CustomFoodSnapshot: Sendable, Equatable, Identifiable {
    let id: UUID
    let name: String
    let brand: String?
    let servingName: String
    let servingGrams: Double
    let kcal: Double
    let protein: Double
    let carbs: Double
    let fat: Double
    let updatedAt: Date
    let deletedAt: Date?
    let isDirty: Bool
    let modifiedByDeviceID: String

    var nutritionPerServing: NutritionTotals {
        NutritionTotals(kcal: kcal, protein: protein, carbs: carbs, fat: fat)
    }

    func nutrition(forGrams grams: Double) -> NutritionTotals {
        guard grams.isFinite, grams > 0, servingGrams.isFinite, servingGrams > 0 else { return .zero }
        return nutritionPerServing.scaled(by: grams / servingGrams)
    }
}

nonisolated struct FoodEntrySnapshot: Sendable, Equatable, Identifiable {
    let id: UUID
    let dayKey: DayKey
    let meal: MealType
    let name: String
    let source: FoodSource
    let sourceRef: String?
    let grams: Double
    let quantityText: String
    let kcal: Double
    let protein: Double
    let carbs: Double
    let fat: Double
    let loggedAt: Date
    let updatedAt: Date
    let deletedAt: Date?
    let isDirty: Bool
    let modifiedByDeviceID: String

    var nutrition: NutritionTotals {
        NutritionTotals(kcal: kcal, protein: protein, carbs: carbs, fat: fat)
    }
}

nonisolated struct FoodGoalSnapshot: Sendable, Equatable, Identifiable {
    let id: UUID
    let kcal: Double?
    let protein: Double?
    let carbs: Double?
    let fat: Double?
    let updatedAt: Date
    let deletedAt: Date?
    let isDirty: Bool
    let modifiedByDeviceID: String
}

nonisolated struct CustomFoodDraft: Sendable, Equatable {
    var name: String
    var brand: String?
    var servingName: String
    var servingGrams: Double
    var kcal: Double
    var protein: Double
    var carbs: Double
    var fat: Double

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

nonisolated struct FoodEntryDraft: Sendable, Equatable {
    var meal: MealType
    var name: String
    var source: FoodSource
    var sourceRef: String?
    var grams: Double
    var quantityText: String
    var nutrition: NutritionTotals

    init(
        meal: MealType,
        name: String,
        source: FoodSource,
        sourceRef: String? = nil,
        grams: Double,
        quantityText: String,
        nutrition: NutritionTotals
    ) {
        self.meal = meal
        self.name = name
        self.source = source
        self.sourceRef = sourceRef
        self.grams = grams
        self.quantityText = quantityText
        self.nutrition = nutrition
    }
}

nonisolated struct FoodGoalDraft: Sendable, Equatable {
    var kcal: Double?
    var protein: Double?
    var carbs: Double?
    var fat: Double?

    init(
        kcal: Double? = nil,
        protein: Double? = nil,
        carbs: Double? = nil,
        fat: Double? = nil
    ) {
        self.kcal = kcal
        self.protein = protein
        self.carbs = carbs
        self.fat = fat
    }
}

nonisolated enum DietValidationError: Error, Sendable, Equatable, LocalizedError {
    case foodNameEmpty
    case foodNameTooLong
    case brandTooLong
    case servingNameEmpty
    case servingNameTooLong
    case invalidServingGrams
    case invalidNutritionValue
    case quantityTextEmpty
    case sourceRefTooLong
    case invalidGrams
    case invalidGoalTarget
    case invalidCharacters

    var errorDescription: String? {
        switch self {
        case .foodNameEmpty:
            "Food name cannot be empty."
        case .foodNameTooLong:
            "Food name must be 120 characters or fewer."
        case .brandTooLong:
            "Brand name must be 80 characters or fewer."
        case .servingNameEmpty:
            "Serving name cannot be empty."
        case .servingNameTooLong:
            "Serving name must be 40 characters or fewer."
        case .invalidServingGrams:
            "Serving weight must be a finite number greater than zero and at most 25,000 g."
        case .invalidNutritionValue:
            "Nutrition values must be finite numbers between 0 and 100,000."
        case .quantityTextEmpty:
            "Quantity label cannot be empty."
        case .sourceRefTooLong:
            "Source reference must be 128 characters or fewer."
        case .invalidGrams:
            "Weight in grams must be a finite number greater than zero and at most 25,000 g."
        case .invalidGoalTarget:
            "Goal targets must be finite numbers greater than zero and at most 100,000."
        case .invalidCharacters:
            "Text contains unsupported control characters."
        }
    }
}

nonisolated enum DietValidator {
    static let foodNameMaxLength = 120
    static let brandMaxLength = 80
    static let servingNameMaxLength = 40
    static let quantityTextMaxLength = 60
    static let sourceRefMaxLength = 128
    static let maxGrams: Double = 25_000
    static let maxNutritionValue: Double = 100_000

    static func validateCustomFood(_ draft: CustomFoodDraft) throws -> CustomFoodDraft {
        let name = try validateText(
            draft.name,
            maxLength: foodNameMaxLength,
            emptyError: .foodNameEmpty,
            tooLongError: .foodNameTooLong
        )

        let brand = try validateOptionalText(
            draft.brand,
            maxLength: brandMaxLength,
            tooLongError: .brandTooLong
        )

        let servingName = try validateText(
            draft.servingName,
            maxLength: servingNameMaxLength,
            emptyError: .servingNameEmpty,
            tooLongError: .servingNameTooLong
        )

        guard draft.servingGrams.isFinite, draft.servingGrams > 0, draft.servingGrams <= maxGrams else {
            throw DietValidationError.invalidServingGrams
        }

        let values = [draft.kcal, draft.protein, draft.carbs, draft.fat]
        guard values.allSatisfy({ $0.isFinite && $0 >= 0 && $0 <= maxNutritionValue }) else {
            throw DietValidationError.invalidNutritionValue
        }

        return CustomFoodDraft(
            name: name,
            brand: brand,
            servingName: servingName,
            servingGrams: draft.servingGrams,
            kcal: draft.kcal,
            protein: draft.protein,
            carbs: draft.carbs,
            fat: draft.fat
        )
    }

    static func validateFoodEntry(_ draft: FoodEntryDraft) throws -> FoodEntryDraft {
        let name = try validateText(
            draft.name,
            maxLength: foodNameMaxLength,
            emptyError: .foodNameEmpty,
            tooLongError: .foodNameTooLong
        )

        let sourceRef = try validateOptionalText(
            draft.sourceRef,
            maxLength: sourceRefMaxLength,
            tooLongError: .sourceRefTooLong
        )

        let trimmedQuantity = draft.quantityText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmedQuantity.isEmpty else { throw DietValidationError.quantityTextEmpty }
        try validateScalars(trimmedQuantity)
        let clampedText = String(trimmedQuantity.prefix(quantityTextMaxLength))
        guard clampedText.utf8.count <= quantityTextMaxLength * ValidationLimits.maxBytesPerGrapheme else {
            throw DietValidationError.invalidCharacters
        }

        guard draft.grams.isFinite, draft.grams > 0, draft.grams <= maxGrams else {
            throw DietValidationError.invalidGrams
        }

        let values = [draft.nutrition.kcal, draft.nutrition.protein, draft.nutrition.carbs, draft.nutrition.fat]
        guard values.allSatisfy({ $0.isFinite && $0 >= 0 && $0 <= maxNutritionValue }) else {
            throw DietValidationError.invalidNutritionValue
        }

        return FoodEntryDraft(
            meal: draft.meal,
            name: name,
            source: draft.source,
            sourceRef: sourceRef,
            grams: draft.grams,
            quantityText: clampedText,
            nutrition: draft.nutrition
        )
    }

    static func validateGoal(_ draft: FoodGoalDraft) throws -> FoodGoalDraft {
        let targets = [draft.kcal, draft.protein, draft.carbs, draft.fat]
        for target in targets {
            if let target {
                guard target.isFinite, target > 0, target <= maxNutritionValue else {
                    throw DietValidationError.invalidGoalTarget
                }
            }
        }
        return draft
    }

    private static func validateText(
        _ raw: String,
        maxLength: Int,
        emptyError: DietValidationError,
        tooLongError: DietValidationError
    ) throws -> String {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { throw emptyError }
        let maxBytes = maxLength * ValidationLimits.maxBytesPerGrapheme
        guard trimmed.utf8.count <= maxBytes, trimmed.count <= maxLength else {
            throw tooLongError
        }
        try validateScalars(trimmed)
        return trimmed
    }

    private static func validateOptionalText(
        _ raw: String?,
        maxLength: Int,
        tooLongError: DietValidationError
    ) throws -> String? {
        guard let raw else { return nil }
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }
        let maxBytes = maxLength * ValidationLimits.maxBytesPerGrapheme
        guard trimmed.utf8.count <= maxBytes, trimmed.count <= maxLength else {
            throw tooLongError
        }
        try validateScalars(trimmed)
        return trimmed
    }

    private static func validateScalars(_ text: String) throws {
        for scalar in text.unicodeScalars {
            let value = scalar.value
            let isControl = value <= 0x1F || (0x7F...0x9F).contains(value)
            let isBOM = value == 0xFEFF
            let isBidiOverrideOrIsolate = (0x202A...0x202E).contains(value) || (0x2066...0x2069).contains(value)
            if isControl || isBOM || isBidiOverrideOrIsolate {
                throw DietValidationError.invalidCharacters
            }
        }
    }
}
