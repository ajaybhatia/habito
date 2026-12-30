import Foundation

/// Fast offline search index over bundled IFCT foods.
/// Pre-folds strings once at initialization for case- and diacritic-insensitive matching.
nonisolated final class IFCTFoodSearchIndex: Sendable {
    private struct IndexedFood: Sendable {
        let food: IFCTFood
        let nameFolded: String
        let nameLength: Int
        let nameWords: [String]
        let localNamesFolded: [String]
        let scientificFolded: String?
        let tagsFolded: [String]
    }

    private static let foldLocale = Locale(identifier: "en_US_POSIX")
    private let entries: [IndexedFood]

    init(foods: [IFCTFood]) {
        self.entries = foods.map { food in
            let nameFolded = Self.fold(food.name)
            let nameWords = nameFolded
                .split { !$0.isLetter && !$0.isNumber }
                .map(String.init)
            let localFolded = food.localNames.map(Self.fold).filter { !$0.isEmpty }
            let scientificFolded = food.scientificName.map(Self.fold).flatMap { $0.isEmpty ? nil : $0 }
            let tagsFolded = food.tags.map(Self.fold).filter { !$0.isEmpty }
            return IndexedFood(
                food: food,
                nameFolded: nameFolded,
                nameLength: nameFolded.count,
                nameWords: nameWords,
                localNamesFolded: localFolded,
                scientificFolded: scientificFolded,
                tagsFolded: tagsFolded
            )
        }
    }

    var count: Int { entries.count }

    /// Searches English name, local names, scientific name, and tags.
    /// Prefix matches are ranked strictly ahead of substring matches.
    func search(_ query: String, limit: Int = 50) -> [IFCTFood] {
        guard limit > 0 else { return [] }
        let normalizedQuery = Self.fold(query)
        guard !normalizedQuery.isEmpty else {
            return Array(entries.prefix(limit).map(\.food))
        }

        var scored: [(rank: Int, nameLength: Int, food: IFCTFood)] = []
        scored.reserveCapacity(min(entries.count, limit * 2))

        for entry in entries {
            guard let rank = Self.rank(entry: entry, query: normalizedQuery) else {
                continue
            }
            scored.append((rank: rank, nameLength: entry.nameLength, food: entry.food))
        }

        scored.sort { lhs, rhs in
            if lhs.rank != rhs.rank {
                return lhs.rank < rhs.rank
            }
            if lhs.nameLength != rhs.nameLength {
                return lhs.nameLength < rhs.nameLength
            }
            return lhs.food.name.localizedCaseInsensitiveCompare(rhs.food.name) == .orderedAscending
        }

        if scored.count > limit {
            return scored.prefix(limit).map(\.food)
        }
        return scored.map(\.food)
    }

    private static func rank(entry: IndexedFood, query: String) -> Int? {
        if entry.nameFolded.hasPrefix(query) {
            return 0
        }
        if entry.nameWords.contains(where: { $0.hasPrefix(query) }) {
            return 1
        }
        if entry.localNamesFolded.contains(where: { $0.hasPrefix(query) })
            || (entry.scientificFolded?.hasPrefix(query) ?? false)
            || entry.tagsFolded.contains(where: { $0.hasPrefix(query) })
        {
            return 2
        }
        if entry.nameFolded.contains(query) {
            return 3
        }
        if entry.localNamesFolded.contains(where: { $0.contains(query) })
            || (entry.scientificFolded?.contains(query) ?? false)
            || entry.tagsFolded.contains(where: { $0.contains(query) })
        {
            return 4
        }
        return nil
    }

    static func fold(_ value: String) -> String {
        value
            .trimmingCharacters(in: .whitespacesAndNewlines)
            .folding(options: [.caseInsensitive, .diacriticInsensitive], locale: foldLocale)
    }
}

/// Offline repository for bundled IFCT 2017 foods and curated household measures.
nonisolated final class IFCTFoodRepository: Sendable {
    let foods: [IFCTFood]
    let meta: IFCTDatasetMeta?
    let measuresMeta: IFCTDatasetMeta?
    private let foodsByCode: [String: IFCTFood]
    private let measuresByCode: [String: [IFCTMeasureEntry]]
    private let searchIndex: IFCTFoodSearchIndex

    init(
        foods: [IFCTFood],
        measuresByCode: [String: [IFCTMeasureEntry]] = [:],
        meta: IFCTDatasetMeta? = nil,
        measuresMeta: IFCTDatasetMeta? = nil
    ) {
        self.foods = foods
        self.meta = meta
        self.measuresMeta = measuresMeta
        var byCode: [String: IFCTFood] = [:]
        byCode.reserveCapacity(foods.count)
        for food in foods {
            byCode[food.code] = food
        }
        self.foodsByCode = byCode
        self.measuresByCode = measuresByCode
        self.searchIndex = IFCTFoodSearchIndex(foods: foods)
    }

    convenience init(
        foodsData: Data,
        measuresData: Data? = nil,
        cookedDishesData: Data? = nil
    ) throws {
        let decoder = JSONDecoder()
        let foodsEnvelope = try decoder.decode(IFCTFoodsEnvelope.self, from: foodsData)
        let measuresEnvelope = measuresData.flatMap {
            try? decoder.decode(IFCTMeasuresEnvelope.self, from: $0)
        }
        let cookedEnvelope = cookedDishesData.flatMap {
            try? decoder.decode(IFCTCookedDishesEnvelope.self, from: $0)
        }
        var combinedFoods = foodsEnvelope.foods
        var combinedMeasures = measuresEnvelope?.measures ?? [:]
        if let cookedEnvelope {
            combinedFoods.append(contentsOf: cookedEnvelope.foods)
            for (code, entries) in cookedEnvelope.measures {
                combinedMeasures[code, default: []].append(contentsOf: entries)
            }
        }
        self.init(
            foods: combinedFoods,
            measuresByCode: combinedMeasures,
            meta: foodsEnvelope.meta,
            measuresMeta: measuresEnvelope?.meta
        )
    }

    /// Loads `foods.json`, `household-measures.json`, and optional `cooked-dishes.json` from `bundle` (`ifct/` subdirectory or root).
    /// Returns an empty repository gracefully if bundled resources are absent (e.g., hostless tests).
    convenience init(bundle: Bundle = .main) {
        let foodsURL = bundle.url(forResource: "foods", withExtension: "json", subdirectory: "ifct")
            ?? bundle.url(forResource: "foods", withExtension: "json")
        guard let foodsURL, let foodsData = try? Data(contentsOf: foodsURL) else {
            self.init(foods: [])
            return
        }

        let measuresURL = bundle.url(forResource: "household-measures", withExtension: "json", subdirectory: "ifct")
            ?? bundle.url(forResource: "household-measures", withExtension: "json")
        let measuresData = measuresURL.flatMap { try? Data(contentsOf: $0) }

        let cookedDishesURL = bundle.url(forResource: "cooked-dishes", withExtension: "json", subdirectory: "ifct")
            ?? bundle.url(forResource: "cooked-dishes", withExtension: "json")
        let cookedDishesData = cookedDishesURL.flatMap { try? Data(contentsOf: $0) }

        do {
            try self.init(
                foodsData: foodsData,
                measuresData: measuresData,
                cookedDishesData: cookedDishesData
            )
        } catch {
            self.init(foods: [])
        }
    }

    func food(code: String) -> IFCTFood? {
        foodsByCode[code]
    }

    func search(_ query: String, limit: Int = 50) -> [IFCTFood] {
        searchIndex.search(query, limit: limit)
    }

    /// Returns curated household measures for `foodCode` followed by standard 50/100/150/200 g presets.
    func measureOptions(for foodCode: String) -> [IFCTMeasureOption] {
        let curated = (measuresByCode[foodCode] ?? []).enumerated().map { index, measure in
            IFCTMeasureOption(
                id: "\(foodCode)-measure-\(index)",
                name: measure.name,
                grams: measure.grams,
                sourceNote: measure.sourceNote,
                isPreset: false
            )
        }
        return curated + IFCTMeasureOption.standardPresets
    }
}
