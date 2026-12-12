package com.sijia.flutter.sijia_image;

import android.os.Looper;
import android.util.Log;

import androidx.annotation.NonNull;

import com.sijia.flutter.sijia_base_kit.utils.AsyncThread;
import com.sijia.flutter.sijia_base_kit.utils.InMainThread;
import com.sijia.flutter.sijia_image.loader.SJImageLoader;

public final class SJImage {

    public static final String TAG = "SJImage";

    private SJImage() {
    }

    /**
     * 渲染线程
     */
    private final static AsyncThread mRenderThread = new AsyncThread("SijiaImageRenderThread", true);

    /**
     * 注册图片加载器
     */
    public static void registerLoadImageDelegate(@NonNull SJImageLoader.SJLoadImageDelegate delegate) {
        SJImageLoader.loadImageDelegate = delegate;
    }

    /**
     * 获取图片本地路径
     */
    public static void registerGetImageLocalPathDelegate(@NonNull SJImageLoader.SJGetImageLocalPathDelegate delegate) {
        SJImageLoader.getImageLocalPathDelegate = delegate;
    }

    /**
     * 运行在主线程
     */
    public static void runInMainThread(Runnable runnable) {
        InMainThread.run(runnable);
    }

    public static void delayInMainThread(long delayMillis, Runnable runnable) {
        InMainThread.delay(runnable, delayMillis);
    }

    /**
     * 运行在工作线程
     */
    public static void runInWorkThread(Runnable runnable) {
        // check
        if (runnable == null) {
            Log.e(TAG, "runInWorkThread: runnable is null");
            return;
        }

        // run
        if (mRenderThread.getHandler().getLooper() == Looper.myLooper()) {
            runnable.run();
        } else {
            mRenderThread.getHandler().post(runnable);
        }
    }
}
