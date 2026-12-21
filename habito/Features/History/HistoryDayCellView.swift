import Foundation
import SwiftUI

struct HistoryDayCellView: View {
    let dayKey: DayKey
    let today: DayKey
    let status: CalendarDayStatus
    let isToday: Bool
    let isFuture: Bool
    let calendar: Calendar

    @ScaledMetric(relativeTo: .caption2) private var symbolSize: CGFloat = 12

    private var statusLabel: String {
        Self.accessibilityStatusLabel(for: status)
    }

    private var statusColor: Color {
        switch status {
        case .allDone: Color(.habitForest)
        case .someDone: Color(.habitAmber)
        case .noneDone: Color(.habitCoral)
        case .nothingDue: Color(.habitoTextSecondary)
        }
    }

    private var fillColor: Color {
        if isFuture { return .clear }
        switch status {
        case .allDone: return Color(.habitForest).opacity(0.14)
        case .someDone: return Color(.habitAmber).opacity(0.14)
        case .noneDone, .nothingDue: return .clear
        }
    }

    private var strokeColor: Color {
        if isFuture { return Color(.habitoTextSecondary).opacity(0.4) }
        if isToday { return .accentColor }
        switch status {
        case .allDone: return Color(.habitForest)
        case .someDone: return Color(.habitAmber)
        case .noneDone: return Color(.habitCoral).opacity(0.8)
        case .nothingDue: return Color(.habitoTextSecondary).opacity(0.7)
        }
    }

    private var strokeStyle: StrokeStyle {
        if isFuture {
            return StrokeStyle(lineWidth: 1, dash: [2, 3])
        }
        if isToday {
            return StrokeStyle(lineWidth: 2)
        }
        switch status {
        case .allDone, .noneDone:
            return StrokeStyle(lineWidth: 1.25)
        case .someDone:
            return StrokeStyle(lineWidth: 1.25, dash: [4, 2])
        case .nothingDue:
            return StrokeStyle(lineWidth: 1, dash: [2, 3])
        }
    }

    private var accessibilityText: String {
        var style = Date.FormatStyle.dateTime.weekday(.abbreviated).month(.abbreviated).day().year()
        style.calendar = calendar
        style.timeZone = calendar.timeZone
        let dateText = dayKey.date(calendar: calendar).formatted(style)
        if isFuture {
            return "\(dateText), Future date, unavailable"
        }
        if isToday {
            return "\(dateText), Today, \(statusLabel)"
        }
        return "\(dateText), \(statusLabel)"
    }

    var body: some View {
        NavigationLink {
            HistoryDayDetailView(dayKey: dayKey, today: today, calendar: calendar)
        } label: {
            VStack(spacing: 2) {
                Text(InsightFormatting.dayNumber(dayKey))
                    .font(isToday ? .caption.bold() : .caption)
                    .monospacedDigit()
                    .foregroundStyle(isFuture ? Color(.habitoTextSecondary) : Color(.habitoTextPrimary))
                    .lineLimit(1)
                    .minimumScaleFactor(0.65)

                let cappedSymbolSize = min(symbolSize, 24)
                if isFuture {
                    Color.clear
                        .frame(height: cappedSymbolSize)
                        .accessibilityHidden(true)
                } else {
                    Image(systemName: Self.symbolName(for: status))
                        .resizable()
                        .scaledToFit()
                        .font(.caption2.bold())
                        .foregroundStyle(statusColor)
                        .frame(maxWidth: cappedSymbolSize, maxHeight: cappedSymbolSize)
                        .frame(height: cappedSymbolSize)
                        .accessibilityHidden(true)
                }
            }
            .frame(maxWidth: .infinity, minHeight: HabitoMetrics.minTapTarget)
            .padding(.vertical, HabitoSpacing.xs)
            .background(fillColor, in: .rect(cornerRadius: HabitoRadius.sm))
            .overlay {
                RoundedRectangle(cornerRadius: HabitoRadius.sm)
                    .strokeBorder(strokeColor, style: strokeStyle)
            }
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(accessibilityText)
        .accessibilityAddTraits(isFuture ? [] : .isButton)
        .accessibilityIdentifier("history.day.\(dayKey.rawValue)")
        .disabled(isFuture)
    }

    static func symbolName(for status: CalendarDayStatus) -> String {
        switch status {
        case .allDone: "checkmark.circle.fill"
        case .someDone: "circle.lefthalf.filled"
        case .noneDone: "circle"
        case .nothingDue: "minus"
        }
    }

    static func accessibilityStatusLabel(for status: CalendarDayStatus) -> String {
        switch status {
        case .allDone: "All due habits completed"
        case .someDone: "Some habits completed"
        case .noneDone: "No habits completed"
        case .nothingDue: "Nothing due"
        }
    }
}

#Preview {
    let calendar = DayKey.isoCalendar()
    let today = DayKey(year: 2026, month: 12, day: 20)
    NavigationStack {
        HStack(spacing: HabitoSpacing.xs) {
            HistoryDayCellView(dayKey: today.addingDays(-3), today: today, status: .allDone, isToday: false, isFuture: false, calendar: calendar)
            HistoryDayCellView(dayKey: today.addingDays(-2), today: today, status: .someDone, isToday: false, isFuture: false, calendar: calendar)
            HistoryDayCellView(dayKey: today.addingDays(-1), today: today, status: .noneDone, isToday: false, isFuture: false, calendar: calendar)
            HistoryDayCellView(dayKey: today, today: today, status: .nothingDue, isToday: true, isFuture: false, calendar: calendar)
            HistoryDayCellView(dayKey: today.addingDays(1), today: today, status: .nothingDue, isToday: false, isFuture: true, calendar: calendar)
        }
        .padding()
    }
}
