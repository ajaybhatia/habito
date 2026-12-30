import SwiftData
import SwiftUI

struct FoodSearchSheet: View {
    let dayKey: DayKey
    let defaultMeal: MealType
    let deviceID: String
    let repository: IFCTFoodRepository?
    let onOpenBarcode: () -> Void

    @Environment(\.dismiss) private var dismiss
    @Environment(\.appEnvironment) private var appEnvironment
    @Environment(AccountSyncCoordinator.self) private var accountSync
    @Query(
        filter: #Predicate<CustomFood> { $0.deletedAt == nil },
        sort: \CustomFood.name,
        order: .forward
    )
    private var customFoods: [CustomFood]

    @State private var query = ""
    @State private var ifctResults: [IFCTFood] = []
    @State private var offResults: [OFFProduct] = []
    @State private var isSearchingOFF = false
    @State private var hasSearchedOFF = false
    @State private var offErrorMessage: String?
    @State private var isEstimatingAI = false
    @State private var aiErrorMessage: String?
    @State private var pendingEstimate: FoodEstimate?
    @State private var loggingTarget: FoodLogTarget?
    @State private var showCustomEditor = false
    @State private var pendingCustomFood: CustomFood?
    @State private var shouldDismissAfterLog = false

    private var trimmedQuery: String {
        query.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private var matchingCustomFoods: [CustomFood] {
        let folded = IFCTFoodSearchIndex.fold(query)
        guard !folded.isEmpty else { return Array(customFoods.prefix(10)) }
        return customFoods.filter { food in
            if IFCTFoodSearchIndex.fold(food.name).contains(folded) {
                return true
            }
            guard let brand = food.brand else { return false }
            return IFCTFoodSearchIndex.fold(brand).contains(folded)
        }
    }

    var body: some View {
        NavigationStack {
            List {
                if !matchingCustomFoods.isEmpty {
                    Section("Custom Foods") {
                        ForEach(matchingCustomFoods) { food in
                            Button {
                                loggingTarget = .custom(food)
                            } label: {
                                HStack(spacing: HabitoSpacing.sm) {
                                    VStack(alignment: .leading, spacing: 2) {
                                        Text(food.name)
                                            .font(.body)
                                            .foregroundStyle(Color(.habitoTextPrimary))
                                        Text("\(food.servingName) (\(DietFormatting.formatGrams(food.servingGrams))) • \(DietFormatting.formatKcal(food.kcal)) kcal")
                                            .font(.caption.monospacedDigit())
                                            .foregroundStyle(Color(.habitoTextSecondary))
                                    }
                                    Spacer(minLength: HabitoSpacing.xs)
                                    HabitoBadge(text: "Custom", tint: HabitColor.amber.color)
                                }
                                .frame(minHeight: HabitoMetrics.minTapTarget)
                                .contentShape(.rect)
                            }
                            .buttonStyle(.plain)
                            .accessibilityIdentifier("diet.search.custom.\(food.id.uuidString)")
                        }
                    }
                }

                Section {
                    if repository == nil {
                        HStack(spacing: HabitoSpacing.sm) {
                            ProgressView()
                            Text("Loading IFCT 2017 database…")
                                .font(.subheadline)
                                .foregroundStyle(Color(.habitoTextSecondary))
                        }
                        .frame(minHeight: HabitoMetrics.minTapTarget)
                    } else if ifctResults.isEmpty {
                        Text(trimmedQuery.isEmpty ? "No offline foods bundled." : "No IFCT matches for \"\(trimmedQuery)\".")
                            .font(.subheadline)
                            .foregroundStyle(Color(.habitoTextSecondary))
                    } else {
                        ForEach(ifctResults) { food in
                            ifctRow(food)
                        }
                    }
                } header: {
                    Text("Offline Foods (IFCT & Indian Dishes)")
                } footer: {
                    Text("Curated cooked Indian dishes + ICMR-NIN IFCT 2017 • Values per 100 g")
                }

                Section {
                    Button {
                        Task { await estimateWithAI() }
                    } label: {
                        HStack(spacing: HabitoSpacing.sm) {
                            if isEstimatingAI {
                                ProgressView()
                            } else {
                                Image(systemName: "sparkles")
                                    .foregroundStyle(Color.accentColor)
                            }
                            Text(isEstimatingAI ? "Estimating nutrition with AI…" : "Estimate with AI")
                                .foregroundStyle(Color(.habitoTextPrimary))
                            Spacer()
                        }
                        .frame(minHeight: HabitoMetrics.minTapTarget)
                    }
                    .disabled(isEstimatingAI || trimmedQuery.count < FoodEstimatorClient.minQueryLength)
                    .accessibilityIdentifier("diet.search.aiEstimateButton")

                    if let aiErrorMessage {
                        Text(aiErrorMessage)
                            .font(.subheadline)
                            .foregroundStyle(.red)
                            .accessibilityIdentifier("diet.search.aiError")
                    }
                } header: {
                    Text("AI Estimate (Optional)")
                } footer: {
                    Text("Powered by Gemini via your Supabase project. Review and edit before saving.")
                }

                Section {
                    Button {
                        Task { await searchOpenFoodFacts() }
                    } label: {
                        HStack(spacing: HabitoSpacing.sm) {
                            if isSearchingOFF {
                                ProgressView()
                            } else {
                                Image(systemName: "globe")
                                    .foregroundStyle(Color.accentColor)
                            }
                            Text(isSearchingOFF ? "Searching Open Food Facts…" : "Search Open Food Facts online")
                                .foregroundStyle(Color(.habitoTextPrimary))
                            Spacer()
                        }
                        .frame(minHeight: HabitoMetrics.minTapTarget)
                    }
                    .disabled(isSearchingOFF || trimmedQuery.count < 2)
                    .accessibilityIdentifier("diet.search.offButton")

                    if let offErrorMessage {
                        VStack(alignment: .leading, spacing: HabitoSpacing.sm) {
                            Text(offErrorMessage)
                                .font(.subheadline)
                                .foregroundStyle(.red)
                                .accessibilityIdentifier("diet.search.offError")
                            Button("Add Custom Food") {
                                showCustomEditor = true
                            }
                            .buttonStyle(.bordered)
                            .frame(minHeight: HabitoMetrics.minTapTarget)
                            .accessibilityIdentifier("diet.search.addCustomFallback")
                        }
                        .padding(.vertical, HabitoSpacing.xs)
                    }

                    if hasSearchedOFF && !isSearchingOFF && offErrorMessage == nil && offResults.isEmpty {
                        VStack(alignment: .leading, spacing: HabitoSpacing.sm) {
                            Text("No online products found for \"\(trimmedQuery)\".")
                                .font(.subheadline)
                                .foregroundStyle(Color(.habitoTextSecondary))
                            Button("Add Custom Food") {
                                showCustomEditor = true
                            }
                            .buttonStyle(.bordered)
                            .frame(minHeight: HabitoMetrics.minTapTarget)
                            .accessibilityIdentifier("diet.search.addCustomEmpty")
                        }
                        .padding(.vertical, HabitoSpacing.xs)
                    }

                    ForEach(offResults) { product in
                        offRow(product)
                    }
                } header: {
                    Text("Online Search (Optional)")
                } footer: {
                    Text("Powered by Open Food Facts (ODbL). Cached locally for 30 days.")
                }

                Section {
                    Button {
                        showCustomEditor = true
                    } label: {
                        Label("Create Custom Food", systemImage: "plus.circle")
                            .frame(minHeight: HabitoMetrics.minTapTarget)
                    }
                    .accessibilityIdentifier("diet.search.createCustom")

                    Button {
                        onOpenBarcode()
                        dismiss()
                    } label: {
                        Label("Scan or Enter Barcode", systemImage: "barcode.viewfinder")
                            .frame(minHeight: HabitoMetrics.minTapTarget)
                    }
                    .accessibilityIdentifier("diet.search.openBarcode")
                }
            }
            .listStyle(.insetGrouped)
            .navigationTitle("Add Food")
            .navigationBarTitleDisplayMode(.inline)
            .searchable(
                text: $query,
                placement: .navigationBarDrawer(displayMode: .always),
                prompt: "Search foods (English or local name)"
            )
            .accessibilityIdentifier("diet.searchField")
            .onSubmit(of: .search) {
                runIFCTSearch()
            }
            .onChange(of: query) { _, _ in
                runIFCTSearch()
                hasSearchedOFF = false
                offErrorMessage = nil
                offResults = []
                aiErrorMessage = nil
            }
            .onChange(of: repository?.foods.count) { _, _ in
                runIFCTSearch()
            }
            .onAppear(perform: runIFCTSearch)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Close") {
                        dismiss()
                    }
                    .frame(minHeight: HabitoMetrics.minTapTarget)
                    .accessibilityIdentifier("diet.search.close")
                }
            }
            .sheet(
                item: $loggingTarget,
                onDismiss: {
                    if shouldDismissAfterLog {
                        shouldDismissAfterLog = false
                        dismiss()
                    }
                }
            ) { target in
                FoodLogSheet(
                    target: target,
                    dayKey: dayKey,
                    defaultMeal: defaultMeal,
                    deviceID: deviceID,
                    onSaved: {
                        shouldDismissAfterLog = true
                    }
                )
            }
            .sheet(
                isPresented: $showCustomEditor,
                onDismiss: {
                    pendingEstimate = nil
                    if let saved = pendingCustomFood {
                        pendingCustomFood = nil
                        loggingTarget = .custom(saved)
                    }
                }
            ) {
                CustomFoodEditorSheet(
                    deviceID: deviceID,
                    existingFood: nil,
                    initialName: trimmedQuery,
                    initialEstimate: pendingEstimate,
                    onSaved: { saved in
                        pendingCustomFood = saved
                    }
                )
            }
        }
        .accessibilityIdentifier("diet.search.sheet")
    }

    private func ifctRow(_ food: IFCTFood) -> some View {
        Button {
            let measures = repository?.measureOptions(for: food.code) ?? IFCTMeasureOption.standardPresets
            loggingTarget = .ifct(food, measures: measures)
        } label: {
            VStack(alignment: .leading, spacing: 2) {
                Text(food.name)
                    .font(.body)
                    .foregroundStyle(Color(.habitoTextPrimary))
                HStack(spacing: HabitoSpacing.sm) {
                    Text("\(DietFormatting.formatKcal(food.per100g.energyKcal)) kcal / 100g")
                        .font(.caption.monospacedDigit())
                        .foregroundStyle(Color(.habitoTextSecondary))
                    Text("P \(DietFormatting.formatMacro(food.per100g.proteinG)) • C \(DietFormatting.formatMacro(food.per100g.carbsG)) • F \(DietFormatting.formatMacro(food.per100g.fatG))")
                        .font(.caption2.monospacedDigit())
                        .foregroundStyle(Color(.habitoTextSecondary))
                }
            }
            .frame(maxWidth: .infinity, minHeight: HabitoMetrics.minTapTarget, alignment: .leading)
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier("diet.search.ifct.\(food.code)")
    }

    private func offRow(_ product: OFFProduct) -> some View {
        Button {
            loggingTarget = .off(product)
        } label: {
            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: HabitoSpacing.sm) {
                    Text(product.name)
                        .font(.body)
                        .foregroundStyle(Color(.habitoTextPrimary))
                    Spacer(minLength: HabitoSpacing.xs)
                    HabitoBadge(text: "OFF", tint: HabitColor.indigo.color)
                }
                if let brand = product.brand, !brand.isEmpty {
                    Text(brand)
                        .font(.caption)
                        .foregroundStyle(Color(.habitoTextSecondary))
                }
                Text("\(DietFormatting.formatKcal(product.kcalPer100g)) kcal / 100g • P \(DietFormatting.formatMacro(product.proteinPer100g)) • C \(DietFormatting.formatMacro(product.carbsPer100g)) • F \(DietFormatting.formatMacro(product.fatPer100g))")
                    .font(.caption2.monospacedDigit())
                    .foregroundStyle(Color(.habitoTextSecondary))
            }
            .frame(maxWidth: .infinity, minHeight: HabitoMetrics.minTapTarget, alignment: .leading)
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier("diet.search.off.\(product.barcode)")
    }

    private func runIFCTSearch() {
        guard let repository else {
            ifctResults = []
            return
        }
        ifctResults = repository.search(query, limit: 50)
    }

    private func estimateWithAI() async {
        guard trimmedQuery.count >= FoodEstimatorClient.minQueryLength else { return }
        guard let accessToken = accountSync.session?.accessToken else {
            aiErrorMessage = FoodEstimateError.notSignedIn.errorDescription
            return
        }

        isEstimatingAI = true
        aiErrorMessage = nil
        defer { isEstimatingAI = false }

        let client = FoodEstimatorClient(environment: appEnvironment)
        do {
            let estimate = try await client.estimate(query: trimmedQuery, accessToken: accessToken)
            pendingEstimate = estimate
            showCustomEditor = true
        } catch let error as LocalizedError {
            aiErrorMessage = error.errorDescription ?? FoodEstimateError.serviceUnavailable.errorDescription
        } catch {
            aiErrorMessage = FoodEstimateError.serviceUnavailable.errorDescription
        }
    }

    private func searchOpenFoodFacts() async {
        guard trimmedQuery.count >= 2 else { return }
        isSearchingOFF = true
        offErrorMessage = nil
        hasSearchedOFF = true
        defer { isSearchingOFF = false }

        do {
            offResults = try await DietServices.offClient.searchProducts(query: trimmedQuery)
        } catch let error as LocalizedError {
            offResults = []
            offErrorMessage = error.errorDescription ?? OFFError.networkUnavailable.errorDescription
        } catch {
            offResults = []
            offErrorMessage = OFFError.networkUnavailable.errorDescription
        }
    }
}
