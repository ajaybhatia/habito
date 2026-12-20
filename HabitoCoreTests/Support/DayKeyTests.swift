import Foundation
import Testing

struct DayKeyTests {
    @Test func validatesAndRejectsRawStrings() {
        #expect(DayKey(rawValue: "2026-12-20")?.rawValue == "2026-12-20")
        #expect(DayKey(rawValue: "2026-02-29") == nil)
        #expect(DayKey(rawValue: "2024-02-29") != nil)
        #expect(DayKey(rawValue: "2026-13-01") == nil)
        #expect(DayKey(rawValue: "26-12-20") == nil)
        #expect(DayKey(rawValue: "2026-1-5") == nil)
        #expect(DayKey(rawValue: "2026-+1-+5") == nil)
        #expect(DayKey(rawValue: "0000-01-01") == nil)
        #expect(DayKey(rawValue: "-001-01-01") == nil)
        #expect(DayKey(rawValue: "10000-01-01") == nil)
        #expect(DayKey(rawValue: "2026-02-30") == nil)
        #expect(DayKey(year: 1, month: 1, day: 1).rawValue == "0001-01-01")
        #expect(DayKey(year: 9999, month: 12, day: 31).rawValue == "9999-12-31")
    }

    @Test func jsonDecoderRejectsMalformedDayKeyStrings() {
        #expect(throws: DecodingError.self) {
            try JSONDecoder().decode(DayKey.self, from: Data("\"not-a-date\"".utf8))
        }
        #expect(throws: DecodingError.self) {
            try JSONDecoder().decode(DayKey.self, from: Data("\"99999-01-01\"".utf8))
        }
    }

    @Test func computesMondayToSundayWeekRanges() throws {
        let timeZone = try #require(TimeZone(identifier: "UTC"))
        let calendar = DayKey.isoCalendar(timeZone: timeZone)

        // 2026-12-20 is a Sunday; its ISO week is 2026-12-14 (Mon) .. 2026-12-20 (Sun).
        let sunday = try #require(DayKey(rawValue: "2026-12-20"))
        #expect(sunday.isoWeekday(calendar: calendar) == 7)
        #expect(sunday.weekStart(calendar: calendar).rawValue == "2026-12-14")
        #expect(sunday.weekEnd(calendar: calendar).rawValue == "2026-12-20")
        #expect(sunday.weekDays(calendar: calendar).map(\.rawValue) == [
            "2026-12-14",
            "2026-12-15",
            "2026-12-16",
            "2026-12-17",
            "2026-12-18",
            "2026-12-19",
            "2026-12-20",
        ])

        let monday = try #require(DayKey(rawValue: "2026-12-14"))
        #expect(monday.isoWeekday(calendar: calendar) == 1)
        #expect(monday.weekStart(calendar: calendar) == monday)
    }

    @Test func addsDaysAcrossDSTTransitionsWithoutSkippingDays() throws {
        let timeZone = try #require(TimeZone(identifier: "America/New_York"))
        let calendar = DayKey.isoCalendar(timeZone: timeZone)

        // Spring forward: 2026-03-08 (23-hour day)
        let beforeSpring = try #require(DayKey(rawValue: "2026-03-07"))
        #expect(beforeSpring.addingDays(1, calendar: calendar).rawValue == "2026-03-08")
        #expect(beforeSpring.addingDays(2, calendar: calendar).rawValue == "2026-03-09")

        // Fall back: 2026-11-01 (25-hour day)
        let beforeFall = try #require(DayKey(rawValue: "2026-10-31"))
        #expect(beforeFall.addingDays(1, calendar: calendar).rawValue == "2026-11-01")
        #expect(beforeFall.addingDays(2, calendar: calendar).rawValue == "2026-11-02")
    }

    @Test func ordersChronologically() throws {
        let earlier = try #require(DayKey(rawValue: "2026-12-19"))
        let later = try #require(DayKey(rawValue: "2026-12-20"))
        #expect(earlier < later)
    }
}
