import Foundation
import SwiftUI

struct HabitIconPicker: View {
    @Binding var selection: HabitIcon
    var tint: Color

    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private let columns = [
        GridItem(.adaptive(minimum: HabitoMetrics.minTapTarget + 4), spacing: HabitoSpacing.sm)
    ]

    var body: some View {
        LazyVGrid(columns: columns, spacing: HabitoSpacing.sm) {
            ForEach(HabitIcon.allCases) { icon in
                let isSelected = selection == icon
                Button {
                    withAnimation(reduceMotion ? nil : .snappy(duration: 0.15)) {
                        selection = icon
                    }
                } label: {
                    Image(systemName: icon.rawValue)
                        .font(.title3)
                        .foregroundStyle(isSelected ? tint : Color(.habitoTextPrimary))
                        .frame(
                            maxWidth: .infinity,
                            minHeight: HabitoMetrics.minTapTarget
                        )
                        .background(
                            isSelected ? tint.opacity(0.16) : Color(.habitoBackground),
                            in: .rect(cornerRadius: HabitoRadius.sm)
                        )
                        .overlay {
                            RoundedRectangle(cornerRadius: HabitoRadius.sm)
                                .strokeBorder(isSelected ? tint : Color.clear, lineWidth: 2)
                        }
                        .contentShape(.rect)
                }
                .buttonStyle(.plain)
                .accessibilityLabel(icon.accessibilityName)
                .accessibilityAddTraits(isSelected ? .isSelected : [])
                .accessibilityIdentifier("habits.editor.icon.\(icon.rawValue)")
            }
        }
        .padding(.vertical, HabitoSpacing.xs)
    }
}
