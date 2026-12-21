import SwiftUI

struct SyncSection: View {
    @Environment(AccountSyncCoordinator.self) private var accountSync
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private var isSyncing: Bool {
        if case .syncing = accountSync.syncState {
            return true
        }
        return false
    }

    private var canSyncNow: Bool {
        accountSync.isCloudConfigured
            && accountSync.session != nil
            && !isSyncing
            && !accountSync.isBusy
    }

    private var statusBadgeTitle: String {
        guard accountSync.isCloudConfigured else {
            return "Local Only"
        }
        guard accountSync.session != nil else {
            return "Signed Out"
        }
        switch accountSync.syncState {
        case .signedOut:
            return "Signed Out"
        case .idle:
            return accountSync.pendingCount > 0 ? "Pending" : "Up to Date"
        case .syncing:
            return "Syncing"
        case .offline:
            return "Offline"
        case .pausedUnauthorized:
            return "Sign In Needed"
        case .error:
            return "Sync Failed"
        }
    }

    private var statusBadgeTint: Color {
        guard accountSync.isCloudConfigured, accountSync.session != nil else {
            return Color(.habitoTextSecondary)
        }
        switch accountSync.syncState {
        case .signedOut:
            return Color(.habitoTextSecondary)
        case .idle:
            return accountSync.pendingCount > 0 ? Color(.habitAmber) : Color(.habitForest)
        case .syncing:
            return .accentColor
        case .offline:
            return Color(.habitAmber)
        case .pausedUnauthorized, .error:
            return Color(.habitCoral)
        }
    }

    private var syncErrorText: String? {
        if let message = accountSync.errorMessage, !message.isEmpty {
            return message
        }
        switch accountSync.syncState {
        case .pausedUnauthorized:
            return "Your session expired. Sign in again to resume syncing."
        case .offline:
            return "Network unavailable. Changes stay queued locally."
        case .error(let message):
            return message.isEmpty ? "Sync could not be completed. Please try again." : message
        case .signedOut, .idle, .syncing:
            return nil
        }
    }

    var body: some View {
        Section {
            statusRow

            lastSyncedRow

            pendingRow

            Button {
                Task {
                    await accountSync.syncNow()
                }
            } label: {
                HStack(spacing: HabitoSpacing.sm) {
                    if isSyncing {
                        ProgressView()
                            .controlSize(.small)
                            .accessibilityHidden(true)
                    } else {
                        Image(systemName: "arrow.triangle.2.circlepath")
                            .accessibilityHidden(true)
                    }
                    Text(isSyncing ? "Syncing…" : "Sync Now")
                }
                .frame(maxWidth: .infinity, minHeight: HabitoMetrics.minTapTarget, alignment: .leading)
                .contentShape(.rect)
            }
            .disabled(!canSyncNow)
            .accessibilityIdentifier("settings.sync.syncNow")

            if let errorText = syncErrorText {
                Text(errorText)
                    .font(.footnote)
                    .foregroundStyle(Color(.habitCoral))
                    .fixedSize(horizontal: false, vertical: true)
                    .accessibilityIdentifier("settings.sync.error")
            }
        } header: {
            Text("Sync")
                .accessibilityIdentifier("settings.sync.section")
        }
        .animation(reduceMotion ? nil : .default, value: accountSync.syncState)
    }

    @ViewBuilder
    private var statusRow: some View {
        if dynamicTypeSize.isAccessibilitySize {
            VStack(alignment: .leading, spacing: HabitoSpacing.xs) {
                Text("Status")
                    .font(.subheadline)
                    .foregroundStyle(Color(.habitoTextSecondary))
                HabitoBadge(text: statusBadgeTitle, tint: statusBadgeTint)
            }
            .frame(maxWidth: .infinity, minHeight: HabitoMetrics.minTapTarget, alignment: .leading)
            .accessibilityElement(children: .combine)
            .accessibilityIdentifier("settings.sync.status")
        } else {
            HStack(spacing: HabitoSpacing.sm) {
                Text("Status")
                    .foregroundStyle(Color(.habitoTextPrimary))
                Spacer(minLength: HabitoSpacing.sm)
                HabitoBadge(text: statusBadgeTitle, tint: statusBadgeTint)
            }
            .frame(minHeight: HabitoMetrics.minTapTarget)
            .accessibilityElement(children: .combine)
            .accessibilityIdentifier("settings.sync.status")
        }
    }

    @ViewBuilder
    private var lastSyncedRow: some View {
        if dynamicTypeSize.isAccessibilitySize {
            VStack(alignment: .leading, spacing: HabitoSpacing.xs) {
                Text("Last Synced")
                    .font(.subheadline)
                    .foregroundStyle(Color(.habitoTextSecondary))
                lastSyncedValueText
                    .font(.body)
                    .foregroundStyle(Color(.habitoTextPrimary))
            }
            .frame(maxWidth: .infinity, minHeight: HabitoMetrics.minTapTarget, alignment: .leading)
            .accessibilityElement(children: .combine)
            .accessibilityIdentifier("settings.sync.lastSynced")
        } else {
            HStack(spacing: HabitoSpacing.sm) {
                Text("Last Synced")
                    .foregroundStyle(Color(.habitoTextPrimary))
                Spacer(minLength: HabitoSpacing.sm)
                lastSyncedValueText
                    .foregroundStyle(Color(.habitoTextSecondary))
                    .multilineTextAlignment(.trailing)
            }
            .frame(minHeight: HabitoMetrics.minTapTarget)
            .accessibilityElement(children: .combine)
            .accessibilityIdentifier("settings.sync.lastSynced")
        }
    }

    @ViewBuilder
    private var lastSyncedValueText: some View {
        if let lastSyncedAt = accountSync.lastSyncedAt {
            Text(lastSyncedAt, format: .dateTime.month(.abbreviated).day().hour().minute())
        } else {
            Text("Never")
        }
    }

    @ViewBuilder
    private var pendingRow: some View {
        if dynamicTypeSize.isAccessibilitySize {
            VStack(alignment: .leading, spacing: HabitoSpacing.xs) {
                Text("Pending Changes")
                    .font(.subheadline)
                    .foregroundStyle(Color(.habitoTextSecondary))
                Text("\(accountSync.pendingCount)")
                    .font(.body)
                    .foregroundStyle(Color(.habitoTextPrimary))
            }
            .frame(maxWidth: .infinity, minHeight: HabitoMetrics.minTapTarget, alignment: .leading)
            .accessibilityElement(children: .combine)
            .accessibilityIdentifier("settings.sync.pendingCount")
        } else {
            HStack(spacing: HabitoSpacing.sm) {
                Text("Pending Changes")
                    .foregroundStyle(Color(.habitoTextPrimary))
                Spacer(minLength: HabitoSpacing.sm)
                Text("\(accountSync.pendingCount)")
                    .foregroundStyle(Color(.habitoTextSecondary))
                    .monospacedDigit()
            }
            .frame(minHeight: HabitoMetrics.minTapTarget)
            .accessibilityElement(children: .combine)
            .accessibilityIdentifier("settings.sync.pendingCount")
        }
    }
}
