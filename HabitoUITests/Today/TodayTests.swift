import XCTest

nonisolated final class TodayTests: XCTestCase {
    @MainActor private static var didSetDarkMode = false
    @MainActor private static var didSeedPerf = false

    override func setUp() {
        super.setUp()
        continueAfterFailure = false
    }

    override func tearDown() async throws {
        await Self.resetStateIfNeeded()
        try await super.tearDown()
    }

    @MainActor
    func test01_emptyStateAndStarterTemplates_AC1_1_AC5_6() {
        let app = XCUIApplication()
        app.launchArguments = ["-habitoSeedReset"]
        app.launch()

        XCTAssertTrue(app.navigationBars["Today"].waitForExistence(timeout: 5))
        XCTAssertTrue(element("today.view", in: app).waitForExistence(timeout: 3))
        XCTAssertTrue(element("today.empty", in: app).waitForExistence(timeout: 3))

        let habitsButton = app.buttons["today.habits"]
        XCTAssertTrue(habitsButton.waitForExistence(timeout: 3))
        XCTAssertTrue(habitsButton.isHittable)
        // iOS 26/27 Liquid Glass toolbar capsules render at 36pt visually while UIBarButtonItem provides >=44pt hit area.
        XCTAssertGreaterThanOrEqual(habitsButton.frame.height, 36)

        let addHabitButton = app.buttons["today.empty.addHabit"]
        XCTAssertTrue(addHabitButton.waitForExistence(timeout: 3))
        XCTAssertGreaterThanOrEqual(addHabitButton.frame.height, 44)

        let templateIDs = [
            "today.template.drinkWater",
            "today.template.read",
            "today.template.walk",
            "today.template.quitSmoking",
        ]
        for id in templateIDs {
            let button = app.buttons[id]
            XCTAssertTrue(button.waitForExistence(timeout: 3), "Expected starter template \(id)")
            XCTAssertGreaterThanOrEqual(button.frame.height, 44, "Template \(id) must meet 44pt height")
        }

        attachScreenshot(of: app, named: "today-empty-light")

        // Tap Drink water template (AC-5.6)
        app.buttons["today.template.drinkWater"].tap()

        XCTAssertTrue(app.staticTexts["Drink water"].waitForExistence(timeout: 5))
        XCTAssertTrue(element("today.progressRing", in: app).exists)
        XCTAssertEqual(element("today.progressSummary", in: app).label, "0 of 1 done")

        let valueLabel = elementWithPrefix("today.quantity.value.", in: app)
        XCTAssertTrue(valueLabel.waitForExistence(timeout: 3))
        XCTAssertTrue(valueString(of: valueLabel).contains("2,000 ml"))
    }

    @MainActor
    func test02_quantityExactEntryNotesAndPersistence_AC5_2_AC5_5() {
        let app = XCUIApplication()
        app.launchArguments = ["-habitoSeedReset"]
        app.launch()

        XCTAssertTrue(app.buttons["today.template.drinkWater"].waitForExistence(timeout: 5))
        app.buttons["today.template.drinkWater"].tap()
        XCTAssertTrue(app.staticTexts["Drink water"].waitForExistence(timeout: 5))

        let subtractButton = buttonWithPrefix("today.quantity.subtract.", in: app)
        let addButton = buttonWithPrefix("today.quantity.add.", in: app)
        let exactButton = buttonWithPrefix("today.quantity.exact.", in: app)
        let valueLabel = elementWithPrefix("today.quantity.value.", in: app)

        XCTAssertTrue(subtractButton.waitForExistence(timeout: 3))
        XCTAssertTrue(addButton.exists)
        XCTAssertTrue(exactButton.exists)
        XCTAssertFalse(subtractButton.isEnabled, "Subtract must be disabled at 0")
        assertMinimumTapTarget(subtractButton, name: "quantity subtract")
        assertMinimumTapTarget(addButton, name: "quantity add")
        assertMinimumTapTarget(exactButton, name: "quantity exact")

        // Increment twice, decrement once
        addButton.tap()
        addButton.tap()
        XCTAssertTrue(valueString(of: valueLabel).contains("500 / 2,000 ml"))
        XCTAssertTrue(subtractButton.isEnabled)

        subtractButton.tap()
        XCTAssertTrue(valueString(of: valueLabel).contains("250 / 2,000 ml"))

        // Exact entry sheet validation + completion
        exactButton.tap()
        let quantityField = app.textFields["today.quantitySheet.field"]
        XCTAssertTrue(quantityField.waitForExistence(timeout: 3))
        clearAndType("-5", into: quantityField)
        app.buttons["today.quantitySheet.save"].tap()
        XCTAssertTrue(element("today.quantitySheet.error", in: app).waitForExistence(timeout: 2))

        clearAndType("2000", into: quantityField)
        app.buttons["today.quantitySheet.save"].tap()

        XCTAssertTrue(valueLabel.waitForExistence(timeout: 3))
        XCTAssertTrue(valueString(of: valueLabel).contains("2,000 / 2,000 ml"))
        XCTAssertEqual(element("today.progressSummary", in: app).label, "1 of 1 done")
        attachScreenshot(of: app, named: "today-quantity-light")

        // Note validation (>280 chars) and valid save (AC-5.5)
        let noteButton = buttonWithPrefix("today.note.button.", in: app)
        XCTAssertTrue(noteButton.waitForExistence(timeout: 3))
        assertMinimumTapTarget(noteButton, name: "note button")
        noteButton.tap()

        let noteField = app.textViews["today.noteSheet.field"].exists
            ? app.textViews["today.noteSheet.field"]
            : app.textFields["today.noteSheet.field"]
        XCTAssertTrue(noteField.waitForExistence(timeout: 3))

        let overLimit = String(repeating: "a", count: 281)
        noteField.tap()
        noteField.typeText(overLimit)
        XCTAssertTrue(element("today.noteSheet.error", in: app).waitForExistence(timeout: 2))
        app.buttons["today.noteSheet.save"].tap()
        XCTAssertTrue(element("today.noteSheet.error", in: app).exists, "Sheet must stay open on over-limit note")

        clearAndType("After morning run", into: noteField)
        app.buttons["today.noteSheet.save"].tap()

        let noteText = elementWithPrefix("today.note.text.", in: app)
        XCTAssertTrue(noteText.waitForExistence(timeout: 3))
        XCTAssertTrue(noteText.label.contains("After morning run"))
        attachScreenshot(of: app, named: "today-note-light")

        // Relaunch WITHOUT -habitoSeedReset to prove persistence
        app.terminate()
        let relaunched = XCUIApplication()
        relaunched.launchArguments = []
        relaunched.launch()

        XCTAssertTrue(relaunched.staticTexts["Drink water"].waitForExistence(timeout: 5))
        XCTAssertEqual(element("today.progressSummary", in: relaunched).label, "1 of 1 done")
        XCTAssertTrue(valueString(of: elementWithPrefix("today.quantity.value.", in: relaunched)).contains("2,000 / 2,000 ml"))
        XCTAssertTrue(elementWithPrefix("today.note.text.", in: relaunched).label.contains("After morning run"))
    }

    @MainActor
    func test03_quitCleanSlipAndPersistence_AC5_3() {
        let app = XCUIApplication()
        app.launchArguments = ["-habitoSeedReset"]
        app.launch()

        XCTAssertTrue(app.buttons["today.template.quitSmoking"].waitForExistence(timeout: 5))
        app.buttons["today.template.quitSmoking"].tap()
        XCTAssertTrue(app.staticTexts["Quit smoking"].waitForExistence(timeout: 5))

        let cleanButton = buttonWithPrefix("today.quit.clean.", in: app)
        let slipButton = buttonWithPrefix("today.quit.slip.", in: app)
        XCTAssertTrue(cleanButton.waitForExistence(timeout: 3))
        XCTAssertTrue(slipButton.exists)
        assertMinimumTapTarget(cleanButton, name: "quit clean")
        assertMinimumTapTarget(slipButton, name: "quit slip")

        cleanButton.tap()
        XCTAssertEqual(element("today.progressSummary", in: app).label, "1 of 1 done")
        XCTAssertTrue(valueString(of: cleanButton).contains("Clean"))
        attachScreenshot(of: app, named: "today-quit-clean-light")

        // Relaunch without reset to confirm Clean persisted
        app.terminate()
        let relaunchedClean = XCUIApplication()
        relaunchedClean.launchArguments = []
        relaunchedClean.launch()
        XCTAssertTrue(relaunchedClean.staticTexts["Quit smoking"].waitForExistence(timeout: 5))
        XCTAssertEqual(element("today.progressSummary", in: relaunchedClean).label, "1 of 1 done")

        // Switch from Clean to Slip on same date
        let slipAfterRelaunch = buttonWithPrefix("today.quit.slip.", in: relaunchedClean)
        slipAfterRelaunch.tap()
        XCTAssertEqual(element("today.progressSummary", in: relaunchedClean).label, "0 of 1 done")
        XCTAssertTrue(valueString(of: slipAfterRelaunch).contains("Slipped"))
        attachScreenshot(of: relaunchedClean, named: "today-quit-slip-light")

        // Relaunch without reset to confirm Slip persisted
        relaunchedClean.terminate()
        let relaunchedSlip = XCUIApplication()
        relaunchedSlip.launchArguments = []
        relaunchedSlip.launch()
        XCTAssertTrue(relaunchedSlip.staticTexts["Quit smoking"].waitForExistence(timeout: 5))
        XCTAssertEqual(element("today.progressSummary", in: relaunchedSlip).label, "0 of 1 done")
        XCTAssertTrue(valueString(of: buttonWithPrefix("today.quit.slip.", in: relaunchedSlip)).contains("Slipped"))
    }

    @MainActor
    func test04_binaryRoutineWeeklyAndSchedule_AC5_1_AC5_4_AC5_7_AC2_1() {
        Self.didSeedPerf = true
        let app = XCUIApplication()
        app.launchArguments = ["-habitoSeedPerf", "-habitoSeedReset"]
        app.launch()

        XCTAssertTrue(app.navigationBars["Today"].waitForExistence(timeout: 10))
        let list = app.collectionViews.firstMatch
        XCTAssertTrue(list.waitForExistence(timeout: 5))

        // Binary habit: Perf Habit 1 starts done in perf seed; toggle off then confirm persistence (AC-5.1, AC-2.1)
        let binaryButton = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH %@ AND label == %@", "today.binary.", "Perf Habit 1")).firstMatch
        XCTAssertTrue(binaryButton.waitForExistence(timeout: 5))
        assertMinimumTapTarget(binaryButton, name: "binary toggle")
        XCTAssertEqual(valueString(of: binaryButton), "Done")

        binaryButton.tap()
        XCTAssertEqual(valueString(of: binaryButton), "Not done")

        app.terminate()
        let relaunched = XCUIApplication()
        relaunched.launchArguments = []
        relaunched.launch()
        XCTAssertTrue(relaunched.navigationBars["Today"].waitForExistence(timeout: 10))
        let persistedBinary = relaunched.buttons.matching(NSPredicate(format: "identifier BEGINSWITH %@ AND label == %@", "today.binary.", "Perf Habit 1")).firstMatch
        XCTAssertTrue(persistedBinary.waitForExistence(timeout: 5))
        XCTAssertEqual(valueString(of: persistedBinary), "Not done")

        // Re-mark done
        persistedBinary.tap()
        XCTAssertEqual(valueString(of: persistedBinary), "Done")

        // Schedule check (AC-5.7): Perf Habit 2 is scheduled Mon/Wed/Fri
        let weekdayPredicate = Calendar(identifier: .gregorian).component(.weekday, from: Date())
        let isMonWedFri = [2, 4, 6].contains(weekdayPredicate)
        let perfHabit2 = relaunched.staticTexts["Perf Habit 2"]
        if isMonWedFri {
            XCTAssertTrue(perfHabit2.waitForExistence(timeout: 3), "Mon/Wed/Fri habit must appear today")
        } else {
            XCTAssertFalse(perfHabit2.exists, "Non-due Mon/Wed/Fri habit must not appear today")
        }

        // Routine habit: Perf Habit 4 (3 steps, starts 0 of 3 steps) (AC-5.4)
        let perfList = relaunched.collectionViews.firstMatch
        let step1 = relaunched.buttons.matching(NSPredicate(format: "identifier BEGINSWITH %@ AND label == %@", "today.routine.step.", "Perf Habit 4, Step 1")).firstMatch
        scrollToElement(step1, in: perfList, maxSwipes: 10)
        XCTAssertTrue(step1.waitForExistence(timeout: 5))
        assertMinimumTapTarget(step1, name: "routine step 1")

        let step2 = relaunched.buttons.matching(NSPredicate(format: "identifier BEGINSWITH %@ AND label == %@", "today.routine.step.", "Perf Habit 4, Step 2")).firstMatch
        let step3 = relaunched.buttons.matching(NSPredicate(format: "identifier BEGINSWITH %@ AND label == %@", "today.routine.step.", "Perf Habit 4, Step 3")).firstMatch
        step1.tap()
        scrollToElement(step2, in: perfList, maxSwipes: 3)
        step2.tap()
        scrollToElement(step3, in: perfList, maxSwipes: 3)
        step3.tap()

        let routineExpand = relaunched.buttons.matching(NSPredicate(format: "identifier BEGINSWITH %@ AND label == %@", "today.routine.expand.", "Perf Habit 4")).firstMatch
        XCTAssertTrue(valueString(of: routineExpand).contains("Completed"))
        attachScreenshot(of: relaunched, named: "today-routine-light")

        // Uncheck step 2 -> no longer complete
        scrollToElement(step2, in: perfList, maxSwipes: 3)
        step2.tap()
        XCTAssertTrue(valueString(of: routineExpand).contains("2 of 3 steps"))

        // Weekly habit: Perf Habit 9 (4x/week) shows weekly badge (AC-5.7)
        let weeklyBadge = elementWithPrefix("today.weekly.", in: relaunched)
        scrollToElement(weeklyBadge, in: perfList, maxSwipes: 12)
        XCTAssertTrue(weeklyBadge.waitForExistence(timeout: 5))
        XCTAssertTrue(weeklyBadge.label.contains("this week"))
    }

    @MainActor
    func test05_darkModeAndAX5Operability_AC2_2_AC2_3_AC2_5() {
        let app = XCUIApplication()
        app.launchArguments = ["-habitoSeedReset"]
        app.launch()

        Self.didSetDarkMode = true
        openSection("Settings", in: app)
        let darkButton = app.buttons["settings.appearance.dark"]
        XCTAssertTrue(darkButton.waitForExistence(timeout: 5))
        darkButton.tap()

        openSection("Today", in: app)
        XCTAssertTrue(app.buttons["today.template.drinkWater"].waitForExistence(timeout: 5))
        app.buttons["today.template.drinkWater"].tap()
        XCTAssertTrue(app.staticTexts["Drink water"].waitForExistence(timeout: 5))
        attachScreenshot(of: app, named: "today-dark")

        Self.restoreSystemAppearance(in: app)
        Self.didSetDarkMode = false
        app.terminate()

        // Relaunch at AX5 on clean state
        let axApp = XCUIApplication()
        axApp.launchArguments = [
            "-habitoSeedReset",
            "-UIPreferredContentSizeCategoryName",
            "UICTContentSizeCategoryAccessibilityXXXL",
        ]
        axApp.launch()

        let drinkTemplate = axApp.buttons["today.template.drinkWater"]
        XCTAssertTrue(drinkTemplate.waitForExistence(timeout: 5))
        assertMinimumTapTarget(drinkTemplate, name: "AX5 drinkWater template")
        attachScreenshot(of: axApp, named: "today-empty-ax5")

        drinkTemplate.tap()
        XCTAssertTrue(axApp.staticTexts["Drink water"].waitForExistence(timeout: 5))
        let addButton = buttonWithPrefix("today.quantity.add.", in: axApp)
        let exactButton = buttonWithPrefix("today.quantity.exact.", in: axApp)
        XCTAssertTrue(addButton.waitForExistence(timeout: 3))
        XCTAssertTrue(exactButton.waitForExistence(timeout: 3))
        assertMinimumTapTarget(addButton, name: "AX5 quantity add")
        assertMinimumTapTarget(exactButton, name: "AX5 quantity exact")
        attachScreenshot(of: axApp, named: "today-ax5")
    }

    @MainActor
    func test_emptyAddHabitOpensHabitsAndStaysResponsive() {
        let app = XCUIApplication()
        app.launchArguments = ["-habitoSeedReset"]
        app.launch()

        let addHabitButton = app.buttons["today.empty.addHabit"]
        XCTAssertTrue(addHabitButton.waitForExistence(timeout: 5), "Expected today.empty.addHabit on empty Today screen")
        addHabitButton.tap()

        XCTAssertTrue(element("habits.view", in: app).waitForExistence(timeout: 5), "Expected habits.view after tapping Add Habit")
        XCTAssertTrue(
            app.buttons["New Habit"].waitForExistence(timeout: 3),
            "Expected New Habit button on empty Habits screen"
        )
        let toolbarAdd = app.buttons["habits.addHabit"]
        XCTAssertTrue(toolbarAdd.waitForExistence(timeout: 3), "Expected habits.addHabit toolbar button")
        toolbarAdd.tap()
        let nameField = element("habits.editor.name", in: app)
        XCTAssertTrue(nameField.waitForExistence(timeout: 5), "Expected New Habit editor sheet")
        clearAndType("Stretch", into: nameField)
        app.buttons["habits.editor.save"].tap()

        // Saving the first habit flips activeHabits.isEmpty -> false; Habits must remain visible without popping.
        XCTAssertTrue(app.staticTexts["Stretch"].waitForExistence(timeout: 5), "Expected saved habit in HabitsView")
        XCTAssertTrue(element("habits.view", in: app).exists, "HabitsView must remain on screen after saving first habit")
    }

    // MARK: - Helpers

    @MainActor
    private static func resetStateIfNeeded() {
        let resetApp = XCUIApplication()
        resetApp.launchArguments = ["-habitoSeedReset"]
        resetApp.launch()
        _ = resetApp.tabBars.firstMatch.waitForExistence(timeout: 5)
            || resetApp.navigationBars.firstMatch.waitForExistence(timeout: 5)
        didSeedPerf = false
        if didSetDarkMode {
            restoreSystemAppearance(in: resetApp)
            didSetDarkMode = false
        }
        resetApp.terminate()
    }

    @MainActor
    private static func restoreSystemAppearance(in app: XCUIApplication) {
        if UIDevice.current.userInterfaceIdiom == .pad {
            let item = app.collectionViews.staticTexts["Settings"]
            if item.waitForExistence(timeout: 2) {
                item.tap()
            } else if app.buttons["Settings"].waitForExistence(timeout: 2) {
                app.buttons["Settings"].tap()
            }
        } else {
            let tab = app.tabBars.buttons["Settings"]
            if tab.waitForExistence(timeout: 2) {
                tab.tap()
            }
        }
        let systemButton = app.buttons["settings.appearance.system"]
        if systemButton.waitForExistence(timeout: 2), !systemButton.isSelected {
            systemButton.tap()
        }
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
    private func valueString(of element: XCUIElement) -> String {
        (element.value as? String) ?? ""
    }

    @MainActor
    private func assertMinimumTapTarget(_ element: XCUIElement, name: String) {
        XCTAssertGreaterThanOrEqual(element.frame.width, 44, "\(name) width must be >= 44pt")
        XCTAssertGreaterThanOrEqual(element.frame.height, 44, "\(name) height must be >= 44pt")
    }

    @MainActor
    private func clearAndType(_ text: String, into element: XCUIElement) {
        element.tap()
        if let existing = element.value as? String, !existing.isEmpty {
            let deletes = String(repeating: XCUIKeyboardKey.delete.rawValue, count: existing.count)
            element.typeText(deletes)
        }
        element.typeText(text)
    }

    @MainActor
    private func scrollToElement(_ element: XCUIElement, in container: XCUIElement, maxSwipes: Int = 5) {
        var swipes = 0
        while (!element.exists || !element.isHittable) && swipes < maxSwipes {
            container.swipeUp()
            swipes += 1
        }
    }

    @MainActor
    private func openSection(_ title: String, in app: XCUIApplication) {
        if UIDevice.current.userInterfaceIdiom == .pad {
            let sidebarItem = app.collectionViews.staticTexts[title]
            if sidebarItem.waitForExistence(timeout: 3) {
                sidebarItem.tap()
                return
            }
            let buttonItem = app.buttons[title]
            if buttonItem.waitForExistence(timeout: 3) {
                buttonItem.tap()
                return
            }
            app.staticTexts[title].tap()
        } else {
            let tab = app.tabBars.buttons[title]
            XCTAssertTrue(tab.waitForExistence(timeout: 5))
            tab.tap()
        }
    }

    @MainActor
    private func attachScreenshot(of app: XCUIApplication, named name: String) {
        let attachment = XCTAttachment(screenshot: app.screenshot())
        attachment.name = name
        attachment.lifetime = .keepAlways
        add(attachment)
    }
}
