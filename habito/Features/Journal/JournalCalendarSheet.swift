import SwiftUI

struct JournalCalendarSheet: View {
    let selectedDay: DayKey
    let today: DayKey
    let calendar: Calendar
    let loadEntryDays: (_ year: Int, _ month: Int) -> Set<DayKey>
    let onSelect: (DayKey) -> Void

    @Environment(\.dismiss) private var dismiss

    @State private var monthAnchor: DayKey
    @State private var entryDays: Set<DayKey> = []

    init(
        selectedDay: DayKey,
        today: DayKey,
        calendar: Calendar,
        loadEntryDays: @escaping (_ year: Int, _ month: Int) -> Set<DayKey>,
        onSelect: @escaping (DayKey) -> Void
    ) {
        self.selectedDay = selectedDay
        self.today = today
        self.calendar = calendar
        self.loadEntryDays = loadEntryDays
        self.onSelect = onSelect
        _monthAnchor = State(initialValue: Self.monthStart(for: selectedDay))
    }

    private var monthStart: DayKey {
        Self.monthStart(for: monthAnchor)
    }

    private var canGoToNextMonth: Bool {
        monthStart < Self.monthStart(for: today)
    }

    private var monthTitle: String {
        let date = monthStart.date(calendar: calendar)
        let formatter = DateFormatter()
        formatter.calendar = calendar
        formatter.locale = .autoupdatingCurrent
        formatter.dateFormat = "MMMM yyyy"
        return formatter.string(from: date)
    }

    var body: some View {
        NavigationStack {
            VStack(spacing: HabitoSpacing.lg) {
                monthHeader
                weekdayHeader
                monthGrid

                Button {
                    onSelect(today)
                    dismiss()
                } label: {
                    Text("Jump to Today")
                        .frame(maxWidth: .infinity)
                        .frame(minHeight: HabitoMetrics.minTapTarget)
                }
                .buttonStyle(.bordered)
                .disabled(selectedDay == today)

                Spacer()
            }
            .padding(HabitoSpacing.lg)
            .background(Color(.habitoBackground))
            .navigationTitle("Choose Date")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Close") { dismiss() }
                }
            }
            .onAppear(perform: reloadMarkers)
            .onChange(of: monthAnchor) { _, _ in reloadMarkers() }
        }
        .presentationDetents([.medium, .large])
    }

    private var monthHeader: some View {
        HStack {
            Button {
                monthAnchor = previousMonthStart(from: monthStart)
            } label: {
                Image(systemName: "chevron.left")
                    .font(.body.weight(.semibold))
                    .frame(width: HabitoMetrics.minTapTarget, height: HabitoMetrics.minTapTarget)
                    .contentShape(.rect)
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Previous month")

            Spacer()

            Text(monthTitle)
                .font(.headline)
                .foregroundStyle(Color(.habitoTextPrimary))

            Spacer()

            Button {
                guard canGoToNextMonth else { return }
                monthAnchor = nextMonthStart(from: monthStart)
            } label: {
                Image(systemName: "chevron.right")
                    .font(.body.weight(.semibold))
                    .foregroundStyle(canGoToNextMonth ? Color.accentColor : Color(.habitoTextSecondary).opacity(0.4))
                    .frame(width: HabitoMetrics.minTapTarget, height: HabitoMetrics.minTapTarget)
                    .contentShape(.rect)
            }
            .buttonStyle(.plain)
            .disabled(!canGoToNextMonth)
            .accessibilityLabel("Next month")
        }
    }

    private var weekdayHeader: some View {
        let symbols = orderedWeekdaySymbols()
        return HStack(spacing: 0) {
            ForEach(Array(symbols.enumerated()), id: \.offset) { _, symbol in
                Text(symbol)
                    .font(.caption2.weight(.semibold))
                    .foregroundStyle(Color(.habitoTextSecondary))
                    .frame(maxWidth: .infinity)
            }
        }
        .accessibilityHidden(true)
    }

    private var monthGrid: some View {
        let columns = Array(repeating: GridItem(.flexible(), spacing: HabitoSpacing.xs), count: 7)
        return LazyVGrid(columns: columns, spacing: HabitoSpacing.xs) {
            ForEach(monthCells()) { cell in
                dayCell(cell)
            }
        }
    }

    @ViewBuilder
    private func dayCell(_ cell: CalendarDayCell) -> some View {
        if let day = cell.dayKey {
            let isFuture = day > today
            let isSelected = day == selectedDay
            let isToday = day == today
            let hasEntry = entryDays.contains(day)

            Button {
                guard !isFuture else { return }
                onSelect(day)
                dismiss()
            } label: {
                ZStack {
                    RoundedRectangle(cornerRadius: HabitoRadius.sm)
                        .fill(isSelected ? Color.accentColor : Color.clear)

                    VStack(spacing: 3) {
                        Text("\(dayNumber(for: day))")
                            .font(.subheadline.weight(isSelected || isToday ? .bold : .regular))
                            .foregroundStyle(
                                isSelected
                                    ? Color.white
                                    : isFuture
                                        ? Color(.habitoTextSecondary).opacity(0.35)
                                        : Color(.habitoTextPrimary)
                            )

                        Circle()
                            .fill(hasEntry ? (isSelected ? Color.white : Color.accentColor) : Color.clear)
                            .frame(width: 5, height: 5)
                    }

                    if isToday && !isSelected {
                        RoundedRectangle(cornerRadius: HabitoRadius.sm)
                            .strokeBorder(Color.accentColor, lineWidth: 1.5)
                    }
                }
                .frame(maxWidth: .infinity)
                .frame(minHeight: HabitoMetrics.minTapTarget)
                .contentShape(.rect)
            }
            .buttonStyle(.plain)
            .disabled(isFuture)
            .accessibilityLabel(accessibilityLabel(for: day, hasEntry: hasEntry, isFuture: isFuture))
        } else {
            Color.clear
                .frame(maxWidth: .infinity)
                .frame(minHeight: HabitoMetrics.minTapTarget)
                .accessibilityHidden(true)
        }
    }

    private func reloadMarkers() {
        let parts = monthStart.rawValue.split(separator: "-")
        guard parts.count == 3,
              let year = Int(parts[0]),
              let month = Int(parts[1])
        else {
            entryDays = []
            return
        }
        entryDays = loadEntryDays(year, month)
    }

    private func accessibilityLabel(for day: DayKey, hasEntry: Bool, isFuture: Bool) -> String {
        let dateText = day.date(calendar: calendar).formatted(date: .long, time: .omitted)
        if isFuture { return "\(dateText), future date" }
        if hasEntry { return "\(dateText), has journal entry" }
        return "\(dateText), no entry"
    }

    private func monthCells() -> [CalendarDayCell] {
        let start = monthStart
        let count = numberOfDays(in: start)
        let leadingEmpty = start.isoWeekday(calendar: calendar) - 1
        var cells: [CalendarDayCell] = []

        for index in 0..<leadingEmpty {
            cells.append(CalendarDayCell(id: "pad-\(index)", dayKey: nil))
        }
        for offset in 0..<count {
            let day = start.addingDays(offset, calendar: calendar)
            cells.append(CalendarDayCell(id: day.rawValue, dayKey: day))
        }
        while cells.count % 7 != 0 {
            cells.append(CalendarDayCell(id: "trail-\(cells.count)", dayKey: nil))
        }
        return cells
    }

    private static func monthStart(for day: DayKey) -> DayKey {
        let parts = day.rawValue.split(separator: "-")
        guard parts.count == 3,
              let year = Int(parts[0]),
              let month = Int(parts[1])
        else {
            return day
        }
        return DayKey(year: year, month: month, day: 1)
    }

    private func previousMonthStart(from start: DayKey) -> DayKey {
        let parts = start.rawValue.split(separator: "-")
        guard parts.count == 3, let year = Int(parts[0]), let month = Int(parts[1]) else {
            return start
        }
        return month == 1
            ? DayKey(year: year - 1, month: 12, day: 1)
            : DayKey(year: year, month: month - 1, day: 1)
    }

    private func nextMonthStart(from start: DayKey) -> DayKey {
        let parts = start.rawValue.split(separator: "-")
        guard parts.count == 3, let year = Int(parts[0]), let month = Int(parts[1]) else {
            return start
        }
        return month == 12
            ? DayKey(year: year + 1, month: 1, day: 1)
            : DayKey(year: year, month: month + 1, day: 1)
    }

    private func numberOfDays(in start: DayKey) -> Int {
        let parts = start.rawValue.split(separator: "-")
        guard parts.count == 3, let year = Int(parts[0]), let month = Int(parts[1]) else {
            return 30
        }
        var comps = DateComponents()
        comps.year = year
        comps.month = month
        guard let date = calendar.date(from: comps),
              let range = calendar.range(of: .day, in: .month, for: date)
        else {
            return 30
        }
        return range.count
    }

    private func dayNumber(for day: DayKey) -> Int {
        let parts = day.rawValue.split(separator: "-")
        guard parts.count == 3, let number = Int(parts[2]) else { return 0 }
        return number
    }

    private func orderedWeekdaySymbols() -> [String] {
        let symbols = calendar.veryShortStandaloneWeekdaySymbols
        guard symbols.count == 7 else { return ["M", "T", "W", "T", "F", "S", "S"] }
        return Array(symbols.dropFirst()) + [symbols[0]]
    }
}

private struct CalendarDayCell: Identifiable {
    let id: String
    let dayKey: DayKey?
}
