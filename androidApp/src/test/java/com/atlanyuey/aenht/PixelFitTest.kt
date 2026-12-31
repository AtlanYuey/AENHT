package com.atlanyuey.aenht

import com.atlanyuey.aenht.core.PixelFit
import org.junit.Assert.assertEquals
import org.junit.Assert.assertNull
import org.junit.Test

class PixelFitTest {
    @Test fun aPageFillsItsRoomInWholePixels() {
        val (width, height) = PixelFit("", 1179, 2556).size(1280, 1820)!!
        assertEquals(1179, width)
        // As many pixels left above it as below.
        assertEquals(0, (2556 - height) % 2)
        assertEquals(1676.0, height.toDouble(), 1.0)
    }

    @Test fun smallPicturesStayAsTheyAre() {
        assertNull(PixelFit("", 1179, 2556).size(240, 340))
        assertNull(PixelFit("", 0, 2556).size(1280, 1820))
    }

    @Test fun rowsKeepTheListedShapeWhenItIsAboutRight() {
        assertEquals(0.7f, PixelFit.rowRatio(0.7f, 0.705f), 0f)
        assertEquals(0.9f, PixelFit.rowRatio(0.7f, 0.9f), 0f)
        assertEquals(0.7f, PixelFit.rowRatio(Float.NaN, null), 0f)
        assertEquals(1000 to PixelFit.rowHeight(1000, 0.7f), PixelFit("", 1000, null, 0.7f).size(1280, 1820))
        // A very long page has a height that can be laid out.
        assertEquals(200_000, PixelFit.rowHeight(1200, 0.001f))
    }
}
