package com.atlanyuey.aenht.shared

import com.atlanyuey.aenht.shared.db.AenhtDatabase
import com.atlanyuey.aenht.shared.db.HistoryRecord
import com.atlanyuey.aenht.shared.db.HistoryRepository
import com.atlanyuey.aenht.shared.db.openInMemoryDatabase
import com.atlanyuey.aenht.shared.site.GalleryKey
import com.atlanyuey.aenht.shared.sync.FolderSync
import com.atlanyuey.aenht.shared.sync.FolderSyncResult
import com.atlanyuey.aenht.shared.sync.SyncAccount
import kotlinx.coroutines.test.runTest
import kotlin.test.Test
import kotlin.test.assertEquals
import kotlin.test.assertFalse
import kotlin.test.assertNotNull
import kotlin.test.assertNull
import kotlin.test.assertTrue

class FolderSyncTest {
    private var clock = 1_000_000L
    private val folder = sortedMapOf<String, String>()

    private inner class Device(val name: String, val db: AenhtDatabase = openInMemoryDatabase()) {
        val sync = FolderSync(db) { clock }
        val history = HistoryRepository(db) { ++clock }
        var settings: String? = null
        var changedAt = 0L
        var accounts: List<SyncAccount>? = null

        suspend fun run(withHistory: Boolean = true): FolderSyncResult {
            val file = FolderSync.fileName(name)
            val result = sync.sync(folder[file], folder.filterKeys { it != file }.values.toList(), name, withHistory, settings, changedAt, accounts)
            result.content?.let { folder[file] = it }
            return result
        }

        suspend fun page(key: GalleryKey) = history.all().firstOrNull { it.galleryKey == key }?.lastPage
    }

    private val g1 = GalleryKey.nh(1)
    private val g2 = GalleryKey.nh(2)

    @Test fun progressMovesBetweenDevicesAndEachWritesOnlyItsOwnFile() = runTest {
        val a = Device("A"); val b = Device("B")
        a.history.record(g1, "one", page = 80)
        a.run()
        assertEquals(1, b.run().historyChanged)
        assertEquals(80, b.page(g1))
        b.history.record(g1, "one", page = 90)
        b.run(); a.run()
        assertEquals(90, a.page(g1))
        assertEquals(setOf(FolderSync.fileName("A"), FolderSync.fileName("B")), folder.keys.toSet())
        assertEquals(listOf("B"), a.run().devices.map { it.name })
    }

    /** Issue #13: a gallery only opened on the other device kept its page 0 over the page read. */
    @Test fun openingAGalleryDoesNotTakeThePageReadElsewhere() = runTest {
        val a = Device("A"); val b = Device("B")
        a.history.record(g1, "one", page = 80)
        b.history.record(g1, "one")
        a.run(); b.run(); a.run()
        assertEquals(80, a.page(g1)); assertEquals(80, b.page(g1))
        // Opened again later (not read): still there. Read from the start again: that counts.
        b.history.record(g1, "one"); b.run(); a.run()
        assertEquals(80, a.page(g1))
        b.history.record(g1, "one", page = 0); b.run(); a.run()
        assertEquals(0, a.page(g1))
    }

    @Test fun recordsFromBeforeTheirPageHadATimeKeepIt() {
        fun record(page: Int, readAt: Long) = HistoryRecord("nh:1", "nh", 1, null, "", "one", null, 0, 0, 100, page, readAt)
        val read = record(57, 10); val opened = record(0, 20)
        assertEquals(57 to 20L, opened.mergedWith(read).let { it.lastPage to it.readAt })
        assertEquals(opened.mergedWith(read), read.mergedWith(opened))
    }

    @Test fun deletionsTravelInAnyOrder() = runTest {
        val a = Device("A"); val b = Device("B"); val c = Device("C")
        a.history.record(g1, "one", page = 3); a.history.record(g2, "two", page = 4)
        a.run(); b.run(); c.run()
        b.history.delete(g1); b.run()
        // C's file still holds g1 and A reads both files: the deletion wins.
        a.run(); c.run(); a.run()
        assertNull(a.page(g1)); assertNull(c.page(g1)); assertEquals(4, a.page(g2))
        c.history.clear(); c.run(); a.run(); b.run()
        assertTrue(a.history.all().isEmpty() && b.history.all().isEmpty())
    }

    @Test fun anUnchangedFileIsNotWrittenAgain() = runTest {
        val a = Device("A")
        a.history.record(g1, "one", page = 3)
        assertNotNull(a.run().content)
        clock += 60_000
        assertNull(a.run().content)
        clock += 8 * 86_400_000L
        assertNotNull(a.run().content)
    }

    @Test fun aFileStillArrivingIsPassedOverAndReadNextTime() = runTest {
        val a = Device("A"); val b = Device("B")
        a.history.record(g1, "one", page = 5); a.run()
        val whole = folder.getValue(FolderSync.fileName("A"))
        folder[FolderSync.fileName("A")] = whole.take(whole.length / 2)
        assertEquals(0, b.run().historyChanged)
        folder[FolderSync.fileName("A")] = whole
        b.run()
        assertEquals(5, b.page(g1))
    }

    @Test fun aNewerVersionsFileIsLeftAlone() = runTest {
        val a = Device("A"); val b = Device("B")
        a.history.record(g1, "one", page = 5); a.run()
        folder[FolderSync.fileName("Z")] = """{"version":99,"history":"something else"}"""
        folder[FolderSync.fileName("Y")] = """{"version":99,"device":"Y"}"""
        val result = b.run()
        assertEquals(1, result.newerFiles); assertEquals(5, b.page(g1))
    }

    @Test fun aLongUnusedDeviceDoesNotBringDeletionsBackButStillRestoresANewOne() = runTest {
        val a = Device("A"); val old = Device("OLD")
        old.history.record(g1, "one", page = 5); old.run(); a.run()
        a.history.delete(g1); a.run()
        clock += 200 * 86_400_000L
        a.run(); a.run()
        assertNull(a.page(g1))
        // Only the old file is left: a new device takes it.
        folder.remove(FolderSync.fileName("A"))
        val new = Device("NEW"); new.run()
        assertEquals(5, new.page(g1))
    }

    @Test fun settingsAndHistoryAreEachOptional() = runTest {
        val a = Device("A"); val b = Device("B")
        a.settings = """{"theme":"dark"}"""; a.changedAt = 10
        a.history.record(g1, "one", page = 5)
        a.run()
        // Not synced here: nothing taken, nothing given.
        assertNull(b.run().settings)
        assertFalse(folder.getValue(FolderSync.fileName("B")).contains("theme"))
        b.settings = """{"theme":"light"}"""; b.changedAt = 5
        val taken = b.run()
        assertEquals("""{"theme":"dark"}""", taken.settings); assertEquals(10, taken.settingsChangedAt)

        val c = Device("C")
        c.history.record(g2, "two", page = 9)
        c.run(withHistory = false)
        assertNull(c.page(g1))
        assertFalse(folder.getValue(FolderSync.fileName("C")).contains("two"))
    }

    @Test fun fileNames() {
        assertTrue(FolderSync.isSyncFile(FolderSync.fileName("abc")))
        assertTrue(FolderSync.isSyncFile("sync-abc 2.bin"))
        assertFalse(FolderSync.isSyncFile("AENHT Settings.json"))
    }

    @Test fun accountsReachOnlyDevicesThatSyncThem() = runTest {
        val a = Device("A"); val b = Device("B"); val c = Device("C")
        val eh = SyncAccount("eh:1", "eh", "ID 1", null, mapOf("member" to "1", "hash" to "h"))
        val key = SyncAccount("nh:2", "nh", "two", null, mapOf("access" to "key:abc"))
        val login = SyncAccount("nh:3", "nh", "three", null, mapOf("access" to "token", "refresh" to "r"))
        a.accounts = listOf(login, key, eh); b.accounts = emptyList()
        a.run()
        assertEquals(listOf(eh, key), b.run().accounts)
        assertFalse(folder.getValue(FolderSync.fileName("A")).contains("refresh"), "a login renewed by one device stays on it")
        assertTrue(c.run().accounts.isEmpty())

        // One it has already isn't brought again, and one forgotten elsewhere stays here.
        b.accounts = listOf(eh); a.accounts = emptyList()
        b.run(); assertEquals(listOf(eh), a.run().accounts)
        assertTrue(b.run().accounts.isEmpty())

        // Turned off: they leave this device's file.
        b.accounts = null
        b.run()
        assertFalse(folder.getValue(FolderSync.fileName("B")).contains("hash"))
    }
}
