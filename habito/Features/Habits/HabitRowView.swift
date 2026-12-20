import Foundation
import SwiftUI

struct HabitRowView: View {
    let habit: Habit
    let stepCount: Int
    let isReordering: Bool
    let canMoveUp: Bool
    let canMoveDown: Bool
    let onTap: () -> Void
    let onMoveUp: () -> Void
    let onMoveDown: () -> Void

    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    @ScaledMetric(relativeTo: .body) private var iconSize: CGFloat = 36

    private var tint: Color {
        HabitColor(rawValue: habit.colorName)?.color ?? .accentColor
    }

    private var subtitle: String {
        var parts: [String] = [habit.kind.displayName, habit.schedule.summaryText]
        switch habit.kind {
        case .quantity:
            if let target = habit.quantityTarget, let unit = habit.quantityUnit, !unit.isEmpty {
                let formatted = target.formatted(.number.precision(.fractionLength(0...2)))
                parts[0] = "\(formatted) \(unit)"
            }
        case .routine:
            parts[0] = stepCount == 1 ? "Routine · 1 step" : "Routine · \(stepCount) steps"
        case .binary, .quit:
            break
        }
        return parts.joined(separator: " · ")
    }

    var body: some View {
        HStack(spacing: HabitoSpacing.md) {
            Button(action: onTap) {
                rowContent
                    .frame(maxWidth: .infinity, minHeight: HabitoMetrics.minTapTarget, alignment: .leading)
                    .contentShape(.rect)
            }
            .buttonStyle(.plain)
            .accessibilityLabel("\(habit.name), \(subtitle)")
            .accessibilityHint("Opens habit editor")
            .accessibilityIdentifier("habits.row.\(habit.id.uuidString)")

            if isReordering {
                HStack(spacing: HabitoSpacing.xs) {
                    Button("Move \(habit.name) up", systemImage: "arrow.up", action: onMoveUp)
                        .labelStyle(.iconOnly)
                        .buttonStyle(.borderless)
                        .frame(minWidth: HabitoMetrics.minTapTarget, minHeight: HabitoMetrics.minTapTarget)
                        .disabled(!canMoveUp)
                        .accessibilityIdentifier("habits.row.moveUp.\(habit.id.uuidString)")

                    Button("Move \(habit.name) down", systemImage: "arrow.down", action: onMoveDown)
                        .labelStyle(.iconOnly)
                        .buttonStyle(.borderless)
                        .frame(minWidth: HabitoMetrics.minTapTarget, minHeight: HabitoMetrics.minTapTarget)
                        .disabled(!canMoveDown)
                        .accessibilityIdentifier("habits.row.moveDown.\(habit.id.uuidString)")
                }
            }
        }
        .accessibilityElement(children: .contain)
    }

    private var rowContent: some View {
        Group {
            if dynamicTypeSize.isAccessibilitySize {
                VStack(alignment: .leading, spacing: HabitoSpacing.xs) {
                    iconBadge
                    textStack
                }
                .padding(.vertical, HabitoSpacing.xs)
            } else {
                HStack(spacing: HabitoSpacing.md) {
                    iconBadge
                    textStack
                    Spacer(minLength: HabitoSpacing.sm)
                    if !isReordering {
                        Image(systemName: "chevron.right")
                            .font(.footnote.weight(.semibold))
                            .foregroundStyle(.tertiary)
                            .accessibilityHidden(true)
                    }
                }
            }
        }
    }

    private var iconBadge: some View {
        Image(systemName: habit.iconName)
            .font(.body.weight(.semibold))
            .foregroundStyle(tint)
            .frame(width: iconSize, height: iconSize)
            .background(tint.opacity(0.14), in: .rect(cornerRadius: HabitoRadius.sm))
            .accessibilityHidden(true)
    }

    private var textStack: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(habit.name)
                .font(.body.weight(.medium))
                .foregroundStyle(Color(.habitoTextPrimary))
            Text(subtitle)
                .font(.subheadline)
                .foregroundStyle(Color(.habitoTextSecondary))
        }
    }
}
