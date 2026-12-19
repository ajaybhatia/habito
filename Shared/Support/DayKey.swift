import Foundation

nonisolated struct DayKey: RawRepresentable, Hashable, Comparable, Codable, Sendable, CustomStringConvertible {
    let rawValue: String

    var description: String { rawValue }

    init?(rawValue: String) {
        let components = rawValue.split(separator: "-", omittingEmptySubsequences: false)
        guard components.count == 3,
              components[0].count == 4,
              components[1].count == 2,
              components[2].count == 2,
              components.allSatisfy({ $0.utf8.allSatisfy { (0x30...0x39).contains($0) } }),
              let year = Int(components[0]),
              let month = Int(components[1]),
              let day = Int(components[2]),
              year >= 1,
              (1...12).contains(month),
              (1...31).contains(day)
        else {
            return nil
        }
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(secondsFromGMT: 0) ?? .gmt
        let dateComponents = DateComponents(year: year, month: month, day: day)
        guard let date = calendar.date(from: dateComponents) else { return nil }
        let check = calendar.dateComponents([.year, .month, .day], from: date)
        guard check.year == year, check.month == month, check.day == day else { return nil }
        self.rawValue = rawValue
    }

    init(year: Int, month: Int, day: Int) {
        precondition(year >= 1, "DayKey year must be >= 1")
        self.rawValue = String(format: "%04d-%02d-%02d", year, month, day)
    }

    static func < (lhs: DayKey, rhs: DayKey) -> Bool {
        lhs.rawValue < rhs.rawValue
    }

    static func isoCalendar(timeZone: TimeZone = .current) -> Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = timeZone
        calendar.firstWeekday = 2
        calendar.minimumDaysInFirstWeek = 4
        return calendar
    }

    static func dayKey(for date: Date, calendar: Calendar = isoCalendar()) -> DayKey {
        let comps = calendar.dateComponents([.year, .month, .day], from: date)
        return DayKey(year: comps.year ?? 1970, month: comps.month ?? 1, day: comps.day ?? 1)
    }

    func date(calendar: Calendar = isoCalendar()) -> Date {
        let parts = rawValue.split(separator: "-").compactMap { Int($0) }
        var comps = DateComponents()
        comps.year = parts[0]
        comps.month = parts[1]
        comps.day = parts[2]
        return calendar.date(from: comps) ?? .distantPast
    }

    func addingDays(_ days: Int, calendar: Calendar = isoCalendar()) -> DayKey {
        let base = date(calendar: calendar)
        let next = calendar.date(byAdding: .day, value: days, to: base) ?? base
        return DayKey.dayKey(for: next, calendar: calendar)
    }

    /// ISO weekday: 1 = Monday ... 7 = Sunday.
    func isoWeekday(calendar: Calendar = isoCalendar()) -> Int {
        let weekday = calendar.component(.weekday, from: date(calendar: calendar))
        return weekday == 1 ? 7 : weekday - 1
    }

    func weekStart(calendar: Calendar = isoCalendar()) -> DayKey {
        let offset = isoWeekday(calendar: calendar) - 1
        return addingDays(-offset, calendar: calendar)
    }

    func weekEnd(calendar: Calendar = isoCalendar()) -> DayKey {
        weekStart(calendar: calendar).addingDays(6, calendar: calendar)
    }

    func weekDays(calendar: Calendar = isoCalendar()) -> [DayKey] {
        let start = weekStart(calendar: calendar)
        return (0..<7).map { start.addingDays($0, calendar: calendar) }
    }
}
