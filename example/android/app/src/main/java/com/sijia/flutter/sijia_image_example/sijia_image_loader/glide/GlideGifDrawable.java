package com.sijia.flutter.sijia_image_example.sijia_image_loader.glide;

import android.graphics.Bitmap;
import android.graphics.drawable.Drawable;
import android.os.Handler;
import android.os.Looper;

import androidx.annotation.NonNull;

import com.bumptech.glide.load.resource.gif.GifDrawable;

import com.sijia.flutter.sijia_image.loader.SJMultiFrameImage;

import java.lang.reflect.Field;
import java.lang.reflect.Method;

public class GlideGifDrawable extends SJMultiFrameImage implements Drawable.Callback {
    private static Field sGifState;
    private static Field sFrameLoader;
    private static Method sCurrentFrameMethod;

    static {
        try {
            sGifState = GifDrawable.class.getDeclaredField("state");
            sGifState.setAccessible(true);
            sFrameLoader = sGifState.getType().getDeclaredField("frameLoader");
            sFrameLoader.setAccessible(true);
            sCurrentFrameMethod = sFrameLoader.getType().getDeclaredMethod("getCurrentFrame");
            sCurrentFrameMethod.setAccessible(true);
        } catch (Throwable e1) {
            e1.printStackTrace();
        }
    }

    private final Handler mMainHandler = new Handler(Looper.getMainLooper());
    private final GifDrawable mGifDrawable;

    public GlideGifDrawable(GifDrawable gif) {
        mGifDrawable = gif;
    }

    @Override
    public void start() {
        try {
            if (mGifDrawable == null) {
                return;
            }
            synchronized (mGifDrawable) {
                if (mGifDrawable.isRunning()) {
                    return;
                }
                mGifDrawable.setCallback(this);
                mGifDrawable.start();
            }
        } catch (Exception e) {
            e.printStackTrace();
        }
    }

    @Override
    public void stop() {
        try {
            if (mGifDrawable == null) {
                return;
            }
            synchronized (mGifDrawable) {
                mGifDrawable.stop();
                mGifDrawable.setCallback(null);
            }
            // 清掉该 drawable 关联的所有已排队任务，防止切图后旧任务串到新请求。
            mMainHandler.removeCallbacksAndMessages(mGifDrawable);
        } catch (Exception e) {
            e.printStackTrace();
        }
    }

    @Override
    public int getWidth() {
        return mGifDrawable.getIntrinsicWidth();
    }

    @Override
    public int getHeight() {
        return mGifDrawable.getIntrinsicHeight();
    }

    @Override
    public int getFrameCount() {
        return mGifDrawable.getFrameCount();
    }

    @Override
    public int getFrameIndex() {
        return mGifDrawable.getFrameIndex();
    }

    @Override
    public Bitmap getFirstFrame() {
        return mGifDrawable.getFirstFrame();
    }

    @Override
    public Bitmap getCurrentFrame() {
        Bitmap bitmap = null;
        try {
            // Log.i(TAG, "getCurrentFrame: " + getFrameIndex() + "/" + getFrameCount());
            Object gifState = sGifState.get(mGifDrawable);
            Object frameLoader = sFrameLoader.get(gifState);
            bitmap = (Bitmap) sCurrentFrameMethod.invoke(frameLoader);
        } catch (Throwable t) {
            t.printStackTrace();
        }
        return bitmap;
    }

    /**
     * Drawable.Callback
     */
    @Override
    public void invalidateDrawable(@NonNull Drawable who) {
        if (onFrameAvailableListener != null) {
            final Bitmap bitmap = getCurrentFrame();
            if (bitmap != null) {
                onFrameAvailableListener.onFrameAvailable(bitmap);
            }
        }
    }

    /**
     * Drawable.Callback
     */
    @Override
    public void scheduleDrawable(@NonNull Drawable who, @NonNull Runnable what, long when) {
        mMainHandler.postAtTime(what, who, when);
    }

    /**
     * Drawable.Callback
     */
    @Override
    public void unscheduleDrawable(@NonNull Drawable who, @NonNull Runnable what) {
        mMainHandler.removeCallbacks(what, who);
    }
}
