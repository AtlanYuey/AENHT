import SwiftUI
import UIKit

// MARK: - The list's contents

/// A part of a gallery list, top to bottom: a SwiftUI view across the width
/// (a header, a section title, a footer), or gallery cards in the user's
/// list style.
struct GalleryBlock {
    enum Content {
        case view(AnyView)
        /// A view that stays in the list while it is scrolled away (see `KeptView`).
        case kept(AnyView)
        case cards([GalleryItem])
    }

    let id: String
    let content: Content

    static func view<V: View>(_ id: String, @ViewBuilder _ view: () -> V) -> GalleryBlock {
        GalleryBlock(id: id, content: .view(AnyView(view())))
    }

    static func keptView<V: View>(_ id: String, @ViewBuilder _ view: () -> V) -> GalleryBlock {
        GalleryBlock(id: id, content: .kept(AnyView(view())))
    }

    static func cards(_ id: String, _ items: [GalleryItem]) -> GalleryBlock {
        GalleryBlock(id: id, content: .cards(items))
    }
}

extension EnvironmentValues {
    /// Opens a gallery from a card in a `GalleryList` (its cards are UIKit
    /// cells, out of reach of the navigation stack's links).
    @Entry var openGallery: ((GalleryItem) -> Void)? = nil
}

/// What a card of a `GalleryList` opened.
enum OpenedGallery: Hashable {
    case nh(GalleryRoute)
    case eh(EhGalleryRoute)

    init(_ item: GalleryItem) {
        if item.site == .ehentai {
            self = .eh(EhGalleryRoute(gid: item.id, token: item.token ?? "", preview: item))
        } else {
            self = .nh(GalleryRoute(id: item.id, preview: item))
        }
    }
}

/// A scrolling list of galleries (Home, Favorites, History, search
/// results, Downloads) in a UICollectionView: every card's place is worked
/// out from its cover's shape, so turning the device lays the cards out
/// again in the same moment (in the rotation's animation) and the list
/// stays on the card that was at the top, without going back to the top
/// first or showing an empty frame.
struct GalleryList: View {
    let blocks: [GalleryBlock]
    /// A card is about to show (to load the next page).
    var onItemAppear: (GalleryItem) -> Void = { _ in }
    /// Pull to refresh (none without it).
    var refresh: (() async -> Void)? = nil
    /// The tab whose first page this is: its tab button takes the list to the top, back, or (twice) refreshes.
    var tab: AppTab? = nil
    var tabTapEnabled = true
    /// Its tab was chosen (from another one), while the list is near its top.
    var onTabOpened: (() async -> Void)? = nil
    /// Scrolling down hides the tab bar (Appearance › Hide Tab Bar When Scrolling).
    var hidesBars = true
    /// How far the list is scrolled and where the views over the cards end (Home's header docking in the bar).
    var onScroll: ((_ offset: CGFloat, _ headerBottom: CGFloat) -> Void)? = nil

    @Environment(AppSettings.self) private var settings
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    @Environment(\.openRoute) private var openRoute
    @Environment(\.showsSiteBadge) private var showsSiteBadge
    @State private var chrome = AppChrome.shared

    var body: some View {
        GalleryListRepresentable(
            list: self,
            layout: GalleryListLayoutKey(
                style: settings.listStyle,
                showTags: settings.showTags,
                notes: settings.favoriteNotes,
                columns: [settings.columns(isLandscape: false), settings.columns(isLandscape: true)],
                dynamicType: dynamicTypeSize,
                font: AppFont.shared.family
            ),
            look: GalleryListLook(
                blurCovers: settings.blurCovers,
                translateTags: settings.translateTags,
                tagNames: TagStore.shared.revision,
                siteBadge: showsSiteBadge,
                exHentai: SiteKind.exHentaiActive,
                online: Connectivity.shared.restored
            ),
            tabTap: tab == nil ? nil : chrome.tabTap,
            tabOpened: tab == nil ? nil : chrome.tabOpened
        )
        // Opened in the stack's path, like the links on the gallery's page (RoutedNavigationStack).
        .environment(\.openGallery) { item in openRoute?(OpenedGallery(item)) }
        .ignoresSafeArea(.container)
        .background {
            if let tab { TabNavigationFinder(tab: tab).frame(width: 0, height: 0) }
        }
    }
}

/// What the cards' sizes depend on besides the cards: when it changes, they are measured again.
struct GalleryListLayoutKey: Equatable {
    var style: GalleryListStyle
    var showTags: Bool
    var notes: Bool
    var columns: [Int]
    var dynamicType: DynamicTypeSize
    var font: String?
}

/// What the cards show besides their gallery, at the same size: when it changes, they are drawn again.
struct GalleryListLook: Equatable {
    var blurCovers: Bool
    var translateTags: Bool
    var tagNames: Int
    var siteBadge: Bool
    var exHentai: Bool
    /// The network came back: covers that failed are loaded again.
    var online: Int
}

private struct GalleryListRepresentable: UIViewControllerRepresentable {
    let list: GalleryList
    let layout: GalleryListLayoutKey
    let look: GalleryListLook
    let tabTap: TabTap?
    let tabOpened: TabTap?

    func makeUIViewController(context: Context) -> GalleryListController {
        GalleryListController()
    }

    func updateUIViewController(_ controller: GalleryListController, context: Context) {
        controller.update(list: list, layout: layout, look: look, tabTap: tabTap, tabOpened: tabOpened, environment: context.environment)
    }

    static func dismantleUIViewController(_ controller: GalleryListController, coordinator: ()) {
        controller.disappeared()
    }
}

// MARK: - The collection view

final class GalleryListController: UIViewController, UICollectionViewDelegate {
    private var collectionView: UICollectionView!
    private var dataSource: UICollectionViewDiffableDataSource<String, String>!

    /// The SwiftUI environment the cells' views get (settings, the zoom's namespace, badges…).
    private var environment = EnvironmentValues()
    private var blocks: [GalleryBlock] = []
    /// The card of each card cell, and the view of each view cell, by cell id.
    private var items: [String: GalleryItem] = [:]
    private var views: [String: AnyView] = [:]
    private var layoutKey: GalleryListLayoutKey?
    private var onItemAppear: (GalleryItem) -> Void = { _ in }
    private var refresh: (() async -> Void)?
    private var onScroll: ((CGFloat, CGFloat) -> Void)?
    private var hidesBars = true
    /// The tab whose first page this is (UIViewController's own `tab` is UIKit's).
    private var appTab: AppTab?
    private var tabTapEnabled = true
    private var lastTabTap: TabTap?
    private var lastTabOpened: TabTap?
    /// What of the environment the cells' views show that doesn't reach them
    /// by itself: when it changes (the app comes back and its privacy blur
    /// ends, the theme changes), every cell is drawn again.
    private var cellEnvironment: CellEnvironment?

    private struct CellEnvironment: Equatable {
        var privacy: BackgroundPrivacy
        var colorScheme: ColorScheme
        /// Choosing started or ended (Select): every card shows it, or stops.
        var choosing: ObjectIdentifier?
        var look: GalleryListLook
    }

    /// Each view (the header with its rows, the footer) has cells of its own: scrolled
    /// back to, it's there as it was, not built again in a cell that held a card.
    private var viewCells: [String: UICollectionView.CellRegistration<UICollectionViewCell, String>] = [:]

    /// The views that stay in the list, by cell id.
    private var kept: [String: KeptView] = [:]

    private let metrics = CardMetrics()
    private let bars = ScrollBarsHiding()

    override func loadView() {
        let layout = UICollectionViewCompositionalLayout { [weak self] index, environment in
            self?.section(at: index, environment: environment)
        }
        let list = KeepingCollectionView(frame: .zero, collectionViewLayout: layout)
        list.beforeLayout = { [weak self] in self?.freeKept() }
        list.onLayout = { [weak self] in self?.placeKept() }
        collectionView = list
        collectionView.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        collectionView.backgroundColor = .clear
        // The next cards are built between frames, before they come on screen. One built
        // for another width is drawn again when it shows (willDisplay).
        collectionView.isPrefetchingEnabled = true
        collectionView.delegate = self
        // A tap on a card (see didSelectItemAt).
        collectionView.allowsSelection = true
        collectionView.alwaysBounceVertical = true
        // Only the scrolling direction: the sides' safe area is left to the sections (see section(at:)).
        collectionView.contentInsetAdjustmentBehavior = .scrollableAxes
        collectionView.keyboardDismissMode = .onDrag
        if #available(iOS 26.0, *) {
            // The soft edge under the bars, like the app's SwiftUI lists (SoftScrollEdges), not the flat one.
            collectionView.topEdgeEffect.style = .soft
            collectionView.bottomEdgeEffect.style = .soft
        }
        // In a view of its own: the width change is handled after this view's
        // layout, not inside the collection view's own.
        let root = UIView()
        root.backgroundColor = .clear
        collectionView.frame = root.bounds
        root.addSubview(collectionView)
        view = root

        let cell = UICollectionView.CellRegistration<UICollectionViewCell, String> { [weak self] cell, indexPath, id in
            self?.configure(cell, id: id, at: indexPath)
        }
        dataSource = UICollectionViewDiffableDataSource(collectionView: collectionView) { [weak self] collectionView, indexPath, id in
            collectionView.dequeueConfiguredReusableCell(using: self?.viewCells[id] ?? cell, for: indexPath, item: id)
        }
    }

    override func viewDidAppear(_ animated: Bool) {
        super.viewDidAppear(animated)
        claimScrollEdges(always: true)
    }

    /// The navigation bar's scroll edge (and the iPhone's tab bar) follow this
    /// list: when it appears, or when the list that had them went away (Home's search).
    private func claimScrollEdges(always: Bool) {
        guard view.window != nil else { return }
        var controller: UIViewController? = self
        while let current = controller, !(current.parent is UINavigationController) { controller = current.parent }
        guard let page = controller else { return }
        if always || page.contentScrollView(for: .top) == nil { page.setContentScrollView(collectionView, for: .top) }
        if always || page.contentScrollView(for: .bottom) == nil { page.setContentScrollView(collectionView, for: .bottom) }
    }

    override func viewWillDisappear(_ animated: Bool) {
        super.viewWillDisappear(animated)
        disappeared()
    }

    func disappeared() {
        if hidesBars { bars.reset() }
    }

    // MARK: Updates from SwiftUI

    func update(list: GalleryList, layout: GalleryListLayoutKey, look: GalleryListLook, tabTap: TabTap?, tabOpened: TabTap?, environment: EnvironmentValues) {
        loadViewIfNeeded()
        self.environment = environment
        onItemAppear = list.onItemAppear
        onScroll = list.onScroll
        hidesBars = list.hidesBars
        appTab = list.tab
        tabTapEnabled = list.tabTapEnabled
        setRefresh(list.refresh)

        let relayout = layoutKey != nil && layoutKey != layout
        if relayout { metrics.clear() }
        layoutKey = layout
        let cells = CellEnvironment(privacy: environment.privacyMode, colorScheme: environment.colorScheme,
                                    choosing: environment.gallerySelection.map(ObjectIdentifier.init), look: look)
        let redraw = cellEnvironment != nil && cellEnvironment != cells
        cellEnvironment = cells
        apply(list.blocks, relayout: relayout, redraw: redraw)
        claimScrollEdges(always: false)

        if let tabTap {
            if let last = lastTabTap, last != tabTap, tabTap.tab == appTab { tabTapped() }
            lastTabTap = tabTap
        }
        if let tabOpened {
            // Chosen again: reloaded when near the top (scrolled further down, the place stays).
            if let last = lastTabOpened, last != tabOpened, tabOpened.tab == appTab, let opened = list.onTabOpened {
                let offset = collectionView.contentOffset.y + collectionView.adjustedContentInset.top
                if offset < collectionView.bounds.height * 2 { Task { @MainActor in await opened() } }
            }
            lastTabOpened = tabOpened
        }
    }

    private func setRefresh(_ action: (() async -> Void)?) {
        refresh = action
        if action == nil {
            collectionView.refreshControl = nil
        } else if collectionView.refreshControl == nil {
            let control = UIRefreshControl()
            control.addAction(UIAction { [weak self] action in
                guard let self, let refresh = self.refresh, let control = action.sender as? UIRefreshControl else { return }
                Task { @MainActor in
                    await refresh()
                    control.endRefreshing()
                }
            }, for: .valueChanged)
            collectionView.refreshControl = control
        }
    }

    /// Cell ids: "v|block" for a view, "c|block|gallery" for a card.
    private static func viewID(_ block: String) -> String { "v|\(block)" }
    private static func cardID(_ block: String, _ uid: String) -> String { "c|\(block)|\(uid)" }

    /// [relayout]: the cards' sizes changed; [redraw]: every cell is drawn again (same sizes).
    private func apply(_ newBlocks: [GalleryBlock], relayout: Bool, redraw: Bool) {
        var snapshot = NSDiffableDataSourceSnapshot<String, String>()
        var newItems: [String: GalleryItem] = [:]
        var newViews: [String: AnyView] = [:]
        var changed: [String] = []
        var cardsChanged = false
        for block in newBlocks {
            snapshot.appendSections([block.id])
            switch block.content {
            case let .view(view), let .kept(view):
                let id = Self.viewID(block.id)
                if case .kept = block.content { keep(view, id: id) }
                snapshot.appendItems([id], toSection: block.id)
                newViews[id] = view
                changed.append(id)
                if viewCells[id] == nil {
                    viewCells[id] = UICollectionView.CellRegistration { [weak self] cell, indexPath, id in
                        self?.configure(cell, id: id, at: indexPath)
                    }
                }
            case let .cards(cards):
                var seen = Set<String>()
                var ids: [String] = []
                for card in cards where seen.insert(card.uid).inserted {
                    let id = Self.cardID(block.id, card.uid)
                    ids.append(id)
                    if let old = items[id], old != card {
                        changed.append(id)
                        cardsChanged = true
                    }
                    newItems[id] = card
                }
                snapshot.appendItems(ids, toSection: block.id)
            }
        }
        var current = dataSource.snapshot()
        let sameIDs = snapshot.sectionIdentifiers == current.sectionIdentifiers
            && snapshot.itemIdentifiers == current.itemIdentifiers
        blocks = newBlocks
        items = newItems
        views = newViews
        if sameIDs {
            // The same cells: their views (and changed cards; all of them when their size changed) are shown again.
            let again = relayout || redraw ? current.itemIdentifiers : changed
            if !again.isEmpty { current.reconfigureItems(again) }
            dataSource.apply(current, animatingDifferences: false)
        } else {
            let before = Set(current.itemIdentifiers)
            let again = relayout || redraw ? snapshot.itemIdentifiers : changed
            let existing = again.filter { before.contains($0) }
            if !existing.isEmpty { snapshot.reconfigureItems(existing) }
            // Cards that went (deleted, removed, filtered out): the others slide into
            // place. Pages loaded and a new list come at once (no long animation).
            let after = Set(snapshot.itemIdentifiers)
            let removed = before.subtracting(after).count
            let animate = removed > 0 && removed < 80 && !before.isEmpty && after.isSubset(of: before.union(Set(views.keys)))
            dataSource.apply(snapshot, animatingDifferences: animate && !relayout)
        }
        if relayout || cardsChanged { collectionView.collectionViewLayout.invalidateLayout() }
    }

    // MARK: Kept views

    private func keep(_ view: AnyView, id: String) {
        let view = AnyView(view.modifier(ListCellEnvironment(values: environment)))
        if let kept = kept[id] {
            kept.show(view)
            return
        }
        let new = KeptView(view) { [weak self] in self?.keptResized() }
        kept[id] = new
        collectionView.insertSubview(new, at: 0)
    }

    /// The view has another height (its rows have loaded): the cards move with it.
    private func keptResized() {
        guard view.window != nil else { return collectionView.collectionViewLayout.invalidateLayout() }
        UIView.animate(springDuration: 0.25, bounce: 0) {
            collectionView.collectionViewLayout.invalidateLayout()
            collectionView.layoutIfNeeded()
        }
    }

    private func keptPlace(_ id: String) -> (at: IndexPath, frame: CGRect)? {
        guard let indexPath = dataSource?.indexPath(for: id),
              let frame = collectionView.layoutAttributesForItem(at: indexPath)?.frame else { return nil }
        return (indexPath, frame)
    }

    /// Each kept view in its cell while that is on screen (under the bar's soft edge, like
    /// the other cells), else in the list itself, at the same place.
    private func placeKept() {
        for (id, view) in kept {
            guard let place = keptPlace(id) else { continue }
            var home: UIView = collectionView
            var frame = place.frame
            if frame.intersects(collectionView.bounds), let cell = collectionView.cellForItem(at: place.at), cell.window != nil {
                home = cell
                frame.origin = .zero
            }
            if view.superview !== home { home.insertSubview(view, at: home === collectionView ? 0 : home.subviews.count) }
            if view.frame != frame { view.frame = frame }
        }
    }

    /// Out of its cell before the list takes the cell away: a view that leaves the
    /// window is drawn again when it comes back.
    private func freeKept() {
        for (id, view) in kept where view.superview !== collectionView {
            guard let place = keptPlace(id), !place.frame.intersects(collectionView.bounds) else { continue }
            collectionView.insertSubview(view, at: 0)
            view.frame = place.frame
        }
    }

    // MARK: Cells

    private func configure(_ cell: UICollectionViewCell, id: String, at indexPath: IndexPath) {
        let environment = environment
        // (A kept view is put in its cell by placeKept.)
        if kept[id] != nil { return }
        if let view = views[id] {
            cell.contentConfiguration = UIHostingConfiguration {
                view.modifier(ListCellEnvironment(values: environment))
            }
            .margins(.all, 0)
            return
        }
        guard let item = items[id], let key = layoutKey else { return }
        let width = cardWidth
        builtWidths.setObject(width as NSNumber, forKey: cell)
        switch key.style {
        case .list:
            if drawsNative, id != openedID {
                var card = nativeCard(item, style: .list, fixed: GalleryCard.Fixed(titleLines: 3, titleHeight: 0, footerHeight: nil))
                let row = metrics.rowSizes(environment)
                card.titleStep = row.titles[1] - row.titles[0]
                card.row = row
                cell.contentConfiguration = card
                return
            }
            let values = rememberingOpened(id)
            cell.contentConfiguration = UIHostingConfiguration {
                VStack(spacing: 0) {
                    GalleryRow(item: item).padding(.horizontal)
                    Divider().padding(.leading, 114)
                }
                .modifier(ListCellEnvironment(values: values))
            }
            .margins(.all, 0)
        case .grid, .waterfall, .compact:
            let size = metrics.cardSize(item, style: key.style, width: width, environment: environment, traits: traitCollection)
            if drawsNative, id != openedID {
                var card = nativeCard(item, style: key.style, fixed: size.fixed)
                card.titleStep = metrics.titleStep(environment)
                cell.contentConfiguration = card
                return
            }
            let values = rememberingOpened(id)
            cell.contentConfiguration = UIHostingConfiguration {
                // The cell's size is the layout's: the card fills it.
                GalleryCard(item: item, style: key.style, fixed: size.fixed)
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
                    .modifier(ListCellEnvironment(values: values))
            }
            .margins(.all, 0)
        }
    }

    private func nativeCard(_ item: GalleryItem, style: GalleryListStyle, fixed: GalleryCard.Fixed) -> NativeGalleryCard {
        cardVersion += 1
        var card = NativeGalleryCard(item: item, style: style, fixed: fixed,
                                     showsSiteBadge: environment.showsSiteBadge, version: cardVersion)
        if let note = item.shownNote {
            let environment = environment
            card.note = {
                UIHostingConfiguration {
                    CardNote(note: note, overlay: style == .compact).modifier(ListCellEnvironment(values: environment))
                }.margins(.all, 0)
            }
        }
        if let badge = environment.galleryCoverBadge {
            let environment = environment
            card.overlay = {
                UIHostingConfiguration { badge(item).modifier(ListCellEnvironment(values: environment)) }.margins(.all, 0)
            }
        }
        return card
    }

    /// A SwiftUI card's surroundings: opened, it stays one.
    private func rememberingOpened(_ id: String) -> EnvironmentValues {
        let environment = environment
        var values = environment
        values.openGallery = { [weak self] item in
            self?.openedID = id
            environment.openGallery?(item)
        }
        return values
    }

    /// The cards are drawn by UIKit, except blurred ones, while choosing, and
    /// where the list's menu items are views (Downloads).
    private var drawsNative: Bool {
        #if DEBUG
        if ReaderFixture.isActive, ProcessInfo.processInfo.arguments.contains("--fixture-hosted") { return false }
        #endif
        let look = cellEnvironment?.look
        return environment.privacyMode == .off && look?.blurCovers == false
            && environment.gallerySelection == nil && environment.galleryMenuItems == nil
    }

    private var cardVersion = 0
    /// The card last opened is a SwiftUI one: its gallery's page grows out of it, and goes back into it.
    private var openedID: String?

    private func isNative(_ indexPath: IndexPath) -> Bool {
        collectionView.cellForItem(at: indexPath)?.contentConfiguration is NativeGalleryCard
    }

    func collectionView(_ collectionView: UICollectionView, shouldHighlightItemAt indexPath: IndexPath) -> Bool { isNative(indexPath) }

    func collectionView(_ collectionView: UICollectionView, shouldSelectItemAt indexPath: IndexPath) -> Bool { isNative(indexPath) }

    func collectionView(_ collectionView: UICollectionView, canFocusItemAt indexPath: IndexPath) -> Bool { isNative(indexPath) }

    func collectionView(_ collectionView: UICollectionView, didSelectItemAt indexPath: IndexPath) {
        collectionView.deselectItem(at: indexPath, animated: false)
        guard let id = dataSource.itemIdentifier(for: indexPath), let item = items[id],
              let cell = collectionView.cellForItem(at: indexPath) else { return }
        openedID = id
        configure(cell, id: id, at: indexPath)
        cell.layoutIfNeeded()
        // Once that card is on screen.
        DispatchQueue.main.async { [environment = environment] in environment.openGallery?(item) }
    }

    // MARK: The long press's menu (a SwiftUI card has its own)

    func collectionView(_ collectionView: UICollectionView, contextMenuConfigurationForItemsAt indexPaths: [IndexPath],
                        point: CGPoint) -> UIContextMenuConfiguration? {
        guard let indexPath = indexPaths.first, isNative(indexPath),
              let id = dataSource.itemIdentifier(for: indexPath), let item = items[id] else { return nil }
        let environment = environment
        return UIContextMenuConfiguration(identifier: id as NSString) {
            let cover = UIHostingController(rootView: CoverView(item: item, cornerRadius: 0, targetWidth: 600)
                .frame(width: 280)
                .modifier(ListCellEnvironment(values: environment)))
            cover.preferredContentSize = CGSize(width: 280, height: 280 / item.aspectRatio)
            return cover
        } actionProvider: { _ in
            var parts: [UIMenuElement] = []
            if let select = environment.gallerySelect {
                parts.append(UIAction(title: String(localized: "Select"), image: UIImage(systemName: "checkmark.circle")) { _ in select(item) })
            }
            if let actions = environment.galleryMenuActions?(item), !actions.isEmpty {
                parts.append(UIMenu(options: .displayInline, children: actions.map { action in
                    var attributes: UIMenuElement.Attributes = []
                    if action.destructive { attributes.insert(.destructive) }
                    if action.disabled { attributes.insert(.disabled) }
                    return UIAction(title: action.title, image: UIImage(systemName: action.systemImage), attributes: attributes) { _ in action.run() }
                }))
            }
            parts.append(UIAction(title: String(localized: "Share"), image: UIImage(systemName: "square.and.arrow.up")) { _ in
                ShareSheet.present([item.webURL])
            })
            parts.append(UIAction(title: String(localized: "Copy Link"), image: UIImage(systemName: "link")) { _ in
                UIPasteboard.general.url = item.webURL
            })
            return UIMenu(children: parts)
        }
    }

    private func menuPreview(_ configuration: UIContextMenuConfiguration) -> UITargetedPreview? {
        guard let id = configuration.identifier as? String, let indexPath = dataSource.indexPath(for: id) else { return nil }
        return (collectionView.cellForItem(at: indexPath)?.contentView as? NativeGalleryCardView)?.preview
    }

    func collectionView(_ collectionView: UICollectionView, contextMenuConfiguration configuration: UIContextMenuConfiguration,
                        highlightPreviewForItemAt indexPath: IndexPath) -> UITargetedPreview? { menuPreview(configuration) }

    func collectionView(_ collectionView: UICollectionView, contextMenuConfiguration configuration: UIContextMenuConfiguration,
                        dismissalPreviewForItemAt indexPath: IndexPath) -> UITargetedPreview? { menuPreview(configuration) }

    /// The card width each cell was built at (cells built ahead can be of an older one).
    private let builtWidths = NSMapTable<UICollectionViewCell, NSNumber>.weakToStrongObjects()

    // MARK: Layout

    private static let sideInset: CGFloat = 16
    private static let columnSpacing: CGFloat = 12

    /// The columns for this width: the Card Size setting for the orientation,
    /// fewer in a narrow pane (Split View, Slide Over) rather than cards
    /// narrower than 90 pt.
    private func columnCount(width: CGFloat) -> Int {
        // The screen's sides, not the window's (in Split View the window can be narrow either way);
        // already turned when the layout is worked out during a rotation.
        let screen = view.window?.windowScene?.screen.bounds.size ?? view.bounds.size
        let landscape = screen.width > screen.height
        let wanted = AppSettings.shared.columns(isLandscape: landscape)
        let available = max(0, width - 2 * Self.sideInset)
        guard available > 0 else { return wanted }
        let fit = max(1, Int((available + Self.columnSpacing) / (90 + Self.columnSpacing)))
        return max(1, min(wanted, fit))
    }

    /// The width of one card, as the layout last worked it out (the cells are drawn at it).
    private var cardWidth: CGFloat = 100

    /// The width of one card in a list [width] wide (the safe area's sides already left out).
    private func cardWidth(forListWidth width: CGFloat) -> CGFloat {
        let columns = CGFloat(columnCount(width: width))
        let available = width - 2 * Self.sideInset - (columns - 1) * Self.columnSpacing
        return max(1, floor(available / columns * 2) / 2)
    }

    private func section(at index: Int, environment layoutEnvironment: NSCollectionLayoutEnvironment) -> NSCollectionLayoutSection? {
        guard index < blocks.count, let key = layoutKey else { return nil }
        // Within the safe area at the sides (a phone's notch held sideways), like SwiftUI's lists.
        let safe = collectionView.safeAreaInsets
        let width = layoutEnvironment.container.effectiveContentSize.width - safe.left - safe.right
        let section: NSCollectionLayoutSection
        switch blocks[index].content {
        case .view:
            let size = NSCollectionLayoutSize(widthDimension: .fractionalWidth(1), heightDimension: .estimated(120))
            let group = NSCollectionLayoutGroup.vertical(layoutSize: size, subitems: [NSCollectionLayoutItem(layoutSize: size)])
            section = NSCollectionLayoutSection(group: group)
        case .kept:
            let height = kept[Self.viewID(blocks[index].id)]?.height(width: width) ?? 1
            let size = NSCollectionLayoutSize(widthDimension: .fractionalWidth(1), heightDimension: .absolute(max(1, ceil(height))))
            section = NSCollectionLayoutSection(group: .vertical(layoutSize: size, subitems: [NSCollectionLayoutItem(layoutSize: size)]))
        case .cards:
            let cards = dataSource.snapshot().itemIdentifiers(inSection: blocks[index].id).compactMap { items[$0] }
            if key.style != .list { cardWidth = cardWidth(forListWidth: width) }
            if cards.isEmpty {
                // An empty section still needs a group.
                let size = NSCollectionLayoutSize(widthDimension: .fractionalWidth(1), heightDimension: .absolute(1))
                section = NSCollectionLayoutSection(group: .vertical(layoutSize: size, subitems: [NSCollectionLayoutItem(layoutSize: size)]))
            } else {
                switch key.style {
                case .list:
                    let size = NSCollectionLayoutSize(widthDimension: .fractionalWidth(1), heightDimension: .estimated(130))
                    let group = NSCollectionLayoutGroup.vertical(layoutSize: size, subitems: [NSCollectionLayoutItem(layoutSize: size)])
                    section = NSCollectionLayoutSection(group: group)
                case .grid:
                    section = gridSection(cards, width: width)
                case .waterfall, .compact:
                    section = waterfallSection(cards, style: key.style, width: width)
                }
            }
        }
        section.contentInsetsReference = .safeArea
        return section
    }

    private func gridSection(_ cards: [GalleryItem], width: CGFloat) -> NSCollectionLayoutSection {
        let columns = columnCount(width: width)
        if cards.contains(where: { $0.shownNote != nil }) { return notedGridSection(cards, columns: columns) }
        let height = metrics.cardSize(cards[0], style: .grid, width: cardWidth, environment: environment, traits: traitCollection).height
        let item = NSCollectionLayoutItem(layoutSize: NSCollectionLayoutSize(widthDimension: .absolute(cardWidth), heightDimension: .absolute(height)))
        let group = NSCollectionLayoutGroup.horizontal(
            layoutSize: NSCollectionLayoutSize(widthDimension: .fractionalWidth(1), heightDimension: .absolute(height)),
            repeatingSubitem: item, count: columns
        )
        group.interItemSpacing = .fixed(Self.columnSpacing)
        let section = NSCollectionLayoutSection(group: group)
        section.interGroupSpacing = 18
        section.contentInsets = NSDirectionalEdgeInsets(top: 0, leading: Self.sideInset, bottom: 0, trailing: Self.sideInset)
        return section
    }

    /// The grid with notes under some of its cards: each row is as high as its highest card.
    private func notedGridSection(_ cards: [GalleryItem], columns: Int) -> NSCollectionLayoutSection {
        var frames: [CGRect] = []
        frames.reserveCapacity(cards.count)
        var y: CGFloat = 0
        for row in stride(from: 0, to: cards.count, by: columns) {
            if row > 0 { y += 18 }
            var highest: CGFloat = 0
            for (column, card) in cards[row..<min(row + columns, cards.count)].enumerated() {
                let height = metrics.cardSize(card, style: .grid, width: cardWidth, environment: environment, traits: traitCollection).height
                frames.append(CGRect(x: CGFloat(column) * (cardWidth + Self.columnSpacing), y: y, width: cardWidth, height: height))
                highest = max(highest, height)
            }
            y += highest
        }
        let group = NSCollectionLayoutGroup.custom(
            layoutSize: NSCollectionLayoutSize(widthDimension: .fractionalWidth(1), heightDimension: .absolute(max(1, y)))
        ) { _ in
            frames.map { NSCollectionLayoutGroupCustomItem(frame: $0) }
        }
        let section = NSCollectionLayoutSection(group: group)
        section.contentInsets = NSDirectionalEdgeInsets(top: 0, leading: Self.sideInset, bottom: 0, trailing: Self.sideInset)
        return section
    }

    /// Each card goes to the column that is shortest so far, at the size its cover's shape gives it.
    private func waterfallSection(_ cards: [GalleryItem], style: GalleryListStyle, width: CGFloat) -> NSCollectionLayoutSection {
        let columns = columnCount(width: width)
        let spacing: CGFloat = style == .compact ? Self.columnSpacing : 16
        var heights = Array(repeating: CGFloat(0), count: columns)
        var frames: [CGRect] = []
        frames.reserveCapacity(cards.count)
        for card in cards {
            let column = heights.indices.min { heights[$0] < heights[$1] } ?? 0
            let height = metrics.cardSize(card, style: style, width: cardWidth, environment: environment, traits: traitCollection).height
            let x = CGFloat(column) * (cardWidth + Self.columnSpacing)
            let y = heights[column] == 0 ? 0 : heights[column] + spacing
            frames.append(CGRect(x: x, y: y, width: cardWidth, height: height))
            heights[column] = y + height
        }
        let total = heights.max() ?? 0
        let group = NSCollectionLayoutGroup.custom(
            layoutSize: NSCollectionLayoutSize(widthDimension: .fractionalWidth(1), heightDimension: .absolute(max(1, total)))
        ) { _ in
            frames.map { NSCollectionLayoutGroupCustomItem(frame: $0) }
        }
        let section = NSCollectionLayoutSection(group: group)
        section.contentInsets = NSDirectionalEdgeInsets(top: 0, leading: Self.sideInset, bottom: 0, trailing: Self.sideInset)
        return section
    }

    // MARK: Keeping the place when the width changes

    /// The cell at the top of the list and how far above the top it starts.
    private struct Anchor {
        let id: String
        let offset: CGFloat
    }

    private var anchor: Anchor?
    private var atTop = true
    private var laidOutWidth: CGFloat = 0

    private var topOffset: CGFloat { collectionView.contentOffset.y + collectionView.adjustedContentInset.top }

    /// The cell first on screen: of the cards, the one that starts highest among those still showing.
    private func recordAnchor() {
        atTop = topOffset <= 1
        let top = topOffset
        var best: (at: IndexPath, minY: CGFloat)?
        for indexPath in collectionView.indexPathsForVisibleItems {
            guard let frame = collectionView.layoutAttributesForItem(at: indexPath)?.frame,
                  frame.maxY > top + 1 else { continue }
            if best == nil || frame.minY < best!.minY { best = (indexPath, frame.minY) }
        }
        anchor = best.flatMap { best in
            dataSource.itemIdentifier(for: best.at).map { Anchor(id: $0, offset: best.minY - top) }
        }
    }

    override func viewDidLayoutSubviews() {
        super.viewDidLayoutSubviews()
        let width = collectionView.bounds.width
        let previous = laidOutWidth
        // Set first: laying out again below comes back here.
        laidOutWidth = width
        guard previous > 0, abs(width - previous) > 0.5 else { return }
        // Laid out again at once for the new width, then back to the same cell (in
        // the same pass: during a rotation, inside its animation).
        collectionView.collectionViewLayout.invalidateLayout()
        collectionView.layoutIfNeeded()
        // The cards on screen drawn again at their new size (their titles may take
        // other lines); the others are drawn when they come on screen.
        for indexPath in collectionView.indexPathsForVisibleItems {
            guard let cell = collectionView.cellForItem(at: indexPath),
                  let id = dataSource.itemIdentifier(for: indexPath) else { continue }
            configure(cell, id: id, at: indexPath)
        }
        collectionView.layoutIfNeeded()
        restoreAnchor()
    }

    /// Back to the cell recorded in [anchor] (or the top).
    private func restoreAnchor() {
        let inset = collectionView.adjustedContentInset
        if atTop {
            collectionView.contentOffset.y = -inset.top
            return
        }
        guard let anchor, let indexPath = dataSource.indexPath(for: anchor.id),
              let frame = collectionView.layoutAttributesForItem(at: indexPath)?.frame else { return }
        let maximum = max(-inset.top, collectionView.contentSize.height + inset.bottom - collectionView.bounds.height)
        let target = min(max(frame.minY - anchor.offset - inset.top, -inset.top), maximum)
        if abs(collectionView.contentOffset.y - target) > 0.5 { collectionView.contentOffset.y = target }
    }

    /// The place as the turn starts (the freshest, also when a page was just
    /// closed and its animation is still going), and once more when it has
    /// ended: whatever settled after the new layout (that animation ending,
    /// the bars) doesn't move the list off it.
    override func viewWillTransition(to size: CGSize, with coordinator: UIViewControllerTransitionCoordinator) {
        if abs(collectionView.bounds.width - laidOutWidth) < 0.5, view.window != nil { recordAnchor() }
        let kept = anchor
        let top = atTop
        super.viewWillTransition(to: size, with: coordinator)
        coordinator.animate(alongsideTransition: nil) { [weak self] _ in
            guard let self else { return }
            self.anchor = kept
            self.atTop = top
            self.collectionView.layoutIfNeeded()
            self.restoreAnchor()
        }
    }

    // MARK: Scrolling

    func scrollViewDidScroll(_ scrollView: UIScrollView) {
        // The place is recorded only in a settled layout (not while the width is changing).
        if abs(collectionView.bounds.width - laidOutWidth) < 0.5 { recordAnchor() }
        let inset = collectionView.adjustedContentInset
        if hidesBars {
            bars.update(offset: topOffset, topInset: inset.top,
                        maxOffset: collectionView.contentSize.height + inset.top + inset.bottom - collectionView.bounds.height)
        }
        if let onScroll {
            let cards = blocks.firstIndex { if case .cards = $0.content { true } else { false } } ?? blocks.count
            let header = cards - 1
            let bottom = header >= 0 && header < collectionView.numberOfSections && collectionView.numberOfItems(inSection: header) > 0
                ? collectionView.layoutAttributesForItem(at: IndexPath(item: 0, section: header))?.frame.maxY ?? .infinity
                : .infinity
            onScroll(topOffset, bottom)
        }
    }

    func collectionView(_ collectionView: UICollectionView, willDisplay cell: UICollectionViewCell, forItemAt indexPath: IndexPath) {
        guard let id = dataSource.itemIdentifier(for: indexPath), let item = items[id] else { return }
        if let built = builtWidths.object(forKey: cell), abs(built.doubleValue - cardWidth) > 0.1 {
            configure(cell, id: id, at: indexPath)
        }
        onItemAppear(item)
    }

    // MARK: The tab button

    /// Where the list was when the tab button took it to the top.
    private var savedOffset: CGFloat?
    private var pendingTap: Task<Void, Never>?
    private var lastTopTap = Date.distantPast
    private static let doubleTap: TimeInterval = 0.3

    private func scroll(to offset: CGFloat) {
        let inset = collectionView.adjustedContentInset
        collectionView.setContentOffset(CGPoint(x: 0, y: offset - inset.top), animated: true)
    }

    /// Away from the top, the list goes to the top; at the top, back to where
    /// it was; tapped twice quickly, it refreshes.
    private func tabTapped() {
        guard tabTapEnabled, view.window != nil else { return }
        if pendingTap != nil || Date().timeIntervalSince(lastTopTap) < Self.doubleTap {
            pendingTap?.cancel()
            pendingTap = nil
            lastTopTap = .distantPast
            savedOffset = nil
            scroll(to: 0)
            if let refresh { Task { @MainActor in await refresh() } }
            return
        }
        if topOffset > 1 {
            savedOffset = topOffset
            lastTopTap = Date()
            scroll(to: 0)
            return
        }
        pendingTap = Task { @MainActor [weak self] in
            try? await Task.sleep(for: .seconds(Self.doubleTap))
            guard let self, !Task.isCancelled else { return }
            self.pendingTap = nil
            guard let back = self.savedOffset else { return }
            self.savedOffset = nil
            self.scroll(to: back)
        }
    }
}

// MARK: - Kept views

private final class KeepingCollectionView: UICollectionView {
    var beforeLayout: () -> Void = {}
    var onLayout: () -> Void = {}

    override func layoutSubviews() {
        beforeLayout()
        super.layoutSubviews()
        onLayout()
    }
}

/// A SwiftUI view that stays in the list while it is scrolled away: a cell
/// is taken out and drawn again when it comes back, in the middle of the
/// scrolling (Home's header, with its rows of covers and its buttons).
private final class KeptView: UIView {
    private var hosted: (any UIView & UIContentView)!
    private let onResize: () -> Void
    private var measured: CGSize?

    init(_ view: AnyView, onResize: @escaping () -> Void) {
        self.onResize = onResize
        super.init(frame: .zero)
        hosted = configuration(view).makeContentView()
        hosted.backgroundColor = .clear
        addSubview(hosted)
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    func show(_ view: AnyView) { hosted.configuration = configuration(view) }

    private func configuration(_ view: AnyView) -> some UIContentConfiguration {
        UIHostingConfiguration {
            view
                .fixedSize(horizontal: false, vertical: true)
                .onGeometryChange(for: CGSize.self) { $0.size } action: { [weak self] in self?.resized($0) }
                .frame(maxHeight: .infinity)
        }
        .margins(.all, 0)
    }

    private func resized(_ size: CGSize) {
        // (Not the width it had before a turn.)
        guard let measured, abs(size.width - measured.width) < 0.5, abs(size.height - measured.height) > 0.25 else { return }
        self.measured = size
        setNeedsLayout()
        onResize()
    }

    func height(width: CGFloat) -> CGFloat {
        if let measured, abs(measured.width - width) < 0.5 { return measured.height }
        let size = hosted.systemLayoutSizeFitting(CGSize(width: width, height: UIView.layoutFittingCompressedSize.height),
                                                  withHorizontalFittingPriority: .required, verticalFittingPriority: .fittingSizeLevel)
        measured = CGSize(width: width, height: size.height)
        return size.height
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        // (Its own height while its place still grows to it.)
        hosted.frame = CGRect(x: 0, y: 0, width: bounds.width, height: max(bounds.height, measured?.height ?? 0))
    }
}

// MARK: - Card sizes

/// The size of each card, worked out instead of measured on screen: the
/// cover's shape, then the title (one or two lines) and the line of tags
/// and rating, whose heights are measured once (they depend only on the
/// text size). The card is drawn at exactly this size (`GalleryCard.fixed`).
@MainActor
final class CardMetrics {
    struct Size {
        let height: CGFloat
        let fixed: GalleryCard.Fixed
    }

    private var titleHeights: [Int: CGFloat] = [:]
    private var footerHeight: CGFloat?
    private struct TitleKey: Hashable {
        let uid: String
        let text: String
        let width: CGFloat
        let fontSize: CGFloat
    }
    private var lines: [TitleKey: Int] = [:]
    private var notes: [TitleKey: CGFloat] = [:]

    func clear() {
        titleHeights = [:]
        footerHeight = nil
        row = nil
        lines = [:]
        notes = [:]
    }

    func cardSize(_ item: GalleryItem, style: GalleryListStyle, width: CGFloat,
                  environment: EnvironmentValues, traits: UITraitCollection) -> Size {
        let cover = width / item.aspectRatio
        switch style {
        case .compact:
            return Size(height: ceil(cover), fixed: GalleryCard.Fixed(titleLines: 2, titleHeight: 0, footerHeight: nil))
        case .grid:
            let title = max(34, titleHeight(2, environment))
            let note = noteHeight(item, width: width, environment)
            return Size(height: ceil(width * 4 / 3 + 6 + title + (note.map { 6 + $0 } ?? 0)),
                        fixed: GalleryCard.Fixed(titleLines: 2, titleHeight: title, footerHeight: nil, noteHeight: note))
        case .waterfall, .list:
            let count = titleLines(item, width: width, traits: traits)
            let title = titleHeight(count, environment)
            let showsFooter = AppSettings.shared.showTags || (item.rating ?? 0) > 0
            let footer = showsFooter ? measuredFooter(environment) : nil
            let note = noteHeight(item, width: width, environment)
            let height = cover + 6 + title + (footer.map { 6 + $0 } ?? 0) + (note.map { 6 + $0 } ?? 0)
            return Size(height: ceil(height),
                        fixed: GalleryCard.Fixed(titleLines: count, titleHeight: title, footerHeight: footer, noteHeight: note))
        }
    }

    /// The height of a favorite's note under the card, nil without one.
    private func noteHeight(_ item: GalleryItem, width: CGFloat, _ environment: EnvironmentValues) -> CGFloat? {
        guard let note = item.shownNote else { return nil }
        let key = TitleKey(uid: item.uid, text: note, width: width, fontSize: 0)
        if let known = notes[key] { return known }
        let host = UIHostingController(rootView: CardNote(note: note).environment(\.dynamicTypeSize, environment.dynamicTypeSize)
            .environment(\.font, AppFont.shared.family == nil ? nil : .body))
        let height = ceil(host.sizeThatFits(in: CGSize(width: width, height: CGFloat.greatestFiniteMagnitude)).height)
        if notes.count >= 4096 { notes.removeAll(keepingCapacity: true) }
        notes[key] = height
        return height
    }

    /// How many lines (one or two) the card's title takes at [width].
    private func titleLines(_ item: GalleryItem, width: CGFloat, traits: UITraitCollection) -> Int {
        let size = UIFont.preferredFont(forTextStyle: .footnote, compatibleWith: traits).pointSize
        let key = TitleKey(uid: item.uid, text: item.prettyTitle, width: width, fontSize: size)
        if let known = lines[key] { return known }
        let font = AppFont.shared.uiFont(size: size, weight: .medium)
        let text = item.prettyTitle as NSString
        let height = text.boundingRect(with: CGSize(width: width, height: .greatestFiniteMagnitude),
                                       options: [.usesLineFragmentOrigin, .usesFontLeading],
                                       attributes: [.font: font], context: nil).height
        let count = min(2, max(1, Int((height / font.lineHeight).rounded())))
        // Split View can visit many widths; keep measurements bounded over a long session.
        if lines.count >= 4096 { lines.removeAll(keepingCapacity: true) }
        lines[key] = count
        return count
    }

    /// The height of a title of [count] lines, as SwiftUI draws it.
    private func titleHeight(_ count: Int, _ environment: EnvironmentValues) -> CGFloat {
        if let known = titleHeights[count] { return known }
        let sample = Array(repeating: "Ag", count: count).joined(separator: "\n")
        let height = Self.measure(
            Text(sample).font(.footnote.weight(.medium)).lineLimit(count),
            environment
        )
        titleHeights[count] = height
        return height
    }

    /// From one line of a title to the next, as SwiftUI draws it.
    func titleStep(_ environment: EnvironmentValues) -> CGFloat {
        titleHeight(2, environment) - titleHeight(1, environment)
    }

    private var row: GalleryRowSizes?

    func rowSizes(_ environment: EnvironmentValues) -> GalleryRowSizes {
        if let row { return row }
        let titles = (1...3).map { count in
            let sample = Array(repeating: "Ag", count: count).joined(separator: "\n")
            return Self.measureSize(Text(sample).font(.subheadline.weight(.semibold)).lineLimit(count), environment).height
        }
        let label = Self.measureSize(Label(String("8"), systemImage: "doc.on.doc").font(.footnote), environment)
        let text = Self.measureSize(Text(String("8")).font(.footnote), environment)
        let new = GalleryRowSizes(
            titles: titles,
            pages: label.height,
            uploader: text.height,
            // In a cell, the text is a little further from the icon.
            pagesInset: label.width - text.width + 2,
            category: Self.measureSize(Text(String("Ag")).font(.caption2.weight(.semibold)).padding(.vertical, 2), environment).height,
            stars: Self.measureSize(RatingStars(rating: 5), environment)
        )
        row = new
        return new
    }

    /// The height of the line of tags and rating.
    private func measuredFooter(_ environment: EnvironmentValues) -> CGFloat {
        if let footerHeight { return footerHeight }
        let chip = Self.measure(
            Text("tag").font(.caption2.weight(.medium)).padding(.horizontal, 7).padding(.vertical, 3),
            environment
        )
        let rating = Self.measure(RatingBadge(rating: 4.5), environment)
        let height = max(chip, rating)
        footerHeight = height
        return height
    }

    private static func measure<V: View>(_ view: V, _ environment: EnvironmentValues) -> CGFloat {
        ceil(measureSize(view, environment).height)
    }

    private static func measureSize<V: View>(_ view: V, _ environment: EnvironmentValues) -> CGSize {
        let host = UIHostingController(rootView: view.environment(\.dynamicTypeSize, environment.dynamicTypeSize))
        return host.sizeThatFits(in: CGSize(width: 1000, height: CGFloat.greatestFiniteMagnitude))
    }
}

/// What a cell's SwiftUI takes from the list's environment: these values
/// only. A cell is hosted on its own, and giving it the list's whole
/// environment (`\.self`, another host's) broke the system's own use of it:
/// a long press's menu crashed the app.
private struct ListCellEnvironment: ViewModifier {
    let values: EnvironmentValues

    func body(content: Content) -> some View {
        content
            .environment(AppSettings.shared)
            .environment(UserSession.shared)
            .environment(DownloadManager.shared)
            .environment(TagStore.shared)
            .environment(EhSession.shared)
            .environment(\.modelContext, values.modelContext)
            .environment(\.privacyMode, values.privacyMode)
            .environment(\.galleryNamespace, values.galleryNamespace)
            .environment(\.galleryCoverBadge, values.galleryCoverBadge)
            .environment(\.galleryMenuItems, values.galleryMenuItems)
            .environment(\.galleryMenuActions, values.galleryMenuActions)
            .environment(\.showsSiteBadge, values.showsSiteBadge)
            .environment(\.gallerySelection, values.gallerySelection)
            .environment(\.gallerySelect, values.gallerySelect)
            .environment(\.openRoute, values.openRoute)
            .environment(\.openGallery, values.openGallery)
            .environment(\.openReader, values.openReader)
            .environment(\.font, AppFont.shared.family == nil ? nil : .body)
            .tint(AppSettings.shared.accent.color)
    }
}
