package com.atlanyuey.aenht.core

import android.content.Context
import android.content.SharedPreferences
import android.graphics.Typeface
import android.net.Uri
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.setValue
import androidx.compose.ui.text.ExperimentalTextApi
import androidx.compose.ui.text.font.Font
import androidx.compose.ui.text.font.FontFamily
import androidx.compose.ui.text.font.FontStyle
import androidx.compose.ui.text.font.FontVariation
import androidx.compose.ui.text.font.FontWeight
import com.atlanyuey.aenht.shared.app.AyFont
import com.atlanyuey.aenht.shared.app.Diagnostics
import com.atlanyuey.aenht.shared.app.FontDownloader
import com.atlanyuey.aenht.shared.app.FontInfo
import kotlinx.coroutines.CancellationException
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.Job
import kotlinx.coroutines.launch
import kotlinx.coroutines.withContext
import java.io.File

/** A family the user imported: its files, one per weight or one variable font. */
data class ImportedFont(val family: String, val files: List<File>) {
    val id: String get() = "file:$family"
}

/**
 * The font of the app's text (Settings › Appearance › Font). The fonts and
 * the choice stay on this device: they aren't exported or synced.
 */
object AppFonts {
    const val DEFAULT = ""
    const val SYSTEM = "system"

    private lateinit var prefs: SharedPreferences
    private lateinit var dir: File
    private val downloader by lazy { FontDownloader() }

    /** What is chosen: [DEFAULT], [SYSTEM], "ay:SC" or "file:Family". */
    var selected by mutableStateOf(DEFAULT)
        private set
    /** The chosen font; null for the app's own. */
    var family by mutableStateOf<FontFamily?>(null)
        private set
    /** The AY-Fonts files on this device. */
    var downloaded by mutableStateOf<Set<String>>(emptySet())
        private set
    var imported by mutableStateOf<List<ImportedFont>>(emptyList())
        private set
    /** The one downloading now, and how far it is (0–1). */
    var downloading by mutableStateOf<String?>(null)
        private set
    var progress by mutableStateOf(0f)
        private set
    private var job: Job? = null

    fun init(context: Context) {
        prefs = context.getSharedPreferences("fonts", Context.MODE_PRIVATE)
        dir = File(context.filesDir, "fonts")
        scan()
        val kept = prefs.getString("selected", DEFAULT) ?: DEFAULT
        val font = runCatching { load(kept) }.getOrNull()
        // Its files are gone or damaged: the app's own font.
        if (font != null) { selected = kept; family = font }
    }

    fun file(font: AyFont) = File(dir, "ay-${font.id}.ttf")

    private fun scan() {
        downloaded = AyFont.all.filter { file(it).exists() }.map { it.id }.toSet()
        imported = dir.listFiles { f -> f.name.startsWith("import-") && !f.name.endsWith(".tmp") }.orEmpty().sortedBy { it.name }
            .mapNotNull { f -> FontInfo.read(f.path)?.let { it.family to f } }
            .groupBy({ it.first }, { it.second }).map { ImportedFont(it.key, it.value) }.sortedBy { it.family.lowercase() }
    }

    private fun load(id: String): FontFamily? = when {
        id == SYSTEM -> FontFamily.Default
        id.startsWith("ay:") -> AyFont.find(id.removePrefix("ay:"))?.let { family(listOf(file(it))) }
        id.startsWith("file:") -> imported.firstOrNull { it.id == id }?.let { family(it.files) }
        else -> null
    }

    /** A family of [files]; a variable font gives every weight the app uses. */
    @OptIn(ExperimentalTextApi::class)
    internal fun family(files: List<File>): FontFamily? {
        val fonts = files.flatMap { file ->
            val info = FontInfo.read(file.path) ?: return@flatMap emptyList()
            if (!usable(file)) return@flatMap emptyList()
            val style = if (info.italic) FontStyle.Italic else FontStyle.Normal
            val min = info.minWeight
            val max = info.maxWeight
            if (min == null || max == null) listOf(Font(file, FontWeight(info.weight), style))
            else (100..900 step 100).filter { it in min..max }.map { w ->
                Font(file, FontWeight(w), style, FontVariation.Settings(FontVariation.weight(w)))
            }
        }
        return if (fonts.isEmpty()) null else FontFamily(fonts)
    }

    /** Android itself can open it (a damaged file would only fail when text is drawn). */
    private fun usable(file: File) = runCatching { Typeface.Builder(file).build() }.getOrNull() != null

    fun select(id: String): Boolean {
        val font = runCatching { load(id) }.getOrNull()
        if (font == null && id != DEFAULT) return false
        selected = id
        family = font
        prefs.edit().putString("selected", id).apply()
        return true
    }

    /** Uses [font], downloaded first when it isn't here; [failed] when that didn't work. */
    fun use(font: AyFont, failed: () -> Unit) {
        val id = "ay:${font.id}"
        if (font.id in downloaded) { if (!select(id)) { file(font).delete(); scan(); failed() }; return }
        job?.cancel()
        downloading = font.id
        progress = 0f
        lateinit var mine: Job
        mine = AppScope.launch(start = kotlinx.coroutines.CoroutineStart.LAZY) {
            try {
                downloader.download(font, file(font).path) { progress = it }
                scan()
                if (!select(id)) failed()
            } catch (e: CancellationException) {
                throw e
            } catch (e: Exception) {
                Diagnostics.log("font", e.message ?: e.javaClass.simpleName)
                failed()
            } finally {
                if (job === mine) { downloading = null; job = null }
            }
        }
        job = mine
        mine.start()
    }

    fun cancelDownload() { job?.cancel(); job = null; downloading = null }

    /** Adds the font files at [uris] and uses the first's family; false when one can't be used. */
    suspend fun import(context: Context, uris: List<Uri>): Boolean {
        var good = true
        var first: String? = null
        withContext(Dispatchers.IO) {
            dir.mkdirs()
            for (uri in uris) {
                val temp = File.createTempFile("import-", ".tmp", dir)
                val info = runCatching {
                    context.contentResolver.openInputStream(uri)!!.use { from -> temp.outputStream().use { from.copyTo(it) } }
                    FontInfo.read(temp.path).takeIf { usable(temp) }
                }.getOrNull()
                if (info == null) { temp.delete(); good = false; continue }
                // The same weight again replaces the file from before.
                val kind = "${info.family}|${info.weight}|${info.italic}|${info.minWeight}"
                val target = File(dir, "import-" + java.util.UUID.nameUUIDFromBytes(kind.toByteArray()) + ".ttf")
                if (temp.renameTo(target)) { if (first == null) first = info.family } else { temp.delete(); good = false }
            }
        }
        scan()
        first?.let { select("file:$it") }
        return good
    }

    fun delete(font: ImportedFont) {
        if (selected == font.id) select(DEFAULT)
        font.files.forEach { it.delete() }
        scan()
    }

    fun deleteDownloaded() {
        cancelDownload()
        if (selected.startsWith("ay:")) select(DEFAULT)
        AyFont.all.forEach { file(it).delete() }
        scan()
    }
}
