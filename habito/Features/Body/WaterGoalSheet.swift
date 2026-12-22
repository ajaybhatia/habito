import SwiftData
import SwiftUI

struct WaterGoalSheet: View {
    let existingGoalMl: Double?
    let deviceID: String
    let waterUnit: WaterUnit

    @Environment(\.modelContext) private var modelContext
    @Environment(\.dismiss) private var dismiss

    @State private var goalText = ""
    @State private var validationError: String?

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    HStack {
                        TextField(
                            waterUnit == .ml ? "e.g. 2500" : "e.g. 2.50",
                            text: $goalText
                        )
                        .keyboardType(.decimalPad)
                        .accessibilityIdentifier("body.goal.field")

                        Text(waterUnit.symbol)
                            .foregroundStyle(Color(.habitoTextSecondary))
                    }
                    .frame(minHeight: HabitoMetrics.minTapTarget)
                } header: {
                    Text("Daily Water Goal (\(waterUnit.displayName))")
                } footer: {
                    Text(waterUnit == .ml ? "Range: 100 to 25,000 ml." : "Range: 0.1 to 25 L.")
                }

                if let validationError {
                    Section {
                        Label(validationError, systemImage: "exclamationmark.triangle.fill")
                            .font(.subheadline)
                            .foregroundStyle(HabitColor.coral.color)
                            .accessibilityIdentifier("body.goal.error")
                    }
                }

                if existingGoalMl != nil {
                    Section {
                        Button("Clear Goal", role: .destructive) {
                            clearGoal()
                        }
                        .frame(minHeight: HabitoMetrics.minTapTarget)
                        .accessibilityIdentifier("body.goal.clear")
                    }
                }
            }
            .navigationTitle("Water Goal")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") {
                        dismiss()
                    }
                    .frame(minHeight: HabitoMetrics.minTapTarget)
                    .accessibilityIdentifier("body.goal.cancel")
                }

                ToolbarItem(placement: .confirmationAction) {
                    Button("Save") {
                        saveGoal()
                    }
                    .fontWeight(.semibold)
                    .frame(minHeight: HabitoMetrics.minTapTarget)
                    .accessibilityIdentifier("body.goal.save")
                }
            }
            .onAppear {
                if let existingGoalMl {
                    goalText = BodyFormatting.formatEditableWater(ml: existingGoalMl, unit: waterUnit)
                }
            }
        }
        .presentationDetents([.medium])
    }

    private func saveGoal() {
        validationError = nil
        guard let parsed = BodyFormatting.parseNumber(goalText) else {
            validationError = "Enter a valid daily water goal."
            return
        }
        let ml = BodyUnitConverter.canonicalWaterMl(from: parsed, unit: waterUnit)
        let service = BodyService(context: modelContext, deviceID: deviceID)
        do {
            try service.setWaterGoal(ml: ml)
            dismiss()
        } catch let error as LocalizedError {
            validationError = error.errorDescription ?? StoreError.saveFailed.errorDescription
        } catch {
            validationError = StoreError.saveFailed.errorDescription
        }
    }

    private func clearGoal() {
        validationError = nil
        let service = BodyService(context: modelContext, deviceID: deviceID)
        do {
            try service.clearWaterGoal()
            dismiss()
        } catch let error as LocalizedError {
            validationError = error.errorDescription ?? StoreError.saveFailed.errorDescription
        } catch {
            validationError = StoreError.saveFailed.errorDescription
        }
    }
}
