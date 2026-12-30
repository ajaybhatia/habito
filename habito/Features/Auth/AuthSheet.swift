import SwiftUI

struct AuthSheet: View {
    private enum Mode: String, CaseIterable, Identifiable {
        case signIn
        case createAccount

        var id: String { rawValue }

        var title: String {
            switch self {
            case .signIn: "Sign In"
            case .createAccount: "Create Account"
            }
        }
    }

    @Environment(AccountSyncCoordinator.self) private var coordinator
    @Environment(\.dismiss) private var dismiss

    @State private var mode: Mode = .signIn
    @State private var email: String = ""
    @State private var password: String = ""

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    Picker("Account mode", selection: $mode) {
                        ForEach(Mode.allCases) { option in
                            Text(option.title).tag(option)
                        }
                    }
                    .pickerStyle(.segmented)
                    .labelsHidden()
                    .accessibilityIdentifier("auth.mode")
                }

                Section {
                    TextField("Email", text: $email)
                        .keyboardType(.emailAddress)
                        .textContentType(.emailAddress)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                        .foregroundStyle(Color(.habitoTextPrimary))
                        .frame(minHeight: HabitoMetrics.minTapTarget)
                        .accessibilityIdentifier("auth.email")

                    SecureField("Password", text: $password)
                        .textContentType(mode == .signIn ? .password : .newPassword)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                        .foregroundStyle(Color(.habitoTextPrimary))
                        .frame(minHeight: HabitoMetrics.minTapTarget)
                        .accessibilityIdentifier("auth.password")
                } footer: {
                    if mode == .createAccount {
                        Text("Use at least \(AuthService.minimumPasswordLength) characters.")
                            .foregroundStyle(Color(.habitoTextSecondary))
                    }
                }

                if let errorMessage = coordinator.errorMessage, !errorMessage.isEmpty {
                    Section {
                        Text(errorMessage)
                            .font(.footnote)
                            .foregroundStyle(Color(.habitCoral))
                            .accessibilityIdentifier("auth.error")
                    }
                }

                if let confirmedEmail = coordinator.awaitingConfirmationEmail, mode == .createAccount {
                    Section {
                        VStack(alignment: .leading, spacing: HabitoSpacing.sm) {
                            Label("Check Your Email", systemImage: "envelope.badge.fill")
                                .font(.headline)
                                .foregroundStyle(.tint)

                            Text("We sent a verification link to \(confirmedEmail). Open the link in your email to verify your account, then come back here to sign in.")
                                .font(.subheadline)
                                .foregroundStyle(Color(.habitoTextPrimary))

                            Button {
                                password = ""
                                coordinator.awaitingConfirmationEmail = nil
                                coordinator.errorMessage = nil
                                coordinator.statusMessage = nil
                                mode = .signIn
                            } label: {
                                Text("Go to Sign In")
                                    .fontWeight(.semibold)
                                    .frame(maxWidth: .infinity, minHeight: HabitoMetrics.minTapTarget)
                            }
                            .buttonStyle(.borderedProminent)
                            .padding(.top, HabitoSpacing.xs)
                            .accessibilityIdentifier("auth.goToSignIn")
                        }
                        .padding(.vertical, HabitoSpacing.xs)
                        .accessibilityElement(children: .contain)
                        .accessibilityIdentifier("auth.confirmationNotice")
                    }
                } else {
                    if let statusMessage = coordinator.statusMessage, !statusMessage.isEmpty {
                        Section {
                            Label(statusMessage, systemImage: "info.circle.fill")
                                .font(.footnote)
                                .foregroundStyle(Color(.habitoTextSecondary))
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
                                Text(mode.title)
                                    .fontWeight(.semibold)
                                Spacer()
                            }
                            .frame(minHeight: HabitoMetrics.minTapTarget)
                        }
                        .buttonStyle(.borderedProminent)
                        .disabled(coordinator.isBusy)
                        .accessibilityIdentifier("auth.submit")
                    }
                    .listRowBackground(Color.clear)
                    .listRowInsets(EdgeInsets(top: HabitoSpacing.xs, leading: 0, bottom: HabitoSpacing.xs, trailing: 0))
                }

                if mode == .signIn {
                    Section {
                        Button {
                            coordinator.errorMessage = nil
                            coordinator.statusMessage = nil
                            coordinator.activeAuthSheet = .resetRequest
                        } label: {
                            Text("Forgot Password?")
                                .foregroundStyle(.tint)
                                .frame(maxWidth: .infinity, minHeight: HabitoMetrics.minTapTarget)
                                .contentShape(.rect)
                        }
                        .buttonStyle(.plain)
                        .accessibilityIdentifier("auth.forgotPassword")
                    }
                }
            }
            .navigationTitle(mode.title)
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
                    .accessibilityIdentifier("auth.cancel")
                }
            }
        }
        .onChange(of: mode) { _, _ in
            coordinator.errorMessage = nil
            coordinator.statusMessage = nil
            coordinator.awaitingConfirmationEmail = nil
        }
        .onDisappear {
            coordinator.errorMessage = nil
            coordinator.statusMessage = nil
            coordinator.awaitingConfirmationEmail = nil
        }
        .accessibilityIdentifier("auth.sheet")
    }

    private func submit() async {
        switch mode {
        case .signIn:
            await coordinator.signIn(email: email, password: password)
        case .createAccount:
            await coordinator.signUp(email: email, password: password)
        }
    }
}

#Preview {
    if let store = try? HabitoStore.makeContainer(appGroupID: AppEnvironment.defaultAppGroupID, inMemory: true) {
        AuthSheet()
            .environment(AccountSyncCoordinator(environment: AppEnvironment(), modelContainer: store.container))
    }
}
