package com.sijia.flutter.sijia_image.image.texture;

import android.graphics.Bitmap;
import android.graphics.Canvas;
import android.graphics.Matrix;
import android.graphics.Paint;
import android.graphics.PorterDuff;
import android.graphics.PorterDuffXfermode;
import android.graphics.SurfaceTexture;
import android.os.Build;
import android.util.Log;
import android.view.Surface;

import com.sijia.flutter.sijia_image.SJImage;
import com.sijia.flutter.sijia_image.loader.SJMultiFrameImage;

import io.flutter.view.TextureRegistry;

/**
 * 外接纹理 (TextureRegistry.SurfaceTextureEntry)
 */
public class SJImageTextureV1 extends SJImageTexture {
    /**
     * 动图首帧渲染重试
     */
    private static final int FIRST_FRAME_RETRY_COUNT = 3;
    private static final long FIRST_FRAME_RETRY_DELAY_MS = 20L;

    /**
     * Flutter External Texture
     */
    private volatile TextureRegistry.SurfaceTextureEntry mSurfaceTextureEntry;
    private volatile Surface mSurface;
    private volatile boolean mIsDisposed = false;
    private final Object mLock = new Object();
    private final Paint mPainter = new Paint();
    private final PorterDuffXfermode mClearMode = new PorterDuffXfermode(PorterDuff.Mode.CLEAR);
    private final PorterDuffXfermode mDrawMode = new PorterDuffXfermode(PorterDuff.Mode.DST_OVER);
    private final Matrix mDrawMatrix = new Matrix();
    private final int mTextureWidth;
    private final int mTextureHeight;

    /**
     * 显示多帧图片
     */
    private volatile SJMultiFrameImage mMultiFrameImage;

    public SJImageTextureV1(TextureRegistry textureRegistry, double scale, int viewWidth, int viewHeight, int bitmapWidth,
            int bitmapHeight) {
        // Size & Scale
        SJImageTextureSize size = SJImageTextureSize.calculate(scale, viewWidth, viewHeight, bitmapWidth, bitmapHeight);
        mTextureWidth = size.width;
        mTextureHeight = size.height;
        mDrawMatrix.postScale(size.scaleX, size.scaleY, 0, 0);

        // Flutter External Texture
        mSurfaceTextureEntry = textureRegistry.createSurfaceTexture();
        mSurface = new Surface(mSurfaceTextureEntry.surfaceTexture());
        mSurfaceTextureEntry.surfaceTexture().setDefaultBufferSize(mTextureWidth, mTextureHeight);
    }

    /**
     * Dispose the texture.
     */
    public void dispose() {
        synchronized (mLock) {
            if (mIsDisposed) {
                return;
            }
            long textureId = getTextureId();
            Log.d("ImageTexture", "dispose: textureId=" + textureId);
            mIsDisposed = true;
            if (mMultiFrameImage != null) {
                mMultiFrameImage.onFrameAvailableListener = null;
                mMultiFrameImage.stop();
                mMultiFrameImage = null;
            }
            if (mSurface != null) {
                mSurface.release();
                mSurface = null;
            }
            if (mSurfaceTextureEntry != null) {
                mSurfaceTextureEntry.release();
                mSurfaceTextureEntry = null;
            }
        }
    }

    /**
     * Return the texture id.
     */
    public long getTextureId() {
        long textureId = -1;
        synchronized (mLock) {
            if (mSurfaceTextureEntry != null) {
                textureId = mSurfaceTextureEntry.id();
            }
        }
        return textureId;
    }

    /**
     * Return the texture width
     */
    public int getTextureWidth() {
        return mTextureWidth;
    }

    /**
     * Return the texture height.
     */
    public int getTextureHeight() {
        return mTextureHeight;
    }

    /**
     * Draw Bitmap to Texture
     */
    public void draw(Bitmap source, DrawCompletionCallback callback) {
        synchronized (mLock) {
            if (mIsDisposed || isRenderingPaused()) {
                notifyDrawCompletion(callback, false);
                return;
            }
        }
        // 在渲染线程执行
        SJImage.runInWorkThread(new Runnable() {
            @Override
            public void run() {
                final boolean ok = drawBitmapToSurface(source);
                if (callback != null) {
                    // 在主线程执行
                    SJImage.runInMainThread(new Runnable() {
                        @Override
                        public void run() {
                            synchronized (mLock) {
                                if (mIsDisposed || isRenderingPaused()) {
                                    callback.onDrawCompletion(false);
                                    return;
                                }
                                callback.onDrawCompletion(ok);
                            }
                        }
                    });
                }
            }
        });
    }

    /**
     * Draw Bitmap to Surface
     */
    private boolean drawBitmapToSurface(Bitmap source) {
        if (mIsDisposed || isRenderingPaused() || source == null || source.isRecycled()) {
            return false;
        }

        final Bitmap drawBitmap = ensureBitmapForSurfaceDraw(source);
        if (drawBitmap == null) {
            return false;
        }
        final Bitmap softwareCopyBitmap = drawBitmap != source ? drawBitmap : null;

        try {
            if (mSurfaceTextureEntry == null) {
                return false;
            }
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
                final SurfaceTexture surfaceTexture = mSurfaceTextureEntry.surfaceTexture();
                if (surfaceTexture.isReleased()) {
                    return false;
                }
            }

            final Surface surface = mSurface;
            if (surface == null || !surface.isValid()) {
                return false;
            }

            Canvas canvas = null;
            try {
                canvas = surface.lockCanvas(null);
                if (canvas != null) {
                    if (drawBitmap.isRecycled()) {
                        surface.unlockCanvasAndPost(canvas);
                        canvas = null;
                        return false;
                    }
                    mPainter.setXfermode(mClearMode);
                    canvas.drawPaint(mPainter);
                    mPainter.setXfermode(mDrawMode);
                    canvas.drawBitmap(drawBitmap, mDrawMatrix, mPainter);
                    return true;
                }
            } catch (Exception e) {
                e.printStackTrace();
            } finally {
                try {
                    if (canvas != null) {
                        surface.unlockCanvasAndPost(canvas);
                    }
                } catch (Exception e) {
                    e.printStackTrace();
                }
            }
            return false;
        } finally {
            if (softwareCopyBitmap != null) {
                softwareCopyBitmap.recycle();
            }
        }
    }

    /**
     * 绘制多帧图片的首帧
     */
    public void drawFirstFrame(SJMultiFrameImage source, DrawCompletionCallback callback) {
        synchronized (mLock) {
            if (mIsDisposed || isRenderingPaused()) {
                notifyDrawCompletion(callback, false);
                return;
            }
            // 多帧图片
            mMultiFrameImage = source;
            mMultiFrameImage.onFrameAvailableListener = this;

            // 启动动画
            mMultiFrameImage.start();
        }

        // 绘制首帧
        drawFirstFrameWithRetry(callback, 0);
    }

    private void drawFirstFrameWithRetry(DrawCompletionCallback callback, int retryCount) {
        Bitmap bitmap = null;
        synchronized (mLock) {
            if (mMultiFrameImage != null) {
                bitmap = mMultiFrameImage.getFirstFrame();
                if (bitmap == null || bitmap.isRecycled()) {
                    bitmap = mMultiFrameImage.getCurrentFrame();
                }
            }
        }
        if (bitmap == null || bitmap.isRecycled() || isRenderingPaused()) {
            if (!isRenderingPaused() && retryCount < FIRST_FRAME_RETRY_COUNT) {
                // 重试
                SJImage.delayInMainThread(FIRST_FRAME_RETRY_DELAY_MS, new Runnable() {
                    @Override
                    public void run() {
                        drawFirstFrameWithRetry(callback, retryCount + 1);
                    }
                });
            } else {
                // 失败
                if (callback != null) {
                    // 在主线程执行
                    SJImage.runInMainThread(new Runnable() {
                        @Override
                        public void run() {
                            callback.onDrawCompletion(false);
                        }
                    });
                }
            }
            return;
        }

        // 执行渲染

        draw(bitmap, new DrawCompletionCallback() {
            @Override
            public void onDrawCompletion(boolean ok) {
                synchronized (mLock) {
                    if (!ok && !mIsDisposed && !isRenderingPaused() && retryCount < FIRST_FRAME_RETRY_COUNT) {
                        // 重试
                        SJImage.delayInMainThread(FIRST_FRAME_RETRY_DELAY_MS, new Runnable() {
                            @Override
                            public void run() {
                                drawFirstFrameWithRetry(callback, retryCount + 1);
                            }
                        });
                        return;
                    }
                }

                // 完成
                if (callback != null) {
                    // 在主线程执行
                    SJImage.runInMainThread(new Runnable() {
                        @Override
                        public void run() {
                            callback.onDrawCompletion(ok);
                        }
                    });
                }
            }
        });
    }

    /**
     * 绘制多帧图片
     */
    @Override
    public void onFrameAvailable(Bitmap bitmap) {
        synchronized (mLock) {
            if (mIsDisposed || isRenderingPaused()) {
                return;
            }
        }
        draw(bitmap, null);
    }

    private void notifyDrawCompletion(DrawCompletionCallback callback, boolean ok) {
        if (callback == null) {
            return;
        }
        SJImage.runInMainThread(new Runnable() {
            @Override
            public void run() {
                callback.onDrawCompletion(ok);
            }
        });
    }
}
