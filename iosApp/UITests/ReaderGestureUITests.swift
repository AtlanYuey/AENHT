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
    func testTopSideways() { checkTop(["--fixture-sideways-rtl"], name: "sideways") }
    func testTopPaged() { checkTop(["--fixture-single"], name: "paged") }
    func testTopOff() { checkTop(["--fixture-strip", "--fixture-no-top-tap"], name: "turned off", on: false) }

    func testDoublePageSlide() { checkEnlargedMoves([], name: "double page, slide") }
    func testDoublePageSweep() { checkEnlargedMoves(["--fixture-sweep"], name: "double page, swipe fade") }
    func testSinglePageSlide() { checkEnlargedMoves(["--fixture-single"], name: "single page, slide") }
    func testStrip() { checkEnlargedMoves(["--fixture-strip"], name: "continuous") }
    func testSideways() { checkEnlargedMoves(["--fixture-sideways"], name: "sideways") }
    func testSidewaysRtl() { checkEnlargedMoves(["--fixture-sideways-rtl"], name: "sideways, from the right") }

    /// The strip that goes sideways: opened on its page, a drag towards the start brings the next pages.
    private func checkSideways(_ argument: String, name: String, rightToLeft: Bool) {
        let app = open([argument, "--fixture-clock"])
        let middle = app.windows.firstMatch.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5))
        func shown() -> Int {
            for page in 1...12 where app.navigationBars.staticTexts["\(page) / 12"].exists { return page }
            return 0
        }
        XCTAssertEqual(shown(), 3, "\(name): opened on page 3")
        let before = metrics(app)
        save("sideways-\(name)-open")
        print("[sideways] \(name) opened: \(app.staticTexts["reader-metrics"].label)")
        XCTAssertGreaterThan(before["x"] ?? 0, 100, "\(name): not on its page")
        XCTAssertLessThan(before["maxY"] ?? 99, 2, "\(name): a page isn't whole on the screen")
        for _ in 1...2 { drag(app, from: CGVector(dx: rightToLeft ? 0.2 : 0.8, dy: 0.5), to: CGVector(dx: rightToLeft ? 0.8 : 0.2, dy: 0.5)) }
        let after = metrics(app)
        save("sideways-\(name)-moved")
        print("[sideways] \(name) moved: \(app.staticTexts["reader-metrics"].label)")
        XCTAssertGreaterThan((after["x"] ?? 0) - (before["x"] ?? 0), 400, "\(name): the drag didn't bring the next pages")
        XCTAssertTrue(app.staticTexts.matching(NSPredicate(format: "label MATCHES %@", "[0-9]{1,2}:[0-9]{2}.*")).firstMatch.exists, "\(name): no clock")
        middle.tap()
        sleep(2)
        XCTAssertGreaterThan(shown(), 3, "\(name): the page number stayed")
        XCUIDevice.shared.orientation = .portrait
        sleep(3)
        save("sideways-\(name)-upright")
        print("[sideways] \(name) upright: \(app.staticTexts["reader-metrics"].label)")
        XCUIDevice.shared.orientation = .landscapeLeft
        sleep(3)
        print("[sideways] \(name) turned back: \(app.staticTexts["reader-metrics"].label)")
        XCTAssertEqual(metrics(app)["x"] ?? 0, after["x"] ?? 0, accuracy: 8, "\(name): the strip moved when the screen turned")
    }

    func testSidewaysPages() { checkSideways("--fixture-sideways", name: "ltr", rightToLeft: false) }
    func testSidewaysPagesRtl() { checkSideways("--fixture-sideways-rtl", name: "rtl", rightToLeft: true) }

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

    /// The controls hidden: no status bar, nothing over the top of the page, and the page where it was.
    private func checkBareTop(_ arguments: [String], name: String) {
        let app = open(["--fixture-tabs"] + arguments)
        let middle = app.windows.firstMatch.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5))
        func look(_ when: String) -> (values: [String: Double], shade: Double) {
            let values = metrics(app)
            let shot = XCUIScreen.main.screenshot()
            try? FileManager.default.createDirectory(atPath: "/tmp/aenht-shots", withIntermediateDirectories: true)
            try? shot.pngRepresentation.write(to: URL(fileURLWithPath: "/tmp/aenht-shots/\(name)-\(when).png"))
            // The page is one color there: how far its very top is from the part under it.
            let size = shot.image.size
            let edge = color(shot.image, CGPoint(x: size.width * 0.3, y: 4))
            let page = color(shot.image, CGPoint(x: size.width * 0.3, y: 66))
            let shade = zip(edge, page).map { abs($0 - $1) }.max() ?? 1
            print("[top] \(name) \(when): bar=\(values["bar"] ?? -1) edges=\(values["edges"] ?? -1) y=\(values["y"] ?? -1) shade=\(shade) \(edge) \(page) \(size)")
            return (values, shade)
        }
        let shown = look("shown")
        XCTAssertEqual(shown.values["bar"], 1, "\(name): the status bar isn't there with the controls")
        middle.tap()
        sleep(2)
        let hidden = look("hidden")
        XCTAssertEqual(hidden.values["bar"], 0, "\(name): the status bar stays")
        XCTAssertLessThan(hidden.shade, 0.04, "\(name): the top of the page is covered")
        XCTAssertEqual(hidden.values["y"] ?? 0, shown.values["y"] ?? 0, accuracy: 1, "\(name): the page moved")
        middle.tap()
        sleep(2)
        XCTAssertEqual(look("again").values["bar"], 1, "\(name): the status bar doesn't come back with the controls")
        middle.tap()
        sleep(2)
        app.windows.firstMatch.coordinate(withNormalizedOffset: CGVector(dx: 0.001, dy: 0.5))
            .press(forDuration: 0.05, thenDragTo: app.windows.firstMatch.coordinate(withNormalizedOffset: CGVector(dx: 0.8, dy: 0.5)))
        sleep(2)
        XCTAssertTrue(app.buttons["fixture-page-3"].isHittable, "\(name): the reader didn't close")
        XCTAssertEqual(look("closed").values["bar"], 1, "\(name): the status bar doesn't come back after the reader")
    }

    private func color(_ image: UIImage, _ point: CGPoint) -> [Double] {
        var pixel = [UInt8](repeating: 0, count: 4)
        pixel.withUnsafeMutableBytes { bytes in
            guard let context = CGContext(data: bytes.baseAddress, width: 1, height: 1, bitsPerComponent: 8, bytesPerRow: 4,
                                          space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)
            else { return }
            UIGraphicsPushContext(context)
            context.translateBy(x: 0, y: 1)
            context.scaleBy(x: 1, y: -1)
            image.draw(at: CGPoint(x: -point.x, y: -point.y))
            UIGraphicsPopContext()
        }
        return pixel.prefix(3).map { Double($0) / 255 }
    }

    func testBarePaged() { checkBareTop([], name: "paged") }
    func testBareStrip() { checkBareTop(["--fixture-strip"], name: "strip") }
    func testBareSideways() { checkBareTop(["--fixture-sideways"], name: "sideways") }

    /// Every other way the controls hide or the screen changes under them.
    func testBareAfterOtherThings() {
        let app = open(["--fixture-tabs", "--fixture-strip"])
        func check(_ when: String) {
            sleep(2)
            let values = metrics(app)
            print("[top] \(when): bar=\(values["bar"] ?? -1) edges=\(values["edges"] ?? -1)")
            XCTAssertEqual(values["bar"], 0, "The status bar shows \(when)")
        }
        drag(app, from: CGVector(dx: 0.5, dy: 0.7), to: CGVector(dx: 0.5, dy: 0.45))
        check("after a drag")
        leaveAndReturn(app)
        check("after another app")
        XCUIDevice.shared.orientation = .portrait
        check("upright")
        XCUIDevice.shared.orientation = .landscapeLeft
        check("turned back")
        leaveAndReturn(app)
        check("after another app again")
    }

    private func save(_ name: String) {
        try? FileManager.default.createDirectory(atPath: "/tmp/aenht-shots", withIntermediateDirectories: true)
        try? XCUIScreen.main.screenshot().pngRepresentation.write(to: URL(fileURLWithPath: "/tmp/aenht-shots/\(name).png"))
    }

    /// With a light theme, the time and battery are white over the reader (1: light), and the page's own again once it's closed.
    func testStatusBarText() {
        for mode in ["sideways", "strip", "paged"] {
            let app = open(mode == "paged" ? [] : ["--fixture-\(mode)"])
            let middle = app.windows.firstMatch.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5))
            func look(_ when: String, style: Double) {
                save("bar-\(mode)-\(when)")
                print("[bar] \(mode) \(when): \(app.staticTexts["reader-metrics"].label)")
                XCTAssertEqual(metrics(app)["style"], style, "\(mode), \(when): the status bar's style")
            }
            look("1open", style: 1)
            sleep(6)
            look("2later", style: 1)
            middle.tap()
            sleep(3)
            middle.tap()
            sleep(2)
            look("3shown", style: 1)
            app.navigationBars.buttons.firstMatch.tap()
            XCTAssertTrue(app.buttons["fixture-page-3"].waitForExistence(timeout: 10))
            sleep(2)
            look("4closed", style: 0)
            app.terminate()
        }
    }

    /// Opened from the right column of the Me tab (Downloads), the reader takes the whole screen; closed, the columns are back.
    func testReaderFromMe() {
        let app = open(["--fixture-me", "--fixture-strip"])
        save("me-open")
        let values = metrics(app)
        print("[me] open: \(app.staticTexts["reader-metrics"].label)")
        XCTAssertEqual(values["left"] ?? -1, 0, accuracy: 1, "The Me page is still beside the reader")
        XCTAssertEqual(values["right"] ?? -1, 0, accuracy: 1, "The reader doesn't reach the right side")
        app.windows.firstMatch.coordinate(withNormalizedOffset: CGVector(dx: 0.001, dy: 0.5))
            .press(forDuration: 0.05, thenDragTo: app.windows.firstMatch.coordinate(withNormalizedOffset: CGVector(dx: 0.8, dy: 0.5)))
        sleep(2)
        save("me-closed")
        let thumb = app.buttons["fixture-page-3"]
        XCTAssertTrue(thumb.isHittable, "The reader didn't close")
        XCTAssertGreaterThan(thumb.frame.minX, 300, "The Me page isn't beside the list again")
    }

    /// Pictures of an even gray made of dots, in both ways of reading (looked at afterwards).
    func testScreentone() {
        for (name, arguments) in [("strip", ["--fixture-strip"]), ("paged", ["--fixture-single"])] {
            let app = open(["--fixture-tone"] + arguments)
            app.windows.firstMatch.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).tap()
            sleep(2)
            save("tone-\(name)-1")
            if name == "strip" {
                drag(app, from: CGVector(dx: 0.5, dy: 0.8), to: CGVector(dx: 0.5, dy: 0.303))
                sleep(1)
            } else {
                app.windows.firstMatch.coordinate(withNormalizedOffset: CGVector(dx: 0.97, dy: 0.5)).tap()
                sleep(2)
            }
            save("tone-\(name)-2")
            print("[tone] \(name): \(app.staticTexts["reader-metrics"].label)")
            app.terminate()
        }
    }

    /// How long the main thread is busy while a long list scrolls.
    /// A card opens its gallery and takes it back, and has its menu.
    func testCards() {
        for style in ["waterfall", "grid", "compact", "list"] {
            let app = XCUIApplication()
            app.launchArguments = ["--reader-fixture", "--fixture-list", "--fixture-notes", "--fixture-style=\(style)"]
            app.launch()
            XCTAssertTrue(app.buttons["busy-start"].waitForExistence(timeout: 30))
            let card = app.collectionViews.firstMatch.descendants(matching: .any)
                .matching(NSPredicate(format: "label CONTAINS %@", "Gallery number 2 ")).firstMatch
            XCTAssertTrue(card.waitForExistence(timeout: 10), style)
            sleep(3)
            save("card-\(style)")
            if style == "grid" {
                // The note under a card has its place: it isn't under the next row's covers.
                let other = app.collectionViews.firstMatch.descendants(matching: .any)
                    .matching(NSPredicate(format: "label CONTAINS %@", "Gallery number 1 ")).firstMatch
                XCTAssertGreaterThan(card.frame.height, other.frame.height + 10, "the grid leaves no room for the note")
            }
            card.press(forDuration: 1.2)
            XCTAssertTrue(app.buttons["Copy Link"].waitForExistence(timeout: 5), "\(style): the menu")
            sleep(1)
            save("card-\(style)-menu")
            app.coordinate(withNormalizedOffset: CGVector(dx: 0.02, dy: 0.98)).tap()
            sleep(2)
            card.tap()
            sleep(3)
            save("card-\(style)-open")
            XCTAssertFalse(card.isHittable, "\(style): the gallery is over the list")
            app.navigationBars.buttons.element(boundBy: 0).tap()
            sleep(2)
            save("card-\(style)-back")
            XCTAssertTrue(card.isHittable, "\(style): the list is back")
            app.terminate()
        }
    }

    /// Downloads that wait for the image limit, and ones with a newer version, say so above the list.
    func testDownloadNotices() {
        let app = XCUIApplication()
        app.launchArguments = ["--reader-fixture", "--fixture-downloads"]
        app.launch()
        XCTAssertTrue(app.buttons["Resume All"].waitForExistence(timeout: 30))
        XCTAssertTrue(app.buttons["Update All"].exists)
        XCTAssertTrue(app.staticTexts["Newer versions available: 1"].exists)
        sleep(2)
        save("downloads")
        XCUIDevice.shared.orientation = .portrait
        sleep(3)
        save("downloads-upright")
        XCUIDevice.shared.orientation = .landscapeLeft
        app.terminate()
    }

    /// Back from a gallery opened from the search's results, the results are where they were.
    func testSearchStays() {
        let app = XCUIApplication()
        app.launchArguments = ["--reader-fixture", "--fixture-list", "--fixture-search"]
        app.launch()
        XCTAssertTrue(app.buttons["busy-start"].waitForExistence(timeout: 30))
        sleep(3)
        save("search-before")
        app.navigationBars.buttons["Search"].firstMatch.tap()
        save("search-opening")
        let field = app.textFields.firstMatch
        XCTAssertTrue(field.waitForExistence(timeout: 5))
        sleep(1)
        save("search-open")
        field.typeText("glasses\n")
        XCTAssertTrue(app.staticTexts["240 results"].waitForExistence(timeout: 10))
        sleep(2)
        XCTAssertEqual(app.keyboards.count, 0, "the keyboard is away")
        app.swipeUp()
        sleep(2)
        save("search-results")
        let before = found(app)
        XCTAssertFalse(before.isEmpty)
        app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.45)).tap()
        sleep(3)
        save("search-gallery")
        XCTAssertFalse(field.exists && field.isHittable, "the gallery is over the search")
        app.navigationBars.buttons.element(boundBy: 0).tap()
        sleep(3)
        save("search-back")
        XCTAssertTrue(field.isHittable, "the search is back")
        XCTAssertEqual(field.value as? String, "glasses")
        XCTAssertEqual(app.keyboards.count, 0, "the keyboard stays away")
        // (The gallery that was opened reads out differently.)
        let changed = Set(found(app)).symmetricDifference(before).compactMap { label in label.range(of: "number \\d+", options: .regularExpression).map { range in String(label[range]) } }
        XCTAssertLessThanOrEqual(Set(changed).count, 1, "the results are where they were: \(changed)")
    }

    /// The results on screen and where.
    private func found(_ app: XCUIApplication) -> [String] {
        let screen = app.windows.firstMatch.frame
        return app.descendants(matching: .any).matching(NSPredicate(format: "label CONTAINS %@", "Found number"))
            .allElementsBoundByIndex.map { ($0.label, $0.frame) }
            .filter { screen.contains(CGPoint(x: $0.1.midX, y: $0.1.midY)) }
            .map { "\($0.0.prefix(20)) \(Int($0.1.midX.rounded())) \(Int($0.1.midY.rounded()))" }.sorted()
    }

    /// Home's bar: the random gallery at the top of the page; once the feed's header is under the bar, its buttons.
    func testHomeBar() {
        let app = XCUIApplication()
        app.launchArguments = ["--reader-fixture", "--fixture-home"]
        app.launch()
        let random = app.buttons["Random Gallery"].firstMatch
        XCTAssertTrue(random.waitForExistence(timeout: 30))
        sleep(4)
        save("home-top")
        let screen = app.windows.firstMatch.frame
        /// A button in the bar.
        func bar(_ label: String) -> XCUIElement? {
            app.buttons.matching(NSPredicate(format: "label == %@", label)).allElementsBoundByIndex
                .first { $0.frame.midY < 90 && screen.contains($0.frame) && $0.isHittable }
        }
        XCTAssertNil(bar("Search"), "the feed's buttons are still in its header")
        app.swipeUp()
        sleep(2)
        save("home-docked")
        XCTAssertNotNil(bar("Search"))
        XCTAssertNotNil(bar("Sort"))
        XCTAssertNil(bar("Random Gallery"))
        for (label, choice) in [("Language", "Japanese"), ("Sort", "All-Time Popular")] {
            guard let button = bar(label) else { XCTFail("\(label) can't be tapped"); continue }
            button.tap()
            sleep(2)
            save("home-menu-\(label)")
            XCTAssertTrue(app.buttons[choice].exists, "\(label): the menu")
            app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.95)).tap()
            sleep(2)
        }
        save("home-menus-closed")
        bar("Search")?.tap()
        XCTAssertTrue(app.textFields.firstMatch.waitForExistence(timeout: 5), "the search opens")
        app.buttons["Cancel"].firstMatch.tap()
        sleep(2)
        // (From below the bar: at the very top a swipe moves the app's window.)
        for _ in 0..<2 {
            app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.3))
                .press(forDuration: 0.05, thenDragTo: app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.9)))
            sleep(1)
        }
        sleep(2)
        save("home-top-again")
        XCTAssertNotNil(bar("Random Gallery"))
        XCTAssertNil(bar("Search"))
    }

    func testListScrolls() {
        let app = XCUIApplication()
        app.launchArguments = ["--reader-fixture", "--fixture-list"]
        app.launch()
        XCTAssertTrue(app.buttons["busy-start"].waitForExistence(timeout: 30))
        sleep(4)
        let list = app.collectionViews.firstMatch
        for round in 1...2 {
            app.buttons["busy-start"].tap()
            for _ in 0..<5 { list.swipeUp(velocity: .default) }
            sleep(1)
            app.buttons["busy-read"].tap()
            print("[list] down \(round): \(app.staticTexts["reader-metrics"].label)")
            app.buttons["busy-start"].tap()
            for _ in 0..<3 { list.swipeDown(velocity: .default) }
            sleep(1)
            app.buttons["busy-read"].tap()
            print("[list] up \(round): \(app.staticTexts["reader-metrics"].label)")
        }
        save("list")
    }
}
