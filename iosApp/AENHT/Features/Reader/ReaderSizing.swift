import SwiftUI
import CoreGraphics
import Foundation
import UIKit

/// A page's size against its usual one: fitted, pinched smaller, or enlarged.
enum ReaderZoom: Equatable {
    case fitted, smaller, enlarged

    init(scale: CGFloat) {
        if scale > 1.01 {
            self = .enlarged
        } else if scale < 0.99 {
            self = .smaller
        } else {
            self = .fitted
        }
    }

    /// Paged modes: never smaller than half the fitted size...
    static let smallestPaged: CGFloat = 0.5
    /// ...nor narrower than this (points): smaller doesn't read.
    static let readableWidth: CGFloat = 300

    /// The smallest zoom of a page fitted at [fitted] (points).
    static func minimumPaged(fitted: CGSize) -> CGFloat {
        guard fitted.width > 0 else { return smallestPaged }
        return min(1, max(smallestPaged, readableWidth / fitted.width))
    }
}

/// The continuous modes' page width: by default a whole page shows on the
/// screen (as wide as fits with its height on screen, at most the screen's
/// width); pinched, a [scale] of that.
enum ContinuousSizing {
    static let maximumScale: CGFloat = 4

    /// The default width of the pages on a screen of [viewport], for pages of [ratio] (width / height).
    static func baseWidth(viewport: CGSize, ratio: CGFloat) -> CGFloat {
        guard viewport.width > 0, viewport.height > 0 else { return viewport.width }
        let fitsHeight = viewport.height * min(max(ratio, 0.3), 2)
        return min(viewport.width, fitsHeight)
    }

    /// [length] points in whole pixels, with as many of them left on both sides of it in [room] points.
    static func wholePixels(_ length: CGFloat, in room: CGFloat, scale: CGFloat) -> CGFloat {
        guard scale > 0, length > 0 else { return length }
        let pixels = (length * scale).rounded()
        let around = (room * scale).rounded()
        guard pixels < around, Int(around - pixels) % 2 != 0 else { return pixels / scale }
        return (pixels + 1) / scale
    }

    /// The default height of the pages in a strip that goes sideways: a whole page on the screen.
    static func baseHeight(viewport: CGSize, ratio: CGFloat) -> CGFloat {
        let shape = ratio.isFinite && ratio > 0 ? ratio : 0.7
        return baseWidth(viewport: CGSize(width: viewport.height, height: viewport.width), ratio: 1 / shape)
    }

    /// The smallest scale: the pages, [base] wide by default, stay readable (300 pt, and 60 % of the default at least).
    static func minimumScale(base: CGFloat) -> CGFloat {
        guard base > 0 else { return 1 }
        return min(1, max(0.6, ReaderZoom.readableWidth / base))
    }

    static func clamp(_ scale: CGFloat, base: CGFloat) -> CGFloat {
        min(max(scale, minimumScale(base: base)), maximumScale)
    }
}

/// What the reader lets the system's own ways out do (its zoom transition's
/// drag that follows the finger back into the thumbnail, the swipe back from
/// the edge): set by the reader, read by its gestures and the navigation controller.
@MainActor
enum ReaderGestureLock {
    /// A page is enlarged: the finger moves it, nothing closes the reader.
    static var enlarged = false
    /// Asks the shown page (or strip) itself, which the reported state can lag behind.
    static var enlargedNow: () -> Bool = { false }
    static var isEnlarged: Bool { enlarged || enlargedNow() }
    static var mode: ReadMode = .leftToRight
    /// The zoom transition's own drag closes the reader (found on the reader's screen).
    static var systemCloses: Bool { !systemDrags.isEmpty }
    /// Those drags (they belong to the reader's screen and go with it).
    static var systemDrags: [UIGestureRecognizer] = []
    /// Where a drag starts from the edge (back), not across the pages.
    static let edge: CGFloat = 30

    /// Whether a drag starting at [start] going [velocity] may be the
    /// system's: from the left edge (back), or down in the left-right modes
    /// when Controls › Swipes closes on a swipe down. Never while enlarged,
    /// never across the pages (that turns them), never in the continuous
    /// modes' scrolling.
    static func allowsSystemClose(start: CGPoint, velocity: CGPoint) -> Bool {
        if isEnlarged { return false }
        if start.x < edge, velocity.x > 0, velocity.x >= abs(velocity.y) { return true }
        guard mode == .leftToRight || mode == .rightToLeft else { return false }
        guard velocity.y > 0, velocity.y > abs(velocity.x) * 1.3 else { return false }
        let settings = AppSettings.shared
        return settings.tapZones == .leftRight && settings.swipeDown == .exit
    }
}

/// Stands in front of the zoom transition's closing drag (which waits for it
/// to fail): it fails, letting that drag follow the finger, only for the
/// drags ReaderGestureLock allows; it takes every other drag (and does
/// nothing with it, alongside the reader's own gestures).
final class ReaderCloseGate: UIPanGestureRecognizer, UIGestureRecognizerDelegate {
    init() {
        super.init(target: nil, action: nil)
        delegate = self
        cancelsTouchesInView = false
        delaysTouchesEnded = false
    }

    func gestureRecognizerShouldBegin(_ gestureRecognizer: UIGestureRecognizer) -> Bool {
        guard let view else { return true }
        let at = location(in: view)
        let moved = translation(in: view)
        let start = CGPoint(x: at.x - moved.x, y: at.y - moved.y)
        return MainActor.assumeIsolated { !ReaderGestureLock.allowsSystemClose(start: start, velocity: velocity(in: view)) }
    }

    func gestureRecognizer(_ gestureRecognizer: UIGestureRecognizer,
                           shouldRecognizeSimultaneouslyWith other: UIGestureRecognizer) -> Bool {
        true
    }
}

/// The time and battery over the reader, whose top is always dark: white,
/// also with a light theme. Left to itself the system guesses from what is
/// under them, and they were black on black. The window's own controller is
/// SwiftUI's, so its answer is replaced while the reader shows.
@MainActor
enum ReaderStatusBar {
    nonisolated(unsafe) private static var isLight = false
    private static var answered: Set<ObjectIdentifier> = []

    static func light(_ light: Bool, in window: UIWindow?) {
        isLight = light
        guard let root = window?.rootViewController, let type = object_getClass(root) else { return }
        if answered.insert(ObjectIdentifier(type)).inserted { answer(for: type) }
        UIView.animate(withDuration: 0.25) { root.setNeedsStatusBarAppearanceUpdate() }
    }

    private static func answer(for type: AnyClass) {
        typealias Style = @convention(c) (UIViewController, Selector) -> Int
        typealias Child = @convention(c) (UIViewController, Selector) -> UIViewController?
        let style = #selector(getter: UIViewController.preferredStatusBarStyle)
        let child = #selector(getter: UIViewController.childForStatusBarStyle)
        guard let styleMethod = class_getInstanceMethod(type, style),
              let childMethod = class_getInstanceMethod(type, child) else { return }
        let ownStyle = unsafeBitCast(method_getImplementation(styleMethod), to: Style.self)
        let ownChild = unsafeBitCast(method_getImplementation(childMethod), to: Child.self)
        let newStyle: @convention(block) (UIViewController) -> Int = { controller in
            isLight ? UIStatusBarStyle.lightContent.rawValue : ownStyle(controller, style)
        }
        let newChild: @convention(block) (UIViewController) -> UIViewController? = { controller in
            isLight ? nil : ownChild(controller, child)
        }
        class_replaceMethod(type, style, imp_implementationWithBlock(newStyle), method_getTypeEncoding(styleMethod))
        class_replaceMethod(type, child, imp_implementationWithBlock(newChild), method_getTypeEncoding(childMethod))
    }
}

/// Takes the status bar's taps in the reader, and does nothing with them.
/// The system scrolls a scroll view to the top on such a tap; the reader's
/// own don't (their scrollsToTop is off), so it comes to this one (a line
/// along the top, nothing to see) rather than to one behind the reader.
struct StatusBarTapCatcher: UIViewRepresentable {
    func makeUIView(context: Context) -> Catcher { Catcher() }
    func updateUIView(_ view: Catcher, context: Context) {}

    final class Catcher: UIScrollView, UIScrollViewDelegate {
        init() {
            super.init(frame: .zero)
            delegate = self
            scrollsToTop = true
            backgroundColor = .clear
            showsVerticalScrollIndicator = false
            showsHorizontalScrollIndicator = false
            isAccessibilityElement = false
        }

        required init?(coder: NSCoder) { fatalError() }

        override func layoutSubviews() {
            super.layoutSubviews()
            // Somewhere to scroll to the top from (the system skips a scroll view already there).
            let size = CGSize(width: bounds.width, height: bounds.height + 4)
            if contentSize != size { contentSize = size }
            if contentOffset.y < 2 { contentOffset = CGPoint(x: 0, y: 2) }
        }

        func scrollViewShouldScrollToTop(_ scrollView: UIScrollView) -> Bool {
            #if DEBUG
            ReaderDebugMetrics.shared.note("top:tap")
            #endif
            return false
        }
    }
}

/// Finds a double tap in single taps: a second one soon after the first.
final class DoubleTapCounter {
    /// The longest time between the two taps (seconds).
    static let interval: CFTimeInterval = 0.5
    private var last: CFTimeInterval = 0

    func tap(_ onDouble: () -> Void) {
        let now = CACurrentMediaTime()
        if now - last < Self.interval {
            last = 0
            onDouble()
        } else {
            last = now
        }
    }
}
