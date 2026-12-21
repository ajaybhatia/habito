import Foundation
import XCTest

nonisolated enum JourneyLaunch {
    static let resetFlag = "-habitoSeedReset"
    static let perfSeedFlag = "-habitoSeedPerf"
    static let ax5Arguments = [
        "-UIPreferredContentSizeCategoryName",
        "UICTContentSizeCategoryAccessibilityXXXL",
    ]
}

nonisolated enum JourneyHabitKind: String {
    case binary = "Binary"
    case quantity = "Quantity"
    case quit = "Quit"
    case routine = "Routine"
}

nonisolated enum JourneyHelpers {
    static let minTapTarget: CGFloat = 44
    static let defaultTimeout: TimeInterval = 5

    @MainActor
    static var isPad: Bool {
        UIDevice.current.userInterfaceIdiom == .pad
    }

    @MainActor
    static func launchApp(arguments: [String] = []) -> XCUIApplication {
        let app = XCUIApplication()
        app.launchArguments = arguments
        app.launch()
        _ = waitForChrome(in: app, timeout: defaultTimeout)
        return app
    }

    @MainActor
    @discardableResult
    static func waitForChrome(in app: XCUIApplication, timeout: TimeInterval = defaultTimeout) -> Bool {
        let today = element("today.view", in: app)
        if today.waitForExistence(timeout: timeout) {
            return true
        }
        return app.navigationBars.firstMatch.waitForExistence(timeout: timeout)
    }

    @MainActor
    static func element(_ identifier: String, in app: XCUIApplication) -> XCUIElement {
        app.descendants(matching: .any)[identifier]
    }

    @MainActor
    static func elements(withPrefix prefix: String, in app: XCUIApplication) -> XCUIElementQuery {
        app.descendants(matching: .any).matching(NSPredicate(format: "identifier BEGINSWITH %@", prefix))
    }

    @MainActor
    static func identifierSuffix(of element: XCUIElement, prefix: String) -> String? {
        let id = element.identifier
        guard id.hasPrefix(prefix) else { return nil }
        let suffix = String(id.dropFirst(prefix.count))
        return suffix.isEmpty ? nil : suffix
    }

    @MainActor
    static func findRow(
        prefix: String,
        containing text: String,
        in app: XCUIApplication,
        scrollContainer: XCUIElement? = nil,
        maxSwipes: Int = 8
    ) -> XCUIElement? {
        let query = prefix == "habits.row."
            ? app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH %@ AND NOT (identifier BEGINSWITH %@) AND NOT (identifier BEGINSWITH %@)", prefix, "habits.row.moveUp.", "habits.row.moveDown."))
            : elements(withPrefix: prefix, in: app)

        func matchInCurrentHierarchy() -> XCUIElement? {
            let count = query.count
            for index in 0..<count {
                let candidate = query.element(boundBy: index)
                guard candidate.exists else { continue }
                if candidate.label.localizedCaseInsensitiveContains(text) {
                    return candidate
                }
                if prefix != "habits.row." {
                    let nestedText = candidate.staticTexts.matching(
                        NSPredicate(format: "label CONTAINS[c] %@", text)
                    ).firstMatch
                    if nestedText.exists {
                        return candidate
                    }
                }
            }
            return nil
        }

        if let match = matchInCurrentHierarchy() {
            return match
        }

        if let container = scrollContainer {
            for _ in 0..<maxSwipes {
                container.swipeUp()
                if let match = matchInCurrentHierarchy() {
                    return match
                }
            }
        }
        return nil
    }

    @MainActor
    static func openSection(_ title: String, in app: XCUIApplication) {
        if isPad {
            let sidebarID: String? = switch title {
            case "Today": "nav.today"
            case "Insights": "nav.insights"
            case "Settings": "nav.settings"
            default: nil
            }
            if let sidebarID {
                let byID = element(sidebarID, in: app)
                if byID.waitForExistence(timeout: 3) {
                    byID.tap()
                    return
                }
            }
            let sidebarText = app.collectionViews.staticTexts[title]
            if sidebarText.waitForExistence(timeout: 3) {
                sidebarText.tap()
                return
            }
            let button = app.buttons[title]
            if button.waitForExistence(timeout: 3) {
                button.tap()
                return
            }
            app.staticTexts[title].tap()
        } else {
            let tab = app.tabBars.buttons[title]
            XCTAssertTrue(tab.waitForExistence(timeout: defaultTimeout), "Expected tab '\(title)'")
            tab.tap()
        }
    }

    @MainActor
    static func openHabits(in app: XCUIApplication) {
        let toolbarButton = element("today.habits", in: app)
        if toolbarButton.waitForExistence(timeout: 3) {
            toolbarButton.tap()
        } else {
            let emptyAdd = element("today.empty.addHabit", in: app)
            XCTAssertTrue(emptyAdd.waitForExistence(timeout: 3), "Expected Today habits entry point")
            emptyAdd.tap()
        }
        XCTAssertTrue(element("habits.view", in: app).waitForExistence(timeout: defaultTimeout))
    }

    @MainActor
    static func openHistory(in app: XCUIApplication) {
        let historyButton = element("today.history", in: app)
        XCTAssertTrue(historyButton.waitForExistence(timeout: defaultTimeout), "Expected today.history button")
        historyButton.tap()
        XCTAssertTrue(element("history.view", in: app).waitForExistence(timeout: defaultTimeout))
    }

    @MainActor
    static func goBack(in app: XCUIApplication) {
        let backButton = app.navigationBars.buttons.element(boundBy: 0)
        XCTAssertTrue(backButton.waitForExistence(timeout: defaultTimeout), "Expected navigation back button")
        backButton.tap()
    }

    @MainActor
    static func scrollTo(
        _ target: XCUIElement,
        in container: XCUIElement,
        maxSwipes: Int = 10
    ) {
        var swipes = 0
        while (!target.exists || !target.isHittable) && swipes < maxSwipes {
            container.swipeUp()
            swipes += 1
        }
    }

    @MainActor
    static func replaceText(in field: XCUIElement, with text: String) {
        field.tap()
        if let existing = field.value as? String, !existing.isEmpty {
            let placeholder = field.placeholderValue ?? ""
            if existing != placeholder || existing == "1" {
                field.doubleTap()
                let deleteString = String(repeating: XCUIKeyboardKey.delete.rawValue, count: existing.count + 2)
                field.typeText(deleteString)
            }
        }
        if !text.isEmpty {
            field.typeText(text)
        }
    }

    @MainActor
    static func createGroup(named name: String, in app: XCUIApplication) -> String {
        let addGroup = element("habits.addGroup", in: app)
        XCTAssertTrue(addGroup.waitForExistence(timeout: defaultTimeout), "Expected habits.addGroup")
        addGroup.tap()

        let nameField = element("habits.groupEditor.name", in: app)
        XCTAssertTrue(nameField.waitForExistence(timeout: defaultTimeout), "Expected habits.groupEditor.name")
        replaceText(in: nameField, with: name)

        let save = element("habits.groupEditor.save", in: app)
        XCTAssertTrue(save.waitForExistence(timeout: 3), "Expected habits.groupEditor.save")
        save.tap()

        let list = app.collectionViews.firstMatch.exists ? app.collectionViews.firstMatch : app.tables.firstMatch
        let header = findRow(prefix: "habits.group.name.", containing: name, in: app, scrollContainer: list)
        XCTAssertNotNil(header, "Expected created group '\(name)' in Habits list")
        let groupID = header.flatMap { identifierSuffix(of: $0, prefix: "habits.group.name.") }
        XCTAssertNotNil(groupID, "Expected group ID suffix on created group '\(name)'")
        return groupID ?? ""
    }

    @MainActor
    @discardableResult
    static func createHabit(
        name: String,
        kind: JourneyHabitKind,
        groupName: String? = nil,
        target: String? = nil,
        unit: String? = nil,
        increment: String? = nil,
        steps: [String] = [],
        in app: XCUIApplication
    ) -> String {
        let addHabit = element("habits.addHabit", in: app)
        XCTAssertTrue(addHabit.waitForExistence(timeout: defaultTimeout), "Expected habits.addHabit")
        addHabit.tap()

        let nameField = element("habits.editor.name", in: app)
        XCTAssertTrue(nameField.waitForExistence(timeout: defaultTimeout), "Expected habits.editor.name")
        replaceText(in: nameField, with: name)

        if kind != .binary {
            selectOption(named: kind.rawValue, via: element("habits.editor.kind", in: app), in: app)
        }

        if kind == .quantity {
            if let target {
                let field = element("habits.editor.quantityTarget", in: app)
                XCTAssertTrue(field.waitForExistence(timeout: 3))
                replaceText(in: field, with: target)
            }
            if let unit {
                let field = element("habits.editor.quantityUnit", in: app)
                XCTAssertTrue(field.waitForExistence(timeout: 3))
                replaceText(in: field, with: unit)
            }
            if let increment {
                let field = element("habits.editor.quantityIncrement", in: app)
                XCTAssertTrue(field.waitForExistence(timeout: 3))
                replaceText(in: field, with: increment)
            }
        }

        if kind == .routine {
            let editorScroll = app.collectionViews.firstMatch.exists
                ? app.collectionViews.firstMatch
                : app.tables.firstMatch
            for stepTitle in steps {
                let stepField = element("habits.editor.step.newTitle", in: app)
                scrollTo(stepField, in: editorScroll)
                XCTAssertTrue(stepField.waitForExistence(timeout: 3), "Expected habits.editor.step.newTitle")
                replaceText(in: stepField, with: stepTitle)
                let addStep = element("habits.editor.step.add", in: app)
                scrollTo(addStep, in: editorScroll)
                XCTAssertTrue(addStep.waitForExistence(timeout: 3), "Expected habits.editor.step.add")
                addStep.tap()
            }
        }

        if let groupName {
            let editorScroll = app.collectionViews.firstMatch.exists
                ? app.collectionViews.firstMatch
                : app.tables.firstMatch
            let groupPicker = element("habits.editor.group", in: app)
            scrollTo(groupPicker, in: editorScroll)
            selectOption(named: groupName, via: groupPicker, in: app)
        }

        let save = element("habits.editor.save", in: app)
        XCTAssertTrue(save.waitForExistence(timeout: 3), "Expected habits.editor.save")
        save.tap()

        XCTAssertTrue(element("habits.view", in: app).waitForExistence(timeout: defaultTimeout))
        let list = app.collectionViews.firstMatch.exists ? app.collectionViews.firstMatch : app.tables.firstMatch
        let row = findRow(prefix: "habits.row.", containing: name, in: app, scrollContainer: list)
        XCTAssertNotNil(row, "Expected created habit '\(name)' in Habits list")
        let habitID = row.flatMap { identifierSuffix(of: $0, prefix: "habits.row.") }
        XCTAssertNotNil(habitID, "Expected habit ID suffix for '\(name)'")
        return habitID ?? ""
    }

    @MainActor
    static func selectOption(named option: String, via control: XCUIElement, in app: XCUIApplication) {
        XCTAssertTrue(control.waitForExistence(timeout: 3), "Expected picker '\(control.identifier)'")
        let exactPredicate = NSPredicate(format: "label ==[c] %@", option)
        let containsPredicate = NSPredicate(format: "label CONTAINS[c] %@", option)

        let segmentedExact = control.buttons.matching(exactPredicate).firstMatch
        if segmentedExact.exists {
            segmentedExact.tap()
            return
        }
        let segmentedContains = control.buttons.matching(containsPredicate).firstMatch
        if segmentedContains.exists {
            segmentedContains.tap()
            return
        }

        control.tap()

        let scopes: [XCUIElement] = [
            app.popovers.firstMatch,
            app.menus.firstMatch,
            app.sheets.firstMatch,
            app,
        ]
        for scope in scopes {
            guard scope === app || scope.exists else { continue }
            for predicate in [exactPredicate, containsPredicate] {
                let choiceButton = scope.buttons.matching(predicate).firstMatch
                if choiceButton.waitForExistence(timeout: scope === app ? 3 : 1) {
                    choiceButton.tap()
                    return
                }
                let choiceCell = scope.cells.matching(predicate).firstMatch
                if choiceCell.exists {
                    choiceCell.tap()
                    return
                }
            }
        }
        XCTFail("Expected option '\(option)' for picker '\(control.identifier)'")
    }

    @MainActor
    @discardableResult
    static func waitForPredicate(
        timeout: TimeInterval = 3,
        pollInterval: TimeInterval = 0.1,
        _ condition: () -> Bool
    ) -> Bool {
        if condition() { return true }
        let deadline = Date().addingTimeInterval(timeout)
        while Date() < deadline {
            RunLoop.current.run(until: Date().addingTimeInterval(pollInterval))
            if condition() {
                return true
            }
        }
        return condition()
    }

    @MainActor
    static func restoreSystemAppearance(in app: XCUIApplication) {
        openSection("Settings", in: app)
        let systemButton = app.buttons["settings.appearance.system"]
        if systemButton.waitForExistence(timeout: 3), !systemButton.isSelected {
            systemButton.tap()
            _ = waitForPredicate(timeout: 3) { systemButton.isSelected }
        }
    }

    static func isoCalendar() -> Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = .current
        calendar.firstWeekday = 2
        calendar.minimumDaysInFirstWeek = 4
        return calendar
    }

    static func dayKey(daysFromToday offset: Int, referenceDate: Date = Date()) -> String {
        let calendar = isoCalendar()
        let targetDate = calendar.date(byAdding: .day, value: offset, to: referenceDate) ?? referenceDate
        let comps = calendar.dateComponents([.year, .month, .day], from: targetDate)
        return String(format: "%04d-%02d-%02d", comps.year ?? 1970, comps.month ?? 1, comps.day ?? 1)
    }

    static func isSameMonth(daysFromToday offset: Int, referenceDate: Date = Date()) -> Bool {
        let calendar = isoCalendar()
        let targetDate = calendar.date(byAdding: .day, value: offset, to: referenceDate) ?? referenceDate
        return calendar.component(.month, from: targetDate) == calendar.component(.month, from: referenceDate)
            && calendar.component(.year, from: targetDate) == calendar.component(.year, from: referenceDate)
    }

    @MainActor
    static func valueString(of element: XCUIElement) -> String {
        (element.value as? String) ?? ""
    }

    @MainActor
    static func assertMinTapTarget(
        _ element: XCUIElement,
        description: String,
        file: StaticString = #filePath,
        line: UInt = #line
    ) {
        let frame = element.frame
        XCTAssertGreaterThanOrEqual(
            frame.width,
            minTapTarget,
            "\(description) width \(frame.width)pt is below \(minTapTarget)pt",
            file: file,
            line: line
        )
        XCTAssertGreaterThanOrEqual(
            frame.height,
            minTapTarget,
            "\(description) height \(frame.height)pt is below \(minTapTarget)pt",
            file: file,
            line: line
        )
    }

    @MainActor
    static func assertVoiceOverReady(
        _ element: XCUIElement,
        description: String,
        requireValue: Bool = false,
        file: StaticString = #filePath,
        line: UInt = #line
    ) {
        let trimmedLabel = element.label.trimmingCharacters(in: .whitespacesAndNewlines)
        XCTAssertFalse(trimmedLabel.isEmpty, "\(description) must have a non-empty VoiceOver label", file: file, line: line)
        if requireValue {
            let trimmedValue = valueString(of: element).trimmingCharacters(in: .whitespacesAndNewlines)
            XCTAssertFalse(trimmedValue.isEmpty, "\(description) must have a non-empty VoiceOver value", file: file, line: line)
        }
    }

    @MainActor
    static func attachScreenshot(of app: XCUIApplication, named name: String, to testCase: XCTestCase) {
        let attachment = XCTAttachment(screenshot: app.screenshot())
        attachment.name = name
        attachment.lifetime = .keepAlways
        testCase.add(attachment)
    }
}
