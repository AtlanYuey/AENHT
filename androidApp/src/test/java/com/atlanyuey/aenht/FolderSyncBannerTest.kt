package com.atlanyuey.aenht

import androidx.compose.runtime.mutableStateOf
import androidx.compose.ui.test.junit4.createComposeRule
import androidx.compose.ui.test.onAllNodesWithText
import androidx.compose.ui.test.onNodeWithText
import androidx.compose.ui.test.onRoot
import com.atlanyuey.aenht.core.AppSettings
import com.atlanyuey.aenht.core.FolderSyncService
import com.atlanyuey.aenht.core.ThemeMode
import com.atlanyuey.aenht.shared.sync.FolderNotice
import com.atlanyuey.aenht.shared.sync.FolderNoticeKind
import com.atlanyuey.aenht.ui.RootView
import com.atlanyuey.aenht.ui.Tabs
import com.atlanyuey.aenht.ui.theme.AppTheme
import com.atlanyuey.aenht.shared.site.GalleryLink
import com.github.takahirom.roborazzi.captureRoboImage
import org.junit.After
import org.junit.Assert.assertNull
import org.junit.Rule
import org.junit.Test
import org.junit.runner.RunWith
import org.robolectric.RobolectricTestRunner
import org.robolectric.annotation.Config
import org.robolectric.annotation.GraphicsMode

/** The sync folder's notice at the top of the screen. */
@RunWith(RobolectricTestRunner::class)
@GraphicsMode(GraphicsMode.Mode.NATIVE)
@Config(sdk = [36], qualifiers = "w393dp-h852dp-xxhdpi")
class FolderSyncBannerTest {
    @get:Rule val compose = createComposeRule()

    @After fun reset() { FolderSyncService.changeShowsNotice(true) }

    private fun show(kind: FolderNoticeKind, device: String? = null) {
        compose.runOnUiThread { FolderSyncService.show(FolderNotice(kind, device, System.currentTimeMillis() - 180_000)) }
    }

    @Test fun showsHowTheSyncGoesAndGoesAway() {
        AppSettings.theme = ThemeMode.Light
        compose.setContent { AppTheme { RootView(mutableStateOf<GalleryLink?>(null), Tabs(), 3) } }
        compose.mainClock.autoAdvance = false
        for ((kind, text) in listOf(
            FolderNoticeKind.SYNCING to "Syncing…", FolderNoticeKind.SYNCED to "Synced · iPad",
            FolderNoticeKind.WAITING to "hasn't arrived yet", FolderNoticeKind.FAILED to "Sync failed",
        )) {
            show(kind, "iPad")
            compose.waitForIdle()
            compose.mainClock.advanceTimeBy(600)
            compose.onNodeWithText(text, substring = true).assertExists()
            compose.onRoot().captureRoboImage("build/screens/sync-${kind.name.lowercase()}.png")
        }
        compose.runOnUiThread { FolderSyncService.changeShowsNotice(false) }
        compose.waitForIdle()
        compose.mainClock.advanceTimeBy(600)
        compose.onAllNodesWithText("Sync failed", substring = true).fetchSemanticsNodes().let { assert(it.isEmpty()) }
        show(FolderNoticeKind.SYNCING)
        assertNull("off: nothing shows", FolderSyncService.notice)
    }
}
