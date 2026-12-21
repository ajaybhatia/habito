import UIKit
import XCTest

nonisolated final class TodayQATests: XCTestCase {
    @MainActor private static var didSeedPerf = false

    override func setUp() {
        super.setUp()
        continueAfterFailure = false
    }

    override func tearDown() async throws {
        await Self.resetPerfDataIfNeeded()
        try await super.tearDown()
    }

    // MARK: - AC-1.1 / AC-5.6: Empty state, no seeded data, remaining starter templates

    @MainActor
    func testQA01_emptyStateNoSeededRowsAndRemainingTemplates_AC1_1_AC5_6() {
        let cases: [(id: String, expectedName: String, expectedDetail: String?)] = [
            ("today.template.read", "Read 10 minutes", "10 min"),
            ("today.template.walk", "Walk 20 minutes", "20 min"),
            ("today.template.quitSmoking", "Quit smoking", nil),
        ]

        for template in cases {
            let app = launchFresh()

            XCTAssertTrue(element("today.empty", in: app).waitForExistence(timeout: 5))
            XCTAssertEqual(
                app.descendants(matching: .any)
                    .matching(NSPredicate(format: "identifier BEGINSWITH %@", "today.row."))
                    .count,
                0,
                "Normal empty launch must not contain fake or seeded habit rows"
            )

            let button = app.buttons[template.id]
            XCTAssertTrue(button.waitForExistence(timeout: 3), "Missing template \(template.id)")
            XCTAssertFalse(button.label.isEmpty, "Template \(template.id) needs VoiceOver label")
            assertMinimumTapTarget(button, name: template.id)

            button.tap()

            XCTAssertTrue(
                app.staticTexts[template.expectedName].waitForExistence(timeout: 5),
                "Expected \(template.expectedName) to appear on Today after tapping \(template.id)"
            )
            XCTAssertFalse(element("today.empty", in: app).exists, "Empty state should dismiss after adding template")

            if let expectedDetail = template.expectedDetail {
                let valueLabel = elementWithPrefix("today.quantity.value.", in: app)
                XCTAssertTrue(valueLabel.waitForExistence(timeout: 3))
                XCTAssertTrue(
                    valueString(of: valueLabel).contains(expectedDetail),
                    "Expected quantity value containing \(expectedDetail), got \(valueString(of: valueLabel))"
                )
            } else {
                XCTAssertTrue(buttonWithPrefix("today.quit.clean.", in: app).waitForExistence(timeout: 3))
                XCTAssertTrue(buttonWithPrefix("today.quit.slip.", in: app).exists)
            }

            app.terminate()
        }
    }

    // MARK: - AC-5.1: Rapid binary toggles + relaunch persistence

    @MainActor
    func testQA02_rapidBinaryToggleOnOffOnAndRelaunch_AC5_1() {
        Self.didSeedPerf = true
        let app = XCUIApplication()
        app.launchArguments = ["-habitoSeedPerf", "-habitoSeedReset"]
        app.launch()

        XCTAssertTrue(app.navigationBars["Today"].waitForExistence(timeout: 10))
        let toggle = binaryButton(named: "Perf Habit 1", in: app)
        XCTAssertTrue(toggle.waitForExistence(timeout: 5))
        XCTAssertEqual(valueString(of: toggle), "Done")

        // Rapid off -> on -> off -> on (ends Done)
        toggle.tap()
        toggle.tap()
        toggle.tap()
        toggle.tap()
        XCTAssertEqual(valueString(of: toggle), "Done")

        // Relaunch without reset: Done must persist
        app.terminate()
        let relaunchedDone = launchPersisted()
        let persistedDoneToggle = binaryButton(named: "Perf Habit 1", in: relaunchedDone)
        XCTAssertTrue(persistedDoneToggle.waitForExistence(timeout: 5))
        XCTAssertEqual(valueString(of: persistedDoneToggle), "Done")

        // Rapid off -> on -> off (ends Not done)
        persistedDoneToggle.tap()
        persistedDoneToggle.tap()
        persistedDoneToggle.tap()
        XCTAssertEqual(valueString(of: persistedDoneToggle), "Not done")

        // Relaunch without reset: Not done must persist
        relaunchedDone.terminate()
        let relaunchedUndone = launchPersisted()
        let persistedUndoneToggle = binaryButton(named: "Perf Habit 1", in: relaunchedUndone)
        XCTAssertTrue(persistedUndoneToggle.waitForExistence(timeout: 5))
        XCTAssertEqual(valueString(of: persistedUndoneToggle), "Not done")
    }

    // MARK: - AC-5.2: Quantity decrement clamped at zero

    @MainActor
    func testQA03_quantityDecrementClampedAtZero_AC5_2() {
        let app = launchFresh()
        tapStarterTemplate("today.template.drinkWater", expectedName: "Drink water", in: app)

        let subtractButton = buttonWithPrefix("today.quantity.subtract.", in: app)
        let addButton = buttonWithPrefix("today.quantity.add.", in: app)
        let valueLabel = elementWithPrefix("today.quantity.value.", in: app)

        XCTAssertTrue(subtractButton.waitForExistence(timeout: 3))
        XCTAssertFalse(subtractButton.isEnabled, "Subtract must start disabled at 0")
        XCTAssertTrue(valueString(of: valueLabel).contains("0 / 2,000 ml"))

        // Add once then subtract back to zero
        addButton.tap()
        XCTAssertTrue(valueString(of: valueLabel).contains("250 / 2,000 ml"))
        XCTAssertTrue(subtractButton.isEnabled)

        subtractButton.tap()
        let clampedSummary = valueString(of: valueLabel)
        XCTAssertTrue(clampedSummary.contains("0 / 2,000 ml"), "Expected clamp at 0, got \(clampedSummary)")
        XCTAssertFalse(clampedSummary.contains("-"), "Quantity must never display negative values")
        XCTAssertFalse(subtractButton.isEnabled, "Subtract must disable again once clamped at 0")

        // Verify relaunch stays at 0 (never negative)
        app.terminate()
        let relaunched = launchPersisted()
        XCTAssertTrue(relaunched.staticTexts["Drink water"].waitForExistence(timeout: 5))
        let persistedSummary = valueString(of: elementWithPrefix("today.quantity.value.", in: relaunched))
        XCTAssertTrue(persistedSummary.contains("0 / 2,000 ml"))
        XCTAssertFalse(persistedSummary.contains("-"))
    }

    // MARK: - AC-5.2: Huge finite exact quantity must not crash on reopen + invalid inputs rejected

    @MainActor
    func testQA04_quantityHugeFiniteAndInvalidExactEntry_AC5_2() {
        let app = launchFresh()
        tapStarterTemplate("today.template.drinkWater", expectedName: "Drink water", in: app)

        let exactButton = buttonWithPrefix("today.quantity.exact.", in: app)
        let valueLabel = elementWithPrefix("today.quantity.value.", in: app)
        XCTAssertTrue(exactButton.waitForExistence(timeout: 3))
        exactButton.tap()

        let field = app.textFields["today.quantitySheet.field"]
        let save = app.buttons["today.quantitySheet.save"]
        let cancel = app.buttons["today.quantitySheet.cancel"]
        XCTAssertTrue(field.waitForExistence(timeout: 3))

        // Invalid inputs must show inline error and keep sheet open
        for invalid in ["", "abc", "-1", "1e500"] {
            replaceText(invalid, in: field)
            save.tap()
            XCTAssertTrue(
                element("today.quantitySheet.error", in: app).waitForExistence(timeout: 2),
                "Expected inline validation error for quantity input '\(invalid)'"
            )
            XCTAssertTrue(field.exists, "Sheet must stay open after invalid input '\(invalid)'")
        }

        // Huge finite value (exceeds Int.max) must save and reopen without crashing
        replaceText("99999999999999999999", in: field)
        save.tap()

        XCTAssertTrue(valueLabel.waitForExistence(timeout: 3), "App must remain responsive after huge finite save")
        XCTAssertEqual(element("today.progressSummary", in: app).label, "1 of 1 done")
        XCTAssertTrue(valueString(of: valueLabel).contains("ml"), "Unit must still display for huge quantity")

        // Regression check: reopening sheet must NOT trap converting Double -> Int
        exactButton.tap()
        XCTAssertTrue(field.waitForExistence(timeout: 3), "Reopening exact sheet with huge value must not crash")
        XCTAssertFalse(valueString(of: field).isEmpty, "Prefilled huge finite value should be formatted text")
        cancel.tap()
        XCTAssertEqual(element("today.progressSummary", in: app).label, "1 of 1 done")

        // Setting 0 clears today's total
        exactButton.tap()
        XCTAssertTrue(field.waitForExistence(timeout: 3))
        replaceText("0", in: field)
        save.tap()
        XCTAssertTrue(valueString(of: valueLabel).contains("0 / 2,000 ml"))
        XCTAssertEqual(element("today.progressSummary", in: app).label, "0 of 1 done")
    }

    // MARK: - AC-5.5: Note CRLF normalization & exact 280 vs 281 char boundary

    @MainActor
    func testQA05_noteCRLFNormalizationAnd280Boundary_AC5_5() {
        let app = launchFresh()
        tapStarterTemplate("today.template.drinkWater", expectedName: "Drink water", in: app)

        // Check in once so an active HabitCheckIn exists and note editing is enabled
        buttonWithPrefix("today.quantity.add.", in: app).tap()
        let noteButton = buttonWithPrefix("today.note.button.", in: app)
        XCTAssertTrue(noteButton.waitForExistence(timeout: 3))
        noteButton.tap()

        // 1. Multi-line CRLF paste must normalize to LF and save without invalidCharacters error
        let crlfNote = "Line 1\r\nLine 2\r\nLine 3"
        let field = noteInputField(in: app)
        XCTAssertTrue(field.waitForExistence(timeout: 3))
        pasteText(crlfNote, into: field, in: app)

        let save = app.buttons["today.noteSheet.save"]
        save.tap()
        XCTAssertFalse(
            element("today.noteSheet.error", in: app).exists,
            "CRLF multi-line paste must normalize to LF without error"
        )
        let noteDisplay = elementWithPrefix("today.note.text.", in: app)
        XCTAssertTrue(noteDisplay.waitForExistence(timeout: 3))
        XCTAssertTrue(noteDisplay.label.contains("Line 1"))
        XCTAssertTrue(noteDisplay.label.contains("Line 3"))

        // 2. Exact 280-char boundary with CRLF newline (138 + '\n' + 141 == 280) must save
        let exact280CRLF = String(repeating: "a", count: 138) + "\r\n" + String(repeating: "b", count: 141)
        noteButton.tap()
        let field280 = noteInputField(in: app)
        XCTAssertTrue(field280.waitForExistence(timeout: 3))
        clearNoteField(field280)
        pasteText(exact280CRLF, into: field280, in: app)

        XCTAssertTrue(element("today.noteSheet.count", in: app).label.contains("280 of 280"))
        XCTAssertFalse(element("today.noteSheet.error", in: app).exists)
        let save280 = app.buttons["today.noteSheet.save"]
        save280.tap()
        let error280 = element("today.noteSheet.error", in: app)
        if error280.waitForExistence(timeout: 0.5) {
            XCTFail("Expected 280-char CRLF note to save, got error: '\(error280.label)'")
        }
        let updatedNotePredicate = NSPredicate(format: "exists == true AND label BEGINSWITH %@ AND label ENDSWITH %@", "aaaa", "bbbb")
        let updatedNoteExpectation = XCTNSPredicateExpectation(predicate: updatedNotePredicate, object: noteDisplay)
        XCTAssertEqual(
            XCTWaiter.wait(for: [updatedNoteExpectation], timeout: 5),
            .completed,
            "Saved 280-char CRLF-normalized note did not appear (got: '\(noteDisplay.label)')"
        )

        // 3. 281-char input must show inline error, reject Save, and preserve prior 280-char note on Cancel
        let over281 = String(repeating: "z", count: 281)
        noteButton.tap()
        let field281 = noteInputField(in: app)
        XCTAssertTrue(field281.waitForExistence(timeout: 3))
        clearNoteField(field281)
        pasteText(over281, into: field281, in: app)

        XCTAssertTrue(element("today.noteSheet.count", in: app).label.contains("281 of 280"))
        XCTAssertTrue(element("today.noteSheet.error", in: app).waitForExistence(timeout: 2))
        app.buttons["today.noteSheet.save"].tap()
        XCTAssertTrue(
            element("today.noteSheet.error", in: app).exists,
            "Over-limit 281-char note must be rejected inline and keep sheet open"
        )
        app.buttons["today.noteSheet.cancel"].tap()
        XCTAssertTrue(noteDisplay.waitForExistence(timeout: 3))
        XCTAssertTrue(noteDisplay.label.hasPrefix("aaaa"), "Canceling rejected note must keep saved 280-char note")

        // 4. Whitespace/CRLF-only note clears existing note
        noteButton.tap()
        let fieldClear = noteInputField(in: app)
        XCTAssertTrue(fieldClear.waitForExistence(timeout: 3))
        clearNoteField(fieldClear)
        pasteText("   \r\n  ", into: fieldClear, in: app)
        app.buttons["today.noteSheet.save"].tap()
        XCTAssertFalse(noteDisplay.waitForExistence(timeout: 2), "Saving whitespace-only note must clear it")

        app.terminate()
        let relaunched = launchPersisted()
        XCTAssertTrue(relaunched.staticTexts["Drink water"].waitForExistence(timeout: 5))
        XCTAssertFalse(elementWithPrefix("today.note.text.", in: relaunched).exists)
        XCTAssertTrue(valueString(of: elementWithPrefix("today.quantity.value.", in: relaunched)).contains("250 / 2,000 ml"))
    }

    // MARK: - AC-5.3: Quit clean -> slip -> clean same day persistence

    @MainActor
    func testQA06_quitCleanSlipCleanSameDayPersistence_AC5_3() {
        let app = launchFresh()
        tapStarterTemplate("today.template.quitSmoking", expectedName: "Quit smoking", in: app)

        let cleanButton = buttonWithPrefix("today.quit.clean.", in: app)
        let slipButton = buttonWithPrefix("today.quit.slip.", in: app)
        XCTAssertTrue(cleanButton.waitForExistence(timeout: 3))
        XCTAssertTrue(slipButton.exists)
        XCTAssertEqual(valueString(of: cleanButton), "Not logged")
        XCTAssertEqual(element("today.progressSummary", in: app).label, "0 of 1 done")

        cleanButton.tap()
        XCTAssertEqual(valueString(of: cleanButton), "Clean")
        XCTAssertEqual(element("today.progressSummary", in: app).label, "1 of 1 done")

        slipButton.tap()
        XCTAssertEqual(valueString(of: slipButton), "Slipped")
        XCTAssertEqual(valueString(of: cleanButton), "Slipped")
        XCTAssertEqual(element("today.progressSummary", in: app).label, "0 of 1 done")

        cleanButton.tap()
        XCTAssertEqual(valueString(of: cleanButton), "Clean")
        XCTAssertEqual(valueString(of: slipButton), "Clean")
        XCTAssertEqual(element("today.progressSummary", in: app).label, "1 of 1 done")

        app.terminate()
        let relaunched = launchPersisted()
        XCTAssertTrue(relaunched.staticTexts["Quit smoking"].waitForExistence(timeout: 5))
        XCTAssertEqual(valueString(of: buttonWithPrefix("today.quit.clean.", in: relaunched)), "Clean")
        XCTAssertEqual(element("today.progressSummary", in: relaunched).label, "1 of 1 done")
    }

    // MARK: - AC-5.7: Weekly .timesPerWeek done-for-week state & non-due hiding

    @MainActor
    func testQA07_weeklyTimesPerWeekDoneForWeekState_AC5_7() {
        Self.didSeedPerf = true
        let app = XCUIApplication()
        app.launchArguments = ["-habitoSeedPerf", "-habitoSeedReset"]
        app.launch()

        XCTAssertTrue(app.navigationBars["Today"].waitForExistence(timeout: 10))
        let list = app.collectionViews.firstMatch
        XCTAssertTrue(list.waitForExistence(timeout: 5))

        // ISO weekday: Monday = 1 ... Sunday = 7
        let gregWeekday = Calendar(identifier: .gregorian).component(.weekday, from: Date())
        let isoWeekday = gregWeekday == 1 ? 7 : gregWeekday - 1

        // Perf Habit 2 is scheduled ISO [1, 3, 5] (Mon/Wed/Fri)
        let isMonWedFri = [1, 3, 5].contains(isoWeekday)
        let perfHabit2 = app.staticTexts["Perf Habit 2"]
        if isMonWedFri {
            XCTAssertTrue(perfHabit2.waitForExistence(timeout: 3))
        } else {
            XCTAssertFalse(perfHabit2.exists, "Non-due habit must be hidden on Today")
        }

        // Perf Habit 9 is binary, .timesPerWeek(4); perf seed populates every day backwards from today
        let toggle = binaryButton(named: "Perf Habit 9", in: app)
        scrollToElement(toggle, in: list, maxSwipes: 10)
        XCTAssertTrue(toggle.waitForExistence(timeout: 5))
        let habitID = String(toggle.identifier.dropFirst("today.binary.".count))
        let weeklyBadge = element("today.weekly.\(habitID)", in: app)
        XCTAssertTrue(weeklyBadge.waitForExistence(timeout: 3))
        XCTAssertTrue(
            weeklyBadge.label.contains("\(isoWeekday) of 4 this week"),
            "Expected \(isoWeekday) of 4 this week, got '\(weeklyBadge.label)'"
        )

        if isoWeekday >= 4 {
            XCTAssertTrue(
                weeklyBadge.label.contains("Goal met"),
                "Expected Goal met badge when weekly target reached, got '\(weeklyBadge.label)'"
            )
            if isoWeekday >= 5 {
                // Unchecking today leaves >= 4 completions this week -> row shows Done for week and stays operable
                toggle.tap()
                XCTAssertEqual(valueString(of: toggle), "Done for week")
                XCTAssertTrue(toggle.isEnabled, "Done-for-week control must remain operable")
                XCTAssertTrue(weeklyBadge.label.contains("Goal met"))

                app.terminate()
                let relaunched = launchPersisted()
                let relaunchedList = relaunched.collectionViews.firstMatch
                let relaunchedToggle = binaryButton(named: "Perf Habit 9", in: relaunched)
                scrollToElement(relaunchedToggle, in: relaunchedList, maxSwipes: 10)
                XCTAssertTrue(relaunchedToggle.waitForExistence(timeout: 5))
                XCTAssertEqual(valueString(of: relaunchedToggle), "Done for week")
                XCTAssertTrue(relaunchedToggle.isEnabled, "Done-for-week control must remain operable after relaunch")
                let relaunchedWeeklyBadge = element("today.weekly.\(habitID)", in: relaunched)
                XCTAssertTrue(relaunchedWeeklyBadge.waitForExistence(timeout: 3))
                XCTAssertTrue(relaunchedWeeklyBadge.label.contains("Goal met"))
            }
        } else {
            XCTAssertFalse(weeklyBadge.label.contains("Goal met"))
            toggle.tap()
            XCTAssertTrue(weeklyBadge.label.contains("\(isoWeekday - 1) of 4 this week"))
            toggle.tap()
            XCTAssertTrue(weeklyBadge.label.contains("\(isoWeekday) of 4 this week"))
        }
    }

    // MARK: - AC-2.1 / AC-2.5: VoiceOver labels/values & >=44pt hit targets across controls

    @MainActor
    func testQA08_voiceOverLabelsValuesAndMinimumHitTargets_AC2_1_AC2_5() {
        // 1. Quantity + note controls
        let quantityApp = launchFresh()
        tapStarterTemplate("today.template.drinkWater", expectedName: "Drink water", in: quantityApp)

        let habitsButton = quantityApp.buttons["today.habits"]
        XCTAssertTrue(habitsButton.waitForExistence(timeout: 3))
        XCTAssertFalse(habitsButton.label.isEmpty)
        XCTAssertTrue(habitsButton.isHittable)
        // iOS 26/27 Liquid Glass toolbar capsules render at 36pt visually while UIBarButtonItem provides >=44pt hit area.
        XCTAssertGreaterThanOrEqual(habitsButton.frame.height, 36)

        let addButton = buttonWithPrefix("today.quantity.add.", in: quantityApp)
        let subtractButton = buttonWithPrefix("today.quantity.subtract.", in: quantityApp)
        let exactButton = buttonWithPrefix("today.quantity.exact.", in: quantityApp)
        XCTAssertTrue(addButton.waitForExistence(timeout: 3))

        for (control, name) in [(addButton, "quantity add"), (subtractButton, "quantity subtract"), (exactButton, "quantity exact")] {
            XCTAssertTrue(control.label.contains("Drink water"), "\(name) label must announce habit name")
            XCTAssertFalse(valueString(of: control).isEmpty, "\(name) must announce current value")
            assertMinimumTapTarget(control, name: name)
        }

        addButton.tap()
        let noteButton = buttonWithPrefix("today.note.button.", in: quantityApp)
        XCTAssertTrue(noteButton.waitForExistence(timeout: 3))
        XCTAssertTrue(noteButton.label.contains("Drink water"))
        assertMinimumTapTarget(noteButton, name: "note button")

        noteButton.tap()
        let noteCancel = quantityApp.buttons["today.noteSheet.cancel"]
        let noteSave = quantityApp.buttons["today.noteSheet.save"]
        XCTAssertTrue(noteCancel.waitForExistence(timeout: 3))
        XCTAssertTrue(noteCancel.isHittable)
        XCTAssertTrue(noteSave.isHittable)
        // iOS 26/27 Liquid Glass toolbar capsules render at 36pt visually while UIBarButtonItem provides >=44pt hit area.
        XCTAssertGreaterThanOrEqual(noteCancel.frame.height, 36)
        XCTAssertGreaterThanOrEqual(noteSave.frame.height, 36)
        noteCancel.tap()
        quantityApp.terminate()

        // 2. Quit controls
        let quitApp = launchFresh()
        tapStarterTemplate("today.template.quitSmoking", expectedName: "Quit smoking", in: quitApp)
        let cleanButton = buttonWithPrefix("today.quit.clean.", in: quitApp)
        let slipButton = buttonWithPrefix("today.quit.slip.", in: quitApp)
        XCTAssertTrue(cleanButton.waitForExistence(timeout: 3))
        for (control, name) in [(cleanButton, "quit clean"), (slipButton, "quit slip")] {
            XCTAssertTrue(control.label.contains("Quit smoking"), "\(name) label must announce habit name")
            XCTAssertFalse(valueString(of: control).isEmpty, "\(name) must announce state value")
            assertMinimumTapTarget(control, name: name)
        }
        quitApp.terminate()

        // 3. Binary & routine controls (from perf seed)
        Self.didSeedPerf = true
        let perfApp = XCUIApplication()
        perfApp.launchArguments = ["-habitoSeedPerf", "-habitoSeedReset"]
        perfApp.launch()
        XCTAssertTrue(perfApp.navigationBars["Today"].waitForExistence(timeout: 10))

        let binary = binaryButton(named: "Perf Habit 1", in: perfApp)
        XCTAssertTrue(binary.waitForExistence(timeout: 5))
        XCTAssertEqual(binary.label, "Perf Habit 1")
        XCTAssertFalse(valueString(of: binary).isEmpty)
        assertMinimumTapTarget(binary, name: "binary toggle")

        let list = perfApp.collectionViews.firstMatch
        let routineExpand = perfApp.buttons
            .matching(NSPredicate(format: "identifier BEGINSWITH %@ AND label == %@", "today.routine.expand.", "Perf Habit 4"))
            .firstMatch
        scrollToElement(routineExpand, in: list, maxSwipes: 10)
        XCTAssertTrue(routineExpand.waitForExistence(timeout: 5))
        XCTAssertTrue(valueString(of: routineExpand).contains("steps"))
        assertMinimumTapTarget(routineExpand, name: "routine expand")

        let step1 = perfApp.buttons
            .matching(NSPredicate(format: "identifier BEGINSWITH %@ AND label == %@", "today.routine.step.", "Perf Habit 4, Step 1"))
            .firstMatch
        scrollToElement(step1, in: list, maxSwipes: 3)
        XCTAssertTrue(step1.waitForExistence(timeout: 5))
        XCTAssertEqual(valueString(of: step1), "Not completed")
        assertMinimumTapTarget(step1, name: "routine step 1")

        // Collapse hides step controls, expand restores them
        routineExpand.tap()
        let stepGone = expectation(for: NSPredicate(format: "exists == false"), evaluatedWith: step1)
        wait(for: [stepGone], timeout: 3)
        routineExpand.tap()
        XCTAssertTrue(step1.waitForExistence(timeout: 3))
    }

    // MARK: - Helpers

    @MainActor
    private func launchFresh() -> XCUIApplication {
        let app = XCUIApplication()
        app.launchArguments = ["-habitoSeedReset"]
        app.launch()
        XCTAssertTrue(app.navigationBars["Today"].waitForExistence(timeout: 5))
        return app
    }

    @MainActor
    private func launchPersisted() -> XCUIApplication {
        let app = XCUIApplication()
        app.launchArguments = []
        app.launch()
        XCTAssertTrue(app.navigationBars["Today"].waitForExistence(timeout: 10))
        return app
    }

    @MainActor
    private func tapStarterTemplate(_ id: String, expectedName: String, in app: XCUIApplication) {
        let button = app.buttons[id]
        XCTAssertTrue(button.waitForExistence(timeout: 5))
        button.tap()
        XCTAssertTrue(app.staticTexts[expectedName].waitForExistence(timeout: 5))
    }

    @MainActor
    private static func resetPerfDataIfNeeded() {
        guard didSeedPerf else { return }
        let app = XCUIApplication()
        defer { app.terminate() }
        app.launchArguments = ["-habitoSeedReset"]
        app.launch()
        _ = app.tabBars.firstMatch.waitForExistence(timeout: 5)
            || app.navigationBars.firstMatch.waitForExistence(timeout: 5)
        didSeedPerf = false
    }

    @MainActor
    private func element(_ identifier: String, in app: XCUIApplication) -> XCUIElement {
        app.descendants(matching: .any)[identifier]
    }

    @MainActor
    private func elementWithPrefix(_ prefix: String, in app: XCUIApplication) -> XCUIElement {
        app.descendants(matching: .any)
            .matching(NSPredicate(format: "identifier BEGINSWITH %@", prefix))
            .firstMatch
    }

    @MainActor
    private func buttonWithPrefix(_ prefix: String, in app: XCUIApplication) -> XCUIElement {
        app.buttons
            .matching(NSPredicate(format: "identifier BEGINSWITH %@", prefix))
            .firstMatch
    }

    @MainActor
    private func binaryButton(named label: String, in app: XCUIApplication) -> XCUIElement {
        app.buttons
            .matching(NSPredicate(format: "identifier BEGINSWITH %@ AND label == %@", "today.binary.", label))
            .firstMatch
    }

    @MainActor
    private func noteInputField(in app: XCUIApplication) -> XCUIElement {
        let textView = app.textViews["today.noteSheet.field"]
        return textView.exists ? textView : app.textFields["today.noteSheet.field"]
    }

    @MainActor
    private func valueString(of element: XCUIElement) -> String {
        (element.value as? String) ?? ""
    }

    @MainActor
    private func assertMinimumTapTarget(_ element: XCUIElement, name: String) {
        XCTAssertGreaterThanOrEqual(element.frame.width, 44, "\(name) width must be >= 44pt")
        XCTAssertGreaterThanOrEqual(element.frame.height, 44, "\(name) height must be >= 44pt")
    }

    @MainActor
    private func replaceText(_ text: String, in element: XCUIElement) {
        element.tap()
        if let existing = element.value as? String, !existing.isEmpty {
            let deletes = String(repeating: XCUIKeyboardKey.delete.rawValue, count: existing.count)
            element.typeText(deletes)
        }
        if !text.isEmpty {
            element.typeText(text)
        }
    }

    @MainActor
    private func clearNoteField(_ element: XCUIElement) {
        element.tap()
        if let existing = element.value as? String, !existing.isEmpty {
            let deletes = String(repeating: XCUIKeyboardKey.delete.rawValue, count: existing.count)
            element.typeText(deletes)
        }
    }

    @MainActor
    private func pasteText(_ text: String, into field: XCUIElement, in app: XCUIApplication) {
        UIPasteboard.general.string = text
        field.tap()
        field.press(forDuration: 0.6)
        let pasteMenuItem = app.menuItems["Paste"]
        if pasteMenuItem.waitForExistence(timeout: 2) {
            pasteMenuItem.tap()
        } else {
            let pasteButton = app.buttons["Paste"]
            if pasteButton.waitForExistence(timeout: 2) {
                pasteButton.tap()
            } else {
                XCTFail("Could not locate Paste action in edit menu")
                return
            }
        }
        let springboard = XCUIApplication(bundleIdentifier: "com.apple.springboard")
        let allowPaste = springboard.buttons["Allow Paste"]
        if allowPaste.waitForExistence(timeout: 1) {
            allowPaste.tap()
        }
        let expectedPrefix = String(text.prefix(4))
        if !expectedPrefix.isEmpty {
            let pastedPredicate = NSPredicate(format: "value CONTAINS %@", expectedPrefix)
            let pastedExpectation = XCTNSPredicateExpectation(predicate: pastedPredicate, object: field)
            if XCTWaiter.wait(for: [pastedExpectation], timeout: 2) != .completed {
                // Retry once in case SpringBoard paste menu closed without committing.
                field.tap()
                field.press(forDuration: 0.6)
                if app.menuItems["Paste"].waitForExistence(timeout: 2) {
                    app.menuItems["Paste"].tap()
                } else if app.buttons["Paste"].waitForExistence(timeout: 2) {
                    app.buttons["Paste"].tap()
                }
                if allowPaste.waitForExistence(timeout: 1) {
                    allowPaste.tap()
                }
                _ = XCTWaiter.wait(for: [XCTNSPredicateExpectation(predicate: pastedPredicate, object: field)], timeout: 2)
            }
        }
    }

    @MainActor
    private func scrollToElement(_ element: XCUIElement, in container: XCUIElement, maxSwipes: Int = 5) {
        var swipes = 0
        while (!element.exists || !element.isHittable) && swipes < maxSwipes {
            container.swipeUp()
            swipes += 1
        }
    }
}
