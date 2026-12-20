import Foundation
import SwiftData
import Testing

private final class QAClock: Clock, @unchecked Sendable {
    var current: Date

    init(_ date: Date) {
        self.current = date
    }

    func now() -> Date {
        current
    }
}

private nonisolated final class FakeAppGroupFileManager: FileManager, @unchecked Sendable {
    private let groupURL: URL?
    var recordedProtections: [String: FileProtectionType] = [:]

    init(groupURL: URL?) {
        self.groupURL = groupURL
        super.init()
    }

    override func containerURL(forSecurityApplicationGroupIdentifier groupIdentifier: String) -> URL? {
        groupURL
    }

    override func setAttributes(_ attributes: [FileAttributeKey: Any], ofItemAtPath path: String) throws {
        if let protection = attributes[.protectionKey] as? FileProtectionType {
            recordedProtections[path] = protection
        }
        try super.setAttributes(attributes, ofItemAtPath: path)
    }
}

struct DomainQATests {
    private let utc = TimeZone(identifier: "UTC")!
    private let t0 = Date(timeIntervalSince1970: 1_797_700_000) // 2026-12-19T17:46:40Z (Saturday)

    private func makeInMemory() throws -> (container: ModelContainer, context: ModelContext) {
        let store = try HabitoStore.makeContainer(
            appGroupID: "group.test.qa.\(UUID().uuidString)",
            inMemory: true
        )
        return (store.container, store.container.mainContext)
    }

    private func markSynced(_ record: any SyncRecord, at date: Date, deviceID: String = "remote-device") {
        record.updatedAt = date
        record.isDirty = false
        record.modifiedByDeviceID = deviceID
    }

    // MARK: - AC-3.3 / AC-3.4 / AC-22.1: Validation boundaries, Unicode, curated lists, no-write guarantees

    @Test func validatesUnicodeEmojiWhitespaceAndExactLengthBoundaries() {
        // Habit name: 60 grapheme clusters valid (including emoji & combining marks & outer padding), 61 rejected.
        let sixtyEmoji = String(repeating: "🔥", count: 60)
        let sixtyOneEmoji = String(repeating: "🔥", count: 61)
        let sixtyCombining = String(repeating: "e\u{0301}", count: 60)
        let sixtyOneCombining = String(repeating: "e\u{0301}", count: 61)

        #expect(throws: ValidationError.habitNameEmpty) { try HabitValidator.validateHabitName("") }
        #expect(throws: ValidationError.habitNameEmpty) { try HabitValidator.validateHabitName("   \t\n\r  ") }
        #expect((try? HabitValidator.validateHabitName("  \(sixtyEmoji)  ")) == sixtyEmoji)
        #expect((try? HabitValidator.validateHabitName(sixtyCombining))?.count == 60)
        #expect(throws: ValidationError.habitNameTooLong) { try HabitValidator.validateHabitName(sixtyOneEmoji) }
        #expect(throws: ValidationError.habitNameTooLong) { try HabitValidator.validateHabitName(sixtyOneCombining) }

        // Unit label: 20 valid, 21 rejected, nil/blank rejected.
        let twentyEmoji = String(repeating: "💧", count: 20)
        let twentyOneEmoji = String(repeating: "💧", count: 21)
        #expect(throws: ValidationError.quantityUnitEmpty) {
            try HabitValidator.validateQuantity(target: 1, unit: nil, increment: 1)
        }
        #expect(throws: ValidationError.quantityUnitEmpty) {
            try HabitValidator.validateQuantity(target: 1, unit: "\t\n ", increment: 1)
        }
        #expect((try? HabitValidator.validateQuantity(target: 0.001, unit: " \(twentyEmoji) ", increment: 0.001))?.unit == twentyEmoji)
        #expect(throws: ValidationError.quantityUnitTooLong) {
            try HabitValidator.validateQuantity(target: 1, unit: twentyOneEmoji, increment: 1)
        }

        // Step title: 80 valid, 81 rejected, empty/whitespace rejected.
        let eightyEmoji = String(repeating: "✅", count: 80)
        let eightyOneEmoji = String(repeating: "✅", count: 81)
        #expect(throws: ValidationError.stepTitleEmpty) { try HabitValidator.validateStepTitle("") }
        #expect(throws: ValidationError.stepTitleEmpty) { try HabitValidator.validateStepTitle(" \t\n ") }
        #expect((try? HabitValidator.validateStepTitle("  \(eightyEmoji)  ")) == eightyEmoji)
        #expect(throws: ValidationError.stepTitleTooLong) { try HabitValidator.validateStepTitle(eightyOneEmoji) }

        // Routine step count: 50 valid, 51 rejected, 0 rejected.
        #expect(throws: ValidationError.routineRequiresStep) { try HabitValidator.validateSteps([]) }
        #expect((try? HabitValidator.validateSteps((1...50).map { "Step \($0)" }))?.count == 50)
        #expect(throws: ValidationError.tooManyRoutineSteps) {
            try HabitValidator.validateSteps((1...51).map { "Step \($0)" })
        }

        // Group name: 40 valid, 41 rejected, empty/whitespace rejected.
        let fortyEmoji = String(repeating: "📁", count: 40)
        let fortyOneEmoji = String(repeating: "📁", count: 41)
        #expect(throws: ValidationError.groupNameEmpty) { try HabitValidator.validateGroupName("") }
        #expect(throws: ValidationError.groupNameEmpty) { try HabitValidator.validateGroupName("  \n\t ") }
        #expect((try? HabitValidator.validateGroupName("  \(fortyEmoji)  ")) == fortyEmoji)
        #expect(throws: ValidationError.groupNameTooLong) { try HabitValidator.validateGroupName(fortyOneEmoji) }

        // Note: 280 valid, 281 rejected, nil/empty/whitespace clears to nil.
        let twoEightyEmoji = String(repeating: "📝", count: 280)
        let twoEightyOneEmoji = String(repeating: "📝", count: 281)
        #expect((try? HabitValidator.validateNote(nil)) == nil)
        #expect((try? HabitValidator.validateNote("")) == nil)
        #expect((try? HabitValidator.validateNote("   \t\n  ")) == nil)
        #expect((try? HabitValidator.validateNote("  \(twoEightyEmoji)  ")) == twoEightyEmoji)
        #expect(throws: ValidationError.noteTooLong) { try HabitValidator.validateNote(twoEightyOneEmoji) }
    }

    @Test func rejectsNonFiniteAndBoundaryQuantityScheduleIconAndColorValues() {
        let invalidDoubles: [Double?] = [nil, 0, -0.0, -0.01, .nan, .infinity, -.infinity]
        for bad in invalidDoubles {
            #expect(throws: ValidationError.invalidQuantityTarget) {
                try HabitValidator.validateQuantity(target: bad, unit: "ml", increment: 1)
            }
            #expect(throws: ValidationError.invalidQuantityIncrement) {
                try HabitValidator.validateQuantity(target: 1, unit: "ml", increment: bad)
            }
        }

        // Smallest positive finite value is accepted.
        #expect((try? HabitValidator.validateQuantity(
            target: Double.leastNonzeroMagnitude,
            unit: "ml",
            increment: Double.leastNonzeroMagnitude
        )) != nil)

        // Weekdays boundaries & deduplication.
        #expect(throws: ValidationError.weekdaysEmpty) { try HabitValidator.validateSchedule(.weekdays([])) }
        for badDay in [Int.min, -1, 0, 8, 99, Int.max] {
            #expect(throws: ValidationError.invalidWeekday) {
                try HabitValidator.validateSchedule(.weekdays([badDay]))
            }
        }
        #expect(throws: ValidationError.invalidWeekday) {
            try HabitValidator.validateSchedule(.weekdays([1, 8]))
        }
        let deduped = HabitSchedule.weekdays(Set([1, 1, 3, 3]))
        #expect((try? HabitValidator.validateSchedule(deduped))?.sortedWeekdays == [1, 3])
        #expect((try? HabitValidator.validateSchedule(.weekdays(Set(1...7))))?.sortedWeekdays == Array(1...7))

        // Times per week boundaries.
        for badCount in [Int.min, -1, 0, 8, Int.max] {
            #expect(throws: ValidationError.invalidTimesPerWeek) {
                try HabitValidator.validateSchedule(.timesPerWeek(badCount))
            }
        }
        #expect((try? HabitValidator.validateSchedule(.timesPerWeek(1))) == .timesPerWeek(1))
        #expect((try? HabitValidator.validateSchedule(.timesPerWeek(7))) == .timesPerWeek(7))

        // Curated icon & color lists.
        for icon in HabitIcon.allCases {
            #expect((try? HabitValidator.validateIcon(icon.rawValue)) == icon.rawValue)
        }
        for color in HabitColor.allCases {
            #expect((try? HabitValidator.validateColor(color.rawValue)) == color.rawValue)
        }
        for badIcon in ["", "star", "checkmark.circle.fill ", "CHECKMARK.CIRCLE.FILL", "questionmark"] {
            #expect(throws: ValidationError.invalidIcon) { try HabitValidator.validateIcon(badIcon) }
        }
        for badColor in ["", "red", "teal ", "habitTeal", "blue"] {
            #expect(throws: ValidationError.invalidColor) { try HabitValidator.validateColor(badColor) }
        }
    }

    @Test func failedUpdateAndStepMutationsLeaveExistingRecordsUntouched() throws {
        let (container, ctx) = try makeInMemory()
        _ = container
        let clock = QAClock(t0)
        let repo = HabitRepository(context: ctx, clock: clock, deviceID: "local-dev")

        let group = try repo.createGroup(name: "Focus")
        let routine = try repo.createHabit(HabitDraft(name: "Morning", kind: .routine, groupID: group.id, steps: ["Stretch"]))
        let step = try #require(try repo.activeSteps(for: routine.id).first)
        markSynced(group, at: t0)
        markSynced(routine, at: t0)
        markSynced(step, at: t0)

        clock.current = t0.addingTimeInterval(60)
        #expect(throws: ValidationError.groupNameTooLong) {
            try repo.updateGroup(id: group.id, name: String(repeating: "g", count: 41))
        }
        #expect(group.name == "Focus")
        #expect(group.updatedAt == t0)
        #expect(!group.isDirty)
        #expect(group.modifiedByDeviceID == "remote-device")

        #expect(throws: ValidationError.invalidIcon) {
            try repo.updateHabit(id: routine.id, with: HabitDraft(name: "Updated", iconName: "not.real", kind: .routine))
        }
        #expect(throws: ValidationError.invalidColor) {
            try repo.updateHabit(id: routine.id, with: HabitDraft(name: "Updated", colorName: "neonPink", kind: .routine))
        }
        #expect(throws: StoreError.notFound) {
            try repo.updateHabit(id: routine.id, with: HabitDraft(name: "Updated", kind: .routine, groupID: UUID()))
        }
        #expect(routine.name == "Morning")
        #expect(routine.updatedAt == t0)
        #expect(!routine.isDirty)

        #expect(throws: ValidationError.stepTitleTooLong) {
            try repo.updateStep(stepID: step.id, title: String(repeating: "s", count: 81))
        }
        #expect(step.title == "Stretch")
        #expect(step.updatedAt == t0)
        #expect(!step.isDirty)

        #expect(throws: ValidationError.stepTitleEmpty) {
            try repo.addStep(habitID: routine.id, title: "   ")
        }
        #expect(try repo.activeSteps(for: routine.id).count == 1)
        #expect(routine.updatedAt == t0)
        #expect(!routine.isDirty)
    }

    @Test func addingFiftyFirstStepIsRejectedWithoutMutatingRoutine() throws {
        let (container, ctx) = try makeInMemory()
        _ = container
        let clock = QAClock(t0)
        let repo = HabitRepository(context: ctx, clock: clock, deviceID: "dev-1")

        let routine = try repo.createHabit(
            HabitDraft(name: "Big Routine", kind: .routine, steps: (1...49).map { "S\($0)" })
        )
        _ = try repo.addStep(habitID: routine.id, title: "S50")
        #expect(try repo.activeSteps(for: routine.id).count == 50)

        markSynced(routine, at: t0)
        clock.current = t0.addingTimeInterval(10)
        #expect(throws: ValidationError.tooManyRoutineSteps) {
            try repo.addStep(habitID: routine.id, title: "S51")
        }
        #expect(try repo.activeSteps(for: routine.id).count == 50)
        #expect(!routine.isDirty)
        #expect(routine.updatedAt == t0)
    }

    // MARK: - AC-3.4: Metadata stamping on every mutation & persistence across reopen

    @Test func everyMutationStampsUpdatedAtDeviceIDAndIsDirtyFromCleanState() throws {
        let (container, ctx) = try makeInMemory()
        _ = container
        var tick = t0
        func advance() -> Date {
            tick = tick.addingTimeInterval(10)
            return tick
        }

        let clock = QAClock(tick)
        let calendar = DayKey.isoCalendar(timeZone: utc)
        let today = DayKey.dayKey(for: tick, calendar: calendar)
        let localDevice = "local-device"
        let repo = HabitRepository(context: ctx, clock: clock, deviceID: localDevice)
        let service = CheckInService(context: ctx, clock: clock, deviceID: localDevice) { calendar }

        let g1 = try repo.createGroup(name: "G1")
        let g2 = try repo.createGroup(name: "G2")
        let bin = try repo.createHabit(HabitDraft(name: "Bin", kind: .binary, groupID: g1.id))
        let qty = try repo.createHabit(HabitDraft(name: "Qty", kind: .quantity, quantityTarget: 10, quantityUnit: "ml", quantityIncrement: 5))
        let quit = try repo.createHabit(HabitDraft(name: "Quit", kind: .quit))
        let routine = try repo.createHabit(HabitDraft(name: "Routine", kind: .routine, steps: ["A", "B"]))
        let steps = try repo.activeSteps(for: routine.id)

        // Group update & reorder.
        markSynced(g1, at: t0); markSynced(g2, at: t0)
        clock.current = advance()
        try repo.updateGroup(id: g1.id, name: "G1-renamed")
        #expect(g1.isDirty && g1.updatedAt == tick && g1.modifiedByDeviceID == localDevice)

        markSynced(g1, at: t0); markSynced(g2, at: t0)
        clock.current = advance()
        try repo.reorderGroups(orderedIDs: [g2.id, g1.id])
        #expect(g1.isDirty && g1.updatedAt == tick && g1.modifiedByDeviceID == localDevice)
        #expect(g2.isDirty && g2.updatedAt == tick && g2.modifiedByDeviceID == localDevice)

        // Habit group assignment & reorder.
        markSynced(bin, at: t0); markSynced(qty, at: t0)
        clock.current = advance()
        try repo.setGroupMembership(habitID: bin.id, groupID: g2.id)
        #expect(bin.isDirty && bin.updatedAt == tick && bin.modifiedByDeviceID == localDevice)

        markSynced(bin, at: t0); markSynced(qty, at: t0)
        clock.current = advance()
        try repo.reorderHabits(orderedIDs: [qty.id, bin.id])
        #expect(bin.isDirty && bin.updatedAt == tick && bin.modifiedByDeviceID == localDevice)
        #expect(qty.isDirty && qty.updatedAt == tick && qty.modifiedByDeviceID == localDevice)

        // Group delete stamps group & member habit, leaves unrelated habit clean.
        markSynced(g2, at: t0); markSynced(bin, at: t0); markSynced(qty, at: t0)
        clock.current = advance()
        try repo.deleteGroup(id: g2.id)
        #expect(g2.deletedAt == tick && g2.isDirty && g2.modifiedByDeviceID == localDevice)
        #expect(bin.groupID == nil && bin.isDirty && bin.updatedAt == tick && bin.modifiedByDeviceID == localDevice)
        #expect(!qty.isDirty && qty.updatedAt == t0)

        // Step rename, reorder, delete.
        markSynced(steps[0], at: t0); markSynced(steps[1], at: t0); markSynced(routine, at: t0)
        clock.current = advance()
        try repo.updateStep(stepID: steps[0].id, title: "A-renamed")
        #expect(steps[0].isDirty && steps[0].updatedAt == tick && steps[0].modifiedByDeviceID == localDevice)

        markSynced(steps[0], at: t0); markSynced(steps[1], at: t0); markSynced(routine, at: t0)
        clock.current = advance()
        try repo.reorderSteps(habitID: routine.id, orderedIDs: [steps[1].id, steps[0].id])
        #expect(steps[0].isDirty && steps[0].updatedAt == tick && steps[0].modifiedByDeviceID == localDevice)
        #expect(steps[1].isDirty && steps[1].updatedAt == tick && steps[1].modifiedByDeviceID == localDevice)
        #expect(routine.isDirty && routine.updatedAt == tick && routine.modifiedByDeviceID == localDevice)

        let sc0 = try service.toggleStep(stepID: steps[0].id, on: today)
        markSynced(sc0, at: t0); markSynced(steps[0], at: t0); markSynced(routine, at: t0)
        clock.current = advance()
        try repo.deleteStep(stepID: steps[0].id)
        #expect(steps[0].deletedAt == tick && steps[0].isDirty && steps[0].modifiedByDeviceID == localDevice)
        #expect(sc0.deletedAt == tick && sc0.isDirty && sc0.modifiedByDeviceID == localDevice)
        #expect(routine.isDirty && routine.updatedAt == tick && routine.modifiedByDeviceID == localDevice)

        // Check-in mutations: binary note/clear/soft-delete/resurrect.
        let binCI = try service.toggleBinary(habitID: bin.id, on: today)
        markSynced(binCI, at: t0)
        clock.current = advance()
        try service.setNote(habitID: bin.id, on: today, note: "hello")
        #expect(binCI.isDirty && binCI.updatedAt == tick && binCI.modifiedByDeviceID == localDevice)

        markSynced(binCI, at: t0)
        clock.current = advance()
        try service.setNote(habitID: bin.id, on: today, note: "")
        #expect(binCI.note == nil && binCI.isDirty && binCI.updatedAt == tick && binCI.modifiedByDeviceID == localDevice)

        markSynced(binCI, at: t0)
        clock.current = advance()
        try service.toggleBinary(habitID: bin.id, on: today)
        #expect(binCI.deletedAt == tick && binCI.isDirty && binCI.updatedAt == tick && binCI.modifiedByDeviceID == localDevice)

        markSynced(binCI, at: t0)
        clock.current = advance()
        try service.toggleBinary(habitID: bin.id, on: today)
        #expect(binCI.deletedAt == nil && binCI.isDirty && binCI.updatedAt == tick && binCI.modifiedByDeviceID == localDevice)

        // Quantity add, exact zero soft-delete, resurrect.
        let qtyCI = try #require(try service.setQuantity(habitID: qty.id, on: today, add: 5))
        markSynced(qtyCI, at: t0)
        clock.current = advance()
        _ = try service.setQuantity(habitID: qty.id, on: today, add: 5)
        #expect(qtyCI.isDirty && qtyCI.updatedAt == tick && qtyCI.modifiedByDeviceID == localDevice)

        markSynced(qtyCI, at: t0)
        clock.current = advance()
        _ = try service.setQuantity(habitID: qty.id, on: today, exact: 0)
        #expect(qtyCI.deletedAt == tick && qtyCI.isDirty && qtyCI.updatedAt == tick && qtyCI.modifiedByDeviceID == localDevice)

        markSynced(qtyCI, at: t0)
        clock.current = advance()
        _ = try service.setQuantity(habitID: qty.id, on: today, exact: 3)
        #expect(qtyCI.deletedAt == nil && qtyCI.value == 3 && qtyCI.isDirty && qtyCI.updatedAt == tick && qtyCI.modifiedByDeviceID == localDevice)

        // Quit switch.
        let quitCI = try service.logQuit(habitID: quit.id, on: today, state: .clean)
        markSynced(quitCI, at: t0)
        clock.current = advance()
        _ = try service.logQuit(habitID: quit.id, on: today, state: .slipped)
        #expect(quitCI.stateRaw == QuitState.slipped.rawValue && quitCI.isDirty && quitCI.updatedAt == tick && quitCI.modifiedByDeviceID == localDevice)

        // Routine markDone / markNotDone.
        let sc1 = try service.toggleStep(stepID: steps[1].id, on: today)
        markSynced(sc1, at: t0)
        clock.current = advance()
        try service.markRoutineNotDone(habitID: routine.id, on: today)
        #expect(sc1.deletedAt == tick && !sc1.done && sc1.isDirty && sc1.modifiedByDeviceID == localDevice)

        markSynced(sc1, at: t0)
        clock.current = advance()
        try service.markRoutineDone(habitID: routine.id, on: today)
        #expect(sc1.deletedAt == nil && sc1.done && sc1.isDirty && sc1.modifiedByDeviceID == localDevice)
    }

    @Test func persistsUpdatesReordersSoftDeletesCheckInsAndNotesAcrossReopen() throws {
        let dir = FileManager.default.temporaryDirectory
            .appendingPathComponent("habito-qa-reopen-\(UUID().uuidString)", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: dir) }
        let storeURL = dir.appendingPathComponent("Habito.store")
        let calendar = DayKey.isoCalendar(timeZone: utc)
        let today = DayKey.dayKey(for: t0, calendar: calendar)
        let clock = QAClock(t0)

        let h1ID: UUID
        let h2ID: UUID
        let deletedID: UUID
        let g1ID: UUID
        let g2ID: UUID

        do {
            let store = try HabitoStore.makeContainer(appGroupID: "group.test.qa.reopen", storeURL: storeURL)
            let ctx = store.container.mainContext
            let repo = HabitRepository(context: ctx, clock: clock, deviceID: "dev-a")
            let service = CheckInService(context: ctx, clock: clock, deviceID: "dev-a") { calendar }

            let g1 = try repo.createGroup(name: "Alpha")
            let g2 = try repo.createGroup(name: "Beta")
            try repo.reorderGroups(orderedIDs: [g2.id, g1.id])

            let h1 = try repo.createHabit(HabitDraft(name: "H1", kind: .binary, groupID: g1.id))
            let h2 = try repo.createHabit(HabitDraft(name: "H2", kind: .quantity, quantityTarget: 10, quantityUnit: "cups", quantityIncrement: 1))
            let doomed = try repo.createHabit(HabitDraft(name: "Doomed", kind: .binary))
            try repo.reorderHabits(orderedIDs: [h2.id, h1.id, doomed.id])

            try service.toggleBinary(habitID: h1.id, on: today)
            try service.setNote(habitID: h1.id, on: today, note: "Persisted note")
            _ = try service.setQuantity(habitID: h2.id, on: today, add: 7)
            try service.toggleBinary(habitID: doomed.id, on: today)
            try repo.deleteHabit(id: doomed.id)

            h1ID = h1.id; h2ID = h2.id; deletedID = doomed.id
            g1ID = g1.id; g2ID = g2.id
        }

        let reopened = try HabitoStore.makeContainer(appGroupID: "group.test.qa.reopen", storeURL: storeURL)
        let ctx = reopened.container.mainContext
        let repo = HabitRepository(context: ctx, clock: clock, deviceID: "dev-b")
        let service = CheckInService(context: ctx, clock: clock, deviceID: "dev-b") { calendar }

        #expect(try repo.activeGroups().map(\.id) == [g2ID, g1ID])
        #expect(try repo.activeHabits().map(\.id) == [h2ID, h1ID])

        let checkIns = try service.checkIns(on: today)
        #expect(checkIns.count == 2)
        let h1CI = try #require(checkIns.first { $0.habitID == h1ID })
        #expect(h1CI.note == "Persisted note")
        let h2CI = try #require(checkIns.first { $0.habitID == h2ID })
        #expect(h2CI.value == 7)
        #expect(checkIns.allSatisfy { $0.habitID != deletedID })
    }

    // MARK: - AC-3.2: Schedules across DST & extreme time zones (UTC+14 / UTC-11)

    @Test func evaluatesWeekBoundariesAcrossExtremeTimeZonesAndDST() throws {
        let kiritimati = try #require(TimeZone(identifier: "Pacific/Kiritimati")) // UTC+14
        let pagoPago = try #require(TimeZone(identifier: "Pacific/Pago_Pago"))     // UTC-11
        let kiritimatiCal = DayKey.isoCalendar(timeZone: kiritimati)
        let pagoPagoCal = DayKey.isoCalendar(timeZone: pagoPago)

        // 2026-12-20T10:30:00Z -> Saturday 23:30 (2026-12-19) in Pago Pago (UTC-11), Monday 00:30 (2026-12-21) in Kiritimati (UTC+14).
        let saturdayLatePagoPago = Date(timeIntervalSince1970: 1_797_762_600)
        let pagoDay = DayKey.dayKey(for: saturdayLatePagoPago, calendar: pagoPagoCal)
        let kiriDay = DayKey.dayKey(for: saturdayLatePagoPago, calendar: kiritimatiCal)
        #expect(pagoDay == DayKey(year: 2026, month: 12, day: 19))
        #expect(pagoDay.isoWeekday(calendar: pagoPagoCal) == 6)
        #expect(kiriDay == DayKey(year: 2026, month: 12, day: 21))
        #expect(kiriDay.isoWeekday(calendar: kiritimatiCal) == 1)
        #expect(pagoDay.weekStart(calendar: pagoPagoCal) != kiriDay.weekStart(calendar: kiritimatiCal))

        // 2026-12-21T10:30:00Z -> Sunday 23:30 (2026-12-20) in Pago Pago (UTC-11), Tuesday 00:30 (2026-12-22) in Kiritimati (UTC+14).
        let sundayLatePagoPago = saturdayLatePagoPago.addingTimeInterval(86_400)
        let pagoSun = DayKey.dayKey(for: sundayLatePagoPago, calendar: pagoPagoCal)
        let kiriTue = DayKey.dayKey(for: sundayLatePagoPago, calendar: kiritimatiCal)
        #expect(pagoSun == DayKey(year: 2026, month: 12, day: 20))
        #expect(pagoSun.isoWeekday(calendar: pagoPagoCal) == 7)
        #expect(kiriTue == DayKey(year: 2026, month: 12, day: 22))
        #expect(kiriTue.isoWeekday(calendar: kiritimatiCal) == 2)
        #expect(pagoSun.weekStart(calendar: pagoPagoCal) != kiriTue.weekStart(calendar: kiritimatiCal))

        // DST weeks in America/New_York contain exactly 7 consecutive Mon-Sun days.
        let ny = try #require(TimeZone(identifier: "America/New_York"))
        let nyCal = DayKey.isoCalendar(timeZone: ny)
        let springDays = DayKey(year: 2026, month: 3, day: 8).weekDays(calendar: nyCal)
        let fallDays = DayKey(year: 2026, month: 11, day: 1).weekDays(calendar: nyCal)
        #expect(springDays.first == DayKey(year: 2026, month: 3, day: 2))
        #expect(springDays.last == DayKey(year: 2026, month: 3, day: 8))
        #expect(Set(springDays).count == 7)
        #expect(fallDays.first == DayKey(year: 2026, month: 10, day: 26))
        #expect(fallDays.last == DayKey(year: 2026, month: 11, day: 1))
        #expect(Set(fallDays).count == 7)

        // Weekly count across DST spring-forward counts Mon + Sun only (excludes prev Sun & next Mon).
        let habitID = UUID()
        let habit = HabitSnapshot(id: habitID, name: "Run", kind: .binary, schedule: .timesPerWeek(2))
        func ci(_ day: DayKey, habitID: UUID = habitID, state: CheckInState = .done, deletedAt: Date? = nil) -> CheckInSnapshot {
            CheckInSnapshot(
                id: DeterministicID.habitCheckInID(habitID: habitID, dayKey: day),
                habitID: habitID,
                dayKey: day,
                state: state,
                value: nil,
                note: nil,
                createdAt: t0,
                updatedAt: t0,
                deletedAt: deletedAt,
                isDirty: false,
                modifiedByDeviceID: "d"
            )
        }
        let checkIns = [
            ci(DayKey(year: 2026, month: 3, day: 1)), // prev Sunday
            ci(DayKey(year: 2026, month: 3, day: 2)), // Monday
            ci(DayKey(year: 2026, month: 3, day: 2)), // duplicate snapshot same day
            ci(DayKey(year: 2026, month: 3, day: 4), habitID: UUID()), // different habit
            ci(DayKey(year: 2026, month: 3, day: 5), deletedAt: t0), // soft-deleted
            ci(DayKey(year: 2026, month: 3, day: 8)), // DST Sunday
            ci(DayKey(year: 2026, month: 3, day: 9)), // next Monday
        ]
        #expect(ScheduleEngine.weeklyCompletedCount(habit: habit, checkIns: checkIns, weekContaining: springDays[0], calendar: nyCal) == 2)
        #expect(ScheduleEngine.isWeeklyTargetMet(habit: habit, checkIns: checkIns, weekContaining: springDays[6], calendar: nyCal))
    }

    @Test func weeklyTargetCountsOnlyQualifyingCompletionsPerKind() {
        let cal = DayKey.isoCalendar(timeZone: utc)
        let mon = DayKey(year: 2026, month: 12, day: 14)
        let tue = DayKey(year: 2026, month: 12, day: 15)

        // Daily and weekday habits never report weekly target met.
        let dailyHabit = HabitSnapshot(id: UUID(), name: "D", kind: .binary, schedule: .daily)
        let dailyCI = CheckInSnapshot(id: UUID(), habitID: dailyHabit.id, dayKey: mon, state: .done, value: nil, note: nil, createdAt: t0, updatedAt: t0, deletedAt: nil, isDirty: false, modifiedByDeviceID: "d")
        #expect(!ScheduleEngine.isWeeklyTargetMet(habit: dailyHabit, checkIns: [dailyCI], weekContaining: mon, calendar: cal))

        let wdHabit = HabitSnapshot(id: UUID(), name: "W", kind: .binary, schedule: .weekdays([1]))
        let wdCI = CheckInSnapshot(id: UUID(), habitID: wdHabit.id, dayKey: mon, state: .done, value: nil, note: nil, createdAt: t0, updatedAt: t0, deletedAt: nil, isDirty: false, modifiedByDeviceID: "d")
        #expect(!ScheduleEngine.isWeeklyTargetMet(habit: wdHabit, checkIns: [wdCI], weekContaining: mon, calendar: cal))

        // Quantity counts only days >= target.
        let qty = HabitSnapshot(id: UUID(), name: "Q", kind: .quantity, schedule: .timesPerWeek(1), quantityTarget: 10, quantityUnit: "ml", quantityIncrement: 5)
        let under = CheckInSnapshot(id: UUID(), habitID: qty.id, dayKey: mon, state: .done, value: 9.9, note: nil, createdAt: t0, updatedAt: t0, deletedAt: nil, isDirty: false, modifiedByDeviceID: "d")
        let exact = CheckInSnapshot(id: UUID(), habitID: qty.id, dayKey: tue, state: .done, value: 10, note: nil, createdAt: t0, updatedAt: t0, deletedAt: nil, isDirty: false, modifiedByDeviceID: "d")
        #expect(ScheduleEngine.weeklyCompletedCount(habit: qty, checkIns: [under], weekContaining: mon, calendar: cal) == 0)
        #expect(ScheduleEngine.isWeeklyTargetMet(habit: qty, checkIns: [under, exact], weekContaining: mon, calendar: cal))

        // Quit counts clean only, not slipped.
        let quit = HabitSnapshot(id: UUID(), name: "Quit", kind: .quit, schedule: .timesPerWeek(1))
        let slipped = CheckInSnapshot(id: UUID(), habitID: quit.id, dayKey: mon, state: .slipped, value: nil, note: nil, createdAt: t0, updatedAt: t0, deletedAt: nil, isDirty: false, modifiedByDeviceID: "d")
        let clean = CheckInSnapshot(id: UUID(), habitID: quit.id, dayKey: tue, state: .clean, value: nil, note: nil, createdAt: t0, updatedAt: t0, deletedAt: nil, isDirty: false, modifiedByDeviceID: "d")
        #expect(!ScheduleEngine.isWeeklyTargetMet(habit: quit, checkIns: [slipped], weekContaining: mon, calendar: cal))
        #expect(ScheduleEngine.isWeeklyTargetMet(habit: quit, checkIns: [slipped, clean], weekContaining: mon, calendar: cal))

        // Routine with no active steps is never completed.
        let routine = HabitSnapshot(id: UUID(), name: "R", kind: .routine, schedule: .timesPerWeek(1))
        let deletedStep = StepSnapshot(id: UUID(), habitID: routine.id, title: "Old", sortOrder: 0, createdAt: t0, updatedAt: t0, deletedAt: t0, isDirty: false, modifiedByDeviceID: "d")
        #expect(!ScheduleEngine.isHabitCompleted(habit: routine, steps: [deletedStep], checkIns: [], stepCheckIns: [], on: mon))

        // Tie-breaking in dueHabits: sortOrder -> createdAt -> id.uuidString.
        let id1 = UUID(uuidString: "00000000-0000-0000-0000-000000000001")!
        let id2 = UUID(uuidString: "00000000-0000-0000-0000-000000000002")!
        let hLate = HabitSnapshot(id: id1, name: "Late", kind: .binary, sortOrder: 0, createdAt: t0.addingTimeInterval(5))
        let hEarlyB = HabitSnapshot(id: id2, name: "EarlyB", kind: .binary, sortOrder: 0, createdAt: t0)
        let hEarlyA = HabitSnapshot(id: id1, name: "EarlyA", kind: .binary, sortOrder: 0, createdAt: t0)
        #expect(ScheduleEngine.dueHabits(from: [hLate, hEarlyB, hEarlyA], on: mon, calendar: cal).map(\.name) == ["EarlyA", "EarlyB", "Late"])
    }

    // MARK: - AC-3.5 / AC-3.6 / AC-3.7 / AC-4.1 / AC-4.2: Double deletes, invalid groups/reorders, kind edits

    @Test func rejectsDoubleDeletesAlreadyDeletedChildrenAndInvalidGroupReferences() throws {
        let (container, ctx) = try makeInMemory()
        _ = container
        let clock = QAClock(t0)
        let calendar = DayKey.isoCalendar(timeZone: utc)
        let today = DayKey.dayKey(for: t0, calendar: calendar)
        let repo = HabitRepository(context: ctx, clock: clock, deviceID: "dev-1")
        let service = CheckInService(context: ctx, clock: clock, deviceID: "dev-1") { calendar }

        let group = try repo.createGroup(name: "Health")
        let habit = try repo.createHabit(HabitDraft(name: "Routine", kind: .routine, groupID: group.id, steps: ["S1", "S2"]))
        let steps = try repo.activeSteps(for: habit.id)
        let s1CI = try service.toggleStep(stepID: steps[0].id, on: today)
        let s2CI = try service.toggleStep(stepID: steps[1].id, on: today)

        // Delete one step early at t1.
        let t1 = t0.addingTimeInterval(60)
        clock.current = t1
        try repo.deleteStep(stepID: steps[0].id)
        #expect(steps[0].deletedAt == t1)
        #expect(s1CI.deletedAt == t1)

        // Deleting an already-deleted step fails.
        #expect(throws: StoreError.notFound) {
            try repo.deleteStep(stepID: steps[0].id)
        }

        // Deleting group at t2 clears habit.groupID; deleting group again fails.
        let t2 = t0.addingTimeInterval(120)
        clock.current = t2
        try repo.deleteGroup(id: group.id)
        #expect(group.deletedAt == t2)
        #expect(habit.groupID == nil)
        #expect(throws: StoreError.notFound) {
            try repo.deleteGroup(id: group.id)
        }
        #expect(group.deletedAt == t2)

        // Deleted and nonexistent groupID rejected on create/update/setGroupMembership.
        for badGroupID in [group.id, UUID()] {
            #expect(throws: StoreError.notFound) {
                try repo.createHabit(HabitDraft(name: "Bad", kind: .binary, groupID: badGroupID))
            }
            #expect(throws: StoreError.notFound) {
                try repo.setGroupMembership(habitID: habit.id, groupID: badGroupID)
            }
            #expect(throws: StoreError.notFound) {
                try repo.updateHabit(id: habit.id, with: HabitDraft(name: "Routine", kind: .routine, groupID: badGroupID))
            }
        }

        // Deleting habit at t3 cascades to remaining active step & check-in, leaving t1 soft-deletes untouched.
        let t3 = t0.addingTimeInterval(180)
        clock.current = t3
        try repo.deleteHabit(id: habit.id)
        #expect(habit.deletedAt == t3)
        #expect(steps[1].deletedAt == t3)
        #expect(s2CI.deletedAt == t3)
        #expect(steps[0].deletedAt == t1)
        #expect(s1CI.deletedAt == t1)

        // Deleting habit again fails and preserves t3 timestamp.
        clock.current = t0.addingTimeInterval(240)
        #expect(throws: StoreError.notFound) {
            try repo.deleteHabit(id: habit.id)
        }
        #expect(habit.deletedAt == t3)
    }

    @Test func rejectsInvalidReorderIDsAndNonRoutineAddStep() throws {
        let (container, ctx) = try makeInMemory()
        _ = container
        let repo = HabitRepository(context: ctx, clock: QAClock(t0), deviceID: "dev-1")

        let g1 = try repo.createGroup(name: "G1")
        let g2 = try repo.createGroup(name: "G2")
        #expect(throws: ValidationError.invalidReorderIDs) { try repo.reorderGroups(orderedIDs: [g1.id, g1.id]) }
        #expect(throws: ValidationError.invalidReorderIDs) { try repo.reorderGroups(orderedIDs: [g1.id, UUID()]) }
        try repo.deleteGroup(id: g2.id)
        #expect(throws: ValidationError.invalidReorderIDs) { try repo.reorderGroups(orderedIDs: [g1.id, g2.id]) }

        let bin = try repo.createHabit(HabitDraft(name: "Bin", kind: .binary))
        let r1 = try repo.createHabit(HabitDraft(name: "R1", kind: .routine, steps: ["A", "B"]))
        let r2 = try repo.createHabit(HabitDraft(name: "R2", kind: .routine, steps: ["X"]))
        let r1Steps = try repo.activeSteps(for: r1.id)
        let r2Step = try #require(try repo.activeSteps(for: r2.id).first)

        #expect(throws: ValidationError.invalidReorderIDs) { try repo.reorderHabits(orderedIDs: [bin.id, bin.id]) }
        #expect(throws: ValidationError.invalidReorderIDs) { try repo.reorderHabits(orderedIDs: [bin.id, UUID()]) }

        #expect(throws: ValidationError.invalidReorderIDs) {
            try repo.reorderSteps(habitID: r1.id, orderedIDs: [r1Steps[0].id, r1Steps[0].id])
        }
        #expect(throws: ValidationError.invalidReorderIDs) {
            try repo.reorderSteps(habitID: r1.id, orderedIDs: [r1Steps[0].id, r2Step.id])
        }

        #expect(throws: ValidationError.invalidHabitKind) {
            try repo.addStep(habitID: bin.id, title: "Nope")
        }
    }

    @Test func convertingHabitKindPreservesCheckInsAndUpdatesQuantityFields() throws {
        let (container, ctx) = try makeInMemory()
        _ = container
        let clock = QAClock(t0)
        let calendar = DayKey.isoCalendar(timeZone: utc)
        let today = DayKey.dayKey(for: t0, calendar: calendar)
        let repo = HabitRepository(context: ctx, clock: clock, deviceID: "dev-1")
        let service = CheckInService(context: ctx, clock: clock, deviceID: "dev-1") { calendar }

        let habit = try repo.createHabit(HabitDraft(name: "Walk", kind: .binary))
        try service.toggleBinary(habitID: habit.id, on: today)

        // Switching binary -> routine without steps is rejected.
        #expect(throws: ValidationError.routineRequiresStep) {
            try repo.updateHabit(id: habit.id, with: HabitDraft(name: "Walk", kind: .routine, steps: nil))
        }
        #expect(habit.kind == .binary)

        // Switching binary -> routine with steps succeeds and keeps recorded check-in.
        try repo.updateHabit(id: habit.id, with: HabitDraft(name: "Walk", kind: .routine, steps: ["Shoes", "Loop"]))
        #expect(habit.kind == .routine)
        let steps = try repo.activeSteps(for: habit.id)
        #expect(steps.map(\.title) == ["Shoes", "Loop"])
        #expect(try service.checkIns(on: today).count == 1)

        // Switching routine -> quantity -> binary clears quantity metadata while preserving check-ins.
        try repo.updateHabit(
            id: habit.id,
            with: HabitDraft(name: "Walk", kind: .quantity, quantityTarget: 30, quantityUnit: "min", quantityIncrement: 10)
        )
        #expect(habit.quantityTarget == 30)
        #expect(habit.quantityUnit == "min")
        #expect(habit.quantityIncrement == 10)

        // Old routine step cannot be toggled while parent habit is not a routine.
        #expect(throws: ValidationError.invalidHabitKind) {
            try service.toggleStep(stepID: steps[0].id, on: today)
        }

        try repo.updateHabit(id: habit.id, with: HabitDraft(name: "Walk", kind: .binary))
        #expect(habit.quantityTarget == nil)
        #expect(habit.quantityUnit == nil)
        #expect(habit.quantityIncrement == nil)
        #expect(try service.checkIns(on: today).count == 1)
    }

    // MARK: - AC-5.1 .. AC-5.6 / AC-6.3: Check-in negative paths, resurrection & note edges

    @Test func rejectsCheckInsOnDeletedHabitsWrongKindsAndDeletedSteps() throws {
        let (container, ctx) = try makeInMemory()
        _ = container
        let clock = QAClock(t0)
        let calendar = DayKey.isoCalendar(timeZone: utc)
        let today = DayKey.dayKey(for: t0, calendar: calendar)
        let repo = HabitRepository(context: ctx, clock: clock, deviceID: "dev-1")
        let service = CheckInService(context: ctx, clock: clock, deviceID: "dev-1") { calendar }

        let bin = try repo.createHabit(HabitDraft(name: "B", kind: .binary))
        let qty = try repo.createHabit(HabitDraft(name: "Q", kind: .quantity, quantityTarget: 5, quantityUnit: "x", quantityIncrement: 1))
        let quit = try repo.createHabit(HabitDraft(name: "Quit", kind: .quit))
        let routine = try repo.createHabit(HabitDraft(name: "R", kind: .routine, steps: ["S1", "S2"]))
        let steps = try repo.activeSteps(for: routine.id)

        // Wrong kind calls.
        #expect(throws: ValidationError.invalidHabitKind) { try service.toggleBinary(habitID: qty.id, on: today) }
        #expect(throws: ValidationError.invalidHabitKind) { try service.toggleBinary(habitID: quit.id, on: today) }
        #expect(throws: ValidationError.invalidHabitKind) { try service.toggleBinary(habitID: routine.id, on: today) }
        #expect(throws: ValidationError.invalidHabitKind) { try service.setQuantity(habitID: bin.id, on: today, add: 1) }
        #expect(throws: ValidationError.invalidHabitKind) { try service.setQuantity(habitID: quit.id, on: today, exact: 1) }
        #expect(throws: ValidationError.invalidHabitKind) { try service.setQuantity(habitID: routine.id, on: today, add: 1) }
        #expect(throws: ValidationError.invalidHabitKind) { try service.logQuit(habitID: bin.id, on: today, state: .clean) }
        #expect(throws: ValidationError.invalidHabitKind) { try service.logQuit(habitID: qty.id, on: today, state: .slipped) }
        #expect(throws: ValidationError.invalidHabitKind) { try service.logQuit(habitID: routine.id, on: today, state: .clean) }
        #expect(throws: ValidationError.invalidHabitKind) { try service.markRoutineDone(habitID: bin.id, on: today) }
        #expect(throws: ValidationError.invalidHabitKind) { try service.markRoutineNotDone(habitID: qty.id, on: today) }

        // Deleted step.
        try repo.deleteStep(stepID: steps[0].id)
        #expect(throws: StoreError.notFound) { try service.toggleStep(stepID: steps[0].id, on: today) }

        // Deleted habits reject every write.
        try repo.deleteHabit(id: bin.id)
        try repo.deleteHabit(id: qty.id)
        try repo.deleteHabit(id: quit.id)
        try repo.deleteHabit(id: routine.id)

        #expect(throws: StoreError.notFound) { try service.toggleBinary(habitID: bin.id, on: today) }
        #expect(throws: StoreError.notFound) { try service.setQuantity(habitID: qty.id, on: today, add: 1) }
        #expect(throws: StoreError.notFound) { try service.setQuantity(habitID: qty.id, on: today, exact: 2) }
        #expect(throws: StoreError.notFound) { try service.logQuit(habitID: quit.id, on: today, state: .clean) }
        #expect(throws: StoreError.notFound) { try service.toggleStep(stepID: steps[1].id, on: today) }
        #expect(throws: StoreError.notFound) { try service.markRoutineDone(habitID: routine.id, on: today) }
        #expect(throws: StoreError.notFound) { try service.markRoutineNotDone(habitID: routine.id, on: today) }
        #expect(throws: StoreError.notFound) { try service.setNote(habitID: bin.id, on: today, note: "nope") }
        #expect(throws: StoreError.notFound) { try service.setNote(habitID: bin.id, on: today, note: nil) }

        #expect(try ctx.fetchCount(FetchDescriptor<HabitCheckIn>()) == 0)
        #expect(try ctx.fetchCount(FetchDescriptor<RoutineStepCheckIn>()) == 0)
    }

    @Test func handlesRepeatedResurrectionWithoutDuplicates() throws {
        let (container, ctx) = try makeInMemory()
        _ = container
        let clock = QAClock(t0)
        let calendar = DayKey.isoCalendar(timeZone: utc)
        let today = DayKey.dayKey(for: t0, calendar: calendar)
        let repo = HabitRepository(context: ctx, clock: clock, deviceID: "dev-1")
        let service = CheckInService(context: ctx, clock: clock, deviceID: "dev-1") { calendar }

        let bin = try repo.createHabit(HabitDraft(name: "Read", kind: .binary))
        let expectedBinID = DeterministicID.habitCheckInID(habitID: bin.id, dayKey: today)
        for cycle in 1...6 {
            clock.current = t0.addingTimeInterval(Double(cycle * 10))
            let row = try service.toggleBinary(habitID: bin.id, on: today)
            #expect(row.id == expectedBinID)
            #expect(row.updatedAt == clock.current)
            #expect(cycle % 2 == 1 ? row.deletedAt == nil : row.deletedAt == clock.current)
        }
        #expect(try ctx.fetchCount(FetchDescriptor<HabitCheckIn>()) == 1)

        let routine = try repo.createHabit(HabitDraft(name: "Morning", kind: .routine, steps: ["Stretch"]))
        let step = try #require(try repo.activeSteps(for: routine.id).first)
        let expectedStepID = DeterministicID.stepCheckInID(stepID: step.id, dayKey: today)
        for cycle in 1...6 {
            clock.current = t0.addingTimeInterval(Double(cycle * 10))
            let row = try service.toggleStep(stepID: step.id, on: today)
            #expect(row.id == expectedStepID)
            #expect(row.done == (cycle % 2 == 1))
            #expect(row.updatedAt == clock.current)
        }
        #expect(try ctx.fetchCount(FetchDescriptor<RoutineStepCheckIn>()) == 1)
    }

    @Test func quantityEdgesNonFiniteZeroAndResurrectionWithNote() throws {
        let (container, ctx) = try makeInMemory()
        _ = container
        let clock = QAClock(t0)
        let calendar = DayKey.isoCalendar(timeZone: utc)
        let today = DayKey.dayKey(for: t0, calendar: calendar)
        let repo = HabitRepository(context: ctx, clock: clock, deviceID: "dev-1")
        let service = CheckInService(context: ctx, clock: clock, deviceID: "dev-1") { calendar }

        let qty = try repo.createHabit(HabitDraft(name: "Water", kind: .quantity, quantityTarget: 500, quantityUnit: "ml", quantityIncrement: 250))

        // Non-finite inputs rejected on both add and exact.
        for bad in [Double.nan, .infinity, -.infinity] {
            #expect(throws: ValidationError.invalidQuantityValue) { try service.setQuantity(habitID: qty.id, on: today, add: bad) }
            #expect(throws: ValidationError.invalidQuantityValue) { try service.setQuantity(habitID: qty.id, on: today, exact: bad) }
        }
        #expect(throws: ValidationError.invalidQuantityValue) { try service.setQuantity(habitID: qty.id, on: today, exact: -0.001) }

        // Zero / negative zero on nonexistent row creates nothing.
        #expect(try service.setQuantity(habitID: qty.id, on: today, add: 0) == nil)
        #expect(try service.setQuantity(habitID: qty.id, on: today, exact: 0) == nil)
        #expect(try service.setQuantity(habitID: qty.id, on: today, exact: -0.0) == nil)
        #expect(try ctx.fetchCount(FetchDescriptor<HabitCheckIn>()) == 0)

        // Create, attach note, soft-delete via decrement, resurrect via add -> note preserved, single row.
        let created = try #require(try service.setQuantity(habitID: qty.id, on: today, add: 250))
        try service.setNote(habitID: qty.id, on: today, note: "Hydrated")
        clock.current = t0.addingTimeInterval(10)
        let zeroed = try #require(try service.setQuantity(habitID: qty.id, on: today, add: -250))
        #expect(zeroed.id == created.id)
        #expect(zeroed.value == 0)
        #expect(zeroed.deletedAt == clock.current)

        // Soft-deleted row refuses setting a new note, clearing returns nil without resurrecting.
        #expect(throws: StoreError.notFound) {
            try service.setNote(habitID: qty.id, on: today, note: "Should fail")
        }
        #expect(try service.setNote(habitID: qty.id, on: today, note: "   ") == nil)
        #expect(zeroed.deletedAt == clock.current)
        #expect(zeroed.note == "Hydrated")

        clock.current = t0.addingTimeInterval(20)
        let resurrected = try #require(try service.setQuantity(habitID: qty.id, on: today, add: 100))
        #expect(resurrected.id == created.id)
        #expect(resurrected.deletedAt == nil)
        #expect(resurrected.value == 100)
        #expect(resurrected.note == "Hydrated")
        #expect(try ctx.fetchCount(FetchDescriptor<HabitCheckIn>()) == 1)
    }

    @Test func quitRejectsCaseAndWhitespaceVariantsAndPreservesNoteOnSwitch() throws {
        let (container, ctx) = try makeInMemory()
        _ = container
        let clock = QAClock(t0)
        let calendar = DayKey.isoCalendar(timeZone: utc)
        let today = DayKey.dayKey(for: t0, calendar: calendar)
        let repo = HabitRepository(context: ctx, clock: clock, deviceID: "dev-1")
        let service = CheckInService(context: ctx, clock: clock, deviceID: "dev-1") { calendar }

        let quit = try repo.createHabit(HabitDraft(name: "No Soda", kind: .quit))
        for bad in ["", "CLEAN", "clean ", "slipped ", "done", "skip"] {
            #expect(throws: ValidationError.invalidQuitState) {
                try service.logQuit(habitID: quit.id, on: today, stateRaw: bad)
            }
        }
        #expect(try ctx.fetchCount(FetchDescriptor<HabitCheckIn>()) == 0)

        let row = try service.logQuit(habitID: quit.id, on: today, state: .clean)
        try service.setNote(habitID: quit.id, on: today, note: "Strong day")
        clock.current = t0.addingTimeInterval(30)
        let switched = try service.logQuit(habitID: quit.id, on: today, state: .slipped)
        #expect(switched.id == row.id)
        #expect(switched.stateRaw == QuitState.slipped.rawValue)
        #expect(switched.note == "Strong day")
        #expect(try ctx.fetchCount(FetchDescriptor<HabitCheckIn>()) == 1)
    }

    @Test func routineCompletionTracksStepAdditionsAndDeletionsWithoutDuplicates() throws {
        let (container, ctx) = try makeInMemory()
        _ = container
        let clock = QAClock(t0)
        let calendar = DayKey.isoCalendar(timeZone: utc)
        let today = DayKey.dayKey(for: t0, calendar: calendar)
        let repo = HabitRepository(context: ctx, clock: clock, deviceID: "dev-1")
        let service = CheckInService(context: ctx, clock: clock, deviceID: "dev-1") { calendar }

        let routine = try repo.createHabit(HabitDraft(name: "Night", kind: .routine, steps: ["Floss", "Read"]))
        // Safe no-op when nothing logged yet.
        try service.markRoutineNotDone(habitID: routine.id, on: today)
        #expect(try ctx.fetchCount(FetchDescriptor<RoutineStepCheckIn>()) == 0)

        try service.markRoutineDone(habitID: routine.id, on: today)
        var steps = try repo.activeSteps(for: routine.id)
        var stepCIs = try service.stepCheckIns(on: today).compactMap(\.snapshot)
        #expect(ScheduleEngine.isHabitCompleted(habit: routine.snapshot, steps: steps.map(\.snapshot), checkIns: [], stepCheckIns: stepCIs, on: today))

        // Adding a new step makes the routine incomplete until marked done again.
        let added = try repo.addStep(habitID: routine.id, title: "Journal")
        steps = try repo.activeSteps(for: routine.id)
        stepCIs = try service.stepCheckIns(on: today).compactMap(\.snapshot)
        #expect(!ScheduleEngine.isHabitCompleted(habit: routine.snapshot, steps: steps.map(\.snapshot), checkIns: [], stepCheckIns: stepCIs, on: today))

        try service.markRoutineDone(habitID: routine.id, on: today)
        stepCIs = try service.stepCheckIns(on: today).compactMap(\.snapshot)
        #expect(ScheduleEngine.isHabitCompleted(habit: routine.snapshot, steps: steps.map(\.snapshot), checkIns: [], stepCheckIns: stepCIs, on: today))
        #expect(try ctx.fetchCount(FetchDescriptor<RoutineStepCheckIn>()) == 3)

        // Deleting a step keeps remaining steps complete and creates no routine-level check-in.
        try repo.deleteStep(stepID: added.id)
        steps = try repo.activeSteps(for: routine.id)
        stepCIs = try service.stepCheckIns(on: today).compactMap(\.snapshot)
        #expect(ScheduleEngine.isHabitCompleted(habit: routine.snapshot, steps: steps.map(\.snapshot), checkIns: [], stepCheckIns: stepCIs, on: today))
        #expect(try ctx.fetchCount(FetchDescriptor<HabitCheckIn>()) == 0)
    }

    @Test func futureDateValidationRespectsLocalTimeZoneAndCoversClearNote() throws {
        let (container, ctx) = try makeInMemory()
        _ = container
        // 2026-12-20T23:30:00Z is Sunday in UTC, Monday in Asia/Tokyo (+09:00).
        let instant = Date(timeIntervalSince1970: 1_797_809_400)
        let clock = QAClock(instant)
        let tokyo = try #require(TimeZone(identifier: "Asia/Tokyo"))
        let tokyoCal = DayKey.isoCalendar(timeZone: tokyo)
        let utcCal = DayKey.isoCalendar(timeZone: utc)

        let repo = HabitRepository(context: ctx, clock: clock, deviceID: "dev-1")
        let bin = try repo.createHabit(HabitDraft(name: "Walk", kind: .binary))

        let monday = DayKey(year: 2026, month: 12, day: 21)
        let tuesday = DayKey(year: 2026, month: 12, day: 22)

        let utcService = CheckInService(context: ctx, clock: clock, deviceID: "dev-1") { utcCal }
        #expect(throws: ValidationError.futureDate) { try utcService.toggleBinary(habitID: bin.id, on: monday) }
        #expect(throws: ValidationError.futureDate) { try utcService.setNote(habitID: bin.id, on: monday, note: nil) }

        let tokyoService = CheckInService(context: ctx, clock: clock, deviceID: "dev-1") { tokyoCal }
        #expect((try tokyoService.toggleBinary(habitID: bin.id, on: monday)).deletedAt == nil)
        #expect(throws: ValidationError.futureDate) { try tokyoService.toggleBinary(habitID: bin.id, on: tuesday) }
    }

    // MARK: - AC-22.1 & NFR: App Group URL, container error safety, DEBUG perf seeder

    @Test func usesAppGroupContainerURLAndFailsWithSafeMessageOnInvalidPath() throws {
        let dir = FileManager.default.temporaryDirectory
            .appendingPathComponent("habito-qa-group-\(UUID().uuidString)", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: dir) }
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)

        let fakeFM = FakeAppGroupFileManager(groupURL: dir)
        let result = try HabitoStore.makeContainer(appGroupID: "group.com.example.habito", fileManager: fakeFM)
        #expect(result.usedAppGroup)
        #expect(result.storeURL == dir.appendingPathComponent(AppGroup.storeFileName, isDirectory: false))
        #expect(fakeFM.recordedProtections[dir.path(percentEncoded: false)] == .completeUntilFirstUserAuthentication)
        #expect(fakeFM.recordedProtections[result.storeURL.path(percentEncoded: false)] == .completeUntilFirstUserAuthentication)

        // Fallback when containerURL returns nil reports usedAppGroup == false.
        let nilGroupFM = FakeAppGroupFileManager(groupURL: nil)
        let fallbackDir = dir.appendingPathComponent("fallback-store.sqlite")
        let fallback = try HabitoStore.makeContainer(appGroupID: "group.missing", storeURL: fallbackDir, fileManager: nilGroupFM)
        #expect(!fallback.usedAppGroup)

        // Point storeURL beneath a regular file so directory creation fails with a safe message (no path leaked).
        let blockingFile = dir.appendingPathComponent("SECRET_FILE_PATH_MARKER")
        try Data("x".utf8).write(to: blockingFile)
        let invalidStoreURL = blockingFile.appendingPathComponent("Habito.store")
        do {
            _ = try HabitoStore.makeContainer(appGroupID: "group.bad", storeURL: invalidStoreURL)
            Issue.record("Expected containerCreationFailed")
        } catch let error as StoreError {
            #expect(error == .containerCreationFailed)
            #expect(!error.localizedDescription.contains("SECRET_FILE_PATH_MARKER"))
        }
    }

    #if DEBUG
    @Test func perfSeederHonorsFlagsAndIsIdempotent() throws {
        let (container, ctx) = try makeInMemory()
        _ = container
        let clock = QAClock(t0)
        let calendar = DayKey.isoCalendar(timeZone: utc)

        // Without flag: no writes.
        try HabitoPerfSeeder.seedIfRequested(
            arguments: ["habito"],
            in: ctx,
            deviceID: "perf-dev",
            habitCount: 12,
            checkInCount: 40,
            clock: clock,
            calendar: calendar
        )
        #expect(try ctx.fetchCount(FetchDescriptor<Habit>()) == 0)

        // With flag: seeds once; second call is idempotent.
        try HabitoPerfSeeder.seedIfRequested(
            arguments: [HabitoPerfSeeder.seedFlag],
            in: ctx,
            deviceID: "perf-dev",
            habitCount: 12,
            checkInCount: 40,
            clock: clock,
            calendar: calendar
        )
        #expect(try ctx.fetchCount(FetchDescriptor<Habit>()) == 12)
        #expect(try ctx.fetchCount(FetchDescriptor<HabitCheckIn>()) == 40)

        try HabitoPerfSeeder.seedIfRequested(
            arguments: [HabitoPerfSeeder.seedFlag],
            in: ctx,
            deviceID: "perf-dev",
            habitCount: 12,
            checkInCount: 40,
            clock: clock,
            calendar: calendar
        )
        #expect(try ctx.fetchCount(FetchDescriptor<Habit>()) == 12)
        #expect(try ctx.fetchCount(FetchDescriptor<HabitCheckIn>()) == 40)

        // With reset flag: wipes and reseeds cleanly.
        try HabitoPerfSeeder.seedIfRequested(
            arguments: [HabitoPerfSeeder.seedFlag, HabitoPerfSeeder.resetFlag],
            in: ctx,
            deviceID: "perf-dev",
            habitCount: 8,
            checkInCount: 20,
            clock: clock,
            calendar: calendar
        )
        #expect(try ctx.fetchCount(FetchDescriptor<Habit>()) == 8)
        #expect(try ctx.fetchCount(FetchDescriptor<HabitCheckIn>()) == 20)
    }
    #endif
}
