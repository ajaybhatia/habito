import SwiftData
import SwiftUI

struct BodyMetricsView: View {
    @Environment(\.modelContext) private var modelContext
    @Environment(\.appEnvironment) private var appEnvironment
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    @AppStorage("habito.unit.weight") private var weightUnitRaw: String = WeightUnit.kg.rawValue
    @AppStorage("habito.unit.water") private var waterUnitRaw: String = WaterUnit.ml.rawValue

    @Query(
        filter: #Predicate<BodyMetric> { $0.deletedAt == nil },
        sort: \BodyMetric.dayKey,
        order: .forward
    )
    private var allMetrics: [BodyMetric]

    @Query(
        filter: #Predicate<BodyGoal> { $0.deletedAt == nil }
    )
    private var activeGoals: [BodyGoal]

    @State private var today = DayKey.dayKey(for: Date(), calendar: DayKey.isoCalendar())
    @State private var selectedDay = DayKey.dayKey(for: Date(), calendar: DayKey.isoCalendar())
    @State private var selectedChartRange: BodySeriesRange = .week
    @State private var activeSheet: BodyMetricsSheet?
    @State private var errorMessage: String?

    init() {}

    private var calendar: Calendar { DayKey.isoCalendar() }

    private var weightUnit: WeightUnit { WeightUnit(rawValue: weightUnitRaw) ?? .kg }
    private var waterUnit: WaterUnit { WaterUnit(rawValue: waterUnitRaw) ?? .ml }

    private var deviceID: String {
        DeviceIdentifier.loadOrCreate(defaults: AppGroup.userDefaults(for: appEnvironment.appGroupID))
    }

    private var currentWaterGoalMl: Double? {
        activeGoals.first { $0.id == BodyGoal.dailyID }?.waterMl ?? activeGoals.first?.waterMl
    }

    private var canGoForward: Bool {
        selectedDay < today
    }

    private var todayDate: Date {
        today.date(calendar: calendar)
    }

    private var selectedDateBinding: Binding<Date> {
        Binding(
            get: { selectedDay.date(calendar: calendar) },
            set: { newDate in
                let candidate = DayKey.dayKey(for: newDate, calendar: calendar)
                selectedDay = min(candidate, today)
            }
        )
    }

    private func metricValue(_ kind: BodyMetricKind, on dayKey: DayKey) -> Double? {
        allMetrics.first { $0.kindRaw == kind.rawValue && $0.dayKey == dayKey.rawValue }?.value
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: HabitoSpacing.lg) {
                dateHeader
                weightCard
                waterCard
                sleepCard
                moodCard

                BodyChartsSection(
                    selectedRange: $selectedChartRange,
                    endDay: selectedDay,
                    allMetrics: allMetrics,
                    weightUnit: weightUnit,
                    waterUnit: waterUnit,
                    waterGoalMl: currentWaterGoalMl
                )
            }
            .padding(HabitoSpacing.lg)
        }
        .background(Color(.habitoBackground))
        .navigationTitle("Body Metrics")
        .onChange(of: scenePhase) { _, phase in
            if phase == .active {
                refreshToday()
            }
        }
        .onReceive(NotificationCenter.default.publisher(for: .NSCalendarDayChanged)) { _ in
            refreshToday()
        }
        .sheet(item: $activeSheet) { sheet in
            switch sheet {
            case .datePicker:
                NavigationStack {
                    DatePicker(
                        "Select Date",
                        selection: selectedDateBinding,
                        in: ...todayDate,
                        displayedComponents: .date
                    )
                    .datePickerStyle(.graphical)
                    .padding()
                    .navigationTitle("Select Date")
                    .navigationBarTitleDisplayMode(.inline)
                    .toolbar {
                        ToolbarItem(placement: .confirmationAction) {
                            Button("Done") {
                                activeSheet = nil
                            }
                            .frame(minHeight: HabitoMetrics.minTapTarget)
                        }
                    }
                }
                .presentationDetents([.medium])
            case .editor(let target):
                BodyMetricEditorSheet(
                    target: target,
                    dayKey: selectedDay,
                    deviceID: deviceID,
                    weightUnit: weightUnit,
                    waterUnit: waterUnit
                )
            case .waterGoal:
                WaterGoalSheet(
                    existingGoalMl: currentWaterGoalMl,
                    deviceID: deviceID,
                    waterUnit: waterUnit
                )
            }
        }
        .alert(
            "Body Metric Error",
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
        .accessibilityIdentifier("body.view")
    }

    // MARK: - Date Header

    private var dateHeader: some View {
        HStack(spacing: HabitoSpacing.sm) {
            Button {
                selectedDay = selectedDay.addingDays(-1, calendar: calendar)
            } label: {
                Image(systemName: "chevron.left")
                    .font(.body.weight(.semibold))
                    .frame(width: HabitoMetrics.minTapTarget, height: HabitoMetrics.minTapTarget)
                    .contentShape(.rect)
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Previous day")
            .accessibilityIdentifier("body.date.prev")

            Spacer()

            Button {
                activeSheet = .datePicker
            } label: {
                HStack(spacing: HabitoSpacing.xs) {
                    Image(systemName: "calendar")
                        .font(.subheadline)
                        .foregroundStyle(Color.accentColor)
                    Text(BodyFormatting.dateLabel(for: selectedDay, today: today, calendar: calendar))
                        .font(.headline)
                        .foregroundStyle(Color(.habitoTextPrimary))
                }
                .padding(.horizontal, HabitoSpacing.sm)
                .frame(minHeight: HabitoMetrics.minTapTarget)
                .contentShape(.rect)
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Select date")
            .accessibilityIdentifier("body.date.picker")

            Spacer()

            Button {
                guard canGoForward else { return }
                let next = selectedDay.addingDays(1, calendar: calendar)
                selectedDay = min(next, today)
            } label: {
                Image(systemName: "chevron.right")
                    .font(.body.weight(.semibold))
                    .foregroundStyle(canGoForward ? Color.accentColor : Color(.habitoTextSecondary).opacity(0.4))
                    .frame(width: HabitoMetrics.minTapTarget, height: HabitoMetrics.minTapTarget)
                    .contentShape(.rect)
            }
            .buttonStyle(.plain)
            .disabled(!canGoForward)
            .accessibilityLabel("Next day")
            .accessibilityIdentifier("body.date.next")
        }
        .padding(.horizontal, HabitoSpacing.xs)
        .habitoSurface(cornerRadius: HabitoRadius.md)
    }

    // MARK: - Weight Card

    private var weightCard: some View {
        let weightKg = metricValue(.weight, on: selectedDay)

        return Button {
            activeSheet = .editor(.weight(existingKg: weightKg))
        } label: {
            HStack(spacing: HabitoSpacing.md) {
                metricIcon("scalemass", tint: HabitColor.teal.color)

                VStack(alignment: .leading, spacing: 2) {
                    Text("Weight")
                        .font(.subheadline.weight(.medium))
                        .foregroundStyle(Color(.habitoTextSecondary))
                    if let weightKg {
                        Text(BodyUnitConverter.formatWeight(kg: weightKg, unit: weightUnit))
                            .font(.system(.title2, design: .rounded).weight(.bold).monospacedDigit())
                            .foregroundStyle(Color(.habitoTextPrimary))
                    } else {
                        Text("Not logged")
                            .font(.headline)
                            .foregroundStyle(Color(.habitoTextSecondary))
                    }
                }

                Spacer()

                Image(systemName: weightKg == nil ? "plus.circle.fill" : "pencil.circle")
                    .font(.title3)
                    .foregroundStyle(Color.accentColor)
                    .accessibilityHidden(true)
            }
            .padding(HabitoSpacing.lg)
            .frame(maxWidth: .infinity, minHeight: HabitoMetrics.minTapTarget, alignment: .leading)
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .habitoSurface()
        .accessibilityLabel(
            weightKg.map { "Weight, \(BodyUnitConverter.formatWeight(kg: $0, unit: weightUnit))" }
                ?? "Weight, not logged"
        )
        .accessibilityHint(weightKg == nil ? "Double tap to log weight" : "Double tap to edit weight")
        .accessibilityIdentifier("body.weight.card")
    }

    // MARK: - Water Card

    private var waterCard: some View {
        let waterMl = metricValue(.water, on: selectedDay)
        let currentMl = waterMl ?? 0
        let goalMl = currentWaterGoalMl
        let progressFraction: Double? = goalMl.map { $0 > 0 ? currentMl / $0 : 0 }
        let isGoalMet = (progressFraction ?? 0) >= 1.0

        return VStack(alignment: .leading, spacing: HabitoSpacing.md) {
            HStack(spacing: HabitoSpacing.md) {
                Button {
                    activeSheet = .editor(.waterEdit(existingMl: waterMl))
                } label: {
                    HStack(spacing: HabitoSpacing.md) {
                        metricIcon("drop.fill", tint: HabitColor.indigo.color)

                        VStack(alignment: .leading, spacing: 2) {
                            Text("Water")
                                .font(.subheadline.weight(.medium))
                                .foregroundStyle(Color(.habitoTextSecondary))
                            HStack(alignment: .firstTextBaseline, spacing: HabitoSpacing.xs) {
                                Text(BodyUnitConverter.formatWater(ml: currentMl, unit: waterUnit))
                                    .font(.system(.title2, design: .rounded).weight(.bold).monospacedDigit())
                                    .foregroundStyle(Color(.habitoTextPrimary))
                                if let goalMl {
                                    Text("/ \(BodyUnitConverter.formatWater(ml: goalMl, unit: waterUnit))")
                                        .font(.subheadline.monospacedDigit())
                                        .foregroundStyle(Color(.habitoTextSecondary))
                                }
                            }
                        }
                        Spacer()
                    }
                    .frame(minHeight: HabitoMetrics.minTapTarget)
                    .contentShape(.rect)
                }
                .buttonStyle(.plain)
                .accessibilityLabel(
                    "Water, \(BodyUnitConverter.formatWater(ml: currentMl, unit: waterUnit))"
                        + (goalMl.map { " of \(BodyUnitConverter.formatWater(ml: $0, unit: waterUnit))" } ?? "")
                )

                Button {
                    activeSheet = .waterGoal
                } label: {
                    Label("Goal", systemImage: "target")
                        .font(.caption.weight(.semibold))
                        .padding(.horizontal, HabitoSpacing.sm)
                        .frame(minHeight: HabitoMetrics.minTapTarget)
                }
                .buttonStyle(.bordered)
                .controlSize(.small)
                .accessibilityLabel(goalMl == nil ? "Set water goal" : "Edit water goal")
                .accessibilityIdentifier("body.water.goalButton")
            }

            if let progressFraction {
                let progressPercent = progressFraction.isFinite
                    ? Int(min(max(progressFraction * 100, 0), 9_999).rounded())
                    : 0
                VStack(alignment: .leading, spacing: HabitoSpacing.xs) {
                    ProgressView(value: min(max(progressFraction, 0), 1))
                        .tint(isGoalMet ? HabitColor.forest.color : HabitColor.indigo.color)
                        .animation(reduceMotion ? nil : .easeOut(duration: 0.25), value: progressFraction)
                        .accessibilityLabel("Water goal progress")
                        .accessibilityValue("\(progressPercent) percent")

                    HStack {
                        if isGoalMet {
                            HabitoBadge(text: "Goal reached", tint: HabitColor.forest.color)
                        } else if let goalMl {
                            let remaining = max(0, goalMl - currentMl)
                            Text("\(BodyUnitConverter.formatWater(ml: remaining, unit: waterUnit)) left")
                                .font(.caption.monospacedDigit())
                                .foregroundStyle(Color(.habitoTextSecondary))
                        }
                        Spacer()
                        Text("\(progressPercent)%")
                            .font(.caption.weight(.medium).monospacedDigit())
                            .foregroundStyle(Color(.habitoTextSecondary))
                    }
                }
            }

            HStack(spacing: HabitoSpacing.sm) {
                Button {
                    quickAddWater(ml: 250)
                } label: {
                    Text(BodyFormatting.quickAddLabel(ml: 250, unit: waterUnit))
                        .font(.subheadline.weight(.semibold).monospacedDigit())
                        .frame(maxWidth: .infinity, minHeight: HabitoMetrics.minTapTarget)
                }
                .buttonStyle(.bordered)
                .tint(HabitColor.indigo.color)
                .accessibilityLabel("Add \(BodyUnitConverter.formatWater(ml: 250, unit: waterUnit)) of water")
                .accessibilityIdentifier("body.water.quickAdd250")

                Button {
                    quickAddWater(ml: 500)
                } label: {
                    Text(BodyFormatting.quickAddLabel(ml: 500, unit: waterUnit))
                        .font(.subheadline.weight(.semibold).monospacedDigit())
                        .frame(maxWidth: .infinity, minHeight: HabitoMetrics.minTapTarget)
                }
                .buttonStyle(.bordered)
                .tint(HabitColor.indigo.color)
                .accessibilityLabel("Add \(BodyUnitConverter.formatWater(ml: 500, unit: waterUnit)) of water")
                .accessibilityIdentifier("body.water.quickAdd500")

                Button {
                    activeSheet = .editor(.waterAdd)
                } label: {
                    Text("Custom")
                        .font(.subheadline.weight(.semibold))
                        .frame(maxWidth: .infinity, minHeight: HabitoMetrics.minTapTarget)
                }
                .buttonStyle(.borderedProminent)
                .tint(HabitColor.indigo.color)
                .accessibilityLabel("Add custom water amount")
                .accessibilityIdentifier("body.water.customButton")
            }
        }
        .padding(HabitoSpacing.lg)
        .frame(maxWidth: .infinity, alignment: .leading)
        .habitoSurface()
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("body.water.card")
    }

    // MARK: - Sleep Card

    private var sleepCard: some View {
        let sleepMinutes = metricValue(.sleep, on: selectedDay)

        return Button {
            activeSheet = .editor(.sleep(existingMinutes: sleepMinutes))
        } label: {
            HStack(spacing: HabitoSpacing.md) {
                metricIcon("bed.double.fill", tint: HabitColor.plum.color)

                VStack(alignment: .leading, spacing: 2) {
                    Text("Sleep")
                        .font(.subheadline.weight(.medium))
                        .foregroundStyle(Color(.habitoTextSecondary))
                    if let sleepMinutes {
                        Text(BodyFormatting.formatSleep(minutes: sleepMinutes))
                            .font(.system(.title2, design: .rounded).weight(.bold).monospacedDigit())
                            .foregroundStyle(Color(.habitoTextPrimary))
                    } else {
                        Text("Not logged")
                            .font(.headline)
                            .foregroundStyle(Color(.habitoTextSecondary))
                    }
                }

                Spacer()

                Image(systemName: sleepMinutes == nil ? "plus.circle.fill" : "pencil.circle")
                    .font(.title3)
                    .foregroundStyle(Color.accentColor)
                    .accessibilityHidden(true)
            }
            .padding(HabitoSpacing.lg)
            .frame(maxWidth: .infinity, minHeight: HabitoMetrics.minTapTarget, alignment: .leading)
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .habitoSurface()
        .accessibilityLabel(
            sleepMinutes.map { "Sleep, \(BodyFormatting.formatSleep(minutes: $0))" }
                ?? "Sleep, not logged"
        )
        .accessibilityHint(sleepMinutes == nil ? "Double tap to log sleep" : "Double tap to edit sleep")
        .accessibilityIdentifier("body.sleep.card")
    }

    // MARK: - Mood Card

    private var moodCard: some View {
        let moodValue = metricValue(.mood, on: selectedDay).flatMap { raw -> Int? in
            guard raw.isFinite else { return nil }
            return Int(min(max(raw, 1), 5).rounded())
        }

        return Button {
            activeSheet = .editor(.mood(existingValue: moodValue))
        } label: {
            HStack(spacing: HabitoSpacing.md) {
                metricIcon(
                    moodValue.map { BodyFormatting.moodSymbol(for: $0) } ?? "face.smiling",
                    tint: HabitColor.amber.color
                )

                VStack(alignment: .leading, spacing: 2) {
                    Text("Mood")
                        .font(.subheadline.weight(.medium))
                        .foregroundStyle(Color(.habitoTextSecondary))
                    if let moodValue {
                        HStack(alignment: .firstTextBaseline, spacing: HabitoSpacing.xs) {
                            Text("\(moodValue) / 5")
                                .font(.system(.title2, design: .rounded).weight(.bold).monospacedDigit())
                                .foregroundStyle(Color(.habitoTextPrimary))
                            Text(BodyFormatting.moodLabel(for: moodValue))
                                .font(.subheadline)
                                .foregroundStyle(Color(.habitoTextSecondary))
                        }
                    } else {
                        Text("Not logged")
                            .font(.headline)
                            .foregroundStyle(Color(.habitoTextSecondary))
                    }
                }

                Spacer()

                Image(systemName: moodValue == nil ? "plus.circle.fill" : "pencil.circle")
                    .font(.title3)
                    .foregroundStyle(Color.accentColor)
                    .accessibilityHidden(true)
            }
            .padding(HabitoSpacing.lg)
            .frame(maxWidth: .infinity, minHeight: HabitoMetrics.minTapTarget, alignment: .leading)
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .habitoSurface()
        .accessibilityLabel(
            moodValue.map { "Mood, \($0) out of 5, \(BodyFormatting.moodLabel(for: $0))" }
                ?? "Mood, not logged"
        )
        .accessibilityHint(moodValue == nil ? "Double tap to log mood" : "Double tap to edit mood")
        .accessibilityIdentifier("body.mood.card")
    }

    // MARK: - Helpers

    private func metricIcon(_ systemImage: String, tint: Color) -> some View {
        Image(systemName: systemImage)
            .font(.title3.weight(.semibold))
            .foregroundStyle(tint)
            .frame(width: 40, height: 40)
            .background(tint.opacity(0.14), in: .rect(cornerRadius: HabitoRadius.md))
            .accessibilityHidden(true)
    }

    private func quickAddWater(ml: Double) {
        let service = BodyService(context: modelContext, deviceID: deviceID)
        do {
            try service.addWater(ml: ml, on: selectedDay)
        } catch let error as LocalizedError {
            errorMessage = error.errorDescription ?? StoreError.saveFailed.errorDescription
        } catch {
            errorMessage = StoreError.saveFailed.errorDescription
        }
    }

    private func refreshToday() {
        let latest = DayKey.dayKey(for: Date(), calendar: calendar)
        if latest != today {
            let wasViewingToday = selectedDay == today
            today = latest
            if wasViewingToday {
                selectedDay = latest
            }
        }
    }
}

private enum BodyMetricsSheet: Identifiable {
    case datePicker
    case editor(BodyEditorTarget)
    case waterGoal

    var id: String {
        switch self {
        case .datePicker: "datePicker"
        case .editor(let target): "editor-\(target.id)"
        case .waterGoal: "waterGoal"
        }
    }
}

#Preview {
    NavigationStack {
        BodyMetricsView()
    }
    .modelContainer(for: HabitoSchemaV1.models + BodySchema.models, inMemory: true)
}
