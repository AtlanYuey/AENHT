import Foundation
import Observation
import Shared
import SwiftData
import UIKit

/// The app's SwiftData container (reading history), shared by the views and WebDAV sync.
@MainActor
enum AppModel {
    static let container: ModelContainer = {
        do { return try ModelContainer(for: HistoryEntry.self) } catch { fatalError("History store: \(error)") }
    }()
}

/// Sync through the user's own WebDAV server: settings, reading history and
/// the favorites copy (the shared WebDavSync does the merging). HistorySync
/// brings the history in and out. The address and user are
/// kept on this device, the password in the Keychain; none of them is
/// exported or synced.
@MainActor
@Observable
final class WebDavService {
    static let shared = WebDavService()

    @ObservationIgnored private let defaults = UserDefaults.standard
    @ObservationIgnored private lazy var engine = WebDavSync(db: IosDatabase.shared.shared)

    private(set) var url: String
    private(set) var user: String
    var auto: Bool { didSet { defaults.set(auto, forKey: "webdavAuto") } }
    private(set) var lastSync: Date?
    private(set) var syncing = false
    private(set) var error: String?
    private var revision = 0

    private init() {
        url = defaults.string(forKey: "webdavURL") ?? ""
        user = defaults.string(forKey: "webdavUser") ?? ""
        auto = defaults.object(forKey: "webdavAuto") as? Bool ?? true
        lastSync = defaults.object(forKey: "webdavLastSync") as? Date
    }

    private var password: String? { Keychain.read("webdav_password") }

    var isConfigured: Bool {
        _ = revision
        return !url.isEmpty && !user.isEmpty && !(password ?? "").isEmpty
    }

    func save(url: String, user: String, password: String) {
        self.url = url.trimmingCharacters(in: .whitespaces)
        self.user = user.trimmingCharacters(in: .whitespaces)
        defaults.set(self.url, forKey: "webdavURL")
        defaults.set(self.user, forKey: "webdavUser")
        if !password.isEmpty { Keychain.write("webdav_password", password) }
        revision += 1
    }

    /// Forgets the server (the files on it stay).
    func disconnect() {
        url = ""; user = ""; lastSync = nil; error = nil
        for key in ["webdavURL", "webdavUser", "webdavLastSync"] { defaults.removeObject(forKey: key) }
        Keychain.delete("webdav_password")
        revision += 1
    }

    private func message(_ error: Error) -> String {
        let kotlin = (error as NSError).userInfo["KotlinException"]
        if let e = kotlin as? WebDavException {
            if e.unauthorized { return String(localized: "The server refused the user name or password.") }
            if e.newerVersion { return String(localized: "The file on the server was written by a newer version of AENHT. Update the app to sync.") }
            if e.conflict { return String(localized: "Another device is syncing at the same time. Nothing was overwritten; try again in a moment.") }
            return ErrorText.of(error)
        }
        return ErrorText.of(error)
    }

    /// Checks the address and sign-in; nil when they work, else what went wrong.
    func test(url: String, user: String, password: String) async -> String? {
        do {
            try await engine.test(baseUrl: url.trimmingCharacters(in: .whitespaces), user: user.trimmingCharacters(in: .whitespaces),
                                  password: password.isEmpty ? (self.password ?? "") : password)
            return nil
        } catch {
            return message(error)
        }
    }

    func syncNow() {
        guard isConfigured, !syncing, let password else { return }
        syncing = true
        error = nil
        SyncQueue.run { [self] in
            defer { syncing = false }
            // What is read while the sync waits for the server isn't in its answer:
            // those entries are newer than this moment and are kept.
            let started = Date()
            var pushed = false
            do {
                try await HistorySync.shared.push()
                pushed = true
                let settings = AppSettings.shared
                let json = (try? JSONSerialization.data(withJSONObject: settings.syncedSnapshot(), options: [.sortedKeys]))
                    .flatMap { String(data: $0, encoding: .utf8) } ?? "{}"
                let result = try await engine.sync(baseUrl: url, user: user, password: password, device: UIDevice.current.name,
                                                   settings: json, settingsChangedAt: settings.changedAt)
                if let remote = result.settings, let data = remote.data(using: .utf8),
                   let values = try? JSONSerialization.jsonObject(with: data) as? [String: Any] {
                    settings.apply(values, fromSync: true)
                    settings.setChangedAt(result.settingsChangedAt)
                }
                try await HistorySync.shared.pull(since: started)
                if result.favoritesAdded > 0 { await FavoritesStore.shared.imported() }
                lastSync = .now
                defaults.set(lastSync, forKey: "webdavLastSync")
            } catch {
                self.error = message(error)
                // What was merged before it failed shows too (never without all of this
                // device's history in it: what is missing there is taken as deleted).
                if pushed { try? await HistorySync.shared.pull(since: started) }
            }
        }
    }

    /// Automatic sync, when the app opens or goes to the background, at most every few [minutes].
    func syncIfDue(minutes: Double = 1) {
        guard auto, isConfigured else { return }
        if let lastSync, Date.now.timeIntervalSince(lastSync) < minutes * 60 { return }
        syncNow()
    }
}
