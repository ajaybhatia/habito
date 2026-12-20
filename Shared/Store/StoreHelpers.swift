import Foundation
import SwiftData

enum StoreHelpers {
    static func requireActiveHabit(id: UUID, in context: ModelContext) throws -> Habit {
        var descriptor = FetchDescriptor<Habit>(
            predicate: #Predicate { $0.id == id && $0.deletedAt == nil }
        )
        descriptor.fetchLimit = 1
        guard let habit = try context.fetch(descriptor).first else {
            throw StoreError.notFound
        }
        return habit
    }

    static func requireActiveStep(id: UUID, in context: ModelContext) throws -> RoutineStep {
        var descriptor = FetchDescriptor<RoutineStep>(
            predicate: #Predicate { $0.id == id && $0.deletedAt == nil }
        )
        descriptor.fetchLimit = 1
        guard let step = try context.fetch(descriptor).first else {
            throw StoreError.notFound
        }
        return step
    }

    static func stamp(_ record: any SyncRecord, at now: Date, deviceID: String) {
        record.updatedAt = now
        record.isDirty = true
        record.modifiedByDeviceID = deviceID
    }

    static func softDelete(_ record: any SyncRecord, at now: Date, deviceID: String) {
        record.deletedAt = now
        stamp(record, at: now, deviceID: deviceID)
    }

    static func saveOrRollback(_ context: ModelContext) throws {
        do {
            try context.save()
        } catch {
            context.rollback()
            throw StoreError.saveFailed
        }
    }
}
