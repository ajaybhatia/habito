import SwiftUI

struct InsightDayCellView: View {
    let cell: HabitDayCell
    let tint: Color
    let calendar: Calendar

    @ScaledMetric(relativeTo: .caption) private var notDueDotSize: CGFloat = 5
    @ScaledMetric(relativeTo: .caption) private var symbolSize: CGFloat = 14

    private var statusColor: Color {
        switch cell.status {
        case .completed, .pending:
            tint
        case .slipped:
            Color(.habitCoral)
        case .missed, .notDue:
            Color(.habitoTextSecondary)
        }
    }

    private var fillColor: Color {
        switch cell.status {
        case .completed:
            tint.opacity(0.12)
        case .slipped:
            Color(.habitCoral).opacity(0.12)
        case .missed, .pending, .notDue:
            .clear
        }
    }

    private var strokeStyle: StrokeStyle {
        switch cell.status {
        case .completed, .slipped:
            StrokeStyle(lineWidth: 1.5)
        case .pending:
            StrokeStyle(lineWidth: 1.5, dash: [4, 3])
        case .missed:
            StrokeStyle(lineWidth: 1)
        case .notDue:
            StrokeStyle(lineWidth: 1, dash: [2, 3])
        }
    }

    private var strokeColor: Color {
        switch cell.status {
        case .completed, .pending:
            tint
        case .slipped:
            Color(.habitCoral)
        case .missed:
            Color(.habitoTextSecondary)
        case .notDue:
            Color(.habitoTextSecondary).opacity(0.7)
        }
    }

    @ViewBuilder
    private var statusSymbol: some View {
        if cell.status == .notDue {
            Circle()
                .fill(statusColor)
                .frame(width: notDueDotSize, height: notDueDotSize)
                .accessibilityHidden(true)
        } else {
            Image(systemName: InsightFormatting.dayStatusSymbol(cell.status))
                .font(.caption.bold())
                .foregroundStyle(statusColor)
                .accessibilityHidden(true)
        }
    }

    var body: some View {
        VStack(spacing: 2) {
            Text(InsightFormatting.dayNumber(cell.dayKey))
                .font(.caption)
                .monospacedDigit()
                .foregroundStyle(cell.status == .notDue ? Color(.habitoTextSecondary) : Color(.habitoTextPrimary))
                .lineLimit(1)
                .minimumScaleFactor(0.7)

            statusSymbol
                .frame(height: symbolSize)
        }
        .frame(maxWidth: .infinity, minHeight: HabitoMetrics.minTapTarget)
        .padding(.vertical, HabitoSpacing.xs)
        .background(fillColor, in: .rect(cornerRadius: HabitoRadius.sm))
        .overlay {
            RoundedRectangle(cornerRadius: HabitoRadius.sm)
                .strokeBorder(strokeColor, style: strokeStyle)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(InsightFormatting.formattedDay(cell.dayKey, calendar: calendar)), \(InsightFormatting.dayStatusLabel(cell.status))")
        .accessibilityIdentifier("insights.grid.\(cell.dayKey.rawValue)")
    }
}

#Preview {
    let today = DayKey(year: 2026, month: 12, day: 20)
    let calendar = DayKey.isoCalendar()
    HStack(spacing: HabitoSpacing.xs) {
        InsightDayCellView(cell: HabitDayCell(dayKey: today.addingDays(-4), status: .completed), tint: HabitColor.teal.color, calendar: calendar)
        InsightDayCellView(cell: HabitDayCell(dayKey: today.addingDays(-3), status: .slipped), tint: HabitColor.teal.color, calendar: calendar)
        InsightDayCellView(cell: HabitDayCell(dayKey: today.addingDays(-2), status: .missed), tint: HabitColor.teal.color, calendar: calendar)
        InsightDayCellView(cell: HabitDayCell(dayKey: today.addingDays(-1), status: .notDue), tint: HabitColor.teal.color, calendar: calendar)
        InsightDayCellView(cell: HabitDayCell(dayKey: today, status: .pending), tint: HabitColor.teal.color, calendar: calendar)
    }
    .padding()
}
