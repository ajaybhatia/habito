import Foundation
import SwiftData

nonisolated struct WorkoutTypeSummary: Equatable, Sendable {
    var sessions: Int
    var minutes: Int
    var distanceKm: Double
    var calories: Double

    static let zero = WorkoutTypeSummary(sessions: 0, minutes: 0, distanceKm: 0, calories: 0)
}

nonisolated struct WorkoutWeeklySummary: Equatable, Sendable {
    let weekStart: DayKey
    let weekEnd: DayKey
    let totalSessions: Int
    let totalMinutes: Int
    let totalsByType: [WorkoutType: WorkoutTypeSummary]
}

/// Service managing workout CRUD, reverse-chronological history, and Mon–Sun ISO weekly summaries.
final class WorkoutService {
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

    @discardableResult
    func createWorkout(_ draft: WorkoutDraft) throws -> Workout {
        let now = clock.now()
        let validated = try WorkoutValidator.validate(draft, now: now)
        let workout = Workout(
            typeRaw: validated.type.rawValue,
            startedAt: validated.startedAt,
            durationMinutes: validated.durationMinutes,
            intensityRaw: validated.intensity.rawValue,
            distanceKm: validated.distanceKm,
            calories: validated.calories,
            notes: validated.notes,
            updatedAt: now,
            deletedAt: nil,
            isDirty: true,
            modifiedByDeviceID: deviceID
        )
        context.insert(workout)
        try StoreHelpers.saveOrRollback(context)
        return workout
    }

    @discardableResult
    func updateWorkout(id: UUID, draft: WorkoutDraft) throws -> Workout {
        let now = clock.now()
        let validated = try WorkoutValidator.validate(draft, now: now)
        let workout = try requireActiveWorkout(id: id)
        workout.typeRaw = validated.type.rawValue
        workout.startedAt = validated.startedAt
        workout.durationMinutes = validated.durationMinutes
        workout.intensityRaw = validated.intensity.rawValue
        workout.distanceKm = validated.distanceKm
        workout.calories = validated.calories
        workout.notes = validated.notes
        StoreHelpers.stamp(workout, at: now, deviceID: deviceID)
        try StoreHelpers.saveOrRollback(context)
        return workout
    }

    func deleteWorkout(id: UUID) throws {
        let workout = try requireActiveWorkout(id: id)
        StoreHelpers.softDelete(workout, at: clock.now(), deviceID: deviceID)
        try StoreHelpers.saveOrRollback(context)
    }

    func history() throws -> [Workout] {
        let descriptor = FetchDescriptor<Workout>(
            predicate: #Predicate { $0.deletedAt == nil },
            sortBy: [SortDescriptor(\.startedAt, order: .reverse)]
        )
        return try context.fetch(descriptor)
    }

    func weeklySummary(
        containing dayKey: DayKey,
        calendar: Calendar? = nil
    ) throws -> WorkoutWeeklySummary {
        let resolvedCalendar = calendar ?? calendarProvider()
        let weekStart = dayKey.weekStart(calendar: resolvedCalendar)
        let weekEnd = dayKey.weekEnd(calendar: resolvedCalendar)

        let lowerBound = weekStart.date(calendar: resolvedCalendar)
        let upperBoundExclusive = weekEnd.addingDays(1, calendar: resolvedCalendar).date(calendar: resolvedCalendar)

        let descriptor = FetchDescriptor<Workout>(
            predicate: #Predicate {
                $0.deletedAt == nil
                    && $0.startedAt >= lowerBound
                    && $0.startedAt < upperBoundExclusive
            }
        )
        let workouts = try context.fetch(descriptor)

        var totalSessions = 0
        var totalMinutes = 0
        var totalsByType: [WorkoutType: WorkoutTypeSummary] = [:]

        for workout in workouts {
            totalSessions += 1
            totalMinutes += workout.durationMinutes
            let kind = workout.type
            var bucket = totalsByType[kind, default: .zero]
            bucket.sessions += 1
            bucket.minutes += workout.durationMinutes
            bucket.distanceKm += workout.distanceKm ?? 0
            bucket.calories += workout.calories ?? 0
            totalsByType[kind] = bucket
        }

        return WorkoutWeeklySummary(
            weekStart: weekStart,
            weekEnd: weekEnd,
            totalSessions: totalSessions,
            totalMinutes: totalMinutes,
            totalsByType: totalsByType
        )
    }

    private func requireActiveWorkout(id: UUID) throws -> Workout {
        var descriptor = FetchDescriptor<Workout>(
            predicate: #Predicate { $0.id == id && $0.deletedAt == nil }
        )
        descriptor.fetchLimit = 1
        guard let workout = try context.fetch(descriptor).first else {
            throw StoreError.notFound
        }
        return workout
    }
}
