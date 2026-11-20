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

/// The Health session (SPEC phase 2W #4): permission, live metrics and the workout saved to Health.
@MainActor
final class WatchHealthTests: XCTestCase {
    lazy var app = XCUIApplication()

    func shot(_ name: String) {
        let attachment = XCTAttachment(screenshot: app.screenshot())
        attachment.name = name
        attachment.lifetime = .keepAlways
        add(attachment)
    }

    /// Taps through the Health permission sheet (shown by the system, not by Lift): Review, turn every type
    /// on, then allow. Each step is logged as an attachment.
    func allowHealth() {
        let system = XCUIApplication(bundleIdentifier: "com.apple.Carousel")
        guard system.buttons["UIA.Health.WatchAuthSheet.ReviewButton"].waitForExistence(timeout: 10) else { return }
        var swipes = 0
        var pickedRange = false
        for step in 0..<24 {
            let tree = XCTAttachment(string: system.debugDescription)
            tree.name = "health-step-\(step)"
            tree.lifetime = .keepAlways
            add(tree)
            shot("health-step-\(step)")
            let review = system.buttons["UIA.Health.WatchAuthSheet.ReviewButton"]
            if review.exists && review.isHittable { review.tap(); swipes = 0; sleep(1); continue }
            let allOn = system.buttons.matching(NSPredicate(format: "label CONTAINS[c] 'Turn On All' OR identifier CONTAINS[c] 'TurnOnAll' OR identifier CONTAINS[c] 'AllCategories'")).firstMatch
            if allOn.exists && allOn.isHittable { allOn.tap(); sleep(1); continue }
            let off = system.switches.matching(NSPredicate(format: "value == '0'")).firstMatch
            if off.exists && off.isHittable { off.tap(); sleep(1); continue }
            // How much past data to share: the smallest choice, once.
            let range = system.cells.matching(NSPredicate(format: "label BEGINSWITH 'Past 30 Days'")).firstMatch
            if !pickedRange && range.exists && range.isHittable { range.tap(); pickedRange = true; sleep(1); continue }
            let configure = system.cells.matching(NSPredicate(format: "identifier BEGINSWITH 'UIA.Health.WatchAuthSheet' AND identifier ENDSWITH '.Button'")).firstMatch
            if configure.exists && configure.isHittable { configure.tap(); swipes = 0; sleep(1); continue }
            let next = system.buttons.matching(NSPredicate(format: "label IN {'Allow', 'Next', 'Done', 'Continue'} OR identifier CONTAINS[c] 'Allow' OR identifier CONTAINS[c] 'Next' OR identifier CONTAINS[c] 'Done'")).firstMatch
            if next.exists && next.isHittable { next.tap(); swipes = 0; sleep(1); continue }
            if swipes < 4 {
                system.swipeUp()
                swipes += 1
                sleep(1)
                continue
            }
            return
        }
    }

    func testWorkoutIsSavedToHealth() {
        continueAfterFailure = false
        app.launchArguments = ["-demo", "-AppleLanguages", "(en)", "-AppleLocale", "en_US"]
        app.launch()
        let session = app.buttons["session-demo-A"].firstMatch
        XCTAssertTrue(session.waitForExistence(timeout: 20))
        session.tap()
        app.buttons["startWorkout"].firstMatch.tap()
        sleep(3)
        shot("h1-after-start")
        allowHealth()
        let done = app.buttons["completeSet"].firstMatch
        XCTAssertTrue(done.waitForExistence(timeout: 10))
        // Live metrics need a moment of collected data.
        sleep(8)
        app.swipeDown()
        sleep(1)
        let metrics = XCTAttachment(string: app.debugDescription)
        metrics.name = "h2-tree"
        metrics.lifetime = .keepAlways
        add(metrics)
        shot("h2-live-metrics")
        done.tap()
        app.buttons["allSets"].firstMatch.tap()
        app.buttons["finishFromList"].firstMatch.tap()
        let confirm = app.buttons["Finish workout"].firstMatch
        XCTAssertTrue(confirm.waitForExistence(timeout: 5))
        confirm.tap()
        XCTAssertTrue(app.descendants(matching: .any)["loggedBadge"].firstMatch.waitForExistence(timeout: 15))
        XCTAssertTrue(app.descendants(matching: .any)["savedToHealth"].firstMatch.waitForExistence(timeout: 5),
                      "the Health session saved the workout")
        shot("h3-saved")
    }
}

/// Phone ↔ watch (SPEC phase 2W #1, #5). Needs the iPhone app running with `-demo` on the paired phone;
/// skipped unless `LIFT_PAIRED_TEST=1`.
@MainActor
final class WatchPairedTests: XCTestCase {
    lazy var app = XCUIApplication()

    func shot(_ name: String) {
        let attachment = XCTAttachment(screenshot: app.screenshot())
        attachment.name = name
        attachment.lifetime = .keepAlways
        add(attachment)
    }

    func testPlanArrivesAndWorkoutGoesBack() throws {
        try XCTSkipUnless(ProcessInfo.processInfo.environment["LIFT_PAIRED_TEST"] == "1", "needs the paired iPhone")
        continueAfterFailure = false
        app.launchArguments = ["-noHealth", "-AppleLanguages", "(en)", "-AppleLocale", "en_US"]
        app.launch()
        // Today's session from the phone's demo plan.
        let session = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH 'session-'")).firstMatch
        XCTAssertTrue(session.waitForExistence(timeout: 90), "the phone's plan reached the watch")
        shot("p1-from-phone")
        session.tap()
        let start = app.buttons["startWorkout"].firstMatch
        XCTAssertTrue(start.waitForExistence(timeout: 5))
        shot("p2-session-from-phone")
        start.tap()
        let done = app.buttons["completeSet"].firstMatch
        XCTAssertTrue(done.waitForExistence(timeout: 5))
        done.tap()
        app.buttons["allSets"].firstMatch.tap()
        app.buttons["finishFromList"].firstMatch.tap()
        let confirm = app.buttons["Finish workout"].firstMatch
        XCTAssertTrue(confirm.waitForExistence(timeout: 5))
        confirm.tap()
        XCTAssertTrue(app.descendants(matching: .any)["loggedBadge"].firstMatch.waitForExistence(timeout: 15))
        shot("p3-finished-on-watch")
        // Give the system time to hand the workout to the phone.
        sleep(20)
    }
}
