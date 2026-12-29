package com.atlanyuey.aenht.ui.components

import android.text.format.DateUtils
import androidx.compose.animation.AnimatedVisibility
import androidx.compose.animation.fadeIn
import androidx.compose.animation.fadeOut
import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.WindowInsets
import androidx.compose.foundation.layout.asPaddingValues
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.statusBars
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.runtime.Composable
import androidx.compose.runtime.remember
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.unit.dp
import com.atlanyuey.aenht.core.FolderSyncService
import com.atlanyuey.aenht.core.tr
import com.atlanyuey.aenht.shared.sync.FolderNotice
import com.atlanyuey.aenht.shared.sync.FolderNoticeKind
import com.atlanyuey.aenht.ui.theme.AppTheme
import com.atlanyuey.aenht.ui.theme.Icons
import com.atlanyuey.aenht.ui.theme.Type

/** How the sync folder is doing, at the top of the screen for a moment. */
@Composable
fun FolderSyncBanner() {
    val notice = FolderSyncService.notice
    // What showed last stays drawn while it fades out.
    val last = remember { arrayOfNulls<FolderNotice>(1) }
    if (notice != null) last[0] = notice
    Box(
        Modifier.fillMaxSize().padding(top = WindowInsets.statusBars.asPaddingValues().calculateTopPadding() + 56.dp, start = 20.dp, end = 20.dp),
        contentAlignment = Alignment.TopCenter,
    ) {
        AnimatedVisibility(notice != null, enter = fadeIn(), exit = fadeOut()) { last[0]?.let { Notice(it) } }
    }
}

@Composable
private fun Notice(notice: FolderNotice) {
    val shape = RoundedCornerShape(18.dp)
    Row(
        Modifier
            .background(AppTheme.colors.secondaryGroupedBackground, shape)
            .border(0.5.dp, AppTheme.colors.separator, shape)
            .padding(horizontal = 14.dp, vertical = 8.dp),
        horizontalArrangement = Arrangement.spacedBy(8.dp),
        verticalAlignment = Alignment.CenterVertically,
    ) {
        when (notice.kind) {
            FolderNoticeKind.SYNCING -> ActivityIndicator(size = 16.dp)
            FolderNoticeKind.SYNCED -> AppIcon(Icons.CheckCircle, null, size = 16.dp, tint = AppTheme.colors.green)
            FolderNoticeKind.WAITING -> ActivityIndicator(size = 16.dp)
            FolderNoticeKind.FAILED -> AppIcon(Icons.Warning, null, size = 16.dp, tint = AppTheme.colors.orange)
        }
        Txt(
            when (notice.kind) {
                FolderNoticeKind.SYNCING -> tr("Syncing…")
                FolderNoticeKind.SYNCED -> tr("Synced") +
                    notice.device?.let { " · $it · ${DateUtils.getRelativeTimeSpanString(notice.updatedAt)}" }.orEmpty()
                FolderNoticeKind.WAITING -> tr("The other device's progress hasn't arrived yet.")
                FolderNoticeKind.FAILED -> tr("Sync failed. See Me › Sync Folder.")
            },
            style = Type.footnote,
        )
    }
}
