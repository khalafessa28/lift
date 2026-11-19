import XCTest

/// Walks through the watch app with the demo plan (SPEC phase 2W): today's session, logging sets with the
/// rest timer, a record, extra and drop sets, the plate calculator and finishing. Saves a screenshot of each
/// screen, in the language given by `LIFT_UI_LANGUAGE` (en by default).
@MainActor
final class WatchFlowTests: XCTestCase {
    lazy var app = XCUIApplication()

    /// Starts the app with the demo plan and no Health session, in the language given by `LIFT_UI_LANGUAGE`.
    func launch() {
        continueAfterFailure = false
        let language = ProcessInfo.processInfo.environment["LIFT_UI_LANGUAGE"] ?? "en"
        app.launchArguments = ["-demo", "-noHealth", "-AppleLanguages", "(\(language))",
                               "-AppleLocale", language == "ar" ? "ar_SA" : "en_US"]
        app.launch()
    }

    func element(_ id: String) -> XCUIElement {
        app.descendants(matching: .any)[id].firstMatch
    }

    func shot(_ name: String) {
        let attachment = XCTAttachment(screenshot: app.screenshot())
        attachment.name = name
        attachment.lifetime = .keepAlways
        add(attachment)
    }

    func testLogAWorkout() {
        launch()
        let session = app.buttons["session-demo-A"].firstMatch
        XCTAssertTrue(session.waitForExistence(timeout: 20))
        shot("01-today")
        session.tap()
        let start = app.buttons["startWorkout"].firstMatch
        XCTAssertTrue(start.waitForExistence(timeout: 5))
        shot("02-session")
        start.tap()

        // Warm-up set → a short rest.
        let done = app.buttons["completeSet"].firstMatch
        XCTAssertTrue(done.waitForExistence(timeout: 5))
        shot("03-warmup-set")
        done.tap()
        let skip = app.buttons["skipRest"].firstMatch
        XCTAssertTrue(skip.waitForExistence(timeout: 5))
        shot("04-rest")
        app.buttons["restPlus"].firstMatch.tap()
        skip.tap()

        // Second warm-up, then the first working set (61 kg would beat nothing; the target is 60 × 11 → reps record).
        XCTAssertTrue(done.waitForExistence(timeout: 5))
        done.tap()
        skip.tap()
        XCTAssertTrue(done.waitForExistence(timeout: 5))
        shot("05-working-set")
        app.buttons["platesButton"].firstMatch.tap()
        XCTAssertTrue(element("platesTitle").waitForExistence(timeout: 5))
        shot("06-plates")
        app.buttons["closePlates"].firstMatch.tap()
        XCTAssertTrue(done.waitForExistence(timeout: 5))
        done.tap()
        XCTAssertTrue(element("recordBanner").waitForExistence(timeout: 5), "60 × 11 beats the best reps at 60 kg")
        shot("07-record")
        skip.tap()

        // Drop set straight after the next set.
        XCTAssertTrue(done.waitForExistence(timeout: 5))
        app.buttons["dropSet"].firstMatch.tap()
        XCTAssertTrue(done.waitForExistence(timeout: 5))
        shot("08-drop-set")
        done.tap()

        // Jump to the list and finish.
        app.buttons["allSets"].firstMatch.tap()
        XCTAssertTrue(app.buttons["finishFromList"].firstMatch.waitForExistence(timeout: 5))
        shot("09-all-sets")
        app.buttons["finishFromList"].firstMatch.tap()
        // System dialogs drop identifiers: find the button by its text.
        let language = ProcessInfo.processInfo.environment["LIFT_UI_LANGUAGE"] ?? "en"
        let confirm = app.buttons[language == "ar" ? "إنهاء الحصة" : "Finish workout"].firstMatch
        XCTAssertTrue(confirm.waitForExistence(timeout: 5))
        confirm.tap()
        XCTAssertTrue(element("loggedBadge").waitForExistence(timeout: 10))
        shot("10-logged")
    }
}
