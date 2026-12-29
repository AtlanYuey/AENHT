import Foundation
import Observation
import Shared
import SwiftData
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
    /// Something changed during a sync: another follows it.
    @ObservationIgnored private var again = false
    /// The app is leaving during a sync: what is new here is written right after it.
    @ObservationIgnored private var saveAgain = false
    @ObservationIgnored private let pace = FolderPace()
    @ObservationIgnored private let reads = FolderFiles.Reads()
    /// In the background: only this device's own file is written.
    @ObservationIgnored private var away = false
    @ObservationIgnored private var upload: Task<Void, Never>?

    /// Kept while the password stays the same (its key takes a moment to work out).
    @ObservationIgnored private var cipher: FolderCipher?

    private var bookmark: Data?
    private(set) var hasPassword: Bool
    private(set) var folderName: String
    var auto: Bool { didSet { defaults.set(auto, forKey: "folderSyncAuto"); watch() } }
    var history: Bool { didSet { defaults.set(history, forKey: "folderSyncHistory"); syncAgain() } }
    var settings: Bool { didSet { defaults.set(settings, forKey: "folderSyncSettings"); syncAgain() } }
    /// Only with a password.
    var accounts: Bool {
        didSet {
            guard accounts != oldValue else { return }
            defaults.set(accounts, forKey: "folderSyncAccounts")
            if accounts { AccountBook.shared.allowRemoved() }
            syncAgain()
        }
    }
    /// Whether the app shows how the sync goes when it opens.
    var showsNotice: Bool {
        didSet {
            defaults.set(showsNotice, forKey: "folderSyncNotice")
            if !showsNotice { hideNotice() }
        }
    }
    /// What it shows now.
    private(set) var notice: FolderNotice?
    @ObservationIgnored private let notices = FolderNotices()
    @ObservationIgnored private var noticeEnd: Task<Void, Never>?
    /// The app was launched or was in the background: its next sync is shown.
    @ObservationIgnored private var opening = true
    private(set) var lastSync: Date?
    private(set) var syncing = false
    private(set) var error: String?
    /// The other devices found in the folder; nil until it was read.
    private(set) var devices: [FolderDevice]?

    var isConfigured: Bool { bookmark != nil }

    private init() {
        bookmark = defaults.data(forKey: "folderSyncBookmark")
        folderName = defaults.string(forKey: "folderSyncName") ?? ""
        hasPassword = defaults.bool(forKey: "folderSyncHasPassword")
        auto = defaults.object(forKey: "folderSyncAuto") as? Bool ?? true
        history = defaults.object(forKey: "folderSyncHistory") as? Bool ?? true
        settings = defaults.object(forKey: "folderSyncSettings") as? Bool ?? false
        accounts = defaults.bool(forKey: "folderSyncAccounts") && defaults.bool(forKey: "folderSyncHasPassword")
        showsNotice = defaults.object(forKey: "folderSyncNotice") as? Bool ?? true
        lastSync = defaults.object(forKey: "folderSyncLast") as? Date
    }

    /// This device's own random id, for the name of its file. A device set up
    /// from another's backup gets a new one.
    private var device: String {
        let vendor = UIDevice.current.identifierForVendor?.uuidString
        if let id = defaults.string(forKey: "folderSyncDevice"), vendor == nil || defaults.string(forKey: "folderSyncVendor") == vendor { return id }
        let new = String(UUID().uuidString.replacingOccurrences(of: "-", with: "").lowercased().prefix(12))
        defaults.set(new, forKey: "folderSyncDevice")
        defaults.set(vendor, forKey: "folderSyncVendor")
        return new
    }

    private var fileName: String { FolderSync.companion.fileName(id: device) }

    /// The files are encrypted with [value] from now on (empty: without a password).
    func changePassword(_ value: String) {
        let text = value.trimmingCharacters(in: .whitespacesAndNewlines)
        guard text.isEmpty ? Keychain.delete("folder_password") : Keychain.write("folder_password", text) else { return }
        hasPassword = !text.isEmpty
        defaults.set(hasPassword, forKey: "folderSyncHasPassword")
        cipher = nil
        if !hasPassword { accounts = false }
        syncAgain()
    }

    /// Never one without the password when there should be one.
    private func currentCipher() throws -> FolderCipher {
        if let cipher { return cipher }
        let password = hasPassword ? Keychain.read("folder_password") : nil
        if hasPassword, password == nil { throw CocoaError(.fileReadNoPermission) }
        let new = FolderCipher(password: password)
        cipher = new
        return new
    }

    private var files: FolderFiles? {
        bookmark.map { FolderFiles(bookmark: $0) { FolderSync.companion.isSyncFile(name: $0) } }
    }

    private static var unreachable: String { String(localized: "The folder can't be opened. Choose it again.") }

    /// The Files picker gave no folder.
    func choiceFailed() { error = Self.unreachable }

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
        notices.closed()
        hideNotice()
        bookmark = nil; folderName = ""; lastSync = nil; error = nil; devices = nil; seen = nil
        Keychain.delete("folder_password")
        hasPassword = false; accounts = false; cipher = nil
        for key in ["folderSyncBookmark", "folderSyncName", "folderSyncLast", "folderSyncHasPassword"] { defaults.removeObject(forKey: key) }
    }

    private func hideNotice() {
        noticeEnd?.cancel()
        notice = nil
    }

    /// Shows [next] for a moment (a sync going on: until it ends).
    private func show(_ next: FolderNotice?) {
        guard let next, showsNotice, !away else { return }
        noticeEnd?.cancel()
        notice = next
        let seconds = next.kind == FolderNoticeKind.syncing ? 75 : next.kind == FolderNoticeKind.synced ? 2.5 : 5
        noticeEnd = Task {
            try? await Task.sleep(for: .seconds(seconds))
            if !Task.isCancelled { notice = nil }
        }
    }

    private func syncAgain() {
        if syncing { again = true } else { syncNow() }
    }

    func syncNow() { start(ownOnly: false) }

    /// Puts what is new here in the folder at once, without waiting for the other devices' files.
    private func save() {
        reads.stop()
        if syncing { saveAgain = true } else { start(ownOnly: true) }
    }

    private func start(ownOnly: Bool) {
        guard isConfigured, !syncing else { return }
        syncing = true
        SyncQueue.run { [self] in
            defer {
                syncing = false
                if again || saveAgain {
                    let ownOnly = away || saveAgain
                    again = false; saveAgain = false
                    start(ownOnly: ownOnly)
                }
            }
            guard let files else { return }
            if ownOnly, !pace.isUnsaved(local: localState()) { return }
            if !away { reads.reset() }
            do { try await sync(files, ownOnly: ownOnly) } catch {
                pace.failed(now: Self.milliseconds)
                Diagnostics.shared.log(category: "folder", message: String(describing: type(of: error)))
                if isConfigured { self.error = Self.unreachable }
                if !ownOnly { show(notices.finished(devices: [], unread: false, failed: true, now: Self.milliseconds)) }
            }
        }
    }

    private static func offMain<T>(_ work: @escaping () throws -> T) async throws -> T {
        try await withCheckedThrowingContinuation { continuation in
            DispatchQueue.global(qos: .userInitiated).async { continuation.resume(with: Result { try work() }) }
        }
    }

    private static var milliseconds: Int64 { Int64(Date().timeIntervalSince1970 * 1000) }

    /// Changes when something that is synced changes on this device.
    private func localState() -> String {
        let context = AppModel.container.mainContext
        var newest = FetchDescriptor<HistoryEntry>(sortBy: [SortDescriptor(\.lastRead, order: .reverse)])
        newest.fetchLimit = 1
        let read = (try? context.fetch(newest))?.first?.lastRead.timeIntervalSince1970 ?? 0
        let count = (try? context.fetchCount(FetchDescriptor<HistoryEntry>())) ?? 0
        let artists = ArtistStore.shared.artists
        let reading = history ? "\(count)|\(read)|\(artists.count)|\(artists.map(\.addedAt).max() ?? 0)" : ""
        return reading + (settings ? "|\(AppSettings.shared.changedAt)" : "") + (accounts ? "|\(AccountBook.shared.accounts.hashValue)" : "")
    }

    private func sync(_ files: FolderFiles, ownOnly: Bool) async throws {
        let name = fileName
        let local = localState()
        let withAccounts = accounts && hasPassword
        let old = FolderSync.companion.oldFileName(id: device)
        let cipher = try currentCipher()
        let reads = self.reads
        let listing = try await Self.offMain { try files.read(own: name, others: !ownOnly, reads: reads) }
        let (own, others, locked) = try await Self.offMain {
            (listing.own.flatMap(cipher.open), listing.others.compactMap(cipher.open), listing.others.filter(cipher.isLocked).count)
        }
        // What is read from here on is newer than what is merged, and stays.
        let started = Date()
        let app = AppSettings.shared
        if history { try await HistorySync.shared.push() }
        let json = settings ? (try? JSONSerialization.data(withJSONObject: app.syncedSnapshot(), options: [.sortedKeys]))
            .flatMap { String(data: $0, encoding: .utf8) } : nil
        let logins: [SyncAccount]? = withAccounts ? AccountBook.shared.accounts.map {
            SyncAccount(id: $0.id, site: $0.site, name: $0.name, avatar: $0.avatar, values: $0.values)
        } : nil
        let result = try await engine.sync(own: own, others: others, device: UIDevice.current.name,
                                           history: history, settings: json, settingsChangedAt: app.changedAt, accounts: logins)
        if history, !ownOnly { try await HistorySync.shared.pull(since: started) }
        if let remote = result.settings, let data = remote.data(using: .utf8),
           let values = try? JSONSerialization.jsonObject(with: data) as? [String: Any] {
            app.apply(values, fromSync: true)
            app.setChangedAt(result.settingsChangedAt)
        }
        guard isConfigured else { return }
        if withAccounts, accounts {
            await AccountBook.shared.receive(result.accounts.map {
                SavedAccount(id: $0.id, site: $0.site, name: $0.name, avatar: $0.avatar, values: $0.values)
            })
        }
        if let content = result.content { try await Self.offMain { try files.write(cipher.seal(content), to: name) } }
        pace.done(local: local)
        lastSync = .now
        defaults.set(lastSync, forKey: "folderSyncLast")
        if ownOnly { return }
        try? await Self.offMain { try files.delete(old) }
        devices = result.devices
        seen = listing.signature
        if listing.unread > 0 { pace.failed(now: Self.milliseconds) }
        error = locked > 0
            ? String(localized: "Another device uses a different password for this folder. Set the same password on each device.")
            : result.newerFiles > 0 ? String(localized: "Another device uses a newer version of AENHT. Update the app to sync with it.") : nil
        show(notices.finished(devices: result.devices, unread: listing.unread > 0, failed: error != nil, now: Self.milliseconds))
    }

    /// While the app is open: syncs at once, then whenever another device's file or something here changes.
    func watch() {
        watcher?.cancel()
        upload?.cancel()
        away = false; saveAgain = false
        pace.opened()
        guard auto, isConfigured else { return }
        if opening { show(notices.opened(now: Self.milliseconds)) }
        opening = false
        watcher = Task {
            syncAgain()
            while !Task.isCancelled {
                try? await Task.sleep(for: .seconds(Int(FolderPace.companion.LOOK_SECONDS)))
                guard !Task.isCancelled, let files, !syncing else { continue }
                let name = fileName
                let now = try? await Self.offMain { try files.signature(except: name) }
                guard !Task.isCancelled, !syncing else { continue }
                if pace.isDue(local: localState(), othersChanged: now != nil && now != seen, now: Self.milliseconds) { syncNow() }
            }
        }
    }

    /// The app is about to leave the screen (it can be closed from the app switcher).
    func leaving() {
        if auto, isConfigured { save() }
    }

    /// The app goes to the background: what was read is put in the folder,
    /// and the app stays until iCloud has taken it, as long as it may.
    func enterBackground() {
        watcher?.cancel()
        opening = true
        hideNotice()
        guard auto, isConfigured else { return }
        away = true
        save()
        upload?.cancel()
        let name = fileName
        let time = BackgroundTime()
        time.begin()
        upload = Task {
            defer { time.end() }
            for _ in 0..<25 {
                try? await Task.sleep(for: .seconds(1))
                guard !Task.isCancelled, let files else { return }
                if syncing { continue }
                guard (try? await Self.offMain({ try files.isUploading(name) })) == true else { return }
            }
        }
    }
}
