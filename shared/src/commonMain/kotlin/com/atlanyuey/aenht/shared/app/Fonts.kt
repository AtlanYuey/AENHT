package com.atlanyuey.aenht.shared.app

import com.atlanyuey.aenht.shared.net.buildHttpClient
import com.atlanyuey.aenht.shared.net.lenientJson
import io.ktor.client.HttpClient
import io.ktor.client.call.body
import io.ktor.client.plugins.HttpTimeoutConfig
import io.ktor.client.plugins.timeout
import io.ktor.client.request.get
import io.ktor.client.request.header
import io.ktor.client.request.prepareGet
import io.ktor.client.statement.bodyAsChannel
import io.ktor.client.statement.bodyAsText
import io.ktor.utils.io.readAvailable
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.IO
import kotlinx.coroutines.withContext
import kotlinx.serialization.json.JsonArray
import kotlinx.serialization.json.JsonObject
import kotlinx.serialization.json.JsonPrimitive
import okio.FileSystem
import okio.Inflater
import okio.InflaterSource
import okio.Path.Companion.toPath
import okio.SYSTEM
import okio.buffer
import okio.use

/** AtlanYuey Sans (github.com/AtlanYuey/AY-Fonts) for one region, square or rounded: one file with every weight. */
data class AyFont(
    /** SC, TC, HK, JP or KR. */
    val region: String,
    val rounded: Boolean,
    /** About how much is downloaded, in MB. */
    val megabytes: Int,
) {
    val id: String get() = if (rounded) "R-$region" else region
    val name: String get() = if (rounded) "AtlanYuey Sans R" else "AtlanYuey Sans"

    /** The family name inside the file. */
    val family: String get() = "$name $region Variable"

    companion object {
        val regions = listOf("SC", "TC", "HK", "JP", "KR")
        val all: List<AyFont> = listOf(16, 11, 11, 8, 8).mapIndexed { i, mb -> AyFont(regions[i], false, mb) } +
            listOf(44, 29, 29, 22, 22).mapIndexed { i, mb -> AyFont(regions[i], true, mb) }

        fun find(id: String): AyFont? = all.firstOrNull { it.id == id }

        /** The region for a language tag (zh-Hant-HK, ja, …). */
        fun regionFor(language: String): String {
            val parts = language.replace('_', '-').lowercase().split('-')
            return when {
                parts[0] == "ja" -> "JP"
                parts[0] == "ko" -> "KR"
                parts[0] != "zh" || "hans" in parts -> "SC"
                "hk" in parts || "mo" in parts -> "HK"
                "hant" in parts || "tw" in parts -> "TC"
                else -> "SC"
            }
        }
    }
}

class FontDownloadException(message: String) : Exception(message)

/** Where a file is inside a zip: its bytes from [offset] (its local header) and what they are. */
internal data class ZipEntry(val name: String, val offset: Long, val method: Int, val compressed: Long, val size: Long, val crc: Long)

internal object Zip {
    private fun ByteArray.u8(i: Int) = this[i].toInt() and 0xff
    private fun ByteArray.u16(i: Int) = u8(i) or (u8(i + 1) shl 8)
    private fun ByteArray.u32(i: Int) = u16(i).toLong() or (u16(i + 2).toLong() shl 16)

    /** The entries, from the zip's last bytes ([tail], out of [total]); null when they don't hold the whole list. */
    fun entries(tail: ByteArray, total: Long): List<ZipEntry>? {
        val end = (tail.size - 22 downTo 0).firstOrNull { tail.u32(it) == 0x06054b50L } ?: return null
        val start = tail.u32(end + 16) - (total - tail.size)
        if (start < 0 || start > end) return null
        var p = start.toInt()
        return buildList {
            repeat(tail.u16(end + 10)) {
                if (p + 46 > tail.size || tail.u32(p) != 0x02014b50L) return null
                val name = tail.u16(p + 28)
                if (p + 46 + name > tail.size) return null
                add(ZipEntry(tail.decodeToString(p + 46, p + 46 + name), tail.u32(p + 42), tail.u16(p + 10), tail.u32(p + 20), tail.u32(p + 24), tail.u32(p + 16)))
                p += 46 + name + tail.u16(p + 30) + tail.u16(p + 32)
            }
        }
    }

    /** How long the local header at the start of [bytes] is. */
    fun headerSize(bytes: ByteArray): Int? = if (bytes.size < 30 || bytes.u32(0) != 0x04034b50L) null else 30 + bytes.u16(26) + bytes.u16(28)

    private val table = LongArray(256) { n -> (0 until 8).fold(n.toLong()) { c, _ -> if (c and 1L != 0L) 0xEDB88320L xor (c shr 1) else c shr 1 } }
    fun crc(before: Long, bytes: ByteArray, count: Int): Long {
        var c = before xor 0xffffffffL
        for (i in 0 until count) c = table[((c xor bytes[i].toLong()) and 0xff).toInt()] xor (c shr 8)
        return c xor 0xffffffffL
    }
}

/** Downloads one font out of AY-Fonts' release: only its part of the zip, not the whole. */
class FontDownloader internal constructor(private val http: HttpClient) {
    constructor() : this(buildHttpClient())

    /** Saves [font] as the file [path]; [progress] goes from 0 to 1. */
    @Throws(Exception::class)
    suspend fun download(font: AyFont, path: String, progress: (Float) -> Unit) = withContext(Dispatchers.IO) {
        val url = newest(font) ?: "$PROJECT/releases/download/v1.0/AtlanYuey-Sans-${font.id}-1.0.zip"
        val total = http.get(url) { header("Range", "bytes=0-0") }.headers["Content-Range"]?.substringAfter('/')?.toLongOrNull()
            ?: throw FontDownloadException("GitHub: no size")
        val tail = range(url, maxOf(0, total - TAIL), total - 1)
        val entry = Zip.entries(tail, total)?.firstOrNull { "/variable/" in it.name && it.name.endsWith(".ttf") }
            ?: throw FontDownloadException("The font isn't in the release")
        val data = entry.offset + (Zip.headerSize(range(url, entry.offset, entry.offset + 29)) ?: throw FontDownloadException("Unexpected zip"))

        val files = FileSystem.SYSTEM
        val target = path.toPath()
        val packed = "$path.zip".toPath()
        val unpacked = "$path.part".toPath()
        target.parent?.let { files.createDirectories(it) }
        try {
            http.prepareGet(url) {
                header("Range", "bytes=$data-${data + entry.compressed - 1}")
                timeout { requestTimeoutMillis = HttpTimeoutConfig.INFINITE_TIMEOUT_MS }
            }.execute { response ->
                if (response.status.value != 206) throw FontDownloadException("GitHub: HTTP ${response.status.value}")
                val channel = response.bodyAsChannel()
                val chunk = ByteArray(64 * 1024)
                var read = 0L
                files.sink(packed).buffer().use { out ->
                    while (true) {
                        val n = channel.readAvailable(chunk, 0, chunk.size)
                        if (n < 0) break
                        out.write(chunk, 0, n)
                        read += n
                        progress((read.toFloat() / entry.compressed).coerceAtMost(1f))
                    }
                }
                if (read != entry.compressed) throw FontDownloadException("The download stopped early")
            }
            var crc = 0L
            var size = 0L
            val source = files.source(packed).buffer()
            (if (entry.method == 8) InflaterSource(source, Inflater(true)).buffer() else source).use { from ->
                files.sink(unpacked).buffer().use { out ->
                    val chunk = ByteArray(64 * 1024)
                    while (true) {
                        val n = from.read(chunk)
                        if (n < 0) break
                        crc = Zip.crc(crc, chunk, n)
                        size += n
                        out.write(chunk, 0, n)
                    }
                }
            }
            if (size != entry.size || crc != entry.crc) throw FontDownloadException("The file is damaged")
            files.atomicMove(unpacked, target)
        } finally {
            files.delete(packed, mustExist = false)
            files.delete(unpacked, mustExist = false)
        }
    }

    private suspend fun range(url: String, from: Long, to: Long): ByteArray {
        val response = http.get(url) { header("Range", "bytes=$from-$to") }
        if (response.status.value != 206) throw FontDownloadException("GitHub: HTTP ${response.status.value}")
        return response.body()
    }

    /** The zip in the newest release; null when GitHub doesn't say. */
    private suspend fun newest(font: AyFont): String? = runCatching {
        val response = http.get("https://api.github.com/repos/AtlanYuey/AY-Fonts/releases/latest") { header("Accept", "application/vnd.github+json") }
        val assets = (lenientJson.parseToJsonElement(response.bodyAsText()) as? JsonObject)?.get("assets") as? JsonArray
        assets?.mapNotNull { asset -> ((asset as? JsonObject)?.get("browser_download_url") as? JsonPrimitive)?.content }
            ?.firstOrNull { it.startsWith("$PROJECT/") && Regex("AtlanYuey-Sans-${font.id}-[0-9.]+\\.zip").matches(it.substringAfterLast('/')) }
    }.getOrNull()

    private companion object {
        const val PROJECT = "https://github.com/AtlanYuey/AY-Fonts"
        const val TAIL = 65_536L
    }
}

/** What a font file says about itself. */
data class FontInfo(
    val family: String,
    /** 100–900. */
    val weight: Int,
    val italic: Boolean,
    /** The weights a variable font has; null for one with a single weight. */
    val minWeight: Int?,
    val maxWeight: Int?,
) {
    companion object {
        /** Reads the file at [path] (ttf, otf; the first font of a ttc); null when it isn't a font. */
        fun read(path: String): FontInfo? = runCatching {
            FileSystem.SYSTEM.openReadOnly(path.toPath()).use { file ->
                fun bytes(at: Long, count: Int) = ByteArray(count).also { b ->
                    var done = 0
                    while (done < count) { val n = file.read(at + done, b, done, count - done); if (n <= 0) error("short"); done += n }
                }
                parse(::bytes)
            }
        }.getOrNull()

        private fun ByteArray.u16(i: Int) = ((this[i].toInt() and 0xff) shl 8) or (this[i + 1].toInt() and 0xff)
        private fun ByteArray.u32(i: Int) = (u16(i).toLong() shl 16) or u16(i + 2).toLong()

        internal fun parse(bytes: (Long, Int) -> ByteArray): FontInfo? {
            var start = 0L
            var head = bytes(0, 16)
            if (head.decodeToString(0, 4) == "ttcf") { start = head.u32(12); head = bytes(start, 16) }
            if (head.u32(0) !in listOf(0x00010000L, 0x4F54544FL, 0x74727565L)) return null
            val count = head.u16(4)
            val directory = bytes(start + 12, count * 16)
            val tables = (0 until count).associate { directory.decodeToString(it * 16, it * 16 + 4) to (directory.u32(it * 16 + 8) to directory.u32(it * 16 + 12).toInt()) }
            fun table(tag: String, most: Int = 1 shl 20) = tables[tag]?.let { (at, size) -> bytes(at, minOf(size, most)) }

            val name = table("name") ?: return null
            val strings = name.u16(4)
            var best: Pair<Int, String>? = null
            for (i in 0 until name.u16(2)) {
                val r = 6 + i * 12
                val id = name.u16(r + 6)
                if (id != 1 && id != 16) continue
                val platform = name.u16(r)
                val language = name.u16(r + 4)
                val at = strings + name.u16(r + 10)
                val length = name.u16(r + 8)
                if (at + length > name.size) continue
                val text = if (platform == 1) name.decodeToString(at, at + length)
                    else (0 until length / 2).map { name.u16(at + it * 2).toChar() }.toCharArray().concatToString()
                // The typographic family before the old one, English before other languages.
                val score = (if (id == 16) 4 else 0) + (if (platform == 3 && language == 0x409) 2 else if (platform == 3) 1 else 0)
                if (text.isNotBlank() && score > (best?.first ?: -1)) best = score to text.trim()
            }
            val family = best?.second ?: return null
            val os2 = table("OS/2")
            var range: Pair<Int, Int>? = null
            table("fvar")?.let { fvar ->
                val axes = fvar.u16(4)
                for (i in 0 until fvar.u16(8)) {
                    val a = axes + i * fvar.u16(10)
                    if (fvar.decodeToString(a, a + 4) == "wght") range = fvar.u16(a + 4) to fvar.u16(a + 12)
                }
            }
            val weight = os2?.u16(4)?.takeIf { it in 1..1000 } ?: 400
            return FontInfo(family, weight, os2 != null && os2.size > 63 && os2.u16(62) and 1 != 0, range?.first, range?.second)
        }
    }
}
