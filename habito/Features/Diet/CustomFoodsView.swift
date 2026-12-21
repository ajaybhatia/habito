import SwiftData
import SwiftUI

struct CustomFoodsView: View {
    let dayKey: DayKey
    let defaultMeal: MealType
    let deviceID: String

    @Environment(\.modelContext) private var modelContext
    @Query(
        filter: #Predicate<CustomFood> { $0.deletedAt == nil },
        sort: \CustomFood.name,
        order: .forward
    )
    private var activeFoods: [CustomFood]

    @State private var searchText = ""
    @State private var showCreateSheet = false
    @State private var editingFood: CustomFood?
    @State private var loggingTarget: FoodLogTarget?
    @State private var errorMessage: String?

    private var filteredFoods: [CustomFood] {
        let query = IFCTFoodSearchIndex.fold(searchText)
        guard !query.isEmpty else { return activeFoods }
        return activeFoods.filter { food in
            if IFCTFoodSearchIndex.fold(food.name).contains(query) {
                return true
            }
            guard let brand = food.brand else { return false }
            return IFCTFoodSearchIndex.fold(brand).contains(query)
        }
    }

    var body: some View {
        List {
            ForEach(filteredFoods) { food in
                customFoodRow(food)
                    .swipeActions(edge: .trailing, allowsFullSwipe: true) {
                        Button("Delete", role: .destructive) {
                            delete(food)
                        }
                    }
                    .swipeActions(edge: .leading, allowsFullSwipe: false) {
                        Button("Log") {
                            loggingTarget = .custom(food)
                        }
                        .tint(Color.accentColor)
                    }
            }
        }
        .listStyle(.insetGrouped)
        .scrollContentBackground(filteredFoods.isEmpty ? .hidden : .visible)
        .overlay {
            if activeFoods.isEmpty {
                HabitoEmptyState(
                    title: "No Custom Foods",
                    systemImage: "square.and.pencil",
                    description: "Create reusable foods with your own serving sizes and nutrition values.",
                    actionTitle: "New Custom Food",
                    actionIdentifier: "diet.custom.emptyAdd",
                    action: { showCreateSheet = true }
                )
            } else if filteredFoods.isEmpty {
                ContentUnavailableView.search(text: searchText)
            }
        }
        .background(Color(.habitoBackground))
        .navigationTitle("Custom Foods")
        .navigationBarTitleDisplayMode(.inline)
        .searchable(
            text: $searchText,
            placement: .navigationBarDrawer(displayMode: .automatic),
            prompt: "Search custom foods"
        )
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Button {
                    showCreateSheet = true
                } label: {
                    Label("New Custom Food", systemImage: "plus")
                        .frame(minWidth: HabitoMetrics.minTapTarget, minHeight: HabitoMetrics.minTapTarget)
                }
                .accessibilityIdentifier("diet.custom.addButton")
            }
        }
        .sheet(isPresented: $showCreateSheet) {
            CustomFoodEditorSheet(deviceID: deviceID, existingFood: nil)
        }
        .sheet(item: $editingFood) { food in
            CustomFoodEditorSheet(deviceID: deviceID, existingFood: food)
        }
        .sheet(item: $loggingTarget) { target in
            FoodLogSheet(
                target: target,
                dayKey: dayKey,
                defaultMeal: defaultMeal,
                deviceID: deviceID
            )
        }
        .alert(
            "Could Not Delete Food",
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
        .accessibilityIdentifier("diet.custom.list")
    }

    private func customFoodRow(_ food: CustomFood) -> some View {
        HStack(spacing: HabitoSpacing.md) {
            Button {
                editingFood = food
            } label: {
                VStack(alignment: .leading, spacing: HabitoSpacing.xs) {
                    HStack(spacing: HabitoSpacing.sm) {
                        Text(food.name)
                            .font(.body.weight(.medium))
                            .foregroundStyle(Color(.habitoTextPrimary))
                        HabitoBadge(text: "Custom", tint: HabitColor.amber.color)
                    }
                    Text(subtitle(for: food))
                        .font(.caption)
                        .foregroundStyle(Color(.habitoTextSecondary))
                    Text(DietFormatting.formatTotalsSummary(food.nutritionPerServing))
                        .font(.caption.monospacedDigit())
                        .foregroundStyle(Color(.habitoTextSecondary))
                }
                .frame(maxWidth: .infinity, minHeight: HabitoMetrics.minTapTarget, alignment: .leading)
                .contentShape(.rect)
            }
            .buttonStyle(.plain)
            .accessibilityIdentifier("diet.custom.row.\(food.id.uuidString)")

            Button("Log") {
                loggingTarget = .custom(food)
            }
            .buttonStyle(.bordered)
            .controlSize(.small)
            .frame(minHeight: HabitoMetrics.minTapTarget)
            .accessibilityIdentifier("diet.custom.log.\(food.id.uuidString)")
        }
    }

    private func subtitle(for food: CustomFood) -> String {
        let serving = "\(food.servingName) (\(DietFormatting.formatGrams(food.servingGrams)))"
        if let brand = food.brand, !brand.isEmpty {
            return "\(brand) • \(serving)"
        }
        return serving
    }

    private func delete(_ food: CustomFood) {
        let service = DietService(context: modelContext, deviceID: deviceID)
        do {
            try service.deleteCustomFood(id: food.id)
        } catch let error as LocalizedError {
            errorMessage = error.errorDescription ?? StoreError.saveFailed.errorDescription
        } catch {
            errorMessage = StoreError.saveFailed.errorDescription
        }
    }
}

#Preview {
    NavigationStack {
        CustomFoodsView(
            dayKey: DayKey.dayKey(for: Date(), calendar: DayKey.isoCalendar()),
            defaultMeal: .breakfast,
            deviceID: "preview"
        )
    }
    .modelContainer(for: HabitoSchemaV1.models + DietSchema.models, inMemory: true)
}
