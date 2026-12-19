import XCTest

nonisolated final class ShellTests: XCTestCase {
    @MainActor private var app: XCUIApplication {
        XCUIApplication()
    }

    override func setUp() {
        super.setUp()
        continueAfterFailure = false
    }

    @MainActor
    func testShippedDestinationsAreReachableAndUnshippedAreHidden() {
        let app = self.app
        app.launch()
        if UIDevice.current.userInterfaceIdiom == .pad {
            verifySidebarNavigationAndRotation(app)
        } else {
            verifyTabNavigation(app)
        }
    }

    @MainActor
    func testSettingsShowsAboutAndHidesUnshippedSections() {
        let app = self.app
        app.launch()
        openSection("Settings", in: app)

        XCTAssertTrue(app.navigationBars["Settings"].waitForExistence(timeout: 5))

        let nameRow = app.staticTexts["settings.about.name"]
        let versionRow = app.staticTexts["settings.about.version"]
        let buildRow = app.staticTexts["settings.about.build"]
        XCTAssertTrue(nameRow.waitForExistence(timeout: 3))
        XCTAssertTrue(nameRow.label.contains("Habito") || (nameRow.value as? String)?.contains("Habito") == true)
        XCTAssertTrue(versionRow.exists)
        XCTAssertTrue(buildRow.exists)

        // Later increment sections must stay hidden.
        for hiddenTitle in ["Account & Sync", "Reminders & Digest", "Units", "Privacy Lock", "Data"] {
            let predicate = NSPredicate(format: "label CONTAINS[c] %@", hiddenTitle)
            XCTAssertFalse(
                app.staticTexts.containing(predicate).firstMatch.exists,
                "Unexpected unshipped Settings section '\(hiddenTitle)' is visible"
            )
        }

        let licenseRow = app.buttons["settings.about.license"]
        XCTAssertTrue(licenseRow.waitForExistence(timeout: 3))
        XCTAssertGreaterThanOrEqual(licenseRow.frame.height, 44, "License row must meet 44pt height target")
        licenseRow.tap()

        XCTAssertTrue(app.navigationBars["MIT License"].waitForExistence(timeout: 3))
        XCTAssertTrue(app.staticTexts.containing(NSPredicate(format: "label CONTAINS[c] %@", "Ajay Bhatia")).firstMatch.exists)
    }

    @MainActor
    func testAppearanceSelectionPersistsAcrossRelaunch() {
        let app = self.app
        app.launch()
        openSection("Settings", in: app)
        XCTAssertTrue(app.navigationBars["Settings"].waitForExistence(timeout: 5))

        let darkButton = app.buttons["settings.appearance.dark"]
        let lightButton = app.buttons["settings.appearance.light"]
        let systemButton = app.buttons["settings.appearance.system"]
        XCTAssertTrue(darkButton.waitForExistence(timeout: 3))
        XCTAssertGreaterThanOrEqual(darkButton.frame.height, 44, "Appearance control must meet 44pt height target")
        XCTAssertGreaterThanOrEqual(lightButton.frame.height, 44, "Appearance control must meet 44pt height target")
        XCTAssertGreaterThanOrEqual(systemButton.frame.height, 44, "Appearance control must meet 44pt height target")

        darkButton.tap()
        XCTAssertTrue(darkButton.isSelected)

        app.terminate()
        app.launch()
        openSection("Settings", in: app)
        XCTAssertTrue(app.navigationBars["Settings"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.buttons["settings.appearance.dark"].isSelected, "Dark appearance should persist after relaunch")

        lightButton.tap()
        XCTAssertTrue(lightButton.isSelected)

        // Leave the simulator in System appearance.
        systemButton.tap()
        XCTAssertTrue(systemButton.isSelected)
    }

    @MainActor
    private func verifyTabNavigation(_ app: XCUIApplication) {
        let tabBar = app.tabBars.firstMatch
        XCTAssertTrue(tabBar.waitForExistence(timeout: 5))

        XCTAssertTrue(tabBar.buttons["Today"].exists)
        XCTAssertTrue(tabBar.buttons["Insights"].exists)
        XCTAssertTrue(tabBar.buttons["Settings"].exists)
        XCTAssertFalse(tabBar.buttons["Health"].exists)
        XCTAssertFalse(tabBar.buttons["Journal"].exists)

        XCTAssertTrue(app.navigationBars["Today"].exists)

        tabBar.buttons["Insights"].tap()
        XCTAssertTrue(app.navigationBars["Insights"].waitForExistence(timeout: 3))

        tabBar.buttons["Settings"].tap()
        XCTAssertTrue(app.navigationBars["Settings"].waitForExistence(timeout: 3))

        tabBar.buttons["Today"].tap()
        XCTAssertTrue(app.navigationBars["Today"].waitForExistence(timeout: 3))
    }

    @MainActor
    private func verifySidebarNavigationAndRotation(_ app: XCUIApplication) {
        XCUIDevice.shared.orientation = .landscapeLeft
        XCTAssertTrue(app.staticTexts["Today"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.staticTexts["Insights"].exists)
        XCTAssertTrue(app.staticTexts["Settings"].exists)
        XCTAssertFalse(app.staticTexts["Health"].exists)
        XCTAssertFalse(app.staticTexts["Journal"].exists)

        app.staticTexts["Insights"].tap()
        XCTAssertTrue(app.navigationBars["Insights"].waitForExistence(timeout: 3))

        XCUIDevice.shared.orientation = .portrait
        XCTAssertTrue(app.navigationBars["Insights"].waitForExistence(timeout: 3))
        XCTAssertTrue(app.otherElements["insights.view"].exists)

        XCUIDevice.shared.orientation = .landscapeLeft
        openSection("Settings", in: app)
        XCTAssertTrue(app.navigationBars["Settings"].waitForExistence(timeout: 3))

        let licenseRow = app.buttons["settings.about.license"]
        XCTAssertTrue(licenseRow.waitForExistence(timeout: 3))
        licenseRow.tap()
        XCTAssertTrue(app.navigationBars["MIT License"].waitForExistence(timeout: 3))

        openSection("Today", in: app)
        XCTAssertTrue(app.navigationBars["Today"].waitForExistence(timeout: 3))
        XCTAssertFalse(app.navigationBars["MIT License"].exists, "Detail stack should reset when switching sidebar section")

        XCUIDevice.shared.orientation = .portrait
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
}
