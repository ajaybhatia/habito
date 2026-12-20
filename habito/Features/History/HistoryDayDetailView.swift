import Foundation
import SwiftData
import SwiftUI

struct HistoryDayDetailView: View {
    let dayKey: DayKey
    let today: DayKey
    let calendar: Calendar

    @Query private var habits: [Habit]
    @Query(filter: #Predicate<RoutineStep> { $0.deletedAt == nil })
    private var steps: [RoutineStep]
    @Query private var checkIns: [HabitCheckIn]
    @Query private var stepCheckIns: [RoutineStepCheckIn]

    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    init(dayKey: DayKey, today: DayKey, calendar: Calendar = DayKey.isoCalendar()) {
        self.dayKey = dayKey
        self.today = today
        self.calendar = calendar

        // Include the full week containing dayKey so .timesPerWeek statuses evaluate accurately.
        let weekStart = dayKey.weekStart(calendar: calendar).rawValue
        let weekEnd = dayKey.weekEnd(calendar: calendar).rawValue
        _habits = Query(
            filter: #Predicate<Habit> { $0.deletedAt == nil },
            sort: [
                SortDescriptor(\Habit.sortOrder),
                SortDescriptor(\Habit.createdAt),
            ]
        )
        _checkIns = Query(
            filter: #Predicate<HabitCheckIn> {
                $0.dayKey >= weekStart && $0.dayKey <= weekEnd && $0.deletedAt == nil
            }
        )
        _stepCheckIns = Query(
            filter: #Predicate<RoutineStepCheckIn> {
                $0.dayKey >= weekStart && $0.dayKey <= weekEnd && $0.deletedAt == nil
            }
        )
    }

    private var formattedTitle: String {
        var style = Date.FormatStyle.dateTime.weekday(.abbreviated).month(.abbreviated).day().year()
        style.calendar = calendar
        style.timeZone = calendar.timeZone
        return dayKey.date(calendar: calendar).formatted(style)
    }

    var body: some View {
        Group {
            if dayKey > today {
                HabitoEmptyState(
                    title: "Future Date Unavailable",
                    systemImage: "calendar.badge.exclamationmark",
                    description: "Future date, unavailable. Check-ins can only be recorded for today or past days."
                )
                .accessibilityIdentifier("history.detail.future")
            } else {
                dayTimeline(dayKey: dayKey)
            }
        }
        .background(Color(.habitoBackground))
        .navigationTitle(formattedTitle)
        .navigationBarTitleDisplayMode(.inline)
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("history.detail.view")
    }

    @ViewBuilder
    private func dayTimeline(dayKey: DayKey) -> some View {
        // WIRE-ON-MERGE: DayTimelineView(dayKey: dayKey)
        let habitSnapshots = habits.map(\.snapshot)
        let stepSnapshots = steps.map(\.snapshot)
        let checkInSnapshots = checkIns.compactMap(\.snapshot)
        let stepCheckInSnapshots = stepCheckIns.compactMap(\.snapshot)
        let dueHabits = ScheduleEngine.dueHabits(from: habitSnapshots, on: dayKey, calendar: calendar)

        if dueHabits.isEmpty {
            HabitoEmptyState(
                title: "Nothing Due",
                systemImage: "calendar",
                description: "No habits were scheduled for this day."
            )
            .accessibilityElement(children: .combine)
            .accessibilityIdentifier("history.detail.empty")
        } else {
            List {
                ForEach(dueHabits) { habit in
                    let checkIn = checkInSnapshots.first { $0.habitID == habit.id && $0.dayKey == dayKey }
                    let status = HabitStatsEngine.dayStatus(
                        for: habit,
                        steps: stepSnapshots,
                        checkIns: checkInSnapshots,
                        stepCheckIns: stepCheckInSnapshots,
                        on: dayKey,
                        today: today,
                        calendar: calendar
                    )
                    let tint = (habit.color ?? .teal).color

                    VStack(alignment: .leading, spacing: HabitoSpacing.xs) {
                        Group {
                            if dynamicTypeSize.isAccessibilitySize {
                                VStack(alignment: .leading, spacing: HabitoSpacing.xs) {
                                    Image(systemName: habit.iconName)
                                        .font(.body)
                                        .foregroundStyle(tint)
                                        .accessibilityHidden(true)

                                    Text(habit.name)
                                        .font(.body)
                                        .foregroundStyle(Color(.habitoTextPrimary))

                                    rowStatus(for: habit, status: status, checkInSnapshots: checkInSnapshots, dayKey: dayKey)
                                }
                                .frame(maxWidth: .infinity, alignment: .leading)
                            } else {
                                HStack(spacing: HabitoSpacing.md) {
                                    Image(systemName: habit.iconName)
                                        .font(.body)
                                        .foregroundStyle(tint)
                                        .accessibilityHidden(true)

                                    Text(habit.name)
                                        .font(.body)
                                        .foregroundStyle(Color(.habitoTextPrimary))

                                    Spacer(minLength: HabitoSpacing.sm)

                                    rowStatus(for: habit, status: status, checkInSnapshots: checkInSnapshots, dayKey: dayKey)
                                }
                            }
                        }

                        if let note = checkIn?.note, !note.isEmpty {
                            Text(note)
                                .font(.subheadline)
                                .foregroundStyle(Color(.habitoTextSecondary))
                                .accessibilityIdentifier("history.detail.note.\(habit.id.uuidString.lowercased())")
                        }
                    }
                    .frame(minHeight: HabitoMetrics.minTapTarget, alignment: .leading)
                    .padding(.vertical, HabitoSpacing.xs)
                    .listRowBackground(Color(.habitoSurface))
                    .accessibilityElement(children: .combine)
                    .accessibilityIdentifier("history.detail.row.\(habit.id.uuidString.lowercased())")
                }
            }
            .listStyle(.insetGrouped)
            .scrollContentBackground(.hidden)
        }
    }

    @ViewBuilder
    private func rowStatus(
        for habit: HabitSnapshot,
        status: HabitDayStatus,
        checkInSnapshots: [CheckInSnapshot],
        dayKey: DayKey
    ) -> some View {
        if habit.kind == .quit, let quitState = ScheduleEngine.quitState(habitID: habit.id, checkIns: checkInSnapshots, on: dayKey) {
            HabitoBadge(
                text: quitState == .clean ? "Clean" : "Slipped",
                tint: quitState == .clean ? Color(.habitForest) : Color(.habitCoral)
            )
        } else {
            Text(InsightFormatting.dayStatusLabel(status))
                .font(.caption.weight(.medium))
                .foregroundStyle(Color(.habitoTextSecondary))
        }
    }
}

#Preview {
    NavigationStack {
        HistoryDayDetailView(
            dayKey: DayKey(year: 2026, month: 12, day: 19),
            today: DayKey(year: 2026, month: 12, day: 20)
        )
    }
    .modelContainer(for: HabitoSchemaV1.models, inMemory: true)
}
