import Foundation
import SwiftUI

struct HabitColorPicker: View {
    @Binding var selection: HabitColor

    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private let columns = [
        GridItem(.adaptive(minimum: HabitoMetrics.minTapTarget + 4), spacing: HabitoSpacing.sm)
    ]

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
                            .frame(width: 34, height: 34)
                        if isSelected {
                            Image(systemName: "checkmark")
                                .font(.caption.weight(.bold))
                                .foregroundStyle(Color(.habitoAccentForeground))
                                .accessibilityHidden(true)
                        }
                    }
                    .frame(
                        maxWidth: .infinity,
                        minHeight: HabitoMetrics.minTapTarget
                    )
                    .overlay {
                        if isSelected {
                            Circle()
                                .strokeBorder(habitColor.color, lineWidth: 2)
                                .frame(width: 42, height: 42)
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
