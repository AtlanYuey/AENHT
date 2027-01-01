import Shared
import SwiftUI
import UIKit

extension EnvironmentValues {
    /// Namespace for the zoom transition from a gallery card to its page.
    @Entry var galleryNamespace: Namespace.ID? = nil
    /// Drawn over a gallery's cover in cards and rows (download or reading progress).
    @Entry var galleryCoverBadge: ((GalleryItem) -> AnyView)? = nil
    /// More items for a gallery's context menu (Delete in History and Downloads).
    @Entry var galleryMenuItems: ((GalleryItem) -> AnyView)? = nil
    /// The same as plain actions (Remove in Favorites and History), for the cards drawn by UIKit too.
    @Entry var galleryMenuActions: ((GalleryItem) -> [GalleryMenuAction])? = nil
    /// Lists that mix both sites mark each cover with NH / EH (top right).
    @Entry var showsSiteBadge: Bool = false
    /// The list's galleries chosen while choosing (Favorites, History: Select); nil otherwise.
    @Entry var gallerySelection: GallerySelection? = nil
    /// Starts choosing with this gallery chosen (Select in the context menu); nil where the list can't.
    @Entry var gallerySelect: ((GalleryItem) -> Void)? = nil
}

/// An item a list adds to its galleries' context menus.
struct GalleryMenuAction {
    let title: String
    let systemImage: String
    var destructive = false
    var disabled = false
    let run: @MainActor () -> Void
}

/// Galleries chosen in a list (Favorites, History: Select). While it's
/// given, a tap on a card or row chooses it instead of opening it, and its
/// cover shows whether it's chosen.
@MainActor @Observable
final class GallerySelection {
    /// The chosen galleries' ids (`uid`), in the order chosen.
    private(set) var keys: [String] = []

    init(_ first: GalleryItem? = nil) {
        if let first { keys = [first.uid] }
    }

    func contains(_ item: GalleryItem) -> Bool { keys.contains(item.uid) }

    func toggle(_ item: GalleryItem) {
        if let index = keys.firstIndex(of: item.uid) { keys.remove(at: index) } else { keys.append(item.uid) }
    }

    /// Whether all of [items] are chosen.
    func hasAll(_ items: [GalleryItem]) -> Bool {
        !items.isEmpty && items.allSatisfy { keys.contains($0.uid) }
    }

    /// All of [items] chosen, or (when they all are) none.
    func toggleAll(_ items: [GalleryItem]) {
        if hasAll(items) {
            keys = []
        } else {
            var seen = Set<String>()
            keys = items.map(\.uid).filter { seen.insert($0).inserted }
        }
    }

    func remove(_ uids: Set<String>) {
        keys.removeAll { uids.contains($0) }
    }
}

/// Registers the gallery / search destinations of a navigation stack and
/// the zoom transition between cards and gallery pages.
struct GalleryDestinations: ViewModifier {
    @Namespace private var namespace

    func body(content: Content) -> some View {
        content
            .environment(\.galleryNamespace, namespace)
            .navigationDestination(for: GalleryRoute.self) { route in
                GalleryDetailView(route: route)
                    .pageTint()
                    .environment(\.galleryNamespace, namespace)
                    .navigationTransition(.zoom(sourceID: "nh:\(route.id)", in: namespace))
            }
            .navigationDestination(for: SearchRoute.self) { route in
                SearchResultsView(route: route)
                    .pageTint()
                    .environment(\.galleryNamespace, namespace)
            }
            .navigationDestination(for: ReaderRoute.self) { route in
                ReaderDestination(route: route, namespace: namespace)
                    .pageTint()
            }
            .navigationDestination(for: PagesRoute.self) { route in
                PagesView(detail: route.detail)
                    .pageTint()
                    .environment(\.galleryNamespace, namespace)
            }
            .navigationDestination(for: EhGalleryRoute.self) { route in
                EhGalleryView(route: route)
                    .pageTint()
                    .environment(\.galleryNamespace, namespace)
                    .navigationTransition(.zoom(sourceID: "eh:\(route.gid)", in: namespace))
            }
            .navigationDestination(for: EhSearchRoute.self) { route in
                EhListView(route: route)
                    .pageTint()
                    .environment(\.galleryNamespace, namespace)
            }
            .navigationDestination(for: EhPagesRoute.self) { route in
                EhPagesView(route: route)
                    .pageTint()
                    .environment(\.galleryNamespace, namespace)
            }
            .navigationDestination(for: ArtistsRoute.self) { route in
                ArtistsView(tags: route.tags)
                    .pageTint()
                    .environment(\.galleryNamespace, namespace)
            }
            .navigationDestination(for: DownloadsRoute.self) { _ in
                DownloadsView()
                    .pageTint()
                    .environment(\.galleryNamespace, namespace)
            }
    }
}

extension View {
    func galleryDestinations() -> some View {
        modifier(GalleryDestinations())
    }

    /// Marks this view as the source of a gallery zoom transition.
    @ViewBuilder
    func galleryTransitionSource(_ id: String, _ namespace: Namespace.ID?) -> some View {
        if let namespace {
            matchedTransitionSource(id: id, in: namespace)
        } else {
            self
        }
    }
}

/// Language badge shown on covers.
struct LanguageBadge: View {
    let text: String
    var tint: Color? = nil

    init(language: GalleryLanguage) {
        text = language.badge
    }

    init(text: String, tint: Color? = nil) {
        self.text = text
        self.tint = tint
    }

    var body: some View {
        Text(text)
            .font(.caption2.weight(.bold))
            .foregroundStyle(.white)
            .padding(.horizontal, 6)
            .padding(.vertical, 3)
            .background(tint.map { AnyShapeStyle($0.opacity(0.85)) } ?? AnyShapeStyle(.black.opacity(0.45)), in: Capsule())
    }
}

/// Opens a gallery of either site (in a `GalleryList`, through the list:
/// its cards are UIKit cells, out of reach of the navigation stack's links).
struct GalleryLinkButton<Label: View>: View {
    let item: GalleryItem
    @ViewBuilder let label: () -> Label

    @Environment(\.openGallery) private var openGallery

    @Environment(\.gallerySelection) private var selection

    var body: some View {
        if let selection {
            // Choosing: a tap chooses or unchooses.
            Button { selection.toggle(item) } label: { label() }
                .accessibilityAddTraits(selection.contains(item) ? .isSelected : [])
        } else if let openGallery {
            Button { openGallery(item) } label: { label() }
        } else if item.site == .ehentai {
            NavigationLink(value: EhGalleryRoute(gid: item.id, token: item.token ?? "", preview: item), label: label)
        } else {
            NavigationLink(value: GalleryRoute(id: item.id, preview: item), label: label)
        }
    }
}

/// 0–5 stars in half steps (E-Hentai ratings).
struct RatingStars: View {
    let rating: Double
    var size: CGFloat = 12

    var body: some View {
        HStack(spacing: 1) {
            ForEach(0..<5, id: \.self) { i in
                let fill = min(max(rating - Double(i), 0), 1)
                Image(systemName: fill >= 0.75 ? "star.fill" : fill >= 0.25 ? "star.leadinghalf.filled" : "star")
                    .font(.system(size: size))
                    .foregroundStyle(.orange)
            }
        }
        .accessibilityLabel(Text(String(format: "%.1f", rating)))
    }
}

/// A gallery cover with rounded corners and the language badge.
struct CoverView: View {
    let item: GalleryItem
    var aspectRatio: CGFloat? = nil
    var cornerRadius: CGFloat = 12
    /// The width a card's cover is decoded at.
    static let cardWidth: CGFloat = 360
    var targetWidth: CGFloat = CoverView.cardWidth

    @Environment(AppSettings.self) private var settings
    @Environment(TagStore.self) private var tagStore
    @Environment(\.showsSiteBadge) private var showsSiteBadge
    @Environment(\.gallerySelection) private var selection

    /// The badge's color: the category on both sites (nhentai's category
    /// tag, in E-Hentai's category colors).
    private var categoryColor: Color? { item.categoryInfo(tagStore)?.swiftColor }

    var body: some View {
        Color.clear
            .aspectRatio(aspectRatio ?? item.aspectRatio, contentMode: .fit)
            .overlay(alignment: item.isLongCover ? .top : .center) {
                RemoteImage(url: item.thumbURL, targetWidth: targetWidth, blur: settings.blurCovers) {
                    // Without the network, a downloaded gallery shows its first page.
                    DownloadManager.shared.localURL(item: item, page: 0)
                }
            }
            .overlay(alignment: .topLeading) {
                if let badge = item.languageBadge {
                    LanguageBadge(text: badge, tint: categoryColor).padding(6)
                } else if let category = item.category {
                    Circle().fill(category.swiftColor).frame(width: 10, height: 10).padding(8)
                }
            }
            .overlay(alignment: .topTrailing) {
                if showsSiteBadge, selection == nil {
                    LanguageBadge(text: item.site.badge).padding(6)
                }
            }
            .overlay {
                // Choosing: a check in a circle (filled when chosen), the cover dimmed when not.
                if let selection {
                    let chosen = selection.contains(item)
                    ZStack(alignment: .topTrailing) {
                        Color.black.opacity(chosen ? 0 : 0.18)
                        Image(systemName: chosen ? "checkmark.circle.fill" : "circle")
                            .contentTransition(.symbolEffect(.replace))
                            .font(.title3.weight(.semibold))
                            .symbolRenderingMode(.palette)
                            .foregroundStyle(.white, chosen ? Color.accentColor : Color.black.opacity(0.3))
                            .background(Circle().fill(chosen ? Color.white : Color.black.opacity(0.3)).padding(2))
                            .padding(6)
                    }
                    .allowsHitTesting(false)
                }
            }
            .clipShape(RoundedRectangle(cornerRadius: cornerRadius, style: .continuous))
            .overlay {
                RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                    .strokeBorder(.primary.opacity(0.08), lineWidth: 0.5)
            }
    }
}

/// Card used by the grid / waterfall styles.
struct GalleryCard: View {
    let item: GalleryItem
    let style: GalleryListStyle
    /// The title's and the tag line's sizes, worked out by the list (`CardMetrics`): the
    /// card is exactly as tall as the list placed it. Nil: as tall as its content.
    var fixed: Fixed? = nil

    struct Fixed: Equatable {
        var titleLines: Int
        var titleHeight: CGFloat
        var footerHeight: CGFloat?
        var noteHeight: CGFloat?
    }

    @Environment(\.galleryNamespace) private var namespace
    @Environment(\.galleryCoverBadge) private var badge
    @Environment(AppSettings.self) private var settings

    var body: some View {
        GalleryLinkButton(item: item) {
            VStack(alignment: .leading, spacing: 6) {
                switch style {
                case .grid:
                    CoverView(item: item, aspectRatio: 3 / 4)
                        .overlay { badge?(item) }
                        .galleryTransitionSource(item.transitionKey, namespace)
                    if let fixed {
                        title.frame(maxWidth: .infinity, minHeight: fixed.titleHeight, maxHeight: fixed.titleHeight, alignment: .topLeading)
                    } else {
                        title.frame(maxWidth: .infinity, minHeight: 34, alignment: .topLeading)
                    }
                    note
                case .compact:
                    CoverView(item: item)
                        .overlay(alignment: .bottom) { compactOverlay }
                        .overlay { badge?(item) }
                        .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                        .galleryTransitionSource(item.transitionKey, namespace)
                default:
                    CoverView(item: item)
                        .overlay { badge?(item) }
                        .galleryTransitionSource(item.transitionKey, namespace)
                    if let fixed {
                        title(lines: fixed.titleLines)
                            .frame(maxWidth: .infinity, minHeight: fixed.titleHeight, maxHeight: fixed.titleHeight, alignment: .topLeading)
                        if let footer = fixed.footerHeight {
                            CardFooter(item: item, style: .plain)
                                .frame(maxWidth: .infinity, minHeight: footer, maxHeight: footer)
                        }
                    } else {
                        title
                        CardFooter(item: item, style: .plain)
                    }
                    note
                }
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .contextMenu {
            GalleryContextMenu(item: item)
        } preview: {
            CoverView(item: item, cornerRadius: 0, targetWidth: 600)
                .frame(width: 280)
                // The preview is hosted on its own: what CoverView reads is given to it.
                .environment(AppSettings.shared)
                .environment(TagStore.shared)
        }
    }

    private var title: some View { title(lines: 2) }

    @ViewBuilder private var note: some View {
        if let note = item.shownNote {
            CardNote(note: note).frame(height: fixed?.noteHeight, alignment: .top)
        }
    }

    private func title(lines: Int) -> some View {
        Text(item.prettyTitle)
            .font(.footnote.weight(.medium))
            .foregroundStyle(.primary)
            .lineLimit(lines)
            .multilineTextAlignment(.leading)
            .privacyText()
    }

    /// Tags and title over the bottom of the cover.
    private var compactOverlay: some View {
        VStack(alignment: .leading, spacing: 6) {
            CardFooter(item: item, style: .overlay)
            Text(item.prettyTitle)
                .font(.footnote.weight(.semibold))
                .foregroundStyle(.white)
                .lineLimit(2)
                .multilineTextAlignment(.leading)
                .privacyText()
            if let note = item.shownNote { CardNote(note: note, overlay: true) }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal, 10)
        .padding(.top, 36)
        .padding(.bottom, 10)
        .background(
            LinearGradient(colors: [.clear, .black.opacity(0.55), .black.opacity(0.8)],
                           startPoint: .top, endPoint: .bottom)
        )
    }
}

extension GalleryItem {
    /// The note kept with a favorite, when it shows (Me › Sites › Show Notes in Favorites).
    @MainActor var shownNote: String? { AppSettings.shared.favoriteNotes ? note : nil }
}

/// The note kept with a favorite, under its title.
struct CardNote: View {
    let note: String
    var overlay = false

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 5) {
            Image(systemName: "note.text")
                .font(.caption2)
                .accessibilityLabel("Favorite Note")
            Text(verbatim: note)
                .font(.caption)
                .lineLimit(2)
                .multilineTextAlignment(.leading)
        }
        .foregroundStyle(overlay ? AnyShapeStyle(.white.opacity(0.85)) : AnyShapeStyle(.secondary))
        .frame(maxWidth: .infinity, alignment: .leading)
        .privacyText()
    }
}

/// Under a card: its tags (when shown) and, on the right, the rating.
struct CardFooter: View {
    let item: GalleryItem
    let style: CardTagLine.Style

    @Environment(AppSettings.self) private var settings

    var body: some View {
        let rating = item.rating ?? 0
        if settings.showTags || rating > 0 {
            HStack(spacing: 6) {
                if settings.showTags {
                    CardTags(item: item, style: style)
                }
                Spacer(minLength: 0)
                if rating > 0 {
                    RatingBadge(rating: rating, overlay: style == .overlay)
                        .fixedSize()
                        .layoutPriority(1)
                }
            }
        }
    }
}

/// One star filled as far as the rating goes (of 5), and the rating.
struct RatingBadge: View {
    let rating: Double
    var overlay = false
    var size: CGFloat = 11

    var body: some View {
        HStack(spacing: 3) {
            ZStack {
                Image(systemName: "star.fill").foregroundStyle(.orange.opacity(0.28))
                Image(systemName: "star.fill").foregroundStyle(.orange)
                    .mask { Rectangle().scaleEffect(x: min(max(rating / 5, 0), 1), anchor: .leading) }
            }
            .font(.system(size: size, weight: .semibold))
            Text(String(format: "%.2f", rating))
                .font(AppFont.shared.fixed(size, .semibold).monospacedDigit())
                .foregroundStyle(overlay ? AnyShapeStyle(.white) : AnyShapeStyle(.secondary))
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text(String(format: "%.2f", rating)))
    }
}

/// The card's tags: nhentai tag ids or E-Hentai tag names.
struct CardTags: View {
    let item: GalleryItem
    let style: CardTagLine.Style

    @Environment(TagStore.self) private var tagStore

    var body: some View {
        Group {
            if item.site == .nhentai {
                CardTagLine(ids: item.tagIDs, style: style)
            } else {
                // Translated like the gallery page's tags (Translate Tags).
                CardTagChips(names: item.cardTagNames(tagStore), style: style)
            }
        }
        .privacyText()
    }
}

/// One line of chips from names.
struct CardTagChips: View {
    let names: [String]
    let style: CardTagLine.Style

    var body: some View {
        if !names.isEmpty {
            FittingRow(spacing: 5) {
                ForEach(names, id: \.self) { name in
                    Text(name)
                        .font(.caption2.weight(.medium))
                        .lineLimit(1)
                        .fixedSize()
                        .padding(.horizontal, 7)
                        .padding(.vertical, 3)
                        .foregroundStyle(style == .overlay ? AnyShapeStyle(.white) : AnyShapeStyle(.secondary))
                        .background(
                            style == .overlay ? AnyShapeStyle(.white.opacity(0.2)) : AnyShapeStyle(.fill.tertiary),
                            in: Capsule()
                        )
                }
            }
        }
    }
}

/// One line of tag chips; chips that don't fit are left out.
struct CardTagLine: View {
    enum Style { case plain, overlay }

    let ids: [Int]
    let style: Style

    @Environment(TagStore.self) private var tagStore

    var body: some View {
        let tags = tagStore.cardTags(for: ids)
        if !tags.isEmpty {
            FittingRow(spacing: 5) {
                ForEach(tags, id: \.self) { tag in
                    Text(tagStore.displayName(tag.name, type: tag.type))
                        .font(.caption2.weight(.medium))
                        .lineLimit(1)
                        .fixedSize()
                        .padding(.horizontal, 7)
                        .padding(.vertical, 3)
                        .foregroundStyle(style == .overlay ? AnyShapeStyle(.white) : AnyShapeStyle(.secondary))
                        .background(
                            style == .overlay ? AnyShapeStyle(.white.opacity(0.2)) : AnyShapeStyle(.fill.tertiary),
                            in: Capsule()
                        )
                }
            }
        }
    }
}

/// Lays children out in one row and hides the ones that don't fit.
struct FittingRow: Layout {
    var spacing: CGFloat = 6

    /// The chips' sizes, each measured once (and only those that may fit).
    typealias Cache = [Int: CGSize]
    func makeCache(subviews: Subviews) -> Cache { [:] }
    func updateCache(_ cache: inout Cache, subviews: Subviews) { cache = [:] }

    private func chipSize(_ index: Int, _ subviews: Subviews, _ cache: inout Cache) -> CGSize {
        if let known = cache[index] { return known }
        let size = subviews[index].sizeThatFits(.unspecified)
        cache[index] = size
        return size
    }

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout Cache) -> CGSize {
        let maxWidth = proposal.width ?? .infinity
        var width: CGFloat = 0
        var height: CGFloat = 0
        for index in subviews.indices {
            let size = chipSize(index, subviews, &cache)
            let next = width == 0 ? size.width : width + spacing + size.width
            if next > maxWidth { break }
            width = next
            height = max(height, size.height)
        }
        return CGSize(width: proposal.width ?? width, height: height)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout Cache) {
        var x = bounds.minX
        var full = false
        for (index, subview) in subviews.enumerated() {
            let size = full ? .zero : chipSize(index, subviews, &cache)
            if full || x + size.width > bounds.maxX + 0.5 {
                full = true
                subview.place(at: CGPoint(x: -10_000, y: -10_000), proposal: .zero)
                continue
            }
            subview.place(at: CGPoint(x: x, y: bounds.minY), proposal: ProposedViewSize(size))
            x += size.width + spacing
        }
    }
}

/// Row used by the list style.
struct GalleryRow: View {
    let item: GalleryItem
    var subtitle: String? = nil
    /// The width its cover is decoded at.
    static let coverWidth: CGFloat = 200

    @Environment(\.galleryNamespace) private var namespace
    @Environment(\.galleryCoverBadge) private var badge

    var body: some View {
        GalleryLinkButton(item: item) {
            HStack(alignment: .top, spacing: 14) {
                CoverView(item: item, aspectRatio: 0.72, cornerRadius: 10, targetWidth: Self.coverWidth)
                    .overlay { badge?(item) }
                    .frame(width: 84)
                    .galleryTransitionSource(item.transitionKey, namespace)
                VStack(alignment: .leading, spacing: 6) {
                    Text(item.prettyTitle)
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(.primary)
                        .lineLimit(3)
                        .multilineTextAlignment(.leading)
                        .privacyText()
                    if let subtitle {
                        Text(subtitle)
                            .font(.footnote)
                            .foregroundStyle(.secondary)
                    } else if item.numPages > 0 {
                        Label("\(item.numPages) pages", systemImage: "doc.on.doc")
                            .font(.footnote)
                            .foregroundStyle(.secondary)
                    }
                    if item.site == .ehentai {
                        HStack(spacing: 8) {
                            if let category = item.category {
                                Text(category.label)
                                    .font(.caption2.weight(.semibold))
                                    .foregroundStyle(.white)
                                    .padding(.horizontal, 7)
                                    .padding(.vertical, 2)
                                    .background(category.swiftColor, in: Capsule())
                            }
                            if let rating = item.rating, rating > 0 {
                                RatingStars(rating: rating)
                            }
                        }
                        if let uploader = item.uploader {
                            Text(uploader).font(.footnote).foregroundStyle(.tertiary).lineLimit(1).privacyText()
                        }
                    }
                    if let note = item.shownNote { CardNote(note: note) }
                }
                Spacer(minLength: 0)
            }
            .padding(.vertical, 6)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .contextMenu { GalleryContextMenu(item: item) }
    }
}

struct GalleryContextMenu: View {
    let item: GalleryItem

    @Environment(\.galleryMenuItems) private var extraItems
    @Environment(\.galleryMenuActions) private var actions
    @Environment(\.gallerySelect) private var select

    var body: some View {
        if let select {
            Button { select(item) } label: {
                Label("Select", systemImage: "checkmark.circle")
            }
        }
        if let extraItems {
            extraItems(item)
            Divider()
        }
        if let actions {
            ForEach(Array(actions(item).enumerated()), id: \.offset) { _, action in
                Button(role: action.destructive ? .destructive : nil, action: action.run) {
                    Label(action.title, systemImage: action.systemImage)
                }
                .disabled(action.disabled)
            }
            Divider()
        }
        ShareLink(item: item.webURL) {
            Label("Share", systemImage: "square.and.arrow.up")
        }
        Button {
            UIPasteboard.general.url = item.webURL
        } label: {
            Label("Copy Link", systemImage: "link")
        }
    }
}

/// Lays out children in rows, wrapping like text (used for tags).
struct FlowLayout: Layout {
    var spacing: CGFloat = 8
    var lineSpacing: CGFloat = 8
    /// Room kept free at the end of the first line (for a button there).
    var firstLineTrailing: CGFloat = 0

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let maxWidth = proposal.width ?? .infinity
        var x: CGFloat = 0
        var y: CGFloat = 0
        var lineHeight: CGFloat = 0
        var widest: CGFloat = 0
        var firstLine = true
        for subview in subviews {
            let size = subview.sizeThatFits(.unspecified)
            let limit = firstLine ? maxWidth - firstLineTrailing : maxWidth
            if x > 0, x + size.width > limit {
                y += lineHeight + lineSpacing
                x = 0
                lineHeight = 0
                firstLine = false
            }
            x += size.width + spacing
            widest = max(widest, x - spacing)
            lineHeight = max(lineHeight, size.height)
        }
        return CGSize(width: proposal.width ?? widest, height: y + lineHeight)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        var x = bounds.minX
        var y = bounds.minY
        var lineHeight: CGFloat = 0
        var firstLine = true
        for subview in subviews {
            let size = subview.sizeThatFits(.unspecified)
            let limit = firstLine ? bounds.maxX - firstLineTrailing : bounds.maxX
            if x > bounds.minX, x + size.width > limit {
                y += lineHeight + lineSpacing
                x = bounds.minX
                lineHeight = 0
                firstLine = false
            }
            subview.place(at: CGPoint(x: x, y: y), proposal: ProposedViewSize(size))
            x += size.width + spacing
            lineHeight = max(lineHeight, size.height)
        }
    }
}

/// Footer of an infinite list: spinner while loading, error with retry.
struct FeedFooter: View {
    let feed: GalleryFeed

    var body: some View {
        Group {
            if feed.isLoading, !feed.items.isEmpty {
                ProgressView()
            } else if let error = feed.error, !feed.items.isEmpty {
                VStack(spacing: 8) {
                    Text(error).font(.footnote).foregroundStyle(.secondary)
                    Button("Retry") { Task { await feed.loadMore() } }
                        .buttonStyle(.bordered)
                }
            } else if feed.skippedHidden, !feed.items.isEmpty {
                Button("Load More") { Task { await feed.loadMore() } }
                    .buttonStyle(.bordered)
            }
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 24)
    }
}

/// Full-screen state of an empty / failed / loading feed.
struct FeedPlaceholder: View {
    let feed: GalleryFeed
    var emptyTitle: LocalizedStringKey = "No Galleries"
    var emptyImage = "photo.on.rectangle"

    var body: some View {
        if !feed.hasLoaded || (feed.isLoading && feed.items.isEmpty) {
            ProgressView()
                .controlSize(.large)
                .frame(maxWidth: .infinity, minHeight: 300)
        } else if let error = feed.error, feed.items.isEmpty {
            ContentUnavailableView {
                Label("Couldn't Load", systemImage: "wifi.exclamationmark")
            } description: {
                Text(error)
            } actions: {
                Button("Try Again") { Task { await feed.reload() } }
                    .buttonStyle(.borderedProminent)
            }
        } else if feed.items.isEmpty, feed.skippedHidden {
            ContentUnavailableView {
                Label(emptyTitle, systemImage: emptyImage)
            } description: {
                Text("Everything on these pages is hidden by your filters.")
            } actions: {
                Button("Load More") { Task { await feed.loadMore() } }
                    .buttonStyle(.borderedProminent)
            }
        } else if feed.items.isEmpty {
            ContentUnavailableView(emptyTitle, systemImage: emptyImage)
        }
    }
}

/// The bar at the bottom while choosing galleries (Favorites, History): all
/// of them (or none), how many are chosen, and what's done to them.
struct GallerySelectionBar: View {
    let selection: GallerySelection
    let items: [GalleryItem]
    let action: LocalizedStringKey
    var busy = false
    /// Another thing to do with them, before [action] (a menu).
    var extra: AnyView? = nil
    let perform: () -> Void

    var body: some View {
        HStack(spacing: 8) {
            Button(selection.hasAll(items) ? "Deselect All" : "Select All") { selection.toggleAll(items) }
                .disabled(items.isEmpty || busy)
            Spacer(minLength: 4)
            Text("\(selection.keys.count) Selected")
                .font(.footnote.monospacedDigit())
                .foregroundStyle(.secondary)
                .lineLimit(1)
            Spacer(minLength: 4)
            if busy {
                ProgressView()
            } else {
                extra
                Button(action, role: .destructive, action: perform)
                    .fontWeight(.semibold)
                    .disabled(selection.keys.isEmpty)
            }
        }
        .buttonStyle(.borderless)
        .padding(.horizontal, 18)
        .frame(minHeight: 50)
        .modifier(GlassPanel(cornerRadius: 25))
        .frame(maxWidth: 560)
        .padding(.horizontal, 16)
        .padding(.bottom, 8)
    }
}

/// A settings page's form: rows shown or hidden by a switch or a choice
/// (an option turned on, another mode) come and go smoothly.
struct SettingsForm<Content: View>: View {
    @ViewBuilder let content: () -> Content

    var body: some View {
        Form { content() }
            .animation(.smooth(duration: 0.3), value: AppSettings.shared.layoutRevision)
    }
}
