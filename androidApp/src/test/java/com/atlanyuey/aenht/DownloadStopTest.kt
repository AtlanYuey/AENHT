package com.atlanyuey.aenht

import android.app.Application
import android.content.Context
import android.graphics.Bitmap
import android.graphics.Color
import android.os.Looper
import androidx.test.core.app.ApplicationProvider
import com.atlanyuey.aenht.core.AppSettings
import com.atlanyuey.aenht.core.DownloadPage
import com.atlanyuey.aenht.core.DownloadRecord
import com.atlanyuey.aenht.core.DownloadWork
import com.atlanyuey.aenht.core.Downloads
import com.atlanyuey.aenht.core.EhAuth
import com.atlanyuey.aenht.core.HistoryStore
import com.atlanyuey.aenht.core.L10n
import com.atlanyuey.aenht.core.Net
import org.junit.After
import org.junit.Assert.assertArrayEquals
import org.junit.Assert.assertEquals
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Before
import org.junit.Test
import org.junit.runner.RunWith
import org.robolectric.RobolectricTestRunner
import org.robolectric.Shadows
import org.robolectric.annotation.Config
import org.robolectric.annotation.GraphicsMode
import java.io.ByteArrayOutputStream
import java.io.File
import java.util.concurrent.CopyOnWriteArrayList

/** E-Hentai says no more pages will come, or a newer version takes a download's place: the real download worker, sample answers. */
@RunWith(RobolectricTestRunner::class)
@Config(sdk = [36], application = Application::class)
@GraphicsMode(GraphicsMode.Mode.NATIVE)
class DownloadStopTest {
    private val context = ApplicationProvider.getApplicationContext<Context>()
    private val asked = CopyOnWriteArrayList<String>()

    private fun picture(color: Int): ByteArray = ByteArrayOutputStream().use { out ->
        Bitmap.createBitmap(4, 4, Bitmap.Config.ARGB_8888).apply { eraseColor(color) }.compress(Bitmap.CompressFormat.PNG, 100, out)
        out.toByteArray()
    }

    private fun imagePage(token: String) = """<html><body><div id="i1"><h1>T</h1><div id="i2"><div>1.png :: 4 x 4 :: 1 KiB</div></div>
        <div id="i3"><a href="#"><img id="img" src="https://node.example/$token.png" style="height:4px;width:4px" /></a></div>
        <div id="i6"><div><a href="#" id="loadfail" onclick="return nl('1-2')">Reload</a></div></div></div></body></html>"""

    @Before fun prepare() {
        L10n.context = context
        AppSettings.init(context)
        EhAuth.init(context)
        HistoryStore.init(context)
        Downloads.init(context)
        Downloads.records.clear()
        if (Net.interceptors.isEmpty()) Net.interceptors.add(FakeApi)
        // The picture library is set up here, before the downloads use it from other threads.
        val bytes = picture(Color.WHITE)
        android.graphics.BitmapFactory.decodeByteArray(bytes, 0, bytes.size)
    }

    @After fun clean() {
        FakeApi.answer = null
        Downloads.records.map { it.key }.forEach { Downloads.delete(it) }
    }

    private fun gallery(id: Int, tokens: List<String>, state: String = DownloadRecord.PAUSED, replaces: String? = null) = DownloadRecord(
        id = id, mediaId = "", title = "Gallery $id", thumbnail = null, thumbWidth = 0, thumbHeight = 0,
        pages = tokens.mapIndexed { i, token -> DownloadPage(i + 1, "https://e-hentai.org/s/$token/$id-${i + 1}", "%04d.img".format(i + 1), 0, 0) },
        completed = 0, state = state, added = 0L, site = "eh", token = "abcdef0123", pageCount = tokens.size, replaces = replaces,
    ).also { Downloads.records.add(it) }

    private fun waitUntil(what: String, condition: () -> Boolean) {
        val end = System.nanoTime() + 20_000_000_000L
        while (!condition() && System.nanoTime() < end) {
            Shadows.shadowOf(Looper.getMainLooper()).idle()
            Thread.sleep(10)
        }
        assertTrue(what, condition())
    }

    private fun stopsEveryDownload(code: Int, body: String, kind: String) {
        FakeApi.answer = { request ->
            asked += request.url.toString()
            if (request.url.host == "node.example") Triple(code, "text/html", body.toByteArray())
            else Triple(200, "text/html", imagePage(request.url.pathSegments[1]).toByteArray())
        }
        val first = gallery(1, List(6) { "a$it".padEnd(10, '0') })
        val second = gallery(2, List(6) { "b$it".padEnd(10, '0') })
        val kept = gallery(3, listOf("c000000000"))
        Downloads.resume(first.key)
        Downloads.resume(second.key)
        waitUntil("both are paused") { listOf(first, second).all { Downloads.record(it.key)?.isStopped == true } }
        assertEquals(listOf(kind, kind), listOf(first, second).map { Downloads.record(it.key)?.errorKind })
        assertNull("one the user paused stays as it was", Downloads.record(kept.key)?.errorKind)
        assertTrue("the picture is asked for once, not again and again: $asked", asked.count { "node.example" in it } <= 6)
        val before = asked.size
        repeat(30) { Shadows.shadowOf(Looper.getMainLooper()).idle(); Thread.sleep(10) }
        assertTrue("nothing more is asked", asked.size - before <= 2)
        // On again: the user asks for all of them at once.
        FakeApi.answer = { request ->
            if (request.url.host == "node.example") Triple(200, "image/png", picture(Color.RED))
            else Triple(200, "text/html", imagePage(request.url.pathSegments[1]).toByteArray())
        }
        Downloads.resumeStopped()
        waitUntil("both go on") { listOf(first, second).all { Downloads.record(it.key)?.state == DownloadRecord.FINISHED } }
        assertEquals(DownloadRecord.PAUSED, Downloads.record(kept.key)?.state)
    }

    @Test fun aUsedUpImageLimitPausesEveryDownload() = stopsEveryDownload(509, "", DownloadRecord.EH_LIMIT)

    @Test fun aBanPausesEveryDownload() = stopsEveryDownload(
        200, "Your IP address has been temporarily banned for excessive pageloads which indicates that you are using automated mirroring/harvesting software. The ban expires in 59 minutes",
        DownloadRecord.EH_BANNED,
    )

    @Test fun aNewerVersionTakesThePagesThatStayedTheSame() {
        FakeApi.answer = { request ->
            asked += request.url.toString()
            if (request.url.host == "node.example") Triple(200, "image/png", picture(Color.BLUE))
            else Triple(200, "text/html", imagePage(request.url.pathSegments[1]).toByteArray())
        }
        val old = gallery(10, listOf("1111111111", "2222222222", "3333333333"), DownloadRecord.FINISHED)
        val kept = picture(Color.GREEN)
        old.pages.forEach { File(Downloads.folder(old.key).apply { mkdirs() }, it.file).writeBytes(kept) }
        HistoryStore.record(old.summary, 2)
        // A page was added before the one read last, and the second one changed.
        val new = gallery(11, listOf("1111111111", "4444444444", "5555555555", "3333333333"), replaces = old.key.storageKey)
        Downloads.resume(new.key)
        waitUntil("the new one is whole") { Downloads.record(new.key)?.state == DownloadRecord.FINISHED }
        assertEquals(setOf("4444444444", "5555555555"), asked.filter { "/s/" in it }.map { it.substringAfter("/s/").substringBefore('/') }.toSet())
        assertArrayEquals(kept, Downloads.localFile(new.key, 0)!!.readBytes())
        assertArrayEquals(kept, Downloads.localFile(new.key, 3)!!.readBytes())
        assertNull("the older one is gone", Downloads.record(old.key))
        assertNull(Downloads.record(new.key)?.replaces)
        assertEquals("the page read last is the same picture", 3, HistoryStore.lastReadPage(new.key))
    }

    @Test fun theNotificationsSayHowManyAndWhy() {
        DownloadWork.init(context)
        gallery(20, listOf("1111111111", "2222222222"), DownloadRecord.DOWNLOADING)
        val progress = DownloadWork.progress(context)
        assertEquals("0 / 2", progress.extras.getCharSequence(android.app.Notification.EXTRA_TEXT).toString())
        assertTrue("no titles", progress.extras.keySet().none { "Gallery 20" in progress.extras.get(it).toString() })
        DownloadWork.stopped(DownloadRecord.EH_LIMIT)
        val result = DownloadWork.result(context)!!
        assertEquals("Downloads Paused", result.extras.getCharSequence(android.app.Notification.EXTRA_TITLE).toString())
    }
}
