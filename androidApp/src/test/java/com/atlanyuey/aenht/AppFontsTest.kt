package com.atlanyuey.aenht

import android.app.Application
import android.net.Uri
import androidx.compose.ui.text.font.FontFamily
import androidx.compose.ui.text.font.FontListFontFamily
import androidx.test.core.app.ApplicationProvider
import com.atlanyuey.aenht.core.AppFonts
import com.atlanyuey.aenht.ui.theme.Inter
import com.atlanyuey.aenht.ui.theme.Type
import kotlinx.coroutines.runBlocking
import org.junit.After
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertTrue
import org.junit.Before
import org.junit.Test
import org.junit.runner.RunWith
import org.robolectric.RobolectricTestRunner
import org.robolectric.annotation.Config
import org.robolectric.annotation.GraphicsMode
import java.io.File

/** Settings › Appearance › Font: importing, choosing, deleting, and what the text styles use. */
@RunWith(RobolectricTestRunner::class)
@GraphicsMode(GraphicsMode.Mode.NATIVE)
@Config(sdk = [35], application = Application::class)
class AppFontsTest {
    private val context = ApplicationProvider.getApplicationContext<Application>()

    @Before fun start() = AppFonts.init(context)

    @After fun clean() {
        AppFonts.imported.forEach(AppFonts::delete)
        AppFonts.select(AppFonts.DEFAULT)
    }

    private fun file(name: String, bytes: ByteArray) = Uri.fromFile(File(context.cacheDir, name).also { it.writeBytes(bytes) })
    private val sample get() = file("a.ttf", javaClass.getResource("/samplefonts/sample-variable.ttf")!!.readBytes())

    @Test fun anImportedVariableFontGivesEveryWeight() = runBlocking {
        assertEquals(Inter, Type.body.fontFamily)
        assertTrue(AppFonts.import(context, listOf(sample)))
        assertEquals("file:AtlanYuey Sans SC Variable", AppFonts.selected)
        val family = Type.body.fontFamily as FontListFontFamily
        assertEquals((100..900 step 100).toList(), family.fonts.map { it.weight.weight })
        assertEquals(Type.title2.fontFamily, family)

        // Again: the same font, not a second one. And it is there at the next start.
        AppFonts.import(context, listOf(sample))
        assertEquals(1, AppFonts.imported.single().files.size)
        AppFonts.init(context)
        assertEquals("file:AtlanYuey Sans SC Variable", AppFonts.selected)

        AppFonts.delete(AppFonts.imported.single())
        assertEquals(Inter, Type.body.fontFamily)
        assertTrue(AppFonts.imported.isEmpty())
    }

    @Test fun aFileThatIsNoFontIsRefused() = runBlocking {
        assertFalse(AppFonts.import(context, listOf(file("b.ttf", "not a font at all, only text".toByteArray()))))
        assertEquals(AppFonts.DEFAULT, AppFonts.selected)
        assertTrue(AppFonts.imported.isEmpty())
    }

    @Test fun theSystemFont() {
        assertTrue(AppFonts.select(AppFonts.SYSTEM))
        assertEquals(FontFamily.Default, Type.headline.fontFamily)
        assertFalse("nothing downloaded", AppFonts.select("ay:SC"))
        assertEquals(AppFonts.SYSTEM, AppFonts.selected)
    }
}
