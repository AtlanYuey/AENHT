import Foundation
import Observation
import Shared

/// The favorite artists and groups, newest first.
@MainActor
@Observable
final class ArtistStore {
    static let shared = ArtistStore()

    @ObservationIgnored private lazy var repository = FavoriteArtists(db: IosDatabase.shared.shared)
    private(set) var artists: [FavoriteArtist] = []

    private init() { Task { await reload() } }

    /// Reads them again (after a sync).
    func reload() async {
        if let all = try? await repository.all() { artists = all }
    }

    /// [key] is "artist:name" or "group:name".
    func contains(_ key: String) -> Bool { artists.contains { $0.key == key } }

    func toggle(_ key: String, site: SiteKind) {
        let remove = contains(key)
        Task {
            if remove { try? await repository.remove(key: key) } else { try? await repository.add(key: key, site: site.kotlin) }
            await reload()
        }
    }

    /// The key of a tag, nil when it's neither an artist nor a group.
    static func key(_ namespace: String, _ name: String) -> String? {
        namespace == "artist" || namespace == "group" ? "\(namespace):\(name.lowercased())" : nil
    }
}
