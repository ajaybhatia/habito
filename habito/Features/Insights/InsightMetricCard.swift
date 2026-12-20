import SwiftUI

struct InsightMetricCard: View {
    let title: String
    let value: String
    let subtitle: String?
    let systemImage: String
    let tint: Color
    let accessibilityID: String

    var body: some View {
        VStack(alignment: .leading, spacing: HabitoSpacing.sm) {
            HStack(spacing: HabitoSpacing.xs) {
                Image(systemName: systemImage)
                    .accessibilityHidden(true)
                Text(title)
                    .lineLimit(2)
            }
            .font(.subheadline)
            .foregroundStyle(Color(.habitoTextSecondary))

            Text(value)
                .font(.title2.bold())
                .foregroundStyle(Color(.habitoTextPrimary))
                .monospacedDigit()
                .minimumScaleFactor(0.8)

            if let subtitle {
                Text(subtitle)
                    .font(.caption)
                    .foregroundStyle(Color(.habitoTextSecondary))
                    .monospacedDigit()
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .padding(HabitoSpacing.md)
        .background(tint.opacity(0.04), in: .rect(cornerRadius: HabitoRadius.md))
        .habitoSurface(cornerRadius: HabitoRadius.md)
        .accessibilityElement(children: .combine)
        .accessibilityLabel(title)
        .accessibilityValue(subtitle.map { "\(value), \($0)" } ?? value)
        .accessibilityIdentifier(accessibilityID)
    }
}

#Preview {
    LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible())], spacing: HabitoSpacing.md) {
        InsightMetricCard(
            title: "Current Streak",
            value: "12 days",
            subtitle: nil,
            systemImage: "flame",
            tint: HabitColor.teal.color,
            accessibilityID: "insights.detail.currentStreak"
        )
        InsightMetricCard(
            title: "30-Day Rate",
            value: "87%",
            subtitle: "26 of 30 days",
            systemImage: "calendar",
            tint: HabitColor.teal.color,
            accessibilityID: "insights.detail.rate30"
        )
    }
    .padding()
}
