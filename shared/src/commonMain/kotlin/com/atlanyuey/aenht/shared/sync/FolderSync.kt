package com.atlanyuey.aenht.shared.sync

import com.atlanyuey.aenht.shared.app.Diagnostics
import com.atlanyuey.aenht.shared.db.AenhtDatabase
import com.atlanyuey.aenht.shared.db.Tombstone
import com.atlanyuey.aenht.shared.nh.API_KEY_PREFIX
import com.atlanyuey.aenht.shared.site.Site
import kotlinx.coroutines.sync.Mutex
import kotlinx.coroutines.sync.withLock
import kotlinx.serialization.Serializable
import kotlinx.serialization.json.Json
import kotlinx.serialization.json.JsonObject
import kotlin.coroutines.cancellation.CancellationException
import kotlin.time.Clock

/** Another device seen in the sync folder. */
data class FolderDevice(val name: String, val updatedAt: Long)

/** A saved login of a site; [values] are its credentials. */
@Serializable
data class SyncAccount(val id: String, val site: String, val name: String, val avatar: String? = null, val values: Map<String, String>) {
    /**
     * Whether it works on several devices at once: E-Hentai's cookies and
     * nhentai's API keys do. An nhentai login is renewed by one device, and
     * the others' copies stop working.
     */
    val isShareable: Boolean
        get() = if (site == Site.NHENTAI.key) values["access"]?.startsWith(API_KEY_PREFIX) == true else true
}

/** What one folder sync changed here, and what to write to the folder. */
data class FolderSyncResult(
    /** This device's file, to be written; null when the one there is still right. */
    val content: String?,
    /** Another device's settings (JSON) when they are newer: the app applies them. */
    val settings: String?,
    val settingsChangedAt: Long,
    val historyChanged: Int,
    val devices: List<FolderDevice>,
    /** Files written by a newer version of the app, left alone. */
    val newerFiles: Int,
    /** Other devices' accounts that this one doesn't have. */
    val accounts: List<SyncAccount>,
)

/**
 * Sync through a folder the devices share (iCloud Drive, a sync app…). Each
 * device writes only its own file and reads the others', so none ever
 * overwrites another's, however late the folder's changes arrive. The app
 * reads, writes and encrypts the files; this merges them.
 */
class FolderSync internal constructor(private val db: AenhtDatabase, private val now: () -> Long) {
    constructor(db: AenhtDatabase) : this(db, { Clock.System.now().toEpochMilliseconds() })

    private val lock = Mutex()
    private val json = Json { ignoreUnknownKeys = true; encodeDefaults = false }

    private fun decode(text: String): SyncFile? = runCatching { json.decodeFromString(SyncFile.serializer(), text) }.getOrNull()

    /**
     * [own] is this device's file as it is in the folder (null: none yet),
     * [others] the other devices'. One that can't be read (still arriving)
     * is passed over; the next sync reads it. [settings] is this device's
     * settings as JSON, null when they aren't synced this way; [accounts]
     * its accounts, null when they aren't (only ever with a password).
     */
    @Throws(CancellationException::class)
    suspend fun sync(
        own: String?, others: List<String>, device: String,
        history: Boolean, settings: String?, settingsChangedAt: Long, accounts: List<SyncAccount>? = null,
    ): FolderSyncResult = lock.withLock {
        val previous = own?.let(::decode)
        val read = others.mapNotNull { text -> decode(text).also { if (it == null) Diagnostics.log("folder", "a file couldn't be read") } }
        val (newer, known) = read.partition { it.version > SyncFile.VERSION }
        // A device not seen for longer than deletions are remembered would bring deleted
        // galleries back. Its history is only taken when there is nothing newer to go by.
        val since = now() - SyncMerger.TOMBSTONE_DAYS * DAY
        val fresh = known.filter { it.updatedAt >= since }
        val used = if (previous != null || fresh.isNotEmpty()) fresh else known

        var historyChanged = 0
        if (history) {
            val merger = SyncMerger(db, now)
            // Deletions first, from every device: one's old copy must not undo another's.
            val deletions = used.flatMap { it.tombstones }.filter { it.kind in KINDS }
            historyChanged += merger.merge(SyncFile(tombstones = deletions)).historyChanged
            for (file in used) historyChanged += merger.merge(SyncFile(history = file.history, artists = file.artists)).historyChanged
        }

        val mine = settings?.let { text -> runCatching { json.parseToJsonElement(text) as? JsonObject }.getOrNull() }
        val newest = if (settings == null) null else used.filter { it.settings != null }.maxByOrNull { it.settingsChangedAt }
            ?.takeIf { it.settingsChangedAt > settingsChangedAt }

        val file = SyncFile(
            device = device,
            updatedAt = now(),
            settings = newest?.settings ?: mine,
            settingsChangedAt = if (settings == null) 0 else newest?.settingsChangedAt ?: settingsChangedAt,
            history = if (history) db.history().all() else emptyList(),
            tombstones = if (history) db.tombstones().all().filter { it.kind in KINDS } else emptyList(),
            artists = if (history) db.artists().all() else emptyList(),
            accounts = accounts.orEmpty().filter { it.isShareable }.sortedBy { it.id },
        )
        // Written again when something changed, or now and then to show the device is in use.
        val same = previous != null && previous.copy(updatedAt = file.updatedAt) == file && file.updatedAt - previous.updatedAt < REFRESH_DAYS * DAY
        FolderSyncResult(
            content = if (same) null else json.encodeToString(SyncFile.serializer(), file),
            settings = newest?.settings?.toString(),
            settingsChangedAt = newest?.settingsChangedAt ?: settingsChangedAt,
            historyChanged = historyChanged,
            devices = known.map { FolderDevice(it.device, it.updatedAt) }.sortedByDescending { it.updatedAt },
            newerFiles = newer.size,
            accounts = if (accounts == null) emptyList() else {
                val mine = accounts.map { it.id }.toSet()
                fresh.sortedByDescending { it.updatedAt }.flatMap { it.accounts }.filter { it.isShareable && it.id !in mine }.distinctBy { it.id }
            },
        )
    }

    companion object {
        private const val DAY = 86_400_000L
        private const val REFRESH_DAYS = 7
        private val KINDS = setOf(Tombstone.HISTORY, Tombstone.ARTIST)

        private const val PREFIX = "sync-"
        private const val SUFFIX = ".bin"

        /** The name of a device's file; [id] is the device's own random id. */
        fun fileName(id: String): String = PREFIX + id + SUFFIX

        /** Whether [name] is a device's file (a copy a sync app made of one counts: it is only read). */
        fun isSyncFile(name: String): Boolean = name.startsWith(PREFIX) && name.endsWith(SUFFIX)

        /** The file a test build wrote for this device, readable by anyone: removed. */
        fun oldFileName(id: String): String = "AENHT-sync-$id.json"
    }
}
