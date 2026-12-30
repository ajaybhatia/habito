import SwiftData
import SwiftUI

struct CustomFoodEditorSheet: View {
    let deviceID: String
    let existingFood: CustomFood?
    var initialName: String = ""
    var initialEstimate: FoodEstimate? = nil
    var onSaved: ((CustomFood) -> Void)? = nil

    @Environment(\.dismiss) private var dismiss
    @Environment(\.modelContext) private var modelContext

    @State private var name = ""
    @State private var brand = ""
    @State private var servingName = "1 serving"
    @State private var servingGramsText = "100"
    @State private var kcalText = ""
    @State private var proteinText = "0"
    @State private var carbsText = "0"
    @State private var fatText = "0"
    @State private var errorMessage: String?

    private var isEditing: Bool { existingFood != nil }

    var body: some View {
        NavigationStack {
            Form {
                Section("Food Details") {
                    TextField("Name (required)", text: $name)
                        .accessibilityIdentifier("diet.custom.name")
                    TextField("Brand (optional)", text: $brand)
                        .accessibilityIdentifier("diet.custom.brand")
                }

                Section("Serving Size") {
                    TextField("Serving label (e.g. 1 bowl, 1 bar)", text: $servingName)
                        .accessibilityIdentifier("diet.custom.servingName")
                    numberRow(title: "Serving weight", unit: "g", text: $servingGramsText, identifier: "diet.custom.servingGrams")
                }

                Section {
                    numberRow(title: "Calories", unit: "kcal", text: $kcalText, identifier: "diet.custom.kcal")
                    numberRow(title: "Protein", unit: "g", text: $proteinText, identifier: "diet.custom.protein")
                    numberRow(title: "Carbohydrates", unit: "g", text: $carbsText, identifier: "diet.custom.carbs")
                    numberRow(title: "Fat", unit: "g", text: $fatText, identifier: "diet.custom.fat")
                } header: {
                    Text("Nutrition per Serving")
                } footer: {
                    if let note = initialEstimate?.note, !note.isEmpty {
                        Text("AI estimate: \(note) Review values before saving. Existing diary entries keep their saved nutrition snapshot.")
                    } else {
                        Text("Existing diary entries keep their saved nutrition snapshot and will not change when you edit this food.")
                    }
                }

                if let errorMessage {
                    Section {
                        Text(errorMessage)
                            .font(.subheadline)
                            .foregroundStyle(.red)
                            .accessibilityIdentifier("diet.custom.error")
                    }
                }
            }
            .navigationTitle(isEditing ? "Edit Custom Food" : "New Custom Food")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") {
                        dismiss()
                    }
                    .frame(minHeight: HabitoMetrics.minTapTarget)
                    .accessibilityIdentifier("diet.custom.cancel")
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save") {
                        save()
                    }
                    .frame(minHeight: HabitoMetrics.minTapTarget)
                    .accessibilityIdentifier("diet.custom.save")
                }
            }
            .onAppear(perform: populate)
        }
        .accessibilityIdentifier("diet.custom.editor")
    }

    private func numberRow(title: String, unit: String, text: Binding<String>, identifier: String) -> some View {
        HStack {
            Text(title)
            Spacer(minLength: HabitoSpacing.sm)
            TextField("0", text: text)
                .keyboardType(.decimalPad)
                .multilineTextAlignment(.trailing)
                .frame(maxWidth: 120)
                .accessibilityIdentifier(identifier)
            Text(unit)
                .foregroundStyle(Color(.habitoTextSecondary))
                .frame(minWidth: 32, alignment: .leading)
        }
        .frame(minHeight: HabitoMetrics.minTapTarget)
    }

    private func populate() {
        if let food = existingFood {
            name = food.name
            brand = food.brand ?? ""
            servingName = food.servingName
            servingGramsText = DietFormatting.formatGramsNumber(food.servingGrams)
            kcalText = String(format: "%.0f", food.kcal)
            proteinText = DietFormatting.formatMacro(food.protein)
            carbsText = DietFormatting.formatMacro(food.carbs)
            fatText = DietFormatting.formatMacro(food.fat)
        } else if let estimate = initialEstimate {
            name = estimate.name
            servingName = estimate.servingName
            servingGramsText = DietFormatting.formatGramsNumber(estimate.servingGrams)
            kcalText = String(format: "%.0f", estimate.kcal)
            proteinText = DietFormatting.formatMacro(estimate.protein)
            carbsText = DietFormatting.formatMacro(estimate.carbs)
            fatText = DietFormatting.formatMacro(estimate.fat)
        } else if !initialName.isEmpty {
            name = initialName
        }
    }

    private func save() {
        errorMessage = nil

        guard let servingGrams = DietFormatting.parseNumber(servingGramsText), servingGrams > 0 else {
            errorMessage = DietValidationError.invalidServingGrams.errorDescription
            return
        }
        guard let kcal = DietFormatting.parseNumber(kcalText), kcal >= 0 else {
            errorMessage = "Enter a valid non-negative calorie value."
            return
        }
        guard let protein = DietFormatting.parseNumber(proteinText), protein >= 0 else {
            errorMessage = "Enter a valid non-negative protein value."
            return
        }
        guard let carbs = DietFormatting.parseNumber(carbsText), carbs >= 0 else {
            errorMessage = "Enter a valid non-negative carbohydrate value."
            return
        }
        guard let fat = DietFormatting.parseNumber(fatText), fat >= 0 else {
            errorMessage = "Enter a valid non-negative fat value."
            return
        }

        let trimmedBrand = brand.trimmingCharacters(in: .whitespacesAndNewlines)
        let draft = CustomFoodDraft(
            name: name,
            brand: trimmedBrand.isEmpty ? nil : trimmedBrand,
            servingName: servingName,
            servingGrams: servingGrams,
            kcal: kcal,
            protein: protein,
            carbs: carbs,
            fat: fat
        )

        let service = DietService(context: modelContext, deviceID: deviceID)
        do {
            let saved: CustomFood
            if let existingFood {
                saved = try service.updateCustomFood(id: existingFood.id, draft: draft)
            } else {
                saved = try service.createCustomFood(draft)
            }
            onSaved?(saved)
            dismiss()
        } catch let error as LocalizedError {
            errorMessage = error.errorDescription ?? StoreError.saveFailed.errorDescription
        } catch {
            errorMessage = StoreError.saveFailed.errorDescription
        }
    }
}

#Preview {
    CustomFoodEditorSheet(deviceID: "preview", existingFood: nil)
        .modelContainer(for: HabitoSchemaV1.models + DietSchema.models, inMemory: true)
}
