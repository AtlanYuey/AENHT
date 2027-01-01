#if DEBUG
import SwiftUI
import UIKit

/// UI tests only (launched with --reader-fixture): the real reader on local
/// pictures, opened from a grid of thumbnails, and what its scroll views do.
enum ReaderFixture {
    static let isActive = ProcessInfo.processInfo.arguments.contains("--reader-fixture")
    /// Home itself, with the list's galleries.
    static let home = isActive && ProcessInfo.processInfo.arguments.contains("--fixture-home")
    /// The search over the list; it finds the list's galleries.
    static let searches = isActive && ProcessInfo.processInfo.arguments.contains("--fixture-search")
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
        settings.showTags = true
        if home {
            settings.homeSite = .nhentai
            settings.homeRowsRaw = "nh-popular,nh-week,eh-day,eh-popular"
        }
        settings.listStyle = arguments.first { $0.hasPrefix("--fixture-style=") }
            .flatMap { GalleryListStyle(rawValue: String($0.dropFirst("--fixture-style=".count))) } ?? .waterfall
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
    static func galleries(_ name: String = "Gallery") -> [GalleryItem] {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("list-fixture", isDirectory: true)
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        let varied = ProcessInfo.processInfo.arguments.contains("--fixture-titles")
        let titles = ["Short", "中文标题测试：这是一个比较长的标题，会占用两行甚至更多的位置来显示", "日本語の長いタイトルのテスト、二行以上になるはずです。もっと長く、もっと長く",
                      "A very long English title with many words that cannot fit into only two lines of one narrow card", "短标题",
                      "한국어 제목 테스트 두 줄 이상이 되어야 합니다 조금 더 길게"]
        return (0..<240).map { index in
            // One is a webtoon: its cover is a long strip.
            let size = CGSize(width: 350, height: index == 3 ? 4200 : 440 + (index * 37) % 120)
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
            var item = GalleryItem(id: 900_000 + index, mediaID: "", title: varied ? titles[index % titles.count] : "\(name) number \(index) with a title that takes about two lines",
                                   thumbnail: nil, thumbnailWidth: Int(size.width), thumbnailHeight: Int(size.height), numPages: 24)
            item.site = .ehentai
            item.token = "t\(index)"
            item.absoluteThumb = url.absoluteString
            item.rating = Double(index % 50) / 10
            item.ehTags = (0..<8).map { "female:tag \((index + $0 * 3) % 30)" }
            item.ehLanguage = "chinese"
            if varied {
                if index % 4 == 1 { item.ehLanguage = nil }
                if index % 5 != 2 { item.uploader = "uploader \(index)" }
                item.restoreEh(language: "", category: ["Doujinshi", "Manga", "Artist CG", "Non-H"][index % 4])
            }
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

/// Scrolls the page by itself at a steady speed (nothing else touches the app)
/// and writes to /tmp/aenht-shots how even that was: --fixture-self=name.
@MainActor
final class SelfScroll: NSObject {
    nonisolated static let name = ProcessInfo.processInfo.arguments.first { $0.hasPrefix("--fixture-self=") }?.split(separator: "=").last.map(String.init)
    nonisolated static var isActive: Bool { name != nil }
    static let shared = SelfScroll()

    private var link: CADisplayLink?
    private weak var scroll: UIScrollView?
    private var began: CFTimeInterval = 0
    private var last: CFTimeInterval = 0
    private var expected: CGFloat = 0
    private var late: [Double] = []
    private var frames = 0
    private var pushed: [String] = []
    private var places: [IndexPath: CGRect] = [:]
    private var moved = 0
    private var step = 0
    private var report: [String] = []
    /// Points per second, down then up, slow and fast.
    private static let speeds: [CGFloat] = ReaderFixture.home ? [400, -400, 400, -400, 900, -900, 900, -900] : [300, -300, 1500, -1500, 3000, -3000]
    /// Home: over the place where its header goes into the bar, and back.
    private static let reach: CGFloat = ReaderFixture.home ? 800 : .infinity
    private var lateAt: [Int] = []

    func start() {
        guard Self.isActive, link == nil else { return }
        DispatchQueue.main.asyncAfter(deadline: .now() + 5) { [self] in
            guard let window = UIApplication.shared.connectedScenes.compactMap({ $0 as? UIWindowScene }).flatMap(\.windows).first(where: \.isKeyWindow) else { return }
            var found: [UIScrollView] = []
            func look(_ view: UIView) {
                if let scroll = view as? UIScrollView { found.append(scroll) }
                view.subviews.forEach(look)
            }
            look(window)
            scroll = found.max { $0.contentSize.height < $1.contentSize.height }
            next()
            link = CADisplayLink(target: self, selector: #selector(tick))
            link?.add(to: .main, forMode: .common)
        }
    }

    static func down() {
        DispatchQueue.main.asyncAfter(deadline: .now() + 4) {
            guard let window = UIApplication.shared.connectedScenes.compactMap({ $0 as? UIWindowScene }).flatMap(\.windows).first(where: \.isKeyWindow) else { return }
            var found: [UIScrollView] = []
            func look(_ view: UIView) { if let s = view as? UIScrollView { found.append(s) }; view.subviews.forEach(look) }
            look(window)
            found.max { $0.contentSize.height < $1.contentSize.height }?.contentOffset.y = CGFloat(Int(ProcessInfo.processInfo.arguments.first { $0.hasPrefix("--down=") }?.split(separator: "=").last ?? "") ?? 700)
            DispatchQueue.main.asyncAfter(deadline: .now() + 2) {
                var lines: [String] = []
                func dump(_ view: UIView, _ depth: Int, _ limit: Int) {
                    lines.append(String(repeating: " ", count: depth) + "\(type(of: view)) \(view.frame) z=\(view.layer.zPosition) hidden=\(view.isHidden) alpha=\(view.alpha) axh=\(view.accessibilityElementsHidden) filters=\(view.layer.filters?.count ?? 0)")
                    if limit > 0 { view.subviews.forEach { dump($0, depth + 1, limit - 1) } }
                }
                if let list = found.max(by: { $0.contentSize.height < $1.contentSize.height }) { dump(list, 0, 3) }
                func bars(_ view: UIView) { if view is UINavigationBar { dump(view, 0, 9) } else { view.subviews.forEach(bars) } }
                bars(window)
                try? lines.joined(separator: "\n").write(toFile: "/tmp/aenht-shots/dump-\(ProcessInfo.processInfo.arguments.joined().suffix(20)).txt", atomically: true, encoding: .utf8)
            }
        }
    }

    private func next() {
        began = 0
        last = 0
        frames = 0
        moved = 0
        late = []
        lateAt = []
        pushed = []
        places = [:]
        BusyFrames.shared.start()
    }

    private var edgeUp = false
    private var edgeWorst = 0.0
    private var ups: [Double] = []
    private var downs: [Double] = []
    private var kept: [String] = []
    private func edge(_ link: CADisplayLink, _ scroll: UIScrollView) {
        let top = -scroll.adjustedContentInset.top
        defer { last = link.timestamp }
        guard last > 0 else { scroll.contentOffset.y = top + 530; return }
        let passed = min(link.timestamp - last, 0.5)
        edgeWorst = max(edgeWorst, passed * 1000)
        let y = scroll.contentOffset.y + (edgeUp ? -600 : 600) * min(passed, 0.034)
        scroll.contentOffset.y = min(max(y, top + 300), top + 530)
        if edgeUp ? y <= top + 300 : y >= top + 530 {
            if edgeUp { ups.append(edgeWorst) } else {
                downs.append(edgeWorst)
                kept.append((scroll as? UICollectionView)?.cellForItem(at: IndexPath(item: 0, section: 0)) != nil ? "1" : "0")
            }
            edgeUp.toggle(); edgeWorst = 0
            let f = { (v: [Double]) in v.map { String(format: "%.0f", $0) }.joined(separator: " ") }
            try? "up \(f(ups))\ndown \(f(downs))\nkept \(kept.joined())\n".write(toFile: "/tmp/aenht-shots/self-\(Self.name ?? "").txt", atomically: true, encoding: .utf8)
            if ups.count >= 60 { link.invalidate() }
        }
    }

    @objc private func tick(_ link: CADisplayLink) {
        guard let scroll else { return }
        if ProcessInfo.processInfo.arguments.contains("--edge") { edge(link, scroll); return }
        guard began > 0 else {
            began = link.timestamp
            last = link.timestamp
            expected = scroll.contentOffset.y
            return
        }
        let passed = link.timestamp - last
        last = link.timestamp
        frames += 1
        if passed > link.duration * 1.5 {
            late.append(passed * 1000)
            lateAt.append(Int(scroll.contentOffset.y + scroll.adjustedContentInset.top))
        }
        // Moved by something else, or a card on screen that changed its place.
        if abs(scroll.contentOffset.y - expected) > 0.6 { pushed.append(String(format: "%.1f", scroll.contentOffset.y - expected)) }
        if let list = scroll as? UICollectionView {
            var now: [IndexPath: CGRect] = [:]
            for path in list.indexPathsForVisibleItems {
                guard let cell = list.cellForItem(at: path) else { continue }
                now[path] = cell.frame
                if let before = places[path], before != cell.frame { moved += 1 }
            }
            places = now
        }
        let speed = Self.speeds[step]
        let top = -scroll.adjustedContentInset.top
        let bottom = min(top + Self.reach, max(top, scroll.contentSize.height + scroll.adjustedContentInset.bottom - scroll.bounds.height))
        // Even steps, whatever the frames took: a late one is seen as a jump, as with a finger.
        let target = min(max(scroll.contentOffset.y + speed * passed, top), bottom)
        scroll.contentOffset.y = target
        expected = scroll.contentOffset.y
        let ended = !ListFixture.paged && (speed > 0 ? target >= bottom : target <= top)
        guard ended || link.timestamp - began > 5 else { return }
        let worst = late.sorted(by: >).prefix(6).map { String(format: "%.0f", $0) }.joined(separator: "/")
        report.append("speed=\(Int(speed)) frames=\(frames) late=\(late.count) lost=\(String(format: "%.0f", late.reduce(0) { $0 + $1 - link.duration * 1000 }))ms worst=\(worst) at=\(lateAt.prefix(8).map(String.init).joined(separator: "/")) moved=\(moved) pushed=\(pushed.count) \(pushed.prefix(5).joined(separator: "/")) | \(BusyFrames.shared.summary)")
        try? report.joined(separator: "\n").appending("\n").write(toFile: "/tmp/aenht-shots/self-\(Self.name ?? "").txt", atomically: true, encoding: .utf8)
        step += 1
        if step == Self.speeds.count { link.invalidate() } else { next() }
    }
}

/// A list of galleries as on Home.
struct ListFixture: View {
    /// Read page by page while it scrolls, as from a site.
    static let paged = ProcessInfo.processInfo.arguments.contains("--fixture-paged")
    @State private var items = ReaderFixture.galleries()
    @State private var searching = false
    @State private var feed = GalleryFeed { cursor in
        try await Task.sleep(for: .milliseconds(400))
        let first = Int(cursor ?? "0") ?? 0
        let all = await ReaderFixture.galleries()
        return FeedPage(items: Array(all.dropFirst(first).prefix(25)), next: first + 25 < all.count ? "\(first + 25)" : nil, total: nil)
    }

    var body: some View {
        RoutedNavigationStack {
            GalleryList(blocks: [
                .view("header") { Text("List fixture").font(.title).padding() },
                .cards("feed", Self.paged ? feed.items : items),
                .view("footer") { if Self.paged { FeedFooter(feed: feed) } },
            ], onItemAppear: { item in if Self.paged { Task { await feed.loadMoreIfNeeded(after: item) } } })
            .task { if Self.paged { await feed.reload() } }
            .navigationTitle("List fixture")
            .navigationBarTitleDisplayMode(.inline)
            .galleryDestinations()
            .environment(\.showsSiteBadge, ProcessInfo.processInfo.arguments.contains("--fixture-titles"))
            .toolbar {
                if ReaderFixture.searches {
                    ToolbarItem(placement: .topBarTrailing) { Button("Search", systemImage: "magnifyingglass") { searching = true } }
                }
            }
            .inlineSearch($searching)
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
        if SelfScroll.isActive { return }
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

/// The reader itself, already open.
private struct OpenedReaderFixture: View {
    @State private var source = ReaderFixture.source()
    @Namespace private var namespace

    var body: some View {
        NavigationStack { ReaderDestination(route: ReaderRoute(source: source, page: 0), namespace: namespace) }
    }
}

struct ReaderFixtureScene: View {

    var body: some View {
        if SelfScroll.isActive {
            Group {
                if ReaderFixture.home {
                    RoutedNavigationStack { HomeView().galleryDestinations() }
                } else if ProcessInfo.processInfo.arguments.contains("--fixture-list") {
                    ListFixture()
                } else {
                    OpenedReaderFixture()
                }
            }
            .onAppear { SelfScroll.shared.start() }
        } else if ReaderFixture.home {
            RoutedNavigationStack { HomeView().galleryDestinations() }.onAppear { if ProcessInfo.processInfo.arguments.contains("--fixture-down") { SelfScroll.down() } }
        } else if ProcessInfo.processInfo.arguments.contains("--fixture-list") {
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
