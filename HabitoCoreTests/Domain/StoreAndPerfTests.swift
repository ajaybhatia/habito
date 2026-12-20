import Foundation
import SwiftData
import Testing

private nonisolated final class RecordingFileManager: FileManager, @unchecked Sendable {
    var recordedProtections: [String: FileProtectionType] = [:]

    override func setAttributes(_ attributes: [FileAttributeKey: Any], ofItemAtPath path: String) throws {
        if let protection = attributes[.protectionKey] as? FileProtectionType {
            recordedProtections[path] = protection
        }
        try super.setAttributes(attributes, ofItemAtPath: path)
    }
}

struct StoreAndPerfTests {
    @Test func appliesCompleteUntilFirstUserAuthenticationProtectionToStoreFiles() throws {
        let dir = FileManager.default.temporaryDirectory
            .appendingPathComponent("habito-protect-\(UUID().uuidString)", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: dir) }
        let storeURL = dir.appendingPathComponent("Habito.store")
        let recordingFM = RecordingFileManager()

        let result = try HabitoStore.makeContainer(
            appGroupID: "group.test.protect",
            storeURL: storeURL,
            fileManager: recordingFM
        )
        let repo = HabitRepository(context: result.container.mainContext, deviceID: "dev-1")
        try repo.createHabit(HabitDraft(name: "Protected", kind: .binary))

        let dirPath = dir.path(percentEncoded: false)
        let storePath = storeURL.path(percentEncoded: false)
        #expect(recordingFM.recordedProtections[dirPath] == .completeUntilFirstUserAuthentication)
        #expect(recordingFM.recordedProtections[storePath] == .completeUntilFirstUserAuthentication)

        // On real iOS devices the filesystem also persists protectionKey; verify when present.
        let fileAttrs = try FileManager.default.attributesOfItem(atPath: storePath)
        if let persisted = fileAttrs[.protectionKey] as? FileProtectionType {
            #expect(persisted == .completeUntilFirstUserAuthentication)
        }
    }

    @Test func todayDateScopedQueryMeetsPerformanceBudgetAtScale() throws {
        let store = try HabitoStore.makeContainer(appGroupID: "group.test.perf", inMemory: true)
        let seedCtx = store.container.mainContext
        let now = Date(timeIntervalSince1970: 1_797_700_000)
        let calendar = DayKey.isoCalendar(timeZone: TimeZone(identifier: "UTC")!)
        let today = DayKey.dayKey(for: now, calendar: calendar)
        let clock = StaticPerfClock(now)

        #if DEBUG
        try HabitoPerfSeeder.seedIfRequested(
            arguments: [HabitoPerfSeeder.seedFlag],
            in: seedCtx,
            deviceID: "perf-dev",
            habitCount: 100,
            checkInCount: 10_000,
            clock: clock,
            calendar: calendar
        )
        #endif

        // Query on a fresh context over the populated store, matching app launch reads.
        let readCtx = ModelContext(store.container)
        #expect(try readCtx.fetchCount(FetchDescriptor<Habit>()) == 100)
        #expect(try readCtx.fetchCount(FetchDescriptor<HabitCheckIn>()) == 10_000)

        let service = CheckInService(context: readCtx, clock: clock, deviceID: "perf-dev") { calendar }
        let repo = HabitRepository(context: readCtx, clock: clock, deviceID: "perf-dev")

        let t0 = ContinuousClock.now
        let habitModels = try repo.activeHabits()
        let t1 = ContinuousClock.now
        let checkInModels = try service.checkIns(on: today)
        let t2 = ContinuousClock.now
        let habits = habitModels.map(\.snapshot)
        let todayCheckIns = checkInModels.compactMap(\.snapshot)
        let due = ScheduleEngine.dueHabits(from: habits, on: today, calendar: calendar)
        let t3 = ContinuousClock.now

        func ms(_ duration: Duration) -> Double {
            Double(duration.components.seconds) * 1_000.0
                + Double(duration.components.attoseconds) / 1_000_000_000_000_000.0
        }

        let fetchHabitsMs = ms(t1 - t0)
        let fetchCheckInsMs = ms(t2 - t1)
        let mapAndFilterMs = ms(t3 - t2)
        let totalMs = ms(t3 - t0)
        let summary = "PERF_TODAY_QUERY_MS total=\(String(format: "%.3f", totalMs)) fetchHabits=\(String(format: "%.3f", fetchHabitsMs)) fetchCheckIns=\(String(format: "%.3f", fetchCheckInsMs)) mapAndFilter=\(String(format: "%.3f", mapAndFilterMs)) habits=\(habits.count) due=\(due.count) todayCheckIns=\(todayCheckIns.count)"
        Attachment.record(summary, named: "today-query-timing.txt")
        print(summary)

        #expect(!due.isEmpty)
        #expect(!todayCheckIns.isEmpty)
        #expect(totalMs < 50.0)
    }
}

private struct StaticPerfClock: Clock {
    let date: Date
    init(_ date: Date) { self.date = date }
    func now() -> Date { date }
}
