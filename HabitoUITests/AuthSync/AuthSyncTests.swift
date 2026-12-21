import XCTest

nonisolated final class AuthSyncTests: XCTestCase {
    @MainActor private static var didChangeAppearance = false

    override func setUp() {
        super.setUp()
        continueAfterFailure = false
    }

    override func tearDown() async throws {
        await Self.restoreAppearanceIfNeeded()
        try await super.tearDown()
    }

    @MainActor
    func testSettingsShowsAccountSyncAndBackupSectionsInGuestMode() {
        let app = launchApp(arguments: ["-habitoSeedReset"])
        openSection("Settings", in: app)
        XCTAssertTrue(app.navigationBars["Settings"].waitForExistence(timeout: 5))

        let list = scrollContainer(in: app)

        // Account section (guest / local-only mode, no dead auth inputs)
        let accountSection = element("settings.account.section", in: app)
        scrollTo(accountSection, in: list)
        XCTAssertTrue(accountSection.waitForExistence(timeout: 3), "Expected Account section in Settings")

        let accountStatus = element("settings.account.status", in: app)
        scrollTo(accountStatus, in: list)
        XCTAssertTrue(accountStatus.waitForExistence(timeout: 3), "Expected account status row in Settings")
        let accountText = combinedText(of: accountStatus)
        XCTAssertTrue(
            accountText.localizedCaseInsensitiveContains("local")
                || accountText.localizedCaseInsensitiveContains("guest"),
            "Expected guest/local-only account status copy, got '\(accountText)'"
        )
        XCTAssertFalse(
            element("auth.email", in: app).exists,
            "Guest-mode Settings must not expose dead email input"
        )
        XCTAssertFalse(
            element("auth.password", in: app).exists,
            "Guest-mode Settings must not expose dead password input"
        )

        // Sync section (visible with disabled Sync Now in guest mode)
        let syncSection = element("settings.sync.section", in: app)
        scrollTo(syncSection, in: list)
        XCTAssertTrue(syncSection.waitForExistence(timeout: 3), "Expected Sync section in Settings")

        let syncStatus = element("settings.sync.status", in: app)
        scrollTo(syncStatus, in: list)
        XCTAssertTrue(syncStatus.waitForExistence(timeout: 3), "Expected sync status row in Settings")
        XCTAssertFalse(
            combinedText(of: syncStatus).trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
            "Sync status must have non-empty copy"
        )

        let syncNow = app.buttons["settings.sync.syncNow"]
        scrollTo(syncNow, in: list)
        XCTAssertTrue(syncNow.waitForExistence(timeout: 3), "Expected Sync Now button in Settings")
        XCTAssertFalse(syncNow.isEnabled, "Sync Now must be disabled in guest mode")

        // Backup section (plaintext warning, accessible Export/Import meeting 44pt target)
        let backupSection = element("settings.backup.section", in: app)
        scrollTo(backupSection, in: list)
        XCTAssertTrue(backupSection.waitForExistence(timeout: 3), "Expected Backup section in Settings")

        let backupWarning = element("settings.backup.warning", in: app)
        scrollTo(backupWarning, in: list)
        XCTAssertTrue(backupWarning.waitForExistence(timeout: 3), "Expected backup warning copy in Settings")
        let warningText = combinedText(of: backupWarning)
        XCTAssertTrue(
            warningText.localizedCaseInsensitiveContains("plaintext")
                || warningText.localizedCaseInsensitiveContains("unencrypted")
                || warningText.localizedCaseInsensitiveContains("not encrypted"),
            "Expected plaintext/unencrypted backup warning copy, got '\(warningText)'"
        )

        let exportButton = app.buttons["settings.backup.export"]
        scrollTo(exportButton, in: list)
        XCTAssertTrue(exportButton.waitForExistence(timeout: 3), "Expected backup Export button")
        assertVoiceOverLabel(exportButton, description: "Backup Export button")
        XCTAssertGreaterThanOrEqual(
            exportButton.frame.height,
            44,
            "Backup Export button must meet 44pt height target"
        )

        let importButton = app.buttons["settings.backup.import"]
        scrollTo(importButton, in: list)
        XCTAssertTrue(importButton.waitForExistence(timeout: 3), "Expected backup Import button")
        assertVoiceOverLabel(importButton, description: "Backup Import button")
        XCTAssertGreaterThanOrEqual(
            importButton.frame.height,
            44,
            "Backup Import button must meet 44pt height target"
        )
    }

    @MainActor
    func testSettingsAuthSyncDarkAndAX5Screenshot() {
        let app = launchApp(arguments: [
            "-habitoSeedReset",
            "-UIPreferredContentSizeCategoryName",
            "UICTContentSizeCategoryAccessibilityXXXL",
        ])
        openSection("Settings", in: app)
        XCTAssertTrue(app.navigationBars["Settings"].waitForExistence(timeout: 5))

        let list = scrollContainer(in: app)

        // Enable Dark appearance for screenshot audit.
        let darkButton = app.buttons["settings.appearance.dark"]
        scrollTo(darkButton, in: list)
        XCTAssertTrue(darkButton.waitForExistence(timeout: 3), "Expected Dark appearance button")
        Self.didChangeAppearance = true
        darkButton.tap()
        XCTAssertTrue(darkButton.isSelected, "Dark appearance should be selected")

        // Scroll back to top of Settings before checking Account, Sync, and Backup in order.
        let accountSection = element("settings.account.section", in: app)
        var backSwipes = 0
        while (!accountSection.exists || !accountSection.isHittable) && backSwipes < 10 {
            list.swipeDown()
            backSwipes += 1
        }
        XCTAssertTrue(accountSection.waitForExistence(timeout: 3), "Account section should be reachable in Dark AX5")
        let accountStatus = element("settings.account.status", in: app)
        scrollTo(accountStatus, in: list)
        XCTAssertTrue(accountStatus.waitForExistence(timeout: 3), "Account status should be reachable in Dark AX5")
        XCTAssertFalse(combinedText(of: accountStatus).trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
        attachScreenshot(of: app, named: "settings-auth-sync-dark-ax5-account")

        let syncSection = element("settings.sync.section", in: app)
        scrollTo(syncSection, in: list)
        XCTAssertTrue(syncSection.waitForExistence(timeout: 3), "Sync section should be reachable in Dark AX5")
        let syncNow = app.buttons["settings.sync.syncNow"]
        scrollTo(syncNow, in: list)
        XCTAssertTrue(syncNow.waitForExistence(timeout: 3), "Sync Now should be reachable in Dark AX5")
        XCTAssertFalse(syncNow.isEnabled, "Sync Now should remain disabled in guest mode under Dark AX5")

        let backupSection = element("settings.backup.section", in: app)
        scrollTo(backupSection, in: list)
        XCTAssertTrue(backupSection.waitForExistence(timeout: 3), "Backup section should be reachable in Dark AX5")
        let backupWarning = element("settings.backup.warning", in: app)
        scrollTo(backupWarning, in: list)
        XCTAssertTrue(backupWarning.waitForExistence(timeout: 3), "Backup warning should be reachable in Dark AX5")
        let exportButton = app.buttons["settings.backup.export"]
        scrollTo(exportButton, in: list)
        XCTAssertTrue(exportButton.waitForExistence(timeout: 3), "Backup Export should be reachable in Dark AX5")
        let importButton = app.buttons["settings.backup.import"]
        scrollTo(importButton, in: list)
        XCTAssertTrue(importButton.waitForExistence(timeout: 3), "Backup Import should be reachable in Dark AX5")
        attachScreenshot(of: app, named: "settings-auth-sync-dark-ax5-backup")
    }

    // MARK: - Helpers

    @MainActor
    private func launchApp(arguments: [String]) -> XCUIApplication {
        let app = XCUIApplication()
        app.launchArguments = arguments
        app.launch()
        return app
    }

    @MainActor
    private static func openSection(_ title: String, in app: XCUIApplication) {
        if UIDevice.current.userInterfaceIdiom == .pad {
            if title == "Settings" {
                let byID = app.descendants(matching: .any)["nav.settings"]
                if byID.waitForExistence(timeout: 3) {
                    byID.tap()
                    return
                }
            }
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
            XCTAssertTrue(tab.waitForExistence(timeout: 5), "Expected tab '\(title)'")
            tab.tap()
        }
    }

    @MainActor
    private func openSection(_ title: String, in app: XCUIApplication) {
        Self.openSection(title, in: app)
    }

    @MainActor
    private func element(_ identifier: String, in app: XCUIApplication) -> XCUIElement {
        app.descendants(matching: .any)[identifier]
    }

    @MainActor
    private static func scrollContainer(in app: XCUIApplication) -> XCUIElement {
        if app.collectionViews.firstMatch.exists {
            return app.collectionViews.firstMatch
        }
        if app.tables.firstMatch.exists {
            return app.tables.firstMatch
        }
        return app.scrollViews.firstMatch
    }

    @MainActor
    private func scrollContainer(in app: XCUIApplication) -> XCUIElement {
        Self.scrollContainer(in: app)
    }

    @MainActor
    private static func scrollTo(_ target: XCUIElement, in container: XCUIElement, maxSwipes: Int = 10) {
        var swipes = 0
        while (!target.exists || !target.isHittable) && swipes < maxSwipes {
            guard container.exists else { break }
            container.swipeUp()
            swipes += 1
        }
    }

    @MainActor
    private func scrollTo(_ target: XCUIElement, in container: XCUIElement, maxSwipes: Int = 10) {
        Self.scrollTo(target, in: container, maxSwipes: maxSwipes)
    }

    @MainActor
    private func combinedText(of element: XCUIElement) -> String {
        let value = (element.value as? String) ?? ""
        return "\(element.label) \(value)"
    }

    @MainActor
    private func assertVoiceOverLabel(
        _ element: XCUIElement,
        description: String,
        file: StaticString = #filePath,
        line: UInt = #line
    ) {
        let trimmed = element.label.trimmingCharacters(in: .whitespacesAndNewlines)
        XCTAssertFalse(trimmed.isEmpty, "\(description) must have a non-empty VoiceOver label", file: file, line: line)
    }

    @MainActor
    private func attachScreenshot(of app: XCUIApplication, named name: String) {
        let attachment = XCTAttachment(screenshot: app.screenshot())
        attachment.name = name
        attachment.lifetime = .keepAlways
        add(attachment)
    }

    @MainActor
    private static func restoreAppearanceIfNeeded() {
        guard didChangeAppearance else { return }
        let app = XCUIApplication()
        if app.state == .notRunning || app.state == .unknown {
            app.launch()
        }
        openSection("Settings", in: app)
        let list = scrollContainer(in: app)
        let systemButton = app.buttons["settings.appearance.system"]
        scrollTo(systemButton, in: list)
        if systemButton.waitForExistence(timeout: 3), !systemButton.isSelected {
            systemButton.tap()
        }
        didChangeAppearance = false
    }
}
