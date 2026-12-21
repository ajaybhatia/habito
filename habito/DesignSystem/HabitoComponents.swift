import SwiftUI

struct HabitoCheckButton: View {
    let isChecked: Bool
    let title: String
    var tint: Color = .accentColor
    let accessibilityID: String
    let action: () -> Void

    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        Button(action: action) {
            Image(systemName: isChecked ? "checkmark.circle.fill" : "circle")
                .font(.title2)
                .foregroundStyle(isChecked ? tint : Color(.habitoTextSecondary))
                .symbolEffect(.bounce, options: .nonRepeating, value: reduceMotion ? false : isChecked)
                .frame(minWidth: HabitoMetrics.minTapTarget, minHeight: HabitoMetrics.minTapTarget)
                .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .accessibilityLabel(title)
        .accessibilityValue(isChecked ? "Completed" : "Not completed")
        .accessibilityIdentifier(accessibilityID)
    }
}

struct HabitoBadge: View {
    let text: String
    var tint: Color = .accentColor

    var body: some View {
        Text(text)
            .font(.caption.weight(.medium))
            .foregroundStyle(tint)
            .padding(.horizontal, HabitoSpacing.sm)
            .padding(.vertical, HabitoSpacing.xs)
            .background(tint.opacity(SemanticPalette.badgeFillOpacity), in: .capsule)
    }
}

struct HabitoRow<Leading: View, Trailing: View>: View {
    let title: String
    var subtitle: String? = nil
    let accessibilityID: String
    @ViewBuilder let leading: () -> Leading
    @ViewBuilder let trailing: () -> Trailing

    var body: some View {
        HStack(spacing: HabitoSpacing.md) {
            leading()
            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                    .font(.body)
                    .foregroundStyle(Color(.habitoTextPrimary))
                if let subtitle, !subtitle.isEmpty {
                    Text(subtitle)
                        .font(.subheadline)
                        .foregroundStyle(Color(.habitoTextSecondary))
                }
            }
            Spacer(minLength: HabitoSpacing.sm)
            trailing()
        }
        .frame(minHeight: HabitoMetrics.minTapTarget)
        .contentShape(.rect)
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier(accessibilityID)
    }
}

struct HabitoEmptyState: View {
    let title: String
    let systemImage: String
    let description: String
    var actionTitle: String? = nil
    var actionIdentifier: String? = nil
    var action: (() -> Void)? = nil

    var body: some View {
        ContentUnavailableView {
            Label(title, systemImage: systemImage)
        } description: {
            Text(description)
        } actions: {
            if let actionTitle, let action {
                Button(action: action) {
                    Text(actionTitle)
                        .frame(minHeight: HabitoMetrics.minTapTarget)
                        .padding(.horizontal, HabitoSpacing.sm)
                }
                .buttonStyle(.borderedProminent)
                .accessibilityIdentifier(actionIdentifier ?? "empty.action")
            }
        }
    }
}
