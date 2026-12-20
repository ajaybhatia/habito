import Foundation
import SwiftData
import SwiftUI

struct GroupEditorView: View {
    let route: GroupEditorRoute

    @Environment(\.dismiss) private var dismiss
    @Environment(\.modelContext) private var modelContext
    @Environment(\.appEnvironment) private var appEnvironment

    @State private var name: String
    @State private var errorMessage: String?

    init(route: GroupEditorRoute) {
        self.route = route
        switch route {
        case .create:
            _name = State(initialValue: "")
        case .rename(_, let existingName):
            _name = State(initialValue: existingName)
        }
    }

    private var title: String {
        switch route {
        case .create: "New Group"
        case .rename: "Rename Group"
        }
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
                            .accessibilityIdentifier("habits.groupEditor.error")
                    }
                }

                Section {
                    TextField("Group name", text: $name)
                        .textInputAutocapitalization(.words)
                        .submitLabel(.done)
                        .onSubmit(save)
                        .frame(minHeight: HabitoMetrics.minTapTarget)
                        .accessibilityIdentifier("habits.groupEditor.name")
                } footer: {
                    Text("\(name.count)/\(ValidationLimits.groupNameMaxLength)")
                        .foregroundStyle(
                            name.trimmingCharacters(in: .whitespacesAndNewlines).count > ValidationLimits.groupNameMaxLength
                                ? .red
                                : Color(.habitoTextSecondary)
                        )
                }
            }
            .navigationTitle(title)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel", action: cancel)
                        .accessibilityIdentifier("habits.groupEditor.cancel")
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save", action: save)
                        .accessibilityIdentifier("habits.groupEditor.save")
                }
            }
        }
        .presentationDetents([.medium])
    }

    private func cancel() {
        dismiss()
    }

    private func save() {
        let deviceID = DeviceIdentifier.loadOrCreate(
            defaults: AppGroup.userDefaults(for: appEnvironment.appGroupID)
        )
        let repository = HabitRepository(context: modelContext, deviceID: deviceID)
        do {
            switch route {
            case .create:
                try repository.createGroup(name: name)
            case .rename(let id, _):
                try repository.updateGroup(id: id, name: name)
            }
            errorMessage = nil
            dismiss()
        } catch let error as ValidationError {
            errorMessage = error.errorDescription
        } catch let error as StoreError {
            errorMessage = error.errorDescription
        } catch {
            errorMessage = StoreError.saveFailed.errorDescription
        }
    }
}
