package com.atlanyuey.aenht.core

import android.content.Context
import android.content.Intent
import android.content.SharedPreferences
import android.net.Uri
import android.os.Build
import android.provider.DocumentsContract
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.setValue
import androidx.lifecycle.DefaultLifecycleObserver
import androidx.lifecycle.LifecycleOwner
import androidx.lifecycle.ProcessLifecycleOwner
import com.atlanyuey.aenht.shared.sync.FolderDevice
import com.atlanyuey.aenht.shared.sync.FolderNotice
import com.atlanyuey.aenht.shared.sync.FolderNoticeKind
import com.atlanyuey.aenht.shared.sync.FolderNotices
import com.atlanyuey.aenht.shared.sync.FolderPace
import com.atlanyuey.aenht.shared.sync.FolderSync
import com.atlanyuey.aenht.shared.sync.SyncAccount
import kotlinx.coroutines.CancellationException
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.Job
import kotlinx.coroutines.delay
import kotlinx.coroutines.isActive
import kotlinx.coroutines.launch
import kotlinx.coroutines.sync.withLock
import kotlinx.coroutines.withContext

/** The files of a folder the user chose (a document tree), read and written whole. */
internal class TreeFiles(private val context: Context, private val tree: Uri) {
    data class File(val uri: Uri, val name: String, val modified: Long, val size: Long)

    private val root: Uri = DocumentsContract.buildDocumentUriUsingTree(tree, DocumentsContract.getTreeDocumentId(tree))

    fun name(): String? = context.contentResolver.query(root, arrayOf(DocumentsContract.Document.COLUMN_DISPLAY_NAME), null, null, null)
        ?.use { if (it.moveToFirst()) it.getString(0) else null }

    /** The sync files, and one named [also]. */
    fun list(also: String? = null): List<File> {
        val children = DocumentsContract.buildChildDocumentsUriUsingTree(tree, DocumentsContract.getTreeDocumentId(tree))
        val columns = arrayOf(
            DocumentsContract.Document.COLUMN_DOCUMENT_ID, DocumentsContract.Document.COLUMN_DISPLAY_NAME,
            DocumentsContract.Document.COLUMN_LAST_MODIFIED, DocumentsContract.Document.COLUMN_SIZE,
        )
        val cursor = context.contentResolver.query(children, columns, null, null, null) ?: throw java.io.IOException("The folder can't be listed")
        return cursor.use {
            buildList {
                while (it.moveToNext()) {
                    val name = it.getString(1) ?: continue
                    if (name == also || FolderSync.isSyncFile(name)) add(File(DocumentsContract.buildDocumentUriUsingTree(tree, it.getString(0)), name, it.getLong(2), it.getLong(3)))
                }
            }
        }
    }

    fun read(file: File): String? =
        runCatching { context.contentResolver.openInputStream(file.uri)?.use { it.readBytes().decodeToString() } }.getOrNull()

    fun write(existing: File?, name: String, text: String) {
        val uri = existing?.uri ?: DocumentsContract.createDocument(context.contentResolver, root, "application/octet-stream", name)
            ?: throw java.io.IOException("The file can't be made")
        val out = context.contentResolver.openOutputStream(uri, "wt") ?: throw java.io.IOException("The file can't be written")
        out.use { it.write(text.encodeToByteArray()) }
    }

    fun delete(file: File) { runCatching { DocumentsContract.deleteDocument(context.contentResolver, file.uri) } }
}

/**
 * Sync through a folder the user's devices share (see the shared
 * FolderSync). Off until a folder is chosen. The folder and what is synced
 * are kept on this device and aren't part of the settings that are exported
 * or synced.
 */
object FolderSyncService {
    private lateinit var prefs: SharedPreferences
    private lateinit var appContext: Context
    private val secrets = SecureStore("aenht.folder")
    /** Kept while the password stays the same (its key takes a moment to work out). */
    private var cipher: FolderCipher? = null
    private val engine: FolderSync by lazy { FolderSync(AppDb.get(appContext)) }

    private var tree by mutableStateOf<Uri?>(null)
    var folderName by mutableStateOf("")
        private set
    var auto by mutableStateOf(true)
        private set
    var history by mutableStateOf(true)
        private set
    var settings by mutableStateOf(false)
        private set
    /** Only with a password. */
    var accounts by mutableStateOf(false)
        private set
    var hasPassword by mutableStateOf(false)
        private set
    var lastSync by mutableStateOf<Long?>(null)
        private set
    var syncing by mutableStateOf(false)
        private set
    var error by mutableStateOf<String?>(null)
        private set
    /** The other devices found in the folder; null until it was read. */
    var devices by mutableStateOf<List<FolderDevice>?>(null)
        private set

    /** Whether the app shows how the sync goes when it opens. */
    var showsNotice by mutableStateOf(true)
        private set
    /** What it shows now. */
    var notice by mutableStateOf<FolderNotice?>(null)
        private set
    private val notices = FolderNotices()
    private var noticeEnd: Job? = null

    private var job: Job? = null
    private var watcher: Job? = null
    /** The other devices' files as they were at the last sync. */
    private var seen: Set<Triple<String, Long, Long>>? = null
    private val pace = FolderPace()
    /** In the background: only this device's own file is written. */
    @Volatile private var away = false

    val isConfigured: Boolean get() = tree != null

    fun init(context: Context) {
        appContext = context.applicationContext
        prefs = context.getSharedPreferences("folder_sync", Context.MODE_PRIVATE)
        tree = prefs.getString("tree", null)?.let(Uri::parse)
        folderName = prefs.getString("name", "") ?: ""
        auto = prefs.getBoolean("auto", true)
        history = prefs.getBoolean("history", true)
        settings = prefs.getBoolean("settings", false)
        showsNotice = prefs.getBoolean("notice", true)
        secrets.init(context, "folder_keys")
        hasPassword = prefs.getBoolean("hasPassword", false)
        accounts = hasPassword && prefs.getBoolean("accounts", false)
        lastSync = prefs.getLong("lastSync", 0L).takeIf { it > 0 }
        ProcessLifecycleOwner.get().lifecycle.addObserver(object : DefaultLifecycleObserver {
            override fun onStart(owner: LifecycleOwner) {
                away = false
                if (auto && isConfigured) show(notices.opened(System.currentTimeMillis()))
                watch()
            }
            override fun onStop(owner: LifecycleOwner) {
                watcher?.cancel()
                away = true
                hideNotice()
                if (auto) syncAgain()
            }
        })
    }

    /** This device's own random id, for the name of its file. */
    private val device: String
        get() = prefs.getString("device", null) ?: java.util.UUID.randomUUID().toString().replace("-", "").take(12)
            .also { prefs.edit().putString("device", it).apply() }

    /** Uses [uri], a folder picked in the system's picker, and syncs. */
    fun choose(uri: Uri) {
        val flags = Intent.FLAG_GRANT_READ_URI_PERMISSION or Intent.FLAG_GRANT_WRITE_URI_PERMISSION
        val before = tree
        val kept = runCatching { appContext.contentResolver.takePersistableUriPermission(uri, flags) }
        if (kept.isFailure) { error = unreachable(); return }
        if (before != null && before != uri) release(before)
        tree = uri
        folderName = runCatching { TreeFiles(appContext, uri).name() }.getOrNull() ?: uri.lastPathSegment.orEmpty().substringAfterLast(':')
        devices = null; seen = null; error = null; lastSync = null
        prefs.edit().putString("tree", uri.toString()).putString("name", folderName).remove("lastSync").apply()
        syncAgain()
        watch()
    }

    /** The files are encrypted with [value] from now on (empty: without a password). */
    fun changePassword(value: String) {
        val text = value.trim()
        if (!secrets.putAll(mapOf("password" to text))) return
        hasPassword = text.isNotEmpty()
        if (!hasPassword) accounts = false
        prefs.edit().putBoolean("hasPassword", hasPassword).putBoolean("accounts", accounts).apply()
        cipher = null
        syncAgain()
    }

    /** Never one without the password when there should be one. */
    private fun currentCipher(): FolderCipher = cipher ?: run {
        val password = secrets["password"]
        if (hasPassword && password == null) throw java.io.IOException("The password can't be read")
        FolderCipher(password.takeIf { hasPassword }).also { cipher = it }
    }

    private fun release(uri: Uri) {
        val flags = Intent.FLAG_GRANT_READ_URI_PERMISSION or Intent.FLAG_GRANT_WRITE_URI_PERMISSION
        runCatching { appContext.contentResolver.releasePersistableUriPermission(uri, flags) }
    }

    /** Stops using the folder (the files in it stay). */
    fun stop() {
        job?.cancel(); watcher?.cancel()
        notices.closed(); hideNotice()
        tree?.let(::release)
        tree = null; folderName = ""; lastSync = null; error = null; devices = null; seen = null
        secrets["password"] = null; hasPassword = false; accounts = false; cipher = null
        prefs.edit().remove("accounts").remove("tree").remove("name").remove("lastSync").remove("hasPassword").apply()
    }

    fun changeAuto(value: Boolean) { auto = value; prefs.edit().putBoolean("auto", value).apply(); watch() }
    fun changeHistory(value: Boolean) { history = value; prefs.edit().putBoolean("history", value).apply(); syncAgain() }
    fun changeSettings(value: Boolean) { settings = value; prefs.edit().putBoolean("settings", value).apply(); syncAgain() }

    fun changeAccounts(value: Boolean) {
        accounts = value && hasPassword
        if (accounts) AccountBook.allowRemoved()
        prefs.edit().putBoolean("accounts", accounts).apply()
        syncAgain()
    }

    fun changeShowsNotice(value: Boolean) {
        showsNotice = value
        prefs.edit().putBoolean("notice", value).apply()
        if (!value) hideNotice()
    }

    private fun hideNotice() { noticeEnd?.cancel(); notice = null }

    /** Shows [next] for a moment (a sync going on: until it ends). */
    internal fun show(next: FolderNotice?) {
        if (next == null || !showsNotice || away) return
        noticeEnd?.cancel()
        notice = next
        noticeEnd = AppScope.launch {
            delay(when (next.kind) { FolderNoticeKind.SYNCING -> 75_000L; FolderNoticeKind.SYNCED -> 2_500L; else -> 5_000L })
            notice = null
        }
    }

    private fun unreachable() = L10n.string("The folder can't be opened. Choose it again.")

    /** Something changed: a sync that runs already is followed by another. */
    private fun syncAgain() {
        if (tree == null) return
        val running = job?.takeIf { it.isActive }
        if (running == null) syncNow() else AppScope.launch { running.join(); syncNow() }
    }

    fun syncNow(): Job? {
        val tree = tree ?: return null
        if (job?.isActive == true) return job
        job = AppScope.launch {
            syncing = true
            try { SyncLock.withLock { sync(TreeFiles(appContext, tree), ownOnly = away) } }
            catch (e: CancellationException) { throw e }
            catch (e: Exception) {
                com.atlanyuey.aenht.shared.app.Diagnostics.log("folder", e.javaClass.simpleName)
                pace.failed(System.currentTimeMillis())
                error = unreachable()
                if (!away) show(notices.finished(emptyList(), unread = false, failed = true, now = System.currentTimeMillis()))
            } finally { syncing = false }
        }
        return job
    }

    /** Changes when something that is synced changes on this device. */
    private fun localState(): String {
        val artists = ArtistStore.artists
        val reading = if (history) "${HistoryStore.entries.size}|${HistoryStore.entries.maxOfOrNull { it.lastRead }}|${artists.size}|${artists.maxOfOrNull { it.addedAt }}" else ""
        return reading + (if (settings) "|${AppSettings.changedAt}" else "") + if (accounts) "|${AccountBook.accounts.hashCode()}" else ""
    }

    /** With [ownOnly], puts what is new here in the folder without waiting for the other devices' files. */
    private suspend fun sync(files: TreeFiles, ownOnly: Boolean) {
        if (ownOnly && !pace.isUnsaved(localState())) return
        val local = localState()
        val withAccounts = accounts && hasPassword
        HistoryStore.flush()
        val cipher = currentCipher()
        val name = FolderSync.fileName(device)
        val old = FolderSync.oldFileName(device)
        val listed = withContext(Dispatchers.IO) { files.list(also = old) }
        val own = listed.filter { it.name == name }
        val (ownText, texts) = withContext(Dispatchers.IO) {
            own.firstOrNull()?.let(files::read)?.let(cipher::open) to listed.filter { !ownOnly && it.name != name && it.name != old }.map { it to files.read(it) }
        }
        val (opened, locked) = withContext(Dispatchers.IO) {
            texts.mapNotNull { it.second }.let { all -> all.mapNotNull(cipher::open) to all.count(cipher::isLocked) }
        }
        val result = engine.sync(
            ownText, opened, Build.MODEL ?: "Android",
            history, if (settings) AppSettings.toJson() else null, AppSettings.changedAt,
            if (withAccounts) AccountBook.accounts.map { SyncAccount(it.id, it.site, it.name, it.avatar, it.values) } else null,
        )
        if (result.historyChanged > 0) HistoryStore.reloadFromDatabase()
        result.settings?.let { runCatching { AppSettings.applyJson(it, changedAt = result.settingsChangedAt) } }
        if (withAccounts && accounts) AccountBook.receive(result.accounts.map { SavedAccount(it.id, it.site, it.name, it.avatar, it.values) })
        result.content?.let { withContext(Dispatchers.IO) { files.write(own.firstOrNull(), name, cipher.seal(it)) } }
        pace.done(local)
        val now = System.currentTimeMillis()
        lastSync = now
        prefs.edit().putLong("lastSync", now).apply()
        if (ownOnly) return
        devices = result.devices
        listed.filter { it.name == old }.forEach { withContext(Dispatchers.IO) { files.delete(it) } }
        seen = signature(texts.filter { it.second != null }.map { it.first })
        if (texts.any { it.second == null }) pace.failed(System.currentTimeMillis())
        error = when {
            locked > 0 -> L10n.string("Another device uses a different password for this folder. Set the same password on each device.")
            result.newerFiles > 0 -> L10n.string("Another device uses a newer version of AENHT. Update the app to sync with it.")
            else -> null
        }
        show(notices.finished(result.devices, unread = texts.any { it.second == null }, failed = error != null, now = System.currentTimeMillis()))
    }

    private fun signature(files: List<TreeFiles.File>) = files.map { Triple(it.name, it.modified, it.size) }.toSet()

    /** While the app is open: syncs at once, then whenever another device's file or something here changes. */
    private fun watch() {
        watcher?.cancel()
        val tree = tree ?: return
        if (!auto) return
        pace.opened()
        watcher = AppScope.launch {
            syncNow()?.join()
            while (isActive) {
                delay(FolderPace.LOOK_SECONDS * 1000L)
                val name = FolderSync.fileName(device)
                val now = withContext(Dispatchers.IO) {
                    runCatching { signature(TreeFiles(appContext, tree).list().filter { it.name != name }) }.getOrNull()
                }
                if (pace.isDue(localState(), now != null && now != seen, System.currentTimeMillis())) syncNow()?.join()
            }
        }
    }
}
