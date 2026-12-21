import SwiftUI

struct PasswordResetSheet: View {
    enum Mode: Equatable {
        case request
        case update
    }

    let mode: Mode

    @Environment(AccountSyncCoordinator.self) private var coordinator
    @Environment(\.dismiss) private var dismiss

    @State private var email: String = ""
    @State private var newPassword: String = ""

    private var title: String {
        switch mode {
        case .request: "Reset Password"
        case .update: "New Password"
        }
    }

    private var submitTitle: String {
        switch mode {
        case .request: "Send Reset Link"
        case .update: "Update Password"
        }
    }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    switch mode {
                    case .request:
                        TextField("Email", text: $email)
                            .keyboardType(.emailAddress)
                            .textContentType(.emailAddress)
                            .textInputAutocapitalization(.never)
                            .autocorrectionDisabled()
                            .foregroundStyle(Color(.habitoTextPrimary))
                            .frame(minHeight: HabitoMetrics.minTapTarget)
                            .accessibilityIdentifier("auth.reset.email")
                    case .update:
                        SecureField("New password", text: $newPassword)
                            .textContentType(.newPassword)
                            .textInputAutocapitalization(.never)
                            .autocorrectionDisabled()
                            .foregroundStyle(Color(.habitoTextPrimary))
                            .frame(minHeight: HabitoMetrics.minTapTarget)
                            .accessibilityIdentifier("auth.reset.password")
                    }
                } footer: {
                    switch mode {
                    case .request:
                        Text("Enter your account email to receive a password reset link.")
                            .foregroundStyle(Color(.habitoTextSecondary))
                    case .update:
                        Text("Use at least \(AuthService.minimumPasswordLength) characters.")
                            .foregroundStyle(Color(.habitoTextSecondary))
                    }
                }

                if let confirmation = coordinator.statusMessage, !confirmation.isEmpty {
                    Section {
                        Text(confirmation)
                            .font(.footnote)
                            .foregroundStyle(Color(.habitoTextSecondary))
                            .accessibilityIdentifier("auth.reset.confirmation")
                    }
                }

                if let errorMessage = coordinator.errorMessage, !errorMessage.isEmpty {
                    Section {
                        Text(errorMessage)
                            .font(.footnote)
                            .foregroundStyle(Color(.habitCoral))
                            .accessibilityIdentifier("auth.reset.error")
                    }
                }

                Section {
                    Button {
                        Task {
                            await submit()
                        }
                    } label: {
                        HStack {
                            Spacer()
                            if coordinator.isBusy {
                                ProgressView()
                                    .accessibilityHidden(true)
                            }
                            Text(submitTitle)
                                .fontWeight(.semibold)
                            Spacer()
                        }
                        .frame(minHeight: HabitoMetrics.minTapTarget)
                    }
                    .buttonStyle(.borderedProminent)
                    .disabled(coordinator.isBusy)
                    .accessibilityIdentifier("auth.reset.submit")
                }
                .listRowBackground(Color.clear)
                .listRowInsets(EdgeInsets(top: HabitoSpacing.xs, leading: 0, bottom: HabitoSpacing.xs, trailing: 0))
            }
            .navigationTitle(title)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") {
                        coordinator.errorMessage = nil
                        coordinator.statusMessage = nil
                        coordinator.activeAuthSheet = nil
                        dismiss()
                    }
                    .frame(minHeight: HabitoMetrics.minTapTarget)
                    .accessibilityIdentifier("auth.reset.cancel")
                }
            }
        }
        .onDisappear {
            coordinator.errorMessage = nil
            coordinator.statusMessage = nil
        }
        .accessibilityIdentifier("auth.reset.sheet")
    }

    private func submit() async {
        switch mode {
        case .request:
            await coordinator.requestPasswordReset(email: email)
        case .update:
            await coordinator.updatePassword(newPassword: newPassword)
        }
    }
}

#Preview {
    if let store = try? HabitoStore.makeContainer(appGroupID: AppEnvironment.defaultAppGroupID, inMemory: true) {
        PasswordResetSheet(mode: .request)
            .environment(AccountSyncCoordinator(environment: AppEnvironment(), modelContainer: store.container))
    }
}
