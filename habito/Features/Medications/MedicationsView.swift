import SwiftData
import SwiftUI
import UIKit

struct MedicationsView: View {
    @Environment(\.modelContext) private var modelContext
    @Environment(\.appEnvironment) private var appEnvironment
    @Environment(\.scenePhase) private var scenePhase
    @Environment(RemindersCoordinator.self) private var reminders
    @Environment(\.openURL) private var openURL

    @Query(
        filter: #Predicate<Medication> { $0.deletedAt == nil },
        sort: \Medication.createdAt,
        order: .forward
    )
    private var medications: [Medication]

    @State private var today = DayKey.dayKey(for: Date(), calendar: DayKey.isoCalendar())
    @State private var selectedDay = DayKey.dayKey(for: Date(), calendar: DayKey.isoCalendar())
    @State private var dueItems: [DueDoseItem] = []
    @State private var overall7: MedicationAdherenceSummary?
    @State private var overall30: MedicationAdherenceSummary?
    @State private var perMedicationAdherence: [UUID: (d7: MedicationAdherenceSummary, d30: MedicationAdherenceSummary)] = [:]
    @State private var sheetRoute: SheetRoute?
    @State private var medicationPendingDelete: Medication?
    @State private var errorMessage: String?

    init() {}

    private var calendar: Calendar { DayKey.isoCalendar() }

    private var deviceID: String {
        DeviceIdentifier.loadOrCreate(defaults: AppGroup.userDefaults(for: appEnvironment.appGroupID))
    }

    private var service: MedicationService {
        MedicationService(context: modelContext, deviceID: deviceID, calendarProvider: { calendar })
    }

    private var mutations: MedicationMutationCoordinator {
        MedicationMutationCoordinator(service: service) {
            Task { await reminders.reconcile() }
        }
    }

    private var canGoToNextDay: Bool {
        selectedDay < today
    }

    private var activeMedications: [Medication] {
        medications.filter(\.isActive)
    }

    private var pausedMedications: [Medication] {
        medications.filter { !$0.isActive }
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: HabitoSpacing.lg) {
                if reminders.authorizationStatus == .denied {
                    remindersDeniedBanner
                }
                dueDosesSection
                adherenceSummaryCard
                medicationsSection
            }
            .padding(HabitoSpacing.lg)
        }
        .background(Color(.habitoBackground))
        .navigationTitle("Medications")
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Button {
                    sheetRoute = .editor(nil)
                } label: {
                    Label("Add Medication", systemImage: "plus")
                        .frame(minWidth: HabitoMetrics.minTapTarget, minHeight: HabitoMetrics.minTapTarget)
                }
                .accessibilityIdentifier("medications.addButton")
            }
        }
        .onAppear {
            refreshAll()
        }
        .task {
            await reminders.refreshAuthorizationStatus()
            if reminders.authorizationStatus == .notDetermined, medications.contains(where: \.isActive) {
                _ = await reminders.requestAuthorizationIfNeeded()
                await reminders.reconcile()
            }
        }
        .onChange(of: scenePhase) { _, phase in
            if phase == .active {
                refreshToday()
                refreshAll()
            }
        }
        .onChange(of: selectedDay) { _, _ in
            refreshDueDoses()
        }
        .onChange(of: medications.count) { _, _ in
            refreshAll()
        }
        .onReceive(NotificationCenter.default.publisher(for: .NSCalendarDayChanged)) { _ in
            refreshToday()
            refreshAll()
        }
        .sheet(item: $sheetRoute) { route in
            switch route {
            case .editor(let medicationID):
                MedicationEditorSheet(medicationID: medicationID, deviceID: deviceID)
                    .onDisappear {
                        refreshAll()
                    }
            case .skip(let item):
                SkipDoseSheet(item: item, deviceID: deviceID)
                    .onDisappear {
                        refreshAll()
                    }
            }
        }
        .alert("Delete Medication?", isPresented: deleteAlertBinding) {
            Button("Delete", role: .destructive) {
                confirmDelete()
            }
            Button("Cancel", role: .cancel) {
                medicationPendingDelete = nil
            }
        } message: {
            if let medicationPendingDelete {
                Text("Delete \(medicationPendingDelete.name)? This will also remove its dose history.")
            }
        }
        .alert(
            "Medication Action Failed",
            isPresented: Binding(
                get: { errorMessage != nil },
                set: { if !$0 { errorMessage = nil } }
            )
        ) {
            Button("OK", role: .cancel) { errorMessage = nil }
        } message: {
            Text(errorMessage ?? "")
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("medications.view")
    }

    private var deleteAlertBinding: Binding<Bool> {
        Binding(
            get: { medicationPendingDelete != nil },
            set: { if !$0 { medicationPendingDelete = nil } }
        )
    }

    // MARK: - Due Doses

    private var remindersDeniedBanner: some View {
        VStack(alignment: .leading, spacing: HabitoSpacing.sm) {
            Label {
                Text("Notifications are turned off for Habito. Enable them in Settings to receive medication reminders.")
                    .font(.footnote)
                    .foregroundStyle(Color(.habitoTextPrimary))
                    .fixedSize(horizontal: false, vertical: true)
            } icon: {
                Image(systemName: "bell.slash.fill")
                    .foregroundStyle(Color(.habitAmber))
                    .accessibilityHidden(true)
            }
            .accessibilityIdentifier("medications.reminders.permissionBanner")

            Button("Open Settings") {
                guard let url = URL(string: UIApplication.openSettingsURLString) else { return }
                openURL(url)
            }
            .font(.subheadline.weight(.semibold))
            .frame(minHeight: HabitoMetrics.minTapTarget, alignment: .leading)
            .accessibilityIdentifier("medications.reminders.openSettings")
        }
        .padding(HabitoSpacing.lg)
        .frame(maxWidth: .infinity, alignment: .leading)
        .habitoSurface()
    }

    private var dueDosesSection: some View {
        VStack(alignment: .leading, spacing: HabitoSpacing.md) {
            HStack(spacing: HabitoSpacing.sm) {
                Button {
                    selectedDay = selectedDay.addingDays(-1, calendar: calendar)
                } label: {
                    Image(systemName: "chevron.left")
                        .font(.body.weight(.semibold))
                        .frame(width: HabitoMetrics.minTapTarget, height: HabitoMetrics.minTapTarget)
                        .contentShape(.rect)
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Previous day")
                .accessibilityIdentifier("medications.date.prev")

                Spacer()

                VStack(spacing: 2) {
                    Text("Due Doses")
                        .font(.headline)
                        .foregroundStyle(Color(.habitoTextPrimary))
                    Text(dayLabel(for: selectedDay))
                        .font(.caption)
                        .foregroundStyle(Color(.habitoTextSecondary))
                }

                Spacer()

                Button {
                    guard canGoToNextDay else { return }
                    let next = selectedDay.addingDays(1, calendar: calendar)
                    if next <= today {
                        selectedDay = next
                    }
                } label: {
                    Image(systemName: "chevron.right")
                        .font(.body.weight(.semibold))
                        .foregroundStyle(canGoToNextDay ? Color.accentColor : Color(.habitoTextSecondary).opacity(0.4))
                        .frame(width: HabitoMetrics.minTapTarget, height: HabitoMetrics.minTapTarget)
                        .contentShape(.rect)
                }
                .buttonStyle(.plain)
                .disabled(!canGoToNextDay)
                .accessibilityLabel("Next day")
                .accessibilityIdentifier("medications.date.next")
            }

            if dueItems.isEmpty {
                Text("No doses scheduled for this day.")
                    .font(.subheadline)
                    .foregroundStyle(Color(.habitoTextSecondary))
                    .padding(.vertical, HabitoSpacing.xs)
            } else {
                VStack(spacing: 0) {
                    ForEach(Array(dueItems.enumerated()), id: \.element.id) { index, item in
                        dueDoseRow(item)
                        if index < dueItems.count - 1 {
                            Divider()
                                .padding(.vertical, HabitoSpacing.xs)
                        }
                    }
                }
                .accessibilityElement(children: .contain)
                .accessibilityIdentifier("medications.due.list")
            }
        }
        .padding(HabitoSpacing.lg)
        .frame(maxWidth: .infinity, alignment: .leading)
        .habitoSurface()
    }

    private func dueDoseRow(_ item: DueDoseItem) -> some View {
        let isFutureDose = selectedDay == today &&
            MedicationValidator.occurrenceDate(dayKey: item.dayKey, timeMinutes: item.timeMinutes, calendar: calendar) > Date()

        return HStack(alignment: .center, spacing: HabitoSpacing.sm) {
            VStack(alignment: .leading, spacing: 4) {
                Text(item.medication.name)
                    .font(.body.weight(.medium))
                    .foregroundStyle(Color(.habitoTextPrimary))
                    .privacySensitive()
                Text("\(MedicationTimeFormatting.string(minutes: item.timeMinutes, calendar: calendar)) • \(formatDoseAmount(item.medication))")
                    .font(.caption)
                    .foregroundStyle(Color(.habitoTextSecondary))
                    .privacySensitive()
                HStack(spacing: HabitoSpacing.xs) {
                    statusBadge(for: item.status)
                    if item.status == .skipped, let reason = item.dose?.reason {
                        Text(reason.displayName)
                            .font(.caption2)
                            .foregroundStyle(Color(.habitoTextSecondary))
                    }
                }
            }

            Spacer(minLength: HabitoSpacing.sm)

            HStack(spacing: HabitoSpacing.xs) {
                Button {
                    markTaken(item)
                } label: {
                    Text("Taken")
                        .font(.subheadline.weight(.semibold))
                        .frame(minWidth: 64, minHeight: HabitoMetrics.minTapTarget)
                        .padding(.horizontal, HabitoSpacing.sm)
                }
                .buttonStyle(.borderedProminent)
                .tint(item.status == .taken ? HabitColor.forest.color : .accentColor)
                .disabled(isFutureDose)
                .accessibilityLabel("Mark \(item.medication.name) taken")
                .accessibilityIdentifier("medications.dose.taken.\(item.id)")

                Button {
                    sheetRoute = .skip(item)
                } label: {
                    Text("Skip")
                        .font(.subheadline.weight(.medium))
                        .frame(minWidth: 56, minHeight: HabitoMetrics.minTapTarget)
                        .padding(.horizontal, HabitoSpacing.sm)
                }
                .buttonStyle(.bordered)
                .disabled(isFutureDose)
                .accessibilityLabel("Skip \(item.medication.name)")
                .accessibilityIdentifier("medications.dose.skip.\(item.id)")
            }
        }
        .padding(.vertical, HabitoSpacing.xs)
    }

    private func statusBadge(for status: MedicationDoseStatus) -> some View {
        let (text, tint): (String, Color) = switch status {
        case .due: ("Due", HabitColor.amber.color)
        case .taken: ("Taken", HabitColor.forest.color)
        case .skipped: ("Skipped", HabitColor.slate.color)
        }
        return HabitoBadge(text: text, tint: tint)
    }

    // MARK: - Adherence Summary

    private var adherenceSummaryCard: some View {
        VStack(alignment: .leading, spacing: HabitoSpacing.md) {
            Text("Adherence")
                .font(.headline)
                .foregroundStyle(Color(.habitoTextPrimary))

            HStack(spacing: HabitoSpacing.lg) {
                adherenceMetric(title: "7 days", summary: overall7)
                adherenceMetric(title: "30 days", summary: overall30)
            }

            Text("Based on doses due up to now.")
                .font(.caption)
                .foregroundStyle(Color(.habitoTextSecondary))
        }
        .padding(HabitoSpacing.lg)
        .frame(maxWidth: .infinity, alignment: .leading)
        .habitoSurface()
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("medications.adherence.card")
    }

    private func adherenceMetric(title: String, summary: MedicationAdherenceSummary?) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(rateText(summary))
                .font(.system(.title2, design: .rounded).weight(.bold).monospacedDigit())
                .foregroundStyle(Color(.habitoTextPrimary))
            Text(title)
                .font(.caption)
                .foregroundStyle(Color(.habitoTextSecondary))
            if let summary, summary.due > 0 {
                Text("\(summary.taken)/\(summary.due) taken")
                    .font(.caption2)
                    .foregroundStyle(Color(.habitoTextSecondary))
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    // MARK: - Medications List

    private var medicationsSection: some View {
        VStack(alignment: .leading, spacing: HabitoSpacing.md) {
            Text("Your Medications")
                .font(.headline)
                .foregroundStyle(Color(.habitoTextPrimary))

            if medications.isEmpty {
                HabitoEmptyState(
                    title: "No Medications",
                    systemImage: "pills",
                    description: "Add a medication to track doses and adherence.",
                    actionTitle: "Add Medication",
                    actionIdentifier: "medications.empty.add",
                    action: { sheetRoute = .editor(nil) }
                )
                .padding(.vertical, HabitoSpacing.sm)
                .habitoSurface()
            } else {
                VStack(alignment: .leading, spacing: HabitoSpacing.md) {
                    if !activeMedications.isEmpty {
                        medicationGroup(title: "Active", items: activeMedications)
                    }
                    if !pausedMedications.isEmpty {
                        if !activeMedications.isEmpty {
                            Divider()
                        }
                        medicationGroup(title: "Paused", items: pausedMedications)
                    }
                }
                .padding(HabitoSpacing.lg)
                .frame(maxWidth: .infinity, alignment: .leading)
                .habitoSurface()
                .accessibilityElement(children: .contain)
                .accessibilityIdentifier("medications.list")
            }
        }
    }

    private func medicationGroup(title: String, items: [Medication]) -> some View {
        VStack(alignment: .leading, spacing: HabitoSpacing.sm) {
            Text(title)
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(Color(.habitoTextSecondary))

            VStack(spacing: 0) {
                ForEach(Array(items.enumerated()), id: \.element.id) { index, medication in
                    medicationRow(medication)
                    if index < items.count - 1 {
                        Divider()
                            .padding(.vertical, HabitoSpacing.xs)
                    }
                }
            }
        }
    }

    private func medicationRow(_ medication: Medication) -> some View {
        HStack(alignment: .center, spacing: HabitoSpacing.sm) {
            Button {
                sheetRoute = .editor(medication.id)
            } label: {
                VStack(alignment: .leading, spacing: 4) {
                    HStack(spacing: HabitoSpacing.xs) {
                        Text(medication.name)
                            .font(.body.weight(.medium))
                            .foregroundStyle(Color(.habitoTextPrimary))
                            .privacySensitive()
                        if !medication.isActive {
                            HabitoBadge(text: "Paused", tint: HabitColor.slate.color)
                        }
                    }

                    Text("\(formatDoseAmount(medication.snapshot)) • \(scheduleSummary(medication.snapshot))")
                        .font(.caption)
                        .foregroundStyle(Color(.habitoTextSecondary))
                        .privacySensitive()

                    Text(timesSummary(medication.timeMinutes))
                        .font(.caption)
                        .foregroundStyle(Color(.habitoTextSecondary))

                    if let adherence = perMedicationAdherence[medication.id] {
                        Text("Adherence 7d \(rateText(adherence.d7)) • 30d \(rateText(adherence.d30))")
                            .font(.caption2.monospacedDigit())
                            .foregroundStyle(Color(.habitoTextSecondary))
                    }
                }
                .frame(maxWidth: .infinity, minHeight: HabitoMetrics.minTapTarget, alignment: .leading)
                .contentShape(.rect)
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Edit \(medication.name)")
            .accessibilityHint("Opens editor")
            .accessibilityIdentifier("medications.row.\(medication.id.uuidString)")

            VStack(spacing: HabitoSpacing.xs) {
                Button(medication.isActive ? "Pause" : "Resume") {
                    toggleActive(medication)
                }
                .font(.subheadline.weight(.medium))
                .frame(minWidth: 72, minHeight: HabitoMetrics.minTapTarget)
                .buttonStyle(.bordered)
                .accessibilityLabel(medication.isActive ? "Pause \(medication.name)" : "Resume \(medication.name)")
                .accessibilityIdentifier("medications.row.toggle.\(medication.id.uuidString)")

                Button(role: .destructive) {
                    medicationPendingDelete = medication
                } label: {
                    Image(systemName: "trash")
                        .font(.subheadline)
                        .foregroundStyle(Color(.habitoTextSecondary))
                        .frame(minWidth: HabitoMetrics.minTapTarget, minHeight: HabitoMetrics.minTapTarget)
                        .contentShape(.rect)
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Delete \(medication.name)")
                .accessibilityIdentifier("medications.row.delete.\(medication.id.uuidString)")
            }
        }
        .padding(.vertical, HabitoSpacing.xs)
    }

    // MARK: - Actions

    private func refreshToday() {
        let latest = DayKey.dayKey(for: Date(), calendar: calendar)
        if latest != today {
            today = latest
            if selectedDay > today {
                selectedDay = today
            }
        }
    }

    private func refreshAll() {
        refreshDueDoses()
        refreshAdherence()
    }

    private func refreshDueDoses() {
        do {
            dueItems = try service.dueDoses(on: selectedDay)
        } catch let error as LocalizedError {
            errorMessage = error.errorDescription ?? StoreError.saveFailed.errorDescription
        } catch {
            errorMessage = StoreError.saveFailed.errorDescription
        }
    }

    private func refreshAdherence() {
        do {
            overall7 = try service.adherence(days: 7)
            overall30 = try service.adherence(days: 30)
            var map: [UUID: (d7: MedicationAdherenceSummary, d30: MedicationAdherenceSummary)] = [:]
            for medication in medications {
                let d7 = try service.adherence(days: 7, medicationID: medication.id)
                let d30 = try service.adherence(days: 30, medicationID: medication.id)
                map[medication.id] = (d7, d30)
            }
            perMedicationAdherence = map
        } catch let error as LocalizedError {
            errorMessage = error.errorDescription ?? StoreError.saveFailed.errorDescription
        } catch {
            errorMessage = StoreError.saveFailed.errorDescription
        }
    }

    private func markTaken(_ item: DueDoseItem) {
        do {
            try mutations.logDose(
                medicationID: item.medication.id,
                dayKey: item.dayKey,
                timeMinutes: item.timeMinutes,
                state: .taken,
                reason: nil,
                note: nil
            )
            refreshAll()
        } catch let error as LocalizedError {
            errorMessage = error.errorDescription ?? StoreError.saveFailed.errorDescription
        } catch {
            errorMessage = StoreError.saveFailed.errorDescription
        }
    }

    private func toggleActive(_ medication: Medication) {
        do {
            if medication.isActive {
                try mutations.pauseMedication(id: medication.id)
            } else {
                try mutations.resumeMedication(id: medication.id)
            }
            refreshAll()
        } catch let error as LocalizedError {
            errorMessage = error.errorDescription ?? StoreError.saveFailed.errorDescription
        } catch {
            errorMessage = StoreError.saveFailed.errorDescription
        }
    }

    private func confirmDelete() {
        guard let medicationPendingDelete else { return }
        let target = medicationPendingDelete
        self.medicationPendingDelete = nil
        do {
            try mutations.deleteMedication(id: target.id)
            refreshAll()
        } catch let error as LocalizedError {
            errorMessage = error.errorDescription ?? StoreError.saveFailed.errorDescription
        } catch {
            errorMessage = StoreError.saveFailed.errorDescription
        }
    }

    // MARK: - Formatting

    private func dayLabel(for day: DayKey) -> String {
        let date = day.date(calendar: calendar)
        if day == today {
            return "Today, \(date.formatted(.dateTime.month(.abbreviated).day()))"
        }
        return date.formatted(.dateTime.weekday(.wide).month(.abbreviated).day())
    }

    private func formatDoseAmount(_ medication: MedicationSnapshot) -> String {
        let amount: String
        if medication.doseAmount.rounded() == medication.doseAmount {
            amount = String(format: "%.0f", medication.doseAmount)
        } else {
            amount = medication.doseAmount.formatted(.number.precision(.fractionLength(0...2)))
        }
        return "\(amount) \(medication.doseUnit.displayName)"
    }

    private func scheduleSummary(_ medication: MedicationSnapshot) -> String {
        switch medication.schedule {
        case .daily:
            return "Daily"
        case .weekdays:
            // medication.weekdays are ISO: 1=Mon ... 7=Sun.
            // Calendar.shortWeekdaySymbols are Sun-based: index 0=Sun ... 6=Sat.
            let symbols = calendar.shortWeekdaySymbols
            let names = medication.weekdays.compactMap { isoWeekday -> String? in
                let gregorian = isoWeekday == 7 ? 1 : isoWeekday + 1 // 1=Sun..7=Sat
                let index = gregorian - 1
                guard symbols.indices.contains(index) else { return nil }
                return symbols[index]
            }
            return names.isEmpty ? "Specific days" : names.joined(separator: " ")
        }
    }

    private func timesSummary(_ minutes: [Int]) -> String {
        guard !minutes.isEmpty else { return "No times" }
        return minutes.sorted()
            .map { MedicationTimeFormatting.string(minutes: $0, calendar: calendar) }
            .joined(separator: ", ")
    }

    private func rateText(_ summary: MedicationAdherenceSummary?) -> String {
        guard let summary, let rate = summary.rate else { return "—" }
        return "\(Int((rate * 100).rounded()))%"
    }
}

// MARK: - Sheet Route

private enum SheetRoute: Identifiable {
    case editor(UUID?)
    case skip(DueDoseItem)

    var id: String {
        switch self {
        case .editor(let id):
            return "editor-\(id?.uuidString ?? "new")"
        case .skip(let item):
            return "skip-\(item.id)"
        }
    }
}
