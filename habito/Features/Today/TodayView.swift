import SwiftUI

struct TodayView: View {
    var body: some View {
        HabitoEmptyState(
            title: "No Habits Yet",
            systemImage: "checkmark.circle",
            description: "Habits and daily check-ins will appear here."
        )
        .navigationTitle("Today")
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("today.view")
    }
}

#Preview {
    NavigationStack {
        TodayView()
    }
}
