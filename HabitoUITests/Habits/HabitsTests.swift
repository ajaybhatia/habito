import XCTest

nonisolated final class HabitsTests: XCTestCase {
    override func setUp() {
        super.setUp()
        continueAfterFailure = false
    }

    @MainActor
    func testCreateEditAndDeleteAllFourHabitKindsAndPersistence() {
        let suffix = uniqueSuffix()
        let groupName = "Suite \(suffix)"
        let binaryName = "Read \(suffix)"
        let binaryEditedName = "Read Nightly \(suffix)"
        let quantityName = "Water \(suffix)"
        let quitName = "No Sugar \(suffix)"
        let routineName = "Morning \(suffix)"

        let app = launchHabits()
        createGroup(named: groupName, in: app)

        // Binary (Daily)
        openNewHabit(in: app)
        enterText(binaryName, into: app.textFields["habits.editor.name"].firstMatch, dismissKeyboard: true)
        selectGroup(groupName, in: app)
        selectColor("coral", in: app)
        selectIcon("flame.fill", in: app)
        tapSaveHabit(in: app)
        XCTAssertTrue(waitForHabitRow(named: binaryName, in: app))

        // Quantity (Weekdays)
        openNewHabit(in: app)
        enterText(quantityName, into: app.textFields["habits.editor.name"].firstMatch, dismissKeyboard: true)
        selectKind("Quantity", in: app)
        replaceText("8", in: app.textFields["habits.editor.quantityTarget"].firstMatch)
        enterText("cups", into: app.textFields["habits.editor.quantityUnit"].firstMatch)
        replaceText("1", in: app.textFields["habits.editor.quantityIncrement"].firstMatch)
        selectScheduleSegment("Weekdays", in: app)
        // Toggle off Tue (2) and Thu (4), keeping Mon/Wed/Fri.
        tapElement(app.buttons["habits.editor.weekday.2"].firstMatch, in: app)
        tapElement(app.buttons["habits.editor.weekday.4"].firstMatch, in: app)
        selectGroup(groupName, in: app)
        selectColor("indigo", in: app)
        selectIcon("drop.fill", in: app)
        tapSaveHabit(in: app)
        XCTAssertTrue(waitForHabitRow(named: quantityName, in: app))

        // Quit (Weekly Target)
        openNewHabit(in: app)
        enterText(quitName, into: app.textFields["habits.editor.name"].firstMatch, dismissKeyboard: true)
        selectKind("Quit / Avoid", in: app)
        selectScheduleSegment("Weekly Target", in: app)
        replaceText("5", in: app.textFields["habits.editor.timesPerWeek"].firstMatch)
        selectGroup(groupName, in: app)
        selectColor("amber", in: app)
        selectIcon("nosign", in: app)
        tapSaveHabit(in: app)
        XCTAssertTrue(waitForHabitRow(named: quitName, in: app))

        // Routine (ordered steps)
        openNewHabit(in: app)
        enterText(routineName, into: app.textFields["habits.editor.name"].firstMatch, dismissKeyboard: true)
        selectKind("Routine", in: app)
        addStep("Brush teeth", in: app)
        addStep("Stretch", in: app)
        selectGroup(groupName, in: app)
        selectColor("forest", in: app)
        selectIcon("checklist", in: app)
        tapSaveHabit(in: app)
        XCTAssertTrue(waitForHabitRow(named: routineName, in: app))

        // Relaunch and confirm persistence of all four kinds and schedule summaries
        app.terminate()
        let relaunched = launchHabits()
        XCTAssertTrue(waitForHabitRow(named: binaryName, in: relaunched))
        XCTAssertTrue(waitForHabitRow(named: quantityName, in: relaunched))
        XCTAssertTrue(waitForHabitRow(named: quitName, in: relaunched))
        XCTAssertTrue(waitForHabitRow(named: routineName, in: relaunched))

        XCTAssertTrue(habitRow(named: quantityName, in: relaunched).label.contains("8 cups"))
        XCTAssertTrue(habitRow(named: quantityName, in: relaunched).label.contains("Mon, Wed, Fri"))
        XCTAssertTrue(habitRow(named: quitName, in: relaunched).label.contains("5 times per week"))
        XCTAssertTrue(habitRow(named: routineName, in: relaunched).label.contains("2 steps"))

        // Edit binary habit name, icon, color and verify updatedAt advances
        openHabit(named: binaryName, in: relaunched)
        let updatedAtBefore = scrollToElement(relaunched.descendants(matching: .any)["habits.editor.updatedAt"].firstMatch, in: relaunched).label
        scrollToElement(relaunched.textFields["habits.editor.name"].firstMatch, in: relaunched, scrollUp: true)
        replaceText(binaryEditedName, in: relaunched.textFields["habits.editor.name"].firstMatch, dismissKeyboard: true)
        selectColor("plum", in: relaunched)
        selectIcon("star.fill", in: relaunched)
        tapSaveHabit(in: relaunched)
        XCTAssertTrue(waitForHabitRow(named: binaryEditedName, in: relaunched))

        relaunched.terminate()
        let afterEdit = launchHabits()
        openHabit(named: binaryEditedName, in: afterEdit)
        let updatedAtAfter = scrollToElement(afterEdit.descendants(matching: .any)["habits.editor.updatedAt"].firstMatch, in: afterEdit).label
        XCTAssertNotEqual(updatedAtBefore, updatedAtAfter, "Editing a habit must update its modification time")
        XCTAssertTrue(scrollToElement(afterEdit.buttons["habits.editor.color.plum"], in: afterEdit).isSelected)
        XCTAssertTrue(scrollToElement(afterEdit.buttons["habits.editor.icon.star.fill"], in: afterEdit).isSelected)

        // Cancel delete leaves habit intact
        tapElement(afterEdit.buttons["habits.editor.delete"].firstMatch, in: afterEdit)
        dismissConfirmationDialog(cancelIdentifier: "habits.editor.cancelDelete", in: afterEdit)
        afterEdit.buttons["habits.editor.cancel"].firstMatch.tap()
        XCTAssertTrue(waitForHabitRow(named: binaryEditedName, in: afterEdit))

        // Confirm delete removes target habit while leaving others intact
        deleteHabit(named: binaryEditedName, in: afterEdit)
        XCTAssertFalse(habitRow(named: binaryEditedName, in: afterEdit).exists)
        XCTAssertTrue(habitRow(named: quantityName, in: afterEdit).exists)
        XCTAssertTrue(habitRow(named: quitName, in: afterEdit).exists)
        XCTAssertTrue(habitRow(named: routineName, in: afterEdit).exists)

        deleteHabit(named: quantityName, in: afterEdit)
        deleteHabit(named: quitName, in: afterEdit)
        deleteHabit(named: routineName, in: afterEdit)
        deleteGroup(named: groupName, in: afterEdit)
    }

    @MainActor
    func testInlineValidationRejectsInvalidInputWithoutSaving() {
        let app = launchHabits()
        openNewHabit(in: app)

        // Blank name
        tapSaveHabit(in: app)
        assertEditorErrorContains("Habit name cannot be empty.", in: app)

        // Name > 60 characters
        let longName = String(repeating: "a", count: 61)
        enterText(longName, into: app.textFields["habits.editor.name"])
        tapSaveHabit(in: app)
        assertEditorErrorContains("60 characters or fewer", in: app)

        // Quantity target <= 0, increment <= 0, empty unit
        replaceText("Valid \(uniqueSuffix())", in: app.textFields["habits.editor.name"])
        selectKind("Quantity", in: app)
        enterText("cups", into: app.textFields["habits.editor.quantityUnit"])
        replaceText("0", in: app.textFields["habits.editor.quantityTarget"])
        tapSaveHabit(in: app)
        assertEditorErrorContains("Target must be greater than zero.", in: app)

        replaceText("2", in: app.textFields["habits.editor.quantityTarget"])
        replaceText("0", in: app.textFields["habits.editor.quantityIncrement"])
        tapSaveHabit(in: app)
        assertEditorErrorContains("Increment must be greater than zero.", in: app)

        replaceText("1", in: app.textFields["habits.editor.quantityIncrement"])
        replaceText("   ", in: app.textFields["habits.editor.quantityUnit"])
        tapSaveHabit(in: app)
        assertEditorErrorContains("Unit label cannot be empty.", in: app)

        // No weekday selected
        selectKind("Yes / No", in: app)
        selectScheduleSegment("Weekdays", in: app)
        for day in 1...5 {
            tapElement(app.buttons["habits.editor.weekday.\(day)"], in: app)
        }
        tapSaveHabit(in: app)
        assertEditorErrorContains("Select at least one weekday.", in: app)

        // Weekly target outside 1...7
        selectScheduleSegment("Weekly Target", in: app)
        replaceText("0", in: app.textFields["habits.editor.timesPerWeek"])
        tapSaveHabit(in: app)
        assertEditorErrorContains("between 1 and 7", in: app)

        replaceText("8", in: app.textFields["habits.editor.timesPerWeek"])
        tapSaveHabit(in: app)
        assertEditorErrorContains("between 1 and 7", in: app)

        // Routine with no steps
        selectScheduleSegment("Daily", in: app)
        selectKind("Routine", in: app)
        tapSaveHabit(in: app)
        assertEditorErrorContains("at least one step", in: app)

        // Blank step title when adding
        tapElement(app.buttons["habits.editor.step.add"], in: app)
        assertEditorErrorContains("Step title cannot be empty.", in: app)

        // Blank step title inside existing draft step
        addStep("First step", in: app)
        let firstStepField = scrollToElement(app.textFields["habits.editor.step.title.0"], in: app)
        replaceText("   ", in: firstStepField)
        tapSaveHabit(in: app)
        assertEditorErrorContains("Step title cannot be empty.", in: app)

        app.buttons["habits.editor.cancel"].tap()

        // Group validation
        tapElement(app.buttons["habits.addGroup"], in: app)
        XCTAssertTrue(app.navigationBars["New Group"].waitForExistence(timeout: 3))
        app.buttons["habits.groupEditor.save"].tap()
        assertGroupEditorErrorContains("Group name cannot be empty.", in: app)

        let longGroupName = String(repeating: "g", count: 41)
        enterText(longGroupName, into: app.textFields["habits.groupEditor.name"])
        app.buttons["habits.groupEditor.save"].tap()
        assertGroupEditorErrorContains("40 characters or fewer", in: app)

        app.buttons["habits.groupEditor.cancel"].tap()
    }

    @MainActor
    func testRoutineStepLifecycleAddRenameReorderDeletePersists() {
        let suffix = uniqueSuffix()
        let groupName = "Steps \(suffix)"
        let routineName = "Bedtime \(suffix)"
        let app = launchHabits()
        createGroup(named: groupName, in: app)

        openNewHabit(in: app)
        enterText(routineName, into: app.textFields["habits.editor.name"].firstMatch, dismissKeyboard: true)
        selectKind("Routine", in: app)
        addStep("First", in: app)
        addStep("Second", in: app)
        selectGroup(groupName, in: app)
        tapSaveHabit(in: app)
        XCTAssertTrue(waitForHabitRow(named: routineName, in: app))

        // Open existing routine (live step mode)
        openHabit(named: routineName, in: app)
        addStep("Third", in: app)
        XCTAssertTrue(scrollToElement(app.buttons["habits.editor.step.rename.2"], in: app).label.contains("Third"))

        // Rename "Second" -> "Middle"
        tapElement(app.buttons["habits.editor.step.rename.1"], in: app)
        XCTAssertTrue(app.navigationBars["Rename Step"].waitForExistence(timeout: 3))
        replaceText("Middle", in: app.textFields["habits.editor.step.renameField"])
        app.buttons["habits.editor.step.renameSave"].tap()
        XCTAssertTrue(scrollToElement(app.buttons["habits.editor.step.rename.1"], in: app).label.contains("Middle"))

        // Reorder: move "Third" (index 2) up -> ["First", "Third", "Middle"]
        tapElement(app.buttons["habits.editor.step.moveUp.2"], in: app)
        XCTAssertTrue(app.buttons["habits.editor.step.rename.1"].label.contains("Third"))
        XCTAssertTrue(app.buttons["habits.editor.step.rename.2"].label.contains("Middle"))

        // Delete down to 1 step; refusing deletion of last remaining step
        tapElement(app.buttons["habits.editor.step.delete.0"], in: app)
        tapElement(app.buttons["habits.editor.step.delete.1"], in: app)
        XCTAssertTrue(app.buttons["habits.editor.step.rename.0"].label.contains("Third"))
        tapElement(app.buttons["habits.editor.step.delete.0"], in: app)
        assertEditorErrorContains("at least one step", in: app)

        // Add "Final" and move above "Third" -> ["Final", "Third"]
        addStep("Final", in: app)
        let moveFinalUp = scrollToElement(app.buttons["habits.editor.step.moveUp.1"], in: app, scrollUp: true)
        moveFinalUp.tap()
        app.buttons["habits.editor.save"].tap()
        XCTAssertTrue(waitForHabitRow(named: routineName, in: app))

        // Relaunch and verify persisted step order
        app.terminate()
        let relaunched = launchHabits()
        openHabit(named: routineName, in: relaunched)
        XCTAssertTrue(scrollToElement(relaunched.buttons["habits.editor.step.rename.0"], in: relaunched).label.contains("Final"))
        XCTAssertTrue(scrollToElement(relaunched.buttons["habits.editor.step.rename.1"], in: relaunched).label.contains("Third"))

        tapElement(relaunched.buttons["habits.editor.delete"].firstMatch, in: relaunched)
        relaunched.buttons["habits.editor.confirmDelete"].firstMatch.tap()
        deleteGroup(named: groupName, in: relaunched)
    }

    @MainActor
    func testGroupLifecycleMembershipReorderAndEmptyHint() {
        let suffix = uniqueSuffix()
        let groupA = "Morning \(suffix)"
        let groupARenamed = "AM \(suffix)"
        let groupB = "Evening \(suffix)"
        let habitA = "Journal \(suffix)"
        let habitB = "Tea \(suffix)"

        let app = launchHabits()
        createGroup(named: groupA, in: app)
        createGroup(named: groupB, in: app)

        XCTAssertTrue(app.staticTexts.containing(NSPredicate(format: "label CONTAINS %@", "No habits in this group yet.")).firstMatch.waitForExistence(timeout: 3))

        // Rename group A
        let menuA = groupMenuButton(named: groupA, in: app)
        XCTAssertTrue(menuA.waitForExistence(timeout: 3))
        menuA.tap()
        app.buttons["Rename Group"].tap()
        XCTAssertTrue(app.navigationBars["Rename Group"].waitForExistence(timeout: 3))
        replaceText(groupARenamed, in: app.textFields["habits.groupEditor.name"])
        app.buttons["habits.groupEditor.save"].tap()
        XCTAssertTrue(app.staticTexts[groupARenamed].waitForExistence(timeout: 3))

        // Create habits assigned to each group
        createHabit(named: habitA, groupName: groupARenamed, in: app)
        createHabit(named: habitB, groupName: groupB, in: app)

        XCTAssertTrue(app.staticTexts.containing(NSPredicate(format: "label CONTAINS %@ AND label CONTAINS %@", groupARenamed, "0 of 1 done")).firstMatch.waitForExistence(timeout: 3))
        XCTAssertTrue(app.staticTexts.containing(NSPredicate(format: "label CONTAINS %@ AND label CONTAINS %@", groupB, "0 of 1 done")).firstMatch.waitForExistence(timeout: 3))

        // Move habitA from AM to Evening; verify AM becomes empty again and habitA appears only once
        openHabit(named: habitA, in: app)
        selectGroup(groupB, in: app)
        tapSaveHabit(in: app)

        XCTAssertTrue(app.staticTexts.containing(NSPredicate(format: "label CONTAINS %@ AND label CONTAINS %@", groupARenamed, "Empty")).firstMatch.waitForExistence(timeout: 3))
        XCTAssertTrue(app.staticTexts.containing(NSPredicate(format: "label CONTAINS %@ AND label CONTAINS %@", groupB, "0 of 2 done")).firstMatch.waitForExistence(timeout: 3))
        let habitAMatches = app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", "\(habitA),"))
        XCTAssertEqual(habitAMatches.count, 1, "A habit must appear in at most one group")

        // Reorder habits and groups
        app.buttons["habits.reorder"].tap()
        let moveHabitBUp = scrollToElement(
            app.buttons.matching(NSPredicate(format: "label == %@", "Move \(habitB) up")).firstMatch,
            in: app
        )
        moveHabitBUp.tap()

        let moveGroupBUp = scrollToElement(
            app.buttons.matching(NSPredicate(format: "label == %@", "Move group \(groupB) up")).firstMatch,
            in: app
        )
        moveGroupBUp.tap()
        app.buttons["habits.reorder"].tap()

        // Relaunch and verify group and habit order persist
        app.terminate()
        let relaunched = launchHabits()
        let headerB = scrollToElement(relaunched.staticTexts[groupB].firstMatch, in: relaunched)
        let headerA = scrollToElement(relaunched.staticTexts[groupARenamed].firstMatch, in: relaunched)
        XCTAssertLessThan(headerB.frame.minY, headerA.frame.minY, "Group order must persist after relaunch")

        let rowB = scrollToElement(habitRow(named: habitB, in: relaunched), in: relaunched)
        let rowA = scrollToElement(habitRow(named: habitA, in: relaunched), in: relaunched)
        XCTAssertLessThan(rowB.frame.minY, rowA.frame.minY, "Habit order must persist after relaunch")

        // Delete Evening: cancel leaves it intact, confirm keeps member habits ungrouped
        scrollToElement(groupMenuButton(named: groupB, in: relaunched), in: relaunched, scrollUp: true).tap()
        relaunched.buttons["Delete Group"].firstMatch.tap()
        dismissConfirmationDialog(cancelIdentifier: "habits.group.cancelDelete", in: relaunched)
        XCTAssertTrue(relaunched.staticTexts[groupB].exists)

        deleteGroup(named: groupB, in: relaunched)
        XCTAssertTrue(relaunched.staticTexts[groupB].waitForNonExistence(timeout: 3))
        let ungroupedHeader = scrollToElement(
            relaunched.staticTexts["habits.section.ungrouped"].firstMatch,
            in: relaunched,
            scrollUp: true,
            maxSwipes: 20
        )
        XCTAssertEqual(ungroupedHeader.label, "Ungrouped")
        XCTAssertTrue(waitForHabitRow(named: habitA, in: relaunched))
        XCTAssertTrue(waitForHabitRow(named: habitB, in: relaunched))

        // Clean up
        deleteHabit(named: habitA, in: relaunched)
        deleteHabit(named: habitB, in: relaunched)
        deleteGroup(named: groupARenamed, in: relaunched)
    }

    @MainActor
    func testEditingHabitPreservesRecordedCheckInsAcrossRelaunch() {
        let app = XCUIApplication()
        app.launchArguments = ["-habitoDebugHabitsView", "-habitoSeedPerf", "-habitoSeedReset"]
        app.launch()
        XCTAssertTrue(app.navigationBars["Habits"].waitForExistence(timeout: 15))

        openHabit(named: "Perf Habit 1", in: app)
        let beforeLabel = scrollToElement(app.descendants(matching: .any)["habits.editor.checkInCount"].firstMatch, in: app).label
        let beforeCount = extractInteger(from: beforeLabel)
        XCTAssertGreaterThan(beforeCount, 0, "Seeded habit must have recorded check-ins")

        scrollToElement(app.textFields["habits.editor.name"].firstMatch, in: app, scrollUp: true)
        replaceText("Perf Habit 1 Edited", in: app.textFields["habits.editor.name"].firstMatch, dismissKeyboard: true)
        selectKind("Quantity", in: app)
        replaceText("5", in: app.textFields["habits.editor.quantityTarget"].firstMatch)
        enterText("min", into: app.textFields["habits.editor.quantityUnit"].firstMatch)
        replaceText("1", in: app.textFields["habits.editor.quantityIncrement"].firstMatch)
        selectScheduleSegment("Weekdays", in: app)
        tapSaveHabit(in: app)
        XCTAssertTrue(waitForHabitRow(named: "Perf Habit 1 Edited", in: app))

        // Relaunch without reset flag
        app.terminate()
        let relaunched = launchHabits()
        openHabit(named: "Perf Habit 1 Edited", in: relaunched)
        let afterLabel = scrollToElement(relaunched.descendants(matching: .any)["habits.editor.checkInCount"].firstMatch, in: relaunched).label
        let afterCount = extractInteger(from: afterLabel)
        XCTAssertEqual(afterCount, beforeCount, "Editing schedule, kind, or target must preserve recorded check-ins")
        let targetField = scrollToElement(relaunched.textFields["habits.editor.quantityTarget"].firstMatch, in: relaunched, scrollUp: true)
        let unitField = scrollToElement(relaunched.textFields["habits.editor.quantityUnit"].firstMatch, in: relaunched)
        XCTAssertEqual(targetField.value as? String, "5")
        XCTAssertEqual(unitField.value as? String, "min")
        relaunched.buttons["habits.editor.cancel"].firstMatch.tap()
    }

    @MainActor
    func testAccessibilityHitTargetsLightDarkAndAX5Screenshots() {
        let suffix = uniqueSuffix()
        XCUIDevice.shared.appearance = .light
        let lightApp = launchHabits()
        createGroup(named: "Health \(suffix)", in: lightApp)
        createHabit(named: "Walk \(suffix)", groupName: "Health \(suffix)", in: lightApp)

        let defaultRowHeight = habitRow(named: "Walk \(suffix)", in: lightApp).frame.height
        attachScreenshot(lightApp, name: "habits-list-light")
        openNewHabit(in: lightApp)
        selectScheduleSegment("Weekdays", in: lightApp)
        let nameCell = lightApp.cells.containing(.textField, identifier: "habits.editor.name").firstMatch
        assertMinHeight(nameCell.exists ? nameCell : lightApp.textFields["habits.editor.name"].firstMatch, name: "Name field row")
        assertMinHeight(lightApp.buttons["habits.editor.weekday.1"].firstMatch, name: "Monday chip")
        assertMinHeight(lightApp.buttons["habits.editor.color.teal"].firstMatch, name: "Teal swatch")
        attachScreenshot(lightApp, name: "habit-editor-light")
        lightApp.buttons["habits.editor.cancel"].firstMatch.tap()
        lightApp.terminate()

        // Dark mode screenshot
        XCUIDevice.shared.appearance = .dark
        let darkApp = launchHabits()
        attachScreenshot(darkApp, name: "habits-list-dark")
        openNewHabit(in: darkApp)
        attachScreenshot(darkApp, name: "habit-editor-dark")
        darkApp.buttons["habits.editor.cancel"].tap()
        darkApp.terminate()
        XCUIDevice.shared.appearance = .light

        // AX5 screenshot & operability check
        let axApp = XCUIApplication()
        axApp.launchArguments = [
            "-habitoDebugHabitsView",
            "-UIPreferredContentSizeCategoryName",
            "UICTContentSizeCategoryAccessibilityXXXL",
        ]
        axApp.launch()
        XCTAssertTrue(axApp.navigationBars["Habits"].waitForExistence(timeout: 5))
        let axRow = scrollToElement(habitRow(named: "Walk \(suffix)", in: axApp), in: axApp)
        XCTAssertGreaterThan(axRow.frame.height, defaultRowHeight, "AX5 row height must grow beyond default size")
        attachScreenshot(axApp, name: "habits-list-ax5")

        openNewHabit(in: axApp)
        selectScheduleSegment("Weekdays", in: axApp)
        let weekdayButton = scrollToElement(axApp.buttons["habits.editor.weekday.1"], in: axApp)
        assertMinHeight(weekdayButton, name: "AX5 Monday chip")
        attachScreenshot(axApp, name: "habit-editor-ax5")
        axApp.buttons["habits.editor.cancel"].tap()

        // Clean up seeded test data
        axApp.terminate()
        let cleanupApp = launchHabits()
        deleteHabit(named: "Walk \(suffix)", in: cleanupApp)
        deleteGroup(named: "Health \(suffix)", in: cleanupApp)
    }

    // MARK: - Helpers

    @MainActor
    private func launchHabits() -> XCUIApplication {
        let app = XCUIApplication()
        app.launchArguments = ["-habitoDebugHabitsView"]
        app.launch()
        XCTAssertTrue(app.navigationBars["Habits"].waitForExistence(timeout: 8))
        return app
    }

    private func uniqueSuffix() -> String {
        String(UUID().uuidString.prefix(5))
    }

    @MainActor
    private func openNewHabit(in app: XCUIApplication) {
        let addButton = app.buttons["habits.addHabit"]
        XCTAssertTrue(addButton.waitForExistence(timeout: 5))
        addButton.tap()
        XCTAssertTrue(app.navigationBars["New Habit"].waitForExistence(timeout: 3))
    }

    @MainActor
    private func tapSaveHabit(in app: XCUIApplication) {
        let saveButton = app.buttons["habits.editor.save"]
        XCTAssertTrue(saveButton.waitForExistence(timeout: 3))
        saveButton.tap()
    }

    @MainActor
    private func createHabit(named name: String, groupName: String? = nil, in app: XCUIApplication) {
        openNewHabit(in: app)
        enterText(name, into: app.textFields["habits.editor.name"].firstMatch, dismissKeyboard: true)
        if let groupName {
            selectGroup(groupName, in: app)
        }
        tapSaveHabit(in: app)
        XCTAssertTrue(waitForHabitRow(named: name, in: app))
    }

    @MainActor
    private func createGroup(named name: String, in app: XCUIApplication) {
        let addGroup = app.buttons["habits.addGroup"]
        XCTAssertTrue(addGroup.waitForExistence(timeout: 5))
        addGroup.tap()
        XCTAssertTrue(app.navigationBars["New Group"].waitForExistence(timeout: 3))
        enterText(name, into: app.textFields["habits.groupEditor.name"])
        app.buttons["habits.groupEditor.save"].tap()
        XCTAssertTrue(app.staticTexts[name].waitForExistence(timeout: 3))
    }

    @MainActor
    private func habitRow(named name: String, in app: XCUIApplication) -> XCUIElement {
        app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", "\(name),")).firstMatch
    }

    @MainActor
    private func waitForHabitRow(named name: String, in app: XCUIApplication, timeout: TimeInterval = 5) -> Bool {
        let row = habitRow(named: name, in: app)
        if row.waitForExistence(timeout: timeout) {
            return true
        }
        return scrollToElementIfFound(row, in: app)
    }

    @MainActor
    private func openHabit(named name: String, in app: XCUIApplication) {
        let row = habitRow(named: name, in: app)
        let target = scrollToElement(row, in: app)
        target.tap()
        XCTAssertTrue(app.navigationBars["Edit Habit"].waitForExistence(timeout: 3))
    }

    @MainActor
    private func deleteGroup(named name: String, in app: XCUIApplication) {
        let menu = scrollToElement(groupMenuButton(named: name, in: app), in: app, scrollUp: true, maxSwipes: 20)
        menu.tap()
        let deleteItem = app.buttons["Delete Group"].firstMatch
        XCTAssertTrue(deleteItem.waitForExistence(timeout: 3))
        deleteItem.tap()
        let confirm = app.buttons["habits.group.confirmDelete"].firstMatch
        XCTAssertTrue(confirm.waitForExistence(timeout: 3))
        confirm.tap()
    }

    @MainActor
    private func deleteHabit(named name: String, in app: XCUIApplication) {
        openHabit(named: name, in: app)
        tapElement(app.buttons["habits.editor.delete"].firstMatch, in: app)
        let confirm = app.buttons["habits.editor.confirmDelete"].firstMatch
        XCTAssertTrue(confirm.waitForExistence(timeout: 3))
        confirm.tap()
        XCTAssertTrue(app.navigationBars["Habits"].waitForExistence(timeout: 3))
    }

    @MainActor
    private func groupMenuButton(named name: String, in app: XCUIApplication) -> XCUIElement {
        app.buttons["Options for group \(name)"].firstMatch
    }

    @MainActor
    private func selectKind(_ displayName: String, in app: XCUIApplication) {
        let picker = scrollToElement(app.buttons["habits.editor.kind"].firstMatch, in: app)
        picker.tap()
        let choice = app.buttons[displayName].firstMatch
        XCTAssertTrue(choice.waitForExistence(timeout: 3))
        choice.tap()
    }

    @MainActor
    private func selectGroup(_ groupName: String, in app: XCUIApplication) {
        let picker = scrollToElement(app.buttons["habits.editor.group"].firstMatch, in: app)
        picker.tap()
        let choice = app.buttons[groupName].firstMatch
        XCTAssertTrue(choice.waitForExistence(timeout: 3))
        choice.tap()
    }

    @MainActor
    private func selectScheduleSegment(_ title: String, in app: XCUIApplication) {
        let segmented = scrollToElement(app.segmentedControls["habits.editor.schedule"].firstMatch, in: app)
        segmented.buttons[title].tap()
    }

    @MainActor
    private func selectColor(_ colorName: String, in app: XCUIApplication) {
        tapElement(app.buttons["habits.editor.color.\(colorName)"].firstMatch, in: app)
    }

    @MainActor
    private func selectIcon(_ iconRawValue: String, in app: XCUIApplication) {
        tapElement(app.buttons["habits.editor.icon.\(iconRawValue)"].firstMatch, in: app)
    }

    @MainActor
    private func addStep(_ title: String, in app: XCUIApplication) {
        let field = scrollToElement(app.textFields["habits.editor.step.newTitle"].firstMatch, in: app)
        enterText(title, into: field)
        let addButton = app.buttons["habits.editor.step.add"].firstMatch
        if addButton.waitForExistence(timeout: 2), addButton.isHittable {
            addButton.tap()
        } else {
            tapElement(addButton, in: app)
        }
    }

    @MainActor
    private func enterText(_ text: String, into field: XCUIElement, dismissKeyboard: Bool = false) {
        XCTAssertTrue(field.waitForExistence(timeout: 3))
        field.tap()
        field.typeText(text)
        if dismissKeyboard {
            dismissKeyboardIfPresent(in: field)
        }
    }

    @MainActor
    private func dismissConfirmationDialog(cancelIdentifier: String, in app: XCUIApplication) {
        let byID = app.buttons[cancelIdentifier].firstMatch
        if byID.waitForExistence(timeout: 1.5) {
            byID.tap()
            return
        }
        for label in ["Cancel", "Dismiss", "Close"] {
            let button = app.buttons[label].firstMatch
            if button.exists {
                button.tap()
                return
            }
        }
        let popoverDismiss = app.otherElements["PopoverDismissRegion"].firstMatch
        if popoverDismiss.exists {
            popoverDismiss.tap()
            return
        }
        app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.12)).tap()
    }

    @MainActor
    private func replaceText(_ text: String, in field: XCUIElement, dismissKeyboard: Bool = false) {
        let app = XCUIApplication()
        XCTAssertTrue(field.waitForExistence(timeout: 3))
        field.tap()
        if let current = field.value as? String, !current.isEmpty {
            field.doubleTap()
            let selectAll = app.menuItems["Select All"].firstMatch
            if selectAll.waitForExistence(timeout: 0.8) {
                selectAll.tap()
                field.typeText(XCUIKeyboardKey.delete.rawValue)
            } else {
                // Fallback: move cursor to the trailing edge and backspace all characters.
                let end = field.coordinate(withNormalizedOffset: CGVector(dx: 0.98, dy: 0.5))
                end.tap()
                let deleteString = String(repeating: XCUIKeyboardKey.delete.rawValue, count: current.count + 2)
                field.typeText(deleteString)
            }
        }
        field.typeText(text)
        if dismissKeyboard {
            dismissKeyboardIfPresent(in: field)
        }
    }

    @MainActor
    private func dismissKeyboardIfPresent(in field: XCUIElement) {
        // Send Return to close `.submitLabel(.done)` fields without touching unrelated buttons.
        if field.exists {
            let app = XCUIApplication()
            let doneKey = app.keyboards.buttons["Done"]
            if doneKey.exists {
                doneKey.tap()
            }
        }
    }

    @MainActor
    private func tapElement(_ element: XCUIElement, in app: XCUIApplication) {
        let found = scrollToElement(element, in: app)
        found.tap()
    }

    @MainActor
    @discardableResult
    private func scrollToElement(
        _ element: XCUIElement,
        in app: XCUIApplication,
        scrollUp: Bool = false,
        maxSwipes: Int = 6
    ) -> XCUIElement {
        if element.waitForExistence(timeout: 1.5) {
            return element
        }
        let target = activeScrollContainer(in: app)
        for _ in 0..<maxSwipes {
            if element.exists {
                return element
            }
            if scrollUp {
                target.swipeDown(velocity: .fast)
            } else {
                target.swipeUp(velocity: .fast)
            }
        }
        XCTAssertTrue(element.waitForExistence(timeout: 2), "Could not find element \(element)")
        return element
    }

    @MainActor
    private func scrollToElementIfFound(
        _ element: XCUIElement,
        in app: XCUIApplication,
        maxSwipes: Int = 20
    ) -> Bool {
        if element.exists { return true }
        let target = activeScrollContainer(in: app)
        for _ in 0..<maxSwipes {
            if element.exists { return true }
            target.swipeUp(velocity: .fast)
        }
        return element.exists
    }

    @MainActor
    private func activeScrollContainer(in app: XCUIApplication) -> XCUIElement {
        let sheetCollection = app.sheets.collectionViews.firstMatch
        if sheetCollection.exists {
            return sheetCollection
        }
        let collections = app.collectionViews
        if collections.count > 1 {
            return collections.element(boundBy: collections.count - 1)
        }
        return collections.firstMatch.exists ? collections.firstMatch : app
    }

    @MainActor
    private func assertEditorErrorContains(_ expected: String, in app: XCUIApplication) {
        let error = app.descendants(matching: .any)["habits.editor.error"].firstMatch
        XCTAssertTrue(error.waitForExistence(timeout: 3), "Expected inline editor error containing '\(expected)'")
        XCTAssertTrue(error.label.contains(expected), "Expected '\(expected)' in '\(error.label)'")
    }

    @MainActor
    private func assertGroupEditorErrorContains(_ expected: String, in app: XCUIApplication) {
        let error = app.descendants(matching: .any)["habits.groupEditor.error"].firstMatch
        XCTAssertTrue(error.waitForExistence(timeout: 3), "Expected inline group error containing '\(expected)'")
        XCTAssertTrue(error.label.contains(expected), "Expected '\(expected)' in '\(error.label)'")
    }

    @MainActor
    private func assertMinHeight(_ element: XCUIElement, name: String) {
        XCTAssertTrue(element.exists, "\(name) must exist")
        XCTAssertGreaterThanOrEqual(element.frame.height, 44, "\(name) must meet 44pt minimum hit target height")
    }

    private func extractInteger(from text: String) -> Int {
        let digits = text.filter(\.isNumber)
        return Int(digits) ?? 0
    }

    @MainActor
    private func attachScreenshot(_ app: XCUIApplication, name: String) {
        let attachment = XCTAttachment(screenshot: app.screenshot())
        attachment.name = name
        attachment.lifetime = .keepAlways
        add(attachment)
    }
}
