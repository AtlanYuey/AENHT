package com.atlanyuey.aenht.shared.sync

enum class FolderNoticeKind {
    SYNCING,
    SYNCED,
    /** Another device's file isn't here yet. */
    WAITING,
    FAILED,
}

/** What the app shows about the sync folder; [device] is the other device heard from last, and when. */
data class FolderNotice(val kind: FolderNoticeKind, val device: String? = null, val updatedAt: Long = 0)

/**
 * When the sync folder is worth a notice: from the app's opening until its
 * first sync ends, when more arrives from another device right after, and
 * when syncing stops working or works again. Not at each sync while reading.
 */
class FolderNotices {
    private var openedAt: Long? = null
    private var shown = FolderNoticeKind.SYNCED
    private var newest = 0L

    fun opened(now: Long): FolderNotice {
        openedAt = now
        newest = 0
        shown = FolderNoticeKind.SYNCING
        return FolderNotice(shown)
    }

    /** Nothing more is shown until the app is opened again. */
    fun closed() { openedAt = null }

    /** A sync ended: what to show now, null to leave what shows. [unread]: a file couldn't be read yet. */
    fun finished(devices: List<FolderDevice>, unread: Boolean, failed: Boolean, now: Long): FolderNotice? {
        val opened = openedAt ?: return null
        if (failed) return once(FolderNoticeKind.FAILED)
        if (unread) {
            return if (shown == FolderNoticeKind.SYNCING && now - opened >= PATIENCE) once(FolderNoticeKind.WAITING) else null
        }
        val latest = devices.maxByOrNull { it.updatedAt }
        val news = latest != null && latest.updatedAt > newest && now - opened < OPENING
        if (latest != null) newest = maxOf(newest, latest.updatedAt)
        if (shown == FolderNoticeKind.SYNCED && !news) return null
        shown = FolderNoticeKind.SYNCED
        return FolderNotice(shown, latest?.name, latest?.updatedAt ?: 0)
    }

    private fun once(kind: FolderNoticeKind): FolderNotice? {
        if (shown == kind) return null
        shown = kind
        return FolderNotice(kind)
    }

    private companion object {
        const val PATIENCE = 30_000L
        const val OPENING = 70_000L
    }
}
