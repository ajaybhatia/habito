import Foundation
import SwiftData

/// Limits guarding import against oversized or malformed archives.
nonisolated enum ExportArchiveLimits {
    static let maxArchiveBytes = 50 * 1024 * 1024
    static let maxRecordsPerCollection = 100_000
    static let maxTotalRecords = 250_000
}

nonisolated enum ImportMode: String, CaseIterable, Sendable, Equatable {
    case merge
    case replace
}

nonisolated enum ArchiveValidationErrorCode: String, Equatable, Sendable {
    case payloadTooLarge
    case corruptJSON
    case invalidFormat
    case unsupportedSchemaVersion
    case missingField
    case invalidFieldType
    case invalidDate
    case invalidUUID
    case unknownCollection
    case tooManyRecords
    case duplicateRecordID
    case invalidRecordData
}

/// Structured validation failure with fixed, non-PII messages.
nonisolated struct ArchiveValidationError: Error, Equatable, Sendable, LocalizedError {
    let code: ArchiveValidationErrorCode
    let collection: String?
    let recordIndex: Int?
    let message: String

    init(
        code: ArchiveValidationErrorCode,
        collection: String? = nil,
        recordIndex: Int? = nil,
        message: String
    ) {
        self.code = code
        self.collection = collection
        self.recordIndex = recordIndex
        self.message = message
    }

    var errorDescription: String? { message }
}

nonisolated struct ArchiveValidationErrorList: Error, Equatable, Sendable {
    let errors: [ArchiveValidationError]

    init(_ errors: [ArchiveValidationError]) {
        self.errors = errors
    }
}

nonisolated enum ExportArchiveError: Error, Equatable, Sendable, LocalizedError {
    case validationFailed([ArchiveValidationError])
    case storeError(StoreError)

    var errorDescription: String? {
        switch self {
        case .validationFailed(let errors):
            errors.first?.message ?? "Import archive is invalid."
        case .storeError(let error):
            error.errorDescription
        }
    }
}

nonisolated struct ImportSummary: Equatable, Sendable {
    let mode: ImportMode
    let insertedCount: Int
    let updatedCount: Int
    let skippedCount: Int
    let softDeletedCount: Int
}

/// Single exported record: `id`, `updatedAt`, and synced collection payload fields (ADR 0009).
/// Excludes `deletedAt`, `isDirty`, and `modifiedByDeviceID`.
nonisolated struct ExportRecord: Equatable, Sendable {
    let id: UUID
    let updatedAt: Date
    let payload: SyncRecordPayload

    private enum CodingKeys: String, CodingKey {
        case id
        case updatedAt
    }

    func encode(to encoder: Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(id, forKey: .id)
        try container.encode(updatedAt, forKey: .updatedAt)
        try payload.encode(to: encoder)
    }

    static func decode(collection: SyncCollection, from decoder: Decoder) throws -> ExportRecord {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        let id = try container.decode(UUID.self, forKey: .id)
        let updatedAt = try container.decode(Date.self, forKey: .updatedAt)
        let payload = try SyncRecordPayload.decode(collection: collection, from: decoder)
        return ExportRecord(id: id, updatedAt: updatedAt, payload: payload)
    }
}

/// Versioned `.habito.json` export archive (ADR 0009).
nonisolated struct HabitoExportArchive: Codable, Equatable, Sendable {
    static let expectedFormat = "habito-export"
    static let supportedSchemaVersion = 1

    let format: String
    let schemaVersion: Int
    let exportedAt: Date
    let appVersion: String
    let collections: [String: [ExportRecord]]

    private enum CodingKeys: String, CodingKey {
        case format
        case schemaVersion
        case exportedAt
        case appVersion
        case collections
    }

    private struct DynamicCodingKey: CodingKey {
        let stringValue: String
        var intValue: Int? { nil }

        init?(stringValue: String) {
            self.stringValue = stringValue
        }

        init?(intValue: Int) {
            nil
        }
    }

    init(
        format: String = Self.expectedFormat,
        schemaVersion: Int = Self.supportedSchemaVersion,
        exportedAt: Date,
        appVersion: String,
        collections: [String: [ExportRecord]]
    ) {
        self.format = format
        self.schemaVersion = schemaVersion
        self.exportedAt = exportedAt
        self.appVersion = appVersion
        self.collections = collections
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        let format = try container.decode(String.self, forKey: .format)
        let schemaVersion = try container.decode(Int.self, forKey: .schemaVersion)
        let exportedAt = try container.decode(Date.self, forKey: .exportedAt)
        let appVersion = try container.decode(String.self, forKey: .appVersion)

        let collectionsContainer = try container.nestedContainer(keyedBy: DynamicCodingKey.self, forKey: .collections)
        var decodedCollections: [String: [ExportRecord]] = [:]
        for key in collectionsContainer.allKeys {
            guard let collection = SyncCollection(rawValue: key.stringValue) else {
                throw DecodingError.dataCorruptedError(
                    forKey: key,
                    in: collectionsContainer,
                    debugDescription: "Unknown collection name."
                )
            }
            var arrayContainer = try collectionsContainer.nestedUnkeyedContainer(forKey: key)
            var records: [ExportRecord] = []
            while !arrayContainer.isAtEnd {
                let recordDecoder = try arrayContainer.superDecoder()
                records.append(try ExportRecord.decode(collection: collection, from: recordDecoder))
            }
            decodedCollections[key.stringValue] = records
        }

        self.format = format
        self.schemaVersion = schemaVersion
        self.exportedAt = exportedAt
        self.appVersion = appVersion
        self.collections = decodedCollections
    }

    func encode(to encoder: Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(format, forKey: .format)
        try container.encode(schemaVersion, forKey: .schemaVersion)
        try container.encode(exportedAt, forKey: .exportedAt)
        try container.encode(appVersion, forKey: .appVersion)

        var collectionsContainer = container.nestedContainer(keyedBy: DynamicCodingKey.self, forKey: .collections)
        for key in collections.keys.sorted() {
            guard let dynamicKey = DynamicCodingKey(stringValue: key),
                  let records = collections[key]
            else {
                continue
            }
            var arrayContainer = collectionsContainer.nestedUnkeyedContainer(forKey: dynamicKey)
            for record in records {
                try record.encode(to: arrayContainer.superEncoder())
            }
        }
    }

    func records(for collection: SyncCollection) -> [ExportRecord] {
        collections[collection.rawValue] ?? []
    }
}

/// Pure validation helper (nonisolated so tests/callers can validate off MainActor).
nonisolated enum ExportArchiveValidator {
    static func validateAndDecode(_ data: Data) -> Result<HabitoExportArchive, ArchiveValidationErrorList> {
        guard data.count <= ExportArchiveLimits.maxArchiveBytes else {
            return .failure(ArchiveValidationErrorList([
                ArchiveValidationError(
                    code: .payloadTooLarge,
                    message: "Archive exceeds maximum allowed size."
                )
            ]))
        }

        let rawObject: Any
        do {
            rawObject = try JSONSerialization.jsonObject(with: data, options: [])
        } catch {
            return .failure(ArchiveValidationErrorList([
                ArchiveValidationError(
                    code: .corruptJSON,
                    message: "Archive is not valid JSON."
                )
            ]))
        }

        guard let root = rawObject as? [String: Any] else {
            return .failure(ArchiveValidationErrorList([
                ArchiveValidationError(
                    code: .corruptJSON,
                    message: "Archive root must be a JSON object."
                )
            ]))
        }

        var errors: [ArchiveValidationError] = []

        // Header checks
        let format = root["format"] as? String
        if format != HabitoExportArchive.expectedFormat {
            errors.append(ArchiveValidationError(
                code: .invalidFormat,
                message: "Archive format must be \"habito-export\"."
            ))
        }

        let schemaVersion = integerValue(root["schemaVersion"])
        if schemaVersion != HabitoExportArchive.supportedSchemaVersion {
            errors.append(ArchiveValidationError(
                code: .unsupportedSchemaVersion,
                message: "Unsupported archive schema version."
            ))
        }

        var parsedExportedAt: Date?
        if let exportedAtString = root["exportedAt"] as? String,
           let parsed = SyncDateCodec.date(from: exportedAtString)
        {
            parsedExportedAt = parsed
        } else {
            errors.append(ArchiveValidationError(
                code: .invalidDate,
                message: "Archive exportedAt must be a valid ISO-8601 timestamp."
            ))
        }

        let appVersion = root["appVersion"] as? String
        if appVersion == nil || appVersion?.isEmpty == true {
            errors.append(ArchiveValidationError(
                code: .missingField,
                message: "Archive appVersion must be a non-empty string."
            ))
        }

        guard let rawCollections = root["collections"] as? [String: Any] else {
            errors.append(ArchiveValidationError(
                code: root["collections"] == nil ? .missingField : .invalidFieldType,
                message: "Archive collections must be a JSON object."
            ))
            return .failure(ArchiveValidationErrorList(errors))
        }

        let decoder = SyncDateCodec.makeDecoder()
        var decodedCollections: [String: [ExportRecord]] = [:]
        var totalRecords = 0

        for collectionName in rawCollections.keys.sorted() {
            guard let collection = SyncCollection(rawValue: collectionName) else {
                errors.append(ArchiveValidationError(
                    code: .unknownCollection,
                    collection: collectionName,
                    message: "Archive contains an unknown collection."
                ))
                continue
            }

            guard let rawArray = rawCollections[collectionName] as? [Any] else {
                errors.append(ArchiveValidationError(
                    code: .invalidFieldType,
                    collection: collectionName,
                    message: "Collection value must be an array of records."
                ))
                continue
            }

            if rawArray.count > ExportArchiveLimits.maxRecordsPerCollection {
                errors.append(ArchiveValidationError(
                    code: .tooManyRecords,
                    collection: collectionName,
                    message: "Collection exceeds maximum allowed record count."
                ))
                continue
            }

            totalRecords += rawArray.count
            if totalRecords > ExportArchiveLimits.maxTotalRecords {
                errors.append(ArchiveValidationError(
                    code: .tooManyRecords,
                    collection: collectionName,
                    message: "Archive exceeds maximum total record count."
                ))
                break
            }

            var seenIDs = Set<UUID>()
            var records: [ExportRecord] = []
            records.reserveCapacity(rawArray.count)

            for (index, item) in rawArray.enumerated() {
                guard let dict = item as? [String: Any] else {
                    errors.append(ArchiveValidationError(
                        code: .invalidFieldType,
                        collection: collectionName,
                        recordIndex: index,
                        message: "Record must be a JSON object."
                    ))
                    continue
                }

                guard let idString = dict["id"] as? String,
                      let id = UUID(uuidString: idString)
                else {
                    errors.append(ArchiveValidationError(
                        code: .invalidUUID,
                        collection: collectionName,
                        recordIndex: index,
                        message: "Record id must be a valid UUID."
                    ))
                    continue
                }

                if !seenIDs.insert(id).inserted {
                    errors.append(ArchiveValidationError(
                        code: .duplicateRecordID,
                        collection: collectionName,
                        recordIndex: index,
                        message: "Collection contains a duplicate record id."
                    ))
                    continue
                }

                guard let updatedAtString = dict["updatedAt"] as? String,
                      let updatedAt = SyncDateCodec.date(from: updatedAtString)
                else {
                    errors.append(ArchiveValidationError(
                        code: .invalidDate,
                        collection: collectionName,
                        recordIndex: index,
                        message: "Record updatedAt must be a valid ISO-8601 timestamp."
                    ))
                    continue
                }

                guard let recordData = try? JSONSerialization.data(withJSONObject: dict, options: []) else {
                    errors.append(ArchiveValidationError(
                        code: .invalidRecordData,
                        collection: collectionName,
                        recordIndex: index,
                        message: "Record could not be serialized for validation."
                    ))
                    continue
                }

                do {
                    let payload = try decodePayload(collection: collection, data: recordData, decoder: decoder)
                    if let payloadError = validatePayload(payload, collection: collectionName, index: index) {
                        errors.append(payloadError)
                        continue
                    }
                    records.append(ExportRecord(id: id, updatedAt: updatedAt, payload: payload))
                } catch {
                    errors.append(ArchiveValidationError(
                        code: .invalidRecordData,
                        collection: collectionName,
                        recordIndex: index,
                        message: "Record is missing required fields or has invalid field types."
                    ))
                }
            }

            decodedCollections[collectionName] = records
        }

        if !errors.isEmpty {
            return .failure(ArchiveValidationErrorList(errors))
        }

        guard let format,
              let schemaVersion,
              let parsedExportedAt,
              let appVersion
        else {
            return .failure(ArchiveValidationErrorList([
                ArchiveValidationError(
                    code: .missingField,
                    message: "Archive is missing required header fields."
                )
            ]))
        }

        return .success(
            HabitoExportArchive(
                format: format,
                schemaVersion: schemaVersion,
                exportedAt: parsedExportedAt,
                appVersion: appVersion,
                collections: decodedCollections
            )
        )
    }

    private static func integerValue(_ raw: Any?) -> Int? {
        guard let number = raw as? NSNumber else { return nil }
        // Exclude booleans, which bridge to NSNumber.
        if CFGetTypeID(number) == CFBooleanGetTypeID() {
            return nil
        }
        let doubleValue = number.doubleValue
        guard doubleValue.isFinite, floor(doubleValue) == doubleValue else { return nil }
        return number.intValue
    }

    private static func decodePayload(
        collection: SyncCollection,
        data: Data,
        decoder: JSONDecoder
    ) throws -> SyncRecordPayload {
        switch collection {
        case .habitGroups:
            .habitGroup(try decoder.decode(HabitGroupPayload.self, from: data))
        case .habits:
            .habit(try decoder.decode(HabitPayload.self, from: data))
        case .routineSteps:
            .routineStep(try decoder.decode(RoutineStepPayload.self, from: data))
        case .habitCheckIns:
            .habitCheckIn(try decoder.decode(HabitCheckInPayload.self, from: data))
        case .routineStepCheckIns:
            .routineStepCheckIn(try decoder.decode(RoutineStepCheckInPayload.self, from: data))
        case .customFoods:
            .customFood(try decoder.decode(CustomFoodPayload.self, from: data))
        case .foodEntries:
            .foodEntry(try decoder.decode(FoodEntryPayload.self, from: data))
        case .foodGoals:
            .foodGoal(try decoder.decode(FoodGoalPayload.self, from: data))
        case .bodyMetrics:
            .bodyMetric(try decoder.decode(BodyMetricPayload.self, from: data))
        case .bodyGoals:
            .bodyGoal(try decoder.decode(BodyGoalPayload.self, from: data))
        case .workouts:
            .workout(try decoder.decode(WorkoutPayload.self, from: data))
        case .cycleDays:
            .cycleDay(try decoder.decode(CycleDayPayload.self, from: data))
        case .medications:
            .medication(try decoder.decode(MedicationPayload.self, from: data))
        case .medicationDoses:
            .medicationDose(try decoder.decode(MedicationDosePayload.self, from: data))
        case .journalEntries:
            .journalEntry(try decoder.decode(JournalEntryPayload.self, from: data))
        case .journalTags:
            .journalTag(try decoder.decode(JournalTagPayload.self, from: data))
        }
    }

    private static func validatePayload(
        _ payload: SyncRecordPayload,
        collection: String,
        index: Int
    ) -> ArchiveValidationError? {
        do {
            switch payload {
            case .habitGroup(let group):
                _ = try HabitValidator.validateGroupName(group.name)
            case .habit(let habit):
                _ = try HabitValidator.validateHabitName(habit.name)
                _ = try HabitValidator.validateIcon(habit.iconName)
                _ = try HabitValidator.validateColor(habit.colorName)
                guard let kind = HabitKind(rawValue: habit.kindRaw) else {
                    throw ValidationError.invalidHabitKind
                }
                guard HabitScheduleKind(rawValue: habit.scheduleRaw) != nil else {
                    throw ValidationError.invalidWeekday
                }
                let schedule = HabitSchedule.from(
                    rawKind: habit.scheduleRaw,
                    weekdays: habit.weekdays,
                    timesPerWeek: habit.timesPerWeek
                )
                _ = try HabitValidator.validateSchedule(schedule)
                if kind == .quantity {
                    _ = try HabitValidator.validateQuantity(
                        target: habit.quantityTarget,
                        unit: habit.quantityUnit,
                        increment: habit.quantityIncrement
                    )
                }
            case .routineStep(let step):
                _ = try HabitValidator.validateStepTitle(step.title)
            case .habitCheckIn(let checkIn):
                guard DayKey(rawValue: checkIn.dayKey) != nil else {
                    throw ValidationError.invalidDayKey
                }
                guard CheckInState(rawValue: checkIn.stateRaw) != nil else {
                    throw ValidationError.invalidQuitState
                }
                if let value = checkIn.value, (!value.isFinite || value < 0) {
                    throw ValidationError.invalidQuantityValue
                }
                _ = try HabitValidator.validateNote(checkIn.note)
            case .routineStepCheckIn(let stepCheckIn):
                guard DayKey(rawValue: stepCheckIn.dayKey) != nil else {
                    throw ValidationError.invalidDayKey
                }
            case .customFood(let food):
                _ = try food.validated()
            case .foodEntry(let entry):
                _ = try entry.validated()
            case .foodGoal(let goal):
                _ = try goal.validated()
            case .bodyMetric(let metric):
                _ = try metric.validated()
            case .bodyGoal(let goal):
                _ = try goal.validated()
            case .workout(let workout):
                _ = try workout.validated()
            case .cycleDay(let cycleDay):
                _ = try cycleDay.validated()
            case .medication(let medication):
                _ = try medication.validated()
            case .medicationDose(let dose):
                _ = try dose.validated()
            case .journalEntry(let entry):
                _ = try entry.validated()
            case .journalTag(let tag):
                _ = try tag.validated()
            }
            return nil
        } catch let error as ValidationError {
            return ArchiveValidationError(
                code: .invalidRecordData,
                collection: collection,
                recordIndex: index,
                message: error.errorDescription ?? "Record field validation failed."
            )
        } catch let error as DietValidationError {
            return ArchiveValidationError(
                code: .invalidRecordData,
                collection: collection,
                recordIndex: index,
                message: error.errorDescription ?? "Record field validation failed."
            )
        } catch let error as DietPayloadError {
            return ArchiveValidationError(
                code: .invalidRecordData,
                collection: collection,
                recordIndex: index,
                message: error.errorDescription ?? "Record field validation failed."
            )
        } catch let error as BodyValidationError {
            return ArchiveValidationError(
                code: .invalidRecordData,
                collection: collection,
                recordIndex: index,
                message: error.errorDescription ?? "Record field validation failed."
            )
        } catch let error as WorkoutValidationError {
            return ArchiveValidationError(
                code: .invalidRecordData,
                collection: collection,
                recordIndex: index,
                message: error.errorDescription ?? "Record field validation failed."
            )
        } catch let error as CycleValidationError {
            return ArchiveValidationError(
                code: .invalidRecordData,
                collection: collection,
                recordIndex: index,
                message: error.errorDescription ?? "Record field validation failed."
            )
        } catch let error as BodyPayloadError {
            return ArchiveValidationError(
                code: .invalidRecordData,
                collection: collection,
                recordIndex: index,
                message: error.errorDescription ?? "Record field validation failed."
            )
        } catch let error as Inc6PayloadError {
            return ArchiveValidationError(
                code: .invalidRecordData,
                collection: collection,
                recordIndex: index,
                message: error.errorDescription ?? "Record field validation failed."
            )
        } catch {
            return ArchiveValidationError(
                code: .invalidRecordData,
                collection: collection,
                recordIndex: index,
                message: "Record field validation failed."
            )
        }
    }
}

/// Exports active SwiftData records to `.habito.json` and imports validated archives with Merge or Replace semantics.
enum ExportArchiveService {
    static let fileExtension = "habito.json"

    static func exportArchive(
        from context: ModelContext,
        appVersion: String,
        now: Date
    ) throws -> HabitoExportArchive {
        let groups = try context.fetch(
            FetchDescriptor<HabitGroup>(predicate: #Predicate { $0.deletedAt == nil })
        )
        let habits = try context.fetch(
            FetchDescriptor<Habit>(predicate: #Predicate { $0.deletedAt == nil })
        )
        let steps = try context.fetch(
            FetchDescriptor<RoutineStep>(predicate: #Predicate { $0.deletedAt == nil })
        )
        let checkIns = try context.fetch(
            FetchDescriptor<HabitCheckIn>(predicate: #Predicate { $0.deletedAt == nil })
        )
        let stepCheckIns = try context.fetch(
            FetchDescriptor<RoutineStepCheckIn>(predicate: #Predicate { $0.deletedAt == nil })
        )
        let customFoods = try context.fetch(
            FetchDescriptor<CustomFood>(predicate: #Predicate { $0.deletedAt == nil })
        )
        let foodEntries = try context.fetch(
            FetchDescriptor<FoodEntry>(predicate: #Predicate { $0.deletedAt == nil })
        )
        let foodGoals = try context.fetch(
            FetchDescriptor<FoodGoal>(predicate: #Predicate { $0.deletedAt == nil })
        )
        let bodyMetrics = try context.fetch(
            FetchDescriptor<BodyMetric>(predicate: #Predicate { $0.deletedAt == nil })
        )
        let bodyGoals = try context.fetch(
            FetchDescriptor<BodyGoal>(predicate: #Predicate { $0.deletedAt == nil })
        )
        let workouts = try context.fetch(
            FetchDescriptor<Workout>(predicate: #Predicate { $0.deletedAt == nil })
        )
        let cycleDays = try context.fetch(
            FetchDescriptor<CycleDay>(predicate: #Predicate { $0.deletedAt == nil })
        )
        let medications = try context.fetch(
            FetchDescriptor<Medication>(predicate: #Predicate { $0.deletedAt == nil })
        )
        let medicationDoses = try context.fetch(
            FetchDescriptor<MedicationDose>(predicate: #Predicate { $0.deletedAt == nil })
        )
        let journalEntries = try context.fetch(
            FetchDescriptor<JournalEntry>(predicate: #Predicate { $0.deletedAt == nil })
        )
        let journalTags = try context.fetch(
            FetchDescriptor<JournalTag>(predicate: #Predicate { $0.deletedAt == nil })
        )

        let byID: (ExportRecord, ExportRecord) -> Bool = {
            $0.id.uuidString.lowercased() < $1.id.uuidString.lowercased()
        }

        let collections: [String: [ExportRecord]] = [
            SyncCollection.habitGroups.rawValue: groups
                .map { ExportRecord(id: $0.id, updatedAt: $0.updatedAt, payload: .habitGroup(HabitGroupPayload(model: $0))) }
                .sorted(by: byID),
            SyncCollection.habits.rawValue: habits
                .map { ExportRecord(id: $0.id, updatedAt: $0.updatedAt, payload: .habit(HabitPayload(model: $0))) }
                .sorted(by: byID),
            SyncCollection.routineSteps.rawValue: steps
                .map { ExportRecord(id: $0.id, updatedAt: $0.updatedAt, payload: .routineStep(RoutineStepPayload(model: $0))) }
                .sorted(by: byID),
            SyncCollection.habitCheckIns.rawValue: checkIns
                .map { ExportRecord(id: $0.id, updatedAt: $0.updatedAt, payload: .habitCheckIn(HabitCheckInPayload(model: $0))) }
                .sorted(by: byID),
            SyncCollection.routineStepCheckIns.rawValue: stepCheckIns
                .map { ExportRecord(id: $0.id, updatedAt: $0.updatedAt, payload: .routineStepCheckIn(RoutineStepCheckInPayload(model: $0))) }
                .sorted(by: byID),
            SyncCollection.customFoods.rawValue: customFoods
                .map { ExportRecord(id: $0.id, updatedAt: $0.updatedAt, payload: .customFood(CustomFoodPayload(model: $0))) }
                .sorted(by: byID),
            SyncCollection.foodEntries.rawValue: foodEntries
                .map { ExportRecord(id: $0.id, updatedAt: $0.updatedAt, payload: .foodEntry(FoodEntryPayload(model: $0))) }
                .sorted(by: byID),
            SyncCollection.foodGoals.rawValue: foodGoals
                .map { ExportRecord(id: $0.id, updatedAt: $0.updatedAt, payload: .foodGoal(FoodGoalPayload(model: $0))) }
                .sorted(by: byID),
            SyncCollection.bodyMetrics.rawValue: bodyMetrics
                .map { ExportRecord(id: $0.id, updatedAt: $0.updatedAt, payload: .bodyMetric(BodyMetricPayload(model: $0))) }
                .sorted(by: byID),
            SyncCollection.bodyGoals.rawValue: bodyGoals
                .map { ExportRecord(id: $0.id, updatedAt: $0.updatedAt, payload: .bodyGoal(BodyGoalPayload(model: $0))) }
                .sorted(by: byID),
            SyncCollection.workouts.rawValue: workouts
                .map { ExportRecord(id: $0.id, updatedAt: $0.updatedAt, payload: .workout(WorkoutPayload(model: $0))) }
                .sorted(by: byID),
            SyncCollection.cycleDays.rawValue: cycleDays
                .map { ExportRecord(id: $0.id, updatedAt: $0.updatedAt, payload: .cycleDay(CycleDayPayload(model: $0))) }
                .sorted(by: byID),
            SyncCollection.medications.rawValue: medications
                .map { ExportRecord(id: $0.id, updatedAt: $0.updatedAt, payload: .medication(MedicationPayload(model: $0))) }
                .sorted(by: byID),
            SyncCollection.medicationDoses.rawValue: medicationDoses
                .map { ExportRecord(id: $0.id, updatedAt: $0.updatedAt, payload: .medicationDose(MedicationDosePayload(model: $0))) }
                .sorted(by: byID),
            SyncCollection.journalEntries.rawValue: journalEntries
                .map { ExportRecord(id: $0.id, updatedAt: $0.updatedAt, payload: .journalEntry(JournalEntryPayload(model: $0))) }
                .sorted(by: byID),
            SyncCollection.journalTags.rawValue: journalTags
                .map { ExportRecord(id: $0.id, updatedAt: $0.updatedAt, payload: .journalTag(JournalTagPayload(model: $0))) }
                .sorted(by: byID),
        ]

        return HabitoExportArchive(
            format: HabitoExportArchive.expectedFormat,
            schemaVersion: HabitoExportArchive.supportedSchemaVersion,
            exportedAt: now,
            appVersion: appVersion,
            collections: collections
        )
    }

    nonisolated static func encode(_ archive: HabitoExportArchive) throws -> Data {
        try SyncDateCodec.makeEncoder().encode(archive)
    }

    static func exportData(
        from context: ModelContext,
        appVersion: String,
        now: Date
    ) throws -> Data {
        let archive = try exportArchive(from: context, appVersion: appVersion, now: now)
        return try encode(archive)
    }

    nonisolated static func validateAndDecode(_ data: Data) -> Result<HabitoExportArchive, ArchiveValidationErrorList> {
        ExportArchiveValidator.validateAndDecode(data)
    }

    @discardableResult
    static func importArchive(
        data: Data,
        mode: ImportMode,
        into context: ModelContext,
        deviceID: String,
        now: Date
    ) throws -> ImportSummary {
        switch validateAndDecode(data) {
        case .failure(let failure):
            throw ExportArchiveError.validationFailed(failure.errors)
        case .success(let archive):
            return try apply(archive, mode: mode, into: context, deviceID: deviceID, now: now)
        }
    }

    @discardableResult
    static func apply(
        _ archive: HabitoExportArchive,
        mode: ImportMode,
        into context: ModelContext,
        deviceID: String,
        now: Date
    ) throws -> ImportSummary {
        var inserted = 0
        var updated = 0
        var skipped = 0
        var softDeleted = 0

        let existingGroups = Dictionary(
            uniqueKeysWithValues: (try context.fetch(FetchDescriptor<HabitGroup>())).map { ($0.id, $0) }
        )
        let existingHabits = Dictionary(
            uniqueKeysWithValues: (try context.fetch(FetchDescriptor<Habit>())).map { ($0.id, $0) }
        )
        let existingSteps = Dictionary(
            uniqueKeysWithValues: (try context.fetch(FetchDescriptor<RoutineStep>())).map { ($0.id, $0) }
        )
        let existingCheckIns = Dictionary(
            uniqueKeysWithValues: (try context.fetch(FetchDescriptor<HabitCheckIn>())).map { ($0.id, $0) }
        )
        let existingStepCheckIns = Dictionary(
            uniqueKeysWithValues: (try context.fetch(FetchDescriptor<RoutineStepCheckIn>())).map { ($0.id, $0) }
        )
        let existingCustomFoods = Dictionary(
            uniqueKeysWithValues: (try context.fetch(FetchDescriptor<CustomFood>())).map { ($0.id, $0) }
        )
        let existingFoodEntries = Dictionary(
            uniqueKeysWithValues: (try context.fetch(FetchDescriptor<FoodEntry>())).map { ($0.id, $0) }
        )
        let existingFoodGoals = Dictionary(
            uniqueKeysWithValues: (try context.fetch(FetchDescriptor<FoodGoal>())).map { ($0.id, $0) }
        )
        let existingBodyMetrics = Dictionary(
            uniqueKeysWithValues: (try context.fetch(FetchDescriptor<BodyMetric>())).map { ($0.id, $0) }
        )
        let existingBodyGoals = Dictionary(
            uniqueKeysWithValues: (try context.fetch(FetchDescriptor<BodyGoal>())).map { ($0.id, $0) }
        )
        let existingWorkouts = Dictionary(
            uniqueKeysWithValues: (try context.fetch(FetchDescriptor<Workout>())).map { ($0.id, $0) }
        )
        let existingCycleDays = Dictionary(
            uniqueKeysWithValues: (try context.fetch(FetchDescriptor<CycleDay>())).map { ($0.id, $0) }
        )
        let existingMedications = Dictionary(
            uniqueKeysWithValues: (try context.fetch(FetchDescriptor<Medication>())).map { ($0.id, $0) }
        )
        let existingMedicationDoses = Dictionary(
            uniqueKeysWithValues: (try context.fetch(FetchDescriptor<MedicationDose>())).map { ($0.id, $0) }
        )
        let existingJournalEntries = Dictionary(
            uniqueKeysWithValues: (try context.fetch(FetchDescriptor<JournalEntry>())).map { ($0.id, $0) }
        )
        let existingJournalTags = Dictionary(
            uniqueKeysWithValues: (try context.fetch(FetchDescriptor<JournalTag>())).map { ($0.id, $0) }
        )

        if mode == .replace {
            let groupIDs = Set(archive.records(for: .habitGroups).map(\.id))
            let habitIDs = Set(archive.records(for: .habits).map(\.id))
            let stepIDs = Set(archive.records(for: .routineSteps).map(\.id))
            let checkInIDs = Set(archive.records(for: .habitCheckIns).map(\.id))
            let stepCheckInIDs = Set(archive.records(for: .routineStepCheckIns).map(\.id))
            let customFoodIDs = Set(archive.records(for: .customFoods).map(\.id))
            let foodEntryIDs = Set(archive.records(for: .foodEntries).map(\.id))
            let foodGoalIDs = Set(archive.records(for: .foodGoals).map(\.id))
            let bodyMetricIDs = Set(archive.records(for: .bodyMetrics).map(\.id))
            let bodyGoalIDs = Set(archive.records(for: .bodyGoals).map(\.id))
            let workoutIDs = Set(archive.records(for: .workouts).map(\.id))
            let cycleDayIDs = Set(archive.records(for: .cycleDays).map(\.id))
            let medicationIDs = Set(archive.records(for: .medications).map(\.id))
            let medicationDoseIDs = Set(archive.records(for: .medicationDoses).map(\.id))
            let journalEntryIDs = Set(archive.records(for: .journalEntries).map(\.id))
            let journalTagIDs = Set(archive.records(for: .journalTags).map(\.id))

            softDeleted += softDeleteMissingActive(existingGroups, keeping: groupIDs, at: now, deviceID: deviceID)
            softDeleted += softDeleteMissingActive(existingHabits, keeping: habitIDs, at: now, deviceID: deviceID)
            softDeleted += softDeleteMissingActive(existingSteps, keeping: stepIDs, at: now, deviceID: deviceID)
            softDeleted += softDeleteMissingActive(existingCheckIns, keeping: checkInIDs, at: now, deviceID: deviceID)
            softDeleted += softDeleteMissingActive(existingStepCheckIns, keeping: stepCheckInIDs, at: now, deviceID: deviceID)
            softDeleted += softDeleteMissingActive(existingCustomFoods, keeping: customFoodIDs, at: now, deviceID: deviceID)
            softDeleted += softDeleteMissingActive(existingFoodEntries, keeping: foodEntryIDs, at: now, deviceID: deviceID)
            softDeleted += softDeleteMissingActive(existingFoodGoals, keeping: foodGoalIDs, at: now, deviceID: deviceID)
            softDeleted += softDeleteMissingActive(existingBodyMetrics, keeping: bodyMetricIDs, at: now, deviceID: deviceID)
            softDeleted += softDeleteMissingActive(existingBodyGoals, keeping: bodyGoalIDs, at: now, deviceID: deviceID)
            softDeleted += softDeleteMissingActive(existingWorkouts, keeping: workoutIDs, at: now, deviceID: deviceID)
            softDeleted += softDeleteMissingActive(existingCycleDays, keeping: cycleDayIDs, at: now, deviceID: deviceID)
            softDeleted += softDeleteMissingActive(existingMedications, keeping: medicationIDs, at: now, deviceID: deviceID)
            softDeleted += softDeleteMissingActive(existingMedicationDoses, keeping: medicationDoseIDs, at: now, deviceID: deviceID)
            softDeleted += softDeleteMissingActive(existingJournalEntries, keeping: journalEntryIDs, at: now, deviceID: deviceID)
            softDeleted += softDeleteMissingActive(existingJournalTags, keeping: journalTagIDs, at: now, deviceID: deviceID)
        }

        // Apply in dependency order: groups -> habits -> steps -> check-ins -> step check-ins -> diet/body/cycle/medication/journal records.
        do {
            for record in archive.records(for: .habitGroups) {
                guard case .habitGroup(let payload) = record.payload else { continue }
                if let existing = existingGroups[record.id] {
                    if mode == .replace || record.updatedAt > existing.updatedAt {
                        payload.apply(to: existing, updatedAt: record.updatedAt, deletedAt: nil, isDirty: true, modifiedByDeviceID: deviceID)
                        updated += 1
                    } else {
                        skipped += 1
                    }
                } else {
                    context.insert(payload.toModel(id: record.id, updatedAt: record.updatedAt, deletedAt: nil, isDirty: true, modifiedByDeviceID: deviceID))
                    inserted += 1
                }
            }

            for record in archive.records(for: .habits) {
                guard case .habit(let payload) = record.payload else { continue }
                if let existing = existingHabits[record.id] {
                    if mode == .replace || record.updatedAt > existing.updatedAt {
                        payload.apply(to: existing, updatedAt: record.updatedAt, deletedAt: nil, isDirty: true, modifiedByDeviceID: deviceID)
                        updated += 1
                    } else {
                        skipped += 1
                    }
                } else {
                    context.insert(payload.toModel(id: record.id, updatedAt: record.updatedAt, deletedAt: nil, isDirty: true, modifiedByDeviceID: deviceID))
                    inserted += 1
                }
            }

            for record in archive.records(for: .routineSteps) {
                guard case .routineStep(let payload) = record.payload else { continue }
                if let existing = existingSteps[record.id] {
                    if mode == .replace || record.updatedAt > existing.updatedAt {
                        payload.apply(to: existing, updatedAt: record.updatedAt, deletedAt: nil, isDirty: true, modifiedByDeviceID: deviceID)
                        updated += 1
                    } else {
                        skipped += 1
                    }
                } else {
                    context.insert(payload.toModel(id: record.id, updatedAt: record.updatedAt, deletedAt: nil, isDirty: true, modifiedByDeviceID: deviceID))
                    inserted += 1
                }
            }

            for record in archive.records(for: .habitCheckIns) {
                guard case .habitCheckIn(let payload) = record.payload else { continue }
                if let existing = existingCheckIns[record.id] {
                    if mode == .replace || record.updatedAt > existing.updatedAt {
                        payload.apply(to: existing, updatedAt: record.updatedAt, deletedAt: nil, isDirty: true, modifiedByDeviceID: deviceID)
                        updated += 1
                    } else {
                        skipped += 1
                    }
                } else {
                    context.insert(payload.toModel(id: record.id, updatedAt: record.updatedAt, deletedAt: nil, isDirty: true, modifiedByDeviceID: deviceID))
                    inserted += 1
                }
            }

            for record in archive.records(for: .routineStepCheckIns) {
                guard case .routineStepCheckIn(let payload) = record.payload else { continue }
                if let existing = existingStepCheckIns[record.id] {
                    if mode == .replace || record.updatedAt > existing.updatedAt {
                        payload.apply(to: existing, updatedAt: record.updatedAt, deletedAt: nil, isDirty: true, modifiedByDeviceID: deviceID)
                        updated += 1
                    } else {
                        skipped += 1
                    }
                } else {
                    context.insert(payload.toModel(id: record.id, updatedAt: record.updatedAt, deletedAt: nil, isDirty: true, modifiedByDeviceID: deviceID))
                    inserted += 1
                }
            }

            for record in archive.records(for: .customFoods) {
                guard case .customFood(let rawPayload) = record.payload else { continue }
                let payload = try rawPayload.validated()
                if let existing = existingCustomFoods[record.id] {
                    if mode == .replace || record.updatedAt > existing.updatedAt {
                        payload.apply(to: existing, updatedAt: record.updatedAt, deletedAt: nil, isDirty: true, modifiedByDeviceID: deviceID)
                        updated += 1
                    } else {
                        skipped += 1
                    }
                } else {
                    context.insert(payload.toModel(id: record.id, updatedAt: record.updatedAt, deletedAt: nil, isDirty: true, modifiedByDeviceID: deviceID))
                    inserted += 1
                }
            }

            for record in archive.records(for: .foodEntries) {
                guard case .foodEntry(let rawPayload) = record.payload else { continue }
                let payload = try rawPayload.validated()
                if let existing = existingFoodEntries[record.id] {
                    if mode == .replace || record.updatedAt > existing.updatedAt {
                        payload.apply(to: existing, updatedAt: record.updatedAt, deletedAt: nil, isDirty: true, modifiedByDeviceID: deviceID)
                        updated += 1
                    } else {
                        skipped += 1
                    }
                } else {
                    context.insert(payload.toModel(id: record.id, updatedAt: record.updatedAt, deletedAt: nil, isDirty: true, modifiedByDeviceID: deviceID))
                    inserted += 1
                }
            }

            for record in archive.records(for: .foodGoals) {
                guard case .foodGoal(let rawPayload) = record.payload else { continue }
                let payload = try rawPayload.validated()
                if let existing = existingFoodGoals[record.id] {
                    if mode == .replace || record.updatedAt > existing.updatedAt {
                        payload.apply(to: existing, updatedAt: record.updatedAt, deletedAt: nil, isDirty: true, modifiedByDeviceID: deviceID)
                        updated += 1
                    } else {
                        skipped += 1
                    }
                } else {
                    context.insert(payload.toModel(id: record.id, updatedAt: record.updatedAt, deletedAt: nil, isDirty: true, modifiedByDeviceID: deviceID))
                    inserted += 1
                }
            }

            for record in archive.records(for: .bodyMetrics) {
                guard case .bodyMetric(let rawPayload) = record.payload else { continue }
                let payload = try rawPayload.validated()
                if let existing = existingBodyMetrics[record.id] {
                    if mode == .replace || record.updatedAt > existing.updatedAt {
                        payload.apply(to: existing, updatedAt: record.updatedAt, deletedAt: nil, isDirty: true, modifiedByDeviceID: deviceID)
                        updated += 1
                    } else {
                        skipped += 1
                    }
                } else {
                    context.insert(payload.toModel(id: record.id, updatedAt: record.updatedAt, deletedAt: nil, isDirty: true, modifiedByDeviceID: deviceID))
                    inserted += 1
                }
            }

            for record in archive.records(for: .bodyGoals) {
                guard case .bodyGoal(let rawPayload) = record.payload else { continue }
                let payload = try rawPayload.validated()
                if let existing = existingBodyGoals[record.id] {
                    if mode == .replace || record.updatedAt > existing.updatedAt {
                        payload.apply(to: existing, updatedAt: record.updatedAt, deletedAt: nil, isDirty: true, modifiedByDeviceID: deviceID)
                        updated += 1
                    } else {
                        skipped += 1
                    }
                } else {
                    context.insert(payload.toModel(id: record.id, updatedAt: record.updatedAt, deletedAt: nil, isDirty: true, modifiedByDeviceID: deviceID))
                    inserted += 1
                }
            }

            for record in archive.records(for: .workouts) {
                guard case .workout(let rawPayload) = record.payload else { continue }
                let payload = try rawPayload.validated()
                if let existing = existingWorkouts[record.id] {
                    if mode == .replace || record.updatedAt > existing.updatedAt {
                        payload.apply(to: existing, updatedAt: record.updatedAt, deletedAt: nil, isDirty: true, modifiedByDeviceID: deviceID)
                        updated += 1
                    } else {
                        skipped += 1
                    }
                } else {
                    context.insert(payload.toModel(id: record.id, updatedAt: record.updatedAt, deletedAt: nil, isDirty: true, modifiedByDeviceID: deviceID))
                    inserted += 1
                }
            }

            for record in archive.records(for: .cycleDays) {
                guard case .cycleDay(let rawPayload) = record.payload else { continue }
                let payload = try rawPayload.validated()
                if let existing = existingCycleDays[record.id] {
                    if mode == .replace || record.updatedAt > existing.updatedAt {
                        payload.apply(to: existing, updatedAt: record.updatedAt, deletedAt: nil, isDirty: true, modifiedByDeviceID: deviceID)
                        updated += 1
                    } else {
                        skipped += 1
                    }
                } else {
                    context.insert(payload.toModel(id: record.id, updatedAt: record.updatedAt, deletedAt: nil, isDirty: true, modifiedByDeviceID: deviceID))
                    inserted += 1
                }
            }

            for record in archive.records(for: .medications) {
                guard case .medication(let rawPayload) = record.payload else { continue }
                let payload = try rawPayload.validated()
                if let existing = existingMedications[record.id] {
                    if mode == .replace || record.updatedAt > existing.updatedAt {
                        payload.apply(to: existing, updatedAt: record.updatedAt, deletedAt: nil, isDirty: true, modifiedByDeviceID: deviceID)
                        updated += 1
                    } else {
                        skipped += 1
                    }
                } else {
                    context.insert(payload.toModel(id: record.id, updatedAt: record.updatedAt, deletedAt: nil, isDirty: true, modifiedByDeviceID: deviceID))
                    inserted += 1
                }
            }

            for record in archive.records(for: .medicationDoses) {
                guard case .medicationDose(let rawPayload) = record.payload else { continue }
                let payload = try rawPayload.validated()
                if let existing = existingMedicationDoses[record.id] {
                    if mode == .replace || record.updatedAt > existing.updatedAt {
                        payload.apply(to: existing, updatedAt: record.updatedAt, deletedAt: nil, isDirty: true, modifiedByDeviceID: deviceID)
                        updated += 1
                    } else {
                        skipped += 1
                    }
                } else {
                    context.insert(payload.toModel(id: record.id, updatedAt: record.updatedAt, deletedAt: nil, isDirty: true, modifiedByDeviceID: deviceID))
                    inserted += 1
                }
            }

            for record in archive.records(for: .journalEntries) {
                guard case .journalEntry(let rawPayload) = record.payload else { continue }
                let payload = try rawPayload.validated()
                if let existing = existingJournalEntries[record.id] {
                    if mode == .replace || record.updatedAt > existing.updatedAt {
                        payload.apply(to: existing, updatedAt: record.updatedAt, deletedAt: nil, isDirty: true, modifiedByDeviceID: deviceID)
                        updated += 1
                    } else {
                        skipped += 1
                    }
                } else {
                    context.insert(payload.toModel(id: record.id, updatedAt: record.updatedAt, deletedAt: nil, isDirty: true, modifiedByDeviceID: deviceID))
                    inserted += 1
                }
            }

            for record in archive.records(for: .journalTags) {
                guard case .journalTag(let rawPayload) = record.payload else { continue }
                let payload = try rawPayload.validated()
                if let existing = existingJournalTags[record.id] {
                    if mode == .replace || record.updatedAt > existing.updatedAt {
                        payload.apply(to: existing, updatedAt: record.updatedAt, deletedAt: nil, isDirty: true, modifiedByDeviceID: deviceID)
                        updated += 1
                    } else {
                        skipped += 1
                    }
                } else {
                    context.insert(payload.toModel(id: record.id, updatedAt: record.updatedAt, deletedAt: nil, isDirty: true, modifiedByDeviceID: deviceID))
                    inserted += 1
                }
            }

            try StoreHelpers.saveOrRollback(context)
        } catch let error as StoreError {
            throw ExportArchiveError.storeError(error)
        } catch {
            context.rollback()
            throw error
        }

        return ImportSummary(
            mode: mode,
            insertedCount: inserted,
            updatedCount: updated,
            skippedCount: skipped,
            softDeletedCount: softDeleted
        )
    }

    private static func softDeleteMissingActive<T: SyncRecord>(
        _ existing: [UUID: T],
        keeping incomingIDs: Set<UUID>,
        at now: Date,
        deviceID: String
    ) -> Int {
        var count = 0
        for (id, record) in existing where record.deletedAt == nil && !incomingIDs.contains(id) {
            StoreHelpers.softDelete(record, at: now, deviceID: deviceID)
            count += 1
        }
        return count
    }
}
