import SwiftData
import SwiftUI

struct InsightsView: View {
    @Query private var habits: [Habit]

    @Query(filter: #Predicate<RoutineStep> { $0.deletedAt == nil })
    private var steps: [RoutineStep]

    @Query(filter: #Predicate<HabitCheckIn> { $0.deletedAt == nil })
    private var checkIns: [HabitCheckIn]

    @Query(filter: #Predicate<RoutineStepCheckIn> { $0.deletedAt == nil })
    private var stepCheckIns: [RoutineStepCheckIn]

    @Environment(\.scenePhase) private var scenePhase
    @State private var today = DayKey.dayKey(for: Date(), calendar: DayKey.isoCalendar())

    init() {
        _habits = Query(
            filter: #Predicate<Habit> { $0.deletedAt == nil },
            sort: [
                SortDescriptor(\Habit.sortOrder),
                SortDescriptor(\Habit.createdAt),
            ]
        )
    }

    var body: some View {
        VStack(spacing: 0) {
            if habits.isEmpty {
                HabitoEmptyState(
                    title: "No Insights Yet",
                    systemImage: "chart.bar",
                    description: "Streaks and completion rates will appear here once you track habits."
                )
                .accessibilityElement(children: .combine)
                .accessibilityIdentifier("insights.empty")
            } else {
                insightsList
            }
        }
        .background(Color(.habitoBackground))
        .navigationTitle("Insights")
        .navigationDestination(for: UUID.self) { habitID in
            HabitInsightDetailView(habitID: habitID)
        }
        .onChange(of: scenePhase) { _, phase in
            if phase == .active {
                refreshToday()
            }
        }
        .onReceive(NotificationCenter.default.publisher(for: .NSCalendarDayChanged)) { _ in
            refreshToday()
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("insights.view")
    }

    private var insightsList: some View {
        let stepsByHabit = Dictionary(grouping: steps.map(\.snapshot), by: \.habitID)
        let checkInsByHabit = Dictionary(grouping: checkIns.compactMap(\.snapshot), by: \.habitID)
        let stepCheckInsByHabit = Dictionary(grouping: stepCheckIns.compactMap(\.snapshot), by: \.habitID)
        let rows = habits.map { habit in
            let snapshot = habit.snapshot
            let stats = HabitStatsEngine.stats(
                for: snapshot,
                steps: stepsByHabit[snapshot.id] ?? [],
                checkIns: checkInsByHabit[snapshot.id] ?? [],
                stepCheckIns: stepCheckInsByHabit[snapshot.id] ?? [],
                today: today
            )
            return (habit: snapshot, stats: stats)
        }

        return List {
            ForEach(rows, id: \.habit.id) { row in
                NavigationLink(value: row.habit.id) {
                    InsightHabitRow(habit: row.habit, stats: row.stats)
                }
                .listRowBackground(Color(.habitoSurface))
                .accessibilityIdentifier("insights.row.\(row.habit.id.uuidString.lowercased())")
            }
        }
        .listStyle(.insetGrouped)
        .scrollContentBackground(.hidden)
        .accessibilityIdentifier("insights.list")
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
        InsightsView()
    }
    .modelContainer(for: HabitoSchemaV1.models, inMemory: true)
}
