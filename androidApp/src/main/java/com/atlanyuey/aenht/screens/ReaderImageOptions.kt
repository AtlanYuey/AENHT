package com.atlanyuey.aenht.screens

import android.content.Context
import android.graphics.Bitmap
import androidx.compose.ui.unit.IntSize
import coil3.SingletonImageLoader
import coil3.request.CachePolicy
import coil3.request.ImageRequest
import coil3.request.SuccessResult
import coil3.request.allowHardware
import coil3.request.transformations
import coil3.size.Precision
import coil3.size.Scale
import coil3.toBitmap
import com.atlanyuey.aenht.core.AutoCropTransformation
import com.atlanyuey.aenht.core.PixelFit
import com.atlanyuey.aenht.core.SrMode
import com.atlanyuey.aenht.core.SrModel
import com.atlanyuey.aenht.shared.reader.Spreads

internal data class ReaderPageInTurn(val index: Int, val pagesPerTurn: Int)

internal fun pagesInTurn(index: Int, count: Int, spreads: Spreads?): List<ReaderPageInTurn> {
    val pages = spreads?.pages(index) ?: listOfNotNull(index.takeIf { it in 0 until count })
    return pages.map { ReaderPageInTurn(it, pages.size) }
}

internal fun upcomingReaderPages(after: Int, count: Int, spreads: Spreads?, turns: Int = 2): List<ReaderPageInTurn> =
    (after + 1..after + turns).flatMap { pagesInTurn(it, count, spreads) }.distinctBy { it.index }

/**
 * Pages to have ready ahead of auto scroll at [secondsPerScreen]: about eight
 * seconds of it (two at least, ten at most), so a fast scroll never reaches a
 * page that is still being loaded or decoded.
 */
internal fun pagesAhead(autoScrolling: Boolean, secondsPerScreen: Double): Int {
    if (!autoScrolling || !secondsPerScreen.isFinite() || secondsPerScreen <= 0) return 2
    return kotlin.math.ceil(8 / secondsPerScreen).toInt().plus(1).coerceIn(2, 10)
}

internal data class ReaderImageOptions(
    val viewport: IntSize,
    val gapPixels: Int,
    val continuous: Boolean,
    val crop: Boolean,
    val mode: SrMode,
    val model: SrModel,
    /** Continuous with the pages side by side, all as high as the strip. */
    val sideways: Boolean = false,
) {
    fun target(pagesPerTurn: Int): IntSize = when {
        continuous && sideways -> IntSize(Int.MAX_VALUE, viewport.height)
        continuous -> IntSize(viewport.width, Int.MAX_VALUE)
        pagesPerTurn == 2 -> IntSize((viewport.width - gapPixels) / 2, viewport.height)
        else -> viewport
    }

    fun enhancementKey(data: Any): String = if (continuous) "$data|strip" else "$data|$crop"

    // A downsampled long image is not a low-resolution source.
    fun shouldEnhance(result: SuccessResult): Boolean =
        mode == SrMode.Always || (mode == SrMode.Auto && !(continuous && result.isSampled))

    /** The page with (about) all its pixels, for the picture made in just those it shows in. */
    suspend fun wholePage(context: Context, data: Any, pagesPerTurn: Int): Bitmap? {
        val loader = SingletonImageLoader.get(context)
        val shown = loader.execute(request(context, data, pagesPerTurn).build()) as? SuccessResult ?: return null
        if (!shown.isSampled) return shown.image.toBitmap()
        // Made smaller while it was read: read again without that, for this only.
        val whole = request(context, data, pagesPerTurn).size(4096, 16384).allowHardware(false)
            .memoryCachePolicy(CachePolicy.DISABLED).build()
        return ((loader.execute(whole) as? SuccessResult) ?: shown).image.toBitmap()
    }

    /** The pixels page [data] shows in: of the screen, or its part of the strip ([stripSize] pixels wide, or high when it goes sideways). */
    fun fit(data: Any, pagesPerTurn: Int, stripSize: Int, listedRatio: Float): PixelFit {
        val target = target(pagesPerTurn)
        val key = enhancementKey(data)
        return when {
            continuous && sideways -> PixelFit(key, null, stripSize, listedRatio)
            continuous -> PixelFit(key, stripSize, null, listedRatio)
            else -> PixelFit(key, target.width, target.height)
        }
    }

    fun request(context: Context, data: Any?, pagesPerTurn: Int): ImageRequest.Builder {
        // Of the strip: about as many pixels either way it goes.
        val width = if (continuous) (if (sideways) 8192 else 1400) else target(pagesPerTurn).width
        val height = if (continuous) (if (sideways) 2000 else 8192) else viewport.height
        return ImageRequest.Builder(context).data(data).scale(Scale.FIT).precision(Precision.INEXACT).apply {
            if (width > 0 && height > 0) size(width, height)
            if (mode != SrMode.Off) allowHardware(false)
            if (crop) transformations(AutoCropTransformation())
        }
    }
}
