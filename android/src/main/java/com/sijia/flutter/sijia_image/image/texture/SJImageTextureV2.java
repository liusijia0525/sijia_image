package com.sijia.flutter.sijia_image.image.texture;

import android.graphics.Bitmap;
import android.graphics.Canvas;
import android.graphics.Matrix;
import android.graphics.Paint;
import android.graphics.PorterDuff;
import android.graphics.PorterDuffXfermode;
import android.view.Surface;

import com.sijia.flutter.sijia_image.SJImage;
import com.sijia.flutter.sijia_image.loader.SJMultiFrameImage;

import io.flutter.view.TextureRegistry;

/**
 * 外接纹理 (TextureRegistry.SurfaceProducer)
 */
public class SJImageTextureV2 extends SJImageTexture {
    /**
     * 渲染重试
     */
    private static final int RENDER_RETRY_COUNT = 3;
    private static final long RENDER_RETRY_DELAY_MS = 16L;

    /**
     * Flutter External Texture
     */
    private volatile TextureRegistry.SurfaceProducer mSurfaceProducer;
    /**
     * 第一次 getSurface() 就会创建 Surface，不会回调 onSurfaceAvailable。
     * 只有系统回收 Surface 之后，这个标志才会变成 false。
     */
    private volatile boolean mSurfaceAvailable = true;
    /**
     * 绘制线程正在使用 SurfaceProducer。dispose 必须等这次使用结束再 release。
     */
    private volatile boolean mProducerInUse = false;
    private volatile boolean mDrawQueued = false;
    private volatile boolean mDisposed = false;
    private final Object mLock = new Object();
    private final PorterDuffXfermode mClearMode = new PorterDuffXfermode(PorterDuff.Mode.CLEAR);
    private final PorterDuffXfermode mDrawMode = new PorterDuffXfermode(PorterDuff.Mode.DST_OVER);
    private final Paint mPainter = new Paint();
    private final Matrix mDrawMatrix = new Matrix();
    private final int mTextureWidth;
    private final int mTextureHeight;
    /**
     * 只保存本类拥有的快照。最新帧和每个待执行的绘制各持有一个引用。
     */
    private SJFrame mLastFrame;
    private long mFrameVersion = 0;
    private DrawCompletionCallback mPendingCallback;

    private static final class SJFrame {
        final Bitmap bitmap;
        final long version;
        int references = 1;

        SJFrame(Bitmap bitmap, long version) {
            this.bitmap = bitmap;
            this.version = version;
        }
    }

    /**
     * 只能在持有 mLock 时调用；不回收加载器或调用方提供的 Bitmap。
     */
    private void releaseFrameLocked(SJFrame frame) {
        if (frame != null && --frame.references == 0) {
            frame.bitmap.recycle();
        }
    }

    /**
     * 显示多帧图片
     */
    private volatile SJMultiFrameImage mMultiFrameImage;

    public SJImageTextureV2(TextureRegistry textureRegistry, double scale, int viewWidth, int viewHeight, int bitmapWidth,
                          int bitmapHeight) {
        // Size & Scale
        SJImageTextureSize size = SJImageTextureSize.calculate(scale, viewWidth, viewHeight, bitmapWidth, bitmapHeight);
        mDrawMatrix.postScale(size.scaleX, size.scaleY, 0, 0);
        mTextureWidth = size.width;
        mTextureHeight = size.height;

        // Flutter External Texture
        mSurfaceProducer = textureRegistry.createSurfaceProducer();
        mSurfaceProducer.setSize(mTextureWidth, mTextureHeight);
        mSurfaceProducer.setCallback(new TextureRegistry.SurfaceProducer.Callback() {
            @Override
            public void onSurfaceAvailable() {
                boolean startDraw = false;
                synchronized (mLock) {
                    mSurfaceAvailable = true;
                    if (!mDisposed && mLastFrame != null && !mDrawQueued) {
                        mDrawQueued = true;
                        startDraw = true;
                    }
                }
                if (startDraw) {
                    runDraw(0);
                }
            }

            @Override
            public void onSurfaceCleanup() {
                synchronized (mLock) {
                    mSurfaceAvailable = false;
                }
            }
        });
    }

    /**
     * Dispose the texture.
     */
    public void dispose() {
        final DrawCompletionCallback callback;
        final TextureRegistry.SurfaceProducer producerToRelease;
        synchronized (mLock) {
            if (mDisposed) {
                return;
            }
            mDisposed = true;
            callback = mPendingCallback;
            mPendingCallback = null;
            releaseFrameLocked(mLastFrame);
            mLastFrame = null;
            if (mMultiFrameImage != null) {
                mMultiFrameImage.onFrameAvailableListener = null;
                mMultiFrameImage.stop();
                mMultiFrameImage = null;
            }
            producerToRelease = mProducerInUse ? null : takeProducerLocked();
        }
        releaseProducerOnMainThread(producerToRelease);
        notifyDrawCompletion(callback, false);
    }

    /**
     * 只能在持有 mLock 时调用。
     */
    private TextureRegistry.SurfaceProducer takeProducerLocked() {
        final TextureRegistry.SurfaceProducer producer = mSurfaceProducer;
        mSurfaceProducer = null;
        return producer;
    }

    private void releaseProducerOnMainThread(final TextureRegistry.SurfaceProducer producer) {
        if (producer == null) {
            return;
        }
        SJImage.runInMainThread(new Runnable() {
            @Override
            public void run() {
                try {
                    producer.release();
                } catch (RuntimeException e) {
                    // 引擎可能在延迟释放执行前已经 detach。
                    e.printStackTrace();
                }
            }
        });
    }

    /**
     * Return the texture id.
     */
    public long getTextureId() {
        long textureId = -1;
        synchronized (mLock) {
            if (mSurfaceProducer != null) {
                textureId = mSurfaceProducer.id();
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
     * 同步复制调用方的 Bitmap，再异步绘制；调用方仍负责原 Bitmap 的生命周期。
     */
    public void draw(Bitmap bitmap, DrawCompletionCallback callback) {
        requestDraw(bitmap, callback);
    }

    /**
     * 同一时间只保留一次绘制。新的帧只更新待画内容，不再各自排一条重试链。
     */
    private void requestDraw(Bitmap bitmap, DrawCompletionCallback callback) {
        final boolean stopped;
        synchronized (mLock) {
            stopped = mDisposed || isRenderingPaused();
        }
        if (stopped) {
            notifyDrawCompletion(callback, false);
            return;
        }

        // 必须在帧回调返回前复制，不能把加载器借出的 Bitmap 交给异步队列。
        final Bitmap snapshot;
        try {
            snapshot = bitmap == null || bitmap.isRecycled()
                    ? null : bitmap.copy(Bitmap.Config.ARGB_8888, false);
        } catch (RuntimeException | OutOfMemoryError e) {
            e.printStackTrace();
            notifyDrawCompletion(callback, false);
            return;
        }
        if (snapshot == null) {
            notifyDrawCompletion(callback, false);
            return;
        }

        boolean accepted = false;
        boolean startDraw = false;
        synchronized (mLock) {
            if (!mDisposed && !isRenderingPaused()) {
                final SJFrame previous = mLastFrame;
                mLastFrame = new SJFrame(snapshot, ++mFrameVersion);
                releaseFrameLocked(previous);
                accepted = true;
                if (callback != null && mPendingCallback == null) {
                    mPendingCallback = callback;
                }
                if (mSurfaceAvailable && !mDrawQueued) {
                    mDrawQueued = true;
                    startDraw = true;
                }
            }
        }
        if (!accepted) {
            snapshot.recycle();
            notifyDrawCompletion(callback, false);
            return;
        }
        if (startDraw) {
            runDraw(0);
        }
    }

    private void runDraw(final int retry) {
        final SJFrame frame;
        synchronized (mLock) {
            frame = mLastFrame;
            if (frame != null) {
                frame.references++;
            }
        }
        SJImage.runInWorkThread(new Runnable() {
            @Override
            public void run() {
                final boolean success;
                try {
                    success = drawBitmapToSurface(frame == null ? null : frame.bitmap);
                } finally {
                    synchronized (mLock) {
                        releaseFrameLocked(frame);
                    }
                }
                SJImage.runInMainThread(new Runnable() {
                    @Override
                    public void run() {
                        DrawCompletionCallback callback = null;
                        boolean drawAgain = false;
                        synchronized (mLock) {
                            boolean stopped = mDisposed || !mSurfaceAvailable || isRenderingPaused();
                            if (!success && !stopped && retry < RENDER_RETRY_COUNT) {
                                runDraw(retry + 1);
                                return;
                            }
                            mDrawQueued = false;
                            callback = mPendingCallback;
                            mPendingCallback = null;
                            if (!stopped && mLastFrame != null
                                    && (frame == null || mLastFrame.version != frame.version)) {
                                mDrawQueued = true;
                                drawAgain = true;
                            }
                        }
                        notifyDrawCompletion(callback, success && !mDisposed);
                        if (drawAgain) {
                            runDraw(0);
                        }
                    }
                });
            }
        });
    }

    private void notifyDrawCompletion(final DrawCompletionCallback callback, final boolean ok) {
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

    /**
     * Draw Bitmap to Surface
     */
    private boolean drawBitmapToSurface(Bitmap source) {
        if (source == null || source.isRecycled()) {
            return false;
        }
        final TextureRegistry.SurfaceProducer producer;
        synchronized (mLock) {
            if (mDisposed || mSurfaceProducer == null) {
                return false;
            }
            producer = mSurfaceProducer;
            mProducerInUse = true;
        }

        Bitmap softwareCopyBitmap = null;
        Surface surface = null;
        Canvas canvas = null;
        boolean success = false;
        try {
            final Bitmap drawBitmap = ensureBitmapForSurfaceDraw(source);
            if (drawBitmap == null) {
                return false;
            }
            if (drawBitmap != source) {
                softwareCopyBitmap = drawBitmap;
            }
            surface = producer.getSurface();
            if (surface == null || !surface.isValid()) {
                return false;
            }
            canvas = surface.lockCanvas(null);
            if (canvas == null || drawBitmap.isRecycled()) {
                return false;
            }
            mPainter.setXfermode(mClearMode);
            canvas.drawPaint(mPainter);
            mPainter.setXfermode(mDrawMode);
            canvas.drawBitmap(drawBitmap, mDrawMatrix, mPainter);
            surface.unlockCanvasAndPost(canvas);
            canvas = null;
            success = true;
        } catch (Exception e) {
            e.printStackTrace();
        } finally {
            if (canvas != null && surface != null) {
                try {
                    surface.unlockCanvasAndPost(canvas);
                } catch (Exception e) {
                    e.printStackTrace();
                    success = false;
                }
            }
            if (softwareCopyBitmap != null) {
                softwareCopyBitmap.recycle();
            }
            final TextureRegistry.SurfaceProducer producerToRelease;
            synchronized (mLock) {
                mProducerInUse = false;
                producerToRelease = mDisposed ? takeProducerLocked() : null;
            }
            releaseProducerOnMainThread(producerToRelease);
        }
        return success;
    }

    /**
     * 绘制多帧图片的首帧
     */
    public void drawFirstFrame(SJMultiFrameImage source, DrawCompletionCallback callback) {
        synchronized (mLock) {
            if (mDisposed || isRenderingPaused()) {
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
        if (bitmap == null || bitmap.isRecycled() || mDisposed || isRenderingPaused()) {
            if (!mDisposed && !isRenderingPaused() && retryCount < RENDER_RETRY_COUNT) {
                // 重试
                SJImage.delayInMainThread(RENDER_RETRY_DELAY_MS, new Runnable() {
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

        // 渲染
        draw(bitmap, new DrawCompletionCallback() {
            @Override
            public void onDrawCompletion(boolean ok) {
                if (callback != null) {
                    callback.onDrawCompletion(ok);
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
            if (mDisposed || isRenderingPaused()) {
                return;
            }
        }
        draw(bitmap, null);
    }
}
