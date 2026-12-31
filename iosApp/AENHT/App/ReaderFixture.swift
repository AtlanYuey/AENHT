#if DEBUG
import SwiftUI
import UIKit

/// UI tests only (launched with --reader-fixture): the real reader on local
/// pictures, opened from a grid of thumbnails, and what its scroll views do.
enum ReaderFixture {
    static let isActive = ProcessInfo.processInfo.arguments.contains("--reader-fixture")
    /// The reader opened from the right column of the Me tab.
    static let inMe = isActive && ProcessInfo.processInfo.arguments.contains("--fixture-me")

    @MainActor
    static func configure(_ settings: AppSettings) {
        let arguments = ProcessInfo.processInfo.arguments
        settings.readMode = arguments.contains("--fixture-strip") ? .vertical : .leftToRight
        settings.doublePage = arguments.contains("--fixture-single") ? .off : .always
        settings.doublePageCover = false
        settings.swipeTurn = arguments.contains("--fixture-sweep") ? .sweep : .slide
        settings.tapTurn = .slide
        settings.allowSmallerPages = true
        settings.keepContinuousPageSize = false
        settings.continuousPageScale = 1
        settings.superResolution = .off
        settings.autoCrop = false
        // Long enough for a test to reach the controls before they hide.
        settings.readerControlsDelay = 120
        settings.doubleTapTopToStart = !arguments.contains("--fixture-no-top-tap")
        settings.autoReadButton = true
        settings.autoReadSide = .right
        settings.autoReadPinned = arguments.contains("--fixture-auto")
    }

    static func source() -> ReaderSource {
        // Screentones, in pages a little larger than they show on the test iPad (a scale at which plain scaling shows a grid).
        let tone = ProcessInfo.processInfo.arguments.contains("--fixture-tone")
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(tone ? "tone-fixture" : "reader-fixture", isDirectory: true)
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let size = tone ? CGSize(width: 1075, height: 1536) : CGSize(width: 700, height: 1000)
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        let pages = (0..<12).map { index in
            let url = folder.appendingPathComponent("page-\(index).jpg")
            if !FileManager.default.fileExists(atPath: url.path) {
                let image = UIGraphicsImageRenderer(size: size, format: format).image { context in
                    UIColor(hue: CGFloat(index % 6) / 6, saturation: 0.5, brightness: 0.7, alpha: 1).setFill()
                    context.fill(CGRect(origin: .zero, size: size))
                    UIColor.white.setFill()
                    for line in 1...9 { context.fill(CGRect(x: 40, y: 100 * line, width: 620, height: 8)) }
                    if tone { screentone(size, period: 2.4 + Double(index % 4) * 0.4).draw(at: .zero) }
                }
                try? image.jpegData(compressionQuality: 0.8)?.write(to: url, options: .atomic)
            }
            return ReaderPage(index: index, url: url, aspectRatio: size.width / size.height)
        }
        return ReaderSource(testPages: pages)
    }

    /// An even gray made of dots.
    private static func screentone(_ size: CGSize, period: Double) -> UIImage {
        let width = Int(size.width), height = Int(size.height)
        let context = CGContext(data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: width * 4,
                                space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue)!
        let bytes = context.data!.assumingMemoryBound(to: UInt8.self)
        let wave = (0..<(width + height)).map { cos(Double($0) * 0.7071 * 2 * .pi / period) }
        for y in 0..<height {
            for x in 0..<width {
                let value = UInt8(min(255, max(0, 127 + 220 * ((wave[x + y] + wave[abs(x - y)]) / 2 - 0.1))))
                let at = (y * width + x) * 4
                bytes[at] = value
                bytes[at + 1] = value
                bytes[at + 2] = value
            }
        }
        return UIImage(cgImage: context.makeImage()!)
    }

    /// Galleries with covers of their own, for a list as long as Home's.
    static func galleries() -> [GalleryItem] {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("list-fixture", isDirectory: true)
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        return (0..<240).map { index in
            let size = CGSize(width: 350, height: 440 + (index * 37) % 120)
            let url = folder.appendingPathComponent("cover-\(index).jpg")
            if !FileManager.default.fileExists(atPath: url.path) {
                let image = UIGraphicsImageRenderer(size: size, format: format).image { context in
                    for stripe in 0..<20 {
                        UIColor(hue: CGFloat((index * 7 + stripe) % 40) / 40, saturation: 0.6, brightness: 0.8, alpha: 1).setFill()
                        context.fill(CGRect(x: 0, y: CGFloat(stripe) * size.height / 20, width: size.width, height: size.height / 20 + 1))
                    }
                }
                try? image.jpegData(compressionQuality: 0.8)?.write(to: url, options: .atomic)
            }
            var item = GalleryItem(id: 900_000 + index, mediaID: "", title: "Gallery number \(index) with a title that takes about two lines",
                                   thumbnail: nil, thumbnailWidth: Int(size.width), thumbnailHeight: Int(size.height), numPages: 24)
            item.site = .ehentai
            item.token = "t\(index)"
            item.absoluteThumb = url.absoluteString
            item.rating = Double(index % 50) / 10
            item.ehTags = (0..<8).map { "female:tag \((index + $0 * 3) % 30)" }
            item.ehLanguage = "chinese"
            return item
        }
    }
}

/// How long the main thread is busy at a time while something scrolls: more than a frame, and a frame is missed.
@MainActor
final class BusyFrames {
    static let shared = BusyFrames()
    private var observer: CFRunLoopObserver?
    private var began: CFTimeInterval = 0
    private var spans: [Double] = []

    func start() {
        spans = []
        guard observer == nil else { return }
        let activities = CFRunLoopActivity.afterWaiting.rawValue | CFRunLoopActivity.beforeWaiting.rawValue
        observer = CFRunLoopObserverCreateWithHandler(nil, activities, true, .max) { _, activity in
            MainActor.assumeIsolated { BusyFrames.shared.seen(activity) }
        }
        CFRunLoopAddObserver(CFRunLoopGetMain(), observer, .commonModes)
    }

    private func seen(_ activity: CFRunLoopActivity) {
        let now = CACurrentMediaTime()
        if activity == .afterWaiting { began = now } else if began > 0 { spans.append((now - began) * 1000); began = 0 }
    }

    var summary: String {
        let sorted = spans.sorted(by: >)
        func over(_ limit: Double) -> Int { spans.filter { $0 > limit }.count }
        let top = sorted.prefix(5).map { String(format: "%.0f", $0) }.joined(separator: "/")
        return String(format: "busy total=%.0f over8=%d over16=%d over33=%d", spans.reduce(0, +), over(8.3), over(16.6), over(33)) + " worst=\(top)"
    }
}

/// A list of galleries as on Home.
struct ListFixture: View {
    @State private var items = ReaderFixture.galleries()

    var body: some View {
        NavigationStack {
            GalleryList(blocks: [
                .view("header") { Text("List fixture").font(.title).padding() },
                .cards("feed", items),
            ])
            .navigationTitle("List fixture")
            .navigationBarTitleDisplayMode(.inline)
        }
        .overlay(alignment: .bottom) {
            HStack {
                Button("Count") { BusyFrames.shared.start() }.accessibilityIdentifier("busy-start")
                Button("Read") { ReaderDebugMetrics.shared.note(BusyFrames.shared.summary) }.accessibilityIdentifier("busy-read")
            }
            .buttonStyle(.borderedProminent)
            .padding(.bottom, 60)
        }
    }
}

/// The last scroll view the reader moved: its zoom, offset and how far it can
/// go, and the gestures' states. Shown in a UIKit label on the window, so
/// writing it doesn't make SwiftUI draw the reader again (which would itself
/// lay the pages out again in the middle of a gesture).
@MainActor
final class ReaderDebugMetrics {
    static let shared = ReaderDebugMetrics()
    private var metrics = "none"
    private var events: [String] = []
    private weak var label: UILabel?
    private var timer: Timer?
    private weak var scrolled: UIScrollView?

    /// Whether the status bar shows, and how many of the pages' scroll views fade under it.
    private var top: String {
        guard let window = label?.window else { return "" }
        var edges = 0
        func look(_ view: UIView) {
            if #available(iOS 26.0, *), let scroll = view as? UIScrollView, scroll.bounds.height > window.bounds.height / 2,
               !scroll.topEdgeEffect.isHidden { edges += 1 }
            view.subviews.forEach(look)
        }
        look(window)
        let reader = scrolled.map { $0.convert($0.bounds, to: nil) } ?? .zero
        return " left=\(Int(reader.minX)) right=\(Int(window.bounds.width - reader.maxX)) bar=\(window.windowScene?.statusBarManager?.isStatusBarHidden == true ? 0 : 1) edges=\(edges)"
    }

    private func show() {
        if timer == nil {
            timer = Timer.scheduledTimer(withTimeInterval: 0.5, repeats: true) { _ in
                MainActor.assumeIsolated { ReaderDebugMetrics.shared.show() }
            }
        }
        if label == nil, let window = UIApplication.shared.connectedScenes.compactMap({ $0 as? UIWindowScene })
            .flatMap(\.windows).first(where: \.isKeyWindow) {
            let new = UILabel(frame: CGRect(x: 8, y: window.bounds.height - 40, width: window.bounds.width - 16, height: 30))
            new.font = .monospacedSystemFont(ofSize: 9, weight: .regular)
            new.textColor = .yellow
            new.backgroundColor = .black
            new.numberOfLines = 2
            new.isUserInteractionEnabled = false
            new.accessibilityIdentifier = "reader-metrics"
            window.addSubview(new)
            label = new
        }
        label?.superview?.bringSubviewToFront(label!)
        let text = metrics + top + " | " + events.joined(separator: ",")
        label?.text = text
        label?.accessibilityLabel = text
    }

    func event(_ name: String, _ recognizer: UIGestureRecognizer) {
        guard ReaderFixture.isActive else { return }
        let state: String
        switch recognizer.state {
        case .possible: state = "possible"
        case .began: state = "began"
        case .changed: return
        case .ended: state = "ended"
        case .cancelled: state = "CANCELLED"
        case .failed: state = "failed"
        @unknown default: state = "?"
        }
        note("\(name):\(state)")
    }

    func note(_ value: String) {
        guard ReaderFixture.isActive else { return }
        events.append(value)
        if events.count > 14 { events.removeFirst(events.count - 14) }
        show()
    }

    func record(_ scroll: UIScrollView) {
        guard ReaderFixture.isActive else { return }
        scrolled = scroll
        let maxX = max(0, scroll.contentSize.width - scroll.bounds.width)
        let maxY = max(0, scroll.contentSize.height - scroll.bounds.height)
        metrics = String(format: "scale=%.2f x=%.1f y=%.1f maxX=%.1f maxY=%.1f scroll=%d pan=%d",
                         scroll.zoomScale, scroll.contentOffset.x, scroll.contentOffset.y, maxX, maxY,
                         scroll.isScrollEnabled ? 1 : 0, scroll.panGestureRecognizer.isEnabled ? 1 : 0)
        show()
    }
}

/// The thumbnails that open the reader, alone.
struct ReaderFixtureGrid: View {
    @State private var source = ReaderFixture.source()
    @Namespace private var namespace

    var body: some View {
        ScrollView {
            LazyVGrid(columns: Array(repeating: GridItem(.fixed(100)), count: 4)) {
                ForEach(source.pages) { page in
                    NavigationLink(value: ReaderRoute(source: source, page: page.index)) {
                        Color(hue: Double(page.index % 6) / 6, saturation: 0.5, brightness: 0.7)
                            .frame(width: 100, height: 140)
                            .overlay { Text("\(page.index + 1)") }
                            .readerThumbSource(gallery: source.item.transitionKey, page: page.index, namespace)
                    }
                    .accessibilityIdentifier("fixture-page-\(page.index + 1)")
                }
            }
            .padding()
        }
        .navigationTitle("Reader fixture")
        .navigationDestination(for: ReaderRoute.self) { route in
            ReaderDestination(route: route, namespace: namespace)
        }
    }
}

struct ReaderFixtureScene: View {

    var body: some View {
        if ProcessInfo.processInfo.arguments.contains("--fixture-list") {
            ListFixture()
        } else if ReaderFixture.inMe {
            MoreTab()
        } else if ProcessInfo.processInfo.arguments.contains("--fixture-tabs") {
            // As in the app: the tabs' navigation stacks on top of each other, one showing.
            ZStack {
                reader.zIndex(1)
                Group {
                    RoutedNavigationStack { FavoritesView().galleryDestinations() }
                    RoutedNavigationStack { HistoryView().galleryDestinations() }
                    // Two columns on an iPad held sideways.
                    MoreTab()
                }
                .opacity(0)
                .allowsHitTesting(false)
                .accessibilityHidden(true)
            }
        } else {
            reader
        }
    }

    private var reader: some View {
        NavigationStack { ReaderFixtureGrid() }
    }
}
#endif
