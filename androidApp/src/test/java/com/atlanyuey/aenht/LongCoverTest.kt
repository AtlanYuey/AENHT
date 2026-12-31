package com.atlanyuey.aenht

import android.graphics.Bitmap
import android.graphics.Canvas
import android.graphics.Color
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.width
import androidx.compose.ui.Modifier
import androidx.compose.ui.platform.testTag
import androidx.compose.ui.test.getUnclippedBoundsInRoot
import androidx.compose.ui.test.junit4.createComposeRule
import androidx.compose.ui.test.onNodeWithTag
import androidx.compose.ui.test.onRoot
import androidx.compose.ui.test.captureToImage
import androidx.compose.ui.graphics.asAndroidBitmap
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.height
import androidx.compose.ui.unit.width
import androidx.test.core.app.ApplicationProvider
import coil3.ImageLoader
import coil3.SingletonImageLoader
import coil3.asImage
import coil3.decode.DataSource
import coil3.request.SuccessResult
import com.atlanyuey.aenht.core.GalleryItem
import com.atlanyuey.aenht.shared.site.GallerySummary
import com.atlanyuey.aenht.ui.components.CoverView
import com.atlanyuey.aenht.ui.theme.AppTheme
import org.junit.Assert.assertEquals
import org.junit.Rule
import org.junit.Test
import org.junit.runner.RunWith
import org.robolectric.RobolectricTestRunner
import org.robolectric.annotation.Config
import org.robolectric.annotation.GraphicsMode

/** A webtoon's cover (a long strip): at most twice as tall as it is wide, showing the strip's top. */
@RunWith(RobolectricTestRunner::class)
@GraphicsMode(GraphicsMode.Mode.NATIVE)
@Config(sdk = [36], qualifiers = "w393dp-h852dp-mdpi")
class LongCoverTest {
    @get:Rule val compose = createComposeRule()

    @Test fun aLongCoverShowsItsTop() {
        ScreenshotTest().setUp()
        // Red for the first two widths, blue below.
        val strip = Bitmap.createBitmap(100, 2000, Bitmap.Config.ARGB_8888)
        Canvas(strip).apply { drawColor(Color.BLUE); clipRect(0, 0, 100, 200); drawColor(Color.RED) }
        val context = ApplicationProvider.getApplicationContext<android.content.Context>()
        SingletonImageLoader.setUnsafe(ImageLoader.Builder(context).components {
            add(coil3.intercept.Interceptor { chain -> SuccessResult(strip.asImage(), chain.request, DataSource.MEMORY) })
        }.build())
        val item = GallerySummary.from(GalleryItem(1, mediaId = "1", englishTitle = "Strip", thumbnail = "a.jpg",
            thumbnailWidth = 100, thumbnailHeight = 2000, numPages = 5, tagIds = emptyList()))
        compose.setContent {
            AppTheme { Row { CoverView(item, Modifier.width(100.dp).testTag("cover")) } }
        }
        compose.waitForIdle()
        val bounds = compose.onNodeWithTag("cover").getUnclippedBoundsInRoot()
        assertEquals(bounds.width.value * 2, bounds.height.value, 1f)
        val shown = compose.onRoot().captureToImage().asAndroidBitmap()
        for (y in listOf(60, 120, 190)) assertEquals("at $y", Color.RED, shown.getPixel(50, y))
    }
}
