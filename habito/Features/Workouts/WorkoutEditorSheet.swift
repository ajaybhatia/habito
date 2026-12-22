import SwiftData
import SwiftUI

struct WorkoutEditorSheet: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(\.modelContext) private var modelContext

    let workout: Workout?
    let distanceUnit: DistanceUnit
    let deviceID: String

    @State private var type: WorkoutType
    @State private var startedAt: Date
    @State private var durationMinutes: Int
    @State private var intensity: WorkoutIntensity
    @State private var distanceText: String
    @State private var caloriesText: String
    @State private var notes: String
    @State private var errorMessage: String?

    init(workout: Workout?, distanceUnit: DistanceUnit, deviceID: String) {
        self.workout = workout
        self.distanceUnit = distanceUnit
        self.deviceID = deviceID

        let initialType = workout?.type ?? .strength
        let initialStartedAt = workout?.startedAt ?? Date()
        let initialDuration = workout?.durationMinutes ?? 30
        let initialIntensity = workout?.intensity ?? .moderate
        let initialDistanceText: String
        if let distanceKm = workout?.distanceKm {
            let displayed = BodyUnitConverter.displayDistance(fromKm: distanceKm, unit: distanceUnit)
            initialDistanceText = Self.numberString(displayed)
        } else {
            initialDistanceText = ""
        }
        let initialCaloriesText: String
        if let calories = workout?.calories {
            initialCaloriesText = Self.numberString(calories)
        } else {
            initialCaloriesText = ""
        }

        _type = State(initialValue: initialType)
        _startedAt = State(initialValue: initialStartedAt)
        _durationMinutes = State(initialValue: initialDuration)
        _intensity = State(initialValue: initialIntensity)
        _distanceText = State(initialValue: initialDistanceText)
        _caloriesText = State(initialValue: initialCaloriesText)
        _notes = State(initialValue: workout?.notes ?? "")
    }

    private var service: WorkoutService {
        WorkoutService(context: modelContext, deviceID: deviceID)
    }

    private var title: String {
        workout == nil ? "Add Workout" : "Edit Workout"
    }

    private var trimmedNotesCount: Int {
        notes.trimmingCharacters(in: .whitespacesAndNewlines).count
    }

    var body: some View {
        NavigationStack {
            Form {
                Section("Workout") {
                    Picker("Type", selection: $type) {
                        ForEach(WorkoutType.allCases) { option in
                            Text(option.displayName).tag(option)
                        }
                    }
                    .accessibilityIdentifier("workouts.editor.type")

                    DatePicker(
                        "Start",
                        selection: $startedAt,
                        in: ...Date(),
                        displayedComponents: [.date, .hourAndMinute]
                    )
                    .accessibilityIdentifier("workouts.editor.start")

                    Stepper(value: $durationMinutes, in: 1...1440) {
                        HStack {
                            Text("Duration")
                            Spacer()
                            Text("\(durationMinutes) min")
                                .foregroundStyle(Color(.habitoTextSecondary))
                                .monospacedDigit()
                        }
                    }
                    .accessibilityIdentifier("workouts.editor.duration")

                    Picker("Intensity", selection: $intensity) {
                        ForEach(WorkoutIntensity.allCases) { option in
                            Text(option.displayName).tag(option)
                        }
                    }
                    .accessibilityIdentifier("workouts.editor.intensity")
                }

                if type.supportsDistance {
                    Section("Distance (optional)") {
                        HStack {
                            TextField("0", text: $distanceText)
                                .keyboardType(.decimalPad)
                                .accessibilityIdentifier("workouts.editor.distance")
                            Text(distanceUnit.symbol)
                                .foregroundStyle(Color(.habitoTextSecondary))
                        }
                        Text("Stored as kilometers. Leave blank if not applicable.")
                            .font(.footnote)
                            .foregroundStyle(Color(.habitoTextSecondary))
                    }
                }

                Section("Calories (optional)") {
                    TextField("0", text: $caloriesText)
                        .keyboardType(.decimalPad)
                        .accessibilityIdentifier("workouts.editor.calories")
                }

                Section("Notes (optional)") {
                    TextField("Notes", text: $notes, axis: .vertical)
                        .lineLimit(3...6)
                        .accessibilityIdentifier("workouts.editor.notes")
                    Text("\(trimmedNotesCount)/500")
                        .font(.footnote)
                        .foregroundStyle(trimmedNotesCount > 500 ? HabitColor.coral.color : Color(.habitoTextSecondary))
                        .frame(maxWidth: .infinity, alignment: .trailing)
                }

                if let errorMessage {
                    Section {
                        Text(errorMessage)
                            .font(.footnote)
                            .foregroundStyle(HabitColor.coral.color)
                            .accessibilityIdentifier("workouts.editor.error")
                    }
                }
            }
            .navigationTitle(title)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                        .frame(minHeight: HabitoMetrics.minTapTarget)
                        .accessibilityIdentifier("workouts.editor.cancel")
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save") { save() }
                        .frame(minHeight: HabitoMetrics.minTapTarget)
                        .accessibilityIdentifier("workouts.editor.save")
                }
            }
        }
        .presentationDetents([.large])
        .onChange(of: type) { _, newValue in
            if !newValue.supportsDistance {
                distanceText = ""
            }
        }
    }

    private func save() {
        errorMessage = nil

        let draft: WorkoutDraft
        do {
            draft = try buildDraft()
        } catch let error as LocalizedError {
            errorMessage = error.errorDescription ?? "Please check your entry."
            return
        } catch {
            errorMessage = "Please check your entry."
            return
        }

        do {
            if let workout {
                try service.updateWorkout(id: workout.id, draft: draft)
            } else {
                try service.createWorkout(draft)
            }
            dismiss()
        } catch let error as LocalizedError {
            errorMessage = error.errorDescription ?? StoreError.saveFailed.errorDescription
        } catch {
            errorMessage = StoreError.saveFailed.errorDescription
        }
    }

    private func buildDraft() throws -> WorkoutDraft {
        guard startedAt <= Date() else {
            throw WorkoutValidationError.futureDate
        }
        guard WorkoutValidator.durationRangeMinutes.contains(durationMinutes) else {
            throw WorkoutValidationError.invalidDuration
        }

        let distanceKm = try parseDistanceKm()
        let calories = try parseCalories()
        let normalizedNotes = try normalizeNotes()

        return WorkoutDraft(
            type: type,
            startedAt: startedAt,
            durationMinutes: durationMinutes,
            intensity: intensity,
            distanceKm: distanceKm,
            calories: calories,
            notes: normalizedNotes
        )
    }

    private func parseDistanceKm() throws -> Double? {
        let trimmed = distanceText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }
        guard type.supportsDistance else { return nil }
        guard let value = Double(trimmed), value.isFinite else {
            throw WorkoutValidationError.invalidDistance
        }
        let km = BodyUnitConverter.canonicalDistanceKm(from: value, unit: distanceUnit)
        guard km.isFinite, WorkoutValidator.distanceRangeKm.contains(km) else {
            throw WorkoutValidationError.invalidDistance
        }
        return km
    }

    private func parseCalories() throws -> Double? {
        let trimmed = caloriesText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }
        guard let value = Double(trimmed), value.isFinite else {
            throw WorkoutValidationError.invalidCalories
        }
        guard WorkoutValidator.caloriesRange.contains(value) else {
            throw WorkoutValidationError.invalidCalories
        }
        return value
    }

    private func normalizeNotes() throws -> String? {
        let trimmed = notes.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }
        guard trimmed.count <= WorkoutValidator.notesMaxLength else {
            throw WorkoutValidationError.notesTooLong
        }
        // Let the service/validator enforce character rules too; surface friendly message early when obvious.
        // We don't duplicate full char scan here, but we rely on validator on save.
        return trimmed
    }

    private static func numberString(_ value: Double) -> String {
        if value.rounded() == value {
            return String(format: "%.0f", value)
        }
        return String(format: "%.2f", value)
    }
}
