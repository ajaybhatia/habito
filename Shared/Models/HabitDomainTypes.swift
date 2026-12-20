import Foundation

nonisolated protocol SyncRecord: AnyObject {
    var id: UUID { get }
    var updatedAt: Date { get set }
    var deletedAt: Date? { get set }
    var isDirty: Bool { get set }
    var modifiedByDeviceID: String { get set }
}

nonisolated enum HabitKind: String, CaseIterable, Codable, Sendable, Identifiable {
    case binary
    case quantity
    case quit
    case routine

    var id: String { rawValue }
}

nonisolated enum HabitScheduleKind: String, CaseIterable, Codable, Sendable {
    case daily
    case weekdays
    case timesPerWeek
}

nonisolated enum HabitSchedule: Equatable, Hashable, Sendable {
    case daily
    case weekdays(Set<Int>)
    case timesPerWeek(Int)

    var kind: HabitScheduleKind {
        switch self {
        case .daily: .daily
        case .weekdays: .weekdays
        case .timesPerWeek: .timesPerWeek
        }
    }

    var sortedWeekdays: [Int] {
        switch self {
        case .weekdays(let days): days.sorted()
        case .daily, .timesPerWeek: []
        }
    }

    var timesPerWeekValue: Int {
        switch self {
        case .timesPerWeek(let count): count
        case .daily, .weekdays: 0
        }
    }

    static func from(rawKind: String, weekdays: [Int], timesPerWeek: Int) -> HabitSchedule {
        switch HabitScheduleKind(rawValue: rawKind) {
        case .weekdays:
            .weekdays(Set(weekdays))
        case .timesPerWeek:
            .timesPerWeek(timesPerWeek)
        case .daily, .none:
            .daily
        }
    }
}

nonisolated enum CheckInState: String, CaseIterable, Codable, Sendable {
    case done
    case clean
    case slipped
}

nonisolated enum QuitState: String, CaseIterable, Codable, Sendable {
    case clean
    case slipped

    var checkInState: CheckInState {
        switch self {
        case .clean: .clean
        case .slipped: .slipped
        }
    }
}

/// Curated SF Symbol names permitted for habits.
nonisolated enum HabitIcon: String, CaseIterable, Codable, Sendable, Identifiable {
    case checkmarkCircle = "checkmark.circle.fill"
    case drop = "drop.fill"
    case flame = "flame.fill"
    case figureWalk = "figure.walk"
    case figureRun = "figure.run"
    case figureYoga = "figure.mind.and.body"
    case dumbbell = "dumbbell.fill"
    case heart = "heart.fill"
    case moon = "moon.fill"
    case sunMax = "sun.max.fill"
    case book = "book.fill"
    case pencil = "pencil"
    case brain = "brain.head.profile"
    case cupAndSaucer = "cup.and.saucer.fill"
    case forkKnife = "fork.knife"
    case leaf = "leaf.fill"
    case pills = "pills.fill"
    case bedDouble = "bed.double.fill"
    case sparkles = "sparkles"
    case star = "star.fill"
    case bolt = "bolt.fill"
    case clock = "clock.fill"
    case timer = "timer"
    case nosign = "nosign"
    case handRaised = "hand.raised.fill"
    case checklist = "checklist"
    case listBullet = "list.bullet"
    case musicNote = "music.note"
    case paintpalette = "paintpalette.fill"
    case graduationcap = "graduationcap.fill"
    case briefcase = "briefcase.fill"
    case house = "house.fill"
    case phoneDown = "iphone.slash"
    case bicycle = "bicycle"
    case shoeprints = "shoeprints.fill"
    case lungs = "lungs.fill"

    var id: String { rawValue }

    private static let allowedRawValues: Set<String> = Set(allCases.map(\.rawValue))

    static func isValid(_ name: String) -> Bool {
        allowedRawValues.contains(name)
    }
}

nonisolated enum ValidationLimits {
    static let habitNameMaxLength = 60
    static let quantityUnitMaxLength = 20
    static let stepTitleMaxLength = 80
    static let maxRoutineSteps = 50
    static let groupNameMaxLength = 40
    static let noteMaxLength = 280
    static let maxBytesPerGrapheme = 32
    static let timesPerWeekRange = 1...7
    static let isoWeekdayRange = 1...7
}

/// Errors carry fixed messages with no user-entered values.
nonisolated enum ValidationError: Error, Sendable, Equatable, LocalizedError {
    case habitNameEmpty
    case habitNameTooLong
    case invalidIcon
    case invalidColor
    case invalidQuantityTarget
    case invalidQuantityIncrement
    case invalidQuantityValue
    case quantityUnitEmpty
    case quantityUnitTooLong
    case weekdaysEmpty
    case invalidWeekday
    case invalidTimesPerWeek
    case routineRequiresStep
    case tooManyRoutineSteps
    case stepTitleEmpty
    case stepTitleTooLong
    case groupNameEmpty
    case groupNameTooLong
    case noteTooLong
    case invalidCharacters
    case futureDate
    case invalidDayKey
    case invalidQuitState
    case invalidHabitKind
    case invalidReorderIDs
    case stepsManagedSeparately

    var errorDescription: String? {
        switch self {
        case .habitNameEmpty:
            "Habit name cannot be empty."
        case .habitNameTooLong:
            "Habit name must be 60 characters or fewer."
        case .invalidIcon:
            "Choose an icon from the supported list."
        case .invalidColor:
            "Choose a color from the supported palette."
        case .invalidQuantityTarget:
            "Target must be greater than zero."
        case .invalidQuantityIncrement:
            "Increment must be greater than zero."
        case .invalidQuantityValue:
            "Value must be a finite number zero or greater."
        case .quantityUnitEmpty:
            "Unit label cannot be empty."
        case .quantityUnitTooLong:
            "Unit label must be 20 characters or fewer."
        case .weekdaysEmpty:
            "Select at least one weekday."
        case .invalidWeekday:
            "Weekdays must be between Monday and Sunday."
        case .invalidTimesPerWeek:
            "Weekly target must be between 1 and 7 times."
        case .routineRequiresStep:
            "A routine must have at least one step."
        case .tooManyRoutineSteps:
            "A routine can have at most 50 steps."
        case .stepTitleEmpty:
            "Step title cannot be empty."
        case .stepTitleTooLong:
            "Step title must be 80 characters or fewer."
        case .groupNameEmpty:
            "Group name cannot be empty."
        case .groupNameTooLong:
            "Group name must be 40 characters or fewer."
        case .noteTooLong:
            "Note must be 280 characters or fewer."
        case .invalidCharacters:
            "Text contains unsupported control characters."
        case .futureDate:
            "Cannot record check-ins for a future date."
        case .invalidDayKey:
            "Date is not valid."
        case .invalidQuitState:
            "Quit check-in state must be clean or slipped."
        case .invalidHabitKind:
            "This action is not valid for the habit type."
        case .invalidReorderIDs:
            "Reorder list contains invalid or duplicate items."
        case .stepsManagedSeparately:
            "Edit existing routine steps individually."
        }
    }
}

/// Errors carry fixed messages with no user-entered values or file paths.
nonisolated enum StoreError: Error, Sendable, Equatable, LocalizedError {
    case notFound
    case saveFailed
    case containerCreationFailed

    var errorDescription: String? {
        switch self {
        case .notFound:
            "The requested item could not be found."
        case .saveFailed:
            "Changes could not be saved. Please try again."
        case .containerCreationFailed:
            "Local storage could not be initialized."
        }
    }
}

nonisolated struct HabitDraft: Sendable, Equatable {
    var name: String
    var iconName: String
    var colorName: String
    var kind: HabitKind
    var schedule: HabitSchedule
    var quantityTarget: Double?
    var quantityUnit: String?
    var quantityIncrement: Double?
    var groupID: UUID?
    /// On create (or converting a habit with no active steps to a routine): initial steps.
    /// On update of a routine that already has active steps: must be `nil`; use step mutation methods.
    var steps: [String]?

    init(
        name: String,
        iconName: String = HabitIcon.checkmarkCircle.rawValue,
        colorName: String = HabitColor.teal.rawValue,
        kind: HabitKind = .binary,
        schedule: HabitSchedule = .daily,
        quantityTarget: Double? = nil,
        quantityUnit: String? = nil,
        quantityIncrement: Double? = nil,
        groupID: UUID? = nil,
        steps: [String]? = nil
    ) {
        self.name = name
        self.iconName = iconName
        self.colorName = colorName
        self.kind = kind
        self.schedule = schedule
        self.quantityTarget = quantityTarget
        self.quantityUnit = quantityUnit
        self.quantityIncrement = quantityIncrement
        self.groupID = groupID
        self.steps = steps
    }
}

nonisolated enum HabitValidator {
    static func validateHabitName(_ raw: String) throws -> String {
        try validateText(
            raw,
            maxLength: ValidationLimits.habitNameMaxLength,
            allowNewlines: false,
            emptyError: .habitNameEmpty,
            tooLongError: .habitNameTooLong
        )
    }

    static func validateGroupName(_ raw: String) throws -> String {
        try validateText(
            raw,
            maxLength: ValidationLimits.groupNameMaxLength,
            allowNewlines: false,
            emptyError: .groupNameEmpty,
            tooLongError: .groupNameTooLong
        )
    }

    static func validateStepTitle(_ raw: String) throws -> String {
        try validateText(
            raw,
            maxLength: ValidationLimits.stepTitleMaxLength,
            allowNewlines: false,
            emptyError: .stepTitleEmpty,
            tooLongError: .stepTitleTooLong
        )
    }

    static func validateSteps(_ rawSteps: [String]) throws -> [String] {
        guard !rawSteps.isEmpty else { throw ValidationError.routineRequiresStep }
        guard rawSteps.count <= ValidationLimits.maxRoutineSteps else {
            throw ValidationError.tooManyRoutineSteps
        }
        return try rawSteps.map(validateStepTitle)
    }

    static func validateIcon(_ raw: String) throws -> String {
        guard HabitIcon.isValid(raw) else { throw ValidationError.invalidIcon }
        return raw
    }

    static func validateColor(_ raw: String) throws -> String {
        guard HabitColor(rawValue: raw) != nil else { throw ValidationError.invalidColor }
        return raw
    }

    static func validateSchedule(_ schedule: HabitSchedule) throws -> HabitSchedule {
        switch schedule {
        case .daily:
            return .daily
        case .weekdays(let days):
            guard !days.isEmpty else { throw ValidationError.weekdaysEmpty }
            guard days.allSatisfy({ ValidationLimits.isoWeekdayRange.contains($0) }) else {
                throw ValidationError.invalidWeekday
            }
            return .weekdays(days)
        case .timesPerWeek(let count):
            guard ValidationLimits.timesPerWeekRange.contains(count) else {
                throw ValidationError.invalidTimesPerWeek
            }
            return .timesPerWeek(count)
        }
    }

    static func validateQuantity(
        target: Double?,
        unit: String?,
        increment: Double?
    ) throws -> (target: Double, unit: String, increment: Double) {
        guard let target, target.isFinite, target > 0 else {
            throw ValidationError.invalidQuantityTarget
        }
        guard let increment, increment.isFinite, increment > 0 else {
            throw ValidationError.invalidQuantityIncrement
        }
        let trimmedUnit = try validateText(
            unit ?? "",
            maxLength: ValidationLimits.quantityUnitMaxLength,
            allowNewlines: false,
            emptyError: .quantityUnitEmpty,
            tooLongError: .quantityUnitTooLong
        )
        return (target, trimmedUnit, increment)
    }

    static func validateNote(_ raw: String?) throws -> String? {
        guard let raw else { return nil }
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.isEmpty {
            return nil
        }
        return try validateText(
            trimmed,
            maxLength: ValidationLimits.noteMaxLength,
            allowNewlines: true,
            emptyError: .noteTooLong,
            tooLongError: .noteTooLong
        )
    }

    static func validateNotFuture(_ dayKey: DayKey, today: DayKey) throws {
        guard DayKey(rawValue: dayKey.rawValue) != nil,
              DayKey(rawValue: today.rawValue) != nil
        else {
            throw ValidationError.invalidDayKey
        }
        guard dayKey <= today else {
            throw ValidationError.futureDate
        }
    }

    private static func validateText(
        _ raw: String,
        maxLength: Int,
        allowNewlines: Bool,
        emptyError: ValidationError,
        tooLongError: ValidationError
    ) throws -> String {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { throw emptyError }
        let maxBytes = maxLength * ValidationLimits.maxBytesPerGrapheme
        guard trimmed.utf8.count <= maxBytes, trimmed.count <= maxLength else {
            throw tooLongError
        }
        for scalar in trimmed.unicodeScalars {
            let value = scalar.value
            if allowNewlines && value == 0x0A {
                continue
            }
            let isControl = value <= 0x1F || (0x7F...0x9F).contains(value)
            let isBOM = value == 0xFEFF
            let isBidiOverrideOrIsolate = (0x202A...0x202E).contains(value) || (0x2066...0x2069).contains(value)
            if isControl || isBOM || isBidiOverrideOrIsolate {
                throw ValidationError.invalidCharacters
            }
        }
        return trimmed
    }

    static func validateQuitState(_ raw: String) throws -> QuitState {
        guard let state = QuitState(rawValue: raw) else {
            throw ValidationError.invalidQuitState
        }
        return state
    }
}

nonisolated struct HabitGroupSnapshot: Sendable, Equatable, Identifiable {
    let id: UUID
    let name: String
    let sortOrder: Int
    let createdAt: Date
    let updatedAt: Date
    let deletedAt: Date?
    let isDirty: Bool
    let modifiedByDeviceID: String
}

nonisolated struct HabitSnapshot: Sendable, Equatable, Identifiable {
    let id: UUID
    let name: String
    let iconName: String
    let colorName: String
    let kind: HabitKind
    let schedule: HabitSchedule
    let quantityTarget: Double?
    let quantityUnit: String?
    let quantityIncrement: Double?
    let groupID: UUID?
    let sortOrder: Int
    let createdAt: Date
    let updatedAt: Date
    let deletedAt: Date?
    let isDirty: Bool
    let modifiedByDeviceID: String

    var color: HabitColor? {
        HabitColor(rawValue: colorName)
    }

    init(
        id: UUID,
        name: String,
        iconName: String = HabitIcon.checkmarkCircle.rawValue,
        colorName: String = HabitColor.teal.rawValue,
        kind: HabitKind,
        schedule: HabitSchedule = .daily,
        quantityTarget: Double? = nil,
        quantityUnit: String? = nil,
        quantityIncrement: Double? = nil,
        groupID: UUID? = nil,
        sortOrder: Int = 0,
        createdAt: Date = Date(timeIntervalSince1970: 0),
        updatedAt: Date = Date(timeIntervalSince1970: 0),
        deletedAt: Date? = nil,
        isDirty: Bool = false,
        modifiedByDeviceID: String = ""
    ) {
        self.id = id
        self.name = name
        self.iconName = iconName
        self.colorName = colorName
        self.kind = kind
        self.schedule = schedule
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
}

nonisolated struct StepSnapshot: Sendable, Equatable, Identifiable {
    let id: UUID
    let habitID: UUID
    let title: String
    let sortOrder: Int
    let createdAt: Date
    let updatedAt: Date
    let deletedAt: Date?
    let isDirty: Bool
    let modifiedByDeviceID: String
}

nonisolated struct CheckInSnapshot: Sendable, Equatable, Identifiable {
    let id: UUID
    let habitID: UUID
    let dayKey: DayKey
    let state: CheckInState
    let value: Double?
    let note: String?
    let createdAt: Date
    let updatedAt: Date
    let deletedAt: Date?
    let isDirty: Bool
    let modifiedByDeviceID: String
}

nonisolated struct StepCheckInSnapshot: Sendable, Equatable, Identifiable {
    let id: UUID
    let habitID: UUID
    let stepID: UUID
    let dayKey: DayKey
    let done: Bool
    let updatedAt: Date
    let deletedAt: Date?
    let isDirty: Bool
    let modifiedByDeviceID: String
}
