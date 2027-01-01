import Observation
import Shared
import SwiftUI
import UIKit

enum ThemeMode: String, CaseIterable, Identifiable {
    case system, light, dark

    var id: String { rawValue }

    var title: String {
        switch self {
        case .system: String(localized: "System")
        case .light: String(localized: "Light")
        case .dark: String(localized: "Dark")
        }
    }

    var colorScheme: ColorScheme? {
        switch self {
        case .system: nil
        case .light: .light
        case .dark: .dark
        }
    }
}

enum AccentChoice: String, CaseIterable, Identifiable {
    case blue, indigo, purple, pink, red, orange, yellow, green, mint, teal, cyan, brown

    var id: String { rawValue }

    var color: Color {
        switch self {
        case .blue: .blue
        case .indigo: .indigo
        case .purple: .purple
        case .pink: .pink
        case .red: .red
        case .orange: .orange
        case .yellow: .yellow
        case .green: .green
        case .mint: .mint
        case .teal: .teal
        case .cyan: .cyan
        case .brown: .brown
        }
    }
}

enum GalleryListStyle: String, CaseIterable, Identifiable {
    case waterfall, compact, grid, list

    var id: String { rawValue }

    var title: String {
        switch self {
        case .waterfall: String(localized: "Waterfall")
        case .grid: String(localized: "Grid")
        case .compact: String(localized: "Waterfall (Compact)")
        case .list: String(localized: "List")
        }
    }

    var systemImage: String {
        switch self {
        case .waterfall: "rectangle.3.group"
        case .grid: "square.grid.2x2"
        case .compact: "photo.on.rectangle"
        case .list: "list.bullet"
        }
    }
}

/// Where the iPad tab bar sits at the bottom of the screen.
/// Where the iPad tab bar sits when it doesn't follow the hand.
enum TabBarPosition: String, CaseIterable, Identifiable {
    case leading, center, trailing

    var id: String { rawValue }

    var title: String {
        switch self {
        case .leading: String(localized: "Left")
        case .center: String(localized: "Center")
        case .trailing: String(localized: "Right")
        }
    }
}

/// How History and Downloads show their galleries: cards like Favorites
/// (in the list style), or a list with reading / download progress.
enum LibraryStyle: String, CaseIterable, Identifiable {
    case cards, list

    var id: String { rawValue }

    var title: String {
        switch self {
        case .cards: String(localized: "Cards")
        case .list: String(localized: "List")
        }
    }
}

/// How quickly the iPad tab bar follows the hand.
enum FollowSpeed: String, CaseIterable, Identifiable {
    case fast, medium, slow

    var id: String { rawValue }

    var title: String {
        switch self {
        case .fast: String(localized: "Fast")
        case .medium: String(localized: "Medium")
        case .slow: String(localized: "Slow")
        }
    }

    /// Touches in a row on the other side before the bar moves there.
    var touches: Int {
        switch self {
        case .fast: 1
        case .medium: 2
        case .slow: 4
        }
    }

    /// How long the bar takes to slide across.
    var duration: Double {
        switch self {
        case .fast: 0.3
        case .medium: 0.45
        case .slow: 0.65
        }
    }
}

/// How long the reader keeps the screen on after the last touch (so a
/// reader who falls asleep doesn't leave it on all night).
enum ScreenOn: String, CaseIterable, Identifiable {
    case off, fiveMinutes, tenMinutes, always

    var id: String { rawValue }
    var title: String {
        switch self {
        case .off: String(localized: "Off")
        case .fiveMinutes: String(localized: "5 Minutes")
        case .tenMinutes: String(localized: "10 Minutes")
        case .always: String(localized: "Always")
        }
    }

    /// nil: no time limit.
    var minutes: Int? {
        switch self {
        case .fiveMinutes: 5
        case .tenMinutes: 10
        default: nil
        }
    }
}

/// Where the reader's Settings and Auto Read buttons go: beside the bar,
/// each in its own bubble level with it (three bubbles in a row), floating
/// above it, or in it. Automatic: beside it on an iPad, above it on an
/// iPhone (where the slider needs the room).
enum ReaderButtonPlacement: String, CaseIterable, Identifiable {
    case automatic, beside, above, inBar

    var id: String { rawValue }
    var title: String {
        switch self {
        case .automatic: String(localized: "Automatic")
        case .beside: String(localized: "Beside the Bar")
        case .above: String(localized: "Above the Bar")
        case .inBar: String(localized: "In the Bar")
        }
    }

    /// What Automatic is on this device.
    func resolved(tablet: Bool) -> ReaderButtonPlacement {
        self == .automatic ? (tablet ? .beside : .above) : self
    }
}

/// Which side the reader's Auto Read button goes on, Reader Settings on the other.
enum AutoReadSide: String, CaseIterable, Identifiable {
    /// Auto Read on the right, Reader Settings on the left (the default).
    case right, left
    /// The side of the hand: where the screen was last touched.
    case hand

    var id: String { rawValue }
    var title: String {
        switch self {
        case .right: String(localized: "Right")
        case .left: String(localized: "Left")
        case .hand: String(localized: "Follows Your Hand")
        }
    }
}

/// Where taps turn pages in the reader.
enum TapZones: String, CaseIterable, Identifiable {
    case leftRight, topBottom

    var id: String { rawValue }
    var title: String {
        switch self {
        case .leftRight: String(localized: "Left and Right")
        case .topBottom: String(localized: "Top and Bottom")
        }
    }
}

/// What a swipe does in the reader (one way the pages don't turn).
enum ReaderGesture: String, CaseIterable, Identifiable {
    case none, exit, controls, goToPage, autoRead

    var id: String { rawValue }
    var title: String {
        switch self {
        case .none: String(localized: "Nothing")
        case .exit: String(localized: "Exit Reader")
        case .controls: String(localized: "Show or Hide Controls")
        case .goToPage: String(localized: "Go to Page…")
        case .autoRead: String(localized: "Start or Stop Auto Read")
        }
    }
}

/// What a gesture of the Apple Pencil does in the reader (double-tap, squeeze).
enum PencilAction: String, CaseIterable, Identifiable {
    case none, nextPage, previousPage, controls, autoRead

    var id: String { rawValue }
    var title: String {
        switch self {
        case .none: String(localized: "Nothing")
        case .nextPage: String(localized: "Next Page")
        case .previousPage: String(localized: "Previous Page")
        case .controls: String(localized: "Show or Hide Controls")
        case .autoRead: String(localized: "Start or Stop Auto Read")
        }
    }
}

/// What the app shows when it is in the background (the app switcher's picture).
enum BackgroundPrivacy: String, CaseIterable, Identifiable {
    case off, blurApp, cover, blurContent, blurImages

    var id: String { rawValue }

    var title: String {
        switch self {
        case .off: String(localized: "Off")
        case .blurApp: String(localized: "Blur the Whole App")
        case .cover: String(localized: "Cover the App")
        case .blurContent: String(localized: "Blur Pictures and Text")
        case .blurImages: String(localized: "Blur Pictures")
        }
    }
}

/// A row of covers pinned above the Home feed (at most two per site).
enum HomeRow: String, CaseIterable, Identifiable {
    case nhPopular = "nh-popular", nhToday = "nh-today", nhWeek = "nh-week", nhMonth = "nh-month", nhAll = "nh-all"
    case ehPopular = "eh-popular", ehDay = "eh-day", ehMonth = "eh-month", ehYear = "eh-year", ehAll = "eh-all"

    static let maximum = 2

    var id: String { rawValue }
    var site: SiteKind { rawValue.hasPrefix("nh") ? .nhentai : .ehentai }

    /// The English title, also the localization key.
    var titleKey: String {
        switch self {
        case .nhPopular, .ehPopular: "Popular Now"
        case .nhToday: "Popular Today"
        case .nhWeek: "Popular This Week"
        case .nhMonth: "Popular This Month"
        case .nhAll: "All-Time Popular"
        case .ehDay: "Top Galleries Yesterday"
        case .ehMonth: "Top Galleries This Month"
        case .ehYear: "Top Galleries This Year"
        case .ehAll: "Top Galleries of All Time"
        }
    }

    var title: String { String(localized: String.LocalizationValue(titleKey)) }

    static func rows(for site: SiteKind) -> [HomeRow] { allCases.filter { $0.site == site } }
}

/// Two pages side by side in the left-to-right / right-to-left modes.
/// How a swipe turns the paged reader's pages (Reading › Swipe to Turn).
enum SwipeTurn: String, CaseIterable, Identifiable {
    /// The pages slide with the finger.
    case slide
    /// The pages don't move: the page fades away with a soft edge following the finger.
    case sweep

    var id: String { rawValue }

    var title: LocalizedStringKey {
        switch self {
        case .slide: "Slide"
        case .sweep: "Swipe Fade"
        }
    }
}

/// How a tap (or a page button) turns the paged reader's pages (Reading › Tap to Turn).
enum TapTurn: String, CaseIterable, Identifiable {
    /// The new page slides in.
    case slide
    /// The whole page fades into the next.
    case fade
    /// The page fades away in a circle spreading from the finger.
    case spread

    var id: String { rawValue }

    var title: LocalizedStringKey {
        switch self {
        case .slide: "Slide"
        case .fade: "Page Fade"
        case .spread: "Spread Fade"
        }
    }
}

enum DoublePage: String, CaseIterable, Identifiable {
    case off, landscape, always

    var id: String { rawValue }

    var title: String {
        switch self {
        case .off: String(localized: "Off")
        case .landscape: String(localized: "In Landscape")
        case .always: String(localized: "Always")
        }
    }
}

enum ReadMode: String, CaseIterable, Identifiable {
    case leftToRight, rightToLeft, verticalPaged
    /// Continuous vertical scroll (webtoon style).
    case vertical
    /// Continuous vertical scroll with a black gap between pages.
    case verticalGap
    /// Continuous sideways scroll, the pages side by side.
    case horizontal, horizontalRtl

    /// Whether pages are turned one at a time.
    var isPaged: Bool { self == .leftToRight || self == .rightToLeft || self == .verticalPaged }
    /// The pages go sideways.
    var isSideways: Bool { self == .leftToRight || self == .rightToLeft || self == .horizontal || self == .horizontalRtl }
    /// The next page is on the left.
    var isRTL: Bool { self == .rightToLeft || self == .horizontalRtl }

    var id: String { rawValue }

    var title: String {
        switch self {
        case .leftToRight: String(localized: "Left to Right")
        case .rightToLeft: String(localized: "Right to Left")
        case .verticalPaged: String(localized: "Top to Bottom")
        case .vertical: String(localized: "Continuous (Webtoon)")
        case .verticalGap: String(localized: "Continuous with Gaps")
        case .horizontal: String(localized: "Continuous, Left to Right")
        case .horizontalRtl: String(localized: "Continuous, Right to Left")
        }
    }

    var systemImage: String {
        switch self {
        case .leftToRight: "arrow.right.square"
        case .rightToLeft: "arrow.left.square"
        case .verticalPaged: "arrow.down.square"
        case .vertical: "scroll"
        case .verticalGap: "rectangle.grid.1x2"
        case .horizontal, .horizontalRtl: "rectangle.split.3x1"
        }
    }
}

/// What the right half of a gallery page shows on a tablet held sideways.
enum TabletDetailContent: String, CaseIterable, Identifiable {
    /// Every page's thumbnail.
    case pages
    /// Other versions, galleries like it and the comments (the pages stay on the left).
    case related

    var id: Self { self }

    var title: LocalizedStringKey {
        switch self {
        case .pages: "Pages"
        case .related: "Other Versions, Similar and Comments"
        }
    }
}

/// App settings, persisted in UserDefaults.
@Observable
final class AppSettings {
    static let shared = AppSettings()

    @ObservationIgnored private let defaults = UserDefaults.standard
    /// Set while values from iCloud are applied, so they are not sent back.
    @ObservationIgnored private var isApplyingSynced = false

    var theme: ThemeMode { didSet { save(theme.rawValue, "theme") } }
    var accent: AccentChoice { didSet { save(accent.rawValue, "accent") } }
    var listStyle: GalleryListStyle { didSet { save(listStyle.rawValue, "listStyle") } }
    /// Columns of cards in portrait and landscape, a pair for iPhones and
    /// one for iPads: each kind of device uses its own, also when synced.
    var phoneColumnsPortrait: Int { didSet { save(phoneColumnsPortrait, "phoneColumnsPortrait") } }
    var phoneColumnsLandscape: Int { didSet { save(phoneColumnsLandscape, "phoneColumnsLandscape") } }
    var padColumnsPortrait: Int { didSet { save(padColumnsPortrait, "padColumnsPortrait") } }
    var padColumnsLandscape: Int { didSet { save(padColumnsLandscape, "padColumnsLandscape") } }
    /// Whether the column counts sync over iCloud (stored on this device only).
    var syncColumns: Bool {
        didSet {
            defaults.set(syncColumns, forKey: "syncColumns")
            // Turned on here: this device's counts become the synced ones.
            if syncColumns, !oldValue { SettingsSync.shared.pushColumns() }
        }
    }
    var blurCovers: Bool { didSet { save(blurCovers, "blurCovers") } }
    var showTags: Bool { didSet { save(showTags, "showTags") } }
    var translateTags: Bool { didSet { save(translateTags, "translateTags") } }

    var homeLanguage: LanguageFilter { didSet { save(homeLanguage.rawValue, "homeLanguage") } }
    var homeSort: SearchSort { didSet { save(homeSort.rawValue, "homeSort") } }
    var searchLanguage: LanguageFilter { didSet { save(searchLanguage.rawValue, "searchLanguage") } }
    var searchSort: SearchSort { didSet { save(searchSort.rawValue, "searchSort") } }

    // MARK: The gallery being read

    /// The gallery open in the reader (its uid), and its own settings when it has them.
    private var readingKey: String?
    private var ownReading: GalleryReading?

    /// The reader opened [uid]: read its own way, when it has one.
    func readingStarted(_ uid: String) {
        guard readingKey != uid else { return }
        readingKey = uid
        ownReading = GalleryReadings.get(uid)
    }

    /// The reader is made (and made again, while another tab shows): it has the gallery's own way from its first frame.
    func readerOpens(_ uid: String) {
        if readingKey == nil { readingStarted(uid) }
    }

    /// The reader of [uid] (nil: any) is away.
    func readingEnded(_ uid: String? = nil) {
        guard let readingKey, uid == nil || readingKey == uid else { return }
        self.readingKey = nil
        ownReading = nil
    }

    /// A gallery is open in the reader (it can have its own settings).
    var isReading: Bool { readingKey != nil }

    /// Only for This Gallery: how the pages go is kept for the gallery being read, the others keep theirs.
    var onlyThisGallery: Bool {
        get { ownReading != nil }
        set {
            guard let readingKey, newValue != onlyThisGallery else { return }
            ownReading = newValue ? GalleryReading(
                readMode: usualReadMode.rawValue, doublePage: usualDoublePage.rawValue, doublePageCover: usualDoublePageCover,
                doublePageSingleStep: usualDoublePageSingleStep, pageGap: usualPageGap, pageScale: usualContinuousPageScale,
                autoCrop: usualAutoCrop
            ) : nil
            GalleryReadings.set(readingKey, ownReading)
            layoutRevision &+= 1
        }
    }

    /// Changes the gallery's own settings; false when it has none (the usual ones change then).
    private func changeOwn(_ change: (inout GalleryReading) -> Void) -> Bool {
        guard let readingKey, var own = ownReading else { return false }
        change(&own)
        if own != ownReading {
            ownReading = own
            GalleryReadings.set(readingKey, own)
        }
        return true
    }

    var readMode: ReadMode {
        get { ownReading.flatMap { ReadMode(rawValue: $0.readMode) } ?? usualReadMode }
        set { if !changeOwn({ $0.readMode = newValue.rawValue }) { usualReadMode = newValue } else { layoutRevision &+= 1 } }
    }
    private var usualReadMode: ReadMode { didSet { save(usualReadMode.rawValue, "readMode") } }
    var autoReadInterval: Double { didSet { save(autoReadInterval, "autoReadInterval") } }
    var autoScrollSecondsPerScreen: Double { didSet { save(autoScrollSecondsPerScreen, "autoScrollSecondsPerScreen") } }
    var continueAutoScrollOnDrag: Bool { didSet { save(continueAutoScrollOnDrag, "continueAutoScrollOnDrag") } }
    /// Continuous modes: the page size set with two fingers stays (across pages and readers).
    var keepContinuousPageSize: Bool {
        didSet {
            defaults.set(keepContinuousPageSize, forKey: "keepContinuousPageSize")
            if !keepContinuousPageSize { usualContinuousPageScale = 1; continuousPageScale = 1 }
        }
    }
    /// That size, against the default one (a whole page on screen).
    var continuousPageScale: Double {
        get { ownReading?.pageScale ?? usualContinuousPageScale }
        set { if !changeOwn({ $0.pageScale = newValue }) { usualContinuousPageScale = newValue } }
    }
    private var usualContinuousPageScale: Double { didSet { defaults.set(usualContinuousPageScale, forKey: "continuousPageScale") } }
    /// Paged modes: pinching can make a page smaller than the screen (off: it fills the screen at least).
    var allowSmallerPages: Bool { didSet { save(allowSmallerPages, "allowSmallerPages") } }

    // Tablet Layout (an iPad held sideways). The screen is this device's: not synced.
    /// Home: the two pinned rows side by side.
    var tabletHome: Bool { didSet { defaults.set(tabletHome, forKey: "tabletHome") } }
    /// Gallery pages: details on the left, [tabletDetailContent] on the right.
    var tabletDetail: Bool { didSet { defaults.set(tabletDetail, forKey: "tabletDetail") } }
    var tabletDetailContent: TabletDetailContent {
        didSet { defaults.set(tabletDetailContent.rawValue, forKey: "tabletDetailContent") }
    }
    /// The pages on the right: three columns of the usual thumbnails, not half the page.
    var tabletNarrowPages: Bool { didSet { defaults.set(tabletNarrowPages, forKey: "tabletNarrowPages") } }
    /// Me: the list on the left, the chosen page on the right.
    var tabletMe: Bool { didSet { defaults.set(tabletMe, forKey: "tabletMe") } }
    var preloadPages: Int { didSet { save(preloadPages, "preloadPages") } }
    var tapToTurnPages: Bool { didSet { save(tapToTurnPages, "tapToTurnPages") } }
    /// The reader: a double tap on the status bar or the title goes to the first page (a single tap does nothing).
    var doubleTapTopToStart: Bool { didSet { save(doubleTapTopToStart, "doubleTapTopToStart") } }
    /// The reader's Reader Settings button, floating on one side above the control bar.
    var readerSettingsButton: Bool { didSet { save(readerSettingsButton, "readerSettingsButton") } }
    /// The reader's Auto Read / Auto Scroll button, floating on one side above the control bar.
    var autoReadButton: Bool { didSet { save(autoReadButton, "autoReadButton") } }
    /// With both buttons: Auto Read's side (Reader Settings on the other).
    var autoReadSide: AutoReadSide { didSet { save(autoReadSide.rawValue, "autoReadSide") } }
    /// Only a tap in the middle shows or hides the reader's controls; the sides do nothing.
    var controlsMiddleOnly: Bool { didSet { save(controlsMiddleOnly, "controlsMiddleOnly") } }
    /// Where Reader Settings and Auto Read go (Controls › Control Bar).
    var readerButtonPlacement: ReaderButtonPlacement { didSet { save(readerButtonPlacement.rawValue, "readerButtonPlacement") } }
    /// Auto Read stays on screen, where it is, while the controls are away.
    var autoReadPinned: Bool { didSet { save(autoReadPinned, "autoReadPinned") } }
    /// Favorites reload each time their tab is opened.
    var favoritesRefreshOnOpen: Bool { didSet { save(favoritesRefreshOnOpen, "favoritesRefreshOnOpen") } }
    var animatePageTurns: Bool { didSet { save(animatePageTurns, "animatePageTurns") } }
    /// Gap between pages in the "Continuous with Gaps" mode, in points.
    var pageGap: Double {
        get { ownReading?.pageGap ?? usualPageGap }
        set { if !changeOwn({ $0.pageGap = newValue }) { usualPageGap = newValue } }
    }
    private var usualPageGap: Double { didSet { save(usualPageGap, "pageGap") } }
    var screenOn: ScreenOn { didSet { save(screenOn.rawValue, "screenOn") } }
    var detectClipboard: Bool { didSet { save(detectClipboard, "detectClipboard") } }
    var tabBarPosition: TabBarPosition { didSet { save(tabBarPosition.rawValue, "tabBarPosition") } }
    /// iPad: the tab bar moves to the side of the hand in use.
    var followHand: Bool { didSet { save(followHand, "followHand") } }
    var followSpeed: FollowSpeed { didSet { save(followSpeed.rawValue, "followSpeed") } }
    var saveSearchHistory: Bool { didSet { save(saveSearchHistory, "saveSearchHistory") } }
    /// Scrolling a list down slides the tab bar away.
    var hideBarsOnScroll: Bool { didSet { save(hideBarsOnScroll, "hideBarsOnScroll") } }
    /// Seconds without a touch before the reader's controls hide (3 at least).
    var readerControlsDelay: Double { didSet { save(readerControlsDelay, "readerControlsDelay") } }
    var libraryStyle: LibraryStyle { didSet { save(libraryStyle.rawValue, "libraryStyle") } }
    /// Recent search terms, newest first; synced with the settings.
    var recentSearches: [String] { didSet { save(recentSearches, "recentSearches") } }

    // MARK: Sites

    var nhentaiEnabled: Bool { didSet { save(nhentaiEnabled, "nhentaiEnabled") } }
    var ehentaiEnabled: Bool { didSet { save(ehentaiEnabled, "ehentaiEnabled") } }
    /// The site the home page is on (this device only).
    var homeSite: SiteKind { didSet { defaults.set(homeSite.rawValue, forKey: "homeSite") } }
    /// Which site the home page opens on: the last one, or a fixed one.
    var homeSiteDefault: SiteChoice { didSet { save(homeSiteDefault.rawValue, "homeSiteDefault") } }
    /// E-Hentai requests go to exhentai.org.
    var useExHentai: Bool { didSet { save(useExHentai, "useExHentai") } }
    var ehHomeList: EhHomeList { didSet { defaults.set(ehHomeList.rawValue, forKey: "ehHomeList") } }
    var favoritesSite: SiteChoice { didSet { save(favoritesSite.rawValue, "favoritesSite") } }
    var historySite: SiteChoice { didSet { save(historySite.rawValue, "historySite") } }
    var downloadsSite: SiteChoice { didSet { save(downloadsSite.rawValue, "downloadsSite") } }
    var searchSite: SiteChoice { didSet { save(searchSite.rawValue, "searchSite") } }
    /// Search runs on both sites at once (twice the requests).
    var searchBothSites: Bool { didSet { save(searchBothSites, "searchBothSites") } }
    /// Reader: page brightness (0.2–1), separate from the screen's.
    var readerBrightness: Double { didSet { save(readerBrightness, "readerBrightness") } }
    var readerGrayscale: Bool { didSet { save(readerGrayscale, "readerGrayscale") } }
    var readerInvert: Bool { didSet { save(readerInvert, "readerInvert") } }
    var superResolution: SuperResolutionMode { didSet { save(superResolution.rawValue, "superResolution") } }
    var superResolutionModel: SuperResolutionModel { didSet { save(superResolutionModel.rawValue, "superResolutionModel") } }
    /// Translation: Apple's on-device translation is the last fallback (or the only one).
    var deviceTranslation: Bool { didSet { save(deviceTranslation, "deviceTranslation") } }
    /// Reader: two pages side by side (left-to-right / right-to-left modes).
    var doublePage: DoublePage {
        get { ownReading.flatMap { DoublePage(rawValue: $0.doublePage) } ?? usualDoublePage }
        set { if !changeOwn({ $0.doublePage = newValue.rawValue }) { usualDoublePage = newValue } else { layoutRevision &+= 1 } }
    }
    private var usualDoublePage: DoublePage { didSet { save(usualDoublePage.rawValue, "doublePage") } }
    /// Reader, double page: the first page (the cover) stays alone.
    var doublePageCover: Bool {
        get { ownReading?.doublePageCover ?? usualDoublePageCover }
        set { if !changeOwn({ $0.doublePageCover = newValue }) { usualDoublePageCover = newValue } }
    }
    private var usualDoublePageCover: Bool { didSet { save(usualDoublePageCover, "doublePageCover") } }
    /// Double page: a turn moves on by one page instead of two.
    var doublePageSingleStep: Bool {
        get { ownReading?.doublePageSingleStep ?? usualDoublePageSingleStep }
        set { if !changeOwn({ $0.doublePageSingleStep = newValue }) { usualDoublePageSingleStep = newValue } }
    }
    private var usualDoublePageSingleStep: Bool { didSet { save(usualDoublePageSingleStep, "doublePageSingleStep") } }
    /// A swipe turns the page with a fade sweeping the way it went; the pages don't move with the finger.
    var swipeFades: Bool { didSet { save(swipeFades, "swipeFades") } }
    /// How a swipe and a tap turn pages. Also kept as swipeFades and
    /// animatePageTurns (the Android app's settings, synced).
    var swipeTurn: SwipeTurn {
        didSet {
            save(swipeTurn.rawValue, "swipeTurn")
            if swipeFades != (swipeTurn == .sweep) { swipeFades = swipeTurn == .sweep }
        }
    }
    var tapTurn: TapTurn {
        didSet {
            save(tapTurn.rawValue, "tapTurn")
            if animatePageTurns != (tapTurn == .slide) { animatePageTurns = tapTurn == .slide }
        }
    }
    /// Reader: plain white / black margins are cut off the pages (paged modes).
    var autoCrop: Bool {
        get { ownReading?.autoCrop ?? usualAutoCrop }
        set { if !changeOwn({ $0.autoCrop = newValue }) { usualAutoCrop = newValue } }
    }
    private var usualAutoCrop: Bool { didSet { save(usualAutoCrop, "autoCrop") } }
    /// Rows pinned above the Home feed, both sites ("nh-popular,eh-popular").
    var homeRowsRaw: String { didSet { save(homeRowsRaw, "homeRows") } }
    /// E-Hentai commenters whose comments are hidden (names, one per line).
    var blockedCommenters: String { didSet { save(blockedCommenters, "blockedCommenters") } }
    /// Reader: taps on the left / right edges, or the top / bottom ones, turn pages.
    var tapZones: TapZones { didSet { save(tapZones.rawValue, "tapZones") } }
    /// Reader swipes the pages don't use: up / down in the left-right modes, left / right in the top-to-bottom ones.
    var swipeUp: ReaderGesture { didSet { save(swipeUp.rawValue, "swipeUp") } }
    /// The Apple Pencil in the reader: a double-tap (2nd generation, Pro) and a squeeze (Pro).
    var pencilDoubleTap: PencilAction { didSet { save(pencilDoubleTap.rawValue, "pencilDoubleTap") } }
    var pencilSqueeze: PencilAction { didSet { save(pencilSqueeze.rawValue, "pencilSqueeze") } }
    /// A keyboard's or Bluetooth page turner's arrows, Page Up / Down and Space turn pages.
    var pageKeys: Bool { didSet { save(pageKeys, "pageKeys") } }
    /// Their next and previous the other way round (some page turners).
    var pageKeysSwap: Bool { didSet { save(pageKeysSwap, "pageKeysSwap") } }
    /// The gestures the pencil used with this iPad has sent (which pencil it is): this device's.
    var pencilSeen: PencilSeen { didSet { defaults.set(pencilSeen.rawValue, forKey: "pencilSeen") } }
    var swipeDown: ReaderGesture { didSet { save(swipeDown.rawValue, "swipeDown") } }
    var swipeLeft: ReaderGesture { didSet { save(swipeLeft.rawValue, "swipeLeft") } }
    var swipeRight: ReaderGesture { didSet { save(swipeRight.rawValue, "swipeRight") } }
    /// Downloads: galleries downloading at once (the rest wait their turn).
    var downloadGalleries: Int { didSet { save(downloadGalleries, "downloadGalleries") } }
    /// Downloads: pages of one gallery at once (E-Hentai uses at most 3).
    var downloadPages: Int { didSet { save(downloadPages, "downloadPages") } }
    /// Downloads: tries again this many times when a page fails.
    var downloadRetries: Int { didSet { save(downloadRetries, "downloadRetries") } }
    /// Downloads: seconds to wait before each page.
    var downloadInterval: Double { didSet { save(downloadInterval, "downloadInterval") } }
    /// E-Hentai downloads: the original images (cost GP when large).
    var ehOriginalImages: Bool { didSet { save(ehOriginalImages, "ehOriginalImages") } }
    /// Downloads go on while another app is in front.
    var downloadInBackground: Bool { didSet { save(downloadInBackground, "downloadInBackground") } }
    /// A notification when the downloads are done while the app is away.
    var downloadNotices: Bool { didSet { save(downloadNotices, "downloadNotices") } }
    /// E-Hentai downloads: asks once a day which have a newer version.
    var checkNewerVersions: Bool { didSet { save(checkNewerVersions, "checkNewerVersions") } }
    /// Favorites: an E-Hentai favorite's note shows under its title.
    var favoriteNotes: Bool { didSet { save(favoriteNotes, "favoriteNotes") } }
    /// The reader in full screen: the time and the battery at the top.
    var readerClock: Bool { didSet { save(readerClock, "readerClock") } }
    /// What the app shows in the background / app switcher.
    var backgroundPrivacy: BackgroundPrivacy { didSet { save(backgroundPrivacy.rawValue, "backgroundPrivacy") } }

    var blockedCommenterSet: Set<String> {
        Set(blockedCommenters.split(separator: "\n").map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty })
    }

    func blockCommenter(_ name: String) {
        blockedCommenters = (blockedCommenterSet.union([name])).sorted().joined(separator: "\n")
    }

    func unblockCommenter(_ name: String) {
        blockedCommenters = blockedCommenterSet.subtracting([name]).sorted().joined(separator: "\n")
    }

    func homeRows(for site: SiteKind) -> [HomeRow] {
        Array(homeRowsRaw.split(separator: ",").compactMap { HomeRow(rawValue: String($0)) }.filter { $0.site == site }.prefix(HomeRow.maximum))
    }

    func setHomeRows(_ rows: [HomeRow], for site: SiteKind) {
        var unique: [HomeRow] = []
        for row in rows where !unique.contains(row) { unique.append(row) }
        let others = homeRowsRaw.split(separator: ",").compactMap { HomeRow(rawValue: String($0)) }.filter { $0.site != site }
        homeRowsRaw = (others + unique.prefix(HomeRow.maximum)).map(\.rawValue).joined(separator: ",")
    }
    /// The user's language models for translation, in order (JSON; keys are in the Keychain).
    var llmServices: String { didSet { save(llmServices, "llmServices") } }
    /// Filter rules for both sites (JSON, see the shared ContentFilter).
    var filterRules: String { didSet { save(filterRules, "filterRules") } }
    /// Lists also leave out galleries with tags on the nhentai account's blacklist.
    var useNhBlacklist: Bool { didSet { save(useNhBlacklist, "useNhBlacklist") } }
    /// E-Hentai favorite folders Favorites › All shows (all ten by default).
    var favoritesAllFolders: [Int] { didSet { save(favoritesAllFolders, "favoritesAllFolders") } }

    /// The sites in use (at least one).
    var enabledSites: [SiteKind] {
        let sites = SiteKind.allCases.filter { $0 == .nhentai ? nhentaiEnabled : ehentaiEnabled }
        return sites.isEmpty ? [.nhentai] : sites
    }

    /// The home page's site, if it is still in use.
    var currentSite: SiteKind { enabledSites.contains(homeSite) ? homeSite : enabledSites[0] }

    /// The site a screen opens on for [choice]; nil means both.
    func site(_ choice: SiteChoice) -> SiteKind? {
        if enabledSites.count == 1 { return enabledSites[0] }
        switch choice {
        case .follow: return currentSite
        case .nh: return .nhentai
        case .eh: return .ehentai
        case .all: return nil
        }
    }

    /// The site a new search starts on.
    var searchStartSite: SiteKind { site(searchSite) ?? currentSite }

    private init() {
        let d = UserDefaults.standard
        theme = ThemeMode(rawValue: d.string(forKey: "theme") ?? "") ?? .system
        accent = AccentChoice(rawValue: d.string(forKey: "accent") ?? "") ?? .blue
        listStyle = GalleryListStyle(rawValue: d.string(forKey: "listStyle") ?? "") ?? .waterfall
        phoneColumnsPortrait = Self.columns(d.object(forKey: "phoneColumnsPortrait"), landscape: false) ?? 2
        phoneColumnsLandscape = Self.columns(d.object(forKey: "phoneColumnsLandscape"), landscape: true) ?? 4
        padColumnsPortrait = Self.columns(d.object(forKey: "padColumnsPortrait"), landscape: false) ?? 3
        padColumnsLandscape = Self.columns(d.object(forKey: "padColumnsLandscape"), landscape: true) ?? 5
        syncColumns = d.object(forKey: "syncColumns") as? Bool ?? true
        blurCovers = d.bool(forKey: "blurCovers")
        showTags = d.object(forKey: "showTags") as? Bool ?? true
        translateTags = d.object(forKey: "translateTags") as? Bool
            ?? (Locale.preferredLanguages.first?.hasPrefix("zh") ?? false)
        homeLanguage = LanguageFilter(rawValue: d.string(forKey: "homeLanguage") ?? "") ?? .all
        homeSort = SearchSort(rawValue: d.string(forKey: "homeSort") ?? "") ?? .recent
        searchLanguage = LanguageFilter(rawValue: d.string(forKey: "searchLanguage") ?? "") ?? .all
        searchSort = SearchSort(rawValue: d.string(forKey: "searchSort") ?? "") ?? .popular
        usualReadMode = ReadMode(rawValue: d.string(forKey: "readMode") ?? "") ?? .leftToRight
        autoReadInterval = d.object(forKey: "autoReadInterval") as? Double ?? 3
        autoScrollSecondsPerScreen = ReaderAutoScroll.shared.secondsPerScreen(value: d.object(forKey: "autoScrollSecondsPerScreen") as? Double ?? 10)
        continueAutoScrollOnDrag = d.bool(forKey: "continueAutoScrollOnDrag")
        keepContinuousPageSize = d.object(forKey: "keepContinuousPageSize") as? Bool ?? true
        allowSmallerPages = d.bool(forKey: "allowSmallerPages")
        usualContinuousPageScale = d.object(forKey: "continuousPageScale") as? Double ?? 1
        tabletHome = d.object(forKey: "tabletHome") as? Bool ?? true
        tabletDetail = d.object(forKey: "tabletDetail") as? Bool ?? true
        tabletDetailContent = TabletDetailContent(rawValue: d.string(forKey: "tabletDetailContent") ?? "") ?? .pages
        tabletNarrowPages = d.bool(forKey: "tabletNarrowPages")
        tabletMe = d.object(forKey: "tabletMe") as? Bool ?? true
        preloadPages = d.object(forKey: "preloadPages") as? Int ?? 4
        tapToTurnPages = d.object(forKey: "tapToTurnPages") as? Bool ?? true
        doubleTapTopToStart = d.object(forKey: "doubleTapTopToStart") as? Bool ?? true
        readerSettingsButton = d.object(forKey: "readerSettingsButton") as? Bool ?? true
        autoReadButton = d.object(forKey: "autoReadButton") as? Bool ?? true
        autoReadSide = AutoReadSide(rawValue: d.string(forKey: "autoReadSide") ?? "") ?? .right
        controlsMiddleOnly = d.object(forKey: "controlsMiddleOnly") as? Bool ?? false
        readerButtonPlacement = ReaderButtonPlacement(rawValue: d.string(forKey: "readerButtonPlacement") ?? "") ?? .automatic
        autoReadPinned = d.object(forKey: "autoReadPinned") as? Bool ?? false
        favoritesRefreshOnOpen = d.object(forKey: "favoritesRefreshOnOpen") as? Bool ?? true
        animatePageTurns = d.object(forKey: "animatePageTurns") as? Bool ?? true
        usualPageGap = d.object(forKey: "pageGap") as? Double ?? 6
        screenOn = ScreenOn(rawValue: d.string(forKey: "screenOn") ?? "") ?? .fiveMinutes
        // Reading the clipboard shows the system paste prompt: opt in.
        detectClipboard = d.object(forKey: "detectClipboard") as? Bool ?? true
        tabBarPosition = TabBarPosition(rawValue: d.string(forKey: "tabBarPosition") ?? "") ?? .center
        followHand = d.object(forKey: "followHand") as? Bool ?? false
        followSpeed = FollowSpeed(rawValue: d.string(forKey: "followSpeed") ?? "") ?? .fast
        saveSearchHistory = d.object(forKey: "saveSearchHistory") as? Bool ?? true
        hideBarsOnScroll = d.object(forKey: "hideBarsOnScroll") as? Bool ?? false
        readerControlsDelay = min(max(d.object(forKey: "readerControlsDelay") as? Double ?? 3, 3), 10)
        libraryStyle = LibraryStyle(rawValue: d.string(forKey: "libraryStyle") ?? "") ?? .cards
        recentSearches = d.stringArray(forKey: "recentSearches") ?? []
        nhentaiEnabled = d.object(forKey: "nhentaiEnabled") as? Bool ?? true
        ehentaiEnabled = d.object(forKey: "ehentaiEnabled") as? Bool ?? true
        let siteDefault = SiteChoice(rawValue: d.string(forKey: "homeSiteDefault") ?? "") ?? .follow
        homeSiteDefault = siteDefault
        let lastSite = SiteKind(rawValue: d.string(forKey: "homeSite") ?? "") ?? .nhentai
        homeSite = siteDefault == .nh ? .nhentai : siteDefault == .eh ? .ehentai : lastSite
        useExHentai = d.bool(forKey: "useExHentai")
        ehHomeList = EhHomeList(rawValue: d.string(forKey: "ehHomeList") ?? "") ?? .latest
        favoritesSite = SiteChoice(rawValue: d.string(forKey: "favoritesSite") ?? "") ?? .follow
        historySite = SiteChoice(rawValue: d.string(forKey: "historySite") ?? "") ?? .all
        downloadsSite = SiteChoice(rawValue: d.string(forKey: "downloadsSite") ?? "") ?? .all
        searchSite = SiteChoice(rawValue: d.string(forKey: "searchSite") ?? "") ?? .follow
        searchBothSites = d.bool(forKey: "searchBothSites")
        favoritesAllFolders = (d.array(forKey: "favoritesAllFolders") as? [Int]) ?? Array(0..<10)
        filterRules = d.string(forKey: "filterRules") ?? ""
        llmServices = d.string(forKey: "llmServices") ?? ""
        readerBrightness = min(max(d.object(forKey: "readerBrightness") as? Double ?? 1, 0.2), 1)
        readerGrayscale = d.bool(forKey: "readerGrayscale")
        readerInvert = d.bool(forKey: "readerInvert")
        superResolution = SuperResolutionMode(rawValue: d.string(forKey: "superResolution") ?? "") ?? .auto
        superResolutionModel = SuperResolutionModel(rawValue: d.string(forKey: "superResolutionModel") ?? "") ?? .standard
        deviceTranslation = d.object(forKey: "deviceTranslation") as? Bool ?? true
        usualDoublePage = DoublePage(rawValue: d.string(forKey: "doublePage") ?? "") ?? .landscape
        usualDoublePageCover = d.object(forKey: "doublePageCover") as? Bool ?? true
        usualDoublePageSingleStep = d.bool(forKey: "doublePageSingleStep")
        swipeFades = d.bool(forKey: "swipeFades")
        let oldTurn = d.string(forKey: "pageTurn")
        swipeTurn = SwipeTurn(rawValue: d.string(forKey: "swipeTurn") ?? "")
            ?? (oldTurn == "sweep" || d.bool(forKey: "swipeFades") ? .sweep : .slide)
        tapTurn = TapTurn(rawValue: d.string(forKey: "tapTurn") ?? "")
            ?? (oldTurn == "spread" ? .spread : (d.object(forKey: "animatePageTurns") as? Bool ?? true) ? .slide : .fade)
        usualAutoCrop = d.bool(forKey: "autoCrop")
        homeRowsRaw = d.string(forKey: "homeRows") ?? "nh-popular,nh-week,eh-day,eh-popular"
        blockedCommenters = d.string(forKey: "blockedCommenters") ?? ""
        tapZones = TapZones(rawValue: d.string(forKey: "tapZones") ?? "") ?? .leftRight
        swipeUp = ReaderGesture(rawValue: d.string(forKey: "swipeUp") ?? "") ?? .none
        pencilDoubleTap = PencilAction(rawValue: d.string(forKey: "pencilDoubleTap") ?? "") ?? .nextPage
        pencilSqueeze = PencilAction(rawValue: d.string(forKey: "pencilSqueeze") ?? "") ?? .previousPage
        pageKeys = d.object(forKey: "pageKeys") as? Bool ?? true
        pageKeysSwap = d.bool(forKey: "pageKeysSwap")
        pencilSeen = PencilSeen(rawValue: d.integer(forKey: "pencilSeen")) ?? .nothing
        swipeDown = ReaderGesture(rawValue: d.string(forKey: "swipeDown") ?? "") ?? .exit
        swipeLeft = ReaderGesture(rawValue: d.string(forKey: "swipeLeft") ?? "") ?? .none
        swipeRight = ReaderGesture(rawValue: d.string(forKey: "swipeRight") ?? "") ?? .exit
        downloadGalleries = min(max(d.object(forKey: "downloadGalleries") as? Int ?? 2, 1), 5)
        downloadPages = min(max(d.object(forKey: "downloadPages") as? Int ?? 3, 1), 6)
        downloadRetries = min(max(d.object(forKey: "downloadRetries") as? Int ?? 2, 0), 5)
        downloadInterval = min(max(d.double(forKey: "downloadInterval"), 0), 5)
        ehOriginalImages = d.bool(forKey: "ehOriginalImages")
        downloadInBackground = d.object(forKey: "downloadInBackground") as? Bool ?? true
        downloadNotices = d.object(forKey: "downloadNotices") as? Bool ?? true
        checkNewerVersions = d.object(forKey: "checkNewerVersions") as? Bool ?? true
        favoriteNotes = d.object(forKey: "favoriteNotes") as? Bool ?? true
        readerClock = d.bool(forKey: "readerClock")
        backgroundPrivacy = BackgroundPrivacy(rawValue: d.string(forKey: "backgroundPrivacy") ?? "") ?? .blurImages
        useNhBlacklist = d.object(forKey: "useNhBlacklist") as? Bool ?? true
    }

    /// When the settings last changed on this device (or came from WebDAV), in epoch milliseconds.
    var changedAt: Int64 {
        Int64(defaults.object(forKey: "settingsChangedAt") as? Double ?? 0)
    }

    func setChangedAt(_ value: Int64) { defaults.set(Double(value), forKey: "settingsChangedAt") }

    /// Counts the changes of switches and choices (not sliders): settings
    /// pages animate the rows they show or hide when it changes.
    private(set) var layoutRevision = 0

    private func save(_ value: Any, _ key: String) {
        defaults.set(value, forKey: key)
        // A slider's value isn't counted: animated, the thumb would lag behind the finger.
        if value is Bool || value is String { layoutRevision &+= 1 }
        if !isApplyingSynced { setChangedAt(Int64(Date.now.timeIntervalSince1970 * 1000)) }
        if !isApplyingSynced, syncColumns || !Self.columnKeys.contains(key) {
            SettingsSync.shared.settingChanged(key, value)
        }
    }

    static let columnKeys: Set<String> = ["phoneColumnsPortrait", "phoneColumnsLandscape",
                                          "padColumnsPortrait", "padColumnsLandscape"]
    static let portraitColumns = 1...6
    static let landscapeColumns = 1...10

    private static func columns(_ value: Any?, landscape: Bool) -> Int? {
        guard let number = value as? Int else { return nil }
        let range = landscape ? landscapeColumns : portraitColumns
        return min(max(number, range.lowerBound), range.upperBound)
    }

    /// The settings iCloud sync shares: all of them, but the column counts
    /// only while Sync Columns is on.
    func syncedSnapshot() -> [String: Any] {
        snapshot().filter { syncColumns || !Self.columnKeys.contains($0.key) }
    }

    /// Every setting, keyed as in UserDefaults (used by iCloud sync and
    /// export).
    func snapshot() -> [String: Any] {
        var values: [String: Any] = [:]
        values["theme"] = theme.rawValue
        values["accent"] = accent.rawValue
        values["listStyle"] = listStyle.rawValue
        values["phoneColumnsPortrait"] = phoneColumnsPortrait
        values["phoneColumnsLandscape"] = phoneColumnsLandscape
        values["padColumnsPortrait"] = padColumnsPortrait
        values["padColumnsLandscape"] = padColumnsLandscape
        values["blurCovers"] = blurCovers
        values["showTags"] = showTags
        values["translateTags"] = translateTags
        values["homeLanguage"] = homeLanguage.rawValue
        values["homeSort"] = homeSort.rawValue
        values["searchLanguage"] = searchLanguage.rawValue
        values["searchSort"] = searchSort.rawValue
        values["readMode"] = usualReadMode.rawValue
        values["autoReadInterval"] = autoReadInterval
        values["autoScrollSecondsPerScreen"] = autoScrollSecondsPerScreen
        values["continueAutoScrollOnDrag"] = continueAutoScrollOnDrag
        values["preloadPages"] = preloadPages
        values["tapToTurnPages"] = tapToTurnPages
        values["doubleTapTopToStart"] = doubleTapTopToStart
        values["readerSettingsButton"] = readerSettingsButton
        values["autoReadButton"] = autoReadButton
        values["autoReadSide"] = autoReadSide.rawValue
        values["controlsMiddleOnly"] = controlsMiddleOnly
        values["readerButtonPlacement"] = readerButtonPlacement.rawValue
        values["autoReadPinned"] = autoReadPinned
        values["favoritesRefreshOnOpen"] = favoritesRefreshOnOpen
        values["animatePageTurns"] = animatePageTurns
        values["pageGap"] = usualPageGap
        values["screenOn"] = screenOn.rawValue
        values["detectClipboard"] = detectClipboard
        values["tabBarPosition"] = tabBarPosition.rawValue
        values["followHand"] = followHand
        values["followSpeed"] = followSpeed.rawValue
        values["saveSearchHistory"] = saveSearchHistory
        values["hideBarsOnScroll"] = hideBarsOnScroll
        values["readerControlsDelay"] = readerControlsDelay
        values["libraryStyle"] = libraryStyle.rawValue
        values["recentSearches"] = recentSearches
        values["nhentaiEnabled"] = nhentaiEnabled
        values["ehentaiEnabled"] = ehentaiEnabled
        values["homeSiteDefault"] = homeSiteDefault.rawValue
        values["useExHentai"] = useExHentai
        values["favoritesSite"] = favoritesSite.rawValue
        values["historySite"] = historySite.rawValue
        values["downloadsSite"] = downloadsSite.rawValue
        values["searchSite"] = searchSite.rawValue
        values["searchBothSites"] = searchBothSites
        values["filterRules"] = filterRules
        values["llmServices"] = llmServices
        values["readerBrightness"] = readerBrightness
        values["readerGrayscale"] = readerGrayscale
        values["readerInvert"] = readerInvert
        values["superResolution"] = superResolution.rawValue
        values["deviceTranslation"] = deviceTranslation
        values["doublePage"] = usualDoublePage.rawValue
        values["doublePageCover"] = usualDoublePageCover
        values["doublePageSingleStep"] = usualDoublePageSingleStep
        values["swipeFades"] = swipeFades
        values["swipeTurn"] = swipeTurn.rawValue
        values["allowSmallerPages"] = allowSmallerPages
        values["tapTurn"] = tapTurn.rawValue
        values["autoCrop"] = usualAutoCrop
        values["homeRows"] = homeRowsRaw
        values["blockedCommenters"] = blockedCommenters
        values["tapZones"] = tapZones.rawValue
        values["swipeUp"] = swipeUp.rawValue
        values["pencilDoubleTap"] = pencilDoubleTap.rawValue
        values["pencilSqueeze"] = pencilSqueeze.rawValue
        values["pageKeys"] = pageKeys
        values["pageKeysSwap"] = pageKeysSwap
        values["swipeDown"] = swipeDown.rawValue
        values["swipeLeft"] = swipeLeft.rawValue
        values["swipeRight"] = swipeRight.rawValue
        values["downloadGalleries"] = downloadGalleries
        values["downloadPages"] = downloadPages
        values["downloadRetries"] = downloadRetries
        values["downloadInterval"] = downloadInterval
        values["ehOriginalImages"] = ehOriginalImages
        values["downloadInBackground"] = downloadInBackground
        values["downloadNotices"] = downloadNotices
        values["checkNewerVersions"] = checkNewerVersions
        values["favoriteNotes"] = favoriteNotes
        values["readerClock"] = readerClock
        values["backgroundPrivacy"] = backgroundPrivacy.rawValue
        values["useNhBlacklist"] = useNhBlacklist
        values["favoritesAllFolders"] = favoritesAllFolders.sorted().map(String.init).joined(separator: ",")
        return values
    }

    /// Applies settings from iCloud (`fromSync`, not sent back) or from an
    /// imported file (sent on to iCloud like any other change). Unknown keys
    /// and invalid values are ignored.
    func apply(_ values: [String: Any], fromSync: Bool) {
        isApplyingSynced = fromSync
        defer { isApplyingSynced = false }
        for (key, value) in values {
            // Column counts from iCloud only while they are synced.
            if fromSync, !syncColumns, Self.columnKeys.contains(key) { continue }
            apply(value, forKey: key)
        }
    }

    private func apply(_ value: Any, forKey key: String) {
        func set<T: Equatable>(_ path: ReferenceWritableKeyPath<AppSettings, T>, _ new: T?) {
            if let new, self[keyPath: path] != new {
                self[keyPath: path] = new
            }
        }
        let string = value as? String
        let number = value as? NSNumber
        switch key {
        case "theme": set(\.theme, string.flatMap(ThemeMode.init(rawValue:)))
        case "accent": set(\.accent, string.flatMap(AccentChoice.init(rawValue:)))
        case "listStyle": set(\.listStyle, string.flatMap(GalleryListStyle.init(rawValue:)))
        case "phoneColumnsPortrait": set(\.phoneColumnsPortrait, Self.columns(number?.intValue, landscape: false))
        case "phoneColumnsLandscape": set(\.phoneColumnsLandscape, Self.columns(number?.intValue, landscape: true))
        case "padColumnsPortrait": set(\.padColumnsPortrait, Self.columns(number?.intValue, landscape: false))
        case "padColumnsLandscape": set(\.padColumnsLandscape, Self.columns(number?.intValue, landscape: true))
        case "blurCovers": set(\.blurCovers, number?.boolValue)
        case "showTags": set(\.showTags, number?.boolValue)
        case "translateTags": set(\.translateTags, number?.boolValue)
        case "homeLanguage": set(\.homeLanguage, string.flatMap(LanguageFilter.init(rawValue:)))
        case "homeSort": set(\.homeSort, string.flatMap(SearchSort.init(rawValue:)))
        case "searchLanguage": set(\.searchLanguage, string.flatMap(LanguageFilter.init(rawValue:)))
        case "searchSort": set(\.searchSort, string.flatMap(SearchSort.init(rawValue:)))
        case "readMode": set(\.usualReadMode, string.flatMap(ReadMode.init(rawValue:)))
        case "autoReadInterval": set(\.autoReadInterval, number.map { min(max($0.doubleValue, 1), 10) })
        case "autoScrollSecondsPerScreen": set(\.autoScrollSecondsPerScreen, number.map { ReaderAutoScroll.shared.secondsPerScreen(value: $0.doubleValue) })
        case "continueAutoScrollOnDrag": set(\.continueAutoScrollOnDrag, number?.boolValue)
        case "preloadPages": set(\.preloadPages, number.map { min(max($0.intValue, 1), 10) })
        case "tapToTurnPages": set(\.tapToTurnPages, number?.boolValue)
        case "doubleTapTopToStart": set(\.doubleTapTopToStart, number?.boolValue)
        case "readerSettingsButton": set(\.readerSettingsButton, number?.boolValue)
        case "autoReadButton": set(\.autoReadButton, number?.boolValue)
        case "autoReadSide": set(\.autoReadSide, string.flatMap(AutoReadSide.init(rawValue:)))
        case "controlsMiddleOnly": set(\.controlsMiddleOnly, number?.boolValue)
        case "readerButtonPlacement": set(\.readerButtonPlacement, string.flatMap(ReaderButtonPlacement.init(rawValue:)))
        case "autoReadPinned": set(\.autoReadPinned, number?.boolValue)
        case "favoritesRefreshOnOpen": set(\.favoritesRefreshOnOpen, number?.boolValue)
        case "animatePageTurns":
            set(\.animatePageTurns, number?.boolValue)
            // From the Android app: a slide or a fade (Spread Fade stays, it has none).
            if tapTurn != .spread, (tapTurn == .slide) != animatePageTurns { tapTurn = animatePageTurns ? .slide : .fade }
        case "pageGap": set(\.usualPageGap, number.map { min(max($0.doubleValue, 2), 60) })
        case "screenOn": set(\.screenOn, string.flatMap(ScreenOn.init(rawValue:)))
        case "detectClipboard": set(\.detectClipboard, number?.boolValue)
        case "tabBarPosition": set(\.tabBarPosition, string.flatMap(TabBarPosition.init(rawValue:)))
        case "followHand": set(\.followHand, number?.boolValue)
        case "followSpeed": set(\.followSpeed, string.flatMap(FollowSpeed.init(rawValue:)))
        case "saveSearchHistory": set(\.saveSearchHistory, number?.boolValue)
        case "hideBarsOnScroll": set(\.hideBarsOnScroll, number?.boolValue)
        case "readerControlsDelay": set(\.readerControlsDelay, number.map { min(max($0.doubleValue, 3), 10) })
        case "libraryStyle": set(\.libraryStyle, string.flatMap(LibraryStyle.init(rawValue:)))
        case "nhentaiEnabled": set(\.nhentaiEnabled, number?.boolValue)
        case "ehentaiEnabled": set(\.ehentaiEnabled, number?.boolValue)
        case "homeSiteDefault": set(\.homeSiteDefault, string.flatMap(SiteChoice.init(rawValue:)))
        case "useExHentai": set(\.useExHentai, number?.boolValue)
        case "favoritesSite": set(\.favoritesSite, string.flatMap(SiteChoice.init(rawValue:)))
        case "historySite": set(\.historySite, string.flatMap(SiteChoice.init(rawValue:)))
        case "downloadsSite": set(\.downloadsSite, string.flatMap(SiteChoice.init(rawValue:)))
        case "searchSite": set(\.searchSite, string.flatMap(SiteChoice.init(rawValue:)))
        case "searchBothSites": set(\.searchBothSites, number?.boolValue)
        case "filterRules":
            // Imported or synced rules: loaded lists filter again.
            let before = filterRules
            set(\.filterRules, string)
            if filterRules != before { Task { @MainActor in Filters.shared.changed() } }
        case "llmServices": set(\.llmServices, string)
        case "readerBrightness": set(\.readerBrightness, number.map { min(max($0.doubleValue, 0.2), 1) })
        case "readerGrayscale": set(\.readerGrayscale, number?.boolValue)
        case "readerInvert": set(\.readerInvert, number?.boolValue)
        case "superResolution": set(\.superResolution, string.flatMap(SuperResolutionMode.init(rawValue:)))
        case "deviceTranslation": set(\.deviceTranslation, number?.boolValue)
        case "doublePage": set(\.usualDoublePage, string.flatMap(DoublePage.init(rawValue:)))
        case "doublePageCover": set(\.usualDoublePageCover, number?.boolValue)
        case "doublePageSingleStep": set(\.usualDoublePageSingleStep, number?.boolValue)
        case "swipeFades":
            set(\.swipeFades, number?.boolValue)
            // From the Android app (a switch there): Swipe Fade or Slide.
            if (swipeTurn == .sweep) != swipeFades { swipeTurn = swipeFades ? .sweep : .slide }
        case "swipeTurn": set(\.swipeTurn, string.flatMap(SwipeTurn.init(rawValue:)))
        case "tapTurn": set(\.tapTurn, string.flatMap(TapTurn.init(rawValue:)))
        case "allowSmallerPages": set(\.allowSmallerPages, number?.boolValue)
        case "autoCrop": set(\.usualAutoCrop, number?.boolValue)
        case "homeRows": set(\.homeRowsRaw, string)
        case "blockedCommenters": set(\.blockedCommenters, string)
        case "tapZones": set(\.tapZones, string.flatMap(TapZones.init(rawValue:)))
        case "swipeUp": set(\.swipeUp, string.flatMap(ReaderGesture.init(rawValue:)))
        case "pencilDoubleTap": set(\.pencilDoubleTap, string.flatMap(PencilAction.init(rawValue:)))
        case "pencilSqueeze": set(\.pencilSqueeze, string.flatMap(PencilAction.init(rawValue:)))
        case "pageKeys": set(\.pageKeys, number?.boolValue)
        case "pageKeysSwap": set(\.pageKeysSwap, number?.boolValue)
        case "swipeDown": set(\.swipeDown, string.flatMap(ReaderGesture.init(rawValue:)))
        case "swipeLeft": set(\.swipeLeft, string.flatMap(ReaderGesture.init(rawValue:)))
        case "swipeRight": set(\.swipeRight, string.flatMap(ReaderGesture.init(rawValue:)))
        case "downloadGalleries": set(\.downloadGalleries, number.map { min(max($0.intValue, 1), 5) })
        case "downloadPages": set(\.downloadPages, number.map { min(max($0.intValue, 1), 6) })
        case "downloadRetries": set(\.downloadRetries, number.map { min(max($0.intValue, 0), 5) })
        case "downloadInterval": set(\.downloadInterval, number.map { min(max($0.doubleValue, 0), 5) })
        case "ehOriginalImages": set(\.ehOriginalImages, number?.boolValue)
        case "downloadInBackground": set(\.downloadInBackground, number?.boolValue)
        case "downloadNotices": set(\.downloadNotices, number?.boolValue)
        case "checkNewerVersions": set(\.checkNewerVersions, number?.boolValue)
        case "favoriteNotes": set(\.favoriteNotes, number?.boolValue)
        case "readerClock": set(\.readerClock, number?.boolValue)
        case "backgroundPrivacy": set(\.backgroundPrivacy, string.flatMap(BackgroundPrivacy.init(rawValue:)))
        case "useNhBlacklist":
            let before = useNhBlacklist
            set(\.useNhBlacklist, number?.boolValue)
            if useNhBlacklist != before { Task { @MainActor in Filters.shared.changed() } }
        case "favoritesAllFolders": set(\.favoritesAllFolders, string.map { $0.split(separator: ",").compactMap { Int($0) } })
        case "recentSearches": set(\.recentSearches, (value as? [String]).map { Array($0.prefix(AppSettings.recentSearchLimit)) })
        default: break
        }
    }

    /// Columns of cards on this device in the orientation.
    func columns(isLandscape: Bool) -> Int {
        if UIDevice.current.userInterfaceIdiom == .pad {
            return isLandscape ? padColumnsLandscape : padColumnsPortrait
        }
        return isLandscape ? phoneColumnsLandscape : phoneColumnsPortrait
    }

    // MARK: Search history

    static let recentSearchLimit = 20


    func removeRecentSearch(_ term: String) {
        recentSearches = recentSearches.filter { $0 != term }
    }

    func removeRecentSearches(at offsets: IndexSet) {
        var items = recentSearches
        items.remove(atOffsets: offsets)
        recentSearches = items
    }

    func clearRecentSearches() {
        recentSearches = []
    }
}

