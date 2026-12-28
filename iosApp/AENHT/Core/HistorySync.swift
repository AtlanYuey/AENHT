import Foundation
import Observation
import Shared
import SwiftData
import UIKit

/// Keeps the app running for a moment after it leaves the screen.
@MainActor
final class BackgroundTime {
    private var id = UIBackgroundTaskIdentifier.invalid
    func begin() { id = UIApplication.shared.beginBackgroundTask(withName: "Sync") { [weak self] in self?.end() } }
    func end() {
        guard id != .invalid else { return }
        UIApplication.shared.endBackgroundTask(id)
        id = .invalid
    }
}

/// One sync at a time, WebDAV or folder (both change the same history),
/// each finished even when the app goes to the background meanwhile.
@MainActor
enum SyncQueue {
    private static var last: Task<Void, Never>?

    static func run(_ work: @escaping @MainActor () async -> Void) {
        let previous = last
        let background = BackgroundTime()
        background.begin()
        last = Task {
            await previous?.value
            await work()
            background.end()
        }
    }
}

/// The reading history lives in SwiftData here: it is copied into the shared
/// database before a sync, and the merged result is written back.
@MainActor
@Observable
final class HistorySync {
    static let shared = HistorySync()

    @ObservationIgnored lazy var repository = HistoryRepository(db: IosDatabase.shared.shared)
    /// Goes up when a sync changed the history or a gallery was added to it (pages showing a gallery's progress read it).
    private(set) var revision = 0

    func entryAdded() { revision += 1 }

    func push() async throws {
        let entries = try AppModel.container.mainContext.fetch(FetchDescriptor<HistoryEntry>())
        let records = entries.map { e in
            HistoryRecord(
                key: e.key, site: e.site, galleryId: Int64(e.gid), token: e.token, mediaId: e.mediaID, title: e.title,
                thumbnail: e.thumbnail, thumbWidth: Int32(e.thumbWidth), thumbHeight: Int32(e.thumbHeight),
                numPages: Int32(e.numPages), lastPage: Int32(e.lastPage),
                readAt: Self.milliseconds(e.lastRead),
                tagIds: e.tagIDs.map(String.init).joined(separator: ","),
                rating: e.rating, language: e.ehLanguage, category: e.ehCategory,
                pageAt: e.pageRead.map(Self.milliseconds) ?? 0
            )
        }
        try await repository.put(records: records)
    }

    private static func milliseconds(_ date: Date) -> Int64 { Int64(date.timeIntervalSince1970 * 1000) }
    private static func date(_ milliseconds: Int64) -> Date { Date(timeIntervalSince1970: Double(milliseconds) / 1000) }

    /// Brings the merged history back. An entry that isn't in it was deleted
    /// on another device, unless it was read after the sync began ([start]).
    func pull(since start: Date) async throws {
        let records = try await repository.all()
        let context = AppModel.container.mainContext
        let entries = try context.fetch(FetchDescriptor<HistoryEntry>())
        let kept = Set(records.map(\.key))
        var byKey: [String: HistoryEntry] = [:]
        var changed = false
        for e in entries {
            if kept.contains(e.key) { byKey[e.key] = e } else if e.lastRead < start { context.delete(e); changed = true }
        }
        for r in records {
            let tags = r.tagIds.split(separator: ",").compactMap { Int($0) }
            if let e = byKey[r.key] {
                // What was read here while the sync ran is newer, and stays.
                if r.pageReadAt > (e.pageRead.map(Self.milliseconds) ?? 0) {
                    if e.lastPage != Int(r.lastPage) { e.lastPage = Int(r.lastPage); changed = true }
                    e.pageRead = Self.date(r.pageReadAt)
                }
                guard r.readAt > Self.milliseconds(e.lastRead) else { continue }
                changed = true
                e.lastRead = Self.date(r.readAt)
                if !r.title.isEmpty { e.title = r.title }
                if r.numPages > 0 { e.numPages = Int(r.numPages) }
                if !tags.isEmpty { e.tagIDs = tags }
                if r.rating > 0 { e.rating = r.rating }
                if !r.language.isEmpty { e.ehLanguage = r.language }
                if !r.category.isEmpty { e.ehCategory = r.category }
            } else {
                let added = HistoryEntry(
                    key: r.key, gid: Int(r.galleryId), site: r.site, token: r.token, mediaID: r.mediaId, title: r.title,
                    thumbnail: r.thumbnail, thumbWidth: Int(r.thumbWidth), thumbHeight: Int(r.thumbHeight),
                    numPages: Int(r.numPages), tagIDs: tags, lastPage: Int(r.lastPage), lastRead: Self.date(r.readAt)
                )
                added.pageRead = r.pageReadAt > 0 ? Self.date(r.pageReadAt) : nil
                added.rating = r.rating
                added.ehLanguage = r.language
                added.ehCategory = r.category
                context.insert(added)
                changed = true
            }
        }
        try context.save()
        await ArtistStore.shared.reload()
        if changed { revision += 1 }
    }
}
