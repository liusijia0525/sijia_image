package com.sijia.flutter.sijia_image.image.texture;

import android.graphics.Bitmap;
import android.os.Build;

import com.sijia.flutter.sijia_image.loader.SJMultiFrameImage;

import java.util.Objects;
import java.util.function.BooleanSupplier;

import io.flutter.view.TextureRegistry;

/**
 * 外接纹理抽象类
 */
public abstract class SJImageTexture implements SJMultiFrameImage.OnFrameAvailableListener {
    private volatile BooleanSupplier mRenderingPaused = () -> true;

    /** 创建方绑定当前引擎的状态；未绑定前暂停绘制。 */
    public final void setBackgroundState(BooleanSupplier state) {
        mRenderingPaused = Objects.requireNonNull(state, "state");
    }

    /** V1/V2 的异步绘制和重试入口统一读取暂停条件。 */
    protected final boolean isRenderingPaused() {
        return mRenderingPaused.getAsBoolean();
    }

    /**
     * 工厂方法
     */
    public static SJImageTexture create(TextureRegistry textureRegistry, double scale, int viewWidth, int viewHeight,
            int bitmapWidth, int bitmapHeight) {
        // 当API小于33时，使用 V1（SurfaceTextureEntry）
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.TIRAMISU) {
            return new SJImageTextureV1(textureRegistry, scale, viewWidth, viewHeight, bitmapWidth, bitmapHeight);
        }
        return new SJImageTextureV2(textureRegistry, scale, viewWidth, viewHeight, bitmapWidth, bitmapHeight);
    }

    /**
     * 拷贝图片（处理兼容问题）
     */
    static Bitmap ensureBitmapForSurfaceDraw(Bitmap bitmap) {
        if (bitmap == null || bitmap.isRecycled()) {
            return null;
        }
        Bitmap.Config config = bitmap.getConfig();
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O && config == Bitmap.Config.HARDWARE) {
            return bitmap.copy(Bitmap.Config.ARGB_8888, false);
        }
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q && config == Bitmap.Config.RGBA_F16) {
            return bitmap.copy(Bitmap.Config.ARGB_8888, false);
        }
        return bitmap;
    }

    public abstract void dispose();

    public abstract long getTextureId();

    public abstract int getTextureWidth();

    public abstract int getTextureHeight();

    public abstract void draw(Bitmap bitmap, DrawCompletionCallback callback);

    public abstract void drawFirstFrame(SJMultiFrameImage source, DrawCompletionCallback callback);

    /**
     * 绘制完成回调
     */
    public interface DrawCompletionCallback {
        void onDrawCompletion(boolean ok);
    }
}
