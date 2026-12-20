import Foundation
import Testing

@Suite(.serialized)
struct HabitStatsPerfTests {
    @Test func evaluatesHundredHabitsTenThousandCheckInsWithin200ms() throws {
        let utc = try #require(TimeZone(identifier: "UTC"))
        let calendar = DayKey.isoCalendar(timeZone: utc)
        let today = DayKey(year: 2026, month: 12, day: 20)
        let epoch = Date(timeIntervalSince1970: 0)

        let schedules: [HabitSchedule] = [.daily, .weekdays([1, 3, 5]), .timesPerWeek(3)]
        let kinds: [HabitKind] = [.binary, .quantity, .quit, .routine]

        var habits: [HabitSnapshot] = []
        var steps: [StepSnapshot] = []
        var checkIns: [CheckInSnapshot] = []
        var stepCheckIns: [StepCheckInSnapshot] = []
        habits.reserveCapacity(100)
        checkIns.reserveCapacity(7_500)
        stepCheckIns.reserveCapacity(2_500)

        for i in 0..<100 {
            let kind = kinds[i % kinds.count]
            let schedule = schedules[i % schedules.count]
            let habit = HabitSnapshot(
                id: UUID(),
                name: "Habit \(i)",
                kind: kind,
                schedule: schedule,
                quantityTarget: kind == .quantity ? 10 : nil,
                quantityUnit: kind == .quantity ? "reps" : nil,
                quantityIncrement: kind == .quantity ? 1 : nil,
                sortOrder: i
            )
            habits.append(habit)
            if kind == .routine {
                let habitSteps = (0..<2).map { stepIndex in
                    StepSnapshot(
                        id: UUID(),
                        habitID: habit.id,
                        title: "Step \(stepIndex)",
                        sortOrder: stepIndex,
                        createdAt: epoch,
                        updatedAt: epoch,
                        deletedAt: nil,
                        isDirty: false,
                        modifiedByDeviceID: "perf"
                    )
                }
                steps.append(contentsOf: habitSteps)
                // 50 days * 2 steps = 100 step check-ins per routine habit (2,500 total).
                for dayOffset in 0..<50 {
                    let day = today.addingDays(-dayOffset, calendar: calendar)
                    for step in habitSteps {
                        stepCheckIns.append(
                            StepCheckInSnapshot(
                                id: UUID(),
                                habitID: habit.id,
                                stepID: step.id,
                                dayKey: day,
                                done: dayOffset % 4 != 0 || step.sortOrder == 0,
                                updatedAt: epoch,
                                deletedAt: nil,
                                isDirty: false,
                                modifiedByDeviceID: "perf"
                            )
                        )
                    }
                }
            } else {
                for dayOffset in 0..<100 {
                    let day = today.addingDays(-dayOffset, calendar: calendar)
                    let state: CheckInState = kind == .quit ? (dayOffset % 17 == 0 ? .slipped : .clean) : .done
                    checkIns.append(
                        CheckInSnapshot(
                            id: UUID(),
                            habitID: habit.id,
                            dayKey: day,
                            state: state,
                            value: kind == .quantity ? Double((dayOffset % 3 == 0) ? 10 : 5) : nil,
                            note: nil,
                            createdAt: epoch,
                            updatedAt: epoch,
                            deletedAt: nil,
                            isDirty: false,
                            modifiedByDeviceID: "perf"
                        )
                    )
                }
            }
        }

        let start = ContinuousClock.now
        let stepsByHabit = Dictionary(grouping: steps, by: \.habitID)
        let checkInsByHabit = Dictionary(grouping: checkIns, by: \.habitID)
        let stepCheckInsByHabit = Dictionary(grouping: stepCheckIns, by: \.habitID)
        let afterGroup = ContinuousClock.now
        let results = habits.map { habit in
            HabitStatsEngine.stats(
                for: habit,
                steps: stepsByHabit[habit.id] ?? [],
                checkIns: checkInsByHabit[habit.id] ?? [],
                stepCheckIns: stepCheckInsByHabit[habit.id] ?? [],
                today: today
            )
        }
        let end = ContinuousClock.now

        func ms(_ duration: Duration) -> Double {
            Double(duration.components.seconds) * 1_000.0
                + Double(duration.components.attoseconds) / 1_000_000_000_000_000.0
        }
        let groupMs = ms(afterGroup - start)
        let statsMs = ms(end - afterGroup)
        let elapsedMs = ms(end - start)

        Attachment.record(
            "PERF_STATS_ENGINE_MS total=\(String(format: "%.3f", elapsedMs)) group=\(String(format: "%.3f", groupMs)) stats=\(String(format: "%.3f", statsMs)) habits=\(habits.count) checkIns=\(checkIns.count + stepCheckIns.count) (habit=\(checkIns.count), step=\(stepCheckIns.count))",
            named: "stats-engine-timing.txt"
        )

        #expect(results.count == 100)
        #expect(checkIns.count + stepCheckIns.count == 10_000)
        #expect(elapsedMs < 200.0)
    }
}
