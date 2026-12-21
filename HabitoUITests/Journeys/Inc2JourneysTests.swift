import Foundation
import XCTest

nonisolated final class Inc2JourneysTests: XCTestCase {
    @MainActor private static var didChangeAppearance = false

    override func setUp() {
        super.setUp()
        continueAfterFailure = false
    }

    override func tearDown() async throws {
        await Self.restoreAppearanceIfNeeded()
        try await super.tearDown()
    }

    // MARK: - J1 Guest-mode Settings sections, Sync disabled, Backup warning & tap targets

    @MainActor
    func testInc2_guestModeSettingsSectionsControlsAndTapTargets() {
        let app = JourneyHelpers.launchApp(arguments: [JourneyLaunch.resetFlag])
        JourneyHelpers.openSection("Settings", in: app)

        let settingsView = JourneyHelpers.element("settings.view", in: app)
        XCTAssertTrue(settingsView.waitForExistence(timeout: JourneyHelpers.defaultTimeout), "Expected settings.view")

        let container = settingsScrollContainer(in: app)

        // Account section
        let accountHeader = JourneyHelpers.element("settings.account.section", in: app)
        let accountStatus = JourneyHelpers.element("settings.account.status", in: app)
        scrollToIfNeeded(accountStatus, in: container)
        XCTAssertTrue(accountHeader.exists, "Expected Account section header")
        XCTAssertTrue(accountStatus.waitForExistence(timeout: 3), "Expected settings.account.status")
        JourneyHelpers.assertVoiceOverReady(accountStatus, description: "Account status row")

        // Sync section
        let syncHeader = JourneyHelpers.element("settings.sync.section", in: app)
        let syncStatus = JourneyHelpers.element("settings.sync.status", in: app)
        let syncNow = app.buttons["settings.sync.syncNow"]
        scrollToIfNeeded(syncNow, in: container)
        XCTAssertTrue(syncHeader.exists, "Expected Sync section header")
        XCTAssertTrue(syncStatus.exists, "Expected settings.sync.status")
        XCTAssertTrue(syncNow.waitForExistence(timeout: 3), "Expected settings.sync.syncNow")
        XCTAssertFalse(syncNow.isEnabled, "Sync Now must be disabled in guest / unconfigured mode")
        JourneyHelpers.assertVoiceOverReady(syncNow, description: "Sync Now button")

        // Backup section
        let backupHeader = JourneyHelpers.element("settings.backup.section", in: app)
        let backupWarning = JourneyHelpers.element("settings.backup.warning", in: app)
        let exportButton = app.buttons["settings.backup.export"]
        let importButton = app.buttons["settings.backup.import"]
        scrollToIfNeeded(importButton, in: container)

        XCTAssertTrue(backupHeader.exists, "Expected Backup section header")
        XCTAssertTrue(backupWarning.waitForExistence(timeout: 3), "Expected settings.backup.warning")
        XCTAssertTrue(
            backupWarning.label.localizedCaseInsensitiveContains("plaintext")
                || backupWarning.label.localizedCaseInsensitiveContains("unencrypted"),
            "Backup warning should inform users that backups are unencrypted plaintext JSON; got '\(backupWarning.label)'"
        )
        JourneyHelpers.assertVoiceOverReady(backupWarning, description: "Backup warning banner")

        XCTAssertTrue(exportButton.waitForExistence(timeout: 3), "Expected settings.backup.export")
        XCTAssertTrue(importButton.waitForExistence(timeout: 3), "Expected settings.backup.import")
        XCTAssertTrue(exportButton.isEnabled, "Export Backup should be enabled in guest mode")
        XCTAssertTrue(importButton.isEnabled, "Import Backup should be enabled in guest mode")
        JourneyHelpers.assertVoiceOverReady(exportButton, description: "Export Backup button")
        JourneyHelpers.assertVoiceOverReady(importButton, description: "Import Backup button")
        JourneyHelpers.assertMinTapTarget(exportButton, description: "Export Backup button")
        JourneyHelpers.assertMinTapTarget(importButton, description: "Import Backup button")

        JourneyHelpers.attachScreenshot(of: app, named: "inc2-settings-guest-mode", to: self)
    }

    // MARK: - J2 Unconfigured cloud state messaging & Auth sheet reachability

    @MainActor
    func testInc2_unconfiguredCloudStateMessagingAndAuthEntry() {
        let app = JourneyHelpers.launchApp(arguments: [JourneyLaunch.resetFlag])
        JourneyHelpers.openSection("Settings", in: app)
        XCTAssertTrue(JourneyHelpers.element("settings.view", in: app).waitForExistence(timeout: JourneyHelpers.defaultTimeout))

        let container = settingsScrollContainer(in: app)
        let accountStatus = JourneyHelpers.element("settings.account.status", in: app)
        XCTAssertTrue(accountStatus.waitForExistence(timeout: 3), "Expected settings.account.status")

        let signInButton = app.buttons["settings.account.signIn"]
        if signInButton.exists {
            // Configured cloud build: verify Auth sheet opens and cancels cleanly.
            XCTAssertTrue(signInButton.isEnabled, "Sign In button should be enabled when cloud is configured")
            signInButton.tap()
            XCTAssertTrue(JourneyHelpers.element("auth.sheet", in: app).waitForExistence(timeout: 5), "Expected auth.sheet")
            XCTAssertTrue(JourneyHelpers.element("auth.email", in: app).exists, "Expected auth.email")
            XCTAssertTrue(JourneyHelpers.element("auth.password", in: app).exists, "Expected auth.password")
            XCTAssertTrue(app.buttons["auth.submit"].exists, "Expected auth.submit")
            JourneyHelpers.attachScreenshot(of: app, named: "inc2-auth-sheet-configured", to: self)
            app.buttons["auth.cancel"].tap()
            XCTAssertTrue(JourneyHelpers.element("settings.view", in: app).waitForExistence(timeout: 3))
        } else {
            // Unconfigured local-only build (default without Config/Local.xcconfig).
            let accountLabel = accountStatus.label
            XCTAssertTrue(
                accountLabel.localizedCaseInsensitiveContains("Local-Only Mode")
                    || accountLabel.localizedCaseInsensitiveContains("disabled"),
                "Expected local-only messaging in settings.account.status; got '\(accountLabel)'"
            )
            XCTAssertTrue(
                accountLabel.localizedCaseInsensitiveContains("Supabase")
                    || accountLabel.localizedCaseInsensitiveContains("Local.xcconfig"),
                "Expected configuration hint in settings.account.status; got '\(accountLabel)'"
            )

            XCTAssertFalse(app.buttons["settings.account.signOut"].exists, "Sign Out must not appear in unconfigured mode")
            XCTAssertFalse(app.buttons["settings.account.delete"].exists, "Delete Account must not appear in unconfigured mode")
            XCTAssertFalse(JourneyHelpers.element("auth.sheet", in: app).exists, "Auth sheet must not be presented in unconfigured mode")

            let syncStatus = JourneyHelpers.element("settings.sync.status", in: app)
            scrollToIfNeeded(syncStatus, in: container)
            XCTAssertTrue(syncStatus.exists, "Expected settings.sync.status")
            XCTAssertTrue(
                syncStatus.label.localizedCaseInsensitiveContains("Local Only"),
                "Expected 'Local Only' sync status; got '\(syncStatus.label)'"
            )

            let lastSynced = JourneyHelpers.element("settings.sync.lastSynced", in: app)
            XCTAssertTrue(lastSynced.exists, "Expected settings.sync.lastSynced")
            XCTAssertTrue(
                lastSynced.label.localizedCaseInsensitiveContains("Never"),
                "Expected 'Never' for last synced in fresh guest state; got '\(lastSynced.label)'"
            )

            let pendingCount = JourneyHelpers.element("settings.sync.pendingCount", in: app)
            XCTAssertTrue(pendingCount.exists, "Expected settings.sync.pendingCount")
            XCTAssertTrue(
                pendingCount.label.contains("0"),
                "Expected 0 pending changes in fresh unconfigured state; got '\(pendingCount.label)'"
            )

            let syncNow = app.buttons["settings.sync.syncNow"]
            XCTAssertTrue(syncNow.exists, "Expected settings.sync.syncNow")
            XCTAssertFalse(syncNow.isEnabled, "Sync Now must remain disabled when cloud is unconfigured")

            JourneyHelpers.attachScreenshot(of: app, named: "inc2-settings-cloud-state", to: self)
        }
    }

    // MARK: - J3 Dark mode + AX5 Dynamic Type reachability with screenshots

    @MainActor
    func testInc2_darkModeAndAX5DynamicTypeReachability() {
        let app = JourneyHelpers.launchApp(arguments: [JourneyLaunch.resetFlag] + JourneyLaunch.ax5Arguments)
        JourneyHelpers.openSection("Settings", in: app)
        XCTAssertTrue(JourneyHelpers.element("settings.view", in: app).waitForExistence(timeout: JourneyHelpers.defaultTimeout))

        let container = settingsScrollContainer(in: app)

        // Switch appearance to Dark
        let darkButton = app.buttons["settings.appearance.dark"]
        JourneyHelpers.scrollTo(darkButton, in: container, maxSwipes: 12)
        XCTAssertTrue(darkButton.waitForExistence(timeout: 3), "Expected settings.appearance.dark at AX5")
        darkButton.tap()
        Self.didChangeAppearance = true
        XCTAssertTrue(
            JourneyHelpers.waitForPredicate(timeout: 3) { darkButton.isSelected },
            "Dark appearance option should become selected"
        )

        // Scroll back to top to inspect Account & Sync at Dark + AX5
        scrollToTop(of: container, until: JourneyHelpers.element("settings.account.status", in: app))
        let accountStatus = JourneyHelpers.element("settings.account.status", in: app)
        XCTAssertTrue(accountStatus.exists && accountStatus.isHittable, "Account status should be reachable at Dark + AX5")
        JourneyHelpers.attachScreenshot(of: app, named: "inc2-settings-dark-ax5-account", to: self)

        // Scroll to Sync section rows sequentially (Form recycles off-screen cells at AX5)
        let syncStatus = JourneyHelpers.element("settings.sync.status", in: app)
        scrollToIfNeeded(syncStatus, in: container, maxSwipes: 12)
        XCTAssertTrue(syncStatus.exists && syncStatus.isHittable, "Sync status must be reachable at Dark + AX5")

        let syncLastSynced = JourneyHelpers.element("settings.sync.lastSynced", in: app)
        scrollToIfNeeded(syncLastSynced, in: container, maxSwipes: 12)
        XCTAssertTrue(syncLastSynced.exists && syncLastSynced.isHittable, "Last Synced must be reachable at Dark + AX5")

        let syncPending = JourneyHelpers.element("settings.sync.pendingCount", in: app)
        scrollToIfNeeded(syncPending, in: container, maxSwipes: 12)
        XCTAssertTrue(syncPending.exists && syncPending.isHittable, "Pending Changes must be reachable at Dark + AX5")

        let syncNow = app.buttons["settings.sync.syncNow"]
        scrollToIfNeeded(syncNow, in: container, maxSwipes: 12)
        XCTAssertTrue(syncNow.exists && syncNow.isHittable, "Sync Now must be reachable at Dark + AX5")
        XCTAssertFalse(syncNow.isEnabled, "Sync Now must remain disabled at Dark + AX5")
        JourneyHelpers.assertMinTapTarget(syncNow, description: "Sync Now button at AX5")
        JourneyHelpers.attachScreenshot(of: app, named: "inc2-settings-dark-ax5-sync", to: self)

        // Scroll to Backup section rows sequentially
        let backupWarning = JourneyHelpers.element("settings.backup.warning", in: app)
        scrollToIfNeeded(backupWarning, in: container, maxSwipes: 12)
        XCTAssertTrue(backupWarning.exists && backupWarning.isHittable, "Backup warning must be reachable at Dark + AX5")

        let exportButton = app.buttons["settings.backup.export"]
        scrollToIfNeeded(exportButton, in: container, maxSwipes: 12)
        XCTAssertTrue(exportButton.exists && exportButton.isHittable, "Export Backup must be reachable at Dark + AX5")
        JourneyHelpers.assertMinTapTarget(exportButton, description: "Export Backup button at AX5")

        let importButton = app.buttons["settings.backup.import"]
        scrollToIfNeeded(importButton, in: container, maxSwipes: 12)
        XCTAssertTrue(importButton.exists && importButton.isHittable, "Import Backup must be reachable at Dark + AX5")
        JourneyHelpers.assertMinTapTarget(importButton, description: "Import Backup button at AX5")
        JourneyHelpers.attachScreenshot(of: app, named: "inc2-settings-dark-ax5-backup", to: self)

        // Restore System appearance while we can scroll to it at AX5
        let systemButton = app.buttons["settings.appearance.system"]
        scrollToIfNeeded(systemButton, in: container, maxSwipes: 12)
        if systemButton.waitForExistence(timeout: 3), !systemButton.isSelected {
            systemButton.tap()
            _ = JourneyHelpers.waitForPredicate(timeout: 3) { systemButton.isSelected }
            Self.didChangeAppearance = false
        }
    }

    // MARK: - J4 Increment 1 regression: Settings -> Today -> Habits navigation

    @MainActor
    func testInc2_increment1NavigationRegressionSettingsTodayHabits() {
        let app = JourneyHelpers.launchApp(arguments: [JourneyLaunch.resetFlag])

        JourneyHelpers.openSection("Settings", in: app)
        XCTAssertTrue(JourneyHelpers.element("settings.view", in: app).waitForExistence(timeout: JourneyHelpers.defaultTimeout))
        XCTAssertTrue(JourneyHelpers.element("settings.account.section", in: app).exists)
        XCTAssertTrue(JourneyHelpers.element("settings.sync.section", in: app).exists)

        JourneyHelpers.openSection("Today", in: app)
        XCTAssertTrue(JourneyHelpers.element("today.view", in: app).waitForExistence(timeout: JourneyHelpers.defaultTimeout))

        JourneyHelpers.openHabits(in: app)
        XCTAssertTrue(JourneyHelpers.element("habits.view", in: app).waitForExistence(timeout: JourneyHelpers.defaultTimeout))

        JourneyHelpers.goBack(in: app)
        XCTAssertTrue(JourneyHelpers.element("today.view", in: app).waitForExistence(timeout: JourneyHelpers.defaultTimeout))

        JourneyHelpers.openSection("Settings", in: app)
        XCTAssertTrue(JourneyHelpers.element("settings.view", in: app).waitForExistence(timeout: JourneyHelpers.defaultTimeout))
        XCTAssertFalse(app.buttons["settings.sync.syncNow"].isEnabled, "Sync Now should stay disabled after navigating back")

        JourneyHelpers.attachScreenshot(of: app, named: "inc2-regression-settings-today-habits", to: self)
    }

    // MARK: - Helpers

    @MainActor
    private func settingsScrollContainer(in app: XCUIApplication) -> XCUIElement {
        app.collectionViews.firstMatch.exists ? app.collectionViews.firstMatch : app.tables.firstMatch
    }

    @MainActor
    private func scrollToIfNeeded(
        _ target: XCUIElement,
        in container: XCUIElement,
        maxSwipes: Int = 10
    ) {
        if target.exists && target.isHittable { return }
        JourneyHelpers.scrollTo(target, in: container, maxSwipes: maxSwipes)
    }

    @MainActor
    private func scrollToTop(
        of container: XCUIElement,
        until target: XCUIElement,
        maxSwipes: Int = 12
    ) {
        var swipes = 0
        while (!target.exists || !target.isHittable) && swipes < maxSwipes {
            container.swipeDown()
            swipes += 1
        }
    }

    @MainActor
    private static func restoreAppearanceIfNeeded() {
        guard didChangeAppearance else { return }
        let app = XCUIApplication()
        guard app.state == .runningForeground else {
            didChangeAppearance = false
            return
        }
        JourneyHelpers.restoreSystemAppearance(in: app)
        didChangeAppearance = false
    }
}
