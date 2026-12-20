import Foundation

nonisolated enum InsightFormatting {
    static func streakText(count: Int, unit: StreakUnit, kind: HabitKind) -> String {
        switch unit {
        case .weeks:
            count == 1 ? "1 week" : "\(count) weeks"
        case .days:
            if kind == .quit {
                count == 1 ? "1 clean day" : "\(count) clean days"
            } else {
                count == 1 ? "1 day" : "\(count) days"
            }
        }
    }

    static func completionRateText(_ rate: CompletionRate) -> String {
        guard let fraction = rate.fraction else { return "—" }
        return fraction.formatted(.percent.precision(.fractionLength(0)))
    }

    static func completionRateSubtitle(_ rate: CompletionRate, unit: StreakUnit) -> String {
        let noun = unit == .weeks ? "week" : "day"
        guard rate.due > 0 else { return "No due \(noun)s" }
        let plural = rate.due == 1 ? noun : "\(noun)s"
        return "\(rate.completed) of \(rate.due) \(plural)"
    }

    static func kindLabel(_ kind: HabitKind) -> String {
        switch kind {
        case .binary: "Check-in"
        case .quantity: "Quantity"
        case .quit: "Quit"
        case .routine: "Routine"
        }
    }

    static func scheduleSummary(_ schedule: HabitSchedule, calendar: Calendar = DayKey.isoCalendar()) -> String {
        switch schedule {
        case .daily:
            return "Daily"
        case .weekdays(let days):
            if days == Set(1...7) { return "Every day" }
            if days == Set(1...5) { return "Weekdays" }
            if days == Set([6, 7]) { return "Weekends" }
            let symbols = calendar.shortWeekdaySymbols
            let names = days.sorted().compactMap { isoDay -> String? in
                guard (1...7).contains(isoDay), symbols.count == 7 else { return nil }
                return symbols[isoDay % 7]
            }
            return names.isEmpty ? "Scheduled days" : names.joined(separator: ", ")
        case .timesPerWeek(let count):
            return count == 1 ? "1 time per week" : "\(count) times per week"
        }
    }

    static func dayStatusLabel(_ status: HabitDayStatus) -> String {
        switch status {
        case .completed: "Completed"
        case .slipped: "Slipped"
        case .missed: "Missed"
        case .pending: "Pending"
        case .notDue: "Not due"
        }
    }

    static func dayStatusSymbol(_ status: HabitDayStatus) -> String {
        switch status {
        case .completed: "checkmark"
        case .slipped: "xmark"
        case .missed: "minus"
        case .pending: "circle.dashed"
        case .notDue: "circle.fill"
        }
    }

    static func dayNumber(_ dayKey: DayKey) -> String {
        String(Int(dayKey.rawValue.suffix(2)) ?? 0)
    }

    static func formattedDay(_ dayKey: DayKey, calendar: Calendar = DayKey.isoCalendar()) -> String {
        var style = Date.FormatStyle.dateTime.weekday(.abbreviated).month(.abbreviated).day()
        style.calendar = calendar
        style.timeZone = calendar.timeZone
        return dayKey.date(calendar: calendar).formatted(style)
    }

    static func formattedShortDate(_ dayKey: DayKey, calendar: Calendar = DayKey.isoCalendar()) -> String {
        var style = Date.FormatStyle.dateTime.month(.abbreviated).day()
        style.calendar = calendar
        style.timeZone = calendar.timeZone
        return dayKey.date(calendar: calendar).formatted(style)
    }
}
