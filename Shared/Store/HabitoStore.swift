import Foundation
import SwiftData

struct HabitoStoreResult {
    let container: ModelContainer
    let storeURL: URL
    let usedAppGroup: Bool
}

enum HabitoStore {
    static let storeFileProtection: FileProtectionType = .completeUntilFirstUserAuthentication

    static func makeContainer(
        appGroupID: String,
        inMemory: Bool = false,
        storeURL: URL? = nil,
        fileManager: FileManager = .default
    ) throws -> HabitoStoreResult {
        let schema = Schema(versionedSchema: HabitoSchemaV1.self)

        if inMemory {
            let configuration = ModelConfiguration("Habito", schema: schema, isStoredInMemoryOnly: true)
            do {
                let container = try ModelContainer(for: schema, configurations: [configuration])
                let placeholderURL = URL(fileURLWithPath: "/dev/null")
                return HabitoStoreResult(container: container, storeURL: placeholderURL, usedAppGroup: false)
            } catch {
                throw StoreError.containerCreationFailed
            }
        }

        let resolvedURL: URL
        let usedAppGroup: Bool

        if let explicitURL = storeURL {
            resolvedURL = explicitURL
            usedAppGroup = false
        } else if let location = AppGroup.storeLocation(for: appGroupID, fileManager: fileManager) {
            resolvedURL = location.url
            usedAppGroup = location.usedAppGroup
        } else {
            throw StoreError.containerCreationFailed
        }

        let parentDir = resolvedURL.deletingLastPathComponent()
        do {
            try fileManager.createDirectory(
                at: parentDir,
                withIntermediateDirectories: true,
                attributes: [.protectionKey: storeFileProtection]
            )
            try applyProtection(to: parentDir, fileManager: fileManager)
        } catch {
            throw StoreError.containerCreationFailed
        }

        let configuration = ModelConfiguration(
            "Habito",
            schema: schema,
            url: resolvedURL,
            cloudKitDatabase: .none
        )
        do {
            let container = try ModelContainer(for: schema, configurations: [configuration])
            try applyProtectionToStoreFiles(baseURL: resolvedURL, fileManager: fileManager)
            return HabitoStoreResult(container: container, storeURL: resolvedURL, usedAppGroup: usedAppGroup)
        } catch {
            throw StoreError.containerCreationFailed
        }
    }

    static func applyProtectionToStoreFiles(baseURL: URL, fileManager: FileManager = .default) throws {
        let basePath = baseURL.path(percentEncoded: false)
        let paths = [basePath, "\(basePath)-wal", "\(basePath)-shm", "\(basePath)-journal"]
        for path in paths where fileManager.fileExists(atPath: path) {
            try fileManager.setAttributes([.protectionKey: storeFileProtection], ofItemAtPath: path)
        }
    }

    static func wipeAllUserData(in context: ModelContext, cursorStore: SyncCursorStore) throws {
        do {
            try context.delete(model: MedicationDose.self)
            try context.delete(model: Medication.self)
            try context.delete(model: JournalEntry.self)
            try context.delete(model: JournalTag.self)
            try context.delete(model: BodyMetric.self)
            try context.delete(model: BodyGoal.self)
            try context.delete(model: Workout.self)
            try context.delete(model: CycleDay.self)
            try context.delete(model: FoodEntry.self)
            try context.delete(model: CustomFood.self)
            try context.delete(model: FoodGoal.self)
            try context.delete(model: RoutineStepCheckIn.self)
            try context.delete(model: HabitCheckIn.self)
            try context.delete(model: RoutineStep.self)
            try context.delete(model: Habit.self)
            try context.delete(model: HabitGroup.self)
        } catch {
            context.rollback()
            throw StoreError.saveFailed
        }
        try StoreHelpers.saveOrRollback(context)
        cursorStore.reset()
        Task { await OFFCacheStore.shared.removeAll() }
    }

    private static func applyProtection(to url: URL, fileManager: FileManager) throws {
        let path = url.path(percentEncoded: false)
        if fileManager.fileExists(atPath: path) {
            try fileManager.setAttributes([.protectionKey: storeFileProtection], ofItemAtPath: path)
        }
    }
}

#if DEBUG
enum HabitoPerfSeeder {
    static let seedFlag = "-habitoSeedPerf"
    static let resetFlag = "-habitoSeedReset"

    static func seedIfRequested(
        arguments: [String] = ProcessInfo.processInfo.arguments,
        in context: ModelContext,
        deviceID: String,
        habitCount: Int = 100,
        checkInCount: Int = 10_000,
        clock: any Clock = SystemClock(),
        calendar: Calendar = DayKey.isoCalendar()
    ) throws {
        let shouldReset = arguments.contains(resetFlag)
        let shouldSeed = arguments.contains(seedFlag)
        guard shouldReset || shouldSeed else { return }
        try seed(
            in: context,
            deviceID: deviceID,
            habitCount: shouldSeed ? habitCount : 0,
            checkInCount: checkInCount,
            resetExisting: shouldReset,
            clock: clock,
            calendar: calendar
        )
    }

    static func seed(
        in context: ModelContext,
        deviceID: String,
        habitCount: Int = 100,
        checkInCount: Int = 10_000,
        resetExisting: Bool = false,
        clock: any Clock = SystemClock(),
        calendar: Calendar = DayKey.isoCalendar()
    ) throws {
        if resetExisting {
            try context.delete(model: MedicationDose.self)
            try context.delete(model: Medication.self)
            try context.delete(model: JournalEntry.self)
            try context.delete(model: JournalTag.self)
            try context.delete(model: BodyMetric.self)
            try context.delete(model: BodyGoal.self)
            try context.delete(model: Workout.self)
            try context.delete(model: CycleDay.self)
            try context.delete(model: FoodEntry.self)
            try context.delete(model: CustomFood.self)
            try context.delete(model: FoodGoal.self)
            try context.delete(model: RoutineStepCheckIn.self)
            try context.delete(model: HabitCheckIn.self)
            try context.delete(model: RoutineStep.self)
            try context.delete(model: Habit.self)
            try context.delete(model: HabitGroup.self)
            try context.save()
        } else {
            let existingCount = (try? context.fetchCount(FetchDescriptor<Habit>())) ?? 0
            if existingCount >= habitCount {
                return
            }
        }

        guard habitCount > 0 else { return }

        let now = clock.now()
        let today = DayKey.dayKey(for: now, calendar: calendar)
        let colors = HabitColor.allCases
        let icons = HabitIcon.allCases
        var seededHabits: [Habit] = []
        seededHabits.reserveCapacity(habitCount)

        for index in 0..<habitCount {
            let kind: HabitKind = switch index % 4 {
            case 0: .binary
            case 1: .quantity
            case 2: .quit
            default: .routine
            }
            let schedule: HabitSchedule = switch index % 3 {
            case 0: .daily
            case 1: .weekdays([1, 3, 5])
            default: .timesPerWeek(4)
            }
            let habit = Habit(
                name: "Perf Habit \(index + 1)",
                iconName: icons[index % icons.count].rawValue,
                colorName: colors[index % colors.count].rawValue,
                kindRaw: kind.rawValue,
                scheduleRaw: schedule.kind.rawValue,
                weekdays: schedule.sortedWeekdays,
                timesPerWeek: schedule.timesPerWeekValue,
                quantityTarget: kind == .quantity ? 10 : nil,
                quantityUnit: kind == .quantity ? "min" : nil,
                quantityIncrement: kind == .quantity ? 2 : nil,
                groupID: nil,
                sortOrder: index,
                createdAt: now,
                updatedAt: now,
                deletedAt: nil,
                isDirty: true,
                modifiedByDeviceID: deviceID
            )
            context.insert(habit)
            seededHabits.append(habit)

            if kind == .routine {
                for stepIndex in 0..<3 {
                    let step = RoutineStep(
                        habitID: habit.id,
                        title: "Step \(stepIndex + 1)",
                        sortOrder: stepIndex,
                        createdAt: now,
                        updatedAt: now,
                        deletedAt: nil,
                        isDirty: true,
                        modifiedByDeviceID: deviceID
                    )
                    context.insert(step)
                }
            }
        }

        let checkInHabits = seededHabits.filter { $0.kind != .routine }
        guard !checkInHabits.isEmpty else {
            try context.save()
            return
        }
        let daysNeeded = max(1, (checkInCount + checkInHabits.count - 1) / checkInHabits.count)
        let days = (0..<daysNeeded).map { today.addingDays(-$0, calendar: calendar) }

        var inserted = 0
        for day in days where inserted < checkInCount {
            for habit in checkInHabits where inserted < checkInCount {
                let state: String = habit.kind == .quit ? CheckInState.clean.rawValue : CheckInState.done.rawValue
                let value: Double? = habit.kind == .quantity ? 10 : nil
                let checkIn = HabitCheckIn(
                    id: DeterministicID.habitCheckInID(habitID: habit.id, dayKey: day),
                    habitID: habit.id,
                    dayKey: day.rawValue,
                    stateRaw: state,
                    value: value,
                    note: nil,
                    createdAt: now,
                    updatedAt: now,
                    deletedAt: nil,
                    isDirty: true,
                    modifiedByDeviceID: deviceID
                )
                context.insert(checkIn)
                inserted += 1
            }
        }

        try context.save()
    }
}
#endif
