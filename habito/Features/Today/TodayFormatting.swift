import Foundation

enum TodayFormatting {
    static func quantityNumber(_ value: Double) -> String {
        value.formatted(.number.precision(.fractionLength(0...3)))
    }

    static func quantityInput(_ value: Double) -> String {
        guard value.isFinite else { return "" }
        if value == value.rounded(), value >= Double(Int.min), value < Double(Int.max) {
            return String(Int(value))
        }
        return value.formatted(.number.grouping(.never).precision(.fractionLength(0...3)))
    }

    static func quantitySummary(value: Double, target: Double?, unit: String?) -> String {
        let unitSuffix: String
        if let unit, !unit.isEmpty {
            unitSuffix = " \(unit)"
        } else {
            unitSuffix = ""
        }
        let formattedValue = quantityNumber(value)
        if let target, target > 0 {
            return "\(formattedValue) / \(quantityNumber(target))\(unitSuffix)"
        }
        return "\(formattedValue)\(unitSuffix)"
    }

    static func progressSummary(_ progress: ProgressCount) -> String {
        "\(progress.done) of \(progress.total) done"
    }

    static func weeklyStatus(completed: Int, target: Int, targetMet: Bool) -> String {
        if targetMet {
            return "Goal met · \(completed) of \(target) this week"
        }
        return "\(completed) of \(target) this week"
    }

    static func parseQuantityInput(_ raw: String) -> Double? {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }
        if let parsed = try? Double(trimmed, format: .number), parsed.isFinite, parsed >= 0 {
            return parsed
        }
        let posixStrategy = FloatingPointFormatStyle<Double>.number
            .locale(Locale(identifier: "en_US_POSIX"))
            .parseStrategy
        if let parsed = try? posixStrategy.parse(trimmed), parsed.isFinite, parsed >= 0 {
            return parsed
        }
        return nil
    }
}
