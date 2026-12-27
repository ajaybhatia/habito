import Foundation
import SwiftData
import Testing

@MainActor
private final class ReconcileRecorder {
    private(set) var snapshots: [[String]] = []

    var count: Int { snapshots.count }

    func record(activeMedicationNames: [String]) {
        snapshots.append(activeMedicationNames)
    }
}

struct MedicationMutationCoordinatorTests {
    private let utc = TimeZone(identifier: "UTC")!

    private func makeDate(year: Int, month: Int, day: Int, hour: Int, minute: Int) -> Date {
        let calendar = DayKey.isoCalendar(timeZone: utc)
        var comps = DateComponents()
        comps.year = year
        comps.month = month
        comps.day = day
        comps.hour = hour
        comps.minute = minute
        comps.second = 0
        return calendar.date(from: comps)!
    }

    private func makeDefaults() throws -> (UserDefaults, String) {
        let suite = "com.ajaybhatia.habito.tests.medcoauth.\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: suite))
        return (defaults, suite)
    }

    private func makeFixture() throws -> (
        container: ModelContainer,
        context: ModelContext,
        clock: TestClock,
        calendar: Calendar,
        today: DayKey,
        medService: MedicationService
    ) {
        let schema = Schema(HabitoSchemaV1.models + Inc6Schema.models)
        let config = ModelConfiguration(isStoredInMemoryOnly: true)
        let container = try ModelContainer(for: schema, configurations: [config])
        let context = container.mainContext
        // Monday 2026-12-21 10:00 UTC
        let now = makeDate(year: 2026, month: 12, day: 21, hour: 10, minute: 0)
        let clock = TestClock(now)
        let calendar = DayKey.isoCalendar(timeZone: utc)
        let today = DayKey.dayKey(for: now, calendar: calendar)
        let medService = MedicationService(context: context, clock: clock, deviceID: "dev-inc6") { calendar }
        return (container, context, clock, calendar, today, medService)
    }

    private func makeRecorder(service: MedicationService) -> (MedicationMutationCoordinator, ReconcileRecorder) {
        let recorder = ReconcileRecorder()
        let coordinator = MedicationMutationCoordinator(service: service) {
            let names = ((try? service.medications(includeInactive: false)) ?? []).map(\.name)
            recorder.record(activeMedicationNames: names)
        }
        return (coordinator, recorder)
    }

    @Test func medicationMutationsRequestReminderReconciliation() throws {
        let fx = try makeFixture()
        let (coordinator, recorder) = makeRecorder(service: fx.medService)

        // MedicationEditorSheet create path.
        var draft = MedicationDraft(
            name: "Magnesium",
            doseAmount: 400,
            doseUnit: .mg,
            schedule: .daily,
            timeMinutes: [8 * 60]
        )
        let created = try coordinator.createMedication(draft)
        #expect(recorder.count == 1)
        #expect(recorder.snapshots.last == ["Magnesium"])
        #expect(created.name == "Magnesium")

        // MedicationEditorSheet edit path.
        draft.name = "Magnesium Glycinate"
        draft.timeMinutes = [8 * 60, 9 * 60]
        let updated = try coordinator.updateMedication(id: created.id, draft)
        #expect(recorder.count == 2)
        #expect(recorder.snapshots.last == ["Magnesium Glycinate"])
        #expect(updated.name == "Magnesium Glycinate")

        // MedicationsView pause & resume paths.
        _ = try coordinator.pauseMedication(id: created.id)
        #expect(recorder.count == 3)
        #expect(recorder.snapshots.last == [])

        let resumed = try coordinator.resumeMedication(id: created.id)
        #expect(recorder.count == 4)
        #expect(recorder.snapshots.last == ["Magnesium Glycinate"])
        #expect(resumed.isActive)
        #expect(resumed.pausedPeriods.count == 1)

        // MedicationsView Taken action path.
        let taken = try coordinator.logDose(
            medicationID: created.id,
            dayKey: fx.today,
            timeMinutes: 8 * 60,
            state: .taken
        )
        #expect(recorder.count == 5)
        #expect(taken.state == .taken)

        // SkipDoseSheet save path.
        let skipped = try coordinator.logDose(
            medicationID: created.id,
            dayKey: fx.today,
            timeMinutes: 9 * 60,
            state: .skipped,
            reason: .forgot,
            note: "Busy morning"
        )
        #expect(recorder.count == 6)
        #expect(skipped.state == .skipped)
        #expect(skipped.reason == .forgot)

        // MedicationsView delete confirmation path.
        try coordinator.deleteMedication(id: created.id)
        #expect(recorder.count == 7)
        #expect(recorder.snapshots.last == [])
        #expect(try fx.medService.medication(id: created.id) == nil)
    }

    @Test func medicationCreateRequestsAuthorizationWhenNotDetermined() async throws {
        let fx = try makeFixture()
        let (defaults, suite) = try makeDefaults()
        defer { defaults.removePersistentDomain(forName: suite) }

        let center = InMemoryNotificationCenter(status: .notDetermined, requestAuthorizationResult: true)
        let settings = ReminderSettingsStore(defaults: defaults)
        let calendar = fx.calendar
        let scheduler = ReminderScheduler(
            notificationCenter: center,
            settingsStore: settings,
            clock: fx.clock,
            calendarProvider: { calendar }
        )
        let authorization = ReminderAuthorizationController(
            notificationCenter: center,
            scheduler: scheduler
        )
        let (coordinator, recorder) = makeRecorder(service: fx.medService)
        let draft = MedicationDraft(
            name: "Magnesium",
            doseAmount: 400,
            doseUnit: .mg,
            schedule: .daily,
            timeMinutes: [8 * 60]
        )

        let medication = try await coordinator.createMedicationAndRequestAuthorization(draft) {
            await authorization.requestAuthorizationIfNeeded()
        }

        #expect(authorization.status == .authorized)
        #expect(recorder.count == 1)
        #expect(medication.name == "Magnesium")
        #expect(try fx.medService.medication(id: medication.id)?.name == "Magnesium")
    }

    @Test func medicationCreateSurfacesDeniedAuthorizationAndReconciles() async throws {
        let fx = try makeFixture()
        let (defaults, suite) = try makeDefaults()
        defer { defaults.removePersistentDomain(forName: suite) }

        let center = InMemoryNotificationCenter(status: .notDetermined, requestAuthorizationResult: false)
        let settings = ReminderSettingsStore(defaults: defaults)
        let calendar = fx.calendar
        let scheduler = ReminderScheduler(
            notificationCenter: center,
            settingsStore: settings,
            clock: fx.clock,
            calendarProvider: { calendar }
        )
        let authorization = ReminderAuthorizationController(
            notificationCenter: center,
            scheduler: scheduler
        )
        let (coordinator, recorder) = makeRecorder(service: fx.medService)

        let granted = try await coordinator.createMedicationAndRequestAuthorization(
            MedicationDraft(
                name: "Iron",
                doseAmount: 65,
                doseUnit: .mg,
                schedule: .daily,
                timeMinutes: [8 * 60]
            )
        ) {
            await authorization.requestAuthorizationIfNeeded()
        }

        #expect(authorization.status == .denied)
        #expect(granted.name == "Iron")
        #expect(recorder.count == 1)
    }

    @Test func authorizationRequestIsSkippedWhenAlreadyAuthorized() async throws {
        let defaults = try makeDefaults()
        defer { defaults.0.removePersistentDomain(forName: defaults.1) }

        let center = InMemoryNotificationCenter(status: .authorized, requestAuthorizationResult: false)
        let settings = ReminderSettingsStore(defaults: defaults.0)
        let scheduler = ReminderScheduler(notificationCenter: center, settingsStore: settings)
        let authorization = ReminderAuthorizationController(
            notificationCenter: center,
            scheduler: scheduler
        )

        let granted = await authorization.requestAuthorizationIfNeeded()

        #expect(granted)
        #expect(authorization.status == .authorized)
    }

    @Test func failedMedicationMutationsDoNotRequestReminderReconciliation() throws {
        let fx = try makeFixture()
        let (coordinator, recorder) = makeRecorder(service: fx.medService)

        #expect(throws: MedicationValidationError.emptyName) {
            try coordinator.createMedication(
                MedicationDraft(name: "   ", doseAmount: 1, doseUnit: .mg, timeMinutes: [8 * 60])
            )
        }
        #expect(recorder.count == 0)

        let draft = MedicationDraft(
            name: "Iron",
            doseAmount: 65,
            doseUnit: .mg,
            schedule: .daily,
            timeMinutes: [8 * 60]
        )
        let created = try coordinator.createMedication(draft)
        #expect(recorder.count == 1)

        #expect(throws: MedicationValidationError.notFound) {
            try coordinator.updateMedication(id: UUID(), draft)
        }
        #expect(recorder.count == 1)

        #expect(throws: MedicationValidationError.futureDate) {
            try coordinator.logDose(
                medicationID: created.id,
                dayKey: fx.today,
                timeMinutes: 23 * 60,
                state: .taken
            )
        }
        #expect(recorder.count == 1)
    }
}
