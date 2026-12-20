import XCTest

nonisolated final class HistoryTests: XCTestCase {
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
    func test01_emptyCalendarMonthNavigationAndWeekdayOrder() {
        let app = XCUIApplication()
        app.launchArguments = ["-habitoSeedReset"]
        app.launch()

        openHistory(in: app)

        let monthTitle = app.staticTexts["history.month.title"]
        let previousButton = app.buttons["history.month.previous"]
        let nextButton = app.buttons["history.month.next"]
        XCTAssertTrue(monthTitle.waitForExistence(timeout: 5))
        XCTAssertTrue(previousButton.waitForExistence(timeout: 3))
        XCTAssertTrue(nextButton.waitForExistence(timeout: 3))

        XCTAssertGreaterThanOrEqual(previousButton.frame.width, 44, "Previous month button must meet 44pt width target")
        XCTAssertGreaterThanOrEqual(previousButton.frame.height, 44, "Previous month button must meet 44pt height target")
        XCTAssertGreaterThanOrEqual(nextButton.frame.width, 44, "Next month button must meet 44pt width target")
        XCTAssertGreaterThanOrEqual(nextButton.frame.height, 44, "Next month button must meet 44pt height target")
        XCTAssertTrue(previousButton.isEnabled)
        XCTAssertFalse(nextButton.isEnabled, "Next month button must be disabled on the current month")

        let weekdays = weekdayHeaderLabels(in: app)
        XCTAssertEqual(weekdays.count, 7, "Calendar header must show 7 weekdays")
        let expectedWeekdays = mondayFirstWeekdayNames()
        XCTAssertEqual(weekdays, expectedWeekdays, "Calendar must display Monday-Sunday headers in order")

        let currentTitle = monthTitle.label
        attachScreenshot(of: app, named: "history-empty-month")

        previousButton.tap()
        XCTAssertNotEqual(monthTitle.label, currentTitle, "Previous month button should navigate to prior month")
        XCTAssertTrue(nextButton.isEnabled, "Next month button should enable when viewing a past month")

        nextButton.tap()
        XCTAssertEqual(monthTitle.label, currentTitle, "Next month button should return to current month")
        XCTAssertFalse(nextButton.isEnabled, "Next month button must disable again on current month")
    }

    @MainActor
    func test02_futureDatesDisabledAndCannotOpenDetail() {
        let app = XCUIApplication()
        app.launchArguments = ["-habitoSeedReset"]
        app.launch()

        openHistory(in: app)

        let todayKey = currentDayKey()
        let tomorrowKey = addingDays(1, to: todayKey)
        if monthPrefix(of: tomorrowKey) == monthPrefix(of: todayKey) {
            let futureCell = app.descendants(matching: .any)["history.day.\(tomorrowKey)"]
            XCTAssertTrue(futureCell.waitForExistence(timeout: 5))
            XCTAssertFalse(futureCell.isEnabled, "Future day cell must be disabled")
            XCTAssertTrue(
                futureCell.label.contains("Future date, unavailable"),
                "Future day cell must expose unavailable VoiceOver label"
            )
            XCTAssertGreaterThanOrEqual(futureCell.frame.width, 44, "Future day cell must meet 44pt width target")
            XCTAssertGreaterThanOrEqual(futureCell.frame.height, 44, "Future day cell must meet 44pt height target")

            futureCell.tap()
            XCTAssertFalse(
                app.descendants(matching: .any)["history.detail.view"].waitForExistence(timeout: 1),
                "Tapping a disabled future day cell must not open day detail"
            )
            attachScreenshot(of: app, named: "history-future-disabled")
        } else {
            let futureCells = app.descendants(matching: .any).matching(
                NSPredicate(format: "label CONTAINS %@", "Future date, unavailable")
            )
            XCTAssertEqual(futureCells.count, 0, "Last day of month has no remaining future cells in current month")
        }
    }

    @MainActor
    func test03_emptyDayShowsExplicitEmptyState() {
        let app = XCUIApplication()
        app.launchArguments = ["-habitoSeedReset"]
        app.launch()

        openHistory(in: app)

        let todayKey = currentDayKey()
        let todayCell = app.descendants(matching: .any)["history.day.\(todayKey)"]
        XCTAssertTrue(todayCell.waitForExistence(timeout: 5))
        XCTAssertTrue(todayCell.isEnabled, "Today cell must be selectable")
        XCTAssertGreaterThanOrEqual(todayCell.frame.width, 44, "Today day cell must meet 44pt width target")
        XCTAssertGreaterThanOrEqual(todayCell.frame.height, 44, "Today day cell must meet 44pt height target")
        XCTAssertTrue(todayCell.label.contains("Nothing due"), "Empty calendar day should announce Nothing due")
        todayCell.tap()

        XCTAssertTrue(app.descendants(matching: .any)["history.detail.view"].waitForExistence(timeout: 5))
        let emptyState = app.descendants(matching: .any)["history.detail.empty"]
        let emptyTitle = app.staticTexts["Nothing Due"]
        XCTAssertTrue(
            emptyState.waitForExistence(timeout: 2) || emptyTitle.waitForExistence(timeout: 3),
            "Day with no due items must show explicit empty state"
        )
        attachScreenshot(of: app, named: "history-detail-empty")
    }

    @MainActor
    func test04_seededMarkersPastDayDetailAndRelaunchPersistence() {
        Self.didSeedPerf = true
        let app = XCUIApplication()
        app.launchArguments = ["-habitoSeedPerf", "-habitoSeedReset"]
        app.launch()

        openHistory(in: app)

        let todayKey = currentDayKey()
        let sameMonthPast = pastDayInSameMonth(from: todayKey)
        if sameMonthPast == nil {
            let previousButton = app.buttons["history.month.previous"]
            XCTAssertTrue(previousButton.waitForExistence(timeout: 3))
            previousButton.tap()
        }
        let pastKey = sameMonthPast ?? addingDays(-1, to: todayKey)
        let pastCell = app.descendants(matching: .any)["history.day.\(pastKey)"]
        XCTAssertTrue(pastCell.waitForExistence(timeout: 5))
        XCTAssertTrue(pastCell.isEnabled)
        XCTAssertGreaterThanOrEqual(pastCell.frame.width, 44, "Calendar day cell must meet 44pt width target")
        XCTAssertGreaterThanOrEqual(pastCell.frame.height, 44, "Calendar day cell must meet 44pt height target")
        let expectedPastLabel = pastCell.label
        XCTAssertFalse(expectedPastLabel.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
        let validStatusLabels = [
            "All due habits completed",
            "Some habits completed",
            "No habits completed",
            "Nothing due",
        ]
        XCTAssertTrue(
            validStatusLabels.contains { expectedPastLabel.contains($0) },
            "Seeded day cell must expose an exact completion status label, got: \(expectedPastLabel)"
        )
        attachScreenshot(of: app, named: "history-populated-light")

        pastCell.tap()
        XCTAssertTrue(app.descendants(matching: .any)["history.detail.view"].waitForExistence(timeout: 5))
        // WIRE-ON-MERGE (T-05): verify check-in control toggle persists across calendar return, Today, and relaunch.
        let quitCleanElement = app.buttons.matching(
            NSPredicate(format: "identifier BEGINSWITH %@", "today.quit.clean.")
        ).firstMatch
        var swipes = 0
        while !quitCleanElement.exists && swipes < 5 {
            app.swipeUp()
            swipes += 1
        }
        XCTAssertTrue(quitCleanElement.waitForExistence(timeout: 5), "Quit habit Clean control should be visible in day detail")
        attachScreenshot(of: app, named: "history-detail-past-light")

        goBack(in: app)
        XCTAssertTrue(app.descendants(matching: .any)["history.view"].waitForExistence(timeout: 5))

        // Relaunch without -habitoSeedReset to verify persistence.
        app.terminate()
        let relaunchedApp = XCUIApplication()
        relaunchedApp.launch()
        openHistory(in: relaunchedApp)

        if sameMonthPast == nil {
            let previousButton = relaunchedApp.buttons["history.month.previous"]
            XCTAssertTrue(previousButton.waitForExistence(timeout: 3))
            previousButton.tap()
        }
        let persistedCell = relaunchedApp.descendants(matching: .any)["history.day.\(pastKey)"]
        XCTAssertTrue(persistedCell.waitForExistence(timeout: 5))
        XCTAssertEqual(persistedCell.label, expectedPastLabel, "Calendar day state should persist across relaunch")
    }

    @MainActor
    func test05_darkAppearanceAndAX5AreLegibleAndReachable() {
        Self.didSeedPerf = true
        let app = XCUIApplication()
        app.launchArguments = ["-habitoSeedPerf", "-habitoSeedReset"]
        app.launch()

        Self.didSetDarkMode = true
        openSection("Settings", in: app)
        let darkButton = app.buttons["settings.appearance.dark"]
        XCTAssertTrue(darkButton.waitForExistence(timeout: 5))
        darkButton.tap()
        XCTAssertTrue(darkButton.isSelected)

        openHistory(in: app)
        XCTAssertTrue(app.staticTexts["history.month.title"].waitForExistence(timeout: 5))
        attachScreenshot(of: app, named: "history-month-dark")

        Self.restoreSystemAppearance(in: app)
        Self.didSetDarkMode = false
        app.terminate()

        let axApp = XCUIApplication()
        axApp.launchArguments = [
            "-habitoSeedPerf",
            "-habitoSeedReset",
            "-UIPreferredContentSizeCategoryName",
            "UICTContentSizeCategoryAccessibilityXXXL",
        ]
        axApp.launch()

        openHistory(in: axApp)
        let axPrevious = axApp.buttons["history.month.previous"]
        let axNext = axApp.buttons["history.month.next"]
        XCTAssertTrue(axPrevious.waitForExistence(timeout: 5))
        XCTAssertTrue(axApp.staticTexts["history.month.title"].waitForExistence(timeout: 3))
        XCTAssertGreaterThanOrEqual(axPrevious.frame.width, 44, "AX5 previous month button must meet 44pt width target")
        XCTAssertGreaterThanOrEqual(axPrevious.frame.height, 44, "AX5 previous month button must meet 44pt height target")
        XCTAssertGreaterThanOrEqual(axNext.frame.width, 44, "AX5 next month button must meet 44pt width target")
        XCTAssertGreaterThanOrEqual(axNext.frame.height, 44, "AX5 next month button must meet 44pt height target")

        let todayKey = currentDayKey()
        let axTodayCell = axApp.descendants(matching: .any)["history.day.\(todayKey)"]
        XCTAssertTrue(axTodayCell.waitForExistence(timeout: 5))
        XCTAssertGreaterThanOrEqual(axTodayCell.frame.width, 44, "AX5 day cell must meet 44pt width target")
        XCTAssertGreaterThanOrEqual(axTodayCell.frame.height, 44, "AX5 day cell must meet 44pt height target")
        XCTAssertFalse(axTodayCell.label.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
        attachScreenshot(of: axApp, named: "history-month-ax5")
    }

    // MARK: - Helpers

    @MainActor
    private func openHistory(in app: XCUIApplication) {
        openSection("Today", in: app)
        let historyButton = app.buttons["today.history"]
        XCTAssertTrue(historyButton.waitForExistence(timeout: 5), "Expected today.history toolbar entry point")
        historyButton.tap()
        XCTAssertTrue(app.navigationBars["History"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.descendants(matching: .any)["history.view"].waitForExistence(timeout: 3))
    }

    @MainActor
    private func weekdayHeaderLabels(in app: XCUIApplication) -> [String] {
        let headerContainer = app.descendants(matching: .any)["history.weekdays"]
        guard headerContainer.waitForExistence(timeout: 3) else { return [] }
        return headerContainer.staticTexts.allElementsBoundByIndex.map(\.label)
    }

    private func mondayFirstWeekdayNames() -> [String] {
        var calendar = Calendar(identifier: .gregorian)
        calendar.firstWeekday = 2
        let symbols = calendar.weekdaySymbols
        guard symbols.count == 7 else { return [] }
        return (0..<7).map { symbols[($0 + 1) % 7] }
    }

    private func currentDayKey() -> String {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = .current
        let comps = calendar.dateComponents([.year, .month, .day], from: Date())
        return String(format: "%04d-%02d-%02d", comps.year ?? 1970, comps.month ?? 1, comps.day ?? 1)
    }

    private func addingDays(_ days: Int, to dayKey: String) -> String {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = .current
        let parts = dayKey.split(separator: "-").compactMap { Int($0) }
        guard parts.count == 3,
              let base = calendar.date(from: DateComponents(year: parts[0], month: parts[1], day: parts[2])),
              let next = calendar.date(byAdding: .day, value: days, to: base)
        else {
            return dayKey
        }
        let comps = calendar.dateComponents([.year, .month, .day], from: next)
        return String(format: "%04d-%02d-%02d", comps.year ?? 1970, comps.month ?? 1, comps.day ?? 1)
    }

    private func monthPrefix(of dayKey: String) -> String {
        String(dayKey.prefix(7))
    }

    private func pastDayInSameMonth(from todayKey: String) -> String? {
        let yesterday = addingDays(-1, to: todayKey)
        return monthPrefix(of: yesterday) == monthPrefix(of: todayKey) ? yesterday : nil
    }

    @MainActor
    private static func resetStateIfNeeded() {
        guard didSetDarkMode || didSeedPerf else { return }
        let resetApp = XCUIApplication()
        if didSeedPerf {
            resetApp.launchArguments = ["-habitoSeedReset"]
            resetApp.launch()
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
