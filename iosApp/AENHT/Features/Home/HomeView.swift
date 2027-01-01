import Shared
import SwiftUI

struct HomeView: View {
    @Environment(AppSettings.self) private var settings
    /// Opens nhentai's random gallery (the die at the top right) in this tab's stack.
    @Environment(\.openRoute) private var openRoute
    /// The rows pinned above the feed (Settings › General › Pinned Rows), as loaded.
    @State private var rows: [HomeRow: [GalleryItem]] = [:]
    @State private var nhFeed = Self.newNhFeed()
    @State private var ehFeed = GalleryFeed.eh {
        AppSettings.shared.ehHomeList.source(language: AppSettings.shared.homeLanguage)
    }

    private static func newNhFeed() -> GalleryFeed {
        #if DEBUG
        if ReaderFixture.home { return GalleryFeed { _ in FeedPage(items: await ReaderFixture.galleries(), next: nil, total: 240) } }
        #endif
        return GalleryFeed.nh { page in
            let settings = AppSettings.shared
            return try await NHClient.shared.galleries(
                query: settings.homeLanguage.queryTerm ?? "",
                sort: settings.homeSort,
                page: page
            )
        }
    }

    private var feed: GalleryFeed { settings.currentSite == .ehentai ? ehFeed : nhFeed }
    /// The search shows over the feed.
    @State private var searching = false
    /// Whether the feed's header is under the bar. Read by the bar's buttons
    /// only: the page and its cells aren't drawn again when it changes.
    @State private var dock = HomeDock()

    /// Wide (a tablet held sideways): the two pinned rows show side by side.
    @State private var wide = false
    @State private var randomTask: Task<Void, Never>?
    @State private var randomRequest: UUID?
    @State private var randomError: String?

    private struct PinnedRow: Identifiable {
        let row: HomeRow
        let items: [GalleryItem]
        var id: String { row.rawValue }
    }

    /// The pinned rows that have something to show; they follow the filter rules like the feed under them.
    private var pinnedRows: [PinnedRow] {
        settings.homeRows(for: settings.currentSite).compactMap { row in
            guard let items = rows[row] else { return nil }
            let visible = Filters.shared.visible(items)
            return visible.isEmpty ? nil : PinnedRow(row: row, items: visible)
        }
    }

    var body: some View {
        GalleryList(
            blocks: [
                // The pinned rows and the feed's header (its bottom is where the header docks in the bar).
                ProcessInfo.processInfo.arguments.contains("--unkept") ? .view("header") { header } : .keptView("header") { header },
                .cards("feed", feed.items),
                .view("footer") {
                    VStack(spacing: 0) {
                        FeedPlaceholder(feed: feed)
                        FeedFooter(feed: feed)
                    }
                },
            ],
            onItemAppear: { item in Task { await feed.loadMoreIfNeeded(after: item) } },
            refresh: { await reload() },
            tab: .home,
            tabTapEnabled: !searching,
            onScroll: { offset, headerBottom in
                // The bar's bottom edge, in the feed's coordinates, is past the header.
                let under = offset > headerBottom - 4
                if under != dock.docked { withAnimation(.smooth(duration: 0.25)) { dock.docked = under } }
            }
        )
        .onGeometryChange(for: Bool.self) { WideGalleryPage.fits($0.size) } action: { wide = $0 }
        // The system bar (with its soft edge over the content): the site's
        // name in the middle (a menu that switches the site). The feed's
        // header (sort, language, search) sits above the feed and moves into
        // the bar once it has scrolled under it.
        .navigationTitle(settings.currentSite.displayName)
        .navigationBarTitleDisplayMode(.inline)
        // The title's menu switches the site: with one site on, there is no menu (and no arrow).
        .modifier(SiteTitleMenu(sites: settings.enabledSites, current: settings.currentSite) { settings.homeSite = $0 })
        .modifier(BarSwitch(new: HomeBarButtons(dock: dock, showsRandom: settings.currentSite == .nhentai, loadingRandom: randomRequest != nil,
                                 onSearch: startSearch, onRandom: openRandom), old: OldHomeBarButtons(dock: dock, showsRandom: settings.currentSite == .nhentai, loadingRandom: randomRequest != nil,
                                 onSearch: startSearch, onRandom: openRandom)))
        .inlineSearch($searching)
        .task {
            if !feed.hasLoaded { await reload() }
        }
        .onDisappear { cancelRandom() }
        .onChange(of: settings.currentSite) { cancelRandom() }
        .alert("Couldn't Load", isPresented: Binding(
            get: { randomError != nil },
            set: { if !$0 { randomError = nil } }
        )) {
            Button("Retry") { openRandom() }
            Button("Cancel", role: .cancel) { randomError = nil }
        } message: {
            Text(randomError ?? "")
        }
        .onChange(of: settings.homeLanguage) { Task { await feed.reload() } }
        .onChange(of: settings.homeSort) { Task { await nhFeed.reload() } }
        .onChange(of: settings.ehHomeList) { Task { await ehFeed.reload() } }
        .onChange(of: settings.useExHentai) {
            // ExHentai's lists are other galleries.
            rows = rows.filter { $0.key.site != .ehentai }
            Task {
                async let rows: Void = loadRows()
                await ehFeed.reload()
                await rows
            }
        }
        .onChange(of: settings.homeRowsRaw) { Task { await loadRows() } }
        .onChange(of: settings.currentSite) { Task { if !feed.hasLoaded { await reload() } } }
    }

    /// The pinned rows, then the feed's header (sort, language, search).
    private var header: some View {
        VStack(alignment: .leading, spacing: 0) {
            let pinned = pinnedRows
            if wide, settings.tabletHome, pinned.count == 2 {
                // Wide (a tablet held sideways): the two rows side by side.
                HStack(alignment: .top, spacing: 12) {
                    ForEach(Array(pinned.enumerated()), id: \.element.id) { index, entry in
                        // Each row scrolls inside its own half, cut off where the halves meet.
                        VStack(alignment: .leading, spacing: 0) {
                            SectionTitle(title: LocalizedStringKey(entry.row.titleKey))
                            PopularRow(items: entry.items, cutEdges: index == 0 ? .trailing : .leading)
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)
                    }
                }
            } else {
                ForEach(pinned) { entry in
                    SectionTitle(title: LocalizedStringKey(entry.row.titleKey))
                    PopularRow(items: entry.items)
                }
            }
            FeedHeader { startSearch() }
        }
    }

    private func startSearch() {
        searching = true
    }

    private func cancelRandom() {
        randomRequest = nil
        randomTask?.cancel()
        randomTask = nil
        randomError = nil
    }

    private func openRandom() {
        guard randomRequest == nil, settings.currentSite == .nhentai else { return }
        let request = UUID()
        randomRequest = request
        randomError = nil
        randomTask = Task { @MainActor in
            defer {
                if randomRequest == request {
                    randomRequest = nil
                    randomTask = nil
                }
            }
            do {
                let id = try await NHClient.shared.randomID()
                guard !Task.isCancelled, randomRequest == request, settings.currentSite == .nhentai else { return }
                openRoute?(.nh(GalleryRoute(id: id, preview: nil)))
            } catch {
                guard !Task.isCancelled, randomRequest == request, settings.currentSite == .nhentai else { return }
                randomError = ErrorText.of(error)
            }
        }
    }

    private func reload() async {
        let current = feed
        async let list: Void = current.reload()
        await loadRows()
        await list
    }

    private func loadRows() async {
        let wanted = settings.homeRows(for: settings.currentSite)
        await withTaskGroup(of: (HomeRow, [GalleryItem]?).self) { group in
            for row in wanted {
                group.addTask { (row, try? await Self.load(row)) }
            }
            // All rows show together, not one after the other.
            var loaded: [HomeRow: [GalleryItem]] = [:]
            for await (row, items) in group {
                if let items { loaded[row] = items }
            }
            withAnimation(.smooth(duration: 0.25)) { rows.merge(loaded) { _, new in new } }
        }
    }

    private static func load(_ row: HomeRow) async throws -> [GalleryItem] {
        #if DEBUG
        if ReaderFixture.home { return Array(await ReaderFixture.galleries(row.titleKey).prefix(25)) }
        #endif
        switch row {
        case .nhPopular: return try await NHClient.shared.popular()
        case .nhToday: return try await NHClient.shared.galleries(query: "", sort: .popularToday, page: 1).result
        case .nhWeek: return try await NHClient.shared.galleries(query: "", sort: .popularWeek, page: 1).result
        case .nhMonth: return try await NHClient.shared.galleries(query: "", sort: .popularMonth, page: 1).result
        case .nhAll: return try await NHClient.shared.galleries(query: "", sort: .popular, page: 1).result
        case .ehPopular: return try await EhService.shared.list(Bridge.shared.popular(), cursor: nil).items
        case .ehDay: return try await EhService.shared.list(Bridge.shared.toplist(period: 0), cursor: nil).items
        case .ehMonth: return try await EhService.shared.list(Bridge.shared.toplist(period: 1), cursor: nil).items
        case .ehYear: return try await EhService.shared.list(Bridge.shared.toplist(period: 2), cursor: nil).items
        case .ehAll: return try await EhService.shared.list(Bridge.shared.toplist(period: 3), cursor: nil).items
        }
    }
}

/// The feed's header (sort, language, search) has scrolled under the
/// navigation bar: its buttons show in the bar instead.
@MainActor @Observable
private final class HomeDock {
    var docked = false
}

/// Home's bar buttons: the feed's own once its header is under the bar,
/// nhentai's random gallery before. All of them are always in the bar and only
/// fade: a bar that gets other buttons is laid out again, in the middle of the scrolling.
private struct HomeBarButtons: ViewModifier {
    let dock: HomeDock
    let showsRandom: Bool
    let loadingRandom: Bool
    let onSearch: () -> Void
    let onRandom: () -> Void

    @Environment(AppSettings.self) private var settings

    func body(content: Content) -> some View {
        if #available(iOS 26.0, *) {
            // Glass of their own: the bar's would show around the hidden ones too.
            content.barToolbar {
                ToolbarItem(placement: .topBarLeading) { sort }.sharedBackgroundVisibility(.hidden)
                ToolbarItem(placement: .topBarTrailing) { trailing }.sharedBackgroundVisibility(.hidden)
            }
        } else {
            content.barToolbar {
                ToolbarItem(placement: .topBarLeading) { sort }
                ToolbarItem(placement: .topBarTrailing) { trailing }
            }
        }
    }

    private var sort: some View {
        BarPart(dock: dock, whenDocked: true,
                key: settings.currentSite == .ehentai ? settings.ehHomeList.rawValue : settings.homeSort.rawValue) {
            SortMenu(compact: true)
                .padding(.horizontal, 10)
                .frame(height: 44)
        }
    }

    private var trailing: some View {
        ZStack(alignment: .trailing) {
            if showsRandom {
                BarPart(dock: dock, whenDocked: false, key: "\(loadingRandom)") {
                    Button(action: onRandom) {
                        Group {
                            if loadingRandom {
                                ProgressView().accessibilityLabel("Random Gallery")
                            } else {
                                Label("Random Gallery", systemImage: "dice")
                            }
                        }
                        .modifier(BarIcon())
                    }
                    .disabled(loadingRandom)
                }
            }
            BarPart(dock: dock, whenDocked: true, key: "") {
                HStack(spacing: 0) {
                    LanguageMenu(compact: true)
                    Button(action: onSearch) {
                        Label("Search", systemImage: "magnifyingglass").offset(y: -0.5).modifier(BarIcon(pair: .leading))
                    }
                }
            }
        }
    }
}

/// An icon in the bar, the size and place the system gives it.
private struct BarIcon: ViewModifier {
    /// One of two on the same glass: the side its neighbor is on.
    var pair: Edge.Set = []

    func body(content: Content) -> some View {
        content
            .labelStyle(.iconOnly)
            .font(.system(size: 17, weight: .medium))
            .imageScale(.large)
            .foregroundStyle(.primary)
            .frame(width: pair.isEmpty ? 44 : 48, height: 44)
            .padding(pair, 4)
            .contentShape(Rectangle())
    }
}

/// Bar buttons on their glass, there while the feed's header is (or isn't) under the bar.
/// [key]: what their size depends on.
private struct BarPart<Content: View>: View {
    let dock: HomeDock
    let whenDocked: Bool
    let key: String
    @ViewBuilder let content: () -> Content

    @Environment(AppSettings.self) private var settings

    var body: some View {
        let shown = dock.docked == whenDocked
        BarHost(key: key, shown: shown) {
            content()
                .modifier(BarGlass())
                .opacity(shown ? 1 : 0)
                .animation(.smooth(duration: 0.25), value: shown)
                .accessibilityHidden(!shown)
                .environment(settings)
        }
        .accessibilityHidden(!shown)
    }
}

private struct BarGlass: ViewModifier {
    func body(content: Content) -> some View {
        if #available(iOS 26.0, *) {
            content.buttonStyle(.plain).glassEffect(.regular.interactive(), in: Capsule())
        } else {
            content.buttonStyle(.plain)
        }
    }
}

/// Puts its content in the bar as it is: the bar makes buttons of its own out
/// of SwiftUI's, which don't fade.
private struct BarHost<Content: View>: UIViewRepresentable {
    let key: String
    let shown: Bool
    @ViewBuilder let content: () -> Content

    private var configuration: some UIContentConfiguration {
        UIHostingConfiguration { content().tint(.primary) }
            .margins(.all, 0)
            .minSize(width: 0, height: 0)
    }

    func makeUIView(context: Context) -> BarHostView {
        let view = BarHostView(configuration)
        view.shows(shown)
        return view
    }

    func updateUIView(_ view: BarHostView, context: Context) {
        view.hosted.configuration = configuration
        view.shows(shown)
    }

    func sizeThatFits(_ proposal: ProposedViewSize, uiView: BarHostView, context: Context) -> CGSize? {
        uiView.intrinsicContentSize
    }
}

private final class BarHostView: UIView {
    let hosted: any UIView & UIContentView

    init(_ configuration: some UIContentConfiguration) {
        hosted = configuration.makeContentView()
        super.init(frame: .zero)
        hosted.backgroundColor = .clear
        // The glass's edge and its press reach a little outside.
        clipsToBounds = false
        hosted.clipsToBounds = false
        addSubview(hosted)
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    private var shown: Bool?

    /// Faded out (by SwiftUI), it takes no touches and isn't read out.
    func shows(_ shown: Bool) {
        guard shown != self.shown else { return }
        self.shown = shown
        isUserInteractionEnabled = shown
        if shown {
            hosted.isHidden = false
        } else {
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.4) { [weak self] in
                if self?.shown == false { self?.hosted.isHidden = true }
            }
        }
    }

    override var intrinsicContentSize: CGSize { hosted.systemLayoutSizeFitting(UIView.layoutFittingCompressedSize) }

    override func layoutSubviews() {
        super.layoutSubviews()
        hosted.frame = bounds
    }
}

private struct OldHomeBarButtons: ViewModifier {
    let dock: HomeDock
    let showsRandom: Bool
    let loadingRandom: Bool
    let onSearch: () -> Void
    let onRandom: () -> Void

    func body(content: Content) -> some View {
        content.barToolbar {
            if dock.docked {
                ToolbarItem(placement: .topBarLeading) {
                    SortMenu(compact: true)
                }
                ToolbarItemGroup(placement: .topBarTrailing) {
                    LanguageMenu(compact: true, old: true)
                    Button(action: onSearch) {
                        Label("Search", systemImage: "magnifyingglass")
                    }
                }
            } else if showsRandom {
                ToolbarItem(placement: .topBarTrailing) {
                    Button(action: onRandom) {
                        if loadingRandom {
                            ProgressView().accessibilityLabel("Random Gallery")
                        } else {
                            Label("Random Gallery", systemImage: "dice")
                        }
                    }
                    .disabled(loadingRandom)
                }
            }
        }
    }
}

/// The feed's header: the sort (a button that switches it, with the
/// language under it), and on the right the language and search buttons.
/// Scrolled under the navigation bar, the same buttons show in the bar.
private struct FeedHeader: View {
    let onSearch: () -> Void

    var body: some View {
        HStack(alignment: .center, spacing: 10) {
            SortMenu(compact: false)
            Spacer(minLength: 0)
            LanguageMenu(compact: false)
            CircleButton(systemImage: "magnifyingglass", label: "Search", tint: .primary, action: onSearch)
        }
        .padding(.horizontal)
        .padding(.top, 20)
        .padding(.bottom, 10)
    }
}

/// Switches the Home feed's sort: the section title, or a small button in
/// the navigation bar.
private struct SortMenu: View {
    let compact: Bool

    @Environment(AppSettings.self) private var settings

    var body: some View {
        @Bindable var settings = settings
        let title = settings.currentSite == .ehentai ? settings.ehHomeList.title : settings.homeSort.title
        Menu {
            if settings.currentSite == .ehentai {
                Picker("Lists", selection: $settings.ehHomeList) {
                    ForEach(EhHomeList.allCases.prefix(3)) { Text($0.title).tag($0) }
                }
                Picker("Toplists", selection: $settings.ehHomeList) {
                    ForEach(EhHomeList.allCases.dropFirst(3)) { Text($0.title).tag($0) }
                }
            } else {
                Picker("Sort", selection: $settings.homeSort) {
                    ForEach(SearchSort.allCases) { Text($0.title).tag($0) }
                }
            }
        } label: {
            if compact {
                HStack(spacing: 4) {
                    Text(title)
                        .font(.subheadline.weight(.semibold))
                    Image(systemName: "chevron.down")
                        .font(.caption.weight(.bold))
                }
            } else {
                VStack(alignment: .leading, spacing: 2) {
                    HStack(spacing: 6) {
                        Text(title)
                            .font(.title2.bold())
                            .foregroundStyle(.primary)
                        Image(systemName: "chevron.down")
                            .font(.subheadline.weight(.bold))
                            .foregroundStyle(.secondary)
                    }
                    Text(settings.homeLanguage.title)
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                }
                .contentShape(Rectangle())
            }
        }
        .buttonStyle(.plain)
        .accessibilityLabel(Text("Sort"))
    }
}

/// The Home feed's language: a round button in the header, a bar button
/// when docked.
private struct LanguageMenu: View {
    let compact: Bool
    var old = false

    @Environment(AppSettings.self) private var settings

    var body: some View {
        @Bindable var settings = settings
        Menu {
            Picker("Language", selection: $settings.homeLanguage) {
                ForEach(LanguageFilter.allCases) { Text($0.title).tag($0) }
            }
        } label: {
            if old {
                Label("Language", systemImage: "globe")
            } else if compact {
                Label("Language", systemImage: "globe").modifier(BarIcon(pair: .trailing))
            } else {
                Image(systemName: "globe")
                    .font(.system(size: 17, weight: .semibold))
                    .foregroundStyle(.primary)
                    .frame(width: 44, height: 44)
                    .contentShape(Circle())
            }
        }
        .accessibilityLabel(Text("Language"))
        .modifier(OptionalCircleGlass(enabled: !compact))
    }
}

private struct OptionalCircleGlass: ViewModifier {
    let enabled: Bool

    func body(content: Content) -> some View {
        if enabled {
            content.modifier(CircleGlassStyle())
        } else {
            content
        }
    }
}

/// Section heading in the style of the App Store / Music.
/// A section title with a link on the right ("See All"), the same on
/// every page. Tapping the title itself runs [onTitleTap] when given.
struct SectionHeader<Trailing: View>: View {
    let title: LocalizedStringKey
    var onTitleTap: (() -> Void)? = nil
    @ViewBuilder let trailing: () -> Trailing

    var body: some View {
        HStack(alignment: .firstTextBaseline) {
            SectionTitle(title: title)
                .fixedSize()
                .contentShape(Rectangle())
                .onTapGesture { onTitleTap?() }
            Spacer(minLength: 8)
            trailing()
                .font(.subheadline.weight(.medium))
                .lineLimit(1)
                .padding(.trailing)
        }
    }
}

struct SectionTitle: View {
    let title: LocalizedStringKey
    var subtitle: String? = nil

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(title)
                .font(.title2.bold())
            if let subtitle {
                Text(subtitle)
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
            }
        }
        .padding(.horizontal)
        .padding(.top, 20)
        .padding(.bottom, 10)
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

/// Horizontally scrolling row of covers.
struct PopularRow: View {
    let items: [GalleryItem]
    /// Where the row is cut off (next to the other half of a wide page), not at the screen's edge.
    var cutEdges: Edge.Set = []

    @Environment(\.horizontalSizeClass) private var sizeClass

    var body: some View {
        let width: CGFloat = sizeClass == .regular ? 170 : 132
        ScrollView(.horizontal) {
            LazyHStack(alignment: .top, spacing: 12) {
                ForEach(items) { item in
                    GalleryCard(item: item, style: .grid)
                        .frame(width: width)
                }
            }
            .scrollTargetLayout()
            .padding(.horizontal)
        }
        .scrollIndicators(.hidden)
        .scrollTargetBehavior(.viewAligned)
        // The covers are 3:4.
        .cutCards(cutEdges, imageHeight: width * 4 / 3)
    }
}

/// The site switch: the site's name in the middle of the bar, white and bold
/// (it names the site), a menu of the sites in the system's glass button
/// style, like the bar's own buttons. At the button's own size: a taller
/// capsule than the bar gives the middle was cut off by the bar once the
/// menu had grown out of it and back. Only when there is a site to switch
/// to; otherwise just the title.
private struct SiteTitleMenu: ViewModifier {
    let sites: [SiteKind]
    let current: SiteKind
    let select: (SiteKind) -> Void

    func body(content: Content) -> some View {
        if sites.count > 1 {
            if #available(iOS 26.0, *) {
                // Its own glass, not the bar's shared background around it too.
                content.barToolbar {
                    ToolbarItem(placement: .principal) { menu }
                        .sharedBackgroundVisibility(.hidden)
                }
            } else {
                content.barToolbar {
                    ToolbarItem(placement: .principal) { menu }
                }
            }
        } else {
            content
        }
    }

    private var menu: some View {
        Menu {
            Picker("Site", selection: Binding(get: { current }, set: select)) {
                ForEach(sites) { Text($0.displayName).tag($0) }
            }
        } label: {
            HStack(spacing: 4) {
                Text(current.displayName)
                    .font(.headline.weight(.bold))
                Image(systemName: "chevron.down")
                    .font(.caption.weight(.bold))
                    .foregroundStyle(.secondary)
            }
            .foregroundStyle(.primary)
            .padding(.horizontal, 4)
        }
        .modifier(SiteGlassButton())
        // White (the label color), not the accent the button style would take.
        .tint(.primary)
        .accessibilityLabel(Text(current.displayName))
    }
}

/// The system's glass button style (iOS 26), like the bar's buttons; a material capsule before.
private struct SiteGlassButton: ViewModifier {
    func body(content: Content) -> some View {
        if #available(iOS 26.0, *) {
            content.menuStyle(.button).buttonStyle(.glass)
        } else {
            content
                .padding(.horizontal, 12)
                .padding(.vertical, 6)
                .background(.regularMaterial, in: Capsule())
        }
    }
}

private struct BarSwitch: ViewModifier {
    let new: HomeBarButtons
    let old: OldHomeBarButtons
    func body(content: Content) -> some View {
        if ProcessInfo.processInfo.arguments.contains("--old-bar") { content.modifier(old) } else { content.modifier(new) }
    }
}
