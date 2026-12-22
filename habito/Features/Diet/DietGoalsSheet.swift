import SwiftData
import SwiftUI

struct DietGoalsSheet: View {
    let deviceID: String
    let existingGoal: FoodGoal?

    @Environment(\.dismiss) private var dismiss
    @Environment(\.modelContext) private var modelContext

    @State private var kcalText = ""
    @State private var proteinText = ""
    @State private var carbsText = ""
    @State private var fatText = ""
    @State private var errorMessage: String?

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    goalRow(title: "Calories", unit: "kcal", text: $kcalText, identifier: "diet.goals.kcal")
                    goalRow(title: "Protein", unit: "g", text: $proteinText, identifier: "diet.goals.protein")
                    goalRow(title: "Carbohydrates", unit: "g", text: $carbsText, identifier: "diet.goals.carbs")
                    goalRow(title: "Fat", unit: "g", text: $fatText, identifier: "diet.goals.fat")
                } header: {
                    Text("Daily Targets")
                } footer: {
                    Text("Leave any field blank if you do not want to track a target for it.")
                }

                if let errorMessage {
                    Section {
                        Text(errorMessage)
                            .font(.subheadline)
                            .foregroundStyle(.red)
                            .accessibilityIdentifier("diet.goals.error")
                    }
                }

                if existingGoal != nil {
                    Section {
                        Button("Clear All Goals", role: .destructive) {
                            clearGoals()
                        }
                        .frame(minHeight: HabitoMetrics.minTapTarget)
                        .accessibilityIdentifier("diet.goals.clear")
                    }
                }
            }
            .navigationTitle("Daily Goals")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") {
                        dismiss()
                    }
                    .frame(minHeight: HabitoMetrics.minTapTarget)
                    .accessibilityIdentifier("diet.goals.cancel")
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save") {
                        saveGoals()
                    }
                    .frame(minHeight: HabitoMetrics.minTapTarget)
                    .accessibilityIdentifier("diet.goals.save")
                }
            }
            .onAppear(perform: populateExisting)
        }
        .accessibilityIdentifier("diet.goals.sheet")
    }

    private func goalRow(title: String, unit: String, text: Binding<String>, identifier: String) -> some View {
        HStack {
            Text(title)
            Spacer(minLength: HabitoSpacing.sm)
            TextField("Optional", text: text)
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

    private func populateExisting() {
        guard let existingGoal else { return }
        if let kcal = existingGoal.kcal {
            kcalText = String(format: "%.0f", kcal)
        }
        if let protein = existingGoal.protein {
            proteinText = DietFormatting.formatMacro(protein)
        }
        if let carbs = existingGoal.carbs {
            carbsText = DietFormatting.formatMacro(carbs)
        }
        if let fat = existingGoal.fat {
            fatText = DietFormatting.formatMacro(fat)
        }
    }

    private struct FieldError: LocalizedError {
        let message: String
        var errorDescription: String? { message }
    }

    private func parseOptionalField(_ text: String, label: String) throws -> Double? {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }
        guard let value = DietFormatting.parseNumber(trimmed), value > 0 else {
            throw FieldError(message: "\(label) target must be a positive number.")
        }
        return value
    }

    private func saveGoals() {
        errorMessage = nil
        let service = DietService(context: modelContext, deviceID: deviceID)
        do {
            let kcal = try parseOptionalField(kcalText, label: "Calories")
            let protein = try parseOptionalField(proteinText, label: "Protein")
            let carbs = try parseOptionalField(carbsText, label: "Carbohydrates")
            let fat = try parseOptionalField(fatText, label: "Fat")
            if kcal == nil && protein == nil && carbs == nil && fat == nil {
                try service.clearGoal()
            } else {
                try service.setGoal(FoodGoalDraft(kcal: kcal, protein: protein, carbs: carbs, fat: fat))
            }
            dismiss()
        } catch let error as LocalizedError {
            errorMessage = error.errorDescription ?? StoreError.saveFailed.errorDescription
        } catch {
            errorMessage = StoreError.saveFailed.errorDescription
        }
    }

    private func clearGoals() {
        errorMessage = nil
        let service = DietService(context: modelContext, deviceID: deviceID)
        do {
            try service.clearGoal()
            dismiss()
        } catch let error as LocalizedError {
            errorMessage = error.errorDescription ?? StoreError.saveFailed.errorDescription
        } catch {
            errorMessage = StoreError.saveFailed.errorDescription
        }
    }
}

#Preview {
    DietGoalsSheet(deviceID: "preview", existingGoal: nil)
        .modelContainer(for: HabitoSchemaV1.models + DietSchema.models, inMemory: true)
}
