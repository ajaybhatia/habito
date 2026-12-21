import XCTest

nonisolated final class InsightsTests: XCTestCase {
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
    func test01_emptyStateOnCleanLaunch() {
        let app = XCUIApplication()
        app.launchArguments = ["-habitoSeedReset"]
        app.launch()
        openSection("Insights", in: app)

        XCTAssertTrue(app.navigationBars["Insights"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.descendants(matching: .any)["insights.view"].waitForExistence(timeout: 3))
        let emptyState = app.descendants(matching: .any)["insights.empty"]
        XCTAssertTrue(emptyState.waitForExistence(timeout: 3))
        XCTAssertTrue(emptyState.label.contains("No Insights Yet"))

        attachScreenshot(of: app, named: "insights-empty")
    }

    @MainActor
    func test02_populatedListAndDetailMatchEngineUnitsAndStatuses() {
        Self.didSeedPerf = true
        let app = XCUIApplication()
        app.launchArguments = ["-habitoSeedPerf", "-habitoSeedReset"]
        app.launch()
        openSection("Insights", in: app)

        XCTAssertTrue(app.navigationBars["Insights"].waitForExistence(timeout: 10))
        XCTAssertTrue(app.descendants(matching: .any)["insights.view"].exists)

        let list = app.collectionViews["insights.list"].exists
            ? app.collectionViews["insights.list"]
            : (app.tables["insights.list"].exists ? app.tables["insights.list"] : app.collectionViews.firstMatch)
        XCTAssertTrue(list.waitForExistence(timeout: 5), "Expected insights list to appear with seeded habits")

        // Verify row accessibility labels, identifiers, explicit units, and 44pt height.
        let dailyBinaryRow = rowButton(named: "Perf Habit 1", in: app)
        XCTAssertTrue(dailyBinaryRow.waitForExistence(timeout: 5))
        XCTAssertTrue(dailyBinaryRow.identifier.hasPrefix("insights.row."))
        XCTAssertGreaterThanOrEqual(dailyBinaryRow.frame.height, 44, "Insights row must meet 44pt target")
        XCTAssertTrue(valueString(of: dailyBinaryRow).contains("days"), "Daily habit should report streak in days")
        XCTAssertTrue(valueString(of: dailyBinaryRow).contains("100%"), "Seeded daily habit should show 100% 30-day rate")

        let quitRow = rowButton(named: "Perf Habit 7", in: app)
        scrollToElement(quitRow, in: list)
        XCTAssertTrue(quitRow.waitForExistence(timeout: 3))
        XCTAssertTrue(valueString(of: quitRow).contains("clean days"), "Quit daily habit should report clean-day streak")

        let weeklyRow = rowButton(named: "Perf Habit 9", in: app)
        scrollToElement(weeklyRow, in: list)
        XCTAssertTrue(weeklyRow.waitForExistence(timeout: 3))
        XCTAssertTrue(valueString(of: weeklyRow).contains("weeks"), "Times-per-week habit should report streak in weeks")

        // Scroll back to top for screenshot and detail inspection.
        list.swipeDown()
        list.swipeDown()
        XCTAssertTrue(dailyBinaryRow.waitForExistence(timeout: 3))
        attachScreenshot(of: app, named: "insights-list-light")

        // Detail: Perf Habit 1 (binary, daily, seeded completed)
        dailyBinaryRow.tap()
        verifyDetailSkeleton(in: app, expectedTitle: "Perf Habit 1")
        XCTAssertTrue(valueContains("days", on: detailElement("insights.detail.currentStreak", in: app)))
        XCTAssertTrue(valueContains("days", on: detailElement("insights.detail.bestStreak", in: app)))
        XCTAssertTrue(valueContains("100%", on: detailElement("insights.detail.rate7", in: app)))
        XCTAssertTrue(valueContains("100%", on: detailElement("insights.detail.rate30", in: app)))

        let gridPredicate = NSPredicate(format: "identifier BEGINSWITH %@", "insights.grid.")
        let gridCells = app.descendants(matching: .any).matching(gridPredicate)
        XCTAssertEqual(gridCells.count, 30, "Detail 30-day grid should expose 30 day cells")
        let firstCell = gridCells.element(boundBy: 0)
        XCTAssertGreaterThanOrEqual(firstCell.frame.height, 44, "Grid cell must meet 44pt height target")
        XCTAssertTrue(firstCell.label.contains("Completed"), "Grid cell VoiceOver label must include status text")
        attachScreenshot(of: app, named: "insights-detail-light")

        // Detail: Perf Habit 2 (quantity, Mon/Wed/Fri -> Completed + Not due)
        goBack(in: app)
        let weekdayRow = rowButton(named: "Perf Habit 2", in: app)
        XCTAssertTrue(weekdayRow.waitForExistence(timeout: 3))
        weekdayRow.tap()
        verifyDetailSkeleton(in: app, expectedTitle: "Perf Habit 2")
        let notDueCells = gridCells.matching(NSPredicate(format: "label CONTAINS %@", "Not due"))
        let completedCells = gridCells.matching(NSPredicate(format: "label CONTAINS %@", "Completed"))
        XCTAssertGreaterThan(notDueCells.count, 0, "Weekday habit should show Not due cells")
        XCTAssertGreaterThan(completedCells.count, 0, "Seeded weekday habit should show Completed cells")

        // Detail: Perf Habit 4 (routine, daily, no check-ins -> Missed + Pending)
        goBack(in: app)
        let routineRow = rowButton(named: "Perf Habit 4", in: app)
        scrollToElement(routineRow, in: list)
        XCTAssertTrue(routineRow.waitForExistence(timeout: 3))
        routineRow.tap()
        verifyDetailSkeleton(in: app, expectedTitle: "Perf Habit 4")
        XCTAssertTrue(valueContains("0 days", on: detailElement("insights.detail.currentStreak", in: app)))
        XCTAssertTrue(valueContains("0%", on: detailElement("insights.detail.rate30", in: app)))
        let missedCells = gridCells.matching(NSPredicate(format: "label CONTAINS %@", "Missed"))
        let pendingCells = gridCells.matching(NSPredicate(format: "label CONTAINS %@", "Pending"))
        XCTAssertGreaterThan(missedCells.count, 0, "Unchecked routine should show Missed cells")
        XCTAssertEqual(pendingCells.count, 1, "Unchecked daily routine should show Pending for today")

        // Detail: Perf Habit 7 (quit, daily -> clean days)
        goBack(in: app)
        scrollToElement(quitRow, in: list)
        XCTAssertTrue(quitRow.waitForExistence(timeout: 3))
        quitRow.tap()
        verifyDetailSkeleton(in: app, expectedTitle: "Perf Habit 7")
        XCTAssertTrue(valueContains("clean days", on: detailElement("insights.detail.currentStreak", in: app)))
        XCTAssertTrue(valueContains("clean days", on: detailElement("insights.detail.bestStreak", in: app)))

        // Detail: Perf Habit 9 (binary, 4x/week -> weeks)
        goBack(in: app)
        scrollToElement(weeklyRow, in: list)
        XCTAssertTrue(weeklyRow.waitForExistence(timeout: 3))
        weeklyRow.tap()
        verifyDetailSkeleton(in: app, expectedTitle: "Perf Habit 9")
        XCTAssertTrue(valueContains("weeks", on: detailElement("insights.detail.currentStreak", in: app)))
        XCTAssertTrue(valueContains("weeks", on: detailElement("insights.detail.bestStreak", in: app)))
    }

    @MainActor
    func test03_darkAppearanceAndAX5AreLegibleAndReachable() {
        Self.didSeedPerf = true
        let app = XCUIApplication()
        app.launchArguments = ["-habitoSeedPerf", "-habitoSeedReset"]
        app.launch()

        // Always restore System appearance in tearDown() even if an assertion fails mid-test.
        Self.didSetDarkMode = true

        // Switch to Dark appearance via Settings.
        openSection("Settings", in: app)
        let darkButton = app.buttons["settings.appearance.dark"]
        XCTAssertTrue(darkButton.waitForExistence(timeout: 5))
        darkButton.tap()
        XCTAssertTrue(darkButton.isSelected)

        openSection("Insights", in: app)
        XCTAssertTrue(app.navigationBars["Insights"].waitForExistence(timeout: 5))
        let row = rowButton(named: "Perf Habit 1", in: app)
        XCTAssertTrue(row.waitForExistence(timeout: 5))
        let defaultRowHeight = row.frame.height
        attachScreenshot(of: app, named: "insights-list-dark")

        row.tap()
        verifyDetailSkeleton(in: app, expectedTitle: "Perf Habit 1")
        attachScreenshot(of: app, named: "insights-detail-dark")

        Self.restoreSystemAppearance(in: app)
        Self.didSetDarkMode = false
        app.terminate()

        // Relaunch at AX5 (UIContentSizeCategory.accessibilityExtraExtraExtraLarge).
        let axApp = XCUIApplication()
        axApp.launchArguments = [
            "-habitoSeedPerf",
            "-habitoSeedReset",
            "-UIPreferredContentSizeCategoryName",
            "UICTContentSizeCategoryAccessibilityXXXL",
        ]
        axApp.launch()

        openSection("Insights", in: axApp)
        XCTAssertTrue(axApp.navigationBars["Insights"].waitForExistence(timeout: 5))
        let axRow = rowButton(named: "Perf Habit 1", in: axApp)
        XCTAssertTrue(axRow.waitForExistence(timeout: 5))
        XCTAssertGreaterThan(axRow.frame.height, defaultRowHeight, "AX5 row should grow taller than default Dynamic Type")
        attachScreenshot(of: axApp, named: "insights-list-ax5")

        axRow.tap()
        let scrollView = axApp.scrollViews["insights.detail.view"]
        XCTAssertTrue(scrollView.waitForExistence(timeout: 5))
        XCTAssertTrue(detailElement("insights.detail.currentStreak", in: axApp).waitForExistence(timeout: 3))
        attachScreenshot(of: axApp, named: "insights-detail-ax5")

        let gridPredicate = NSPredicate(format: "identifier BEGINSWITH %@", "insights.grid.")
        let firstGridCell = axApp.descendants(matching: .any).matching(gridPredicate).firstMatch
        var swipes = 0
        while (!firstGridCell.exists || !firstGridCell.isHittable) && swipes < 10 {
            scrollView.swipeUp()
            swipes += 1
        }
        XCTAssertTrue(firstGridCell.exists && firstGridCell.isHittable, "At least one 30-day grid cell must be reachable and hittable at AX5")
        XCTAssertGreaterThanOrEqual(firstGridCell.frame.height, 44, "AX5 grid cell must meet 44pt height target")
        XCTAssertFalse(firstGridCell.label.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty, "AX5 grid cell must expose a non-empty accessibility label")
    }

    @MainActor
    private static func resetStateIfNeeded() {
        guard didSetDarkMode || didSeedPerf else { return }
        let resetApp = XCUIApplication()
        if didSeedPerf {
            resetApp.launchArguments = ["-habitoSeedReset"]
            resetApp.launch()
            // Wait for initial chrome so HabitoPerfSeeder has completed its reset before returning.
            _ = resetApp.tabBars.firstMatch.waitForExistence(timeout: 5)
                || resetApp.navigationBars.firstMatch.waitForExistence(timeout: 5)
            didSeedPerf = false
        } else if resetApp.state == .notRunning || resetApp.state == .unknown {
            resetApp.launch()
        }
        if didSetDarkMode {
            restoreSystemAppearance(in: resetApp)
            didSetDarkMode = false
        }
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
    private func detailElement(_ identifier: String, in app: XCUIApplication) -> XCUIElement {
        app.descendants(matching: .any)[identifier]
    }

    @MainActor
    private func verifyDetailSkeleton(in app: XCUIApplication, expectedTitle: String) {
        XCTAssertTrue(app.scrollViews["insights.detail.view"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.staticTexts[expectedTitle].waitForExistence(timeout: 3))
        XCTAssertTrue(detailElement("insights.detail.currentStreak", in: app).exists)
        XCTAssertTrue(detailElement("insights.detail.bestStreak", in: app).exists)
        XCTAssertTrue(detailElement("insights.detail.rate7", in: app).exists)
        XCTAssertTrue(detailElement("insights.detail.rate30", in: app).exists)
        XCTAssertTrue(detailElement("insights.detail.legend", in: app).exists)
    }

    @MainActor
    private func rowButton(named name: String, in app: XCUIApplication) -> XCUIElement {
        app.buttons.matching(NSPredicate(format: "label == %@", name)).firstMatch
    }

    @MainActor
    private func valueString(of element: XCUIElement) -> String {
        (element.value as? String) ?? ""
    }

    @MainActor
    private func valueContains(_ text: String, on element: XCUIElement) -> Bool {
        XCTAssertTrue(element.exists, "Missing element \(element.identifier)")
        let value = (element.value as? String) ?? ""
        return value.contains(text) || element.label.contains(text)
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
    private func goBack(in app: XCUIApplication) {
        let backButton = app.navigationBars.buttons.element(boundBy: 0)
        if backButton.waitForExistence(timeout: 3) {
            backButton.tap()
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
