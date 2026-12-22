import Foundation
import SwiftData

nonisolated enum BodySeriesRange: Int, CaseIterable, Sendable, Identifiable {
    case week = 7
    case month = 30
    case quarter = 90

    var id: Int { rawValue }
    var days: Int { rawValue }
}

nonisolated struct BodySeriesPoint: Equatable, Sendable, Identifiable {
    let dayKey: DayKey
    let value: Double?

    var id: DayKey { dayKey }
}

/// Service managing daily body metrics (weight, water, sleep, mood), water goal, and chart series.
final class BodyService {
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

    // MARK: - Metrics

    func metric(kind: BodyMetricKind, on dayKey: DayKey) throws -> BodyMetric? {
        let targetID = BodyMetric.deterministicID(kind: kind, dayKey: dayKey)
        var descriptor = FetchDescriptor<BodyMetric>(
            predicate: #Predicate { $0.id == targetID && $0.deletedAt == nil }
        )
        descriptor.fetchLimit = 1
        return try context.fetch(descriptor).first
    }

    @discardableResult
    func setMetric(kind: BodyMetricKind, value: Double, on dayKey: DayKey) throws -> BodyMetric {
        let now = try validateDateAndNow(dayKey)
        let validated = try BodyValidator.validateMetric(kind: kind, value: value)
        return try upsertMetric(kind: kind, value: validated, on: dayKey, at: now)
    }

    @discardableResult
    func setWater(ml: Double, on dayKey: DayKey) throws -> BodyMetric {
        try setMetric(kind: .water, value: ml, on: dayKey)
    }

    @discardableResult
    func addWater(ml: Double, on dayKey: DayKey) throws -> BodyMetric {
        let now = try validateDateAndNow(dayKey)
        let existing = try fetchMetricIncludingDeleted(kind: .water, on: dayKey)
        let currentValue = (existing?.deletedAt == nil ? existing?.value : nil) ?? 0
        let total = try BodyValidator.validateWaterAddition(current: currentValue, delta: ml)

        if let existing {
            existing.value = total
            existing.deletedAt = nil
            StoreHelpers.stamp(existing, at: now, deviceID: deviceID)
            try StoreHelpers.saveOrRollback(context)
            return existing
        }

        let record = BodyMetric(
            id: BodyMetric.deterministicID(kind: .water, dayKey: dayKey),
            kindRaw: BodyMetricKind.water.rawValue,
            dayKey: dayKey.rawValue,
            value: total,
            updatedAt: now,
            deletedAt: nil,
            isDirty: true,
            modifiedByDeviceID: deviceID
        )
        context.insert(record)
        try StoreHelpers.saveOrRollback(context)
        return record
    }

    func deleteMetric(kind: BodyMetricKind, on dayKey: DayKey) throws {
        guard let existing = try metric(kind: kind, on: dayKey) else { return }
        StoreHelpers.softDelete(existing, at: clock.now(), deviceID: deviceID)
        try StoreHelpers.saveOrRollback(context)
    }

    // MARK: - Water Goal

    func currentWaterGoal() throws -> BodyGoal? {
        let targetID = BodyGoal.dailyID
        var descriptor = FetchDescriptor<BodyGoal>(
            predicate: #Predicate { $0.id == targetID && $0.deletedAt == nil }
        )
        descriptor.fetchLimit = 1
        return try context.fetch(descriptor).first
    }

    @discardableResult
    func setWaterGoal(ml: Double) throws -> BodyGoal {
        let validated = try BodyValidator.validateWaterGoal(ml)
        let now = clock.now()
        let targetID = BodyGoal.dailyID
        var descriptor = FetchDescriptor<BodyGoal>(
            predicate: #Predicate { $0.id == targetID }
        )
        descriptor.fetchLimit = 1

        if let existing = try context.fetch(descriptor).first {
            existing.waterMl = validated
            existing.deletedAt = nil
            StoreHelpers.stamp(existing, at: now, deviceID: deviceID)
            try StoreHelpers.saveOrRollback(context)
            return existing
        }

        let goal = BodyGoal(
            id: targetID,
            waterMl: validated,
            updatedAt: now,
            deletedAt: nil,
            isDirty: true,
            modifiedByDeviceID: deviceID
        )
        context.insert(goal)
        try StoreHelpers.saveOrRollback(context)
        return goal
    }

    func clearWaterGoal() throws {
        guard let existing = try currentWaterGoal() else { return }
        StoreHelpers.softDelete(existing, at: clock.now(), deviceID: deviceID)
        try StoreHelpers.saveOrRollback(context)
    }

    // MARK: - Chart Series

    func series(
        kind: BodyMetricKind,
        days: Int,
        endingOn endDay: DayKey
    ) throws -> [BodySeriesPoint] {
        guard days > 0 else { return [] }
        let calendar = calendarProvider()
        let startDay = endDay.addingDays(-(days - 1), calendar: calendar)
        let startRaw = startDay.rawValue
        let endRaw = endDay.rawValue
        let kindRaw = kind.rawValue

        let descriptor = FetchDescriptor<BodyMetric>(
            predicate: #Predicate {
                $0.kindRaw == kindRaw
                    && $0.dayKey >= startRaw
                    && $0.dayKey <= endRaw
                    && $0.deletedAt == nil
            }
        )
        let records = try context.fetch(descriptor)
        var valuesByDay: [String: Double] = [:]
        valuesByDay.reserveCapacity(records.count)
        for record in records {
            valuesByDay[record.dayKey] = record.value
        }

        return (0..<days).map { offset in
            let day = startDay.addingDays(offset, calendar: calendar)
            return BodySeriesPoint(dayKey: day, value: valuesByDay[day.rawValue])
        }
    }

    // MARK: - Helpers

    private func validateDateAndNow(_ dayKey: DayKey) throws -> Date {
        let now = clock.now()
        let today = DayKey.dayKey(for: now, calendar: calendarProvider())
        try BodyValidator.validateNotFuture(dayKey, today: today)
        return now
    }

    private func fetchMetricIncludingDeleted(kind: BodyMetricKind, on dayKey: DayKey) throws -> BodyMetric? {
        let targetID = BodyMetric.deterministicID(kind: kind, dayKey: dayKey)
        var descriptor = FetchDescriptor<BodyMetric>(
            predicate: #Predicate { $0.id == targetID }
        )
        descriptor.fetchLimit = 1
        return try context.fetch(descriptor).first
    }

    private func upsertMetric(
        kind: BodyMetricKind,
        value: Double,
        on dayKey: DayKey,
        at now: Date
    ) throws -> BodyMetric {
        if let existing = try fetchMetricIncludingDeleted(kind: kind, on: dayKey) {
            existing.value = value
            existing.deletedAt = nil
            StoreHelpers.stamp(existing, at: now, deviceID: deviceID)
            try StoreHelpers.saveOrRollback(context)
            return existing
        }

        let record = BodyMetric(
            id: BodyMetric.deterministicID(kind: kind, dayKey: dayKey),
            kindRaw: kind.rawValue,
            dayKey: dayKey.rawValue,
            value: value,
            updatedAt: now,
            deletedAt: nil,
            isDirty: true,
            modifiedByDeviceID: deviceID
        )
        context.insert(record)
        try StoreHelpers.saveOrRollback(context)
        return record
    }
}
