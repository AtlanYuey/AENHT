import Shared
import SwiftData
import SwiftUI
import UIKit

@main
struct AENHTApp: App {
    @State private var settings = AppSettings.shared
    @State private var session = UserSession.shared
    @State private var downloads = DownloadManager.shared
    @State private var tagStore = TagStore.shared
    @State private var ehSession = EhSession.shared

    init() {
        // The bars' buttons (back, menus, actions) in the label color: white in
        // Dark Mode, black in Light, not the accent. iOS 26 draws them in UIKit,
        // with UIKit's tint, so SwiftUI's tint doesn't reach them.
        UINavigationBar.appearance().tintColor = .label
        if AppSignature.current != .same { Diagnostics.shared.log(category: "signature", message: AppSignature.current.rawValue) }
        FontLibrary.shared.start()
        ImageSetup.configure()
        Connectivity.shared.start()
        DownloadManager.shared.watchConnectivity()
        DownloadWork.shared.start()
        SettingsSync.shared.start(isPad: UIDevice.current.userInterfaceIdiom == .pad)
    }

    var body: some Scene {
        WindowGroup {
            Group {
                #if DEBUG
                if ReaderFixture.isActive {
                    ReaderFixtureScene().onAppear { ReaderFixture.configure(settings) }
                } else {
                    RootView()
                }
                #else
                RootView()
                #endif
            }
                .environment(settings)
                .environment(session)
                .environment(downloads)
                .environment(tagStore)
                .environment(ehSession)
                .modifier(AppFontText())
                .tint(settings.accent.color)
                .preferredColorScheme(settings.theme.colorScheme)
                .modifier(SoftScrollEdges())
                // For the whole window: the tabs' navigation stacks each have their own say otherwise.
                .statusBarHidden(AppChrome.shared.hidesStatusBar)
                .task { await session.reload() }
                .task { await tagStore.prepare() }
        }
        .modelContainer(AppModel.container)
    }
}

enum AppTab: Hashable {
    case home, favorites, history, more, search
}

/// The tabs with a floating glass tab bar at the bottom (PadRootView).
struct RootView: View {
    @State private var selection: AppTab = .home
    @Environment(AppSettings.self) private var settings
    @Environment(\.scenePhase) private var scenePhase
    @State private var clipboardLink: ClipboardLink?
    @State private var lock = AppLock.shared
    @State private var openedFromClipboard: ClipboardLink?
    /// The app is leaving the screen or off it: what In the Background says
    /// to hide is hidden. Not while it comes back (the system reports it
    /// "active" only when the unlock or app-switcher animation has ended:
    /// the blur would stay that long), nor for the app's own Face ID prompt.
    @State private var hidden = false

    var body: some View {
        // Search is on the Home page, so neither has a search tab.
        Group {
            if UIDevice.current.userInterfaceIdiom == .pad {
                // iPad: the floating glass tab bar at the bottom (PadRootView).
                PadRootView(selection: $selection)
            } else {
                phoneTabs
            }
        }
        .environment(\.privacyMode, hidden ? settings.backgroundPrivacy : .off)
        .blur(radius: hidden && settings.backgroundPrivacy == .blurApp ? 30 : 0)
        .overlay(alignment: .top) { RateNoticeBanner().padding(.top, 6) }
        .overlay(alignment: .top) { FolderSyncBanner().padding(.top, 52) }
        .overlay {
            // Locked, or (with the lock on, or Cover the App) in the app switcher.
            if lock.locked || ((lock.isEnabled || settings.backgroundPrivacy == .cover) && hidden) {
                LockCover(showsButton: lock.locked) { lock.unlock() }
            }
        }
        .onAppear { lock.unlock() }
        // Another tab chosen (on iPhone and iPad alike): its list may reload (Favorites).
        .onChange(of: selection) { _, tab in
            let chrome = AppChrome.shared
            chrome.tabOpened = TabTap(tab: tab == .search ? .home : tab, count: chrome.tabOpened.count + 1)
        }
        // Unlocked: the content shows at once, though the prompt is still going away.
        .onChange(of: lock.locked) { _, locked in if !locked { hidden = false } }
        .task {
            RateNotice.shared.watch(NHClient.shared.api.limiter)
            RateNotice.shared.watch(EhService.shared.api.limiter)
            DownloadManager.shared.resumeInterrupted()
            DownloadManager.shared.checkNewer()
        }
        // The downloads' notification was tapped: the Me tab opens them (OpensDownloads).
        .onChange(of: DownloadWork.shared.opensList, initial: true) { _, opens in
            if opens { selection = .more }
        }
        .onChange(of: scenePhase) { old, phase in
            switch phase {
            case .background: hidden = true
            // Leaving the screen (app switcher, Control Center…), but not the lock's own prompt.
            case .inactive: hidden = old == .active && !lock.prompting
            default: hidden = false
            }
            if phase == .background { lock.onBackground() }
            if phase == .active { lock.unlock() }
            if phase == .active { checkClipboard() }
            if phase == .active { WebDavService.shared.syncIfDue(); FolderSyncService.shared.watch() }
            if phase == .background { FolderSyncService.shared.enterBackground(); WebDavService.shared.syncIfDue(minutes: 0) }
            if old == .active, phase == .inactive { FolderSyncService.shared.leaving() }
        }
        .alert("Open Gallery?", isPresented: Binding(
            get: { clipboardLink != nil },
            set: { if !$0 { clipboardLink = nil } }
        )) {
            Button("Open") {
                openedFromClipboard = clipboardLink
                clipboardLink = nil
            }
            Button("Cancel", role: .cancel) { clipboardLink = nil }
        } message: {
            switch clipboardLink {
            case let .nh(id)?: Text("The clipboard contains a link to gallery #\(id).")
            case let .eh(gid, _)?: Text("The clipboard contains a link to an E-Hentai gallery (\(gid)).")
            case nil: EmptyView()
            }
        }
        .sheet(item: $openedFromClipboard) { link in
            RoutedNavigationStack {
                Group {
                    switch link {
                    case let .nh(id): GalleryDetailView(route: GalleryRoute(id: id))
                    case let .eh(gid, token): EhGalleryView(route: EhGalleryRoute(gid: gid, token: token))
                    }
                }
                    .galleryDestinations()
                    .barToolbar {
                        ToolbarItem(placement: .cancellationAction) {
                            Button("Close", systemImage: "xmark") { openedFromClipboard = nil }
                        }
                    }
            }
        }
    }

    /// iPhone: the system tab bar. With Hide Tab Bar When Scrolling on,
    /// iOS 26 shrinks it to a small button while a list scrolls down.
    private var phoneTabs: some View {
        TabView(selection: Binding(get: { selection }, set: { tab in
            // A tab tapped again (the system binding is set then too).
            if tab == selection { AppChrome.shared.tabReselected(tab) }
            selection = tab
        })) {
            Tab(settings.currentSite.displayName, systemImage: "house", value: AppTab.home) {
                RoutedNavigationStack {
                    HomeView().galleryDestinations()
                }
            }
            Tab("Favorites", systemImage: "heart", value: AppTab.favorites) {
                RoutedNavigationStack {
                    FavoritesView().galleryDestinations()
                }
            }
            Tab("History", systemImage: "clock", value: AppTab.history) {
                RoutedNavigationStack {
                    HistoryView().galleryDestinations()
                }
            }
            Tab("Me", systemImage: "person.crop.circle", value: AppTab.more) {
                RoutedNavigationStack {
                    MoreView().galleryDestinations()
                        .modifier(OpensDownloads())
                }
            }
        }
        .modifier(TabBarMinimize(enabled: settings.hideBarsOnScroll))
    }

    /// Offers to open a gallery link (nhentai, E-Hentai, ExHentai) found on the clipboard, once per link.
    private func checkClipboard() {
        guard settings.detectClipboard, UIPasteboard.general.hasURLs || UIPasteboard.general.hasStrings else {
            return
        }
        let text = UIPasteboard.general.url?.absoluteString ?? UIPasteboard.general.string ?? ""
        guard let link = Bridge.shared.findLink(text: text) else { return }
        let key = "lastClipboardLink"
        guard UserDefaults.standard.string(forKey: key) != link else { return }
        UserDefaults.standard.set(link, forKey: key)
        let parts = link.split(separator: ":").map(String.init)
        switch parts.first {
        case "nh" where settings.enabledSites.contains(.nhentai):
            if let id = Int(parts[1]) { clipboardLink = .nh(id) }
        case "eh" where settings.enabledSites.contains(.ehentai):
            if parts.count == 3, let gid = Int(parts[1]) { clipboardLink = .eh(gid, parts[2]) }
        case "ehpage" where settings.enabledSites.contains(.ehentai):
            // An image page link: its gallery's token is looked up first.
            if parts.count == 4, let gid = Int(parts[1]), let page = Int(parts[3]) {
                Task {
                    if let token = try? await EhService.shared.token(gid: gid, pageToken: parts[2], page: page) {
                        clipboardLink = .eh(gid, token)
                    }
                }
            }
        default: break
        }
    }
}

/// A gallery link found on the clipboard.
enum ClipboardLink: Identifiable, Hashable {
    case nh(Int)
    case eh(Int, String)

    var id: String {
        switch self {
        case let .nh(id): "nh:\(id)"
        case let .eh(gid, token): "eh:\(gid):\(token)"
        }
    }
}

extension GalleryRoute: Identifiable {}

/// iOS 26: the system tab bar shrinks to a small button while a list
/// scrolls down (the system handles it, so lists don't move).
private struct TabBarMinimize: ViewModifier {
    let enabled: Bool

    func body(content: Content) -> some View {
        if #available(iOS 26.0, *) {
            content.tabBarMinimizeBehavior(enabled ? .onScrollDown : .never)
        } else {
            content
        }
    }
}

/// iOS 26's soft, progressive scroll edge effect under bars, for every
/// scroll view in the app (instead of whatever the system default is).
struct SoftScrollEdges: ViewModifier {
    func body(content: Content) -> some View {
        if #available(iOS 26.0, *) {
            content.scrollEdgeEffectStyle(.soft, for: .all)
        } else {
            content
        }
    }
}

