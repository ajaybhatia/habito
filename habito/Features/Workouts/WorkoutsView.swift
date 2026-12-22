import SwiftData
import SwiftUI

struct WorkoutsView: View {
    @Environment(\.modelContext) private var modelContext
    @Environment(\.appEnvironment) private var appEnvironment
    @Environment(\.scenePhase) private var scenePhase

    @Query(
        filter: #Predicate<Workout> { $0.deletedAt == nil },
        sort: \Workout.startedAt,
        order: .reverse
    )
    private var workouts: [Workout]

    @AppStorage("habito.unit.distance") private var distanceUnitRaw: String = DistanceUnit.km.rawValue

    @State private var today = DayKey.dayKey(for: Date(), calendar: DayKey.isoCalendar())
    @State private var weekAnchor = DayKey.dayKey(for: Date(), calendar: DayKey.isoCalendar())
    @State private var editingWorkout: Workout?
    @State private var isPresentingEditor = false
    @State private var workoutPendingDelete: Workout?
    @State private var errorMessage: String?

    init() {}

    private var calendar: Calendar { DayKey.isoCalendar() }

    private var distanceUnit: DistanceUnit {
        DistanceUnit(rawValue: distanceUnitRaw) ?? .km
    }

    private var deviceID: String {
        DeviceIdentifier.loadOrCreate(defaults: AppGroup.userDefaults(for: appEnvironment.appGroupID))
    }

    private var service: WorkoutService {
        WorkoutService(context: modelContext, deviceID: deviceID, calendarProvider: { calendar })
    }

    private var currentWeekStart: DayKey {
        today.weekStart(calendar: calendar)
    }

    private var selectedWeekStart: DayKey {
        weekAnchor.weekStart(calendar: calendar)
    }

    private var canGoToNextWeek: Bool {
        selectedWeekStart < currentWeekStart
    }

    private var weeklySummary: WorkoutWeeklySummary {
        (try? service.weeklySummary(containing: weekAnchor, calendar: calendar))
            ?? WorkoutWeeklySummary(
                weekStart: selectedWeekStart,
                weekEnd: weekAnchor.weekEnd(calendar: calendar),
                totalSessions: 0,
                totalMinutes: 0,
                totalsByType: [:]
            )
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: HabitoSpacing.lg) {
                weeklySummaryCard

                historySection
            }
            .padding(HabitoSpacing.lg)
        }
        .background(Color(.habitoBackground))
        .navigationTitle("Workouts")
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Button {
                    editingWorkout = nil
                    isPresentingEditor = true
                } label: {
                    Label("Add Workout", systemImage: "plus")
                        .frame(minWidth: HabitoMetrics.minTapTarget, minHeight: HabitoMetrics.minTapTarget)
                }
                .accessibilityIdentifier("workouts.addButton")
            }
        }
        .onChange(of: scenePhase) { _, phase in
            if phase == .active {
                refreshToday()
            }
        }
        .onReceive(NotificationCenter.default.publisher(for: .NSCalendarDayChanged)) { _ in
            refreshToday()
        }
        .sheet(isPresented: $isPresentingEditor) {
            WorkoutEditorSheet(
                workout: editingWorkout,
                distanceUnit: distanceUnit,
                deviceID: deviceID
            )
        }
        .alert("Delete Workout?", isPresented: deleteAlertBinding) {
            Button("Delete", role: .destructive) {
                confirmDelete()
            }
            Button("Cancel", role: .cancel) {
                workoutPendingDelete = nil
            }
        } message: {
            if let workoutPendingDelete {
                Text("Delete \(workoutPendingDelete.type.displayName) workout? This cannot be undone.")
            }
        }
        .alert(
            "Workout Action Failed",
            isPresented: Binding(
                get: { errorMessage != nil },
                set: { if !$0 { errorMessage = nil } }
            )
        ) {
            Button("OK", role: .cancel) { errorMessage = nil }
        } message: {
            Text(errorMessage ?? "")
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("workouts.view")
    }

    private var deleteAlertBinding: Binding<Bool> {
        Binding(
            get: { workoutPendingDelete != nil },
            set: { if !$0 { workoutPendingDelete = nil } }
        )
    }

    private var weeklySummaryCard: some View {
        let summary = weeklySummary
        let typeRows = WorkoutType.allCases.compactMap { type -> (WorkoutType, WorkoutTypeSummary)? in
            guard let bucket = summary.totalsByType[type], bucket.sessions > 0 else { return nil }
            return (type, bucket)
        }

        return VStack(alignment: .leading, spacing: HabitoSpacing.md) {
            HStack(spacing: HabitoSpacing.sm) {
                Button {
                    weekAnchor = selectedWeekStart.addingDays(-7, calendar: calendar)
                } label: {
                    Image(systemName: "chevron.left")
                        .font(.body.weight(.semibold))
                        .frame(width: HabitoMetrics.minTapTarget, height: HabitoMetrics.minTapTarget)
                        .contentShape(.rect)
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Previous week")
                .accessibilityIdentifier("workouts.week.prev")

                Spacer()

                VStack(spacing: 2) {
                    Text("Weekly Summary")
                        .font(.headline)
                        .foregroundStyle(Color(.habitoTextPrimary))
                    Text(weekRangeLabel(start: summary.weekStart, end: summary.weekEnd))
                        .font(.caption)
                        .foregroundStyle(Color(.habitoTextSecondary))
                }

                Spacer()

                Button {
                    guard canGoToNextWeek else { return }
                    let next = selectedWeekStart.addingDays(7, calendar: calendar)
                    weekAnchor = min(next, currentWeekStart)
                } label: {
                    Image(systemName: "chevron.right")
                        .font(.body.weight(.semibold))
                        .foregroundStyle(canGoToNextWeek ? Color.accentColor : Color(.habitoTextSecondary).opacity(0.4))
                        .frame(width: HabitoMetrics.minTapTarget, height: HabitoMetrics.minTapTarget)
                        .contentShape(.rect)
                }
                .buttonStyle(.plain)
                .disabled(!canGoToNextWeek)
                .accessibilityLabel("Next week")
                .accessibilityIdentifier("workouts.week.next")
            }

            HStack(spacing: HabitoSpacing.lg) {
                summaryMetric(title: "Sessions", value: "\(summary.totalSessions)")
                summaryMetric(title: "Minutes", value: "\(summary.totalMinutes)")
            }

            if typeRows.isEmpty {
                Text("No workouts this week yet. Log one to see your totals.")
                    .font(.subheadline)
                    .foregroundStyle(Color(.habitoTextSecondary))
                    .padding(.top, HabitoSpacing.xs)
            } else {
                Divider()
                VStack(alignment: .leading, spacing: HabitoSpacing.sm) {
                    ForEach(typeRows, id: \.0.id) { type, bucket in
                        HStack(spacing: HabitoSpacing.sm) {
                            Text(type.displayName)
                                .font(.subheadline.weight(.medium))
                                .foregroundStyle(Color(.habitoTextPrimary))
                            Spacer()
                            Text(typeSummaryText(type: type, summary: bucket))
                                .font(.caption.monospacedDigit())
                                .foregroundStyle(Color(.habitoTextSecondary))
                                .multilineTextAlignment(.trailing)
                        }
                    }
                }
            }
        }
        .padding(HabitoSpacing.lg)
        .frame(maxWidth: .infinity, alignment: .leading)
        .habitoSurface()
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("workouts.week.summary")
    }

    private func summaryMetric(title: String, value: String) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(value)
                .font(.system(.title2, design: .rounded).weight(.bold).monospacedDigit())
                .foregroundStyle(Color(.habitoTextPrimary))
            Text(title)
                .font(.caption)
                .foregroundStyle(Color(.habitoTextSecondary))
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private var historySection: some View {
        VStack(alignment: .leading, spacing: HabitoSpacing.md) {
            Text("History")
                .font(.headline)
                .foregroundStyle(Color(.habitoTextPrimary))

            if workouts.isEmpty {
                HabitoEmptyState(
                    title: "No Workouts Logged",
                    systemImage: "figure.run",
                    description: "Log a workout to track your activity and weekly progress.",
                    actionTitle: "Add Workout",
                    actionIdentifier: "workouts.empty.add",
                    action: {
                        editingWorkout = nil
                        isPresentingEditor = true
                    }
                )
                .padding(.vertical, HabitoSpacing.sm)
                .habitoSurface()
            } else {
                VStack(spacing: 0) {
                    ForEach(Array(workouts.enumerated()), id: \.element.id) { index, workout in
                        workoutRow(workout)
                        if index < workouts.count - 1 {
                            Divider()
                                .padding(.vertical, HabitoSpacing.xs)
                        }
                    }
                }
                .padding(HabitoSpacing.lg)
                .frame(maxWidth: .infinity, alignment: .leading)
                .habitoSurface()
                .accessibilityElement(children: .contain)
                .accessibilityIdentifier("workouts.history.list")
            }
        }
    }

    private func workoutRow(_ workout: Workout) -> some View {
        HStack(spacing: HabitoSpacing.sm) {
            Button {
                editingWorkout = workout
                isPresentingEditor = true
            } label: {
                VStack(alignment: .leading, spacing: 4) {
                    HStack(spacing: HabitoSpacing.xs) {
                        Text(workout.type.displayName)
                            .font(.body.weight(.medium))
                            .foregroundStyle(Color(.habitoTextPrimary))
                        HabitoBadge(text: workout.intensity.displayName, tint: intensityTint(workout.intensity))
                    }

                    Text(workout.startedAt.formatted(date: .abbreviated, time: .shortened))
                        .font(.caption)
                        .foregroundStyle(Color(.habitoTextSecondary))

                    Text(detailLine(for: workout))
                        .font(.caption.monospacedDigit())
                        .foregroundStyle(Color(.habitoTextSecondary))
                        .lineLimit(2)
                }
                .frame(maxWidth: .infinity, minHeight: HabitoMetrics.minTapTarget, alignment: .leading)
                .contentShape(.rect)
            }
            .buttonStyle(.plain)
            .accessibilityLabel("\(workout.type.displayName) workout")
            .accessibilityHint("Opens editor")
            .accessibilityIdentifier("workouts.history.row.\(workout.id.uuidString)")

            Button(role: .destructive) {
                workoutPendingDelete = workout
            } label: {
                Image(systemName: "trash")
                    .font(.subheadline)
                    .foregroundStyle(Color(.habitoTextSecondary))
                    .frame(minWidth: HabitoMetrics.minTapTarget, minHeight: HabitoMetrics.minTapTarget)
                    .contentShape(.rect)
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Delete \(workout.type.displayName) workout")
            .accessibilityIdentifier("workouts.history.delete.\(workout.id.uuidString)")
        }
    }

    private func detailLine(for workout: Workout) -> String {
        var parts: [String] = ["\(workout.durationMinutes) min"]
        if let distanceKm = workout.distanceKm, workout.type.supportsDistance {
            parts.append(BodyUnitConverter.formatDistance(km: distanceKm, unit: distanceUnit))
        }
        if let calories = workout.calories {
            parts.append("\(formatNumber(calories)) kcal")
        }
        if let notes = workout.notes, !notes.isEmpty {
            parts.append(notes)
        }
        return parts.joined(separator: " • ")
    }

    private func typeSummaryText(type: WorkoutType, summary: WorkoutTypeSummary) -> String {
        var parts: [String] = ["\(summary.sessions) session\(summary.sessions == 1 ? "" : "s")", "\(summary.minutes) min"]
        if type.supportsDistance, summary.distanceKm > 0 {
            parts.append(BodyUnitConverter.formatDistance(km: summary.distanceKm, unit: distanceUnit))
        }
        if summary.calories > 0 {
            parts.append("\(formatNumber(summary.calories)) kcal")
        }
        return parts.joined(separator: " • ")
    }

    private func intensityTint(_ intensity: WorkoutIntensity) -> Color {
        switch intensity {
        case .easy: HabitColor.forest.color
        case .moderate: HabitColor.amber.color
        case .hard: HabitColor.coral.color
        }
    }

    private func weekRangeLabel(start: DayKey, end: DayKey) -> String {
        let startDate = start.date(calendar: calendar)
        let endDate = end.date(calendar: calendar)
        let formatter = DateFormatter()
        formatter.calendar = calendar
        formatter.locale = .autoupdatingCurrent
        formatter.dateFormat = "MMM d"
        let yearFormatter = DateFormatter()
        yearFormatter.calendar = calendar
        yearFormatter.locale = .autoupdatingCurrent
        yearFormatter.dateFormat = "MMM d, yyyy"
        if calendar.isDate(startDate, equalTo: endDate, toGranularity: .year) {
            return "\(formatter.string(from: startDate)) - \(yearFormatter.string(from: endDate))"
        }
        return "\(yearFormatter.string(from: startDate)) - \(yearFormatter.string(from: endDate))"
    }

    private func formatNumber(_ value: Double) -> String {
        if value.rounded() == value {
            return String(format: "%.0f", value)
        }
        return String(format: "%.1f", value)
    }

    private func refreshToday() {
        let latest = DayKey.dayKey(for: Date(), calendar: calendar)
        if latest != today {
            let wasViewingCurrentWeek = selectedWeekStart == currentWeekStart
            today = latest
            if wasViewingCurrentWeek || selectedWeekStart > today.weekStart(calendar: calendar) {
                weekAnchor = latest
            }
        }
    }

    private func confirmDelete() {
        guard let workoutPendingDelete else { return }
        let target = workoutPendingDelete
        self.workoutPendingDelete = nil
        do {
            try service.deleteWorkout(id: target.id)
        } catch let error as LocalizedError {
            errorMessage = error.errorDescription ?? StoreError.saveFailed.errorDescription
        } catch {
            errorMessage = StoreError.saveFailed.errorDescription
        }
    }
}
