import SwiftData
import SwiftUI

struct DietView: View {
    @Environment(\.modelContext) private var modelContext
    @Environment(\.appEnvironment) private var appEnvironment
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    @Query(
        filter: #Predicate<FoodEntry> { $0.deletedAt == nil },
        sort: \FoodEntry.loggedAt,
        order: .forward
    )
    private var allEntries: [FoodEntry]

    @Query(
        filter: #Predicate<FoodGoal> { $0.deletedAt == nil }
    )
    private var activeGoals: [FoodGoal]

    @State private var today = DayKey.dayKey(for: Date(), calendar: DayKey.isoCalendar())
    @State private var selectedDay = DayKey.dayKey(for: Date(), calendar: DayKey.isoCalendar())
    @State private var repository: IFCTFoodRepository?
    @State private var showSearch = false
    @State private var searchDefaultMeal: MealType = .breakfast
    @State private var showBarcode = false
    @State private var pendingOpenBarcode = false
    @State private var showDatePicker = false
    @State private var showGoals = false
    @State private var showAttribution = false
    @State private var showCustomFoods = false
    @State private var customFoodsNavigationTask: Task<Void, Never>?
    @State private var editingTarget: FoodLogTarget?
    @State private var errorMessage: String?

    private var calendar: Calendar { DayKey.isoCalendar() }

    private var deviceID: String {
        DeviceIdentifier.loadOrCreate(defaults: AppGroup.userDefaults(for: appEnvironment.appGroupID))
    }

    private var currentGoal: FoodGoal? {
        activeGoals.first { $0.id == FoodGoal.dailyID } ?? activeGoals.first
    }

    private var dayEntries: [FoodEntry] {
        allEntries.filter { $0.dayKey == selectedDay.rawValue }
    }

    private var dailyTotals: NutritionTotals {
        dayEntries.reduce(.zero) { $0 + $1.nutrition }
    }

    private var goalProgress: NutritionGoalProgress {
        dailyTotals.progress(against: currentGoal?.snapshot)
    }

    private var canGoForward: Bool {
        selectedDay < today
    }

    private var selectedDateBinding: Binding<Date> {
        Binding(
            get: {
                selectedDay.date(calendar: calendar)
            },
            set: { newDate in
                let candidate = DayKey.dayKey(for: newDate, calendar: calendar)
                selectedDay = min(candidate, today)
            }
        )
    }

    private var todayDate: Date {
        today.date(calendar: calendar)
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: HabitoSpacing.lg) {
                dateHeader
                summaryCard

                if dayEntries.isEmpty {
                    emptyDayCard
                }

                ForEach(MealType.allCases) { meal in
                    mealSection(meal)
                }

                attributionFooter
            }
            .padding(HabitoSpacing.lg)
        }
        .background(Color(.habitoBackground))
        .navigationTitle("Diet")
        .navigationDestination(isPresented: $showCustomFoods) {
            CustomFoodsView(
                dayKey: selectedDay,
                defaultMeal: defaultMealForCurrentHour(),
                deviceID: deviceID
            )
        }
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Button {
                    searchDefaultMeal = defaultMealForCurrentHour()
                    showSearch = true
                } label: {
                    Label("Add Food", systemImage: "plus")
                        .frame(minWidth: HabitoMetrics.minTapTarget, minHeight: HabitoMetrics.minTapTarget)
                }
                .accessibilityIdentifier("diet.addFood")
            }

            ToolbarItem(placement: .topBarTrailing) {
                Button {
                    showBarcode = true
                } label: {
                    Label("Scan Barcode", systemImage: "barcode.viewfinder")
                        .frame(minWidth: HabitoMetrics.minTapTarget, minHeight: HabitoMetrics.minTapTarget)
                }
                .accessibilityIdentifier("diet.barcodeButton")
            }

            ToolbarItem(placement: .topBarTrailing) {
                Menu {
                    Button {
                        openCustomFoodsAfterMenuDismissal()
                    } label: {
                        Label("Custom Foods", systemImage: "square.and.pencil")
                    }
                    .accessibilityIdentifier("diet.customFoodsButton")

                    Button {
                        showGoals = true
                    } label: {
                        Label("Goals", systemImage: "target")
                    }
                    .accessibilityIdentifier("diet.goalsButton")

                    Divider()

                    Button {
                        showAttribution = true
                    } label: {
                        Label("Data Attribution", systemImage: "info.circle")
                    }
                    .accessibilityIdentifier("diet.attributionButton")
                } label: {
                    Label("More", systemImage: "ellipsis.circle")
                        .frame(minWidth: HabitoMetrics.minTapTarget, minHeight: HabitoMetrics.minTapTarget)
                }
                .accessibilityIdentifier("diet.moreMenu")
            }
        }
        .task {
            if repository == nil {
                repository = await IFCTRepositoryLoader.shared.load()
            }
        }
        .onChange(of: scenePhase) { _, phase in
            if phase == .active {
                refreshToday()
            }
        }
        .onReceive(NotificationCenter.default.publisher(for: .NSCalendarDayChanged)) { _ in
            refreshToday()
        }
        .onDisappear {
            customFoodsNavigationTask?.cancel()
            customFoodsNavigationTask = nil
        }
        .sheet(
            isPresented: $showSearch,
            onDismiss: {
                if pendingOpenBarcode {
                    pendingOpenBarcode = false
                    showBarcode = true
                }
            }
        ) {
            FoodSearchSheet(
                dayKey: selectedDay,
                defaultMeal: searchDefaultMeal,
                deviceID: deviceID,
                repository: repository,
                onOpenBarcode: {
                    pendingOpenBarcode = true
                }
            )
        }
        .sheet(isPresented: $showDatePicker) {
            NavigationStack {
                DatePicker(
                    "Select Diary Date",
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
                            showDatePicker = false
                        }
                        .frame(minHeight: HabitoMetrics.minTapTarget)
                    }
                }
            }
            .presentationDetents([.medium])
        }
        .sheet(isPresented: $showBarcode) {
            BarcodeScannerSheet(
                dayKey: selectedDay,
                defaultMeal: defaultMealForCurrentHour(),
                deviceID: deviceID
            )
        }
        .sheet(isPresented: $showGoals) {
            DietGoalsSheet(deviceID: deviceID, existingGoal: currentGoal)
        }
        .sheet(isPresented: $showAttribution) {
            DietAttributionSheet(
                meta: repository?.meta,
                measuresNote: repository?.measuresMeta?.note
            )
        }
        .sheet(item: $editingTarget) { target in
            FoodLogSheet(
                target: target,
                dayKey: selectedDay,
                defaultMeal: defaultMealForCurrentHour(),
                deviceID: deviceID
            )
        }
        .alert(
            "Diet Action Failed",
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
        .accessibilityIdentifier("diet.view")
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
            .accessibilityIdentifier("diet.date.previous")

            Spacer()

            Button {
                showDatePicker = true
            } label: {
                HStack(spacing: HabitoSpacing.xs) {
                    Image(systemName: "calendar")
                        .font(.subheadline)
                        .foregroundStyle(Color.accentColor)
                    Text(DietFormatting.dateLabel(for: selectedDay, today: today, calendar: calendar))
                        .font(.headline)
                        .foregroundStyle(Color(.habitoTextPrimary))
                        .accessibilityIdentifier("diet.date.label")
                }
                .padding(.horizontal, HabitoSpacing.sm)
                .frame(minHeight: HabitoMetrics.minTapTarget)
                .contentShape(.rect)
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Select diary date")
            .accessibilityIdentifier("diet.date.picker")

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
            .accessibilityIdentifier("diet.date.next")
        }
        .padding(.horizontal, HabitoSpacing.xs)
        .habitoSurface(cornerRadius: HabitoRadius.md)
    }

    // MARK: - Daily Summary

    private var summaryCard: some View {
        let rounded = dailyTotals.roundedForDisplay
        let kcalProgress = goalProgress.kcal

        return VStack(alignment: .leading, spacing: HabitoSpacing.md) {
            HStack(alignment: .firstTextBaseline) {
                VStack(alignment: .leading, spacing: 2) {
                    Text("Calories")
                        .font(.caption.weight(.medium))
                        .foregroundStyle(Color(.habitoTextSecondary))
                    HStack(alignment: .firstTextBaseline, spacing: HabitoSpacing.xs) {
                        Text(DietFormatting.formatKcal(rounded.kcal))
                            .font(.system(.largeTitle, design: .rounded).weight(.bold).monospacedDigit())
                            .foregroundStyle((kcalProgress?.isOverGoal ?? false) ? HabitColor.coral.color : Color(.habitoTextPrimary))
                            .accessibilityIdentifier("diet.summary.kcal")
                        if let kcalProgress {
                            Text("/ \(DietFormatting.formatKcal(kcalProgress.target)) kcal")
                                .font(.subheadline.monospacedDigit())
                                .foregroundStyle(Color(.habitoTextSecondary))
                        } else {
                            Text("kcal")
                                .font(.subheadline)
                                .foregroundStyle(Color(.habitoTextSecondary))
                        }
                    }
                }

                Spacer()

                if let kcalProgress {
                    if kcalProgress.isOverGoal {
                        HabitoBadge(
                            text: "+\(DietFormatting.formatKcal(rounded.kcal - kcalProgress.target)) over",
                            tint: HabitColor.coral.color
                        )
                        .accessibilityIdentifier("diet.summary.overGoal")
                    } else {
                        Text("\(DietFormatting.formatKcal(max(0, kcalProgress.target - rounded.kcal))) left")
                            .font(.caption.weight(.medium).monospacedDigit())
                            .foregroundStyle(Color(.habitoTextSecondary))
                            .accessibilityIdentifier("diet.summary.remaining")
                    }
                } else {
                    Button("Set Goals") {
                        showGoals = true
                    }
                    .font(.caption.weight(.semibold))
                    .buttonStyle(.bordered)
                    .controlSize(.small)
                    .frame(minHeight: HabitoMetrics.minTapTarget)
                    .accessibilityIdentifier("diet.summary.setGoals")
                }
            }

            if let kcalProgress {
                macroBar(
                    label: "Calories",
                    progress: kcalProgress,
                    tint: kcalProgress.isOverGoal ? HabitColor.coral.color : Color.accentColor
                )
            }

            Divider()

            VStack(spacing: HabitoSpacing.sm) {
                macroProgressRow(
                    title: "Protein",
                    actual: rounded.protein,
                    progress: goalProgress.protein,
                    tint: HabitColor.teal.color,
                    identifier: "diet.summary.protein"
                )
                macroProgressRow(
                    title: "Carbs",
                    actual: rounded.carbs,
                    progress: goalProgress.carbs,
                    tint: HabitColor.amber.color,
                    identifier: "diet.summary.carbs"
                )
                macroProgressRow(
                    title: "Fat",
                    actual: rounded.fat,
                    progress: goalProgress.fat,
                    tint: HabitColor.coral.color,
                    identifier: "diet.summary.fat"
                )
            }
        }
        .padding(HabitoSpacing.lg)
        .frame(maxWidth: .infinity, alignment: .leading)
        .habitoSurface()
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("diet.summary.card")
    }

    private func macroProgressRow(
        title: String,
        actual: Double,
        progress: GoalProgress?,
        tint: Color,
        identifier: String
    ) -> some View {
        let isOver = progress?.isOverGoal ?? false
        let barColor = isOver ? HabitColor.coral.color : tint

        return VStack(alignment: .leading, spacing: HabitoSpacing.xs) {
            HStack {
                Text(title)
                    .font(.subheadline.weight(.medium))
                    .foregroundStyle(Color(.habitoTextPrimary))
                Spacer()
                if let progress {
                    HStack(spacing: HabitoSpacing.xs) {
                        Text("\(DietFormatting.formatMacro(actual)) / \(DietFormatting.formatMacro(progress.target)) g")
                            .font(.subheadline.monospacedDigit())
                            .foregroundStyle(isOver ? HabitColor.coral.color : Color(.habitoTextSecondary))
                        if isOver {
                            Image(systemName: "exclamationmark.circle.fill")
                                .font(.caption)
                                .foregroundStyle(HabitColor.coral.color)
                                .accessibilityLabel("Over goal")
                        }
                    }
                } else {
                    Text(DietFormatting.formatMacroWithUnit(actual))
                        .font(.subheadline.monospacedDigit())
                        .foregroundStyle(Color(.habitoTextSecondary))
                }
            }
            .accessibilityIdentifier(identifier)

            if let progress {
                macroBar(label: title, progress: progress, tint: barColor)
            }
        }
    }

    private func macroBar(label: String, progress: GoalProgress, tint: Color) -> some View {
        GeometryReader { proxy in
            let width = max(0, proxy.size.width * progress.clampedFraction)
            ZStack(alignment: .leading) {
                Capsule()
                    .fill(Color.secondary.opacity(0.16))
                Capsule()
                    .fill(tint)
                    .frame(width: width)
                    .animation(reduceMotion ? nil : .easeOut(duration: 0.25), value: progress.clampedFraction)
            }
        }
        .frame(height: 6)
        .accessibilityLabel("\(label) progress")
        .accessibilityValue("\(Int((progress.fraction * 100).rounded())) percent")
    }

    // MARK: - Empty Day

    private var emptyDayCard: some View {
        HabitoEmptyState(
            title: "No Foods Logged",
            systemImage: "fork.knife",
            description: "Log your first meal for \(DietFormatting.dateLabel(for: selectedDay, today: today, calendar: calendar).lowercased()) from IFCT 2017, Open Food Facts, or a custom food.",
            actionTitle: "Add First Food",
            actionIdentifier: "diet.empty.addFood",
            action: {
                searchDefaultMeal = defaultMealForCurrentHour()
                showSearch = true
            }
        )
        .padding(.vertical, HabitoSpacing.sm)
        .habitoSurface()
    }

    // MARK: - Meal Sections

    private func mealSection(_ meal: MealType) -> some View {
        let entries = dayEntries.filter { $0.meal == meal }
        let totals = entries.reduce(.zero) { $0 + $1.nutrition }.roundedForDisplay

        return VStack(alignment: .leading, spacing: HabitoSpacing.sm) {
            HStack(spacing: HabitoSpacing.sm) {
                Image(systemName: mealIcon(meal))
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(Color.accentColor)
                    .accessibilityHidden(true)

                VStack(alignment: .leading, spacing: 2) {
                    Text(meal.displayName)
                        .font(.headline)
                        .foregroundStyle(Color(.habitoTextPrimary))
                    if !entries.isEmpty {
                        Text(DietFormatting.formatTotalsSummary(totals))
                            .font(.caption.monospacedDigit())
                            .foregroundStyle(Color(.habitoTextSecondary))
                    }
                }

                Spacer()

                Button {
                    searchDefaultMeal = meal
                    showSearch = true
                } label: {
                    Image(systemName: "plus.circle.fill")
                        .font(.title3)
                        .foregroundStyle(Color.accentColor)
                        .frame(minWidth: HabitoMetrics.minTapTarget, minHeight: HabitoMetrics.minTapTarget)
                        .contentShape(.rect)
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Add food to \(meal.displayName)")
                .accessibilityIdentifier("diet.meal.\(meal.rawValue).add")
            }

            if entries.isEmpty {
                Text("Nothing logged yet.")
                    .font(.subheadline)
                    .foregroundStyle(Color(.habitoTextSecondary))
                    .padding(.vertical, HabitoSpacing.xs)
            } else {
                VStack(spacing: 0) {
                    ForEach(Array(entries.enumerated()), id: \.element.id) { index, entry in
                        entryRow(entry)
                        if index < entries.count - 1 {
                            Divider()
                                .padding(.vertical, HabitoSpacing.xs)
                        }
                    }
                }
            }
        }
        .padding(HabitoSpacing.lg)
        .frame(maxWidth: .infinity, alignment: .leading)
        .habitoSurface()
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("diet.meal.\(meal.rawValue)")
    }

    private func entryRow(_ entry: FoodEntry) -> some View {
        let rounded = entry.nutrition.roundedForDisplay
        return HStack(spacing: HabitoSpacing.sm) {
            Button {
                editingTarget = .editEntry(entry)
            } label: {
                VStack(alignment: .leading, spacing: 2) {
                    HStack(spacing: HabitoSpacing.xs) {
                        Text(entry.name)
                            .font(.body.weight(.medium))
                            .foregroundStyle(Color(.habitoTextPrimary))
                            .lineLimit(2)
                            .multilineTextAlignment(.leading)
                        if entry.source == .custom {
                            HabitoBadge(text: "Custom", tint: HabitColor.amber.color)
                        } else if entry.source == .off {
                            HabitoBadge(text: "OFF", tint: HabitColor.indigo.color)
                        }
                    }
                    Text("\(entry.quantityText) • \(DietFormatting.formatGrams(entry.grams))")
                        .font(.caption.monospacedDigit())
                        .foregroundStyle(Color(.habitoTextSecondary))
                    Text("P \(DietFormatting.formatMacro(rounded.protein))g • C \(DietFormatting.formatMacro(rounded.carbs))g • F \(DietFormatting.formatMacro(rounded.fat))g")
                        .font(.caption2.monospacedDigit())
                        .foregroundStyle(Color(.habitoTextSecondary))
                }
                .frame(maxWidth: .infinity, minHeight: HabitoMetrics.minTapTarget, alignment: .leading)
                .contentShape(.rect)
            }
            .buttonStyle(.plain)
            .accessibilityIdentifier("diet.entry.\(entry.id.uuidString)")

            VStack(alignment: .trailing, spacing: 2) {
                Text(DietFormatting.formatKcal(rounded.kcal))
                    .font(.body.weight(.semibold).monospacedDigit())
                    .foregroundStyle(Color(.habitoTextPrimary))
                Text("kcal")
                    .font(.caption2)
                    .foregroundStyle(Color(.habitoTextSecondary))
            }

            Button(role: .destructive) {
                deleteEntry(entry)
            } label: {
                Image(systemName: "trash")
                    .font(.subheadline)
                    .foregroundStyle(Color(.habitoTextSecondary))
                    .frame(minWidth: HabitoMetrics.minTapTarget, minHeight: HabitoMetrics.minTapTarget)
                    .contentShape(.rect)
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Delete \(entry.name)")
            .accessibilityIdentifier("diet.entry.delete.\(entry.id.uuidString)")
        }
        .contextMenu {
            Button {
                editingTarget = .editEntry(entry)
            } label: {
                Label("Edit Entry", systemImage: "pencil")
            }
            Button(role: .destructive) {
                deleteEntry(entry)
            } label: {
                Label("Delete", systemImage: "trash")
            }
        }
    }

    // MARK: - Attribution Footer

    private var attributionFooter: some View {
        Button {
            showAttribution = true
        } label: {
            VStack(alignment: .leading, spacing: HabitoSpacing.xs) {
                HStack {
                    Image(systemName: "info.circle")
                        .font(.caption)
                    Text("Data Sources & Attribution")
                        .font(.caption.weight(.semibold))
                    Spacer()
                    Image(systemName: "chevron.right")
                        .font(.caption2)
                }
                .foregroundStyle(Color(.habitoTextSecondary))

                Text(footerAttributionText)
                    .font(.caption2)
                    .foregroundStyle(Color(.habitoTextSecondary))
                    .multilineTextAlignment(.leading)
            }
            .padding(HabitoSpacing.md)
            .frame(maxWidth: .infinity, minHeight: HabitoMetrics.minTapTarget, alignment: .leading)
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier("diet.attribution.footer")
    }

    private var footerAttributionText: String {
        let ifct = repository?.meta?.attribution
            ?? "Nutrition data from ICMR-NIN IFCT 2017 (@ifct2017/compositions@2.0.9, MIT)."
        return "\(ifct) Barcode & online search by Open Food Facts (ODbL)."
    }

    // MARK: - Helpers

    private func mealIcon(_ meal: MealType) -> String {
        switch meal {
        case .breakfast: "sunrise"
        case .lunch: "sun.max"
        case .dinner: "moon.stars"
        case .snacks: "cup.and.saucer"
        }
    }

    private func defaultMealForCurrentHour() -> MealType {
        let hour = calendar.component(.hour, from: Date())
        switch hour {
        case 5..<11: return .breakfast
        case 11..<16: return .lunch
        case 18..<23: return .dinner
        default: return .snacks
        }
    }

    private func deleteEntry(_ entry: FoodEntry) {
        let service = DietService(context: modelContext, deviceID: deviceID)
        do {
            try service.deleteEntry(id: entry.id)
        } catch let error as LocalizedError {
            errorMessage = error.errorDescription ?? StoreError.saveFailed.errorDescription
        } catch {
            errorMessage = StoreError.saveFailed.errorDescription
        }
    }

    private func openCustomFoodsAfterMenuDismissal() {
        customFoodsNavigationTask?.cancel()
        customFoodsNavigationTask = Task { @MainActor in
            // Wait for the toolbar Menu dismissal animation before pushing onto NavigationStack.
            try? await Task.sleep(for: .milliseconds(250))
            guard !Task.isCancelled else { return }
            customFoodsNavigationTask = nil
            showCustomFoods = true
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

#Preview {
    NavigationStack {
        DietView()
    }
    .modelContainer(for: HabitoSchemaV1.models + DietSchema.models, inMemory: true)
}
