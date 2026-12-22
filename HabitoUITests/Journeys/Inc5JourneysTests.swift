import Foundation
import XCTest

nonisolated final class Inc5JourneysTests: XCTestCase {
    override func setUp() {
        super.setUp()
        continueAfterFailure = false
    }

    // MARK: - J1 Body metrics, quick-add water, water goal & charts (AC-17.1, AC-17.2, AC-17.4)

    @MainActor
    func testInc5_bodyMetricsQuickAddWaterGoalAndCharts() {
        let app = JourneyHelpers.launchApp(arguments: [JourneyLaunch.resetFlag])
        openBodyMetrics(in: app)

        // Future dates blocked on Today.
        let nextDayButton = JourneyHelpers.element("body.date.next", in: app)
        XCTAssertTrue(nextDayButton.waitForExistence(timeout: JourneyHelpers.defaultTimeout), "Expected body.date.next")
        XCTAssertFalse(nextDayButton.isEnabled, "Next day button must be disabled on Today")

        // Quick-add water (+250, +500 -> 750 ml).
        let add250 = JourneyHelpers.element("body.water.quickAdd250", in: app)
        let add500 = JourneyHelpers.element("body.water.quickAdd500", in: app)
        XCTAssertTrue(add250.waitForExistence(timeout: JourneyHelpers.defaultTimeout), "Expected body.water.quickAdd250")
        XCTAssertTrue(add500.waitForExistence(timeout: JourneyHelpers.defaultTimeout), "Expected body.water.quickAdd500")

        add250.tap()
        XCTAssertTrue(
            JourneyHelpers.waitForPredicate(timeout: 5) {
                combinedText(of: JourneyHelpers.element("body.water.card", in: app)).contains("250 ml")
            },
            "Expected water total to update to 250 ml"
        )

        add500.tap()
        XCTAssertTrue(
            JourneyHelpers.waitForPredicate(timeout: 5) {
                combinedText(of: JourneyHelpers.element("body.water.card", in: app)).contains("750 ml")
            },
            "Expected water total to update to 750 ml"
        )

        // Set water goal (2000 ml) and verify progress indicator appears.
        let goalButton = JourneyHelpers.element("body.water.goalButton", in: app)
        XCTAssertTrue(goalButton.waitForExistence(timeout: 3), "Expected body.water.goalButton")
        goalButton.tap()

        let goalField = JourneyHelpers.element("body.goal.field", in: app)
        XCTAssertTrue(goalField.waitForExistence(timeout: JourneyHelpers.defaultTimeout), "Expected body.goal.field")
        JourneyHelpers.replaceText(in: goalField, with: "2000")
        JourneyHelpers.element("body.goal.save", in: app).tap()

        XCTAssertTrue(
            JourneyHelpers.waitForPredicate(timeout: 5) {
                let text = combinedText(of: JourneyHelpers.element("body.water.card", in: app))
                return text.contains("left") || text.contains("%") || text.contains("Goal reached")
            },
            "Expected water goal progress indicator to appear after setting 2000 ml goal"
        )

        // Log weight.
        let weightCard = JourneyHelpers.element("body.weight.card", in: app)
        XCTAssertTrue(weightCard.waitForExistence(timeout: 3), "Expected body.weight.card")
        weightCard.tap()

        let weightField = JourneyHelpers.element("body.editor.weightField", in: app)
        XCTAssertTrue(weightField.waitForExistence(timeout: JourneyHelpers.defaultTimeout), "Expected body.editor.weightField")
        JourneyHelpers.replaceText(in: weightField, with: "72.5")
        JourneyHelpers.element("body.editor.save", in: app).tap()

        XCTAssertTrue(
            JourneyHelpers.waitForPredicate(timeout: 5) {
                weightCard.label.contains("72.5") && weightCard.label.contains("kg")
            },
            "Expected logged weight '72.5 kg' on weight card (saw: \(weightCard.label))"
        )

        // Log sleep (uses default 7h 30m).
        let sleepCard = JourneyHelpers.element("body.sleep.card", in: app)
        XCTAssertTrue(sleepCard.waitForExistence(timeout: 3), "Expected body.sleep.card")
        sleepCard.tap()

        XCTAssertTrue(
            JourneyHelpers.element("body.editor.sleepHours", in: app).waitForExistence(timeout: JourneyHelpers.defaultTimeout),
            "Expected body.editor.sleepHours"
        )
        JourneyHelpers.element("body.editor.save", in: app).tap()

        XCTAssertTrue(
            JourneyHelpers.waitForPredicate(timeout: 5) {
                sleepCard.label.contains("7h 30m")
            },
            "Expected logged sleep '7h 30m' on sleep card (saw: \(sleepCard.label))"
        )

        // Log mood (4 - Good).
        let moodCard = JourneyHelpers.element("body.mood.card", in: app)
        XCTAssertTrue(moodCard.waitForExistence(timeout: 3), "Expected body.mood.card")
        moodCard.tap()

        let mood4 = JourneyHelpers.element("body.editor.mood.4", in: app)
        XCTAssertTrue(mood4.waitForExistence(timeout: JourneyHelpers.defaultTimeout), "Expected body.editor.mood.4")
        mood4.tap()
        JourneyHelpers.element("body.editor.save", in: app).tap()

        XCTAssertTrue(
            JourneyHelpers.waitForPredicate(timeout: 5) {
                moodCard.label.contains("4") && moodCard.label.localizedCaseInsensitiveContains("Good")
            },
            "Expected logged mood '4 / Good' on mood card (saw: \(moodCard.label))"
        )

        // Toggle chart range (7D, 30D, 90D).
        let chartRange = JourneyHelpers.element("body.chart.range", in: app)
        let scrollView = app.scrollViews.firstMatch
        JourneyHelpers.scrollTo(chartRange, in: scrollView, maxSwipes: 8)
        XCTAssertTrue(chartRange.waitForExistence(timeout: 3), "Expected body.chart.range")

        for rangeLabel in ["30D", "90D", "7D"] {
            JourneyHelpers.selectOption(named: rangeLabel, via: chartRange, in: app)
            let segmentButton = chartRange.buttons[rangeLabel]
            if segmentButton.exists {
                XCTAssertTrue(segmentButton.isSelected, "Expected chart range '\(rangeLabel)' to be selected")
            }
        }

        JourneyHelpers.attachScreenshot(of: app, named: "inc5-body-metrics", to: self)
    }

    // MARK: - J2 Unit toggle converts displayed values (AC-17.3)

    @MainActor
    func testInc5_unitToggleConvertsDisplayedValues() {
        let app = JourneyHelpers.launchApp(arguments: [JourneyLaunch.resetFlag])
        openBodyMetrics(in: app)

        // Ensure metric baseline before asserting conversion.
        let waterTextInitial = combinedText(of: JourneyHelpers.element("body.water.card", in: app))
        if waterTextInitial.contains(" L") {
            setUnits(weight: "Kilograms (kg)", water: "Milliliters (ml)", in: app)
            openBodyMetrics(in: app)
        }

        // Log weight (70 kg) and water (500 ml).
        let weightCard = JourneyHelpers.element("body.weight.card", in: app)
        XCTAssertTrue(weightCard.waitForExistence(timeout: JourneyHelpers.defaultTimeout))
        weightCard.tap()
        let weightField = JourneyHelpers.element("body.editor.weightField", in: app)
        XCTAssertTrue(weightField.waitForExistence(timeout: JourneyHelpers.defaultTimeout))
        JourneyHelpers.replaceText(in: weightField, with: "70")
        JourneyHelpers.element("body.editor.save", in: app).tap()
        XCTAssertTrue(
            JourneyHelpers.waitForPredicate(timeout: 5) { weightCard.label.contains("kg") },
            "Expected kg on weight card before unit switch (saw: \(weightCard.label))"
        )

        JourneyHelpers.element("body.water.quickAdd500", in: app).tap()
        XCTAssertTrue(
            JourneyHelpers.waitForPredicate(timeout: 5) {
                combinedText(of: JourneyHelpers.element("body.water.card", in: app)).contains("500 ml")
            },
            "Expected 500 ml on water card before unit switch"
        )

        // Toggle weight kg -> lb and water ml -> L in Settings -> Units.
        setUnits(weight: "Pounds (lb)", water: "Liters (L)", in: app)

        // Return to Health -> Body Metrics and verify displayed values update immediately.
        openBodyMetrics(in: app)

        let updatedWeightCard = JourneyHelpers.element("body.weight.card", in: app)
        XCTAssertTrue(
            JourneyHelpers.waitForPredicate(timeout: 5) {
                updatedWeightCard.label.contains("lb") && !updatedWeightCard.label.contains("kg")
            },
            "Expected weight card to display lb after unit switch (saw: \(updatedWeightCard.label))"
        )

        let updatedWaterText = combinedText(of: JourneyHelpers.element("body.water.card", in: app))
        XCTAssertTrue(
            updatedWaterText.contains("0.50 L") || (updatedWaterText.contains("L") && !updatedWaterText.contains("ml")),
            "Expected water card to display L instead of ml after unit switch (saw: \(updatedWaterText))"
        )

        JourneyHelpers.attachScreenshot(of: app, named: "inc5-unit-toggle-converted", to: self)

        // Restore metric units so subsequent tests start cleanly.
        setUnits(weight: "Kilograms (kg)", water: "Milliliters (ml)", in: app)
    }

    // MARK: - J3 Workouts CRUD & weekly summary (AC-18.1, AC-18.2, AC-18.3)

    @MainActor
    func testInc5_workoutsCRUDAndWeeklySummary() {
        let app = JourneyHelpers.launchApp(arguments: [JourneyLaunch.resetFlag])
        openWorkouts(in: app)

        // Next-week button disabled on current week.
        let nextWeekButton = JourneyHelpers.element("workouts.week.next", in: app)
        XCTAssertTrue(nextWeekButton.waitForExistence(timeout: JourneyHelpers.defaultTimeout), "Expected workouts.week.next")
        XCTAssertFalse(nextWeekButton.isEnabled, "Next week button must be disabled on current week")

        // Verify empty weekly summary shows 0 sessions / 0 minutes.
        let summaryCard = JourneyHelpers.element("workouts.week.summary", in: app)
        XCTAssertTrue(summaryCard.waitForExistence(timeout: 3), "Expected workouts.week.summary")
        let initialSummary = combinedText(of: summaryCard)
        XCTAssertTrue(initialSummary.contains("Sessions"), "Expected Sessions label in weekly summary")
        XCTAssertTrue(initialSummary.contains("Minutes"), "Expected Minutes label in weekly summary")
        XCTAssertTrue(initialSummary.contains("0"), "Expected 0 in empty weekly summary (saw: \(initialSummary))")

        // Add a Run workout with duration, distance, calories, notes.
        let addButton = JourneyHelpers.element("workouts.addButton", in: app)
        XCTAssertTrue(addButton.waitForExistence(timeout: 3), "Expected workouts.addButton")
        addButton.tap()

        let typePicker = JourneyHelpers.element("workouts.editor.type", in: app)
        JourneyHelpers.selectOption(named: "Run", via: typePicker, in: app)

        // Adjust duration slightly if stepper increment button is exposed.
        var expectedDuration = 30
        let durationStepper = JourneyHelpers.element("workouts.editor.duration", in: app)
        XCTAssertTrue(durationStepper.waitForExistence(timeout: 3), "Expected workouts.editor.duration")
        let incrementButton = durationStepper.buttons["Increment"]
        if incrementButton.exists && incrementButton.isHittable {
            incrementButton.tap()
            expectedDuration = 31
        }

        let distanceField = JourneyHelpers.element("workouts.editor.distance", in: app)
        XCTAssertTrue(distanceField.waitForExistence(timeout: 3), "Expected workouts.editor.distance for Run")
        JourneyHelpers.replaceText(in: distanceField, with: "5")

        let caloriesField = JourneyHelpers.element("workouts.editor.calories", in: app)
        XCTAssertTrue(caloriesField.waitForExistence(timeout: 3), "Expected workouts.editor.calories")
        JourneyHelpers.replaceText(in: caloriesField, with: "320")

        let notesField = JourneyHelpers.element("workouts.editor.notes", in: app)
        XCTAssertTrue(notesField.waitForExistence(timeout: 3), "Expected workouts.editor.notes")
        JourneyHelpers.replaceText(in: notesField, with: "Morning run")

        JourneyHelpers.element("workouts.editor.save", in: app).tap()
        XCTAssertTrue(JourneyHelpers.element("workouts.view", in: app).waitForExistence(timeout: JourneyHelpers.defaultTimeout))

        // Verify workout appears in history and weekly summary updates.
        let historyList = JourneyHelpers.element("workouts.history.list", in: app)
        XCTAssertTrue(historyList.waitForExistence(timeout: 5), "Expected workouts.history.list")
        let historyText = combinedText(of: historyList)
        XCTAssertTrue(historyText.contains("Run"), "Expected Run in workout history (saw: \(historyText))")
        XCTAssertTrue(historyText.contains("\(expectedDuration) min"), "Expected \(expectedDuration) min in history (saw: \(historyText))")
        XCTAssertTrue(historyText.contains("320 kcal"), "Expected 320 kcal in history (saw: \(historyText))")
        XCTAssertTrue(historyText.contains("Morning run"), "Expected notes in history (saw: \(historyText))")

        let updatedSummary = combinedText(of: summaryCard)
        XCTAssertTrue(updatedSummary.contains("1"), "Expected 1 session in weekly summary (saw: \(updatedSummary))")
        XCTAssertTrue(updatedSummary.contains("\(expectedDuration)"), "Expected \(expectedDuration) minutes in weekly summary (saw: \(updatedSummary))")

        JourneyHelpers.attachScreenshot(of: app, named: "inc5-workouts-logged", to: self)

        // Delete workout via confirmation alert and verify summary resets.
        let deleteButton = JourneyHelpers.elements(withPrefix: "workouts.history.delete.", in: app).firstMatch
        XCTAssertTrue(deleteButton.waitForExistence(timeout: 3), "Expected workout delete button")
        deleteButton.tap()

        let alert = app.alerts["Delete Workout?"]
        XCTAssertTrue(alert.waitForExistence(timeout: 3), "Expected Delete Workout? confirmation alert")
        alert.buttons["Delete"].tap()

        XCTAssertTrue(
            JourneyHelpers.waitForPredicate(timeout: 5) {
                !historyList.exists
                    && combinedText(of: summaryCard).contains("No workouts this week yet")
            },
            "Expected weekly summary to reset and history to clear after deleting workout"
        )
    }

    // MARK: - J4 Cycle calendar, prediction disclaimer & zero fertility content (AC-19.1, AC-19.2, AC-19.3, AC-19.4)

    @MainActor
    func testInc5_cycleCalendarPredictionHintAndNoFertilityContent() {
        let app = JourneyHelpers.launchApp(arguments: [JourneyLaunch.resetFlag])
        openCycle(in: app)

        // Empty prediction hint when < 2 period starts.
        let predictionCard = JourneyHelpers.element("cycle.prediction.card", in: app)
        XCTAssertTrue(predictionCard.waitForExistence(timeout: JourneyHelpers.defaultTimeout), "Expected cycle.prediction.card")
        let predictionText = combinedText(of: predictionCard)
        XCTAssertTrue(
            predictionText.localizedCaseInsensitiveContains("Log at least 2 period starts"),
            "Expected empty prediction hint when < 2 period starts (saw: \(predictionText))"
        )

        // Next-month button disabled on current month.
        let nextMonthButton = JourneyHelpers.element("cycle.month.next", in: app)
        XCTAssertTrue(nextMonthButton.waitForExistence(timeout: 3), "Expected cycle.month.next")
        XCTAssertFalse(nextMonthButton.isEnabled, "Next month button must be disabled on current month")

        // Assert zero fertility content on initial Cycle screen.
        assertNoFertilityContent(in: app)

        // Log a period day (today: Heavy flow + Cramps + note).
        let todayKey = JourneyHelpers.dayKey(daysFromToday: 0)
        let todayCell = JourneyHelpers.element("cycle.calendar.day.\(todayKey)", in: app)
        XCTAssertTrue(todayCell.waitForExistence(timeout: 3), "Expected cycle.calendar.day.\(todayKey)")
        todayCell.tap()

        let flowPicker = JourneyHelpers.element("cycle.editor.flow", in: app)
        JourneyHelpers.selectOption(named: "Heavy", via: flowPicker, in: app)

        let crampsButton = JourneyHelpers.element("cycle.editor.symptom.cramps", in: app)
        XCTAssertTrue(crampsButton.waitForExistence(timeout: 3), "Expected cycle.editor.symptom.cramps")
        crampsButton.tap()

        let noteField = JourneyHelpers.element("cycle.editor.note", in: app)
        if !noteField.exists {
            for _ in 0..<4 where !noteField.exists {
                app.swipeUp()
            }
        }
        XCTAssertTrue(noteField.waitForExistence(timeout: 3), "Expected cycle.editor.note")
        JourneyHelpers.replaceText(in: noteField, with: "Day 1")

        JourneyHelpers.element("cycle.editor.save", in: app).tap()
        XCTAssertTrue(JourneyHelpers.element("cycle.view", in: app).waitForExistence(timeout: JourneyHelpers.defaultTimeout))

        // Verify logged day persists on the calendar.
        XCTAssertTrue(
            JourneyHelpers.waitForPredicate(timeout: 5) {
                todayCell.label.localizedCaseInsensitiveContains("Heavy flow logged")
            },
            "Expected today's calendar cell to show 'Heavy flow logged' (saw: \(todayCell.label))"
        )

        // Assert zero fertility content after logging.
        assertNoFertilityContent(in: app)

        JourneyHelpers.attachScreenshot(of: app, named: "inc5-cycle", to: self)
    }

    // MARK: - J5 Persistence across relaunch

    @MainActor
    func testInc5_persistenceAcrossRelaunch() {
        var app = JourneyHelpers.launchApp(arguments: [JourneyLaunch.resetFlag])
        openBodyMetrics(in: app)

        // Ensure metric units for unambiguous assertion.
        if combinedText(of: JourneyHelpers.element("body.water.card", in: app)).contains(" L") {
            setUnits(weight: "Kilograms (kg)", water: "Milliliters (ml)", in: app)
            openBodyMetrics(in: app)
        }

        // Quick-add water (+500) and set goal (2200 ml).
        JourneyHelpers.element("body.water.quickAdd500", in: app).tap()
        XCTAssertTrue(
            JourneyHelpers.waitForPredicate(timeout: 5) {
                combinedText(of: JourneyHelpers.element("body.water.card", in: app)).contains("500 ml")
            }
        )

        JourneyHelpers.element("body.water.goalButton", in: app).tap()
        let goalField = JourneyHelpers.element("body.goal.field", in: app)
        XCTAssertTrue(goalField.waitForExistence(timeout: JourneyHelpers.defaultTimeout))
        JourneyHelpers.replaceText(in: goalField, with: "2200")
        JourneyHelpers.element("body.goal.save", in: app).tap()
        XCTAssertTrue(
            JourneyHelpers.waitForPredicate(timeout: 5) {
                let text = combinedText(of: JourneyHelpers.element("body.water.card", in: app))
                return text.contains("2200") || text.contains("2,200")
            }
        )

        // Add a Run workout.
        openWorkouts(in: app)
        JourneyHelpers.element("workouts.addButton", in: app).tap()
        JourneyHelpers.selectOption(named: "Run", via: JourneyHelpers.element("workouts.editor.type", in: app), in: app)
        JourneyHelpers.replaceText(in: JourneyHelpers.element("workouts.editor.distance", in: app), with: "4")
        JourneyHelpers.replaceText(in: JourneyHelpers.element("workouts.editor.calories", in: app), with: "250")
        JourneyHelpers.replaceText(in: JourneyHelpers.element("workouts.editor.notes", in: app), with: "Persist run")
        JourneyHelpers.element("workouts.editor.save", in: app).tap()
        XCTAssertTrue(JourneyHelpers.element("workouts.history.list", in: app).waitForExistence(timeout: 5))

        // Terminate and relaunch WITHOUT reset flag.
        app.terminate()
        app = JourneyHelpers.launchApp(arguments: [])

        // Verify water and water goal persist.
        openBodyMetrics(in: app)
        let persistedWater = combinedText(of: JourneyHelpers.element("body.water.card", in: app))
        XCTAssertTrue(persistedWater.contains("500 ml"), "Expected 500 ml water to persist across relaunch (saw: \(persistedWater))")
        XCTAssertTrue(
            persistedWater.contains("2200") || persistedWater.contains("2,200"),
            "Expected 2200 ml water goal to persist across relaunch (saw: \(persistedWater))"
        )

        // Verify workout persists.
        openWorkouts(in: app)
        let persistedHistory = JourneyHelpers.element("workouts.history.list", in: app)
        XCTAssertTrue(persistedHistory.waitForExistence(timeout: 5), "Expected workout history to persist across relaunch")
        let persistedHistoryText = combinedText(of: persistedHistory)
        XCTAssertTrue(persistedHistoryText.contains("Persist run"), "Expected 'Persist run' workout to persist across relaunch (saw: \(persistedHistoryText))")

        JourneyHelpers.attachScreenshot(of: app, named: "inc5-persistence-after-relaunch", to: self)
    }

    // MARK: - Helpers

    @MainActor
    private func openBodyMetrics(in app: XCUIApplication) {
        JourneyHelpers.openSection("Health", in: app)
        let card = JourneyHelpers.element("health.body", in: app)
        if !card.waitForExistence(timeout: 2) {
            JourneyHelpers.goBack(in: app)
        }
        XCTAssertTrue(card.waitForExistence(timeout: JourneyHelpers.defaultTimeout), "Expected health.body card")
        card.tap()
        XCTAssertTrue(JourneyHelpers.element("body.view", in: app).waitForExistence(timeout: JourneyHelpers.defaultTimeout), "Expected body.view")
    }

    @MainActor
    private func openWorkouts(in app: XCUIApplication) {
        JourneyHelpers.openSection("Health", in: app)
        let card = JourneyHelpers.element("health.workouts", in: app)
        if !card.waitForExistence(timeout: 2) {
            JourneyHelpers.goBack(in: app)
        }
        XCTAssertTrue(card.waitForExistence(timeout: JourneyHelpers.defaultTimeout), "Expected health.workouts card")
        card.tap()
        XCTAssertTrue(JourneyHelpers.element("workouts.view", in: app).waitForExistence(timeout: JourneyHelpers.defaultTimeout), "Expected workouts.view")
    }

    @MainActor
    private func openCycle(in app: XCUIApplication) {
        JourneyHelpers.openSection("Health", in: app)
        let card = JourneyHelpers.element("health.cycle", in: app)
        if !card.waitForExistence(timeout: 2) {
            JourneyHelpers.goBack(in: app)
        }
        XCTAssertTrue(card.waitForExistence(timeout: JourneyHelpers.defaultTimeout), "Expected health.cycle card")
        card.tap()
        XCTAssertTrue(JourneyHelpers.element("cycle.view", in: app).waitForExistence(timeout: JourneyHelpers.defaultTimeout), "Expected cycle.view")
    }

    @MainActor
    private func setUnits(weight: String, water: String, in app: XCUIApplication) {
        JourneyHelpers.openSection("Settings", in: app)
        let list = app.collectionViews.firstMatch.exists ? app.collectionViews.firstMatch : app.tables.firstMatch

        let weightPicker = JourneyHelpers.element("settings.units.weight", in: app)
        JourneyHelpers.scrollTo(weightPicker, in: list, maxSwipes: 10)
        JourneyHelpers.selectOption(named: weight, via: weightPicker, in: app)

        let waterPicker = JourneyHelpers.element("settings.units.water", in: app)
        JourneyHelpers.scrollTo(waterPicker, in: list, maxSwipes: 10)
        JourneyHelpers.selectOption(named: water, via: waterPicker, in: app)
    }

    @MainActor
    private func combinedText(of element: XCUIElement) -> String {
        guard element.exists else { return "" }
        var parts: [String] = []
        if !element.label.isEmpty {
            parts.append(element.label)
        }
        for child in element.descendants(matching: .any).allElementsBoundByIndex {
            if !child.label.isEmpty {
                parts.append(child.label)
            }
        }
        return parts.joined(separator: " ")
    }

    @MainActor
    private func assertNoFertilityContent(in app: XCUIApplication) {
        let cycleView = JourneyHelpers.element("cycle.view", in: app)
        let text = combinedText(of: cycleView).lowercased()
        let forbidden = ["ovulation", "fertile", "fertility"]
        for word in forbidden {
            XCTAssertFalse(
                text.contains(word),
                "Cycle screen must NOT contain '\(word)' (found in Cycle hierarchy)"
            )
        }
    }
}
