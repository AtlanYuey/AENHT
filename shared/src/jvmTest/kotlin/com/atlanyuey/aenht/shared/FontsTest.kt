package com.atlanyuey.aenht.shared

import com.atlanyuey.aenht.shared.app.AyFont
import com.atlanyuey.aenht.shared.app.FontDownloader
import com.atlanyuey.aenht.shared.app.FontInfo
import com.atlanyuey.aenht.shared.net.buildHttpClient
import io.ktor.client.engine.mock.MockEngine
import io.ktor.client.engine.mock.respond
import io.ktor.http.HttpStatusCode
import io.ktor.http.headersOf
import kotlinx.coroutines.runBlocking
import java.io.ByteArrayOutputStream
import java.io.File
import java.nio.file.Files
import java.util.zip.ZipOutputStream
import kotlin.test.Test
import kotlin.test.assertContentEquals
import kotlin.test.assertEquals
import kotlin.test.assertFails
import kotlin.test.assertFalse
import kotlin.test.assertNull
import kotlin.test.assertTrue

class FontsTest {
    private val sample = javaClass.getResource("/fonts/sample-variable.ttf")!!.readBytes()
    private val dir: File = Files.createTempDirectory("fonts").toFile()

    private fun zip(): ByteArray = ByteArrayOutputStream().also { out ->
        ZipOutputStream(out).use { zip ->
            // A big file that must not be downloaded, then the variable font.
            for ((name, data) in listOf("A/static/X-Regular.ttf" to kotlin.random.Random(1).nextBytes(300_000), "A/variable/XVariable.ttf" to sample, "A/OFL.txt" to "x".encodeToByteArray())) {
                zip.putNextEntry(java.util.zip.ZipEntry(name)); zip.write(data); zip.closeEntry()
            }
        }
    }.toByteArray()

    private class Server(val zip: ByteArray, val api: String? = null) {
        var sent = 0L
        val urls = mutableListOf<String>()
        val engine = MockEngine { request ->
            urls += request.url.toString()
            if (request.url.host == "api.github.com") return@MockEngine respond(api ?: "limit", if (api == null) HttpStatusCode.Forbidden else HttpStatusCode.OK)
            val (from, to) = request.headers["Range"]!!.removePrefix("bytes=").split('-').map { it.toInt() }
            val part = zip.copyOfRange(from, to + 1)
            sent += part.size
            respond(part, HttpStatusCode.PartialContent, headersOf("Content-Range", "bytes $from-$to/${zip.size}"))
        }
    }

    @Test fun downloadsOnlyTheVariableFont() = runBlocking {
        val server = Server(zip())
        val target = File(dir, "SC.ttf")
        val steps = mutableListOf<Float>()
        FontDownloader(buildHttpClient(server.engine)).download(AyFont.find("SC")!!, target.path) { steps += it }
        assertContentEquals(sample, target.readBytes())
        assertEquals(1f, steps.last())
        assertTrue(server.sent < 150_000, "sent ${server.sent}")
        assertEquals(listOf("SC.ttf"), dir.list()!!.toList())
    }

    @Test fun takesTheNewestRelease() = runBlocking {
        val base = "https://github.com/AtlanYuey/AY-Fonts/releases/download/v2.1/"
        val api = """{"assets":[{"browser_download_url":"${base}AtlanYuey-Sans-R-SC-2.1.zip"},{"browser_download_url":"${base}AtlanYuey-Sans-SC-2.1.zip"}]}"""
        val server = Server(zip(), api)
        FontDownloader(buildHttpClient(server.engine)).download(AyFont.find("SC")!!, File(dir, "SC.ttf").path) {}
        assertTrue(server.urls.drop(1).all { it == base + "AtlanYuey-Sans-SC-2.1.zip" })
    }

    @Test fun aDamagedDownloadLeavesNothing() = runBlocking {
        val zip = zip()
        // The font's bytes are changed, its checksum in the list isn't.
        val at = 300_000 + 500
        for (i in at until at + 200) zip[i] = 0
        assertFails { FontDownloader(buildHttpClient(Server(zip).engine)).download(AyFont.find("SC")!!, File(dir, "SC.ttf").path) {} }
        assertEquals(emptyList(), dir.list()!!.toList())
    }

    @Test fun readsWhatAFontIs() {
        val file = File(dir, "a.ttf").also { it.writeBytes(sample) }
        assertEquals(FontInfo("AtlanYuey Sans SC Variable", 400, false, 100, 900), FontInfo.read(file.path))
        assertEquals(AyFont.find("SC")!!.family, FontInfo.read(file.path)!!.family)
        assertNull(FontInfo.read(File(dir, "b.ttf").also { it.writeText("not a font, but long enough to look") }.path))
        assertNull(FontInfo.read(File(dir, "missing.ttf").path))
    }

    @Test fun regions() {
        assertEquals(listOf("SC", "TC", "HK", "JP", "KR", "SC"), listOf("zh-Hans-CN", "zh-Hant-TW", "zh-Hant-HK", "ja-JP", "ko", "en-US").map(AyFont::regionFor))
        assertEquals(10, AyFont.all.map { it.id }.toSet().size)
        assertFalse(AyFont.find("R-JP")!!.family.contains("Sans JP"))
    }
}
