import Foundation
import SwiftData
import Testing

struct ValidationTests {
    private static let secret = "SECRET_USER_INPUT_XYZ"

    @Test func validatesHabitFieldsAndBoundaries() {
        #expect(throws: ValidationError.habitNameEmpty) { try HabitValidator.validateHabitName("   \n") }
        #expect(throws: ValidationError.habitNameTooLong) { try HabitValidator.validateHabitName(String(repeating: "a", count: 61)) }
        #expect((try? HabitValidator.validateHabitName(String(repeating: "a", count: 60)))?.count == 60)

        #expect(throws: ValidationError.invalidIcon) { try HabitValidator.validateIcon(Self.secret) }
        #expect(throws: ValidationError.invalidColor) { try HabitValidator.validateColor(Self.secret) }

        #expect(throws: ValidationError.invalidQuantityTarget) {
            try HabitValidator.validateQuantity(target: 0, unit: "ml", increment: 1)
        }
        #expect(throws: ValidationError.invalidQuantityTarget) {
            try HabitValidator.validateQuantity(target: .nan, unit: "ml", increment: 1)
        }
        #expect(throws: ValidationError.invalidQuantityIncrement) {
            try HabitValidator.validateQuantity(target: 10, unit: "ml", increment: -1)
        }
        #expect(throws: ValidationError.quantityUnitEmpty) {
            try HabitValidator.validateQuantity(target: 10, unit: "  ", increment: 1)
        }
        #expect(throws: ValidationError.quantityUnitTooLong) {
            try HabitValidator.validateQuantity(target: 10, unit: String(repeating: "u", count: 21), increment: 1)
        }
        #expect((try? HabitValidator.validateQuantity(target: 1, unit: String(repeating: "u", count: 20), increment: 0.5)) != nil)

        #expect(throws: ValidationError.weekdaysEmpty) { try HabitValidator.validateSchedule(.weekdays([])) }
        #expect(throws: ValidationError.invalidWeekday) { try HabitValidator.validateSchedule(.weekdays([0])) }
        #expect(throws: ValidationError.invalidWeekday) { try HabitValidator.validateSchedule(.weekdays([8])) }
        #expect(throws: ValidationError.invalidTimesPerWeek) { try HabitValidator.validateSchedule(.timesPerWeek(0)) }
        #expect(throws: ValidationError.invalidTimesPerWeek) { try HabitValidator.validateSchedule(.timesPerWeek(8)) }
        #expect((try? HabitValidator.validateSchedule(.timesPerWeek(7))) == .timesPerWeek(7))
    }

    @Test func validatesRoutineStepsGroupsNotesAndQuitState() {
        #expect(throws: ValidationError.routineRequiresStep) { try HabitValidator.validateSteps([]) }
        #expect(throws: ValidationError.stepTitleEmpty) { try HabitValidator.validateStepTitle("   ") }
        #expect(throws: ValidationError.stepTitleTooLong) { try HabitValidator.validateStepTitle(String(repeating: "s", count: 81)) }
        #expect(throws: ValidationError.tooManyRoutineSteps) {
            try HabitValidator.validateSteps((0..<51).map { "Step \($0)" })
        }
        #expect((try? HabitValidator.validateSteps((0..<50).map { "Step \($0)" }))?.count == 50)

        #expect(throws: ValidationError.groupNameEmpty) { try HabitValidator.validateGroupName(" ") }
        #expect(throws: ValidationError.groupNameTooLong) { try HabitValidator.validateGroupName(String(repeating: "g", count: 41)) }
        #expect((try? HabitValidator.validateGroupName(String(repeating: "g", count: 40)))?.count == 40)

        #expect(throws: ValidationError.noteTooLong) { try HabitValidator.validateNote(String(repeating: "n", count: 281)) }
        #expect((try? HabitValidator.validateNote(String(repeating: "n", count: 280)))?.count == 280)
        #expect((try? HabitValidator.validateNote("  \n  ")) == nil)

        #expect(throws: ValidationError.invalidQuitState) { try HabitValidator.validateQuitState(Self.secret) }
    }

    @Test func rejectsControlBidiEmbeddedNewlinesAndCombiningMarkDoSWhileAllowingEmojiAndDevanagari() throws {
        let combiningDoS = "a" + String(repeating: "\u{0301}", count: 100_000)
        #expect(throws: ValidationError.habitNameTooLong) { try HabitValidator.validateHabitName(combiningDoS) }
        #expect(throws: ValidationError.noteTooLong) { try HabitValidator.validateNote(combiningDoS) }

        #expect(throws: ValidationError.invalidCharacters) { try HabitValidator.validateHabitName("Run\u{0000}now") }
        #expect(throws: ValidationError.invalidCharacters) { try HabitValidator.validateHabitName("\u{FEFF}Run") }
        #expect(throws: ValidationError.invalidCharacters) { try HabitValidator.validateHabitName("Run\u{202E}txt") }
        #expect(throws: ValidationError.invalidCharacters) { try HabitValidator.validateHabitName("Line1\nLine2") }
        #expect(throws: ValidationError.invalidCharacters) { try HabitValidator.validateGroupName("Group\nTwo") }
        #expect(throws: ValidationError.invalidCharacters) { try HabitValidator.validateStepTitle("Step\nTwo") }
        #expect(throws: ValidationError.invalidCharacters) { try HabitValidator.validateQuantity(target: 1, unit: "m\nl", increment: 1) }

        // Notes permit '\n' but still reject NUL, BOM, and bidi overrides/isolates.
        #expect((try? HabitValidator.validateNote("Line 1\nLine 2")) == "Line 1\nLine 2")
        #expect(throws: ValidationError.invalidCharacters) { try HabitValidator.validateNote("Note\u{0000}") }
        #expect(throws: ValidationError.invalidCharacters) { try HabitValidator.validateNote("Note\u{2066}x\u{2069}") }

        // Valid emoji ZWJ sequences and Hindi/Devanagari pass.
        #expect((try? HabitValidator.validateHabitName("सुबह की सैर 🧘🏽‍♂️")) == "सुबह की सैर 🧘🏽‍♂️")
        #expect((try? HabitValidator.validateQuantity(target: 2, unit: "कटोरी", increment: 1))?.unit == "कटोरी")

        // JSONDecoder also rejects out-of-range year strings before they reach validators.
        #expect(throws: DecodingError.self) {
            try JSONDecoder().decode(DayKey.self, from: Data("\"99999-01-01\"".utf8))
        }
    }

    @Test func failedRepositoryWritesLeaveStoreEmpty() throws {
        let store = try HabitoStore.makeContainer(appGroupID: "group.test.validation", inMemory: true)
        let repo = HabitRepository(context: store.container.mainContext, deviceID: "dev-1")

        #expect(throws: ValidationError.habitNameEmpty) {
            try repo.createHabit(HabitDraft(name: "  "))
        }
        #expect(throws: ValidationError.routineRequiresStep) {
            try repo.createHabit(HabitDraft(name: "Morning", kind: .routine, steps: []))
        }
        #expect(throws: ValidationError.invalidQuantityTarget) {
            try repo.createHabit(HabitDraft(name: "Water", kind: .quantity, quantityTarget: 0, quantityUnit: "ml", quantityIncrement: 100))
        }
        #expect(throws: ValidationError.groupNameEmpty) {
            try repo.createGroup(name: "")
        }

        #expect(try repo.activeHabits().isEmpty)
        #expect(try repo.activeGroups().isEmpty)
    }

    @Test func errorsExposeFixedSafeMessagesWithoutUserValues() {
        let allValidation: [ValidationError] = [
            .habitNameEmpty, .habitNameTooLong, .invalidIcon, .invalidColor,
            .invalidQuantityTarget, .invalidQuantityIncrement, .invalidQuantityValue,
            .quantityUnitEmpty, .quantityUnitTooLong, .weekdaysEmpty, .invalidWeekday,
            .invalidTimesPerWeek, .routineRequiresStep, .tooManyRoutineSteps,
            .stepTitleEmpty, .stepTitleTooLong, .groupNameEmpty, .groupNameTooLong,
            .noteTooLong, .invalidCharacters, .futureDate, .invalidDayKey,
            .invalidQuitState, .invalidHabitKind, .invalidReorderIDs, .stepsManagedSeparately,
        ]
        for error in allValidation {
            let message = error.localizedDescription
            #expect(!message.isEmpty)
            #expect(!message.contains(Self.secret))
        }

        for error in [StoreError.notFound, .saveFailed, .containerCreationFailed] {
            let message = error.localizedDescription
            #expect(!message.isEmpty)
            #expect(!message.contains(Self.secret))
        }
    }
}
