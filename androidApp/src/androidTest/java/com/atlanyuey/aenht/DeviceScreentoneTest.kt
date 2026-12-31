package com.atlanyuey.aenht

import android.graphics.Bitmap
import android.graphics.Color
import android.util.Log
import androidx.activity.ComponentActivity
import androidx.activity.compose.setContent
import androidx.compose.runtime.mutableStateOf
import androidx.test.ext.junit.rules.ActivityScenarioRule
import androidx.test.ext.junit.runners.AndroidJUnit4
import androidx.test.platform.app.InstrumentationRegistry
import coil3.ImageLoader
import coil3.SingletonImageLoader
import com.atlanyuey.aenht.core.AppSettings
import com.atlanyuey.aenht.core.GalleryItem
import com.atlanyuey.aenht.core.PixelFit
import com.atlanyuey.aenht.core.PixelFitter
import com.atlanyuey.aenht.core.ReadMode
import com.atlanyuey.aenht.core.SrMode
import com.atlanyuey.aenht.screens.ReaderPage
import com.atlanyuey.aenht.screens.ReaderScreen
import com.atlanyuey.aenht.screens.ReaderSource
import com.atlanyuey.aenht.shared.site.GalleryLink
import com.atlanyuey.aenht.shared.site.GallerySummary
import com.atlanyuey.aenht.ui.RootView
import com.atlanyuey.aenht.ui.Tabs
import com.atlanyuey.aenht.ui.theme.AppTheme
import kotlinx.coroutines.runBlocking
import org.junit.Assert.assertEquals
import org.junit.Assert.assertNotNull
import org.junit.Assert.assertTrue
import org.junit.Rule
import org.junit.Test
import org.junit.runner.RunWith
import java.io.File
import kotlin.math.PI
import kotlin.math.cos
import kotlin.math.pow
import kotlin.math.sin

/** An even gray made of dots stays even: no grid over the page. */
@RunWith(AndroidJUnit4::class)
class DeviceScreentoneTest {
    // Drawn by the screen's own frames, as in the app (a Compose test rule draws only when the test asks it to).
    @get:Rule val activity = ActivityScenarioRule(ComponentActivity::class.java)

    private fun screentone(width: Int, height: Int, period: Double): Bitmap {
        val pixels = IntArray(width * height) { i ->
            val x = i % width
            val y = i / width
            val u = (x + y) * 0.7071 * 2 * PI / period
            val v = (y - x) * 0.7071 * 2 * PI / period
            val g = (127 + 220 * ((cos(u) + cos(v)) / 2 - 0.1)).toInt().coerceIn(0, 255)
            Color.rgb(g, g, g)
        }
        return Bitmap.createBitmap(pixels, width, height, Bitmap.Config.ARGB_8888)
    }

    /** How much the brightness seen goes up and down in the part of [image] around its middle, in percent. */
    private fun unevenness(image: Bitmap, side: Int = 280): Double {
        val size = minOf(side, image.width - 4, image.height - 4)
        val picture = image.copy(Bitmap.Config.ARGB_8888, false)
        val pixels = IntArray(size * size)
        picture.getPixels(pixels, 0, size, (image.width - size) / 2, (image.height - size) / 2, size, size)
        val light = DoubleArray(pixels.size) { (Color.green(pixels[it]) / 255.0).pow(2.2) }
        val block = 24
        val window = DoubleArray(block * block) { (sin(PI * (it % block + 0.5) / block) * sin(PI * (it / block + 0.5) / block)).pow(2) }
        val total = window.sum()
        val seen = ArrayList<Double>()
        for (top in 0..size - block step 6) for (left in 0..size - block step 6) {
            var sum = 0.0
            for (y in 0 until block) for (x in 0 until block) sum += window[y * block + x] * light[(top + y) * size + left + x]
            seen += sum / total
        }
        return (seen.max() - seen.min()) / seen.average() * 100
    }

    @Test fun madeInItsPixels() = runBlocking {
        val page = screentone(300, 300, 2.6)
        for (width in listOf(295, 276, 165)) {
            val fit = PixelFit("tone", width, null, 1f)
            val made = PixelFitter.make(page, fit)
            assertNotNull("$width pixels wide", made)
            assertEquals(width to width, made!!.width to made.height)
            val before = unevenness(Bitmap.createScaledBitmap(page, width, width, true))
            val after = unevenness(made)
            Log.i("AENHT-TONE", "$width: $before -> $after")
            assertTrue("$width pixels wide: $after", after < 14)
            assertTrue(PixelFitter.cached(fit) === made)
        }
        // One kept for the GPU (as the reader's pictures are) too.
        val kept = page.copy(Bitmap.Config.HARDWARE, false)
        assertNotNull(PixelFitter.make(kept, PixelFit("kept", 276, null, 1f)))
    }

    /** On the screen, in the strip and page by page. */
    @Test fun readerShowsItEven() {
        val context = InstrumentationRegistry.getInstrumentation().targetContext
        val screen = context.resources.displayMetrics
        // A little larger than the screen: scaled plainly, it shows a grid (38 %, see above).
        val page = screentone((screen.widthPixels / 0.984).toInt(), (screen.widthPixels / 0.984 * 1.4).toInt(), 2.6)
        val file = File(context.cacheDir, "screentone.png").apply { outputStream().use { page.compress(Bitmap.CompressFormat.PNG, 100, it) } }
        SingletonImageLoader.setUnsafe(ImageLoader.Builder(context).build())
        AppSettings.superResolution = SrMode.Off
        val shown = mutableStateOf(0)
        val tabs = listOf(ReadMode.Vertical, ReadMode.LeftToRight).map { mode ->
            mode to Tabs().also {
                it.home.push(ReaderScreen(ReaderSource(
                    980100 + mode.ordinal, "Screentone", (0 until 3).map { i -> ReaderPage(i, file.absolutePath, page.width / page.height.toFloat()) },
                    "https://nhentai.net/g/980100/", GallerySummary.from(GalleryItem(980100, numPages = 3)),
                ), 0))
            }
        }
        val linked = mutableStateOf<GalleryLink?>(null)
        activity.scenario.onActivity { AppSettings.readMode = tabs[0].first }
        activity.scenario.onActivity {
            it.setContent { AppTheme { androidx.compose.runtime.key(shown.value) { RootView(linked, tabs[shown.value].second, 0) } } }
        }
        for ((i, entry) in tabs.withIndex()) {
            activity.scenario.onActivity { AppSettings.readMode = entry.first; shown.value = i }
            var last = 100.0
            val end = System.currentTimeMillis() + 20_000
            while (last >= 14 && System.currentTimeMillis() < end) {
                Thread.sleep(700)
                val shot = InstrumentationRegistry.getInstrumentation().uiAutomation.takeScreenshot().copy(Bitmap.Config.ARGB_8888, false)
                // Page by page, the screen is black above the page; the strip has pages all over it.
                val above = (shot.height - (shot.width * 1.4).toInt()) / 2 - 8
                val dark = (0 until 40).all { Color.green(shot.getPixel(shot.width / 2 - 20 + it, above)) < 40 }
                val even = unevenness(shot)
                Log.i("AENHT-TONE", "${entry.first}: $even, ${shot.width} x ${shot.height}, dark above: $dark")
                if (dark == entry.first.isPaged) last = even
            }
            assertTrue("${entry.first}: $last", last < 14)
        }
    }
}
