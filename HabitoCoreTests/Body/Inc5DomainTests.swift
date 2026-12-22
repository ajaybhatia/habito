import Foundation
import SwiftData
import Testing
@testable import habito

@Suite("Inc 5 Body, Workout & Cycle Domain")
struct Inc5DomainTests {
    private static let fixedNow = DayKey(year: 2026, month: 6, day: 15).date(
        calendar: DayKey.isoCalendar(timeZone: TimeZone(identifier: "UTC")!)
    ).addingTimeInterval(12 * 3600)

    private static var utcCalendar: Calendar {
        DayKey.isoCalendar(timeZone: TimeZone(identifier: "UTC")!)
    }

    private func makeContainer() throws -> ModelContainer {
        let schema = Schema(BodySchema.models)
        let config = ModelConfiguration(schema: schema, isStoredInMemoryOnly: true)
        return try ModelContainer(for: schema, configurations: [config])
    }

    // MARK: - Deterministic IDs

    @Test("Deterministic IDs are stable and collision-free across kinds, days, and namespaces")
    func deterministicIDs() {
        let day1 = DayKey(year: 2026, month: 6, day: 10)
        let day2 = DayKey(year: 2026, month: 6, day: 11)

        var seen: Set<UUID> = []
        for kind in BodyMetricKind.allCases {
            let id1 = BodyMetric.deterministicID(kind: kind, dayKey: day1)
            let id1Again = BodyMetric.deterministicID(kind: kind, dayKey: day1)
            let id2 = BodyMetric.deterministicID(kind: kind, dayKey: day2)
            #expect(id1 == id1Again)
            #expect(id1 != id2)
            #expect(seen.insert(id1).inserted)
            #expect(seen.insert(id2).inserted)
        }

        let cycle1 = CycleDay.deterministicID(dayKey: day1)
        let cycle1Again = CycleDay.deterministicID(dayKey: day1)
        let cycle2 = CycleDay.deterministicID(dayKey: day2)
        #expect(cycle1 == cycle1Again)
        #expect(cycle1 != cycle2)
        #expect(seen.insert(cycle1).inserted)
        #expect(seen.insert(cycle2).inserted)

        let goalID = BodyGoal.dailyID
        #expect(seen.insert(goalID).inserted)
        #expect(goalID != FoodGoal.dailyID)

        let namespaces: Set<UUID> = [
            DeterministicID.habitCheckInNamespace,
            DeterministicID.stepCheckInNamespace,
            FoodGoal.namespace,
            BodyMetric.namespace,
            BodyGoal.namespace,
            CycleDay.namespace,
        ]
        #expect(namespaces.count == 6)
    }

    // MARK: - Unit Conversions

    @Test("Unit conversions round-trip accurately for kg↔lb, ml↔L, km↔mi")
    func unitConversionsRoundTrip() {
        let kg = 72.5
        let lb = BodyUnitConverter.kgToLb(kg)
        #expect(abs(lb - 159.8351400805) < 1e-6)
        #expect(abs(BodyUnitConverter.lbToKg(lb) - kg) < 1e-9)
        #expect(BodyUnitConverter.displayWeight(fromKg: kg, unit: .kg) == kg)
        #expect(abs(BodyUnitConverter.canonicalWeightKg(from: lb, unit: .lb) - kg) < 1e-9)
        #expect(BodyUnitConverter.formatWeight(kg: kg, unit: .kg) == "72.5 kg")
        #expect(BodyUnitConverter.formatWeight(kg: kg, unit: .lb) == "159.8 lb")

        let ml = 1_750.0
        let liters = BodyUnitConverter.mlToL(ml)
        #expect(abs(liters - 1.75) < 1e-9)
        #expect(abs(BodyUnitConverter.lToMl(liters) - ml) < 1e-9)
        #expect(BodyUnitConverter.formatWater(ml: ml, unit: .ml) == "1750 ml")
        #expect(BodyUnitConverter.formatWater(ml: ml, unit: .l) == "1.75 L")

        let km = 10.0
        let mi = BodyUnitConverter.kmToMi(km)
        #expect(abs(mi - 6.213711922) < 1e-6)
        #expect(abs(BodyUnitConverter.miToKm(mi) - km) < 1e-9)
        #expect(BodyUnitConverter.formatDistance(km: km, unit: .km) == "10.00 km")
        #expect(BodyUnitConverter.formatDistance(km: km, unit: .mi) == "6.21 mi")

        let defaults = MeasurementPreferences.default
        #expect(defaults.weightUnit == .kg)
        #expect(defaults.waterUnit == .ml)
        #expect(defaults.distanceUnit == .km)
    }

    // MARK: - Validation

    @Test("Body metric and goal validation rejects NaN, Inf, negative, fractional mood, and out-of-range values")
    func bodyValidationBounds() {
        #expect(throws: BodyValidationError.invalidWeight) { try BodyValidator.validateMetric(kind: .weight, value: 0.9) }
        #expect(throws: BodyValidationError.invalidWeight) { try BodyValidator.validateMetric(kind: .weight, value: 500.1) }
        #expect(throws: BodyValidationError.invalidWeight) { try BodyValidator.validateMetric(kind: .weight, value: .nan) }
        #expect(throws: BodyValidationError.invalidWeight) { try BodyValidator.validateMetric(kind: .weight, value: .infinity) }

        #expect(throws: BodyValidationError.invalidWater) { try BodyValidator.validateMetric(kind: .water, value: -1) }
        #expect(throws: BodyValidationError.invalidWater) { try BodyValidator.validateMetric(kind: .water, value: 25_001) }
        #expect(throws: BodyValidationError.invalidWater) { try BodyValidator.validateWaterAddition(current: 24_900, delta: 200) }
        #expect(throws: BodyValidationError.invalidWater) { try BodyValidator.validateWaterAddition(current: 1_000, delta: -50) }
        #expect(throws: BodyValidationError.invalidWater) { try BodyValidator.validateWaterAddition(current: 0, delta: .infinity) }

        #expect(throws: BodyValidationError.invalidSleep) { try BodyValidator.validateMetric(kind: .sleep, value: -5) }
        #expect(throws: BodyValidationError.invalidSleep) { try BodyValidator.validateMetric(kind: .sleep, value: 1_441) }

        #expect(throws: BodyValidationError.invalidMood) { try BodyValidator.validateMetric(kind: .mood, value: 0) }
        #expect(throws: BodyValidationError.invalidMood) { try BodyValidator.validateMetric(kind: .mood, value: 6) }
        #expect(throws: BodyValidationError.invalidMood) { try BodyValidator.validateMetric(kind: .mood, value: 3.5) }
        #expect((try? BodyValidator.validateMetric(kind: .mood, value: 4)) == 4)

        #expect(throws: BodyValidationError.invalidWaterGoal) { try BodyValidator.validateWaterGoal(99) }
        #expect(throws: BodyValidationError.invalidWaterGoal) { try BodyValidator.validateWaterGoal(25_001) }
        #expect(throws: BodyValidationError.invalidWaterGoal) { try BodyValidator.validateWaterGoal(.nan) }
        #expect((try? BodyValidator.validateWaterGoal(2_500)) == 2_500)
    }

    @Test("Workout and cycle validation rejects bad bounds, control/BOM/bidi chars, >500 char notes, and future dates")
    func workoutAndCycleValidation() {
        let now = Self.fixedNow

        #expect(throws: WorkoutValidationError.futureDate) {
            try WorkoutValidator.validate(
                WorkoutDraft(type: .run, startedAt: now.addingTimeInterval(60), durationMinutes: 30),
                now: now
            )
        }
        #expect(throws: WorkoutValidationError.invalidDuration) {
            try WorkoutValidator.validate(
                WorkoutDraft(type: .run, startedAt: now, durationMinutes: 0),
                now: now
            )
        }
        #expect(throws: WorkoutValidationError.invalidDuration) {
            try WorkoutValidator.validate(
                WorkoutDraft(type: .run, startedAt: now, durationMinutes: 1_441),
                now: now
            )
        }
        #expect(throws: WorkoutValidationError.invalidDistance) {
            try WorkoutValidator.validate(
                WorkoutDraft(type: .run, startedAt: now, durationMinutes: 30, distanceKm: 1_001),
                now: now
            )
        }
        #expect(throws: WorkoutValidationError.invalidDistance) {
            try WorkoutValidator.validate(
                WorkoutDraft(type: .run, startedAt: now, durationMinutes: 30, distanceKm: .nan),
                now: now
            )
        }
        #expect(throws: WorkoutValidationError.invalidCalories) {
            try WorkoutValidator.validate(
                WorkoutDraft(type: .run, startedAt: now, durationMinutes: 30, calories: 25_001),
                now: now
            )
        }
        #expect(throws: WorkoutValidationError.notesTooLong) {
            try WorkoutValidator.validate(
                WorkoutDraft(type: .run, startedAt: now, durationMinutes: 30, notes: String(repeating: "a", count: 501)),
                now: now
            )
        }
        #expect(throws: WorkoutValidationError.invalidCharacters) {
            try WorkoutValidator.validate(
                WorkoutDraft(type: .run, startedAt: now, durationMinutes: 30, notes: "hello\u{202E}world"),
                now: now
            )
        }
        #expect(throws: WorkoutValidationError.invalidCharacters) {
            try WorkoutValidator.validate(
                WorkoutDraft(type: .run, startedAt: now, durationMinutes: 30, notes: "\u{FEFF}bom"),
                now: now
            )
        }
        #expect(throws: WorkoutValidationError.invalidCharacters) {
            try WorkoutValidator.validate(
                WorkoutDraft(type: .run, startedAt: now, durationMinutes: 30, notes: "bad\u{0000}char"),
                now: now
            )
        }

        #expect(throws: CycleValidationError.noteTooLong) {
            try CycleValidator.validateNote(String(repeating: "x", count: 501))
        }
        #expect(throws: CycleValidationError.invalidCharacters) {
            try CycleValidator.validateNote("test\u{2066}bidi")
        }

        // DST spring-forward boundary in America/New_York (2026-03-08)
        let nyTZ = TimeZone(identifier: "America/New_York")!
        let nyCal = DayKey.isoCalendar(timeZone: nyTZ)
        let dstDay = DayKey(year: 2026, month: 3, day: 8)
        let nextDay = dstDay.addingDays(1, calendar: nyCal)
        #expect(nextDay == DayKey(year: 2026, month: 3, day: 9))
        #expect(throws: BodyValidationError.futureDate) {
            try BodyValidator.validateNotFuture(nextDay, today: dstDay)
        }
        #expect(throws: CycleValidationError.futureDate) {
            try CycleValidator.validateNotFuture(nextDay, today: dstDay)
        }
    }

    // MARK: - BodyService

    @Test("BodyService handles water accumulation, replace, soft-delete, resurrection, and goal CRUD")
    func bodyServiceWaterAndGoal() throws {
        let container = try makeContainer()
        let clock = TestClock(Self.fixedNow)
        let service = BodyService(
            context: container.mainContext,
            clock: clock,
            deviceID: "test-device",
            calendarProvider: { Self.utcCalendar }
        )

        let today = DayKey(year: 2026, month: 6, day: 15)
        try service.addWater(ml: 250, on: today)
        try service.addWater(ml: 500, on: today)
        #expect(try service.metric(kind: .water, on: today)?.value == 750)

        try service.setWater(ml: 1_200, on: today)
        #expect(try service.metric(kind: .water, on: today)?.value == 1_200)

        try service.deleteMetric(kind: .water, on: today)
        #expect(try service.metric(kind: .water, on: today) == nil)

        // Adding water after soft-delete resurrects from 0
        try service.addWater(ml: 300, on: today)
        let resurrected = try service.metric(kind: .water, on: today)
        #expect(resurrected?.value == 300)
        #expect(resurrected?.deletedAt == nil)

        // Overflow guard throws without mutating stored value
        #expect(throws: BodyValidationError.invalidWater) {
            try service.addWater(ml: 24_800, on: today)
        }
        #expect(try service.metric(kind: .water, on: today)?.value == 300)

        // Goal CRUD & tombstone resurrection
        #expect(try service.currentWaterGoal() == nil)
        try service.setWaterGoal(ml: 2_500)
        #expect(try service.currentWaterGoal()?.waterMl == 2_500)
        try service.clearWaterGoal()
        #expect(try service.currentWaterGoal() == nil)
        try service.setWaterGoal(ml: 3_000)
        #expect(try service.currentWaterGoal()?.waterMl == 3_000)
        #expect(try service.currentWaterGoal()?.id == BodyGoal.dailyID)
    }

    @Test("BodyService returns 7/30/90-day chart series with missing days and empty state")
    func bodyServiceSeries() throws {
        let container = try makeContainer()
        let clock = TestClock(Self.fixedNow)
        let service = BodyService(
            context: container.mainContext,
            clock: clock,
            deviceID: "test-device",
            calendarProvider: { Self.utcCalendar }
        )

        let end = DayKey(year: 2026, month: 6, day: 15)
        let emptyWeek = try service.series(kind: .weight, days: BodySeriesRange.week.days, endingOn: end)
        #expect(emptyWeek.count == 7)
        #expect(emptyWeek.allSatisfy { $0.value == nil })
        #expect(emptyWeek.first?.dayKey == DayKey(year: 2026, month: 6, day: 9))
        #expect(emptyWeek.last?.dayKey == end)

        try service.setMetric(kind: .weight, value: 70.0, on: DayKey(year: 2026, month: 6, day: 10))
        try service.setMetric(kind: .weight, value: 69.5, on: end)

        let week = try service.series(kind: .weight, days: 7, endingOn: end)
        #expect(week.count == 7)
        #expect(week[0].value == nil)
        #expect(week[1].value == 70.0)
        #expect(week[6].value == 69.5)

        let month = try service.series(kind: .weight, days: BodySeriesRange.month.days, endingOn: end)
        #expect(month.count == 30)
        #expect(month.compactMap(\.value).count == 2)

        let quarter = try service.series(kind: .weight, days: BodySeriesRange.quarter.days, endingOn: end)
        #expect(quarter.count == 90)
        #expect(quarter.compactMap(\.value).count == 2)
    }

    // MARK: - WorkoutService

    @Test("WorkoutService supports CRUD, reverse-chronological history, and Mon–Sun weekly summary across year boundary")
    func workoutServiceCRUDAndWeeklySummary() throws {
        let container = try makeContainer()
        let cal = Self.utcCalendar
        let clock = TestClock(Self.fixedNow)
        let service = WorkoutService(
            context: container.mainContext,
            clock: clock,
            deviceID: "test-device",
            calendarProvider: { cal }
        )

        // Empty week
        let empty = try service.weeklySummary(containing: DayKey(year: 2026, month: 6, day: 15), calendar: cal)
        #expect(empty.totalSessions == 0)
        #expect(empty.totalMinutes == 0)
        #expect(empty.totalsByType.isEmpty)

        // Cross-year ISO week: 2025-12-29 (Mon) to 2026-01-04 (Sun)
        let mon = DayKey(year: 2025, month: 12, day: 29).date(calendar: cal).addingTimeInterval(8 * 3600)
        let sun = DayKey(year: 2026, month: 1, day: 4).date(calendar: cal).addingTimeInterval(18 * 3600)
        let prevSun = DayKey(year: 2025, month: 12, day: 28).date(calendar: cal).addingTimeInterval(20 * 3600)

        let run = try service.createWorkout(
            WorkoutDraft(type: .run, startedAt: mon, durationMinutes: 40, intensity: .hard, distanceKm: 8.5, calories: 520, notes: "Tempo")
        )
        let lift = try service.createWorkout(
            WorkoutDraft(type: .strength, startedAt: sun, durationMinutes: 60, intensity: .moderate, distanceKm: 5.0, calories: 300)
        )
        _ = try service.createWorkout(
            WorkoutDraft(type: .walk, startedAt: prevSun, durationMinutes: 30, intensity: .easy, distanceKm: 2.0)
        )

        // Non-distance workout clears distanceKm
        #expect(run.distanceKm == 8.5)
        #expect(lift.distanceKm == nil)

        // Reverse-chronological history
        let history = try service.history()
        #expect(history.map(\.id) == [lift.id, run.id, history[2].id])
        #expect(history.first?.startedAt == sun)

        let crossYear = try service.weeklySummary(containing: DayKey(year: 2026, month: 1, day: 1), calendar: cal)
        #expect(crossYear.weekStart == DayKey(year: 2025, month: 12, day: 29))
        #expect(crossYear.weekEnd == DayKey(year: 2026, month: 1, day: 4))
        #expect(crossYear.totalSessions == 2)
        #expect(crossYear.totalMinutes == 100)
        #expect(crossYear.totalsByType[.run]?.distanceKm == 8.5)
        #expect(crossYear.totalsByType[.strength]?.minutes == 60)

        // Update & soft-delete
        try service.updateWorkout(
            id: run.id,
            draft: WorkoutDraft(type: .run, startedAt: mon, durationMinutes: 45, intensity: .moderate, distanceKm: 9.0, calories: 550)
        )
        let updatedSummary = try service.weeklySummary(containing: DayKey(year: 2026, month: 1, day: 1), calendar: cal)
        #expect(updatedSummary.totalMinutes == 105)

        try service.deleteWorkout(id: lift.id)
        let afterDelete = try service.history()
        #expect(afterDelete.count == 2)
    }

    // MARK: - CyclePredictionEngine & CycleService

    @Test("CyclePredictionEngine groups consecutive days, handles DST/month boundaries, and uses 3-cycle average")
    func cyclePredictionEngine() {
        let nyCal = DayKey.isoCalendar(timeZone: TimeZone(identifier: "America/New_York")!)

        // 0 and 1 period starts -> nil prediction
        #expect(CyclePredictionEngine.predictNextStart(from: [], calendar: nyCal) == nil)
        let singleRun = [
            DayKey(year: 2026, month: 1, day: 1),
            DayKey(year: 2026, month: 1, day: 2),
            DayKey(year: 2026, month: 1, day: 3),
        ]
        #expect(CyclePredictionEngine.periods(from: singleRun, calendar: nyCal).count == 1)
        #expect(CyclePredictionEngine.predictNextStart(from: singleRun, calendar: nyCal) == nil)

        // 2 period starts -> 1 cycle length (28 days)
        let twoStarts = [
            DayKey(year: 2026, month: 1, day: 1),
            DayKey(year: 2026, month: 1, day: 2),
            DayKey(year: 2026, month: 1, day: 29),
            DayKey(year: 2026, month: 1, day: 30),
        ]
        let pred2 = CyclePredictionEngine.predictNextStart(from: twoStarts, calendar: nyCal)
        #expect(pred2?.completedCycleLengths == [28])
        #expect(pred2?.averageCycleLengthDays == 28)
        #expect(pred2?.predictedNextStart == DayKey(year: 2026, month: 2, day: 26))
        #expect(pred2?.disclaimer == CyclePredictionEngine.disclaimer)
        #expect(CyclePredictionEngine.disclaimer == "Prediction only — not a method of contraception")

        // 5 period starts crossing DST (2026-03-08) -> cycle lengths [40, 28, 29, 30]
        // Average of last 3 = (28 + 29 + 30) / 3 = 29 (ignores older 40-day outlier)
        let p1 = DayKey(year: 2026, month: 1, day: 1)
        let p2 = p1.addingDays(40, calendar: nyCal) // Feb 10
        let p3 = p2.addingDays(28, calendar: nyCal) // Mar 10 (crosses spring-forward DST)
        let p4 = p3.addingDays(29, calendar: nyCal) // Apr 8
        let p5 = p4.addingDays(30, calendar: nyCal) // May 8
        let days = [p1, p1.addingDays(1, calendar: nyCal), p2, p3, p4, p5]

        let pred5 = CyclePredictionEngine.predictNextStart(from: days, calendar: nyCal)
        #expect(pred5?.completedCycleLengths == [40, 28, 29, 30])
        #expect(pred5?.averageCycleLengthDays == 29)
        #expect(pred5?.predictedNextStart == p5.addingDays(29, calendar: nyCal))
    }

    @Test("Cycle data persists across ModelContainer reopen on disk")
    func persistenceAcrossReopen() throws {
        let tempURL = FileManager.default.temporaryDirectory
            .appendingPathComponent("habito-inc5-\(UUID().uuidString).store")
        defer { try? FileManager.default.removeItem(at: tempURL) }

        let schema = Schema(BodySchema.models)
        let day = DayKey(year: 2026, month: 6, day: 10)

        do {
            let config = ModelConfiguration(schema: schema, url: tempURL)
            let container = try ModelContainer(for: schema, configurations: [config])
            let clock = TestClock(Self.fixedNow)
            let cycleService = CycleService(
                context: container.mainContext,
                clock: clock,
                deviceID: "device-a",
                calendarProvider: { Self.utcCalendar }
            )
            try cycleService.logCycleDay(dayKey: day, flow: .medium, symptoms: [.cramps, .cramps, .fatigue], note: "Day 1")
            let bodyService = BodyService(
                context: container.mainContext,
                clock: clock,
                deviceID: "device-a",
                calendarProvider: { Self.utcCalendar }
            )
            try bodyService.setMetric(kind: .weight, value: 68.4, on: day)
        }

        do {
            let config = ModelConfiguration(schema: schema, url: tempURL)
            let container = try ModelContainer(for: schema, configurations: [config])
            let clock = TestClock(Self.fixedNow)
            let cycleService = CycleService(
                context: container.mainContext,
                clock: clock,
                deviceID: "device-a",
                calendarProvider: { Self.utcCalendar }
            )
            let loadedCycle = try cycleService.cycleDay(on: day)
            #expect(loadedCycle?.flow == .medium)
            #expect(loadedCycle?.cycleSymptoms == [.cramps, .fatigue])
            #expect(loadedCycle?.note == "Day 1")

            let bodyService = BodyService(
                context: container.mainContext,
                clock: clock,
                deviceID: "device-a",
                calendarProvider: { Self.utcCalendar }
            )
            #expect(try bodyService.metric(kind: .weight, on: day)?.value == 68.4)
        }
    }
}
