import Foundation
import SwiftData
import SwiftUI

struct HabitEditorView: View {
    let route: HabitEditorRoute
    let groups: [HabitGroup]

    @Environment(\.dismiss) private var dismiss
    @Environment(\.modelContext) private var modelContext
    @Environment(\.appEnvironment) private var appEnvironment
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(RemindersCoordinator.self) private var reminders

    @State private var hasLoaded = false
    @State private var editingHabitID: UUID?
    @State private var name = ""
    @State private var kind: HabitKind = .binary
    @State private var scheduleKind: HabitScheduleKind = .daily
    @State private var selectedWeekdays: Set<Int> = [1, 2, 3, 4, 5]
    @State private var timesPerWeekText = "3"
    @State private var quantityTargetText = "1"
    @State private var quantityUnit = ""
    @State private var quantityIncrementText = "1"
    @State private var selectedGroupID: UUID?
    @State private var icon: HabitIcon = .checkmarkCircle
    @State private var color: HabitColor = .teal

    @State private var draftSteps: [DraftRoutineStep] = []
    @State private var liveSteps: [RoutineStep] = []
    @State private var stepCheckInCounts: [UUID: Int] = [:]
    @State private var newStepTitle = ""
    @State private var stepToRename: RoutineStep?

    @State private var lastUpdatedAt: Date?
    @State private var recordedCheckInCount = 0
    @State private var reminderTimes: [ReminderTime] = []
    @State private var errorMessage: String?
    @State private var errorRevision = 0
    @State private var isShowingDeleteConfirmation = false

    private var isEditing: Bool {
        if case .edit = route { true } else { false }
    }

    private var isManagingLiveSteps: Bool {
        isEditing && kind == .routine && !liveSteps.isEmpty
    }

    private var navigationTitle: String {
        isEditing ? "Edit Habit" : "New Habit"
    }

    var body: some View {
        NavigationStack {
            ScrollViewReader { proxy in
                Form {
                    if let errorMessage {
                        Section {
                            Label(errorMessage, systemImage: "exclamationmark.triangle.fill")
                                .font(.subheadline)
                                .foregroundStyle(.red)
                                .accessibilityElement(children: .combine)
                                .accessibilityIdentifier("habits.editor.error")
                        }
                        .id("habits.editor.error")
                    }

                    Section {
                        TextField("Habit name", text: $name)
                            .textInputAutocapitalization(.sentences)
                            .submitLabel(.done)
                            .frame(minHeight: HabitoMetrics.minTapTarget)
                            .accessibilityIdentifier("habits.editor.name")
                    } header: {
                        Text("Name")
                    } footer: {
                        Text("\(name.count)/\(ValidationLimits.habitNameMaxLength)")
                            .foregroundStyle(
                                name.trimmingCharacters(in: .whitespacesAndNewlines).count > ValidationLimits.habitNameMaxLength
                                    ? .red
                                    : Color(.habitoTextSecondary)
                            )
                    }

                    Section("Type") {
                        Picker("Habit type", selection: $kind) {
                            ForEach(HabitKind.allCases) { option in
                                Label(option.displayName, systemImage: option.systemImage)
                                    .tag(option)
                            }
                        }
                        .frame(minHeight: HabitoMetrics.minTapTarget)
                        .accessibilityIdentifier("habits.editor.kind")
                    }

                    if kind == .quantity {
                        Section("Quantity Target") {
                            LabeledContent("Target") {
                                TextField("1", text: $quantityTargetText)
                                    .keyboardType(.decimalPad)
                                    .multilineTextAlignment(.trailing)
                                    .frame(minHeight: HabitoMetrics.minTapTarget)
                                    .accessibilityLabel("Quantity target")
                                    .accessibilityIdentifier("habits.editor.quantityTarget")
                            }

                            LabeledContent("Unit") {
                                TextField("e.g. cups, min, pages", text: $quantityUnit)
                                    .textInputAutocapitalization(.never)
                                    .multilineTextAlignment(.trailing)
                                    .frame(minHeight: HabitoMetrics.minTapTarget)
                                    .accessibilityLabel("Quantity unit")
                                    .accessibilityIdentifier("habits.editor.quantityUnit")
                            }

                            LabeledContent("Increment") {
                                TextField("1", text: $quantityIncrementText)
                                    .keyboardType(.decimalPad)
                                    .multilineTextAlignment(.trailing)
                                    .frame(minHeight: HabitoMetrics.minTapTarget)
                                    .accessibilityLabel("Quantity increment")
                                    .accessibilityIdentifier("habits.editor.quantityIncrement")
                            }
                        }
                    }

                    if kind == .routine {
                        RoutineStepsSection(
                            isLiveMode: isManagingLiveSteps,
                            draftSteps: $draftSteps,
                            liveSteps: liveSteps,
                            stepCheckInCounts: stepCheckInCounts,
                            newStepTitle: $newStepTitle,
                            onAddStep: addStep,
                            onRequestRenameLiveStep: { stepToRename = $0 },
                            onDeleteLiveStep: deleteLiveStep,
                            onReorderLiveSteps: reorderLiveSteps,
                            onReportError: { errorMessage = $0 }
                        )
                    }

                    Section("Schedule") {
                        Picker("Frequency", selection: $scheduleKind) {
                            ForEach(HabitScheduleKind.allCases, id: \.self) { option in
                                Text(option.displayName).tag(option)
                            }
                        }
                        .pickerStyle(.segmented)
                        .frame(minHeight: HabitoMetrics.minTapTarget)
                        .accessibilityIdentifier("habits.editor.schedule")

                        if scheduleKind == .weekdays {
                            WeekdayPicker(selectedWeekdays: $selectedWeekdays, tint: color.color)
                        }

                        if scheduleKind == .timesPerWeek {
                            HStack(spacing: HabitoSpacing.sm) {
                                Text("Times per week")
                                    .font(.body)
                                Spacer(minLength: HabitoSpacing.sm)
                                TextField("3", text: $timesPerWeekText)
                                    .keyboardType(.numberPad)
                                    .multilineTextAlignment(.trailing)
                                    .frame(minWidth: HabitoMetrics.minTapTarget, maxWidth: 88, minHeight: HabitoMetrics.minTapTarget)
                                    .accessibilityLabel("Times per week")
                                    .accessibilityIdentifier("habits.editor.timesPerWeek")

                                Button("Decrease weekly target", systemImage: "minus.circle") {
                                    adjustWeeklyTarget(by: -1)
                                }
                                .labelStyle(.iconOnly)
                                .buttonStyle(.borderless)
                                .frame(minWidth: HabitoMetrics.minTapTarget, minHeight: HabitoMetrics.minTapTarget)
                                .accessibilityIdentifier("habits.editor.timesPerWeek.decrement")

                                Button("Increase weekly target", systemImage: "plus.circle") {
                                    adjustWeeklyTarget(by: 1)
                                }
                                .labelStyle(.iconOnly)
                                .buttonStyle(.borderless)
                                .frame(minWidth: HabitoMetrics.minTapTarget, minHeight: HabitoMetrics.minTapTarget)
                                .accessibilityIdentifier("habits.editor.timesPerWeek.increment")
                            }
                        }
                    }

                    Section("Group") {
                        Picker("Group", selection: $selectedGroupID) {
                            Text("Ungrouped").tag(UUID?.none)
                            ForEach(groups) { group in
                                Text(group.name).tag(UUID?.some(group.id))
                            }
                        }
                        .frame(minHeight: HabitoMetrics.minTapTarget)
                        .accessibilityIdentifier("habits.editor.group")
                    }

                    HabitRemindersSection(reminderTimes: $reminderTimes)

                    Section("Color") {
                        HabitColorPicker(selection: $color)
                    }

                    Section("Icon") {
                        HabitIconPicker(selection: $icon, tint: color.color)
                    }

                    if isEditing {
                        Section("History") {
                            LabeledContent("Recorded Check-ins", value: "\(recordedCheckInCount)")
                                .frame(minHeight: HabitoMetrics.minTapTarget)
                                .accessibilityElement(children: .combine)
                                .accessibilityIdentifier("habits.editor.checkInCount")

                            if let lastUpdatedAt {
                                LabeledContent("Last Updated") {
                                    Text(lastUpdatedAt, format: .dateTime.month(.abbreviated).day().hour().minute().second())
                                }
                                .frame(minHeight: HabitoMetrics.minTapTarget)
                                .accessibilityElement(children: .combine)
                                .accessibilityIdentifier("habits.editor.updatedAt")
                            }
                        }

                        Section {
                            Button("Delete Habit", systemImage: "trash", role: .destructive) {
                                isShowingDeleteConfirmation = true
                            }
                            .frame(maxWidth: .infinity, minHeight: HabitoMetrics.minTapTarget, alignment: .leading)
                            .accessibilityIdentifier("habits.editor.delete")
                            .confirmationDialog(
                                "Delete Habit?",
                                isPresented: $isShowingDeleteConfirmation,
                                titleVisibility: .visible
                            ) {
                                Button("Delete Habit", role: .destructive, action: deleteHabit)
                                    .accessibilityIdentifier("habits.editor.confirmDelete")
                                Button("Cancel", role: .cancel) {}
                                    .accessibilityIdentifier("habits.editor.cancelDelete")
                            } message: {
                                Text(deleteConfirmationMessage)
                            }
                        }
                    }
                }
                .onChange(of: errorRevision) {
                    guard errorMessage != nil else { return }
                    withAnimation(reduceMotion ? nil : .easeOut(duration: 0.2)) {
                        proxy.scrollTo("habits.editor.error", anchor: .top)
                    }
                }
            }
            .navigationTitle(navigationTitle)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel", action: cancel)
                        .accessibilityIdentifier("habits.editor.cancel")
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save", action: save)
                        .accessibilityIdentifier("habits.editor.save")
                }
            }
            .sheet(item: $stepToRename) { step in
                RenameStepSheet(initialTitle: step.title) { newTitle in
                    renameLiveStep(step, title: newTitle)
                }
            }
            .onAppear(perform: loadInitialStateIfNeeded)
        }
    }

    private var deleteConfirmationMessage: String {
        let displayName = name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? "this habit" : "\"\(name.trimmingCharacters(in: .whitespacesAndNewlines))\""
        if recordedCheckInCount > 0 {
            return "Deleting \(displayName) removes it and its \(recordedCheckInCount) recorded check-ins. Other habits will stay untouched."
        }
        return "Deleting \(displayName) removes it from your habits. Other habits will stay untouched."
    }

    private func makeRepository() -> HabitRepository {
        let deviceID = DeviceIdentifier.loadOrCreate(
            defaults: AppGroup.userDefaults(for: appEnvironment.appGroupID)
        )
        return HabitRepository(context: modelContext, deviceID: deviceID)
    }

    private func loadInitialStateIfNeeded() {
        guard !hasLoaded else { return }
        hasLoaded = true

        switch route {
        case .create(let groupID):
            selectedGroupID = groupID
        case .edit(let habitID):
            editingHabitID = habitID
            loadHabit(id: habitID)
        }
    }

    private func loadHabit(id: UUID) {
        var descriptor = FetchDescriptor<Habit>(
            predicate: #Predicate { $0.id == id && $0.deletedAt == nil }
        )
        descriptor.fetchLimit = 1
        guard let habit = try? modelContext.fetch(descriptor).first else {
            errorMessage = StoreError.notFound.errorDescription
            return
        }

        name = habit.name
        kind = habit.kind
        selectedGroupID = habit.groupID
        icon = HabitIcon(rawValue: habit.iconName) ?? .checkmarkCircle
        color = HabitColor(rawValue: habit.colorName) ?? .teal
        lastUpdatedAt = habit.updatedAt

        switch habit.schedule {
        case .daily:
            scheduleKind = .daily
        case .weekdays(let days):
            scheduleKind = .weekdays
            selectedWeekdays = days
        case .timesPerWeek(let count):
            scheduleKind = .timesPerWeek
            timesPerWeekText = "\(count)"
        }

        if let target = habit.quantityTarget {
            quantityTargetText = formatNumber(target)
        }
        quantityUnit = habit.quantityUnit ?? ""
        if let increment = habit.quantityIncrement {
            quantityIncrementText = formatNumber(increment)
        }

        refreshStepsAndCounts(for: id, kind: habit.kind)
        reminderTimes = reminders.reminderTimes(for: id)
    }

    private func refreshStepsAndCounts(for habitID: UUID, kind: HabitKind) {
        let stepDescriptor = FetchDescriptor<RoutineStep>(
            predicate: #Predicate { $0.habitID == habitID && $0.deletedAt == nil },
            sortBy: [SortDescriptor(\.sortOrder), SortDescriptor(\.createdAt)]
        )
        liveSteps = (try? modelContext.fetch(stepDescriptor)) ?? []

        let checkInCount = (try? modelContext.fetchCount(
            FetchDescriptor<HabitCheckIn>(
                predicate: #Predicate { $0.habitID == habitID && $0.deletedAt == nil }
            )
        )) ?? 0

        let stepCheckIns = (try? modelContext.fetch(
            FetchDescriptor<RoutineStepCheckIn>(
                predicate: #Predicate { $0.habitID == habitID && $0.deletedAt == nil }
            )
        )) ?? []

        var counts: [UUID: Int] = [:]
        for row in stepCheckIns {
            counts[row.stepID, default: 0] += 1
        }
        stepCheckInCounts = counts
        recordedCheckInCount = (kind == .routine) ? stepCheckIns.count : checkInCount
    }

    private func adjustWeeklyTarget(by delta: Int) {
        let current = Int(timesPerWeekText.trimmingCharacters(in: .whitespacesAndNewlines)) ?? 3
        let next = min(7, max(1, current + delta))
        timesPerWeekText = "\(next)"
    }

    private func cancel() {
        dismiss()
    }

    private func save() {
        do {
            let schedule = try buildSchedule()
            let quantity = try buildQuantityIfNeeded()
            let steps: [String]? = (kind == .routine && !isManagingLiveSteps)
                ? draftSteps.map(\.title)
                : nil

            let draft = HabitDraft(
                name: name,
                iconName: icon.rawValue,
                colorName: color.rawValue,
                kind: kind,
                schedule: schedule,
                quantityTarget: quantity?.target,
                quantityUnit: quantity?.unit,
                quantityIncrement: quantity?.increment,
                groupID: selectedGroupID,
                steps: steps
            )

            let repository = makeRepository()
            let savedHabitID: UUID
            switch route {
            case .create:
                savedHabitID = try repository.createHabit(draft).id
            case .edit(let habitID):
                try repository.updateHabit(id: habitID, with: draft)
                savedHabitID = habitID
            }
            let timesToSave = reminderTimes
            if !timesToSave.isEmpty || isEditing {
                Task {
                    await reminders.setReminderTimes(timesToSave, for: savedHabitID)
                }
            }
            errorMessage = nil
            dismiss()
        } catch let error as ValidationError {
            errorMessage = error.errorDescription
            errorRevision += 1
        } catch let error as StoreError {
            errorMessage = error.errorDescription
            errorRevision += 1
        } catch {
            errorMessage = StoreError.saveFailed.errorDescription
            errorRevision += 1
        }
    }

    private func buildSchedule() throws -> HabitSchedule {
        switch scheduleKind {
        case .daily:
            return .daily
        case .weekdays:
            return .weekdays(selectedWeekdays)
        case .timesPerWeek:
            let trimmed = timesPerWeekText.trimmingCharacters(in: .whitespacesAndNewlines)
            guard let value = Int(trimmed) else {
                throw ValidationError.invalidTimesPerWeek
            }
            return .timesPerWeek(value)
        }
    }

    private func buildQuantityIfNeeded() throws -> (target: Double, unit: String, increment: Double)? {
        guard kind == .quantity else { return nil }
        guard let target = parseDecimal(quantityTargetText) else {
            throw ValidationError.invalidQuantityTarget
        }
        guard let increment = parseDecimal(quantityIncrementText) else {
            throw ValidationError.invalidQuantityIncrement
        }
        return (target, quantityUnit, increment)
    }

    private func parseDecimal(_ raw: String) -> Double? {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }
        return Double(trimmed)
    }

    private func formatNumber(_ value: Double) -> String {
        value.formatted(.number.grouping(.never).precision(.fractionLength(0...4)))
    }

    // MARK: - Routine steps

    private func addStep() {
        if isManagingLiveSteps, let habitID = editingHabitID {
            let repository = makeRepository()
            do {
                try repository.addStep(habitID: habitID, title: newStepTitle)
                newStepTitle = ""
                errorMessage = nil
                refreshStepsAndCounts(for: habitID, kind: kind)
                refreshUpdatedAt(for: habitID)
            } catch let error as ValidationError {
                errorMessage = error.errorDescription
            } catch let error as StoreError {
                errorMessage = error.errorDescription
            } catch {
                errorMessage = StoreError.saveFailed.errorDescription
            }
        } else {
            do {
                let validated = try HabitValidator.validateStepTitle(newStepTitle)
                draftSteps.append(DraftRoutineStep(title: validated))
                newStepTitle = ""
                errorMessage = nil
            } catch let error as ValidationError {
                errorMessage = error.errorDescription
            } catch {
                errorMessage = StoreError.saveFailed.errorDescription
            }
        }
    }

    private func renameLiveStep(_ step: RoutineStep, title: String) -> String? {
        guard let habitID = editingHabitID else { return StoreError.notFound.errorDescription }
        let repository = makeRepository()
        do {
            try repository.updateStep(stepID: step.id, title: title)
            errorMessage = nil
            refreshStepsAndCounts(for: habitID, kind: kind)
            return nil
        } catch let error as ValidationError {
            return error.errorDescription
        } catch let error as StoreError {
            return error.errorDescription
        } catch {
            return StoreError.saveFailed.errorDescription
        }
    }

    private func deleteLiveStep(_ step: RoutineStep) {
        guard let habitID = editingHabitID else { return }
        let repository = makeRepository()
        do {
            try repository.deleteStep(stepID: step.id)
            errorMessage = nil
            refreshStepsAndCounts(for: habitID, kind: kind)
            refreshUpdatedAt(for: habitID)
        } catch let error as ValidationError {
            errorMessage = error.errorDescription
            errorRevision += 1
        } catch let error as StoreError {
            errorMessage = error.errorDescription
            errorRevision += 1
        } catch {
            errorMessage = StoreError.saveFailed.errorDescription
            errorRevision += 1
        }
    }

    private func reorderLiveSteps(_ orderedIDs: [UUID]) {
        guard let habitID = editingHabitID else { return }
        let repository = makeRepository()
        do {
            try repository.reorderSteps(habitID: habitID, orderedIDs: orderedIDs)
            errorMessage = nil
            refreshStepsAndCounts(for: habitID, kind: kind)
            refreshUpdatedAt(for: habitID)
        } catch let error as ValidationError {
            errorMessage = error.errorDescription
            errorRevision += 1
        } catch let error as StoreError {
            errorMessage = error.errorDescription
            errorRevision += 1
        } catch {
            errorMessage = StoreError.saveFailed.errorDescription
            errorRevision += 1
        }
    }

    private func refreshUpdatedAt(for habitID: UUID) {
        var descriptor = FetchDescriptor<Habit>(
            predicate: #Predicate { $0.id == habitID && $0.deletedAt == nil }
        )
        descriptor.fetchLimit = 1
        lastUpdatedAt = (try? modelContext.fetch(descriptor).first)?.updatedAt
    }

    private func deleteHabit() {
        guard let habitID = editingHabitID else { return }
        let repository = makeRepository()
        do {
            try repository.deleteHabit(id: habitID)
            Task {
                await reminders.removeReminderTimes(for: habitID)
            }
            dismiss()
        } catch let error as StoreError {
            errorMessage = error.errorDescription
        } catch {
            errorMessage = StoreError.saveFailed.errorDescription
        }
    }
}
