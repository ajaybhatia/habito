import SwiftData
import SwiftUI

struct BodyMetricEditorSheet: View {
    let target: BodyEditorTarget
    let dayKey: DayKey
    let deviceID: String
    let weightUnit: WeightUnit
    let waterUnit: WaterUnit

    @Environment(\.modelContext) private var modelContext
    @Environment(\.dismiss) private var dismiss

    @State private var numberText = ""
    @State private var sleepHours = 7
    @State private var sleepMinutes = 30
    @State private var selectedMood = 3
    @State private var validationError: String?
    @State private var showDeleteConfirmation = false

    var body: some View {
        NavigationStack {
            Form {
                editorContent

                if let validationError {
                    Section {
                        Label(validationError, systemImage: "exclamationmark.triangle.fill")
                            .font(.subheadline)
                            .foregroundStyle(HabitColor.coral.color)
                            .accessibilityIdentifier("body.editor.error")
                    }
                }

                if target.hasExistingValue {
                    Section {
                        Button("Clear Entry", role: .destructive) {
                            showDeleteConfirmation = true
                        }
                        .frame(minHeight: HabitoMetrics.minTapTarget)
                        .accessibilityIdentifier("body.editor.delete")
                    }
                }
            }
            .navigationTitle(target.title)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") {
                        dismiss()
                    }
                    .frame(minHeight: HabitoMetrics.minTapTarget)
                    .accessibilityIdentifier("body.editor.cancel")
                }

                ToolbarItem(placement: .confirmationAction) {
                    Button("Save") {
                        save()
                    }
                    .fontWeight(.semibold)
                    .frame(minHeight: HabitoMetrics.minTapTarget)
                    .accessibilityIdentifier("body.editor.save")
                }
            }
            .onAppear(perform: populateInitialValues)
            .confirmationDialog(
                "Clear \(target.kind.displayName)?",
                isPresented: $showDeleteConfirmation,
                titleVisibility: .visible
            ) {
                Button("Clear Entry", role: .destructive) {
                    deleteEntry()
                }
                Button("Cancel", role: .cancel) {}
            } message: {
                Text("This removes the \(target.kind.displayName.lowercased()) entry for this day.")
            }
        }
        .presentationDetents([.medium])
    }

    @ViewBuilder
    private var editorContent: some View {
        switch target {
        case .weight:
            Section {
                HStack {
                    TextField(
                        "Weight",
                        text: $numberText
                    )
                    .keyboardType(.decimalPad)
                    .accessibilityIdentifier("body.editor.weightField")

                    Text(weightUnit.symbol)
                        .foregroundStyle(Color(.habitoTextSecondary))
                }
                .frame(minHeight: HabitoMetrics.minTapTarget)
            } header: {
                Text("Weight (\(weightUnit.displayName))")
            } footer: {
                Text(weightUnit == .kg ? "Range: 1 to 500 kg." : "Range: 2.2 to 1,102.3 lb.")
            }

        case .waterAdd:
            Section {
                HStack {
                    TextField(
                        waterUnit == .ml ? "e.g. 300" : "e.g. 0.30",
                        text: $numberText
                    )
                    .keyboardType(.decimalPad)
                    .accessibilityIdentifier("body.editor.waterField")

                    Text(waterUnit.symbol)
                        .foregroundStyle(Color(.habitoTextSecondary))
                }
                .frame(minHeight: HabitoMetrics.minTapTarget)
            } header: {
                Text("Amount to Add (\(waterUnit.symbol))")
            } footer: {
                Text("Added on top of your logged water total for this day.")
            }

        case .waterEdit:
            Section {
                HStack {
                    TextField(
                        waterUnit == .ml ? "e.g. 2000" : "e.g. 2.00",
                        text: $numberText
                    )
                    .keyboardType(.decimalPad)
                    .accessibilityIdentifier("body.editor.waterField")

                    Text(waterUnit.symbol)
                        .foregroundStyle(Color(.habitoTextSecondary))
                }
                .frame(minHeight: HabitoMetrics.minTapTarget)
            } header: {
                Text("Total Water (\(waterUnit.displayName))")
            } footer: {
                Text(waterUnit == .ml ? "Range: 0 to 25,000 ml." : "Range: 0 to 25 L.")
            }

        case .sleep:
            Section {
                Stepper(value: $sleepHours, in: 0...24) {
                    LabeledContent("Hours", value: "\(sleepHours) h")
                }
                .onChange(of: sleepHours) { _, newValue in
                    if newValue == 24 {
                        sleepMinutes = 0
                    }
                }
                .frame(minHeight: HabitoMetrics.minTapTarget)
                .accessibilityIdentifier("body.editor.sleepHours")

                Stepper(value: $sleepMinutes, in: 0...59, step: 5) {
                    LabeledContent("Minutes", value: "\(sleepMinutes) min")
                }
                .disabled(sleepHours == 24)
                .frame(minHeight: HabitoMetrics.minTapTarget)
                .accessibilityIdentifier("body.editor.sleepMinutes")
            } header: {
                Text("Duration")
            } footer: {
                let total = min(1_440, sleepHours * 60 + (sleepHours == 24 ? 0 : sleepMinutes))
                Text("Total: \(BodyFormatting.formatSleep(minutes: Double(total))).")
            }

        case .mood:
            Section {
                HStack(spacing: HabitoSpacing.xs) {
                    ForEach(1...5, id: \.self) { level in
                        Button {
                            selectedMood = level
                            validationError = nil
                        } label: {
                            VStack(spacing: HabitoSpacing.xs) {
                                Image(systemName: BodyFormatting.moodSymbol(for: level))
                                    .font(.title3)
                                Text("\(level)")
                                    .font(.headline.monospacedDigit())
                                Text(BodyFormatting.moodLabel(for: level))
                                    .font(.caption2)
                                    .lineLimit(1)
                                    .minimumScaleFactor(0.8)
                            }
                            .frame(maxWidth: .infinity, minHeight: 72)
                            .foregroundStyle(selectedMood == level ? Color.white : Color(.habitoTextPrimary))
                            .background(
                                selectedMood == level ? Color.accentColor : Color.secondary.opacity(0.12),
                                in: .rect(cornerRadius: HabitoRadius.md)
                            )
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel("Mood \(level), \(BodyFormatting.moodLabel(for: level))")
                        .accessibilityAddTraits(selectedMood == level ? .isSelected : [])
                        .accessibilityIdentifier("body.editor.mood.\(level)")
                    }
                }
                .padding(.vertical, HabitoSpacing.xs)
            } header: {
                Text("How did you feel?")
            }
        }
    }

    private func populateInitialValues() {
        switch target {
        case .weight(let existingKg):
            if let existingKg {
                numberText = BodyFormatting.formatEditableWeight(kg: existingKg, unit: weightUnit)
            }
        case .waterAdd:
            numberText = ""
        case .waterEdit(let existingMl):
            if let existingMl {
                numberText = BodyFormatting.formatEditableWater(ml: existingMl, unit: waterUnit)
            }
        case .sleep(let existingMinutes):
            if let existingMinutes, existingMinutes.isFinite {
                let clamped = max(0, min(1_440, existingMinutes))
                let total = Int(clamped.rounded())
                sleepHours = total / 60
                sleepMinutes = sleepHours == 24 ? 0 : (total % 60)
            }
        case .mood(let existingValue):
            selectedMood = existingValue.map { max(1, min(5, $0)) } ?? 3
        }
    }

    private func save() {
        validationError = nil
        let service = BodyService(context: modelContext, deviceID: deviceID)

        do {
            switch target {
            case .weight:
                guard let parsed = BodyFormatting.parseNumber(numberText) else {
                    validationError = "Enter a valid weight number."
                    return
                }
                let kg = BodyUnitConverter.canonicalWeightKg(from: parsed, unit: weightUnit)
                try service.setMetric(kind: .weight, value: kg, on: dayKey)

            case .waterAdd:
                guard let parsed = BodyFormatting.parseNumber(numberText), parsed > 0 else {
                    validationError = "Enter a positive water amount."
                    return
                }
                let ml = BodyUnitConverter.canonicalWaterMl(from: parsed, unit: waterUnit)
                try service.addWater(ml: ml, on: dayKey)

            case .waterEdit:
                guard let parsed = BodyFormatting.parseNumber(numberText) else {
                    validationError = "Enter a valid water amount."
                    return
                }
                let ml = BodyUnitConverter.canonicalWaterMl(from: parsed, unit: waterUnit)
                try service.setWater(ml: ml, on: dayKey)

            case .sleep:
                let totalMinutes = Double(min(1_440, sleepHours * 60 + (sleepHours == 24 ? 0 : sleepMinutes)))
                try service.setMetric(kind: .sleep, value: totalMinutes, on: dayKey)

            case .mood:
                try service.setMetric(kind: .mood, value: Double(selectedMood), on: dayKey)
            }
            dismiss()
        } catch let error as LocalizedError {
            validationError = error.errorDescription ?? StoreError.saveFailed.errorDescription
        } catch {
            validationError = StoreError.saveFailed.errorDescription
        }
    }

    private func deleteEntry() {
        validationError = nil
        do {
            if target.kind == .mood {
                let journal = JournalService(context: modelContext, deviceID: deviceID)
                try journal.clearMood(on: dayKey)
            } else {
                let service = BodyService(context: modelContext, deviceID: deviceID)
                try service.deleteMetric(kind: target.kind, on: dayKey)
            }
            dismiss()
        } catch let error as LocalizedError {
            validationError = error.errorDescription ?? StoreError.saveFailed.errorDescription
        } catch {
            validationError = StoreError.saveFailed.errorDescription
        }
    }
}
