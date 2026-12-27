import Foundation
import XCTest

nonisolated final class Inc6JourneysTests: XCTestCase {
    override func setUp() {
        super.setUp()
        continueAfterFailure = false
    }

    // MARK: - J1 Medications create, schedule, take & skip, adherence & persistence

    @MainActor
    func testInc6_medicationsCreateScheduleTakeSkipAdherenceAndPersistence() throws {
        // Guard against midnight rollover and minute 00:00 (where two distinct past/current times do not exist).
        let calendar = Calendar.current
        let now = Date()
        let components = calendar.dateComponents([.hour, .minute, .second], from: now)
        let nowMinutes = (components.hour ?? 0) * 60 + (components.minute ?? 0)
        let nowSecond = components.second ?? 0
        if nowMinutes < 1 || nowMinutes >= 23 * 60 + 58 {
            throw XCTSkip("Medication journey needs two distinct times on the same day away from midnight (now: \(String(format: "%02d:%02d:%02d", components.hour ?? 0, components.minute ?? 0, nowSecond)))")
        }
        let earlierTime = nowMinutes - 1
        let latestTime = nowMinutes
        XCTAssertNotEqual(earlierTime, latestTime, "Expected two distinct medication times")
        let earlierLabel = String(format: "%02d:%02d", earlierTime / 60, earlierTime % 60)
        let latestLabel = String(format: "%02d:%02d", latestTime / 60, latestTime % 60)

        var app = JourneyHelpers.launchApp(arguments: [JourneyLaunch.resetFlag])
        openMedications(in: app)

        // Future dates blocked on Today.
        let nextDayButton = JourneyHelpers.element("medications.date.next", in: app)
        XCTAssertTrue(nextDayButton.waitForExistence(timeout: JourneyHelpers.defaultTimeout), "Expected medications.date.next")
        XCTAssertFalse(nextDayButton.isEnabled, "Next day button must be disabled on Today")

        // Create a daily medication with two distinct times at or before the current minute so both are due right now.
        createMedication(
            name: "Vitamin D",
            amount: "1000",
            unit: "IU",
            schedule: "Daily",
            times: [(earlierTime / 60, earlierTime % 60), (latestTime / 60, latestTime % 60)],
            in: app
        )

        // Verify medication appears in Due list and Your Medications list.
        let dueList = JourneyHelpers.element("medications.due.list", in: app)
        XCTAssertTrue(dueList.waitForExistence(timeout: 5), "Expected medications.due.list")
        let dueTextInitial = combinedText(of: dueList)
        XCTAssertTrue(dueTextInitial.contains("Vitamin D"), "Expected 'Vitamin D' in due list (saw: \(dueTextInitial))")

        let medList = JourneyHelpers.element("medications.list", in: app)
        XCTAssertTrue(medList.waitForExistence(timeout: 5), "Expected medications.list")
        XCTAssertTrue(combinedText(of: medList).contains("Vitamin D"), "Expected 'Vitamin D' in medications list")

        // Before logging, unlogged doses earlier than createdAt are excluded per AC-20.3 (shows "—").
        let adherenceCard = JourneyHelpers.element("medications.adherence.card", in: app)
        XCTAssertTrue(adherenceCard.waitForExistence(timeout: 3), "Expected medications.adherence.card")
        XCTAssertTrue(
            JourneyHelpers.waitForPredicate(timeout: 5) {
                let text = combinedText(of: adherenceCard)
                return text.contains("—") && !text.contains("taken")
            },
            "Expected initial adherence '—' before logging pre-creation doses (saw: \(combinedText(of: adherenceCard)))"
        )

        // Mark first dose Taken -> adherence counts the logged dose (100%, 1/1 taken).
        let firstTakenButton = JourneyHelpers.elements(withPrefix: "medications.dose.taken.", in: app).element(boundBy: 0)
        XCTAssertTrue(firstTakenButton.waitForExistence(timeout: 3), "Expected first Taken button")
        XCTAssertTrue(firstTakenButton.isEnabled, "Early dose (\(earlierLabel)) must not be disabled as future")
        firstTakenButton.tap()

        XCTAssertTrue(
            JourneyHelpers.waitForPredicate(timeout: 5) {
                let text = combinedText(of: adherenceCard)
                return text.contains("100%") && text.contains("1/1 taken")
            },
            "Expected adherence to update to 100% (1/1 taken) after first dose Taken (saw: \(combinedText(of: adherenceCard)))"
        )

        // Mark second dose Skipped with reason "Side Effect".
        let secondSkipButton = JourneyHelpers.elements(withPrefix: "medications.dose.skip.", in: app).element(boundBy: 1)
        XCTAssertTrue(secondSkipButton.waitForExistence(timeout: 3), "Expected second Skip button")
        XCTAssertTrue(secondSkipButton.isEnabled, "Early dose (\(latestLabel)) must not be disabled as future")
        secondSkipButton.tap()

        let reasonPicker = JourneyHelpers.element("medications.skip.reason", in: app)
        JourneyHelpers.selectOption(named: "Side Effect", via: reasonPicker, in: app)

        let skipNote = JourneyHelpers.element("medications.skip.note", in: app)
        if skipNote.waitForExistence(timeout: 3) {
            JourneyHelpers.replaceText(in: skipNote, with: "Mild nausea")
        }

        JourneyHelpers.element("medications.skip.save", in: app).tap()
        XCTAssertTrue(JourneyHelpers.element("medications.view", in: app).waitForExistence(timeout: JourneyHelpers.defaultTimeout))

        // Verify due list reflects both Taken and Skipped (with reason) and adherence stays 50%.
        XCTAssertTrue(
            JourneyHelpers.waitForPredicate(timeout: 5) {
                let text = combinedText(of: dueList)
                return text.contains("Taken") && text.contains("Skipped") && text.contains("Side Effect")
            },
            "Expected Taken, Skipped, and Side Effect in due list (saw: \(combinedText(of: dueList)))"
        )
        let adherenceText = combinedText(of: adherenceCard)
        XCTAssertTrue(adherenceText.contains("50%") && adherenceText.contains("1/2 taken"), "Expected adherence 50% (1/2 taken) after skip (saw: \(adherenceText))")

        JourneyHelpers.attachScreenshot(of: app, named: "inc6-medications-adherence", to: self)

        // Terminate and relaunch WITHOUT reset flag to verify persistence.
        app.terminate()
        app = JourneyHelpers.launchApp(arguments: [])
        openMedications(in: app)

        let persistedAdherence = combinedText(of: JourneyHelpers.element("medications.adherence.card", in: app))
        XCTAssertTrue(
            persistedAdherence.contains("50%") && persistedAdherence.contains("1/2 taken"),
            "Expected 50% (1/2 taken) adherence to persist across relaunch (saw: \(persistedAdherence))"
        )

        let persistedDue = combinedText(of: JourneyHelpers.element("medications.due.list", in: app))
        XCTAssertTrue(persistedDue.contains("Vitamin D"), "Expected 'Vitamin D' to persist in due list")
        XCTAssertTrue(persistedDue.contains("Taken"), "Expected 'Taken' status to persist (saw: \(persistedDue))")
        XCTAssertTrue(persistedDue.contains("Skipped") && persistedDue.contains("Side Effect"), "Expected 'Skipped' and 'Side Effect' to persist (saw: \(persistedDue))")
    }

    // MARK: - J2 Medications pause/resume & delete confirmation

    @MainActor
    func testInc6_medicationsPauseResumeAndDeleteConfirmation() {
        let app = JourneyHelpers.launchApp(arguments: [JourneyLaunch.resetFlag])
        openMedications(in: app)

        createMedication(
            name: "Omega 3",
            amount: "2",
            unit: nil,
            schedule: "Daily",
            times: [(0, 5)],
            in: app
        )

        let dueList = JourneyHelpers.element("medications.due.list", in: app)
        XCTAssertTrue(dueList.waitForExistence(timeout: 5), "Expected medications.due.list before pause")
        XCTAssertTrue(combinedText(of: dueList).contains("Omega 3"))

        let medList = JourneyHelpers.element("medications.list", in: app)
        let scrollView = app.scrollViews.firstMatch
        let toggleButton = JourneyHelpers.elements(withPrefix: "medications.row.toggle.", in: app).firstMatch
        JourneyHelpers.scrollTo(toggleButton, in: scrollView, maxSwipes: 6)
        XCTAssertTrue(toggleButton.waitForExistence(timeout: 3), "Expected pause/resume button")

        // Pause medication -> leaves due list, moves to Paused section.
        toggleButton.tap()
        XCTAssertTrue(
            JourneyHelpers.waitForPredicate(timeout: 5) {
                !dueList.exists
                    && combinedText(of: medList).contains("Paused")
                    && app.staticTexts["No doses scheduled for this day."].exists
            },
            "Expected paused medication to disappear from active due list and show under Paused"
        )

        // Resume medication -> returns to active due list.
        let resumeButton = JourneyHelpers.elements(withPrefix: "medications.row.toggle.", in: app).firstMatch
        JourneyHelpers.scrollTo(resumeButton, in: scrollView, maxSwipes: 6)
        XCTAssertTrue(resumeButton.label.localizedCaseInsensitiveContains("Resume"), "Expected Resume button label (saw: \(resumeButton.label))")
        resumeButton.tap()

        XCTAssertTrue(
            JourneyHelpers.waitForPredicate(timeout: 5) {
                dueList.exists && combinedText(of: dueList).contains("Omega 3")
            },
            "Expected resumed medication to reappear in active due list"
        )

        JourneyHelpers.attachScreenshot(of: app, named: "inc6-medications-pause-resume", to: self)

        // Delete medication with confirmation alert.
        let deleteButton = JourneyHelpers.elements(withPrefix: "medications.row.delete.", in: app).firstMatch
        JourneyHelpers.scrollTo(deleteButton, in: scrollView, maxSwipes: 6)
        XCTAssertTrue(deleteButton.waitForExistence(timeout: 3), "Expected medication delete button")
        deleteButton.tap()

        let alert = app.alerts["Delete Medication?"]
        XCTAssertTrue(alert.waitForExistence(timeout: 3), "Expected 'Delete Medication?' confirmation alert")
        alert.buttons["Delete"].tap()

        XCTAssertTrue(
            JourneyHelpers.waitForPredicate(timeout: 5) {
                !medList.exists && app.staticTexts["No Medications"].exists
            },
            "Expected empty state after deleting medication"
        )
    }

    // MARK: - J3 Journal create/edit, Markdown preview, tags, mood & persistence

    @MainActor
    func testInc6_journalCreateMarkdownPreviewTagsMoodAndPersistence() {
        var app = JourneyHelpers.launchApp(arguments: [JourneyLaunch.resetFlag])
        JourneyHelpers.openSection("Journal", in: app)
        XCTAssertTrue(JourneyHelpers.element("journal.view", in: app).waitForExistence(timeout: JourneyHelpers.defaultTimeout), "Expected journal.view")

        // Future dates blocked on Today.
        let nextDayButton = JourneyHelpers.element("journal.date.next", in: app)
        XCTAssertTrue(nextDayButton.waitForExistence(timeout: 3), "Expected journal.date.next")
        XCTAssertFalse(nextDayButton.isEnabled, "Next day button must be disabled on Today")

        // Write Markdown entry (heading, bold, list, safe https link).
        let editor = JourneyHelpers.element("journal.editor.text", in: app)
        XCTAssertTrue(editor.waitForExistence(timeout: 3), "Expected journal.editor.text")
        editor.tap()
        let markdown = "# Morning Note\n**Focused** day\n- Walked outside\n[Habito](https://example.com)"
        editor.typeText(markdown)

        // Toggle Preview and verify rendered content.
        let modePicker = JourneyHelpers.element("journal.mode.picker", in: app)
        JourneyHelpers.selectOption(named: "Preview", via: modePicker, in: app)

        let preview = JourneyHelpers.element("journal.preview.content", in: app)
        XCTAssertTrue(preview.waitForExistence(timeout: 3), "Expected journal.preview.content")
        let previewText = combinedText(of: preview)
        XCTAssertTrue(previewText.contains("Morning Note"), "Expected heading text in preview (saw: \(previewText))")
        XCTAssertTrue(previewText.contains("Focused"), "Expected bold text in preview (saw: \(previewText))")
        XCTAssertTrue(previewText.contains("Walked outside"), "Expected list item in preview (saw: \(previewText))")
        XCTAssertTrue(previewText.contains("Habito"), "Expected link label in preview (saw: \(previewText))")

        // Switch back to Edit mode.
        JourneyHelpers.selectOption(named: "Edit", via: modePicker, in: app)

        // Set daily mood (4 - Good).
        let scrollView = app.scrollViews.firstMatch
        let moodPicker = JourneyHelpers.element("journal.mood.picker", in: app)
        JourneyHelpers.scrollTo(moodPicker, in: scrollView, maxSwipes: 6)
        let goodMoodButton = moodPicker.buttons["Good, 4 of 5"]
        XCTAssertTrue(goodMoodButton.waitForExistence(timeout: 3), "Expected 'Good, 4 of 5' mood button")
        goodMoodButton.tap()
        XCTAssertTrue(goodMoodButton.isSelected, "Expected Good mood button to be selected")

        // Add reusable tag "mindful".
        let addTagButton = JourneyHelpers.element("journal.tags.addButton", in: app)
        JourneyHelpers.scrollTo(addTagButton, in: scrollView, maxSwipes: 6)
        addTagButton.tap()

        let tagField = app.textFields["New tag name"]
        XCTAssertTrue(tagField.waitForExistence(timeout: 3), "Expected 'New tag name' field")
        tagField.tap()
        tagField.typeText("mindful")
        app.buttons["Add"].tap()
        XCTAssertTrue(
            JourneyHelpers.waitForPredicate(timeout: 3) {
                app.buttons.matching(NSPredicate(format: "label CONTAINS[c] %@", "mindful, selected")).firstMatch.exists
            },
            "Expected created tag 'mindful' to be selected in tags sheet"
        )
        app.navigationBars["Manage Tags"].buttons["Done"].tap()

        let tagsBar = JourneyHelpers.element("journal.tags.bar", in: app)
        XCTAssertTrue(combinedText(of: tagsBar).contains("mindful"), "Expected 'mindful' tag on journal screen")

        // Save entry.
        let saveButton = JourneyHelpers.element("journal.saveButton", in: app)
        JourneyHelpers.scrollTo(saveButton, in: scrollView, maxSwipes: 6)
        saveButton.tap()
        XCTAssertTrue(
            JourneyHelpers.waitForPredicate(timeout: 5) {
                app.staticTexts["Entry saved."].exists || saveButton.label == "Saved"
            },
            "Expected entry saved confirmation"
        )

        JourneyHelpers.attachScreenshot(of: app, named: "inc6-journal-saved", to: self)

        // Terminate and relaunch WITHOUT reset flag to verify persistence.
        app.terminate()
        app = JourneyHelpers.launchApp(arguments: [])
        JourneyHelpers.openSection("Journal", in: app)
        XCTAssertTrue(JourneyHelpers.element("journal.view", in: app).waitForExistence(timeout: JourneyHelpers.defaultTimeout))

        let persistedEditor = JourneyHelpers.element("journal.editor.text", in: app)
        let persistedBody = (persistedEditor.value as? String) ?? ""
        XCTAssertTrue(persistedBody.contains("Morning Note"), "Expected body text to persist across relaunch (saw: \(persistedBody))")

        let persistedScroll = app.scrollViews.firstMatch
        let persistedMoodPicker = JourneyHelpers.element("journal.mood.picker", in: app)
        JourneyHelpers.scrollTo(persistedMoodPicker, in: persistedScroll, maxSwipes: 6)
        let persistedGoodMood = persistedMoodPicker.buttons["Good, 4 of 5"]
        XCTAssertTrue(persistedGoodMood.isSelected, "Expected mood selection to persist across relaunch")

        let persistedTagsBar = JourneyHelpers.element("journal.tags.bar", in: app)
        JourneyHelpers.scrollTo(persistedTagsBar, in: persistedScroll, maxSwipes: 6)
        XCTAssertTrue(combinedText(of: persistedTagsBar).contains("mindful"), "Expected 'mindful' tag to persist across relaunch")
    }

    // MARK: - J4 Journal search & calendar day picker

    @MainActor
    func testInc6_journalSearchAndCalendarDayPicker() {
        let app = JourneyHelpers.launchApp(arguments: [JourneyLaunch.resetFlag])
        JourneyHelpers.openSection("Journal", in: app)
        XCTAssertTrue(JourneyHelpers.element("journal.view", in: app).waitForExistence(timeout: JourneyHelpers.defaultTimeout))

        // Seed today's entry with distinctive body text and tag.
        let editor = JourneyHelpers.element("journal.editor.text", in: app)
        XCTAssertTrue(editor.waitForExistence(timeout: 3))
        editor.tap()
        editor.typeText("Zephyr trail reflection after rain")

        let scrollView = app.scrollViews.firstMatch
        let addTagButton = JourneyHelpers.element("journal.tags.addButton", in: app)
        JourneyHelpers.scrollTo(addTagButton, in: scrollView, maxSwipes: 6)
        addTagButton.tap()
        let tagField = app.textFields["New tag name"]
        XCTAssertTrue(tagField.waitForExistence(timeout: 3))
        tagField.tap()
        tagField.typeText("nature")
        app.buttons["Add"].tap()
        app.navigationBars["Manage Tags"].buttons["Done"].tap()

        let saveButton = JourneyHelpers.element("journal.saveButton", in: app)
        JourneyHelpers.scrollTo(saveButton, in: scrollView, maxSwipes: 6)
        saveButton.tap()
        XCTAssertTrue(
            JourneyHelpers.waitForPredicate(timeout: 5) {
                app.staticTexts["Entry saved."].exists || saveButton.label == "Saved"
            }
        )

        // Open Search sheet.
        let searchButton = JourneyHelpers.element("journal.searchButton", in: app)
        XCTAssertTrue(searchButton.waitForExistence(timeout: 3), "Expected journal.searchButton")
        searchButton.tap()

        let searchField = JourneyHelpers.element("journal.search.field", in: app)
        XCTAssertTrue(searchField.waitForExistence(timeout: 3), "Expected journal.search.field")
        let results = JourneyHelpers.element("journal.search.results", in: app)

        // Case-insensitive search by body text.
        JourneyHelpers.replaceText(in: searchField, with: "ZEPHYR TRAIL")
        XCTAssertTrue(
            JourneyHelpers.waitForPredicate(timeout: 5) {
                combinedText(of: results).contains("Zephyr trail reflection")
            },
            "Expected case-insensitive body search match (saw: \(combinedText(of: results)))"
        )

        // Case-insensitive search by tag.
        let clearButton = app.buttons["Clear search"]
        if clearButton.exists {
            clearButton.tap()
        }
        JourneyHelpers.replaceText(in: searchField, with: "NATURE")
        XCTAssertTrue(
            JourneyHelpers.waitForPredicate(timeout: 5) {
                combinedText(of: results).contains("nature")
            },
            "Expected case-insensitive tag search match (saw: \(combinedText(of: results)))"
        )

        // Unmatched query shows empty state.
        if clearButton.exists {
            clearButton.tap()
        }
        JourneyHelpers.replaceText(in: searchField, with: "nonexistentxyz999")
        XCTAssertTrue(
            JourneyHelpers.waitForPredicate(timeout: 5) {
                app.staticTexts["No Matching Entries"].exists
            },
            "Expected 'No Matching Entries' empty state for unmatched query"
        )

        app.navigationBars["Search Journal"].buttons["Done"].tap()

        // Open Calendar day picker.
        let calendarButton = JourneyHelpers.element("journal.date.calendarButton", in: app)
        if !calendarButton.isHittable {
            scrollView.swipeDown()
        }
        XCTAssertTrue(calendarButton.waitForExistence(timeout: 3), "Expected journal.date.calendarButton")
        calendarButton.tap()

        let nextMonthButton = app.buttons["Next month"]
        XCTAssertTrue(nextMonthButton.waitForExistence(timeout: 3), "Expected 'Next month' button in calendar")
        XCTAssertFalse(nextMonthButton.isEnabled, "Next month button must be disabled on current month")

        // Verify entry indicator on today's cell.
        let hasEntryCell = app.buttons.matching(NSPredicate(format: "label CONTAINS[c] %@", "has journal entry")).firstMatch
        XCTAssertTrue(hasEntryCell.waitForExistence(timeout: 3), "Expected today's cell to indicate 'has journal entry'")

        // Verify future-day restriction when there is a future day in the current month.
        let futureCell = app.buttons.matching(NSPredicate(format: "label CONTAINS[c] %@", "future date")).firstMatch
        if futureCell.exists {
            XCTAssertFalse(futureCell.isEnabled, "Future day button must be disabled in journal calendar")
        }

        JourneyHelpers.attachScreenshot(of: app, named: "inc6-journal-calendar", to: self)
        app.buttons["Close"].tap()
    }

    // MARK: - J5 Journal unsaved draft guard on day switch

    @MainActor
    func testInc6_journalUnsavedDraftGuardOnDaySwitch() {
        let app = JourneyHelpers.launchApp(arguments: [JourneyLaunch.resetFlag])
        JourneyHelpers.openSection("Journal", in: app)
        XCTAssertTrue(JourneyHelpers.element("journal.view", in: app).waitForExistence(timeout: JourneyHelpers.defaultTimeout))

        let editor = JourneyHelpers.element("journal.editor.text", in: app)
        XCTAssertTrue(editor.waitForExistence(timeout: 3), "Expected journal.editor.text")
        editor.tap()
        editor.typeText("Unsaved draft")

        let prevButton = JourneyHelpers.element("journal.date.prev", in: app)
        XCTAssertTrue(prevButton.waitForExistence(timeout: 3), "Expected journal.date.prev")
        prevButton.tap()

        let alert = app.alerts["Discard Unsaved Changes?"]
        XCTAssertTrue(alert.waitForExistence(timeout: 3), "Expected discard confirmation alert on day switch with unsaved draft")
        alert.buttons["Cancel"].tap()

        XCTAssertTrue(
            JourneyHelpers.waitForPredicate(timeout: 3) {
                !alert.exists && ((JourneyHelpers.element("journal.editor.text", in: app).value as? String) ?? "").contains("Unsaved draft")
            },
            "Expected draft to remain after cancelling day switch"
        )

        prevButton.tap()
        XCTAssertTrue(alert.waitForExistence(timeout: 3), "Expected discard confirmation alert on second day switch attempt")
        alert.buttons["Discard"].tap()

        XCTAssertTrue(
            JourneyHelpers.waitForPredicate(timeout: 5) {
                let value = (JourneyHelpers.element("journal.editor.text", in: app).value as? String) ?? ""
                return !alert.exists && value.isEmpty
            },
            "Expected draft to be discarded and previous day loaded after confirming"
        )

        // Return to today, then verify the calendar sheet selection path also guards the draft.
        let nextButton = JourneyHelpers.element("journal.date.next", in: app)
        XCTAssertTrue(nextButton.waitForExistence(timeout: 3), "Expected journal.date.next")
        nextButton.tap()
        XCTAssertTrue(
            JourneyHelpers.waitForPredicate(timeout: 3) {
                !nextButton.isEnabled
                    && ((JourneyHelpers.element("journal.editor.text", in: app).value as? String) ?? "").isEmpty
            },
            "Expected next-day navigation to return to today"
        )

        editor.tap()
        editor.typeText("Calendar draft")

        let scrollView = app.scrollViews.firstMatch
        let calendarButton = JourneyHelpers.element("journal.date.calendarButton", in: app)
        if !calendarButton.isHittable {
            scrollView.swipeDown()
        }
        XCTAssertTrue(calendarButton.waitForExistence(timeout: 3), "Expected journal.date.calendarButton")
        calendarButton.tap()

        let previousMonthButton = app.buttons["Previous month"]
        XCTAssertTrue(previousMonthButton.waitForExistence(timeout: 3), "Expected Previous month button in calendar")
        previousMonthButton.tap()

        let pastDayCell = app.buttons.matching(
            NSPredicate(format: "label CONTAINS[c] %@ AND NOT (label CONTAINS[c] %@)", "no entry", "future date")
        ).firstMatch
        XCTAssertTrue(pastDayCell.waitForExistence(timeout: 3), "Expected an enabled past day cell in the previous month")
        pastDayCell.tap()

        XCTAssertTrue(
            alert.waitForExistence(timeout: 3),
            "Expected discard confirmation alert when selecting a calendar day with an unsaved draft"
        )
        alert.buttons["Cancel"].tap()
        XCTAssertTrue(
            JourneyHelpers.waitForPredicate(timeout: 3) {
                !alert.exists
                    && ((JourneyHelpers.element("journal.editor.text", in: app).value as? String) ?? "").contains("Calendar draft")
            },
            "Expected draft to remain after cancelling calendar day switch"
        )
    }

    // MARK: - J6 Medication editor discard guard

    @MainActor
    func testInc6_medicationEditorDiscardGuard() {
        let app = JourneyHelpers.launchApp(arguments: [JourneyLaunch.resetFlag])
        openMedications(in: app)

        let addButton = JourneyHelpers.element("medications.addButton", in: app)
        XCTAssertTrue(addButton.waitForExistence(timeout: 3), "Expected medications.addButton")
        addButton.tap()

        let nameField = JourneyHelpers.element("medications.editor.name", in: app)
        XCTAssertTrue(nameField.waitForExistence(timeout: JourneyHelpers.defaultTimeout), "Expected medications.editor.name")
        JourneyHelpers.replaceText(in: nameField, with: "Unsaved Med")

        let cancelButton = app.navigationBars["New Medication"].buttons["Cancel"]
        XCTAssertTrue(cancelButton.waitForExistence(timeout: 3), "Expected Cancel button in editor")
        cancelButton.tap()

        let alert = app.alerts["Discard Unsaved Changes?"]
        XCTAssertTrue(alert.waitForExistence(timeout: 3), "Expected discard confirmation for unsaved medication draft")
        alert.buttons["Cancel"].tap()
        XCTAssertTrue(
            JourneyHelpers.waitForPredicate(timeout: 3) {
                !alert.exists && ((JourneyHelpers.element("medications.editor.name", in: app).value as? String) ?? "").contains("Unsaved Med")
            },
            "Expected medication draft to remain after cancelling discard"
        )

        cancelButton.tap()
        XCTAssertTrue(alert.waitForExistence(timeout: 3), "Expected discard confirmation on second Cancel")
        alert.buttons["Discard"].tap()
        XCTAssertTrue(
            JourneyHelpers.waitForPredicate(timeout: 5) {
                !alert.exists && JourneyHelpers.element("medications.view", in: app).exists
            },
            "Expected editor to dismiss after discarding medication draft"
        )
    }

    // MARK: - Helpers

    @MainActor
    private func openMedications(in app: XCUIApplication) {
        JourneyHelpers.openSection("Health", in: app)
        let card = JourneyHelpers.element("health.medications", in: app)
        if !card.waitForExistence(timeout: 2) {
            JourneyHelpers.goBack(in: app)
        }
        XCTAssertTrue(card.waitForExistence(timeout: JourneyHelpers.defaultTimeout), "Expected health.medications card")
        card.tap()
        XCTAssertTrue(JourneyHelpers.element("medications.view", in: app).waitForExistence(timeout: JourneyHelpers.defaultTimeout), "Expected medications.view")
    }

    @MainActor
    private func createMedication(
        name: String,
        amount: String,
        unit: String?,
        schedule: String?,
        times: [(hour24: Int, minute: Int)],
        in app: XCUIApplication
    ) {
        let addButton = JourneyHelpers.element("medications.addButton", in: app)
        XCTAssertTrue(addButton.waitForExistence(timeout: 3), "Expected medications.addButton")
        addButton.tap()

        let nameField = JourneyHelpers.element("medications.editor.name", in: app)
        XCTAssertTrue(nameField.waitForExistence(timeout: JourneyHelpers.defaultTimeout), "Expected medications.editor.name")
        JourneyHelpers.replaceText(in: nameField, with: name)

        let amountField = JourneyHelpers.element("medications.editor.amount", in: app)
        XCTAssertTrue(amountField.waitForExistence(timeout: 3), "Expected medications.editor.amount")
        JourneyHelpers.replaceText(in: amountField, with: amount)

        if let unit {
            let unitPicker = JourneyHelpers.element("medications.editor.unit", in: app)
            JourneyHelpers.selectOption(named: unit, via: unitPicker, in: app)
        }

        if let schedule {
            let schedulePicker = JourneyHelpers.element("medications.editor.schedule", in: app)
            JourneyHelpers.selectOption(named: schedule, via: schedulePicker, in: app)
        }

        for (index, target) in times.enumerated() {
            if index > 0 {
                let addTime = JourneyHelpers.element("medications.editor.time.add", in: app)
                XCTAssertTrue(addTime.waitForExistence(timeout: 3), "Expected medications.editor.time.add")
                addTime.tap()
            }
            let picker = JourneyHelpers.element("medications.editor.time.\(index)", in: app)
            XCTAssertTrue(picker.waitForExistence(timeout: 3), "Expected medications.editor.time.\(index)")
            setCompactTimePicker(picker, hour24: target.hour24, minute: target.minute, in: app)
        }

        let saveButton = JourneyHelpers.element("medications.editor.save", in: app)
        XCTAssertTrue(saveButton.waitForExistence(timeout: 3), "Expected medications.editor.save")
        saveButton.tap()
        allowNotificationPermissionIfPresent()
        XCTAssertTrue(JourneyHelpers.element("medications.view", in: app).waitForExistence(timeout: JourneyHelpers.defaultTimeout))
    }

    @MainActor
    private func allowNotificationPermissionIfPresent() {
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
    private func setCompactTimePicker(_ picker: XCUIElement, hour24: Int, minute: Int, in app: XCUIApplication) {
        // On iOS compact DatePicker, tapping the button opens a popover with wheels.
        picker.tap()

        let popover = app.popovers.firstMatch
        let wheelsContainer = popover.waitForExistence(timeout: 2) ? popover : app
        let wheels = wheelsContainer.pickerWheels

        if !wheels.element(boundBy: 0).waitForExistence(timeout: 3) {
            // Try tapping near the trailing edge where the compact pill sits.
            picker.coordinate(withNormalizedOffset: CGVector(dx: 0.8, dy: 0.5)).tap()
            _ = wheels.element(boundBy: 0).waitForExistence(timeout: 3)
        }

        let wheelCount = wheels.count
        XCTAssertGreaterThanOrEqual(wheelCount, 2, "Expected time picker wheels (found \(wheelCount))")

        let minuteString = String(format: "%02d", minute)
        if wheelCount >= 3 {
            // 12-hour locale: Hour, Minute, AM/PM
            let isPM = hour24 >= 12
            let hour12 = hour24 % 12 == 0 ? 12 : hour24 % 12
            wheels.element(boundBy: 0).adjust(toPickerWheelValue: "\(hour12)")
            wheels.element(boundBy: 1).adjust(toPickerWheelValue: minuteString)
            wheels.element(boundBy: 2).adjust(toPickerWheelValue: isPM ? "PM" : "AM")
        } else {
            // 24-hour locale: Hour, Minute
            wheels.element(boundBy: 0).adjust(toPickerWheelValue: String(format: "%02d", hour24))
            wheels.element(boundBy: 1).adjust(toPickerWheelValue: minuteString)
        }

        // Dismiss the popover by tapping outside if present.
        if popover.exists {
            let dismissCoord = app.coordinate(withNormalizedOffset: CGVector(dx: 0.1, dy: 0.12))
            dismissCoord.tap()
        }
    }

    @MainActor
    private func combinedText(of element: XCUIElement) -> String {
        guard element.exists else { return "" }
        var parts: [String] = []
        if !element.label.isEmpty {
            parts.append(element.label)
        }
        for child in element.descendants(matching: .any).allElementsBoundByIndex {
            if !child.label.isEmpty {
                parts.append(child.label)
            }
        }
        return parts.joined(separator: " ")
    }
}
