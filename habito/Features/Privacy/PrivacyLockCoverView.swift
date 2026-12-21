import SwiftUI

struct PrivacyLockCoverView: View {
    @Environment(AppLockController.self) private var appLock
    @State private var isUnlocking = false

    private var appName: String {
        let info = Bundle.main.infoDictionary
        return (info?["CFBundleDisplayName"] as? String)
            ?? (info?["CFBundleName"] as? String)
            ?? "Habito"
    }

    var body: some View {
        ZStack {
            Color(.habitoBackground)
                .ignoresSafeArea()

            VStack(spacing: HabitoSpacing.xl) {
                Spacer(minLength: HabitoSpacing.lg)

                VStack(spacing: HabitoSpacing.md) {
                    Image(systemName: "lock.fill")
                        .font(.system(size: 44, weight: .semibold))
                        .foregroundStyle(.tint)
                        .accessibilityHidden(true)

                    Text(appName)
                        .font(.largeTitle.weight(.bold))
                        .foregroundStyle(Color(.habitoTextPrimary))
                        .multilineTextAlignment(.center)

                    Text("Locked to protect your privacy.")
                        .font(.subheadline)
                        .foregroundStyle(Color(.habitoTextSecondary))
                        .multilineTextAlignment(.center)
                }

                if let errorMessage = appLock.lastAuthError, !errorMessage.isEmpty {
                    Text(errorMessage)
                        .font(.footnote)
                        .foregroundStyle(Color(.habitCoral))
                        .multilineTextAlignment(.center)
                        .fixedSize(horizontal: false, vertical: true)
                        .padding(.horizontal, HabitoSpacing.lg)
                        .accessibilityIdentifier("privacy.lock.error")
                }

                Button {
                    guard !isUnlocking else { return }
                    isUnlocking = true
                    Task {
                        _ = await appLock.unlock()
                        isUnlocking = false
                    }
                } label: {
                    HStack(spacing: HabitoSpacing.sm) {
                        if isUnlocking {
                            ProgressView()
                                .controlSize(.small)
                                .accessibilityHidden(true)
                        } else {
                            Image(systemName: "faceid")
                                .accessibilityHidden(true)
                        }
                        Text(isUnlocking ? "Unlocking…" : "Unlock")
                            .font(.headline)
                    }
                    .frame(maxWidth: 260, minHeight: HabitoMetrics.minTapTarget)
                }
                .buttonStyle(.borderedProminent)
                .disabled(isUnlocking)
                .accessibilityIdentifier("privacy.lock.unlock")

                Spacer(minLength: HabitoSpacing.lg)
            }
            .padding(HabitoSpacing.lg)
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("privacy.lock.view")
    }
}

struct AppSwitcherCoverView: View {
    private var appName: String {
        let info = Bundle.main.infoDictionary
        return (info?["CFBundleDisplayName"] as? String)
            ?? (info?["CFBundleName"] as? String)
            ?? "Habito"
    }

    var body: some View {
        ZStack {
            Color(.habitoBackground)
                .ignoresSafeArea()

            VStack(spacing: HabitoSpacing.md) {
                Image(systemName: "lock.shield.fill")
                    .font(.system(size: 48, weight: .semibold))
                    .foregroundStyle(.tint)
                    .accessibilityHidden(true)

                Text(appName)
                    .font(.title.weight(.bold))
                    .foregroundStyle(Color(.habitoTextPrimary))
            }
            .padding(HabitoSpacing.lg)
        }
        .accessibilityElement(children: .combine)
        .accessibilityLabel(appName)
        .accessibilityIdentifier("privacy.switcher.cover")
    }
}
