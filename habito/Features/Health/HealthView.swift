import SwiftData
import SwiftUI

struct HealthView: View {
    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: HabitoSpacing.lg) {
                NavigationLink {
                    DietView()
                } label: {
                    healthModuleCard(
                        title: "Diet",
                        subtitle: "Food diary, IFCT 2017 Indian foods, barcode lookup & daily goals",
                        systemImage: "fork.knife",
                        tint: HabitColor.forest.color
                    )
                }
                .buttonStyle(.plain)
                .accessibilityIdentifier("health.diet")

                NavigationLink {
                    BodyMetricsView()
                } label: {
                    healthModuleCard(
                        title: "Body Metrics",
                        subtitle: "Weight, water, sleep & mood",
                        systemImage: "figure.stand",
                        tint: HabitColor.teal.color
                    )
                }
                .buttonStyle(.plain)
                .accessibilityIdentifier("health.body")

                NavigationLink {
                    WorkoutsView()
                } label: {
                    healthModuleCard(
                        title: "Workouts",
                        subtitle: "Sessions, history & weekly summary",
                        systemImage: "figure.run",
                        tint: HabitColor.coral.color
                    )
                }
                .buttonStyle(.plain)
                .accessibilityIdentifier("health.workouts")

                NavigationLink {
                    CycleView()
                } label: {
                    healthModuleCard(
                        title: "Cycle",
                        subtitle: "Period log & cycle calendar",
                        systemImage: "calendar.circle",
                        tint: HabitColor.rose.color
                    )
                }
                .buttonStyle(.plain)
                .accessibilityIdentifier("health.cycle")

                NavigationLink {
                    MedicationsView()
                } label: {
                    healthModuleCard(
                        title: "Medications",
                        subtitle: "Schedules, doses & adherence",
                        systemImage: "pills.fill",
                        tint: HabitColor.plum.color
                    )
                }
                .buttonStyle(.plain)
                .accessibilityIdentifier("health.medications")
            }
            .padding(HabitoSpacing.lg)
        }
        .background(Color(.habitoBackground))
        .navigationTitle("Health")
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("health.view")
    }

    private func healthModuleCard(
        title: String,
        subtitle: String,
        systemImage: String,
        tint: Color
    ) -> some View {
        HStack(spacing: HabitoSpacing.md) {
            Image(systemName: systemImage)
                .font(.title3.weight(.semibold))
                .foregroundStyle(tint)
                .frame(width: HabitoMetrics.minTapTarget, height: HabitoMetrics.minTapTarget)
                .background(tint.opacity(SemanticPalette.badgeFillOpacity), in: .rect(cornerRadius: HabitoRadius.md))
                .accessibilityHidden(true)

            VStack(alignment: .leading, spacing: HabitoSpacing.xs) {
                Text(title)
                    .font(.headline)
                    .foregroundStyle(Color(.habitoTextPrimary))
                Text(subtitle)
                    .font(.subheadline)
                    .foregroundStyle(Color(.habitoTextSecondary))
                    .multilineTextAlignment(.leading)
            }

            Spacer(minLength: HabitoSpacing.sm)

            Image(systemName: "chevron.right")
                .font(.footnote.weight(.semibold))
                .foregroundStyle(Color(.habitoTextSecondary))
                .accessibilityHidden(true)
        }
        .padding(HabitoSpacing.lg)
        .frame(maxWidth: .infinity, minHeight: HabitoMetrics.minTapTarget, alignment: .leading)
        .habitoSurface()
        .contentShape(.rect)
    }
}

#Preview {
    NavigationStack {
        HealthView()
    }
    .modelContainer(for: HabitoSchemaV1.models + DietSchema.models, inMemory: true)
}
