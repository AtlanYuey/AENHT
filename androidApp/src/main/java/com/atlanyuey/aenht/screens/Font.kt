package com.atlanyuey.aenht.screens

import androidx.activity.compose.rememberLauncherForActivityResult
import androidx.activity.result.contract.ActivityResultContracts
import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.padding
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.setValue
import androidx.compose.ui.Modifier
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.unit.dp
import com.atlanyuey.aenht.core.AppFonts
import com.atlanyuey.aenht.core.tr
import com.atlanyuey.aenht.shared.app.AyFont
import com.atlanyuey.aenht.ui.components.*
import com.atlanyuey.aenht.ui.theme.AppTheme
import com.atlanyuey.aenht.ui.theme.Icons
import com.atlanyuey.aenht.ui.theme.Type
import kotlinx.coroutines.launch

/** The name of the font in use, for the Appearance page. */
@Composable
fun fontName(): String {
    val id = AppFonts.selected
    return when {
        id == AppFonts.SYSTEM -> tr("System Font")
        id.startsWith("ay:") -> AyFont.find(id.removePrefix("ay:"))?.name.orEmpty()
        id.startsWith("file:") -> id.removePrefix("file:")
        else -> tr("Default Font")
    }
}

/** Settings › Appearance › Font. */
class FontScreen : Screen() {
    private var region by mutableStateOf(
        AyFont.find(AppFonts.selected.removePrefix("ay:"))?.region ?: AyFont.regionFor(java.util.Locale.getDefault().toLanguageTag()),
    )

    @Composable
    override fun Content() {
        val fonts = AppFonts
        val overlays = LocalOverlays.current
        val context = LocalContext.current
        val scope = com.atlanyuey.aenht.core.rememberSafeScope()
        val title = tr("Font")
        val failed = tr("The font couldn't be downloaded. Check the network and try again.")
        val unusable = tr("This file isn't a font that can be used.")
        val picker = rememberLauncherForActivityResult(ActivityResultContracts.OpenMultipleDocuments()) { uris ->
            if (uris.isNotEmpty()) scope.launch { if (!fonts.import(context, uris)) overlays.alert(title, unusable) }
        }
        val regions = mapOf(
            "SC" to tr("Simplified Chinese"), "TC" to tr("Traditional Chinese (Taiwan)"), "HK" to tr("Traditional Chinese (Hong Kong)"),
            "JP" to tr("Japanese"), "KR" to tr("Korean"),
        )
        GroupedListScreen(title) {
            section {
                Choice(tr("Default Font"), fonts.selected == AppFonts.DEFAULT) { fonts.select(AppFonts.DEFAULT) }
                Choice(tr("System Font"), fonts.selected == AppFonts.SYSTEM, last = true) { fonts.select(AppFonts.SYSTEM) }
            }
            section("AY-Fonts", footer = {
                FooterText(tr("A Chinese, Japanese and Korean font in two styles, square and rounded (R). It is downloaded from GitHub the first time you choose it."))
            }) {
                PickerRow(tr("Region"), AyFont.regions, region, { regions.getValue(it) }, { region = it })
                val shown = AyFont.all.filter { it.region == region }
                shown.forEachIndexed { i, font ->
                    val loading = fonts.downloading == font.id
                    Choice(
                        font.name, fonts.selected == "ay:${font.id}",
                        value = if (loading) "${(fonts.progress * 100).toInt()}%" else if (font.id in fonts.downloaded) null else "${font.megabytes} MB",
                        last = i == shown.lastIndex && fonts.downloaded.isEmpty(),
                    ) { if (loading) fonts.cancelDownload() else fonts.use(font) { overlays.alert(title, failed) } }
                }
                if (fonts.downloaded.isNotEmpty()) ButtonRow(tr("Delete Downloaded Fonts"), { fonts.deleteDownloaded() }, destructive = true, last = true)
            }
            section("Imported Fonts", footer = {
                FooterText(tr("TTF, OTF or TTC files. Choose all the weights of a font together; a variable font has them in one file."))
            }) {
                fonts.imported.forEach { font ->
                    Choice(font.family, fonts.selected == font.id, delete = { fonts.delete(font) }) {
                        if (!fonts.select(font.id)) overlays.alert(title, unusable)
                    }
                }
                ButtonRow(tr("Import Font Files"), { runCatching { picker.launch(arrayOf("*/*")) } }, last = true)
            }
        }
    }

    @Composable
    private fun Choice(name: String, chosen: Boolean, value: String? = null, last: Boolean = false, delete: (() -> Unit)? = null, onClick: () -> Unit) {
        ListRow(name, value = value, last = last, onClick = onClick) {
            if (chosen) AppIcon(Icons.Check, null, tint = AppTheme.tint, size = 18.dp)
            if (delete != null) AppIcon(Icons.Trash, tr("Delete"), Modifier.clickable(onClick = delete).padding(4.dp), tint = AppTheme.colors.red, size = 20.dp)
        }
    }
}
