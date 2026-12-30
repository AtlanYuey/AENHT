package com.atlanyuey.aenht.core

import android.content.Context
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.setValue
import com.atlanyuey.aenht.shared.db.FavoriteArtist
import com.atlanyuey.aenht.shared.db.FavoriteArtists
import com.atlanyuey.aenht.shared.site.Site
import kotlinx.coroutines.launch

/** The favorite artists and groups, newest first. */
object ArtistStore {
    private lateinit var repo: FavoriteArtists
    var artists by mutableStateOf<List<FavoriteArtist>>(emptyList())
        private set

    fun init(context: Context) {
        repo = FavoriteArtists(AppDb.get(context))
        // Also when a sync changes them.
        AppScope.launch { repo.observe().collect { artists = it } }
    }

    /** [key] is "artist:name" or "group:name". */
    fun contains(key: String) = artists.any { it.key == key }

    fun toggle(key: String, site: Site) {
        val remove = contains(key)
        AppScope.launch { if (remove) repo.remove(key) else repo.add(key, site) }
    }

    /** The key of a tag, null when it's neither an artist nor a group. */
    fun key(namespace: String, name: String): String? =
        if (namespace == "artist" || namespace == "group") "$namespace:${name.lowercase()}" else null
}
