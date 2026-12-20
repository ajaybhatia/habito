import Foundation
import SwiftData
import SwiftUI

struct HistoryView: View {
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    @State private var today: DayKey
    @State private var displayedMonth: HistoryMonth

    init() {
        let initialToday = DayKey.dayKey(for: Date(), calendar: DayKey.isoCalendar())
        _today = State(initialValue: initialToday)
        _displayedMonth = State(initialValue: HistoryMonth(dayKey: initialToday))
    }

    private var calendar: Calendar {
        DayKey.isoCalendar()
    }

    private var currentMonth: HistoryMonth {
        HistoryMonth(dayKey: today)
    }

    var body: some View {
        let activeCalendar = calendar
        ScrollView {
            VStack(spacing: HabitoSpacing.lg) {
                monthHeader(calendar: activeCalendar)
                HistoryMonthGridView(
                    month: displayedMonth,
                    today: today,
                    calendar: activeCalendar
                )
                .id("\(displayedMonth.year)-\(displayedMonth.month)-\(today.rawValue)")
            }
            .padding(.horizontal, HabitoSpacing.sm)
            .padding(.vertical, HabitoSpacing.lg)
        }
        .background(Color(.habitoBackground))
        .navigationTitle("History")
        .navigationBarTitleDisplayMode(.inline)
        .navigationDestination(for: DayKey.self) { dayKey in
            HistoryDayDetailView(dayKey: dayKey, today: today, calendar: activeCalendar)
        }
        .onChange(of: scenePhase) { _, phase in
            if phase == .active {
                refreshToday()
            }
        }
        .onReceive(NotificationCenter.default.publisher(for: .NSCalendarDayChanged)) { _ in
            refreshToday()
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("history.view")
    }

    @ViewBuilder
    private func monthHeader(calendar: Calendar) -> some View {
        let title = Text(displayedMonth.formattedTitle(calendar: calendar))
            .font(.headline)
            .foregroundStyle(Color(.habitoTextPrimary))
            .frame(maxWidth: .infinity)
            .multilineTextAlignment(.center)
            .accessibilityAddTraits(.isHeader)
            .accessibilityIdentifier("history.month.title")

        let previousButton = Button("Previous month", systemImage: "chevron.left") {
            stepMonth(by: -1, calendar: calendar)
        }
        .labelStyle(.iconOnly)
        .font(.body.weight(.semibold))
        .frame(minWidth: HabitoMetrics.minTapTarget, minHeight: HabitoMetrics.minTapTarget)
        .contentShape(.rect)
        .accessibilityIdentifier("history.month.previous")

        let nextButton = Button("Next month", systemImage: "chevron.right") {
            stepMonth(by: 1, calendar: calendar)
        }
        .labelStyle(.iconOnly)
        .font(.body.weight(.semibold))
        .frame(minWidth: HabitoMetrics.minTapTarget, minHeight: HabitoMetrics.minTapTarget)
        .contentShape(.rect)
        .disabled(displayedMonth >= currentMonth)
        .accessibilityIdentifier("history.month.next")

        Group {
            if dynamicTypeSize.isAccessibilitySize {
                VStack(spacing: HabitoSpacing.xs) {
                    title
                    HStack(spacing: HabitoSpacing.lg) {
                        previousButton
                        Spacer(minLength: HabitoSpacing.sm)
                        nextButton
                    }
                }
                .padding(.vertical, HabitoSpacing.xs)
            } else {
                HStack(spacing: HabitoSpacing.sm) {
                    previousButton
                    title
                    nextButton
                }
            }
        }
        .padding(.horizontal, HabitoSpacing.xs)
        .habitoSurface(cornerRadius: HabitoRadius.md)
    }

    private func stepMonth(by offset: Int, calendar: Calendar) {
        let target = displayedMonth.addingMonths(offset, calendar: calendar)
        guard target <= currentMonth else { return }
        if reduceMotion {
            displayedMonth = target
        } else {
            withAnimation(.easeInOut(duration: 0.2)) {
                displayedMonth = target
            }
        }
    }

    private func refreshToday() {
        let latest = DayKey.dayKey(for: Date(), calendar: calendar)
        if latest != today {
            today = latest
            let latestMonth = HistoryMonth(dayKey: latest)
            if displayedMonth > latestMonth {
                displayedMonth = latestMonth
            }
        }
    }
}

#Preview {
    NavigationStack {
        HistoryView()
    }
    .modelContainer(for: HabitoSchemaV1.models, inMemory: true)
}
