import Foundation
import SwiftData
import SwiftUI

struct HabitsView: View {
    @Environment(\.modelContext) private var modelContext
    @Environment(\.appEnvironment) private var appEnvironment
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    @Query private var groups: [HabitGroup]
    @Query private var habits: [Habit]
    @Query private var steps: [RoutineStep]
    @Query private var checkIns: [HabitCheckIn]
    @Query private var stepCheckIns: [RoutineStepCheckIn]

    @State private var habitEditorRoute: HabitEditorRoute?
    @State private var groupEditorRoute: GroupEditorRoute?
    @State private var groupPendingDelete: HabitGroup?
    @State private var isReordering = false
    @State private var errorMessage: String?

    private let today: DayKey

    init(today: DayKey = DayKey.dayKey(for: Date())) {
        self.today = today
        let todayKey = today.rawValue
        _groups = Query(
            filter: #Predicate<HabitGroup> { $0.deletedAt == nil },
            sort: [SortDescriptor(\HabitGroup.sortOrder), SortDescriptor(\HabitGroup.createdAt)]
        )
        _habits = Query(
            filter: #Predicate<Habit> { $0.deletedAt == nil },
            sort: [SortDescriptor(\Habit.sortOrder), SortDescriptor(\Habit.createdAt)]
        )
        _steps = Query(
            filter: #Predicate<RoutineStep> { $0.deletedAt == nil },
            sort: [SortDescriptor(\RoutineStep.sortOrder), SortDescriptor(\RoutineStep.createdAt)]
        )
        _checkIns = Query(
            filter: #Predicate<HabitCheckIn> { $0.dayKey == todayKey && $0.deletedAt == nil }
        )
        _stepCheckIns = Query(
            filter: #Predicate<RoutineStepCheckIn> { $0.dayKey == todayKey && $0.deletedAt == nil }
        )
    }

    private var activeGroupIDs: Set<UUID> {
        Set(groups.map(\.id))
    }

    private var ungroupedHabits: [Habit] {
        habits.filter { habit in
            guard let groupID = habit.groupID else { return true }
            return !activeGroupIDs.contains(groupID)
        }
    }

    private var stepsByHabitID: [UUID: [StepSnapshot]] {
        Dictionary(grouping: steps.map(\.snapshot), by: \.habitID)
    }

    private var todayCheckInSnapshots: [CheckInSnapshot] {
        checkIns.compactMap(\.snapshot)
    }

    private var todayStepCheckInSnapshots: [StepCheckInSnapshot] {
        stepCheckIns.compactMap(\.snapshot)
    }

    var body: some View {
        content
            .navigationTitle("Habits")
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    if !habits.isEmpty || !groups.isEmpty {
                        Button(isReordering ? "Done" : "Reorder", action: toggleReordering)
                            .accessibilityIdentifier("habits.reorder")
                    }
                }
                ToolbarItemGroup(placement: .primaryAction) {
                    Button("New Group", systemImage: "folder.badge.plus", action: createGroup)
                        .accessibilityIdentifier("habits.addGroup")
                    Button("New Habit", systemImage: "plus", action: { createHabit(in: nil) })
                        .accessibilityIdentifier("habits.addHabit")
                }
            }
            .sheet(item: $habitEditorRoute) { route in
                HabitEditorView(route: route, groups: groups)
            }
            .sheet(item: $groupEditorRoute) { route in
                GroupEditorView(route: route)
            }
            .confirmationDialog(
                "Delete Group?",
                isPresented: Binding(
                    get: { groupPendingDelete != nil },
                    set: { if !$0 { groupPendingDelete = nil } }
                ),
                titleVisibility: .visible,
                presenting: groupPendingDelete
            ) { group in
                Button("Delete Group", role: .destructive) {
                    deleteGroup(group)
                }
                .accessibilityIdentifier("habits.group.confirmDelete")
                Button("Cancel", role: .cancel) {
                    groupPendingDelete = nil
                }
                .accessibilityIdentifier("habits.group.cancelDelete")
            } message: { group in
                Text("Deleting \"\(group.name)\" keeps its habits and moves them to Ungrouped.")
            }
            .accessibilityIdentifier("habits.view")
    }

    @ViewBuilder
    private var content: some View {
        if groups.isEmpty && habits.isEmpty {
            HabitoEmptyState(
                title: "No Habits Yet",
                systemImage: "checklist",
                description: "Create habits, routines, or groups to organize your day.",
                actionTitle: "New Habit",
                actionIdentifier: "habits.empty.addHabit",
                action: { createHabit(in: nil) }
            )
        } else {
            List {
                if let errorMessage {
                    Section {
                        Label(errorMessage, systemImage: "exclamationmark.triangle.fill")
                            .font(.subheadline)
                            .foregroundStyle(.red)
                            .accessibilityElement(children: .combine)
                            .accessibilityIdentifier("habits.error")
                    }
                }

                ForEach(Array(groups.enumerated()), id: \.element.id) { index, group in
                    let members = membersForGroup(group.id)
                    let progress = groupProgress(for: members)

                    Section {
                        if members.isEmpty {
                            Text("No habits in this group yet.")
                                .font(.subheadline)
                                .foregroundStyle(Color(.habitoTextSecondary))
                                .frame(minHeight: HabitoMetrics.minTapTarget, alignment: .leading)
                                .accessibilityIdentifier("habits.group.empty.\(group.id.uuidString)")
                        } else {
                            habitRows(for: members)
                        }
                    } header: {
                        HabitGroupHeaderView(
                            group: group,
                            completedCount: progress.done,
                            dueCount: progress.due,
                            memberCount: members.count,
                            isReordering: isReordering,
                            canMoveUp: index > 0,
                            canMoveDown: index < groups.count - 1,
                            onAddHabit: { createHabit(in: group.id) },
                            onRename: { groupEditorRoute = .rename(id: group.id, name: group.name) },
                            onMoveUp: { moveGroup(group.id, offset: -1) },
                            onMoveDown: { moveGroup(group.id, offset: 1) },
                            onDelete: { groupPendingDelete = group }
                        )
                    }
                }

                if !ungroupedHabits.isEmpty {
                    Section {
                        habitRows(for: ungroupedHabits)
                    } header: {
                        Text(groups.isEmpty ? "Habits" : "Ungrouped")
                            .font(.headline)
                            .foregroundStyle(Color(.habitoTextPrimary))
                            .textCase(nil)
                            .accessibilityIdentifier("habits.section.ungrouped")
                    }
                }
            }
            .listStyle(.insetGrouped)
            .environment(\.editMode, .constant(isReordering ? .active : .inactive))
        }
    }

    @ViewBuilder
    private func habitRows(for sectionHabits: [Habit]) -> some View {
        let sectionIDs = sectionHabits.map(\.id)
        ForEach(Array(sectionHabits.enumerated()), id: \.element.id) { index, habit in
            let stepCount = stepsByHabitID[habit.id]?.count ?? 0
            HabitRowView(
                habit: habit,
                stepCount: stepCount,
                isReordering: isReordering,
                canMoveUp: index > 0,
                canMoveDown: index < sectionHabits.count - 1,
                onTap: { habitEditorRoute = .edit(habitID: habit.id) },
                onMoveUp: { moveHabit(habit.id, within: sectionIDs, offset: -1) },
                onMoveDown: { moveHabit(habit.id, within: sectionIDs, offset: 1) }
            )
        }
        .onMove { source, destination in
            reorderHabits(within: sectionIDs, from: source, to: destination)
        }
    }

    private func membersForGroup(_ groupID: UUID) -> [Habit] {
        habits.filter { $0.groupID == groupID }
    }

    private func groupProgress(for members: [Habit]) -> (done: Int, due: Int) {
        let snapshots = members.map(\.snapshot)
        let dueMembers = ScheduleEngine.dueHabits(from: snapshots, on: today)
        let todayChecks = todayCheckInSnapshots
        let todayStepChecks = todayStepCheckInSnapshots
        let stepMap = stepsByHabitID

        let doneCount = dueMembers.reduce(0) { total, habit in
            let isDone = ScheduleEngine.isHabitCompleted(
                habit: habit,
                steps: stepMap[habit.id] ?? [],
                checkIns: todayChecks,
                stepCheckIns: todayStepChecks,
                on: today
            )
            return total + (isDone ? 1 : 0)
        }
        return (doneCount, dueMembers.count)
    }

    private func makeRepository() -> HabitRepository {
        let deviceID = DeviceIdentifier.loadOrCreate(
            defaults: AppGroup.userDefaults(for: appEnvironment.appGroupID)
        )
        return HabitRepository(context: modelContext, deviceID: deviceID)
    }

    private func toggleReordering() {
        withAnimation(reduceMotion ? nil : .snappy(duration: 0.2)) {
            isReordering.toggle()
        }
    }

    private func createHabit(in groupID: UUID?) {
        habitEditorRoute = .create(groupID: groupID)
    }

    private func createGroup() {
        groupEditorRoute = .create
    }

    private func deleteGroup(_ group: HabitGroup) {
        let repository = makeRepository()
        do {
            try repository.deleteGroup(id: group.id)
            errorMessage = nil
        } catch let error as StoreError {
            errorMessage = error.errorDescription
        } catch {
            errorMessage = StoreError.saveFailed.errorDescription
        }
        groupPendingDelete = nil
    }

    private func moveGroup(_ id: UUID, offset: Int) {
        let ids = groups.map(\.id)
        guard let reordered = HabitsOrdering.swappedIDs(allIDs: ids, sectionIDs: ids, id: id, offset: offset) else {
            return
        }
        let repository = makeRepository()
        do {
            try repository.reorderGroups(orderedIDs: reordered)
            errorMessage = nil
        } catch let error as ValidationError {
            errorMessage = error.errorDescription
        } catch let error as StoreError {
            errorMessage = error.errorDescription
        } catch {
            errorMessage = StoreError.saveFailed.errorDescription
        }
    }

    private func moveHabit(_ id: UUID, within sectionIDs: [UUID], offset: Int) {
        let allIDs = habits.map(\.id)
        guard let reordered = HabitsOrdering.swappedIDs(allIDs: allIDs, sectionIDs: sectionIDs, id: id, offset: offset) else {
            return
        }
        commitHabitReorder(reordered)
    }

    private func reorderHabits(within sectionIDs: [UUID], from source: IndexSet, to destination: Int) {
        let allIDs = habits.map(\.id)
        let reordered = HabitsOrdering.movedIDs(allIDs: allIDs, sectionIDs: sectionIDs, from: source, to: destination)
        commitHabitReorder(reordered)
    }

    private func commitHabitReorder(_ orderedIDs: [UUID]) {
        let repository = makeRepository()
        do {
            try repository.reorderHabits(orderedIDs: orderedIDs)
            errorMessage = nil
        } catch let error as ValidationError {
            errorMessage = error.errorDescription
        } catch let error as StoreError {
            errorMessage = error.errorDescription
        } catch {
            errorMessage = StoreError.saveFailed.errorDescription
        }
    }
}

#Preview {
    NavigationStack {
        HabitsView()
    }
    .modelContainer(for: HabitoSchemaV1.models, inMemory: true)
}
