import Foundation
import SwiftUI

struct CheckInNoteSheet: View {
    let habitName: String
    let onSave: (String?) throws -> Void

    @Environment(\.dismiss) private var dismiss
    @State private var noteText: String
    @State private var errorMessage: String?
    @FocusState private var isFieldFocused: Bool

    init(
        habitName: String,
        initialNote: String?,
        onSave: @escaping (String?) throws -> Void
    ) {
        self.habitName = habitName
        self.onSave = onSave
        _noteText = State(initialValue: initialNote ?? "")
    }

    private var normalizedNoteText: String {
        noteText
            .replacingOccurrences(of: "\r\n", with: "\n")
            .replacingOccurrences(of: "\r", with: "\n")
    }

    private var trimmedLength: Int {
        normalizedNoteText.trimmingCharacters(in: .whitespacesAndNewlines).count
    }

    private var isOverLimit: Bool {
        trimmedLength > ValidationLimits.noteMaxLength
    }

    private var displayedError: String? {
        if let errorMessage {
            return errorMessage
        }
        if isOverLimit {
            return ValidationError.noteTooLong.errorDescription
        }
        return nil
    }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    TextField("Add a note", text: $noteText, axis: .vertical)
                        .lineLimit(4...10)
                        .focused($isFieldFocused)
                        .accessibilityLabel("Check-in note for \(habitName)")
                        .accessibilityIdentifier("today.noteSheet.field")

                    HStack {
                        Text("\(trimmedLength)/\(ValidationLimits.noteMaxLength)")
                            .font(.caption.monospacedDigit())
                            .foregroundStyle(isOverLimit ? Color(.habitCoral) : Color(.habitoTextSecondary))
                            .accessibilityLabel("\(trimmedLength) of \(ValidationLimits.noteMaxLength) characters")
                            .accessibilityIdentifier("today.noteSheet.count")

                        Spacer()
                    }

                    if let displayedError {
                        Label(displayedError, systemImage: "exclamationmark.circle")
                            .font(.subheadline)
                            .foregroundStyle(Color(.habitCoral))
                            .accessibilityIdentifier("today.noteSheet.error")
                    }
                } header: {
                    Text(habitName)
                } footer: {
                    Text("Leave empty and save to remove the note.")
                }
            }
            .navigationTitle("Check-in Note")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") {
                        dismiss()
                    }
                    .frame(minHeight: HabitoMetrics.minTapTarget)
                    .accessibilityIdentifier("today.noteSheet.cancel")
                }

                ToolbarItem(placement: .confirmationAction) {
                    Button("Save", action: save)
                        .frame(minHeight: HabitoMetrics.minTapTarget)
                        .accessibilityIdentifier("today.noteSheet.save")
                }
            }
            .onChange(of: noteText) {
                if errorMessage != nil {
                    errorMessage = nil
                }
            }
            .onAppear {
                isFieldFocused = true
            }
        }
        .presentationDetents([.medium, .large])
    }

    private func save() {
        do {
            let validated = try HabitValidator.validateNote(normalizedNoteText)
            try onSave(validated)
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
