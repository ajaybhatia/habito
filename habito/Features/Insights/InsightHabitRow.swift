import SwiftUI

struct InsightHabitRow: View {
    let habit: HabitSnapshot
    let stats: HabitStats

    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    @ScaledMetric(relativeTo: .body) private var iconSize: CGFloat = 36

    private var tint: Color {
        (habit.color ?? .teal).color
    }

    private var streakLabel: String {
        InsightFormatting.streakText(count: stats.currentStreak, unit: stats.streakUnit, kind: habit.kind)
    }

    private var rateLabel: String {
        InsightFormatting.completionRateText(stats.rate30)
    }

    private var scheduleLabel: String {
        InsightFormatting.scheduleSummary(habit.schedule)
    }

    private var iconBadge: some View {
        Image(systemName: habit.iconName)
            .font(.body)
            .foregroundStyle(tint)
            .frame(width: iconSize, height: iconSize)
            .background(tint.opacity(SemanticPalette.badgeFillOpacity), in: .rect(cornerRadius: HabitoRadius.sm))
            .accessibilityHidden(true)
    }

    private var titleBlock: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(habit.name)
                .font(.body)
                .foregroundStyle(Color(.habitoTextPrimary))
            Text(scheduleLabel)
                .font(.subheadline)
                .foregroundStyle(Color(.habitoTextSecondary))
        }
    }

    private func metrics(alignment: HorizontalAlignment, compact: Bool) -> some View {
        VStack(alignment: alignment, spacing: 2) {
            Text(streakLabel)
                .font(.subheadline.bold())
                .foregroundStyle(Color(.habitoTextPrimary))
                .monospacedDigit()
            Text(compact ? rateLabel : "\(rateLabel) · 30d")
                .font(.subheadline)
                .foregroundStyle(Color(.habitoTextSecondary))
                .monospacedDigit()
        }
    }

    var body: some View {
        Group {
            if dynamicTypeSize.isAccessibilitySize {
                VStack(alignment: .leading, spacing: HabitoSpacing.xs) {
                    iconBadge
                    titleBlock
                    metrics(alignment: .leading, compact: false)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            } else {
                HStack(spacing: HabitoSpacing.md) {
                    iconBadge
                    titleBlock
                    Spacer(minLength: HabitoSpacing.sm)
                    metrics(alignment: .trailing, compact: true)
                        .fixedSize(horizontal: true, vertical: false)
                }
            }
        }
        .padding(.vertical, HabitoSpacing.xs)
        .frame(minHeight: HabitoMetrics.minTapTarget)
        .contentShape(.rect)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(habit.name)
        .accessibilityValue("\(scheduleLabel), current streak \(streakLabel), 30-day completion \(rateLabel)")
    }
}

#Preview {
    List {
        InsightHabitRow(
            habit: HabitSnapshot(
                id: UUID(),
                name: "Morning Walk",
                iconName: HabitIcon.figureWalk.rawValue,
                colorName: HabitColor.forest.rawValue,
                kind: .binary,
                schedule: .daily
            ),
            stats: HabitStats(
                currentStreak: 12,
                bestStreak: 24,
                streakUnit: .days,
                rate7: CompletionRate(completed: 6, due: 7),
                rate30: CompletionRate(completed: 26, due: 30),
                last30Days: [],
                isCompletedToday: true
            )
        )
    }
}
