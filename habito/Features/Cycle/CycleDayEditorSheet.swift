import SwiftData
import SwiftUI

struct CycleDayEditorSheet: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(\.modelContext) private var modelContext

    let dayKey: DayKey
    let existingDay: CycleDay?
    let deviceID: String
    let today: DayKey

    @State private var flow: CycleFlow
    @State private var selectedSymptoms: Set<CycleSymptom>
    @State private var note: String
    @State private var errorMessage: String?

    init(dayKey: DayKey, existingDay: CycleDay?, deviceID: String, today: DayKey) {
        self.dayKey = dayKey
        self.existingDay = existingDay
        self.deviceID = deviceID
        self.today = today

        _flow = State(initialValue: existingDay?.flow ?? .medium)
        _selectedSymptoms = State(initialValue: Set(existingDay?.cycleSymptoms ?? []))
        _note = State(initialValue: existingDay?.note ?? "")
    }

    private var service: CycleService {
        CycleService(context: modelContext, deviceID: deviceID)
    }

    private var title: String {
        dayKey.date(calendar: DayKey.isoCalendar()).formatted(date: .abbreviated, time: .omitted)
    }

    private var trimmedNoteCount: Int {
        note.trimmingCharacters(in: .whitespacesAndNewlines).count
    }

    private var canDelete: Bool {
        existingDay != nil
    }

    var body: some View {
        NavigationStack {
            Form {
                Section("Flow") {
                    Picker("Flow", selection: $flow) {
                        ForEach(CycleFlow.allCases) { option in
                            Text(option.displayName).tag(option)
                        }
                    }
                    .pickerStyle(.segmented)
                    .accessibilityIdentifier("cycle.editor.flow")
                }

                Section("Symptoms") {
                    ForEach(CycleSymptom.allCases) { symptom in
                        Button {
                            toggleSymptom(symptom)
                        } label: {
                            HStack(spacing: HabitoSpacing.sm) {
                                Text(symptom.displayName)
                                    .foregroundStyle(Color(.habitoTextPrimary))
                                Spacer()
                                if selectedSymptoms.contains(symptom) {
                                    Image(systemName: "checkmark")
                                        .font(.body.weight(.semibold))
                                        .foregroundStyle(Color.accentColor)
                                }
                            }
                            .frame(minHeight: HabitoMetrics.minTapTarget)
                            .contentShape(.rect)
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel(symptom.displayName)
                        .accessibilityValue(selectedSymptoms.contains(symptom) ? "Selected" : "Not selected")
                        .accessibilityIdentifier("cycle.editor.symptom.\(symptom.rawValue)")
                    }
                }

                Section("Note (optional)") {
                    TextField("Add a note", text: $note, axis: .vertical)
                        .lineLimit(3...6)
                        .accessibilityIdentifier("cycle.editor.note")

                    Text("\(trimmedNoteCount)/500")
                        .font(.footnote)
                        .foregroundStyle(trimmedNoteCount > 500 ? HabitColor.coral.color : Color(.habitoTextSecondary))
                        .frame(maxWidth: .infinity, alignment: .trailing)
                }

                if let errorMessage {
                    Section {
                        Text(errorMessage)
                            .font(.footnote)
                            .foregroundStyle(HabitColor.coral.color)
                            .accessibilityIdentifier("cycle.editor.error")
                    }
                }

                if canDelete {
                    Section {
                        Button(role: .destructive) {
                            clearDay()
                        } label: {
                            HStack {
                                Spacer()
                                Text("Clear Day")
                                Spacer()
                            }
                            .frame(minHeight: HabitoMetrics.minTapTarget)
                        }
                        .accessibilityIdentifier("cycle.editor.clear")
                    }
                }
            }
            .navigationTitle(title)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                        .frame(minHeight: HabitoMetrics.minTapTarget)
                        .accessibilityIdentifier("cycle.editor.cancel")
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save") { save() }
                        .frame(minHeight: HabitoMetrics.minTapTarget)
                        .accessibilityIdentifier("cycle.editor.save")
                }
            }
        }
        .presentationDetents([.large])
    }

    private func toggleSymptom(_ symptom: CycleSymptom) {
        if selectedSymptoms.contains(symptom) {
            selectedSymptoms.remove(symptom)
        } else {
            selectedSymptoms.insert(symptom)
        }
    }

    private func save() {
        errorMessage = nil

        guard dayKey <= today else {
            errorMessage = CycleValidationError.futureDate.errorDescription
            return
        }

        let trimmed = note.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.count > CycleValidator.noteMaxLength {
            errorMessage = CycleValidationError.noteTooLong.errorDescription
            return
        }

        do {
            _ = try CycleValidator.validateNote(note)
        } catch let error as LocalizedError {
            errorMessage = error.errorDescription ?? "Please check your entry."
            return
        } catch {
            errorMessage = "Please check your entry."
            return
        }

        let symptoms = CycleSymptom.allCases.filter { selectedSymptoms.contains($0) }

        do {
            try service.logCycleDay(
                dayKey: dayKey,
                flow: flow,
                symptoms: symptoms,
                note: note
            )
            dismiss()
        } catch let error as LocalizedError {
            errorMessage = error.errorDescription ?? StoreError.saveFailed.errorDescription
        } catch {
            errorMessage = StoreError.saveFailed.errorDescription
        }
    }

    private func clearDay() {
        errorMessage = nil
        do {
            try service.deleteCycleDay(on: dayKey)
            dismiss()
        } catch let error as LocalizedError {
            errorMessage = error.errorDescription ?? StoreError.saveFailed.errorDescription
        } catch {
            errorMessage = StoreError.saveFailed.errorDescription
        }
    }
}
