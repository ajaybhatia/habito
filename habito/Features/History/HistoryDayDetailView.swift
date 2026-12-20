import Foundation
import SwiftData
import SwiftUI

struct HistoryDayDetailView: View {
    let dayKey: DayKey
    let today: DayKey
    let calendar: Calendar

    init(dayKey: DayKey, today: DayKey, calendar: Calendar = DayKey.isoCalendar()) {
        self.dayKey = dayKey
        self.today = today
        self.calendar = calendar
    }

    private var formattedTitle: String {
        var style = Date.FormatStyle.dateTime.weekday(.abbreviated).month(.abbreviated).day().year()
        style.calendar = calendar
        style.timeZone = calendar.timeZone
        return dayKey.date(calendar: calendar).formatted(style)
    }

    var body: some View {
        VStack(spacing: 0) {
            if dayKey > today {
                HabitoEmptyState(
                    title: "Future Date Unavailable",
                    systemImage: "calendar.badge.exclamationmark",
                    description: "Future date, unavailable. Check-ins can only be recorded for today or past days."
                )
                .accessibilityElement(children: .contain)
                .accessibilityIdentifier("history.detail.future")
            } else {
                DayTimelineView(
                    dayKey: dayKey,
                    today: today,
                    calendar: calendar,
                    emptyStateIdentifier: "history.detail.empty"
                )
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Color(.habitoBackground))
        .navigationTitle(formattedTitle)
        .navigationBarTitleDisplayMode(.inline)
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("history.detail.view")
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
