package com.sijia.flutter.sijia_image.loader;

import android.content.Context;
import android.graphics.Bitmap;

import java.util.concurrent.atomic.AtomicInteger;

/**
 * 桥接代理
 */
public class SJImageLoader {
    /**
     * 加载图片
     */
    public static SJLoadImageDelegate loadImageDelegate;

    /**
     * 获取图片本地路径
     */
    public static SJGetImageLocalPathDelegate getImageLocalPathDelegate;

    /**
     * 加载图片
     */
    public interface SJLoadImageDelegate {
        void load(Context context, SJImageRequest request, SJLoadImageResponse response);

        void cancel(Context context, SJImageRequest request);
    }

    /**
     * 获取图片本地路径
     */
    public interface SJGetImageLocalPathDelegate {
        void getImageLocalPath(Context context, SJImageRequest request, SJGetImageLocalPathResponse response);
    }

    /**
     * 加载响应
     */
    public abstract static class SJLoadImageResponse {
        // 是否已经执行
        public final AtomicInteger executed = new AtomicInteger(0);

        /**
         * 多帧图片
         */
        abstract public void success(SJImageRequest request, SJMultiFrameImage aMultiFrameImage);

        /**
         * 加载成功
         */
        abstract public void success(SJImageRequest request, Bitmap bitmap);

        /**
         * 加载失败
         */
        abstract public void fail(SJImageRequest request, String error);
    }

    public abstract static class SJGetImageLocalPathResponse {
        // 是否已经执行
        public final AtomicInteger executed = new AtomicInteger(0);

        /**
         * 加载成功
         */
        abstract public void success(SJImageRequest request, String path);

        /**
         * 加载失败
         */
        abstract public void fail(SJImageRequest request, String error);
    }
}


