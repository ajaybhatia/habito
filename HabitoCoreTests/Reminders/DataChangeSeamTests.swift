import Foundation
import SwiftData
import Testing

private nonisolated final class NotificationCounter: @unchecked Sendable {
    private let lock = NSLock()
    private var value = 0

    func increment() {
        lock.lock()
        value += 1
        lock.unlock()
    }

    var count: Int {
        lock.lock()
        defer { lock.unlock() }
        return value
    }
}

struct DataChangeSeamTests {
    private let t0 = Date(timeIntervalSince1970: 1_797_700_000)

    private func makeHabit(name: String = "Stretch") -> Habit {
        Habit(
            name: name,
            iconName: "figure.flexibility",
            colorName: "teal",
            kindRaw: HabitKind.binary.rawValue,
            scheduleRaw: HabitScheduleKind.daily.rawValue,
            sortOrder: 0,
            createdAt: t0,
            updatedAt: t0,
            isDirty: true,
            modifiedByDeviceID: "dev-seam"
        )
    }

    @Test func checkInMutationPostsDataDidChangeNotification() throws {
        let store = try HabitoStore.makeContainer(appGroupID: "group.test.seam.checkin", inMemory: true)
        let context = store.container.mainContext
        let habit = makeHabit()
        context.insert(habit)
        try context.save()

        let clock = TestClock(t0)
        let calendar = DayKey.isoCalendar(timeZone: TimeZone(identifier: "UTC")!)
        let dayKey = DayKey.dayKey(for: t0, calendar: calendar)
        let service = CheckInService(
            context: context,
            clock: clock,
            deviceID: "dev-seam",
            calendarProvider: { calendar }
        )
        let counter = NotificationCounter()
        let senderID = String(describing: ObjectIdentifier(service))
        let token = NotificationCenter.default.addObserver(
            forName: .habitoDataDidChange,
            object: nil,
            queue: nil
        ) { notification in
            let source = notification.userInfo?[HabitoDataChange.sourceKey] as? String
            let sender = notification.userInfo?[HabitoDataChange.senderKey] as? String
            guard source == HabitoDataChange.Source.checkIn.rawValue, sender == senderID else { return }
            counter.increment()
        }
        defer { NotificationCenter.default.removeObserver(token) }

        try service.toggleBinary(habitID: habit.id, on: dayKey)

        #expect(counter.count == 1)
    }

    @Test func syncPullPostsDataDidChangeNotificationWhenRecordsApplied() async throws {
        let transport = InMemorySyncTransport()
        let containerA = try HabitoStore.makeContainer(appGroupID: "group.test.seam.syncA", inMemory: true).container
        let containerB = try HabitoStore.makeContainer(appGroupID: "group.test.seam.syncB", inMemory: true).container
        let suiteA = "habito.seam.sync.a.\(UUID().uuidString)"
        let suiteB = "habito.seam.sync.b.\(UUID().uuidString)"
        let defaultsA = try #require(UserDefaults(suiteName: suiteA))
        let defaultsB = try #require(UserDefaults(suiteName: suiteB))
        defer {
            defaultsA.removePersistentDomain(forName: suiteA)
            defaultsB.removePersistentDomain(forName: suiteB)
        }
        let cursorA = SyncCursorStore(defaults: defaultsA)
        let cursorB = SyncCursorStore(defaults: defaultsB)
        let userID = UUID()

        let ctxA = ModelContext(containerA)
        ctxA.insert(makeHabit(name: "From A"))
        try ctxA.save()

        let engineA = SyncEngine(modelContainer: containerA, transport: transport, cursorStore: cursorA, userID: userID)
        let engineB = SyncEngine(modelContainer: containerB, transport: transport, cursorStore: cursorB, userID: userID)
        _ = await engineA.syncNow()

        let counter = NotificationCounter()
        let senderID = String(describing: ObjectIdentifier(engineB))
        let token = NotificationCenter.default.addObserver(
            forName: .habitoDataDidChange,
            object: nil,
            queue: nil
        ) { notification in
            let source = notification.userInfo?[HabitoDataChange.sourceKey] as? String
            let sender = notification.userInfo?[HabitoDataChange.senderKey] as? String
            guard source == HabitoDataChange.Source.syncPull.rawValue, sender == senderID else { return }
            counter.increment()
        }
        defer { NotificationCenter.default.removeObserver(token) }

        let pullResult = await engineB.syncNow()

        #expect(pullResult?.appliedCount == 1)
        #expect(counter.count == 1)
    }
}
