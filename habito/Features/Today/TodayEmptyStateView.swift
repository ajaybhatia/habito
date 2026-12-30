import SwiftUI

struct TodayEmptyStateView: View {
    let onSelectTemplate: (StarterTemplate) -> Void

    @ScaledMetric(relativeTo: .body) private var iconSize: CGFloat = 36
    private var cappedIconSize: CGFloat { min(iconSize, 56) }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: HabitoSpacing.xl) {
                ContentUnavailableView {
                    Label("No Habits Yet", systemImage: "checkmark.circle")
                } description: {
                    Text("Create a habit or start in one tap with a template below.")
                } actions: {
                    NavigationLink(value: TodayRoute.habits) {
                        Text("Add Habit")
                            .frame(minHeight: HabitoMetrics.minTapTarget)
                            .padding(.horizontal, HabitoSpacing.sm)
                    }
                    .buttonStyle(.borderedProminent)
                    .accessibilityIdentifier("today.empty.addHabit")
                }
                .padding(.top, HabitoSpacing.lg)

                VStack(alignment: .leading, spacing: HabitoSpacing.md) {
                    Text("Starter Templates")
                        .font(.headline)
                        .foregroundStyle(Color(.habitoTextPrimary))
                        .padding(.horizontal, HabitoSpacing.xs)

                    VStack(spacing: HabitoSpacing.sm) {
                        ForEach(StarterTemplate.all) { template in
                            templateButton(for: template)
                        }
                    }
                }
            }
            .padding(HabitoSpacing.lg)
            .accessibilityElement(children: .contain)
            .accessibilityIdentifier("today.empty")
        }
        .background(Color(.habitoBackground))
    }

    private func templateButton(for template: StarterTemplate) -> some View {
        let tint = (HabitColor(rawValue: template.draft.colorName) ?? .teal).color

        return Button {
            onSelectTemplate(template)
        } label: {
            HStack(spacing: HabitoSpacing.md) {
                Image(systemName: template.draft.iconName)
                    .font(.body)
                    .foregroundStyle(tint)
                    .frame(width: cappedIconSize, height: cappedIconSize)
                    .background(
                        tint.opacity(SemanticPalette.badgeFillOpacity),
                        in: .rect(cornerRadius: HabitoRadius.sm)
                    )
                    .accessibilityHidden(true)

                VStack(alignment: .leading, spacing: 2) {
                    Text(template.title)
                        .font(.body.weight(.medium))
                        .foregroundStyle(Color(.habitoTextPrimary))
                        .multilineTextAlignment(.leading)

                    Text(template.subtitle)
                        .font(.subheadline)
                        .foregroundStyle(Color(.habitoTextSecondary))
                        .multilineTextAlignment(.leading)
                }

                Spacer(minLength: HabitoSpacing.sm)

                Image(systemName: "plus.circle.fill")
                    .font(.title3)
                    .foregroundStyle(tint)
                    .accessibilityHidden(true)
            }
            .padding(HabitoSpacing.md)
            .frame(maxWidth: .infinity, minHeight: HabitoMetrics.minTapTarget, alignment: .leading)
            .habitoSurface(cornerRadius: HabitoRadius.md)
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .accessibilityLabel("Add \(template.title)")
        .accessibilityValue(template.subtitle)
        .accessibilityIdentifier(template.accessibilityIdentifier)
    }
}

#Preview {
    NavigationStack {
        TodayEmptyStateView(onSelectTemplate: { _ in })
            .navigationTitle("Today")
    }
}
