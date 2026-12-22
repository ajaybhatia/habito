import Foundation
import SwiftData

nonisolated enum HabitIntentError: Error, Sendable, Equatable, LocalizedError {
    case unknownHabit
    case futureDateNotAllowed
    case invalidHabitConfiguration
    case storeUnavailable
    case updateFailed

    var errorDescription: String? {
        switch self {
        case .unknownHabit:
            "This habit could not be found."
        case .futureDateNotAllowed:
            "Cannot change check-ins for a future date."
        case .invalidHabitConfiguration:
            "This habit is not configured properly for check-in."
        case .storeUnavailable:
            "Unable to open Habito data."
        case .updateFailed:
            "Unable to update this habit."
        }
    }
}

nonisolated struct TodaySummaryResult: Sendable, Equatable {
    let dayKey: DayKey
    let totalDue: Int
    let completedCount: Int
    let remainingCount: Int
    let isContentPrivacyEnabled: Bool
    let itemNames: [String]
    let summaryText: String
}

enum HabitIntentService {
    @discardableResult
    static func checkInHabit(
        habitID: UUID,
        on dayKey: DayKey,
        context: ModelContext,
        clock: any Clock = SystemClock(),
        deviceID: String = DeviceIdentifier.loadOrCreate(),
        calendarProvider: @escaping () -> Calendar = { DayKey.isoCalendar() },
        reloadWidgets: () -> Void = { WidgetReloadHelper.reloadAllTimelines() }
    ) throws -> Habit {
        let habit = try requireActiveHabit(id: habitID, in: context)
        let service = CheckInService(
            context: context,
            clock: clock,
            deviceID: deviceID,
            calendarProvider: calendarProvider
        )

        do {
            switch habit.kind {
            case .binary:
                if let existing = try fetchCheckIn(habitID: habitID, dayKey: dayKey, in: context),
                   existing.deletedAt == nil,
                   existing.stateRaw == CheckInState.done.rawValue {
                    break
                }
                _ = try service.toggleBinary(habitID: habitID, on: dayKey)

            case .quantity:
                guard let target = habit.quantityTarget, target > 0 else {
                    throw HabitIntentError.invalidHabitConfiguration
                }
                let existing = try fetchCheckIn(habitID: habitID, dayKey: dayKey, in: context)
                let current = (existing?.deletedAt == nil ? existing?.value : 0) ?? 0
                if current < target {
                    _ = try service.setQuantity(habitID: habitID, on: dayKey, exact: target)
                }

            case .quit:
                _ = try service.logQuit(habitID: habitID, on: dayKey, state: .clean)

            case .routine:
                try service.markRoutineDone(habitID: habitID, on: dayKey)
            }
        } catch let error as HabitIntentError {
            throw error
        } catch StoreError.notFound {
            throw HabitIntentError.unknownHabit
        } catch ValidationError.futureDate {
            throw HabitIntentError.futureDateNotAllowed
        } catch ValidationError.routineRequiresStep, ValidationError.invalidQuantityValue, ValidationError.invalidHabitKind {
            throw HabitIntentError.invalidHabitConfiguration
        } catch {
            throw HabitIntentError.updateFailed
        }

        reloadWidgets()
        return habit
    }

    @discardableResult
    static func undoCheckIn(
        habitID: UUID,
        on dayKey: DayKey,
        context: ModelContext,
        clock: any Clock = SystemClock(),
        deviceID: String = DeviceIdentifier.loadOrCreate(),
        calendarProvider: @escaping () -> Calendar = { DayKey.isoCalendar() },
        reloadWidgets: () -> Void = { WidgetReloadHelper.reloadAllTimelines() }
    ) throws -> Habit {
        let habit = try requireActiveHabit(id: habitID, in: context)
        let service = CheckInService(
            context: context,
            clock: clock,
            deviceID: deviceID,
            calendarProvider: calendarProvider
        )

        do {
            switch habit.kind {
            case .binary:
                if let existing = try fetchCheckIn(habitID: habitID, dayKey: dayKey, in: context),
                   existing.deletedAt == nil {
                    _ = try service.toggleBinary(habitID: habitID, on: dayKey)
                }

            case .quantity:
                _ = try service.setQuantity(habitID: habitID, on: dayKey, exact: 0)

            case .quit:
                let now = clock.now()
                let today = DayKey.dayKey(for: now, calendar: calendarProvider())
                try HabitValidator.validateNotFuture(dayKey, today: today)
                if let existing = try fetchCheckIn(habitID: habitID, dayKey: dayKey, in: context),
                   existing.deletedAt == nil {
                    StoreHelpers.softDelete(existing, at: now, deviceID: deviceID)
                    try StoreHelpers.saveOrRollback(context)
                }

            case .routine:
                try service.markRoutineNotDone(habitID: habitID, on: dayKey)
            }
        } catch let error as HabitIntentError {
            throw error
        } catch StoreError.notFound {
            throw HabitIntentError.unknownHabit
        } catch ValidationError.futureDate {
            throw HabitIntentError.futureDateNotAllowed
        } catch {
            throw HabitIntentError.updateFailed
        }

        reloadWidgets()
        return habit
    }

    static func todaySummary(
        on dayKey: DayKey,
        isContentPrivacyEnabled: Bool,
        context: ModelContext,
        calendar: Calendar = DayKey.isoCalendar()
    ) throws -> TodaySummaryResult {
        let habitDescriptor = FetchDescriptor<Habit>(
            predicate: #Predicate { $0.deletedAt == nil },
            sortBy: [SortDescriptor(\.sortOrder), SortDescriptor(\.createdAt)]
        )
        let stepDescriptor = FetchDescriptor<RoutineStep>(
            predicate: #Predicate { $0.deletedAt == nil },
            sortBy: [SortDescriptor(\.sortOrder), SortDescriptor(\.createdAt)]
        )
        let weekKeys = dayKey.weekDays(calendar: calendar).map(\.rawValue)
        let minKey = weekKeys.min() ?? dayKey.rawValue
        let maxKey = weekKeys.max() ?? dayKey.rawValue

        let checkInDescriptor = FetchDescriptor<HabitCheckIn>(
            predicate: #Predicate { $0.deletedAt == nil && $0.dayKey >= minKey && $0.dayKey <= maxKey }
        )
        let stepCheckInDescriptor = FetchDescriptor<RoutineStepCheckIn>(
            predicate: #Predicate { $0.deletedAt == nil && $0.dayKey >= minKey && $0.dayKey <= maxKey }
        )

        let habits = try context.fetch(habitDescriptor).map(\.snapshot)
        let steps = try context.fetch(stepDescriptor).map(\.snapshot)
        let checkIns = try context.fetch(checkInDescriptor).compactMap(\.snapshot)
        let stepCheckIns = try context.fetch(stepCheckInDescriptor).compactMap(\.snapshot)

        let dueHabits = ScheduleEngine.dueHabits(from: habits, on: dayKey, calendar: calendar)
        var completedCount = 0

        for habit in dueHabits {
            let isCompletedToday = ScheduleEngine.isHabitCompleted(
                habit: habit,
                steps: steps,
                checkIns: checkIns,
                stepCheckIns: stepCheckIns,
                on: dayKey
            )
            let isWeeklyMet = ScheduleEngine.isWeeklyTargetMet(
                habit: habit,
                steps: steps,
                checkIns: checkIns,
                stepCheckIns: stepCheckIns,
                weekContaining: dayKey,
                calendar: calendar
            )
            if isCompletedToday || isWeeklyMet {
                completedCount += 1
            }
        }

        let totalDue = dueHabits.count
        let remainingCount = max(0, totalDue - completedCount)
        let itemNames = isContentPrivacyEnabled ? [] : dueHabits.map(\.name)
        let summaryText = formatSummaryText(
            totalDue: totalDue,
            completedCount: completedCount,
            remainingCount: remainingCount,
            itemNames: itemNames,
            isContentPrivacyEnabled: isContentPrivacyEnabled
        )

        return TodaySummaryResult(
            dayKey: dayKey,
            totalDue: totalDue,
            completedCount: completedCount,
            remainingCount: remainingCount,
            isContentPrivacyEnabled: isContentPrivacyEnabled,
            itemNames: itemNames,
            summaryText: summaryText
        )
    }

    static func activeHabits(in context: ModelContext) throws -> [Habit] {
        let descriptor = FetchDescriptor<Habit>(
            predicate: #Predicate { $0.deletedAt == nil },
            sortBy: [SortDescriptor(\.sortOrder), SortDescriptor(\.createdAt)]
        )
        return try context.fetch(descriptor)
    }

    private static func requireActiveHabit(id: UUID, in context: ModelContext) throws -> Habit {
        do {
            return try StoreHelpers.requireActiveHabit(id: id, in: context)
        } catch StoreError.notFound {
            throw HabitIntentError.unknownHabit
        } catch {
            throw HabitIntentError.updateFailed
        }
    }

    private static func fetchCheckIn(habitID: UUID, dayKey: DayKey, in context: ModelContext) throws -> HabitCheckIn? {
        let id = DeterministicID.habitCheckInID(habitID: habitID, dayKey: dayKey)
        var descriptor = FetchDescriptor<HabitCheckIn>(
            predicate: #Predicate { $0.id == id }
        )
        descriptor.fetchLimit = 1
        return try context.fetch(descriptor).first
    }

    private static func formatSummaryText(
        totalDue: Int,
        completedCount: Int,
        remainingCount: Int,
        itemNames: [String],
        isContentPrivacyEnabled: Bool
    ) -> String {
        guard totalDue > 0 else {
            return "Nothing due today."
        }
        let progress = ContentPrivacyRedactor.summaryText(
            completed: completedCount,
            total: totalDue,
            isRedacted: isContentPrivacyEnabled
        )
        let remaining = ContentPrivacyRedactor.remainingCountText(
            remaining: remainingCount,
            isRedacted: isContentPrivacyEnabled
        )
        if isContentPrivacyEnabled || itemNames.isEmpty {
            return "\(progress). \(remaining)."
        }
        return "\(progress). \(remaining). Items: \(itemNames.joined(separator: ", "))."
    }
}

nonisolated enum WaterIntentError: Error, Sendable, Equatable, LocalizedError {
    case invalidAmount
    case waterLimitExceeded
    case futureDateNotAllowed
    case storeUnavailable
    case updateFailed

    var errorDescription: String? {
        switch self {
        case .invalidAmount:
            "Water amount must be greater than 0 ml and at most 25,000 ml."
        case .waterLimitExceeded:
            "Daily water intake cannot exceed 25,000 ml."
        case .futureDateNotAllowed:
            "Cannot log water for a future date."
        case .storeUnavailable:
            "Unable to open Habito data."
        case .updateFailed:
            "Unable to log water intake."
        }
    }
}

nonisolated struct WaterLogResult: Sendable, Equatable {
    let dayKey: DayKey
    let addedMl: Int
    let totalMl: Double
    let isContentPrivacyEnabled: Bool
    let dialogText: String
}

enum WaterIntentService {
    nonisolated static let defaultAmountMl = 250

    @discardableResult
    static func logWater(
        amountMl: Int = defaultAmountMl,
        on dayKey: DayKey,
        isContentPrivacyEnabled: Bool = false,
        context: ModelContext,
        clock: any Clock = SystemClock(),
        deviceID: String = DeviceIdentifier.loadOrCreate(),
        calendarProvider: @escaping () -> Calendar = { DayKey.isoCalendar() },
        reloadWidgets: () -> Void = { WidgetReloadHelper.reloadAllTimelines() }
    ) throws -> WaterLogResult {
        guard amountMl > 0, Double(amountMl) <= BodyValidator.waterRangeMl.upperBound else {
            throw WaterIntentError.invalidAmount
        }

        let service = BodyService(
            context: context,
            clock: clock,
            deviceID: deviceID,
            calendarProvider: calendarProvider
        )

        let existingTotal = (try? service.metric(kind: .water, on: dayKey)?.value) ?? 0
        let updated: BodyMetric
        do {
            updated = try service.addWater(ml: Double(amountMl), on: dayKey)
        } catch BodyValidationError.invalidWater {
            if existingTotal + Double(amountMl) > BodyValidator.waterRangeMl.upperBound {
                throw WaterIntentError.waterLimitExceeded
            }
            throw WaterIntentError.invalidAmount
        } catch BodyValidationError.futureDate {
            throw WaterIntentError.futureDateNotAllowed
        } catch {
            throw WaterIntentError.updateFailed
        }

        reloadWidgets()

        let totalMl = updated.value
        let dialogText = formatDialog(
            addedMl: amountMl,
            totalMl: totalMl,
            isContentPrivacyEnabled: isContentPrivacyEnabled
        )

        return WaterLogResult(
            dayKey: dayKey,
            addedMl: amountMl,
            totalMl: totalMl,
            isContentPrivacyEnabled: isContentPrivacyEnabled,
            dialogText: dialogText
        )
    }

    static func formatDialog(
        addedMl: Int,
        totalMl: Double,
        isContentPrivacyEnabled: Bool
    ) -> String {
        if isContentPrivacyEnabled {
            let label = ContentPrivacyRedactor.habitTitle("Water", isRedacted: true)
            return "Logged \(label)."
        }
        let formattedAdded = BodyUnitConverter.formatWater(ml: Double(addedMl), unit: .ml)
        let formattedTotal = BodyUnitConverter.formatWater(ml: totalMl, unit: .ml)
        return "Logged \(formattedAdded) of water. Today's total: \(formattedTotal)."
    }
}

nonisolated enum JournalIntentError: Error, Sendable, Equatable, LocalizedError {
    case emptyText
    case bodyTooLong
    case invalidCharacters
    case futureDateNotAllowed
    case storeUnavailable
    case updateFailed

    var errorDescription: String? {
        switch self {
        case .emptyText:
            "Journal text cannot be empty."
        case .bodyTooLong:
            "Journal entry must be 20,000 characters or fewer."
        case .invalidCharacters:
            "Journal text contains unsupported control characters."
        case .futureDateNotAllowed:
            "Cannot write a journal entry for a future date."
        case .storeUnavailable:
            "Unable to open Habito data."
        case .updateFailed:
            "Unable to save journal entry."
        }
    }
}

nonisolated struct JournalAppendResult: Sendable, Equatable {
    let dayKey: DayKey
    let totalLength: Int
    let isContentPrivacyEnabled: Bool
    let dialogText: String
}

enum JournalIntentService {
    @discardableResult
    static func appendJournal(
        text: String,
        on dayKey: DayKey,
        isContentPrivacyEnabled: Bool = false,
        context: ModelContext,
        clock: any Clock = SystemClock(),
        deviceID: String = DeviceIdentifier.loadOrCreate(),
        calendarProvider: @escaping () -> Calendar = { DayKey.isoCalendar() },
        reloadWidgets: () -> Void = { WidgetReloadHelper.reloadAllTimelines() }
    ) throws -> JournalAppendResult {
        let service = JournalService(
            context: context,
            clock: clock,
            deviceID: deviceID,
            calendarProvider: calendarProvider
        )

        let updated: JournalEntry
        do {
            updated = try service.appendText(text, on: dayKey)
        } catch JournalValidationError.emptyAppendText {
            throw JournalIntentError.emptyText
        } catch JournalValidationError.bodyTooLong {
            throw JournalIntentError.bodyTooLong
        } catch JournalValidationError.invalidCharacters {
            throw JournalIntentError.invalidCharacters
        } catch JournalValidationError.futureDate {
            throw JournalIntentError.futureDateNotAllowed
        } catch {
            throw JournalIntentError.updateFailed
        }

        reloadWidgets()

        let dialogText = formatDialog(isContentPrivacyEnabled: isContentPrivacyEnabled)
        return JournalAppendResult(
            dayKey: dayKey,
            totalLength: updated.bodyMarkdown.count,
            isContentPrivacyEnabled: isContentPrivacyEnabled,
            dialogText: dialogText
        )
    }

    static func formatDialog(isContentPrivacyEnabled: Bool) -> String {
        if isContentPrivacyEnabled {
            let label = ContentPrivacyRedactor.habitTitle("journal", isRedacted: true)
            return "Updated \(label)."
        }
        return "Appended to today's journal."
    }
}
