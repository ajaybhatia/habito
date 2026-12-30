import Foundation
import SwiftData
import SwiftUI

enum TodayRoute: Hashable {
    case habits
}

struct TodayView: View {
    @Environment(\.modelContext) private var modelContext
    @Environment(\.appEnvironment) private var appEnvironment
    @Environment(\.scenePhase) private var scenePhase

    @Query private var activeHabits: [Habit]

    @State private var today = DayKey.dayKey(for: Date(), calendar: DayKey.isoCalendar())
    @State private var errorMessage: String?
    @State private var successHapticTrigger = 0

    init() {
        var descriptor = FetchDescriptor<Habit>(predicate: #Predicate { $0.deletedAt == nil })
        descriptor.fetchLimit = 1
        _activeHabits = Query(descriptor)
    }

    private var deviceID: String {
        DeviceIdentifier.loadOrCreate(defaults: AppGroup.userDefaults(for: appEnvironment.appGroupID))
    }

    var body: some View {
        Group {
            if activeHabits.isEmpty {
                TodayEmptyStateView(
                    onSelectTemplate: createFromTemplate
                )
            } else {
                DayTimelineView(dayKey: today, today: today)
            }
        }
        .background(Color(.habitoBackground))
        .navigationTitle("Today")
        .navigationDestination(for: TodayRoute.self) { route in
            switch route {
            case .habits:
                habitsDestination()
            }
        }
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                NavigationLink {
                    HistoryView()
                } label: {
                    Label("History", systemImage: "calendar")
                        .frame(minWidth: HabitoMetrics.minTapTarget, minHeight: HabitoMetrics.minTapTarget)
                }
                .accessibilityIdentifier("today.history")
            }
            ToolbarItem(placement: .topBarTrailing) {
                NavigationLink {
                    habitsDestination()
                } label: {
                    Label("Habits", systemImage: "list.bullet")
                        .frame(minWidth: HabitoMetrics.minTapTarget, minHeight: HabitoMetrics.minTapTarget)
                }
                .accessibilityIdentifier("today.habits")
            }
        }
        .sensoryFeedback(.success, trigger: successHapticTrigger)
        .onChange(of: scenePhase) { _, phase in
            if phase == .active {
                refreshToday()
            }
        }
        .onReceive(NotificationCenter.default.publisher(for: .NSCalendarDayChanged)) { _ in
            refreshToday()
        }
        .alert(
            "Could Not Create Habit",
            isPresented: Binding(
                get: { errorMessage != nil },
                set: { if !$0 { errorMessage = nil } }
            )
        ) {
            Button("OK", role: .cancel) {
                errorMessage = nil
            }
        } message: {
            Text(errorMessage ?? "")
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("today.view")
    }

    @ViewBuilder
    private func habitsDestination() -> some View {
        HabitsView(today: today)
    }

    private func createFromTemplate(_ template: StarterTemplate) {
        let repository = HabitRepository(context: modelContext, deviceID: deviceID)
        do {
            try repository.createHabit(template.draft)
            successHapticTrigger += 1
        } catch let error as ValidationError {
            errorMessage = error.errorDescription ?? StoreError.saveFailed.errorDescription
        } catch let error as StoreError {
            errorMessage = error.errorDescription ?? StoreError.saveFailed.errorDescription
        } catch {
            errorMessage = StoreError.saveFailed.errorDescription
        }
    }

    private func refreshToday() {
        let latest = DayKey.dayKey(for: Date(), calendar: DayKey.isoCalendar())
        if latest != today {
            today = latest
        }
    }
}

#Preview {
    NavigationStack {
        TodayView()
    }
    .modelContainer(for: HabitoSchemaV1.models, inMemory: true)
}
