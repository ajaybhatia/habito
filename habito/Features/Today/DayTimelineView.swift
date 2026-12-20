import Foundation
import SwiftData
import SwiftUI

struct DayTimelineView: View {
    let dayKey: DayKey
    let today: DayKey
    let calendar: Calendar
    let emptyStateIdentifier: String?

    @Environment(\.modelContext) private var modelContext
    @Environment(\.appEnvironment) private var appEnvironment
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    @Query private var groups: [HabitGroup]
    @Query private var habits: [Habit]
    @Query private var steps: [RoutineStep]
    @Query private var checkIns: [HabitCheckIn]
    @Query private var stepCheckIns: [RoutineStepCheckIn]

    @State private var quantitySheetHabit: HabitSnapshot?
    @State private var noteSheetHabit: HabitSnapshot?
    @State private var pendingDeleteHabit: HabitSnapshot?
    @State private var errorMessage: String?
    @State private var successHapticTrigger = 0

    init(
        dayKey: DayKey,
        today: DayKey = DayKey.dayKey(for: Date()),
        calendar: Calendar = DayKey.isoCalendar(),
        emptyStateIdentifier: String? = nil
    ) {
        self.dayKey = dayKey
        self.today = today
        self.calendar = calendar
        self.emptyStateIdentifier = emptyStateIdentifier

        let weekStartRaw = dayKey.weekStart(calendar: calendar).rawValue
        let weekEndRaw = dayKey.weekEnd(calendar: calendar).rawValue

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
            filter: #Predicate<HabitCheckIn> {
                $0.deletedAt == nil && $0.dayKey >= weekStartRaw && $0.dayKey <= weekEndRaw
            }
        )
        _stepCheckIns = Query(
            filter: #Predicate<RoutineStepCheckIn> {
                $0.deletedAt == nil && $0.dayKey >= weekStartRaw && $0.dayKey <= weekEndRaw
            }
        )
    }

    private var isFuture: Bool {
        dayKey > today
    }

    private var deviceID: String {
        DeviceIdentifier.loadOrCreate(defaults: AppGroup.userDefaults(for: appEnvironment.appGroupID))
    }

    private var checkInService: CheckInService {
        CheckInService(
            context: modelContext,
            deviceID: deviceID,
            calendarProvider: { calendar }
        )
    }

    private var repository: HabitRepository {
        HabitRepository(context: modelContext, deviceID: deviceID)
    }

    var body: some View {
        let groupSnapshots = groups.map(\.snapshot)
        let habitSnapshots = habits.map(\.snapshot)
        let stepSnapshots = steps.map(\.snapshot)
        let checkInSnapshots = checkIns.compactMap(\.snapshot)
        let stepCheckInSnapshots = stepCheckIns.compactMap(\.snapshot)

        let dueHabits = ScheduleEngine.dueHabits(from: habitSnapshots, on: dayKey, calendar: calendar)
        let progress = HabitStatsEngine.dayProgress(
            habits: habitSnapshots,
            steps: stepSnapshots,
            checkIns: checkInSnapshots,
            stepCheckIns: stepCheckInSnapshots,
            on: dayKey,
            calendar: calendar
        )
        let stepsByHabit = Dictionary(grouping: stepSnapshots, by: \.habitID)
        let dayCheckInsByHabit = Dictionary(
            checkInSnapshots
                .filter { $0.dayKey == dayKey }
                .map { ($0.habitID, $0) },
            uniquingKeysWith: { first, _ in first }
        )
        let checkInsByHabit = Dictionary(grouping: checkInSnapshots, by: \.habitID)
        let stepCheckInsByHabit = Dictionary(grouping: stepCheckInSnapshots, by: \.habitID)
        let doneStepIDsByHabit = Dictionary(
            grouping: stepCheckInSnapshots.filter { $0.dayKey == dayKey && $0.done },
            by: \.habitID
        ).mapValues { Set($0.map(\.stepID)) }

        let activeGroupIDs = Set(groupSnapshots.map(\.id))
        let visibleGroups: [(group: HabitGroupSnapshot, habits: [HabitSnapshot], progress: ProgressCount?)] = groupSnapshots.compactMap { group in
            let members = dueHabits.filter { $0.groupID == group.id }
            guard !members.isEmpty else { return nil }
            let groupProgress = progressCount(
                for: members,
                dayCheckInsByHabit: dayCheckInsByHabit,
                stepsByHabit: stepsByHabit,
                doneStepIDsByHabit: doneStepIDsByHabit
            )
            return (group: group, habits: members, progress: groupProgress)
        }
        let ungroupedHabits = dueHabits.filter { habit in
            guard let groupID = habit.groupID else { return true }
            return !activeGroupIDs.contains(groupID)
        }

        Group {
            if dueHabits.isEmpty {
                let emptyState = HabitoEmptyState(
                    title: "Nothing Due",
                    systemImage: "calendar",
                    description: dayKey == today
                        ? "No habits are scheduled for today."
                        : isFuture
                            ? "No habits are scheduled for \(InsightFormatting.formattedDay(dayKey, calendar: calendar))."
                            : "No habits were scheduled for \(InsightFormatting.formattedDay(dayKey, calendar: calendar))."
                )
                if let emptyStateIdentifier {
                    VStack(spacing: 0) {
                        emptyState
                    }
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .accessibilityElement(children: .contain)
                    .accessibilityIdentifier(emptyStateIdentifier)
                } else {
                    emptyState
                }
            } else {
                List {
                    Section {
                        summaryCard(progress: progress)
                            .listRowInsets(EdgeInsets())
                            .listRowBackground(Color.clear)
                    }

                    ForEach(visibleGroups, id: \.group.id) { section in
                        let sectionID = "today.group.\(section.group.id.uuidString.lowercased())"
                        Section {
                            ForEach(section.habits) { habit in
                                habitRow(
                                    habit: habit,
                                    steps: stepsByHabit[habit.id] ?? [],
                                    dayCheckIn: dayCheckInsByHabit[habit.id],
                                    habitCheckIns: checkInsByHabit[habit.id] ?? [],
                                    habitStepCheckIns: stepCheckInsByHabit[habit.id] ?? [],
                                    doneStepIDs: doneStepIDsByHabit[habit.id] ?? []
                                )
                            }
                        } header: {
                            sectionHeader(
                                title: section.group.name,
                                progress: section.progress,
                                accessibilityID: sectionID
                            )
                        }
                    }

                    if !ungroupedHabits.isEmpty {
                        let ungroupedProgress = progressCount(
                            for: ungroupedHabits,
                            dayCheckInsByHabit: dayCheckInsByHabit,
                            stepsByHabit: stepsByHabit,
                            doneStepIDsByHabit: doneStepIDsByHabit
                        )
                        Section {
                            ForEach(ungroupedHabits) { habit in
                                habitRow(
                                    habit: habit,
                                    steps: stepsByHabit[habit.id] ?? [],
                                    dayCheckIn: dayCheckInsByHabit[habit.id],
                                    habitCheckIns: checkInsByHabit[habit.id] ?? [],
                                    habitStepCheckIns: stepCheckInsByHabit[habit.id] ?? [],
                                    doneStepIDs: doneStepIDsByHabit[habit.id] ?? []
                                )
                            }
                        } header: {
                            sectionHeader(
                                title: visibleGroups.isEmpty ? (dayKey == today ? "Due Today" : "Due") : "Ungrouped",
                                progress: ungroupedProgress,
                                accessibilityID: "today.section.ungrouped"
                            )
                        }
                    }
                }
                .listStyle(.insetGrouped)
                .scrollContentBackground(.hidden)
            }
        }
        .background(Color(.habitoBackground))
        .sensoryFeedback(.success, trigger: successHapticTrigger)
        .sheet(item: $quantitySheetHabit) { habit in
            let currentValue = dayCheckInsByHabit[habit.id]?.value ?? 0
            QuantityEntrySheet(
                habitName: habit.name,
                unit: habit.quantityUnit ?? "",
                initialValue: currentValue
            ) { value in
                try checkInService.setQuantity(habitID: habit.id, on: dayKey, exact: value)
                successHapticTrigger += 1
            }
        }
        .sheet(item: $noteSheetHabit) { habit in
            let currentNote = dayCheckInsByHabit[habit.id]?.note
            CheckInNoteSheet(
                habitName: habit.name,
                initialNote: currentNote
            ) { note in
                try checkInService.setNote(habitID: habit.id, on: dayKey, note: note)
                successHapticTrigger += 1
            }
        }
        .confirmationDialog(
            "Delete Habit?",
            isPresented: Binding(
                get: { pendingDeleteHabit != nil },
                set: { if !$0 { pendingDeleteHabit = nil } }
            ),
            titleVisibility: .visible,
            presenting: pendingDeleteHabit
        ) { habit in
            Button("Delete \"\(habit.name)\"", role: .destructive) {
                deleteHabit(habit)
            }
            .accessibilityIdentifier("today.delete.confirm")
            Button("Cancel", role: .cancel) {
                pendingDeleteHabit = nil
            }
            .accessibilityIdentifier("today.delete.cancel")
        } message: { _ in
            Text("This removes the habit and its check-in history.")
        }
        .alert(
            "Could Not Save",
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
    }

    private func summaryCard(progress: ProgressCount) -> some View {
        let fraction = progress.fraction ?? 0
        let summaryText = TodayFormatting.progressSummary(progress)
        let subtitleText: String = {
            let formattedDay = InsightFormatting.formattedDay(dayKey, calendar: calendar)
            if isFuture {
                return "\(formattedDay) · upcoming, read only"
            }
            if progress.total > 0 && progress.done == progress.total {
                return dayKey == today ? "All done for today" : "All done · \(formattedDay)"
            }
            return formattedDay
        }()

        let ring = ProgressRing(
            progress: fraction,
            tint: .accentColor,
            lineWidth: 6,
            accessibilityTitle: "Daily progress"
        )
        .frame(width: 52, height: 52)
        .accessibilityIdentifier("today.progressRing")

        let textBlock = VStack(alignment: .leading, spacing: 2) {
            Text(summaryText)
                .font(.title3.bold())
                .foregroundStyle(Color(.habitoTextPrimary))
                .monospacedDigit()
                .accessibilityIdentifier("today.progressSummary")

            Text(subtitleText)
                .font(.subheadline)
                .foregroundStyle(Color(.habitoTextSecondary))
        }

        return Group {
            if dynamicTypeSize.isAccessibilitySize {
                VStack(alignment: .leading, spacing: HabitoSpacing.sm) {
                    ring
                    textBlock
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            } else {
                HStack(spacing: HabitoSpacing.md) {
                    ring
                    textBlock
                    Spacer(minLength: 0)
                }
            }
        }
        .padding(HabitoSpacing.lg)
        .habitoSurface(cornerRadius: HabitoRadius.lg)
    }

    private func sectionHeader(title: String, progress: ProgressCount?, accessibilityID: String) -> some View {
        HStack {
            Text(title)
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(Color(.habitoTextSecondary))
            Spacer()
            if let progress {
                Text("\(progress.done)/\(progress.total)")
                    .font(.caption.monospacedDigit())
                    .foregroundStyle(Color(.habitoTextSecondary))
            }
        }
        .textCase(nil)
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier(accessibilityID)
    }

    private func habitRow(
        habit: HabitSnapshot,
        steps: [StepSnapshot],
        dayCheckIn: CheckInSnapshot?,
        habitCheckIns: [CheckInSnapshot],
        habitStepCheckIns: [StepCheckInSnapshot],
        doneStepIDs: Set<UUID>
    ) -> some View {
        let isCompleted = ScheduleEngine.isHabitCompleted(
            habit: habit,
            steps: steps,
            checkIns: habitCheckIns,
            stepCheckIns: habitStepCheckIns,
            on: dayKey
        )
        let weeklyProgress: (completed: Int, target: Int, met: Bool)?
        if case .timesPerWeek(let target) = habit.schedule {
            let count = ScheduleEngine.weeklyCompletedCount(
                habit: habit,
                steps: steps,
                checkIns: habitCheckIns,
                stepCheckIns: habitStepCheckIns,
                weekContaining: dayKey,
                calendar: calendar
            )
            weeklyProgress = (completed: count, target: target, met: count >= target)
        } else {
            weeklyProgress = nil
        }

        return TodayHabitRow(
            habit: habit,
            steps: steps,
            checkIn: dayCheckIn,
            doneStepIDs: doneStepIDs,
            isCompletedOnDay: isCompleted,
            weeklyProgress: weeklyProgress,
            isFuture: isFuture,
            isToday: dayKey == today,
            onToggleBinary: {
                performWrite {
                    try checkInService.toggleBinary(habitID: habit.id, on: dayKey)
                }
            },
            onAddQuantity: { delta in
                performWrite {
                    try checkInService.setQuantity(habitID: habit.id, on: dayKey, add: delta)
                }
            },
            onOpenQuantitySheet: {
                quantitySheetHabit = habit
            },
            onLogQuit: { state in
                performWrite {
                    try checkInService.logQuit(habitID: habit.id, on: dayKey, state: state)
                }
            },
            onToggleStep: { stepID in
                performWrite {
                    try checkInService.toggleStep(stepID: stepID, on: dayKey)
                }
            },
            onOpenNoteSheet: {
                noteSheetHabit = habit
            }
        )
        .listRowBackground(Color(.habitoSurface))
        .swipeActions(edge: .trailing, allowsFullSwipe: false) {
            if !isFuture {
                Button("Delete", systemImage: "trash", role: .destructive) {
                    pendingDeleteHabit = habit
                }
                .accessibilityIdentifier("today.delete.\(habit.id.uuidString.lowercased())")
            }
        }
    }

    private func progressCount(
        for members: [HabitSnapshot],
        dayCheckInsByHabit: [UUID: CheckInSnapshot],
        stepsByHabit: [UUID: [StepSnapshot]],
        doneStepIDsByHabit: [UUID: Set<UUID>]
    ) -> ProgressCount {
        var done = 0
        for habit in members {
            let dayCheckIn = dayCheckInsByHabit[habit.id]
            let habitSteps = stepsByHabit[habit.id] ?? []
            let doneSteps = doneStepIDsByHabit[habit.id] ?? []
            let isDone: Bool
            switch habit.kind {
            case .binary:
                isDone = dayCheckIn?.state == .done
            case .quantity:
                if let target = habit.quantityTarget, target > 0 {
                    isDone = (dayCheckIn?.value ?? 0) >= target
                } else {
                    isDone = false
                }
            case .quit:
                isDone = dayCheckIn?.state == .clean
            case .routine:
                isDone = !habitSteps.isEmpty && habitSteps.allSatisfy { doneSteps.contains($0.id) }
            }
            if isDone {
                done += 1
            }
        }
        return ProgressCount(done: done, total: members.count)
    }

    private func deleteHabit(_ habit: HabitSnapshot) {
        pendingDeleteHabit = nil
        do {
            try repository.deleteHabit(id: habit.id)
            successHapticTrigger += 1
        } catch let error as ValidationError {
            errorMessage = error.errorDescription ?? StoreError.saveFailed.errorDescription
        } catch let error as StoreError {
            errorMessage = error.errorDescription ?? StoreError.saveFailed.errorDescription
        } catch {
            errorMessage = StoreError.saveFailed.errorDescription
        }
    }

    private func performWrite(_ action: () throws -> Void) {
        do {
            try action()
            successHapticTrigger += 1
        } catch let error as ValidationError {
            errorMessage = error.errorDescription ?? StoreError.saveFailed.errorDescription
        } catch let error as StoreError {
            errorMessage = error.errorDescription ?? StoreError.saveFailed.errorDescription
        } catch {
            errorMessage = StoreError.saveFailed.errorDescription
        }
    }
}
