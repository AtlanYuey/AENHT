import Foundation
import Observation
import Shared

/// The favorite artists, groups and tags, newest first.
@MainActor
@Observable
final class ArtistStore {
    static let shared = ArtistStore()

    @ObservationIgnored private lazy var repository = FavoriteArtists(db: IosDatabase.shared.shared)
    private var all: [FavoriteArtist] = []
    var artists: [FavoriteArtist] { all.filter(\.isArtist) }
    var tags: [FavoriteArtist] { all.filter { !$0.isArtist } }

    private init() { Task { await reload() } }

    /// Reads them again (after a sync).
    func reload() async {
        if let stored = try? await repository.all() { all = stored }
    }

    /// [key] is "artist:name", "group:name", or a tag ("female:name"…).
    func contains(_ key: String) -> Bool { all.contains { $0.key == key } }

    func toggle(_ key: String, site: SiteKind) {
        let remove = contains(key)
        Task {
            if remove { try? await repository.remove(key: key) } else { try? await repository.add(key: key, site: site.kotlin) }
            await reload()
        }
    }

    /// The key of a gallery's tag, nil for a language or a category.
    static func key(_ namespace: String, _ name: String) -> String? {
        FavoriteArtists.companion.key(namespace: namespace, name: name)
    }
}
