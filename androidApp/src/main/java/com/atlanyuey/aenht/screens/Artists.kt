package com.atlanyuey.aenht.screens

import androidx.compose.foundation.background
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.padding
import androidx.compose.runtime.Composable
import androidx.compose.runtime.key
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import com.atlanyuey.aenht.core.AppSettings
import com.atlanyuey.aenht.core.ArtistStore
import com.atlanyuey.aenht.core.TagStore
import com.atlanyuey.aenht.core.tr
import com.atlanyuey.aenht.shared.site.Site
import com.atlanyuey.aenht.ui.components.*
import com.atlanyuey.aenht.ui.theme.AppTheme
import com.atlanyuey.aenht.ui.theme.Icons

/** The heart of an artist or group, [key] "artist:name". */
@Composable
fun ArtistHeart(key: String, site: Site) {
    val on = ArtistStore.contains(key)
    GlassCircleButton(
        if (on) Icons.HeartFill else Icons.Heart,
        tr(if (on) "Remove from Favorite Artists" else "Add to Favorite Artists"),
        { ArtistStore.toggle(key, site) },
        iconColor = if (on) AppTheme.colors.pink else androidx.compose.ui.graphics.Color.Unspecified,
    )
}

/** Favorites › Favorite Artists: a tap shows the artist's galleries. */
class ArtistsScreen : Screen() {
    @Composable
    override fun Content() {
        val navigator = LocalNavigator.current
        val artists = ArtistStore.artists
        if (artists.isEmpty()) {
            ScreenScaffold(title = tr("Favorite Artists")) { padding ->
                Box(Modifier.fillMaxSize().padding(padding), contentAlignment = Alignment.Center) {
                    EmptyState(Icons.Person, tr("No Favorite Artists"),
                        tr("Tap the heart in an artist's list of galleries, or touch and hold an artist or group on a gallery's page."))
                }
            }
            return
        }
        GroupedListScreen(tr("Favorite Artists")) {
            section {
                artists.forEachIndexed { i, artist ->
                    val name = TagStore.displayName(artist.name, artist.namespace)
                    // Its own swipe: the next one doesn't take it when this one goes.
                    key(artist.key) {
                        SwipeToDelete(onDelete = { ArtistStore.toggle(artist.key, Site.NHENTAI) }) {
                            Box(Modifier.background(AppTheme.colors.secondaryGroupedBackground)) {
                                ListRow(name, value = tr(if (artist.namespace == "group") "Group" else "Artist"), chevron = true, last = i == artists.lastIndex, onClick = {
                                    // On the site it was added from, unless that one is turned off.
                                    val sites = AppSettings.enabledSites
                                    val site = Site.fromKey(artist.site)?.takeIf { it in sites } ?: sites.first()
                                    navigator.push(SearchResultsScreen(artist.query(site), name, site))
                                })
                            }
                        }
                    }
                }
            }
        }
    }
}
