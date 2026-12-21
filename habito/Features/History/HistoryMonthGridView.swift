import Foundation
import SwiftData
import SwiftUI

struct HistoryMonthGridView: View {
    let month: HistoryMonth
    let today: DayKey
    let calendar: Calendar

    @Query(filter: #Predicate<Habit> { $0.deletedAt == nil })
    private var habits: [Habit]

    @Query(filter: #Predicate<RoutineStep> { $0.deletedAt == nil })
    private var steps: [RoutineStep]

    @Query private var checkIns: [HabitCheckIn]
    @Query private var stepCheckIns: [RoutineStepCheckIn]

    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    private static let gridSpacing: CGFloat = 2
    private let dayColumns = Array(repeating: GridItem(.flexible(), spacing: gridSpacing), count: 7)

    private var legendColumns: [GridItem] {
        [GridItem(.adaptive(minimum: dynamicTypeSize.isAccessibilitySize ? 180 : 120), spacing: HabitoSpacing.sm, alignment: .leading)]
    }

    init(month: HistoryMonth, today: DayKey, calendar: Calendar) {
        self.month = month
        self.today = today
        self.calendar = calendar

        // Include the full ISO weeks containing the 1st and last day for week-scoped lookback.
        let startKey = month.firstDayKey.weekStart(calendar: calendar).rawValue
        let endKey = min(month.lastDayKey(calendar: calendar).weekEnd(calendar: calendar), today).rawValue

        _checkIns = Query(
            filter: #Predicate<HabitCheckIn> {
                $0.dayKey >= startKey && $0.dayKey <= endKey && $0.deletedAt == nil
            }
        )
        _stepCheckIns = Query(
            filter: #Predicate<RoutineStepCheckIn> {
                $0.dayKey >= startKey && $0.dayKey <= endKey && $0.deletedAt == nil
            }
        )
    }

    var body: some View {
        let habitSnapshots = habits.map(\.snapshot)
        let stepSnapshotsByHabit = Dictionary(grouping: steps.map(\.snapshot), by: \.habitID)
        let checkInSnapshots = checkIns.compactMap(\.snapshot)
        let stepCheckInSnapshots = stepCheckIns.compactMap(\.snapshot)
        let checkInsByWeek = Dictionary(grouping: checkInSnapshots) {
            $0.dayKey.weekStart(calendar: calendar)
        }
        .mapValues { Dictionary(grouping: $0, by: \.habitID) }
        let stepCheckInsByWeek = Dictionary(grouping: stepCheckInSnapshots) {
            $0.dayKey.weekStart(calendar: calendar)
        }
        .mapValues { Dictionary(grouping: $0, by: \.habitID) }
        let cells = month.gridDays(calendar: calendar).enumerated().map { index, dayKey in
            (id: dayKey?.rawValue ?? "empty-\(index)", dayKey: dayKey)
        }
        let headers = HistoryMonth.weekdayHeaders(calendar: calendar)

        VStack(alignment: .leading, spacing: HabitoSpacing.md) {
            LazyVGrid(columns: dayColumns, spacing: Self.gridSpacing) {
                ForEach(headers) { header in
                    Text(header.symbol)
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(Color(.habitoTextSecondary))
                        .lineLimit(1)
                        .minimumScaleFactor(0.6)
                        .frame(maxWidth: .infinity)
                        .accessibilityLabel(header.fullName)
                }
            }
            .accessibilityElement(children: .contain)
            .accessibilityIdentifier("history.weekdays")

            LazyVGrid(columns: dayColumns, spacing: Self.gridSpacing) {
                ForEach(cells, id: \.id) { cell in
                    if let dayKey = cell.dayKey {
                        let isFuture = dayKey > today
                        let weekKey = dayKey.weekStart(calendar: calendar)
                        let status: CalendarDayStatus = isFuture
                            ? .nothingDue
                            : Self.calendarDayStatus(
                                habits: habitSnapshots,
                                stepsByHabit: stepSnapshotsByHabit,
                                checkInsByHabit: checkInsByWeek[weekKey] ?? [:],
                                stepCheckInsByHabit: stepCheckInsByWeek[weekKey] ?? [:],
                                on: dayKey,
                                today: today,
                                calendar: calendar
                            )
                        HistoryDayCellView(
                            dayKey: dayKey,
                            today: today,
                            status: status,
                            isToday: dayKey == today,
                            isFuture: isFuture,
                            calendar: calendar
                        )
                    } else {
                        Color.clear
                            .frame(minHeight: HabitoMetrics.minTapTarget)
                            .accessibilityHidden(true)
                    }
                }
            }
            .accessibilityElement(children: .contain)
            .accessibilityIdentifier("history.calendar.grid")

            Divider()

            legend
        }
        .padding(.horizontal, HabitoSpacing.sm)
        .padding(.vertical, HabitoSpacing.md)
        .habitoSurface(cornerRadius: HabitoRadius.lg)
    }

    private static func calendarDayStatus(
        habits: [HabitSnapshot],
        stepsByHabit: [UUID: [StepSnapshot]],
        checkInsByHabit: [UUID: [CheckInSnapshot]],
        stepCheckInsByHabit: [UUID: [StepCheckInSnapshot]],
        on dayKey: DayKey,
        today: DayKey,
        calendar: Calendar
    ) -> CalendarDayStatus {
        var dueCount = 0
        var completedCount = 0
        for habit in habits {
            let status = HabitStatsEngine.dayStatus(
                for: habit,
                steps: stepsByHabit[habit.id] ?? [],
                checkIns: checkInsByHabit[habit.id] ?? [],
                stepCheckIns: stepCheckInsByHabit[habit.id] ?? [],
                on: dayKey,
                today: today,
                calendar: calendar
            )
            guard status != .notDue else { continue }
            dueCount += 1
            if status == .completed {
                completedCount += 1
            }
        }
        guard dueCount > 0 else { return .nothingDue }
        if completedCount == dueCount { return .allDone }
        if completedCount == 0 { return .noneDone }
        return .someDone
    }

    private var legend: some View {
        let items: [(status: CalendarDayStatus, title: String, color: Color)] = [
            (.allDone, "All done", Color(.habitForest)),
            (.someDone, "Some done", Color(.habitAmber)),
            (.noneDone, "None done", Color(.habitCoral)),
            (.nothingDue, "Nothing due", Color(.habitoTextSecondary)),
        ]

        return LazyVGrid(columns: legendColumns, alignment: .leading, spacing: HabitoSpacing.sm) {
            ForEach(items, id: \.title) { item in
                HStack(spacing: HabitoSpacing.xs) {
                    Image(systemName: HistoryDayCellView.symbolName(for: item.status))
                        .font(.caption.bold())
                        .foregroundStyle(item.color)
                        .accessibilityHidden(true)
                    Text(item.title)
                        .font(.caption)
                        .foregroundStyle(Color(.habitoTextSecondary))
                }
                .accessibilityElement(children: .combine)
            }
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("history.legend")
    }
}
