import Shared
import SwiftUI

/// Opens the favorite artists, or the favorite tags.
struct ArtistsRoute: Hashable { var tags = false }

/// Adds an artist, group or tag ([key] "artist:name") to the favorites, or removes it.
struct FavoriteTagButton: View {
    let key: String
    let site: SiteKind

    var body: some View {
        let on = ArtistStore.shared.contains(key)
        let artist = FavoriteArtists.companion.isArtist(key: key)
        Button {
            ArtistStore.shared.toggle(key, site: site)
        } label: {
            if on {
                Label(artist ? "Remove from Favorite Artists" : "Remove from Favorite Tags", systemImage: "heart.fill").foregroundStyle(.pink)
            } else {
                Label(artist ? "Add to Favorite Artists" : "Add to Favorite Tags", systemImage: "heart")
            }
        }
    }
}

extension View {
    /// The heart in the bar over the results of a search for one artist, group or tag.
    func favoriteHeart(query: String, site: SiteKind) -> some View {
        barToolbar {
            if let key = QueryConverter.shared.favoriteKey(query: query) {
                ToolbarItem(placement: .topBarTrailing) { FavoriteTagButton(key: key, site: site) }
            }
        }
    }
}

/// Favorites › Favorite Artists, or Favorite Tags: a tap shows the galleries.
struct ArtistsView: View {
    var tags = false
    @State private var store = ArtistStore.shared
    @Environment(AppSettings.self) private var settings
    @Environment(TagStore.self) private var tagStore

    var body: some View {
        let entries = tags ? store.tags : store.artists
        List {
            ForEach(entries, id: \.key) { entry in
                link(entry)
                    .swipeActions { Button("Delete", role: .destructive) { store.toggle(entry.key, site: .nhentai) } }
                    .contextMenu { FavoriteTagButton(key: entry.key, site: .nhentai) }
            }
        }
        .overlay {
            if entries.isEmpty {
                if tags {
                    ContentUnavailableView(
                        "No Favorite Tags", systemImage: "tag",
                        description: Text("Tap the heart in a tag's list of galleries, or touch and hold a tag on a gallery's page.")
                    )
                } else {
                    ContentUnavailableView(
                        "No Favorite Artists", systemImage: "person",
                        description: Text("Tap the heart in an artist's list of galleries, or touch and hold an artist or group on a gallery's page.")
                    )
                }
            }
        }
        .navigationTitle(tags ? "Favorite Tags" : "Favorite Artists")
        .navigationBarTitleDisplayMode(.inline)
    }

    @ViewBuilder private func link(_ entry: FavoriteArtist) -> some View {
        let name = tagStore.displayName(entry.name, type: entry.namespace)
        // On the site it was added from, unless that one is turned off.
        let added = SiteKind(rawValue: entry.site) ?? .nhentai
        let site = settings.enabledSites.contains(added) ? added : settings.enabledSites.first ?? .nhentai
        let query = entry.query(site: site.kotlin)
        if site == .ehentai {
            NavigationLink(value: EhSearchRoute(query: query, title: name)) { row(entry, name) }
        } else {
            NavigationLink(value: SearchRoute(query: query, title: name)) { row(entry, name) }
        }
    }

    private func kind(_ entry: FavoriteArtist) -> String {
        switch entry.namespace {
        case "artist": String(localized: "Artist")
        case "group": String(localized: "Group")
        case "tag": ""
        default: EhNamespace.title(entry.namespace)
        }
    }

    private func row(_ entry: FavoriteArtist, _ name: String) -> some View {
        LabeledContent {
            Text(verbatim: kind(entry))
        } label: {
            Text(verbatim: name).privacyText()
        }
    }
}
