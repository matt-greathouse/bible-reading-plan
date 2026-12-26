import XCTest

final class Bible_Reading_PlanUITests: XCTestCase {
    override func setUpWithError() throws { continueAfterFailure = false }

    @MainActor
    private func launch(fullCatalog: Bool = false) -> XCUIApplication {
        let app = XCUIApplication()
        app.launchArguments = ["--ui-testing", "--reset-test-state"]
        if fullCatalog { app.launchArguments.append("--full-catalog") }
        app.launchEnvironment["UITEST_SESSION"] = UUID().uuidString
        app.launch()
        return app
    }

    @MainActor
    func testSelectionDayImportAndDeletion() throws {
        let app = launch()
        let manage = app.buttons["manage-plans"]
        XCTAssertTrue(manage.waitForExistence(timeout: 10))
        manage.tap()
        add("bundled:1", in: app)
        app.buttons["manage-bundled:1"].tap()
        let wheel = app.pickerWheels.firstMatch
        XCTAssertTrue(wheel.waitForExistence(timeout: 5))
        wheel.adjust(toPickerWheelValue: "Day 3: John 3")
        let selectedDay = XCTNSPredicateExpectation(predicate: NSPredicate(format: "value == %@", "Day 3: John 3"), object: wheel)
        XCTAssertEqual(XCTWaiter.wait(for: [selectedDay], timeout: 5), .completed)

        app.buttons["save-plan"].tap()
        let fixture = app.buttons["import-test-fixture"]
        for _ in 0..<5 where !fixture.isHittable { app.swipeUp() }
        XCTAssertTrue(fixture.isHittable)
        fixture.tap()
        let imported = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH %@", "preview-imported:")).firstMatch
        XCTAssertTrue(imported.waitForExistence(timeout: 5))
        imported.tap()
        app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH %@", "primary-imported:")).firstMatch.tap()
        app.buttons["View"].tap()
        let manageImport = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH %@", "manage-imported:")).firstMatch
        manageImport.tap()
        let delete = app.buttons["Delete Imported Plan"]
        reveal(delete, in: app)
        delete.tap()
        let confirmation = app.alerts["Delete Imported Plan?"]
        XCTAssertTrue(confirmation.waitForExistence(timeout: 5))
        confirmation.buttons["Delete"].tap()
        XCTAssertTrue(manageImport.waitForNonExistence(timeout: 5))

        app.navigationBars.buttons.element(boundBy: 0).tap()
        XCTAssertTrue(app.staticTexts["John 3"].waitForExistence(timeout: 5))
        let screenshot = XCTAttachment(screenshot: app.screenshot())
        screenshot.name = "Today’s Readings after manual day change"
        screenshot.lifetime = .keepAlways
        add(screenshot)
    }

    @MainActor
    func testPreferredBibleAppPersistsAndChangesReadingAction() throws {
        let app = launch()
        app.buttons["manage-plans"].tap()
        add("bundled:1", in: app)
        app.buttons["plan-settings"].tap()
        let picker = app.buttons["preferred-bible-app"]
        for _ in 0..<5 where !picker.isHittable { app.swipeUp() }
        XCTAssertTrue(picker.waitForExistence(timeout: 5))
        picker.tap()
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
        let app = launch()
        app.buttons["manage-plans"].tap()
        add("bundled:1", in: app)
        app.navigationBars.buttons.element(boundBy: 0).tap()
        let read = app.buttons["Read in YouVersion"]
        XCTAssertTrue(read.waitForExistence(timeout: 5))
        read.tap()
        XCTAssertTrue(app.staticTexts["Couldn’t open YouVersion. Try another Bible app or copy the passage."].waitForExistence(timeout: 5))
        XCTAssertTrue(app.staticTexts["John 1"].exists)
        XCTAssertTrue(app.buttons["Open in Logos"].exists)
        XCTAssertTrue(app.buttons["Copy Passage"].exists)
        app.buttons["Copy Passage"].tap()
    }

    @MainActor
    func testReminderSaveCancelAndWeekdayValidation() throws {
        let app = launch()
        app.buttons["manage-plans"].tap()
        add("bundled:1", in: app)
        let reminder = app.buttons["manage-bundled:1"]
        XCTAssertTrue(reminder.waitForExistence(timeout: 5))
        reminder.tap()
        let toggle = app.switches["reminder-enabled"]
        reveal(toggle, in: app)
        toggle.switches.firstMatch.tap()
        app.buttons["Cancel"].tap()
        reminder.tap()
        reveal(toggle, in: app)
        XCTAssertEqual(toggle.value as? String, "0")
        toggle.switches.firstMatch.tap()
        XCTAssertEqual(toggle.value as? String, "1")
        for day in 1...7 {
            let weekday = app.switches["reminder-weekday-\(day)"]
            for _ in 0..<3 where !weekday.isHittable { app.swipeUp() }
            weekday.switches.firstMatch.tap()
        }
        XCTAssertFalse(app.buttons["save-plan"].isEnabled)
        app.switches["reminder-weekday-7"].switches.firstMatch.tap()
        app.buttons["save-plan"].tap()
        XCTAssertTrue(reminder.waitForExistence(timeout: 5))
        XCTAssertTrue(app.navigationBars["Plan Settings"].waitForNonExistence(timeout: 5))
        reminder.tap()
        reveal(toggle, in: app)
        XCTAssertEqual(toggle.value as? String, "1")
        XCTAssertEqual(app.switches["reminder-weekday-7"].value as? String, "1")
        app.buttons["Cancel"].tap()
    }

    @MainActor
    func testWarmRouteDismissesManagePlansAndFocusesSelectedReading() throws {
        let app = launch()
        app.buttons["manage-plans"].tap()
        add("bundled:1", in: app)
        add("bundled:2", in: app)
        let route = app.buttons["open-test-reading-route"]
        for _ in 0..<8 where !route.isHittable { app.swipeUp() }
        route.tap()
        XCTAssertTrue(app.buttons["manage-plans"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.staticTexts["Psalms and Proverbs"].isHittable)
        XCTAssertTrue(app.buttons["Read in YouVersion"].firstMatch.exists)
    }

    @MainActor
    func testColdRouteReturnsToReadingAndMissingRouteExplainsFailure() throws {
        let app = launch()
        app.buttons["manage-plans"].tap()
        add("bundled:1", in: app)
        add("bundled:2", in: app)
        app.terminate()
        app.launchArguments.removeAll { $0 == "--reset-test-state" }
        app.launchEnvironment["UITEST_READING_ROUTE"] = "bundled:2"
        app.launch()
        XCTAssertTrue(app.staticTexts["Psalms and Proverbs"].waitForExistence(timeout: 10))
        XCTAssertTrue(app.staticTexts["Psalms and Proverbs"].isHittable)
        XCTAssertTrue(app.buttons["Read in YouVersion"].firstMatch.exists)
        XCTAssertFalse(app.alerts.firstMatch.exists)
        app.terminate()
        app.launchEnvironment["UITEST_READING_ROUTE"] = "missing"
        app.launch()
        XCTAssertTrue(app.alerts["Reading Plan Error"].waitForExistence(timeout: 10))
        XCTAssertTrue(app.alerts.staticTexts["This plan is no longer selected or is unavailable. Open Manage Plans to check it."].exists)
    }

    @MainActor
    private func reveal(_ element: XCUIElement, in app: XCUIApplication) {
        for _ in 0..<7 where !element.isHittable { app.swipeUp() }
        XCTAssertTrue(element.isHittable)
    }

    @MainActor
    private func add(_ id: String, in app: XCUIApplication) {
        app.segmentedControls.buttons["Discover Plans"].tap()
        let all = app.buttons["all-plans"]
        if all.waitForExistence(timeout: 1) { all.tap() }
        let preview = app.buttons["preview-" + id]
        reveal(preview, in: app)
        preview.tap()
        let add = app.buttons["primary-" + id]
        reveal(add, in: app)
        add.tap()
        XCTAssertTrue(app.buttons["View"].waitForExistence(timeout: 5))
        app.buttons["View"].tap()
        XCTAssertTrue(app.buttons["manage-" + id].waitForExistence(timeout: 5))
    }

    @MainActor
    func testDiscoveryFiltersAndPreviewDoNotSelect() throws {
        let app = launch(fullCatalog: true)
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
        let app = launch()
        app.buttons["manage-plans"].tap()
        add("bundled:1", in: app)
        let manage = app.buttons["manage-bundled:1"]
        let pause = app.buttons["pause-plan"]
        for action in ["Undo", "resume-bundled:1"] {
            manage.tap()
            reveal(pause, in: app)
            pause.tap()
            XCTAssertTrue(app.buttons[action].waitForExistence(timeout: 5))
            app.buttons[action].tap()
            XCTAssertTrue(app.buttons["View"].waitForExistence(timeout: 5))
            app.buttons["View"].tap()
        }
        manage.tap()
        let remove = app.buttons["Remove from My Plans"]
        reveal(remove, in: app)
        remove.tap()
        app.alerts.buttons["Cancel"].tap()
        remove.tap()
        app.alerts.buttons["Remove"].tap()
        XCTAssertTrue(manage.waitForNonExistence(timeout: 5))
        XCTAssertFalse(app.buttons["resume-bundled:1"].exists)
    }
}
