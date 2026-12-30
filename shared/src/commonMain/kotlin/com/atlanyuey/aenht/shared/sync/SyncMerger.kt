package com.atlanyuey.aenht.shared.sync

import com.atlanyuey.aenht.shared.db.AenhtDatabase
import com.atlanyuey.aenht.shared.db.FavoriteArtist
import com.atlanyuey.aenht.shared.db.FavoriteRecord
import com.atlanyuey.aenht.shared.db.HistoryRecord
import com.atlanyuey.aenht.shared.db.Tombstone
import kotlinx.serialization.Serializable
import kotlinx.serialization.json.JsonObject

/** What sync keeps: the WebDAV server's one file (`AENHT/sync.json`), or a device's own in a sync folder. */
@Serializable
internal data class SyncFile(
    val version: Int = VERSION,
    val device: String = "",
    val updatedAt: Long = 0,
    val settings: JsonObject? = null,
    val settingsChangedAt: Long = 0,
    val history: List<HistoryRecord> = emptyList(),
    val favorites: List<FavoriteRecord> = emptyList(),
    val tombstones: List<Tombstone> = emptyList(),
    val artists: List<FavoriteArtist> = emptyList(),
    /** Only in a sync folder's file with a password. */
    val accounts: List<SyncAccount> = emptyList(),
) {
    companion object {
        /** The newest file format this version reads and writes. */
        const val VERSION = 1
    }
}

/** Merges another device's copy into this one's database. */
internal class SyncMerger(private val db: AenhtDatabase, private val now: () -> Long) {
    class Merged(val historyChanged: Int, val favoritesAdded: Int)

    suspend fun merge(remote: SyncFile?): Merged {
        val keepSince = now() - TOMBSTONE_DAYS * 86_400_000L
        db.tombstones().prune(keepSince)
        if (remote == null) return Merged(0, 0)
        // A deletion only ever moves forward in time: an older one from the
        // server must not replace a newer one made here (the gallery read in
        // between would come back).
        val mine = db.tombstones().all().associate { (it.kind to it.key) to it.deletedAt }
        db.tombstones().upsert(remote.tombstones.filter { it.deletedAt >= keepSince && it.deletedAt > (mine[it.kind to it.key] ?: Long.MIN_VALUE) })
        val tombstones = db.tombstones().all()
        val deleted = tombstones.filter { it.kind == Tombstone.HISTORY }.associate { it.key to it.deletedAt }
        val clearedAt = deleted[Tombstone.ALL] ?: 0L
        fun isDeleted(key: String, readAt: Long) = readAt <= clearedAt || (deleted[key] ?: 0L) >= readAt

        var historyChanged = 0
        val history = db.history()
        for (record in history.all()) {
            if (isDeleted(record.key, record.readAt)) { history.delete(record.key); historyChanged++ }
        }
        for (record in remote.history) {
            if (isDeleted(record.key, record.readAt)) continue
            val mine = history.get(record.key)
            val merged = mine?.mergedWith(record) ?: record
            if (merged != mine) { history.upsert(merged); historyChanged++ }
        }

        val removedFavorites = tombstones.filter { it.kind == Tombstone.FAVORITE }.associate { it.key to it.deletedAt }
        val favorites = db.favorites()
        val sitesHere = favorites.all().map { it.site }.toSet()
        val added = remote.favorites.filter { f ->
            f.site !in sitesHere && (removedFavorites[f.key] ?: 0L) < f.favoritedAt
        }
        if (added.isNotEmpty()) favorites.upsert(added)

        val removedArtists = tombstones.filter { it.kind == Tombstone.ARTIST }.associate { it.key to it.deletedAt }
        val artists = db.artists()
        val known = artists.all().associateBy { it.key }
        known.values.filter { (removedArtists[it.key] ?: 0L) >= it.addedAt }.forEach { artists.delete(it.key) }
        artists.upsert(remote.artists.filter { it.addedAt > maxOf(removedArtists[it.key] ?: 0L, known[it.key]?.addedAt ?: 0L) })
        return Merged(historyChanged, added.size)
    }

    companion object {
        /** Deletions are remembered this long for devices that sync rarely. */
        const val TOMBSTONE_DAYS = 180
    }
}
