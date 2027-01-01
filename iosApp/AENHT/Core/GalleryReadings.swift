import Foundation

/// How one gallery is read, when it has its own settings (Reader Settings › Only for This Gallery).
struct GalleryReading: Codable, Equatable {
    var readMode: String
    var doublePage: String
    var doublePageCover: Bool
    var doublePageSingleStep: Bool
    var pageGap: Double
    var pageScale: Double
    var autoCrop: Bool
}

/// The galleries read in their own way, by uid. They stay on this device.
enum GalleryReadings {
    nonisolated(unsafe) private static let store = UserDefaults(suiteName: "galleryReading")

    static func get(_ uid: String) -> GalleryReading? {
        store?.data(forKey: uid).flatMap { try? JSONDecoder().decode(GalleryReading.self, from: $0) }
    }

    static func set(_ uid: String, _ reading: GalleryReading?) {
        if let reading, let data = try? JSONEncoder().encode(reading) { store?.set(data, forKey: uid) } else { store?.removeObject(forKey: uid) }
    }

    /// A newer version took the older one's place: it is read the same way.
    static func carry(from old: String, to new: String) {
        guard let reading = get(old) else { return }
        if get(new) == nil { set(new, reading) }
        set(old, nil)
    }
}
