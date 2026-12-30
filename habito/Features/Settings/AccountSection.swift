import SwiftUI

struct AccountSection: View {
    @Environment(AccountSyncCoordinator.self) private var accountSync
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    @State private var isConfirmingDelete = false

    var body: some View {
        Section {
            if let session = accountSync.session {
                signedInContent(session: session)
            } else if accountSync.isCloudConfigured {
                configuredGuestContent
            } else {
                unconfiguredGuestContent
            }

            if let statusMessage = accountSync.statusMessage, !statusMessage.isEmpty {
                Text(statusMessage)
                    .font(.footnote)
                    .foregroundStyle(Color(.habitoTextSecondary))
                    .accessibilityIdentifier("settings.account.message")
            }

            if let errorMessage = accountSync.errorMessage, !errorMessage.isEmpty {
                Text(errorMessage)
                    .font(.footnote)
                    .foregroundStyle(Color(.habitCoral))
                    .accessibilityIdentifier("settings.account.error")
            }
        } header: {
            Text("Account")
                .accessibilityIdentifier("settings.account.section")
        }
        .confirmationDialog(
            "Delete Account?",
            isPresented: $isConfirmingDelete,
            titleVisibility: .visible
        ) {
            Button("Delete Account & Local Data", role: .destructive) {
                Task {
                    await accountSync.deleteAccount(eraseLocalData: true)
                }
            }
            .accessibilityIdentifier("settings.account.delete.confirm")

            Button("Delete Cloud Account Only", role: .destructive) {
                Task {
                    await accountSync.deleteAccount(eraseLocalData: false)
                }
            }
            .accessibilityIdentifier("settings.account.delete.confirmCloudOnly")

            Button("Cancel", role: .cancel) {}
        } message: {
            Text("This permanently erases your cloud account and synced data. You can also erase habits stored on this device.")
        }
    }

    private var unconfiguredGuestContent: some View {
        VStack(alignment: .leading, spacing: HabitoSpacing.xs) {
            Label("Local-Only Mode", systemImage: "internaldrive")
                .font(.body.weight(.medium))
                .foregroundStyle(Color(.habitoTextPrimary))

            Text("Cloud accounts are disabled for this build. To enable sign-in and sync, add your Supabase configuration to Config/Local.xcconfig and rebuild.")
                .font(.footnote)
                .foregroundStyle(Color(.habitoTextSecondary))
                .fixedSize(horizontal: false, vertical: true)
        }
        .padding(.vertical, HabitoSpacing.xs)
        .frame(minHeight: HabitoMetrics.minTapTarget, alignment: .leading)
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("settings.account.status")
    }

    private var configuredGuestContent: some View {
        Group {
            VStack(alignment: .leading, spacing: HabitoSpacing.xs) {
                Label("Guest Mode (Local Only)", systemImage: "person.crop.circle")
                    .font(.body.weight(.medium))
                    .foregroundStyle(Color(.habitoTextPrimary))

                Text("Your habits are stored only on this device. Sign in to back up and sync across devices.")
                    .font(.footnote)
                    .foregroundStyle(Color(.habitoTextSecondary))
                    .fixedSize(horizontal: false, vertical: true)
            }
            .padding(.vertical, HabitoSpacing.xs)
            .frame(minHeight: HabitoMetrics.minTapTarget, alignment: .leading)
            .accessibilityElement(children: .combine)
            .accessibilityIdentifier("settings.account.status")

            Button {
                accountSync.activeAuthSheet = .signIn
            } label: {
                HStack(spacing: HabitoSpacing.sm) {
                    Image(systemName: "person.badge.plus")
                        .accessibilityHidden(true)
                    Text("Sign In or Create Account")
                }
                .frame(minHeight: HabitoMetrics.minTapTarget)
                .contentShape(.rect)
            }
            .disabled(accountSync.isBusy)
            .accessibilityIdentifier("settings.account.signIn")
        }
    }

    private func signedInContent(session: StoredSession) -> some View {
        Group {
            emailRow(email: session.email)

            Button {
                accountSync.signOut()
            } label: {
                HStack(spacing: HabitoSpacing.sm) {
                    Image(systemName: "rectangle.portrait.and.arrow.right")
                        .accessibilityHidden(true)
                    Text("Sign Out")
                }
                .foregroundStyle(Color(.habitoTextPrimary))
                .frame(maxWidth: .infinity, minHeight: HabitoMetrics.minTapTarget, alignment: .leading)
                .contentShape(.rect)
            }
            .disabled(accountSync.isBusy)
            .accessibilityIdentifier("settings.account.signOut")

            Button(role: .destructive) {
                isConfirmingDelete = true
            } label: {
                HStack(spacing: HabitoSpacing.sm) {
                    if accountSync.isDeletingAccount {
                        ProgressView()
                            .controlSize(.small)
                            .accessibilityHidden(true)
                        Text("Deleting Account…")
                    } else {
                        Image(systemName: "trash")
                            .accessibilityHidden(true)
                        Text("Delete Account")
                    }
                }
                .foregroundStyle(Color(.habitCoral))
                .frame(maxWidth: .infinity, minHeight: HabitoMetrics.minTapTarget, alignment: .leading)
                .contentShape(.rect)
            }
            .disabled(accountSync.isBusy)
            .accessibilityIdentifier("settings.account.delete")
        }
    }

    @ViewBuilder
    private func emailRow(email: String) -> some View {
        if dynamicTypeSize.isAccessibilitySize {
            VStack(alignment: .leading, spacing: HabitoSpacing.xs) {
                Text("Email")
                    .font(.subheadline)
                    .foregroundStyle(Color(.habitoTextSecondary))
                Text(email)
                    .font(.body)
                    .foregroundStyle(Color(.habitoTextPrimary))
                    .textSelection(.enabled)
            }
            .frame(maxWidth: .infinity, minHeight: HabitoMetrics.minTapTarget, alignment: .leading)
            .accessibilityElement(children: .combine)
            .accessibilityIdentifier("settings.account.email")
        } else {
            HStack(spacing: HabitoSpacing.sm) {
                Text("Email")
                    .foregroundStyle(Color(.habitoTextPrimary))
                Spacer(minLength: HabitoSpacing.sm)
                Text(email)
                    .foregroundStyle(Color(.habitoTextSecondary))
                    .multilineTextAlignment(.trailing)
                    .textSelection(.enabled)
            }
            .frame(minHeight: HabitoMetrics.minTapTarget)
            .accessibilityElement(children: .combine)
            .accessibilityIdentifier("settings.account.email")
        }
    }
}
