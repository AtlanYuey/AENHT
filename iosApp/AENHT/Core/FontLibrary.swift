import Foundation
import Observation
import Shared

/// A family the user imported: its files, one per weight or one variable font.
struct ImportedFont: Identifiable, Equatable {
    let family: String
    let files: [URL]
    var id: String { "file:\(family)" }
}

/// The fonts on this device and the one chosen. Neither is exported or synced.
@MainActor
@Observable
final class FontLibrary {
    static let shared = FontLibrary()

    @ObservationIgnored private let defaults = UserDefaults.standard
    @ObservationIgnored private let folder = URL.applicationSupportDirectory.appendingPathComponent("Fonts", isDirectory: true)
    @ObservationIgnored private let downloader = FontDownloader()
    @ObservationIgnored private var download: Task<Void, Never>?

    /// What is chosen: "" (Apple's font), "ay:SC" or "file:Family".
    private(set) var selected = ""
    /// The AY-Fonts files on this device.
    private(set) var downloaded: Set<String> = []
    private(set) var imported: [ImportedFont] = []
    /// The one downloading now, and how far it is (0–1).
    private(set) var downloading: String?
    private(set) var progress: Double = 0

    static let ayFonts: [AyFont] = AyFont.companion.all

    /// At launch: the chosen font, unless its files are gone.
    func start() {
        let kept = defaults.string(forKey: "appFont") ?? ""
        scan()
        if !kept.isEmpty { select(kept) }
    }

    private func file(_ font: AyFont) -> URL { folder.appendingPathComponent("ay-\(font.id).ttf") }

    private func scan() {
        downloaded = Set(Self.ayFonts.filter { FileManager.default.fileExists(atPath: file($0).path) }.map(\.id))
        let files = ((try? FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil)) ?? [])
            .filter { $0.lastPathComponent.hasPrefix("import-") }.sorted { $0.lastPathComponent < $1.lastPathComponent }
        var families: [String: [URL]] = [:]
        for file in files { if let family = AppFont.family(of: file) { families[family, default: []].append(file) } }
        imported = families.map { ImportedFont(family: $0.key, files: $0.value) }
            .sorted { $0.family.localizedStandardCompare($1.family) == .orderedAscending }
    }

    /// Uses the font [id]; false (nothing changes) when its files can't be used.
    @discardableResult
    func select(_ id: String) -> Bool {
        var family: String?
        if id.hasPrefix("ay:"), let font = AyFont.companion.find(id: String(id.dropFirst(3))), downloaded.contains(font.id) {
            family = AppFont.register(file(font))
        } else if let font = imported.first(where: { $0.id == id }) {
            family = font.files.compactMap(AppFont.register).first
        }
        guard id.isEmpty || family != nil else { return false }
        selected = id
        AppFont.shared.family = family
        defaults.set(id, forKey: "appFont")
        return true
    }

    /// Uses [font], downloaded first when it isn't here; [failed] when that didn't work.
    func use(_ font: AyFont, failed: @escaping @MainActor () -> Void) {
        let id = "ay:\(font.id)"
        if downloaded.contains(font.id) {
            if !select(id) { try? FileManager.default.removeItem(at: file(font)); scan(); failed() }
            return
        }
        cancelDownload()
        downloading = font.id
        progress = 0
        var target = file(font)
        download = Task {
            do {
                try await downloader.download(font: font, path: target.path) { value in
                    let part = Double(value.floatValue)
                    Task { @MainActor in if self.downloading == font.id { self.progress = part } }
                }
                // It can be downloaded again: not in the device's backup.
                var values = URLResourceValues()
                values.isExcludedFromBackup = true
                try? target.setResourceValues(values)
                guard !Task.isCancelled else { scan(); return }
                downloading = nil
                scan()
                if !select(id) { failed() }
            } catch {
                guard !Task.isCancelled else { return }
                downloading = nil
                Diagnostics.shared.log(category: "font", message: error.localizedDescription)
                failed()
            }
        }
    }

    func cancelDownload() {
        download?.cancel()
        download = nil
        downloading = nil
    }

    /// Adds [files] picked in the Files picker and uses the first's family; false when one can't be used.
    func add(_ files: [URL]) -> Bool {
        var good = true
        var first: String?
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        for file in files {
            let access = file.startAccessingSecurityScopedResource()
            defer { if access { file.stopAccessingSecurityScopedResource() } }
            let temp = folder.appendingPathComponent("new-\(UUID().uuidString)")
            defer { try? FileManager.default.removeItem(at: temp) }
            guard (try? FileManager.default.copyItem(at: file, to: temp)) != nil,
                  let family = AppFont.family(of: temp), let info = FontInfo.companion.read(path: temp.path) else { good = false; continue }
            // The same weight again replaces the file from before.
            let kind = "\(family)-\(info.weight)\(info.italic ? "i" : "")\(info.minWeight == nil ? "" : "v")"
                .map { $0.isLetter || $0.isNumber || $0 == "-" ? $0 : "_" }
            let target = folder.appendingPathComponent("import-\(String(kind)).ttf")
            AppFont.unregister(target)
            try? FileManager.default.removeItem(at: target)
            guard (try? FileManager.default.moveItem(at: temp, to: target)) != nil else { good = false; continue }
            if first == nil { first = family }
        }
        scan()
        if let first, !select("file:\(first)") { good = false }
        return good
    }

    func delete(_ font: ImportedFont) {
        if selected == font.id { select("") }
        for file in font.files {
            AppFont.unregister(file)
            try? FileManager.default.removeItem(at: file)
        }
        scan()
    }

    func deleteDownloaded() {
        cancelDownload()
        if selected.hasPrefix("ay:") { select("") }
        for font in Self.ayFonts where downloaded.contains(font.id) {
            AppFont.unregister(file(font))
            try? FileManager.default.removeItem(at: file(font))
        }
        scan()
    }

    /// The name of the font in use.
    var name: String {
        if selected.hasPrefix("ay:") { return AyFont.companion.find(id: String(selected.dropFirst(3)))?.name ?? "" }
        if selected.hasPrefix("file:") { return String(selected.dropFirst(5)) }
        return String(localized: "System Font")
    }
}
