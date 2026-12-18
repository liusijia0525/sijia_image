#include <jni.h>
#include <android/log.h>
#include <android/bitmap.h>

#define LOGE(...) __android_log_print(ANDROID_LOG_ERROR, "sijia_image_jni", __VA_ARGS__)

extern "C"
JNIEXPORT jlong JNICALL Java_com_sijia_flutter_sijia_1image_utils_SJBitmapUtils_getBitmapPixelsPtr(
        JNIEnv *env,
        jclass clazz,
        jobject bitmap) {
    void *bitmapPtr;
    int ret = AndroidBitmap_lockPixels(env, bitmap, &bitmapPtr);
    if (ret < 0) {
        LOGE("AndroidBitmap_lockPixels failed : %d", ret);
        return 0;
    }
    return (jlong) bitmapPtr;
}

extern "C"
JNIEXPORT void JNICALL Java_com_sijia_flutter_sijia_1image_utils_SJBitmapUtils_releaseBitmapPixels(
        JNIEnv *env,
        jclass clazz,
        jobject bitmap) {
    int ret = AndroidBitmap_unlockPixels(env, bitmap);
    if (ret < 0) {
        LOGE("AndroidBitmap_unlockPixels failed : %d", ret);
    }
}