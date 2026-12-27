import Foundation
import Observation
import Shared
import UIKit

/// Sync through a folder the user's devices share, for example in iCloud
/// Drive (the shared FolderSync does the merging). Off until a folder is
/// chosen. The folder and what is synced are kept on this device; neither is
/// exported or synced.
@MainActor
@Observable
final class FolderSyncService {
    static let shared = FolderSyncService()

    @ObservationIgnored private let defaults = UserDefaults.standard
    @ObservationIgnored private lazy var engine = FolderSync(db: IosDatabase.shared.shared)
    @ObservationIgnored private var watcher: Task<Void, Never>?
    /// The other devices' files as they were at the last sync.
    @ObservationIgnored private var seen: Set<String>?
    /// The folder or what is synced changed during a sync: another follows it.
    @ObservationIgnored private var again = false

    private var bookmark: Data?
    private(set) var folderName: String
    var auto: Bool { didSet { defaults.set(auto, forKey: "folderSyncAuto"); watch() } }
    var history: Bool { didSet { defaults.set(history, forKey: "folderSyncHistory"); syncAgain() } }
    var settings: Bool { didSet { defaults.set(settings, forKey: "folderSyncSettings"); syncAgain() } }
    private(set) var lastSync: Date?
    private(set) var syncing = false
    private(set) var error: String?
    /// The other devices found in the folder; nil until it was read.
    private(set) var devices: [FolderDevice]?

    var isConfigured: Bool { bookmark != nil }

    private init() {
        bookmark = defaults.data(forKey: "folderSyncBookmark")
        folderName = defaults.string(forKey: "folderSyncName") ?? ""
        auto = defaults.object(forKey: "folderSyncAuto") as? Bool ?? true
        history = defaults.object(forKey: "folderSyncHistory") as? Bool ?? true
        settings = defaults.object(forKey: "folderSyncSettings") as? Bool ?? false
        lastSync = defaults.object(forKey: "folderSyncLast") as? Date
    }

    /// The name of this device's file, from its own random id.
    private var fileName: String {
        let id = defaults.string(forKey: "folderSyncDevice") ?? {
            let new = String(UUID().uuidString.replacingOccurrences(of: "-", with: "").lowercased().prefix(12))
            defaults.set(new, forKey: "folderSyncDevice")
            return new
        }()
        return FolderSync.companion.fileName(id: id)
    }

    private var files: FolderFiles? {
        bookmark.map { FolderFiles(bookmark: $0) { FolderSync.companion.isSyncFile(name: $0) } }
    }

    private static var unreachable: String { String(localized: "The folder can't be opened. Choose it again.") }

    /// Uses [folder], picked in the Files picker, and syncs.
    func choose(_ folder: URL) {
        guard let kept = try? FolderFiles.bookmark(for: folder) else { error = Self.unreachable; return }
        bookmark = kept
        folderName = folder.lastPathComponent
        devices = nil; seen = nil; error = nil; lastSync = nil
        defaults.set(kept, forKey: "folderSyncBookmark")
        defaults.set(folderName, forKey: "folderSyncName")
        defaults.removeObject(forKey: "folderSyncLast")
        syncAgain()
        watch()
    }

    /// Stops using the folder (the files in it stay).
    func stop() {
        watcher?.cancel()
        bookmark = nil; folderName = ""; lastSync = nil; error = nil; devices = nil; seen = nil
        for key in ["folderSyncBookmark", "folderSyncName", "folderSyncLast"] { defaults.removeObject(forKey: key) }
    }

    private func syncAgain() {
        if syncing { again = true } else { syncNow() }
    }

    func syncNow() {
        guard isConfigured, !syncing else { return }
        syncing = true
        SyncQueue.run { [self] in
            defer {
                syncing = false
                if again { again = false; syncNow() }
            }
            guard let files else { return }
            do { try await sync(files) } catch {
                Diagnostics.shared.log(category: "folder", message: String(describing: type(of: error)))
                if isConfigured { self.error = Self.unreachable }
            }
        }
    }

    private static func offMain<T>(_ work: @escaping () throws -> T) async throws -> T {
        try await withCheckedThrowingContinuation { continuation in
            DispatchQueue.global(qos: .userInitiated).async { continuation.resume(with: Result { try work() }) }
        }
    }

    private func sync(_ files: FolderFiles) async throws {
        let name = fileName
        let listing = try await Self.offMain { try files.read(own: name) }
        // What is read from here on is newer than what is merged, and stays.
        let started = Date()
        let app = AppSettings.shared
        if history { try await HistorySync.shared.push() }
        let json = settings ? (try? JSONSerialization.data(withJSONObject: app.syncedSnapshot(), options: [.sortedKeys]))
            .flatMap { String(data: $0, encoding: .utf8) } : nil
        let result = try await engine.sync(own: listing.own, others: listing.others, device: UIDevice.current.name,
                                           history: history, settings: json, settingsChangedAt: app.changedAt)
        if history { try await HistorySync.shared.pull(since: started) }
        if let remote = result.settings, let data = remote.data(using: .utf8),
           let values = try? JSONSerialization.jsonObject(with: data) as? [String: Any] {
            app.apply(values, fromSync: true)
            app.setChangedAt(result.settingsChangedAt)
        }
        guard isConfigured else { return }
        devices = result.devices
        if let content = result.content { try await Self.offMain { try files.write(content, to: name) } }
        seen = listing.signature
        error = result.newerFiles > 0 ? String(localized: "Another device uses a newer version of AENHT. Update the app to sync with it.") : nil
        lastSync = .now
        defaults.set(lastSync, forKey: "folderSyncLast")
    }

    /// While the app is open: syncs at once, then whenever another device's file changes.
    func watch() {
        watcher?.cancel()
        guard auto, isConfigured else { return }
        watcher = Task {
            syncNow()
            while !Task.isCancelled {
                try? await Task.sleep(for: .seconds(30))
                guard !Task.isCancelled, let files, !syncing else { continue }
                let name = fileName
                if let now = try? await Self.offMain({ try files.signature(except: name) }), now != seen, !Task.isCancelled { syncNow() }
            }
        }
    }

    /// The app goes to the background: what was read is put in the folder.
    func enterBackground() {
        watcher?.cancel()
        if auto { syncNow() }
    }
}
