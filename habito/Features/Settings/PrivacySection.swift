import SwiftUI

struct PrivacySection: View {
    @Environment(AppLockController.self) private var appLock
    @Environment(RemindersCoordinator.self) private var reminders

    @State private var isUpdatingAppLock = false

    private var appLockBinding: Binding<Bool> {
        Binding(
            get: { appLock.isLockEnabled },
            set: { newValue in
                guard !isUpdatingAppLock else { return }
                isUpdatingAppLock = true
                Task {
                    _ = await appLock.setAppLockEnabled(newValue)
                    isUpdatingAppLock = false
                }
            }
        )
    }

    private var contentPrivacyBinding: Binding<Bool> {
        Binding(
            get: { appLock.isContentPrivacyEnabled },
            set: { newValue in
                appLock.isContentPrivacyEnabled = newValue
                Task {
                    await reminders.setContentPrivacyEnabled(newValue)
                }
            }
        )
    }

    var body: some View {
        Section {
            Toggle("App Lock", isOn: appLockBinding)
                .disabled(!appLock.biometryAvailable || isUpdatingAppLock)
                .frame(minHeight: HabitoMetrics.minTapTarget)
                .accessibilityIdentifier("settings.privacy.appLockToggle")

            if !appLock.biometryAvailable, let reason = appLock.unavailableReason, !reason.isEmpty {
                Text(reason)
                    .font(.footnote)
                    .foregroundStyle(Color(.habitoTextSecondary))
                    .fixedSize(horizontal: false, vertical: true)
                    .accessibilityIdentifier("settings.privacy.unavailableReason")
            }

            if let errorMessage = appLock.lastAuthError, !errorMessage.isEmpty, appLock.biometryAvailable {
                Text(errorMessage)
                    .font(.footnote)
                    .foregroundStyle(Color(.habitCoral))
                    .fixedSize(horizontal: false, vertical: true)
                    .accessibilityIdentifier("settings.privacy.authError")
            }

            Toggle("Content Privacy", isOn: contentPrivacyBinding)
                .frame(minHeight: HabitoMetrics.minTapTarget)
                .accessibilityIdentifier("settings.privacy.contentPrivacyToggle")
        } header: {
            Text("Privacy")
                .accessibilityIdentifier("settings.privacy.section")
        } footer: {
            Text("Content Privacy hides habit names in notifications, widgets, and intent dialogs on this device.")
        }
        .onAppear {
            appLock.refreshAvailability()
        }
    }
}
