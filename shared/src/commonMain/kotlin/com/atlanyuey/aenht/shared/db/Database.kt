package com.atlanyuey.aenht.shared.db

import androidx.room3.AutoMigration
import androidx.room3.ColumnInfo
import kotlinx.serialization.Serializable

import androidx.room3.ConstructedBy
import androidx.room3.Dao
import androidx.room3.Database
import androidx.room3.Entity
import androidx.room3.Ignore
import androidx.room3.Index
import androidx.room3.Query
import androidx.room3.RoomDatabase
import androidx.room3.RoomDatabaseConstructor
import androidx.room3.Upsert
import androidx.sqlite.SQLiteDriver
import com.atlanyuey.aenht.shared.eh.EhTag
import com.atlanyuey.aenht.shared.site.GalleryKey
import com.atlanyuey.aenht.shared.site.Site
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.IO
import kotlinx.coroutines.flow.Flow

/**
 * A gallery the user opened, on either site, with the last page read.
 * [key] is [GalleryKey.storageKey]; [site] repeats its site for filtering.
 */
@Serializable
@Entity(tableName = "history", indices = [Index("readAt"), Index("site")])
data class HistoryRecord(
    @androidx.room3.PrimaryKey val key: String,
    val site: String,
    val galleryId: Long,
    val token: String?,
    /** nhentai's media id (image paths); empty for E-Hentai. */
    val mediaId: String,
    val title: String,
    val thumbnail: String?,
    val thumbWidth: Int,
    val thumbHeight: Int,
    val numPages: Int,
    val lastPage: Int,
    /** Epoch milliseconds. */
    val readAt: Long,
    /** nhentai tag ids, comma separated (language badge, card tags). */
    val tagIds: String = "",
    /** E-Hentai's rating when last seen (0: none), for the card. */
    @ColumnInfo(defaultValue = "0") val rating: Double = 0.0,
    /** E-Hentai: the cover's language badge ("JP", "ZH"…) and category label, for the card. */
    @ColumnInfo(defaultValue = "") val language: String = "",
    @ColumnInfo(defaultValue = "") val category: String = "",
    /**
     * When [lastPage] was read (epoch milliseconds; 0: unknown, from before
     * it was kept). Opening the gallery's page moves [readAt], not this.
     */
    @ColumnInfo(defaultValue = "0") val pageAt: Long = 0,
) {
    /** When [lastPage] was read; for a record without it, the best guess (0: never read). */
    @Ignore val pageReadAt: Long get() = if (pageAt > 0) pageAt else if (lastPage > 0) readAt else 0

    /**
     * This record and another device's of the same gallery, as one: what was
     * seen last, with the page that was read last.
     */
    fun mergedWith(other: HistoryRecord): HistoryRecord {
        val latest = if (other.readAt > readAt) other else this
        val page = if (other.pageReadAt > pageReadAt) other else this
        return latest.copy(lastPage = page.lastPage, pageAt = page.pageReadAt)
    }

    @Ignore val galleryKey: GalleryKey get() = GalleryKey(Site.fromKey(site) ?: Site.NHENTAI, galleryId, token)
    @Ignore val tagIdList: List<Int> get() = tagIds.split(',').mapNotNull { it.toIntOrNull() }
}

/** A submitted search, shared by both sites (the site it was run on is kept). */
@Entity(tableName = "search_history", indices = [Index("usedAt")])
data class SearchHistoryRecord(
    @androidx.room3.PrimaryKey val query: String,
    val site: String,
    val usedAt: Long,
)

/**
 * A local copy of an account favorite (both sites), or a local-only favorite.
 * nhentai doesn't say when a gallery was favorited: [favoritedAt] is then
 * estimated from the list order on the first sync ([exactTime] = false) and
 * exact for favorites added or first seen later.
 */
@Serializable
@Entity(tableName = "favorites", indices = [Index("favoritedAt"), Index("site")])
data class FavoriteRecord(
    @androidx.room3.PrimaryKey val key: String,
    val site: String,
    val galleryId: Long,
    val token: String?,
    val mediaId: String,
    val title: String,
    val thumbnail: String?,
    val thumbWidth: Int,
    val thumbHeight: Int,
    val numPages: Int,
    /** E-Hentai favorite folder 0–9; 0 for nhentai. */
    val folder: Int,
    /** "account" (synced with the site) or "local". */
    val source: String,
    val favoritedAt: Long,
    val exactTime: Boolean,
    val note: String? = null,
    val tagIds: String = "",
    /** E-Hentai's rating when last seen (0: none), for the card. */
    @ColumnInfo(defaultValue = "0") val rating: Double = 0.0,
    /** E-Hentai: the cover's language badge ("JP", "ZH"…) and category label, for the card. */
    @ColumnInfo(defaultValue = "") val language: String = "",
    @ColumnInfo(defaultValue = "") val category: String = "",
)

/**
 * An artist, a group or a tag the user favorited, one for both sites:
 * [key] is "artist:name", "group:name", or the tag with its kind
 * ("tag:name", "female:name", "parody:name"…); [site] is where it was added.
 */
@Serializable
@Entity(tableName = "favorite_artists")
data class FavoriteArtist(
    @androidx.room3.PrimaryKey val key: String,
    val site: String,
    /** Epoch milliseconds. */
    val addedAt: Long,
) {
    /** "artist", "group", or a tag's kind. */
    @Ignore val namespace: String get() = key.substringBefore(':')
    /** The same for Swift, where "namespace" isn't a name a property can have. */
    @Ignore val kind: String get() = namespace
    @Ignore val name: String get() = key.substringAfter(':')

    /** An artist or a group (Favorite Artists); false: a tag (Favorite Tags). */
    @Ignore val isArtist: Boolean get() = namespace == "artist" || namespace == "group"

    /** The search for its galleries on [site]: nhentai has one kind of general tags, E-Hentai several. */
    fun query(site: Site): String = when {
        site == Site.EHENTAI -> EhTag(if (namespace == "tag") "" else namespace, name).query
        isArtist || namespace == "parody" || namespace == "character" -> "$namespace:\"$name\""
        else -> "tag:\"$name\""
    }
}

@Dao
interface FavoriteArtistDao {
    @Query("SELECT * FROM favorite_artists ORDER BY addedAt DESC")
    fun observeAll(): Flow<List<FavoriteArtist>>

    @Query("SELECT * FROM favorite_artists ORDER BY addedAt DESC")
    suspend fun all(): List<FavoriteArtist>

    @Upsert
    suspend fun upsert(records: List<FavoriteArtist>)

    @Query("DELETE FROM favorite_artists WHERE `key` = :key")
    suspend fun delete(key: String)
}

@Dao
interface HistoryDao {
    @Query("SELECT * FROM history ORDER BY readAt DESC")
    fun observeAll(): Flow<List<HistoryRecord>>

    @Query("SELECT * FROM history ORDER BY readAt DESC")
    suspend fun all(): List<HistoryRecord>

    @Query("SELECT * FROM history WHERE `key` = :key")
    suspend fun get(key: String): HistoryRecord?

    @Upsert
    suspend fun upsert(record: HistoryRecord)

    @Query("DELETE FROM history WHERE `key` = :key")
    suspend fun delete(key: String)

    @Query("DELETE FROM history")
    suspend fun clear()
}

@Dao
interface SearchHistoryDao {
    @Query("SELECT * FROM search_history ORDER BY usedAt DESC LIMIT :limit")
    suspend fun recent(limit: Int = 50): List<SearchHistoryRecord>

    @Upsert
    suspend fun upsert(record: SearchHistoryRecord)

    @Query("DELETE FROM search_history WHERE `query` = :query")
    suspend fun delete(query: String)

    @Query("DELETE FROM search_history")
    suspend fun clear()
}

@Dao
interface FavoriteDao {
    @Query("SELECT * FROM favorites ORDER BY favoritedAt DESC")
    fun observeAll(): Flow<List<FavoriteRecord>>

    @Query("SELECT * FROM favorites ORDER BY favoritedAt DESC")
    suspend fun all(): List<FavoriteRecord>

    @Query("SELECT * FROM favorites WHERE site = :site ORDER BY favoritedAt DESC")
    suspend fun bySite(site: String): List<FavoriteRecord>

    @Query("SELECT * FROM favorites WHERE `key` = :key")
    suspend fun get(key: String): FavoriteRecord?

    @Upsert
    suspend fun upsert(records: List<FavoriteRecord>)

    @Query("DELETE FROM favorites WHERE `key` = :key")
    suspend fun delete(key: String)
}

/**
 * Something deleted on this device, so that WebDAV sync doesn't bring it
 * back from another device: [kind] "history" (a gallery's history entry;
 * [key] "*" for clearing all), "favorite" (a local favorite) or "artist".
 */
@Serializable
@Entity(tableName = "sync_tombstones", primaryKeys = ["kind", "key"])
data class Tombstone(val kind: String, val key: String, val deletedAt: Long) {
    companion object {
        const val HISTORY = "history"
        const val FAVORITE = "favorite"
        const val ARTIST = "artist"
        const val ALL = "*"
    }
}

@Dao
interface TombstoneDao {
    @Query("SELECT * FROM sync_tombstones")
    suspend fun all(): List<Tombstone>

    @Upsert
    suspend fun upsert(records: List<Tombstone>)

    @Query("DELETE FROM sync_tombstones WHERE deletedAt < :before")
    suspend fun prune(before: Long)
}

@Database(
    entities = [HistoryRecord::class, SearchHistoryRecord::class, FavoriteRecord::class, Tombstone::class, FavoriteArtist::class],
    version = 6,
    autoMigrations = [AutoMigration(from = 1, to = 2), AutoMigration(from = 2, to = 3), AutoMigration(from = 3, to = 4),
        AutoMigration(from = 4, to = 5), AutoMigration(from = 5, to = 6)],
)
@ConstructedBy(AenhtDatabaseConstructor::class)
abstract class AenhtDatabase : RoomDatabase() {
    abstract fun history(): HistoryDao
    abstract fun searchHistory(): SearchHistoryDao
    abstract fun favorites(): FavoriteDao
    abstract fun tombstones(): TombstoneDao
    abstract fun artists(): FavoriteArtistDao

    companion object {
        const val FILE_NAME = "aenht.db"
    }
}

// Room generates the actual implementations.
@Suppress("KotlinNoActualForExpect")
expect object AenhtDatabaseConstructor : RoomDatabaseConstructor<AenhtDatabase> {
    override fun initialize(): AenhtDatabase
}

/** Finishes a platform builder with that platform's SQLite driver and the I/O dispatcher. */
internal fun RoomDatabase.Builder<AenhtDatabase>.buildAenht(driver: SQLiteDriver): AenhtDatabase =
    setDriver(driver)
        .setQueryCoroutineContext(Dispatchers.IO)
        .build()
