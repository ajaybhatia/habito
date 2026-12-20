import Foundation
import SwiftUI

struct HabitGroupHeaderView: View {
    let group: HabitGroup
    let completedCount: Int
    let dueCount: Int
    let memberCount: Int
    let isReordering: Bool
    let canMoveUp: Bool
    let canMoveDown: Bool
    let onAddHabit: () -> Void
    let onRename: () -> Void
    let onMoveUp: () -> Void
    let onMoveDown: () -> Void
    let onDelete: () -> Void

    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    private var progressText: String {
        if memberCount == 0 {
            return "Empty"
        }
        if dueCount == 0 {
            return "0 due today"
        }
        return "\(completedCount) of \(dueCount) done"
    }

    private var progressValue: Double {
        guard dueCount > 0 else { return 0 }
        return Double(completedCount) / Double(dueCount)
    }

    var body: some View {
        Group {
            if dynamicTypeSize.isAccessibilitySize {
                VStack(alignment: .leading, spacing: HabitoSpacing.xs) {
                    headerTitle
                    HStack {
                        progressSummary
                        Spacer()
                        trailingControls
                    }
                }
            } else {
                HStack(spacing: HabitoSpacing.sm) {
                    VStack(alignment: .leading, spacing: 2) {
                        headerTitle
                        progressSummary
                    }
                    Spacer(minLength: HabitoSpacing.sm)
                    trailingControls
                }
            }
        }
        .textCase(nil)
        .frame(minHeight: HabitoMetrics.minTapTarget)
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("habits.group.header.\(group.id.uuidString)")
    }

    private var headerTitle: some View {
        Text(group.name)
            .font(.headline)
            .foregroundStyle(Color(.habitoTextPrimary))
            .accessibilityIdentifier("habits.group.name.\(group.id.uuidString)")
    }

    private var progressSummary: some View {
        HStack(spacing: HabitoSpacing.xs) {
            if dueCount > 0 {
                ProgressRing(
                    progress: progressValue,
                    tint: .accentColor,
                    lineWidth: 2.5,
                    accessibilityTitle: "\(group.name) progress"
                )
                .frame(width: 14, height: 14)
                .accessibilityHidden(true)
            }
            Text(progressText)
                .font(.caption.weight(.medium))
                .foregroundStyle(Color(.habitoTextSecondary))
                .accessibilityLabel("\(group.name): \(progressText)")
                .accessibilityIdentifier("habits.group.progress.\(group.id.uuidString)")
        }
    }

    @ViewBuilder
    private var trailingControls: some View {
        if isReordering {
            HStack(spacing: HabitoSpacing.xs) {
                Button("Move group \(group.name) up", systemImage: "arrow.up", action: onMoveUp)
                    .labelStyle(.iconOnly)
                    .buttonStyle(.borderless)
                    .frame(minWidth: HabitoMetrics.minTapTarget, minHeight: HabitoMetrics.minTapTarget)
                    .disabled(!canMoveUp)
                    .accessibilityIdentifier("habits.group.moveUp.\(group.id.uuidString)")

                Button("Move group \(group.name) down", systemImage: "arrow.down", action: onMoveDown)
                    .labelStyle(.iconOnly)
                    .buttonStyle(.borderless)
                    .frame(minWidth: HabitoMetrics.minTapTarget, minHeight: HabitoMetrics.minTapTarget)
                    .disabled(!canMoveDown)
                    .accessibilityIdentifier("habits.group.moveDown.\(group.id.uuidString)")
            }
        } else {
            Menu("Group options for \(group.name)", systemImage: "ellipsis.circle") {
                Button("Add Habit to Group", systemImage: "plus", action: onAddHabit)
                    .accessibilityIdentifier("habits.group.addHabit.\(group.id.uuidString)")
                Button("Rename Group", systemImage: "pencil", action: onRename)
                    .accessibilityIdentifier("habits.group.rename.\(group.id.uuidString)")
                if canMoveUp {
                    Button("Move Group Up", systemImage: "arrow.up", action: onMoveUp)
                        .accessibilityIdentifier("habits.group.menuMoveUp.\(group.id.uuidString)")
                }
                if canMoveDown {
                    Button("Move Group Down", systemImage: "arrow.down", action: onMoveDown)
                        .accessibilityIdentifier("habits.group.menuMoveDown.\(group.id.uuidString)")
                }
                Divider()
                Button("Delete Group", systemImage: "trash", role: .destructive, action: onDelete)
                    .accessibilityIdentifier("habits.group.delete.\(group.id.uuidString)")
            }
            .labelStyle(.iconOnly)
            .font(.body)
            .foregroundStyle(Color(.habitoTextSecondary))
            .frame(minWidth: HabitoMetrics.minTapTarget, minHeight: HabitoMetrics.minTapTarget)
            .contentShape(.rect)
            .accessibilityLabel("Options for group \(group.name)")
            .accessibilityIdentifier("habits.group.menu.\(group.id.uuidString)")
        }
    }
}
