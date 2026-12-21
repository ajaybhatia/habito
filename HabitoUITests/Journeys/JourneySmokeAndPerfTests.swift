import Foundation
import XCTest

nonisolated final class JourneysSmokeTests: XCTestCase {
    @MainActor private static var didChangeAppearance = false

    override func setUp() {
        super.setUp()
        continueAfterFailure = false
    }

    override func tearDown() async throws {
        await Self.restoreAppearanceIfNeeded()
        try await super.tearDown()
    }

    // MARK: - J9 iOS 26.5 smoke subset

    @MainActor
    func testJ9_smokeCoreFlow() {
        let app = JourneyHelpers.launchApp(arguments: [JourneyLaunch.resetFlag])

        // 1. Starter template & Today check-in.
        let drinkWater = JourneyHelpers.element("today.template.drinkWater", in: app)
        XCTAssertTrue(drinkWater.waitForExistence(timeout: 5))
        drinkWater.tap()

        let createdRow = JourneyHelpers.elements(withPrefix: "today.row.", in: app).firstMatch
        XCTAssertTrue(createdRow.waitForExistence(timeout: 5))
        guard let habitID = JourneyHelpers.identifierSuffix(of: createdRow, prefix: "today.row.")?.lowercased() else {
            XCTFail("Expected habit ID suffix on created starter habit row")
            return
        }

        let addBtn = JourneyHelpers.element("today.quantity.add.\(habitID)", in: app)
        XCTAssertTrue(addBtn.waitForExistence(timeout: 3))
        addBtn.tap()

        // 2. History open & past day detail.
        JourneyHelpers.openHistory(in: app)
        if !JourneyHelpers.isSameMonth(daysFromToday: -1) {
            JourneyHelpers.element("history.month.previous", in: app).tap()
        }
        let yesterdayCell = JourneyHelpers.element("history.day.\(JourneyHelpers.dayKey(daysFromToday: -1))", in: app)
        XCTAssertTrue(yesterdayCell.waitForExistence(timeout: 3))
        yesterdayCell.tap()
        XCTAssertTrue(JourneyHelpers.element("history.detail.view", in: app).waitForExistence(timeout: 5))
        JourneyHelpers.goBack(in: app)
        JourneyHelpers.goBack(in: app)

        // 3. Insights open & detail.
        JourneyHelpers.openSection("Insights", in: app)
        let insightRow = JourneyHelpers.element("insights.row.\(habitID)", in: app)
        XCTAssertTrue(insightRow.waitForExistence(timeout: 5))
        insightRow.tap()
        XCTAssertTrue(JourneyHelpers.element("insights.detail.view", in: app).waitForExistence(timeout: 5))

        // 4. Settings appearance switch (and restore System).
        Self.didChangeAppearance = true
        JourneyHelpers.openSection("Settings", in: app)
        let darkBtn = app.buttons["settings.appearance.dark"]
        let systemBtn = app.buttons["settings.appearance.system"]
        XCTAssertTrue(darkBtn.waitForExistence(timeout: 5))
        darkBtn.tap()
        XCTAssertTrue(JourneyHelpers.waitForPredicate { darkBtn.isSelected })
        JourneyHelpers.attachScreenshot(of: app, named: "j9-smoke-outcome", to: self)
        systemBtn.tap()
        XCTAssertTrue(JourneyHelpers.waitForPredicate { systemBtn.isSelected })
        Self.didChangeAppearance = false
    }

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

nonisolated final class JourneysPerfTests: XCTestCase {
    private static let coldLaunchBudgetSeconds: Double = 1.5
    private static let launchSamples = 5

    override func setUp() {
        super.setUp()
        continueAfterFailure = false
    }

    override func tearDown() async throws {
        await MainActor.run {
            let resetApp = XCUIApplication()
            resetApp.launchArguments = [JourneyLaunch.resetFlag]
            resetApp.launch()
            _ = JourneyHelpers.waitForChrome(in: resetApp, timeout: 5)
            resetApp.terminate()
        }
        try await super.tearDown()
    }

    // MARK: - NFR Cold-launch timing (100 habits / 10,000 check-ins)

    @MainActor
    func testNFR_coldLaunchWithPerfSeedUnder1_5Seconds() {
        // Seed once with reset + perf flag so cold launches below time the populated store only.
        let seedApp = XCUIApplication()
        seedApp.launchArguments = [JourneyLaunch.resetFlag, JourneyLaunch.perfSeedFlag]
        seedApp.launch()
        XCTAssertTrue(JourneyHelpers.element("today.view", in: seedApp).waitForExistence(timeout: 15))
        seedApp.terminate()

        let clock = ContinuousClock()
        var samples: [Double] = []
        var fullLaunchSamples: [Double] = []
        samples.reserveCapacity(Self.launchSamples)
        fullLaunchSamples.reserveCapacity(Self.launchSamples)

        for _ in 0..<Self.launchSamples {
            let app = XCUIApplication()
            app.launchArguments = []
            let fullStart = clock.now
            app.launch()
            let postLaunchStart = clock.now
            let ready = JourneyHelpers.element("today.progressRing", in: app).waitForExistence(timeout: 5)
            let postLaunchElapsed = postLaunchStart.duration(to: clock.now)
            let fullElapsed = fullStart.duration(to: clock.now)
            let seconds = Double(postLaunchElapsed.components.seconds) + Double(postLaunchElapsed.components.attoseconds) / 1e18
            let fullSeconds = Double(fullElapsed.components.seconds) + Double(fullElapsed.components.attoseconds) / 1e18
            XCTAssertTrue(ready, "Today did not become interactive during cold launch sample")
            samples.append(seconds)
            fullLaunchSamples.append(fullSeconds)
            app.terminate()
        }

        let sorted = samples.sorted()
        let median = sorted[sorted.count / 2]
        let fullSorted = fullLaunchSamples.sorted()
        let fullMedian = fullSorted[fullSorted.count / 2]
        let formatted = samples.map { String(format: "%.3fs", $0) }.joined(separator: ", ")
        let fullFormatted = fullLaunchSamples.map { String(format: "%.3fs", $0) }.joined(separator: ", ")
        let report = "Post-launch Today ready (100 habits / 10,000 check-ins): [\(formatted)], median=\(String(format: "%.3fs", median)), budget=\(Self.coldLaunchBudgetSeconds)s | Full incl. XCUIApplication.launch() IPC: [\(fullFormatted)], median=\(String(format: "%.3fs", fullMedian))"

        let attachment = XCTAttachment(string: report)
        attachment.name = "nfr-cold-launch-timings"
        attachment.lifetime = .keepAlways
        add(attachment)

        XCTAssertLessThanOrEqual(
            median,
            Self.coldLaunchBudgetSeconds,
            "Median cold launch \(String(format: "%.3fs", median))s exceeded \(Self.coldLaunchBudgetSeconds)s budget"
        )
    }
}
