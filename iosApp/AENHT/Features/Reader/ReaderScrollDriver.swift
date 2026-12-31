import SwiftUI
import UIKit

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
    var lastPage: Int?
    var onPage: ((Int) -> Void)?
    var onVisiblePages: ((ClosedRange<Int>) -> Void)?
    var onStop: ((StopReason) -> Void)?
    private(set) var running = false
    private(set) var knownRatios: [Int: CGFloat] = [:]
    private weak var scrollView: UIScrollView?
    /// The strip's scroll view, once its pages are laid out (the reader's pinch is added to it).
    var scroll: UIScrollView? { scrollView }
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

    /// What is read: the page at the top of the screen, and how far into it.
    struct Place: Equatable {
        let page: Int
        let fraction: CGFloat
    }
    /// Only from a finished layout with the app on screen: the system lays the
    /// app out in other sizes while it's away.
    private(set) var place: Place?
    /// The width the strip was last put in place at.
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
        guard let before = beforeLeaving, let scroll = scrollView else { return }
        beforeLeaving = nil
        guard Date().timeIntervalSince(before.at) < 3,
              let width = frames(in: scroll).first(where: { $0.index == before.place.page })?.rect.width,
              let offset = offset(of: before.place, rowWidth: width) else { return }
        scroll.setContentOffset(CGPoint(x: scroll.contentOffset.x, y: offset), animated: false)
        reportPage()
    }

    func userInteractionStarted() {
        motion.reset()
        if running, !continueOnDrag { finish(.interaction) }
    }

    func viewportChanged(_ size: CGSize) {
        if viewportWidth > 0, abs(viewportWidth - size.width) > 1, running { finish(.resized) }
        viewportWidth = size.width
        // During playback the display link publishes progress once, after moving the actual view.
        // Geometry callbacks for the same offset must not repeat the coordinate scans.
        if !running { reportPage() }
    }

    private func frames(in scroll: UIScrollView) -> [(index: Int, rect: CGRect)] {
        anchors.compactMap { index, anchor in
            guard let view = anchor.view, view.bounds.width > 0, view.bounds.height > 0,
                  view.isDescendant(of: scroll) else { return nil }
            return (index, view.convert(view.bounds, to: scroll))
        }.sorted { $0.index < $1.index }
    }

    func reportPage() {
        guard let scroll = scrollView else { return }
        let top = scroll.contentOffset.y + scroll.adjustedContentInset.top
        let bottom = scroll.contentOffset.y + scroll.bounds.height - scroll.adjustedContentInset.bottom
        let rows = frames(in: scroll)
        func isVisible(_ row: (index: Int, rect: CGRect)) -> Bool {
            row.rect.maxY > top + 0.5 && row.rect.minY < bottom
        }
        guard let first = rows.first(where: isVisible) else { return }
        if isSettled(scroll) {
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

    private func isSettled(_ scroll: UIScrollView) -> Bool {
        if let placedWidth, abs(scroll.bounds.width - placedWidth) > 1 { return false }
        return placing == nil && scroll.window?.windowScene?.activationState != .background
    }

    /// The strip is where it should be, at the width it has now.
    func placed() {
        placing?.cancel()
        placing = nil
        placedWidth = scrollView?.bounds.width
        reportPage()
    }

    /// The screen has another size: back to the same place in the same page,
    /// once the pages are laid out [rowWidth] wide. [jump] brings a page that isn't laid out on screen.
    func keepPlace(rowWidth: CGFloat, jump: @escaping (Int) -> Void) {
        placing?.cancel()
        guard let place else { return placed() }
        placing = Task { @MainActor [weak self] in
            var still = 0
            for attempt in 0..<30 where still < 3 {
                // The new size reaches the pages with the next layout.
                if attempt < 2 { await Task.yield() } else { try? await Task.sleep(for: .milliseconds(16)) }
                guard !Task.isCancelled, let self, let scroll = self.scrollView else { return }
                if scroll.isTracking || scroll.isDragging { break }
                scroll.layoutIfNeeded()
                guard let offset = self.offset(of: place, rowWidth: rowWidth) else {
                    still = 0
                    jump(place.page)
                    continue
                }
                if abs(scroll.contentOffset.y - offset) <= 1 {
                    still += 1
                } else {
                    still = 0
                    scroll.setContentOffset(CGPoint(x: scroll.contentOffset.x, y: offset), animated: false)
                }
            }
            guard !Task.isCancelled else { return }
            self?.placed()
        }
    }

    /// Where the strip is scrolled to with [place] at the top; nil while its page isn't laid out [rowWidth] wide.
    func offset(of place: Place, rowWidth: CGFloat) -> CGFloat? {
        guard let scroll = scrollView, let rect = frames(in: scroll).first(where: { $0.index == place.page })?.rect,
              abs(rect.width - rowWidth) <= 1 else { return nil }
        let inset = scroll.adjustedContentInset
        let bottom = max(-inset.top, scroll.contentSize.height - scroll.bounds.height + inset.bottom)
        return min(max(rect.minY + place.fraction * rect.height - inset.top, -inset.top), bottom)
    }

    private func ready(_ index: Int, rect: CGRect) -> Bool {
        guard case .ready(let size) = images[index] else { return false }
        let expected = rect.width * size.height / size.width
        // A row keeps the listed shape when that's about right (PixelFit.rowRatio).
        return abs(rect.height - expected) <= max(1, expected * 0.02)
    }

    /// Exposed internally for deterministic UIKit tests. Positions come from UIKit on every frame.
    func advance(elapsed: Double, scale suppliedScale: CGFloat? = nil) {
        guard running, let scroll = scrollView else { return }
        defer { reportPage() }
        if scroll.isTracking || scroll.isDragging || scroll.isDecelerating {
            motion.reset()
            if !continueOnDrag, scroll.isDragging || scroll.isDecelerating { finish(.interaction) }
            return
        }
        let inset = scroll.adjustedContentInset
        let height = scroll.bounds.height - inset.top - inset.bottom
        let top = scroll.contentOffset.y + inset.top
        let bottom = scroll.contentOffset.y + scroll.bounds.height - inset.bottom
        let scale = suppliedScale ?? scroll.window?.screen.scale ?? scroll.traitCollection.displayScale
        let rows = frames(in: scroll)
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
        let actual = scroll.contentOffset.y
        let maximum = max(-inset.top, scroll.contentSize.height - scroll.bounds.height + inset.bottom)
        let next = min(maximum, actual + distance)
        // Lazy layout may correct content size/offset. Never fight it by writing an old absolute target.
        guard distance > 0 else { motion.moved(by: 0, scale: scale); return }
        guard next > actual else { motion.reset(); return }
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        scroll.setContentOffset(CGPoint(x: scroll.contentOffset.x, y: next), animated: false)
        CATransaction.commit()
        motion.moved(by: scroll.contentOffset.y - actual, scale: scale)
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
