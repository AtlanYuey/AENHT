package com.atlanyuey.aenht.shared

import com.atlanyuey.aenht.shared.sync.FolderDevice
import com.atlanyuey.aenht.shared.sync.FolderNotice
import com.atlanyuey.aenht.shared.sync.FolderNoticeKind.FAILED
import com.atlanyuey.aenht.shared.sync.FolderNoticeKind.SYNCED
import com.atlanyuey.aenht.shared.sync.FolderNoticeKind.SYNCING
import com.atlanyuey.aenht.shared.sync.FolderNoticeKind.WAITING
import com.atlanyuey.aenht.shared.sync.FolderNotices
import kotlin.test.Test
import kotlin.test.assertEquals
import kotlin.test.assertNull

class FolderNoticesTest {
    private val notices = FolderNotices()
    private fun open() = notices.opened(0)
    private fun ended(second: Int, iPad: Long? = null, unread: Boolean = false, failed: Boolean = false) =
        notices.finished(listOfNotNull(iPad?.let { FolderDevice("iPad", it) }), unread, failed, second * 1000L)

    @Test fun openingShowsTheSyncAndItsEnd() {
        assertEquals(SYNCING, open().kind)
        assertEquals(FolderNotice(SYNCED, "iPad", 5), ended(2, iPad = 5))
    }

    @Test fun aloneInTheFolderIsSyncedToo() {
        open()
        assertEquals(FolderNotice(SYNCED), ended(1))
    }

    @Test fun onlyNewsRightAfterOpeningShowsAgain() {
        open(); ended(2, iPad = 5)
        assertNull(ended(12, iPad = 5))
        assertEquals(FolderNotice(SYNCED, "iPad", 9), ended(22, iPad = 9))
        assertNull(ended(300, iPad = 20), "reading on both devices stays quiet")
    }

    @Test fun aFailureShowsOnceAndSoDoesItsEnd() {
        open()
        assertEquals(FAILED, ended(2, failed = true)?.kind)
        assertNull(ended(20, failed = true))
        assertEquals(SYNCED, ended(200, iPad = 5)?.kind)
        assertEquals(FAILED, ended(400, failed = true)?.kind)
    }

    @Test fun aFileStillOnItsWayIsWaitedForThenSaid() {
        open()
        assertNull(ended(5, unread = true))
        assertEquals(WAITING, ended(35, unread = true)?.kind)
        assertNull(ended(50, unread = true))
        assertEquals(SYNCED, ended(90, iPad = 5)?.kind)
        assertNull(ended(200, unread = true), "later it is just a sync that comes again")
    }

    @Test fun nothingBeforeOpeningOrAfterClosing() {
        assertNull(ended(1, iPad = 5)); assertNull(ended(1, failed = true))
        open(); notices.closed()
        assertNull(ended(2, iPad = 5))
    }
}
