package com.sijia.flutter.sijia_image_example.sijia_image_loader.glide;

import android.graphics.Bitmap;
import android.graphics.Canvas;
import android.graphics.Rect;
import android.graphics.drawable.AnimatedImageDrawable;
import android.graphics.drawable.Drawable;
import android.os.Build;
import android.os.Handler;
import android.os.Looper;
import android.os.SystemClock;

import androidx.annotation.NonNull;
import androidx.annotation.RequiresApi;

import com.sijia.flutter.sijia_image.loader.SJMultiFrameImage;

@RequiresApi(api = Build.VERSION_CODES.P)
public class GlideAnimatedImageDrawable extends SJMultiFrameImage implements Drawable.Callback {
    // Limit callback dispatch to around 60fps.
    private static final long MIN_FRAME_INTERVAL_MS = 16L;

    // 实际承载动画解码/推进的 Drawable。
    private final AnimatedImageDrawable mAnimatedImageDrawable;
    // 所有 schedule/unschedule 回调都在主线程 Handler 上执行。
    private final Handler mMainHandler = new Handler(Looper.getMainLooper());
    // 抓帧时需要串行，避免并发 draw 导致帧内容错乱。
    private final Object mFrameLock = new Object();
    // 保护分发状态（是否已调度、是否有待处理帧等）。
    private final Object mDispatchLock = new Object();
    // 是否已经挂了一个分发任务，避免重复 post。
    private boolean mDispatchScheduled = false;
    // 是否存在待分发的新帧信号（来自 invalidateDrawable）。
    private boolean mFramePending = false;


    // 最近一次抓到的帧，供 getCurrentFrame() 直接读取。
    private volatile Bitmap mCurrentFrame;
    // 最近一次需要抓取的 drawable，优先抓最新状态。
    private Drawable mPendingDrawable;
    // 上一次向外分发帧的时间，用于限频。
    private long mLastDispatchUptimeMs = 0L;

    private final Runnable mDispatchFrameRunnable = new Runnable() {
        @Override
        public void run() {
            Drawable drawable;
            synchronized (mDispatchLock) {
                mDispatchScheduled = false;
                if (!mFramePending) {
                    return;
                }
                mFramePending = false;
                drawable = mPendingDrawable != null ? mPendingDrawable : mAnimatedImageDrawable;
            }
            // 在分发任务里抓当前帧，避免在 invalidate 回调里做重活。
            Bitmap frame = captureCurrentFrame(drawable);
            SJMultiFrameImage.OnFrameAvailableListener listener = onFrameAvailableListener;
            if (listener != null && frame != null) {
                listener.onFrameAvailable(frame);
                mLastDispatchUptimeMs = SystemClock.uptimeMillis();
            }
            synchronized (mDispatchLock) {
                // 分发期间又来了新帧信号，继续拉起下一轮分发。
                if (mFramePending && !mDispatchScheduled) {
                    scheduleFrameDispatchLocked(0L);
                }
            }
        }
    };

    public GlideAnimatedImageDrawable(AnimatedImageDrawable drawable) {
        mAnimatedImageDrawable = drawable;
        mAnimatedImageDrawable.setCallback(this);
        mAnimatedImageDrawable.setRepeatCount(AnimatedImageDrawable.REPEAT_INFINITE);
    }

    @Override
    public void start() {
        try {
            if (!mAnimatedImageDrawable.isRunning()) {
                mAnimatedImageDrawable.start();
            }
        } catch (Throwable t) {
            t.printStackTrace();
        }
    }

    @Override
    public void stop() {
        try {
            mAnimatedImageDrawable.stop();
            synchronized (mDispatchLock) {
                mFramePending = false;
                mPendingDrawable = null;
                if (mDispatchScheduled) {
                    mMainHandler.removeCallbacks(mDispatchFrameRunnable);
                    mDispatchScheduled = false;
                }
            }
        } catch (Throwable t) {
            t.printStackTrace();
        }
    }

    @Override
    public Bitmap getFirstFrame() {
        return getCurrentFrame();
    }

    @Override
    public Bitmap getCurrentFrame() {
        Bitmap cachedFrame = mCurrentFrame;
        if (cachedFrame != null && !cachedFrame.isRecycled()) {
            return cachedFrame;
        }
        return captureCurrentFrame();
    }

    @Override
    public int getFrameIndex() {
        // AnimatedImageDrawable 没有公开当前帧索引 API.
        return 0;
    }

    @Override
    public int getFrameCount() {
        // AnimatedImageDrawable 没有公开总帧数 API.
        return 0;
    }

    @Override
    public int getWidth() {
        return mAnimatedImageDrawable.getIntrinsicWidth();
    }

    @Override
    public int getHeight() {
        return mAnimatedImageDrawable.getIntrinsicHeight();
    }

    @Override
    public void invalidateDrawable(@NonNull Drawable who) {
        if (onFrameAvailableListener == null) {
            return;
        }
        synchronized (mDispatchLock) {
            mFramePending = true;
            mPendingDrawable = who;
            if (mDispatchScheduled) {
                // 已有任务在路上，只更新“最新帧信号”，不重复调度。
                return;
            }
            long now = SystemClock.uptimeMillis();
            long nextTime = Math.max(now, mLastDispatchUptimeMs + MIN_FRAME_INTERVAL_MS);
            scheduleFrameDispatchLocked(nextTime - now);
        }
    }

    @Override
    public void scheduleDrawable(@NonNull Drawable who, @NonNull Runnable what, long when) {
        // AnimatedImageDrawable 内部使用 uptimeMillis 调度。
        // 这里必须透传 when 给 postAtTime，避免 currentTimeMillis 带来的时基偏差。
        mMainHandler.postAtTime(what, who, when);
    }

    @Override
    public void unscheduleDrawable(@NonNull Drawable who, @NonNull Runnable what) {
        mMainHandler.removeCallbacks(what, who);
    }

    private void scheduleFrameDispatchLocked(long delayMs) {
        mDispatchScheduled = true;
        long delay = Math.max(0L, delayMs);
        // 分发任务同样使用 uptime 基准，与 AnimatedImageDrawable 的调度时钟一致。
        mMainHandler.postAtTime(mDispatchFrameRunnable, this, SystemClock.uptimeMillis() + delay);
    }

    private Bitmap captureCurrentFrame() {
        return captureCurrentFrame(mAnimatedImageDrawable);
    }

    private Bitmap captureCurrentFrame(Drawable drawable) {
        synchronized (mFrameLock) {
            // 抓帧前保存 bounds，抓帧后恢复，避免影响外部真实绘制状态。
            Rect oldBoundsCopy = new Rect(drawable.getBounds());
            try {
                int width = drawable.getIntrinsicWidth();
                int height = drawable.getIntrinsicHeight();
                if (width <= 0 || height <= 0) {
                    return null;
                }

                drawable.setBounds(0, 0, width, height);

                Bitmap bitmap = Bitmap.createBitmap(width, height, Bitmap.Config.ARGB_8888);
                Canvas canvas = new Canvas(bitmap);
                drawable.draw(canvas);

                mCurrentFrame = bitmap;
                return bitmap;
            } catch (Throwable t) {
                t.printStackTrace();
                return null;
            } finally {
                drawable.setBounds(oldBoundsCopy);
            }
        }
    }
}
