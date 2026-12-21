import SwiftUI

private enum PrivacyCoverCopy {
    static var appName: String {
        let info = Bundle.main.infoDictionary
        return (info?["CFBundleDisplayName"] as? String)
            ?? (info?["CFBundleName"] as? String)
            ?? "Habito"
    }
}

struct PrivacyLockCoverView: View {
    @Environment(AppLockController.self) private var appLock
    @State private var isUnlocking = false

    var body: some View {
        ZStack {
            Color(.habitoBackground)
                .ignoresSafeArea()

            ScrollView {
                VStack(spacing: HabitoSpacing.xl) {
                    Spacer(minLength: HabitoSpacing.lg)

                    VStack(spacing: HabitoSpacing.md) {
                        Image(systemName: "lock.fill")
                            .font(.system(size: 44, weight: .semibold))
                            .foregroundStyle(.tint)
                            .accessibilityHidden(true)

                        Text(PrivacyCoverCopy.appName)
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
                        .frame(maxWidth: .infinity, minHeight: HabitoMetrics.minTapTarget)
                    }
                    .buttonStyle(.borderedProminent)
                    .padding(.horizontal, HabitoSpacing.lg)
                    .disabled(isUnlocking)
                    .accessibilityIdentifier("privacy.lock.unlock")

                    Spacer(minLength: HabitoSpacing.lg)
                }
                .frame(maxWidth: .infinity)
                .padding(HabitoSpacing.lg)
            }
            .scrollBounceBehavior(.basedOnSize)
        }
        .accessibilityElement(children: .contain)
        .accessibilityAddTraits(.isModal)
        .accessibilityIdentifier("privacy.lock.view")
    }
}

struct AppSwitcherCoverView: View {
    var body: some View {
        ZStack {
            Color(.habitoBackground)
                .ignoresSafeArea()

            VStack(spacing: HabitoSpacing.md) {
                Image(systemName: "lock.shield.fill")
                    .font(.system(size: 48, weight: .semibold))
                    .foregroundStyle(.tint)
                    .accessibilityHidden(true)

                Text(PrivacyCoverCopy.appName)
                    .font(.title.weight(.bold))
                    .foregroundStyle(Color(.habitoTextPrimary))
            }
            .padding(HabitoSpacing.lg)
        }
        .accessibilityElement(children: .combine)
        .accessibilityLabel(PrivacyCoverCopy.appName)
        .accessibilityAddTraits(.isModal)
        .accessibilityIdentifier("privacy.switcher.cover")
    }
}
