import Foundation
import SwiftUI

struct QuantityEntrySheet: View {
    let habitName: String
    let unit: String
    let onSave: (Double) throws -> Void

    @Environment(\.dismiss) private var dismiss
    @State private var valueText: String
    @State private var errorMessage: String?
    @FocusState private var isFieldFocused: Bool

    init(
        habitName: String,
        unit: String,
        initialValue: Double,
        onSave: @escaping (Double) throws -> Void
    ) {
        self.habitName = habitName
        self.unit = unit
        self.onSave = onSave
        _valueText = State(initialValue: initialValue > 0 ? TodayFormatting.quantityInput(initialValue) : "")
    }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    HStack(spacing: HabitoSpacing.sm) {
                        TextField("0", text: $valueText)
                            .keyboardType(.decimalPad)
                            .focused($isFieldFocused)
                            .monospacedDigit()
                            .frame(minHeight: HabitoMetrics.minTapTarget)
                            .accessibilityLabel(unit.isEmpty ? "Total" : "Total \(unit)")
                            .accessibilityIdentifier("today.quantitySheet.field")

                        if !unit.isEmpty {
                            Text(unit)
                                .font(.body)
                                .foregroundStyle(Color(.habitoTextSecondary))
                                .accessibilityHidden(true)
                        }
                    }

                    if let errorMessage {
                        Label(errorMessage, systemImage: "exclamationmark.circle")
                            .font(.subheadline)
                            .foregroundStyle(Color(.habitCoral))
                            .accessibilityIdentifier("today.quantitySheet.error")
                    }
                } header: {
                    Text(habitName)
                } footer: {
                    Text("Enter a total of 0 or greater. Entering 0 clears today's total.")
                }
            }
            .navigationTitle("Set Total")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") {
                        dismiss()
                    }
                    .frame(minHeight: HabitoMetrics.minTapTarget)
                    .accessibilityIdentifier("today.quantitySheet.cancel")
                }

                ToolbarItem(placement: .confirmationAction) {
                    Button("Save", action: save)
                        .frame(minHeight: HabitoMetrics.minTapTarget)
                        .accessibilityIdentifier("today.quantitySheet.save")
                }
            }
            .onChange(of: valueText) {
                if errorMessage != nil {
                    errorMessage = nil
                }
            }
            .onAppear {
                isFieldFocused = true
            }
        }
        .presentationDetents([.medium])
    }

    private func save() {
        guard let parsed = TodayFormatting.parseQuantityInput(valueText) else {
            errorMessage = ValidationError.invalidQuantityValue.errorDescription
            return
        }
        do {
            try onSave(parsed)
            dismiss()
        } catch let error as ValidationError {
            errorMessage = error.errorDescription ?? StoreError.saveFailed.errorDescription
        } catch let error as StoreError {
            errorMessage = error.errorDescription ?? StoreError.saveFailed.errorDescription
        } catch {
            errorMessage = StoreError.saveFailed.errorDescription
        }
    }
}
