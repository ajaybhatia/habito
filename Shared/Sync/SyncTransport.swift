import Foundation

/// LWW comparison matching `public.records_apply_lww()` (ADR 0004):
/// higher `updatedAt` wins; on equal timestamp, higher UTF-8 byte-order (`COLLATE "C"`) `deviceID` wins.
nonisolated enum SyncLWW {
    static func shouldApplyRemote(
        updatedAt remoteUpdatedAt: Date,
        deviceID remoteDeviceID: String,
        over localUpdatedAt: Date,
        deviceID localDeviceID: String
    ) -> Bool {
        if remoteUpdatedAt != localUpdatedAt {
            return remoteUpdatedAt > localUpdatedAt
        }
        return localDeviceID.utf8.lexicographicallyPrecedes(remoteDeviceID.utf8)
    }
}

/// Lossless `Sendable` JSON value for `public.records.data` (`jsonb`) payloads.
nonisolated enum JSONValue: Codable, Equatable, Sendable {
    case null
    case bool(Bool)
    case int(Int64)
    case double(Double)
    case string(String)
    case array([JSONValue])
    case object([String: JSONValue])

    init(from decoder: Decoder) throws {
        let container = try decoder.singleValueContainer()
        if container.decodeNil() {
            self = .null
        } else if let boolValue = try? container.decode(Bool.self) {
            self = .bool(boolValue)
        } else if let intValue = try? container.decode(Int64.self) {
            self = .int(intValue)
        } else if let doubleValue = try? container.decode(Double.self) {
            self = .double(doubleValue)
        } else if let stringValue = try? container.decode(String.self) {
            self = .string(stringValue)
        } else if let arrayValue = try? container.decode([JSONValue].self) {
            self = .array(arrayValue)
        } else if let objectValue = try? container.decode([String: JSONValue].self) {
            self = .object(objectValue)
        } else {
            throw DecodingError.dataCorruptedError(
                in: container,
                debugDescription: "Unsupported JSON value."
            )
        }
    }

    func encode(to encoder: Encoder) throws {
        var container = encoder.singleValueContainer()
        switch self {
        case .null:
            try container.encodeNil()
        case .bool(let value):
            try container.encode(value)
        case .int(let value):
            try container.encode(value)
        case .double(let value):
            try container.encode(value)
        case .string(let value):
            try container.encode(value)
        case .array(let value):
            try container.encode(value)
        case .object(let value):
            try container.encode(value)
        }
    }
}

/// Wire DTO mirroring `public.records` (`supabase/migrations/0001_records.sql`).
/// `collection` is kept as `String` so unknown future collections decode safely and are ignored.
nonisolated struct SyncRecordDTO: Codable, Equatable, Sendable {
    let userID: UUID
    let collection: String
    let id: UUID
    let data: JSONValue
    let updatedAt: Date
    let deviceID: String
    let deletedAt: Date?
    let serverSeq: Int64?

    enum CodingKeys: String, CodingKey {
        case userID = "user_id"
        case collection
        case id
        case data
        case updatedAt = "updated_at"
        case deviceID = "device_id"
        case deletedAt = "deleted_at"
        case serverSeq = "server_seq"
    }

    init(
        userID: UUID,
        collection: String,
        id: UUID,
        data: JSONValue,
        updatedAt: Date,
        deviceID: String,
        deletedAt: Date? = nil,
        serverSeq: Int64? = nil
    ) {
        self.userID = userID
        self.collection = collection
        self.id = id
        self.data = data
        self.updatedAt = updatedAt
        self.deviceID = deviceID
        self.deletedAt = deletedAt
        self.serverSeq = serverSeq
    }

    init(
        userID: UUID,
        envelope: SyncRecordEnvelope
    ) throws {
        let payloadData = try Self.encodePayloadJSON(envelope.data)
        self.init(
            userID: userID,
            collection: envelope.collection.rawValue,
            id: envelope.id,
            data: payloadData,
            updatedAt: envelope.updatedAt,
            deviceID: envelope.deviceID,
            deletedAt: envelope.deletedAt,
            serverSeq: envelope.serverSeq
        )
    }

    func decodePayload(for collection: SyncCollection) throws -> SyncRecordPayload {
        let raw = try JSONEncoder().encode(data)
        let decoder = SyncDateCodec.makeDecoder()
        switch collection {
        case .habitGroups:
            return .habitGroup(try decoder.decode(HabitGroupPayload.self, from: raw))
        case .habits:
            return .habit(try decoder.decode(HabitPayload.self, from: raw))
        case .routineSteps:
            return .routineStep(try decoder.decode(RoutineStepPayload.self, from: raw))
        case .habitCheckIns:
            return .habitCheckIn(try decoder.decode(HabitCheckInPayload.self, from: raw))
        case .routineStepCheckIns:
            return .routineStepCheckIn(try decoder.decode(RoutineStepCheckInPayload.self, from: raw))
        case .customFoods:
            return .customFood(try decoder.decode(CustomFoodPayload.self, from: raw))
        case .foodEntries:
            return .foodEntry(try decoder.decode(FoodEntryPayload.self, from: raw))
        case .foodGoals:
            return .foodGoal(try decoder.decode(FoodGoalPayload.self, from: raw))
        case .bodyMetrics:
            return .bodyMetric(try decoder.decode(BodyMetricPayload.self, from: raw))
        case .bodyGoals:
            return .bodyGoal(try decoder.decode(BodyGoalPayload.self, from: raw))
        case .workouts:
            return .workout(try decoder.decode(WorkoutPayload.self, from: raw))
        case .cycleDays:
            return .cycleDay(try decoder.decode(CycleDayPayload.self, from: raw))
        case .medications:
            return .medication(try decoder.decode(MedicationPayload.self, from: raw))
        case .medicationDoses:
            return .medicationDose(try decoder.decode(MedicationDosePayload.self, from: raw))
        case .journalEntries:
            return .journalEntry(try decoder.decode(JournalEntryPayload.self, from: raw))
        case .journalTags:
            return .journalTag(try decoder.decode(JournalTagPayload.self, from: raw))
        }
    }

    static func encodePayloadJSON(_ payload: SyncRecordPayload) throws -> JSONValue {
        let encoder = SyncDateCodec.makeEncoder()
        let raw = try encoder.encode(PayloadEncodeBox(payload: payload))
        return try JSONDecoder().decode(JSONValue.self, from: raw)
    }
}

private nonisolated struct PayloadEncodeBox: Encodable {
    let payload: SyncRecordPayload

    func encode(to encoder: Encoder) throws {
        try payload.encode(to: encoder)
    }
}

nonisolated struct SyncPullPage: Equatable, Sendable {
    let records: [SyncRecordDTO]
    let hasMore: Bool

    init(records: [SyncRecordDTO], hasMore: Bool) {
        self.records = records
        self.hasMore = hasMore
    }
}

nonisolated enum SyncTransportError: Error, Equatable, Sendable {
    case unauthorized
    case networkUnavailable
    case serverError(statusCode: Int)
    case invalidResponse
}

protocol SyncTransport: Sendable {
    func push(records: [SyncRecordDTO]) async throws
    func pull(after serverSeq: Int64, limit: Int) async throws -> SyncPullPage
}

/// Thread-safe in-memory `SyncTransport` mirroring `public.records` LWW & monotonic `server_seq`.
actor InMemorySyncTransport: SyncTransport {
    private struct RecordKey: Hashable, Sendable {
        let userID: UUID
        let collection: String
        let id: UUID
    }

    private var rows: [RecordKey: SyncRecordDTO] = [:]
    private var nextServerSeq: Int64 = 1
    private(set) var pushedBatches: [[SyncRecordDTO]] = []
    private(set) var pullCount: Int = 0
    private var injectedPushError: SyncTransportError?
    private var injectedPullError: SyncTransportError?

    init(initialRecords: [SyncRecordDTO] = []) {
        for record in initialRecords {
            Self.applyUpsert(record, rows: &rows, nextServerSeq: &nextServerSeq)
        }
    }

    func push(records: [SyncRecordDTO]) async throws {
        if let error = injectedPushError {
            injectedPushError = nil
            throw error
        }
        pushedBatches.append(records)
        for record in records {
            upsert(record)
        }
    }

    func pull(after serverSeq: Int64, limit: Int) async throws -> SyncPullPage {
        if let error = injectedPullError {
            injectedPullError = nil
            throw error
        }
        pullCount += 1
        let safeLimit = max(0, limit)
        let matching = rows.values
            .filter { ($0.serverSeq ?? 0) > serverSeq }
            .sorted { ($0.serverSeq ?? 0) < ($1.serverSeq ?? 0) }
        let page = Array(matching.prefix(safeLimit))
        let hasMore = matching.count > safeLimit
        return SyncPullPage(records: page, hasMore: hasMore)
    }

    func seed(_ records: [SyncRecordDTO]) {
        for record in records {
            upsert(record)
        }
    }

    func setNextPushError(_ error: SyncTransportError?) {
        injectedPushError = error
    }

    func setNextPullError(_ error: SyncTransportError?) {
        injectedPullError = error
    }

    func recordedPushBatches() -> [[SyncRecordDTO]] {
        pushedBatches
    }

    func resetRecordedBatches() {
        pushedBatches.removeAll()
    }

    func allRecords() -> [SyncRecordDTO] {
        rows.values.sorted { ($0.serverSeq ?? 0) < ($1.serverSeq ?? 0) }
    }

    private func upsert(_ candidate: SyncRecordDTO) {
        Self.applyUpsert(candidate, rows: &rows, nextServerSeq: &nextServerSeq)
    }

    nonisolated private static func applyUpsert(
        _ candidate: SyncRecordDTO,
        rows: inout [RecordKey: SyncRecordDTO],
        nextServerSeq: inout Int64
    ) {
        let key = RecordKey(userID: candidate.userID, collection: candidate.collection, id: candidate.id)
        if let existing = rows[key] {
            let shouldReplace = SyncLWW.shouldApplyRemote(
                updatedAt: candidate.updatedAt,
                deviceID: candidate.deviceID,
                over: existing.updatedAt,
                deviceID: existing.deviceID
            )
            guard shouldReplace else { return }
        }
        let assignedSeq = nextServerSeq
        nextServerSeq += 1
        rows[key] = SyncRecordDTO(
            userID: candidate.userID,
            collection: candidate.collection,
            id: candidate.id,
            data: candidate.data,
            updatedAt: candidate.updatedAt,
            deviceID: candidate.deviceID,
            deletedAt: candidate.deletedAt,
            serverSeq: assignedSeq
        )
    }
}
