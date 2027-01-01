import SwiftUI
import UIKit
import Nuke

/// A command, separate from observed reading progress. Only an explicit jump scrolls to an ID.
struct ReaderScrollRequest: Equatable {
    let page: Int
    var animated = false
    /// Scroll this many screens (on; back when negative) from where the strip is, instead (keys).
    var screens = 0
    private let id = UUID()
    init(page: Int, animated: Bool = false, screens: Int = 0) { self.page = page; self.animated = animated; self.screens = screens }
}

/// The pages in one strip: one under the other, or side by side
/// (`ReadMode.isSideways`; from the right, the strip is mirrored and each page mirrored back).
struct ContinuousReader: View {
    let pages: [ReaderPage]
    let imageOptions: ReaderImageOptions
    @Binding var page: Int
    let request: ReaderScrollRequest
    @Binding var running: Bool
    /// The pages' size against the default one (a whole page on screen), pinched with two fingers.
    @Binding var scale: CGFloat
    /// The strip is wider than the screen (higher, sideways): a drag across it moves it.
    @Binding var movable: Bool
    /// Counts the reader's Reset Size taps: back to the default size.
    let resetRequest: Int
    /// Pages reloaded (Reload Page in a page's menu): how many times each.
    var reloads: [Int: Int] = [:]
    let onInteraction: () -> Void

    @Environment(AppSettings.self) private var settings
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.displayScale) private var displayScale
    @State private var progress = PageProgress()
    @State private var driver = ReaderScrollDriver()
    @State private var imagePreparation = ReaderImagePreparation()
    @State private var visiblePages: ClosedRange<Int>?
    @State private var retries: [Int: Int] = [:]
    @State private var failedPage: Int?
    @State private var viewport: CGSize = .zero
    @State private var pinch = StripPinch()
    /// The reader opened on its page (once the screen's size is known and the pages are laid out at their width).
    @State private var placed = false

    /// Most pages' shape (width / height), from what the gallery says.
    private var typicalRatio: CGFloat {
        let ratios = pages.prefix(12).map(\.aspectRatio).filter { $0.isFinite && $0 > 0 }.sorted()
        return ratios.isEmpty ? 0.7 : ratios[ratios.count / 2]
    }

    private var sideways: Bool { settings.readMode.isSideways }
    /// Read from the right: the strip is mirrored, so it starts there.
    private var mirrored: Bool { sideways && settings.readMode.isRTL }
    /// Where a page's start goes when the strip is scrolled to it.
    private var start: UnitPoint { sideways ? .leading : .top }

    /// The default size (the pages' width; their height, sideways): a whole page on screen (the screen's at most).
    private func baseSize(in viewport: CGSize) -> CGFloat {
        sideways ? ContinuousSizing.baseHeight(viewport: viewport, ratio: typicalRatio)
            : ContinuousSizing.baseWidth(viewport: viewport, ratio: typicalRatio)
    }

    /// How wide the pages are at the default size (the smallest size keeps them readable).
    private func baseWidth(in viewport: CGSize) -> CGFloat { baseSize(in: viewport) * (sideways ? typicalRatio : 1) }

    private func stripSize(_ scale: CGFloat) -> CGFloat { stripSize(scale, in: viewport) }

    private func stripSize(_ scale: CGFloat, in viewport: CGSize) -> CGFloat {
        // In whole pixels, on both sides of it too.
        ContinuousSizing.wholePixels(baseSize(in: viewport) * ContinuousSizing.clamp(scale, base: baseWidth(in: viewport)),
                                     in: StripScroll.turned(viewport, sideways).width, scale: displayScale)
    }

    /// The pages' size as they are laid out: not before the screen's is known.
    private var rowSize: CGFloat { viewport.width > 0 ? stripSize(scale) : 1 }

    /// Tells the reader which page is read. While the strip moves and the
    /// controls are away that waits until it rests (or a few pages went by).
    @MainActor
    private final class PageProgress {
        var moving = false
        var waiting: Int?
    }

    private func reading(_ index: Int) {
        if progress.moving, AppChrome.shared.readerControlsHidden, abs(index - page) < 3 {
            progress.waiting = index
        } else {
            progress.waiting = nil
            if page != index { page = index }
        }
    }

    private func tellPage() {
        guard let index = progress.waiting else { return }
        progress.waiting = nil
        if page != index { page = index }
    }

    /// Where a strip narrower than the screen (lower, sideways) starts: it stays in the middle
    /// (only a bigger one moves across its way).
    private func sides(_ scale: CGFloat) -> CGFloat { max(0, (StripScroll.turned(viewport, sideways).width - stripSize(scale)) / 2) }

    private func row(_ item: ReaderPage) -> some View {
        ContinuousReaderPage(item: item, size: rowSize, sideways: sideways,
                             displayScale: displayScale,
                             fit: imageOptions.stripFit(for: item, size: rowSize, sideways: sideways),
                             retry: retries[item.index, default: 0] + reloads[item.index, default: 0] * 1000,
                             knownRatio: driver.knownRatios[item.index],
                             enhancement: item.url.flatMap { imageOptions.enhancement(for: $0, continuous: true) },
                             enhanceNow: scenePhase == .active && visiblePages?.lowerBound == item.index,
                             onReload: {
                                 if let url = item.url { ImagePipeline.shared.cache.removeCachedData(for: ImageRequest(url: url)) }
                                 retries[item.index, default: 0] += 1
                             }) { state in
            switch state {
            case .loading: driver.image(index: item.index)
            case .failed: driver.image(index: item.index, failed: true)
            case .ready(let size):
                driver.image(index: item.index, size: size)
                if failedPage == item.index { failedPage = nil }
            }
        }
        .equatable()
        .modifier(MirroredIf(enabled: mirrored))
        .background(ReaderPageAnchor(index: item.index, driver: driver).allowsHitTesting(false))
        .id(item.index)
    }

    @ViewBuilder private var strip: some View {
        if sideways {
            LazyHStack(spacing: 0) { ForEach(pages) { row($0) } }
                .frame(height: rowSize)
                .frame(minHeight: viewport.height)
        } else {
            LazyVStack(spacing: settings.readMode == .verticalGap ? settings.pageGap : 0) { ForEach(pages) { row($0) } }
                // Not laid out before the screen's size is known (scrolled both ways, nothing bounds the width).
                .frame(width: rowSize)
                // Narrower than the screen: in the middle, not moving sideways.
                .frame(minWidth: viewport.width)
        }
    }

    var body: some View {
        ScrollViewReader { proxy in
            // Both ways: a strip wider (or higher) than the screen moves across its way too, with the system's inertia.
            ScrollView([.vertical, .horizontal]) {
                strip.opacity(placed ? 1 : 0)
            }
            .scrollIndicators(.hidden)
            .scrollBounceBehavior(.basedOnSize, axes: sideways ? .vertical : .horizontal)
            .paneScrollEdges(hidden: AppChrome.shared.readerControlsHidden)
            .onScrollGeometryChange(for: CGRect.self) {
                CGRect(origin: $0.contentOffset, size: $0.containerSize)
            } action: { _, new in
                driver.viewportChanged(new.size)
                #if DEBUG
                if let scroll = driver.scroll { ReaderDebugMetrics.shared.record(scroll) }
                #endif
            }
            .onGeometryChange(for: CGSize.self) { $0.size } action: { size in
                let first = viewport.width == 0
                // Sideways the pages' size follows both.
                let changed = abs(viewport.width - size.width) > 1 || (sideways && abs(viewport.height - size.height) > 1)
                viewport = size
                guard changed else { return }
                // Turned, or laid out by the system while the app is away: the same place in the page being read.
                if !first, placed, driver.place != nil {
                    driver.keepPlace(rowWidth: stripSize(scale, in: size)) { proxy.scrollTo($0, anchor: start) }
                    return
                }
                // First laid out: the page that was opened (not the first one, which
                // shows while the pages have no width yet).
                let target = first ? request.page : progress.waiting ?? page
                DispatchQueue.main.async {
                    proxy.scrollTo(target, anchor: start)
                    DispatchQueue.main.async {
                        proxy.scrollTo(target, anchor: start)
                        placed = true
                        driver.placed()
                    }
                }
            }
            .onChange(of: stripSize(scale)) { updateMovable(); prepare(visiblePages) }
            .onChange(of: viewport) { updateMovable() }
            .onScrollPhaseChange { _, phase in
                progress.moving = phase == .interacting || phase == .decelerating
                if phase == .idle { tellPage() }
                if phase == .interacting {
                    driver.userInteractionStarted()
                    onInteraction()
                }
            }
            .onAppear {
                configure()
                proxy.scrollTo(request.page, anchor: start)
            }
            // The two-finger pinch goes on the strip's own scroll view (once
            // its pages are laid out), like a page's: it isn't the reader's close.
            .task {
                for _ in 0..<40 where !pinch.isAttached {
                    if let scroll = driver.scroll {
                        // Enlarged, the strip moves every way the finger does (no locking to one direction).
                        scroll.isDirectionalLockEnabled = false
                        pinch.attach(to: scroll)
                        ReaderGestureLock.enlargedNow = { [weak scroll, sideways = sideways] in
                            guard let scroll else { return false }
                            let strip = StripScroll(view: scroll, sideways: sideways)
                            return strip.content.width > strip.size.width + 1
                        }
                    } else {
                        try? await Task.sleep(for: .milliseconds(50))
                    }
                }
            }
            .onChange(of: resetRequest) { resize(to: 1, anchor: nil) }
            .onChange(of: request) { _, new in
                driver.stop()
                driver.placed()
                running = false
                if new.screens != 0, let strip = driver.strip {
                    // A screen at a time, a little of the last one still showing.
                    let inset = strip.inset
                    let height = strip.size.height - inset.top - inset.bottom
                    strip.move(along: min(max(strip.offset.y + CGFloat(new.screens) * height * 0.9, -inset.top), strip.end.y), animated: true)
                    return
                }
                if new.animated {
                    withAnimation(.smooth(duration: 0.3)) { proxy.scrollTo(new.page, anchor: start) }
                } else {
                    proxy.scrollTo(new.page, anchor: start)
                }
            }
            .onChange(of: settings.autoScrollSecondsPerScreen) { driver.secondsPerScreen = settings.autoScrollSecondsPerScreen }
            .onChange(of: settings.continueAutoScrollOnDrag) { driver.continueOnDrag = settings.continueAutoScrollOnDrag }
            .onChange(of: imageOptions) { configure(); prepare(visiblePages) }
            .onChange(of: scenePhase) { tellPage(); configure(); prepare(visiblePages) }
            .onChange(of: AppChrome.shared.readerControlsHidden) { tellPage() }
            .onChange(of: AppChrome.shared.readerShown) { tellPage() }
            .onChange(of: running) { _, active in
                guard active else { driver.stop(); return }
                guard !pages.isEmpty else { running = false; return }
                failedPage = nil
                configure()
                driver.start()
                // Further ahead while it scrolls on its own.
                prepare(visiblePages)
            }
            .modifier(MirroredIf(enabled: mirrored))
            .overlay {
                if let failedPage {
                    VStack(spacing: 10) {
                        Text("Auto Scroll Paused").font(.subheadline)
                        Button("Retry") {
                            retries[failedPage, default: 0] += 1
                            driver.image(index: failedPage)
                            self.failedPage = nil
                        }
                        .buttonStyle(.borderedProminent)
                        .frame(minHeight: 44)
                    }
                    .padding(20)
                    .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 20))
                }
            }
            .onDisappear { driver.disconnect(); imagePreparation.stop(); running = false }
        }
    }

    private func updateMovable() {
        // Only a strip wider than the screen (higher, sideways) moves across its way.
        let value = viewport.width > 0 && stripSize(scale) > StripScroll.turned(viewport, sideways).width + 1
        if movable != value { movable = value }
    }

    /// A new size (pinched, or Reset Size): the point under the fingers
    /// (or the middle of the screen) stays where it was. A picture of the
    /// screen covers the moment the pages are laid out again.
    private func resize(to new: CGFloat, anchor fingers: CGPoint?) {
        let old = scale
        guard let strip = driver.strip, viewport.width > 0, abs(new - old) > 0.001 else {
            UIView.animate(withDuration: 0.25) { driver.scroll?.transform = .identity }
            return
        }
        let scroll = strip.view
        let anchor = StripScroll.turned(fingers ?? CGPoint(x: viewport.width / 2, y: viewport.height / 2), sideways)
        let cover = scroll.window.flatMap { window -> UIView? in
            guard let picture = window.snapshotView(afterScreenUpdates: false) else { return nil }
            picture.frame = window.bounds
            picture.isUserInteractionEnabled = false
            window.addSubview(picture)
            return picture
        }
        scroll.transform = .identity
        let oldWidth = stripSize(old), newWidth = stripSize(new)
        let oldSides = sides(old), newSides = sides(new)
        let factor = newWidth / max(oldWidth, 1)
        let gap = settings.readMode == .verticalGap ? CGFloat(settings.pageGap) : 0
        let gapsAbove = CGFloat(progress.waiting ?? page) * gap
        let offset = strip.offset
        let inset = strip.inset
        // The point under the anchor, in the strip (from its left side and its top), before and after.
        let x = offset.x + anchor.x - oldSides
        let y = offset.y + anchor.y
        let newX = x * factor + newSides
        let newY = (y - gapsAbove) * factor + gapsAbove
        scale = new
        DispatchQueue.main.async {
            scroll.layoutIfNeeded()
            let end = strip.end
            strip.move(to: CGPoint(x: min(max(-inset.left, newX - anchor.x), end.x),
                                   y: min(max(-inset.top, newY - anchor.y), end.y)))
            driver.reportPage()
            guard let cover else { return }
            DispatchQueue.main.async {
                UIView.animate(withDuration: 0.12, animations: { cover.alpha = 0 }) { _ in cover.removeFromSuperview() }
            }
        }
    }

    private func configure() {
        driver.lastPage = pages.last?.index
        driver.sideways = sideways
        // Live values (a binding and state read when the pinch asks).
        pinch.currentScale = { scale }
        pinch.range = {
            (ContinuousSizing.minimumScale(base: baseWidth(in: viewport)), ContinuousSizing.maximumScale)
        }
        pinch.onEnd = { next in resize(to: next, anchor: pinch.takeAnchor()) }
        driver.secondsPerScreen = settings.autoScrollSecondsPerScreen
        driver.continueOnDrag = settings.continueAutoScrollOnDrag
        // Not before the reader is on its page (the first page shows while nothing has a width yet).
        driver.onPage = { index in if placed { reading(index) } }
        driver.onVisiblePages = { range in
            visiblePages = range
            prepare(range)
        }
        driver.onStop = { reason in
            if case .failed(let index) = reason { failedPage = index }
            running = false
        }
    }

    private func prepare(_ range: ClosedRange<Int>?) {
        guard scenePhase == .active, let range else { imagePreparation.stop(); return }
        let ahead = ReaderImagePreparation.ahead(autoScrolling: running, secondsPerScreen: settings.autoScrollSecondsPerScreen)
        // The one before too: going back, it has its size before it shows.
        let next = pages.dropFirst(range.upperBound + 1).prefix(ahead) + pages.prefix(max(0, range.lowerBound)).suffix(1)
        let size = viewport.width > 0 ? stripSize(scale) : 0
        imagePreparation.prepare(next.compactMap { item in
            guard let url = item.url else { return nil }
            return .init(request: ReaderStripImages.request(for: url, priority: .low),
                         enhancement: imageOptions.enhancement(for: url, continuous: true),
                         fit: imageOptions.stripFit(for: item, size: size, sideways: sideways))
        })
    }
}

/// Turned around, left to right.
private struct MirroredIf: ViewModifier {
    let enabled: Bool

    func body(content: Content) -> some View {
        if enabled { content.scaleEffect(x: -1, y: 1) } else { content }
    }
}

private struct ContinuousReaderPage: View, Equatable {
    let item: ReaderPage
    /// Its width; its height in a strip that goes sideways.
    let size: CGFloat
    let sideways: Bool
    let displayScale: CGFloat
    let fit: PixelFit?
    let retry: Int
    let knownRatio: CGFloat?
    let enhancement: ReaderImageEnhancement?
    let enhanceNow: Bool
    /// Reload Page, from the button under a page still loading after a while.
    let onReload: () -> Void
    let onLoad: (RemoteImageLoadState) -> Void
    @State private var loadedRatio: CGFloat?
    @State private var loading = true
    @State private var slow = false

    /// The same page at the same size: a row isn't made again when another page is read.
    nonisolated static func == (a: Self, b: Self) -> Bool {
        a.item == b.item && a.size == b.size && a.sideways == b.sideways && a.displayScale == b.displayScale && a.fit == b.fit
            && a.retry == b.retry && a.knownRatio == b.knownRatio && a.enhancement == b.enhancement && a.enhanceNow == b.enhanceNow
    }

    /// The row's height (its width, sideways), in whole pixels.
    private var length: CGFloat {
        let ratio = PixelFit.rowRatio(listed: item.aspectRatio, actual: loadedRatio ?? knownRatio ?? item.url.flatMap {
            ReaderStripImages.cachedAspectRatio(for: ReaderStripImages.request(for: $0))
        })
        let pixels = Int((size * displayScale).rounded())
        return CGFloat(sideways ? PixelFit.columnWidth(height: pixels, ratio: ratio) : PixelFit.rowHeight(width: pixels, ratio: ratio))
            / max(displayScale, 1)
    }

    var body: some View {
        Color.clear
            .frame(width: sideways ? length : size, height: sideways ? size : length)
            .overlay {
                RemoteImage(url: item.url, contentMode: .fit, targetWidth: nil, retryOnFailure: true,
                            makeRequest: { ReaderStripImages.request(for: $0) },
                            enhancement: enhancement, enhanceNow: enhanceNow, fit: fit,
                            // Until it's loaded: its thumbnail, from memory.
                            placeholder: item.url.flatMap { ReaderPlaceholders.image(for: $0) }) { state in
                    if case .ready(let size) = state, size.width > 0, size.height > 0 { loadedRatio = size.width / size.height }
                    if case .loading = state { loading = true } else { loading = false }
                    onLoad(state)
                }
                .id(retry)
            }
            .overlay {
                // Still not there after a while: Reload Page, where the page is.
                if loading, slow {
                    Button("Reload Page", systemImage: "arrow.clockwise", action: onReload)
                        .buttonStyle(.bordered)
                        .buttonBorderShape(.capsule)
                        .tint(.white)
                        .transition(.opacity)
                }
            }
            .animation(.easeOut(duration: 0.25), value: slow && loading)
            .task(id: retry) {
                slow = false
                loading = true
                try? await Task.sleep(for: .seconds(10))
                if !Task.isCancelled { slow = true }
            }
            .onAppear { if item.url == nil { onLoad(.failed) } }
    }
}

/// The strip's two-finger pinch, on its scroll view: while the fingers move
/// the strip is scaled as a picture around them (smooth); when they lift,
/// [onEnd] gets the new width and the pages are laid out at it.
@MainActor
final class StripPinch: NSObject, UIGestureRecognizerDelegate {
    var currentScale: () -> CGFloat = { 1 }
    /// The smallest and largest scale.
    var range: () -> (CGFloat, CGFloat) = { (1, 1) }
    var onEnd: (CGFloat) -> Void = { _ in }
    private weak var scroll: UIScrollView?
    private var start: CGFloat = 1
    private var anchor: CGPoint?
    private var pinching: CGPoint?

    var isAttached: Bool { scroll != nil }

    func attach(to scroll: UIScrollView) {
        guard self.scroll !== scroll else { return }
        self.scroll = scroll
        let recognizer = UIPinchGestureRecognizer(target: self, action: #selector(pinched(_:)))
        recognizer.delegate = self
        scroll.addGestureRecognizer(recognizer)
    }

    /// Where the fingers were (on screen, in the strip's view), for the resize that follows; once.
    func takeAnchor() -> CGPoint? {
        defer { anchor = nil }
        return anchor
    }

    @objc private func pinched(_ recognizer: UIPinchGestureRecognizer) {
        guard let scroll else { return }
        switch recognizer.state {
        case .began:
            start = currentScale()
            let point = recognizer.location(in: scroll)
            pinching = CGPoint(x: point.x - scroll.bounds.minX, y: point.y - scroll.bounds.minY)
        case .changed:
            guard let pinching else { return }
            let (low, high) = range()
            // Past the limits it gives way less and less (it settles back on lifting).
            let wanted = start * recognizer.scale
            let shown: CGFloat
            if wanted < low {
                shown = low * pow(wanted / low, 0.3)
            } else if wanted > high {
                shown = high * pow(wanted / high, 0.3)
            } else {
                shown = wanted
            }
            let factor = shown / max(start, 0.001)
            let dx = pinching.x - scroll.bounds.width / 2
            let dy = pinching.y - scroll.bounds.height / 2
            scroll.transform = CGAffineTransform(translationX: dx, y: dy).scaledBy(x: factor, y: factor).translatedBy(x: -dx, y: -dy)
        case .ended, .cancelled, .failed:
            let (low, high) = range()
            var next = min(max(start * recognizer.scale, low), high)
            // Almost the usual size: the usual size.
            if abs(next - 1) < 0.04 { next = 1 }
            if abs(next - start) < 0.001 {
                UIView.animate(withDuration: 0.25) { scroll.transform = .identity }
            } else {
                anchor = pinching
                onEnd(next)
            }
            pinching = nil
        default:
            break
        }
    }

    func gestureRecognizer(_ gestureRecognizer: UIGestureRecognizer,
                           shouldRecognizeSimultaneouslyWith other: UIGestureRecognizer) -> Bool {
        true
    }
}
