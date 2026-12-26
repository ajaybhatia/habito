import SwiftUI

struct SignInMergeSheet: View {
    let prompt: MergePrompt

    @Environment(AccountSyncCoordinator.self) private var coordinator
    @Environment(RemindersCoordinator.self) private var reminders

    private var summaryText: String {
        let noun = prompt.localCount == 1 ? "item" : "items"
        if prompt.isDifferentAccount {
            return "This device has \(prompt.localCount) local \(noun) from a different account. Choose whether to merge them into this account or discard local data."
        }
        return "This device has \(prompt.localCount) local \(noun). Merge them into your account to keep them in sync."
    }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    Text(summaryText)
                        .font(.body)
                        .foregroundStyle(Color(.habitoTextPrimary))
                        .accessibilityIdentifier("auth.merge.summary")
                }

                if let errorMessage = coordinator.errorMessage, !errorMessage.isEmpty {
                    Section {
                        Text(errorMessage)
                            .font(.footnote)
                            .foregroundStyle(Color(.habitCoral))
                            .accessibilityIdentifier("auth.merge.error")
                    }
                }

                Section {
                    Button {
                        coordinator.resolveMerge(choice: .merge)
                    } label: {
                        Text("Merge Local Data")
                            .fontWeight(.semibold)
                            .frame(maxWidth: .infinity, minHeight: HabitoMetrics.minTapTarget)
                    }
                    .buttonStyle(.borderedProminent)
                    .accessibilityIdentifier("auth.merge.merge")

                    if prompt.isDifferentAccount {
                        Button(role: .destructive) {
                            coordinator.resolveMerge(choice: .discardLocal)
                            Task { await reminders.reconcile() }
                        } label: {
                            Text("Discard Local Data")
                                .foregroundStyle(Color(.habitCoral))
                                .frame(maxWidth: .infinity, minHeight: HabitoMetrics.minTapTarget)
                                .contentShape(.rect)
                        }
                        .buttonStyle(.plain)
                        .accessibilityIdentifier("auth.merge.replaceLocal")
                    }
                }
            }
            .navigationTitle("Local Data Found")
            .navigationBarTitleDisplayMode(.inline)
            .interactiveDismissDisabled()
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") {
                        coordinator.resolveMerge(choice: .cancel)
                    }
                    .frame(minHeight: HabitoMetrics.minTapTarget)
                    .accessibilityIdentifier("auth.merge.cancel")
                }
            }
        }
        .accessibilityIdentifier("auth.merge.sheet")
    }
}

#Preview {
    if let store = try? HabitoStore.makeContainer(appGroupID: AppEnvironment.defaultAppGroupID, inMemory: true) {
        SignInMergeSheet(prompt: MergePrompt(localCount: 12, isDifferentAccount: true))
            .environment(AccountSyncCoordinator(environment: AppEnvironment(), modelContainer: store.container))
            .environment(
                RemindersCoordinator(
                    modelContainer: store.container,
                    settingsStore: ReminderSettingsStore(defaults: .standard),
                    deviceID: "preview",
                    notificationCenter: InMemoryNotificationCenter()
                )
            )
    }
}
