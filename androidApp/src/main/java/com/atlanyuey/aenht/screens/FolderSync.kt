package com.atlanyuey.aenht.screens

import android.text.format.DateUtils
import androidx.activity.compose.rememberLauncherForActivityResult
import androidx.activity.result.contract.ActivityResultContracts
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Column
import androidx.compose.runtime.Composable
import androidx.compose.ui.unit.dp
import com.atlanyuey.aenht.core.FolderSyncService
import com.atlanyuey.aenht.core.tr
import com.atlanyuey.aenht.ui.components.*
import com.atlanyuey.aenht.ui.theme.AppTheme

/** Settings › Sync Folder. */
class FolderSyncScreen : Screen() {
    @Composable
    override fun Content() {
        val service = FolderSyncService
        val picker = rememberLauncherForActivityResult(ActivityResultContracts.OpenDocumentTree()) { uri -> uri?.let(service::choose) }
        GroupedListScreen(tr("Sync Folder")) {
            section(footer = {
                Column(verticalArrangement = Arrangement.spacedBy(6.dp)) {
                    FooterText(tr("Syncs the reading history and progress through a folder your devices share, for example in iCloud Drive or one kept by a sync app. Choose the same folder on each device."))
                    FooterText(tr("Anyone who can open the folder can see the reading history in it."))
                    if (!service.isConfigured) service.error?.let { FooterText(it, color = AppTheme.colors.red) }
                }
            }) {
                if (service.isConfigured) ListRow(tr("Folder"), value = service.folderName)
                ButtonRow(tr(if (service.isConfigured) "Change Folder" else "Choose Folder"), { runCatching { picker.launch(null) } }, last = true)
            }
            if (service.isConfigured) {
                section("Sync Content") {
                    ToggleRow(tr("Reading History and Progress"), service.history, { service.changeHistory(it) })
                    ToggleRow(tr("Settings"), service.settings, { service.changeSettings(it) }, last = true)
                }
                section(footer = {
                    Column(verticalArrangement = Arrangement.spacedBy(6.dp)) {
                        FooterText(tr("Automatically: while the app is open and when it goes to the background."))
                        service.error?.let { FooterText(it, color = AppTheme.colors.red) }
                        service.lastSync?.let { FooterText(tr("Last synced: %@", DateUtils.getRelativeTimeSpanString(it).toString())) }
                    }
                }) {
                    ToggleRow(tr("Sync Automatically"), service.auto, { service.changeAuto(it) })
                    ButtonRow(if (service.syncing) tr("Syncing…") else tr("Sync Now"), { service.syncNow() }, enabled = !service.syncing)
                    ButtonRow(tr("Stop Using This Folder"), { service.stop() }, destructive = true, last = true)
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
