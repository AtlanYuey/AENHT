import SwiftUI
import UIKit

/// A strip's scroll view as if it always went down: in one that goes
/// sideways, x and width are across the strip's way, y and height along it.
@MainActor
struct StripScroll {
    let view: UIScrollView
    let sideways: Bool

    static func turned(_ size: CGSize, _ sideways: Bool) -> CGSize { sideways ? CGSize(width: size.height, height: size.width) : size }
    static func turned(_ point: CGPoint, _ sideways: Bool) -> CGPoint { sideways ? CGPoint(x: point.y, y: point.x) : point }

    var size: CGSize { Self.turned(view.bounds.size, sideways) }
    var content: CGSize { Self.turned(view.contentSize, sideways) }
    var offset: CGPoint { Self.turned(view.contentOffset, sideways) }
    var inset: UIEdgeInsets {
        let inset = view.adjustedContentInset
        return sideways ? UIEdgeInsets(top: inset.left, left: inset.top, bottom: inset.right, right: inset.bottom) : inset
    }
    /// How far it scrolls along its way, and across it.
    var end: CGPoint {
        CGPoint(x: max(-inset.left, content.width - size.width + inset.right),
                y: max(-inset.top, content.height - size.height + inset.bottom))
    }

    func rect(of page: UIView) -> CGRect {
        let rect = page.convert(page.bounds, to: view)
        return sideways ? CGRect(x: rect.minY, y: rect.minX, width: rect.height, height: rect.width) : rect
    }

    func move(to offset: CGPoint, animated: Bool = false) {
        view.setContentOffset(Self.turned(offset, sideways), animated: animated)
    }

    func move(along y: CGFloat, animated: Bool = false) { move(to: CGPoint(x: offset.x, y: y), animated: animated) }
}

/// Owns only automatic pixel motion. Explicit page jumps continue to use ScrollViewReader.
@MainActor
final class ReaderScrollDriver: NSObject {
    enum StopReason { case finished, failed(Int), interaction, resized }
    private enum ImageStatus { case loading, ready(CGSize), failed }
    private final class Anchor {
        weak var view: UIView?
        init(_ view: UIView) { self.view = view }
    }
    @MainActor private final class TickTarget: NSObject {
        weak var owner: ReaderScrollDriver?
        @objc func tick(_ link: CADisplayLink) { owner?.displayFrame(link) }
    }

    var secondsPerScreen = 10.0
    var continueOnDrag = false
    /// The pages are side by side, and the strip goes sideways.
    var sideways = false
    var lastPage: Int?
    var onPage: ((Int) -> Void)?
    var onVisiblePages: ((ClosedRange<Int>) -> Void)?
    var onStop: ((StopReason) -> Void)?
    private(set) var running = false
    private(set) var knownRatios: [Int: CGFloat] = [:]
    private weak var scrollView: UIScrollView?
    /// The strip's scroll view, once its pages are laid out (the reader's pinch is added to it).
    var scroll: UIScrollView? { scrollView }
    /// The same as if it went down.
    var strip: StripScroll? { scrollView.map { StripScroll(view: $0, sideways: sideways) } }
    private var anchors: [Int: Anchor] = [:]
    private var images: [Int: ImageStatus] = [:]
    private var motion = ReaderScrollMotion()
    private var displayLink: CADisplayLink?
    private var previousTimestamp: CFTimeInterval?
    private var tickTarget: TickTarget?
    private var lastReportedPage: Int?
    private var lastVisiblePages: ClosedRange<Int>?
    private var reportScheduled = false
    private var viewportWidth: CGFloat = 0

    /// What is read: the page at the top of the screen (the start, sideways), and how far into it.
    struct Place: Equatable {
        let page: Int
        let fraction: CGFloat
    }
    /// Only from a finished layout with the app on screen: the system lays the
    /// app out in other sizes while it's away.
    private(set) var place: Place?
    /// The width the strip was last put in place at (its height, sideways).
    private var placedWidth: CGFloat?
    private var placing: Task<Void, Never>?

    func register(index: Int, view: UIView) {
        if anchors[index]?.view !== view { anchors[index] = Anchor(view) }
        var ancestor = view.superview
        while let current = ancestor {
            if let scroll = current as? UIScrollView {
                if scrollView !== scroll { follow(scroll) }
                scrollView = scroll
                // A tap on the status bar doesn't scroll the strip to the top (StatusBarTapCatcher has it).
                if scroll.scrollsToTop { scroll.scrollsToTop = false }
                break
            }
            ancestor = current.superview
        }
        // Registration occurs during SwiftUI layout; publish the page on the next main-loop turn.
        guard !running, !reportScheduled else { return }
        reportScheduled = true
        DispatchQueue.main.async { [weak self] in
            self?.reportScheduled = false
            if self?.running == false { self?.reportPage() }
        }
    }

    func unregister(index: Int, view: UIView) {
        guard anchors[index]?.view === view else { return }
        anchors.removeValue(forKey: index)
        images.removeValue(forKey: index)
        // A recycled lazy row keeps its learned height when it appears again.
    }

    func image(index: Int, size: CGSize? = nil, failed: Bool = false) {
        if let size, size.width > 0, size.height > 0 {
            knownRatios[index] = size.width / size.height
            images[index] = .ready(size)
        } else {
            images[index] = failed ? .failed : .loading
        }
    }

    func start() {
        stop()
        running = true
        let target = TickTarget()
        target.owner = self
        tickTarget = target
        let link = CADisplayLink(target: target, selector: #selector(TickTarget.tick(_:)))
        let maximum = Float(scrollView?.window?.screen.maximumFramesPerSecond ?? 60)
        link.preferredFrameRateRange = CAFrameRateRange(minimum: min(30, maximum), maximum: maximum, preferred: maximum)
        displayLink = link
        link.add(to: .main, forMode: .common)
        reportPage()
    }

    func stop() {
        running = false
        displayLink?.invalidate()
        displayLink = nil
        tickTarget = nil
        previousTimestamp = nil
        motion.reset()
    }

    func disconnect() {
        stop()
        placing?.cancel()
        placing = nil
        onPage = nil
        onVisiblePages = nil
        lastVisiblePages = nil
        lastReportedPage = nil
        onStop = nil
    }

    // MARK: Leaving the app

    /// Where the strip was when a finger started to move it.
    private var beforeDrag: Place?
    /// It started at the bottom edge or with more than two fingers: the system's ways to other apps.
    private var systemDrag = false
    /// Where it was before a drag that turned out to be the way to another app, and when that ended.
    private var beforeLeaving: (place: Place, at: Date)?

    private static var panTargetKey: UInt8 = 0
    @MainActor private final class PanTarget: NSObject {
        weak var owner: ReaderScrollDriver?
        @objc func panned(_ pan: UIPanGestureRecognizer) { owner?.panned(pan) }
    }

    private func follow(_ scroll: UIScrollView) {
        let target = PanTarget()
        target.owner = self
        scroll.panGestureRecognizer.addTarget(target, action: #selector(PanTarget.panned(_:)))
        // Kept as long as the scroll view, which doesn't keep it itself.
        objc_setAssociatedObject(scroll, &Self.panTargetKey, target, .OBJC_ASSOCIATION_RETAIN_NONATOMIC)
        NotificationCenter.default.removeObserver(self, name: UIScene.willDeactivateNotification, object: nil)
        NotificationCenter.default.addObserver(self, selector: #selector(sceneLeaves(_:)), name: UIScene.willDeactivateNotification, object: nil)
    }

    private func panned(_ pan: UIPanGestureRecognizer) {
        let height = pan.view?.window?.bounds.height ?? 0
        drag(pan.state, startedAtEdge: height > 0 && pan.location(in: nil).y - pan.translation(in: nil).y > height - 30,
             fingers: pan.numberOfTouches)
    }

    func drag(_ state: UIGestureRecognizer.State, startedAtEdge: Bool, fingers: Int) {
        switch state {
        case .began:
            beforeDrag = place
            systemDrag = startedAtEdge || fingers > 2
            beforeLeaving = nil
        case .changed:
            if fingers > 2 { systemDrag = true }
        case .cancelled, .ended:
            // Taken over by the system, or its own to begin with.
            if state == .cancelled || systemDrag, let beforeDrag { beforeLeaving = (beforeDrag, Date()) }
            beforeDrag = nil
            if let state = scrollView?.window?.windowScene?.activationState, state != .foregroundActive { leaving() }
        default:
            break
        }
    }

    @objc private func sceneLeaves(_ notification: Notification) {
        guard let scene = notification.object as? UIScene, scene === scrollView?.window?.windowScene else { return }
        leaving()
    }

    /// The app is left: the finger that swiped to another one didn't mean to move the strip.
    func leaving() {
        guard let before = beforeLeaving, let strip else { return }
        beforeLeaving = nil
        guard Date().timeIntervalSince(before.at) < 3,
              let width = frames(in: strip).first(where: { $0.index == before.place.page })?.rect.width,
              let offset = offset(of: before.place, rowWidth: width) else { return }
        strip.move(along: offset)
        reportPage()
    }

    func userInteractionStarted() {
        motion.reset()
        if running, !continueOnDrag { finish(.interaction) }
    }

    func viewportChanged(_ viewport: CGSize) {
        let size = StripScroll.turned(viewport, sideways)
        if viewportWidth > 0, abs(viewportWidth - size.width) > 1, running { finish(.resized) }
        viewportWidth = size.width
        // During playback the display link publishes progress once, after moving the actual view.
        // Geometry callbacks for the same offset must not repeat the coordinate scans.
        if !running { reportPage() }
    }

    private func frames(in strip: StripScroll) -> [(index: Int, rect: CGRect)] {
        anchors.compactMap { index, anchor in
            guard let view = anchor.view, view.bounds.width > 0, view.bounds.height > 0,
                  view.isDescendant(of: strip.view) else { return nil }
            return (index, strip.rect(of: view))
        }.sorted { $0.index < $1.index }
    }

    func reportPage() {
        guard let strip else { return }
        let top = strip.offset.y + strip.inset.top
        let bottom = strip.offset.y + strip.size.height - strip.inset.bottom
        let rows = frames(in: strip)
        func isVisible(_ row: (index: Int, rect: CGRect)) -> Bool {
            row.rect.maxY > top + 0.5 && row.rect.minY < bottom
        }
        guard let first = rows.first(where: isVisible) else { return }
        if isSettled(strip) {
            place = Place(page: first.index, fraction: (top - first.rect.minY) / first.rect.height)
            if first.index != lastReportedPage {
                lastReportedPage = first.index
                onPage?(first.index)
            }
        }
        if let onVisiblePages, let last = rows.last(where: isVisible) {
            let visible = first.index...last.index
            if visible != lastVisiblePages {
                lastVisiblePages = visible
                onVisiblePages(visible)
            }
        }
    }

    private func isSettled(_ strip: StripScroll) -> Bool {
        if let placedWidth, abs(strip.size.width - placedWidth) > 1 { return false }
        return placing == nil && strip.view.window?.windowScene?.activationState != .background
    }

    /// The strip is where it should be, at the width it has now.
    func placed() {
        placing?.cancel()
        placing = nil
        placedWidth = strip?.size.width
        reportPage()
    }

    /// The screen has another size: back to the same place in the same page,
    /// once the pages are laid out [rowWidth] wide (high, sideways). [jump] brings a page that isn't laid out on screen.
    func keepPlace(rowWidth: CGFloat, jump: @escaping (Int) -> Void) {
        placing?.cancel()
        guard let place else { return placed() }
        placing = Task { @MainActor [weak self] in
            var still = 0
            for attempt in 0..<30 where still < 3 {
                // The new size reaches the pages with the next layout.
                if attempt < 2 { await Task.yield() } else { try? await Task.sleep(for: .milliseconds(16)) }
                guard !Task.isCancelled, let self, let strip = self.strip else { return }
                let scroll = strip.view
                if scroll.isTracking || scroll.isDragging { break }
                scroll.layoutIfNeeded()
                guard let offset = self.offset(of: place, rowWidth: rowWidth) else {
                    still = 0
                    jump(place.page)
                    continue
                }
                if abs(strip.offset.y - offset) <= 1 {
                    still += 1
                } else {
                    still = 0
                    strip.move(along: offset)
                }
            }
            guard !Task.isCancelled else { return }
            self?.placed()
        }
    }

    /// Where the strip is scrolled to with [place] at the top; nil while its page isn't laid out [rowWidth] wide.
    func offset(of place: Place, rowWidth: CGFloat) -> CGFloat? {
        guard let strip, let rect = frames(in: strip).first(where: { $0.index == place.page })?.rect,
              abs(rect.width - rowWidth) <= 1 else { return nil }
        return min(max(rect.minY + place.fraction * rect.height - strip.inset.top, -strip.inset.top), strip.end.y)
    }

    private func ready(_ index: Int, rect: CGRect) -> Bool {
        guard case .ready(let size) = images[index] else { return false }
        let expected = sideways ? rect.width * size.width / size.height : rect.width * size.height / size.width
        // A row keeps the listed shape when that's about right (PixelFit.rowRatio).
        return abs(rect.height - expected) <= max(1, expected * 0.02)
    }

    /// Exposed internally for deterministic UIKit tests. Positions come from UIKit on every frame.
    func advance(elapsed: Double, scale suppliedScale: CGFloat? = nil) {
        guard running, let strip else { return }
        let scroll = strip.view
        defer { reportPage() }
        if scroll.isTracking || scroll.isDragging || scroll.isDecelerating {
            motion.reset()
            if !continueOnDrag, scroll.isDragging || scroll.isDecelerating { finish(.interaction) }
            return
        }
        let inset = strip.inset
        let height = strip.size.height - inset.top - inset.bottom
        let top = strip.offset.y + inset.top
        let bottom = strip.offset.y + strip.size.height - inset.bottom
        let scale = suppliedScale ?? scroll.window?.screen.scale ?? scroll.traitCollection.displayScale
        let rows = frames(in: strip)
        guard height > 0, !rows.isEmpty else { motion.reset(); return }
        var distance = motion.distance(viewport: height, secondsPerScreen: secondsPerScreen, elapsed: elapsed)
        for row in rows where row.rect.maxY > top && row.rect.minY <= bottom + distance {
            if case .failed = images[row.index] { finish(.failed(row.index)); return }
            if !ready(row.index, rect: row.rect) {
                let limited = min(distance, max(0, row.rect.minY - bottom))
                if limited < distance { motion.limit(to: limited) }
                distance = limited
            }
        }
        if let last = rows.first(where: { $0.index == lastPage }), ready(last.index, rect: last.rect),
           last.rect.maxY <= bottom + 0.5 / max(1, scale) {
            finish(.finished)
            return
        }
        let actual = strip.offset.y
        let next = min(strip.end.y, actual + distance)
        // Lazy layout may correct content size/offset. Never fight it by writing an old absolute target.
        guard distance > 0 else { motion.moved(by: 0, scale: scale); return }
        guard next > actual else { motion.reset(); return }
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        strip.move(along: next)
        CATransaction.commit()
        motion.moved(by: strip.offset.y - actual, scale: scale)
    }

    private func displayFrame(_ link: CADisplayLink) {
        let old = previousTimestamp
        previousTimestamp = link.targetTimestamp
        guard let old else { return }
        // One frame's step for each frame shown. After a frame the app missed
        // (a new page laid out, a picture drawn the first time) the strip
        // doesn't jump ahead to catch up: that jump is the shake you see on
        // a 60 Hz screen. It falls a frame behind instead, which nobody sees.
        let frame = link.targetTimestamp - link.timestamp
        let measured = link.targetTimestamp - old
        advance(elapsed: frame > 0 ? min(measured, frame * 1.05) : measured)
    }

    private func finish(_ reason: StopReason) {
        stop()
        onStop?(reason)
    }

    deinit { displayLink?.invalidate() }
}

/// A non-interactive row anchor; uses public UIView coordinates, not a replacement scroll-view delegate.
struct ReaderPageAnchor: UIViewRepresentable {
    let index: Int
    let driver: ReaderScrollDriver

    func makeUIView(context: Context) -> ReaderPageAnchorView {
        let view = ReaderPageAnchorView()
        view.isUserInteractionEnabled = false
        view.isAccessibilityElement = false
        view.driver = driver
        view.index = index
        return view
    }

    func updateUIView(_ view: ReaderPageAnchorView, context: Context) {
        if view.index != index { view.driver?.unregister(index: view.index, view: view) }
        view.driver = driver
        view.index = index
        driver.register(index: index, view: view)
    }

    func sizeThatFits(_ proposal: ProposedViewSize, uiView: ReaderPageAnchorView, context: Context) -> CGSize? {
        CGSize(width: proposal.width ?? 0, height: proposal.height ?? 0)
    }

    static func dismantleUIView(_ view: ReaderPageAnchorView, coordinator: ()) {
        view.driver?.unregister(index: view.index, view: view)
    }
}

final class ReaderPageAnchorView: UIView {
    weak var driver: ReaderScrollDriver?
    var index = 0
    override func didMoveToWindow() {
        super.didMoveToWindow()
        if window != nil { driver?.register(index: index, view: self) }
    }
    override func layoutSubviews() {
        super.layoutSubviews()
        driver?.register(index: index, view: self)
    }
}
