import UIKit
import SwiftUI
import XCTest

@MainActor
final class ReaderScrollTests: XCTestCase {
    func testSwiftUIAnchorConnectsToTheActualScrollView() async throws {
        let driver = ReaderScrollDriver()
        let window = UIWindow(frame: CGRect(x: 0, y: 0, width: 400, height: 800))
        let host = UIHostingController(rootView:
            ScrollView {
                Color.clear.frame(height: 2000)
                    .background(ReaderPageAnchor(index: 0, driver: driver))
            }.ignoresSafeArea()
        )
        window.rootViewController = host
        window.makeKeyAndVisible()
        defer { driver.disconnect(); window.isHidden = true }
        func find<T: UIView>(_ type: T.Type, in view: UIView) -> T? {
            if let match = view as? T { return match }
            return view.subviews.lazy.compactMap { find(type, in: $0) }.first
        }
        for _ in 0..<20 {
            host.view.layoutIfNeeded()
            if let anchor = find(ReaderPageAnchorView.self, in: host.view), anchor.bounds.height > 1000 { break }
            try await Task.sleep(for: .milliseconds(50))
        }
        let scroll = try XCTUnwrap(find(UIScrollView.self, in: host.view))
        let anchor = try XCTUnwrap(find(ReaderPageAnchorView.self, in: host.view))
        XCTAssertEqual(anchor.bounds.height, 2000, accuracy: 1)
        driver.image(index: 0, size: anchor.bounds.size)
        driver.lastPage = 0
        driver.secondsPerScreen = 1
        let previous = scroll.contentOffset.y
        driver.start()
        driver.advance(elapsed: 1.0 / 60, scale: 2)
        XCTAssertGreaterThan(scroll.contentOffset.y, previous)
    }

    private final class ManualScrollView: UIScrollView {
        var simulatedTracking = false
        var simulatedDragging = false
        var simulatedDecelerating = false
        override var isTracking: Bool { simulatedTracking }
        override var isDragging: Bool { simulatedDragging }
        override var isDecelerating: Bool { simulatedDecelerating }
    }

    private func fixture() -> (ReaderScrollDriver, ManualScrollView, [UIView]) {
        let scroll = ManualScrollView(frame: CGRect(x: 0, y: 0, width: 400, height: 800))
        scroll.contentInsetAdjustmentBehavior = .never
        scroll.contentSize = CGSize(width: 400, height: 6000)
        let driver = ReaderScrollDriver()
        driver.secondsPerScreen = 1
        driver.lastPage = 2
        let rows = (0..<3).map { index -> UIView in
            let view = UIView(frame: CGRect(x: 0, y: CGFloat(index * 2000), width: 400, height: 2000))
            scroll.addSubview(view)
            driver.register(index: index, view: view)
            driver.image(index: index, size: CGSize(width: 400, height: 2000))
            return view
        }
        return (driver, scroll, rows)
    }

    func testAStripThatGoesSidewaysMovesAlongItsPages() {
        let scroll = ManualScrollView(frame: CGRect(x: 0, y: 0, width: 800, height: 400))
        scroll.contentInsetAdjustmentBehavior = .never
        scroll.contentSize = CGSize(width: 6000, height: 400)
        let driver = ReaderScrollDriver()
        defer { driver.stop() }
        driver.sideways = true
        driver.secondsPerScreen = 1
        driver.lastPage = 2
        var reported: Int?
        driver.onPage = { reported = $0 }
        for index in 0..<3 {
            let view = UIView(frame: CGRect(x: index * 2000, y: 0, width: 2000, height: 400))
            scroll.addSubview(view)
            driver.register(index: index, view: view)
            driver.image(index: index, size: CGSize(width: 1000, height: 200))
        }
        driver.start()
        for _ in 0..<60 { driver.advance(elapsed: 1.0 / 60, scale: 2) }
        XCTAssertEqual(scroll.contentOffset.x, 800, accuracy: 1)
        XCTAssertEqual(scroll.contentOffset.y, 0)
        scroll.setContentOffset(CGPoint(x: 2500, y: 0), animated: false)
        driver.advance(elapsed: 1.0 / 60, scale: 2)
        XCTAssertEqual(reported, 1)
        driver.placed()
        XCTAssertEqual(driver.place?.page, 1)
        XCTAssertEqual(driver.offset(of: .init(page: 2, fraction: 0), rowWidth: 400) ?? 0, 4000, accuracy: 1)
    }

    func testFastMotionHasTheSameSpeedAt60And120Hz() {
        for hz in [60, 120] {
            var motion = ReaderScrollMotion()
            var total: CGFloat = 0
            for _ in 0..<hz { total += motion.distance(viewport: 800, secondsPerScreen: 1, elapsed: 1.0 / Double(hz)) }
            XCTAssertEqual(total, 800, accuracy: 0.5)
        }
    }

    func testSlowMotionRetainsSubpixelsAt120Hz() {
        var motion = ReaderScrollMotion()
        var total: CGFloat = 0
        for _ in 0..<3600 { total += motion.distance(viewport: 800, secondsPerScreen: 30, elapsed: 1.0 / 120) }
        XCTAssertEqual(total, 800, accuracy: 1.0 / 3)
    }

    func testAStalledFrameDoesNotSkipSecondsOfUnreadContent() {
        var motion = ReaderScrollMotion()
        XCTAssertEqual(motion.distance(viewport: 800, secondsPerScreen: 1, elapsed: 5), 40)
        XCTAssertEqual(motion.distance(viewport: 800, secondsPerScreen: 1, elapsed: -1), 0)
        XCTAssertEqual(motion.distance(viewport: 800, secondsPerScreen: .nan, elapsed: 0.016), 0)
    }

    func testThreeSecondsKeepsNativePixelRoundingErrorBoundedInsteadOfLosingDistance() {
        let (driver, scroll, _) = fixture()
        defer { driver.stop() }
        driver.secondsPerScreen = 3
        driver.start()
        let scale = max(1, scroll.traitCollection.displayScale)
        let perFrame: CGFloat = 800 / 3 / 60
        for frame in 1...60 {
            driver.advance(elapsed: 1.0 / 60, scale: scale)
            XCTAssertEqual(scroll.contentOffset.y, perFrame * CGFloat(frame), accuracy: 1 / scale + 0.000001)
        }
    }

    func testLayoutCorrectionsDoNotBecomeRoundingCompensation() {
        var motion = ReaderScrollMotion()
        let distance = motion.distance(viewport: 800, secondsPerScreen: 3, elapsed: 1.0 / 60)
        motion.moved(by: distance + 100, scale: 3)
        XCTAssertEqual(motion.distance(viewport: 800, secondsPerScreen: 3, elapsed: 1.0 / 60), distance)
    }

    func testPageProgressFollowsAutomaticMotionManualDragAndStoppedScrolling() {
        let (driver, scroll, _) = fixture()
        defer { driver.stop() }
        var reported: Int?
        driver.onPage = { reported = $0 }
        driver.continueOnDrag = true
        driver.start()
        scroll.setContentOffset(CGPoint(x: 0, y: 1999), animated: false)
        driver.advance(elapsed: 1.0 / 60, scale: 2)
        XCTAssertEqual(reported, 1)
        scroll.simulatedDragging = true
        scroll.setContentOffset(CGPoint(x: 0, y: 4200), animated: false)
        driver.viewportChanged(CGSize(width: 400, height: 800))
        driver.advance(elapsed: 1.0 / 60, scale: 2)
        XCTAssertEqual(reported, 2)
        XCTAssertTrue(driver.running)
        driver.stop()
        scroll.simulatedDragging = false
        scroll.setContentOffset(CGPoint(x: 0, y: 0), animated: false)
        driver.viewportChanged(CGSize(width: 400, height: 800))
        XCTAssertEqual(reported, 0)
    }

    func testActualUIKitPositionWinsOverThePreviousAutomaticPosition() {
        let (driver, scroll, _) = fixture()
        defer { driver.stop() }
        driver.start()
        for _ in 0..<20 { driver.advance(elapsed: 1.0 / 60, scale: 2) }
        // Lazy image layout / system anchoring corrected the offset since the last display frame.
        scroll.setContentOffset(CGPoint(x: 0, y: 1800), animated: false)
        driver.advance(elapsed: 1.0 / 60, scale: 2)
        XCTAssertGreaterThan(scroll.contentOffset.y, 1800)
        XCTAssertLessThan(scroll.contentOffset.y, 1815)
    }

    func testTemporaryContentSizeEstimateNeverForcesABackwardJump() {
        let (driver, scroll, _) = fixture()
        defer { driver.stop() }
        driver.start()
        scroll.contentSize.height = 1200
        scroll.setContentOffset(CGPoint(x: 0, y: 900), animated: false)
        driver.advance(elapsed: 1.0 / 60, scale: 2)
        XCTAssertGreaterThanOrEqual(scroll.contentOffset.y, 900)
        XCTAssertTrue(driver.running)
    }

    func testManualDraggingStillStopsByDefault() {
        let (driver, scroll, _) = fixture()
        defer { driver.stop() }
        XCTAssertFalse(driver.continueOnDrag)
        driver.start()
        scroll.simulatedDragging = true
        driver.userInteractionStarted()
        XCTAssertFalse(driver.running)
    }

    func testContinueOptionYieldsToFingerAndInertiaThenResumesAtNewPosition() {
        let (driver, scroll, _) = fixture()
        defer { driver.stop() }
        driver.continueOnDrag = true
        driver.start()
        scroll.simulatedTracking = true
        scroll.simulatedDragging = true
        driver.userInteractionStarted()
        scroll.setContentOffset(CGPoint(x: 0, y: 700), animated: false)
        driver.advance(elapsed: 1.0 / 60, scale: 2)
        XCTAssertTrue(driver.running)
        XCTAssertEqual(scroll.contentOffset.y, 700)
        scroll.simulatedDragging = false
        scroll.simulatedTracking = false
        scroll.simulatedDecelerating = true
        scroll.setContentOffset(CGPoint(x: 0, y: 1100), animated: false)
        driver.advance(elapsed: 1.0 / 60, scale: 2)
        XCTAssertEqual(scroll.contentOffset.y, 1100)
        scroll.simulatedDecelerating = false
        driver.advance(elapsed: 1.0 / 60, scale: 2)
        XCTAssertGreaterThan(scroll.contentOffset.y, 1100)
        XCTAssertLessThan(scroll.contentOffset.y, 1115)
    }

    func testAControlsTapDoesNotStopPlaybackBeforeItBecomesADrag() {
        let (driver, scroll, _) = fixture()
        defer { driver.stop() }
        driver.start()
        scroll.simulatedTracking = true
        driver.advance(elapsed: 1.0 / 60, scale: 2)
        XCTAssertTrue(driver.running)
        XCTAssertEqual(scroll.contentOffset.y, 0)
    }

    func testLoadingBoundaryWaitsAndResumesWithoutCatchingUp() {
        let (driver, scroll, _) = fixture()
        defer { driver.stop() }
        driver.image(index: 1)
        scroll.setContentOffset(CGPoint(x: 0, y: 1190), animated: false)
        driver.start()
        for _ in 0..<60 { driver.advance(elapsed: 1.0 / 60, scale: 2) }
        XCTAssertLessThanOrEqual(scroll.contentOffset.y, 1200)
        driver.image(index: 1, size: CGSize(width: 400, height: 2000))
        driver.advance(elapsed: 1.0 / 60, scale: 2)
        XCTAssertGreaterThan(scroll.contentOffset.y, 1200)
        XCTAssertLessThan(scroll.contentOffset.y, 1215)
    }

    func testPreparationTracksTheBottomOfTheViewportBeforeTheReadingPageChanges() {
        let scroll = ManualScrollView(frame: CGRect(x: 0, y: 0, width: 400, height: 800))
        scroll.contentInsetAdjustmentBehavior = .never
        scroll.contentSize = CGSize(width: 400, height: 3200)
        let driver = ReaderScrollDriver()
        for (index, frame) in [CGRect(x: 0, y: 0, width: 400, height: 750),
                               CGRect(x: 0, y: 750, width: 400, height: 120),
                               CGRect(x: 0, y: 870, width: 400, height: 2330)].enumerated() {
            let view = UIView(frame: frame)
            scroll.addSubview(view)
            driver.register(index: index, view: view)
        }
        var windows: [ClosedRange<Int>] = []
        driver.onVisiblePages = { windows.append($0) }
        driver.reportPage()
        scroll.contentOffset.y = 100
        driver.reportPage()
        driver.reportPage()
        XCTAssertEqual(windows, [0...1, 0...2])
    }

    func testFailureStopsAndReportsTheImageNeedingRetry() {
        let (driver, scroll, _) = fixture()
        defer { driver.stop() }
        var failure: Int?
        driver.onStop = { if case .failed(let index) = $0 { failure = index } }
        driver.image(index: 1, failed: true)
        scroll.setContentOffset(CGPoint(x: 0, y: 1200), animated: false)
        driver.start()
        driver.advance(elapsed: 1.0 / 60, scale: 2)
        XCTAssertFalse(driver.running)
        XCTAssertEqual(failure, 1)
    }

    func testLastLongImageDoesNotStopAtItsPageNumber() {
        let (driver, scroll, _) = fixture()
        defer { driver.stop() }
        scroll.setContentOffset(CGPoint(x: 0, y: 4800), animated: false)
        driver.start()
        driver.advance(elapsed: 1.0 / 60, scale: 2)
        XCTAssertTrue(driver.running)
        XCTAssertGreaterThan(scroll.contentOffset.y, 4800)
        scroll.setContentOffset(CGPoint(x: 0, y: 5200), animated: false)
        driver.advance(elapsed: 1.0 / 60, scale: 2)
        XCTAssertFalse(driver.running)
    }

    func testRealImageHeightMustSettleBeforeFinishing() {
        let (driver, scroll, rows) = fixture()
        defer { driver.stop() }
        rows[2].frame.size.height = 500
        driver.image(index: 2, size: CGSize(width: 400, height: 4000))
        scroll.setContentOffset(CGPoint(x: 0, y: 4000), animated: false)
        driver.start()
        driver.advance(elapsed: 1.0 / 60, scale: 2)
        XCTAssertTrue(driver.running)
        rows[2].frame.size.height = 4000
        scroll.contentSize.height = 8000
        driver.advance(elapsed: 1.0 / 60, scale: 2)
        XCTAssertGreaterThan(scroll.contentOffset.y, 4000)
    }

    func testToolbarHeightChangesDoNotPausePlaybackButRotationDoes() {
        let (driver, _, _) = fixture()
        defer { driver.stop() }
        driver.viewportChanged(CGSize(width: 400, height: 800))
        driver.start()
        driver.viewportChanged(CGSize(width: 400, height: 700))
        XCTAssertTrue(driver.running)
        driver.viewportChanged(CGSize(width: 420, height: 700))
        XCTAssertFalse(driver.running)
    }

    func testDecodedRatioSurvivesLazyRowRecycling() {
        let (driver, _, rows) = fixture()
        driver.unregister(index: 1, view: rows[1])
        XCTAssertEqual(driver.knownRatios[1], 0.2)
    }

    private func lay(_ scroll: UIScrollView, _ rows: [UIView], width: CGFloat, screenHeight: CGFloat) {
        scroll.frame.size = CGSize(width: width, height: screenHeight)
        scroll.contentSize = CGSize(width: width, height: width * 15)
        for (index, row) in rows.enumerated() {
            row.frame = CGRect(x: 0, y: CGFloat(index) * width * 5, width: width, height: width * 5)
        }
    }

    func testThePlaceInThePageIsTheSameAfterOtherScreenSizes() async throws {
        let (driver, scroll, rows) = fixture()
        defer { driver.disconnect() }
        var pages: [Int] = []
        driver.onPage = { pages.append($0) }
        scroll.setContentOffset(CGPoint(x: 0, y: 2700), animated: false)
        driver.placed()
        XCTAssertEqual(driver.place, ReaderScrollDriver.Place(page: 1, fraction: 0.35))
        for (width, height, offset) in [(800, 400, 5400), (400, 800, 2700)] as [(CGFloat, CGFloat, CGFloat)] {
            lay(scroll, rows, width: width, screenHeight: height)
            // The strip shows something else until it's put back: nothing of that is kept.
            scroll.setContentOffset(.zero, animated: false)
            driver.viewportChanged(scroll.bounds.size)
            driver.keepPlace(rowWidth: width) { _ in XCTFail("Its page is laid out") }
            try await Task.sleep(for: .milliseconds(400))
            XCTAssertEqual(scroll.contentOffset.y, offset, accuracy: 1)
        }
        XCTAssertEqual(pages, [1])
    }

    func testAPageNotLaidOutIsBroughtOnScreenFirst() async throws {
        let (driver, scroll, rows) = fixture()
        defer { driver.disconnect() }
        scroll.setContentOffset(CGPoint(x: 0, y: 4600), animated: false)
        driver.placed()
        lay(scroll, rows, width: 800, screenHeight: 400)
        driver.unregister(index: 2, view: rows[2])
        var jumps: [Int] = []
        driver.keepPlace(rowWidth: 800) { page in
            jumps.append(page)
            driver.register(index: page, view: rows[page])
        }
        try await Task.sleep(for: .milliseconds(400))
        XCTAssertEqual(jumps, [2])
        XCTAssertEqual(scroll.contentOffset.y, 9200, accuracy: 1)
    }

    func testTheKeptAutoButtonStaysOnItsSide() throws {
        let landscape = CGSize(width: 1194, height: 814)
        let slot = AutoReadPin.Slot(center: CGPoint(x: 943, y: 780), reader: landscape)
        let inset = try XCTUnwrap(AutoReadPin.inset(of: slot, onLeft: false))
        XCTAssertEqual(AutoReadPin.place(inset, in: landscape), slot.center)
        // The same corner on the screen held upright.
        XCTAssertEqual(AutoReadPin.place(inset, in: CGSize(width: 834, height: 1174)), CGPoint(x: 583, y: 1140))
        // A place from another screen size says nothing.
        XCTAssertNil(AutoReadPin.inset(of: .init(center: CGPoint(x: 943, y: 780), reader: CGSize(width: 834, height: 1174)), onLeft: false))
        XCTAssertNil(AutoReadPin.inset(of: .init(), onLeft: true))
    }

    func testSwipingToAnotherAppDoesNotMoveTheStrip() {
        let (driver, scroll, _) = fixture()
        defer { driver.disconnect() }
        func move(to y: CGFloat) {
            scroll.setContentOffset(CGPoint(x: 0, y: y), animated: false)
            driver.reportPage()
        }
        // The system takes the swipe over.
        move(to: 2700)
        driver.drag(.began, startedAtEdge: false, fingers: 1)
        move(to: 2780)
        driver.drag(.cancelled, startedAtEdge: false, fingers: 0)
        XCTAssertEqual(scroll.contentOffset.y, 2780)
        driver.leaving()
        XCTAssertEqual(scroll.contentOffset.y, 2700, accuracy: 1)
        // A quick one, from the bottom edge.
        driver.drag(.began, startedAtEdge: true, fingers: 1)
        move(to: 3100)
        driver.drag(.ended, startedAtEdge: true, fingers: 0)
        driver.leaving()
        XCTAssertEqual(scroll.contentOffset.y, 2700, accuracy: 1)
        // Read on, then left: where it was read to.
        driver.drag(.began, startedAtEdge: false, fingers: 1)
        move(to: 3300)
        driver.drag(.ended, startedAtEdge: false, fingers: 0)
        driver.leaving()
        XCTAssertEqual(scroll.contentOffset.y, 3300, accuracy: 1)
    }
}
