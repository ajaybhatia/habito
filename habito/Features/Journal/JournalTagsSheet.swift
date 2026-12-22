import SwiftUI

struct JournalTagsSheet: View {
    let allTags: [JournalTag]
    @Binding var selectedTagIDs: [UUID]
    let onCreateTag: (String) throws -> JournalTag
    let onDeleteTag: (UUID) throws -> Void

    @Environment(\.dismiss) private var dismiss

    @State private var newTagName = ""
    @State private var errorMessage: String?
    @State private var tagPendingDelete: JournalTag?

    private var trimmedName: String {
        newTagName.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private var canAddTag: Bool {
        !trimmedName.isEmpty && trimmedName.count <= JournalValidator.tagNameMaxLength
    }

    var body: some View {
        NavigationStack {
            List {
                Section {
                    HStack(spacing: HabitoSpacing.sm) {
                        TextField("New tag name", text: $newTagName)
                            .textInputAutocapitalization(.never)
                            .autocorrectionDisabled()
                            .submitLabel(.done)
                            .onSubmit(createTag)

                        Button("Add", action: createTag)
                            .buttonStyle(.borderedProminent)
                            .disabled(!canAddTag)
                    }
                    .frame(minHeight: HabitoMetrics.minTapTarget)

                    HStack {
                        if let errorMessage {
                            Text(errorMessage)
                                .font(.caption)
                                .foregroundStyle(.red)
                        } else {
                            Text("1–\(JournalValidator.tagNameMaxLength) characters, unique")
                                .font(.caption)
                                .foregroundStyle(Color(.habitoTextSecondary))
                        }
                        Spacer()
                        Text("\(trimmedName.count)/\(JournalValidator.tagNameMaxLength)")
                            .font(.caption.monospacedDigit())
                            .foregroundStyle(
                                trimmedName.count > JournalValidator.tagNameMaxLength
                                    ? .red
                                    : Color(.habitoTextSecondary)
                            )
                    }
                } header: {
                    Text("Create Tag")
                }

                Section {
                    if allTags.isEmpty {
                        Text("No tags yet. Create one above to organize entries.")
                            .font(.subheadline)
                            .foregroundStyle(Color(.habitoTextSecondary))
                    } else {
                        ForEach(allTags) { tag in
                            let isSelected = selectedTagIDs.contains(tag.id)
                            HStack(spacing: HabitoSpacing.sm) {
                                Button {
                                    toggleTag(tag.id)
                                } label: {
                                    HStack(spacing: HabitoSpacing.sm) {
                                        Image(systemName: isSelected ? "checkmark.circle.fill" : "circle")
                                            .foregroundStyle(isSelected ? Color.accentColor : Color(.habitoTextSecondary))
                                        Text(verbatim: tag.name)
                                            .foregroundStyle(Color(.habitoTextPrimary))
                                        Spacer()
                                    }
                                    .frame(minHeight: HabitoMetrics.minTapTarget)
                                    .contentShape(.rect)
                                }
                                .buttonStyle(.plain)
                                .accessibilityLabel("\(tag.name), \(isSelected ? "selected" : "not selected")")

                                Button(role: .destructive) {
                                    tagPendingDelete = tag
                                } label: {
                                    Image(systemName: "trash")
                                        .foregroundStyle(.red)
                                        .frame(width: HabitoMetrics.minTapTarget, height: HabitoMetrics.minTapTarget)
                                        .contentShape(.rect)
                                }
                                .buttonStyle(.plain)
                                .accessibilityLabel("Delete tag \(tag.name)")
                            }
                        }
                    }
                } header: {
                    Text("Tags")
                }
            }
            .navigationTitle("Manage Tags")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") { dismiss() }
                }
            }
            .confirmationDialog(
                "Delete tag?",
                isPresented: Binding(
                    get: { tagPendingDelete != nil },
                    set: { if !$0 { tagPendingDelete = nil } }
                ),
                titleVisibility: .visible,
                presenting: tagPendingDelete
            ) { tag in
                Button("Delete \"\(tag.name)\"", role: .destructive) {
                    deleteTag(tag)
                }
                Button("Cancel", role: .cancel) {
                    tagPendingDelete = nil
                }
            } message: { tag in
                Text("This removes \"\(tag.name)\" from all journal entries.")
            }
        }
    }

    private func toggleTag(_ id: UUID) {
        if let index = selectedTagIDs.firstIndex(of: id) {
            selectedTagIDs.remove(at: index)
        } else {
            selectedTagIDs.append(id)
        }
    }

    private func createTag() {
        errorMessage = nil
        do {
            let tag = try onCreateTag(newTagName)
            if !selectedTagIDs.contains(tag.id) {
                selectedTagIDs.append(tag.id)
            }
            newTagName = ""
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    private func deleteTag(_ tag: JournalTag) {
        errorMessage = nil
        do {
            try onDeleteTag(tag.id)
            selectedTagIDs.removeAll { $0 == tag.id }
            tagPendingDelete = nil
        } catch {
            errorMessage = error.localizedDescription
            tagPendingDelete = nil
        }
    }
}
