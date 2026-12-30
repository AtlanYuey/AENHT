import Foundation

/// The sync files of a folder the user chose in the Files picker, read and
/// written whole. The folder can be in iCloud Drive or another provider's:
/// a file not on this device yet is fetched when it is read. Everything
/// here can wait for that, so it is called off the main thread.
struct FolderFiles {
    /// Lets a wait for the other devices' files be cut short.
    final class Reads: @unchecked Sendable {
        private let lock = NSLock()
        private var stopped = false
        private var current: NSFileCoordinator?

        func reset() { lock.withLock { stopped = false } }

        func stop() {
            let waiting = lock.withLock { stopped = true; return current }
            waiting?.cancel()
        }

        /// False when stopped: nothing more is read.
        fileprivate func begin(_ coordinator: NSFileCoordinator) -> Bool {
            lock.withLock {
                guard !stopped else { return false }
                current = coordinator
                return true
            }
        }

        fileprivate func end() { lock.withLock { current = nil } }
    }

    struct Listing {
        /// This device's file.
        var own: String?
        /// The other devices' files that could be read.
        var others: [String] = []
        /// Those files as they were read, to see later whether one changed.
        var signature: Set<String> = []
        /// Files that couldn't be read now.
        var unread = 0
    }

    let bookmark: Data
    /// Whether a file of this name is one device's.
    let isSyncFile: (String) -> Bool

    /// Keeps the way to a folder just picked.
    static func bookmark(for folder: URL) throws -> Data {
        let access = folder.startAccessingSecurityScopedResource()
        defer { if access { folder.stopAccessingSecurityScopedResource() } }
        return try folder.bookmarkData()
    }

    private func withFolder<T>(_ body: (URL) throws -> T) throws -> T {
        var stale = false
        let folder = try URL(resolvingBookmarkData: bookmark, bookmarkDataIsStale: &stale)
        let access = folder.startAccessingSecurityScopedResource()
        defer { if access { folder.stopAccessingSecurityScopedResource() } }
        return try body(folder)
    }

    /// Runs [body] with a coordinated access that gives up after [seconds]
    /// (a provider that is offline would hold it for good).
    private static func coordinated(seconds: Double = 20, _ body: (NSFileCoordinator, NSErrorPointer) -> Void) throws {
        let coordinator = NSFileCoordinator()
        let timeout = DispatchWorkItem { coordinator.cancel() }
        DispatchQueue.global(qos: .utility).asyncAfter(deadline: .now() + seconds, execute: timeout)
        defer { timeout.cancel() }
        var error: NSError?
        body(coordinator, &error)
        if let error { throw error }
    }

    /// The real names of the sync files: one still in iCloud is listed as ".name.icloud".
    private func names(in folder: URL) throws -> [String] {
        let listed = try FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil)
        let names = listed.map { url -> String in
            let name = url.lastPathComponent
            guard name.hasPrefix("."), name.hasSuffix(".icloud") else { return name }
            return String(name.dropFirst().dropLast(".icloud".count))
        }
        return Set(names.filter(isSyncFile)).sorted()
    }

    private static func state(of file: URL) -> String {
        // In iCloud, the newest version can still be on its way: it counts as a change when it is here.
        let values = try? file.resourceValues(forKeys: [.contentModificationDateKey, .fileSizeKey, .ubiquitousItemDownloadingStatusKey])
        return "\(file.lastPathComponent)|\(values?.contentModificationDate?.timeIntervalSince1970 ?? 0)|\(values?.fileSize ?? 0)|\(values?.ubiquitousItemDownloadingStatus?.rawValue ?? "")"
    }

    private static func text(of file: URL, reads: Reads? = nil) -> String? {
        var text: String?
        try? coordinated { coordinator, error in
            if let reads, !reads.begin(coordinator) { return }
            defer { reads?.end() }
            coordinator.coordinate(readingItemAt: file, options: [], error: error) { text = try? String(contentsOf: $0, encoding: .utf8) }
        }
        return text
    }

    /// The other devices' files as they are now; asks iCloud for the newest.
    func signature(except own: String) throws -> Set<String> {
        try withFolder { folder in
            Set(try names(in: folder).filter { $0 != own }.map { name in
                let file = folder.appendingPathComponent(name)
                try? FileManager.default.startDownloadingUbiquitousItem(at: file)
                return Self.state(of: file)
            })
        }
    }

    /// This device's file, and unless [others] is false the other devices'
    /// (those not read yet when [reads] is stopped count as unread).
    func read(own: String, others: Bool = true, reads: Reads? = nil) throws -> Listing {
        try withFolder { folder in
            var listing = Listing()
            for name in try names(in: folder) {
                let file = folder.appendingPathComponent(name)
                if name == own {
                    listing.own = Self.text(of: file)
                    continue
                }
                guard others else { continue }
                // From before it is read: a change while it is being read shows at the next look.
                let state = Self.state(of: file)
                if let text = Self.text(of: file, reads: reads) {
                    listing.others.append(text)
                    listing.signature.insert(state)
                } else { listing.unread += 1 }
            }
            return listing
        }
    }

    /// Whether iCloud still has to take the newest version of a file.
    func isUploading(_ name: String) throws -> Bool {
        try withFolder { folder in
            let values = try folder.appendingPathComponent(name).resourceValues(forKeys: [.ubiquitousItemIsUploadedKey])
            return values.ubiquitousItemIsUploaded == false
        }
    }

    func write(_ text: String, to name: String) throws {
        try withFolder { folder in
            var failure: Error?
            try Self.coordinated { coordinator, error in
                coordinator.coordinate(writingItemAt: folder.appendingPathComponent(name), options: .forReplacing, error: error) { url in
                    do { try Data(text.utf8).write(to: url, options: .atomic) } catch { failure = error }
                }
            }
            if let failure { throw failure }
        }
    }

    /// Removes a file when it is there.
    func delete(_ name: String) throws {
        try withFolder { folder in
            let file = folder.appendingPathComponent(name)
            guard FileManager.default.fileExists(atPath: file.path) else { return }
            try Self.coordinated { coordinator, error in
                coordinator.coordinate(writingItemAt: file, options: .forDeleting, error: error) { try? FileManager.default.removeItem(at: $0) }
            }
        }
    }
}
