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
            // Warm up once so simulator/Debug startup noise is not attributed to query cost.
            _ = repo.search(query)
            var results: [IFCTFood] = []
            var timings: [Duration] = []
            for _ in 0..<5 {
                let elapsed = clock.measure {
                    results = repo.search(query)
                }
                timings.append(elapsed)
            }
            #expect(!results.isEmpty, "Expected results for query '\(query)'")
            let best = timings.min()!
            #expect(best < .milliseconds(100), "Query '\(query)' best-of-5 took \(best), exceeding 100ms budget")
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

    // MARK: - QA edge cases and boundaries

    private func entryDraft(
        name: String = "Dal",
        grams: Double = 100,
        quantityText: String = "1 bowl",
        nutrition: NutritionTotals = NutritionTotals(kcal: 100, protein: 5, carbs: 10, fat: 2)
    ) -> FoodEntryDraft {
        FoodEntryDraft(
            meal: .lunch,
            name: name,
            source: .ifct,
            sourceRef: "A001",
            grams: grams,
            quantityText: quantityText,
            nutrition: nutrition
        )
    }

    private func date(iso: String) -> Date {
        let formatter = ISO8601DateFormatter()
        formatter.formatOptions = [.withInternetDateTime]
        return formatter.date(from: iso)!
    }

    @Test func customFoodValidationRejectsNonFiniteOutOfRangeAndTrimsWhitespace() throws {
        let emptyNames = ["", "   ", "\t\n\r "]
        for name in emptyNames {
            #expect(throws: DietValidationError.foodNameEmpty) {
                try DietValidator.validateCustomFood(
                    CustomFoodDraft(name: name, servingName: "1 scoop", servingGrams: 30, kcal: 100, protein: 1, carbs: 1, fat: 1)
                )
            }
            #expect(throws: DietValidationError.servingNameEmpty) {
                try DietValidator.validateCustomFood(
                    CustomFoodDraft(name: "Whey", servingName: name, servingGrams: 30, kcal: 100, protein: 1, carbs: 1, fat: 1)
                )
            }
        }

        let invalidServingGrams: [Double] = [.nan, .infinity, -.infinity, 0, -0.0, -1, -0.001, 25_001, 1_000_000]
        for grams in invalidServingGrams {
            #expect(throws: DietValidationError.invalidServingGrams) {
                try DietValidator.validateCustomFood(
                    CustomFoodDraft(name: "Whey", servingName: "1 scoop", servingGrams: grams, kcal: 100, protein: 1, carbs: 1, fat: 1)
                )
            }
        }

        let invalidNutrition: [Double] = [.nan, .infinity, -.infinity, -0.0001, -1, 100_001]
        for value in invalidNutrition {
            #expect(throws: DietValidationError.invalidNutritionValue) {
                try DietValidator.validateCustomFood(
                    CustomFoodDraft(name: "Whey", servingName: "1 scoop", servingGrams: 30, kcal: value, protein: 1, carbs: 1, fat: 1)
                )
            }
            #expect(throws: DietValidationError.invalidNutritionValue) {
                try DietValidator.validateCustomFood(
                    CustomFoodDraft(name: "Whey", servingName: "1 scoop", servingGrams: 30, kcal: 1, protein: value, carbs: 1, fat: 1)
                )
            }
            #expect(throws: DietValidationError.invalidNutritionValue) {
                try DietValidator.validateCustomFood(
                    CustomFoodDraft(name: "Whey", servingName: "1 scoop", servingGrams: 30, kcal: 1, protein: 1, carbs: value, fat: 1)
                )
            }
            #expect(throws: DietValidationError.invalidNutritionValue) {
                try DietValidator.validateCustomFood(
                    CustomFoodDraft(name: "Whey", servingName: "1 scoop", servingGrams: 30, kcal: 1, protein: 1, carbs: 1, fat: value)
                )
            }
        }

        // Exact maximum lengths and values are accepted; whitespace is trimmed and blank brand becomes nil.
        let name120 = String(repeating: "🍛", count: 120)
        let brand80 = String(repeating: "b", count: 80)
        let servingName40 = String(repeating: "s", count: 40)
        let accepted = try DietValidator.validateCustomFood(
            CustomFoodDraft(
                name: "  \(name120)  ",
                brand: brand80,
                servingName: "  \(servingName40)  ",
                servingGrams: 25_000,
                kcal: 100_000,
                protein: 0,
                carbs: 0,
                fat: 0
            )
        )
        #expect(accepted.name == name120)
        #expect(accepted.name.count == 120)
        #expect(accepted.brand == brand80)
        #expect(accepted.servingName == servingName40)
        #expect(accepted.servingGrams == 25_000)
        #expect(accepted.kcal == 100_000)

        #expect(throws: DietValidationError.foodNameTooLong) {
            try DietValidator.validateCustomFood(
                CustomFoodDraft(name: String(repeating: "🍛", count: 121), servingName: "1", servingGrams: 1, kcal: 0, protein: 0, carbs: 0, fat: 0)
            )
        }
        #expect(throws: DietValidationError.brandTooLong) {
            try DietValidator.validateCustomFood(
                CustomFoodDraft(name: "A", brand: String(repeating: "b", count: 81), servingName: "1", servingGrams: 1, kcal: 0, protein: 0, carbs: 0, fat: 0)
            )
        }
        #expect(throws: DietValidationError.servingNameTooLong) {
            try DietValidator.validateCustomFood(
                CustomFoodDraft(name: "A", servingName: String(repeating: "s", count: 41), servingGrams: 1, kcal: 0, protein: 0, carbs: 0, fat: 0)
            )
        }

        let blankBrand = try DietValidator.validateCustomFood(
            CustomFoodDraft(name: "  Poha  ", brand: " \t\n ", servingName: " 1 bowl ", servingGrams: 120, kcal: 130, protein: 2.5, carbs: 26, fat: 0.5)
        )
        #expect(blankBrand.name == "Poha")
        #expect(blankBrand.brand == nil)
        #expect(blankBrand.servingName == "1 bowl")

        let validErrors: [DietValidationError] = [
            .foodNameEmpty, .foodNameTooLong, .brandTooLong, .servingNameEmpty,
            .servingNameTooLong, .invalidServingGrams, .invalidNutritionValue,
            .quantityTextEmpty, .sourceRefTooLong, .invalidGrams, .invalidGoalTarget,
            .invalidCharacters,
        ]
        for error in validErrors {
            #expect(!error.localizedDescription.isEmpty)
        }
        #expect(DietValidationError.invalidServingGrams.localizedDescription.contains("25,000"))
        #expect(DietValidationError.invalidGrams.localizedDescription.contains("25,000"))
        #expect(DietValidationError.invalidNutritionValue.localizedDescription.contains("100,000"))
        #expect(DietValidationError.invalidGoalTarget.localizedDescription.contains("100,000"))
    }

    @Test func foodEntryValidationRejectsNonFiniteAndOutOfRangeValuesWithoutWriting() throws {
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

        let invalidGrams: [Double] = [.nan, .infinity, -.infinity, 0, -0.0, -1, -0.001, 25_001]
        for grams in invalidGrams {
            #expect(throws: DietValidationError.invalidGrams) {
                try service.logFood(entryDraft(grams: grams), on: today)
            }
        }

        let invalidNutrition: [Double] = [.nan, .infinity, -.infinity, -0.001, 100_001]
        for value in invalidNutrition {
            #expect(throws: DietValidationError.invalidNutritionValue) {
                try service.logFood(entryDraft(nutrition: NutritionTotals(kcal: value, protein: 1, carbs: 1, fat: 1)), on: today)
            }
            #expect(throws: DietValidationError.invalidNutritionValue) {
                try service.logFood(entryDraft(nutrition: NutritionTotals(kcal: 1, protein: value, carbs: 1, fat: 1)), on: today)
            }
            #expect(throws: DietValidationError.invalidNutritionValue) {
                try service.logFood(entryDraft(nutrition: NutritionTotals(kcal: 1, protein: 1, carbs: value, fat: 1)), on: today)
            }
            #expect(throws: DietValidationError.invalidNutritionValue) {
                try service.logFood(entryDraft(nutrition: NutritionTotals(kcal: 1, protein: 1, carbs: 1, fat: value)), on: today)
            }
        }

        #expect(throws: DietValidationError.foodNameEmpty) {
            try service.logFood(entryDraft(name: " \t\n "), on: today)
        }
        #expect(throws: DietValidationError.foodNameTooLong) {
            try service.logFood(entryDraft(name: String(repeating: "a", count: 121)), on: today)
        }
        #expect(throws: DietValidationError.quantityTextEmpty) {
            try service.logFood(entryDraft(quantityText: "   \n "), on: today)
        }

        #expect(try service.entries(on: today).isEmpty)
        #expect(try service.dailyTotals(on: today) == .zero)

        let normalized = try DietValidator.validateFoodEntry(
            entryDraft(
                name: "  Paneer  ",
                grams: 25_000,
                quantityText: "  \(String(repeating: "q", count: 70))  ",
                nutrition: NutritionTotals(kcal: 100_000, protein: 0, carbs: 0, fat: 0)
            )
        )
        #expect(normalized.name == "Paneer")
        #expect(normalized.quantityText == String(repeating: "q", count: 60))
        #expect(normalized.grams == 25_000)
        #expect(normalized.nutrition.kcal == 100_000)

        let logged = try service.logFood(entryDraft(name: "  Paneer  ", quantityText: "  1 bowl  "), on: today)
        #expect(logged.name == "Paneer")
        #expect(logged.quantityText == "1 bowl")
        #expect(logged.updatedAt == t1)
        #expect(logged.loggedAt == t1)
        #expect(logged.isDirty)
        #expect(logged.modifiedByDeviceID == "dev-1")
    }

    @Test func invalidUpdateEntryLeavesStoredEntryUntouched() throws {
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

        let entry = try service.logFood(
            entryDraft(name: "Idli", grams: 80, quantityText: "2 idli", nutrition: NutritionTotals(kcal: 120, protein: 4, carbs: 24, fat: 0.4)),
            on: today
        )
        entry.isDirty = false
        entry.modifiedByDeviceID = "remote-device"
        try container.mainContext.save()

        clock.current = t1.addingTimeInterval(300)
        #expect(throws: DietValidationError.invalidGrams) {
            try service.updateEntry(id: entry.id, grams: .nan)
        }
        #expect(throws: DietValidationError.invalidGrams) {
            try service.updateEntry(id: entry.id, grams: -1)
        }
        #expect(throws: DietValidationError.invalidGrams) {
            try service.updateEntry(id: entry.id, grams: 25_001)
        }
        #expect(throws: DietValidationError.invalidNutritionValue) {
            try service.updateEntry(id: entry.id, nutrition: NutritionTotals(kcal: .infinity, protein: 1, carbs: 1, fat: 1))
        }
        #expect(throws: DietValidationError.invalidNutritionValue) {
            try service.updateEntry(id: entry.id, nutrition: NutritionTotals(kcal: 100, protein: -0.1, carbs: 1, fat: 1))
        }
        #expect(throws: DietValidationError.quantityTextEmpty) {
            try service.updateEntry(id: entry.id, quantityText: "   ")
        }

        #expect(entry.meal == .lunch)
        #expect(entry.quantityText == "2 idli")
        #expect(entry.grams == 80)
        #expect(entry.kcal == 120)
        #expect(entry.updatedAt == t1)
        #expect(!entry.isDirty)
        #expect(entry.modifiedByDeviceID == "remote-device")
    }

    @Test func customFoodSearchMatchesNameAndBrandCaseAndDiacriticInsensitively() throws {
        let container = try makeInMemoryContainer()
        let t1 = Date(timeIntervalSince1970: 1_797_700_000)
        let cal = DayKey.isoCalendar(timeZone: utc)
        let service = DietService(
            context: container.mainContext,
            clock: TestClock(t1),
            deviceID: "dev-1",
            calendarProvider: { cal }
        )

        let kheer = try service.createCustomFood(
            CustomFoodDraft(name: "Kheer", brand: "Mithai Ghar", servingName: "1 bowl", servingGrams: 150, kcal: 210, protein: 6, carbs: 32, fat: 7)
        )
        let chat = try service.createCustomFood(
            CustomFoodDraft(name: "Sprouts Chāt", servingName: "1 cup", servingGrams: 100, kcal: 110, protein: 7, carbs: 18, fat: 1)
        )
        let poha = try service.createCustomFood(
            CustomFoodDraft(name: "  Poha  ", brand: "   ", servingName: "1 bowl", servingGrams: 120, kcal: 130, protein: 2.5, carbs: 26, fat: 0.5)
        )
        #expect(poha.name == "Poha")
        #expect(poha.brand == nil)

        #expect(try service.searchCustomFoods("KHEER").map(\.id) == [kheer.id])
        #expect(try service.searchCustomFoods("chāt").map(\.id) == [chat.id])
        #expect(try service.searchCustomFoods("CHAT").map(\.id) == [chat.id])
        #expect(try service.searchCustomFoods("mithai").map(\.id) == [kheer.id])
        #expect(try service.searchCustomFoods("does-not-exist").isEmpty)
        let allActive = try service.searchCustomFoods("   \t ")
        #expect(allActive.count == 3)
        #expect(allActive.map(\.name) == ["Kheer", "Poha", "Sprouts Chāt"])
    }

    @Test func softDeletedCustomFoodIsHiddenFromListAndSearchWhileEntrySnapshotRemains() throws {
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
            CustomFoodDraft(name: "Masala Chai", brand: "Home", servingName: "1 cup", servingGrams: 200, kcal: 120, protein: 4, carbs: 18, fat: 3)
        )
        let entry = try service.logCustomFood(food, meal: .breakfast, grams: 200, quantityText: "1 cup", on: today)

        clock.current = t1.addingTimeInterval(60)
        try service.deleteCustomFood(id: food.id)

        #expect(food.deletedAt == clock.current)
        #expect(food.updatedAt == clock.current)
        #expect(food.isDirty)
        #expect(food.modifiedByDeviceID == "dev-1")
        #expect(try service.activeCustomFoods().isEmpty)
        #expect(try service.searchCustomFoods("chai").isEmpty)
        #expect(try service.searchCustomFoods("home").isEmpty)
        #expect(try service.searchCustomFoods("").isEmpty)

        let allFoods = try container.mainContext.fetch(FetchDescriptor<CustomFood>())
        #expect(allFoods.count == 1)
        #expect(allFoods.first?.deletedAt == clock.current)

        #expect(throws: StoreError.notFound) {
            try service.updateCustomFood(
                id: food.id,
                draft: CustomFoodDraft(name: "Renamed", servingName: "1 cup", servingGrams: 200, kcal: 150, protein: 5, carbs: 20, fat: 4)
            )
        }
        #expect(throws: StoreError.notFound) {
            try service.deleteCustomFood(id: food.id)
        }

        let entries = try service.entries(on: today)
        #expect(entries.count == 1)
        let snapshot = try #require(entries.first?.snapshot)
        #expect(snapshot.id == entry.id)
        #expect(snapshot.name == "Masala Chai")
        #expect(snapshot.source == .custom)
        #expect(snapshot.sourceRef == food.id.uuidString)
        #expect(snapshot.grams == 200)
        #expect(snapshot.quantityText == "1 cup")
        #expect(snapshot.kcal == 120)
        #expect(snapshot.protein == 4)
        #expect(snapshot.carbs == 18)
        #expect(snapshot.fat == 3)
        #expect(try service.dailyTotals(on: today) == NutritionTotals(kcal: 120, protein: 4, carbs: 18, fat: 3))
    }

    @Test func updatingAndDeletingEntryStampsTombstoneAndHidesFromTotals() throws {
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

        let entry = try service.logFood(entryDraft(), on: today)

        clock.current = t1.addingTimeInterval(60)
        let updated = try service.updateEntry(
            id: entry.id,
            meal: .dinner,
            quantityText: "  2 bowls  ",
            grams: 150,
            nutrition: NutritionTotals(kcal: 250, protein: 8, carbs: 40, fat: 4)
        )
        #expect(updated.id == entry.id)
        #expect(updated.meal == .dinner)
        #expect(updated.quantityText == "2 bowls")
        #expect(updated.grams == 150)
        #expect(updated.loggedAt == t1)
        #expect(updated.updatedAt == clock.current)
        #expect(updated.isDirty)
        #expect(updated.modifiedByDeviceID == "dev-1")
        let updatedMeals = try service.mealTotals(on: today)
        #expect(updatedMeals[.breakfast] == .zero)
        #expect(updatedMeals[.lunch] == .zero)
        #expect(updatedMeals[.dinner] == NutritionTotals(kcal: 250, protein: 8, carbs: 40, fat: 4))
        #expect(try service.dailyTotals(on: today) == NutritionTotals(kcal: 250, protein: 8, carbs: 40, fat: 4))

        clock.current = t1.addingTimeInterval(120)
        try service.deleteEntry(id: entry.id)

        #expect(entry.deletedAt == clock.current)
        #expect(entry.updatedAt == clock.current)
        #expect(entry.isDirty)
        #expect(entry.modifiedByDeviceID == "dev-1")
        #expect(try service.entries(on: today).isEmpty)
        #expect(try service.entries(on: today, meal: .dinner).isEmpty)
        #expect(try service.dailyTotals(on: today) == .zero)
        #expect(try service.mealTotals(on: today).values.allSatisfy { $0 == .zero })

        let snapshot = try #require(entry.snapshot)
        #expect(snapshot.deletedAt == clock.current)
        #expect(snapshot.name == "Dal")
        #expect(snapshot.kcal == 250)

        let allEntries = try container.mainContext.fetch(FetchDescriptor<FoodEntry>())
        #expect(allEntries.count == 1)
        #expect(allEntries.first?.deletedAt == clock.current)

        #expect(throws: StoreError.notFound) {
            try service.updateEntry(id: entry.id, grams: 200)
        }
        #expect(throws: StoreError.notFound) {
            try service.deleteEntry(id: entry.id)
        }
    }

    @Test func goalValidationIdempotentUpdatesAndResurrectionKeepSingleDeterministicRow() throws {
        let container = try makeInMemoryContainer()
        let t1 = Date(timeIntervalSince1970: 1_797_700_000)
        let clock = TestClock(t1)
        let cal = DayKey.isoCalendar(timeZone: utc)
        let service = DietService(
            context: container.mainContext,
            clock: clock,
            deviceID: "dev-1",
            calendarProvider: { cal }
        )

        let invalidTargets: [Double] = [0, -0.0, -1, .nan, .infinity, -.infinity, 100_001]
        for bad in invalidTargets {
            #expect(throws: DietValidationError.invalidGoalTarget) {
                try service.setGoal(FoodGoalDraft(kcal: bad, protein: 10))
            }
            #expect(throws: DietValidationError.invalidGoalTarget) {
                try service.setGoal(FoodGoalDraft(kcal: 10, protein: bad))
            }
            #expect(throws: DietValidationError.invalidGoalTarget) {
                try service.setGoal(FoodGoalDraft(kcal: 10, carbs: bad))
            }
            #expect(throws: DietValidationError.invalidGoalTarget) {
                try service.setGoal(FoodGoalDraft(kcal: 10, fat: bad))
            }
        }
        #expect(try service.currentGoal() == nil)
        #expect(try container.mainContext.fetch(FetchDescriptor<FoodGoal>()).isEmpty)

        let first = try service.setGoal(FoodGoalDraft(kcal: 2000, protein: 100, carbs: 250, fat: 60))
        #expect(first.id == FoodGoal.dailyID)
        #expect(first.id == DeterministicID.uuidV5(namespace: FoodGoal.namespace, name: "daily"))
        #expect(first.updatedAt == t1)
        #expect(first.deletedAt == nil)
        #expect(first.isDirty)
        #expect(first.modifiedByDeviceID == "dev-1")

        clock.current = t1.addingTimeInterval(120)
        let second = try service.setGoal(FoodGoalDraft(kcal: 1800, protein: 90, carbs: nil, fat: 50))
        #expect(second.id == first.id)
        #expect(second.id == FoodGoal.dailyID)
        #expect(second.updatedAt == clock.current)
        #expect(second.kcal == 1800)
        #expect(second.protein == 90)
        #expect(second.carbs == nil)
        #expect(second.fat == 50)
        #expect(second.deletedAt == nil)
        #expect(try container.mainContext.fetch(FetchDescriptor<FoodGoal>()).count == 1)

        #expect(throws: DietValidationError.invalidGoalTarget) {
            try service.setGoal(FoodGoalDraft(kcal: .nan))
        }
        #expect(try service.currentGoal()?.kcal == 1800)

        clock.current = t1.addingTimeInterval(240)
        try service.clearGoal()
        #expect(try service.currentGoal() == nil)
        let cleared = try #require(try container.mainContext.fetch(FetchDescriptor<FoodGoal>()).first)
        #expect(cleared.id == FoodGoal.dailyID)
        #expect(cleared.deletedAt == clock.current)
        #expect(cleared.updatedAt == clock.current)
        #expect(cleared.isDirty)

        clock.current = t1.addingTimeInterval(300)
        try service.clearGoal()
        let stillCleared = try #require(try container.mainContext.fetch(FetchDescriptor<FoodGoal>()).first)
        #expect(stillCleared.deletedAt == t1.addingTimeInterval(240))
        #expect(try container.mainContext.fetch(FetchDescriptor<FoodGoal>()).count == 1)

        clock.current = t1.addingTimeInterval(360)
        let resurrected = try service.setGoal(FoodGoalDraft(kcal: 2200, protein: 110, carbs: 260, fat: 70))
        #expect(resurrected.id == FoodGoal.dailyID)
        #expect(resurrected.deletedAt == nil)
        #expect(resurrected.updatedAt == clock.current)
        #expect(try container.mainContext.fetch(FetchDescriptor<FoodGoal>()).count == 1)
        #expect(try service.currentGoal()?.kcal == 2200)

        let noGoalProgress = NutritionTotals(kcal: 500, protein: 10, carbs: 20, fat: 5).progress(against: nil)
        #expect(noGoalProgress.kcal == nil)
        #expect(noGoalProgress.protein == nil)
        #expect(noGoalProgress.carbs == nil)
        #expect(noGoalProgress.fat == nil)
        #expect(!noGoalProgress.hasAnyOverGoal)
        let zeroTarget = GoalProgress(actual: 10, target: 0)
        #expect(zeroTarget.fraction == 0)
        #expect(zeroTarget.clampedFraction == 0)
        #expect(!zeroTarget.isOverGoal)
    }

    @Test func futureDateBlockedAcrossDSTAndTimeZoneBoundaries() throws {
        let newYork = TimeZone(identifier: "America/New_York")!
        let nyCal = DayKey.isoCalendar(timeZone: newYork)
        let container = try makeInMemoryContainer()
        let clock = TestClock(date(iso: "2026-03-08T04:59:59Z"))
        let service = DietService(
            context: container.mainContext,
            clock: clock,
            deviceID: "dev-1",
            calendarProvider: { nyCal }
        )
        let draft = entryDraft(name: "Banana")

        // 2026-03-08T04:59:59Z is 2026-03-07 23:59:59 EST (just before midnight and DST spring-forward day).
        #expect(DayKey.dayKey(for: clock.current, calendar: nyCal) == DayKey(year: 2026, month: 3, day: 7))
        #expect(throws: ValidationError.futureDate) {
            try service.logFood(draft, on: DayKey(year: 2026, month: 3, day: 8))
        }
        #expect(throws: ValidationError.futureDate) {
            try service.logFood(draft, on: DayKey(year: 2026, month: 3, day: 9))
        }
        _ = try service.logFood(draft, on: DayKey(year: 2026, month: 3, day: 7))

        // Exact local midnight on the spring-forward day (2026-03-08T05:00:00Z, still EST).
        clock.current = date(iso: "2026-03-08T05:00:00Z")
        #expect(DayKey.dayKey(for: clock.current, calendar: nyCal) == DayKey(year: 2026, month: 3, day: 8))
        _ = try service.logFood(draft, on: DayKey(year: 2026, month: 3, day: 8))
        #expect(throws: ValidationError.futureDate) {
            try service.logFood(draft, on: DayKey(year: 2026, month: 3, day: 9))
        }

        // After spring-forward (2026-03-09T03:30:00Z is 2026-03-08 23:30 EDT, UTC-4).
        clock.current = date(iso: "2026-03-09T03:30:00Z")
        #expect(DayKey.dayKey(for: clock.current, calendar: nyCal) == DayKey(year: 2026, month: 3, day: 8))
        #expect(throws: ValidationError.futureDate) {
            try service.logFood(draft, on: DayKey(year: 2026, month: 3, day: 9))
        }

        // Fall-back (2026-11-02T04:30:00Z is 2026-11-01 23:30 EST, UTC-5).
        clock.current = date(iso: "2026-11-02T04:30:00Z")
        #expect(DayKey.dayKey(for: clock.current, calendar: nyCal) == DayKey(year: 2026, month: 11, day: 1))
        _ = try service.logFood(draft, on: DayKey(year: 2026, month: 11, day: 1))
        #expect(throws: ValidationError.futureDate) {
            try service.logFood(draft, on: DayKey(year: 2026, month: 11, day: 2))
        }

        // Same instant is 2026-12-22 in Kiritimati (UTC+14) and 2026-12-20 in Pago Pago (UTC-11).
        let instant = date(iso: "2026-12-21T10:30:00Z")
        let kiritimati = TimeZone(identifier: "Pacific/Kiritimati")!
        let pagoPago = TimeZone(identifier: "Pacific/Pago_Pago")!
        #expect(DayKey.dayKey(for: instant, calendar: DayKey.isoCalendar(timeZone: kiritimati)) == DayKey(year: 2026, month: 12, day: 22))
        #expect(DayKey.dayKey(for: instant, calendar: DayKey.isoCalendar(timeZone: pagoPago)) == DayKey(year: 2026, month: 12, day: 20))

        let kiriContainer = try makeInMemoryContainer()
        let kiriService = DietService(
            context: kiriContainer.mainContext,
            clock: TestClock(instant),
            deviceID: "dev-kiri",
            calendarProvider: { DayKey.isoCalendar(timeZone: kiritimati) }
        )
        _ = try kiriService.logFood(draft, on: DayKey(year: 2026, month: 12, day: 22))
        #expect(throws: ValidationError.futureDate) {
            try kiriService.logFood(draft, on: DayKey(year: 2026, month: 12, day: 23))
        }

        let pagoContainer = try makeInMemoryContainer()
        let pagoService = DietService(
            context: pagoContainer.mainContext,
            clock: TestClock(instant),
            deviceID: "dev-pago",
            calendarProvider: { DayKey.isoCalendar(timeZone: pagoPago) }
        )
        _ = try pagoService.logFood(draft, on: DayKey(year: 2026, month: 12, day: 20))
        #expect(throws: ValidationError.futureDate) {
            try pagoService.logFood(draft, on: DayKey(year: 2026, month: 12, day: 21))
        }

        // Editing a stored future-dated entry is also blocked.
        let futureEntry = FoodEntry(
            dayKey: DayKey(year: 2026, month: 12, day: 23).rawValue,
            mealRaw: MealType.lunch.rawValue,
            name: "Future Food",
            sourceRaw: FoodSource.ifct.rawValue,
            grams: 100,
            quantityText: "100 g",
            kcal: 100,
            protein: 1,
            carbs: 1,
            fat: 1,
            loggedAt: instant,
            updatedAt: instant,
            modifiedByDeviceID: "dev-kiri"
        )
        kiriContainer.mainContext.insert(futureEntry)
        try kiriContainer.mainContext.save()
        #expect(throws: ValidationError.futureDate) {
            try kiriService.updateEntry(id: futureEntry.id, grams: 200)
        }
        #expect(futureEntry.grams == 100)
    }

    @Test func searchLatencyWithDiacriticsAndLocalNamesStaysUnder100ms() {
        let repo = IFCTFoodRepository(foods: makeSyntheticFoods(count: 528))
        let queries = ["sambar", "SĀMBĀR", "  Sāmbār  ", "sāmbār 521", "dal", "roti", "specius", "local52", "indian", "tag12"]
        let clock = ContinuousClock()

        for query in queries {
            // Warm up once so simulator/Debug startup noise is not attributed to query cost.
            _ = repo.search(query)
            var results: [IFCTFood] = []
            var timings: [Duration] = []
            for _ in 0..<5 {
                let elapsed = clock.measure {
                    results = repo.search(query)
                }
                timings.append(elapsed)
            }
            #expect(!results.isEmpty, "Expected results for query '\(query)'")
            let best = timings.min()!
            #expect(best < .milliseconds(100), "Query '\(query)' best-of-5 took \(best), exceeding 100ms budget")
        }

        #expect(repo.search("SĀMBĀR 521").map(\.code) == ["F0521"])
        #expect(repo.search("SAMBAR").count == 50)
        #expect(repo.search("sambar", limit: 0).isEmpty)
        #expect(repo.search("sambar", limit: -5).isEmpty)
        #expect(repo.search("sambar", limit: 1).count == 1)
        #expect(repo.search("   ").count == 50)
    }

    @Test func unknownFoodCodeReturnsPresetsOnlyAndIFCTNutritionHandlesBoundaries() {
        let repo = IFCTFoodRepository(
            foods: makeSampleFoods(),
            measuresByCode: [
                "B001": [IFCTMeasureEntry(name: "1 roti", grams: 35, sourceNote: "Medium phulka")],
            ]
        )

        let unknownOptions = repo.measureOptions(for: "UNKNOWN-CODE")
        #expect(unknownOptions.count == 4)
        #expect(unknownOptions.map(\.grams) == [50, 100, 150, 200])
        #expect(unknownOptions.map(\.name) == ["50 g", "100 g", "150 g", "200 g"])
        #expect(unknownOptions.map(\.id) == ["preset-50g", "preset-100g", "preset-150g", "preset-200g"])
        #expect(unknownOptions.allSatisfy { $0.isPreset })
        #expect(unknownOptions.allSatisfy { $0.sourceNote == nil })
        #expect(repo.food(code: "UNKNOWN-CODE") == nil)

        let foodWithoutMeasures = repo.measureOptions(for: "C001")
        #expect(foodWithoutMeasures.count == 4)
        #expect(foodWithoutMeasures.allSatisfy { $0.isPreset })
        #expect(foodWithoutMeasures.map(\.grams) == [50, 100, 150, 200])

        let paneer = repo.food(code: "C001")!
        #expect(paneer.nutrition(forGrams: 100) == paneer.per100g.nutritionTotals)
        let half = paneer.nutrition(forGrams: 50)
        #expect(abs(half.kcal - 132.5) < 0.001)
        #expect(abs(half.protein - 9.15) < 0.001)
        #expect(abs(half.carbs - 1.7) < 0.001)
        #expect(abs(half.fat - 10.4) < 0.001)
        #expect(paneer.nutrition(forGrams: 0) == .zero)
        #expect(paneer.nutrition(forGrams: -25) == .zero)
        #expect(paneer.nutrition(forGrams: .nan) == .zero)
        #expect(paneer.nutrition(forGrams: .infinity) == .zero)
        #expect(paneer.nutrition(forGrams: -.infinity) == .zero)

        let emptyRepo = IFCTFoodRepository(bundle: Bundle(for: TestClock.self))
        #expect(emptyRepo.search("dal").isEmpty)
        #expect(emptyRepo.food(code: "A001") == nil)
        #expect(emptyRepo.measureOptions(for: "A001").map(\.grams) == [50, 100, 150, 200])
    }

    @Test func dietRecordsPersistAcrossContainerReopen() throws {
        let dir = FileManager.default.temporaryDirectory
            .appendingPathComponent("habito-diet-persist-\(UUID().uuidString)", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: dir) }
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        let storeURL = dir.appendingPathComponent("Diet.store")

        let t1 = Date(timeIntervalSince1970: 1_797_700_000)
        let cal = DayKey.isoCalendar(timeZone: utc)
        let today = DayKey.dayKey(for: t1, calendar: cal)
        let customFoodID: UUID
        let entryID: UUID
        let deletedFoodID: UUID

        do {
            let schema = Schema(DietSchema.models)
            let config = ModelConfiguration("DietPersist", schema: schema, url: storeURL, cloudKitDatabase: .none)
            let container = try ModelContainer(for: schema, configurations: [config])
            let service = DietService(
                context: container.mainContext,
                clock: TestClock(t1),
                deviceID: "dev-persist",
                calendarProvider: { cal }
            )

            let food = try service.createCustomFood(
                CustomFoodDraft(name: "Ghar Dal", brand: "Home", servingName: "1 katori", servingGrams: 150, kcal: 180, protein: 10, carbs: 26, fat: 4)
            )
            let entry = try service.logCustomFood(food, meal: .lunch, grams: 150, quantityText: "1 katori", on: today)
            let deletedFood = try service.createCustomFood(
                CustomFoodDraft(name: "Removed Food", servingName: "1 piece", servingGrams: 20, kcal: 50, protein: 1, carbs: 9, fat: 1)
            )
            try service.deleteCustomFood(id: deletedFood.id)
            _ = try service.setGoal(FoodGoalDraft(kcal: 2000, protein: 100, carbs: 250, fat: 60))
            customFoodID = food.id
            entryID = entry.id
            deletedFoodID = deletedFood.id
        }

        do {
            let schema = Schema(DietSchema.models)
            let config = ModelConfiguration("DietPersist", schema: schema, url: storeURL, cloudKitDatabase: .none)
            let container = try ModelContainer(for: schema, configurations: [config])
            let service = DietService(
                context: container.mainContext,
                clock: TestClock(t1.addingTimeInterval(3600)),
                deviceID: "dev-persist",
                calendarProvider: { cal }
            )

            let foods = try service.activeCustomFoods()
            #expect(foods.map(\.id) == [customFoodID])
            #expect(foods.first?.name == "Ghar Dal")
            #expect(foods.first?.brand == "Home")
            #expect(try service.searchCustomFoods("removed").isEmpty)
            let allFoods = try container.mainContext.fetch(FetchDescriptor<CustomFood>())
            #expect(allFoods.count == 2)
            #expect(allFoods.first { $0.id == deletedFoodID }?.deletedAt == t1)

            let entries = try service.entries(on: today)
            #expect(entries.map(\.id) == [entryID])
            let entry = try #require(entries.first)
            #expect(entry.name == "Ghar Dal")
            #expect(entry.grams == 150)
            #expect(entry.kcal == 180)
            #expect(entry.protein == 10)
            #expect(entry.carbs == 26)
            #expect(entry.fat == 4)
            #expect(try service.dailyTotals(on: today) == NutritionTotals(kcal: 180, protein: 10, carbs: 26, fat: 4))

            let goal = try #require(try service.currentGoal())
            #expect(goal.id == FoodGoal.dailyID)
            #expect(goal.kcal == 2000)
            #expect(goal.protein == 100)
            #expect(goal.carbs == 250)
            #expect(goal.fat == 60)
            #expect(goal.deletedAt == nil)
        }
    }

    // MARK: - Fix cycle 1 hardening tests

    @Test func logCustomFoodRejectsInvalidGramsWithoutTrapping() throws {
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

        let food = try service.createCustomFood(
            CustomFoodDraft(name: "Oats", servingName: "1 bowl", servingGrams: 50, kcal: 190, protein: 7, carbs: 33, fat: 3)
        )

        let invalidGrams: [Double] = [.nan, .infinity, -.infinity, 1e25, 0, -10, 25_001]
        for grams in invalidGrams {
            #expect(throws: DietValidationError.invalidGrams) {
                try service.logCustomFood(food, meal: .breakfast, grams: grams, quantityText: nil, on: today)
            }
        }
        #expect(try service.entries(on: today).isEmpty)
    }

    @Test func sourceRefValidationTrimsEnforcesBoundsAndRejectsControlCharacters() throws {
        let valid128 = String(repeating: "a", count: 128)
        let validated = try DietValidator.validateFoodEntry(
            FoodEntryDraft(
                meal: .lunch,
                name: "Dal",
                source: .off,
                sourceRef: "  \(valid128)  ",
                grams: 100,
                quantityText: "100 g",
                nutrition: NutritionTotals(kcal: 100, protein: 5, carbs: 10, fat: 2)
            )
        )
        #expect(validated.sourceRef == valid128)

        let emptyRef = try DietValidator.validateFoodEntry(
            FoodEntryDraft(
                meal: .lunch,
                name: "Dal",
                source: .custom,
                sourceRef: "  \t\n  ",
                grams: 100,
                quantityText: "100 g",
                nutrition: NutritionTotals(kcal: 100, protein: 5, carbs: 10, fat: 2)
            )
        )
        #expect(emptyRef.sourceRef == nil)

        #expect(throws: DietValidationError.sourceRefTooLong) {
            try DietValidator.validateFoodEntry(
                FoodEntryDraft(
                    meal: .lunch,
                    name: "Dal",
                    source: .off,
                    sourceRef: String(repeating: "a", count: 129),
                    grams: 100,
                    quantityText: "100 g",
                    nutrition: NutritionTotals(kcal: 100, protein: 5, carbs: 10, fat: 2)
                )
            )
        }

        let badRefs = ["abc\u{0000}def", "abc\u{0007}def", "abc\u{007F}def", "abc\u{FEFF}def", "abc\u{202E}def"]
        for bad in badRefs {
            #expect(throws: DietValidationError.invalidCharacters) {
                try DietValidator.validateFoodEntry(
                    FoodEntryDraft(
                        meal: .lunch,
                        name: "Dal",
                        source: .off,
                        sourceRef: bad,
                        grams: 100,
                        quantityText: "100 g",
                        nutrition: NutritionTotals(kcal: 100, protein: 5, carbs: 10, fat: 2)
                    )
                )
            }
        }
    }

    @Test func dietValidatorRejectsControlCharactersInTextFields() throws {
        let payloads = ["a\u{0000}b", "a\u{001F}b", "a\u{007F}b", "a\u{009F}b", "a\u{FEFF}b", "a\u{202E}b"]
        for bad in payloads {
            #expect(throws: DietValidationError.invalidCharacters) {
                try DietValidator.validateCustomFood(
                    CustomFoodDraft(name: bad, servingName: "1 cup", servingGrams: 100, kcal: 100, protein: 1, carbs: 1, fat: 1)
                )
            }
            #expect(throws: DietValidationError.invalidCharacters) {
                try DietValidator.validateCustomFood(
                    CustomFoodDraft(name: "Dal", brand: bad, servingName: "1 cup", servingGrams: 100, kcal: 100, protein: 1, carbs: 1, fat: 1)
                )
            }
            #expect(throws: DietValidationError.invalidCharacters) {
                try DietValidator.validateCustomFood(
                    CustomFoodDraft(name: "Dal", servingName: bad, servingGrams: 100, kcal: 100, protein: 1, carbs: 1, fat: 1)
                )
            }
            #expect(throws: DietValidationError.invalidCharacters) {
                try DietValidator.validateFoodEntry(entryDraft(name: bad))
            }
            #expect(throws: DietValidationError.invalidCharacters) {
                try DietValidator.validateFoodEntry(entryDraft(quantityText: bad))
            }
        }
    }

    @Test func customFoodAndSnapshotNutritionReturnZeroForInvalidInputs() {
        let now = Date(timeIntervalSince1970: 1_797_700_000)
        let food = CustomFood(
            name: "Paneer",
            servingName: "100 g",
            servingGrams: 100,
            kcal: 265,
            protein: 18,
            carbs: 3,
            fat: 20,
            updatedAt: now,
            modifiedByDeviceID: "dev-1"
        )
        let snapshot = food.snapshot

        let badGrams: [Double] = [.nan, .infinity, -.infinity, 0, -50]
        for grams in badGrams {
            #expect(food.nutrition(forGrams: grams) == .zero)
            #expect(snapshot.nutrition(forGrams: grams) == .zero)
        }

        let badServingValues: [Double] = [.nan, .infinity, -.infinity, 0, -100]
        for serving in badServingValues {
            let badFood = CustomFood(
                name: "Bad",
                servingName: "1 unit",
                servingGrams: serving,
                kcal: 100,
                protein: 1,
                carbs: 1,
                fat: 1,
                updatedAt: now,
                modifiedByDeviceID: "dev-1"
            )
            #expect(badFood.nutrition(forGrams: 50) == .zero)
            #expect(badFood.snapshot.nutrition(forGrams: 50) == .zero)
        }
    }

    @Test func corruptMeasuresJSONFallsBackToEmptyWithoutDroppingFoods() throws {
        let foodsJSON = """
        {
          "meta": {
            "source": "ICMR-NIN IFCT 2017",
            "attribution": "ICMR-NIN",
            "columnsDataset": "@ifct2017/columns",
            "note": "Seed dataset",
            "count": 1
          },
          "foods": [
            {
              "code": "X001",
              "name": "Idli, Steamed",
              "scientificName": null,
              "localNames": ["Iddali"],
              "group": "Cereals",
              "tags": ["breakfast"],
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
        let corruptMeasures = "{ not valid json".data(using: .utf8)!

        let repo = try IFCTFoodRepository(foodsData: foodsJSON, measuresData: corruptMeasures)
        #expect(repo.foods.count == 1)
        #expect(repo.food(code: "X001")?.name == "Idli, Steamed")
        #expect(repo.meta?.attribution == "ICMR-NIN")
        #expect(repo.meta?.columnsDataset == "@ifct2017/columns")
        #expect(repo.meta?.note == "Seed dataset")
        #expect(repo.measuresMeta == nil)
        let options = repo.measureOptions(for: "X001")
        #expect(options.count == 4)
        #expect(options.allSatisfy { $0.isPreset })
    }

    @Test func cookedDishesMergeIntoRepositoryAndMatchAliases() throws {
        let foodsJSON = """
        {
          "meta": { "source": "ICMR-NIN" },
          "foods": [
            {
              "code": "A001",
              "name": "Wheat, whole",
              "scientificName": null,
              "localNames": ["Gehu"],
              "group": "Cereals",
              "tags": ["grain"],
              "per100g": { "energyKcal": 320, "proteinG": 10.6, "carbsG": 64.7, "fatG": 1.5, "fibreG": 11.2 }
            }
          ]
        }
        """.data(using: .utf8)!
        let cookedJSON = """
        {
          "meta": { "source": "Curated cooked dishes" },
          "foods": [
            {
              "code": "CD001",
              "name": "Veg Dalia (Vegetable Broken Wheat Porridge)",
              "scientificName": null,
              "localNames": ["Veg Daliya"],
              "group": "Cooked Indian Dishes",
              "tags": ["breakfast", "dalia", "broken wheat"],
              "per100g": { "energyKcal": 95, "proteinG": 2.9, "carbsG": 16.5, "fatG": 1.8, "fibreG": 3.0 }
            }
          ],
          "measures": {
            "CD001": [
              { "name": "1 bowl", "grams": 250, "sourceNote": "Standard home bowl" }
            ]
          }
        }
        """.data(using: .utf8)!

        let repo = try IFCTFoodRepository(foodsData: foodsJSON, cookedDishesData: cookedJSON)
        #expect(repo.foods.count == 2)
        #expect(repo.search("veg dalia").first?.code == "CD001")
        #expect(repo.search("daliya").first?.code == "CD001")
        #expect(repo.search("broken wheat").first?.code == "CD001")
        let measures = repo.measureOptions(for: "CD001")
        #expect(measures.first?.name == "1 bowl")
        #expect(measures.first?.grams == 250)
    }
}
