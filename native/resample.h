// Pictures resized to exactly the pixels they show in (both apps).
#ifndef AENHT_RESAMPLE_H
#define AENHT_RESAMPLE_H

#include <stdint.h>

#ifdef __cplusplus
extern "C" {
#endif

/// Resizes [src] (8 bits a channel, 4 channels, sRGB curve; the order of the
/// channels doesn't matter) to [dstWidth] x [dstHeight], writing only the rows
/// from [firstRow] up to [lastRow] of [dst] (parts can run at the same time).
/// Returns 0 when there isn't enough memory or a size is wrong.
int aenht_resample(const uint8_t *src, int srcWidth, int srcHeight, int srcStride,
                   uint8_t *dst, int dstWidth, int dstHeight, int dstStride,
                   int firstRow, int lastRow);

#ifdef __cplusplus
}
#endif

#endif
