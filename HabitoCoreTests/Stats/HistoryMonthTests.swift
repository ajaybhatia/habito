import Foundation
import Testing

struct HistoryMonthTests {
    private let posixLocale = Locale(identifier: "en_US_POSIX")

    private func makeISOCalendar(locale: Locale? = nil) -> Calendar {
        var calendar = DayKey.isoCalendar(timeZone: TimeZone(secondsFromGMT: 0)!)
        if let locale {
            calendar.locale = locale
        }
        return calendar
    }

    private func makeSundayFirstCalendar(locale: Locale? = nil) -> Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(secondsFromGMT: 0)!
        calendar.firstWeekday = 1
        calendar.minimumDaysInFirstWeek = 1
        if let locale {
            calendar.locale = locale
        }
        return calendar
    }

    @Test(arguments: [
        ("2026-07-15", 2026, 7),
        ("0001-01-01", 1, 1),
        ("9999-12-31", 9999, 12),
    ])
    func initFromDayKeyExtractsYearAndMonth(rawValue: String, expectedYear: Int, expectedMonth: Int) throws {
        let dayKey = try #require(DayKey(rawValue: rawValue))
        let month = HistoryMonth(dayKey: dayKey)
        #expect(month.year == expectedYear)
        #expect(month.month == expectedMonth)
    }

    @Test func comparableOrdersByYearAndMonth() {
        let dec2025 = HistoryMonth(year: 2025, month: 12)
        let jan2026 = HistoryMonth(year: 2026, month: 1)
        let feb2026 = HistoryMonth(year: 2026, month: 2)
        let jan2026Copy = HistoryMonth(year: 2026, month: 1)

        #expect(dec2025 < jan2026)
        #expect(jan2026 < feb2026)
        #expect(dec2025 < feb2026)
        #expect(!(feb2026 < jan2026))
        #expect(!(jan2026 < jan2026Copy))
        #expect(jan2026 == jan2026Copy)
    }

    @Test func firstDayKeyZeroPadsSingleDigitMonth() {
        #expect(HistoryMonth(year: 2026, month: 3).firstDayKey.rawValue == "2026-03-01")
        #expect(HistoryMonth(year: 2026, month: 11).firstDayKey.rawValue == "2026-11-01")
    }

    @Test(arguments: [
        (2026, 1, "2026-01-31"),
        (2026, 4, "2026-04-30"),
        (2025, 2, "2025-02-28"),
        (2024, 2, "2024-02-29"),
        (2100, 2, "2100-02-28"),
        (2000, 2, "2000-02-29"),
    ])
    func lastDayKeyHandlesMonthLengthsAndLeapRules(year: Int, month: Int, expected: String) {
        let calendar = makeISOCalendar()
        let historyMonth = HistoryMonth(year: year, month: month)
        #expect(historyMonth.lastDayKey(calendar: calendar).rawValue == expected)
    }

    @Test func addingMonthsHandlesBoundariesMultiYearAndClamping() {
        let calendar = makeISOCalendar()

        let base = HistoryMonth(year: 2026, month: 1)
        #expect(base.addingMonths(0, calendar: calendar) == base)
        #expect(base.addingMonths(-1, calendar: calendar) == HistoryMonth(year: 2025, month: 12))
        #expect(HistoryMonth(year: 2025, month: 12).addingMonths(1, calendar: calendar) == base)
        #expect(base.addingMonths(26, calendar: calendar) == HistoryMonth(year: 2028, month: 3))
        #expect(base.addingMonths(-25, calendar: calendar) == HistoryMonth(year: 2023, month: 12))

        let lowerBound = HistoryMonth(year: 1, month: 1)
        #expect(lowerBound.addingMonths(-1, calendar: calendar) == lowerBound)
        #expect(HistoryMonth(year: 1, month: 3).addingMonths(-10, calendar: calendar) == lowerBound)

        let upperBound = HistoryMonth(year: 9999, month: 12)
        #expect(upperBound.addingMonths(1, calendar: calendar) == upperBound)
        #expect(HistoryMonth(year: 9999, month: 10).addingMonths(10, calendar: calendar) == upperBound)
    }

    @Test func gridDaysCoversISOLeadingTrailingAndRowCounts() {
        let iso = makeISOCalendar()

        // 2021-02 starts on Monday (0 leading) and ends on Sunday (0 trailing): 4 rows.
        let feb2021 = HistoryMonth(year: 2021, month: 2).gridDays(calendar: iso)
        #expect(feb2021.count == 28)
        #expect(feb2021.count % 7 == 0)
        let feb2021Days = feb2021.compactMap { $0 }
        #expect(feb2021Days == (1...28).map { DayKey(year: 2021, month: 2, day: $0) })
        #expect(feb2021.first == DayKey(year: 2021, month: 2, day: 1))
        #expect(feb2021.last == DayKey(year: 2021, month: 2, day: 28))

        // 2026-03 starts on Sunday (6 leading in ISO Monday-first) and has 31 days (6 rows).
        let mar2026 = HistoryMonth(year: 2026, month: 3).gridDays(calendar: iso)
        #expect(mar2026.count == 42)
        #expect(mar2026.count % 7 == 0)
        #expect(mar2026.prefix(6).allSatisfy { $0 == nil })
        #expect(mar2026[6] == DayKey(year: 2026, month: 3, day: 1))
        #expect(mar2026.compactMap { $0 } == (1...31).map { DayKey(year: 2026, month: 3, day: $0) })

        // 2026-05 in Sunday-first calendar spans 6 rows (5 leading, 31 days, 6 trailing).
        let sundayFirst = makeSundayFirstCalendar()
        let may2026SundayFirst = HistoryMonth(year: 2026, month: 5).gridDays(calendar: sundayFirst)
        #expect(may2026SundayFirst.count == 42)
        #expect(may2026SundayFirst.count % 7 == 0)
        #expect(may2026SundayFirst.prefix(5).allSatisfy { $0 == nil })
        #expect(may2026SundayFirst.suffix(6).allSatisfy { $0 == nil })
        #expect(may2026SundayFirst.compactMap { $0 } == (1...31).map { DayKey(year: 2026, month: 5, day: $0) })
    }

    @Test func weekdayHeadersFollowCalendarFirstWeekday() {
        let iso = makeISOCalendar(locale: posixLocale)
        let isoHeaders = HistoryMonth.weekdayHeaders(calendar: iso)
        #expect(isoHeaders.count == 7)
        #expect(isoHeaders.first?.fullName == "Monday")
        #expect(isoHeaders.last?.fullName == "Sunday")
        #expect(isoHeaders.map(\.id) == Array(0..<7))

        let sundayFirst = makeSundayFirstCalendar(locale: posixLocale)
        let sunHeaders = HistoryMonth.weekdayHeaders(calendar: sundayFirst)
        #expect(sunHeaders.count == 7)
        #expect(sunHeaders.first?.fullName == "Sunday")
        #expect(sunHeaders.last?.fullName == "Saturday")
        #expect(sunHeaders.map(\.id) == Array(0..<7))
    }

    @Test func formattedTitleIsNonEmptyAndDeterministic() {
        let calendar = makeISOCalendar(locale: posixLocale)
        let title = HistoryMonth(year: 2026, month: 12).formattedTitle(calendar: calendar)
        #expect(!title.isEmpty)
        #expect(title == "December 2026")
    }
}
