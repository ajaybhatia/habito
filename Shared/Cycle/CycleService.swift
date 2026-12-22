import Foundation
import SwiftData

nonisolated struct CyclePeriod: Equatable, Sendable, Identifiable {
    let start: DayKey
    let end: DayKey
    let lengthDays: Int

    var id: DayKey { start }
}

nonisolated struct CyclePrediction: Equatable, Sendable {
    let predictedNextStart: DayKey
    let averageCycleLengthDays: Int
    let completedCycleLengths: [Int]
    let disclaimer: String
}

/// Pure cycle period grouping and next-start estimation engine.
/// Provides period-start estimates only.
nonisolated enum CyclePredictionEngine {
    static let disclaimer = "Prediction only — not a method of contraception"

    static func daysBetween(
        _ start: DayKey,
        and end: DayKey,
        calendar: Calendar = DayKey.isoCalendar()
    ) -> Int {
        calendar.dateComponents(
            [.day],
            from: start.date(calendar: calendar),
            to: end.date(calendar: calendar)
        ).day ?? 0
    }

    static func periods(
        from days: [DayKey],
        calendar: Calendar = DayKey.isoCalendar()
    ) -> [CyclePeriod] {
        let sorted = Array(Set(days)).sorted()
        guard let first = sorted.first else { return [] }

        var result: [CyclePeriod] = []
        var runStart = first
        var runEnd = first
        var runLength = 1

        for day in sorted.dropFirst() {
            if day == runEnd.addingDays(1, calendar: calendar) {
                runEnd = day
                runLength += 1
            } else {
                result.append(CyclePeriod(start: runStart, end: runEnd, lengthDays: runLength))
                runStart = day
                runEnd = day
                runLength = 1
            }
        }
        result.append(CyclePeriod(start: runStart, end: runEnd, lengthDays: runLength))
        return result
    }

    static func cycleLengths(
        from periods: [CyclePeriod],
        calendar: Calendar = DayKey.isoCalendar()
    ) -> [Int] {
        guard periods.count >= 2 else { return [] }
        return zip(periods, periods.dropFirst()).map { earlier, later in
            daysBetween(earlier.start, and: later.start, calendar: calendar)
        }
    }

    static func predictNextStart(
        from days: [DayKey],
        calendar: Calendar = DayKey.isoCalendar()
    ) -> CyclePrediction? {
        let grouped = periods(from: days, calendar: calendar)
        guard grouped.count >= 2, let lastPeriod = grouped.last else {
            return nil
        }
        let lengths = cycleLengths(from: grouped, calendar: calendar)
        let recent = Array(lengths.suffix(3))
        guard !recent.isEmpty else { return nil }
        let average = Int((Double(recent.reduce(0, +)) / Double(recent.count)).rounded())
        let predicted = lastPeriod.start.addingDays(average, calendar: calendar)
        return CyclePrediction(
            predictedNextStart: predicted,
            averageCycleLengthDays: average,
            completedCycleLengths: lengths,
            disclaimer: disclaimer
        )
    }
}

/// Service managing cycle day entries, period grouping, and next-start estimates.
final class CycleService {
    private let context: ModelContext
    private let clock: any Clock
    private let deviceID: String
    private let calendarProvider: () -> Calendar

    init(
        context: ModelContext,
        clock: any Clock = SystemClock(),
        deviceID: String,
        calendarProvider: @escaping () -> Calendar = { DayKey.isoCalendar() }
    ) {
        self.context = context
        self.clock = clock
        self.deviceID = deviceID
        self.calendarProvider = calendarProvider
    }

    func cycleDay(on dayKey: DayKey) throws -> CycleDay? {
        let targetID = CycleDay.deterministicID(dayKey: dayKey)
        var descriptor = FetchDescriptor<CycleDay>(
            predicate: #Predicate { $0.id == targetID && $0.deletedAt == nil }
        )
        descriptor.fetchLimit = 1
        return try context.fetch(descriptor).first
    }

    func allActiveCycleDays() throws -> [CycleDay] {
        let descriptor = FetchDescriptor<CycleDay>(
            predicate: #Predicate { $0.deletedAt == nil },
            sortBy: [SortDescriptor(\.dayKey, order: .forward)]
        )
        return try context.fetch(descriptor)
    }

    @discardableResult
    func logCycleDay(
        dayKey: DayKey,
        flow: CycleFlow,
        symptoms: [CycleSymptom] = [],
        note: String? = nil
    ) throws -> CycleDay {
        let now = clock.now()
        let today = DayKey.dayKey(for: now, calendar: calendarProvider())
        try CycleValidator.validateNotFuture(dayKey, today: today)
        let validatedNote = try CycleValidator.validateNote(note)
        let normalizedSymptoms = CycleValidator.normalizeSymptoms(symptoms)

        let targetID = CycleDay.deterministicID(dayKey: dayKey)
        var descriptor = FetchDescriptor<CycleDay>(
            predicate: #Predicate { $0.id == targetID }
        )
        descriptor.fetchLimit = 1

        if let existing = try context.fetch(descriptor).first {
            existing.flowRaw = flow.rawValue
            existing.symptoms = normalizedSymptoms
            existing.note = validatedNote
            existing.deletedAt = nil
            StoreHelpers.stamp(existing, at: now, deviceID: deviceID)
            try StoreHelpers.saveOrRollback(context)
            return existing
        }

        let record = CycleDay(
            id: targetID,
            dayKey: dayKey.rawValue,
            flowRaw: flow.rawValue,
            symptoms: normalizedSymptoms,
            note: validatedNote,
            updatedAt: now,
            deletedAt: nil,
            isDirty: true,
            modifiedByDeviceID: deviceID
        )
        context.insert(record)
        try StoreHelpers.saveOrRollback(context)
        return record
    }

    func deleteCycleDay(on dayKey: DayKey) throws {
        guard let existing = try cycleDay(on: dayKey) else { return }
        StoreHelpers.softDelete(existing, at: clock.now(), deviceID: deviceID)
        try StoreHelpers.saveOrRollback(context)
    }

    func periods() throws -> [CyclePeriod] {
        let days = try allActiveCycleDays().compactMap { DayKey(rawValue: $0.dayKey) }
        return CyclePredictionEngine.periods(from: days, calendar: calendarProvider())
    }

    func prediction() throws -> CyclePrediction? {
        let days = try allActiveCycleDays().compactMap { DayKey(rawValue: $0.dayKey) }
        return CyclePredictionEngine.predictNextStart(from: days, calendar: calendarProvider())
    }
}
