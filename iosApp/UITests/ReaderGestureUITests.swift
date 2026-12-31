import XCTest

/// The reader's one-finger moves on an enlarged page, on an iPad simulator,
/// with the real reader on local pictures (ReaderFixture).
@MainActor
final class ReaderGestureUITests: XCTestCase {
    override func setUp() {
        continueAfterFailure = true
        XCUIDevice.shared.orientation = .landscapeLeft
    }

    private func open(_ arguments: [String]) -> XCUIApplication {
        let app = XCUIApplication()
        app.launchArguments = ["--reader-fixture"] + arguments
        app.launch()
        let thumb = app.buttons["fixture-page-3"]
        XCTAssertTrue(thumb.waitForExistence(timeout: 20))
        thumb.tap()
        XCTAssertTrue(app.staticTexts["reader-metrics"].waitForExistence(timeout: 10))
        sleep(2)
        return app
    }

    private func metrics(_ app: XCUIApplication) -> [String: Double] {
        let label = app.staticTexts["reader-metrics"].label
        var values: [String: Double] = [:]
        for part in label.split(separator: " ") {
            let pair = part.split(separator: "=")
            if pair.count == 2, let value = Double(pair[1]) { values[String(pair[0])] = value }
        }
        return values
    }

    private func drag(_ app: XCUIApplication, from: CGVector, to: CGVector) {
        let window = app.windows.firstMatch
        let start = window.coordinate(withNormalizedOffset: from)
        let end = window.coordinate(withNormalizedOffset: to)
        start.press(forDuration: 0.05, thenDragTo: end, withVelocity: .slow, thenHoldForDuration: 0.3)
        sleep(1)
    }

    /// Pinches the page bigger, then drags one finger sideways, down and diagonally.
    private func checkEnlargedMoves(_ arguments: [String], name: String) {
        let app = open(arguments)
        print("[\(name)] opened: \(app.staticTexts["reader-metrics"].label)")
        app.windows.firstMatch.pinch(withScale: 2.6, velocity: 1.2)
        sleep(2)
        let zoomed = metrics(app)
        print("[\(name)] pinched: \(app.staticTexts["reader-metrics"].label)")
        XCTAssertGreaterThan(max(zoomed["scale"] ?? 0, (zoomed["maxX"] ?? 0) > 1 ? 2 : 0), 1.05, "\(name): the page wasn't enlarged")

        let goLeft = (zoomed["x"] ?? 0) > (zoomed["maxX"] ?? 0) / 2
        drag(app, from: CGVector(dx: goLeft ? 0.35 : 0.65, dy: 0.5), to: CGVector(dx: goLeft ? 0.65 : 0.35, dy: 0.5))
        let sideways = metrics(app)
        print("[\(name)] after a sideways drag: \(app.staticTexts["reader-metrics"].label)")
        XCTAssertGreaterThan(abs((sideways["x"] ?? 0) - (zoomed["x"] ?? 0)), 40, "\(name): a sideways drag didn't move the page")

        let goUp = (sideways["y"] ?? 0) > (sideways["maxY"] ?? 0) / 2
        drag(app, from: CGVector(dx: 0.5, dy: goUp ? 0.35 : 0.65), to: CGVector(dx: 0.5, dy: goUp ? 0.65 : 0.35))
        let down = metrics(app)
        print("[\(name)] after a vertical drag: \(app.staticTexts["reader-metrics"].label)")
        XCTAssertGreaterThan(abs((down["y"] ?? 0) - (sideways["y"] ?? 0)), 40, "\(name): a vertical drag didn't move the page")

        drag(app, from: CGVector(dx: 0.4, dy: 0.4), to: CGVector(dx: 0.6, dy: 0.6))
        print("[\(name)] after a diagonal drag: \(app.staticTexts["reader-metrics"].label)")
        XCTAssertTrue(app.staticTexts["reader-metrics"].exists, "\(name): the reader closed")
    }

    // MARK: The top: a tap on the status bar does nothing, a double tap on the title goes to the first page.

    private func tapStatusBar(_ app: XCUIApplication) {
        app.windows.firstMatch.coordinate(withNormalizedOffset: CGVector(dx: 0.3, dy: 0)).withOffset(CGVector(dx: 0, dy: 6)).tap()
        sleep(2)
    }

    private func checkTop(_ arguments: [String], name: String, on: Bool = true) {
        let app = open(arguments)
        XCTAssertTrue(app.staticTexts["3 / 12"].waitForExistence(timeout: 5), "\(name): opened on page 3")
        tapStatusBar(app)
        tapStatusBar(app)
        print("[top] \(name) after status bar taps: \(app.staticTexts["reader-metrics"].label)")
        // The controls may have hidden on their timer meanwhile: a tap in the middle shows them.
        if !app.staticTexts["3 / 12"].exists {
            app.windows.firstMatch.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).tap()
            sleep(2)
        }
        XCTAssertTrue(app.staticTexts["3 / 12"].exists, "\(name): a tap on the status bar moved the pages")
        if !app.staticTexts["3 / 12"].exists {
            app.windows.firstMatch.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).tap()
            sleep(1)
        }
        // The title's page number (the bottom bar shows it too).
        app.navigationBars.staticTexts["3 / 12"].firstMatch.doubleTap()
        sleep(2)
        print("[top] \(name) after a title double tap: \(app.staticTexts["reader-metrics"].label)")
        if on {
            XCTAssertTrue(app.staticTexts["1 / 12"].waitForExistence(timeout: 5), "\(name): a double tap on the title didn't go to the first page")
        } else {
            XCTAssertTrue(app.staticTexts["3 / 12"].exists, "\(name): turned off, a double tap on the title still moved")
        }
        XCTAssertTrue(app.staticTexts["reader-metrics"].exists, "\(name): the reader closed")
    }

    func testTopStrip() { checkTop(["--fixture-strip"], name: "continuous") }
    func testTopPaged() { checkTop(["--fixture-single"], name: "paged") }
    func testTopOff() { checkTop(["--fixture-strip", "--fixture-no-top-tap"], name: "turned off", on: false) }

    func testDoublePageSlide() { checkEnlargedMoves([], name: "double page, slide") }
    func testDoublePageSweep() { checkEnlargedMoves(["--fixture-sweep"], name: "double page, swipe fade") }
    func testSinglePageSlide() { checkEnlargedMoves(["--fixture-single"], name: "single page, slide") }
    func testStrip() { checkEnlargedMoves(["--fixture-strip"], name: "continuous") }

    // MARK: Away and back: the reader is as it was left.

    private func leaveAndReturn(_ app: XCUIApplication) {
        XCUIDevice.shared.press(.home)
        sleep(5)
        app.activate()
        XCTAssertTrue(app.wait(for: .runningForeground, timeout: 10))
        sleep(3)
    }

    func testAwayStrip() {
        let app = open(["--fixture-strip"])
        drag(app, from: CGVector(dx: 0.5, dy: 0.7), to: CGVector(dx: 0.5, dy: 0.35))
        let before = metrics(app)["y"] ?? 0
        print("[away] strip before: \(app.staticTexts["reader-metrics"].label)")
        for round in 1...2 {
            leaveAndReturn(app)
            print("[away] strip back \(round): \(app.staticTexts["reader-metrics"].label)")
            XCTAssertEqual(metrics(app)["y"] ?? 0, before, accuracy: 3, "The strip moved while the app was away")
        }
        XCUIDevice.shared.orientation = .portrait
        sleep(3)
        print("[away] strip upright: \(app.staticTexts["reader-metrics"].label)")
        XCUIDevice.shared.orientation = .landscapeLeft
        sleep(3)
        print("[away] strip turned back: \(app.staticTexts["reader-metrics"].label)")
        XCTAssertEqual(metrics(app)["y"] ?? 0, before, accuracy: 6, "The strip moved when the screen turned")
    }

    func testAwayEnlargedPage() {
        let app = open(["--fixture-single"])
        app.windows.firstMatch.pinch(withScale: 2.6, velocity: 1.2)
        sleep(2)
        drag(app, from: CGVector(dx: 0.5, dy: 0.65), to: CGVector(dx: 0.5, dy: 0.5))
        let before = metrics(app)
        print("[away] page before: \(app.staticTexts["reader-metrics"].label)")
        leaveAndReturn(app)
        // What the page is now: a small move reports it.
        drag(app, from: CGVector(dx: 0.5, dy: 0.5), to: CGVector(dx: 0.5, dy: 0.52))
        print("[away] page back: \(app.staticTexts["reader-metrics"].label)")
        XCTAssertEqual(metrics(app)["scale"] ?? 0, before["scale"] ?? -1, accuracy: 0.02, "The page wasn't as big as before")
        XCTAssertEqual(metrics(app)["y"] ?? 0, before["y"] ?? -1, accuracy: 60, "The page moved while the app was away")
    }

    func testAwayAutoButton() {
        let app = open(["--fixture-strip", "--fixture-auto"])
        let screen = app.windows.firstMatch.frame
        func check(_ when: String) {
            let button = app.descendants(matching: .any).matching(NSPredicate(format: "label IN {'Auto Scroll', 'Pause Auto Scroll'}")).firstMatch
            guard button.waitForExistence(timeout: 5) else { return XCTFail("No Auto Scroll button \(when)") }
            let frame = button.frame
            print("[away] auto button \(when): \(frame)")
            XCTAssertGreaterThan(frame.midX, screen.width * 0.6, "The button left its side \(when)")
            XCTAssertGreaterThan(frame.midY, screen.height * 0.8, "The button left the bottom \(when)")
        }
        check("at first")
        for round in 1...2 {
            leaveAndReturn(app)
            check("back \(round)")
            app.descendants(matching: .any).matching(NSPredicate(format: "label IN {'Auto Scroll', 'Pause Auto Scroll'}")).firstMatch.tap()
            for look in 1...4 { check("tapped \(round).\(look)") }
        }
    }

    /// Leaves with the swipe from the bottom edge, over the strip.
    func testAwayBySwipe() {
        let app = open(["--fixture-strip"])
        drag(app, from: CGVector(dx: 0.5, dy: 0.7), to: CGVector(dx: 0.5, dy: 0.35))
        let before = metrics(app)["y"] ?? 0
        print("[away] swipe before: \(app.staticTexts["reader-metrics"].label)")
        let window = app.windows.firstMatch
        for (round, velocity) in [XCUIGestureVelocity.slow, .default, .fast].enumerated() {
            window.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.999))
                .press(forDuration: 0.02, thenDragTo: window.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.35)),
                       withVelocity: velocity, thenHoldForDuration: 0)
            sleep(3)
            print("[away] swipe \(round): app state \(app.state.rawValue)")
            app.activate()
            sleep(3)
            print("[away] swipe back \(round): \(app.staticTexts["reader-metrics"].label)")
            XCTAssertEqual(metrics(app)["y"] ?? 0, before, accuracy: 3, "The swipe to leave moved the strip")
        }
    }

    /// The controls shown and hidden while the screen turns.
    func testTurningWithAutoButton() {
        let app = open(["--fixture-strip", "--fixture-auto"])
        func look(_ when: String) {
            for _ in 1...3 {
                let button = app.descendants(matching: .any).matching(NSPredicate(format: "label IN {'Auto Scroll', 'Pause Auto Scroll'}")).firstMatch
                guard button.exists else { return XCTFail("No Auto Scroll button \(when)") }
                let screen = app.windows.firstMatch.frame
                let frame = button.frame
                print("[away] turning, \(when): \(frame) in \(screen.size)")
                XCTAssertGreaterThan(frame.midX, screen.width * 0.55, "The button left its side \(when)")
                XCTAssertGreaterThan(frame.midY, screen.height * 0.8, "The button left the bottom \(when)")
            }
        }
        look("at first")
        for orientation in [UIDeviceOrientation.portrait, .landscapeLeft, .portrait, .landscapeLeft] {
            XCUIDevice.shared.orientation = orientation
            look("just turned")
            sleep(1)
            for _ in 1...2 {
                app.windows.firstMatch.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).tap()
                look("controls switched")
            }
        }
    }
}
