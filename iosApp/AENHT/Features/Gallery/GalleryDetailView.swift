import Shared
import SwiftData
import SwiftUI

@MainActor
@Observable
final class GalleryModel {
    let id: Int
    var preview: GalleryItem?
    private(set) var detail: GalleryDetail?
    /// The gallery's JSON as loaded; a download keeps it for offline use.
    private(set) var data: Data?
    private(set) var error: String?
    private(set) var comments: [GalleryComment] = []
    /// Other versions of the gallery (translations, the original), found by its title.
    private(set) var versions: [GalleryItem] = []
    var isFavorited = false
    var numFavorites = 0
    var isTogglingFavorite = false
    var actionError: String?

    init(route: GalleryRoute) {
        id = route.id
        preview = route.preview
    }

    func load() async {
        error = nil
        do {
            let data = try await NHClient.shared.galleryData(id)
            let detail = try NHClient.decodeGallery(data)
            self.data = data
            self.detail = detail
            isFavorited = detail.isFavorited ?? false
            numFavorites = detail.numFavorites
            DownloadManager.shared.saveDetail(data, of: detail)
        } catch {
            // Without the network, a downloaded gallery still has its page.
            if detail == nil, let offline = DownloadManager.shared.offlineDetail(id) {
                detail = offline
                isFavorited = offline.isFavorited ?? false
                numFavorites = offline.numFavorites
            } else if detail == nil {
                self.error = ErrorText.of(error)
            }
        }
        comments = (try? await NHClient.shared.comments(id)) ?? comments
        await loadVersions()
    }

    /// Galleries with the same title once its bracketed parts are taken
    /// away: its translations, the original, other editions.
    private func loadVersions() async {
        guard let detail, versions.isEmpty else { return }
        let titles = [detail.title.english, detail.title.japanese, detail.title.pretty].compactMap { $0 }
        let searches = Set([detail.title.pretty, detail.title.english, detail.title.japanese].compactMap { $0 }
            .map { GalleryVersions.shared.searchText(title: $0) }
            .filter { $0.count >= 3 })
        var found: [GalleryItem] = []
        for text in searches.sorted() {
            guard let page = try? await NHClient.shared.galleries(query: text, sort: .popular, page: 1) else { continue }
            for item in page.result where item.id != id && !found.contains(where: { $0.id == item.id }) {
                let candidates = [item.title, item.japaneseTitle].compactMap { $0 }
                if candidates.contains(where: { GalleryVersions.shared.isVersion(titles: titles, candidate: $0) }) {
                    found.append(item)
                }
            }
        }
        versions = found
    }

    func toggleFavorite() async {
        guard !isTogglingFavorite else { return }
        isTogglingFavorite = true
        defer { isTogglingFavorite = false }
        let target = !isFavorited
        isFavorited = target
        do {
            let result = try await NHClient.shared.setFavorite(id, target)
            isFavorited = result.favorited ?? target
            numFavorites = result.numFavorites ?? numFavorites
            if let card = preview ?? detail?.asItem {
                if isFavorited { await FavoritesStore.shared.added(card, folder: 0) } else { await FavoritesStore.shared.removed(card) }
            }
        } catch {
            isFavorited = !target
            actionError = ErrorText.of(error)
        }
    }
}

struct GalleryDetailView: View {
    @State private var model: GalleryModel
    @State private var showLogin = false
    @State private var confirmDeleteDownload = false
    /// Height of the Read button; the round buttons next to it match it.
    @State private var actionHeight: CGFloat = 44
    /// Height of the cover; a collapsed title is cut to fit next to it.
    @State private var coverHeight: CGFloat = 0
    @State private var titleExpanded = false
    /// The title's translation (Translate), shown in place of the title.
    @State private var titleTranslation: Translation?
    @State private var showsOriginalTitle = false
    /// The page's size: wide (a tablet held sideways), it is two halves (Me › Tablet Layout).
    @State private var size: CGSize = .zero
    @Environment(AppSettings.self) private var settings
    @Environment(\.modelContext) private var modelContext
    @Environment(\.horizontalSizeClass) private var sizeClass
    @Environment(UserSession.self) private var session
    @Environment(DownloadManager.self) private var downloads

    init(route: GalleryRoute) {
        _model = State(initialValue: GalleryModel(route: route))
    }

    private var item: GalleryItem? { model.preview ?? model.detail?.asItem }

    /// What the right half shows, or nil: one column, as on a phone.
    private var tablet: TabletDetailContent? {
        settings.tabletDetail && WideGalleryPage.fits(size) ? settings.tabletDetailContent : nil
    }
    /// The left half's rows end at the right half (cut there).
    private var wide: Bool { tablet != nil }

    var body: some View {
        HStack(alignment: .top, spacing: 0) {
        ScrollView {
            VStack(alignment: .leading, spacing: 0) {
                header
                if let detail = model.detail {
                    actions(detail)
                    InfoStrip(detail: detail, favorites: model.numFavorites)
                    TagsSection(detail: detail)
                    // The pages, unless they have the right half to themselves.
                    if tablet != .pages { PreviewSection(detail: detail) }
                    // The rest, unless it is the right half.
                    if tablet != .related { related(detail, cut: wide ? .trailing : []) }
                } else if let error = model.error {
                    ContentUnavailableView {
                        Label("Couldn't Load", systemImage: "wifi.exclamationmark")
                    } description: {
                        Text(error)
                    } actions: {
                        Button("Try Again") { Task { await model.load() } }
                            .buttonStyle(.borderedProminent)
                    }
                    .retriesWhenOnline { await model.load() }
                    .padding(.top, 40)
                } else {
                    ProgressView()
                        .controlSize(.large)
                        .frame(maxWidth: .infinity)
                        .padding(.top, 60)
                }
            }
            // Room under the comments, clear of the tab bar.
            .padding(.bottom, 120)
            .background(alignment: .top) {
                Backdrop(url: item?.thumbURL, height: sizeClass == .regular ? 420 : 320)
            }
        }
        .frame(maxWidth: .infinity)
        if let tablet, let detail = model.detail {
            switch tablet {
            case .pages:
                // The pages run the full height, blurring out under the bars.
                let narrow = settings.tabletNarrowPages
                PagesPane(detail: detail, columns: narrow ? 3 : nil)
                    .frame(width: narrow ? WideGalleryPage.threeColumnsWidth(page: size.width) : nil)
                    .frame(maxWidth: narrow ? nil : .infinity)
            case .related:
                ScrollView {
                    related(detail, cut: .leading)
                        .padding(.top, 8)
                        .padding(.bottom, 120)
                }
                .paneScrollEdges()
                .frame(maxWidth: .infinity)
            }
        }
        }
        .onGeometryChange(for: CGSize.self) { $0.size } action: { size = $0 }
        .background(LeavingPageIgnoresTouches().frame(width: 0, height: 0))
        .navigationBarTitleDisplayMode(.inline)
        .barToolbar {
            ToolbarItem(placement: .topBarTrailing) {
                if let detail = model.detail {
                    ShareLink(item: detail.url, subject: Text(detail.displayTitle)) {
                        Label("Share", systemImage: "square.and.arrow.up")
                    }
                }
            }
        }
        .task {
            if model.detail == nil {
                await model.load()
                if let detail = model.detail {
                    modelContext.recordHistory(detail)
                }
            }
        }
        .refreshable { await model.load() }
        .sheet(isPresented: $showLogin) { LoginView() }
        .alert("Couldn't Update", isPresented: Binding(
            get: { model.actionError != nil },
            set: { if !$0 { model.actionError = nil } }
        )) {
            Button("OK", role: .cancel) {}
        } message: {
            Text(model.actionError ?? "")
        }
    }

    /// Its translations and other versions, galleries like it, the comments.
    @ViewBuilder
    private func related(_ detail: GalleryDetail, cut: Edge.Set) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            if !model.versions.isEmpty {
                SectionTitle(title: "Other Versions", subtitle: String(localized: "Translations and other editions of this gallery"))
                PopularRow(items: model.versions, cutEdges: cut)
            }
            if !detail.related.isEmpty {
                SectionTitle(title: "More Like This")
                PopularRow(items: detail.related.filter { item in !model.versions.contains { $0.id == item.id } },
                           cutEdges: cut)
            }
            CommentsPreview(detail: detail, comments: model.comments)
        }
    }

    // MARK: Header

    private var header: some View {
        HStack(alignment: .bottom, spacing: 18) {
            Group {
                if let item {
                    CoverView(item: item, cornerRadius: 14, targetWidth: 500)
                } else {
                    RoundedRectangle(cornerRadius: 14).fill(.quaternary).aspectRatio(0.7, contentMode: .fit)
                }
            }
            .frame(width: sizeClass == .regular ? 200 : 132)
            .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { coverHeight = $0 }
            .shadow(color: .black.opacity(0.25), radius: 14, y: 8)

            // Collapsed, the text is no taller than the cover: the artists and
            // two lines of the subtitle stay, and the title takes the rest and
            // ends with "…". Tapping the title or subtitle shows all of it.
            VStack(alignment: .leading, spacing: 8) {
                VStack(alignment: .leading, spacing: 8) {
                    // Translated, the translation takes the title's place; a
                    // tap switches between it and the original.
                    Text(titleTranslation.flatMap { showsOriginalTitle ? nil : $0.text }
                         ?? model.detail?.displayTitle ?? model.preview?.title ?? "")
                        .font(sizeClass == .regular ? .title2.weight(.semibold) : .title3.weight(.semibold))
                        .contentTransition(.opacity)
                        .layoutPriority(0)
                    if let subtitle = model.detail?.subtitle {
                        Text(subtitle)
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                            .lineLimit(titleExpanded ? nil : 2)
                            .layoutPriority(1)
                    }
                }
                .textSelection(.enabled)
                .privacyText()
                .contentShape(Rectangle())
                .onTapGesture {
                    withAnimation(.snappy) {
                        if titleTranslation != nil { showsOriginalTitle.toggle() } else { titleExpanded.toggle() }
                    }
                }
                if let detail = model.detail {
                    TranslateLine(text: detail.subtitle ?? detail.displayTitle, kind: .title, output: $titleTranslation)
                }
                if let detail = model.detail {
                    let artists = detail.tags(in: .artist) + detail.tags(in: .group)
                    if let first = artists.first {
                        NavigationLink(value: SearchRoute(query: first.query, title: first.name)) {
                            Text(artists.map(\.name).joined(separator: ", "))
                                .font(.subheadline.weight(.semibold))
                                .foregroundStyle(.tint)
                                .lineLimit(titleExpanded ? nil : 1)
                        }
                        .buttonStyle(.plain)
                        .layoutPriority(2)
                    }
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            // A fixed height (not maxHeight): the scroll view proposes no
            // height, and the text has to be told how much room it has.
            .frame(height: titleExpanded || coverHeight == 0 ? nil : coverHeight, alignment: .bottom)
        }
        .padding(.horizontal)
        .padding(.top, 60)
    }

    // MARK: Actions

    private func actions(_ detail: GalleryDetail) -> some View {
        // Read again when the gallery gets its first entry or a sync brought a newer page.
        _ = HistorySync.shared.revision
        let lastPage = modelContext.lastReadPage(detail.id) ?? 0
        let source = ReaderSource(detail: detail)
        return HStack(spacing: 12) {
            NavigationLink(value: ReaderRoute(source: source, page: lastPage)) {
                Label(lastPage > 0 ? ("Resume · \(lastPage + 1)" as LocalizedStringKey) : "Read",
                      systemImage: lastPage > 0 ? "play.fill" : "book.fill")
                    .font(.headline)
                    .frame(maxWidth: .infinity)
            }
            .modifier(ProminentButtonStyle())
            .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { actionHeight = $0 }

            CircleButton(
                systemImage: model.isFavorited ? "heart.fill" : "heart",
                label: model.isFavorited ? "Unfavorite" : "Favorite",
                tint: model.isFavorited ? .pink : nil,
                size: actionHeight
            ) {
                if session.isLoggedIn {
                    Task { await model.toggleFavorite() }
                } else {
                    showLogin = true
                }
            }
            .disabled(model.isTogglingFavorite)
            .sensoryFeedback(.success, trigger: model.isFavorited)

            downloadButton(detail)
        }
        .padding(.horizontal)
        .padding(.top, 22)
    }

    @ViewBuilder
    private func downloadButton(_ detail: GalleryDetail) -> some View {
        let record = downloads.record(detail.id)
        switch record?.state {
        case .finished:
            CircleButton(systemImage: "checkmark.circle", label: "Downloaded", tint: .green, size: actionHeight) {
                confirmDeleteDownload = true
            }
            .confirmationDialog("Delete the downloaded pages?", isPresented: $confirmDeleteDownload,
                                titleVisibility: .visible) {
                Button("Delete Download", role: .destructive) { downloads.delete(detail.id) }
            }
        case .downloading, .queued:
            CircleButton(systemImage: "pause.fill", label: "Pause Download",
                         progress: record?.progress, size: actionHeight) {
                downloads.pause(detail.id)
            }
        case .paused, .failed:
            CircleButton(systemImage: "arrow.clockwise", label: "Resume Download",
                         progress: record?.progress, size: actionHeight) {
                downloads.resume(detail.id)
            }
        case nil:
            CircleButton(systemImage: "arrow.down", label: "Download", size: actionHeight) {
                downloads.start(detail, data: model.data)
            }
        }
    }
}

/// Round glass button next to the Read button (favorite, download).
struct CircleButton: View {
    let systemImage: String
    let label: LocalizedStringKey
    var tint: Color? = nil
    var progress: Double? = nil
    var size: CGFloat = 44
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Image(systemName: systemImage)
                // Another state (favorited, downloaded…): the symbol changes smoothly.
                .contentTransition(.symbolEffect(.replace))
                .font(.system(size: 17, weight: .semibold))
                .foregroundStyle(tint.map { AnyShapeStyle($0) } ?? AnyShapeStyle(.tint))
                .contentTransition(.symbolEffect(.replace))
                .frame(width: size, height: size)
                .overlay {
                    if let progress {
                        Circle()
                            .trim(from: 0, to: progress)
                            .stroke(.tint, style: StrokeStyle(lineWidth: 2.5, lineCap: .round))
                            .rotationEffect(.degrees(-90))
                            .padding(3)
                            .animation(.smooth, value: progress)
                    }
                }
                .contentShape(Circle())
        }
        .accessibilityLabel(Text(label))
        .modifier(CircleGlassStyle())
    }
}

/// Exactly sized round glass (the system glass button style sizes the
/// circle from its own padding, which would not line up with the Read
/// button next to it).
struct CircleGlassStyle: ViewModifier {
    func body(content: Content) -> some View {
        if #available(iOS 26.0, *) {
            content.buttonStyle(.plain).glassEffect(.regular.interactive(), in: Circle())
        } else {
            content.buttonStyle(.plain).background(.regularMaterial, in: Circle())
        }
    }
}

/// `.glassProminent` on iOS 26, `.borderedProminent` before.
struct ProminentButtonStyle: ViewModifier {
    func body(content: Content) -> some View {
        if #available(iOS 26.0, *) {
            content.buttonStyle(.glassProminent).buttonBorderShape(.capsule).controlSize(.large)
        } else {
            content.buttonStyle(.borderedProminent).buttonBorderShape(.capsule).controlSize(.large)
        }
    }
}

/// `.glass` on iOS 26, `.bordered` before.
struct SecondaryButtonStyle: ViewModifier {
    func body(content: Content) -> some View {
        if #available(iOS 26.0, *) {
            content.buttonStyle(.glass).controlSize(.large)
        } else {
            content.buttonStyle(.bordered).controlSize(.large)
        }
    }
}

/// The blurred cover behind the top of the gallery page. It belongs to the
/// page, so it scrolls away with the header; its top edge stays on the top
/// of the screen (under the bars, and when pulling down) by growing upwards.
struct Backdrop: View {
    let url: URL?
    /// Height below the top of the page content.
    let height: CGFloat

    var body: some View {
        GeometryReader { proxy in
            // How far the top of the page is below the top of the window.
            let extra = max(0, proxy.frame(in: .global).minY)
            RemoteImage(url: url, targetWidth: 200)
                .blur(radius: 40, opaque: true)
                .overlay(Color.black.opacity(0.18))
                .frame(width: proxy.size.width, height: height + extra)
                .clipped()
                .mask {
                    LinearGradient(stops: [
                        .init(color: .black, location: 0),
                        .init(color: .black, location: 0.55),
                        .init(color: .clear, location: 1),
                    ], startPoint: .top, endPoint: .bottom)
                }
                .offset(y: -extra)
        }
        .frame(height: height)
        .accessibilityHidden(true)
    }
}

// MARK: - Info

private struct InfoStrip: View {
    let detail: GalleryDetail
    let favorites: Int

    var body: some View {
        VStack(spacing: 0) {
            Divider()
            HStack(spacing: 0) {
                InfoCell(title: "Pages") { Text("\(detail.numPages)") }
                Divider().frame(height: 34)
                InfoCell(title: "Favorites") { FavoritesCount(count: favorites) }
                Divider().frame(height: 34)
                InfoCell(title: "Uploaded") {
                    Text(detail.uploaded.map { Self.dateFormatter.string(from: $0) } ?? "-")
                }
                Divider().frame(height: 34)
                InfoCell(title: "ID") { Text(verbatim: "#\(detail.id)") }
            }
            .padding(.vertical, 12)
            Divider()
        }
        .padding(.horizontal)
        .padding(.top, 22)
    }

    private static let dateFormatter: DateFormatter = {
        let formatter = DateFormatter()
        formatter.dateFormat = "yyyy-MM-dd"
        return formatter
    }()

}

/// A cell of a gallery page's info strip (both sites).
struct InfoCell<Value: View>: View {
    let title: LocalizedStringKey
    @ViewBuilder let value: () -> Value

    var body: some View {
        VStack(spacing: 6) {
            Text(title)
                .font(.caption.weight(.medium))
                .foregroundStyle(.secondary)
                .lineLimit(1)
            value()
                .font(.headline)
                .lineLimit(1)
                .minimumScaleFactor(0.7)
        }
        .frame(maxWidth: .infinity)
    }
}

/// The favorites count with a heart (both sites' info strips).
struct FavoritesCount: View {
    let count: Int

    var body: some View {
        Label {
            Text(count.formatted(.number.notation(.compactName)))
        } icon: {
            Image(systemName: "heart.fill").font(.caption)
        }
        .labelStyle(.titleAndIcon)
    }
}

// MARK: - Tags

private struct TagsSection: View {
    let detail: GalleryDetail
    @Environment(TagStore.self) private var tagStore

    /// Order used by the site.
    private let order: [TagGroup] = [.category, .language, .tag, .parody, .character, .artist, .group]

    var body: some View {
        let groups = order.filter { !detail.tags(in: $0).isEmpty }
        if !groups.isEmpty {
            VStack(alignment: .leading, spacing: 16) {
                ForEach(groups) { group in
                    VStack(alignment: .leading, spacing: 8) {
                        Text(group.title)
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(.secondary)
                            .padding(.horizontal)
                        TagRow(items: detail.tags(in: group).map { tag in
                            TagRowItem(id: "\(tag.id)", name: tagStore.displayName(tag.name, type: tag.type), count: tag.count,
                                       route: SearchRoute(query: tag.query, title: tag.name), copy: tag.name,
                                       artist: ArtistStore.key(tag.type, tag.name))
                        })
                    }
                }
            }
            .padding(.top, 18)
        }
    }
}

/// A tag of a [TagRow]: its name (translated), count and search.
struct TagRowItem<Route: Hashable>: Identifiable {
    let id: String
    let name: String
    var count: Int? = nil
    let route: Route
    /// What Copy puts on the clipboard.
    let copy: String
    /// An artist's or group's key: it can be favorited.
    var artist: String? = nil
    var site: SiteKind = .nhentai
}

/// One line of tags that scrolls sideways. When they don't fit, a button at
/// the end of the line shows them all, wrapped onto as many lines as needed.
/// The same on both sites' gallery pages.
struct TagRow<Route: Hashable>: View {
    let items: [TagRowItem<Route>]

    @State private var expanded = false
    @State private var tagsWidth: CGFloat = 0
    @State private var rowWidth: CGFloat = 0
    @Namespace private var namespace

    private let margin: CGFloat = 16
    private let buttonSize: CGFloat = 34
    private let fade: CGFloat = 18

    /// The tags are wider than the screen (measured without the button, so
    /// showing it can't change the answer).
    private var overflows: Bool { rowWidth > 0 && tagsWidth + margin * 2 > rowWidth + 0.5 }
    /// Room the button takes at the trailing edge.
    private var buttonSpace: CGFloat { margin + buttonSize + 8 }

    var body: some View {
        ZStack(alignment: .topTrailing) {
            if expanded {
                FlowLayout(spacing: 8, lineSpacing: 8, firstLineTrailing: buttonSpace - margin) { chips }
                    .padding(.horizontal, margin)
                    .frame(maxWidth: .infinity, alignment: .leading)
            } else {
                ScrollView(.horizontal) {
                    HStack(spacing: 8) { chips }
                        .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { tagsWidth = $0 }
                }
                .scrollIndicators(.hidden)
                .contentMargins(.leading, margin, for: .scrollContent)
                .contentMargins(.trailing, overflows ? buttonSpace + fade : margin, for: .scrollContent)
                .mask {
                    // Tags fade out before they reach the button.
                    if overflows {
                        HStack(spacing: 0) {
                            Color.black
                            LinearGradient(colors: [.black, .clear], startPoint: .leading, endPoint: .trailing)
                                .frame(width: fade)
                            Color.clear.frame(width: buttonSpace)
                        }
                    } else {
                        Color.black
                    }
                }
            }
            if overflows || expanded {
                Button {
                    withAnimation(.snappy) { expanded.toggle() }
                } label: {
                    Image(systemName: "chevron.down")
                        .font(.footnote.weight(.bold))
                        .foregroundStyle(.secondary)
                        .rotationEffect(.degrees(expanded ? 180 : 0))
                        .frame(width: buttonSize, height: buttonSize)
                        .background(.fill.tertiary, in: Circle())
                        .contentShape(Circle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel(expanded ? Text("Show Less") : Text("See All"))
                .padding(.trailing, margin)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { rowWidth = $0 }
    }

    private var chips: some View {
        ForEach(Array(items.enumerated()), id: \.offset) { index, item in
            NavigationLink(value: item.route) {
                TagChip(name: item.name, count: item.count, favorite: item.artist.map(ArtistStore.shared.contains) ?? false)
                    .privacyText()
            }
            .buttonStyle(.plain)
            .contextMenu {
                if let artist = item.artist { ArtistFavoriteButton(key: artist, site: item.site) }
                Button("Copy", systemImage: "doc.on.doc") { UIPasteboard.general.string = item.copy }
            }
            .matchedGeometryEffect(id: index, in: namespace)
        }
    }
}

struct TagChip: View {
    let name: String
    var count: Int? = nil
    /// A favorite artist or group.
    var favorite = false

    var body: some View {
        HStack(spacing: 5) {
            if favorite { Image(systemName: "heart.fill").font(.caption).foregroundStyle(.pink) }
            Text(name)
                .font(.subheadline)
            if let count, count > 0 {
                Text(count.formatted(.number.notation(.compactName)))
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 7)
        .background(.fill.tertiary, in: Capsule())
        .contentShape(Capsule())
    }
}

// MARK: - Pages preview

private struct PreviewSection: View {
    let detail: GalleryDetail

    @Environment(\.horizontalSizeClass) private var sizeClass
    @Environment(DownloadManager.self) private var downloads
    @Environment(\.galleryNamespace) private var namespace
    /// The page in the middle of the row (the one being read, see followsReader).
    @State private var centered: Int?
    /// Where the row was when its title took it to the first page.
    @State private var savedPage: Int?

    var body: some View {
        let source = ReaderSource(detail: detail)
        let height: CGFloat = sizeClass == .regular ? 220 : 160
        VStack(alignment: .leading, spacing: 0) {
            // Tapped: the row goes to the first page; again: back to where it was.
            SectionHeader(title: "Pages", onTitleTap: pagesTitleTapped) {
                if detail.pages.count > 1 {
                    // By value: the reader it opens must show above it.
                    NavigationLink("See All", value: PagesRoute(detail: detail))
                }
            }
            // A row of every page, swiped sideways (like the previous version).
            ScrollView(.horizontal) {
                LazyHStack(alignment: .top, spacing: 10) {
                    ForEach(Array(detail.pages.enumerated()), id: \.offset) { index, page in
                        NavigationLink(value: ReaderRoute(source: source, page: page.number - 1)) {
                            VStack(spacing: 6) {
                                RemoteImage(url: downloads.localURL(gallery: detail.id, page: page.number - 1) ?? page.thumbURL,
                                            contentMode: .fill, targetWidth: 240)
                                    .frame(width: height * min(max(page.aspectRatio, 0.5), 1.5), height: height)
                                    .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
                                    .readerThumbSource(gallery: "nh:\(detail.id)", page: index, namespace)
                                Text("\(page.number)")
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                                    .monospacedDigit()
                            }
                        }
                        .buttonStyle(.plain)
                    }
                }
                .scrollTargetLayout()
            }
            .scrollTargetBehavior(.viewAligned)
            .scrollIndicators(.hidden)
            .contentMargins(.horizontal, 16, for: .scrollContent)
            .followsReader(gallery: "nh:\(detail.id)", position: $centered)
            .onScrollPhaseChange { _, phase in
                // Scrolled by hand: the title goes to the first page again.
                if phase == .interacting { savedPage = nil }
            }
        }
        .padding(.top, 8)
    }

    private func pagesTitleTapped() {
        withAnimation(.smooth) {
            if let saved = savedPage {
                savedPage = nil
                centered = saved
            } else {
                savedPage = centered ?? 0
                centered = 0
            }
        }
    }
}

/// A wide gallery page's right half: every page, kept on the page the
/// reader is on while it is open, so the reader closes into its thumbnail.
private struct PagesPane: View {
    let detail: GalleryDetail
    /// Fixed columns (three: the narrow pane), or as many as fit.
    let columns: Int?
    @State private var position: Int?

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 0) {
                SectionHeader(title: "Pages") { EmptyView() }
                PageGrid(detail: detail, columns: columns).padding(.horizontal)
            }
            .padding(.bottom, 24)
        }
        .paneScrollEdges()
        .followsReader(gallery: "nh:\(detail.id)", position: $position)
    }
}

struct PageGrid: View {
    let detail: GalleryDetail
    var limit: Int? = nil
    /// Fixed columns, or as many as fit.
    var columns: Int? = nil

    @Environment(DownloadManager.self) private var downloads
    @Environment(\.galleryNamespace) private var namespace

    var body: some View {
        let source = ReaderSource(detail: detail)
        let pages = limit.map { Array(detail.pages.prefix($0)) } ?? detail.pages
        LazyVGrid(columns: columns.map { Array(repeating: GridItem(.flexible(), spacing: 10, alignment: .top), count: $0) }
                    ?? [GridItem(.adaptive(minimum: WideGalleryPage.thumbnail, maximum: 160), spacing: 10, alignment: .top)],
                  spacing: 14) {
            // Ids are page indexes (0-based): the pane follows the reader by them.
            ForEach(Array(pages.enumerated()), id: \.offset) { _, page in
                NavigationLink(value: ReaderRoute(source: source, page: page.number - 1)) {
                    VStack(spacing: 4) {
                        Color.clear
                            .aspectRatio(0.7, contentMode: .fit)
                            .overlay {
                                RemoteImage(url: downloads.localURL(gallery: detail.id, page: page.number - 1) ?? page.thumbURL,
                                            contentMode: .fit, targetWidth: 240)
                            }
                            .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
                            .readerThumbSource(gallery: "nh:\(detail.id)", page: page.number - 1, namespace)
                        Text("\(page.number)")
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                    }
                }
                .buttonStyle(.plain)
            }
        }
        .scrollTargetLayout()
    }
}

struct PagesView: View {
    let detail: GalleryDetail

    var body: some View {
        ScrollView {
            PageGrid(detail: detail)
                .padding()
        }
        .navigationTitle("Pages")
        .navigationBarTitleDisplayMode(.inline)
    }
}

// MARK: - Comments

private struct CommentsPreview: View {
    let detail: GalleryDetail
    let comments: [GalleryComment]

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            SectionHeader(title: "Comments") {
                NavigationLink { Group {
                    CommentsView(galleryID: detail.id, initial: comments)
                }.pageTint() } label: {
                    Text(comments.isEmpty ? "Add a comment…" : ("See All (\(comments.count))" as LocalizedStringKey))
                }
            }
            if comments.isEmpty {
                Text("No comments yet")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                    .padding(.horizontal)
            } else {
                ScrollView(.horizontal) {
                    LazyHStack(alignment: .top, spacing: 12) {
                        ForEach(comments.filter { !Filters.shared.hidesComment(author: $0.poster?.username ?? "", text: $0.body) }.prefix(10)) { comment in
                            CommentBubble(comment: comment, lineLimit: 5)
                                .frame(width: 290, alignment: .topLeading)
                                .padding(14)
                                .background(.fill.quaternary, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
                        }
                    }
                    .scrollTargetLayout()
                    .padding(.horizontal)
                }
                .scrollIndicators(.hidden)
                .scrollTargetBehavior(.viewAligned)
            }
        }
        .padding(.top, 8)
    }
}

/// When a gallery page is wide enough for two halves side by side (a tablet
/// held sideways, not half of Split View): the details and the pages.
enum WideGalleryPage {
    static func fits(_ size: CGSize) -> Bool {
        size.width >= 960 && size.width > size.height
    }

    /// The smallest page thumbnail in a grid of pages, the space between them and around.
    static let thumbnail: CGFloat = 96
    static let spacing: CGFloat = 10
    static let inset: CGFloat = 16

    /// The right half narrowed to three columns of thumbnails as wide as
    /// they are in half of a page [page] points wide.
    static func threeColumnsWidth(page: CGFloat) -> CGFloat {
        let available = page / 2 - inset * 2
        let count = max(3, ((available + spacing) / (thumbnail + spacing)).rounded(.down))
        let tile = min(160, (available - (count - 1) * spacing) / count)
        return tile * 3 + spacing * 2 + inset * 2
    }
}
