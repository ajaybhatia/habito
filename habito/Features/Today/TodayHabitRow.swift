import Foundation
import SwiftUI

struct TodayHabitRow: View {
    let habit: HabitSnapshot
    let steps: [StepSnapshot]
    let checkIn: CheckInSnapshot?
    let doneStepIDs: Set<UUID>
    let isCompletedOnDay: Bool
    let weeklyProgress: (completed: Int, target: Int, met: Bool)?
    let isFuture: Bool
    let isToday: Bool
    let onToggleBinary: () -> Void
    let onAddQuantity: (Double) -> Void
    let onOpenQuantitySheet: () -> Void
    let onLogQuit: (QuitState) -> Void
    let onToggleStep: (UUID) -> Void
    let onOpenNoteSheet: () -> Void

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    @ScaledMetric(relativeTo: .body) private var iconSize: CGFloat = 36
    private var cappedIconSize: CGFloat { min(iconSize, 56) }
    @State private var isExpanded = true

    private var habitID: String {
        habit.id.uuidString.lowercased()
    }

    private var tint: Color {
        (habit.color ?? .teal).color
    }

    private var isDoneForWeek: Bool {
        (weeklyProgress?.met ?? false) && !isCompletedOnDay && currentQuitState != .slipped
    }

    private var isVisuallyDone: Bool {
        isCompletedOnDay || (weeklyProgress?.met ?? false)
    }

    private var currentQuantity: Double {
        checkIn?.value ?? 0
    }

    private var currentQuitState: QuitState? {
        guard habit.kind == .quit, let state = checkIn?.state else { return nil }
        return QuitState(rawValue: state.rawValue)
    }

    private var noteText: String? {
        guard let note = checkIn?.note, !note.isEmpty else { return nil }
        return note
    }

    private var canEditNote: Bool {
        !isFuture && habit.kind != .routine && checkIn != nil
    }

    var body: some View {
        VStack(alignment: .leading, spacing: HabitoSpacing.sm) {
            switch habit.kind {
            case .binary:
                binaryRow
            case .quantity:
                quantityRow
            case .quit:
                quitRow
            case .routine:
                routineRow
            }

            if let noteText {
                Label {
                    Text(noteText)
                        .font(.subheadline)
                        .foregroundStyle(Color(.habitoTextSecondary))
                        .fixedSize(horizontal: false, vertical: true)
                } icon: {
                    Image(systemName: "note.text")
                        .font(.caption)
                        .foregroundStyle(Color(.habitoTextSecondary))
                        .accessibilityHidden(true)
                }
                .padding(.horizontal, HabitoSpacing.xs)
                .accessibilityIdentifier("today.note.text.\(habitID)")
            }

            if canEditNote {
                noteButton
            }
        }
        .padding(.vertical, HabitoSpacing.xs)
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("today.row.\(habitID)")
    }

    // MARK: - Binary

    private var binaryRow: some View {
        let stateLabel = isCompletedOnDay ? "Done" : (isDoneForWeek ? "Done for week" : "Not done")
        let actionHint = isCompletedOnDay ? "Marks as not done" : "Marks as done"

        return HStack(spacing: HabitoSpacing.md) {
            Button(action: onToggleBinary) {
                Image(systemName: isVisuallyDone ? "checkmark.circle.fill" : "circle")
                    .font(.title2)
                    .foregroundStyle(isVisuallyDone ? tint : Color(.habitoTextSecondary))
                    .symbolEffect(
                        .bounce,
                        options: .nonRepeating,
                        value: reduceMotion ? false : isVisuallyDone
                    )
                    .frame(minWidth: HabitoMetrics.minTapTarget, minHeight: HabitoMetrics.minTapTarget)
                    .contentShape(.rect)
            }
            .buttonStyle(.borderless)
            .disabled(isFuture)
            .accessibilityLabel(habit.name)
            .accessibilityValue(stateLabel)
            .accessibilityHint(actionHint)
            .accessibilityIdentifier("today.binary.\(habitID)")

            habitTitleBlock
            Spacer(minLength: 0)
        }
    }

    // MARK: - Quantity

    private var quantityRow: some View {
        let unit = habit.quantityUnit ?? ""
        let target = habit.quantityTarget ?? 0
        let increment = habit.quantityIncrement ?? 1
        let summary = TodayFormatting.quantitySummary(
            value: currentQuantity,
            target: target > 0 ? target : nil,
            unit: unit
        )
        let fraction = target > 0 ? min(max(currentQuantity / target, 0), 1) : 0
        let isDisabledAdd = isFuture
        let isDisabledSubtract = isFuture || currentQuantity <= 0

        return VStack(alignment: .leading, spacing: HabitoSpacing.sm) {
            HStack(spacing: HabitoSpacing.md) {
                iconBadge
                habitTitleBlock
                Spacer(minLength: HabitoSpacing.xs)
                if isVisuallyDone {
                    Image(systemName: "checkmark.circle.fill")
                        .font(.title3)
                        .foregroundStyle(tint)
                        .accessibilityLabel(isCompletedOnDay ? "Target reached" : "Done for week")
                }
            }

            if target > 0 {
                ProgressView(value: fraction)
                    .tint(tint)
                    .animation(reduceMotion ? nil : .easeInOut(duration: 0.2), value: fraction)
                    .accessibilityHidden(true)
            }

            Group {
                if dynamicTypeSize.isAccessibilitySize {
                    VStack(alignment: .leading, spacing: HabitoSpacing.sm) {
                        quantityValueLabel(summary: summary)
                        quantityControls(
                            unit: unit,
                            increment: increment,
                            disableSubtract: isDisabledSubtract,
                            disableAdd: isDisabledAdd
                        )
                    }
                } else {
                    HStack(spacing: HabitoSpacing.sm) {
                        quantityValueLabel(summary: summary)
                        Spacer(minLength: HabitoSpacing.xs)
                        quantityControls(
                            unit: unit,
                            increment: increment,
                            disableSubtract: isDisabledSubtract,
                            disableAdd: isDisabledAdd
                        )
                    }
                }
            }
        }
    }

    private func quantityValueLabel(summary: String) -> some View {
        Text(summary)
            .font(.subheadline.weight(.medium))
            .foregroundStyle(isVisuallyDone ? tint : Color(.habitoTextSecondary))
            .monospacedDigit()
            .accessibilityLabel("\(habit.name) total")
            .accessibilityValue(summary)
            .accessibilityIdentifier("today.quantity.value.\(habitID)")
    }

    private func quantityControls(
        unit: String,
        increment: Double,
        disableSubtract: Bool,
        disableAdd: Bool
    ) -> some View {
        let formattedStep = TodayFormatting.quantityNumber(increment)
        let unitSuffix = unit.isEmpty ? "" : " \(unit)"
        let currentText = "\(TodayFormatting.quantityNumber(currentQuantity))\(unitSuffix)"
        let nextAfterSubtract = "\(TodayFormatting.quantityNumber(max(0, currentQuantity - increment)))\(unitSuffix)"
        let nextAfterAdd = "\(TodayFormatting.quantityNumber(currentQuantity + increment))\(unitSuffix)"

        return HStack(spacing: HabitoSpacing.xs) {
            Button {
                onAddQuantity(-increment)
            } label: {
                Image(systemName: "minus.circle")
                    .font(.title3)
                    .frame(minWidth: HabitoMetrics.minTapTarget, minHeight: HabitoMetrics.minTapTarget)
                    .contentShape(.rect)
            }
            .buttonStyle(.borderless)
            .tint(Color(.habitoTextSecondary))
            .disabled(disableSubtract)
            .accessibilityLabel("Decrease \(habit.name) by \(formattedStep)\(unitSuffix)")
            .accessibilityValue(currentText)
            .accessibilityHint("Sets total to \(nextAfterSubtract)")
            .accessibilityIdentifier("today.quantity.subtract.\(habitID)")

            Button {
                onAddQuantity(increment)
            } label: {
                Image(systemName: "plus.circle.fill")
                    .font(.title3)
                    .frame(minWidth: HabitoMetrics.minTapTarget, minHeight: HabitoMetrics.minTapTarget)
                    .contentShape(.rect)
            }
            .buttonStyle(.borderless)
            .tint(tint)
            .disabled(disableAdd)
            .accessibilityLabel("Increase \(habit.name) by \(formattedStep)\(unitSuffix)")
            .accessibilityValue(currentText)
            .accessibilityHint("Sets total to \(nextAfterAdd)")
            .accessibilityIdentifier("today.quantity.add.\(habitID)")

            Button(action: onOpenQuantitySheet) {
                Label("Set", systemImage: "slider.horizontal.3")
                    .font(.subheadline.weight(.medium))
                    .labelStyle(.iconOnly)
                    .frame(minWidth: HabitoMetrics.minTapTarget, minHeight: HabitoMetrics.minTapTarget)
                    .contentShape(.rect)
            }
            .buttonStyle(.borderless)
            .tint(tint)
            .disabled(isFuture)
            .accessibilityLabel("Set exact total for \(habit.name)")
            .accessibilityValue(currentText)
            .accessibilityHint("Opens exact quantity entry")
            .accessibilityIdentifier("today.quantity.exact.\(habitID)")
        }
    }

    // MARK: - Quit

    private var quitRow: some View {
        let quitState = currentQuitState
        let isClean = quitState == .clean
        let isSlipped = quitState == .slipped
        let dayPhrase = isToday ? "today" : "this day"
        let currentStateText = switch quitState {
        case .clean: "Clean"
        case .slipped: "Slipped"
        case .none: isDoneForWeek ? "Done for week" : "Not logged"
        }

        return VStack(alignment: .leading, spacing: HabitoSpacing.sm) {
            HStack(spacing: HabitoSpacing.md) {
                iconBadge
                habitTitleBlock
                Spacer(minLength: HabitoSpacing.xs)
                if isClean {
                    Image(systemName: "checkmark.shield.fill")
                        .font(.title3)
                        .foregroundStyle(Color(.habitForest))
                        .accessibilityHidden(true)
                } else if isSlipped {
                    Image(systemName: "exclamationmark.triangle.fill")
                        .font(.title3)
                        .foregroundStyle(Color(.habitCoral))
                        .accessibilityHidden(true)
                } else if isDoneForWeek {
                    Image(systemName: "checkmark.shield.fill")
                        .font(.title3)
                        .foregroundStyle(Color(.habitForest))
                        .accessibilityHidden(true)
                }
            }

            let cleanButton = Button {
                onLogQuit(.clean)
            } label: {
                Label("Clean", systemImage: isClean ? "checkmark.shield.fill" : "checkmark.shield")
                    .font(.subheadline.weight(.semibold))
                    .padding(.horizontal, HabitoSpacing.sm)
                    .padding(.vertical, HabitoSpacing.sm)
                    .frame(maxWidth: .infinity, minHeight: HabitoMetrics.minTapTarget)
                    .foregroundStyle(isClean ? Color(.habitoAccentForeground) : Color(.habitForest))
                    .background(
                        isClean ? Color(.habitForest) : Color(.habitForest).opacity(SemanticPalette.badgeFillOpacity),
                        in: .rect(cornerRadius: HabitoRadius.sm)
                    )
                    .overlay {
                        RoundedRectangle(cornerRadius: HabitoRadius.sm)
                            .strokeBorder(Color(.habitForest), lineWidth: isClean ? 0 : 1)
                    }
                    .contentShape(.rect)
            }
            .buttonStyle(.borderless)
            .disabled(isFuture)
            .accessibilityLabel("\(habit.name), Clean")
            .accessibilityValue(currentStateText)
            .accessibilityHint("Marks \(dayPhrase) as clean")
            .accessibilityAddTraits(isClean ? .isSelected : [])
            .accessibilityIdentifier("today.quit.clean.\(habitID)")

            let slipButton = Button {
                onLogQuit(.slipped)
            } label: {
                Label("Slip", systemImage: isSlipped ? "exclamationmark.triangle.fill" : "exclamationmark.triangle")
                    .font(.subheadline.weight(.semibold))
                    .padding(.horizontal, HabitoSpacing.sm)
                    .padding(.vertical, HabitoSpacing.sm)
                    .frame(maxWidth: .infinity, minHeight: HabitoMetrics.minTapTarget)
                    .foregroundStyle(isSlipped ? Color(.habitoAccentForeground) : Color(.habitCoral))
                    .background(
                        isSlipped ? Color(.habitCoral) : Color(.habitCoral).opacity(SemanticPalette.badgeFillOpacity),
                        in: .rect(cornerRadius: HabitoRadius.sm)
                    )
                    .overlay {
                        RoundedRectangle(cornerRadius: HabitoRadius.sm)
                            .strokeBorder(Color(.habitCoral), lineWidth: isSlipped ? 0 : 1)
                    }
                    .contentShape(.rect)
            }
            .buttonStyle(.borderless)
            .disabled(isFuture)
            .accessibilityLabel("\(habit.name), Slip")
            .accessibilityValue(currentStateText)
            .accessibilityHint("Logs a slip for \(dayPhrase)")
            .accessibilityAddTraits(isSlipped ? .isSelected : [])
            .accessibilityIdentifier("today.quit.slip.\(habitID)")

            if dynamicTypeSize.isAccessibilitySize {
                VStack(spacing: HabitoSpacing.sm) {
                    cleanButton
                    slipButton
                }
            } else {
                HStack(spacing: HabitoSpacing.sm) {
                    cleanButton
                    slipButton
                }
            }
        }
    }

    // MARK: - Routine

    private var routineRow: some View {
        let totalCount = steps.count
        let completedCount = steps.reduce(0) { count, step in
            count + (doneStepIDs.contains(step.id) ? 1 : 0)
        }
        let progressText = "\(completedCount) of \(totalCount) steps"

        return VStack(alignment: .leading, spacing: HabitoSpacing.xs) {
            Button {
                if reduceMotion {
                    isExpanded.toggle()
                } else {
                    withAnimation(.easeInOut(duration: 0.2)) {
                        isExpanded.toggle()
                    }
                }
            } label: {
                HStack(spacing: HabitoSpacing.md) {
                    iconBadge

                    VStack(alignment: .leading, spacing: 2) {
                        HStack(spacing: HabitoSpacing.xs) {
                            Text(habit.name)
                                .font(.body)
                                .foregroundStyle(Color(.habitoTextPrimary))
                                .multilineTextAlignment(.leading)

                            if isCompletedOnDay {
                                Image(systemName: "checkmark.circle.fill")
                                    .font(.subheadline)
                                    .foregroundStyle(tint)
                                    .accessibilityHidden(true)
                            }
                        }

                        Text(progressText)
                            .font(.subheadline)
                            .foregroundStyle(isCompletedOnDay ? tint : Color(.habitoTextSecondary))
                            .monospacedDigit()
                            .accessibilityIdentifier("today.routine.progress.\(habitID)")

                        if let weeklyProgress {
                            weeklyBadge(weeklyProgress)
                        }
                    }

                    Spacer(minLength: HabitoSpacing.xs)

                    Image(systemName: isExpanded ? "chevron.up" : "chevron.down")
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(Color(.habitoTextSecondary))
                        .accessibilityHidden(true)
                }
                .frame(minHeight: HabitoMetrics.minTapTarget)
                .contentShape(.rect)
            }
            .buttonStyle(.borderless)
            .accessibilityLabel(habit.name)
            .accessibilityValue(
                isCompletedOnDay
                    ? "Completed, \(progressText)"
                    : (isDoneForWeek ? "Done for week, \(progressText)" : progressText)
            )
            .accessibilityHint(isExpanded ? "Collapses steps" : "Expands steps")
            .accessibilityIdentifier("today.routine.expand.\(habitID)")

            if isExpanded {
                VStack(alignment: .leading, spacing: 0) {
                    ForEach(steps) { step in
                        let stepDone = doneStepIDs.contains(step.id)
                        let stepID = step.id.uuidString.lowercased()
                        Button {
                            onToggleStep(step.id)
                        } label: {
                            HStack(spacing: HabitoSpacing.md) {
                                Image(systemName: stepDone ? "checkmark.circle.fill" : "circle")
                                    .font(.title3)
                                    .foregroundStyle(stepDone ? tint : Color(.habitoTextSecondary))
                                    .accessibilityHidden(true)

                                Text(step.title)
                                    .font(.body)
                                    .foregroundStyle(
                                        stepDone ? Color(.habitoTextSecondary) : Color(.habitoTextPrimary)
                                    )
                                    .strikethrough(stepDone)
                                    .multilineTextAlignment(.leading)

                                Spacer(minLength: 0)
                            }
                            .padding(.leading, HabitoSpacing.xl)
                            .frame(minHeight: HabitoMetrics.minTapTarget)
                            .contentShape(.rect)
                        }
                        .buttonStyle(.borderless)
                        .disabled(isFuture)
                        .accessibilityLabel("\(habit.name), \(step.title)")
                        .accessibilityValue(stepDone ? "Completed" : "Not completed")
                        .accessibilityHint(stepDone ? "Marks step incomplete" : "Marks step complete")
                        .accessibilityIdentifier("today.routine.step.\(stepID)")
                    }
                }
            }
        }
    }

    // MARK: - Shared subviews

    private var iconBadge: some View {
        Image(systemName: habit.iconName)
            .font(.body)
            .foregroundStyle(tint)
            .frame(width: cappedIconSize, height: cappedIconSize)
            .background(
                tint.opacity(SemanticPalette.badgeFillOpacity),
                in: .rect(cornerRadius: HabitoRadius.sm)
            )
            .accessibilityHidden(true)
    }

    private var habitTitleBlock: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(habit.name)
                .font(.body)
                .foregroundStyle(Color(.habitoTextPrimary))
                .multilineTextAlignment(.leading)

            if let weeklyProgress {
                weeklyBadge(weeklyProgress)
            }
        }
    }

    private func weeklyBadge(_ progress: (completed: Int, target: Int, met: Bool)) -> some View {
        HabitoBadge(
            text: TodayFormatting.weeklyStatus(
                completed: progress.completed,
                target: progress.target,
                targetMet: progress.met
            ),
            tint: progress.met ? tint : Color(.habitoTextSecondary)
        )
        .accessibilityIdentifier("today.weekly.\(habitID)")
    }

    private var noteButton: some View {
        let hasNote = noteText != nil
        return Button(action: onOpenNoteSheet) {
            Label(hasNote ? "Edit note" : "Add note", systemImage: hasNote ? "square.and.pencil" : "note.text.badge.plus")
                .font(.subheadline)
                .frame(minHeight: HabitoMetrics.minTapTarget, alignment: .leading)
                .contentShape(.rect)
        }
        .buttonStyle(.borderless)
        .tint(Color(.habitoTextSecondary))
        .accessibilityLabel(hasNote ? "Edit note for \(habit.name)" : "Add note for \(habit.name)")
        .accessibilityValue(noteText ?? "")
        .accessibilityIdentifier("today.note.button.\(habitID)")
    }
}
