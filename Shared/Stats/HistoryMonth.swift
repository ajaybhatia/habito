import Foundation

nonisolated struct HistoryMonth: Equatable, Hashable, Comparable, Sendable {
    let year: Int
    let month: Int

    init(year: Int, month: Int) {
        self.year = year
        self.month = month
    }

    init(dayKey: DayKey) {
        let parts = dayKey.rawValue.split(separator: "-")
        guard parts.count >= 2 else {
            self.year = 1970
            self.month = 1
            return
        }
        self.year = Int(parts[0]) ?? 1970
        self.month = Int(parts[1]) ?? 1
    }

    static func < (lhs: HistoryMonth, rhs: HistoryMonth) -> Bool {
        if lhs.year != rhs.year { return lhs.year < rhs.year }
        return lhs.month < rhs.month
    }

    var firstDayKey: DayKey {
        DayKey(year: year, month: month, day: 1)
    }

    func lastDayKey(calendar: Calendar) -> DayKey {
        let startDate = firstDayKey.date(calendar: calendar)
        let dayCount = calendar.range(of: .day, in: .month, for: startDate)?.count ?? 28
        return DayKey(year: year, month: month, day: dayCount)
    }

    func addingMonths(_ offset: Int, calendar: Calendar) -> HistoryMonth {
        let startDate = firstDayKey.date(calendar: calendar)
        guard let target = calendar.date(byAdding: .month, value: offset, to: startDate) else {
            return self
        }
        let comps = calendar.dateComponents([.era, .year, .month], from: target)
        let era = comps.era ?? 1
        let year = comps.year ?? self.year
        let month = comps.month ?? self.month
        if era < 1 || year < 1 {
            return HistoryMonth(year: 1, month: 1)
        }
        if era > 1 || year > 9999 {
            return HistoryMonth(year: 9999, month: 12)
        }
        return HistoryMonth(year: year, month: month)
    }

    func formattedTitle(calendar: Calendar) -> String {
        var style = Date.FormatStyle.dateTime.month(.wide).year()
        style.calendar = calendar
        style.timeZone = calendar.timeZone
        return firstDayKey.date(calendar: calendar).formatted(style)
    }

    func gridDays(calendar: Calendar) -> [DayKey?] {
        let first = firstDayKey
        let dayCount = calendar.range(of: .day, in: .month, for: first.date(calendar: calendar))?.count ?? 28
        let leadingEmpty = (calendar.component(.weekday, from: first.date(calendar: calendar)) - calendar.firstWeekday + 7) % 7
        var cells: [DayKey?] = Array(repeating: nil, count: leadingEmpty)
        for day in 1...dayCount {
            cells.append(DayKey(year: year, month: month, day: day))
        }
        let trailingEmpty = (7 - (cells.count % 7)) % 7
        cells.append(contentsOf: Array(repeating: nil, count: trailingEmpty))
        return cells
    }

    static func weekdayHeaders(calendar: Calendar) -> [WeekdayHeader] {
        let veryShort = calendar.veryShortWeekdaySymbols
        let full = calendar.weekdaySymbols
        guard veryShort.count == 7, full.count == 7 else { return [] }
        let startIndex = (calendar.firstWeekday - 1 + 7) % 7
        return (0..<7).map { offset in
            let index = (startIndex + offset) % 7
            return WeekdayHeader(id: offset, symbol: veryShort[index], fullName: full[index])
        }
    }
}

nonisolated struct WeekdayHeader: Identifiable, Sendable {
    let id: Int
    let symbol: String
    let fullName: String
}
