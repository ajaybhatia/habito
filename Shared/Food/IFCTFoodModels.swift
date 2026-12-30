import Foundation

/// Per-100 g nutrient values from the IFCT 2017 seed schema.
nonisolated struct IFCTPer100g: Codable, Equatable, Hashable, Sendable {
    let energyKcal: Double
    let proteinG: Double
    let carbsG: Double
    let fatG: Double
    let fibreG: Double

    var nutritionTotals: NutritionTotals {
        NutritionTotals(kcal: energyKcal, protein: proteinG, carbs: carbsG, fat: fatG)
    }
}

/// A bundled IFCT 2017 food item with per-100 g nutrition values.
nonisolated struct IFCTFood: Codable, Equatable, Hashable, Sendable, Identifiable {
    let code: String
    let name: String
    let scientificName: String?
    let localNames: [String]
    let group: String?
    let tags: [String]
    let per100g: IFCTPer100g

    var id: String { code }

    init(
        code: String,
        name: String,
        scientificName: String? = nil,
        localNames: [String] = [],
        group: String? = nil,
        tags: [String] = [],
        per100g: IFCTPer100g
    ) {
        self.code = code
        self.name = name
        self.scientificName = scientificName
        self.localNames = localNames
        self.group = group
        self.tags = tags
        self.per100g = per100g
    }

    func nutrition(forGrams grams: Double) -> NutritionTotals {
        guard grams.isFinite, grams > 0 else { return .zero }
        return per100g.nutritionTotals.scaled(by: grams / 100.0)
    }
}

/// Curated household measure entry in `household-measures.json`.
nonisolated struct IFCTMeasureEntry: Codable, Equatable, Hashable, Sendable {
    let name: String
    let grams: Double
    let sourceNote: String?

    init(name: String, grams: Double, sourceNote: String? = nil) {
        self.name = name
        self.grams = grams
        self.sourceNote = sourceNote
    }
}

/// Serving option displayed in the food logger: curated household measure or gram preset.
nonisolated struct IFCTMeasureOption: Equatable, Hashable, Sendable, Identifiable {
    static let gramPresets: [Double] = [50, 100, 150, 200]

    let id: String
    let name: String
    let grams: Double
    let sourceNote: String?
    let isPreset: Bool

    static let standardPresets: [IFCTMeasureOption] = gramPresets.map { grams in
        let formatted = Int(grams)
        return IFCTMeasureOption(
            id: "preset-\(formatted)g",
            name: "\(formatted) g",
            grams: grams,
            sourceNote: nil,
            isPreset: true
        )
    }
}

nonisolated struct IFCTDatasetMeta: Codable, Equatable, Sendable {
    let source: String?
    let dataset: String?
    let attribution: String?
    let columnsDataset: String?
    let note: String?
    let license: String?
    let sha256: String?
    let count: Int?
}

nonisolated struct IFCTFoodsEnvelope: Codable, Equatable, Sendable {
    let meta: IFCTDatasetMeta?
    let foods: [IFCTFood]
}

nonisolated struct IFCTMeasuresEnvelope: Codable, Equatable, Sendable {
    let meta: IFCTDatasetMeta?
    let measures: [String: [IFCTMeasureEntry]]
}

nonisolated struct IFCTCookedDishesEnvelope: Codable, Equatable, Sendable {
    let meta: IFCTDatasetMeta?
    let foods: [IFCTFood]
    let measures: [String: [IFCTMeasureEntry]]
}
