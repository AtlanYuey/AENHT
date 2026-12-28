package com.atlanyuey.aenht

import android.net.Uri
import android.os.ParcelFileDescriptor
import android.provider.DocumentsContract
import androidx.activity.ComponentActivity
import androidx.activity.result.contract.ActivityResultContracts
import androidx.compose.runtime.mutableStateOf
import androidx.compose.ui.test.junit4.createAndroidComposeRule
import androidx.test.ext.junit.runners.AndroidJUnit4
import androidx.test.platform.app.InstrumentationRegistry
import androidx.test.uiautomator.By
import androidx.test.uiautomator.UiDevice
import androidx.test.uiautomator.Until
import com.atlanyuey.aenht.core.FolderCipher
import com.atlanyuey.aenht.core.FolderSyncService
import com.atlanyuey.aenht.core.HistoryStore
import com.atlanyuey.aenht.core.TreeFiles
import com.atlanyuey.aenht.screens.FolderSyncScreen
import com.atlanyuey.aenht.shared.site.GalleryKey
import com.atlanyuey.aenht.shared.site.GalleryLink
import com.atlanyuey.aenht.shared.site.GallerySummary
import com.atlanyuey.aenht.core.GalleryItem
import com.atlanyuey.aenht.shared.sync.FolderSync
import com.atlanyuey.aenht.ui.RootView
import com.atlanyuey.aenht.ui.Tabs
import com.atlanyuey.aenht.ui.theme.AppTheme
import org.junit.After
import org.junit.Assert.assertEquals
import org.junit.Assert.assertNotNull
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Rule
import org.junit.Test
import org.junit.runner.RunWith
import java.util.regex.Pattern

/** Sync Folder on a real Android: a folder picked in the system's picker, another device's file in it. */
@RunWith(AndroidJUnit4::class)
class DeviceFolderSyncTest {
    @get:Rule val compose = createAndroidComposeRule<ComponentActivity>()

    private val instrumentation = InstrumentationRegistry.getInstrumentation()
    private val phone = UiDevice.getInstance(instrumentation)

    private fun shell(command: String) = instrumentation.uiAutomation.executeShellCommand(command).use { fd ->
        ParcelFileDescriptor.AutoCloseInputStream(fd).readBytes().decodeToString()
    }

    private fun until(what: String, seconds: Int = 20, done: () -> Boolean) {
        val end = System.currentTimeMillis() + seconds * 1000
        while (!done()) { assertTrue(what, System.currentTimeMillis() < end); Thread.sleep(100) }
    }

    private fun tap(label: String) {
        val button = phone.wait(Until.findObject(By.text(Pattern.compile(label, Pattern.CASE_INSENSITIVE)).enabled(true)), 20_000)
        assertNotNull("$label shows", button)
        button.click()
    }

    private fun sync() {
        instrumentation.runOnMainSync { FolderSyncService.syncNow() }
        Thread.sleep(300)
        until("the sync ends") { !FolderSyncService.syncing }
        assertNull(FolderSyncService.error)
    }

    @After fun clean() {
        instrumentation.runOnMainSync { FolderSyncService.stop() }
        shell("rm -rf /sdcard/AENHTtest")
    }

    @Test fun aPickedFolderBringsAnotherDevicesProgress() {
        shell("rm -rf /sdcard/AENHTtest"); shell("mkdir -p /sdcard/AENHTtest")
        compose.setContent { AppTheme { RootView(mutableStateOf<GalleryLink?>(null), Tabs().also { it.home.push(FolderSyncScreen()) }, 0) } }
        var picked: Uri? = null
        val registry = compose.activity.activityResultRegistry
        instrumentation.runOnMainSync {
            registry.register("folder-test", ActivityResultContracts.OpenDocumentTree()) { picked = it }
                .launch(DocumentsContract.buildDocumentUri("com.android.externalstorage.documents", "primary:AENHTtest"))
        }
        tap("use this folder"); tap("allow")
        until("a folder is picked") { picked != null }
        instrumentation.runOnMainSync { FolderSyncService.choose(picked!!) }
        until("the first sync ends") { FolderSyncService.lastSync != null && !FolderSyncService.syncing }
        assertEquals("AENHTtest", FolderSyncService.folderName)

        val files = TreeFiles(instrumentation.targetContext, picked!!)
        val own = files.list().single()
        val key = GalleryKey.nh(740001)
        val now = System.currentTimeMillis()
        files.write(null, FolderSync.fileName("other"), FolderCipher(null).seal("""{"device":"iPad","updatedAt":$now,"history":[{"key":"${key.storageKey}","site":"nh",
            "galleryId":740001,"token":null,"mediaId":"1","title":"From the iPad","thumbnail":null,"thumbWidth":0,"thumbHeight":0,
            "numPages":100,"lastPage":42,"readAt":$now,"pageAt":$now}]}"""))
        sync()
        assertEquals(42, HistoryStore.lastReadPage(key))
        assertEquals(listOf("iPad"), FolderSyncService.devices?.map { it.name })

        Thread.sleep(20)
        instrumentation.runOnMainSync { HistoryStore.record(GallerySummary.from(GalleryItem(740001, numPages = 100)), 50) }
        // Without Sync Now, while the app stays open.
        until("this device's file has the new page", seconds = 45) {
            files.read(files.list().first { it.name == own.name }).orEmpty().let { FolderCipher(null).open(it) }.orEmpty().contains("\"lastPage\":50")
        }
        until("that sync ends") { !FolderSyncService.syncing }
        assertEquals("two devices, two files", 2, files.list().size)

        // With a password the other device's file is locked, and this one's opens only with it.
        instrumentation.runOnMainSync { FolderSyncService.changePassword("secret") }
        Thread.sleep(300)
        until("the sync with a password ends") { !FolderSyncService.syncing }
        assertNotNull("the other device's file is locked", FolderSyncService.error)
        val sealed = files.read(files.list().first { it.name == own.name }).orEmpty()
        assertNull(FolderCipher(null).open(sealed))
        assertTrue(FolderCipher("secret").open(sealed).orEmpty().contains("\"lastPage\":50"))

        // Leaving the app right after a page: the page is in the folder without coming back.
        instrumentation.runOnMainSync { HistoryStore.record(GallerySummary.from(GalleryItem(740001, numPages = 100)), 60) }
        compose.activityRule.scenario.moveToState(androidx.lifecycle.Lifecycle.State.CREATED)
        until("the page read last is saved on leaving") {
            files.read(files.list().first { it.name == own.name }).orEmpty().let { FolderCipher("secret").open(it) }.orEmpty().contains("\"lastPage\":60")
        }
        compose.activityRule.scenario.moveToState(androidx.lifecycle.Lifecycle.State.RESUMED)
    }
}
