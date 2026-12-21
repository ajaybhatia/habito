import SwiftData
import SwiftUI

enum FoodLogTarget: Identifiable {
    case ifct(IFCTFood, measures: [IFCTMeasureOption])
    case off(OFFProduct)
    case custom(CustomFood)
    case editEntry(FoodEntry)

    var id: String {
        switch self {
        case .ifct(let food, _): "ifct-\(food.code)"
        case .off(let product): "off-\(product.barcode)"
        case .custom(let food): "custom-\(food.id.uuidString)"
        case .editEntry(let entry): "edit-\(entry.id.uuidString)"
        }
    }
}

struct FoodLogSheet: View {
    let target: FoodLogTarget
    let dayKey: DayKey
    let defaultMeal: MealType
    let deviceID: String
    var onSaved: (() -> Void)? = nil

    @Environment(\.dismiss) private var dismiss
    @Environment(\.modelContext) private var modelContext

    @State private var selectedMeal: MealType = .breakfast
    @State private var gramsText = "100"
    @State private var selectedOptionID: String?
    @State private var quantityLabel = "100 g"
    @State private var errorMessage: String?

    private var isEditing: Bool {
        if case .editEntry = target { return true }
        return false
    }

    private var displayName: String {
        switch target {
        case .ifct(let food, _): food.name
        case .off(let product): product.name
        case .custom(let food): food.name
        case .editEntry(let entry): entry.name
        }
    }

    private var subtitleText: String? {
        switch target {
        case .ifct(let food, _): food.group
        case .off(let product):
            [product.brand, product.servingSize].compactMap { $0 }.joined(separator: " • ")
        case .custom(let food):
            food.brand
        case .editEntry(let entry):
            entry.source.displayName
        }
    }

    private var source: FoodSource {
        switch target {
        case .ifct: .ifct
        case .off: .off
        case .custom: .custom
        case .editEntry(let entry): entry.source
        }
    }

    private var measureOptions: [IFCTMeasureOption] {
        switch target {
        case .ifct(_, let measures):
            measures
        case .off:
            IFCTMeasureOption.standardPresets
        case .custom(let food):
            [IFCTMeasureOption(
                id: "custom-serving",
                name: food.servingName,
                grams: food.servingGrams,
                sourceNote: nil,
                isPreset: false
            )] + IFCTMeasureOption.standardPresets
        case .editEntry:
            IFCTMeasureOption.standardPresets
        }
    }

    private var parsedGrams: Double {
        DietFormatting.parseNumber(gramsText) ?? 0
    }

    private var computedNutrition: NutritionTotals {
        let grams = parsedGrams
        guard grams.isFinite, grams > 0 else { return .zero }

        switch target {
        case .ifct(let food, _):
            return food.nutrition(forGrams: grams)
        case .off(let product):
            let per100 = NutritionTotals(
                kcal: product.kcalPer100g,
                protein: product.proteinPer100g,
                carbs: product.carbsPer100g,
                fat: product.fatPer100g
            )
            return per100.scaled(by: grams / 100.0)
        case .custom(let food):
            return food.nutrition(forGrams: grams)
        case .editEntry(let entry):
            guard entry.grams.isFinite, entry.grams > 0 else { return .zero }
            if abs(grams - entry.grams) < 1e-6 {
                return entry.nutrition
            }
            return entry.nutrition.scaled(by: grams / entry.grams)
        }
    }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    VStack(alignment: .leading, spacing: HabitoSpacing.xs) {
                        HStack(alignment: .firstTextBaseline, spacing: HabitoSpacing.sm) {
                            Text(displayName)
                                .font(.headline)
                                .foregroundStyle(Color(.habitoTextPrimary))
                            Spacer(minLength: HabitoSpacing.xs)
                            HabitoBadge(text: source.displayName, tint: sourceBadgeTint)
                        }
                        if let subtitleText, !subtitleText.isEmpty {
                            Text(subtitleText)
                                .font(.subheadline)
                                .foregroundStyle(Color(.habitoTextSecondary))
                        }
                        if case .off(let product) = target {
                            Text(product.attribution)
                                .font(.caption)
                                .foregroundStyle(Color(.habitoTextSecondary))
                        }
                    }
                    .padding(.vertical, HabitoSpacing.xs)
                }

                Section("Meal") {
                    Picker("Meal", selection: $selectedMeal) {
                        ForEach(MealType.allCases) { meal in
                            Text(meal.displayName).tag(meal)
                        }
                    }
                    .pickerStyle(.segmented)
                    .accessibilityIdentifier("diet.log.mealPicker")
                }

                Section {
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: HabitoSpacing.sm) {
                            ForEach(measureOptions) { option in
                                optionChip(option)
                            }
                        }
                        .padding(.vertical, HabitoSpacing.xs)
                    }
                    .listRowInsets(EdgeInsets(top: 4, leading: 16, bottom: 4, trailing: 16))

                    HStack {
                        Text("Weight")
                        Spacer(minLength: HabitoSpacing.sm)
                        TextField("Grams", text: $gramsText)
                            .keyboardType(.decimalPad)
                            .multilineTextAlignment(.trailing)
                            .frame(maxWidth: 110)
                            .accessibilityIdentifier("diet.log.grams")
                            .onChange(of: gramsText) { _, newValue in
                                if let grams = DietFormatting.parseNumber(newValue), grams > 0 {
                                    if let selectedID = selectedOptionID,
                                       let match = measureOptions.first(where: { $0.id == selectedID }),
                                       abs(match.grams - grams) > 0.05
                                    {
                                        selectedOptionID = nil
                                        quantityLabel = DietFormatting.formatGrams(grams)
                                    } else if selectedOptionID == nil {
                                        quantityLabel = DietFormatting.formatGrams(grams)
                                    }
                                }
                            }
                        Text("g")
                            .foregroundStyle(Color(.habitoTextSecondary))
                    }
                    .frame(minHeight: HabitoMetrics.minTapTarget)

                    HStack {
                        Text("Quantity label")
                        Spacer(minLength: HabitoSpacing.sm)
                        TextField("e.g. 1 katori", text: $quantityLabel)
                            .multilineTextAlignment(.trailing)
                            .frame(maxWidth: 180)
                            .accessibilityIdentifier("diet.log.quantityLabel")
                    }
                    .frame(minHeight: HabitoMetrics.minTapTarget)
                } header: {
                    Text("Portion")
                } footer: {
                    if let selectedOption = measureOptions.first(where: { $0.id == selectedOptionID }),
                       let note = selectedOption.sourceNote, !note.isEmpty
                    {
                        Text(note)
                    }
                }

                Section("Nutrition Preview") {
                    nutritionPreviewCard
                }

                if let errorMessage {
                    Section {
                        Text(errorMessage)
                            .font(.subheadline)
                            .foregroundStyle(.red)
                            .accessibilityIdentifier("diet.log.error")
                    }
                }
            }
            .navigationTitle(isEditing ? "Edit Entry" : "Log Food")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") {
                        dismiss()
                    }
                    .frame(minHeight: HabitoMetrics.minTapTarget)
                    .accessibilityIdentifier("diet.log.cancel")
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save") {
                        save()
                    }
                    .frame(minHeight: HabitoMetrics.minTapTarget)
                    .accessibilityIdentifier("diet.log.save")
                }
            }
            .onAppear(perform: configureInitialState)
        }
        .accessibilityIdentifier("diet.log.sheet")
    }

    private var sourceBadgeTint: Color {
        switch source {
        case .ifct: HabitColor.forest.color
        case .off: HabitColor.indigo.color
        case .custom: HabitColor.amber.color
        }
    }

    private func optionChip(_ option: IFCTMeasureOption) -> some View {
        let isSelected = selectedOptionID == option.id
        return Button {
            selectedOptionID = option.id
            gramsText = formatRawGrams(option.grams)
            quantityLabel = option.name
        } label: {
            VStack(spacing: 2) {
                Text(option.name)
                    .font(.subheadline.weight(.medium))
                if !option.isPreset {
                    Text(DietFormatting.formatGrams(option.grams))
                        .font(.caption2)
                        .foregroundStyle(isSelected ? .white.opacity(0.9) : Color(.habitoTextSecondary))
                }
            }
            .padding(.horizontal, HabitoSpacing.md)
            .padding(.vertical, HabitoSpacing.sm)
            .frame(minHeight: HabitoMetrics.minTapTarget)
            .background(
                isSelected ? Color.accentColor : Color.secondary.opacity(0.12),
                in: .capsule
            )
            .foregroundStyle(isSelected ? .white : Color(.habitoTextPrimary))
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier("diet.log.option.\(option.id)")
    }

    private var nutritionPreviewCard: some View {
        let rounded = computedNutrition.roundedForDisplay
        return VStack(spacing: HabitoSpacing.md) {
            HStack(alignment: .firstTextBaseline) {
                Text("Energy")
                    .font(.subheadline)
                    .foregroundStyle(Color(.habitoTextSecondary))
                Spacer()
                Text("\(DietFormatting.formatKcal(rounded.kcal)) kcal")
                    .font(.title2.weight(.bold).monospacedDigit())
                    .foregroundStyle(Color(.habitoTextPrimary))
                    .accessibilityIdentifier("diet.log.preview.kcal")
            }

            Divider()

            HStack(spacing: HabitoSpacing.lg) {
                macroStat(label: "Protein", value: DietFormatting.formatMacroWithUnit(rounded.protein), tint: HabitColor.teal.color)
                macroStat(label: "Carbs", value: DietFormatting.formatMacroWithUnit(rounded.carbs), tint: HabitColor.amber.color)
                macroStat(label: "Fat", value: DietFormatting.formatMacroWithUnit(rounded.fat), tint: HabitColor.coral.color)
            }
        }
        .padding(.vertical, HabitoSpacing.xs)
    }

    private func macroStat(label: String, value: String, tint: Color) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(label)
                .font(.caption)
                .foregroundStyle(tint)
            Text(value)
                .font(.subheadline.weight(.semibold).monospacedDigit())
                .foregroundStyle(Color(.habitoTextPrimary))
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func configureInitialState() {
        switch target {
        case .ifct(_, let measures):
            selectedMeal = defaultMeal
            if let first = measures.first {
                selectedOptionID = first.id
                gramsText = formatRawGrams(first.grams)
                quantityLabel = first.name
            } else {
                selectedOptionID = "preset-100g"
                gramsText = "100"
                quantityLabel = "100 g"
            }
        case .off:
            selectedMeal = defaultMeal
            selectedOptionID = "preset-100g"
            gramsText = "100"
            quantityLabel = "100 g"
        case .custom(let food):
            selectedMeal = defaultMeal
            selectedOptionID = "custom-serving"
            gramsText = formatRawGrams(food.servingGrams)
            quantityLabel = food.servingName
        case .editEntry(let entry):
            selectedMeal = entry.meal
            gramsText = formatRawGrams(entry.grams)
            quantityLabel = entry.quantityText
            selectedOptionID = measureOptions.first { abs($0.grams - entry.grams) < 0.05 }?.id
        }
    }

    private func formatRawGrams(_ grams: Double) -> String {
        if grams == grams.rounded() {
            return String(format: "%.0f", grams)
        }
        return String(format: "%.1f", grams)
    }

    private func save() {
        errorMessage = nil
        let grams = parsedGrams
        guard grams.isFinite, grams > 0, grams <= DietValidator.maxGrams else {
            errorMessage = DietValidationError.invalidGrams.errorDescription
            return
        }

        let trimmedLabel = quantityLabel.trimmingCharacters(in: .whitespacesAndNewlines)
        let finalLabel = trimmedLabel.isEmpty ? DietFormatting.formatGrams(grams) : trimmedLabel
        let service = DietService(context: modelContext, deviceID: deviceID)

        do {
            switch target {
            case .ifct(let food, _):
                try service.logFood(
                    FoodEntryDraft(
                        meal: selectedMeal,
                        name: food.name,
                        source: .ifct,
                        sourceRef: food.code,
                        grams: grams,
                        quantityText: finalLabel,
                        nutrition: computedNutrition
                    ),
                    on: dayKey
                )
            case .off(let product):
                try service.logFood(
                    FoodEntryDraft(
                        meal: selectedMeal,
                        name: product.name,
                        source: .off,
                        sourceRef: product.barcode,
                        grams: grams,
                        quantityText: finalLabel,
                        nutrition: computedNutrition
                    ),
                    on: dayKey
                )
            case .custom(let food):
                try service.logCustomFood(
                    food,
                    meal: selectedMeal,
                    grams: grams,
                    quantityText: finalLabel,
                    on: dayKey
                )
            case .editEntry(let entry):
                try service.updateEntry(
                    id: entry.id,
                    meal: selectedMeal,
                    quantityText: finalLabel,
                    grams: grams,
                    nutrition: computedNutrition
                )
            }
            onSaved?()
            dismiss()
        } catch let error as LocalizedError {
            errorMessage = error.errorDescription ?? StoreError.saveFailed.errorDescription
        } catch {
            errorMessage = StoreError.saveFailed.errorDescription
        }
    }
}
