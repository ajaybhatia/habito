import Foundation
import SwiftUI

struct WeekdayPicker: View {
    @Binding var selectedWeekdays: Set<Int>
    var tint: Color

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    private var columns: [GridItem] {
        if dynamicTypeSize.isAccessibilitySize {
            [GridItem(.adaptive(minimum: 84), spacing: HabitoSpacing.sm)]
        } else {
            Array(repeating: GridItem(.flexible(), spacing: HabitoSpacing.xs), count: 7)
        }
    }

    var body: some View {
        LazyVGrid(columns: columns, spacing: HabitoSpacing.sm) {
            ForEach(WeekdayOption.all) { day in
                let isSelected = selectedWeekdays.contains(day.isoWeekday)
                Button {
                    withAnimation(reduceMotion ? nil : .snappy(duration: 0.15)) {
                        if isSelected {
                            selectedWeekdays.remove(day.isoWeekday)
                        } else {
                            selectedWeekdays.insert(day.isoWeekday)
                        }
                    }
                } label: {
                    Text(dynamicTypeSize.isAccessibilitySize ? day.abbrevLabel : day.shortLabel)
                        .font(.subheadline.weight(isSelected ? .semibold : .regular))
                        .foregroundStyle(isSelected ? Color(.habitoAccentForeground) : Color(.habitoTextPrimary))
                        .frame(maxWidth: .infinity, minHeight: HabitoMetrics.minTapTarget)
                        .background(
                            isSelected ? tint : Color(.habitoBackground),
                            in: .rect(cornerRadius: HabitoRadius.sm)
                        )
                        .overlay {
                            RoundedRectangle(cornerRadius: HabitoRadius.sm)
                                .strokeBorder(isSelected ? tint : Color.secondary.opacity(0.35), lineWidth: isSelected ? 2 : 1)
                        }
                        .contentShape(.rect)
                }
                .buttonStyle(.plain)
                .accessibilityLabel(day.fullName)
                .accessibilityValue(isSelected ? "Selected" : "Not selected")
                .accessibilityAddTraits(isSelected ? .isSelected : [])
                .accessibilityIdentifier("habits.editor.weekday.\(day.isoWeekday)")
            }
        }
        .padding(.vertical, HabitoSpacing.xs)
    }
}
