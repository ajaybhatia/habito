import SwiftUI
import UIKit

struct RemindersSection: View {
    @Environment(RemindersCoordinator.self) private var reminders
    @Environment(\.openURL) private var openURL

    private var morningEnabledBinding: Binding<Bool> {
        Binding(
            get: { reminders.digestSettings.morningEnabled },
            set: { newValue in
                var updated = reminders.digestSettings
                updated.morningEnabled = newValue
                Task { await reminders.updateDigestSettings(updated) }
            }
        )
    }

    private var morningTimeBinding: Binding<Date> {
        Binding(
            get: { reminders.digestSettings.morningTime.pickerDate },
            set: { newDate in
                var updated = reminders.digestSettings
                updated.morningTime = ReminderTime(pickerDate: newDate)
                Task { await reminders.updateDigestSettings(updated) }
            }
        )
    }

    private var eveningEnabledBinding: Binding<Bool> {
        Binding(
            get: { reminders.digestSettings.eveningEnabled },
            set: { newValue in
                var updated = reminders.digestSettings
                updated.eveningEnabled = newValue
                Task { await reminders.updateDigestSettings(updated) }
            }
        )
    }

    private var eveningTimeBinding: Binding<Date> {
        Binding(
            get: { reminders.digestSettings.eveningTime.pickerDate },
            set: { newDate in
                var updated = reminders.digestSettings
                updated.eveningTime = ReminderTime(pickerDate: newDate)
                Task { await reminders.updateDigestSettings(updated) }
            }
        )
    }

    var body: some View {
        Section {
            if reminders.authorizationStatus == .denied {
                permissionDeniedBanner
            }

            Toggle("Morning Digest", isOn: morningEnabledBinding)
                .frame(minHeight: HabitoMetrics.minTapTarget)
                .accessibilityIdentifier("settings.reminders.morningToggle")

            if reminders.digestSettings.morningEnabled {
                DatePicker(
                    "Morning Time",
                    selection: morningTimeBinding,
                    displayedComponents: .hourAndMinute
                )
                .frame(minHeight: HabitoMetrics.minTapTarget)
                .accessibilityIdentifier("settings.reminders.morningTime")
            }

            Toggle("Evening Digest", isOn: eveningEnabledBinding)
                .frame(minHeight: HabitoMetrics.minTapTarget)
                .accessibilityIdentifier("settings.reminders.eveningToggle")

            if reminders.digestSettings.eveningEnabled {
                DatePicker(
                    "Evening Time",
                    selection: eveningTimeBinding,
                    displayedComponents: .hourAndMinute
                )
                .frame(minHeight: HabitoMetrics.minTapTarget)
                .accessibilityIdentifier("settings.reminders.eveningTime")
            }
        } header: {
            Text("Reminders")
                .accessibilityIdentifier("settings.reminders.section")
        } footer: {
            Text("Daily digests summarize remaining habits at your chosen times.")
        }
        .task {
            await reminders.refreshAuthorizationStatus()
        }
    }

    private var permissionDeniedBanner: some View {
        VStack(alignment: .leading, spacing: HabitoSpacing.sm) {
            Label {
                Text("Notifications are turned off for Habito. Enable them in Settings to receive reminders and daily digests.")
                    .font(.footnote)
                    .foregroundStyle(Color(.habitoTextPrimary))
                    .fixedSize(horizontal: false, vertical: true)
            } icon: {
                Image(systemName: "bell.slash.fill")
                    .foregroundStyle(Color(.habitAmber))
                    .accessibilityHidden(true)
            }
            .accessibilityIdentifier("settings.reminders.permissionBanner")

            Button("Open Settings") {
                guard let url = URL(string: UIApplication.openSettingsURLString) else { return }
                openURL(url)
            }
            .font(.subheadline.weight(.semibold))
            .frame(minHeight: HabitoMetrics.minTapTarget, alignment: .leading)
            .accessibilityIdentifier("settings.reminders.openSettings")
        }
        .padding(.vertical, HabitoSpacing.xs)
    }
}
