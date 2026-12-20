import SwiftData
import SwiftUI

struct HabitInsightDetailView: View {
    let habitID: UUID

    @Query private var habits: [Habit]
    @Query private var steps: [RoutineStep]
    @Query private var checkIns: [HabitCheckIn]
    @Query private var stepCheckIns: [RoutineStepCheckIn]

    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    @Environment(\.scenePhase) private var scenePhase

    @ScaledMetric(relativeTo: .caption) private var notDueDotSize: CGFloat = 6
    @ScaledMetric(relativeTo: .caption) private var legendSymbolSize: CGFloat = 14
    @ScaledMetric(relativeTo: .title3) private var headerIconSize: CGFloat = 44
    @State private var today = DayKey.dayKey(for: Date(), calendar: DayKey.isoCalendar())

    init(habitID: UUID) {
        self.habitID = habitID
        _habits = Query(filter: #Predicate<Habit> { $0.id == habitID && $0.deletedAt == nil })
        _steps = Query(filter: #Predicate<RoutineStep> { $0.habitID == habitID && $0.deletedAt == nil })
        _checkIns = Query(filter: #Predicate<HabitCheckIn> { $0.habitID == habitID && $0.deletedAt == nil })
        _stepCheckIns = Query(filter: #Predicate<RoutineStepCheckIn> { $0.habitID == habitID && $0.deletedAt == nil })
    }

    private var metricColumns: [GridItem] {
        if dynamicTypeSize.isAccessibilitySize {
            [GridItem(.flexible(), spacing: HabitoSpacing.md)]
        } else {
            [
                GridItem(.flexible(), spacing: HabitoSpacing.md),
                GridItem(.flexible(), spacing: HabitoSpacing.md),
            ]
        }
    }

    private var dayGridColumns: [GridItem] {
        let count = dynamicTypeSize.isAccessibilitySize ? 4 : 6
        return Array(repeating: GridItem(.flexible(), spacing: HabitoSpacing.xs), count: count)
    }

    private var legendColumns: [GridItem] {
        [GridItem(.adaptive(minimum: dynamicTypeSize.isAccessibilitySize ? 160 : 96), spacing: HabitoSpacing.sm, alignment: .leading)]
    }

    var body: some View {
        let calendar = DayKey.isoCalendar()
        VStack(spacing: 0) {
            if let habit = habits.first {
                let habitSnapshot = habit.snapshot
                let stats = HabitStatsEngine.stats(
                    for: habitSnapshot,
                    steps: steps.map(\.snapshot),
                    checkIns: checkIns.compactMap(\.snapshot),
                    stepCheckIns: stepCheckIns.compactMap(\.snapshot),
                    today: today
                )
                detailContent(habit: habitSnapshot, stats: stats, calendar: calendar)
            } else {
                HabitoEmptyState(
                    title: "Habit Unavailable",
                    systemImage: "chart.bar",
                    description: "This habit is no longer available."
                )
                .accessibilityIdentifier("insights.detail.unavailable")
            }
        }
        .background(Color(.habitoBackground))
        .navigationTitle(habits.first?.name ?? "Insights")
        .navigationBarTitleDisplayMode(.inline)
        .onChange(of: scenePhase) { _, phase in
            if phase == .active {
                refreshToday()
            }
        }
        .onReceive(NotificationCenter.default.publisher(for: .NSCalendarDayChanged)) { _ in
            refreshToday()
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("insights.detail.view")
    }

    private func detailContent(habit: HabitSnapshot, stats: HabitStats, calendar: Calendar) -> some View {
        let tint = (habit.color ?? .teal).color
        return ScrollView {
            VStack(alignment: .leading, spacing: HabitoSpacing.lg) {
                headerCard(habit: habit, stats: stats, tint: tint)

                LazyVGrid(columns: metricColumns, spacing: HabitoSpacing.md) {
                    InsightMetricCard(
                        title: "Current Streak",
                        value: InsightFormatting.streakText(count: stats.currentStreak, unit: stats.streakUnit, kind: habit.kind),
                        subtitle: nil,
                        systemImage: "flame",
                        accessibilityID: "insights.detail.currentStreak"
                    )
                    InsightMetricCard(
                        title: "Best Streak",
                        value: InsightFormatting.streakText(count: stats.bestStreak, unit: stats.streakUnit, kind: habit.kind),
                        subtitle: nil,
                        systemImage: "trophy",
                        accessibilityID: "insights.detail.bestStreak"
                    )
                    InsightMetricCard(
                        title: "7-Day Rate",
                        value: InsightFormatting.completionRateText(stats.rate7),
                        subtitle: InsightFormatting.completionRateSubtitle(stats.rate7, unit: stats.streakUnit),
                        systemImage: "7.calendar",
                        accessibilityID: "insights.detail.rate7"
                    )
                    InsightMetricCard(
                        title: "30-Day Rate",
                        value: InsightFormatting.completionRateText(stats.rate30),
                        subtitle: InsightFormatting.completionRateSubtitle(stats.rate30, unit: stats.streakUnit),
                        systemImage: "calendar",
                        accessibilityID: "insights.detail.rate30"
                    )
                }

                historyCard(cells: stats.last30Days, tint: tint, calendar: calendar)
            }
            .padding(HabitoSpacing.lg)
        }
    }

    private func headerCard(habit: HabitSnapshot, stats: HabitStats, tint: Color) -> some View {
        let icon = Image(systemName: habit.iconName)
            .font(.title3)
            .foregroundStyle(tint)
            .frame(width: headerIconSize, height: headerIconSize)
            .background(tint.opacity(SemanticPalette.badgeFillOpacity), in: .rect(cornerRadius: HabitoRadius.md))
            .accessibilityHidden(true)

        let details = VStack(alignment: .leading, spacing: HabitoSpacing.xs) {
            Text(habit.name)
                .font(.title2.bold())
                .foregroundStyle(Color(.habitoTextPrimary))
                .accessibilityIdentifier("insights.detail.title")

            ViewThatFits(in: .horizontal) {
                HStack(spacing: HabitoSpacing.sm) {
                    HabitoBadge(text: InsightFormatting.kindLabel(habit.kind), tint: tint)
                    HabitoBadge(text: InsightFormatting.scheduleSummary(habit.schedule), tint: tint)
                }
                VStack(alignment: .leading, spacing: HabitoSpacing.xs) {
                    HabitoBadge(text: InsightFormatting.kindLabel(habit.kind), tint: tint)
                    HabitoBadge(text: InsightFormatting.scheduleSummary(habit.schedule), tint: tint)
                }
            }
        }

        let ring = stats.rate30.fraction.map { fraction in
            ProgressRing(
                progress: fraction,
                tint: tint,
                lineWidth: 5,
                accessibilityTitle: "30-day completion"
            )
            .frame(width: headerIconSize, height: headerIconSize)
        }

        return ViewThatFits(in: .horizontal) {
            HStack(spacing: HabitoSpacing.md) {
                icon
                details
                Spacer(minLength: HabitoSpacing.sm)
                ring
            }

            VStack(alignment: .leading, spacing: HabitoSpacing.md) {
                HStack(spacing: HabitoSpacing.md) {
                    icon
                    ring
                }
                details
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .padding(HabitoSpacing.lg)
        .habitoSurface(cornerRadius: HabitoRadius.lg)
    }

    private func historyCard(cells: [HabitDayCell], tint: Color, calendar: Calendar) -> some View {
        VStack(alignment: .leading, spacing: HabitoSpacing.md) {
            VStack(alignment: .leading, spacing: HabitoSpacing.xs) {
                Text("Last 30 Days")
                    .font(.headline)
                    .foregroundStyle(Color(.habitoTextPrimary))

                if let first = cells.first?.dayKey, let last = cells.last?.dayKey {
                    Text("\(InsightFormatting.formattedShortDate(first, calendar: calendar)) – \(InsightFormatting.formattedShortDate(last, calendar: calendar))")
                        .font(.subheadline)
                        .foregroundStyle(Color(.habitoTextSecondary))
                }
            }

            LazyVGrid(columns: dayGridColumns, spacing: HabitoSpacing.xs) {
                ForEach(cells) { cell in
                    InsightDayCellView(cell: cell, tint: tint, calendar: calendar)
                }
            }
            .accessibilityElement(children: .contain)
            .accessibilityIdentifier("insights.detail.grid")

            Divider()

            legend(tint: tint)
        }
        .padding(HabitoSpacing.lg)
        .habitoSurface(cornerRadius: HabitoRadius.lg)
    }

    private func legend(tint: Color) -> some View {
        let items: [(status: HabitDayStatus, label: String, color: Color)] = [
            (.completed, InsightFormatting.dayStatusLabel(.completed), tint),
            (.slipped, InsightFormatting.dayStatusLabel(.slipped), Color(.habitCoral)),
            (.missed, InsightFormatting.dayStatusLabel(.missed), Color(.habitoTextSecondary)),
            (.pending, InsightFormatting.dayStatusLabel(.pending), tint),
            (.notDue, InsightFormatting.dayStatusLabel(.notDue), Color(.habitoTextSecondary)),
        ]
        return LazyVGrid(columns: legendColumns, alignment: .leading, spacing: HabitoSpacing.sm) {
            ForEach(items, id: \.label) { item in
                HStack(spacing: HabitoSpacing.xs) {
                    if item.status == .notDue {
                        Circle()
                            .fill(item.color)
                            .frame(width: notDueDotSize, height: notDueDotSize)
                            .frame(width: legendSymbolSize, height: legendSymbolSize)
                            .accessibilityHidden(true)
                    } else {
                        Image(systemName: InsightFormatting.dayStatusSymbol(item.status))
                            .font(.caption.bold())
                            .foregroundStyle(item.color)
                            .frame(width: legendSymbolSize, height: legendSymbolSize)
                            .accessibilityHidden(true)
                    }
                    Text(item.label)
                        .font(.caption)
                        .foregroundStyle(Color(.habitoTextSecondary))
                }
                .accessibilityElement(children: .combine)
            }
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("insights.detail.legend")
    }

    private func refreshToday() {
        let latest = DayKey.dayKey(for: Date(), calendar: DayKey.isoCalendar())
        if latest != today {
            today = latest
        }
    }
}
