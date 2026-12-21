import Foundation
import XCTest

nonisolated final class Inc4JourneysTests: XCTestCase {
    override func setUp() {
        super.setUp()
        continueAfterFailure = false
    }

    // MARK: - J1 Offline IFCT search, household measure log, and attribution (AC-15.1, AC-15.2, AC-15.3, AC-16.2)

    @MainActor
    func testInc4_offlineIFCTSearchLogWithHouseholdMeasureAndAttribution() {
        let app = JourneyHelpers.launchApp(arguments: [JourneyLaunch.resetFlag])
        openDiet(in: app)

        let initialKcal = currentSummaryKcal(in: app)

        let addFood = JourneyHelpers.element("diet.addFood", in: app)
        XCTAssertTrue(addFood.waitForExistence(timeout: JourneyHelpers.defaultTimeout), "Expected diet.addFood")
        addFood.tap()

        let searchSheet = JourneyHelpers.element("diet.search.sheet", in: app)
        XCTAssertTrue(searchSheet.waitForExistence(timeout: JourneyHelpers.defaultTimeout), "Expected diet.search.sheet")

        let searchField = findSearchField(in: app)
        XCTAssertTrue(searchField.waitForExistence(timeout: JourneyHelpers.defaultTimeout), "Expected Diet search field")
        searchField.tap()
        searchField.typeText("rice")

        let ifctResults = JourneyHelpers.elements(withPrefix: "diet.search.ifct.", in: app)
        XCTAssertTrue(
            JourneyHelpers.waitForPredicate(timeout: 8) { ifctResults.count > 0 },
            "Expected offline IFCT 2017 search results for 'rice'"
        )
        let firstIFCT = ifctResults.element(boundBy: 0)
        let foodName = firstIFCT.label.components(separatedBy: ",").first?.trimmingCharacters(in: .whitespacesAndNewlines) ?? "rice"
        firstIFCT.tap()

        let logSheet = JourneyHelpers.element("diet.log.sheet", in: app)
        XCTAssertTrue(logSheet.waitForExistence(timeout: JourneyHelpers.defaultTimeout), "Expected diet.log.sheet")

        let mealPicker = JourneyHelpers.element("diet.log.mealPicker", in: app)
        JourneyHelpers.selectOption(named: "Lunch", via: mealPicker, in: app)

        // Pick a household measure chip if present; otherwise select the 100 g preset.
        let measureOptions = JourneyHelpers.elements(withPrefix: "diet.log.option.", in: app)
        XCTAssertTrue(measureOptions.firstMatch.waitForExistence(timeout: 3), "Expected portion option chips")
        var selectedHousehold = false
        for idx in 0..<measureOptions.count {
            let option = measureOptions.element(boundBy: idx)
            if !option.identifier.contains("preset-"), option.exists, option.isHittable {
                option.tap()
                selectedHousehold = true
                break
            }
        }
        if !selectedHousehold {
            let preset100 = JourneyHelpers.element("diet.log.option.preset-100g", in: app)
            if preset100.exists, preset100.isHittable {
                preset100.tap()
            }
        }

        let previewKcal = JourneyHelpers.element("diet.log.preview.kcal", in: app)
        XCTAssertTrue(previewKcal.waitForExistence(timeout: 3), "Expected diet.log.preview.kcal")
        let expectedLoggedKcal = parseNumber(from: previewKcal.label)
        XCTAssertGreaterThan(expectedLoggedKcal, 0, "Expected computed nutrition preview kcal > 0")

        let saveButton = JourneyHelpers.element("diet.log.save", in: app)
        XCTAssertTrue(saveButton.waitForExistence(timeout: 3), "Expected diet.log.save")
        saveButton.tap()

        XCTAssertTrue(JourneyHelpers.element("diet.view", in: app).waitForExistence(timeout: JourneyHelpers.defaultTimeout))
        XCTAssertTrue(
            JourneyHelpers.waitForPredicate(timeout: 5) {
                currentSummaryKcal(in: app) > initialKcal
            },
            "Expected daily kcal total to increase after logging IFCT food"
        )

        let lunchSection = JourneyHelpers.element("diet.meal.lunch", in: app)
        scrollToIfNeeded(lunchSection, in: app.scrollViews.firstMatch)
        XCTAssertTrue(lunchSection.exists, "Expected diet.meal.lunch section")
        let lunchText = lunchSection.staticTexts.matching(
            NSPredicate(format: "label CONTAINS[c] %@", String(foodName.prefix(12)))
        ).firstMatch
        XCTAssertTrue(lunchText.waitForExistence(timeout: 3), "Expected logged food '\(foodName)' under Lunch")

        // Verify attribution footer and sheet mention IFCT 2017 and Open Food Facts.
        let scrollView = app.scrollViews.firstMatch
        let attributionFooter = JourneyHelpers.element("diet.attribution.footer", in: app)
        scrollToIfNeeded(attributionFooter, in: scrollView, maxSwipes: 12)
        XCTAssertTrue(attributionFooter.waitForExistence(timeout: 3), "Expected diet.attribution.footer")
        let footerCombined = attributionFooter.label + " " + attributionFooter.staticTexts.allElementsBoundByIndex.map(\.label).joined(separator: " ")
        XCTAssertTrue(
            footerCombined.localizedCaseInsensitiveContains("ICMR-NIN")
                && footerCombined.localizedCaseInsensitiveContains("ifct")
                && footerCombined.localizedCaseInsensitiveContains("2017"),
            "Footer should cite ICMR-NIN IFCT 2017 (saw: \(footerCombined))"
        )
        XCTAssertTrue(footerCombined.localizedCaseInsensitiveContains("Open Food Facts"), "Footer should cite Open Food Facts")

        attributionFooter.tap()
        let attributionSheet = JourneyHelpers.element("diet.attribution.sheet", in: app)
        XCTAssertTrue(attributionSheet.waitForExistence(timeout: JourneyHelpers.defaultTimeout), "Expected diet.attribution.sheet")
        let ifctAttr = JourneyHelpers.element("diet.attribution.ifct", in: app)
        let offAttr = JourneyHelpers.element("diet.attribution.off", in: app)
        XCTAssertTrue(ifctAttr.waitForExistence(timeout: 3), "Expected diet.attribution.ifct")
        XCTAssertTrue(offAttr.waitForExistence(timeout: 3), "Expected diet.attribution.off")
        XCTAssertTrue(
            ifctAttr.label.localizedCaseInsensitiveContains("ICMR-NIN")
                && ifctAttr.label.localizedCaseInsensitiveContains("ifct")
                && ifctAttr.label.localizedCaseInsensitiveContains("2017"),
            "Attribution sheet should cite ICMR-NIN IFCT 2017 (saw: \(ifctAttr.label))"
        )
        XCTAssertTrue(offAttr.label.localizedCaseInsensitiveContains("Open Food Facts"))

        JourneyHelpers.attachScreenshot(of: app, named: "inc4-attribution-sheet", to: self)

        JourneyHelpers.element("diet.attribution.done", in: app).tap()
        XCTAssertTrue(JourneyHelpers.element("diet.view", in: app).waitForExistence(timeout: 3))
    }

    // MARK: - J2 Custom food CRUD & immutable logging snapshot (AC-15.5, AC-15.6)

    @MainActor
    func testInc4_customFoodCRUDAndLoggingSnapshot() {
        let app = JourneyHelpers.launchApp(arguments: [JourneyLaunch.resetFlag])
        openDiet(in: app)

        let suffix = String(UUID().uuidString.prefix(5))
        let foodName = "Home Khichdi \(suffix)"

        openCustomFoods(in: app)

        let emptyAdd = JourneyHelpers.element("diet.custom.emptyAdd", in: app)
        if emptyAdd.waitForExistence(timeout: 2) {
            emptyAdd.tap()
        } else {
            let addButton = JourneyHelpers.element("diet.custom.addButton", in: app)
            XCTAssertTrue(addButton.waitForExistence(timeout: JourneyHelpers.defaultTimeout), "Expected diet.custom.addButton")
            addButton.tap()
        }

        fillCustomFoodForm(
            name: foodName,
            servingName: "1 bowl",
            servingGrams: "250",
            kcal: "320",
            protein: "12",
            carbs: "50",
            fat: "8",
            in: app
        )
        JourneyHelpers.element("diet.custom.save", in: app).tap()

        let list = app.collectionViews.firstMatch.exists ? app.collectionViews.firstMatch : app.tables.firstMatch
        let createdRow = JourneyHelpers.findRow(
            prefix: "diet.custom.row.",
            containing: foodName,
            in: app,
            scrollContainer: list
        )
        XCTAssertNotNil(createdRow, "Expected created custom food '\(foodName)' in list")
        let customID = createdRow.flatMap { JourneyHelpers.identifierSuffix(of: $0, prefix: "diet.custom.row.") } ?? ""
        XCTAssertFalse(customID.isEmpty, "Expected custom food ID suffix")

        // Log custom food to Dinner.
        let logButton = JourneyHelpers.element("diet.custom.log.\(customID)", in: app)
        XCTAssertTrue(logButton.waitForExistence(timeout: 3), "Expected diet.custom.log.\(customID)")
        logButton.tap()

        let logSheet = JourneyHelpers.element("diet.log.sheet", in: app)
        XCTAssertTrue(logSheet.waitForExistence(timeout: JourneyHelpers.defaultTimeout), "Expected diet.log.sheet")
        JourneyHelpers.selectOption(named: "Dinner", via: JourneyHelpers.element("diet.log.mealPicker", in: app), in: app)

        let previewKcal = JourneyHelpers.element("diet.log.preview.kcal", in: app)
        XCTAssertTrue(previewKcal.waitForExistence(timeout: 3))
        XCTAssertEqual(Int(parseNumber(from: previewKcal.label).rounded()), 320, "Expected 320 kcal preview for custom food")

        JourneyHelpers.element("diet.log.save", in: app).tap()
        XCTAssertTrue(JourneyHelpers.element("diet.custom.list", in: app).waitForExistence(timeout: JourneyHelpers.defaultTimeout))

        // Edit the custom food's calories from 320 -> 500 kcal.
        if let rowToEdit = JourneyHelpers.findRow(prefix: "diet.custom.row.", containing: foodName, in: app, scrollContainer: list) {
            rowToEdit.tap()
        } else {
            XCTFail("Expected custom food row '\(foodName)' to edit")
        }

        let kcalField = JourneyHelpers.element("diet.custom.kcal", in: app)
        XCTAssertTrue(kcalField.waitForExistence(timeout: JourneyHelpers.defaultTimeout), "Expected diet.custom.kcal")
        JourneyHelpers.replaceText(in: kcalField, with: "500")
        JourneyHelpers.element("diet.custom.save", in: app).tap()
        XCTAssertTrue(JourneyHelpers.element("diet.custom.list", in: app).waitForExistence(timeout: JourneyHelpers.defaultTimeout))

        // Return to Diet and verify Dinner entry retains its original 320 kcal snapshot.
        let doneButton = JourneyHelpers.element("diet.custom.done", in: app)
        if doneButton.exists {
            doneButton.tap()
        } else {
            app.navigationBars.buttons.firstMatch.tap()
        }
        XCTAssertTrue(JourneyHelpers.element("diet.view", in: app).waitForExistence(timeout: JourneyHelpers.defaultTimeout))

        let dinnerSection = JourneyHelpers.element("diet.meal.dinner", in: app)
        scrollToIfNeeded(dinnerSection, in: app.scrollViews.firstMatch, maxSwipes: 10)
        XCTAssertTrue(dinnerSection.exists, "Expected diet.meal.dinner")

        let entryMatch = dinnerSection.staticTexts.matching(
            NSPredicate(format: "label CONTAINS[c] %@", foodName)
        ).firstMatch
        XCTAssertTrue(entryMatch.waitForExistence(timeout: 3), "Expected '\(foodName)' logged in Dinner")

        let dinnerKcal320 = dinnerSection.staticTexts.matching(
            NSPredicate(format: "label == %@", "320")
        ).firstMatch
        XCTAssertTrue(dinnerKcal320.exists, "Expected logged Dinner entry to retain original 320 kcal snapshot")

        let dinnerKcal500 = dinnerSection.staticTexts.matching(
            NSPredicate(format: "label == %@", "500")
        ).firstMatch
        XCTAssertFalse(dinnerKcal500.exists, "Logged Dinner entry must NOT change to updated 500 kcal value")

        JourneyHelpers.attachScreenshot(of: app, named: "inc4-custom-food-snapshot", to: self)
    }

    // MARK: - J3 Goals, past-date edit, future-date blocked & delete recomputes (AC-16.1, AC-16.3, AC-16.4, AC-16.6)

    @MainActor
    func testInc4_goalsPastDateEditAndFutureDateBlocked() {
        let app = JourneyHelpers.launchApp(arguments: [JourneyLaunch.resetFlag])
        openDiet(in: app)

        // Future dates blocked on Today.
        let nextButton = JourneyHelpers.element("diet.date.next", in: app)
        XCTAssertTrue(nextButton.waitForExistence(timeout: JourneyHelpers.defaultTimeout), "Expected diet.date.next")
        XCTAssertFalse(nextButton.isEnabled, "Next day button must be disabled on Today")

        // Open Goals sheet and save daily targets.
        openGoals(in: app)
        let kcalField = JourneyHelpers.element("diet.goals.kcal", in: app)
        XCTAssertTrue(kcalField.waitForExistence(timeout: JourneyHelpers.defaultTimeout), "Expected diet.goals.kcal")
        JourneyHelpers.replaceText(in: kcalField, with: "2000")
        JourneyHelpers.replaceText(in: JourneyHelpers.element("diet.goals.protein", in: app), with: "100")
        JourneyHelpers.replaceText(in: JourneyHelpers.element("diet.goals.carbs", in: app), with: "250")
        JourneyHelpers.replaceText(in: JourneyHelpers.element("diet.goals.fat", in: app), with: "65")
        JourneyHelpers.element("diet.goals.save", in: app).tap()

        XCTAssertTrue(JourneyHelpers.element("diet.view", in: app).waitForExistence(timeout: JourneyHelpers.defaultTimeout))
        let hasGoalIndicator = JourneyHelpers.waitForPredicate(timeout: 3) {
            let summaryText = summaryCombinedText(in: app)
            return summaryText.contains("left")
                || summaryText.contains("over")
                || JourneyHelpers.element("diet.summary.remaining", in: app).exists
                || JourneyHelpers.element("diet.summary.overGoal", in: app).exists
        }
        XCTAssertTrue(hasGoalIndicator, "Expected goal progress indicator on daily summary card")

        let summaryText = summaryCombinedText(in: app)
        XCTAssertTrue(summaryText.contains("100"), "Expected protein target 100 g on summary card (saw: \(summaryText))")

        // Navigate to yesterday.
        let prevButton = JourneyHelpers.element("diet.date.previous", in: app)
        XCTAssertTrue(prevButton.waitForExistence(timeout: 3), "Expected diet.date.previous")
        prevButton.tap()

        let dateLabel = JourneyHelpers.element("diet.date.label", in: app)
        XCTAssertTrue(
            JourneyHelpers.waitForPredicate(timeout: 3) {
                !dateLabel.label.localizedCaseInsensitiveContains("Today")
            },
            "Expected date label to move off Today after tapping previous day"
        )
        XCTAssertTrue(nextButton.isEnabled, "Next day button should be enabled when viewing yesterday")

        // Log an entry on yesterday.
        let beforeYesterdayKcal = currentSummaryKcal(in: app)

        let breakfastAdd = JourneyHelpers.element("diet.meal.breakfast.add", in: app)
        scrollToIfNeeded(breakfastAdd, in: app.scrollViews.firstMatch)
        breakfastAdd.tap()

        let searchField = findSearchField(in: app)
        XCTAssertTrue(searchField.waitForExistence(timeout: JourneyHelpers.defaultTimeout))
        searchField.tap()
        searchField.typeText("wheat")

        let ifctResults = JourneyHelpers.elements(withPrefix: "diet.search.ifct.", in: app)
        XCTAssertTrue(
            JourneyHelpers.waitForPredicate(timeout: 8) { ifctResults.count > 0 },
            "Expected IFCT results for 'wheat'"
        )
        ifctResults.element(boundBy: 0).tap()

        let logSheet = JourneyHelpers.element("diet.log.sheet", in: app)
        XCTAssertTrue(logSheet.waitForExistence(timeout: JourneyHelpers.defaultTimeout))
        JourneyHelpers.element("diet.log.save", in: app).tap()

        XCTAssertTrue(
            JourneyHelpers.waitForPredicate(timeout: 5) {
                currentSummaryKcal(in: app) > beforeYesterdayKcal
            },
            "Expected yesterday kcal total to increase after logging"
        )

        // Delete the newly logged entry and confirm totals recompute.
        let deleteButtons = JourneyHelpers.elements(withPrefix: "diet.entry.delete.", in: app)
        XCTAssertTrue(deleteButtons.firstMatch.waitForExistence(timeout: 3), "Expected entry delete button")
        let breakfastSection = JourneyHelpers.element("diet.meal.breakfast", in: app)
        scrollToIfNeeded(breakfastSection, in: app.scrollViews.firstMatch)
        let breakfastDelete = breakfastSection.buttons.matching(
            NSPredicate(format: "identifier BEGINSWITH %@", "diet.entry.delete.")
        ).firstMatch
        XCTAssertTrue(breakfastDelete.waitForExistence(timeout: 3), "Expected delete button in Breakfast")
        let kcalBeforeDelete = currentSummaryKcal(in: app)
        breakfastDelete.tap()

        XCTAssertTrue(
            JourneyHelpers.waitForPredicate(timeout: 5) {
                currentSummaryKcal(in: app) < kcalBeforeDelete
            },
            "Expected daily kcal total to recompute downward after deleting entry"
        )

        // Return to Today and confirm forward button is disabled again.
        app.scrollViews.firstMatch.swipeDown()
        XCTAssertTrue(nextButton.waitForExistence(timeout: 3))
        nextButton.tap()
        XCTAssertTrue(
            JourneyHelpers.waitForPredicate(timeout: 3) {
                dateLabel.label.localizedCaseInsensitiveContains("Today")
            },
            "Expected date label to return to Today"
        )
        XCTAssertFalse(nextButton.isEnabled, "Next day button must be disabled on Today")
    }

    // MARK: - J4 Barcode manual entry & invalid fallback (AC-15.4)

    @MainActor
    func testInc4_barcodeManualEntryAndInvalidFallback() {
        let app = JourneyHelpers.launchApp(arguments: [JourneyLaunch.resetFlag])
        openDiet(in: app)

        let barcodeButton = JourneyHelpers.element("diet.barcodeButton", in: app)
        XCTAssertTrue(barcodeButton.waitForExistence(timeout: JourneyHelpers.defaultTimeout), "Expected diet.barcodeButton")
        barcodeButton.tap()

        let barcodeSheet = JourneyHelpers.element("diet.barcode.sheet", in: app)
        XCTAssertTrue(barcodeSheet.waitForExistence(timeout: JourneyHelpers.defaultTimeout), "Expected diet.barcode.sheet")

        // Simulator camera notice without crashing.
        let scanButton = JourneyHelpers.element("diet.barcode.scanButton", in: app)
        XCTAssertTrue(scanButton.waitForExistence(timeout: 3), "Expected diet.barcode.scanButton")
        scanButton.tap()

        #if targetEnvironment(simulator)
        let cameraNotice = JourneyHelpers.element("diet.barcode.cameraMessage", in: app)
        XCTAssertTrue(cameraNotice.waitForExistence(timeout: 3), "Expected simulator camera unavailable notice")
        XCTAssertTrue(cameraNotice.label.localizedCaseInsensitiveContains("Simulator"))
        #endif

        // Enter invalid barcode and tap Lookup.
        let barcodeInput = JourneyHelpers.element("diet.barcode.input", in: app)
        XCTAssertTrue(barcodeInput.waitForExistence(timeout: 3), "Expected diet.barcode.input")
        barcodeInput.tap()
        barcodeInput.typeText("123")

        let lookupButton = JourneyHelpers.element("diet.barcode.lookupButton", in: app)
        XCTAssertTrue(lookupButton.waitForExistence(timeout: 3), "Expected diet.barcode.lookupButton")
        lookupButton.tap()

        let errorText = JourneyHelpers.element("diet.barcode.error", in: app)
        XCTAssertTrue(errorText.waitForExistence(timeout: 8), "Expected inline error for invalid barcode")
        XCTAssertFalse(errorText.label.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)

        let fallbackButton = JourneyHelpers.element("diet.barcode.addCustomFallback", in: app)
        XCTAssertTrue(fallbackButton.waitForExistence(timeout: 3), "Expected Add Custom Food fallback button")
        JourneyHelpers.attachScreenshot(of: app, named: "inc4-barcode-invalid-fallback", to: self)

        fallbackButton.tap()
        XCTAssertTrue(
            JourneyHelpers.element("diet.custom.editor", in: app).waitForExistence(timeout: 3),
            "Expected Add Custom Food fallback to open custom food editor"
        )
        JourneyHelpers.element("diet.custom.cancel", in: app).tap()
        JourneyHelpers.element("diet.barcode.close", in: app).tap()
    }

    // MARK: - J5 Persistence across relaunch (AC-16.5)

    @MainActor
    func testInc4_persistenceAcrossRelaunch() {
        var app = JourneyHelpers.launchApp(arguments: [JourneyLaunch.resetFlag])
        openDiet(in: app)

        // Set a distinctive goal target so we can verify persistence unambiguously.
        let uniqueGoalKcal = "2150"
        openGoals(in: app)
        let kcalField = JourneyHelpers.element("diet.goals.kcal", in: app)
        XCTAssertTrue(kcalField.waitForExistence(timeout: JourneyHelpers.defaultTimeout))
        JourneyHelpers.replaceText(in: kcalField, with: uniqueGoalKcal)
        JourneyHelpers.element("diet.goals.save", in: app).tap()
        XCTAssertTrue(JourneyHelpers.element("diet.view", in: app).waitForExistence(timeout: JourneyHelpers.defaultTimeout))

        // Log a custom food via Food Search -> Create Custom Food so persistence test is independent
        // of the More Menu -> Custom Foods navigation transition.
        let suffix = String(UUID().uuidString.prefix(5))
        let foodName = "Persist Dal \(suffix)"
        JourneyHelpers.element("diet.addFood", in: app).tap()
        let searchSheet = JourneyHelpers.element("diet.search.sheet", in: app)
        XCTAssertTrue(searchSheet.waitForExistence(timeout: JourneyHelpers.defaultTimeout))
        let searchField = findSearchField(in: app)
        XCTAssertTrue(searchField.waitForExistence(timeout: JourneyHelpers.defaultTimeout))
        searchField.tap()
        searchField.typeText("zzzznoifctmatch")
        let createCustom = JourneyHelpers.element("diet.search.createCustom", in: app)
        let searchList = searchSheet.collectionViews.firstMatch.exists
            ? searchSheet.collectionViews.firstMatch
            : app.collectionViews.firstMatch
        scrollToIfNeeded(createCustom, in: searchList, maxSwipes: 6)
        XCTAssertTrue(createCustom.waitForExistence(timeout: 3), "Expected diet.search.createCustom")
        createCustom.tap()
        fillCustomFoodForm(
            name: foodName,
            servingName: "1 katori",
            servingGrams: "150",
            kcal: "180",
            protein: "9",
            carbs: "26",
            fat: "4",
            in: app
        )
        JourneyHelpers.element("diet.custom.save", in: app).tap()

        let logSheet = JourneyHelpers.element("diet.log.sheet", in: app)
        XCTAssertTrue(logSheet.waitForExistence(timeout: JourneyHelpers.defaultTimeout), "Expected diet.log.sheet after creating custom food")
        JourneyHelpers.selectOption(named: "Lunch", via: JourneyHelpers.element("diet.log.mealPicker", in: app), in: app)
        JourneyHelpers.element("diet.log.save", in: app).tap()
        XCTAssertTrue(JourneyHelpers.element("diet.view", in: app).waitForExistence(timeout: JourneyHelpers.defaultTimeout))

        let savedKcal = currentSummaryKcal(in: app)
        XCTAssertGreaterThanOrEqual(savedKcal, 180)

        // Terminate and relaunch WITHOUT reset flag.
        app.terminate()
        app = JourneyHelpers.launchApp(arguments: [])
        openDiet(in: app)

        let relaunchedKcal = currentSummaryKcal(in: app)
        XCTAssertEqual(relaunchedKcal, savedKcal, "Daily kcal total should persist across relaunch")

        let summaryTexts = summaryCombinedText(in: app)
        XCTAssertTrue(
            summaryTexts.contains("2,150") || summaryTexts.contains("2150"),
            "Expected daily goal target 2,150 kcal to persist across relaunch (saw: \(summaryTexts))"
        )

        let lunchSection = JourneyHelpers.element("diet.meal.lunch", in: app)
        scrollToIfNeeded(lunchSection, in: app.scrollViews.firstMatch)
        let persistedEntry = lunchSection.staticTexts.matching(
            NSPredicate(format: "label CONTAINS[c] %@", foodName)
        ).firstMatch
        XCTAssertTrue(persistedEntry.waitForExistence(timeout: 3), "Expected logged entry '\(foodName)' to persist across relaunch")

        JourneyHelpers.attachScreenshot(of: app, named: "inc4-persistence-after-relaunch", to: self)
    }

    // MARK: - Helpers

    @MainActor
    private func openDiet(in app: XCUIApplication) {
        JourneyHelpers.openSection("Health", in: app)
        let dietCard = JourneyHelpers.element("health.diet", in: app)
        XCTAssertTrue(dietCard.waitForExistence(timeout: JourneyHelpers.defaultTimeout), "Expected health.diet card")
        dietCard.tap()
        XCTAssertTrue(JourneyHelpers.element("diet.view", in: app).waitForExistence(timeout: JourneyHelpers.defaultTimeout), "Expected diet.view")
    }

    @MainActor
    private func openMoreMenu(in app: XCUIApplication) {
        let moreButton = JourneyHelpers.element("diet.moreMenu", in: app)
        XCTAssertTrue(moreButton.waitForExistence(timeout: JourneyHelpers.defaultTimeout), "Expected diet.moreMenu")
        moreButton.tap()
    }

    @MainActor
    private func openCustomFoods(in app: XCUIApplication) {
        openMoreMenu(in: app)
        let button = app.buttons["Custom Foods"]
        if button.waitForExistence(timeout: 3) {
            button.tap()
        } else {
            JourneyHelpers.element("diet.customFoodsButton", in: app).tap()
        }
        XCTAssertTrue(JourneyHelpers.element("diet.custom.list", in: app).waitForExistence(timeout: JourneyHelpers.defaultTimeout), "Expected diet.custom.list")
    }

    @MainActor
    private func openGoals(in app: XCUIApplication) {
        let setGoalsButton = JourneyHelpers.element("diet.summary.setGoals", in: app)
        if setGoalsButton.exists && setGoalsButton.isHittable {
            setGoalsButton.tap()
        } else {
            openMoreMenu(in: app)
            let button = app.buttons["Goals"]
            if button.waitForExistence(timeout: 3) {
                button.tap()
            } else {
                JourneyHelpers.element("diet.goalsButton", in: app).tap()
            }
        }
        XCTAssertTrue(JourneyHelpers.element("diet.goals.sheet", in: app).waitForExistence(timeout: JourneyHelpers.defaultTimeout), "Expected diet.goals.sheet")
    }

    @MainActor
    private func findSearchField(in app: XCUIApplication) -> XCUIElement {
        let byType = app.searchFields.firstMatch
        if byType.exists {
            return byType
        }
        return JourneyHelpers.element("diet.searchField", in: app)
    }

    @MainActor
    private func fillCustomFoodForm(
        name: String,
        servingName: String,
        servingGrams: String,
        kcal: String,
        protein: String,
        carbs: String,
        fat: String,
        in app: XCUIApplication
    ) {
        let editor = JourneyHelpers.element("diet.custom.editor", in: app)
        XCTAssertTrue(editor.waitForExistence(timeout: JourneyHelpers.defaultTimeout), "Expected diet.custom.editor")

        JourneyHelpers.replaceText(in: JourneyHelpers.element("diet.custom.name", in: app), with: name)
        JourneyHelpers.replaceText(in: JourneyHelpers.element("diet.custom.servingName", in: app), with: servingName)
        JourneyHelpers.replaceText(in: JourneyHelpers.element("diet.custom.servingGrams", in: app), with: servingGrams)
        JourneyHelpers.replaceText(in: JourneyHelpers.element("diet.custom.kcal", in: app), with: kcal)
        JourneyHelpers.replaceText(in: JourneyHelpers.element("diet.custom.protein", in: app), with: protein)
        JourneyHelpers.replaceText(in: JourneyHelpers.element("diet.custom.carbs", in: app), with: carbs)
        JourneyHelpers.replaceText(in: JourneyHelpers.element("diet.custom.fat", in: app), with: fat)
    }

    @MainActor
    private func scrollToIfNeeded(_ target: XCUIElement, in container: XCUIElement, maxSwipes: Int = 8) {
        var swipes = 0
        while (!target.exists || !target.isHittable) && swipes < maxSwipes {
            if container.exists {
                container.swipeUp()
            } else {
                break
            }
            swipes += 1
        }
    }

    /// Reads the daily calorie value from `diet.summary.kcal` inside
    /// `diet.summary.card` (which uses `.accessibilityElement(children: .contain)`),
    /// falling back to scanning `diet.summary.card` descendant labels for the
    /// numeric value preceding `"kcal"` or `"/ <target> kcal"`.
    @MainActor
    private func currentSummaryKcal(in app: XCUIApplication) -> Double {
        let direct = JourneyHelpers.element("diet.summary.kcal", in: app)
        if direct.exists {
            return parseNumber(from: direct.label)
        }
        let card = JourneyHelpers.element("diet.summary.card", in: app)
        let labels = card.descendants(matching: .any).allElementsBoundByIndex
            .map(\.label)
            .filter { !$0.isEmpty }
        // Find the numeric label immediately preceding "/ <target> kcal" or "kcal".
        for (index, label) in labels.enumerated() where index > 0 {
            if label == "kcal" || (label.hasPrefix("/") && label.contains("kcal")) {
                return parseNumber(from: labels[index - 1])
            }
        }
        return 0
    }

    @MainActor
    private func summaryCombinedText(in app: XCUIApplication) -> String {
        let card = JourneyHelpers.element("diet.summary.card", in: app)
        if card.exists {
            let descendantLabels = card.descendants(matching: .any).allElementsBoundByIndex
                .map(\.label)
                .filter { !$0.isEmpty }
            if !descendantLabels.isEmpty {
                return descendantLabels.joined(separator: " ")
            }
        }
        let childIDs = [
            "diet.summary.kcal",
            "diet.summary.protein",
            "diet.summary.carbs",
            "diet.summary.fat",
            "diet.summary.remaining",
            "diet.summary.overGoal",
            "diet.summary.setGoals",
        ]
        return childIDs
            .compactMap { id -> String? in
                let element = JourneyHelpers.element(id, in: app)
                return element.exists && !element.label.isEmpty ? element.label : nil
            }
            .joined(separator: " ")
    }

    private func parseNumber(from text: String) -> Double {
        let filtered = text.filter { $0.isNumber || $0 == "." }
        return Double(filtered) ?? 0
    }
}
