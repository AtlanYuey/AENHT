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

/** The heart of an artist, group or tag, [key] "artist:name". */
@Composable
fun FavoriteHeart(key: String, site: Site) {
    val on = ArtistStore.contains(key)
    GlassCircleButton(
        if (on) Icons.HeartFill else Icons.Heart,
        tr(ArtistStore.action(key)),
        { ArtistStore.toggle(key, site) },
        iconColor = if (on) AppTheme.colors.pink else androidx.compose.ui.graphics.Color.Unspecified,
    )
}

/** Favorites › Favorite Artists, or Favorite Tags ([tags]): a tap shows the galleries. */
class ArtistsScreen(private val tags: Boolean = false) : Screen() {
    @Composable
    override fun Content() {
        val navigator = LocalNavigator.current
        val entries = if (tags) ArtistStore.tags else ArtistStore.artists
        val title = tr(if (tags) "Favorite Tags" else "Favorite Artists")
        if (entries.isEmpty()) {
            ScreenScaffold(title = title) { padding ->
                Box(Modifier.fillMaxSize().padding(padding), contentAlignment = Alignment.Center) {
                    if (tags) EmptyState(Icons.Tag, tr("No Favorite Tags"),
                        tr("Tap the heart in a tag's list of galleries, or touch and hold a tag on a gallery's page."))
                    else EmptyState(Icons.Person, tr("No Favorite Artists"),
                        tr("Tap the heart in an artist's list of galleries, or touch and hold an artist or group on a gallery's page."))
                }
            }
            return
        }
        GroupedListScreen(title) {
            section {
                entries.forEachIndexed { i, entry ->
                    val name = TagStore.displayName(entry.name, entry.namespace)
                    // Its own swipe: the next one doesn't take it when this one goes.
                    key(entry.key) {
                        SwipeToDelete(onDelete = { ArtistStore.toggle(entry.key, Site.NHENTAI) }) {
                            Box(Modifier.background(AppTheme.colors.secondaryGroupedBackground)) {
                                val kind = when (entry.namespace) {
                                    "group" -> tr("Group")
                                    "artist" -> tr("Artist")
                                    "tag" -> null
                                    else -> ehNamespaceTitle(entry.namespace)
                                }
                                ListRow(name, value = kind, chevron = true, last = i == entries.lastIndex, onClick = {
                                    // On the site it was added from, unless that one is turned off.
                                    val sites = AppSettings.enabledSites
                                    val site = Site.fromKey(entry.site)?.takeIf { it in sites } ?: sites.first()
                                    navigator.push(SearchResultsScreen(entry.query(site), name, site))
                                })
                            }
                        }
                    }
                }
            }
        }
    }
}
