package com.atlanyuey.aenht.core

import android.graphics.Bitmap
import android.util.LruCache
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.ensureActive
import kotlinx.coroutines.withContext
import kotlin.math.abs
import kotlin.math.roundToInt

/**
 * The pixels a reader page shows in: its picture is made in exactly those.
 * Scaled on screen, the dots of a screentone beat against the pixels and a
 * grid shows over the page.
 *
 * [key]: the page (and how it was prepared). [width], [height]: the room it
 * has; without a height it is a row of the strip, as wide as it says, whose
 * shape the gallery lists as [listedRatio] (see [rowRatio]); without a width,
 * a column of the strip that goes sideways, as high as it says.
 */
internal data class PixelFit(val key: String, val width: Int?, val height: Int?, val listedRatio: Float = 0f) {
    /** The size a picture is made in; null when it stays as it is (much enlarged, or too large to keep). */
    fun size(sourceWidth: Int, sourceHeight: Int): Pair<Int, Int>? {
        if ((width ?: 2) <= 1 || (height ?: 2) <= 1 || sourceWidth < 16 || sourceHeight < 16) return null
        val out = if (width == null) {
            val high = height ?: return null
            columnWidth(high, rowRatio(listedRatio, sourceWidth.toFloat() / sourceHeight)) to high
        } else if (height != null) {
            val scale = minOf(width.toFloat() / sourceWidth, height.toFloat() / sourceHeight)
            centered(sourceWidth * scale, width) to centered(sourceHeight * scale, height)
        } else {
            width to rowHeight(width, rowRatio(listedRatio, sourceWidth.toFloat() / sourceHeight))
        }
        if (out.first > sourceWidth * 1.5f || out.first.toLong() * out.second > 20_000_000L) return null
        return out
    }

    companion object {
        /**
         * A row of the strip keeps the listed shape when the picture's is as
         * good as that: the pages after it don't move when it arrives.
         */
        fun rowRatio(listed: Float, actual: Float?): Float {
            val shape = listed.takeIf { it.isFinite() && it > 0 } ?: 0.7f
            if (actual == null || !actual.isFinite() || actual <= 0) return shape
            return if (abs(actual / shape - 1) < 0.015f) shape else actual
        }

        /** The height of a row [width] pixels wide (Compose can't lay out much taller ones). */
        fun rowHeight(width: Int, ratio: Float): Int = (width / ratio).coerceIn(1f, 200_000f).roundToInt()

        /** The width of a column of the strip [height] pixels high. */
        fun columnWidth(height: Int, ratio: Float): Int = (height * ratio).coerceIn(1f, 200_000f).roundToInt()

        /** A length in pixels with as many of them left on both sides of it. */
        fun centered(length: Float, room: Int): Int {
            val value = length.roundToInt().coerceIn(1, maxOf(1, room))
            return if ((room - value) % 2 == 0) value else value + 1
        }
    }
}

internal object PixelNative {
    val loaded: Boolean = runCatching { System.loadLibrary("aenhtpixels") }.isSuccess
    @JvmStatic external fun resample(source: Bitmap, target: Bitmap): Boolean
}

/** Makes the pages' pictures in the pixels they show in, and keeps the last ones. */
internal object PixelFitter {
    private val memory = object : LruCache<PixelFit, Bitmap>(
        minOf(Runtime.getRuntime().maxMemory() / 3, 128L * 1024 * 1024).toInt(),
    ) {
        override fun sizeOf(key: PixelFit, value: Bitmap) = value.width * value.height * 4
    }

    fun cached(fit: PixelFit): Bitmap? = memory.get(fit)

    /** [source] in the pixels it shows in; null when it's best shown as it is. */
    suspend fun make(source: Bitmap, fit: PixelFit): Bitmap? {
        memory.get(fit)?.let { return it }
        if (!PixelNative.loaded) return null
        val (width, height) = fit.size(source.width, source.height) ?: return null
        if (width == source.width && height == source.height) return null
        return withContext(Dispatchers.Default) {
            // The picture's own pixels (one kept for the GPU has none to read).
            val pixels = if (source.config == Bitmap.Config.ARGB_8888) source
            else source.copy(Bitmap.Config.ARGB_8888, false) ?: return@withContext null
            ensureActive()
            val made = runCatching { Bitmap.createBitmap(width, height, Bitmap.Config.ARGB_8888, source.hasAlpha()) }.getOrNull()
                ?: return@withContext null
            val done = PixelNative.resample(pixels, made)
            if (pixels !== source) pixels.recycle()
            if (!done) return@withContext null
            // Handed to the GPU here, not in the frame it first shows in.
            val ready = made.copy(Bitmap.Config.HARDWARE, false)?.also { made.recycle() } ?: made.also { it.prepareToDraw() }
            memory.put(fit, ready)
            ready
        }
    }
}
