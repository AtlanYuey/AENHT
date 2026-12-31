package com.atlanyuey.aenht.screens

import android.text.format.DateUtils
import androidx.activity.compose.rememberLauncherForActivityResult
import androidx.activity.result.contract.ActivityResultContracts
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Column
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.setValue
import androidx.compose.ui.Modifier
import androidx.compose.ui.unit.dp
import com.atlanyuey.aenht.core.FolderSyncService
import com.atlanyuey.aenht.core.tr
import com.atlanyuey.aenht.ui.components.*
import com.atlanyuey.aenht.ui.theme.AppTheme

/** Settings › Sync Folder. */
class FolderSyncScreen : Screen() {
    private var password by mutableStateOf("")

    @Composable
    override fun Content() {
        val service = FolderSyncService
        val overlays = LocalOverlays.current
        val picker = rememberLauncherForActivityResult(ActivityResultContracts.OpenDocumentTree()) { uri -> uri?.let(service::choose) }
        GroupedListScreen(tr("Sync Folder")) {
            section(footer = {
                Column(verticalArrangement = Arrangement.spacedBy(6.dp)) {
                    FooterText(tr("Syncs the reading history and progress through a folder your devices share, for example in iCloud Drive or one kept by a sync app. Choose the same folder on each device."))
                    if (!service.isConfigured) service.error?.let { FooterText(it, color = AppTheme.colors.red) }
                }
            }) {
                if (service.isConfigured) ListRow(tr("Folder"), value = service.folderName)
                ButtonRow(tr(if (service.isConfigured) "Change Folder" else "Choose Folder"), { runCatching { picker.launch(null) } }, last = true)
            }
            if (service.isConfigured) {
                section("Sync Content", footer = {
                    FooterText(tr("Accounts are synced only when the folder has a password: E-Hentai logins and nhentai API keys. Other nhentai logins aren't. Logging out only affects this device."))
                }) {
                    ToggleRow(tr("Reading History, Progress, Favorite Artists and Tags"), service.history, { service.changeHistory(it) })
                    ToggleRow(tr("Settings"), service.settings, { service.changeSettings(it) }, last = !service.hasPassword)
                    if (service.hasPassword) ToggleRow(tr("Accounts"), service.accounts, { service.changeAccounts(it) }, last = true)
                }
                section("Password", footer = {
                    FooterText(tr("The files in the folder are always encrypted. Without a password, anyone with AENHT can still open them; with one, only devices with the same password can."))
                }) {
                    FieldRow(tr("Password"), password, secret = true) { password = it }
                    ButtonRow(tr(if (service.hasPassword) "Change Password" else "Set Password"), {
                        service.changePassword(password); password = ""
                    }, enabled = password.isNotBlank(), last = !service.hasPassword)
                    if (service.hasPassword) ButtonRow(tr("Remove Password"), { service.changePassword("") }, destructive = true, last = true)
                }
                section(footer = {
                    Column(verticalArrangement = Arrangement.spacedBy(6.dp)) {
                        FooterText(tr("Automatically: while the app is open and when it goes to the background."))
                        service.error?.let { FooterText(it, color = AppTheme.colors.red) }
                        service.lastSync?.let { FooterText(tr("Last synced: %@", DateUtils.getRelativeTimeSpanString(it).toString())) }
                    }
                }) {
                    ToggleRow(tr("Sync Automatically"), service.auto, { service.changeAuto(it) })
                    if (service.auto) ToggleRow(tr("Show Sync Status When Opening"), service.showsNotice, { service.changeShowsNotice(it) })
                    ButtonRow(if (service.syncing) tr("Syncing…") else tr("Sync Now"), { service.syncNow() }, enabled = !service.syncing)
                    val anchor = rememberAnchor()
                    val stop = tr("Stop Using This Folder")
                    val stopTitle = tr("Stop using this folder? The files in it stay.")
                    ButtonRow(stop, { overlays.confirm(anchor.bounds, stopTitle, stop) { service.stop() } }, destructive = true, last = true,
                        modifier = Modifier.anchor(anchor))
                }
                service.devices?.let { devices ->
                    section("Other Devices", footer = {
                        if (devices.isEmpty()) FooterText(tr("None yet. Choose the same folder on another device; it can take a moment to show here."))
                    }) {
                        devices.forEachIndexed { i, device ->
                            ListRow(device.name, value = DateUtils.getRelativeTimeSpanString(device.updatedAt).toString(), last = i == devices.lastIndex)
                        }
                    }
                }
            }
        }
    }
}
