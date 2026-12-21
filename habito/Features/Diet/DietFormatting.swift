import Foundation

enum DietFormatting {
    private static let kcalFormatter: NumberFormatter = {
        let formatter = NumberFormatter()
        formatter.numberStyle = .decimal
        formatter.maximumFractionDigits = 0
        formatter.minimumFractionDigits = 0
        return formatter
    }()

    private static let macroFormatter: NumberFormatter = {
        let formatter = NumberFormatter()
        formatter.numberStyle = .decimal
        formatter.minimumFractionDigits = 1
        formatter.maximumFractionDigits = 1
        return formatter
    }()

    private static let gramsFormatter: NumberFormatter = {
        let formatter = NumberFormatter()
        formatter.numberStyle = .decimal
        formatter.minimumFractionDigits = 0
        formatter.maximumFractionDigits = 1
        return formatter
    }()

    static func formatKcal(_ value: Double) -> String {
        let rounded = max(0, value).rounded()
        return kcalFormatter.string(from: NSNumber(value: rounded)) ?? String(format: "%.0f", rounded)
    }

    static func formatMacro(_ value: Double) -> String {
        let clamped = max(0, (value * 10).rounded() / 10)
        return macroFormatter.string(from: NSNumber(value: clamped)) ?? String(format: "%.1f", clamped)
    }

    static func formatMacroWithUnit(_ value: Double) -> String {
        "\(formatMacro(value)) g"
    }

    static func formatGramsNumber(_ value: Double) -> String {
        let clamped = max(0, (value * 10).rounded() / 10)
        return gramsFormatter.string(from: NSNumber(value: clamped)) ?? String(format: "%.1f", clamped)
    }

    static func formatGrams(_ value: Double) -> String {
        "\(formatGramsNumber(value)) g"
    }

    static func formatTotalsSummary(_ totals: NutritionTotals) -> String {
        "\(formatKcal(totals.kcal)) kcal • P \(formatMacro(totals.protein))g • C \(formatMacro(totals.carbs))g • F \(formatMacro(totals.fat))g"
    }

    static func parseNumber(_ text: String) -> Double? {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }
        let normalized = trimmed.replacingOccurrences(of: ",", with: "")
        guard let value = Double(normalized), value.isFinite else { return nil }
        return value
    }

    static func dateLabel(for dayKey: DayKey, today: DayKey, calendar: Calendar = DayKey.isoCalendar()) -> String {
        if dayKey == today {
            return "Today"
        }
        if dayKey == today.addingDays(-1, calendar: calendar) {
            return "Yesterday"
        }
        let date = dayKey.date(calendar: calendar)
        return date.formatted(.dateTime.weekday(.abbreviated).day().month(.abbreviated).year())
    }
}

/// Shared diet service instances reused across views to avoid leaking `URLSession` connections.
enum DietServices {
    static let offClient = OpenFoodFactsClient()
}

/// Caches the bundled IFCT 2017 repository across views and loads it off the main thread.
actor IFCTRepositoryLoader {
    static let shared = IFCTRepositoryLoader()

    private var cached: IFCTFoodRepository?

    func load() -> IFCTFoodRepository {
        if let cached {
            return cached
        }
        let repo = IFCTFoodRepository(bundle: .main)
        cached = repo
        return repo
    }
}
