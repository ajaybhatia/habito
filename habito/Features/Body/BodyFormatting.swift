import Foundation

enum BodyFormatting {
    static func dateLabel(
        for dayKey: DayKey,
        today: DayKey,
        calendar: Calendar = DayKey.isoCalendar()
    ) -> String {
        if dayKey == today {
            return "Today"
        }
        if dayKey == today.addingDays(-1, calendar: calendar) {
            return "Yesterday"
        }
        let date = dayKey.date(calendar: calendar)
        return date.formatted(.dateTime.weekday(.abbreviated).day().month(.abbreviated).year())
    }

    static func formatSleep(minutes: Double) -> String {
        guard minutes.isFinite else { return "0m" }
        let clamped = max(0, min(Double(Int.max / 2), minutes))
        let totalMinutes = Int(clamped.rounded())
        let hours = totalMinutes / 60
        let mins = totalMinutes % 60
        if hours == 0 {
            return "\(mins)m"
        }
        if mins == 0 {
            return "\(hours)h"
        }
        return "\(hours)h \(mins)m"
    }

    static func moodLabel(for value: Int) -> String {
        switch value {
        case 1: "Rough"
        case 2: "Low"
        case 3: "Okay"
        case 4: "Good"
        case 5: "Great"
        default: "—"
        }
    }

    static func moodSymbol(for value: Int) -> String {
        switch value {
        case 1: "cloud.rain"
        case 2: "cloud"
        case 3: "sun.haze"
        case 4: "sun.max"
        case 5: "sparkles"
        default: "face.smiling"
        }
    }

    static func quickAddLabel(ml: Double, unit: WaterUnit) -> String {
        let safeMl = ml.isFinite ? max(0, min(Double(Int.max / 2), ml)) : 0
        switch unit {
        case .ml:
            return "+\(Int(safeMl.rounded())) ml"
        case .l:
            let liters = BodyUnitConverter.mlToL(safeMl)
            return String(format: "+%.2f L", liters)
        }
    }

    static func parseNumber(_ text: String) -> Double? {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }
        let normalized = trimmed.replacingOccurrences(of: ",", with: "")
        guard let value = Double(normalized), value.isFinite else { return nil }
        return value
    }

    static func formatEditableWeight(kg: Double, unit: WeightUnit) -> String {
        let value = BodyUnitConverter.displayWeight(fromKg: kg, unit: unit)
        return String(format: "%.1f", value)
    }

    static func formatEditableWater(ml: Double, unit: WaterUnit) -> String {
        switch unit {
        case .ml:
            return String(format: "%.0f", ml.rounded())
        case .l:
            return String(format: "%.2f", BodyUnitConverter.mlToL(ml))
        }
    }
}
