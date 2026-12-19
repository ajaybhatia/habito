import SwiftUI

struct InsightsView: View {
    var body: some View {
        HabitoEmptyState(
            title: "No Insights Yet",
            systemImage: "chart.bar",
            description: "Streaks and completion rates will appear here once you track habits."
        )
        .navigationTitle("Insights")
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("insights.view")
    }
}

#Preview {
    NavigationStack {
        InsightsView()
    }
}
