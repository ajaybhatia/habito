import Foundation
import SwiftUI

struct RenameStepSheet: View {
    let initialTitle: String
    let onSave: (String) -> String?

    @Environment(\.dismiss) private var dismiss
    @State private var title: String
    @State private var errorMessage: String?

    init(initialTitle: String, onSave: @escaping (String) -> String?) {
        self.initialTitle = initialTitle
        self.onSave = onSave
        _title = State(initialValue: initialTitle)
    }

    var body: some View {
        NavigationStack {
            Form {
                if let errorMessage {
                    Section {
                        Label(errorMessage, systemImage: "exclamationmark.triangle.fill")
                            .font(.subheadline)
                            .foregroundStyle(.red)
                            .accessibilityElement(children: .combine)
                            .accessibilityIdentifier("habits.editor.step.renameError")
                    }
                }
                Section {
                    TextField("Step title", text: $title)
                        .submitLabel(.done)
                        .onSubmit(save)
                        .frame(minHeight: HabitoMetrics.minTapTarget)
                        .accessibilityIdentifier("habits.editor.step.renameField")
                } footer: {
                    Text("\(title.count)/\(ValidationLimits.stepTitleMaxLength)")
                        .foregroundStyle(
                            title.trimmingCharacters(in: .whitespacesAndNewlines).count > ValidationLimits.stepTitleMaxLength
                                ? .red
                                : Color(.habitoTextSecondary)
                        )
                }
            }
            .navigationTitle("Rename Step")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel", action: cancel)
                        .accessibilityIdentifier("habits.editor.step.renameCancel")
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save", action: save)
                        .accessibilityIdentifier("habits.editor.step.renameSave")
                }
            }
        }
        .presentationDetents([.medium])
    }

    private func cancel() {
        dismiss()
    }

    private func save() {
        if let message = onSave(title) {
            errorMessage = message
        } else {
            dismiss()
        }
    }
}
