import Foundation

enum MedicationTimeFormatting {
    static func string(minutes: Int, calendar: Calendar = DayKey.isoCalendar()) -> String {
        let clamped = min(max(minutes, 0), 23 * 60 + 59)
        let hour = clamped / 60
        let minute = clamped % 60
        var components = DateComponents()
        components.calendar = calendar
        components.hour = hour
        components.minute = minute
        let date = calendar.date(from: components) ?? Date()
        return date.formatted(.dateTime.hour().minute())
    }
}
