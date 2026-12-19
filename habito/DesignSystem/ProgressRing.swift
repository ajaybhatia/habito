import SwiftUI

struct ProgressRing: View {
    let progress: Double
    var tint: Color = .accentColor
    var lineWidth: CGFloat = 6
    var accessibilityTitle: String = "Progress"

    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private var clampedProgress: Double {
        progress.isFinite ? min(max(progress, 0), 1) : 0
    }

    var body: some View {
        ZStack {
            Circle()
                .stroke(tint.opacity(0.2), lineWidth: lineWidth)
            Circle()
                .trim(from: 0, to: clampedProgress)
                .stroke(
                    tint,
                    style: StrokeStyle(lineWidth: lineWidth, lineCap: .round)
                )
                .rotationEffect(.degrees(-90))
                .animation(reduceMotion ? nil : .easeInOut(duration: 0.25), value: clampedProgress)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(accessibilityTitle)
        .accessibilityValue("\(Int((clampedProgress * 100).rounded())) percent")
    }
}

#Preview {
    HStack(spacing: HabitoSpacing.xl) {
        ProgressRing(progress: 0.0)
            .frame(width: 48, height: 48)
        ProgressRing(progress: 0.65, tint: HabitColor.forest.color)
            .frame(width: 48, height: 48)
        ProgressRing(progress: 1.0, tint: HabitColor.coral.color)
            .frame(width: 48, height: 48)
    }
    .padding()
}
