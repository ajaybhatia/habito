import Foundation
import SwiftData

/// Service managing custom foods, snapshot-isolated food log entries, daily totals, and nutrition goals.
final class DietService {
    private let context: ModelContext
    private let clock: any Clock
    private let deviceID: String
    private let calendarProvider: () -> Calendar

    init(
        context: ModelContext,
        clock: any Clock = SystemClock(),
        deviceID: String,
        calendarProvider: @escaping () -> Calendar = { DayKey.isoCalendar() }
    ) {
        self.context = context
        self.clock = clock
        self.deviceID = deviceID
        self.calendarProvider = calendarProvider
    }

    // MARK: - Custom Foods

    func activeCustomFoods() throws -> [CustomFood] {
        let descriptor = FetchDescriptor<CustomFood>(
            predicate: #Predicate { $0.deletedAt == nil },
            sortBy: [SortDescriptor(\.name, order: .forward)]
        )
        return try context.fetch(descriptor)
    }

    func searchCustomFoods(_ query: String) throws -> [CustomFood] {
        let foldedQuery = IFCTFoodSearchIndex.fold(query)
        let all = try activeCustomFoods()
        guard !foldedQuery.isEmpty else { return all }
        return all.filter { food in
            if IFCTFoodSearchIndex.fold(food.name).contains(foldedQuery) {
                return true
            }
            guard let brand = food.brand else { return false }
            return IFCTFoodSearchIndex.fold(brand).contains(foldedQuery)
        }
    }

    @discardableResult
    func createCustomFood(_ draft: CustomFoodDraft) throws -> CustomFood {
        let validated = try DietValidator.validateCustomFood(draft)
        let food = CustomFood(
            name: validated.name,
            brand: validated.brand,
            servingName: validated.servingName,
            servingGrams: validated.servingGrams,
            kcal: validated.kcal,
            protein: validated.protein,
            carbs: validated.carbs,
            fat: validated.fat,
            updatedAt: clock.now(),
            deletedAt: nil,
            isDirty: true,
            modifiedByDeviceID: deviceID
        )
        context.insert(food)
        try StoreHelpers.saveOrRollback(context)
        return food
    }

    @discardableResult
    func updateCustomFood(id: UUID, draft: CustomFoodDraft) throws -> CustomFood {
        let validated = try DietValidator.validateCustomFood(draft)
        let food = try requireActiveCustomFood(id: id)
        food.name = validated.name
        food.brand = validated.brand
        food.servingName = validated.servingName
        food.servingGrams = validated.servingGrams
        food.kcal = validated.kcal
        food.protein = validated.protein
        food.carbs = validated.carbs
        food.fat = validated.fat
        StoreHelpers.stamp(food, at: clock.now(), deviceID: deviceID)
        try StoreHelpers.saveOrRollback(context)
        return food
    }

    func deleteCustomFood(id: UUID) throws {
        let food = try requireActiveCustomFood(id: id)
        StoreHelpers.softDelete(food, at: clock.now(), deviceID: deviceID)
        try StoreHelpers.saveOrRollback(context)
    }

    // MARK: - Food Entries

    func entries(on dayKey: DayKey) throws -> [FoodEntry] {
        let key = dayKey.rawValue
        let descriptor = FetchDescriptor<FoodEntry>(
            predicate: #Predicate { $0.dayKey == key && $0.deletedAt == nil },
            sortBy: [SortDescriptor(\.loggedAt, order: .forward)]
        )
        return try context.fetch(descriptor)
    }

    func entries(on dayKey: DayKey, meal: MealType) throws -> [FoodEntry] {
        try entries(on: dayKey).filter { $0.meal == meal }
    }

    @discardableResult
    func logFood(_ draft: FoodEntryDraft, on dayKey: DayKey) throws -> FoodEntry {
        let now = try validateDateAndNow(dayKey)
        let validated = try DietValidator.validateFoodEntry(draft)
        let entry = FoodEntry(
            dayKey: dayKey.rawValue,
            mealRaw: validated.meal.rawValue,
            name: validated.name,
            sourceRaw: validated.source.rawValue,
            sourceRef: validated.sourceRef,
            grams: validated.grams,
            quantityText: validated.quantityText,
            kcal: validated.nutrition.kcal,
            protein: validated.nutrition.protein,
            carbs: validated.nutrition.carbs,
            fat: validated.nutrition.fat,
            loggedAt: now,
            updatedAt: now,
            deletedAt: nil,
            isDirty: true,
            modifiedByDeviceID: deviceID
        )
        context.insert(entry)
        try StoreHelpers.saveOrRollback(context)
        return entry
    }

    @discardableResult
    func logCustomFood(
        _ customFood: CustomFood,
        meal: MealType,
        grams: Double,
        quantityText: String? = nil,
        on dayKey: DayKey
    ) throws -> FoodEntry {
        guard grams.isFinite, grams > 0, grams <= DietValidator.maxGrams else {
            throw DietValidationError.invalidGrams
        }
        let nutrition = customFood.nutrition(forGrams: grams)
        let label = quantityText ?? "\(Int(grams.rounded())) g"
        return try logFood(
            FoodEntryDraft(
                meal: meal,
                name: customFood.name,
                source: .custom,
                sourceRef: customFood.id.uuidString,
                grams: grams,
                quantityText: label,
                nutrition: nutrition
            ),
            on: dayKey
        )
    }

    @discardableResult
    func updateEntry(
        id: UUID,
        meal: MealType? = nil,
        quantityText: String? = nil,
        grams: Double? = nil,
        nutrition: NutritionTotals? = nil
    ) throws -> FoodEntry {
        let entry = try requireActiveEntry(id: id)
        guard let parsedDay = DayKey(rawValue: entry.dayKey) else {
            throw ValidationError.invalidDayKey
        }
        let now = try validateDateAndNow(parsedDay)

        let nextDraft = try DietValidator.validateFoodEntry(
            FoodEntryDraft(
                meal: meal ?? entry.meal,
                name: entry.name,
                source: entry.source,
                sourceRef: entry.sourceRef,
                grams: grams ?? entry.grams,
                quantityText: quantityText ?? entry.quantityText,
                nutrition: nutrition ?? entry.nutrition
            )
        )

        entry.mealRaw = nextDraft.meal.rawValue
        entry.quantityText = nextDraft.quantityText
        entry.grams = nextDraft.grams
        entry.kcal = nextDraft.nutrition.kcal
        entry.protein = nextDraft.nutrition.protein
        entry.carbs = nextDraft.nutrition.carbs
        entry.fat = nextDraft.nutrition.fat
        StoreHelpers.stamp(entry, at: now, deviceID: deviceID)
        try StoreHelpers.saveOrRollback(context)
        return entry
    }

    func deleteEntry(id: UUID) throws {
        let entry = try requireActiveEntry(id: id)
        StoreHelpers.softDelete(entry, at: clock.now(), deviceID: deviceID)
        try StoreHelpers.saveOrRollback(context)
    }

    // MARK: - Totals

    func mealTotals(on dayKey: DayKey) throws -> [MealType: NutritionTotals] {
        let dayEntries = try entries(on: dayKey)
        var totals: [MealType: NutritionTotals] = [:]
        for meal in MealType.allCases {
            totals[meal] = .zero
        }
        for entry in dayEntries {
            totals[entry.meal, default: .zero] += entry.nutrition
        }
        return totals
    }

    func dailyTotals(on dayKey: DayKey) throws -> NutritionTotals {
        try entries(on: dayKey).reduce(.zero) { $0 + $1.nutrition }
    }

    // MARK: - Daily Nutrition Goals

    func currentGoal() throws -> FoodGoal? {
        let targetID = FoodGoal.dailyID
        var descriptor = FetchDescriptor<FoodGoal>(
            predicate: #Predicate { $0.id == targetID && $0.deletedAt == nil }
        )
        descriptor.fetchLimit = 1
        return try context.fetch(descriptor).first
    }

    @discardableResult
    func setGoal(_ draft: FoodGoalDraft) throws -> FoodGoal {
        let validated = try DietValidator.validateGoal(draft)
        let now = clock.now()
        let targetID = FoodGoal.dailyID
        var descriptor = FetchDescriptor<FoodGoal>(
            predicate: #Predicate { $0.id == targetID }
        )
        descriptor.fetchLimit = 1

        if let existing = try context.fetch(descriptor).first {
            existing.kcal = validated.kcal
            existing.protein = validated.protein
            existing.carbs = validated.carbs
            existing.fat = validated.fat
            existing.deletedAt = nil
            StoreHelpers.stamp(existing, at: now, deviceID: deviceID)
            try StoreHelpers.saveOrRollback(context)
            return existing
        }

        let goal = FoodGoal(
            id: targetID,
            kcal: validated.kcal,
            protein: validated.protein,
            carbs: validated.carbs,
            fat: validated.fat,
            updatedAt: now,
            deletedAt: nil,
            isDirty: true,
            modifiedByDeviceID: deviceID
        )
        context.insert(goal)
        try StoreHelpers.saveOrRollback(context)
        return goal
    }

    func clearGoal() throws {
        guard let existing = try currentGoal() else { return }
        StoreHelpers.softDelete(existing, at: clock.now(), deviceID: deviceID)
        try StoreHelpers.saveOrRollback(context)
    }

    // MARK: - Helpers

    private func validateDateAndNow(_ dayKey: DayKey) throws -> Date {
        let now = clock.now()
        let today = DayKey.dayKey(for: now, calendar: calendarProvider())
        try HabitValidator.validateNotFuture(dayKey, today: today)
        return now
    }

    private func requireActiveCustomFood(id: UUID) throws -> CustomFood {
        var descriptor = FetchDescriptor<CustomFood>(
            predicate: #Predicate { $0.id == id && $0.deletedAt == nil }
        )
        descriptor.fetchLimit = 1
        guard let food = try context.fetch(descriptor).first else {
            throw StoreError.notFound
        }
        return food
    }

    private func requireActiveEntry(id: UUID) throws -> FoodEntry {
        var descriptor = FetchDescriptor<FoodEntry>(
            predicate: #Predicate { $0.id == id && $0.deletedAt == nil }
        )
        descriptor.fetchLimit = 1
        guard let entry = try context.fetch(descriptor).first else {
            throw StoreError.notFound
        }
        return entry
    }
}
