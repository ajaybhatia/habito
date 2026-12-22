import SwiftData
import SwiftUI

struct SkipDoseSheet: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(\.modelContext) private var modelContext

    let item: DueDoseItem
    private let deviceID: String

    @State private var reason: MedicationSkipReason = .forgot
    @State private var note: String = ""
    @State private var errorMessage: String?

    init(item: DueDoseItem, deviceID: String) {
        self.item = item
        self.deviceID = deviceID
        _reason = State(initialValue: item.dose?.reason ?? .forgot)
        _note = State(initialValue: item.dose?.note ?? "")
    }

    private var calendar: Calendar { DayKey.isoCalendar() }

    private var service: MedicationService {
        MedicationService(context: modelContext, deviceID: deviceID, calendarProvider: { calendar })
    }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    VStack(alignment: .leading, spacing: 4) {
                        Text(item.medication.name)
                            .font(.headline)
                            .foregroundStyle(Color(.habitoTextPrimary))
                            .privacySensitive()
                        Text("\(formatTime(minutes: item.timeMinutes)) • \(dayLabel(for: item.dayKey))")
                            .font(.subheadline)
                            .foregroundStyle(Color(.habitoTextSecondary))
                    }
                    .padding(.vertical, HabitoSpacing.xs)
                }

                Section("Reason") {
                    Picker("Reason", selection: $reason) {
                        ForEach(MedicationSkipReason.allCases) { option in
                            Text(option.displayName).tag(option)
                        }
                    }
                    .pickerStyle(.menu)
                    .accessibilityIdentifier("medications.skip.reason")
                }

                Section("Note (optional)") {
                    TextField("Add a note", text: $note, axis: .vertical)
                        .lineLimit(3...5)
                        .privacySensitive()
                        .accessibilityIdentifier("medications.skip.note")
                    Text("\(note.count)/200")
                        .font(.caption2)
                        .foregroundStyle(note.count > 200 ? .red : Color(.habitoTextSecondary))
                        .frame(maxWidth: .infinity, alignment: .trailing)
                }

                if let errorMessage {
                    Section {
                        Text(errorMessage)
                            .font(.footnote)
                            .foregroundStyle(.red)
                    }
                }
            }
            .navigationTitle("Skip Dose")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                        .frame(minHeight: HabitoMetrics.minTapTarget)
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save") { save() }
                        .frame(minHeight: HabitoMetrics.minTapTarget)
                        .disabled(note.count > 200)
                        .accessibilityIdentifier("medications.skip.save")
                }
            }
        }
        .presentationDetents([.medium, .large])
    }

    private func save() {
        errorMessage = nil
        do {
            try service.logDose(
                medicationID: item.medication.id,
                dayKey: item.dayKey,
                timeMinutes: item.timeMinutes,
                state: .skipped,
                reason: reason,
                note: note.isEmpty ? nil : note
            )
            dismiss()
        } catch let error as LocalizedError {
            errorMessage = error.errorDescription ?? StoreError.saveFailed.errorDescription
        } catch {
            errorMessage = StoreError.saveFailed.errorDescription
        }
    }

    private func dayLabel(for day: DayKey) -> String {
        let date = day.date(calendar: calendar)
        return date.formatted(.dateTime.weekday(.wide).month(.abbreviated).day())
    }

    private func formatTime(minutes: Int) -> String {
        let clamped = min(max(minutes, 0), 23 * 60 + 59)
        let hour = clamped / 60
        let minute = clamped % 60
        var components = DateComponents()
        components.calendar = calendar
        components.hour = hour
        components.minute = minute
        let date = calendar.date(from: components) ?? Date()
        return date.formatted(.dateTime.hour().minute())
    }
}
