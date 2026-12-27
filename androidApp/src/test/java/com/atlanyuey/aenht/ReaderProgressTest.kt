package com.atlanyuey.aenht

import androidx.compose.runtime.mutableStateOf
import androidx.compose.ui.test.junit4.createComposeRule
import androidx.test.core.app.ApplicationProvider
import coil3.ImageLoader
import coil3.SingletonImageLoader
import com.atlanyuey.aenht.core.GalleryItem
import com.atlanyuey.aenht.core.HistoryStore
import com.atlanyuey.aenht.core.Net
import com.atlanyuey.aenht.screens.ReaderPage
import com.atlanyuey.aenht.screens.ReaderScreen
import com.atlanyuey.aenht.screens.ReaderSource
import com.atlanyuey.aenht.shared.site.GalleryLink
import com.atlanyuey.aenht.shared.site.GallerySummary
import com.atlanyuey.aenht.ui.RootView
import com.atlanyuey.aenht.ui.Tabs
import com.atlanyuey.aenht.ui.theme.AppTheme
import org.junit.Assert.assertEquals
import org.junit.Rule
import org.junit.Test
import org.junit.runner.RunWith
import org.robolectric.RobolectricTestRunner
import org.robolectric.annotation.Config
import org.robolectric.annotation.GraphicsMode

/** What counts as reading: a page turned, not the reader (or the gallery) just opened. */
@RunWith(RobolectricTestRunner::class)
@GraphicsMode(GraphicsMode.Mode.NATIVE)
@Config(sdk = [36], qualifiers = "w393dp-h852dp-xxhdpi")
class ReaderProgressTest {
    @get:Rule val compose = createComposeRule()

    private val key = com.atlanyuey.aenht.shared.site.GalleryKey.nh(730001)
    private val summary = GallerySummary.from(GalleryItem(730001, numPages = 12))

    private fun open(start: Int): ReaderScreen {
        if (Net.interceptors.isEmpty()) Net.interceptors.add(FakeApi)
        SingletonImageLoader.setUnsafe(ImageLoader.Builder(ApplicationProvider.getApplicationContext()).components { add(FakeImages) }.build())
        val reader = ReaderScreen(ReaderSource(
            730001, "Sample Gallery", (0 until 12).map { ReaderPage(it, "https://i.nhentai.net/galleries/9/${it + 1}.jpg", 0.7f) },
            "https://nhentai.net/g/730001/", summary,
        ), start)
        val tabs = Tabs().also { it.home.push(reader) }
        compose.setContent { AppTheme { RootView(mutableStateOf<GalleryLink?>(null), tabs, 0) } }
        settle()
        return reader
    }

    private fun settle() {
        compose.waitForIdle()
        compose.mainClock.advanceTimeBy(1500)
        compose.waitForIdle()
    }

    private fun turnTo(reader: ReaderScreen, page: Int) {
        ReaderScreen::class.java.getDeclaredMethod("jumpToPage", Int::class.java).let { it.isAccessible = true; it.invoke(reader, page) }
        settle()
    }

    @Test fun openedAtItsStartAndLeftKeepsThePageReadBefore() {
        HistoryStore.record(summary, 8)
        val reader = open(0)
        assertEquals(8, HistoryStore.lastReadPage(key))
        turnTo(reader, 3)
        assertEquals("a page turned counts", 3, HistoryStore.lastReadPage(key))
        turnTo(reader, 0)
        assertEquals("and turning back to the start too", 0, HistoryStore.lastReadPage(key))
    }

    @Test fun openedAtAnotherPageCounts() {
        HistoryStore.record(summary, 8)
        open(5)
        assertEquals(5, HistoryStore.lastReadPage(key))
    }
}
