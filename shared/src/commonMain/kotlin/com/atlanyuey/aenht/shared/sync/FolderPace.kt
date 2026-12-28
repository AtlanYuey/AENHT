package com.atlanyuey.aenht.shared.sync

/**
 * When the folder is synced while the app is open. The apps look every
 * [LOOK_SECONDS]: another device's change is taken at once, this device's
 * own when nothing new was read since the last look, so the file isn't
 * written at every page, and at the latest after a minute.
 */
class FolderPace {
    private var synced: String? = null
    private var waiting: String? = null
    private var since = 0L
    private var retryAt = 0L

    /** [local] says how this device's data is now: it changes when the data does. */
    fun isDue(local: String, othersChanged: Boolean, now: Long): Boolean {
        val settled = local == waiting
        if (local == synced) waiting = null
        else if (!settled) {
            if (waiting == null) since = now
            waiting = local
        }
        if (now < retryAt) return false
        return othersChanged || (local != synced && (settled || now - since >= LONGEST))
    }

    /** A sync ended; [local] is from before it began. */
    fun done(local: String) { synced = local; waiting = null; retryAt = 0 }

    /** The folder, or a file in it, couldn't be read: not again at once. */
    fun failed(now: Long) { retryAt = now + LONGEST }

    companion object {
        const val LOOK_SECONDS = 10
        private const val LONGEST = 60_000L
    }
}
