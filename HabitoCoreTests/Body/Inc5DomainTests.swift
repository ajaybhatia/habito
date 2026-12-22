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
        let walk = try service.createWorkout(
            WorkoutDraft(type: .walk, startedAt: prevSun, durationMinutes: 30, intensity: .easy, distanceKm: 2.0)
        )

        // Non-distance workout clears distanceKm
        #expect(run.distanceKm == 8.5)
        #expect(lift.distanceKm == nil)

        // Reverse-chronological history
        let history = try service.history()
        #expect(history.map(\.id) == [lift.id, run.id, walk.id])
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

    // MARK: - QA Edge Cases: BodyMetric

    @Test("QA: BodyMetric exact boundaries, water overflow 25_000+1, and non-finite/negative addWater/setWater")
    func qaBodyMetricBoundariesAndWaterOverflow() throws {
        // Weight exact boundaries
        #expect((try BodyValidator.validateMetric(kind: .weight, value: 1)) == 1)
        #expect((try BodyValidator.validateMetric(kind: .weight, value: 500)) == 500)
        #expect(throws: BodyValidationError.invalidWeight) {
            try BodyValidator.validateMetric(kind: .weight, value: 0)
        }
        #expect(throws: BodyValidationError.invalidWeight) {
            try BodyValidator.validateMetric(kind: .weight, value: -1)
        }
        #expect(throws: BodyValidationError.invalidWeight) {
            try BodyValidator.validateMetric(kind: .weight, value: -.infinity)
        }

        // Sleep exact boundaries
        #expect((try BodyValidator.validateMetric(kind: .sleep, value: 0)) == 0)
        #expect((try BodyValidator.validateMetric(kind: .sleep, value: 1_440)) == 1_440)
        #expect(throws: BodyValidationError.invalidSleep) {
            try BodyValidator.validateMetric(kind: .sleep, value: -0.5)
        }
        #expect(throws: BodyValidationError.invalidSleep) {
            try BodyValidator.validateMetric(kind: .sleep, value: .nan)
        }
        #expect(throws: BodyValidationError.invalidSleep) {
            try BodyValidator.validateMetric(kind: .sleep, value: .infinity)
        }

        // Mood exact boundaries and fractional rejection
        #expect((try BodyValidator.validateMetric(kind: .mood, value: 1)) == 1)
        #expect((try BodyValidator.validateMetric(kind: .mood, value: 5)) == 5)
        #expect(throws: BodyValidationError.invalidMood) {
            try BodyValidator.validateMetric(kind: .mood, value: 3.5)
        }
        #expect(throws: BodyValidationError.invalidMood) {
            try BodyValidator.validateMetric(kind: .mood, value: 1.01)
        }
        #expect(throws: BodyValidationError.invalidMood) {
            try BodyValidator.validateMetric(kind: .mood, value: .nan)
        }
        #expect(throws: BodyValidationError.invalidMood) {
            try BodyValidator.validateMetric(kind: .mood, value: .infinity)
        }

        // Water exact boundaries and 25_000 + 1 overflow
        #expect((try BodyValidator.validateMetric(kind: .water, value: 0)) == 0)
        #expect((try BodyValidator.validateMetric(kind: .water, value: 25_000)) == 25_000)
        #expect(throws: BodyValidationError.invalidWater) {
            try BodyValidator.validateWaterAddition(current: 25_000, delta: 1)
        }

        // Water goal exact boundaries
        #expect((try BodyValidator.validateWaterGoal(100)) == 100)
        #expect((try BodyValidator.validateWaterGoal(25_000)) == 25_000)
        #expect(throws: BodyValidationError.invalidWaterGoal) {
            try BodyValidator.validateWaterGoal(-.infinity)
        }
        #expect(throws: BodyValidationError.invalidWaterGoal) {
            try BodyValidator.validateWaterGoal(.infinity)
        }

        // Service-level addWater / setWater guards without mutating stored value
        let container = try makeContainer()
        let clock = TestClock(Self.fixedNow)
        let service = BodyService(
            context: container.mainContext,
            clock: clock,
            deviceID: "qa-device",
            calendarProvider: { Self.utcCalendar }
        )
        let today = DayKey(year: 2026, month: 6, day: 15)

        try service.setWater(ml: 25_000, on: today)
        #expect(try service.metric(kind: .water, on: today)?.value == 25_000)

        // Adding 0 at cap is allowed and stays 25_000
        try service.addWater(ml: 0, on: today)
        #expect(try service.metric(kind: .water, on: today)?.value == 25_000)

        // 25_000 + 1 overflows and leaves stored value untouched
        #expect(throws: BodyValidationError.invalidWater) {
            try service.addWater(ml: 1, on: today)
        }
        #expect(try service.metric(kind: .water, on: today)?.value == 25_000)

        for bad in [-1.0, .nan, .infinity, -.infinity] {
            #expect(throws: BodyValidationError.invalidWater) {
                try service.addWater(ml: bad, on: today)
            }
            #expect(throws: BodyValidationError.invalidWater) {
                try service.setWater(ml: bad, on: today)
            }
            #expect(try service.metric(kind: .water, on: today)?.value == 25_000)
        }
    }

    // MARK: - QA Edge Cases: Workout

    @Test("QA: Workout non-distance types clear distance, future/notes/calories edges")
    func qaWorkoutValidationEdges() throws {
        let now = Self.fixedNow

        // All non-distance types clear valid distance to nil
        for nonDistanceType in [WorkoutType.strength, .yoga, .other] {
            let validated = try WorkoutValidator.validate(
                WorkoutDraft(type: nonDistanceType, startedAt: now, durationMinutes: 30, distanceKm: 5.0),
                now: now
            )
            #expect(validated.distanceKm == nil)

            // Invalid distance is still rejected on non-distance types
            #expect(throws: WorkoutValidationError.invalidDistance) {
                try WorkoutValidator.validate(
                    WorkoutDraft(type: nonDistanceType, startedAt: now, durationMinutes: 30, distanceKm: -1),
                    now: now
                )
            }
            #expect(throws: WorkoutValidationError.invalidDistance) {
                try WorkoutValidator.validate(
                    WorkoutDraft(type: nonDistanceType, startedAt: now, durationMinutes: 30, distanceKm: .nan),
                    now: now
                )
            }
        }

        // All distance-supporting types retain valid distance including 0 and 1000
        for distanceType in [WorkoutType.run, .walk, .cycle, .swim] {
            let zeroDist = try WorkoutValidator.validate(
                WorkoutDraft(type: distanceType, startedAt: now, durationMinutes: 1, distanceKm: 0),
                now: now
            )
            #expect(zeroDist.distanceKm == 0)

            let maxDist = try WorkoutValidator.validate(
                WorkoutDraft(type: distanceType, startedAt: now, durationMinutes: 1_440, distanceKm: 1_000),
                now: now
            )
            #expect(maxDist.distanceKm == 1_000)
        }

        // Exact now accepted; 1 minute ahead rejected
        _ = try WorkoutValidator.validate(
            WorkoutDraft(type: .run, startedAt: now, durationMinutes: 10),
            now: now
        )
        #expect(throws: WorkoutValidationError.futureDate) {
            try WorkoutValidator.validate(
                WorkoutDraft(type: .run, startedAt: now.addingTimeInterval(60), durationMinutes: 10),
                now: now
            )
        }

        // Empty and whitespace-only notes normalize to nil; 500 chars and newlines accepted
        let emptyNote = try WorkoutValidator.validate(
            WorkoutDraft(type: .walk, startedAt: now, durationMinutes: 10, notes: ""),
            now: now
        )
        #expect(emptyNote.notes == nil)

        let whitespaceNote = try WorkoutValidator.validate(
            WorkoutDraft(type: .walk, startedAt: now, durationMinutes: 10, notes: "   \t\n  "),
            now: now
        )
        #expect(whitespaceNote.notes == nil)

        let exact500 = String(repeating: "a", count: 500)
        let okNote = try WorkoutValidator.validate(
            WorkoutDraft(type: .walk, startedAt: now, durationMinutes: 10, notes: exact500),
            now: now
        )
        #expect(okNote.notes == exact500)

        let multiline = try WorkoutValidator.validate(
            WorkoutDraft(type: .walk, startedAt: now, durationMinutes: 10, notes: "Line 1\nLine 2"),
            now: now
        )
        #expect(multiline.notes == "Line 1\nLine 2")

        #expect(throws: WorkoutValidationError.notesTooLong) {
            try WorkoutValidator.validate(
                WorkoutDraft(type: .walk, startedAt: now, durationMinutes: 10, notes: String(repeating: "a", count: 501)),
                now: now
            )
        }

        for badNote in ["a\u{0000}b", "a\u{0007}b", "a\u{001F}b", "a\u{007F}b", "\u{FEFF}start", "bidi\u{202E}end"] {
            #expect(throws: WorkoutValidationError.invalidCharacters) {
                try WorkoutValidator.validate(
                    WorkoutDraft(type: .walk, startedAt: now, durationMinutes: 10, notes: badNote),
                    now: now
                )
            }
        }

        // Calories boundaries and invalid values
        let zeroCal = try WorkoutValidator.validate(
            WorkoutDraft(type: .run, startedAt: now, durationMinutes: 10, calories: 0),
            now: now
        )
        #expect(zeroCal.calories == 0)
        let maxCal = try WorkoutValidator.validate(
            WorkoutDraft(type: .run, startedAt: now, durationMinutes: 10, calories: 25_000),
            now: now
        )
        #expect(maxCal.calories == 25_000)

        for badCalories in [-0.1, .nan, .infinity, -.infinity, 25_000.1] {
            #expect(throws: WorkoutValidationError.invalidCalories) {
                try WorkoutValidator.validate(
                    WorkoutDraft(type: .run, startedAt: now, durationMinutes: 10, calories: badCalories),
                    now: now
                )
            }
        }
    }

    @Test("QA: WorkoutService weekly summary Mon–Sun boundaries across DST spring-forward and fall-back")
    func qaWorkoutWeeklySummaryAcrossDST() throws {
        let nyTZ = TimeZone(identifier: "America/New_York")!
        let nyCal = DayKey.isoCalendar(timeZone: nyTZ)
        let container = try makeContainer()
        // Clock after fall-back so both DST weeks are in the past
        let afterFallBack = DayKey(year: 2026, month: 12, day: 1).date(calendar: nyCal)
        let service = WorkoutService(
            context: container.mainContext,
            clock: TestClock(afterFallBack),
            deviceID: "qa-device",
            calendarProvider: { nyCal }
        )

        // Spring-forward week: 2026-03-02 (Mon) – 2026-03-08 (Sun, DST springs forward at 02:00)
        let springPrevSun = DayKey(year: 2026, month: 3, day: 1).date(calendar: nyCal).addingTimeInterval(23 * 3600 + 59 * 60)
        let springMon = DayKey(year: 2026, month: 3, day: 2).date(calendar: nyCal)
        let springSunLate = nyCal.date(from: DateComponents(year: 2026, month: 3, day: 8, hour: 23, minute: 30))!
        let springNextMon = DayKey(year: 2026, month: 3, day: 9).date(calendar: nyCal)

        _ = try service.createWorkout(WorkoutDraft(type: .walk, startedAt: springPrevSun, durationMinutes: 15))
        _ = try service.createWorkout(WorkoutDraft(type: .run, startedAt: springMon, durationMinutes: 30, distanceKm: 5))
        _ = try service.createWorkout(WorkoutDraft(type: .yoga, startedAt: springSunLate, durationMinutes: 45, distanceKm: 3))
        _ = try service.createWorkout(WorkoutDraft(type: .cycle, startedAt: springNextMon, durationMinutes: 60))

        let springSummary = try service.weeklySummary(containing: DayKey(year: 2026, month: 3, day: 8), calendar: nyCal)
        #expect(springSummary.weekStart == DayKey(year: 2026, month: 3, day: 2))
        #expect(springSummary.weekEnd == DayKey(year: 2026, month: 3, day: 8))
        #expect(springSummary.totalSessions == 2)
        #expect(springSummary.totalMinutes == 75)
        #expect(springSummary.totalsByType[.run]?.distanceKm == 5)
        #expect(springSummary.totalsByType[.yoga]?.distanceKm == 0)

        // Fall-back week: 2026-10-26 (Mon) – 2026-11-01 (Sun, DST falls back at 02:00)
        let fallPrevSun = DayKey(year: 2026, month: 10, day: 25).date(calendar: nyCal).addingTimeInterval(23 * 3600)
        let fallMon = DayKey(year: 2026, month: 10, day: 26).date(calendar: nyCal)
        let fallSunLate = nyCal.date(from: DateComponents(year: 2026, month: 11, day: 1, hour: 23, minute: 30))!
        let fallNextMon = DayKey(year: 2026, month: 11, day: 2).date(calendar: nyCal)

        _ = try service.createWorkout(WorkoutDraft(type: .walk, startedAt: fallPrevSun, durationMinutes: 20))
        _ = try service.createWorkout(WorkoutDraft(type: .swim, startedAt: fallMon, durationMinutes: 40, distanceKm: 1.5))
        _ = try service.createWorkout(WorkoutDraft(type: .strength, startedAt: fallSunLate, durationMinutes: 50))
        _ = try service.createWorkout(WorkoutDraft(type: .other, startedAt: fallNextMon, durationMinutes: 10))

        let fallSummary = try service.weeklySummary(containing: DayKey(year: 2026, month: 11, day: 1), calendar: nyCal)
        #expect(fallSummary.weekStart == DayKey(year: 2026, month: 10, day: 26))
        #expect(fallSummary.weekEnd == DayKey(year: 2026, month: 11, day: 1))
        #expect(fallSummary.totalSessions == 2)
        #expect(fallSummary.totalMinutes == 90)
        #expect(fallSummary.totalsByType[.swim]?.distanceKm == 1.5)
        #expect(fallSummary.totalsByType[.strength]?.minutes == 50)
    }

    // MARK: - QA Edge Cases: Cycle

    @Test("QA: CyclePredictionEngine handles single-day periods, 2-day gaps, .5 rounding, unordered/duplicate days, and last-3 window")
    func qaCyclePredictionEdgeCases() {
        let cal = Self.utcCalendar

        // Single-day periods separated by a gap of 2 days (Jan 1, Jan 3 -> 2 periods)
        let gapDays = [DayKey(year: 2026, month: 1, day: 1), DayKey(year: 2026, month: 1, day: 3)]
        let gapPeriods = CyclePredictionEngine.periods(from: gapDays, calendar: cal)
        #expect(gapPeriods.count == 2)
        #expect(gapPeriods[0] == CyclePeriod(start: DayKey(year: 2026, month: 1, day: 1), end: DayKey(year: 2026, month: 1, day: 1), lengthDays: 1))
        #expect(gapPeriods[1] == CyclePeriod(start: DayKey(year: 2026, month: 1, day: 3), end: DayKey(year: 2026, month: 1, day: 3), lengthDays: 1))

        // Unordered + duplicate days produce identical periods and prediction
        let p1 = DayKey(year: 2026, month: 1, day: 1)
        let p2 = p1.addingDays(28, calendar: cal)
        let p3 = p2.addingDays(29, calendar: cal)
        let ordered = [p1, p1.addingDays(1, calendar: cal), p2, p3]
        let messy = [p3, p2, p1.addingDays(1, calendar: cal), p2, p1, p3, p1]
        #expect(CyclePredictionEngine.periods(from: messy, calendar: cal) == CyclePredictionEngine.periods(from: ordered, calendar: cal))

        // .5 rounding: (28 + 29) / 2 = 28.5 -> Double.rounded() rounds to 29
        let halfPred = CyclePredictionEngine.predictNextStart(from: messy, calendar: cal)
        #expect(halfPred?.completedCycleLengths == [28, 29])
        #expect(halfPred?.averageCycleLengthDays == 29)
        #expect(halfPred?.predictedNextStart == p3.addingDays(29, calendar: cal))

        // 6 period starts -> 5 completed lengths [60, 15, 27, 28, 29]; last 3 = [27, 28, 29] -> avg 28
        let s1 = DayKey(year: 2025, month: 1, day: 1)
        let s2 = s1.addingDays(60, calendar: cal)
        let s3 = s2.addingDays(15, calendar: cal)
        let s4 = s3.addingDays(27, calendar: cal)
        let s5 = s4.addingDays(28, calendar: cal)
        let s6 = s5.addingDays(29, calendar: cal)
        let pred6 = CyclePredictionEngine.predictNextStart(from: [s6, s2, s4, s1, s5, s3], calendar: cal)
        #expect(pred6?.completedCycleLengths == [60, 15, 27, 28, 29])
        #expect(pred6?.averageCycleLengthDays == 28)
        #expect(pred6?.predictedNextStart == s6.addingDays(28, calendar: cal))
    }

    @Test("QA: Soft-deleted CycleDay excluded from periods/prediction and unknown CycleSymptom values filtered")
    func qaCycleSoftDeleteAndUnknownSymptoms() throws {
        let container = try makeContainer()
        let cal = Self.utcCalendar
        let service = CycleService(
            context: container.mainContext,
            clock: TestClock(Self.fixedNow),
            deviceID: "qa-device",
            calendarProvider: { cal }
        )

        let p1 = DayKey(year: 2026, month: 4, day: 1)
        let p2 = DayKey(year: 2026, month: 4, day: 29)
        let p3 = DayKey(year: 2026, month: 5, day: 27)
        try service.logCycleDay(dayKey: p1, flow: .light)
        try service.logCycleDay(dayKey: p2, flow: .medium)
        try service.logCycleDay(dayKey: p3, flow: .heavy)

        #expect(try service.periods().count == 3)
        #expect(try service.prediction()?.averageCycleLengthDays == 28)

        // Delete middle period -> single remaining cycle of 56 days
        try service.deleteCycleDay(on: p2)
        #expect(try service.periods().count == 2)
        #expect(try service.prediction()?.completedCycleLengths == [56])
        #expect(try service.prediction()?.averageCycleLengthDays == 56)

        // Delete one more -> fewer than 2 starts -> nil prediction
        try service.deleteCycleDay(on: p1)
        #expect(try service.periods().count == 1)
        #expect(try service.prediction() == nil)

        // Unknown raw symptom values stored in SwiftData are filtered out
        let unknownDay = DayKey(year: 2026, month: 6, day: 1)
        let record = CycleDay(
            id: CycleDay.deterministicID(dayKey: unknownDay),
            dayKey: unknownDay.rawValue,
            flowRaw: CycleFlow.medium.rawValue,
            symptoms: ["cramps", "unknown_future_symptom", "", "fatigue"],
            note: nil,
            updatedAt: Self.fixedNow,
            deletedAt: nil,
            isDirty: true,
            modifiedByDeviceID: "qa-device"
        )
        container.mainContext.insert(record)
        try container.mainContext.save()

        let fetched = try service.cycleDay(on: unknownDay)
        #expect(fetched?.cycleSymptoms == [.cramps, .fatigue])
        #expect(fetched?.snapshot?.symptoms == [.cramps, .fatigue])
    }

    // MARK: - QA Edge Cases: BodyUnitConverter

    @Test("QA: BodyUnitConverter non-finite/negative propagation and kg↔lb↔kg precision round-trip")
    func qaBodyUnitConverterEdges() {
        for kg in [0.0, 1.0, 55.3, 72.5, 120.75, 500.0] {
            let roundTrip = BodyUnitConverter.lbToKg(BodyUnitConverter.kgToLb(kg))
            #expect(abs(roundTrip - kg) < 1e-12)
        }
        for ml in [0.0, 250.0, 1_750.0, 25_000.0] {
            let roundTrip = BodyUnitConverter.lToMl(BodyUnitConverter.mlToL(ml))
            #expect(abs(roundTrip - ml) < 1e-12)
        }
        for km in [0.0, 1.5, 10.0, 42.195, 1_000.0] {
            let roundTrip = BodyUnitConverter.miToKm(BodyUnitConverter.kmToMi(km))
            #expect(abs(roundTrip - km) < 1e-12)
        }

        // Non-finite inputs propagate without trapping in numeric helpers
        #expect(BodyUnitConverter.kgToLb(.nan).isNaN)
        #expect(BodyUnitConverter.lbToKg(.nan).isNaN)
        #expect(BodyUnitConverter.kgToLb(.infinity) == .infinity)
        #expect(BodyUnitConverter.lbToKg(-.infinity) == -.infinity)
        #expect(BodyUnitConverter.mlToL(.nan).isNaN)
        #expect(BodyUnitConverter.lToMl(.infinity) == .infinity)
        #expect(BodyUnitConverter.kmToMi(.nan).isNaN)
        #expect(BodyUnitConverter.miToKm(-.infinity) == -.infinity)

        // formatWater handles non-finite and huge finite values without trapping
        #expect(BodyUnitConverter.formatWater(ml: .nan, unit: .ml) == "— ml")
        #expect(BodyUnitConverter.formatWater(ml: .infinity, unit: .ml) == "— ml")
        #expect(BodyUnitConverter.formatWater(ml: -.infinity, unit: .l) == "— L")
        #expect(BodyUnitConverter.formatWater(ml: 1e25, unit: .ml).hasSuffix(" ml"))

        // Negative values propagate linearly
        #expect(abs(BodyUnitConverter.kgToLb(-10) - (-22.046226218)) < 1e-9)
        #expect(abs(BodyUnitConverter.lbToKg(BodyUnitConverter.kgToLb(-10)) - (-10)) < 1e-12)
    }
}
