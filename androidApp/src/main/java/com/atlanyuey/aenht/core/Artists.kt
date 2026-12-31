package com.atlanyuey.aenht.core

import android.content.Context
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.setValue
import com.atlanyuey.aenht.shared.db.FavoriteArtist
import com.atlanyuey.aenht.shared.db.FavoriteArtists
import com.atlanyuey.aenht.shared.site.Site
import kotlinx.coroutines.launch

/** The favorite artists, groups and tags, newest first. */
object ArtistStore {
    private lateinit var repo: FavoriteArtists
    private var all by mutableStateOf<List<FavoriteArtist>>(emptyList())
    val artists: List<FavoriteArtist> get() = all.filter { it.isArtist }
    val tags: List<FavoriteArtist> get() = all.filter { !it.isArtist }

    fun init(context: Context) {
        repo = FavoriteArtists(AppDb.get(context))
        // Also when a sync changes them.
        AppScope.launch { repo.observe().collect { all = it } }
    }

    /** [key] is "artist:name", "group:name", or a tag ("female:name"…). */
    fun contains(key: String) = all.any { it.key == key }

    fun toggle(key: String, site: Site) {
        val remove = contains(key)
        AppScope.launch { if (remove) repo.remove(key) else repo.add(key, site) }
    }

    /** The key of a gallery's tag, null for a language or a category. */
    fun key(namespace: String, name: String): String? = FavoriteArtists.key(namespace, name)

    /** What adding or removing [key] is called (English, for tr). */
    fun action(key: String): String = when {
        FavoriteArtists.isArtist(key) -> if (contains(key)) "Remove from Favorite Artists" else "Add to Favorite Artists"
        else -> if (contains(key)) "Remove from Favorite Tags" else "Add to Favorite Tags"
    }
}
