package com.atlanyuey.aenht.shared.db

import androidx.room3.immediateTransaction
import androidx.room3.useWriterConnection
import com.atlanyuey.aenht.shared.site.Site
import kotlin.coroutines.cancellation.CancellationException
import kotlin.time.Clock

/** The artists, groups and tags the user favorited, newest first (kept in the app, not on the sites). */
class FavoriteArtists internal constructor(private val db: AenhtDatabase, private val now: () -> Long) {
    constructor(db: AenhtDatabase) : this(db, { Clock.System.now().toEpochMilliseconds() })

    @Throws(CancellationException::class)
    suspend fun all(): List<FavoriteArtist> = db.artists().all()

    fun observe() = db.artists().observeAll()

    /** Adds "artist:name", "group:name" or a tag ("female:name"…), found on [site]. */
    @Throws(CancellationException::class)
    suspend fun add(key: String, site: Site) = db.artists().upsert(listOf(FavoriteArtist(key, site.key, now())))

    companion object {
        private val KINDS = setOf("artist", "group", "tag", "female", "male", "mixed", "other", "parody", "character", "cosplayer", "location")

        /** The key of a tag of a gallery; null for the kinds that aren't favorited (languages, categories). */
        fun key(namespace: String, name: String): String? = if (namespace in KINDS && name.isNotBlank()) "$namespace:${name.lowercase()}" else null

        /** Whether [key] is an artist or a group, not a tag. */
        fun isArtist(key: String): Boolean = key.startsWith("artist:") || key.startsWith("group:")
    }

    /** Removes it, remembering that for sync. */
    @Throws(CancellationException::class)
    suspend fun remove(key: String) {
        db.useWriterConnection { writer -> writer.immediateTransaction {
            db.artists().delete(key)
            db.tombstones().upsert(listOf(Tombstone(Tombstone.ARTIST, key, now())))
        } }
    }
}
