package com.atlanyuey.aenht

import androidx.compose.runtime.mutableStateOf
import androidx.compose.ui.test.*
import androidx.compose.ui.test.junit4.createComposeRule
import androidx.compose.ui.semantics.SemanticsProperties
import androidx.compose.ui.semantics.getOrNull
import com.atlanyuey.aenht.core.AppSettings
import com.atlanyuey.aenht.shared.site.GalleryLink
import com.atlanyuey.aenht.shared.site.Site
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

/** Back from a gallery opened from the search's results, the results are as they were. */
@RunWith(RobolectricTestRunner::class)
@GraphicsMode(GraphicsMode.Mode.NATIVE)
@Config(sdk = [36], qualifiers = "w834dp-h1194dp-xhdpi")
class SearchReturnTest {
    @get:Rule val compose = createComposeRule()

    @Test fun theResultsAreStillThere() {
        ScreenshotTest().setUp()
        AppSettings.ehentaiEnabled = false
        AppSettings.homeSite = Site.NHENTAI
        val tabs = Tabs()
        val linked = mutableStateOf<GalleryLink?>(null)
        compose.setContent { AppTheme { RootView(linked, tabs, 0) } }
        settle(2000)
        compose.onNodeWithContentDescription("Search").performClick()
        settle(800)
        val field = compose.onNode(hasSetTextAction())
        field.assertIsFocused()
        field.performTextInput("glasses")
        field.performImeAction()
        settle(2500)
        field.assertIsNotFocused()
        val results = shown()
        assert(results.isNotEmpty()) { "no results" }

        tabs.home.push(com.atlanyuey.aenht.screens.GalleryScreen(500001, null))
        settle(1500)
        tabs.home.pop()
        settle(2500)
        compose.onNode(hasSetTextAction()).assertIsNotFocused().assertTextContains("glasses")
        assertEquals(results, shown())
    }

    private fun settle(ms: Long) {
        compose.mainClock.advanceTimeBy(ms)
        compose.waitForIdle()
        Thread.sleep(300)
        compose.mainClock.advanceTimeBy(300)
        compose.waitForIdle()
    }

    /** What the page shows, without the bar. */
    private fun shown() = compose.onAllNodes(hasClickAction() and hasAnyAncestor(hasScrollAction())).fetchSemanticsNodes()
        .mapNotNull { node -> node.config.getOrNull(SemanticsProperties.Text)?.joinToString() }
}
