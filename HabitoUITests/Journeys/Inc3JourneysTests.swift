import Foundation
import XCTest

nonisolated final class Inc3JourneysTests: XCTestCase {
    @MainActor private static var didChangeAppearance = false

    override func setUp() {
        super.setUp()
        continueAfterFailure = false
    }

    override func tearDown() async throws {
        await Self.restoreAppearanceIfNeeded()
        try await super.tearDown()
    }

    // MARK: - J1 Settings -> Reminders & Digest defaults, toggling, and persistence across relaunch

    @MainActor
    func testInc3_remindersDigestDefaultsToggleAndPersistAcrossRelaunch() {
        let monitor = addUIInterruptionMonitor(withDescription: "Notification Permission") { alert in
            let allow = alert.buttons["Allow"]
            if allow.exists {
                allow.tap()
                return true
            }
            let dontAllow = alert.buttons["Don’t Allow"]
            if dontAllow.exists {
                dontAllow.tap()
                return true
            }
            let denyASCII = alert.buttons["Don't Allow"]
            if denyASCII.exists {
                denyASCII.tap()
                return true
            }
            return false
        }
        defer { removeUIInterruptionMonitor(monitor) }

        var app = JourneyHelpers.launchApp(arguments: [JourneyLaunch.resetFlag])
        openSettings(in: app)

        let container = settingsScrollContainer(in: app)
        let remindersHeader = JourneyHelpers.element("settings.reminders.section", in: app)
        scrollToIfNeeded(remindersHeader, in: container)
        XCTAssertTrue(remindersHeader.waitForExistence(timeout: 3), "Expected settings.reminders.section")

        let morningToggle = switchElement("settings.reminders.morningToggle", in: app)
        scrollToIfNeeded(morningToggle, in: container)
        XCTAssertTrue(morningToggle.waitForExistence(timeout: 3), "Expected settings.reminders.morningToggle")
        JourneyHelpers.assertVoiceOverReady(morningToggle, description: "Morning Digest toggle")
        JourneyHelpers.assertMinTapTarget(morningToggle, description: "Morning Digest toggle")

        let eveningToggle = switchElement("settings.reminders.eveningToggle", in: app)
        scrollToIfNeeded(eveningToggle, in: container)
        XCTAssertTrue(eveningToggle.waitForExistence(timeout: 3), "Expected settings.reminders.eveningToggle")
        JourneyHelpers.assertVoiceOverReady(eveningToggle, description: "Evening Digest toggle")
        JourneyHelpers.assertMinTapTarget(eveningToggle, description: "Evening Digest toggle")

        let initialMorningOn = isSwitchOn(morningToggle)
        let initialEveningOn = isSwitchOn(eveningToggle)
        // Fresh default is false/false; if a prior run left them on, still verify toggle persistence cleanly.
        if !initialMorningOn {
            XCTAssertFalse(
                JourneyHelpers.element("settings.reminders.morningTime", in: app).exists,
                "Morning Time picker should be hidden when Morning Digest is off"
            )
        }
        if !initialEveningOn {
            XCTAssertFalse(
                JourneyHelpers.element("settings.reminders.eveningTime", in: app).exists,
                "Evening Time picker should be hidden when Evening Digest is off"
            )
        }

        // Toggle Morning Digest ON
        setSwitch(morningToggle, on: true, in: app)
        handleNotificationPermissionAlertIfPresent()
        XCTAssertTrue(
            JourneyHelpers.waitForPredicate(timeout: 4) { isSwitchOn(morningToggle) },
            "Morning Digest toggle should remain on after tapping"
        )
        let morningTime = JourneyHelpers.element("settings.reminders.morningTime", in: app)
        scrollToIfNeeded(morningTime, in: container)
        XCTAssertTrue(morningTime.waitForExistence(timeout: 3), "Expected settings.reminders.morningTime when enabled")

        // Toggle Evening Digest ON
        scrollToIfNeeded(eveningToggle, in: container)
        setSwitch(eveningToggle, on: true, in: app)
        handleNotificationPermissionAlertIfPresent()
        XCTAssertTrue(
            JourneyHelpers.waitForPredicate(timeout: 4) { isSwitchOn(eveningToggle) },
            "Evening Digest toggle should remain on after tapping"
        )
        let eveningTime = JourneyHelpers.element("settings.reminders.eveningTime", in: app)
        scrollToIfNeeded(eveningTime, in: container)
        XCTAssertTrue(eveningTime.waitForExistence(timeout: 3), "Expected settings.reminders.eveningTime when enabled")

        JourneyHelpers.attachScreenshot(of: app, named: "inc3-settings-reminders-enabled", to: self)

        // Relaunch and verify persistence
        app.terminate()
        app = JourneyHelpers.launchApp(arguments: [JourneyLaunch.resetFlag])
        openSettings(in: app)

        let relaunchedContainer = settingsScrollContainer(in: app)
        let relaunchedMorning = switchElement("settings.reminders.morningToggle", in: app)
        scrollToIfNeeded(relaunchedMorning, in: relaunchedContainer)
        XCTAssertTrue(relaunchedMorning.waitForExistence(timeout: 3), "Expected Morning Digest toggle after relaunch")
        XCTAssertTrue(isSwitchOn(relaunchedMorning), "Morning Digest enabled state should persist across relaunch")
        let relaunchedMorningTime = JourneyHelpers.element("settings.reminders.morningTime", in: app)
        scrollToIfNeeded(relaunchedMorningTime, in: relaunchedContainer)
        XCTAssertTrue(relaunchedMorningTime.waitForExistence(timeout: 3), "Morning Time picker should persist across relaunch")

        let relaunchedEvening = switchElement("settings.reminders.eveningToggle", in: app)
        scrollToIfNeeded(relaunchedEvening, in: relaunchedContainer)
        XCTAssertTrue(relaunchedEvening.waitForExistence(timeout: 3), "Expected Evening Digest toggle after relaunch")
        XCTAssertTrue(isSwitchOn(relaunchedEvening), "Evening Digest enabled state should persist across relaunch")
        let relaunchedEveningTime = JourneyHelpers.element("settings.reminders.eveningTime", in: app)
        scrollToIfNeeded(relaunchedEveningTime, in: relaunchedContainer)
        XCTAssertTrue(relaunchedEveningTime.waitForExistence(timeout: 3), "Evening Time picker should persist across relaunch")

        // Restore initial state
        scrollToIfNeeded(relaunchedMorning, in: relaunchedContainer)
        setSwitch(relaunchedMorning, on: initialMorningOn, in: app)
        scrollToIfNeeded(relaunchedEvening, in: relaunchedContainer)
        setSwitch(relaunchedEvening, on: initialEveningOn, in: app)
    }

    // MARK: - J2 Settings -> Privacy: Content Privacy persists & App Lock state

    @MainActor
    func testInc3_privacySectionContentPrivacyPersistsAndAppLockState() {
        var app = JourneyHelpers.launchApp(arguments: [JourneyLaunch.resetFlag])
        openSettings(in: app)

        let container = settingsScrollContainer(in: app)
        let privacyHeader = JourneyHelpers.element("settings.privacy.section", in: app)
        scrollToIfNeeded(privacyHeader, in: container)
        XCTAssertTrue(privacyHeader.waitForExistence(timeout: 3), "Expected settings.privacy.section")

        let appLockToggle = switchElement("settings.privacy.appLockToggle", in: app)
        scrollToIfNeeded(appLockToggle, in: container)
        XCTAssertTrue(appLockToggle.waitForExistence(timeout: 3), "Expected settings.privacy.appLockToggle")
        JourneyHelpers.assertVoiceOverReady(appLockToggle, description: "App Lock toggle")
        JourneyHelpers.assertMinTapTarget(appLockToggle, description: "App Lock toggle")

        if !appLockToggle.isEnabled {
            let reason = JourneyHelpers.element("settings.privacy.unavailableReason", in: app)
            scrollToIfNeeded(reason, in: container)
            XCTAssertTrue(
                reason.waitForExistence(timeout: 3),
                "Expected settings.privacy.unavailableReason when App Lock is disabled"
            )
            XCTAssertFalse(
                reason.label.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
                "App Lock unavailable reason must explain why it is disabled"
            )
        }

        let contentPrivacyToggle = switchElement("settings.privacy.contentPrivacyToggle", in: app)
        scrollToIfNeeded(contentPrivacyToggle, in: container)
        XCTAssertTrue(contentPrivacyToggle.waitForExistence(timeout: 3), "Expected settings.privacy.contentPrivacyToggle")
        XCTAssertTrue(contentPrivacyToggle.isEnabled, "Content Privacy toggle should be enabled")
        JourneyHelpers.assertVoiceOverReady(contentPrivacyToggle, description: "Content Privacy toggle")
        JourneyHelpers.assertMinTapTarget(contentPrivacyToggle, description: "Content Privacy toggle")

        let initialPrivacyOn = isSwitchOn(contentPrivacyToggle)
        let targetPrivacyOn = !initialPrivacyOn
        setSwitch(contentPrivacyToggle, on: targetPrivacyOn, in: app)
        XCTAssertTrue(
            JourneyHelpers.waitForPredicate(timeout: 3) { isSwitchOn(contentPrivacyToggle) == targetPrivacyOn },
            "Content Privacy toggle should update to \(targetPrivacyOn)"
        )

        JourneyHelpers.attachScreenshot(of: app, named: "inc3-settings-privacy", to: self)

        // Relaunch and verify Content Privacy persistence
        app.terminate()
        app = JourneyHelpers.launchApp(arguments: [JourneyLaunch.resetFlag])
        openSettings(in: app)

        let relaunchedContainer = settingsScrollContainer(in: app)
        let relaunchedPrivacyToggle = switchElement("settings.privacy.contentPrivacyToggle", in: app)
        scrollToIfNeeded(relaunchedPrivacyToggle, in: relaunchedContainer)
        XCTAssertTrue(relaunchedPrivacyToggle.waitForExistence(timeout: 3), "Expected Content Privacy toggle after relaunch")
        XCTAssertEqual(
            isSwitchOn(relaunchedPrivacyToggle),
            targetPrivacyOn,
            "Content Privacy state should persist across relaunch"
        )

        // Restore initial state
        setSwitch(relaunchedPrivacyToggle, on: initialPrivacyOn, in: app)
    }

    // MARK: - J3 Dark mode + AX5 Dynamic Type reachability with screenshots

    @MainActor
    func testInc3_darkModeAndAX5DynamicTypeReachability() {
        let app = JourneyHelpers.launchApp(arguments: [JourneyLaunch.resetFlag] + JourneyLaunch.ax5Arguments)
        openSettings(in: app)

        let container = settingsScrollContainer(in: app)

        // Switch appearance to Dark
        let darkButton = app.buttons["settings.appearance.dark"]
        JourneyHelpers.scrollTo(darkButton, in: container, maxSwipes: 14)
        XCTAssertTrue(darkButton.waitForExistence(timeout: 3), "Expected settings.appearance.dark at AX5")
        darkButton.tap()
        Self.didChangeAppearance = true
        XCTAssertTrue(
            JourneyHelpers.waitForPredicate(timeout: 3) { darkButton.isSelected },
            "Dark appearance option should become selected"
        )

        // Scroll back up to Privacy & Reminders (they sit above Appearance in Settings Form)
        let remindersHeader = JourneyHelpers.element("settings.reminders.section", in: app)
        scrollUpTo(remindersHeader, in: container, maxSwipes: 14)
        XCTAssertTrue(remindersHeader.exists && remindersHeader.isHittable, "Reminders section header must be reachable at Dark + AX5")

        let morningToggle = switchElement("settings.reminders.morningToggle", in: app)
        scrollToIfNeeded(morningToggle, in: container, maxSwipes: 12)
        XCTAssertTrue(morningToggle.exists && morningToggle.isHittable, "Morning Digest toggle must be reachable at Dark + AX5")
        JourneyHelpers.assertMinTapTarget(morningToggle, description: "Morning Digest toggle at AX5")

        let eveningToggle = switchElement("settings.reminders.eveningToggle", in: app)
        scrollToIfNeeded(eveningToggle, in: container, maxSwipes: 12)
        XCTAssertTrue(eveningToggle.exists && eveningToggle.isHittable, "Evening Digest toggle must be reachable at Dark + AX5")
        JourneyHelpers.assertMinTapTarget(eveningToggle, description: "Evening Digest toggle at AX5")
        JourneyHelpers.attachScreenshot(of: app, named: "inc3-settings-dark-ax5-reminders", to: self)

        // Scroll down sequentially to Privacy section rows
        let privacyHeader = JourneyHelpers.element("settings.privacy.section", in: app)
        scrollToIfNeeded(privacyHeader, in: container, maxSwipes: 12)
        XCTAssertTrue(privacyHeader.exists && privacyHeader.isHittable, "Privacy section header must be reachable at Dark + AX5")

        let appLockToggle = switchElement("settings.privacy.appLockToggle", in: app)
        scrollToIfNeeded(appLockToggle, in: container, maxSwipes: 12)
        XCTAssertTrue(appLockToggle.exists && appLockToggle.isHittable, "App Lock toggle must be reachable at Dark + AX5")
        JourneyHelpers.assertMinTapTarget(appLockToggle, description: "App Lock toggle at AX5")

        let contentPrivacyToggle = switchElement("settings.privacy.contentPrivacyToggle", in: app)
        scrollToIfNeeded(contentPrivacyToggle, in: container, maxSwipes: 12)
        XCTAssertTrue(contentPrivacyToggle.exists && contentPrivacyToggle.isHittable, "Content Privacy toggle must be reachable at Dark + AX5")
        JourneyHelpers.assertMinTapTarget(contentPrivacyToggle, description: "Content Privacy toggle at AX5")
        JourneyHelpers.attachScreenshot(of: app, named: "inc3-settings-dark-ax5-privacy", to: self)

        // Restore System appearance cleanly
        let systemButton = app.buttons["settings.appearance.system"]
        scrollToIfNeeded(systemButton, in: container, maxSwipes: 12)
        if systemButton.waitForExistence(timeout: 3), !systemButton.isSelected {
            systemButton.tap()
            _ = JourneyHelpers.waitForPredicate(timeout: 3) { systemButton.isSelected }
            Self.didChangeAppearance = false
        }
    }

    // MARK: - J4 Increment 1 + 2 regression & New Habit editor Reminders section

    @MainActor
    func testInc3_increment1And2RegressionWithHabitEditorReminders() {
        let app = JourneyHelpers.launchApp(arguments: [JourneyLaunch.resetFlag])

        openSettings(in: app)
        let container = settingsScrollContainer(in: app)

        // Confirm Inc2 sections remain present alongside Inc3 sections
        XCTAssertTrue(JourneyHelpers.element("settings.account.section", in: app).exists, "Expected settings.account.section")
        XCTAssertTrue(JourneyHelpers.element("settings.sync.section", in: app).exists, "Expected settings.sync.section")

        let remindersHeader = JourneyHelpers.element("settings.reminders.section", in: app)
        scrollToIfNeeded(remindersHeader, in: container)
        XCTAssertTrue(remindersHeader.waitForExistence(timeout: 3), "Expected settings.reminders.section")

        let privacyHeader = JourneyHelpers.element("settings.privacy.section", in: app)
        scrollToIfNeeded(privacyHeader, in: container)
        XCTAssertTrue(privacyHeader.waitForExistence(timeout: 3), "Expected settings.privacy.section")

        // Settings -> Today -> Habits
        JourneyHelpers.openSection("Today", in: app)
        XCTAssertTrue(JourneyHelpers.element("today.view", in: app).waitForExistence(timeout: JourneyHelpers.defaultTimeout))

        JourneyHelpers.openHabits(in: app)
        XCTAssertTrue(JourneyHelpers.element("habits.view", in: app).waitForExistence(timeout: JourneyHelpers.defaultTimeout))

        // Open New Habit editor and verify Reminders section is visible and usable
        let addHabit = JourneyHelpers.element("habits.addHabit", in: app)
        XCTAssertTrue(addHabit.waitForExistence(timeout: JourneyHelpers.defaultTimeout), "Expected habits.addHabit")
        addHabit.tap()

        XCTAssertTrue(JourneyHelpers.element("habits.editor.name", in: app).waitForExistence(timeout: JourneyHelpers.defaultTimeout))
        let editorContainer = app.collectionViews.firstMatch.exists ? app.collectionViews.firstMatch : app.tables.firstMatch

        let editorRemindersHeader = JourneyHelpers.element("habits.editor.reminders.section", in: app)
        scrollToIfNeeded(editorRemindersHeader, in: editorContainer, maxSwipes: 12)
        XCTAssertTrue(editorRemindersHeader.waitForExistence(timeout: 3), "Expected habits.editor.reminders.section")

        let newReminderTime = JourneyHelpers.element("habits.editor.reminder.newTime", in: app)
        scrollToIfNeeded(newReminderTime, in: editorContainer, maxSwipes: 12)
        XCTAssertTrue(newReminderTime.waitForExistence(timeout: 3), "Expected habits.editor.reminder.newTime")

        let addReminderButton = app.buttons["habits.editor.reminder.add"]
        scrollToIfNeeded(addReminderButton, in: editorContainer, maxSwipes: 12)
        XCTAssertTrue(addReminderButton.waitForExistence(timeout: 3), "Expected habits.editor.reminder.add")
        JourneyHelpers.assertMinTapTarget(addReminderButton, description: "Add Reminder button")

        JourneyHelpers.attachScreenshot(of: app, named: "inc3-habit-editor-reminders", to: self)

        // Cancel editor and return cleanly to Today -> Settings
        let cancelButton = app.buttons["habits.editor.cancel"]
        XCTAssertTrue(cancelButton.waitForExistence(timeout: 3), "Expected habits.editor.cancel")
        cancelButton.tap()
        XCTAssertTrue(JourneyHelpers.element("habits.view", in: app).waitForExistence(timeout: JourneyHelpers.defaultTimeout))

        JourneyHelpers.goBack(in: app)
        XCTAssertTrue(JourneyHelpers.element("today.view", in: app).waitForExistence(timeout: JourneyHelpers.defaultTimeout))

        openSettings(in: app)
        XCTAssertTrue(JourneyHelpers.element("settings.view", in: app).waitForExistence(timeout: JourneyHelpers.defaultTimeout))
    }

    // MARK: - Helpers

    @MainActor
    private func openSettings(in app: XCUIApplication) {
        JourneyHelpers.openSection("Settings", in: app)
        XCTAssertTrue(JourneyHelpers.element("settings.view", in: app).waitForExistence(timeout: JourneyHelpers.defaultTimeout), "Expected settings.view")
    }

    @MainActor
    private func settingsScrollContainer(in app: XCUIApplication) -> XCUIElement {
        app.collectionViews.firstMatch.exists ? app.collectionViews.firstMatch : app.tables.firstMatch
    }

    @MainActor
    private func switchElement(_ identifier: String, in app: XCUIApplication) -> XCUIElement {
        let sw = app.switches[identifier]
        if sw.exists { return sw }
        return JourneyHelpers.element(identifier, in: app)
    }

    @MainActor
    private func isSwitchOn(_ element: XCUIElement) -> Bool {
        let value = JourneyHelpers.valueString(of: element)
        if value == "1" { return true }
        if value == "0" { return false }
        let nested = element.switches.firstMatch
        if nested.exists {
            return JourneyHelpers.valueString(of: nested) == "1"
        }
        return false
    }

    @MainActor
    private func setSwitch(_ element: XCUIElement, on desired: Bool, in app: XCUIApplication) {
        guard isSwitchOn(element) != desired else { return }
        let nested = element.switches.firstMatch
        if nested.exists && nested.isHittable {
            nested.tap()
        } else {
            // Tapping near the trailing edge reliably hits the UISwitch inside a SwiftUI Form row.
            element.coordinate(withNormalizedOffset: CGVector(dx: 0.92, dy: 0.5)).tap()
        }
        // Trigger UI interruption monitor evaluation if a system alert appeared.
        if !JourneyHelpers.waitForPredicate(timeout: 1.5, { isSwitchOn(element) == desired }) {
            handleNotificationPermissionAlertIfPresent()
            app.tap()
        }
    }

    @MainActor
    private func handleNotificationPermissionAlertIfPresent() {
        let springboard = XCUIApplication(bundleIdentifier: "com.apple.springboard")
        let alert = springboard.alerts.firstMatch
        guard alert.waitForExistence(timeout: 1.5) else { return }
        for title in ["Allow", "Don’t Allow", "Don't Allow"] {
            let button = alert.buttons[title]
            if button.exists {
                button.tap()
                return
            }
        }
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
    private func scrollUpTo(
        _ target: XCUIElement,
        in container: XCUIElement,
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
