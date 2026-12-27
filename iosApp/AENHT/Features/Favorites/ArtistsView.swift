import Shared
import SwiftUI

/// Opens the favorite artists.
struct ArtistsRoute: Hashable {}

/// Adds an artist or group ([key] "artist:name") to the favorites, or removes it.
struct ArtistFavoriteButton: View {
    let key: String
    let site: SiteKind

    var body: some View {
        let on = ArtistStore.shared.contains(key)
        Button {
            ArtistStore.shared.toggle(key, site: site)
        } label: {
            if on {
                Label("Remove from Favorite Artists", systemImage: "heart.fill").foregroundStyle(.pink)
            } else {
                Label("Add to Favorite Artists", systemImage: "heart")
            }
        }
    }
}

extension View {
    /// The heart in the bar over the results of a search for one artist or group.
    func artistHeart(query: String, site: SiteKind) -> some View {
        barToolbar {
            if let key = QueryConverter.shared.artistKey(query: query) {
                ToolbarItem(placement: .topBarTrailing) { ArtistFavoriteButton(key: key, site: site) }
            }
        }
    }
}

/// Favorites › Favorite Artists: a tap shows the artist's galleries.
struct ArtistsView: View {
    @State private var store = ArtistStore.shared
    @Environment(AppSettings.self) private var settings
    @Environment(TagStore.self) private var tagStore

    var body: some View {
        List {
            ForEach(store.artists, id: \.key) { artist in
                link(artist)
                    .swipeActions { Button("Delete", role: .destructive) { store.toggle(artist.key, site: .nhentai) } }
                    .contextMenu { ArtistFavoriteButton(key: artist.key, site: .nhentai) }
            }
        }
        .overlay {
            if store.artists.isEmpty {
                ContentUnavailableView(
                    "No Favorite Artists", systemImage: "person",
                    description: Text("Tap the heart in an artist's list of galleries, or touch and hold an artist or group on a gallery's page.")
                )
            }
        }
        .navigationTitle("Favorite Artists")
        .navigationBarTitleDisplayMode(.inline)
    }

    @ViewBuilder private func link(_ artist: FavoriteArtist) -> some View {
        let name = tagStore.displayName(artist.name, type: isGroup(artist) ? "group" : "artist")
        // On the site it was added from, unless that one is turned off.
        let added = SiteKind(rawValue: artist.site) ?? .nhentai
        let site = settings.enabledSites.contains(added) ? added : settings.enabledSites.first ?? .nhentai
        let query = artist.query(site: site.kotlin)
        if site == .ehentai {
            NavigationLink(value: EhSearchRoute(query: query, title: name)) { row(artist, name) }
        } else {
            NavigationLink(value: SearchRoute(query: query, title: name)) { row(artist, name) }
        }
    }

    private func isGroup(_ artist: FavoriteArtist) -> Bool { artist.key.hasPrefix("group:") }

    private func row(_ artist: FavoriteArtist, _ name: String) -> some View {
        LabeledContent {
            Text(isGroup(artist) ? "Group" : "Artist")
        } label: {
            Text(verbatim: name).privacyText()
        }
    }
}
