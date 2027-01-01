package com.atlanyuey.aenht

import android.content.Context
import androidx.compose.foundation.lazy.LazyListState
import androidx.compose.runtime.mutableStateOf
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.semantics.SemanticsProperties
import androidx.compose.ui.semantics.getOrNull
import androidx.compose.ui.test.*
import androidx.compose.ui.test.junit4.createComposeRule
import androidx.test.core.app.ApplicationProvider
import coil3.ImageLoader
import coil3.SingletonImageLoader
import com.atlanyuey.aenht.core.*
import com.atlanyuey.aenht.screens.*
import com.atlanyuey.aenht.shared.site.GalleryKey
import com.atlanyuey.aenht.shared.site.GalleryLink
import com.atlanyuey.aenht.shared.site.GallerySummary
import com.atlanyuey.aenht.ui.RootView
import com.atlanyuey.aenht.ui.Tabs
import com.atlanyuey.aenht.ui.theme.AppTheme
import com.github.takahirom.roborazzi.captureRoboImage
import org.junit.After
import org.junit.Assert.*
import org.junit.Before
import org.junit.Rule
import org.junit.Test
import org.junit.runner.RunWith
import org.robolectric.RobolectricTestRunner
import org.robolectric.annotation.Config
import org.robolectric.annotation.GraphicsMode

/** Continuous reading sideways, a gallery's own reading settings, the clock in full screen. */
@RunWith(RobolectricTestRunner::class)
@GraphicsMode(GraphicsMode.Mode.NATIVE)
@Config(sdk = [36], qualifiers = "w393dp-h852dp-xxhdpi")
class SidewaysReadingTest {
    @get:Rule val compose = createComposeRule()
    private val context = ApplicationProvider.getApplicationContext<Context>()
    private var previous: String? = null

    @Before fun prepare() {
        ScreenshotTest().setUp()
        previous = AppSettings.toJson()
        AppSettings.superResolution = SrMode.Off
        AppSettings.autoScrollSecondsPerScreen = 5.0
        GalleryReadings.init(context)
        GalleryReadings[GalleryKey.nh(700001)] = null
        GalleryReadings[GalleryKey.nh(700002)] = null
        SingletonImageLoader.setUnsafe(ImageLoader.Builder(context).components { add(FakeImages) }.build())
    }

    @After fun restore() {
        AppSettings.readingEnded(GalleryKey.nh(700001))
        AppSettings.readingEnded(GalleryKey.nh(700002))
        previous?.let { AppSettings.applyJson(it) }
    }

    private fun screen(id: Int = 700001, start: Int = 2) = ReaderScreen(ReaderSource(
        id, "Sample Gallery", (0 until 12).map { ReaderPage(it, "https://i.nhentai.net/galleries/9/${it + 1}.jpg", 0.7f) },
        "https://nhentai.net/g/$id/", GallerySummary.from(GalleryItem(id, numPages = 12)),
    ), start)

    private fun show(reader: ReaderScreen) {
        val tabs = Tabs().also { it.home.push(reader) }
        compose.setContent { AppTheme { RootView(mutableStateOf<GalleryLink?>(null), tabs, 0) } }
        compose.waitForIdle()
        compose.mainClock.advanceTimeBy(1500)
        compose.waitForIdle()
    }

    private fun list(reader: ReaderScreen) = ReaderScreen::class.java.getDeclaredField("list").let {
        it.isAccessible = true
        it.get(reader) as LazyListState
    }

    private fun place(list: LazyListState) = list.firstVisibleItemIndex * 100_000 + list.firstVisibleItemScrollOffset

    private fun goesSideways(mode: ReadMode) {
        AppSettings.readMode = mode
        val reader = screen()
        show(reader)
        val list = list(reader)
        assertEquals("opens at the page asked for", 2, list.firstVisibleItemIndex)
        val page = list.layoutInfo.visibleItemsInfo.first().size
        assertTrue("a whole page fits on the screen: $page", page in 1..list.layoutInfo.viewportSize.width + 1)
        // A swipe towards where the next pages are not brings them.
        val before = place(list)
        compose.onRoot().performTouchInput { if (mode.isRtl) swipeRight() else swipeLeft() }
        compose.waitForIdle()
        assertTrue("the next pages come", place(list) > before)
        val there = place(list)
        compose.onRoot().performTouchInput { if (mode.isRtl) swipeLeft() else swipeRight() }
        compose.waitForIdle()
        assertTrue("and the ones before", place(list) < there)
        compose.onRoot().captureRoboImage("build/screens/reader-${mode.raw}.png")
    }

    @Test fun pagesSideBySideGoOnToTheRight() = goesSideways(ReadMode.Horizontal)

    @Test fun pagesSideBySideGoOnToTheLeft() = goesSideways(ReadMode.HorizontalRtl)

    @Test fun autoScrollFollowsTheReadingDirection() {
        AppSettings.readMode = ReadMode.HorizontalRtl
        val reader = screen(start = 0)
        show(reader)
        val list = list(reader)
        compose.mainClock.autoAdvance = false
        compose.onNodeWithContentDescription("Auto Scroll").performClick()
        compose.mainClock.advanceTimeBy(2500)
        compose.waitForIdle()
        assertTrue("it goes on by itself: ${place(list)}", place(list) > 200)
    }

    @Test fun pinchingMakesThePagesBiggerAndTheyMoveUpAndDown() {
        AppSettings.readMode = ReadMode.Horizontal
        val reader = screen()
        show(reader)
        val list = list(reader)
        val before = list.layoutInfo.visibleItemsInfo.first().size
        compose.onRoot().performTouchInput {
            pinch(center + Offset(0f, -60f), center + Offset(0f, -400f), center + Offset(0f, 60f), center + Offset(0f, 400f))
        }
        compose.waitForIdle()
        assertTrue("bigger", list.layoutInfo.visibleItemsInfo.first().size > before * 1.5)
        compose.onRoot().performTouchInput { down(center); moveBy(Offset(0f, -40f)); moveBy(Offset(0f, -300f)); up() }
        compose.waitForIdle()
        val shift = ReaderScreen::class.java.getDeclaredMethod("getStripShift").let { it.isAccessible = true; it.invoke(reader) as Float }
        assertTrue("moved up: $shift", shift < -20f)
    }

    @Test fun aGalleryKeepsItsOwnReadingSettings() {
        AppSettings.readMode = ReadMode.LeftToRight
        val own = GalleryKey.nh(700001)
        show(screen())
        compose.runOnIdle {
            AppSettings.onlyThisGallery = true
            AppSettings.readMode = ReadMode.HorizontalRtl
            AppSettings.autoCrop = true
        }
        compose.waitForIdle()
        assertEquals("horizontalRtl", GalleryReadings[own]?.readMode)
        // What's saved (and synced) is how the others are read.
        assertTrue(AppSettings.toJson().contains(Regex("\"readMode\"\\s*:\\s*\"leftToRight\"")))
        AppSettings.readingEnded(own)
        assertEquals(ReadMode.LeftToRight, AppSettings.readMode)
        assertFalse(AppSettings.autoCrop)
        // Another gallery: the usual way; this one again: its own.
        AppSettings.readingStarted(GalleryKey.nh(700002))
        assertFalse(AppSettings.onlyThisGallery)
        AppSettings.readingEnded(GalleryKey.nh(700002))
        AppSettings.readingStarted(own)
        assertEquals(ReadMode.HorizontalRtl, AppSettings.readMode)
        AppSettings.onlyThisGallery = false
        assertEquals(ReadMode.LeftToRight, AppSettings.readMode)
        assertNull(GalleryReadings[own])
    }

    @Test fun theClockShowsOnlyInFullScreenAndWhenItIsOn() {
        AppSettings.readMode = ReadMode.LeftToRight
        val reader = screen()
        fun clocks() = compose.onAllNodes(SemanticsMatcher("a time") { node ->
            node.config.getOrNull(SemanticsProperties.Text)?.any { Regex("\\d{1,2}:\\d{2}( [AP]M)?").matches(it.text.replace('\u202f', ' ')) } == true
        }).fetchSemanticsNodes().size
        show(reader)
        ReaderScreen::class.java.getDeclaredMethod("setChromeVisible", Boolean::class.java).let { it.isAccessible = true; it.invoke(reader, false) }
        compose.mainClock.advanceTimeBy(1000)
        compose.waitForIdle()
        assertEquals("off unless asked for", 0, clocks())
        compose.runOnIdle { AppSettings.readerClock = true }
        compose.mainClock.advanceTimeBy(1000)
        compose.waitForIdle()
        assertEquals(1, clocks())
        compose.onRoot().captureRoboImage("build/screens/reader-clock.png")
    }
}
