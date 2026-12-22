#if canImport(AppIntents)
import AppIntents
import Foundation
import SwiftData

struct HabitAppEntity: AppEntity, Sendable {
    static let typeDisplayRepresentation: TypeDisplayRepresentation = "Habit"
    static let defaultQuery = HabitEntityQuery()

    let id: UUID
    let name: String

    var displayRepresentation: DisplayRepresentation {
        DisplayRepresentation(title: "\(name)")
    }
}

struct HabitEntityQuery: EntityQuery {
    @MainActor
    func entities(for identifiers: [UUID]) async throws -> [HabitAppEntity] {
        guard let context = makeContext() else { return [] }
        let idSet = Set(identifiers)
        let habits = (try? HabitIntentService.activeHabits(in: context)) ?? []
        return habits
            .filter { idSet.contains($0.id) }
            .map { HabitAppEntity(id: $0.id, name: $0.name) }
    }

    @MainActor
    func suggestedEntities() async throws -> [HabitAppEntity] {
        guard let context = makeContext() else { return [] }
        let habits = (try? HabitIntentService.activeHabits(in: context)) ?? []
        return habits.map { HabitAppEntity(id: $0.id, name: $0.name) }
    }

    @MainActor
    private func makeContext() -> ModelContext? {
        let environment = AppEnvironment.fromBundle()
        guard let store = try? HabitoStore.makeContainer(appGroupID: environment.appGroupID) else {
            return nil
        }
        return ModelContext(store.container)
    }
}

struct CheckInHabitIntent: AppIntent {
    static let title: LocalizedStringResource = "Check In Habit"
    static let description = IntentDescription("Marks a habit as done for today.")

    @Parameter(title: "Habit")
    var habit: HabitAppEntity

    init() {}

    init(habit: HabitAppEntity) {
        self.habit = habit
    }

    @MainActor
    func perform() async throws -> some IntentResult & ProvidesDialog {
        let environment = AppEnvironment.fromBundle()
        guard let store = try? HabitoStore.makeContainer(appGroupID: environment.appGroupID) else {
            throw HabitIntentError.storeUnavailable
        }
        let context = ModelContext(store.container)
        let defaults = AppGroup.userDefaults(for: environment.appGroupID)
        let deviceID = DeviceIdentifier.loadOrCreate(defaults: defaults)
        let today = DayKey.dayKey(for: Date())

        let updated = try HabitIntentService.checkInHabit(
            habitID: habit.id,
            on: today,
            context: context,
            deviceID: deviceID
        )
        let privacyStore = PrivacySettingsStore(defaults: defaults)
        let label = ContentPrivacyRedactor.habitTitle(
            updated.name,
            isRedacted: privacyStore.isContentPrivacyEnabled
        )
        return .result(dialog: "Checked in \(label).")
    }
}

struct UndoCheckInIntent: AppIntent {
    static let title: LocalizedStringResource = "Undo Check-In"
    static let description = IntentDescription("Clears today's check-in for a habit.")

    @Parameter(title: "Habit")
    var habit: HabitAppEntity

    init() {}

    init(habit: HabitAppEntity) {
        self.habit = habit
    }

    @MainActor
    func perform() async throws -> some IntentResult & ProvidesDialog {
        let environment = AppEnvironment.fromBundle()
        guard let store = try? HabitoStore.makeContainer(appGroupID: environment.appGroupID) else {
            throw HabitIntentError.storeUnavailable
        }
        let context = ModelContext(store.container)
        let defaults = AppGroup.userDefaults(for: environment.appGroupID)
        let deviceID = DeviceIdentifier.loadOrCreate(defaults: defaults)
        let today = DayKey.dayKey(for: Date())

        let updated = try HabitIntentService.undoCheckIn(
            habitID: habit.id,
            on: today,
            context: context,
            deviceID: deviceID
        )
        let privacyStore = PrivacySettingsStore(defaults: defaults)
        let label = ContentPrivacyRedactor.habitTitle(
            updated.name,
            isRedacted: privacyStore.isContentPrivacyEnabled
        )
        return .result(dialog: "Undid check-in for \(label).")
    }
}

struct GetTodaySummaryIntent: AppIntent {
    static let title: LocalizedStringResource = "Get Today's Summary"
    static let description = IntentDescription("Returns today's habit completion summary.")

    init() {}

    @MainActor
    func perform() async throws -> some IntentResult & ReturnsValue<String> & ProvidesDialog {
        let environment = AppEnvironment.fromBundle()
        guard let store = try? HabitoStore.makeContainer(appGroupID: environment.appGroupID) else {
            throw HabitIntentError.storeUnavailable
        }
        let context = ModelContext(store.container)
        let privacyStore = PrivacySettingsStore(appGroupID: environment.appGroupID)
        let today = DayKey.dayKey(for: Date())

        let summary = try HabitIntentService.todaySummary(
            on: today,
            isContentPrivacyEnabled: privacyStore.isContentPrivacyEnabled,
            context: context
        )
        return .result(
            value: summary.summaryText,
            dialog: IntentDialog(stringLiteral: summary.summaryText)
        )
    }
}

struct LogWaterIntent: AppIntent {
    static let title: LocalizedStringResource = "Log Water"
    static let description = IntentDescription("Adds water intake to today's total.")

    @Parameter(title: "Amount (ml)", default: 250)
    var amountMl: Int

    init() {
        self.amountMl = WaterIntentService.defaultAmountMl
    }

    init(amountMl: Int = WaterIntentService.defaultAmountMl) {
        self.amountMl = amountMl
    }

    @MainActor
    func perform() async throws -> some IntentResult & ReturnsValue<Int> & ProvidesDialog {
        let environment = AppEnvironment.fromBundle()
        guard let store = try? HabitoStore.makeContainer(appGroupID: environment.appGroupID) else {
            throw WaterIntentError.storeUnavailable
        }
        let context = ModelContext(store.container)
        let defaults = AppGroup.userDefaults(for: environment.appGroupID)
        let deviceID = DeviceIdentifier.loadOrCreate(defaults: defaults)
        let privacyStore = PrivacySettingsStore(defaults: defaults)
        let today = DayKey.dayKey(for: Date())

        let result = try WaterIntentService.logWater(
            amountMl: amountMl,
            on: today,
            isContentPrivacyEnabled: privacyStore.isContentPrivacyEnabled,
            context: context,
            deviceID: deviceID
        )
        return .result(
            value: Int(result.totalMl.rounded()),
            dialog: IntentDialog(stringLiteral: result.dialogText)
        )
    }
}

struct AppendJournalIntent: AppIntent {
    static let title: LocalizedStringResource = "Append Journal"
    static let description = IntentDescription("Appends text to today's journal entry.")

    @Parameter(title: "Text")
    var text: String

    init() {
        self.text = ""
    }

    init(text: String) {
        self.text = text
    }

    @MainActor
    func perform() async throws -> some IntentResult & ProvidesDialog {
        let environment = AppEnvironment.fromBundle()
        guard let store = try? HabitoStore.makeContainer(appGroupID: environment.appGroupID) else {
            throw JournalIntentError.storeUnavailable
        }
        let context = ModelContext(store.container)
        let defaults = AppGroup.userDefaults(for: environment.appGroupID)
        let deviceID = DeviceIdentifier.loadOrCreate(defaults: defaults)
        let privacyStore = PrivacySettingsStore(defaults: defaults)
        let today = DayKey.dayKey(for: Date())

        let result = try JournalIntentService.appendJournal(
            text: text,
            on: today,
            isContentPrivacyEnabled: privacyStore.isContentPrivacyEnabled,
            context: context,
            deviceID: deviceID
        )
        return .result(dialog: IntentDialog(stringLiteral: result.dialogText))
    }
}

struct HabitoShortcutsProvider: AppShortcutsProvider {
    static var appShortcuts: [AppShortcut] {
        AppShortcut(
            intent: CheckInHabitIntent(),
            phrases: [
                "Check in a habit in \(.applicationName)",
                "Check in \(\.$habit) in \(.applicationName)",
            ],
            shortTitle: "Check In Habit",
            systemImageName: "checkmark.circle"
        )
        AppShortcut(
            intent: UndoCheckInIntent(),
            phrases: [
                "Undo check-in in \(.applicationName)",
                "Undo \(\.$habit) in \(.applicationName)",
            ],
            shortTitle: "Undo Check-In",
            systemImageName: "arrow.uturn.backward.circle"
        )
        AppShortcut(
            intent: GetTodaySummaryIntent(),
            phrases: [
                "Get today's summary in \(.applicationName)",
                "What's left today in \(.applicationName)",
            ],
            shortTitle: "Today's Summary",
            systemImageName: "list.bullet.clipboard"
        )
        AppShortcut(
            intent: LogWaterIntent(),
            phrases: [
                "Log water in \(.applicationName)",
                "Add water in \(.applicationName)",
            ],
            shortTitle: "Log Water",
            systemImageName: "drop.fill"
        )
        AppShortcut(
            intent: AppendJournalIntent(),
            phrases: [
                "Append to journal in \(.applicationName)",
                "Add a journal note in \(.applicationName)",
            ],
            shortTitle: "Append Journal",
            systemImageName: "note.text.badge.plus"
        )
    }
}
#endif
