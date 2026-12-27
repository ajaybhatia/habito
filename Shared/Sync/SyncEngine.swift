import Foundation
import SwiftData

nonisolated enum SyncStatus: Equatable, Sendable {
    case idle
    case syncing
    case pausedUnauthorized
    case failed(SyncFailureReason)
}

nonisolated enum SyncFailureReason: Equatable, Sendable {
    case networkUnavailable
    case serverError(statusCode: Int)
    case invalidResponse
    case persistenceFailed
    case unknown
}

nonisolated struct SyncResult: Equatable, Sendable {
    let pushedCount: Int
    let pulledCount: Int
    let appliedCount: Int
    let skippedMalformedCount: Int
    let unknownCollectionCount: Int
    let cursor: Int64
}

actor SyncEngine {
    static let pushBatchSize = 100
    static let pullPageSize = 500
    static let minimumDebounceInterval: Duration = .seconds(1)

    private struct DirtySnapshot: Sendable {
        let collection: SyncCollection
        let id: UUID
        let updatedAt: Date
        let deviceID: String
        let dto: SyncRecordDTO
    }

    private let modelContext: ModelContext
    private let transport: any SyncTransport
    private let cursorStore: SyncCursorStore
    private let userID: UUID
    private let debounceInterval: Duration

    private(set) var status: SyncStatus = .idle
    private(set) var unknownCollectionCount: Int = 0
    private(set) var skippedMalformedCount: Int = 0
    private(set) var lastResult: SyncResult?

    private var debounceTask: Task<Void, Never>?
    private var inFlightSyncTask: Task<SyncResult?, Never>?

    init(
        modelContainer: ModelContainer,
        transport: any SyncTransport,
        cursorStore: SyncCursorStore,
        userID: UUID,
        debounceInterval: Duration = SyncEngine.minimumDebounceInterval
    ) {
        let context = ModelContext(modelContainer)
        context.autosaveEnabled = false
        self.modelContext = context
        self.transport = transport
        self.cursorStore = cursorStore
        self.userID = userID
        self.debounceInterval = debounceInterval < Self.minimumDebounceInterval
            ? Self.minimumDebounceInterval
            : debounceInterval

        let accountKey = userID.uuidString.lowercased()
        if let existingAccount = cursorStore.lastAccountID, existingAccount != accountKey {
            cursorStore.reset()
        }
    }

    func scheduleSync() {
        guard status != .pausedUnauthorized else { return }
        debounceTask?.cancel()
        let interval = debounceInterval
        debounceTask = Task { [weak self] in
            do {
                try await Task.sleep(for: interval)
            } catch {
                return
            }
            guard !Task.isCancelled, let self else { return }
            _ = await self.syncNow()
        }
    }

    @discardableResult
    func syncNow() async -> SyncResult? {
        guard status != .pausedUnauthorized else { return nil }
        debounceTask?.cancel()
        debounceTask = nil

        if let existing = inFlightSyncTask {
            return await existing.value
        }

        let task = Task<SyncResult?, Never> { [weak self] in
            guard let self else { return nil }
            return await self.performSync()
        }
        inFlightSyncTask = task
        let result = await task.value
        inFlightSyncTask = nil
        return result
    }

    func resumeAfterReauth() {
        guard status == .pausedUnauthorized else { return }
        status = .idle
    }

    /// Pushes all dirty records in FK-safe order (`HabitGroup`, `Habit`, `RoutineStep`, `HabitCheckIn`, `RoutineStepCheckIn`, `CustomFood`, `FoodEntry`, `FoodGoal`, `BodyMetric`, `BodyGoal`, `Workout`, `CycleDay`, `Medication`, `MedicationDose`, `JournalTag`, `JournalEntry`).
    @discardableResult
    func pushDirtyRecords() async throws -> Int {
        let snapshots = try collectDirtySnapshots()
        guard !snapshots.isEmpty else { return 0 }

        var pushedTotal = 0
        var index = 0
        while index < snapshots.count {
            let end = min(index + Self.pushBatchSize, snapshots.count)
            let batch = Array(snapshots[index..<end])
            try await transport.push(records: batch.map(\.dto))
            try markClean(batch)
            pushedTotal += batch.count
            index = end
        }
        return pushedTotal
    }

    /// Pulls pages starting at `serverSeq > cursor`, ignoring unknown collections and skipping malformed payloads.
    @discardableResult
    func pullChanges() async throws -> (pulled: Int, applied: Int, skippedMalformed: Int, unknownCollection: Int) {
        var cursor = cursorStore.lastPulledSeq
        var pulledTotal = 0
        var appliedTotal = 0
        var skippedTotal = 0
        var unknownTotal = 0

        while true {
            let page = try await transport.pull(after: cursor, limit: Self.pullPageSize)
            guard !page.records.isEmpty else { break }

            pulledTotal += page.records.count
            var maxSeq = cursor

            for dto in page.records {
                if let seq = dto.serverSeq, seq > maxSeq {
                    maxSeq = seq
                }

                guard let collection = SyncCollection(rawValue: dto.collection) else {
                    unknownTotal += 1
                    continue
                }

                let payload: SyncRecordPayload
                do {
                    payload = try dto.decodePayload(for: collection).validatedForApply()
                } catch {
                    skippedTotal += 1
                    continue
                }

                if try applyRemoteRecord(dto: dto, payload: payload) {
                    appliedTotal += 1
                }
            }

            if modelContext.hasChanges {
                try saveOrRollback()
            }

            if maxSeq > cursor {
                cursor = maxSeq
                cursorStore.lastPulledSeq = cursor
            }

            if !page.hasMore {
                break
            }
        }

        if appliedTotal > 0 {
            await MainActor.run {
                HabitoDataChange.post(.syncPull, sender: self)
            }
        }

        unknownCollectionCount += unknownTotal
        skippedMalformedCount += skippedTotal
        return (pulledTotal, appliedTotal, skippedTotal, unknownTotal)
    }

    // MARK: - Internal Execution

    private func performSync() async -> SyncResult? {
        guard status != .pausedUnauthorized else { return nil }
        status = .syncing

        do {
            let pushed = try await pushDirtyRecords()
            let pulled = try await pullChanges()

            cursorStore.lastAccountID = userID.uuidString.lowercased()
            cursorStore.lastSyncedAt = Date()

            let result = SyncResult(
                pushedCount: pushed,
                pulledCount: pulled.pulled,
                appliedCount: pulled.applied,
                skippedMalformedCount: pulled.skippedMalformed,
                unknownCollectionCount: pulled.unknownCollection,
                cursor: cursorStore.lastPulledSeq
            )
            lastResult = result
            status = .idle
            return result
        } catch let transportError as SyncTransportError {
            switch transportError {
            case .unauthorized:
                debounceTask?.cancel()
                debounceTask = nil
                status = .pausedUnauthorized
            case .networkUnavailable:
                status = .failed(.networkUnavailable)
            case .serverError(let statusCode):
                status = .failed(.serverError(statusCode: statusCode))
            case .invalidResponse:
                status = .failed(.invalidResponse)
            }
            return nil
        } catch is StoreError {
            status = .failed(.persistenceFailed)
            return nil
        } catch {
            status = .failed(.unknown)
            return nil
        }
    }

    private func collectDirtySnapshots() throws -> [DirtySnapshot] {
        var result: [DirtySnapshot] = []

        let dirtyGroups = try modelContext.fetch(
            FetchDescriptor<HabitGroup>(predicate: #Predicate { $0.isDirty == true })
        )
        for group in dirtyGroups {
            let dto = try SyncRecordDTO(userID: userID, envelope: SyncRecordEnvelope(model: group))
            result.append(DirtySnapshot(
                collection: .habitGroups,
                id: group.id,
                updatedAt: group.updatedAt,
                deviceID: group.modifiedByDeviceID,
                dto: dto
            ))
        }

        let dirtyHabits = try modelContext.fetch(
            FetchDescriptor<Habit>(predicate: #Predicate { $0.isDirty == true })
        )
        for habit in dirtyHabits {
            let dto = try SyncRecordDTO(userID: userID, envelope: SyncRecordEnvelope(model: habit))
            result.append(DirtySnapshot(
                collection: .habits,
                id: habit.id,
                updatedAt: habit.updatedAt,
                deviceID: habit.modifiedByDeviceID,
                dto: dto
            ))
        }

        let dirtySteps = try modelContext.fetch(
            FetchDescriptor<RoutineStep>(predicate: #Predicate { $0.isDirty == true })
        )
        for step in dirtySteps {
            let dto = try SyncRecordDTO(userID: userID, envelope: SyncRecordEnvelope(model: step))
            result.append(DirtySnapshot(
                collection: .routineSteps,
                id: step.id,
                updatedAt: step.updatedAt,
                deviceID: step.modifiedByDeviceID,
                dto: dto
            ))
        }

        let dirtyCheckIns = try modelContext.fetch(
            FetchDescriptor<HabitCheckIn>(predicate: #Predicate { $0.isDirty == true })
        )
        for checkIn in dirtyCheckIns {
            let dto = try SyncRecordDTO(userID: userID, envelope: SyncRecordEnvelope(model: checkIn))
            result.append(DirtySnapshot(
                collection: .habitCheckIns,
                id: checkIn.id,
                updatedAt: checkIn.updatedAt,
                deviceID: checkIn.modifiedByDeviceID,
                dto: dto
            ))
        }

        let dirtyStepCheckIns = try modelContext.fetch(
            FetchDescriptor<RoutineStepCheckIn>(predicate: #Predicate { $0.isDirty == true })
        )
        for stepCheckIn in dirtyStepCheckIns {
            let dto = try SyncRecordDTO(userID: userID, envelope: SyncRecordEnvelope(model: stepCheckIn))
            result.append(DirtySnapshot(
                collection: .routineStepCheckIns,
                id: stepCheckIn.id,
                updatedAt: stepCheckIn.updatedAt,
                deviceID: stepCheckIn.modifiedByDeviceID,
                dto: dto
            ))
        }

        let dirtyCustomFoods = try modelContext.fetch(
            FetchDescriptor<CustomFood>(predicate: #Predicate { $0.isDirty == true })
        )
        for food in dirtyCustomFoods {
            let dto = try SyncRecordDTO(userID: userID, envelope: SyncRecordEnvelope(model: food))
            result.append(DirtySnapshot(
                collection: .customFoods,
                id: food.id,
                updatedAt: food.updatedAt,
                deviceID: food.modifiedByDeviceID,
                dto: dto
            ))
        }

        let dirtyFoodEntries = try modelContext.fetch(
            FetchDescriptor<FoodEntry>(predicate: #Predicate { $0.isDirty == true })
        )
        for entry in dirtyFoodEntries {
            let dto = try SyncRecordDTO(userID: userID, envelope: SyncRecordEnvelope(model: entry))
            result.append(DirtySnapshot(
                collection: .foodEntries,
                id: entry.id,
                updatedAt: entry.updatedAt,
                deviceID: entry.modifiedByDeviceID,
                dto: dto
            ))
        }

        let dirtyFoodGoals = try modelContext.fetch(
            FetchDescriptor<FoodGoal>(predicate: #Predicate { $0.isDirty == true })
        )
        for goal in dirtyFoodGoals {
            let dto = try SyncRecordDTO(userID: userID, envelope: SyncRecordEnvelope(model: goal))
            result.append(DirtySnapshot(
                collection: .foodGoals,
                id: goal.id,
                updatedAt: goal.updatedAt,
                deviceID: goal.modifiedByDeviceID,
                dto: dto
            ))
        }

        let dirtyBodyMetrics = try modelContext.fetch(
            FetchDescriptor<BodyMetric>(predicate: #Predicate { $0.isDirty == true })
        )
        for metric in dirtyBodyMetrics {
            let dto = try SyncRecordDTO(userID: userID, envelope: SyncRecordEnvelope(model: metric))
            result.append(DirtySnapshot(
                collection: .bodyMetrics,
                id: metric.id,
                updatedAt: metric.updatedAt,
                deviceID: metric.modifiedByDeviceID,
                dto: dto
            ))
        }

        let dirtyBodyGoals = try modelContext.fetch(
            FetchDescriptor<BodyGoal>(predicate: #Predicate { $0.isDirty == true })
        )
        for goal in dirtyBodyGoals {
            let dto = try SyncRecordDTO(userID: userID, envelope: SyncRecordEnvelope(model: goal))
            result.append(DirtySnapshot(
                collection: .bodyGoals,
                id: goal.id,
                updatedAt: goal.updatedAt,
                deviceID: goal.modifiedByDeviceID,
                dto: dto
            ))
        }

        let dirtyWorkouts = try modelContext.fetch(
            FetchDescriptor<Workout>(predicate: #Predicate { $0.isDirty == true })
        )
        for workout in dirtyWorkouts {
            let dto = try SyncRecordDTO(userID: userID, envelope: SyncRecordEnvelope(model: workout))
            result.append(DirtySnapshot(
                collection: .workouts,
                id: workout.id,
                updatedAt: workout.updatedAt,
                deviceID: workout.modifiedByDeviceID,
                dto: dto
            ))
        }

        let dirtyCycleDays = try modelContext.fetch(
            FetchDescriptor<CycleDay>(predicate: #Predicate { $0.isDirty == true })
        )
        for cycleDay in dirtyCycleDays {
            let dto = try SyncRecordDTO(userID: userID, envelope: SyncRecordEnvelope(model: cycleDay))
            result.append(DirtySnapshot(
                collection: .cycleDays,
                id: cycleDay.id,
                updatedAt: cycleDay.updatedAt,
                deviceID: cycleDay.modifiedByDeviceID,
                dto: dto
            ))
        }

        let dirtyMedications = try modelContext.fetch(
            FetchDescriptor<Medication>(predicate: #Predicate { $0.isDirty == true })
        )
        for medication in dirtyMedications {
            let dto = try SyncRecordDTO(userID: userID, envelope: SyncRecordEnvelope(model: medication))
            result.append(DirtySnapshot(
                collection: .medications,
                id: medication.id,
                updatedAt: medication.updatedAt,
                deviceID: medication.modifiedByDeviceID,
                dto: dto
            ))
        }

        let dirtyMedicationDoses = try modelContext.fetch(
            FetchDescriptor<MedicationDose>(predicate: #Predicate { $0.isDirty == true })
        )
        for dose in dirtyMedicationDoses {
            let dto = try SyncRecordDTO(userID: userID, envelope: SyncRecordEnvelope(model: dose))
            result.append(DirtySnapshot(
                collection: .medicationDoses,
                id: dose.id,
                updatedAt: dose.updatedAt,
                deviceID: dose.modifiedByDeviceID,
                dto: dto
            ))
        }

        let dirtyJournalEntries = try modelContext.fetch(
            FetchDescriptor<JournalEntry>(predicate: #Predicate { $0.isDirty == true })
        )
        for entry in dirtyJournalEntries {
            let dto = try SyncRecordDTO(userID: userID, envelope: SyncRecordEnvelope(model: entry))
            result.append(DirtySnapshot(
                collection: .journalEntries,
                id: entry.id,
                updatedAt: entry.updatedAt,
                deviceID: entry.modifiedByDeviceID,
                dto: dto
            ))
        }

        let dirtyJournalTags = try modelContext.fetch(
            FetchDescriptor<JournalTag>(predicate: #Predicate { $0.isDirty == true })
        )
        for tag in dirtyJournalTags {
            let dto = try SyncRecordDTO(userID: userID, envelope: SyncRecordEnvelope(model: tag))
            result.append(DirtySnapshot(
                collection: .journalTags,
                id: tag.id,
                updatedAt: tag.updatedAt,
                deviceID: tag.modifiedByDeviceID,
                dto: dto
            ))
        }

        return result
    }

    /// Snapshot guard: clears `isDirty` only if the row was not concurrently modified since the snapshot was taken.
    private func markClean(_ snapshots: [DirtySnapshot]) throws {
        // Reload latest state from the persistent store so concurrent edits on other contexts are visible.
        modelContext.rollback()

        for snapshot in snapshots {
            switch snapshot.collection {
            case .habitGroups:
                if let model = try fetchHabitGroup(id: snapshot.id),
                   model.updatedAt == snapshot.updatedAt,
                   model.modifiedByDeviceID == snapshot.deviceID {
                    model.isDirty = false
                }
            case .habits:
                if let model = try fetchHabit(id: snapshot.id),
                   model.updatedAt == snapshot.updatedAt,
                   model.modifiedByDeviceID == snapshot.deviceID {
                    model.isDirty = false
                }
            case .routineSteps:
                if let model = try fetchRoutineStep(id: snapshot.id),
                   model.updatedAt == snapshot.updatedAt,
                   model.modifiedByDeviceID == snapshot.deviceID {
                    model.isDirty = false
                }
            case .habitCheckIns:
                if let model = try fetchHabitCheckIn(id: snapshot.id),
                   model.updatedAt == snapshot.updatedAt,
                   model.modifiedByDeviceID == snapshot.deviceID {
                    model.isDirty = false
                }
            case .routineStepCheckIns:
                if let model = try fetchRoutineStepCheckIn(id: snapshot.id),
                   model.updatedAt == snapshot.updatedAt,
                   model.modifiedByDeviceID == snapshot.deviceID {
                    model.isDirty = false
                }
            case .customFoods:
                if let model = try fetchCustomFood(id: snapshot.id),
                   model.updatedAt == snapshot.updatedAt,
                   model.modifiedByDeviceID == snapshot.deviceID {
                    model.isDirty = false
                }
            case .foodEntries:
                if let model = try fetchFoodEntry(id: snapshot.id),
                   model.updatedAt == snapshot.updatedAt,
                   model.modifiedByDeviceID == snapshot.deviceID {
                    model.isDirty = false
                }
            case .foodGoals:
                if let model = try fetchFoodGoal(id: snapshot.id),
                   model.updatedAt == snapshot.updatedAt,
                   model.modifiedByDeviceID == snapshot.deviceID {
                    model.isDirty = false
                }
            case .bodyMetrics:
                if let model = try fetchBodyMetric(id: snapshot.id),
                   model.updatedAt == snapshot.updatedAt,
                   model.modifiedByDeviceID == snapshot.deviceID {
                    model.isDirty = false
                }
            case .bodyGoals:
                if let model = try fetchBodyGoal(id: snapshot.id),
                   model.updatedAt == snapshot.updatedAt,
                   model.modifiedByDeviceID == snapshot.deviceID {
                    model.isDirty = false
                }
            case .workouts:
                if let model = try fetchWorkout(id: snapshot.id),
                   model.updatedAt == snapshot.updatedAt,
                   model.modifiedByDeviceID == snapshot.deviceID {
                    model.isDirty = false
                }
            case .cycleDays:
                if let model = try fetchCycleDay(id: snapshot.id),
                   model.updatedAt == snapshot.updatedAt,
                   model.modifiedByDeviceID == snapshot.deviceID {
                    model.isDirty = false
                }
            case .medications:
                if let model = try fetchMedication(id: snapshot.id),
                   model.updatedAt == snapshot.updatedAt,
                   model.modifiedByDeviceID == snapshot.deviceID {
                    model.isDirty = false
                }
            case .medicationDoses:
                if let model = try fetchMedicationDose(id: snapshot.id),
                   model.updatedAt == snapshot.updatedAt,
                   model.modifiedByDeviceID == snapshot.deviceID {
                    model.isDirty = false
                }
            case .journalEntries:
                if let model = try fetchJournalEntry(id: snapshot.id),
                   model.updatedAt == snapshot.updatedAt,
                   model.modifiedByDeviceID == snapshot.deviceID {
                    model.isDirty = false
                }
            case .journalTags:
                if let model = try fetchJournalTag(id: snapshot.id),
                   model.updatedAt == snapshot.updatedAt,
                   model.modifiedByDeviceID == snapshot.deviceID {
                    model.isDirty = false
                }
            }
        }

        if modelContext.hasChanges {
            try saveOrRollback()
        }
    }

    private func applyRemoteRecord(dto: SyncRecordDTO, payload: SyncRecordPayload) throws -> Bool {
        switch payload {
        case .habitGroup(let groupPayload):
            if let existing = try fetchHabitGroup(id: dto.id) {
                guard SyncLWW.shouldApplyRemote(
                    updatedAt: dto.updatedAt,
                    deviceID: dto.deviceID,
                    over: existing.updatedAt,
                    deviceID: existing.modifiedByDeviceID
                ) else { return false }
                groupPayload.apply(
                    to: existing,
                    updatedAt: dto.updatedAt,
                    deletedAt: dto.deletedAt,
                    isDirty: false,
                    modifiedByDeviceID: dto.deviceID
                )
            } else {
                modelContext.insert(groupPayload.toModel(
                    id: dto.id,
                    updatedAt: dto.updatedAt,
                    deletedAt: dto.deletedAt,
                    isDirty: false,
                    modifiedByDeviceID: dto.deviceID
                ))
            }
            return true

        case .habit(let habitPayload):
            if let existing = try fetchHabit(id: dto.id) {
                guard SyncLWW.shouldApplyRemote(
                    updatedAt: dto.updatedAt,
                    deviceID: dto.deviceID,
                    over: existing.updatedAt,
                    deviceID: existing.modifiedByDeviceID
                ) else { return false }
                habitPayload.apply(
                    to: existing,
                    updatedAt: dto.updatedAt,
                    deletedAt: dto.deletedAt,
                    isDirty: false,
                    modifiedByDeviceID: dto.deviceID
                )
            } else {
                modelContext.insert(habitPayload.toModel(
                    id: dto.id,
                    updatedAt: dto.updatedAt,
                    deletedAt: dto.deletedAt,
                    isDirty: false,
                    modifiedByDeviceID: dto.deviceID
                ))
            }
            return true

        case .routineStep(let stepPayload):
            if let existing = try fetchRoutineStep(id: dto.id) {
                guard SyncLWW.shouldApplyRemote(
                    updatedAt: dto.updatedAt,
                    deviceID: dto.deviceID,
                    over: existing.updatedAt,
                    deviceID: existing.modifiedByDeviceID
                ) else { return false }
                stepPayload.apply(
                    to: existing,
                    updatedAt: dto.updatedAt,
                    deletedAt: dto.deletedAt,
                    isDirty: false,
                    modifiedByDeviceID: dto.deviceID
                )
            } else {
                modelContext.insert(stepPayload.toModel(
                    id: dto.id,
                    updatedAt: dto.updatedAt,
                    deletedAt: dto.deletedAt,
                    isDirty: false,
                    modifiedByDeviceID: dto.deviceID
                ))
            }
            return true

        case .habitCheckIn(let checkInPayload):
            if let existing = try fetchHabitCheckIn(id: dto.id) {
                guard SyncLWW.shouldApplyRemote(
                    updatedAt: dto.updatedAt,
                    deviceID: dto.deviceID,
                    over: existing.updatedAt,
                    deviceID: existing.modifiedByDeviceID
                ) else { return false }
                checkInPayload.apply(
                    to: existing,
                    updatedAt: dto.updatedAt,
                    deletedAt: dto.deletedAt,
                    isDirty: false,
                    modifiedByDeviceID: dto.deviceID
                )
            } else {
                modelContext.insert(checkInPayload.toModel(
                    id: dto.id,
                    updatedAt: dto.updatedAt,
                    deletedAt: dto.deletedAt,
                    isDirty: false,
                    modifiedByDeviceID: dto.deviceID
                ))
            }
            return true

        case .routineStepCheckIn(let stepCheckInPayload):
            if let existing = try fetchRoutineStepCheckIn(id: dto.id) {
                guard SyncLWW.shouldApplyRemote(
                    updatedAt: dto.updatedAt,
                    deviceID: dto.deviceID,
                    over: existing.updatedAt,
                    deviceID: existing.modifiedByDeviceID
                ) else { return false }
                stepCheckInPayload.apply(
                    to: existing,
                    updatedAt: dto.updatedAt,
                    deletedAt: dto.deletedAt,
                    isDirty: false,
                    modifiedByDeviceID: dto.deviceID
                )
            } else {
                modelContext.insert(stepCheckInPayload.toModel(
                    id: dto.id,
                    updatedAt: dto.updatedAt,
                    deletedAt: dto.deletedAt,
                    isDirty: false,
                    modifiedByDeviceID: dto.deviceID
                ))
            }
            return true

        case .customFood(let foodPayload):
            if let existing = try fetchCustomFood(id: dto.id) {
                guard SyncLWW.shouldApplyRemote(
                    updatedAt: dto.updatedAt,
                    deviceID: dto.deviceID,
                    over: existing.updatedAt,
                    deviceID: existing.modifiedByDeviceID
                ) else { return false }
                foodPayload.apply(
                    to: existing,
                    updatedAt: dto.updatedAt,
                    deletedAt: dto.deletedAt,
                    isDirty: false,
                    modifiedByDeviceID: dto.deviceID
                )
            } else {
                modelContext.insert(foodPayload.toModel(
                    id: dto.id,
                    updatedAt: dto.updatedAt,
                    deletedAt: dto.deletedAt,
                    isDirty: false,
                    modifiedByDeviceID: dto.deviceID
                ))
            }
            return true

        case .foodEntry(let entryPayload):
            if let existing = try fetchFoodEntry(id: dto.id) {
                guard SyncLWW.shouldApplyRemote(
                    updatedAt: dto.updatedAt,
                    deviceID: dto.deviceID,
                    over: existing.updatedAt,
                    deviceID: existing.modifiedByDeviceID
                ) else { return false }
                entryPayload.apply(
                    to: existing,
                    updatedAt: dto.updatedAt,
                    deletedAt: dto.deletedAt,
                    isDirty: false,
                    modifiedByDeviceID: dto.deviceID
                )
            } else {
                modelContext.insert(entryPayload.toModel(
                    id: dto.id,
                    updatedAt: dto.updatedAt,
                    deletedAt: dto.deletedAt,
                    isDirty: false,
                    modifiedByDeviceID: dto.deviceID
                ))
            }
            return true

        case .foodGoal(let goalPayload):
            if let existing = try fetchFoodGoal(id: dto.id) {
                guard SyncLWW.shouldApplyRemote(
                    updatedAt: dto.updatedAt,
                    deviceID: dto.deviceID,
                    over: existing.updatedAt,
                    deviceID: existing.modifiedByDeviceID
                ) else { return false }
                goalPayload.apply(
                    to: existing,
                    updatedAt: dto.updatedAt,
                    deletedAt: dto.deletedAt,
                    isDirty: false,
                    modifiedByDeviceID: dto.deviceID
                )
            } else {
                modelContext.insert(goalPayload.toModel(
                    id: dto.id,
                    updatedAt: dto.updatedAt,
                    deletedAt: dto.deletedAt,
                    isDirty: false,
                    modifiedByDeviceID: dto.deviceID
                ))
            }
            return true

        case .bodyMetric(let metricPayload):
            if let existing = try fetchBodyMetric(id: dto.id) {
                guard SyncLWW.shouldApplyRemote(
                    updatedAt: dto.updatedAt,
                    deviceID: dto.deviceID,
                    over: existing.updatedAt,
                    deviceID: existing.modifiedByDeviceID
                ) else { return false }
                metricPayload.apply(
                    to: existing,
                    updatedAt: dto.updatedAt,
                    deletedAt: dto.deletedAt,
                    isDirty: false,
                    modifiedByDeviceID: dto.deviceID
                )
            } else {
                modelContext.insert(metricPayload.toModel(
                    id: dto.id,
                    updatedAt: dto.updatedAt,
                    deletedAt: dto.deletedAt,
                    isDirty: false,
                    modifiedByDeviceID: dto.deviceID
                ))
            }
            return true

        case .bodyGoal(let goalPayload):
            if let existing = try fetchBodyGoal(id: dto.id) {
                guard SyncLWW.shouldApplyRemote(
                    updatedAt: dto.updatedAt,
                    deviceID: dto.deviceID,
                    over: existing.updatedAt,
                    deviceID: existing.modifiedByDeviceID
                ) else { return false }
                goalPayload.apply(
                    to: existing,
                    updatedAt: dto.updatedAt,
                    deletedAt: dto.deletedAt,
                    isDirty: false,
                    modifiedByDeviceID: dto.deviceID
                )
            } else {
                modelContext.insert(goalPayload.toModel(
                    id: dto.id,
                    updatedAt: dto.updatedAt,
                    deletedAt: dto.deletedAt,
                    isDirty: false,
                    modifiedByDeviceID: dto.deviceID
                ))
            }
            return true

        case .workout(let workoutPayload):
            if let existing = try fetchWorkout(id: dto.id) {
                guard SyncLWW.shouldApplyRemote(
                    updatedAt: dto.updatedAt,
                    deviceID: dto.deviceID,
                    over: existing.updatedAt,
                    deviceID: existing.modifiedByDeviceID
                ) else { return false }
                workoutPayload.apply(
                    to: existing,
                    updatedAt: dto.updatedAt,
                    deletedAt: dto.deletedAt,
                    isDirty: false,
                    modifiedByDeviceID: dto.deviceID
                )
            } else {
                modelContext.insert(workoutPayload.toModel(
                    id: dto.id,
                    updatedAt: dto.updatedAt,
                    deletedAt: dto.deletedAt,
                    isDirty: false,
                    modifiedByDeviceID: dto.deviceID
                ))
            }
            return true

        case .cycleDay(let cycleDayPayload):
            if let existing = try fetchCycleDay(id: dto.id) {
                guard SyncLWW.shouldApplyRemote(
                    updatedAt: dto.updatedAt,
                    deviceID: dto.deviceID,
                    over: existing.updatedAt,
                    deviceID: existing.modifiedByDeviceID
                ) else { return false }
                cycleDayPayload.apply(
                    to: existing,
                    updatedAt: dto.updatedAt,
                    deletedAt: dto.deletedAt,
                    isDirty: false,
                    modifiedByDeviceID: dto.deviceID
                )
            } else {
                modelContext.insert(cycleDayPayload.toModel(
                    id: dto.id,
                    updatedAt: dto.updatedAt,
                    deletedAt: dto.deletedAt,
                    isDirty: false,
                    modifiedByDeviceID: dto.deviceID
                ))
            }
            return true

        case .medication(let medicationPayload):
            if let existing = try fetchMedication(id: dto.id) {
                guard SyncLWW.shouldApplyRemote(
                    updatedAt: dto.updatedAt,
                    deviceID: dto.deviceID,
                    over: existing.updatedAt,
                    deviceID: existing.modifiedByDeviceID
                ) else { return false }
                medicationPayload.apply(
                    to: existing,
                    updatedAt: dto.updatedAt,
                    deletedAt: dto.deletedAt,
                    isDirty: false,
                    modifiedByDeviceID: dto.deviceID
                )
            } else {
                modelContext.insert(medicationPayload.toModel(
                    id: dto.id,
                    updatedAt: dto.updatedAt,
                    deletedAt: dto.deletedAt,
                    isDirty: false,
                    modifiedByDeviceID: dto.deviceID
                ))
            }
            return true

        case .medicationDose(let dosePayload):
            if let existing = try fetchMedicationDose(id: dto.id) {
                guard SyncLWW.shouldApplyRemote(
                    updatedAt: dto.updatedAt,
                    deviceID: dto.deviceID,
                    over: existing.updatedAt,
                    deviceID: existing.modifiedByDeviceID
                ) else { return false }
                dosePayload.apply(
                    to: existing,
                    updatedAt: dto.updatedAt,
                    deletedAt: dto.deletedAt,
                    isDirty: false,
                    modifiedByDeviceID: dto.deviceID
                )
            } else {
                modelContext.insert(dosePayload.toModel(
                    id: dto.id,
                    updatedAt: dto.updatedAt,
                    deletedAt: dto.deletedAt,
                    isDirty: false,
                    modifiedByDeviceID: dto.deviceID
                ))
            }
            return true

        case .journalEntry(let entryPayload):
            if let existing = try fetchJournalEntry(id: dto.id) {
                guard SyncLWW.shouldApplyRemote(
                    updatedAt: dto.updatedAt,
                    deviceID: dto.deviceID,
                    over: existing.updatedAt,
                    deviceID: existing.modifiedByDeviceID
                ) else { return false }
                entryPayload.apply(
                    to: existing,
                    updatedAt: dto.updatedAt,
                    deletedAt: dto.deletedAt,
                    isDirty: false,
                    modifiedByDeviceID: dto.deviceID
                )
            } else {
                modelContext.insert(entryPayload.toModel(
                    id: dto.id,
                    updatedAt: dto.updatedAt,
                    deletedAt: dto.deletedAt,
                    isDirty: false,
                    modifiedByDeviceID: dto.deviceID
                ))
            }
            return true

        case .journalTag(let tagPayload):
            if let existing = try fetchJournalTag(id: dto.id) {
                guard SyncLWW.shouldApplyRemote(
                    updatedAt: dto.updatedAt,
                    deviceID: dto.deviceID,
                    over: existing.updatedAt,
                    deviceID: existing.modifiedByDeviceID
                ) else { return false }
                tagPayload.apply(
                    to: existing,
                    updatedAt: dto.updatedAt,
                    deletedAt: dto.deletedAt,
                    isDirty: false,
                    modifiedByDeviceID: dto.deviceID
                )
            } else {
                modelContext.insert(tagPayload.toModel(
                    id: dto.id,
                    updatedAt: dto.updatedAt,
                    deletedAt: dto.deletedAt,
                    isDirty: false,
                    modifiedByDeviceID: dto.deviceID
                ))
            }
            return true
        }
    }

    private func fetchHabitGroup(id: UUID) throws -> HabitGroup? {
        var descriptor = FetchDescriptor<HabitGroup>(predicate: #Predicate { $0.id == id })
        descriptor.fetchLimit = 1
        return try modelContext.fetch(descriptor).first
    }

    private func fetchHabit(id: UUID) throws -> Habit? {
        var descriptor = FetchDescriptor<Habit>(predicate: #Predicate { $0.id == id })
        descriptor.fetchLimit = 1
        return try modelContext.fetch(descriptor).first
    }

    private func fetchRoutineStep(id: UUID) throws -> RoutineStep? {
        var descriptor = FetchDescriptor<RoutineStep>(predicate: #Predicate { $0.id == id })
        descriptor.fetchLimit = 1
        return try modelContext.fetch(descriptor).first
    }

    private func fetchHabitCheckIn(id: UUID) throws -> HabitCheckIn? {
        var descriptor = FetchDescriptor<HabitCheckIn>(predicate: #Predicate { $0.id == id })
        descriptor.fetchLimit = 1
        return try modelContext.fetch(descriptor).first
    }

    private func fetchRoutineStepCheckIn(id: UUID) throws -> RoutineStepCheckIn? {
        var descriptor = FetchDescriptor<RoutineStepCheckIn>(predicate: #Predicate { $0.id == id })
        descriptor.fetchLimit = 1
        return try modelContext.fetch(descriptor).first
    }

    private func fetchCustomFood(id: UUID) throws -> CustomFood? {
        var descriptor = FetchDescriptor<CustomFood>(predicate: #Predicate { $0.id == id })
        descriptor.fetchLimit = 1
        return try modelContext.fetch(descriptor).first
    }

    private func fetchFoodEntry(id: UUID) throws -> FoodEntry? {
        var descriptor = FetchDescriptor<FoodEntry>(predicate: #Predicate { $0.id == id })
        descriptor.fetchLimit = 1
        return try modelContext.fetch(descriptor).first
    }

    private func fetchFoodGoal(id: UUID) throws -> FoodGoal? {
        var descriptor = FetchDescriptor<FoodGoal>(predicate: #Predicate { $0.id == id })
        descriptor.fetchLimit = 1
        return try modelContext.fetch(descriptor).first
    }

    private func fetchBodyMetric(id: UUID) throws -> BodyMetric? {
        var descriptor = FetchDescriptor<BodyMetric>(predicate: #Predicate { $0.id == id })
        descriptor.fetchLimit = 1
        return try modelContext.fetch(descriptor).first
    }

    private func fetchBodyGoal(id: UUID) throws -> BodyGoal? {
        var descriptor = FetchDescriptor<BodyGoal>(predicate: #Predicate { $0.id == id })
        descriptor.fetchLimit = 1
        return try modelContext.fetch(descriptor).first
    }

    private func fetchWorkout(id: UUID) throws -> Workout? {
        var descriptor = FetchDescriptor<Workout>(predicate: #Predicate { $0.id == id })
        descriptor.fetchLimit = 1
        return try modelContext.fetch(descriptor).first
    }

    private func fetchCycleDay(id: UUID) throws -> CycleDay? {
        var descriptor = FetchDescriptor<CycleDay>(predicate: #Predicate { $0.id == id })
        descriptor.fetchLimit = 1
        return try modelContext.fetch(descriptor).first
    }

    private func fetchMedication(id: UUID) throws -> Medication? {
        var descriptor = FetchDescriptor<Medication>(predicate: #Predicate { $0.id == id })
        descriptor.fetchLimit = 1
        return try modelContext.fetch(descriptor).first
    }

    private func fetchMedicationDose(id: UUID) throws -> MedicationDose? {
        var descriptor = FetchDescriptor<MedicationDose>(predicate: #Predicate { $0.id == id })
        descriptor.fetchLimit = 1
        return try modelContext.fetch(descriptor).first
    }

    private func fetchJournalEntry(id: UUID) throws -> JournalEntry? {
        var descriptor = FetchDescriptor<JournalEntry>(predicate: #Predicate { $0.id == id })
        descriptor.fetchLimit = 1
        return try modelContext.fetch(descriptor).first
    }

    private func fetchJournalTag(id: UUID) throws -> JournalTag? {
        var descriptor = FetchDescriptor<JournalTag>(predicate: #Predicate { $0.id == id })
        descriptor.fetchLimit = 1
        return try modelContext.fetch(descriptor).first
    }

    private func saveOrRollback() throws {
        do {
            try modelContext.save()
        } catch {
            modelContext.rollback()
            throw StoreError.saveFailed
        }
    }
}
