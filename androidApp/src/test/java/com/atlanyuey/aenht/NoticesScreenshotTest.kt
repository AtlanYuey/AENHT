package com.atlanyuey.aenht

import android.content.Context
import androidx.compose.foundation.background
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.padding
import androidx.compose.runtime.CompositionLocalProvider
import androidx.compose.runtime.mutableStateOf
import androidx.compose.ui.Modifier
import androidx.compose.ui.test.assertCountEquals
import androidx.compose.ui.test.assertIsDisplayed
import androidx.compose.ui.test.junit4.createComposeRule
import androidx.compose.ui.test.onAllNodesWithText
import androidx.compose.ui.test.onNodeWithText
import androidx.compose.ui.test.onRoot
import androidx.compose.ui.unit.dp
import androidx.test.core.app.ApplicationProvider
import coil3.ImageLoader
import coil3.SingletonImageLoader
import com.atlanyuey.aenht.core.AppSettings
import com.atlanyuey.aenht.core.DownloadPage
import com.atlanyuey.aenht.core.DownloadRecord
import com.atlanyuey.aenht.core.Downloads
import com.atlanyuey.aenht.core.GalleryListStyle
import com.atlanyuey.aenht.core.LibraryStyle
import com.atlanyuey.aenht.core.Net
import com.atlanyuey.aenht.screens.DownloadsScreen
import com.atlanyuey.aenht.shared.eh.EhCategory
import com.atlanyuey.aenht.shared.site.GalleryKey
import com.atlanyuey.aenht.shared.site.GalleryLink
import com.atlanyuey.aenht.shared.site.GallerySummary
import com.atlanyuey.aenht.shared.site.Site
import com.atlanyuey.aenht.ui.RootView
import com.atlanyuey.aenht.ui.Tabs
import com.atlanyuey.aenht.ui.components.GalleryCard
import com.atlanyuey.aenht.ui.components.GalleryRow
import com.atlanyuey.aenht.ui.components.LocalNavigator
import com.atlanyuey.aenht.ui.components.LocalOverlays
import com.atlanyuey.aenht.ui.components.Navigator
import com.atlanyuey.aenht.ui.components.OverlayController
import com.atlanyuey.aenht.ui.theme.AppTheme
import com.github.takahirom.roborazzi.captureRoboImage
import org.junit.After
import org.junit.Before
import org.junit.Rule
import org.junit.Test
import org.junit.runner.RunWith
import org.robolectric.RobolectricTestRunner
import org.robolectric.annotation.Config
import org.robolectric.annotation.GraphicsMode

/** What the downloads wait for, newer versions, and the notes of favorites, as they show. */
@RunWith(RobolectricTestRunner::class)
@GraphicsMode(GraphicsMode.Mode.NATIVE)
@Config(sdk = [36], qualifiers = "w393dp-h852dp-xxhdpi")
class NoticesScreenshotTest {
    @get:Rule
    val compose = createComposeRule()

    @Before
    fun setUp() {
        if (Net.interceptors.isEmpty()) Net.interceptors.add(FakeApi)
        val context = ApplicationProvider.getApplicationContext<Context>()
        SingletonImageLoader.setUnsafe(ImageLoader.Builder(context).components { add(FakeImages) }.build())
        AppSettings.ehentaiEnabled = true
        AppSettings.nhentaiEnabled = true
        AppSettings.favoriteNotes = true
    }

    @After
    fun tearDown() {
        Downloads.records.clear()
        AppSettings.libraryStyle = LibraryStyle.Cards
        AppSettings.favoriteNotes = true
    }

    private fun record(id: Int, title: String, state: String, done: Int, newest: String? = null, error: String? = null) = DownloadRecord(
        id = id, mediaId = "", title = title, thumbnail = "galleries/$id/thumb.jpg", thumbWidth = 350, thumbHeight = 500,
        pages = (1..20).map { DownloadPage(it, "https://e-hentai.org/s/aaaaaaaa$it/$id-$it", "%04d.img".format(it), 1280, 1800) },
        completed = done, state = state, added = 0, site = Site.EHENTAI.key, token = "aaaaaaaaaa", pageCount = 20,
        category = "Manga", language = "chinese", errorKind = error, newest = newest,
    )

    private fun downloads(style: LibraryStyle, name: String) {
        Downloads.records.clear()
        Downloads.records.add(record(4001, "[Sample] A Gallery with a Newer Version", DownloadRecord.FINISHED, 20, newest = "eh:4101:bbbbbbbbbb"))
        Downloads.records.add(record(4002, "[Sample] Waits for the Image Limit", DownloadRecord.PAUSED, 7, error = DownloadRecord.EH_LIMIT))
        Downloads.records.add(record(4003, "[Sample] Finished", DownloadRecord.FINISHED, 20))
        AppSettings.libraryStyle = style
        val tabs = Tabs().also { it.more.push(DownloadsScreen()) }
        compose.setContent { AppTheme { RootView(mutableStateOf<GalleryLink?>(null), tabs, 3, OverlayController()) } }
        compose.waitForIdle()
        Thread.sleep(300)
        compose.mainClock.advanceTimeBy(1500)
        compose.waitForIdle()
        compose.onRoot().captureRoboImage("build/screens/$name.png")
        compose.onNodeWithText("Resume All").assertIsDisplayed()
        compose.onNodeWithText("Update All").assertIsDisplayed()
    }

    @Test fun downloadNoticesCards() = downloads(LibraryStyle.Cards, "33_downloads_notices")

    @Test fun downloadNoticesList() = downloads(LibraryStyle.List, "34_downloads_notices_list")

    private fun favorite(id: Long, note: String?) = GallerySummary(
        key = GalleryKey(Site.EHENTAI, id, "aaaaaaaaaa"), title = "[Sample] Gallery $id", thumbnail = "galleries/$id/thumb.jpg",
        thumbWidth = 350, thumbHeight = 500, pages = 24, languageBadge = "ZH", category = EhCategory.MANGA, rating = 4.5, note = note,
    )

    @Test fun favoriteNotes() {
        val on = mutableStateOf(true)
        compose.setContent {
            AppTheme {
                CompositionLocalProvider(
                    LocalNavigator provides Navigator(DownloadsScreen()), LocalOverlays provides OverlayController(),
                ) { Column(
                    Modifier.fillMaxSize().background(AppTheme.colors.background).padding(12.dp),
                    verticalArrangement = Arrangement.spacedBy(12.dp),
                ) {
                    on.value
                    for (style in listOf(GalleryListStyle.Grid, GalleryListStyle.Compact)) {
                        Row(horizontalArrangement = Arrangement.spacedBy(12.dp)) {
                            GalleryCard(favorite(1, "Read again, volume two is the best"), style, Modifier.weight(1f))
                            GalleryCard(favorite(2, null), style, Modifier.weight(1f))
                        }
                    }
                    GalleryRow(favorite(3, "A longer note that goes on and on, over more than one line of the row, until it is cut off at its end"))
                } }
            }
        }
        compose.waitForIdle()
        Thread.sleep(300)
        compose.mainClock.advanceTimeBy(1000)
        compose.waitForIdle()
        compose.onRoot().captureRoboImage("build/screens/35a_favorite_notes.png")
        compose.onAllNodesWithText("Read again, volume two is the best").assertCountEquals(2)
        AppSettings.favoriteNotes = false
        compose.waitForIdle()
        compose.onAllNodesWithText("Read again, volume two is the best").assertCountEquals(0)
    }
}
