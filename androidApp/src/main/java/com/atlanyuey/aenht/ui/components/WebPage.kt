package com.atlanyuey.aenht.ui.components

import android.content.Context
import android.webkit.RenderProcessGoneDetail
import android.webkit.WebView
import android.webkit.WebViewClient
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.key
import androidx.compose.runtime.mutableIntStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberUpdatedState
import androidx.compose.runtime.setValue
import androidx.compose.ui.Modifier
import androidx.compose.ui.viewinterop.AndroidView

/** The client of a [WebPage]: the page's process ending (short of memory, a crash) doesn't end the app's. */
open class WebPageClient : WebViewClient() {
    internal var gone = false
        private set
    internal var onGone: () -> Unit = {}

    override fun onRenderProcessGone(view: WebView, detail: RenderProcessGoneDetail?): Boolean {
        gone = true
        onGone()
        return true
    }
}

/**
 * A web page; [create] makes its view, with a [WebPageClient], and loads it.
 * When the page's process ends it is made again, twice at most, then [onLost].
 */
@Composable
fun WebPage(modifier: Modifier = Modifier, onLost: () -> Unit, create: (Context) -> WebView) {
    var loads by remember { mutableIntStateOf(0) }
    val lost by rememberUpdatedState(onLost)
    key(loads) {
        AndroidView(
            modifier = modifier,
            // Gone with the page (a WebView left alive keeps its memory and page running).
            onRelease = { web ->
                if ((web.webViewClient as? WebPageClient)?.gone != true) web.stopLoading()
                web.destroy()
            },
            factory = { context ->
                create(context).also { web ->
                    (web.webViewClient as? WebPageClient)?.onGone = { if (loads < 2) loads++ else lost() }
                }
            },
        )
    }
}
