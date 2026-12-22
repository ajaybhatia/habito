import SwiftData
import SwiftUI

struct CycleView: View {
    @Environment(\.modelContext) private var modelContext
    @Environment(\.appEnvironment) private var appEnvironment
    @Environment(\.scenePhase) private var scenePhase

    @Query(
        filter: #Predicate<CycleDay> { $0.deletedAt == nil },
        sort: \CycleDay.dayKey,
        order: .forward
    )
    private var cycleDays: [CycleDay]

    @State private var today = DayKey.dayKey(for: Date(), calendar: DayKey.isoCalendar())
    @State private var monthAnchor = DayKey.dayKey(for: Date(), calendar: DayKey.isoCalendar())
    @State private var selectedDay: DayKey?
    @State private var isPresentingEditor = false
    @State private var errorMessage: String?

    init() {}

    private var calendar: Calendar { DayKey.isoCalendar() }

    private var deviceID: String {
        DeviceIdentifier.loadOrCreate(defaults: AppGroup.userDefaults(for: appEnvironment.appGroupID))
    }

    private var service: CycleService {
        CycleService(context: modelContext, deviceID: deviceID, calendarProvider: { calendar })
    }

    private var loggedByDay: [String: CycleDay] {
        Dictionary(cycleDays.map { ($0.dayKey, $0) }, uniquingKeysWith: { _, latest in latest })
    }

    private var monthStart: DayKey {
        monthStart(for: monthAnchor)
    }

    private var monthTitle: String {
        let date = monthStart.date(calendar: calendar)
        let formatter = DateFormatter()
        formatter.calendar = calendar
        formatter.locale = .autoupdatingCurrent
        formatter.dateFormat = "MMMM yyyy"
        return formatter.string(from: date)
    }

    private var canGoToNextMonth: Bool {
        monthStart < monthStart(for: today)
    }

    private var prediction: CyclePrediction? {
        try? service.prediction()
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: HabitoSpacing.lg) {
                predictionCard
                calendarCard
            }
            .padding(HabitoSpacing.lg)
        }
        .background(Color(.habitoBackground))
        .navigationTitle("Cycle")
        .onChange(of: scenePhase) { _, phase in
            if phase == .active {
                refreshToday()
            }
        }
        .onReceive(NotificationCenter.default.publisher(for: .NSCalendarDayChanged)) { _ in
            refreshToday()
        }
        .sheet(isPresented: $isPresentingEditor) {
            if let selectedDay {
                CycleDayEditorSheet(
                    dayKey: selectedDay,
                    existingDay: loggedByDay[selectedDay.rawValue],
                    deviceID: deviceID,
                    today: today
                )
            }
        }
        .alert(
            "Cycle Action Failed",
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
        .accessibilityIdentifier("cycle.view")
    }

    private var predictionCard: some View {
        VStack(alignment: .leading, spacing: HabitoSpacing.sm) {
            Text("Next period estimate")
                .font(.headline)
                .foregroundStyle(Color(.habitoTextPrimary))

            if let prediction {
                HStack(alignment: .firstTextBaseline, spacing: HabitoSpacing.lg) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(prediction.predictedNextStart.date(calendar: calendar).formatted(date: .abbreviated, time: .omitted))
                            .font(.system(.title3, design: .rounded).weight(.bold))
                            .foregroundStyle(Color(.habitoTextPrimary))
                        Text("Estimated next start")
                            .font(.caption)
                            .foregroundStyle(Color(.habitoTextSecondary))
                    }

                    VStack(alignment: .leading, spacing: 2) {
                        Text("\(prediction.averageCycleLengthDays) days")
                            .font(.system(.title3, design: .rounded).weight(.bold))
                            .foregroundStyle(Color(.habitoTextPrimary))
                            .monospacedDigit()
                        Text("Average cycle length")
                            .font(.caption)
                            .foregroundStyle(Color(.habitoTextSecondary))
                    }
                }
                .padding(.top, HabitoSpacing.xs)

                Text(prediction.disclaimer)
                    .font(.footnote)
                    .foregroundStyle(Color(.habitoTextSecondary))
                    .fixedSize(horizontal: false, vertical: true)
                    .accessibilityIdentifier("cycle.prediction.disclaimer")
            } else {
                Text("Log at least 2 period starts to see an estimated next start date.")
                    .font(.subheadline)
                    .foregroundStyle(Color(.habitoTextSecondary))
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .padding(HabitoSpacing.lg)
        .frame(maxWidth: .infinity, alignment: .leading)
        .habitoSurface()
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("cycle.prediction.card")
    }

    private var calendarCard: some View {
        VStack(alignment: .leading, spacing: HabitoSpacing.md) {
            monthHeader
            weekdayHeader
            monthGrid
            legend
        }
        .padding(HabitoSpacing.lg)
        .frame(maxWidth: .infinity, alignment: .leading)
        .habitoSurface()
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("cycle.calendar")
    }

    private var monthHeader: some View {
        HStack(spacing: HabitoSpacing.sm) {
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
            .accessibilityIdentifier("cycle.month.prev")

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
            .accessibilityIdentifier("cycle.month.next")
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
        let cells = monthCells()
        let columns = Array(repeating: GridItem(.flexible(), spacing: HabitoSpacing.xs), count: 7)
        return LazyVGrid(columns: columns, spacing: HabitoSpacing.xs) {
            ForEach(cells) { cell in
                dayCell(cell)
            }
        }
    }

    private func dayCell(_ cell: CalendarCell) -> some View {
        Group {
            if let day = cell.dayKey {
                let isFuture = day > today
                let logged = loggedByDay[day.rawValue]
                let isToday = day == today

                Button {
                    guard !isFuture else { return }
                    selectedDay = day
                    isPresentingEditor = true
                } label: {
                    ZStack {
                        RoundedRectangle(cornerRadius: HabitoRadius.sm)
                            .fill(dayBackground(for: logged))

                        if let logged {
                            VStack(spacing: 4) {
                                Text("\(dayNumber(for: day))")
                                    .font(.subheadline.weight(isToday ? .bold : .medium))
                                    .foregroundStyle(dayForeground(for: logged))
                                Circle()
                                    .fill(flowColor(for: logged.flow))
                                    .frame(width: 6, height: 6)
                            }
                        } else {
                            Text("\(dayNumber(for: day))")
                                .font(.subheadline.weight(isToday ? .bold : .regular))
                                .foregroundStyle(isFuture ? Color(.habitoTextSecondary).opacity(0.35) : Color(.habitoTextPrimary))
                        }

                        if isToday {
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
                .accessibilityLabel(dayAccessibilityLabel(for: day, logged: logged, isFuture: isFuture))
                .accessibilityHint(isFuture ? "Future dates cannot be logged" : "Opens day editor")
                .accessibilityIdentifier("cycle.calendar.day.\(day.rawValue)")
            } else {
                Color.clear
                    .frame(maxWidth: .infinity)
                    .frame(minHeight: HabitoMetrics.minTapTarget)
                    .accessibilityHidden(true)
            }
        }
    }

    private var legend: some View {
        HStack(spacing: HabitoSpacing.md) {
            legendItem(title: CycleFlow.light.displayName, color: flowColor(for: .light))
            legendItem(title: CycleFlow.medium.displayName, color: flowColor(for: .medium))
            legendItem(title: CycleFlow.heavy.displayName, color: flowColor(for: .heavy))
        }
        .padding(.top, HabitoSpacing.xs)
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Flow legend: Light, Medium, Heavy")
    }

    private func legendItem(title: String, color: Color) -> some View {
        HStack(spacing: HabitoSpacing.xs) {
            Circle()
                .fill(color)
                .frame(width: 8, height: 8)
            Text(title)
                .font(.caption)
                .foregroundStyle(Color(.habitoTextSecondary))
        }
    }

    private func dayBackground(for logged: CycleDay?) -> Color {
        guard let logged else { return Color.clear }
        return flowColor(for: logged.flow).opacity(0.18)
    }

    private func dayForeground(for logged: CycleDay) -> Color {
        flowColor(for: logged.flow)
    }

    private func flowColor(for flow: CycleFlow) -> Color {
        switch flow {
        case .light: HabitColor.rose.color
        case .medium: HabitColor.coral.color
        case .heavy: HabitColor.plum.color
        }
    }

    private func dayAccessibilityLabel(for day: DayKey, logged: CycleDay?, isFuture: Bool) -> String {
        let dateText = day.date(calendar: calendar).formatted(date: .long, time: .omitted)
        if let logged {
            return "\(dateText), \(logged.flow.displayName) flow logged"
        }
        if isFuture {
            return "\(dateText), future date"
        }
        return "\(dateText), no entry"
    }

    private func monthCells() -> [CalendarCell] {
        let start = monthStart
        let daysInMonth = numberOfDays(in: start)
        let leadingEmpty = start.isoWeekday(calendar: calendar) - 1
        var cells: [CalendarCell] = []

        for index in 0..<leadingEmpty {
            cells.append(CalendarCell(id: "pad-\(index)", dayKey: nil))
        }

        for offset in 0..<daysInMonth {
            let day = start.addingDays(offset, calendar: calendar)
            cells.append(CalendarCell(id: day.rawValue, dayKey: day))
        }

        while cells.count % 7 != 0 {
            cells.append(CalendarCell(id: "trail-\(cells.count)", dayKey: nil))
        }

        return cells
    }

    private func monthStart(for day: DayKey) -> DayKey {
        let components = day.rawValue.split(separator: "-")
        guard components.count == 3,
              let year = Int(components[0]),
              let month = Int(components[1])
        else {
            return day
        }
        return DayKey(year: year, month: month, day: 1)
    }

    private func previousMonthStart(from start: DayKey) -> DayKey {
        let components = start.rawValue.split(separator: "-")
        guard components.count == 3,
              let year = Int(components[0]),
              let month = Int(components[1])
        else {
            return start
        }
        if month == 1 {
            return DayKey(year: year - 1, month: 12, day: 1)
        }
        return DayKey(year: year, month: month - 1, day: 1)
    }

    private func nextMonthStart(from start: DayKey) -> DayKey {
        let components = start.rawValue.split(separator: "-")
        guard components.count == 3,
              let year = Int(components[0]),
              let month = Int(components[1])
        else {
            return start
        }
        if month == 12 {
            return DayKey(year: year + 1, month: 1, day: 1)
        }
        return DayKey(year: year, month: month + 1, day: 1)
    }

    private func numberOfDays(in monthStart: DayKey) -> Int {
        let components = monthStart.rawValue.split(separator: "-")
        guard components.count == 3,
              let year = Int(components[0]),
              let month = Int(components[1])
        else {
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
        guard parts.count == 3, let day = Int(parts[2]) else { return 0 }
        return day
    }

    private func orderedWeekdaySymbols() -> [String] {
        let symbols = calendar.veryShortStandaloneWeekdaySymbols
        // Calendar weekday: 1=Sun ... 7=Sat. We want Monday-first.
        guard symbols.count == 7 else { return ["M", "T", "W", "T", "F", "S", "S"] }
        let sundayFirst = symbols
        // Move Sunday (index 0) to end: Mon..Sun
        return Array(sundayFirst.dropFirst()) + [sundayFirst[0]]
    }

    private func refreshToday() {
        let latest = DayKey.dayKey(for: Date(), calendar: calendar)
        if latest != today {
            let wasViewingCurrentMonth = monthStart == monthStart(for: today)
            today = latest
            if wasViewingCurrentMonth || monthStart > monthStart(for: today) {
                monthAnchor = latest
            }
        }
    }
}

private struct CalendarCell: Identifiable {
    let id: String
    let dayKey: DayKey?
}
