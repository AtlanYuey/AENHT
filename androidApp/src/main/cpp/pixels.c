// A page's bitmap in exactly the pixels it shows in (see native/resample.h).

#include <android/bitmap.h>
#include <jni.h>

#include "../../../../native/resample.h"

JNIEXPORT jboolean JNICALL
Java_com_atlanyuey_aenht_core_PixelNative_resample(JNIEnv *env, jclass type, jobject source, jobject target) {
    (void)type;
    AndroidBitmapInfo from, to;
    if (AndroidBitmap_getInfo(env, source, &from) != ANDROID_BITMAP_RESULT_SUCCESS ||
        AndroidBitmap_getInfo(env, target, &to) != ANDROID_BITMAP_RESULT_SUCCESS ||
        from.format != ANDROID_BITMAP_FORMAT_RGBA_8888 || to.format != ANDROID_BITMAP_FORMAT_RGBA_8888) return JNI_FALSE;
    void *in = NULL, *out = NULL;
    if (AndroidBitmap_lockPixels(env, source, &in) != ANDROID_BITMAP_RESULT_SUCCESS) return JNI_FALSE;
    if (AndroidBitmap_lockPixels(env, target, &out) != ANDROID_BITMAP_RESULT_SUCCESS) {
        AndroidBitmap_unlockPixels(env, source);
        return JNI_FALSE;
    }
    int done = aenht_resample(in, (int)from.width, (int)from.height, (int)from.stride,
                              out, (int)to.width, (int)to.height, (int)to.stride, 0, (int)to.height);
    AndroidBitmap_unlockPixels(env, target);
    AndroidBitmap_unlockPixels(env, source);
    return done ? JNI_TRUE : JNI_FALSE;
}
