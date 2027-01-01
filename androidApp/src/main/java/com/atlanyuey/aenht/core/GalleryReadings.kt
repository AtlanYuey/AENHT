package com.atlanyuey.aenht.core

import android.content.Context
import android.content.SharedPreferences
import com.atlanyuey.aenht.shared.site.GalleryKey
import kotlinx.serialization.Serializable

/** How one gallery is read, when it has its own settings (Reader Settings › Only for This Gallery). */
@Serializable
data class GalleryReading(
    val readMode: String,
    val doublePage: String,
    val doublePageCover: Boolean,
    val doublePageSingleStep: Boolean,
    val pageGap: Double,
    val pageScale: Double,
    val autoCrop: Boolean,
)

/** The galleries read in their own way. They stay on this device. */
object GalleryReadings {
    private var prefs: SharedPreferences? = null

    fun init(context: Context) {
        prefs = context.applicationContext.getSharedPreferences("galleryReading", Context.MODE_PRIVATE)
    }

    operator fun get(key: GalleryKey): GalleryReading? = prefs?.getString(key.storageKey, null)
        ?.let { text -> runCatching { Net.json.decodeFromString(GalleryReading.serializer(), text) }.getOrNull() }

    operator fun set(key: GalleryKey, reading: GalleryReading?) {
        prefs?.edit()?.apply {
            if (reading == null) remove(key.storageKey)
            else putString(key.storageKey, Net.json.encodeToString(GalleryReading.serializer(), reading))
        }?.apply()
    }

    /** A newer version took [old]'s place: it is read the same way. */
    fun carry(old: GalleryKey, new: GalleryKey) {
        val reading = get(old) ?: return
        if (get(new) == null) set(new, reading)
        set(old, null)
    }
}
