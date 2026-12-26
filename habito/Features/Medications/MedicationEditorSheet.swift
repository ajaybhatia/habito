import SwiftData
import SwiftUI

struct MedicationEditorSheet: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(\.modelContext) private var modelContext
    @Environment(RemindersCoordinator.self) private var reminders

    private let medicationID: UUID?
    private let deviceID: String

    @State private var name: String = ""
    @State private var doseAmountText: String = "1"
    @State private var doseUnit: MedicationDoseUnit = .mg
    @State private var schedule: MedicationSchedule = .daily
    @State private var selectedWeekdays: Set<Int> = []
    @State private var timePickers: [Date] = [Self.defaultTimeDate(calendar: DayKey.isoCalendar())]
    @State private var notes: String = ""
    @State private var errorMessage: String?
    @State private var didLoad = false
    @State private var baseline: EditorSnapshot?
    @State private var isConfirmingDiscard = false

    private struct EditorSnapshot: Equatable {
        var name: String
        var doseAmountText: String
        var doseUnit: MedicationDoseUnit
        var schedule: MedicationSchedule
        var selectedWeekdays: Set<Int>
        var timeMinutes: [Int]
        var notes: String
    }

    init(medicationID: UUID?, deviceID: String) {
        self.medicationID = medicationID
        self.deviceID = deviceID
    }

    private var calendar: Calendar { DayKey.isoCalendar() }

    private var service: MedicationService {
        MedicationService(context: modelContext, deviceID: deviceID, calendarProvider: { calendar })
    }

    private var mutations: MedicationMutationCoordinator {
        MedicationMutationCoordinator(service: service) {
            Task { await reminders.reconcile() }
        }
    }

    private var isEditing: Bool { medicationID != nil }

    private var currentSnapshot: EditorSnapshot {
        EditorSnapshot(
            name: name,
            doseAmountText: doseAmountText,
            doseUnit: doseUnit,
            schedule: schedule,
            selectedWeekdays: selectedWeekdays,
            timeMinutes: timePickers.map { Self.minutes(from: $0, calendar: calendar) },
            notes: notes
        )
    }

    private var hasUnsavedChanges: Bool {
        guard let baseline else { return false }
        return currentSnapshot != baseline
    }

    var body: some View {
        NavigationStack {
            Form {
                detailsSection
                scheduleSection
                timesSection
                notesSection

                if let errorMessage {
                    Section {
                        Text(errorMessage)
                            .font(.footnote)
                            .foregroundStyle(.red)
                    }
                }
            }
            .navigationTitle(isEditing ? "Edit Medication" : "New Medication")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { requestCancel() }
                        .frame(minHeight: HabitoMetrics.minTapTarget)
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save") { Task { await save() } }
                        .frame(minHeight: HabitoMetrics.minTapTarget)
                        .accessibilityIdentifier("medications.editor.save")
                }
            }
        }
        .onAppear {
            loadIfNeeded()
        }
        .interactiveDismissDisabled(hasUnsavedChanges)
        .alert("Discard Unsaved Changes?", isPresented: $isConfirmingDiscard) {
            Button("Discard", role: .destructive) { dismiss() }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("Your changes to this medication will be lost.")
        }
        .presentationDetents([.large])
    }

    private var detailsSection: some View {
        Section("Medication") {
            TextField("Name", text: $name)
                .textInputAutocapitalization(.words)
                .privacySensitive()
                .accessibilityIdentifier("medications.editor.name")

            TextField("Amount", text: $doseAmountText)
                .keyboardType(.decimalPad)
                .privacySensitive()
                .accessibilityIdentifier("medications.editor.amount")

            Picker("Unit", selection: $doseUnit) {
                ForEach(MedicationDoseUnit.allCases) { unit in
                    Text(unit.displayName).tag(unit)
                }
            }
            .accessibilityIdentifier("medications.editor.unit")
        }
    }

    private var scheduleSection: some View {
        Section("Schedule") {
            Picker("Frequency", selection: $schedule) {
                ForEach(MedicationSchedule.allCases) { option in
                    Text(option.displayName).tag(option)
                }
            }
            .accessibilityIdentifier("medications.editor.schedule")

            if schedule == .weekdays {
                VStack(alignment: .leading, spacing: HabitoSpacing.sm) {
                    Text("Days")
                        .font(.subheadline)
                        .foregroundStyle(Color(.habitoTextSecondary))
                    LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: HabitoSpacing.xs), count: 4), spacing: HabitoSpacing.xs) {
                        ForEach(weekdayOptions, id: \.value) { option in
                            Button {
                                toggleWeekday(option.value)
                            } label: {
                                Text(option.label)
                                    .font(.footnote.weight(.medium))
                                    .frame(maxWidth: .infinity, minHeight: HabitoMetrics.minTapTarget)
                            }
                            .buttonStyle(.bordered)
                            .tint(selectedWeekdays.contains(option.value) ? .accentColor : Color(.habitoTextSecondary))
                            .accessibilityLabel(option.fullLabel)
                            .accessibilityValue(selectedWeekdays.contains(option.value) ? "Selected" : "Not selected")
                            .accessibilityIdentifier("medications.editor.weekday.\(option.value)")
                        }
                    }
                }
                .padding(.vertical, HabitoSpacing.xs)
            }
        }
    }

    private var timesSection: some View {
        Section("Times") {
            ForEach(timePickers.indices, id: \.self) { index in
                HStack(spacing: HabitoSpacing.sm) {
                    DatePicker(
                        "Time \(index + 1)",
                        selection: bindingForTime(at: index),
                        displayedComponents: .hourAndMinute
                    )
                    .labelsHidden()
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .accessibilityIdentifier("medications.editor.time.\(index)")

                    if timePickers.count > 1 {
                        Button(role: .destructive) {
                            removeTime(at: index)
                        } label: {
                            Image(systemName: "minus.circle.fill")
                                .frame(minWidth: HabitoMetrics.minTapTarget, minHeight: HabitoMetrics.minTapTarget)
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel("Remove time \(index + 1)")
                        .accessibilityIdentifier("medications.editor.time.remove.\(index)")
                    }
                }
            }

            Button {
                addTime()
            } label: {
                Label("Add Time", systemImage: "plus")
                    .frame(minHeight: HabitoMetrics.minTapTarget)
            }
            .accessibilityIdentifier("medications.editor.time.add")
        }
    }

    private var notesSection: some View {
        Section("Notes (optional)") {
            TextField("Notes", text: $notes, axis: .vertical)
                .lineLimit(3...6)
                .privacySensitive()
                .accessibilityIdentifier("medications.editor.notes")
        }
    }

    private func bindingForTime(at index: Int) -> Binding<Date> {
        Binding(
            get: { timePickers[index] },
            set: { timePickers[index] = $0 }
        )
    }

    private func addTime() {
        let base = timePickers.last ?? Self.defaultTimeDate(calendar: calendar)
        let next = calendar.date(byAdding: .hour, value: 1, to: base) ?? base
        timePickers.append(next)
    }

    private func removeTime(at index: Int) {
        guard timePickers.indices.contains(index), timePickers.count > 1 else { return }
        timePickers.remove(at: index)
    }

    private func toggleWeekday(_ value: Int) {
        if selectedWeekdays.contains(value) {
            selectedWeekdays.remove(value)
        } else {
            selectedWeekdays.insert(value)
        }
    }

    private var weekdayOptions: [(value: Int, label: String, fullLabel: String)] {
        // ISO weekday: 1=Mon ... 7=Sun
        let pairs: [(Int, String, String)] = [
            (1, "Mon", "Monday"),
            (2, "Tue", "Tuesday"),
            (3, "Wed", "Wednesday"),
            (4, "Thu", "Thursday"),
            (5, "Fri", "Friday"),
            (6, "Sat", "Saturday"),
            (7, "Sun", "Sunday"),
        ]
        return pairs.map { (value: $0.0, label: $0.1, fullLabel: $0.2) }
    }

    private func requestCancel() {
        if hasUnsavedChanges {
            isConfirmingDiscard = true
        } else {
            dismiss()
        }
    }

    private func loadIfNeeded() {
        guard !didLoad else { return }
        didLoad = true
        guard let medicationID else {
            baseline = currentSnapshot
            return
        }
        do {
            guard let medication = try service.medication(id: medicationID) else {
                errorMessage = MedicationValidationError.notFound.errorDescription
                baseline = currentSnapshot
                return
            }
            name = medication.name
            doseAmountText = Self.formatAmount(medication.doseAmount)
            doseUnit = medication.doseUnit
            schedule = medication.schedule
            selectedWeekdays = Set(medication.weekdays)
            timePickers = medication.timeMinutes.sorted().map { Self.dateFor(minutes: $0, calendar: calendar) }
            if timePickers.isEmpty { timePickers = [Self.defaultTimeDate(calendar: calendar)] }
            notes = medication.notes ?? ""
            baseline = currentSnapshot
        } catch let error as LocalizedError {
            errorMessage = error.errorDescription ?? StoreError.saveFailed.errorDescription
            baseline = currentSnapshot
        } catch {
            errorMessage = StoreError.saveFailed.errorDescription
            baseline = currentSnapshot
        }
    }

    private func save() async {
        errorMessage = nil
        let parsedAmount = Self.parseAmount(doseAmountText)
        guard let doseAmount = parsedAmount else {
            errorMessage = MedicationValidationError.invalidDoseAmount.errorDescription
            return
        }

        let minutes = timePickers.map { Self.minutes(from: $0, calendar: calendar) }
        let draft = MedicationDraft(
            name: name,
            doseAmount: doseAmount,
            doseUnit: doseUnit,
            schedule: schedule,
            weekdays: Array(selectedWeekdays),
            timeMinutes: minutes,
            notes: notes.isEmpty ? nil : notes
        )

        do {
            if let medicationID {
                try mutations.updateMedication(id: medicationID, draft)
            } else {
                try await mutations.createMedicationAndRequestAuthorization(draft) {
                    await reminders.requestAuthorizationIfNeeded()
                }
            }
            dismiss()
        } catch let error as LocalizedError {
            errorMessage = error.errorDescription ?? StoreError.saveFailed.errorDescription
        } catch {
            errorMessage = StoreError.saveFailed.errorDescription
        }
    }

    private static func parseAmount(_ raw: String) -> Double? {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }
        let normalized = trimmed.replacingOccurrences(of: ",", with: ".")
        return Double(normalized)
    }

    private static func formatAmount(_ value: Double) -> String {
        if value.rounded() == value {
            return String(format: "%.0f", value)
        }
        return value.formatted(.number.grouping(.never).precision(.fractionLength(0...2)))
    }

    private static func defaultTimeDate(calendar: Calendar) -> Date {
        var components = calendar.dateComponents([.year, .month, .day], from: Date())
        components.hour = 8
        components.minute = 0
        return calendar.date(from: components) ?? Date()
    }

    private static func dateFor(minutes: Int, calendar: Calendar) -> Date {
        var components = calendar.dateComponents([.year, .month, .day], from: Date())
        components.hour = max(0, min(23, minutes / 60))
        components.minute = max(0, min(59, minutes % 60))
        return calendar.date(from: components) ?? Date()
    }

    private static func minutes(from date: Date, calendar: Calendar) -> Int {
        let comps = calendar.dateComponents([.hour, .minute], from: date)
        return (comps.hour ?? 0) * 60 + (comps.minute ?? 0)
    }
}
