package com.atlanyuey.aenht.shared.sync

/**
 * When the folder is synced while the app is open. The apps look every
 * [LOOK_SECONDS]: another device's change is taken at once, this device's
 * own when nothing new was read since the last look, so the file isn't
 * written at every page, and at the latest after half a minute. In the
 * first minute after the app opens it is synced every other look: what
 * another device left can still be on its way to the folder.
 */
class FolderPace {
    private var synced: String? = null
    private var waiting: String? = null
    private var since = 0L
    private var retryAt = 0L
    private var openingLooks = 0

    /** The app opened. */
    fun opened() { openingLooks = OPENING_LOOKS; retryAt = 0 }

    /** Whether [local] has something the folder doesn't have yet. */
    fun isUnsaved(local: String): Boolean = local != synced

    /** [local] says how this device's data is now: it changes when the data does. */
    fun isDue(local: String, othersChanged: Boolean, now: Long): Boolean {
        val settled = local == waiting
        if (local == synced) waiting = null
        else if (!settled) {
            if (waiting == null) since = now
            waiting = local
        }
        val opening = openingLooks > 0 && --openingLooks % 2 == 0
        if (now < retryAt) return false
        return opening || othersChanged || (local != synced && (settled || now - since >= LONGEST))
    }

    /** A sync ended; [local] is from before it began. */
    fun done(local: String) { synced = local; waiting = null; retryAt = 0 }

    /** The folder, or a file in it, couldn't be read: not again at once. */
    fun failed(now: Long) { retryAt = now + RETRY }

    companion object {
        const val LOOK_SECONDS = 5
        private const val OPENING_LOOKS = 12
        private const val LONGEST = 30_000L
        private const val RETRY = 15_000L
    }
}
