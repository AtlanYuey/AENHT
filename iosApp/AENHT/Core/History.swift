import Foundation
import SwiftData

/// A gallery the user opened, with the last page read.
@Model
final class HistoryEntry {
    /// "nh:<id>" or "eh:<gid>:<token>".
    @Attribute(.unique) var key: String
    var gid: Int
    /// "nh" or "eh".
    var site: String = "nh"
    var token: String?
    var mediaID: String
    var title: String
    var thumbnail: String?
    var thumbWidth: Int
    var thumbHeight: Int
    var numPages: Int
    var lastPage: Int
    var lastRead: Date
    /// For the language badge and tags on cards (empty for entries from before 2.1.0).
    var tagIDs: [Int] = []
    /// E-Hentai's rating when last seen (0: none), for the card.
    var rating: Double = 0
    /// E-Hentai: the cover's language badge and category label, for the card.
    var ehLanguage: String = ""
    var ehCategory: String = ""
    /// When [lastPage] was read (nil: unknown, from before it was kept).
    var pageRead: Date?

    init(key: String, gid: Int, site: String, token: String?, mediaID: String, title: String, thumbnail: String?,
         thumbWidth: Int, thumbHeight: Int, numPages: Int, tagIDs: [Int] = [],
         lastPage: Int = 0, lastRead: Date = .now) {
        self.key = key
        self.gid = gid
        self.site = site
        self.token = token
        self.mediaID = mediaID
        self.title = title
        self.thumbnail = thumbnail
        self.thumbWidth = thumbWidth
        self.thumbHeight = thumbHeight
        self.numPages = numPages
        self.tagIDs = tagIDs
        self.lastPage = lastPage
        self.lastRead = lastRead
    }

    var siteKind: SiteKind { SiteKind(rawValue: site) ?? .nhentai }

    var item: GalleryItem {
        var item = GalleryItem(id: gid, mediaID: mediaID, title: title, thumbnail: siteKind == .nhentai ? thumbnail : nil,
                               thumbnailWidth: thumbWidth, thumbnailHeight: thumbHeight,
                               numPages: numPages, tagIDs: tagIDs)
        if siteKind == .ehentai {
            item.site = .ehentai
            item.token = token
            item.absoluteThumb = thumbnail
        }
        if rating > 0 { item.rating = rating }
        item.restoreEh(language: ehLanguage, category: ehCategory)
        return item
    }
}

extension ModelContext {
    /// Records that [gallery] was opened (and, when given, that [page] was read).
    func recordHistory(_ gallery: GalleryDetail, page: Int? = nil) {
        recordHistory(item: gallery.asItem, title: gallery.displayTitle,
                      numPages: gallery.numPages, page: page)
    }

    func recordHistory(item: GalleryItem, title: String, numPages: Int, page: Int? = nil) {
        let key = item.uid
        let descriptor = FetchDescriptor<HistoryEntry>(predicate: #Predicate { $0.key == key })
        if let entry = try? fetch(descriptor).first {
            // The page kept from before it had a time was read by then.
            if entry.pageRead == nil, entry.lastPage > 0 { entry.pageRead = entry.lastRead }
            entry.lastRead = .now
            entry.title = title
            if numPages > 0 { entry.numPages = numPages }
            if !item.tagIDs.isEmpty { entry.tagIDs = item.tagIDs }
            if let rating = item.rating, rating > 0 { entry.rating = rating }
            if !item.ehKept.language.isEmpty { entry.ehLanguage = item.ehKept.language }
            if !item.ehKept.category.isEmpty { entry.ehCategory = item.ehKept.category }
            if let page {
                entry.lastPage = page
                entry.pageRead = entry.lastRead
            }
        } else {
            insert(HistoryEntry(
                key: key, gid: item.id, site: item.site.rawValue, token: item.token,
                mediaID: item.mediaID, title: title,
                thumbnail: item.site == .ehentai ? item.absoluteThumb : item.thumbnail, thumbWidth: item.thumbnailWidth,
                thumbHeight: item.thumbnailHeight, numPages: numPages,
                tagIDs: item.tagIDs, lastPage: page ?? 0
            ))
            if let entry = try? fetch(descriptor).first {
                if page != nil { entry.pageRead = entry.lastRead }
                if let rating = item.rating, rating > 0 { entry.rating = rating }
                entry.ehLanguage = item.ehKept.language
                entry.ehCategory = item.ehKept.category
            }
            // A page that found no entry before (its Read button) looks again, and follows this one.
            Task { @MainActor in HistorySync.shared.entryAdded() }
        }
        try? save()
    }

    /// A newer version ([item]) takes the place of the gallery [old]: read
    /// when that one was, at [page]. Not when it was read already.
    func carryHistory(from old: String, to item: GalleryItem, page: Int) {
        func entry(_ key: String) -> HistoryEntry? {
            try? fetch(FetchDescriptor<HistoryEntry>(predicate: #Predicate { $0.key == key })).first
        }
        guard let previous = entry(old) else { return }
        let existing = entry(item.uid)
        guard (existing?.lastPage ?? 0) == 0 else { return }
        let new = existing ?? HistoryEntry(
            key: item.uid, gid: item.id, site: item.site.rawValue, token: item.token, mediaID: item.mediaID, title: item.title,
            thumbnail: item.absoluteThumb ?? previous.thumbnail,
            thumbWidth: item.thumbnailWidth > 0 ? item.thumbnailWidth : previous.thumbWidth,
            thumbHeight: item.thumbnailHeight > 0 ? item.thumbnailHeight : previous.thumbHeight, numPages: item.numPages
        )
        if existing == nil {
            new.rating = previous.rating
            new.ehLanguage = previous.ehLanguage
            new.ehCategory = previous.ehCategory
            insert(new)
        }
        new.lastPage = page
        // Just before the older one in the list.
        new.lastRead = max(existing?.lastRead ?? .distantPast, previous.lastRead.addingTimeInterval(0.001))
        new.pageRead = new.lastRead
        try? save()
        Task { @MainActor in HistorySync.shared.entryAdded() }
    }

    func lastReadPage(_ gid: Int) -> Int? {
        lastReadPage(key: "nh:\(gid)")
    }

    func lastReadPage(key: String) -> Int? {
        let descriptor = FetchDescriptor<HistoryEntry>(predicate: #Predicate { $0.key == key })
        return (try? fetch(descriptor).first)?.lastPage
    }
}
