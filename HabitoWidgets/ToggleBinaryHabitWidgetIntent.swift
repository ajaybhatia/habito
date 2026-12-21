import AppIntents
import Foundation
import SwiftData

struct ToggleBinaryHabitWidgetIntent: AppIntent {
    static let title: LocalizedStringResource = "Toggle Habit"
    static let description = IntentDescription("Checks in or undoes a yes/no habit for today.")

    @Parameter(title: "Habit ID")
    var habitID: String

    init() {
        self.habitID = ""
    }

    init(habitID: String) {
        self.habitID = habitID
    }

    @MainActor
    func perform() async throws -> some IntentResult {
        guard let uuid = UUID(uuidString: habitID) else {
            throw WidgetActionError.unknownHabit
        }

        let environment = AppEnvironment.fromBundle()
        guard let store = try? HabitoStore.makeContainer(appGroupID: environment.appGroupID) else {
            throw WidgetActionError.storeUnavailable
        }

        let context = ModelContext(store.container)
        let descriptor = FetchDescriptor<Habit>(
            predicate: #Predicate { $0.id == uuid && $0.deletedAt == nil }
        )
        guard let habit = try? context.fetch(descriptor).first else {
            throw WidgetActionError.unknownHabit
        }
        guard habit.kind == .binary else {
            throw WidgetActionError.nonBinaryHabit
        }

        let defaults = AppGroup.userDefaults(for: environment.appGroupID)
        let deviceID = DeviceIdentifier.loadOrCreate(defaults: defaults)
        let service = CheckInService(context: context, deviceID: deviceID)
        let today = DayKey.dayKey(for: Date())

        do {
            _ = try service.toggleBinary(habitID: uuid, on: today)
        } catch StoreError.notFound {
            throw WidgetActionError.unknownHabit
        } catch ValidationError.invalidHabitKind {
            throw WidgetActionError.nonBinaryHabit
        } catch {
            throw WidgetActionError.updateFailed
        }

        WidgetReloadHelper.reloadAllTimelines()
        return .result()
    }
}

struct OpenHabitoTodayIntent: AppIntent {
    static let title: LocalizedStringResource = "Open Today"
    static let description = IntentDescription("Opens Habito to Today.")
    static let openAppWhenRun = true

    func perform() async throws -> some IntentResult & OpensIntent {
        .result(opensIntent: OpenURLIntent(WidgetSnapshot.todayDeepLinkURL))
    }
}
