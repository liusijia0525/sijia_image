package com.sijia.flutter.sijia_image.loader;

import android.graphics.Bitmap;

/**
 * 加载多帧图片
 */
public abstract class SJMultiFrameImage {

    /**
     * 可用帧监听
     */
    public SJMultiFrameImage.OnFrameAvailableListener onFrameAvailableListener = null;

    /**
     * 开始播放
     */
    public abstract void start();

    /**
     * 停止播放
     */
    public abstract void stop();

    /**
     * 获取第一帧
     */
    public abstract Bitmap getFirstFrame();

    /**
     * 获取当前帧
     */
    public abstract Bitmap getCurrentFrame();

    /**
     * 获取当前帧
     */
    public abstract int getFrameIndex();

    /**
     * 获取帧数
     */
    public abstract int getFrameCount();

    /**
     * 图片宽度
     */
    public abstract int getWidth();

    /**
     * 图片高度
     */
    public abstract int getHeight();

    /**
     * 帧可用监听
     */
    public interface OnFrameAvailableListener {
        /**
         * bitmap 由加载器管理，回调返回前须保持有效且内容不变。
         * 接收方如需异步使用，应在回调内复制或持有资源，不能直接回收 bitmap。
         */
        void onFrameAvailable(Bitmap bitmap);
    }
}
