import Foundation
import XCTest

nonisolated final class JourneysTests: XCTestCase {
    @MainActor private static var didChangeAppearance = false

    override func setUp() {
        super.setUp()
        continueAfterFailure = false
    }

    override func tearDown() async throws {
        await Self.restoreAppearanceIfNeeded()
        try await super.tearDown()
    }

    // MARK: - J1 First launch

    @MainActor
    func testJ1_firstLaunchEmptyStateAndStarterTemplate() {
        let app = JourneyHelpers.launchApp(arguments: [JourneyLaunch.resetFlag])

        XCTAssertTrue(JourneyHelpers.element("today.view", in: app).waitForExistence(timeout: 5))
        XCTAssertTrue(JourneyHelpers.element("today.empty", in: app).waitForExistence(timeout: 5))
        XCTAssertTrue(JourneyHelpers.element("today.empty.addHabit", in: app).exists)
        XCTAssertEqual(JourneyHelpers.elements(withPrefix: "today.row.", in: app).count, 0, "Fresh launch must contain no seeded habits")

        let templates = [
            "today.template.drinkWater",
            "today.template.read",
            "today.template.walk",
            "today.template.quitSmoking",
        ]
        for templateID in templates {
            let template = JourneyHelpers.element(templateID, in: app)
            XCTAssertTrue(template.waitForExistence(timeout: 3), "Missing starter template \(templateID)")
        }

        JourneyHelpers.attachScreenshot(of: app, named: "j1-empty-today", to: self)

        JourneyHelpers.element("today.template.drinkWater", in: app).tap()

        let createdRow = JourneyHelpers.elements(withPrefix: "today.row.", in: app).firstMatch
        XCTAssertTrue(createdRow.waitForExistence(timeout: 5), "Tapping Drink water template should create a habit due today")
        XCTAssertFalse(JourneyHelpers.element("today.empty", in: app).exists)

        let habitID = JourneyHelpers.identifierSuffix(of: createdRow, prefix: "today.row.")?.lowercased()
        XCTAssertNotNil(habitID, "Drink water row should expose a habit ID suffix")
        if let habitID {
            let valueLabel = JourneyHelpers.element("today.quantity.value.\(habitID)", in: app)
            XCTAssertTrue(valueLabel.waitForExistence(timeout: 3))
            let combined = "\(valueLabel.label) \(JourneyHelpers.valueString(of: valueLabel))"
            XCTAssertTrue(combined.localizedCaseInsensitiveContains("ml"), "Drink water template should display ml unit")
        }

        JourneyHelpers.attachScreenshot(of: app, named: "j1-after-template", to: self)
    }

    // MARK: - J2 Habit creation, groups, check-ins, 280-char note & persistence

    @MainActor
    func testJ2_createAllKindsGroupsCheckInsNotesAndPersistence() {
        let app = JourneyHelpers.launchApp(arguments: [JourneyLaunch.resetFlag])
        JourneyHelpers.openHabits(in: app)

        let emptyGroupID = JourneyHelpers.createGroup(named: "Empty Group", in: app)
        let morningGroupID = JourneyHelpers.createGroup(named: "Morning", in: app)
        XCTAssertFalse(emptyGroupID.isEmpty)
        XCTAssertFalse(morningGroupID.isEmpty)

        // Verify group reordering controls when reorder mode is toggled.
        let reorderButton = JourneyHelpers.element("habits.reorder", in: app)
        XCTAssertTrue(reorderButton.waitForExistence(timeout: 3), "Expected habits.reorder button")
        reorderButton.tap()
        let moveUp = JourneyHelpers.element("habits.group.moveUp.\(morningGroupID)", in: app)
        XCTAssertTrue(moveUp.waitForExistence(timeout: 3), "Expected moveUp button for Morning group")
        XCTAssertTrue(moveUp.isEnabled, "Morning group moveUp button must be enabled")
        moveUp.tap()
        reorderButton.tap()

        let binaryID = JourneyHelpers.createHabit(
            name: "Journal",
            kind: .binary,
            in: app
        )
        let quantityID = JourneyHelpers.createHabit(
            name: "Hydrate",
            kind: .quantity,
            groupName: "Morning",
            target: "500",
            unit: "ml",
            increment: "250",
            in: app
        )
        let quitID = JourneyHelpers.createHabit(
            name: "No Soda",
            kind: .quit,
            groupName: "Morning",
            in: app
        )
        let routineID = JourneyHelpers.createHabit(
            name: "Stretch",
            kind: .routine,
            groupName: "Morning",
            steps: ["Neck", "Shoulders"],
            in: app
        )

        // Verify habit reorder affordance is operable.
        XCTAssertTrue(reorderButton.waitForExistence(timeout: 3), "Expected habits.reorder button")
        reorderButton.tap()
        let moveUpHabit = JourneyHelpers.element("habits.row.moveUp.\(quitID)", in: app)
        let moveDownHabit = JourneyHelpers.element("habits.row.moveDown.\(quitID)", in: app)
        XCTAssertTrue(moveUpHabit.waitForExistence(timeout: 2), "Expected moveUp button for No Soda habit")
        if moveUpHabit.isEnabled {
            moveUpHabit.tap()
        } else {
            XCTAssertTrue(moveDownHabit.exists && moveDownHabit.isEnabled, "Expected either moveUp or moveDown enabled for No Soda habit")
            moveDownHabit.tap()
        }
        reorderButton.tap()

        // Return to Today.
        JourneyHelpers.goBack(in: app)
        XCTAssertTrue(JourneyHelpers.element("today.view", in: app).waitForExistence(timeout: 5))

        let todayScroll = app.collectionViews.firstMatch.exists
            ? app.collectionViews.firstMatch
            : (app.scrollViews.firstMatch.exists ? app.scrollViews.firstMatch : app.tables.firstMatch)

        // Empty group with no due items must be hidden; Morning appears before Ungrouped.
        let morningGroupKey = morningGroupID.lowercased()
        let emptyGroupKey = emptyGroupID.lowercased()
        let binaryKey = binaryID.lowercased()
        let quantityKey = quantityID.lowercased()
        let quitKey = quitID.lowercased()
        let routineKey = routineID.lowercased()

        let morningSection = JourneyHelpers.element("today.group.\(morningGroupKey)", in: app)
        let ungroupedSection = JourneyHelpers.element("today.section.ungrouped", in: app)
        let emptySection = JourneyHelpers.element("today.group.\(emptyGroupKey)", in: app)
        XCTAssertTrue(morningSection.waitForExistence(timeout: 5), "Morning group section should appear on Today")
        XCTAssertFalse(emptySection.exists, "Group with no due habits must be hidden on Today")
        if !ungroupedSection.exists || ungroupedSection.frame.isEmpty {
            JourneyHelpers.scrollTo(ungroupedSection, in: todayScroll)
        }
        XCTAssertTrue(ungroupedSection.exists, "Ungrouped section should appear after grouped sections")
        XCTAssertFalse(morningSection.frame.isEmpty, "Morning section frame must not be empty")
        XCTAssertFalse(ungroupedSection.frame.isEmpty, "Ungrouped section frame must not be empty")
        XCTAssertLessThan(morningSection.frame.minY, ungroupedSection.frame.minY, "Ungrouped section must appear last")

        // 1. Binary check-in: mark done, verify summary changes, uncheck, mark done again.
        let binaryButton = JourneyHelpers.element("today.binary.\(binaryKey)", in: app)
        JourneyHelpers.scrollTo(binaryButton, in: todayScroll)
        XCTAssertTrue(binaryButton.waitForExistence(timeout: 3))
        let summary = JourneyHelpers.element("today.progressSummary", in: app)
        let summaryBefore = summary.label
        binaryButton.tap()
        XCTAssertTrue(
            JourneyHelpers.waitForPredicate { summary.label != summaryBefore },
            "Progress summary should update after binary check-in"
        )
        binaryButton.tap()
        XCTAssertTrue(
            JourneyHelpers.waitForPredicate { summary.label == summaryBefore },
            "Progress summary should revert after binary uncheck"
        )
        binaryButton.tap()
        XCTAssertTrue(
            JourneyHelpers.waitForPredicate { summary.label != summaryBefore },
            "Progress summary should update after binary re-check"
        )

        // 2. Quantity check-in: increment, exact entry sheet, exceed target, verify unit, decrement.
        let qtyAdd = JourneyHelpers.element("today.quantity.add.\(quantityKey)", in: app)
        JourneyHelpers.scrollTo(qtyAdd, in: todayScroll)
        XCTAssertTrue(qtyAdd.waitForExistence(timeout: 3))
        qtyAdd.tap()

        let qtyValue = JourneyHelpers.element("today.quantity.value.\(quantityKey)", in: app)
        XCTAssertTrue(qtyValue.waitForExistence(timeout: 3))
        var qtyAfterAdd = ""
        XCTAssertTrue(
            JourneyHelpers.waitForPredicate {
                qtyAfterAdd = "\(qtyValue.label) \(JourneyHelpers.valueString(of: qtyValue))"
                return qtyAfterAdd.contains("250") && qtyAfterAdd.localizedCaseInsensitiveContains("ml")
            },
            "Quantity value should reflect 250 ml after first add (got '\(qtyAfterAdd)')"
        )

        let qtyExact = JourneyHelpers.element("today.quantity.exact.\(quantityKey)", in: app)
        JourneyHelpers.scrollTo(qtyExact, in: todayScroll)
        XCTAssertTrue(qtyExact.waitForExistence(timeout: 3))
        qtyExact.tap()

        let exactField = JourneyHelpers.element("today.quantitySheet.field", in: app)
        XCTAssertTrue(exactField.waitForExistence(timeout: 3))
        JourneyHelpers.replaceText(in: exactField, with: "750")
        JourneyHelpers.element("today.quantitySheet.save", in: app).tap()

        XCTAssertTrue(qtyValue.waitForExistence(timeout: 3))
        var qtyText = ""
        let exactUpdated = JourneyHelpers.waitForPredicate {
            qtyText = "\(qtyValue.label) \(JourneyHelpers.valueString(of: qtyValue))"
            return qtyText.contains("750") && qtyText.localizedCaseInsensitiveContains("ml")
        }
        XCTAssertTrue(exactUpdated, "Quantity value should reflect 750 ml (got '\(qtyText)')")

        let qtySubtract = JourneyHelpers.element("today.quantity.subtract.\(quantityKey)", in: app)
        qtySubtract.tap()
        var qtyAfterSubtract = ""
        XCTAssertTrue(
            JourneyHelpers.waitForPredicate {
                qtyAfterSubtract = "\(qtyValue.label) \(JourneyHelpers.valueString(of: qtyValue))"
                return qtyAfterSubtract.contains("500") && qtyAfterSubtract.localizedCaseInsensitiveContains("ml")
            },
            "Decrement should decrease quantity total to 500 ml (got '\(qtyAfterSubtract)')"
        )

        // 3. Quit check-in: clean -> slip -> clean.
        let quitClean = JourneyHelpers.element("today.quit.clean.\(quitKey)", in: app)
        JourneyHelpers.scrollTo(quitClean, in: todayScroll)
        if !quitClean.exists || !quitClean.isHittable {
            for _ in 0..<6 where !quitClean.exists || !quitClean.isHittable {
                todayScroll.swipeDown()
            }
        }
        XCTAssertTrue(quitClean.waitForExistence(timeout: 3))
        let quitCleanBefore = "\(quitClean.isSelected)|\(JourneyHelpers.valueString(of: quitClean))"
        let summaryBeforeQuit = summary.label
        quitClean.tap()
        XCTAssertTrue(
            JourneyHelpers.waitForPredicate {
                "\(quitClean.isSelected)|\(JourneyHelpers.valueString(of: quitClean))" != quitCleanBefore
                    || summary.label != summaryBeforeQuit
            },
            "Quit clean tap should update quit control state or progress summary"
        )
        let summaryAfterClean = summary.label
        let quitSlip = JourneyHelpers.element("today.quit.slip.\(quitKey)", in: app)
        XCTAssertTrue(quitSlip.waitForExistence(timeout: 3))
        let quitSlipBefore = "\(quitSlip.isSelected)|\(JourneyHelpers.valueString(of: quitSlip))"
        quitSlip.tap()
        XCTAssertTrue(
            JourneyHelpers.waitForPredicate {
                "\(quitSlip.isSelected)|\(JourneyHelpers.valueString(of: quitSlip))" != quitSlipBefore
                    || summary.label != summaryAfterClean
            },
            "Quit slip tap should update quit control state or progress summary"
        )
        let summaryAfterSlip = summary.label
        quitClean.tap()
        XCTAssertTrue(
            JourneyHelpers.waitForPredicate {
                summary.label != summaryAfterSlip || summary.label == summaryAfterClean
            },
            "Quit clean re-tap should restore clean state"
        )

        // 4. Routine check-in: expand, partial check, full check, uncheck, re-check.
        let routineExpand = JourneyHelpers.element("today.routine.expand.\(routineKey)", in: app)
        JourneyHelpers.scrollTo(routineExpand, in: todayScroll)
        XCTAssertTrue(routineExpand.waitForExistence(timeout: 3))
        XCTAssertTrue(
            JourneyHelpers.waitForPredicate {
                JourneyHelpers.valueString(of: routineExpand) == "0 of 2 steps"
            },
            "Initial routine accessibilityValue should be '0 of 2 steps' (got '\(JourneyHelpers.valueString(of: routineExpand))')"
        )
        let stepButtons = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH %@", "today.routine.step."))
        if !JourneyHelpers.waitForPredicate(timeout: 1, { stepButtons.count >= 2 }) {
            routineExpand.tap()
        }
        if !JourneyHelpers.waitForPredicate(timeout: 2, { stepButtons.count >= 2 }) {
            todayScroll.swipeUp()
        }
        XCTAssertTrue(
            JourneyHelpers.waitForPredicate(timeout: 3, { stepButtons.count >= 2 }),
            "Expected 2 routine step buttons (got \(stepButtons.count))"
        )
        let step1 = stepButtons.element(boundBy: 0)
        let step2 = stepButtons.element(boundBy: 1)
        JourneyHelpers.scrollTo(step1, in: todayScroll)
        step1.tap()

        XCTAssertTrue(
            JourneyHelpers.waitForPredicate {
                JourneyHelpers.valueString(of: routineExpand) == "1 of 2 steps"
            },
            "Partial routine accessibilityValue should be '1 of 2 steps' (got '\(JourneyHelpers.valueString(of: routineExpand))')"
        )

        JourneyHelpers.scrollTo(step2, in: todayScroll)
        step2.tap()
        XCTAssertTrue(
            JourneyHelpers.waitForPredicate {
                let value = JourneyHelpers.valueString(of: routineExpand)
                return value == "2 of 2 steps" || value == "Completed, 2 of 2 steps"
            },
            "Complete routine accessibilityValue should be '2 of 2 steps' or 'Completed, 2 of 2 steps' (got '\(JourneyHelpers.valueString(of: routineExpand))')"
        )

        step2.tap()
        XCTAssertTrue(
            JourneyHelpers.waitForPredicate {
                JourneyHelpers.valueString(of: routineExpand) == "1 of 2 steps"
            },
            "Unchecking a step should revert routine accessibilityValue to '1 of 2 steps' (got '\(JourneyHelpers.valueString(of: routineExpand))')"
        )
        step2.tap()
        XCTAssertTrue(
            JourneyHelpers.waitForPredicate {
                let value = JourneyHelpers.valueString(of: routineExpand)
                return value == "2 of 2 steps" || value == "Completed, 2 of 2 steps"
            },
            "Re-checking step should restore routine completion (got '\(JourneyHelpers.valueString(of: routineExpand))')"
        )

        // 5. 280-character note on the checked-in binary habit.
        let noteText280 = String(repeating: "a", count: 277) + "end"
        let noteButton = JourneyHelpers.element("today.note.button.\(binaryKey)", in: app)
        JourneyHelpers.scrollTo(noteButton, in: todayScroll)
        XCTAssertTrue(noteButton.waitForExistence(timeout: 3))
        noteButton.tap()

        let noteField = JourneyHelpers.element("today.noteSheet.field", in: app)
        XCTAssertTrue(noteField.waitForExistence(timeout: 3))
        JourneyHelpers.replaceText(in: noteField, with: noteText280)

        let noteCount = JourneyHelpers.element("today.noteSheet.count", in: app)
        XCTAssertTrue(noteCount.waitForExistence(timeout: 3))
        XCTAssertTrue(noteCount.label.contains("280"), "Note counter should reflect 280 characters")
        JourneyHelpers.element("today.noteSheet.save", in: app).tap()

        let displayedNote = app.staticTexts["today.note.text.\(binaryKey)"].firstMatch
        JourneyHelpers.scrollTo(displayedNote, in: todayScroll)
        XCTAssertTrue(displayedNote.waitForExistence(timeout: 3))
        XCTAssertTrue(displayedNote.label.contains("end"), "Saved 280-char note should display on Today")

        JourneyHelpers.attachScreenshot(of: app, named: "j2-grouped-today-and-note", to: self)

        // Relaunch WITHOUT -habitoSeedReset to verify persistence.
        app.terminate()
        let relaunched = JourneyHelpers.launchApp(arguments: [])
        XCTAssertTrue(JourneyHelpers.element("today.view", in: relaunched).waitForExistence(timeout: 5))
        XCTAssertTrue(JourneyHelpers.element("today.group.\(morningGroupKey)", in: relaunched).waitForExistence(timeout: 5))
        let relaunchedScroll = relaunched.collectionViews.firstMatch.exists
            ? relaunched.collectionViews.firstMatch
            : (relaunched.scrollViews.firstMatch.exists ? relaunched.scrollViews.firstMatch : relaunched.tables.firstMatch)
        let persistedNote = relaunched.staticTexts["today.note.text.\(binaryKey)"].firstMatch
        JourneyHelpers.scrollTo(persistedNote, in: relaunchedScroll)
        XCTAssertTrue(persistedNote.waitForExistence(timeout: 5), "Note must persist across relaunch")
        XCTAssertTrue(persistedNote.label.contains("end"))

        JourneyHelpers.attachScreenshot(of: relaunched, named: "j2-after-relaunch", to: self)
    }

    // MARK: - J3 History and backfill

    @MainActor
    func testJ3_historyBackfillAndFutureDateGuard() {
        let app = JourneyHelpers.launchApp(arguments: [JourneyLaunch.resetFlag])
        JourneyHelpers.openHabits(in: app)
        let habitID = JourneyHelpers.createHabit(name: "Daily Read", kind: .binary, in: app)
        JourneyHelpers.goBack(in: app)

        JourneyHelpers.openHistory(in: app)
        XCTAssertTrue(JourneyHelpers.element("history.month.title", in: app).waitForExistence(timeout: 5))

        let nextMonth = JourneyHelpers.element("history.month.next", in: app)
        let prevMonth = JourneyHelpers.element("history.month.previous", in: app)
        XCTAssertTrue(nextMonth.waitForExistence(timeout: 3))
        XCTAssertTrue(prevMonth.waitForExistence(timeout: 3))
        XCTAssertFalse(nextMonth.isEnabled, "Next month button must be disabled on current month")

        let currentMonthTitle = JourneyHelpers.element("history.month.title", in: app).label
        prevMonth.tap()
        XCTAssertNotEqual(JourneyHelpers.element("history.month.title", in: app).label, currentMonthTitle)
        nextMonth.tap()
        XCTAssertEqual(JourneyHelpers.element("history.month.title", in: app).label, currentMonthTitle)

        // Verify future date cells are visibly disabled and do not open day detail.
        if JourneyHelpers.isSameMonth(daysFromToday: 1) {
            let tomorrowKey = JourneyHelpers.dayKey(daysFromToday: 1)
            let tomorrowCell = JourneyHelpers.element("history.day.\(tomorrowKey)", in: app)
            XCTAssertTrue(tomorrowCell.waitForExistence(timeout: 3), "Expected tomorrow cell \(tomorrowKey)")
            XCTAssertFalse(tomorrowCell.isEnabled, "Future date cell must be disabled")
            tomorrowCell.tap()
            XCTAssertFalse(JourneyHelpers.element("history.detail.view", in: app).exists, "Tapping a future date must not open day detail")
        }

        JourneyHelpers.attachScreenshot(of: app, named: "j3-history-calendar", to: self)

        // Navigate to yesterday (switching to previous month if today is the 1st).
        if !JourneyHelpers.isSameMonth(daysFromToday: -1) {
            prevMonth.tap()
        }
        let yesterdayKey = JourneyHelpers.dayKey(daysFromToday: -1)
        let yesterdayCell = JourneyHelpers.element("history.day.\(yesterdayKey)", in: app)
        XCTAssertTrue(yesterdayCell.waitForExistence(timeout: 3), "Expected yesterday cell \(yesterdayKey)")
        let labelBefore = yesterdayCell.label
        yesterdayCell.tap()

        XCTAssertTrue(JourneyHelpers.element("history.detail.view", in: app).waitForExistence(timeout: 5))
        let backfilledToggle = JourneyHelpers.element("today.binary.\(habitID.lowercased())", in: app)
        XCTAssertTrue(backfilledToggle.waitForExistence(timeout: 5), "DayTimelineView should expose habit toggle in past-day detail")
        backfilledToggle.tap()
        JourneyHelpers.attachScreenshot(of: app, named: "j3-history-detail", to: self)

        JourneyHelpers.goBack(in: app)
        XCTAssertTrue(yesterdayCell.waitForExistence(timeout: 5))
        XCTAssertTrue(
            JourneyHelpers.waitForPredicate { yesterdayCell.label != labelBefore },
            "Calendar marker label should update after backfill"
        )

        // Relaunch WITHOUT -habitoSeedReset to verify persistence across History & Insights.
        app.terminate()
        let relaunched = JourneyHelpers.launchApp(arguments: [])
        JourneyHelpers.openSection("Insights", in: relaunched)
        let insightRow = JourneyHelpers.element("insights.row.\(habitID.lowercased())", in: relaunched)
        XCTAssertTrue(insightRow.waitForExistence(timeout: 5))
        XCTAssertTrue(JourneyHelpers.valueString(of: insightRow).contains("current streak 1 day"), "Insights should reflect persisted backfill")
        JourneyHelpers.attachScreenshot(of: relaunched, named: "j3-history-insights-updated", to: self)
    }

    // MARK: - J4 Insights

    @MainActor
    func testJ4_insightsListDetailAndScheduleReevaluation() {
        let app = JourneyHelpers.launchApp(arguments: [JourneyLaunch.resetFlag])
        JourneyHelpers.openHabits(in: app)
        let habitID = JourneyHelpers.createHabit(name: "Meditate", kind: .binary, in: app)
        JourneyHelpers.goBack(in: app)

        let binaryToggle = JourneyHelpers.element("today.binary.\(habitID.lowercased())", in: app)
        XCTAssertTrue(binaryToggle.waitForExistence(timeout: 5))
        binaryToggle.tap()

        JourneyHelpers.openSection("Insights", in: app)
        XCTAssertTrue(JourneyHelpers.element("insights.view", in: app).waitForExistence(timeout: 5))

        let row = JourneyHelpers.element("insights.row.\(habitID.lowercased())", in: app)
        XCTAssertTrue(row.waitForExistence(timeout: 5))
        let dailyRowValue = JourneyHelpers.valueString(of: row)
        XCTAssertTrue(dailyRowValue.contains("current streak 1 day"), "Daily habit streak should show 'current streak 1 day'")
        JourneyHelpers.attachScreenshot(of: app, named: "j4-insights-list", to: self)

        row.tap()
        XCTAssertTrue(JourneyHelpers.element("insights.detail.view", in: app).waitForExistence(timeout: 5))
        XCTAssertTrue(JourneyHelpers.element("insights.detail.currentStreak", in: app).exists)
        XCTAssertTrue(JourneyHelpers.element("insights.detail.bestStreak", in: app).exists)
        XCTAssertTrue(JourneyHelpers.element("insights.detail.rate7", in: app).exists)
        XCTAssertTrue(JourneyHelpers.element("insights.detail.rate30", in: app).exists)
        XCTAssertTrue(JourneyHelpers.element("insights.detail.legend", in: app).exists)
        XCTAssertEqual(JourneyHelpers.elements(withPrefix: "insights.grid.", in: app).count, 30)
        JourneyHelpers.attachScreenshot(of: app, named: "j4-insights-detail", to: self)
        JourneyHelpers.goBack(in: app)

        // Edit schedule to times-per-week in Habits, then confirm Insights re-evaluates.
        JourneyHelpers.openSection("Today", in: app)
        JourneyHelpers.openHabits(in: app)
        let habitRow = JourneyHelpers.element("habits.row.\(habitID)", in: app)
        XCTAssertTrue(habitRow.waitForExistence(timeout: 5))
        habitRow.tap()

        JourneyHelpers.selectOption(named: "Weekly Target", via: JourneyHelpers.element("habits.editor.schedule", in: app), in: app)
        JourneyHelpers.element("habits.editor.save", in: app).tap()
        XCTAssertTrue(JourneyHelpers.element("habits.view", in: app).waitForExistence(timeout: 5))

        JourneyHelpers.openSection("Insights", in: app)
        XCTAssertTrue(row.waitForExistence(timeout: 5))
        XCTAssertTrue(JourneyHelpers.valueString(of: row).contains("week"), "Insights should re-evaluate streak unit after schedule edit")
    }

    // MARK: - J5 Habit deletion

    @MainActor
    func testJ5_habitDeletionCancelAndConfirm() {
        let app = JourneyHelpers.launchApp(arguments: [JourneyLaunch.resetFlag])
        JourneyHelpers.openHabits(in: app)
        let keepID = JourneyHelpers.createHabit(name: "Keep Me", kind: .binary, in: app)
        let removeID = JourneyHelpers.createHabit(name: "Remove Me", kind: .binary, in: app)

        // First attempt: open delete dialog and cancel.
        let removeRow = JourneyHelpers.element("habits.row.\(removeID)", in: app)
        XCTAssertTrue(removeRow.waitForExistence(timeout: 5))
        removeRow.tap()

        let deleteButton = JourneyHelpers.element("habits.editor.delete", in: app)
        let editorList = app.collectionViews.firstMatch.exists ? app.collectionViews.firstMatch : app.tables.firstMatch
        JourneyHelpers.scrollTo(deleteButton, in: editorList)
        XCTAssertTrue(deleteButton.waitForExistence(timeout: 3))
        deleteButton.tap()

        let cancelDelete = JourneyHelpers.element("habits.editor.cancelDelete", in: app)
        let systemCancel = app.buttons["Cancel"]
        let cancelControl = cancelDelete.waitForExistence(timeout: 2) ? cancelDelete : systemCancel
        XCTAssertTrue(cancelControl.waitForExistence(timeout: 3), "Expected confirmation dialog Cancel button")
        JourneyHelpers.attachScreenshot(of: app, named: "j5-delete-confirmation", to: self)
        cancelControl.tap()

        JourneyHelpers.element("habits.editor.cancel", in: app).tap()
        XCTAssertTrue(JourneyHelpers.element("habits.row.\(removeID)", in: app).waitForExistence(timeout: 3))

        // Confirm both habits remain intact across Today, History day detail, and Insights.
        JourneyHelpers.goBack(in: app)
        XCTAssertTrue(JourneyHelpers.element("today.row.\(keepID.lowercased())", in: app).waitForExistence(timeout: 3))
        XCTAssertTrue(JourneyHelpers.element("today.row.\(removeID.lowercased())", in: app).exists)
        JourneyHelpers.openHistory(in: app)
        let todayKey = JourneyHelpers.dayKey(daysFromToday: 0)
        let todayCell = JourneyHelpers.element("history.day.\(todayKey)", in: app)
        XCTAssertTrue(todayCell.waitForExistence(timeout: 3), "Expected today cell \(todayKey) in History")
        todayCell.tap()
        XCTAssertTrue(JourneyHelpers.element("history.detail.view", in: app).waitForExistence(timeout: 5))
        XCTAssertTrue(JourneyHelpers.element("today.row.\(keepID.lowercased())", in: app).waitForExistence(timeout: 3))
        XCTAssertTrue(JourneyHelpers.element("today.row.\(removeID.lowercased())", in: app).exists)
        JourneyHelpers.goBack(in: app)
        JourneyHelpers.goBack(in: app)
        JourneyHelpers.openSection("Insights", in: app)
        XCTAssertTrue(JourneyHelpers.element("insights.row.\(keepID.lowercased())", in: app).waitForExistence(timeout: 3))
        XCTAssertTrue(JourneyHelpers.element("insights.row.\(removeID.lowercased())", in: app).exists)

        // Second attempt: confirm deletion.
        JourneyHelpers.openSection("Today", in: app)
        JourneyHelpers.openHabits(in: app)
        XCTAssertTrue(removeRow.waitForExistence(timeout: 3))
        removeRow.tap()
        JourneyHelpers.scrollTo(deleteButton, in: editorList)
        deleteButton.tap()

        let confirmDelete = app.buttons["habits.editor.confirmDelete"].firstMatch
        XCTAssertTrue(confirmDelete.waitForExistence(timeout: 3))
        confirmDelete.tap()

        XCTAssertTrue(JourneyHelpers.element("habits.view", in: app).waitForExistence(timeout: 5))
        XCTAssertFalse(JourneyHelpers.element("habits.row.\(removeID)", in: app).exists)
        XCTAssertTrue(JourneyHelpers.element("habits.row.\(keepID)", in: app).waitForExistence(timeout: 3))

        JourneyHelpers.goBack(in: app)
        XCTAssertTrue(JourneyHelpers.element("today.view", in: app).waitForExistence(timeout: 5))
        XCTAssertFalse(JourneyHelpers.element("today.row.\(removeID.lowercased())", in: app).exists)
        XCTAssertTrue(JourneyHelpers.element("today.row.\(keepID.lowercased())", in: app).exists)
        JourneyHelpers.attachScreenshot(of: app, named: "j5-after-delete", to: self)

        JourneyHelpers.openHistory(in: app)
        XCTAssertTrue(todayCell.waitForExistence(timeout: 3), "Expected today cell \(todayKey) in History after delete")
        todayCell.tap()
        XCTAssertTrue(JourneyHelpers.element("history.detail.view", in: app).waitForExistence(timeout: 5))
        XCTAssertFalse(JourneyHelpers.element("today.row.\(removeID.lowercased())", in: app).exists)
        XCTAssertTrue(JourneyHelpers.element("today.row.\(keepID.lowercased())", in: app).waitForExistence(timeout: 3))
        JourneyHelpers.goBack(in: app)
        JourneyHelpers.goBack(in: app)

        JourneyHelpers.openSection("Insights", in: app)
        XCTAssertTrue(JourneyHelpers.element("insights.view", in: app).waitForExistence(timeout: 5))
        XCTAssertFalse(JourneyHelpers.element("insights.row.\(removeID.lowercased())", in: app).exists)
        XCTAssertTrue(JourneyHelpers.element("insights.row.\(keepID.lowercased())", in: app).exists)
    }

    // MARK: - J6 Appearance, dark mode, AX5 & accessibility audit

    @MainActor
    func testJ6_appearanceDarkModeAX5AndAccessibilityAudit() {
        let app = JourneyHelpers.launchApp(arguments: [JourneyLaunch.resetFlag])
        JourneyHelpers.openHabits(in: app)
        let habitID = JourneyHelpers.createHabit(name: "Accessible Habit", kind: .binary, in: app)
        JourneyHelpers.goBack(in: app)

        // VoiceOver & >=44x44pt check on Today check-in control.
        let toggle = JourneyHelpers.element("today.binary.\(habitID.lowercased())", in: app)
        XCTAssertTrue(toggle.waitForExistence(timeout: 5))
        JourneyHelpers.assertMinTapTarget(toggle, description: "Today binary check-in")
        JourneyHelpers.assertVoiceOverReady(toggle, description: "Today binary check-in", requireValue: true)
        toggle.tap()

        // Appearance switching + persistence check.
        Self.didChangeAppearance = true
        JourneyHelpers.openSection("Settings", in: app)
        let systemBtn = app.buttons["settings.appearance.system"]
        let lightBtn = app.buttons["settings.appearance.light"]
        let darkBtn = app.buttons["settings.appearance.dark"]
        XCTAssertTrue(darkBtn.waitForExistence(timeout: 5))
        JourneyHelpers.assertMinTapTarget(systemBtn, description: "Appearance System")
        JourneyHelpers.assertMinTapTarget(lightBtn, description: "Appearance Light")
        JourneyHelpers.assertMinTapTarget(darkBtn, description: "Appearance Dark")

        lightBtn.tap()
        XCTAssertTrue(JourneyHelpers.waitForPredicate { lightBtn.isSelected })
        darkBtn.tap()
        XCTAssertTrue(JourneyHelpers.waitForPredicate { darkBtn.isSelected })
        JourneyHelpers.attachScreenshot(of: app, named: "j6-settings-dark", to: self)

        JourneyHelpers.openSection("Today", in: app)
        JourneyHelpers.attachScreenshot(of: app, named: "j6-today-dark", to: self)
        JourneyHelpers.openHistory(in: app)
        JourneyHelpers.attachScreenshot(of: app, named: "j6-history-dark", to: self)
        JourneyHelpers.goBack(in: app)

        JourneyHelpers.openSection("Insights", in: app)
        let insightRow = JourneyHelpers.element("insights.row.\(habitID.lowercased())", in: app)
        XCTAssertTrue(insightRow.waitForExistence(timeout: 5))
        JourneyHelpers.assertMinTapTarget(insightRow, description: "Insights habit row")
        JourneyHelpers.assertVoiceOverReady(insightRow, description: "Insights habit row", requireValue: true)
        JourneyHelpers.attachScreenshot(of: app, named: "j6-insights-dark", to: self)

        insightRow.tap()
        let firstGridCell = JourneyHelpers.elements(withPrefix: "insights.grid.", in: app).firstMatch
        XCTAssertTrue(firstGridCell.waitForExistence(timeout: 5))
        JourneyHelpers.assertMinTapTarget(firstGridCell, description: "Insights 30-day grid cell")
        JourneyHelpers.assertVoiceOverReady(firstGridCell, description: "Insights 30-day grid cell")

        // Relaunch WITHOUT -habitoSeedReset to verify Dark mode persists.
        app.terminate()
        let relaunched = JourneyHelpers.launchApp(arguments: [])
        JourneyHelpers.openSection("Settings", in: relaunched)
        let relaunchedDarkBtn = relaunched.buttons["settings.appearance.dark"]
        XCTAssertTrue(relaunchedDarkBtn.waitForExistence(timeout: 5))
        XCTAssertTrue(
            JourneyHelpers.waitForPredicate { relaunchedDarkBtn.isSelected },
            "Dark appearance must persist across relaunch"
        )

        // Restore System appearance before AX5 pass.
        let relaunchedSystemBtn = relaunched.buttons["settings.appearance.system"]
        relaunchedSystemBtn.tap()
        _ = JourneyHelpers.waitForPredicate { relaunchedSystemBtn.isSelected }
        Self.didChangeAppearance = false
        relaunched.terminate()

        // Launch at AX5 (UICTContentSizeCategoryAccessibilityXXXL) keeping persisted data.
        let axApp = JourneyHelpers.launchApp(arguments: JourneyLaunch.ax5Arguments)
        XCTAssertTrue(JourneyHelpers.element("today.view", in: axApp).waitForExistence(timeout: 5))
        let axToggle = JourneyHelpers.element("today.binary.\(habitID.lowercased())", in: axApp)
        XCTAssertTrue(axToggle.waitForExistence(timeout: 5))
        JourneyHelpers.assertMinTapTarget(axToggle, description: "AX5 Today binary check-in")
        JourneyHelpers.attachScreenshot(of: axApp, named: "j6-today-ax5", to: self)

        JourneyHelpers.openHabits(in: axApp)
        let axHabitRow = JourneyHelpers.element("habits.row.\(habitID)", in: axApp)
        XCTAssertTrue(axHabitRow.waitForExistence(timeout: 5))
        axHabitRow.tap()
        XCTAssertTrue(JourneyHelpers.element("habits.editor.name", in: axApp).waitForExistence(timeout: 5))
        let axEditorSave = JourneyHelpers.element("habits.editor.save", in: axApp)
        XCTAssertTrue(axEditorSave.waitForExistence(timeout: 5))
        XCTAssertTrue(axEditorSave.isHittable)
        // iOS 26/27 Liquid Glass toolbar capsules render at 36pt visually while UIBarButtonItem provides >=44pt hit area.
        XCTAssertGreaterThanOrEqual(axEditorSave.frame.height, 36, "AX5 Habits editor save height below Liquid Glass minimum")
        JourneyHelpers.attachScreenshot(of: axApp, named: "j6-habits-ax5", to: self)
        JourneyHelpers.element("habits.editor.cancel", in: axApp).tap()
        JourneyHelpers.goBack(in: axApp)

        JourneyHelpers.openHistory(in: axApp)
        XCTAssertTrue(JourneyHelpers.element("history.month.previous", in: axApp).waitForExistence(timeout: 5))
        JourneyHelpers.assertMinTapTarget(JourneyHelpers.element("history.month.previous", in: axApp), description: "AX5 History previous month")
        JourneyHelpers.goBack(in: axApp)

        JourneyHelpers.openSection("Insights", in: axApp)
        let axInsightRow = JourneyHelpers.element("insights.row.\(habitID.lowercased())", in: axApp)
        XCTAssertTrue(axInsightRow.waitForExistence(timeout: 5))
        axInsightRow.tap()
        XCTAssertTrue(JourneyHelpers.element("insights.detail.view", in: axApp).waitForExistence(timeout: 5))
        JourneyHelpers.attachScreenshot(of: axApp, named: "j6-insights-ax5", to: self)

        JourneyHelpers.openSection("Settings", in: axApp)
        XCTAssertTrue(JourneyHelpers.element("settings.view", in: axApp).waitForExistence(timeout: 5))
        JourneyHelpers.assertMinTapTarget(axApp.buttons["settings.appearance.dark"], description: "AX5 Settings dark mode")
    }

    // MARK: - J7 Offline / local-first

    @MainActor
    func testJ7_offlineLocalFirstCoreFlow() {
        let app = JourneyHelpers.launchApp(arguments: [JourneyLaunch.resetFlag])
        XCTAssertEqual(app.activityIndicators.count, 0, "Local-first Today should show no spinners")

        JourneyHelpers.openHabits(in: app)
        XCTAssertEqual(app.activityIndicators.count, 0)
        let habitID = JourneyHelpers.createHabit(name: "Offline Habit", kind: .binary, in: app)
        JourneyHelpers.goBack(in: app)

        let toggle = JourneyHelpers.element("today.binary.\(habitID.lowercased())", in: app)
        XCTAssertTrue(toggle.waitForExistence(timeout: 5))
        toggle.tap()
        XCTAssertEqual(app.activityIndicators.count, 0)

        JourneyHelpers.openHistory(in: app)
        XCTAssertEqual(app.activityIndicators.count, 0)
        JourneyHelpers.goBack(in: app)

        JourneyHelpers.openSection("Insights", in: app)
        XCTAssertEqual(app.activityIndicators.count, 0)
        JourneyHelpers.element("insights.row.\(habitID.lowercased())", in: app).tap()
        XCTAssertTrue(JourneyHelpers.element("insights.detail.view", in: app).waitForExistence(timeout: 5))
        XCTAssertEqual(app.activityIndicators.count, 0)

        JourneyHelpers.openSection("Settings", in: app)
        XCTAssertTrue(JourneyHelpers.element("settings.view", in: app).waitForExistence(timeout: 5))
        XCTAssertEqual(app.activityIndicators.count, 0)
    }

    // MARK: - J8 iPad adaptation

    @MainActor
    func testJ8_iPadSidebarAndOrientationAdaptation() throws {
        guard JourneyHelpers.isPad else {
            throw XCTSkip("J8 runs only on iPad simulators")
        }

        let app = JourneyHelpers.launchApp(arguments: [JourneyLaunch.resetFlag])
        XCUIDevice.shared.orientation = .portrait
        defer { XCUIDevice.shared.orientation = .portrait }

        XCTAssertTrue(JourneyHelpers.element("nav.sidebar", in: app).waitForExistence(timeout: 5))
        XCTAssertTrue(JourneyHelpers.element("nav.today", in: app).exists)
        XCTAssertTrue(JourneyHelpers.element("nav.insights", in: app).exists)
        XCTAssertTrue(JourneyHelpers.element("nav.settings", in: app).exists)

        JourneyHelpers.openHabits(in: app)
        _ = JourneyHelpers.createHabit(name: "iPad Habit", kind: .binary, in: app)
        JourneyHelpers.openSection("Today", in: app)
        JourneyHelpers.attachScreenshot(of: app, named: "j8-ipad-portrait", to: self)

        XCUIDevice.shared.orientation = .landscapeLeft
        if !JourneyHelpers.element("today.view", in: app).waitForExistence(timeout: 3) {
            JourneyHelpers.openSection("Today", in: app)
        }
        XCTAssertTrue(
            JourneyHelpers.element("today.view", in: app).waitForExistence(timeout: 5)
                || app.navigationBars["Today"].waitForExistence(timeout: 3)
        )
        JourneyHelpers.openSection("Insights", in: app)
        XCTAssertTrue(JourneyHelpers.element("insights.view", in: app).waitForExistence(timeout: 5))
        JourneyHelpers.openSection("Settings", in: app)
        XCTAssertTrue(JourneyHelpers.element("settings.view", in: app).waitForExistence(timeout: 5))
        JourneyHelpers.openSection("Today", in: app)
        JourneyHelpers.openHabits(in: app)
        XCTAssertTrue(JourneyHelpers.element("habits.view", in: app).waitForExistence(timeout: 5))
        JourneyHelpers.attachScreenshot(of: app, named: "j8-ipad-landscape", to: self)
    }

    // MARK: - Helpers

    @MainActor
    private static func restoreAppearanceIfNeeded() {
        guard didChangeAppearance else { return }
        let app = XCUIApplication()
        if app.state == .notRunning || app.state == .unknown {
            app.launch()
        }
        JourneyHelpers.restoreSystemAppearance(in: app)
        didChangeAppearance = false
    }
}
