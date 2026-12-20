import Foundation
import SwiftUI

struct DraftRoutineStep: Identifiable, Equatable {
    let id: UUID
    var title: String

    init(id: UUID = UUID(), title: String) {
        self.id = id
        self.title = title
    }
}

struct RoutineStepsSection: View {
    let isLiveMode: Bool
    @Binding var draftSteps: [DraftRoutineStep]
    let liveSteps: [RoutineStep]
    let stepCheckInCounts: [UUID: Int]
    @Binding var newStepTitle: String
    let onAddStep: () -> Void
    let onRequestRenameLiveStep: (RoutineStep) -> Void
    let onDeleteLiveStep: (RoutineStep) -> Void
    let onReorderLiveSteps: ([UUID]) -> Void
    let onReportError: (String?) -> Void

    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        Section {
            if isLiveMode {
                liveStepRows
            } else {
                draftStepRows
            }

            HStack(spacing: HabitoSpacing.sm) {
                TextField("New step", text: $newStepTitle)
                    .submitLabel(.done)
                    .onSubmit(onAddStep)
                    .frame(minHeight: HabitoMetrics.minTapTarget)
                    .accessibilityIdentifier("habits.editor.step.newTitle")

                Button("Add Step", systemImage: "plus.circle.fill", action: onAddStep)
                    .labelStyle(.iconOnly)
                    .font(.title2)
                    .buttonStyle(.borderless)
                    .frame(minWidth: HabitoMetrics.minTapTarget, minHeight: HabitoMetrics.minTapTarget)
                    .accessibilityLabel("Add step")
                    .accessibilityIdentifier("habits.editor.step.add")
            }
        } header: {
            Text("Steps")
        } footer: {
            if isLiveMode {
                Text("Step changes save immediately and preserve history for remaining steps.")
            } else {
                Text("Add at least one step in the order you want to complete it.")
            }
        }
    }

    @ViewBuilder
    private var liveStepRows: some View {
        ForEach(Array(liveSteps.enumerated()), id: \.element.id) { index, step in
            let count = stepCheckInCounts[step.id] ?? 0
            HStack(spacing: HabitoSpacing.xs) {
                Button {
                    onRequestRenameLiveStep(step)
                } label: {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(step.title)
                            .font(.body)
                            .foregroundStyle(Color(.habitoTextPrimary))
                        if count > 0 {
                            Text(count == 1 ? "1 check-in" : "\(count) check-ins")
                                .font(.caption)
                                .foregroundStyle(Color(.habitoTextSecondary))
                        }
                    }
                    .frame(maxWidth: .infinity, minHeight: HabitoMetrics.minTapTarget, alignment: .leading)
                    .contentShape(.rect)
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Step \(index + 1): \(step.title)")
                .accessibilityHint("Tap to rename")
                .accessibilityIdentifier("habits.editor.step.rename.\(index)")

                Button("Move step \(index + 1) up", systemImage: "arrow.up") {
                    moveLiveStep(step.id, offset: -1)
                }
                .labelStyle(.iconOnly)
                .buttonStyle(.borderless)
                .frame(minWidth: HabitoMetrics.minTapTarget, minHeight: HabitoMetrics.minTapTarget)
                .disabled(index == 0)
                .accessibilityIdentifier("habits.editor.step.moveUp.\(index)")

                Button("Move step \(index + 1) down", systemImage: "arrow.down") {
                    moveLiveStep(step.id, offset: 1)
                }
                .labelStyle(.iconOnly)
                .buttonStyle(.borderless)
                .frame(minWidth: HabitoMetrics.minTapTarget, minHeight: HabitoMetrics.minTapTarget)
                .disabled(index == liveSteps.count - 1)
                .accessibilityIdentifier("habits.editor.step.moveDown.\(index)")

                Button("Delete step \(step.title)", systemImage: "trash", role: .destructive) {
                    onDeleteLiveStep(step)
                }
                .labelStyle(.iconOnly)
                .buttonStyle(.borderless)
                .frame(minWidth: HabitoMetrics.minTapTarget, minHeight: HabitoMetrics.minTapTarget)
                .accessibilityIdentifier("habits.editor.step.delete.\(index)")
            }
            .accessibilityElement(children: .contain)
        }
        .onMove { source, destination in
            let ids = liveSteps.map(\.id)
            let reordered = HabitsOrdering.movedIDs(allIDs: ids, sectionIDs: ids, from: source, to: destination)
            onReorderLiveSteps(reordered)
        }
    }

    @ViewBuilder
    private var draftStepRows: some View {
        ForEach(Array($draftSteps.enumerated()), id: \.element.id) { index, $step in
            HStack(spacing: HabitoSpacing.xs) {
                TextField("Step title", text: $step.title)
                    .frame(minHeight: HabitoMetrics.minTapTarget)
                    .accessibilityLabel("Step \(index + 1) title")
                    .accessibilityIdentifier("habits.editor.step.title.\(index)")

                Button("Move step \(index + 1) up", systemImage: "arrow.up") {
                    moveDraftStep(index: index, offset: -1)
                }
                .labelStyle(.iconOnly)
                .buttonStyle(.borderless)
                .frame(minWidth: HabitoMetrics.minTapTarget, minHeight: HabitoMetrics.minTapTarget)
                .disabled(index == 0)
                .accessibilityIdentifier("habits.editor.step.moveUp.\(index)")

                Button("Move step \(index + 1) down", systemImage: "arrow.down") {
                    moveDraftStep(index: index, offset: 1)
                }
                .labelStyle(.iconOnly)
                .buttonStyle(.borderless)
                .frame(minWidth: HabitoMetrics.minTapTarget, minHeight: HabitoMetrics.minTapTarget)
                .disabled(index == draftSteps.count - 1)
                .accessibilityIdentifier("habits.editor.step.moveDown.\(index)")

                Button("Delete step \(index + 1)", systemImage: "trash", role: .destructive) {
                    deleteDraftStep(at: index)
                }
                .labelStyle(.iconOnly)
                .buttonStyle(.borderless)
                .frame(minWidth: HabitoMetrics.minTapTarget, minHeight: HabitoMetrics.minTapTarget)
                .accessibilityIdentifier("habits.editor.step.delete.\(index)")
            }
            .accessibilityElement(children: .contain)
        }
        .onMove { source, destination in
            draftSteps.move(fromOffsets: source, toOffset: destination)
        }
    }

    private func moveLiveStep(_ id: UUID, offset: Int) {
        let ids = liveSteps.map(\.id)
        guard let reordered = HabitsOrdering.swappedIDs(allIDs: ids, sectionIDs: ids, id: id, offset: offset) else {
            return
        }
        withAnimation(reduceMotion ? nil : .snappy(duration: 0.2)) {
            onReorderLiveSteps(reordered)
        }
    }

    private func moveDraftStep(index: Int, offset: Int) {
        let target = index + offset
        guard draftSteps.indices.contains(index), draftSteps.indices.contains(target) else { return }
        withAnimation(reduceMotion ? nil : .snappy(duration: 0.2)) {
            draftSteps.swapAt(index, target)
        }
        onReportError(nil)
    }

    private func deleteDraftStep(at index: Int) {
        guard draftSteps.indices.contains(index) else { return }
        withAnimation(reduceMotion ? nil : .snappy(duration: 0.2)) {
            _ = draftSteps.remove(at: index)
        }
        onReportError(nil)
    }
}
