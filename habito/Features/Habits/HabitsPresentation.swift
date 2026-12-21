import Foundation

extension HabitKind {
    var displayName: String {
        switch self {
        case .binary: "Yes / No"
        case .quantity: "Quantity"
        case .quit: "Quit / Avoid"
        case .routine: "Routine"
        }
    }

    var systemImage: String {
        switch self {
        case .binary: "checkmark.circle"
        case .quantity: "number.circle"
        case .quit: "hand.raised"
        case .routine: "checklist"
        }
    }
}

extension HabitScheduleKind {
    var displayName: String {
        switch self {
        case .daily: "Daily"
        case .weekdays: "Weekdays"
        case .timesPerWeek: "Weekly Target"
        }
    }
}

extension HabitSchedule {
    var summaryText: String {
        switch self {
        case .daily:
            "Every day"
        case .weekdays(let days):
            WeekdayOption.summary(for: days)
        case .timesPerWeek(let count):
            count == 1 ? "1 time per week" : "\(count) times per week"
        }
    }
}

extension HabitIcon {
    var accessibilityName: String {
        switch self {
        case .checkmarkCircle: "Checkmark"
        case .drop: "Water Drop"
        case .flame: "Flame"
        case .figureWalk: "Walking"
        case .figureRun: "Running"
        case .figureYoga: "Mindfulness"
        case .dumbbell: "Dumbbell"
        case .heart: "Heart"
        case .moon: "Moon"
        case .sunMax: "Sun"
        case .book: "Book"
        case .pencil: "Pencil"
        case .brain: "Brain"
        case .cupAndSaucer: "Cup"
        case .forkKnife: "Utensils"
        case .leaf: "Leaf"
        case .pills: "Medication"
        case .bedDouble: "Sleep"
        case .sparkles: "Sparkles"
        case .star: "Star"
        case .bolt: "Bolt"
        case .clock: "Clock"
        case .timer: "Timer"
        case .nosign: "Avoid"
        case .handRaised: "Raised Hand"
        case .checklist: "Checklist"
        case .listBullet: "List"
        case .musicNote: "Music"
        case .paintpalette: "Art"
        case .graduationcap: "Study"
        case .briefcase: "Work"
        case .house: "Home"
        case .phoneDown: "No Phone"
        case .bicycle: "Cycling"
        case .shoeprints: "Steps"
        case .lungs: "Breathing"
        }
    }
}

enum WeekdayOption {
    struct Item: Identifiable, Sendable {
        let isoWeekday: Int
        let shortLabel: String
        let abbrevLabel: String
        let fullName: String
        var id: Int { isoWeekday }
    }

    static let all: [Item] = [
        Item(isoWeekday: 1, shortLabel: "M", abbrevLabel: "Mon", fullName: "Monday"),
        Item(isoWeekday: 2, shortLabel: "T", abbrevLabel: "Tue", fullName: "Tuesday"),
        Item(isoWeekday: 3, shortLabel: "W", abbrevLabel: "Wed", fullName: "Wednesday"),
        Item(isoWeekday: 4, shortLabel: "T", abbrevLabel: "Thu", fullName: "Thursday"),
        Item(isoWeekday: 5, shortLabel: "F", abbrevLabel: "Fri", fullName: "Friday"),
        Item(isoWeekday: 6, shortLabel: "S", abbrevLabel: "Sat", fullName: "Saturday"),
        Item(isoWeekday: 7, shortLabel: "S", abbrevLabel: "Sun", fullName: "Sunday"),
    ]

    static func summary(for isoWeekdays: Set<Int>) -> String {
        if isoWeekdays.count == 7 { return "Every day" }
        if isoWeekdays == [1, 2, 3, 4, 5] { return "Weekdays" }
        if isoWeekdays == [6, 7] { return "Weekends" }
        let labels = all
            .filter { isoWeekdays.contains($0.isoWeekday) }
            .map(\.abbrevLabel)
        return labels.isEmpty ? "No days" : labels.joined(separator: ", ")
    }
}

enum HabitsOrdering {
    /// Returns a complete permutation of `allIDs` with `id` swapped with its neighbor inside `sectionIDs`.
    static func swappedIDs(
        allIDs: [UUID],
        sectionIDs: [UUID],
        id: UUID,
        offset: Int
    ) -> [UUID]? {
        guard let sectionIndex = sectionIDs.firstIndex(of: id) else { return nil }
        let targetIndex = sectionIndex + offset
        guard sectionIDs.indices.contains(targetIndex) else { return nil }
        let neighborID = sectionIDs[targetIndex]
        guard let firstAllIndex = allIDs.firstIndex(of: id),
              let secondAllIndex = allIDs.firstIndex(of: neighborID)
        else {
            return nil
        }
        var updated = allIDs
        updated.swapAt(firstAllIndex, secondAllIndex)
        return updated
    }

    /// Returns a complete permutation of `allIDs` after applying a `List.onMove` operation to `sectionIDs`.
    static func movedIDs(
        allIDs: [UUID],
        sectionIDs: [UUID],
        from source: IndexSet,
        to destination: Int
    ) -> [UUID] {
        var reorderedSection = sectionIDs
        let movedElements = source.sorted().map { reorderedSection[$0] }
        for index in source.sorted(by: >) {
            reorderedSection.remove(at: index)
        }
        let removedBeforeDestination = source.filter { $0 < destination }.count
        let insertionIndex = max(0, min(reorderedSection.count, destination - removedBeforeDestination))
        reorderedSection.insert(contentsOf: movedElements, at: insertionIndex)

        let sectionSet = Set(sectionIDs)
        var iterator = reorderedSection.makeIterator()
        return allIDs.map { id in
            if sectionSet.contains(id), let next = iterator.next() {
                return next
            }
            return id
        }
    }
}

enum HabitEditorRoute: Identifiable {
    case create(groupID: UUID?)
    case edit(habitID: UUID)

    var id: String {
        switch self {
        case .create(let groupID):
            "create-\(groupID?.uuidString ?? "none")"
        case .edit(let habitID):
            "edit-\(habitID.uuidString)"
        }
    }
}

enum GroupEditorRoute: Identifiable {
    case create
    case rename(id: UUID, name: String)

    var id: String {
        switch self {
        case .create:
            "create"
        case .rename(let id, _):
            "rename-\(id.uuidString)"
        }
    }
}
