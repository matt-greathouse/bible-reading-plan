import XCTest

final class Bible_Reading_PlanUITests: XCTestCase {
    override func setUpWithError() throws { continueAfterFailure = false }

    @MainActor
    private func launch() -> XCUIApplication {
        let app = XCUIApplication()
        app.launchArguments = ["--ui-testing", "--reset-test-state"]
        app.launchEnvironment["UITEST_SESSION"] = UUID().uuidString
        app.launch()
        return app
    }

    @MainActor
    func testSelectionDayImportAndDeletion() throws {
        let app = launchWithPlans()
        app.buttons["manage-bundled:1"].tap()
        let wheel = app.pickerWheels.firstMatch
        XCTAssertTrue(wheel.waitForExistence(timeout: 5))
        wheel.adjust(toPickerWheelValue: "Day 3: Joshua 1–5")
        let selectedDay = XCTNSPredicateExpectation(predicate: NSPredicate(format: "value == %@", "Day 3: Joshua 1–5"), object: wheel)
        XCTAssertEqual(XCTWaiter.wait(for: [selectedDay], timeout: 5), .completed)

        app.buttons["save-plan"].tap()
        tap(app.buttons["import-test-fixture"], in: app)
        let imported = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH %@", "preview-imported:")).firstMatch
        XCTAssertTrue(imported.waitForExistence(timeout: 5))
        imported.tap()
        app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH %@", "primary-imported:")).firstMatch.tap()
        app.buttons["View"].tap()
        let manageImport = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH %@", "manage-imported:")).firstMatch
        manageImport.tap()
        tap(app.buttons["Delete Imported Plan"], in: app)
        let confirmation = app.alerts["Delete Imported Plan?"]
        XCTAssertTrue(confirmation.waitForExistence(timeout: 5))
        confirmation.buttons["Delete"].tap()
        XCTAssertTrue(manageImport.waitForNonExistence(timeout: 5))

        app.navigationBars.buttons.element(boundBy: 0).tap()
        XCTAssertTrue(app.staticTexts["Joshua 1–5"].waitForExistence(timeout: 5))
        let screenshot = XCTAttachment(screenshot: app.screenshot())
        screenshot.name = "Today’s Readings after manual day change"
        screenshot.lifetime = .keepAlways
        add(screenshot)
    }

    @MainActor
    func testPreferredBibleAppPersistsAndChangesReadingAction() throws {
        let app = launchWithPlans()
        app.buttons["plan-settings"].tap()
        tap(app.buttons["preferred-bible-app"], in: app)
        app.buttons["Logos"].tap()
        app.navigationBars.buttons.element(boundBy: 0).tap()
        app.navigationBars.buttons.element(boundBy: 0).tap()
        XCTAssertTrue(app.buttons["Read in Logos"].waitForExistence(timeout: 5))
        app.terminate()
        app.launchArguments.removeAll { $0 == "--reset-test-state" }
        app.launch()
        XCTAssertTrue(app.buttons["Read in Logos"].waitForExistence(timeout: 5))
    }

    @MainActor
    func testReadingActionKeepsPassageVisibleWhenBibleAppCannotOpen() throws {
        let app = launchWithPlans()
        app.navigationBars.buttons.element(boundBy: 0).tap()
        let read = app.buttons["Read in YouVersion"]
        XCTAssertTrue(read.waitForExistence(timeout: 5))
        read.tap()
        XCTAssertTrue(app.staticTexts["Couldn’t open YouVersion. Try another Bible app or copy the passage."].waitForExistence(timeout: 5))
        XCTAssertTrue(app.staticTexts["Romans 1–2"].exists)
        XCTAssertTrue(app.buttons["Open in Logos"].exists)
        XCTAssertTrue(app.buttons["Copy Passage"].exists)
        app.buttons["Copy Passage"].tap()
    }

    @MainActor
    func testReminderSaveCancelAndWeekdayValidation() throws {
        let app = launchWithPlans()
        let reminder = app.buttons["manage-bundled:1"]
        XCTAssertTrue(reminder.waitForExistence(timeout: 5))
        reminder.tap()
        let toggle = app.switches["reminder-enabled"]
        tap(toggle.switches.firstMatch, in: app)
        app.buttons["Cancel"].tap()
        reminder.tap()
        XCTAssertTrue(toggle.waitForExistence(timeout: 5))
        XCTAssertEqual(toggle.value as? String, "0")
        tap(toggle.switches.firstMatch, in: app)
        XCTAssertEqual(toggle.value as? String, "1")
        for day in 1...7 {
            let weekday = app.switches["reminder-weekday-\(day)"]
            tap(weekday.switches.firstMatch, in: app)
        }
        XCTAssertFalse(app.buttons["save-plan"].isEnabled)
        app.switches["reminder-weekday-7"].switches.firstMatch.tap()
        app.buttons["save-plan"].tap()
        XCTAssertTrue(reminder.waitForExistence(timeout: 5))
        XCTAssertTrue(app.navigationBars["Plan Settings"].waitForNonExistence(timeout: 5))
        reminder.tap()
        XCTAssertTrue(toggle.waitForExistence(timeout: 5))
        XCTAssertEqual(toggle.value as? String, "1")
        XCTAssertEqual(app.switches["reminder-weekday-7"].value as? String, "1")
        app.buttons["Cancel"].tap()
    }

    @MainActor
    func testWarmRouteDismissesManagePlansAndFocusesSelectedReading() throws {
        let app = launchWithPlans(2)
        let route = app.buttons["open-test-reading-route"]
        tap(route, in: app)
        XCTAssertTrue(app.buttons["manage-plans"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.staticTexts["Basic Reading Plan"].isHittable)
        XCTAssertTrue(app.buttons["Read in YouVersion"].firstMatch.exists)
    }

    @MainActor
    func testColdRouteReturnsToReadingAndMissingRouteExplainsFailure() throws {
        let app = launchWithPlans(2)
        app.terminate()
        app.launchArguments.removeAll { $0 == "--reset-test-state" }
        app.launchEnvironment["UITEST_READING_ROUTE"] = "bundled:2"
        app.launch()
        XCTAssertTrue(app.staticTexts["Basic Reading Plan"].waitForExistence(timeout: 10))
        XCTAssertTrue(app.staticTexts["Basic Reading Plan"].isHittable)
        XCTAssertTrue(app.buttons["Read in YouVersion"].firstMatch.exists)
        XCTAssertFalse(app.alerts.firstMatch.exists)
        app.terminate()
        app.launchEnvironment["UITEST_READING_ROUTE"] = "missing"
        app.launch()
        XCTAssertTrue(app.alerts["Reading Plan Error"].waitForExistence(timeout: 10))
        XCTAssertTrue(app.alerts.staticTexts["This plan is no longer selected or is unavailable. Open Manage Plans to check it."].exists)
    }

    @MainActor
    private func tap(_ element: XCUIElement, in app: XCUIApplication) {
        for _ in 0..<7 where !element.isHittable { app.swipeUp() }
        XCTAssertTrue(element.isHittable)
        element.tap()
    }

    @MainActor
    private func launchWithPlans(_ count: Int = 1) -> XCUIApplication {
        let app = launch()
        app.buttons["discover-empty"].tap()
        app.buttons["all-plans"].tap()
        for index in 1...count {
            if index > 1 { app.segmentedControls.buttons["Discover Plans"].tap() }
            let id = "bundled:\(index)"
            tap(app.buttons["preview-" + id], in: app)
            tap(app.buttons["primary-" + id], in: app)
            app.buttons["View"].tap()
            XCTAssertTrue(app.buttons["manage-" + id].waitForExistence(timeout: 5))
        }
        return app
    }

    @MainActor
    func testDiscoveryFiltersAndPreviewDoNotSelect() throws {
        let app = launch()
        app.buttons["discover-empty"].tap()
        app.buttons["1–7 days"].tap()
        app.buttons["topic-Life & Faith"].tap()
        XCTAssertTrue(app.staticTexts["Life & Faith (3)"].exists)
        let search = app.textFields["plan-search"]
        search.tap()
        search.typeText("forgottEN\n")
        let preview = app.buttons["preview-bundled:7"]
        XCTAssertTrue(preview.waitForExistence(timeout: 5))
        preview.tap()
        XCTAssertTrue(app.descendants(matching: .any).matching(NSPredicate(format: "label CONTAINS %@", "Psalms 13")).firstMatch.waitForExistence(timeout: 5))
        app.buttons["Done"].tap()
        app.segmentedControls.buttons["My Plans"].tap()
        XCTAssertFalse(app.buttons["manage-bundled:7"].exists)
        app.segmentedControls.buttons["Discover Plans"].tap()
        XCTAssertTrue(preview.waitForExistence(timeout: 5))
        app.buttons["Clear search"].tap()
        app.buttons["31+ days"].tap()
        app.buttons["Clear search and filters"].tap()
        XCTAssertTrue(app.buttons["all-plans"].exists)
    }

    @MainActor
    func testPauseUndoResumeAndConfirmedRemoval() throws {
        let app = launchWithPlans()
        let manage = app.buttons["manage-bundled:1"]
        let pause = app.buttons["pause-plan"]
        for action in ["Undo", "resume-bundled:1"] {
            manage.tap()
            tap(pause, in: app)
            XCTAssertTrue(app.buttons[action].waitForExistence(timeout: 5))
            app.buttons[action].tap()
            XCTAssertTrue(app.buttons["View"].waitForExistence(timeout: 5))
            app.buttons["View"].tap()
        }
        manage.tap()
        tap(app.buttons["Remove from My Plans"], in: app)
        app.alerts.buttons["Cancel"].tap()
        app.buttons["Remove from My Plans"].tap()
        app.alerts.buttons["Remove"].tap()
        XCTAssertTrue(manage.waitForNonExistence(timeout: 5))
        XCTAssertFalse(app.buttons["resume-bundled:1"].exists)
    }
}
