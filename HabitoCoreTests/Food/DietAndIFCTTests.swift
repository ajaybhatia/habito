import Foundation
import SwiftData
import Testing

struct DietAndIFCTTests {
    private let utc = TimeZone(identifier: "UTC")!

    private func makeInMemoryContainer() throws -> ModelContainer {
        let schema = Schema(DietSchema.models)
        let config = ModelConfiguration("DietTests", schema: schema, isStoredInMemoryOnly: true)
        return try ModelContainer(for: schema, configurations: [config])
    }

    private func makeSampleFoods() -> [IFCTFood] {
        [
            IFCTFood(
                code: "A001",
                name: "Dal, Toor",
                scientificName: "Cajanus cajan",
                localNames: ["Arhar dāl", "Tuvar"],
                group: "Grain Legumes",
                tags: ["lentil", "protein", "pulses"],
                per100g: IFCTPer100g(energyKcal: 330, proteinG: 21.7, carbsG: 55.2, fatG: 1.5, fibreG: 9.1)
            ),
            IFCTFood(
                code: "A002",
                name: "Dal Makhani Style Beans",
                scientificName: "Vigna mungo",
                localNames: ["Urad"],
                group: "Grain Legumes",
                tags: ["lentil", "creamy"],
                per100g: IFCTPer100g(energyKcal: 320, proteinG: 20.0, carbsG: 50.0, fatG: 2.0, fibreG: 10.0)
            ),
            IFCTFood(
                code: "A003",
                name: "Sweet Pongal with Dal",
                scientificName: "Oryza sativa",
                localNames: ["Sakkara pongal"],
                group: "Cereals",
                tags: ["festive", "rice"],
                per100g: IFCTPer100g(energyKcal: 250, proteinG: 5.5, carbsG: 48.0, fatG: 4.0, fibreG: 2.0)
            ),
            IFCTFood(
                code: "B001",
                name: "Roti, Whole Wheat",
                scientificName: "Triticum aestivum",
                localNames: ["Chapāti", "Phulka"],
                group: "Cereals",
                tags: ["flatbread", "atta"],
                per100g: IFCTPer100g(energyKcal: 297, proteinG: 10.6, carbsG: 54.0, fatG: 1.5, fibreG: 11.2)
            ),
            IFCTFood(
                code: "C001",
                name: "Paneer",
                scientificName: nil,
                localNames: ["Chhena", "Cottage cheese"],
                group: "Milk and Milk Products",
                tags: ["dairy", "high-protein"],
                per100g: IFCTPer100g(energyKcal: 265, proteinG: 18.3, carbsG: 3.4, fatG: 20.8, fibreG: 0)
            ),
        ]
    }

    private func makeSyntheticFoods(count: Int) -> [IFCTFood] {
        let groups = ["Cereals", "Grain Legumes", "Vegetables", "Fruits", "Milk", "Nuts", "Spices"]
        let prefixes = ["Rice", "Wheat", "Dal", "Sabzi", "Masala", "Chutney", "Roti", "Idli", "Dosa", "Paneer"]
        return (0..<count).map { index in
            let prefix = prefixes[index % prefixes.count]
            return IFCTFood(
                code: String(format: "F%04d", index),
                name: "\(prefix) Variety \(index)",
                scientificName: "Specius \(prefix.lowercased()) \(index)",
                localNames: ["Local\(index)", "Sāmbār \(index)"],
                group: groups[index % groups.count],
                tags: ["tag\(index % 17)", "indian", "staple"],
                per100g: IFCTPer100g(
                    energyKcal: Double(100 + (index % 350)),
                    proteinG: Double(index % 25) + 0.5,
                    carbsG: Double(10 + (index % 60)),
                    fatG: Double(index % 20) + 0.2,
                    fibreG: Double(index % 12)
                )
            )
        }
    }

    @Test func searchIsCaseAndDiacriticInsensitiveAcrossAllFields() {
        let repo = IFCTFoodRepository(foods: makeSampleFoods())

        #expect(repo.search("DAL").map(\.code) == ["A001", "A002", "A003"])
        #expect(repo.search("chapati").map(\.code) == ["B001"])
        #expect(repo.search("arhar dal").map(\.code) == ["A001"])
        #expect(repo.search("triticum").map(\.code) == ["B001"])
        #expect(repo.search("high-protein").map(\.code) == ["C001"])
        #expect(repo.search("tizer").isEmpty)
        #expect(repo.search("neer").map(\.code) == ["C001"])
    }

    @Test func searchOver528FoodsCompletesUnder100ms() {
        let repo = IFCTFoodRepository(foods: makeSyntheticFoods(count: 528))
        let queries = ["dal", "sambar", "paneer", "specius", "tag12", "rice", "var", "roti"]

        let clock = ContinuousClock()
        for query in queries {
            var results: [IFCTFood] = []
            let elapsed = clock.measure {
                results = repo.search(query)
            }
            #expect(!results.isEmpty, "Expected results for query '\(query)'")
            #expect(elapsed < .milliseconds(100), "Query '\(query)' took \(elapsed), exceeding 100ms budget")
        }
    }

    @Test func decodesArchitectureIFCTAndMeasuresSchemas() throws {
        let foodsJSON = """
        {
          "meta": {
            "source": "ICMR-NIN IFCT 2017",
            "dataset": "@ifct2017/compositions@2.0.9",
            "license": "MIT",
            "sha256": "abc123",
            "count": 1
          },
          "foods": [
            {
              "code": "X001",
              "name": "Idli, Steamed",
              "scientificName": null,
              "localNames": ["Iddali"],
              "group": "Cereals",
              "tags": ["breakfast", "south indian"],
              "per100g": {
                "energyKcal": 146,
                "proteinG": 4.9,
                "carbsG": 29.1,
                "fatG": 0.4,
                "fibreG": 2.1
              }
            }
          ]
        }
        """.data(using: .utf8)!

        let measuresJSON = """
        {
          "meta": {
            "source": "Curated household measures",
            "count": 1
          },
          "measures": {
            "X001": [
              { "name": "1 idli", "grams": 40, "sourceNote": "Standard small idli" }
            ]
          }
        }
        """.data(using: .utf8)!

        let repo = try IFCTFoodRepository(foodsData: foodsJSON, measuresData: measuresJSON)
        #expect(repo.foods.count == 1)
        #expect(repo.meta?.source == "ICMR-NIN IFCT 2017")
        #expect(repo.meta?.dataset == "@ifct2017/compositions@2.0.9")
        #expect(repo.meta?.sha256 == "abc123")
        #expect(repo.measuresMeta?.count == 1)
        #expect(repo.food(code: "X001")?.group == "Cereals")
        #expect(repo.food(code: "X001")?.per100g.energyKcal == 146)

        let firstOption = repo.measureOptions(for: "X001").first
        #expect(firstOption?.name == "1 idli")
        #expect(firstOption?.grams == 40)
        #expect(firstOption?.sourceNote == "Standard small idli")
        #expect(firstOption?.isPreset == false)

        let emptyRepo = IFCTFoodRepository(bundle: Bundle(for: TestClock.self))
        #expect(emptyRepo.foods.isEmpty)
    }

    @Test func householdMeasuresAndGramPresetsComputeAccurateNutrition() {
        let repo = IFCTFoodRepository(
            foods: makeSampleFoods(),
            measuresByCode: [
                "B001": [
                    IFCTMeasureEntry(name: "1 roti", grams: 35, sourceNote: "Medium phulka"),
                    IFCTMeasureEntry(name: "2 rotis", grams: 70),
                ],
            ]
        )

        let options = repo.measureOptions(for: "B001")
        #expect(options.count == 6)
        #expect(options[0].name == "1 roti")
        #expect(options[0].grams == 35)
        #expect(options[0].isPreset == false)
        #expect(options.filter(\.isPreset).map(\.grams) == [50, 100, 150, 200])

        let roti = repo.food(code: "B001")!
        let nutritionFor35g = roti.nutrition(forGrams: 35)
        #expect(abs(nutritionFor35g.kcal - 103.95) < 0.001)
        #expect(abs(nutritionFor35g.protein - 3.71) < 0.001)
        #expect(abs(nutritionFor35g.carbs - 18.9) < 0.001)
        #expect(abs(nutritionFor35g.fat - 0.525) < 0.001)

        let rounded = nutritionFor35g.roundedForDisplay
        #expect(rounded.kcal == 104)
        #expect(rounded.protein == 3.7)
        #expect(rounded.carbs == 18.9)
        #expect(rounded.fat == 0.5)
    }

    @Test func foodGoalUsesDeterministicUUIDv5() {
        let expected = DeterministicID.uuidV5(namespace: FoodGoal.namespace, name: "daily")
        #expect(FoodGoal.dailyID == expected)
        #expect(FoodGoal.dailyID == DeterministicID.uuidV5(namespace: FoodGoal.namespace, name: "daily"))
    }

    @Test func customFoodValidationRejectsInvalidInputs() throws {
        let container = try makeInMemoryContainer()
        let service = DietService(
            context: container.mainContext,
            clock: TestClock(Date(timeIntervalSince1970: 1_797_700_000)),
            deviceID: "dev-1",
            calendarProvider: { DayKey.isoCalendar(timeZone: self.utc) }
        )

        #expect(throws: DietValidationError.foodNameEmpty) {
            try service.createCustomFood(
                CustomFoodDraft(name: "   ", servingName: "1 scoop", servingGrams: 30, kcal: 120, protein: 24, carbs: 3, fat: 1)
            )
        }
        #expect(throws: DietValidationError.servingNameEmpty) {
            try service.createCustomFood(
                CustomFoodDraft(name: "Whey", servingName: "", servingGrams: 30, kcal: 120, protein: 24, carbs: 3, fat: 1)
            )
        }
        #expect(throws: DietValidationError.invalidServingGrams) {
            try service.createCustomFood(
                CustomFoodDraft(name: "Whey", servingName: "1 scoop", servingGrams: 0, kcal: 120, protein: 24, carbs: 3, fat: 1)
            )
        }
        #expect(throws: DietValidationError.invalidServingGrams) {
            try service.createCustomFood(
                CustomFoodDraft(name: "Whey", servingName: "1 scoop", servingGrams: -10, kcal: 120, protein: 24, carbs: 3, fat: 1)
            )
        }
        #expect(throws: DietValidationError.invalidNutritionValue) {
            try service.createCustomFood(
                CustomFoodDraft(name: "Whey", servingName: "1 scoop", servingGrams: 30, kcal: -1, protein: 24, carbs: 3, fat: 1)
            )
        }
        #expect(throws: DietValidationError.invalidNutritionValue) {
            try service.createCustomFood(
                CustomFoodDraft(name: "Whey", servingName: "1 scoop", servingGrams: 30, kcal: 120, protein: .nan, carbs: 3, fat: 1)
            )
        }

        let created = try service.createCustomFood(
            CustomFoodDraft(name: "Whey Protein", brand: "Acme", servingName: "1 scoop", servingGrams: 30, kcal: 120, protein: 24, carbs: 3, fat: 1)
        )
        #expect(created.name == "Whey Protein")
        #expect(created.isDirty)
        #expect(try service.searchCustomFoods("acme").count == 1)
    }

    @Test func editingOrDeletingCustomFoodDoesNotAlterExistingLogEntry() throws {
        let container = try makeInMemoryContainer()
        let t1 = Date(timeIntervalSince1970: 1_797_700_000)
        let clock = TestClock(t1)
        let cal = DayKey.isoCalendar(timeZone: utc)
        let today = DayKey.dayKey(for: t1, calendar: cal)

        let service = DietService(
            context: container.mainContext,
            clock: clock,
            deviceID: "dev-1",
            calendarProvider: { cal }
        )

        let food = try service.createCustomFood(
            CustomFoodDraft(name: "Home Dal", servingName: "1 katori", servingGrams: 150, kcal: 180, protein: 10, carbs: 26, fat: 4)
        )
        let entry = try service.logCustomFood(food, meal: .lunch, grams: 150, quantityText: "1 katori", on: today)
        #expect(entry.loggedAt == t1)
        #expect(entry.source == .custom)
        #expect(entry.sourceRaw == "custom")

        clock.current = t1.addingTimeInterval(3600)
        try service.updateCustomFood(
            id: food.id,
            draft: CustomFoodDraft(name: "Renamed Dal", servingName: "1 bowl", servingGrams: 200, kcal: 400, protein: 25, carbs: 50, fat: 15)
        )

        let afterEdit = try #require(service.entries(on: today).first { $0.id == entry.id })
        #expect(afterEdit.name == "Home Dal")
        #expect(afterEdit.kcal == 180)
        #expect(afterEdit.protein == 10)
        #expect(afterEdit.carbs == 26)
        #expect(afterEdit.fat == 4)

        clock.current = t1.addingTimeInterval(7200)
        try service.deleteCustomFood(id: food.id)
        #expect(try service.activeCustomFoods().isEmpty)

        let afterDelete = try #require(service.entries(on: today).first { $0.id == entry.id })
        #expect(afterDelete.name == "Home Dal")
        #expect(afterDelete.kcal == 180)
    }

    @Test func mealAndDailyTotalsAndGoalProgressWorkAccurately() throws {
        let container = try makeInMemoryContainer()
        let t1 = Date(timeIntervalSince1970: 1_797_700_000)
        let cal = DayKey.isoCalendar(timeZone: utc)
        let today = DayKey.dayKey(for: t1, calendar: cal)

        let service = DietService(
            context: container.mainContext,
            clock: TestClock(t1),
            deviceID: "dev-1",
            calendarProvider: { cal }
        )

        let bEntry = try service.logFood(
            FoodEntryDraft(meal: .breakfast, name: "Idli", source: .ifct, sourceRef: "X001", grams: 80, quantityText: "2 idli", nutrition: NutritionTotals(kcal: 120, protein: 4, carbs: 24, fat: 0.4)),
            on: today
        )
        _ = try service.logFood(
            FoodEntryDraft(meal: .lunch, name: "Oat Milk", source: .off, sourceRef: "1234567890", grams: 300, quantityText: "1 bottle", nutrition: NutritionTotals(kcal: 480, protein: 18, carbs: 72, fat: 12)),
            on: today
        )
        #expect(FoodSource.off.rawValue == "off")

        let byMeal = try service.mealTotals(on: today)
        #expect(byMeal[.breakfast] == NutritionTotals(kcal: 120, protein: 4, carbs: 24, fat: 0.4))
        #expect(byMeal[.lunch] == NutritionTotals(kcal: 480, protein: 18, carbs: 72, fat: 12))
        #expect(byMeal[.dinner] == .zero)
        #expect(byMeal[.snacks] == .zero)

        #expect(try service.dailyTotals(on: today) == NutritionTotals(kcal: 600, protein: 22, carbs: 96, fat: 12.4))

        try service.updateEntry(id: bEntry.id, meal: .dinner, grams: 160, nutrition: NutritionTotals(kcal: 240, protein: 8, carbs: 48, fat: 0.8))
        let updatedMeals = try service.mealTotals(on: today)
        #expect(updatedMeals[.breakfast] == .zero)
        #expect(updatedMeals[.dinner] == NutritionTotals(kcal: 240, protein: 8, carbs: 48, fat: 0.8))
        #expect(try service.dailyTotals(on: today).kcal == 720)

        let goal = try service.setGoal(FoodGoalDraft(kcal: 600, protein: 50, carbs: 100, fat: 20))
        #expect(goal.id == FoodGoal.dailyID)
        let progress = try service.dailyTotals(on: today).progress(against: goal.snapshot)
        #expect(progress.kcal?.isOverGoal == true)
        #expect(progress.kcal?.fraction == 1.2)
        #expect(progress.kcal?.clampedFraction == 1.0)
        #expect(progress.protein?.isOverGoal == false)
        #expect(progress.hasAnyOverGoal == true)

        try service.clearGoal()
        #expect(try service.currentGoal() == nil)

        try service.deleteEntry(id: bEntry.id)
        #expect(try service.dailyTotals(on: today).kcal == 480)
    }

    @Test func pastDateLoggingAllowedAndFutureDateBlocked() throws {
        let container = try makeInMemoryContainer()
        let t1 = Date(timeIntervalSince1970: 1_797_700_000)
        let cal = DayKey.isoCalendar(timeZone: utc)
        let today = DayKey.dayKey(for: t1, calendar: cal)
        let yesterday = today.addingDays(-1, calendar: cal)
        let tomorrow = today.addingDays(1, calendar: cal)

        let service = DietService(
            context: container.mainContext,
            clock: TestClock(t1),
            deviceID: "dev-1",
            calendarProvider: { cal }
        )

        let pastDraft = FoodEntryDraft(
            meal: .snacks,
            name: "Banana",
            source: .ifct,
            grams: 100,
            quantityText: "1 medium",
            nutrition: NutritionTotals(kcal: 110, protein: 1.2, carbs: 25, fat: 0.3)
        )
        let loggedPast = try service.logFood(pastDraft, on: yesterday)
        #expect(loggedPast.dayKey == yesterday.rawValue)
        #expect(try service.dailyTotals(on: yesterday).kcal == 110)

        #expect(throws: ValidationError.futureDate) {
            try service.logFood(pastDraft, on: tomorrow)
        }
    }
}
