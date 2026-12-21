import Foundation
import SwiftData

/// Synced collection identifiers matching `public.records.collection` (ADR 0004).
nonisolated enum SyncCollection: String, CaseIterable, Codable, Sendable {
    case habitGroups = "habit_groups"
    case habits = "habits"
    case routineSteps = "routine_steps"
    case habitCheckIns = "habit_check_ins"
    case routineStepCheckIns = "routine_step_check_ins"
}

/// Shared ISO-8601 date codec with fractional-seconds support.
nonisolated enum SyncDateCodec {
    static func string(from date: Date) -> String {
        let formatter = ISO8601DateFormatter()
        formatter.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        return formatter.string(from: date)
    }

    static func date(from string: String) -> Date? {
        let withFractional = ISO8601DateFormatter()
        withFractional.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        if let parsed = withFractional.date(from: string) {
            return parsed
        }
        let standard = ISO8601DateFormatter()
        standard.formatOptions = [.withInternetDateTime]
        return standard.date(from: string)
    }

    static func makeEncoder() -> JSONEncoder {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        encoder.dateEncodingStrategy = .custom { date, encoder in
            var container = encoder.singleValueContainer()
            try container.encode(Self.string(from: date))
        }
        return encoder
    }

    static func makeDecoder() -> JSONDecoder {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .custom { decoder in
            let container = try decoder.singleValueContainer()
            let raw = try container.decode(String.self)
            guard let parsed = Self.date(from: raw) else {
                throw DecodingError.dataCorruptedError(
                    in: container,
                    debugDescription: "Invalid ISO-8601 date string."
                )
            }
            return parsed
        }
        return decoder
    }
}

// MARK: - Collection Payloads (excluding sync metadata: id, updatedAt, deletedAt, isDirty, modifiedByDeviceID)

nonisolated struct HabitGroupPayload: Codable, Equatable, Sendable {
    let name: String
    let sortOrder: Int
    let createdAt: Date

    init(name: String, sortOrder: Int, createdAt: Date) {
        self.name = name
        self.sortOrder = sortOrder
        self.createdAt = createdAt
    }
}

nonisolated struct HabitPayload: Codable, Equatable, Sendable {
    let name: String
    let iconName: String
    let colorName: String
    let kindRaw: String
    let scheduleRaw: String
    let weekdays: [Int]
    let timesPerWeek: Int
    let quantityTarget: Double?
    let quantityUnit: String?
    let quantityIncrement: Double?
    let groupID: UUID?
    let sortOrder: Int
    let createdAt: Date

    init(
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
        createdAt: Date
    ) {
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
    }
}

nonisolated struct RoutineStepPayload: Codable, Equatable, Sendable {
    let habitID: UUID
    let title: String
    let sortOrder: Int
    let createdAt: Date

    init(habitID: UUID, title: String, sortOrder: Int, createdAt: Date) {
        self.habitID = habitID
        self.title = title
        self.sortOrder = sortOrder
        self.createdAt = createdAt
    }
}

nonisolated struct HabitCheckInPayload: Codable, Equatable, Sendable {
    let habitID: UUID
    let dayKey: String
    let stateRaw: String
    let value: Double?
    let note: String?
    let createdAt: Date

    init(
        habitID: UUID,
        dayKey: String,
        stateRaw: String,
        value: Double? = nil,
        note: String? = nil,
        createdAt: Date
    ) {
        self.habitID = habitID
        self.dayKey = dayKey
        self.stateRaw = stateRaw
        self.value = value
        self.note = note
        self.createdAt = createdAt
    }
}

/// Note: `HabitoSchemaV1.RoutineStepCheckIn` has no `createdAt` field.
nonisolated struct RoutineStepCheckInPayload: Codable, Equatable, Sendable {
    let habitID: UUID
    let stepID: UUID
    let dayKey: String
    let done: Bool

    init(habitID: UUID, stepID: UUID, dayKey: String, done: Bool) {
        self.habitID = habitID
        self.stepID = stepID
        self.dayKey = dayKey
        self.done = done
    }
}

// MARK: - Unified Payload & Envelope

nonisolated enum SyncRecordPayload: Equatable, Sendable {
    case habitGroup(HabitGroupPayload)
    case habit(HabitPayload)
    case routineStep(RoutineStepPayload)
    case habitCheckIn(HabitCheckInPayload)
    case routineStepCheckIn(RoutineStepCheckInPayload)

    var collection: SyncCollection {
        switch self {
        case .habitGroup: .habitGroups
        case .habit: .habits
        case .routineStep: .routineSteps
        case .habitCheckIn: .habitCheckIns
        case .routineStepCheckIn: .routineStepCheckIns
        }
    }

    func encode(to encoder: Encoder) throws {
        switch self {
        case .habitGroup(let payload): try payload.encode(to: encoder)
        case .habit(let payload): try payload.encode(to: encoder)
        case .routineStep(let payload): try payload.encode(to: encoder)
        case .habitCheckIn(let payload): try payload.encode(to: encoder)
        case .routineStepCheckIn(let payload): try payload.encode(to: encoder)
        }
    }

    static func decode(collection: SyncCollection, from decoder: Decoder) throws -> SyncRecordPayload {
        switch collection {
        case .habitGroups:
            .habitGroup(try HabitGroupPayload(from: decoder))
        case .habits:
            .habit(try HabitPayload(from: decoder))
        case .routineSteps:
            .routineStep(try RoutineStepPayload(from: decoder))
        case .habitCheckIns:
            .habitCheckIn(try HabitCheckInPayload(from: decoder))
        case .routineStepCheckIns:
            .routineStepCheckIn(try RoutineStepCheckInPayload(from: decoder))
        }
    }
}

/// Wire envelope mirroring `public.records` (ADR 0004).
nonisolated struct SyncRecordEnvelope: Codable, Equatable, Sendable {
    let collection: SyncCollection
    let id: UUID
    let data: SyncRecordPayload
    let updatedAt: Date
    let deviceID: String
    let deletedAt: Date?
    let serverSeq: Int64?

    private enum CodingKeys: String, CodingKey {
        case collection
        case id
        case data
        case updatedAt
        case deviceID
        case deletedAt
        case serverSeq
    }

    init(
        collection: SyncCollection,
        id: UUID,
        data: SyncRecordPayload,
        updatedAt: Date,
        deviceID: String,
        deletedAt: Date? = nil,
        serverSeq: Int64? = nil
    ) {
        self.collection = collection
        self.id = id
        self.data = data
        self.updatedAt = updatedAt
        self.deviceID = deviceID
        self.deletedAt = deletedAt
        self.serverSeq = serverSeq
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        let collection = try container.decode(SyncCollection.self, forKey: .collection)
        let id = try container.decode(UUID.self, forKey: .id)
        let dataDecoder = try container.superDecoder(forKey: .data)
        let data = try SyncRecordPayload.decode(collection: collection, from: dataDecoder)
        let updatedAt = try container.decode(Date.self, forKey: .updatedAt)
        let deviceID = try container.decode(String.self, forKey: .deviceID)
        let deletedAt = try container.decodeIfPresent(Date.self, forKey: .deletedAt)
        let serverSeq = try container.decodeIfPresent(Int64.self, forKey: .serverSeq)

        self.collection = collection
        self.id = id
        self.data = data
        self.updatedAt = updatedAt
        self.deviceID = deviceID
        self.deletedAt = deletedAt
        self.serverSeq = serverSeq
    }

    func encode(to encoder: Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(collection, forKey: .collection)
        try container.encode(id, forKey: .id)
        try data.encode(to: container.superEncoder(forKey: .data))
        try container.encode(updatedAt, forKey: .updatedAt)
        try container.encode(deviceID, forKey: .deviceID)
        try container.encodeIfPresent(deletedAt, forKey: .deletedAt)
        try container.encodeIfPresent(serverSeq, forKey: .serverSeq)
    }
}

// MARK: - HabitoSchemaV1 Converters

nonisolated extension HabitGroupPayload {
    init(model: HabitGroup) {
        self.init(
            name: model.name,
            sortOrder: model.sortOrder,
            createdAt: model.createdAt
        )
    }

    func toModel(
        id: UUID,
        updatedAt: Date,
        deletedAt: Date? = nil,
        isDirty: Bool,
        modifiedByDeviceID: String
    ) -> HabitGroup {
        HabitGroup(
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

    func apply(
        to model: HabitGroup,
        updatedAt: Date,
        deletedAt: Date?,
        isDirty: Bool,
        modifiedByDeviceID: String
    ) {
        model.name = name
        model.sortOrder = sortOrder
        model.createdAt = createdAt
        model.updatedAt = updatedAt
        model.deletedAt = deletedAt
        model.isDirty = isDirty
        model.modifiedByDeviceID = modifiedByDeviceID
    }
}

nonisolated extension HabitPayload {
    init(model: Habit) {
        self.init(
            name: model.name,
            iconName: model.iconName,
            colorName: model.colorName,
            kindRaw: model.kindRaw,
            scheduleRaw: model.scheduleRaw,
            weekdays: model.weekdays,
            timesPerWeek: model.timesPerWeek,
            quantityTarget: model.quantityTarget,
            quantityUnit: model.quantityUnit,
            quantityIncrement: model.quantityIncrement,
            groupID: model.groupID,
            sortOrder: model.sortOrder,
            createdAt: model.createdAt
        )
    }

    func toModel(
        id: UUID,
        updatedAt: Date,
        deletedAt: Date? = nil,
        isDirty: Bool,
        modifiedByDeviceID: String
    ) -> Habit {
        Habit(
            id: id,
            name: name,
            iconName: iconName,
            colorName: colorName,
            kindRaw: kindRaw,
            scheduleRaw: scheduleRaw,
            weekdays: weekdays,
            timesPerWeek: timesPerWeek,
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

    func apply(
        to model: Habit,
        updatedAt: Date,
        deletedAt: Date?,
        isDirty: Bool,
        modifiedByDeviceID: String
    ) {
        model.name = name
        model.iconName = iconName
        model.colorName = colorName
        model.kindRaw = kindRaw
        model.scheduleRaw = scheduleRaw
        model.weekdays = weekdays
        model.timesPerWeek = timesPerWeek
        model.quantityTarget = quantityTarget
        model.quantityUnit = quantityUnit
        model.quantityIncrement = quantityIncrement
        model.groupID = groupID
        model.sortOrder = sortOrder
        model.createdAt = createdAt
        model.updatedAt = updatedAt
        model.deletedAt = deletedAt
        model.isDirty = isDirty
        model.modifiedByDeviceID = modifiedByDeviceID
    }
}

nonisolated extension RoutineStepPayload {
    init(model: RoutineStep) {
        self.init(
            habitID: model.habitID,
            title: model.title,
            sortOrder: model.sortOrder,
            createdAt: model.createdAt
        )
    }

    func toModel(
        id: UUID,
        updatedAt: Date,
        deletedAt: Date? = nil,
        isDirty: Bool,
        modifiedByDeviceID: String
    ) -> RoutineStep {
        RoutineStep(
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

    func apply(
        to model: RoutineStep,
        updatedAt: Date,
        deletedAt: Date?,
        isDirty: Bool,
        modifiedByDeviceID: String
    ) {
        model.habitID = habitID
        model.title = title
        model.sortOrder = sortOrder
        model.createdAt = createdAt
        model.updatedAt = updatedAt
        model.deletedAt = deletedAt
        model.isDirty = isDirty
        model.modifiedByDeviceID = modifiedByDeviceID
    }
}

nonisolated extension HabitCheckInPayload {
    init(model: HabitCheckIn) {
        self.init(
            habitID: model.habitID,
            dayKey: model.dayKey,
            stateRaw: model.stateRaw,
            value: model.value,
            note: model.note,
            createdAt: model.createdAt
        )
    }

    func toModel(
        id: UUID,
        updatedAt: Date,
        deletedAt: Date? = nil,
        isDirty: Bool,
        modifiedByDeviceID: String
    ) -> HabitCheckIn {
        HabitCheckIn(
            id: id,
            habitID: habitID,
            dayKey: dayKey,
            stateRaw: stateRaw,
            value: value,
            note: note,
            createdAt: createdAt,
            updatedAt: updatedAt,
            deletedAt: deletedAt,
            isDirty: isDirty,
            modifiedByDeviceID: modifiedByDeviceID
        )
    }

    func apply(
        to model: HabitCheckIn,
        updatedAt: Date,
        deletedAt: Date?,
        isDirty: Bool,
        modifiedByDeviceID: String
    ) {
        model.habitID = habitID
        model.dayKey = dayKey
        model.stateRaw = stateRaw
        model.value = value
        model.note = note
        model.createdAt = createdAt
        model.updatedAt = updatedAt
        model.deletedAt = deletedAt
        model.isDirty = isDirty
        model.modifiedByDeviceID = modifiedByDeviceID
    }
}

nonisolated extension RoutineStepCheckInPayload {
    init(model: RoutineStepCheckIn) {
        self.init(
            habitID: model.habitID,
            stepID: model.stepID,
            dayKey: model.dayKey,
            done: model.done
        )
    }

    func toModel(
        id: UUID,
        updatedAt: Date,
        deletedAt: Date? = nil,
        isDirty: Bool,
        modifiedByDeviceID: String
    ) -> RoutineStepCheckIn {
        RoutineStepCheckIn(
            id: id,
            habitID: habitID,
            stepID: stepID,
            dayKey: dayKey,
            done: done,
            updatedAt: updatedAt,
            deletedAt: deletedAt,
            isDirty: isDirty,
            modifiedByDeviceID: modifiedByDeviceID
        )
    }

    func apply(
        to model: RoutineStepCheckIn,
        updatedAt: Date,
        deletedAt: Date?,
        isDirty: Bool,
        modifiedByDeviceID: String
    ) {
        model.habitID = habitID
        model.stepID = stepID
        model.dayKey = dayKey
        model.done = done
        model.updatedAt = updatedAt
        model.deletedAt = deletedAt
        model.isDirty = isDirty
        model.modifiedByDeviceID = modifiedByDeviceID
    }
}

nonisolated extension SyncRecordEnvelope {
    init(model: HabitGroup, serverSeq: Int64? = nil) {
        self.init(
            collection: .habitGroups,
            id: model.id,
            data: .habitGroup(HabitGroupPayload(model: model)),
            updatedAt: model.updatedAt,
            deviceID: model.modifiedByDeviceID,
            deletedAt: model.deletedAt,
            serverSeq: serverSeq
        )
    }

    init(model: Habit, serverSeq: Int64? = nil) {
        self.init(
            collection: .habits,
            id: model.id,
            data: .habit(HabitPayload(model: model)),
            updatedAt: model.updatedAt,
            deviceID: model.modifiedByDeviceID,
            deletedAt: model.deletedAt,
            serverSeq: serverSeq
        )
    }

    init(model: RoutineStep, serverSeq: Int64? = nil) {
        self.init(
            collection: .routineSteps,
            id: model.id,
            data: .routineStep(RoutineStepPayload(model: model)),
            updatedAt: model.updatedAt,
            deviceID: model.modifiedByDeviceID,
            deletedAt: model.deletedAt,
            serverSeq: serverSeq
        )
    }

    init(model: HabitCheckIn, serverSeq: Int64? = nil) {
        self.init(
            collection: .habitCheckIns,
            id: model.id,
            data: .habitCheckIn(HabitCheckInPayload(model: model)),
            updatedAt: model.updatedAt,
            deviceID: model.modifiedByDeviceID,
            deletedAt: model.deletedAt,
            serverSeq: serverSeq
        )
    }

    init(model: RoutineStepCheckIn, serverSeq: Int64? = nil) {
        self.init(
            collection: .routineStepCheckIns,
            id: model.id,
            data: .routineStepCheckIn(RoutineStepCheckInPayload(model: model)),
            updatedAt: model.updatedAt,
            deviceID: model.modifiedByDeviceID,
            deletedAt: model.deletedAt,
            serverSeq: serverSeq
        )
    }
}
