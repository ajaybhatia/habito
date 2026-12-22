import Foundation

nonisolated enum WeightUnit: String, CaseIterable, Codable, Sendable, Identifiable {
    case kg
    case lb

    var id: String { rawValue }

    var symbol: String { rawValue }

    var displayName: String {
        switch self {
        case .kg: "Kilograms (kg)"
        case .lb: "Pounds (lb)"
        }
    }
}

nonisolated enum WaterUnit: String, CaseIterable, Codable, Sendable, Identifiable {
    case ml
    case l

    var id: String { rawValue }

    var symbol: String {
        switch self {
        case .ml: "ml"
        case .l: "L"
        }
    }

    var displayName: String {
        switch self {
        case .ml: "Milliliters (ml)"
        case .l: "Liters (L)"
        }
    }
}

nonisolated enum DistanceUnit: String, CaseIterable, Codable, Sendable, Identifiable {
    case km
    case mi

    var id: String { rawValue }

    var symbol: String { rawValue }

    var displayName: String {
        switch self {
        case .km: "Kilometers (km)"
        case .mi: "Miles (mi)"
        }
    }
}

nonisolated struct MeasurementPreferences: Codable, Equatable, Sendable {
    var weightUnit: WeightUnit
    var waterUnit: WaterUnit
    var distanceUnit: DistanceUnit

    static let `default` = MeasurementPreferences(
        weightUnit: .kg,
        waterUnit: .ml,
        distanceUnit: .km
    )

    init(
        weightUnit: WeightUnit = .kg,
        waterUnit: WaterUnit = .ml,
        distanceUnit: DistanceUnit = .km
    ) {
        self.weightUnit = weightUnit
        self.waterUnit = waterUnit
        self.distanceUnit = distanceUnit
    }
}

/// Pure unit conversion helpers. Canonical storage is always kg, ml, and km.
nonisolated enum BodyUnitConverter {
    static let poundsPerKilogram: Double = 2.2046226218
    static let millilitersPerLiter: Double = 1_000
    static let milesPerKilometer: Double = 0.6213711922

    // MARK: - Weight (canonical: kg)

    static func kgToLb(_ kg: Double) -> Double {
        kg * poundsPerKilogram
    }

    static func lbToKg(_ lb: Double) -> Double {
        lb / poundsPerKilogram
    }

    static func displayWeight(fromKg kg: Double, unit: WeightUnit) -> Double {
        switch unit {
        case .kg: kg
        case .lb: kgToLb(kg)
        }
    }

    static func canonicalWeightKg(from value: Double, unit: WeightUnit) -> Double {
        switch unit {
        case .kg: value
        case .lb: lbToKg(value)
        }
    }

    static func formatWeight(kg: Double, unit: WeightUnit) -> String {
        let converted = displayWeight(fromKg: kg, unit: unit)
        return String(format: "%.1f %@", converted, unit.symbol)
    }

    // MARK: - Water (canonical: ml)

    static func mlToL(_ ml: Double) -> Double {
        ml / millilitersPerLiter
    }

    static func lToMl(_ liters: Double) -> Double {
        liters * millilitersPerLiter
    }

    static func displayWater(fromMl ml: Double, unit: WaterUnit) -> Double {
        switch unit {
        case .ml: ml
        case .l: mlToL(ml)
        }
    }

    static func canonicalWaterMl(from value: Double, unit: WaterUnit) -> Double {
        switch unit {
        case .ml: value
        case .l: lToMl(value)
        }
    }

    static func formatWater(ml: Double, unit: WaterUnit) -> String {
        guard ml.isFinite else { return "— \(unit.symbol)" }
        switch unit {
        case .ml:
            return String(format: "%.0f %@", ml.rounded(), unit.symbol)
        case .l:
            return String(format: "%.2f %@", mlToL(ml), unit.symbol)
        }
    }

    // MARK: - Distance (canonical: km)

    static func kmToMi(_ km: Double) -> Double {
        km * milesPerKilometer
    }

    static func miToKm(_ mi: Double) -> Double {
        mi / milesPerKilometer
    }

    static func displayDistance(fromKm km: Double, unit: DistanceUnit) -> Double {
        switch unit {
        case .km: km
        case .mi: kmToMi(km)
        }
    }

    static func canonicalDistanceKm(from value: Double, unit: DistanceUnit) -> Double {
        switch unit {
        case .km: value
        case .mi: miToKm(value)
        }
    }

    static func formatDistance(km: Double, unit: DistanceUnit) -> String {
        let converted = displayDistance(fromKm: km, unit: unit)
        return String(format: "%.2f %@", converted, unit.symbol)
    }
}
