package com.atlanyuey.aenht

import android.content.Context
import android.graphics.Bitmap
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.lazy.LazyListState
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.test.*
import androidx.compose.ui.test.junit4.createComposeRule
import androidx.compose.ui.unit.DpSize
import androidx.compose.ui.unit.dp
import androidx.test.core.app.ApplicationProvider
import coil3.ImageLoader
import coil3.SingletonImageLoader
import coil3.asImage
import coil3.decode.DataSource
import coil3.intercept.Interceptor
import coil3.request.SuccessResult
import com.atlanyuey.aenht.core.*
import com.atlanyuey.aenht.screens.*
import com.atlanyuey.aenht.shared.site.GalleryLink
import com.atlanyuey.aenht.shared.site.GallerySummary
import com.atlanyuey.aenht.ui.RootView
import com.atlanyuey.aenht.ui.Tabs
import com.atlanyuey.aenht.ui.theme.AppTheme
import kotlinx.coroutines.runBlocking
import org.junit.Assert.*
import org.junit.Rule
import org.junit.Test
import org.junit.runner.RunWith
import org.robolectric.RobolectricTestRunner
import org.robolectric.annotation.Config
import org.robolectric.annotation.GraphicsMode

/** The screen gets another size (turned, split) and its old one back: the reader is where it was. */
@RunWith(RobolectricTestRunner::class)
@GraphicsMode(GraphicsMode.Mode.NATIVE)
@Config(sdk = [36], qualifiers = "w800dp-h1280dp-xhdpi")
class ReaderPlaceTest {
    @get:Rule val compose = createComposeRule()

    private var screen by mutableStateOf(Upright)

    private fun open(): Pair<ReaderScreen, LazyListState> {
        ScreenshotTest().setUp()
        AppSettings.readMode = ReadMode.Vertical
        AppSettings.superResolution = SrMode.Off
        AppSettings.autoReadPinned = true
        val picture = Bitmap.createBitmap(160, 1600, Bitmap.Config.ARGB_8888).asImage()
        SingletonImageLoader.setUnsafe(ImageLoader.Builder(ApplicationProvider.getApplicationContext<Context>()).components {
            add(Interceptor { chain -> SuccessResult(picture, chain.request, DataSource.NETWORK) })
        }.build())
        val reader = ReaderScreen(ReaderSource(
            980007, "Synthetic strip", (0 until 6).map { ReaderPage(it, "https://fixture.invalid/place-$it.png", .7f) },
            "https://nhentai.net/g/980007/", GallerySummary.from(GalleryItem(980007, numPages = 6)),
        ), 0)
        val tabs = Tabs().also { it.home.push(reader) }
        val linked = mutableStateOf<GalleryLink?>(null)
        compose.setContent {
            Box(Modifier.fillMaxSize(), contentAlignment = Alignment.TopStart) {
                Box(Modifier.size(screen)) { AppTheme { RootView(linked, tabs, 0) } }
            }
        }
        compose.waitForIdle()
        val list = ReaderScreen::class.java.getDeclaredField("list").let {
            it.isAccessible = true
            it.get(reader) as LazyListState
        }
        return reader to list
    }

    private fun LazyListState.place() = firstVisibleItemIndex +
        firstVisibleItemScrollOffset.toFloat() / layoutInfo.visibleItemsInfo.first().size

    @Test fun thePlaceInThePageIsTheSameAfterOtherSizes() {
        try {
            val (_, list) = open()
            for (page in 0..2) compose.runOnIdle { runBlocking { list.scrollToItem(page) } }
            compose.waitForIdle()
            compose.runOnIdle { list.dispatchRawDelta(list.layoutInfo.visibleItemsInfo.first().size * 0.4f) }
            compose.waitForIdle()
            val before = list.place()
            assertEquals(2.4f, before, 0.01f)
            for (size in listOf(Sideways, Upright)) {
                compose.runOnIdle { screen = size }
                compose.waitForIdle()
                assertEquals("At $size", before, list.place(), 0.01f)
            }
        } finally { reset() }
    }

    @Test fun autoReadKeptOnScreenDoesNotCrossTheScreen() {
        try {
            open()
            compose.mainClock.autoAdvance = false
            for (size in listOf(Sideways, Upright, Sideways)) {
                compose.runOnUiThread { screen = size }
                repeat(40) {
                    compose.mainClock.advanceTimeByFrame()
                    val at = compose.onNodeWithContentDescription("Auto Scroll").getUnclippedBoundsInRoot()
                    if (it > 1) {
                        assertTrue("Frame $it at $size: $at", at.left > size.width / 2 && at.right <= size.width)
                        assertTrue("Frame $it at $size: $at", at.top > size.height - 160.dp && at.bottom <= size.height)
                    }
                }
            }
        } finally { reset() }
    }

    private fun reset() {
        AppSettings.readMode = ReadMode.LeftToRight
        AppSettings.autoReadPinned = false
    }

    private companion object {
        val Upright = DpSize(700.dp, 1200.dp)
        val Sideways = DpSize(780.dp, 500.dp)
    }
}
