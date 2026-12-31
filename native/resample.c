// Pictures resized to exactly the pixels they show in: a cubic filter that
// covers every source pixel when the picture gets smaller, on linear light,
// so the dots and lines of a page keep an even tone.

#include "resample.h"

#include <math.h>
#include <pthread.h>
#include <stdlib.h>
#include <string.h>

#define CURVE 8192

static float to_linear[256];
static uint8_t from_linear[CURVE + 1];
static pthread_once_t tables_once = PTHREAD_ONCE_INIT;

static void make_tables(void) {
    for (int i = 0; i < 256; i++) {
        double v = i / 255.0;
        to_linear[i] = (float)(v <= 0.04045 ? v / 12.92 : pow((v + 0.055) / 1.055, 2.4));
    }
    for (int i = 0; i <= CURVE; i++) {
        double v = (double)i / CURVE;
        double s = v <= 0.0031308 ? v * 12.92 : 1.055 * pow(v, 1 / 2.4) - 0.055;
        from_linear[i] = (uint8_t)lround(s * 255);
    }
}

/// Catmull-Rom.
static double cubic(double t) {
    t = fabs(t);
    if (t < 1) return (1.5 * t - 2.5) * t * t + 1;
    if (t < 2) return ((-0.5 * t + 2.5) * t - 4) * t + 2;
    return 0;
}

typedef struct {
    int taps;
    int *first;     // the first source pixel of each output pixel
    float *weights; // [taps] for each output pixel
} Filter;

static void free_filter(Filter *f) {
    free(f->first);
    free(f->weights);
}

/// Every index in the source stays inside it (the edge pixels repeat).
static int make_filter(Filter *f, int source, int target) {
    double ratio = (double)source / target;
    double spread = ratio > 1 ? ratio : 1;
    int taps = (int)ceil(4 * spread) + 1;
    if (taps > source) taps = source;
    f->taps = taps;
    f->first = malloc(sizeof(int) * (size_t)target);
    f->weights = calloc((size_t)target * (size_t)taps, sizeof(float));
    if (!f->first || !f->weights) return 0;
    for (int i = 0; i < target; i++) {
        double center = (i + 0.5) * ratio - 0.5;
        int low = (int)ceil(center - 2 * spread);
        int high = (int)floor(center + 2 * spread);
        int start = low < 0 ? 0 : low;
        if (start > source - taps) start = source - taps;
        f->first[i] = start;
        float *w = f->weights + (size_t)i * (size_t)taps;
        double sum = 0;
        for (int k = low; k <= high; k++) sum += cubic((k - center) / spread);
        for (int k = low; k <= high; k++) {
            int at = k < 0 ? 0 : (k >= source ? source - 1 : k);
            int slot = at - start;
            if (slot < 0) slot = 0;
            if (slot >= taps) slot = taps - 1;
            w[slot] += (float)(cubic((k - center) / spread) / sum);
        }
    }
    return 1;
}

int aenht_resample(const uint8_t *src, int srcWidth, int srcHeight, int srcStride,
                   uint8_t *dst, int dstWidth, int dstHeight, int dstStride,
                   int firstRow, int lastRow) {
    if (!src || !dst || srcWidth < 1 || srcHeight < 1 || dstWidth < 1 || dstHeight < 1) return 0;
    if (srcStride < srcWidth * 4 || dstStride < dstWidth * 4) return 0;
    if (firstRow < 0) firstRow = 0;
    if (lastRow > dstHeight) lastRow = dstHeight;
    if (firstRow >= lastRow) return 1;
    pthread_once(&tables_once, make_tables);

    Filter across = {0}, down = {0};
    size_t floats = (size_t)dstWidth * 4;
    float *line = NULL, *rows = NULL, *sum = NULL;
    int *held = NULL;
    int ok = make_filter(&across, srcWidth, dstWidth) && make_filter(&down, srcHeight, dstHeight);
    if (ok) {
        line = malloc(sizeof(float) * (size_t)srcWidth * 4);
        rows = malloc(sizeof(float) * floats * (size_t)down.taps);
        sum = malloc(sizeof(float) * floats);
        held = malloc(sizeof(int) * (size_t)down.taps);
        ok = line && rows && sum && held;
    }
    if (ok) {
        for (int i = 0; i < down.taps; i++) held[i] = -1;
        for (int y = firstRow; y < lastRow; y++) {
            const float *wy = down.weights + (size_t)y * (size_t)down.taps;
            memset(sum, 0, sizeof(float) * floats);
            for (int t = 0; t < down.taps; t++) {
                float w = wy[t];
                if (w == 0) continue;
                int sy = down.first[y] + t;
                int slot = sy % down.taps;
                float *row = rows + (size_t)slot * floats;
                if (held[slot] != sy) {
                    // This source row at the new width, kept for the rows after.
                    held[slot] = sy;
                    const uint8_t *p = src + (size_t)sy * (size_t)srcStride;
                    for (int i = 0; i < srcWidth * 4; i++) line[i] = to_linear[p[i]];
                    for (int x = 0; x < dstWidth; x++) {
                        const float *wx = across.weights + (size_t)x * (size_t)across.taps;
                        const float *s = line + (size_t)across.first[x] * 4;
                        float c[4] = {0, 0, 0, 0};
                        for (int k = 0; k < across.taps; k++, s += 4) {
                            float v = wx[k];
                            for (int j = 0; j < 4; j++) c[j] += v * s[j];
                        }
                        memcpy(row + (size_t)x * 4, c, sizeof(c));
                    }
                }
                for (size_t i = 0; i < floats; i++) sum[i] += w * row[i];
            }
            uint8_t *out = dst + (size_t)y * (size_t)dstStride;
            for (size_t i = 0; i < floats; i++) {
                float v = sum[i] * CURVE + 0.5f;
                out[i] = from_linear[v <= 0 ? 0 : (v >= CURVE ? CURVE : (int)v)];
            }
        }
    }
    free(line);
    free(rows);
    free(sum);
    free(held);
    free_filter(&across);
    free_filter(&down);
    return ok;
}
