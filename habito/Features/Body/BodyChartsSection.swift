import Charts
import SwiftUI

struct BodyChartsSection: View {
    @Binding var selectedRange: BodySeriesRange
    let endDay: DayKey
    let allMetrics: [BodyMetric]
    let weightUnit: WeightUnit
    let waterUnit: WaterUnit
    let waterGoalMl: Double?

    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private var calendar: Calendar { DayKey.isoCalendar() }

    private func points(for kind: BodyMetricKind) -> [BodySeriesPoint] {
        let startDay = endDay.addingDays(-(selectedRange.days - 1), calendar: calendar)
        var valuesByDay: [String: Double] = [:]
        for metric in allMetrics where metric.kindRaw == kind.rawValue {
            if metric.dayKey >= startDay.rawValue && metric.dayKey <= endDay.rawValue {
                valuesByDay[metric.dayKey] = metric.value
            }
        }
        return (0..<selectedRange.days).map { offset in
            let day = startDay.addingDays(offset, calendar: calendar)
            return BodySeriesPoint(dayKey: day, value: valuesByDay[day.rawValue])
        }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: HabitoSpacing.md) {
            HStack {
                Text("Trends")
                    .font(.title3.weight(.semibold))
                    .foregroundStyle(Color(.habitoTextPrimary))
                Spacer()
            }

            Picker("Chart Range", selection: $selectedRange) {
                Text("7D").tag(BodySeriesRange.week)
                Text("30D").tag(BodySeriesRange.month)
                Text("90D").tag(BodySeriesRange.quarter)
            }
            .pickerStyle(.segmented)
            .accessibilityLabel("Chart range")
            .accessibilityIdentifier("body.chart.range")

            weightChartCard
            waterChartCard
            sleepChartCard
            moodChartCard
        }
    }

    // MARK: - Weight

    private var weightChartCard: some View {
        let rawPoints = points(for: .weight)
        let logged = rawPoints.compactMap { point -> (date: Date, value: Double)? in
            guard let kg = point.value else { return nil }
            return (point.dayKey.date(calendar: calendar), BodyUnitConverter.displayWeight(fromKg: kg, unit: weightUnit))
        }

        return chartCard(
            title: "Weight",
            subtitle: weightUnit.symbol,
            systemImage: "scalemass",
            tint: HabitColor.teal.color,
            hasData: !logged.isEmpty
        ) {
            Chart {
                ForEach(Array(logged.enumerated()), id: \.offset) { _, entry in
                    LineMark(
                        x: .value("Date", entry.date, unit: .day),
                        y: .value("Weight", entry.value)
                    )
                    .foregroundStyle(HabitColor.teal.color)
                    .interpolationMethod(.catmullRom)
                    .lineStyle(StrokeStyle(lineWidth: 2.5))

                    PointMark(
                        x: .value("Date", entry.date, unit: .day),
                        y: .value("Weight", entry.value)
                    )
                    .foregroundStyle(HabitColor.teal.color)
                    .symbolSize(selectedRange == .quarter ? 18 : 36)
                }
            }
            .chartYScale(domain: .automatic(includesZero: false))
            .chartXScale(domain: dateDomain)
            .chartXAxis { xAxisMarks }
            .chartYAxisLabel(weightUnit.symbol)
            .frame(height: 180)
            .animation(reduceMotion ? nil : .easeOut(duration: 0.25), value: selectedRange)
        }
    }

    // MARK: - Water

    private var waterChartCard: some View {
        let rawPoints = points(for: .water)
        let logged = rawPoints.compactMap { point -> (date: Date, value: Double)? in
            guard let ml = point.value else { return nil }
            return (point.dayKey.date(calendar: calendar), BodyUnitConverter.displayWater(fromMl: ml, unit: waterUnit))
        }
        let goalValue = waterGoalMl.map { BodyUnitConverter.displayWater(fromMl: $0, unit: waterUnit) }

        return chartCard(
            title: "Water",
            subtitle: waterUnit.symbol,
            systemImage: "drop.fill",
            tint: HabitColor.indigo.color,
            hasData: !logged.isEmpty
        ) {
            Chart {
                ForEach(Array(logged.enumerated()), id: \.offset) { _, entry in
                    BarMark(
                        x: .value("Date", entry.date, unit: .day),
                        y: .value("Water", entry.value)
                    )
                    .foregroundStyle(HabitColor.indigo.color.gradient)
                    .cornerRadius(selectedRange == .week ? 4 : 2)
                }

                if let goalValue {
                    RuleMark(y: .value("Goal", goalValue))
                        .foregroundStyle(Color.secondary)
                        .lineStyle(StrokeStyle(lineWidth: 1, dash: [4, 4]))
                        .annotation(position: .top, alignment: .trailing) {
                            Text("Goal")
                                .font(.caption2)
                                .foregroundStyle(Color(.habitoTextSecondary))
                        }
                }
            }
            .chartXScale(domain: dateDomain)
            .chartXAxis { xAxisMarks }
            .chartYAxisLabel(waterUnit.symbol)
            .frame(height: 180)
            .animation(reduceMotion ? nil : .easeOut(duration: 0.25), value: selectedRange)
        }
    }

    // MARK: - Sleep

    private var sleepChartCard: some View {
        let rawPoints = points(for: .sleep)
        let logged = rawPoints.compactMap { point -> (date: Date, value: Double)? in
            guard let minutes = point.value else { return nil }
            return (point.dayKey.date(calendar: calendar), minutes / 60.0)
        }

        return chartCard(
            title: "Sleep",
            subtitle: "hours",
            systemImage: "bed.double.fill",
            tint: HabitColor.plum.color,
            hasData: !logged.isEmpty
        ) {
            Chart {
                ForEach(Array(logged.enumerated()), id: \.offset) { _, entry in
                    BarMark(
                        x: .value("Date", entry.date, unit: .day),
                        y: .value("Hours", entry.value)
                    )
                    .foregroundStyle(HabitColor.plum.color.gradient)
                    .cornerRadius(selectedRange == .week ? 4 : 2)
                }
            }
            .chartXScale(domain: dateDomain)
            .chartXAxis { xAxisMarks }
            .chartYAxisLabel("h")
            .frame(height: 180)
            .animation(reduceMotion ? nil : .easeOut(duration: 0.25), value: selectedRange)
        }
    }

    // MARK: - Mood

    private var moodChartCard: some View {
        let rawPoints = points(for: .mood)
        let logged = rawPoints.compactMap { point -> (date: Date, value: Double)? in
            guard let mood = point.value else { return nil }
            return (point.dayKey.date(calendar: calendar), mood)
        }

        return chartCard(
            title: "Mood",
            subtitle: "1–5 scale",
            systemImage: "face.smiling",
            tint: HabitColor.amber.color,
            hasData: !logged.isEmpty
        ) {
            Chart {
                ForEach(Array(logged.enumerated()), id: \.offset) { _, entry in
                    LineMark(
                        x: .value("Date", entry.date, unit: .day),
                        y: .value("Mood", entry.value)
                    )
                    .foregroundStyle(HabitColor.amber.color)
                    .lineStyle(StrokeStyle(lineWidth: 2.5))

                    PointMark(
                        x: .value("Date", entry.date, unit: .day),
                        y: .value("Mood", entry.value)
                    )
                    .foregroundStyle(HabitColor.amber.color)
                    .symbolSize(selectedRange == .quarter ? 18 : 36)
                }
            }
            .chartYScale(domain: 1...5)
            .chartXScale(domain: dateDomain)
            .chartXAxis { xAxisMarks }
            .chartYAxis {
                AxisMarks(values: [1, 2, 3, 4, 5])
            }
            .frame(height: 180)
            .animation(reduceMotion ? nil : .easeOut(duration: 0.25), value: selectedRange)
        }
    }

    // MARK: - Helpers

    private var dateDomain: ClosedRange<Date> {
        let start = endDay.addingDays(-(selectedRange.days - 1), calendar: calendar).date(calendar: calendar)
        let end = endDay.addingDays(1, calendar: calendar).date(calendar: calendar)
        return start...end
    }

    @AxisContentBuilder
    private var xAxisMarks: some AxisContent {
        switch selectedRange {
        case .week:
            AxisMarks(values: .stride(by: .day, count: 1)) { _ in
                AxisValueLabel(format: .dateTime.weekday(.narrow))
            }
        case .month:
            AxisMarks(values: .stride(by: .day, count: 7)) { _ in
                AxisGridLine()
                AxisValueLabel(format: .dateTime.month(.abbreviated).day())
            }
        case .quarter:
            AxisMarks(values: .stride(by: .month, count: 1)) { _ in
                AxisGridLine()
                AxisValueLabel(format: .dateTime.month(.abbreviated))
            }
        }
    }

    private func chartCard<ChartContent: View>(
        title: String,
        subtitle: String,
        systemImage: String,
        tint: Color,
        hasData: Bool,
        @ViewBuilder content: () -> ChartContent
    ) -> some View {
        VStack(alignment: .leading, spacing: HabitoSpacing.sm) {
            HStack(spacing: HabitoSpacing.xs) {
                Image(systemName: systemImage)
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(tint)
                    .accessibilityHidden(true)
                Text(title)
                    .font(.headline)
                    .foregroundStyle(Color(.habitoTextPrimary))
                Spacer()
                Text(subtitle)
                    .font(.caption)
                    .foregroundStyle(Color(.habitoTextSecondary))
            }

            if hasData {
                content()
            } else {
                Text("No \(title.lowercased()) entries in the last \(selectedRange.days) days.")
                    .font(.subheadline)
                    .foregroundStyle(Color(.habitoTextSecondary))
                    .frame(maxWidth: .infinity, minHeight: 80, alignment: .center)
            }
        }
        .padding(HabitoSpacing.lg)
        .frame(maxWidth: .infinity, alignment: .leading)
        .habitoSurface()
    }
}
