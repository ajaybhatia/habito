import SwiftUI

struct SignedOutBanner: View {
    let onSignIn: () -> Void
    let onDismiss: () -> Void

    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        Group {
            if dynamicTypeSize.isAccessibilitySize {
                VStack(alignment: .leading, spacing: HabitoSpacing.sm) {
                    messageContent
                    actionControls
                }
            } else {
                HStack(spacing: HabitoSpacing.md) {
                    messageContent
                    Spacer(minLength: HabitoSpacing.sm)
                    actionControls
                }
            }
        }
        .padding(.horizontal, HabitoSpacing.md)
        .padding(.vertical, HabitoSpacing.sm)
        .frame(maxWidth: .infinity, alignment: .leading)
        .habitoSurface(cornerRadius: HabitoRadius.md)
        .transition(reduceMotion ? .opacity : .move(edge: .top).combined(with: .opacity))
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("banner.signedOut")
    }

    private var messageContent: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text("Not signed in")
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(Color(.habitoTextPrimary))
            Text("Sign in to sync your habits across devices.")
                .font(.caption)
                .foregroundStyle(Color(.habitoTextSecondary))
        }
    }

    private var actionControls: some View {
        HStack(spacing: HabitoSpacing.xs) {
            Button(action: onSignIn) {
                Text("Sign In")
                    .font(.subheadline.weight(.semibold))
                    .padding(.horizontal, HabitoSpacing.sm)
                    .frame(minHeight: HabitoMetrics.minTapTarget)
                    .contentShape(.rect)
            }
            .buttonStyle(.borderedProminent)
            .accessibilityIdentifier("banner.signedOut.signIn")

            Button(action: onDismiss) {
                Image(systemName: "xmark")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(Color(.habitoTextSecondary))
                    .frame(minWidth: HabitoMetrics.minTapTarget, minHeight: HabitoMetrics.minTapTarget)
                    .contentShape(.rect)
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Dismiss signed out banner")
            .accessibilityIdentifier("banner.signedOut.dismiss")
        }
    }
}

#Preview {
    SignedOutBanner(onSignIn: {}, onDismiss: {})
        .padding()
}
