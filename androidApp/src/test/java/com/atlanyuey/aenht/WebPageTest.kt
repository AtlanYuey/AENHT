package com.atlanyuey.aenht

import android.webkit.WebView
import androidx.compose.ui.test.junit4.createComposeRule
import com.atlanyuey.aenht.ui.components.WebPage
import com.atlanyuey.aenht.ui.components.WebPageClient
import org.junit.Assert.assertEquals
import org.junit.Assert.assertTrue
import org.junit.Rule
import org.junit.Test
import org.junit.runner.RunWith
import org.robolectric.RobolectricTestRunner
import org.robolectric.Shadows.shadowOf
import org.robolectric.annotation.Config

/** A web page whose process ends: loaded again twice, then the page is left; the app stays open. */
@RunWith(RobolectricTestRunner::class)
@Config(sdk = [36])
class WebPageTest {
    @get:Rule val compose = createComposeRule()

    @Test fun aLostPageLoadsAgain() {
        val pages = mutableListOf<WebView>()
        var lost = 0
        compose.setContent {
            WebPage(onLost = { lost++ }) { context ->
                WebView(context).apply { webViewClient = WebPageClient(); loadUrl("https://example.com/") }.also { pages += it }
            }
        }
        compose.waitForIdle()
        for (time in 1..3) {
            assertEquals(time, pages.size)
            val page = pages.last()
            compose.runOnUiThread { assertTrue(page.webViewClient.onRenderProcessGone(page, null)) }
            compose.waitForIdle()
            if (time < 3) assertTrue(shadowOf(page).wasDestroyCalled())
        }
        assertEquals(3, pages.size)
        assertEquals(1, lost)
    }
}
