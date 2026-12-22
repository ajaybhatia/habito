import Foundation
import SwiftData

enum HabitoSchemaV1: VersionedSchema {
    static let versionIdentifier = Schema.Version(1, 0, 0)

    static var models: [any PersistentModel.Type] {
        [
            HabitGroup.self,
            Habit.self,
            RoutineStep.self,
            HabitCheckIn.self,
            RoutineStepCheckIn.self,
        ] + DietSchema.models + BodySchema.models + Inc6Schema.models
    }

    @Model
    final class HabitGroup: SyncRecord {
        var id: UUID
        var name: String
        var sortOrder: Int
        var createdAt: Date
        var updatedAt: Date
        var deletedAt: Date?
        var isDirty: Bool
        var modifiedByDeviceID: String

        init(
            id: UUID = UUID(),
            name: String,
            sortOrder: Int,
            createdAt: Date,
            updatedAt: Date,
            deletedAt: Date? = nil,
            isDirty: Bool = true,
            modifiedByDeviceID: String
        ) {
            self.id = id
            self.name = name
            self.sortOrder = sortOrder
            self.createdAt = createdAt
            self.updatedAt = updatedAt
            self.deletedAt = deletedAt
            self.isDirty = isDirty
            self.modifiedByDeviceID = modifiedByDeviceID
        }

        var snapshot: HabitGroupSnapshot {
            HabitGroupSnapshot(
                id: id,
                name: name,
                sortOrder: sortOrder,
                createdAt: createdAt,
                updatedAt: updatedAt,
                deletedAt: deletedAt,
                isDirty: isDirty,
                modifiedByDeviceID: modifiedByDeviceID
            )
        }
    }

    @Model
    final class Habit: SyncRecord {
        var id: UUID
        var name: String
        var iconName: String
        var colorName: String
        var kindRaw: String
        var scheduleRaw: String
        var weekdays: [Int]
        var timesPerWeek: Int
        var quantityTarget: Double?
        var quantityUnit: String?
        var quantityIncrement: Double?
        var groupID: UUID?
        var sortOrder: Int
        var createdAt: Date
        var updatedAt: Date
        var deletedAt: Date?
        var isDirty: Bool
        var modifiedByDeviceID: String

        init(
            id: UUID = UUID(),
            name: String,
            iconName: String,
            colorName: String,
            kindRaw: String,
            scheduleRaw: String,
            weekdays: [Int] = [],
            timesPerWeek: Int = 0,
            quantityTarget: Double? = nil,
            quantityUnit: String? = nil,
            quantityIncrement: Double? = nil,
            groupID: UUID? = nil,
            sortOrder: Int,
            createdAt: Date,
            updatedAt: Date,
            deletedAt: Date? = nil,
            isDirty: Bool = true,
            modifiedByDeviceID: String
        ) {
            self.id = id
            self.name = name
            self.iconName = iconName
            self.colorName = colorName
            self.kindRaw = kindRaw
            self.scheduleRaw = scheduleRaw
            self.weekdays = weekdays
            self.timesPerWeek = timesPerWeek
            self.quantityTarget = quantityTarget
            self.quantityUnit = quantityUnit
            self.quantityIncrement = quantityIncrement
            self.groupID = groupID
            self.sortOrder = sortOrder
            self.createdAt = createdAt
            self.updatedAt = updatedAt
            self.deletedAt = deletedAt
            self.isDirty = isDirty
            self.modifiedByDeviceID = modifiedByDeviceID
        }

        var kind: HabitKind {
            HabitKind(rawValue: kindRaw) ?? .binary
        }

        var schedule: HabitSchedule {
            HabitSchedule.from(rawKind: scheduleRaw, weekdays: weekdays, timesPerWeek: timesPerWeek)
        }

        var snapshot: HabitSnapshot {
            HabitSnapshot(
                id: id,
                name: name,
                iconName: iconName,
                colorName: colorName,
                kind: kind,
                schedule: schedule,
                quantityTarget: quantityTarget,
                quantityUnit: quantityUnit,
                quantityIncrement: quantityIncrement,
                groupID: groupID,
                sortOrder: sortOrder,
                createdAt: createdAt,
                updatedAt: updatedAt,
                deletedAt: deletedAt,
                isDirty: isDirty,
                modifiedByDeviceID: modifiedByDeviceID
            )
        }
    }

    @Model
    final class RoutineStep: SyncRecord {
        var id: UUID
        var habitID: UUID
        var title: String
        var sortOrder: Int
        var createdAt: Date
        var updatedAt: Date
        var deletedAt: Date?
        var isDirty: Bool
        var modifiedByDeviceID: String

        init(
            id: UUID = UUID(),
            habitID: UUID,
            title: String,
            sortOrder: Int,
            createdAt: Date,
            updatedAt: Date,
            deletedAt: Date? = nil,
            isDirty: Bool = true,
            modifiedByDeviceID: String
        ) {
            self.id = id
            self.habitID = habitID
            self.title = title
            self.sortOrder = sortOrder
            self.createdAt = createdAt
            self.updatedAt = updatedAt
            self.deletedAt = deletedAt
            self.isDirty = isDirty
            self.modifiedByDeviceID = modifiedByDeviceID
        }

        var snapshot: StepSnapshot {
            StepSnapshot(
                id: id,
                habitID: habitID,
                title: title,
                sortOrder: sortOrder,
                createdAt: createdAt,
                updatedAt: updatedAt,
                deletedAt: deletedAt,
                isDirty: isDirty,
                modifiedByDeviceID: modifiedByDeviceID
            )
        }
    }

    @Model
    final class HabitCheckIn: SyncRecord {
        #Index<HabitCheckIn>([\.id], [\.habitID, \.dayKey], [\.dayKey])

        var id: UUID
        var habitID: UUID
        var dayKey: String
        var stateRaw: String
        var value: Double?
        var note: String?
        var createdAt: Date
        var updatedAt: Date
        var deletedAt: Date?
        var isDirty: Bool
        var modifiedByDeviceID: String

        init(
            id: UUID,
            habitID: UUID,
            dayKey: String,
            stateRaw: String,
            value: Double? = nil,
            note: String? = nil,
            createdAt: Date,
            updatedAt: Date,
            deletedAt: Date? = nil,
            isDirty: Bool = true,
            modifiedByDeviceID: String
        ) {
            self.id = id
            self.habitID = habitID
            self.dayKey = dayKey
            self.stateRaw = stateRaw
            self.value = value
            self.note = note
            self.createdAt = createdAt
            self.updatedAt = updatedAt
            self.deletedAt = deletedAt
            self.isDirty = isDirty
            self.modifiedByDeviceID = modifiedByDeviceID
        }

        var snapshot: CheckInSnapshot? {
            guard let parsedDay = DayKey(rawValue: dayKey),
                  let state = CheckInState(rawValue: stateRaw)
            else {
                return nil
            }
            return CheckInSnapshot(
                id: id,
                habitID: habitID,
                dayKey: parsedDay,
                state: state,
                value: value,
                note: note,
                createdAt: createdAt,
                updatedAt: updatedAt,
                deletedAt: deletedAt,
                isDirty: isDirty,
                modifiedByDeviceID: modifiedByDeviceID
            )
        }
    }

    @Model
    final class RoutineStepCheckIn: SyncRecord {
        #Index<RoutineStepCheckIn>([\.id], [\.stepID], [\.habitID, \.dayKey], [\.dayKey])

        var id: UUID
        var habitID: UUID
        var stepID: UUID
        var dayKey: String
        var done: Bool
        var updatedAt: Date
        var deletedAt: Date?
        var isDirty: Bool
        var modifiedByDeviceID: String

        init(
            id: UUID,
            habitID: UUID,
            stepID: UUID,
            dayKey: String,
            done: Bool,
            updatedAt: Date,
            deletedAt: Date? = nil,
            isDirty: Bool = true,
            modifiedByDeviceID: String
        ) {
            self.id = id
            self.habitID = habitID
            self.stepID = stepID
            self.dayKey = dayKey
            self.done = done
            self.updatedAt = updatedAt
            self.deletedAt = deletedAt
            self.isDirty = isDirty
            self.modifiedByDeviceID = modifiedByDeviceID
        }

        var snapshot: StepCheckInSnapshot? {
            guard let parsedDay = DayKey(rawValue: dayKey) else {
                return nil
            }
            return StepCheckInSnapshot(
                id: id,
                habitID: habitID,
                stepID: stepID,
                dayKey: parsedDay,
                done: done,
                updatedAt: updatedAt,
                deletedAt: deletedAt,
                isDirty: isDirty,
                modifiedByDeviceID: modifiedByDeviceID
            )
        }
    }
}

typealias HabitGroup = HabitoSchemaV1.HabitGroup
typealias Habit = HabitoSchemaV1.Habit
typealias RoutineStep = HabitoSchemaV1.RoutineStep
typealias HabitCheckIn = HabitoSchemaV1.HabitCheckIn
typealias RoutineStepCheckIn = HabitoSchemaV1.RoutineStepCheckIn
