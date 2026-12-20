import Foundation
import SwiftUI

struct HabitColorPicker: View {
    @Binding var selection: HabitColor

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @ScaledMetric(relativeTo: .caption) private var swatchSize: CGFloat = 34
    @ScaledMetric(relativeTo: .caption) private var ringSize: CGFloat = 42

    private var columns: [GridItem] {
        [GridItem(.adaptive(minimum: max(HabitoMetrics.minTapTarget + 4, ringSize + 6)), spacing: HabitoSpacing.sm)]
    }

    var body: some View {
        LazyVGrid(columns: columns, spacing: HabitoSpacing.sm) {
            ForEach(HabitColor.allCases) { habitColor in
                let isSelected = selection == habitColor
                Button {
                    withAnimation(reduceMotion ? nil : .snappy(duration: 0.15)) {
                        selection = habitColor
                    }
                } label: {
                    ZStack {
                        Circle()
                            .fill(habitColor.color)
                            .frame(width: swatchSize, height: swatchSize)
                        if isSelected {
                            Image(systemName: "checkmark")
                                .font(.caption.weight(.bold))
                                .foregroundStyle(Color(.habitoAccentForeground))
                                .accessibilityHidden(true)
                        }
                    }
                    .frame(
                        maxWidth: .infinity,
                        minHeight: max(HabitoMetrics.minTapTarget, ringSize)
                    )
                    .overlay {
                        if isSelected {
                            Circle()
                                .strokeBorder(habitColor.color, lineWidth: 2)
                                .frame(width: ringSize, height: ringSize)
                        }
                    }
                    .contentShape(.rect)
                }
                .buttonStyle(.plain)
                .accessibilityLabel(habitColor.displayName)
                .accessibilityAddTraits(isSelected ? .isSelected : [])
                .accessibilityIdentifier("habits.editor.color.\(habitColor.rawValue)")
            }
        }
        .padding(.vertical, HabitoSpacing.xs)
    }
}
