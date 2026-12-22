import Foundation
import SwiftData
import Testing

struct LogWaterIntentTests {
    private let utc = TimeZone(identifier: "UTC")!

    private func makeFixture() throws -> (
        container: ModelContainer,
        context: ModelContext,
        clock: TestClock,
        calendar: Calendar,
        today: DayKey,
        bodyService: BodyService
    ) {
        let schema = Schema(HabitoSchemaV1.models + BodySchema.models)
        let config = ModelConfiguration(isStoredInMemoryOnly: true)
        let container = try ModelContainer(for: schema, configurations: [config])
        let context = container.mainContext
        let now = Date(timeIntervalSince1970: 1_797_700_000)
        let clock = TestClock(now)
        let calendar = DayKey.isoCalendar(timeZone: utc)
        let today = DayKey.dayKey(for: now, calendar: calendar)
        let bodyService = BodyService(context: context, clock: clock, deviceID: "dev-water") { calendar }
        return (container, context, clock, calendar, today, bodyService)
    }

    @Test func defaultAmountAccumulatesAndReloadsWidgets() throws {
        let fx = try makeFixture()
        var reloads = 0

        let first = try WaterIntentService.logWater(
            on: fx.today,
            context: fx.context,
            clock: fx.clock,
            deviceID: "dev-water",
            calendarProvider: { fx.calendar },
            reloadWidgets: { reloads += 1 }
        )
        #expect(first.addedMl == 250)
        #expect(first.totalMl == 250)
        #expect(first.dialogText == "Logged 250 ml of water. Today's total: 250 ml.")
        #expect(reloads == 1)

        let second = try WaterIntentService.logWater(
            on: fx.today,
            context: fx.context,
            clock: fx.clock,
            deviceID: "dev-water",
            calendarProvider: { fx.calendar },
            reloadWidgets: { reloads += 1 }
        )
        #expect(second.addedMl == 250)
        #expect(second.totalMl == 500)
        #expect(second.dialogText == "Logged 250 ml of water. Today's total: 500 ml.")
        #expect(reloads == 2)
        #expect(try fx.bodyService.metric(kind: .water, on: fx.today)?.value == 500)
    }

    @Test func customAmountAddsCorrectly() throws {
        let fx = try makeFixture()
        var reloads = 0

        let result = try WaterIntentService.logWater(
            amountMl: 500,
            on: fx.today,
            context: fx.context,
            clock: fx.clock,
            deviceID: "dev-water",
            calendarProvider: { fx.calendar },
            reloadWidgets: { reloads += 1 }
        )
        #expect(result.addedMl == 500)
        #expect(result.totalMl == 500)
        #expect(result.dialogText == "Logged 500 ml of water. Today's total: 500 ml.")
        #expect(reloads == 1)
        #expect(try fx.bodyService.metric(kind: .water, on: fx.today)?.value == 500)
    }

    @Test func invalidAmountsThrowSafeErrorWithoutMutatingOrReloading() throws {
        let fx = try makeFixture()
        var reloads = 0

        for badAmount in [0, -100, 30_000] {
            #expect(throws: WaterIntentError.invalidAmount) {
                try WaterIntentService.logWater(
                    amountMl: badAmount,
                    on: fx.today,
                    context: fx.context,
                    clock: fx.clock,
                    deviceID: "dev-water",
                    calendarProvider: { fx.calendar },
                    reloadWidgets: { reloads += 1 }
                )
            }
        }

        #expect(reloads == 0)
        #expect(try fx.bodyService.metric(kind: .water, on: fx.today) == nil)
        #expect(WaterIntentError.invalidAmount.errorDescription?.isEmpty == false)
    }

    @Test func overflowGuardRejectsExceedingDailyMax() throws {
        let fx = try makeFixture()
        _ = try fx.bodyService.setWater(ml: 25_000, on: fx.today)
        var reloads = 0

        #expect(throws: WaterIntentError.waterLimitExceeded) {
            try WaterIntentService.logWater(
                amountMl: 250,
                on: fx.today,
                context: fx.context,
                clock: fx.clock,
                deviceID: "dev-water",
                calendarProvider: { fx.calendar },
                reloadWidgets: { reloads += 1 }
            )
        }

        #expect(reloads == 0)
        #expect(try fx.bodyService.metric(kind: .water, on: fx.today)?.value == 25_000)
        #expect(WaterIntentError.waterLimitExceeded.errorDescription?.contains("25,000") == true)
    }

    @Test func futureDateThrowsSafeError() throws {
        let fx = try makeFixture()
        let tomorrow = fx.today.addingDays(1, calendar: fx.calendar)
        var reloads = 0

        #expect(throws: WaterIntentError.futureDateNotAllowed) {
            try WaterIntentService.logWater(
                amountMl: 250,
                on: tomorrow,
                context: fx.context,
                clock: fx.clock,
                deviceID: "dev-water",
                calendarProvider: { fx.calendar },
                reloadWidgets: { reloads += 1 }
            )
        }

        #expect(reloads == 0)
        #expect(try fx.bodyService.metric(kind: .water, on: tomorrow) == nil)
    }

    @Test func privacyRedactionHidesWaterDetailsInDialog() throws {
        let fx = try makeFixture()

        let result = try WaterIntentService.logWater(
            amountMl: 250,
            on: fx.today,
            isContentPrivacyEnabled: true,
            context: fx.context,
            clock: fx.clock,
            deviceID: "dev-water",
            calendarProvider: { fx.calendar },
            reloadWidgets: {}
        )
        #expect(result.isContentPrivacyEnabled == true)
        #expect(result.totalMl == 250)
        #expect(result.dialogText == "Logged Habit.")
        #expect(!result.dialogText.localizedCaseInsensitiveContains("water"))
        #expect(!result.dialogText.contains("250"))
        #expect(!result.dialogText.contains("ml"))
    }
}
