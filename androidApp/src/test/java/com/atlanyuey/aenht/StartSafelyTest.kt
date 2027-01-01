package com.atlanyuey.aenht

import android.app.Application
import android.content.ActivityNotFoundException
import android.content.Context
import android.content.ContextWrapper
import android.content.Intent
import android.net.Uri
import androidx.test.core.app.ApplicationProvider
import com.atlanyuey.aenht.core.startSafely
import org.junit.Assert.assertEquals
import org.junit.Assert.assertTrue
import org.junit.Test
import org.junit.runner.RunWith
import org.robolectric.RobolectricTestRunner
import org.robolectric.Shadows.shadowOf
import org.robolectric.annotation.Config

/** Links and the share sheet: opened once, and no app for them doesn't close ours. */
@RunWith(RobolectricTestRunner::class)
@Config(sdk = [36], application = Application::class)
class StartSafelyTest {
    private val app = ApplicationProvider.getApplicationContext<Application>()
    private val link = Intent(Intent.ACTION_VIEW, Uri.parse("https://example.com/"))

    @Test
    fun opensTheLinkOnce() {
        startSafely(app, link)
        val started = shadowOf(app).nextStartedActivity
        assertEquals(link.data, started.data)
        assertTrue(started.flags and Intent.FLAG_ACTIVITY_NEW_TASK != 0)
        assertEquals(null, shadowOf(app).nextStartedActivity)
    }

    @Test
    fun staysOpenWithoutAnAppForIt() {
        val context: Context = object : ContextWrapper(app) {
            override fun startActivity(intent: Intent) = throw ActivityNotFoundException()
        }
        startSafely(context, link)
    }
}
