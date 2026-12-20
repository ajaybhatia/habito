import Foundation
import Testing

struct InsightFormattingTests {
    private let posixLocale = Locale(identifier: "en_US_POSIX")

    private func makeCalendar(timeZoneID: String, locale: Locale? = nil) -> Calendar {
        let timeZone = TimeZone(identifier: timeZoneID)!
        var calendar = DayKey.isoCalendar(timeZone: timeZone)
        if let locale {
            calendar.locale = locale
        }
        return calendar
    }

    @Test(arguments: [
        (0, StreakUnit.days, HabitKind.binary, "0 days"),
        (1, StreakUnit.days, HabitKind.binary, "1 day"),
        (5, StreakUnit.days, HabitKind.quantity, "5 days"),
        (0, StreakUnit.days, HabitKind.routine, "0 days"),
        (0, StreakUnit.weeks, HabitKind.binary, "0 weeks"),
        (1, StreakUnit.weeks, HabitKind.quantity, "1 week"),
        (4, StreakUnit.weeks, HabitKind.quit, "4 weeks"),
        (0, StreakUnit.days, HabitKind.quit, "0 clean days"),
        (1, StreakUnit.days, HabitKind.quit, "1 clean day"),
        (12, StreakUnit.days, HabitKind.quit, "12 clean days"),
    ])
    func streakTextUsesSingularPluralAndCleanUnits(
        count: Int,
        unit: StreakUnit,
        kind: HabitKind,
        expected: String
    ) {
        #expect(InsightFormatting.streakText(count: count, unit: unit, kind: kind) == expected)
    }

    @Test(arguments: [
        (0, 0, "—"),
        (0, 7, "0%"),
        (7, 7, "100%"),
        (1, 3, "33%"),
        (2, 3, "67%"),
        (1, 2, "50%"),
    ])
    func completionRateTextFormatsAndRounds(completed: Int, due: Int, expected: String) {
        let rate = CompletionRate(completed: completed, due: due)
        #expect(InsightFormatting.completionRateText(rate) == expected)
    }

    @Test(arguments: [
        (0, 0, StreakUnit.days, "No due days"),
        (0, 0, StreakUnit.weeks, "No due weeks"),
        (1, 1, StreakUnit.days, "1 of 1 day"),
        (0, 1, StreakUnit.weeks, "0 of 1 week"),
        (6, 7, StreakUnit.days, "6 of 7 days"),
        (3, 4, StreakUnit.weeks, "3 of 4 weeks"),
    ])
    func completionRateSubtitleHandlesZeroSingularAndPlural(
        completed: Int,
        due: Int,
        unit: StreakUnit,
        expected: String
    ) {
        let rate = CompletionRate(completed: completed, due: due)
        #expect(InsightFormatting.completionRateSubtitle(rate, unit: unit) == expected)
    }

    @Test(arguments: [
        (HabitKind.binary, "Check-in"),
        (HabitKind.quantity, "Quantity"),
        (HabitKind.quit, "Quit"),
        (HabitKind.routine, "Routine"),
    ])
    func kindLabelCoversAllKinds(kind: HabitKind, expected: String) {
        #expect(InsightFormatting.kindLabel(kind) == expected)
    }

    @Test func scheduleSummaryFormatsAllCases() {
        let calendar = makeCalendar(timeZoneID: "UTC", locale: posixLocale)

        #expect(InsightFormatting.scheduleSummary(.daily, calendar: calendar) == "Daily")
        #expect(InsightFormatting.scheduleSummary(.weekdays(Set(1...7)), calendar: calendar) == "Every day")
        #expect(InsightFormatting.scheduleSummary(.weekdays(Set(1...5)), calendar: calendar) == "Weekdays")
        #expect(InsightFormatting.scheduleSummary(.weekdays([6, 7]), calendar: calendar) == "Weekends")
        #expect(InsightFormatting.scheduleSummary(.weekdays([1, 3, 5]), calendar: calendar) == "Mon, Wed, Fri")
        #expect(InsightFormatting.scheduleSummary(.weekdays([7]), calendar: calendar) == "Sun")
        #expect(InsightFormatting.scheduleSummary(.weekdays([]), calendar: calendar) == "Scheduled days")
        #expect(InsightFormatting.scheduleSummary(.timesPerWeek(1), calendar: calendar) == "1 time per week")
        #expect(InsightFormatting.scheduleSummary(.timesPerWeek(4), calendar: calendar) == "4 times per week")
    }

    @Test(arguments: [
        (HabitDayStatus.completed, "Completed", "checkmark"),
        (HabitDayStatus.slipped, "Slipped", "xmark"),
        (HabitDayStatus.missed, "Missed", "minus"),
        (HabitDayStatus.pending, "Pending", "circle.dashed"),
        (HabitDayStatus.notDue, "Not due", "circle.fill"),
    ])
    func dayStatusLabelAndSymbolCoverAllStatuses(
        status: HabitDayStatus,
        expectedLabel: String,
        expectedSymbol: String
    ) {
        #expect(InsightFormatting.dayStatusLabel(status) == expectedLabel)
        #expect(InsightFormatting.dayStatusSymbol(status) == expectedSymbol)
    }

    @Test func dayNumberStripsLeadingZero() {
        #expect(InsightFormatting.dayNumber(DayKey(year: 2026, month: 3, day: 1)) == "1")
        #expect(InsightFormatting.dayNumber(DayKey(year: 2026, month: 3, day: 9)) == "9")
        #expect(InsightFormatting.dayNumber(DayKey(year: 2026, month: 3, day: 15)) == "15")
        #expect(InsightFormatting.dayNumber(DayKey(year: 2026, month: 12, day: 31)) == "31")
    }

    @Test(arguments: [
        (DayKey(year: 2026, month: 3, day: 8), "America/New_York"),
        (DayKey(year: 2026, month: 11, day: 1), "America/New_York"),
        (DayKey(year: 2026, month: 3, day: 29), "Europe/London"),
        (DayKey(year: 2026, month: 1, day: 1), "Pacific/Kiritimati"),
        (DayKey(year: 2026, month: 12, day: 31), "America/Los_Angeles"),
    ])
    func formattedDatesMatchCalendarDateAcrossTimeZonesAndDST(dayKey: DayKey, timeZoneID: String) {
        let calendar = makeCalendar(timeZoneID: timeZoneID)
        let utcCalendar = makeCalendar(timeZoneID: "UTC")

        let formattedDay = InsightFormatting.formattedDay(dayKey, calendar: calendar)
        let formattedShort = InsightFormatting.formattedShortDate(dayKey, calendar: calendar)
        let dayToken = InsightFormatting.dayNumber(dayKey)

        #expect(formattedDay == InsightFormatting.formattedDay(dayKey, calendar: utcCalendar))
        #expect(formattedShort == InsightFormatting.formattedShortDate(dayKey, calendar: utcCalendar))
        #expect(formattedDay.contains(dayToken))
        #expect(formattedShort.contains(dayToken))
    }
}
