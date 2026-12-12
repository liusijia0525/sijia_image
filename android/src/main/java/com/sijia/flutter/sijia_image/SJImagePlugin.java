package com.sijia.flutter.sijia_image;

import android.content.Context;
import android.graphics.Bitmap;
import android.os.Build;
import android.util.Log;

import androidx.annotation.NonNull;

import com.sijia.flutter.sijia_base_kit.SJFlutterLifecycle;
import com.sijia.flutter.sijia_base_kit.utils.InMainThread;
import com.sijia.flutter.sijia_base_kit.utils.SJMethodParser;
import com.sijia.flutter.sijia_image.image.bytes.SJImageBytes;
import com.sijia.flutter.sijia_image.image.bytes.SJImageBytesManager;
import com.sijia.flutter.sijia_image.image.texture.SJImageTexture;
import com.sijia.flutter.sijia_image.image.texture.SJImageTextureManager;
import com.sijia.flutter.sijia_image.loader.SJImageLoader;
import com.sijia.flutter.sijia_image.loader.SJImageRequest;
import com.sijia.flutter.sijia_image.loader.SJMultiFrameImage;

import java.lang.ref.WeakReference;
import java.util.ArrayList;
import java.util.HashMap;
import java.util.Map;
import java.util.UUID;
import java.util.concurrent.ConcurrentHashMap;
import java.util.concurrent.atomic.AtomicBoolean;

import io.flutter.embedding.engine.plugins.FlutterPlugin;
import io.flutter.embedding.engine.plugins.activity.ActivityAware;
import io.flutter.embedding.engine.plugins.activity.ActivityPluginBinding;
import io.flutter.plugin.common.MethodCall;
import io.flutter.plugin.common.MethodChannel;
import io.flutter.view.TextureRegistry;

/**
 * 管理当前引擎的图片请求、原生资源与 App / Activity 生命周期。
 * 绑定、请求登记及结果回复在主线程执行；加载器回调先限次，再切回主线程处理。
 */
public class SJImagePlugin implements FlutterPlugin, MethodChannel.MethodCallHandler, ActivityAware {
    public static final String TAG = "SJImagePlugin";

    // 引擎与通道。Context 保留至取消加载完成，解绑时不能提前清空。
    private Context mContext;
    private FlutterPluginBinding mBinding;
    private MethodChannel mMethodChannel;
    private WeakReference<TextureRegistry> mWeakTextureRegistry = new WeakReference<>(null);

    // 每轮绑定独立保存 App 状态；首次同步前和解绑后暂停。
    // 纹理只持有这份值状态，不持有插件、引擎或 Activity。
    private AtomicBoolean mAppInBackground = new AtomicBoolean(true);
    private final SJFlutterLifecycle mLifecycle = new SJFlutterLifecycle(
            background -> mAppInBackground.set(background), null
    );

    // 隔离各插件实例的图片资源；已交付的资源由 bytes / texture manager 持有。
    private final String mPluginId = UUID.randomUUID().toString();
    // 仅登记尚未回复的请求，以 SJPendingRequest 对象身份识别晚到回调。
    private final Map<String, SJPendingRequest> mRequestManager = new ConcurrentHashMap<>();

    public Context getContext() {
        return mContext;
    }

    @Override
    public void onAttachedToEngine(@NonNull FlutterPluginBinding binding) {
        if (mBinding == binding) {
            return;
        }
        clearEngine();
        if (mBinding != null) {
            return;
        }
        // 新绑定使用新状态，旧纹理持有的已暂停状态不会被新引擎恢复。
        mAppInBackground = new AtomicBoolean(true);
        mBinding = binding;
        try {
            mContext = binding.getApplicationContext();
            mWeakTextureRegistry = new WeakReference<>(binding.getTextureRegistry());
            mMethodChannel = new MethodChannel(binding.getBinaryMessenger(), "com.sijia.flutter/ImageMethodChannel");
            mMethodChannel.setMethodCallHandler(this);
            mLifecycle.onAttachedToEngine(binding);
        } catch (RuntimeException error) {
            if (mBinding == binding) {
                try {
                    clearEngine();
                } catch (RuntimeException cleanupError) {
                    if (cleanupError != error) {
                        error.addSuppressed(cleanupError);
                    }
                }
            }
            throw error;
        }
    }

    @Override
    public void onDetachedFromEngine(@NonNull FlutterPluginBinding binding) {
        if (mBinding == binding) {
            clearEngine();
        }
    }

    /**
     * 先终止旧绑定，再逐项释放；外部清理回调中重入的新绑定应保留。
     */
    private void clearEngine() {
        // 先暂停旧纹理并使旧请求回调失效，再清理宿主和图片资源。
        mAppInBackground.set(true);
        FlutterPluginBinding binding = mBinding;
        mBinding = null;
        RuntimeException failure = null;
        if (binding != null) {
            failure = cleanup(failure, () -> mLifecycle.onDetachedFromEngine(binding));
        }
        // 自定义宿主清理若重入绑定，新一轮已完成旧资源清理，保留新绑定。
        if (mBinding != null) {
            return;
        }
        MethodChannel channel = mMethodChannel;
        mMethodChannel = null;
        if (channel != null) {
            failure = cleanup(failure, () -> channel.setMethodCallHandler(null));
        }
        if (mBinding != null) {
            return;
        }
        mWeakTextureRegistry.clear();
        for (SJPendingRequest pending : new ArrayList<>(mRequestManager.values())) {
            failure = cleanup(failure, () -> cancelRequest(pending, "plugin is detached."));
            if (mBinding != null) {
                return;
            }
        }
        failure = cleanup(failure, () -> SJImageBytesManager.clear(mPluginId));
        if (mBinding != null) {
            return;
        }
        failure = cleanup(failure, () -> SJImageTextureManager.clear(mPluginId));
        if (mBinding != null) {
            return;
        }
        mContext = null;
        if (failure != null) {
            throw failure;
        }
    }

    @Override
    public void onAttachedToActivity(@NonNull ActivityPluginBinding binding) {
        mLifecycle.onAttachedToActivity(binding);
    }

    @Override
    public void onDetachedFromActivityForConfigChanges() {
        mLifecycle.onDetachedFromActivityForConfigChanges();
    }

    @Override
    public void onReattachedToActivityForConfigChanges(@NonNull ActivityPluginBinding binding) {
        mLifecycle.onReattachedToActivityForConfigChanges(binding);
    }

    @Override
    public void onDetachedFromActivity() {
        mLifecycle.onDetachedFromActivity();
    }

    @Override
    public void onMethodCall(@NonNull MethodCall call, @NonNull MethodChannel.Result result) {
        if (call.method == null) {
            result.notImplemented();
            return;
        }
        switch (call.method) {
            case "setAppInBackground":
                // 共享 Dart API 仍需应答；Android 的 App 状态统一来自 mLifecycle。
                result.success(mBinding != null);
                return;
            case "preload":
            case "getImageLocalPath":
            case "requestImageTexture":
            case "requestImageBytes":
            case "releaseImageTexture":
            case "releaseImageBytes":
                handleImageRequest(call, result);
                return;
            default:
                result.notImplemented();
        }
    }

    /**
     * 统一参数校验与请求分发；释放操作不受引擎、后台状态或尺寸参数限制。
     */
    private void handleImageRequest(MethodCall call, MethodChannel.Result result) {
        String method = call.method;
        SJImageRequest request = parseRequest(call);
        boolean release = "releaseImageTexture".equals(method) || "releaseImageBytes".equals(method);
        if (request.requestId.isEmpty() || (!release && (!Double.isFinite(request.scale) || request.scale <= 0
                || request.width < 0 || request.height < 0))) {
            result.success("preload".equals(method) ? false
                    : errorResponse(request, "invalid image request dimensions, scale or requestId."));
            return;
        }
        if (release) {
            releaseImage(request, "releaseImageTexture".equals(method));
            Map<String, Object> response = new HashMap<>();
            response.put("success", true);
            result.success(response);
        } else if (mBinding == null) {
            result.success("preload".equals(method) ? false : errorResponse(request, "plugin is detached."));
        } else if ("preload".equals(method)) {
            preload(request, result);
        } else if ("getImageLocalPath".equals(method)) {
            getImageLocalPath(request, result);
        } else if (mAppInBackground.get()) {
            result.success(errorResponse(request, "app is in background."));
        } else {
            loadImage(request, "requestImageTexture".equals(method), result);
        }
    }

    private SJImageRequest parseRequest(MethodCall call) {
        return new SJImageRequest(mPluginId,
                SJMethodParser.getString(call, "requestId", ""),
                SJMethodParser.getString(call, "url", ""),
                SJMethodParser.getInt(call, "width", 0),
                SJMethodParser.getInt(call, "height", 0),
                SJMethodParser.getDouble(call, "scale", 1.0),
                SJMethodParser.getString(call, "package", ""));
    }

    /**
     * 预加载不创建 bytes / texture 资源，允许在后台执行。
     */
    private void preload(SJImageRequest request, MethodChannel.Result result) {
        SJImageLoader.SJLoadImageDelegate delegate = SJImageLoader.loadImageDelegate;
        if (delegate == null) {
            result.success(false);
            return;
        }
        SJImageLoader.SJLoadImageResponse response = new SJImageLoader.SJLoadImageResponse() {
            private void finish(boolean success) {
                if (executed.getAndIncrement() == 0) {
                    InMainThread.run(() -> result.success(success));
                }
            }

            @Override
            public void success(SJImageRequest ignored, SJMultiFrameImage image) {
                finish(true);
            }

            @Override
            public void success(SJImageRequest ignored, Bitmap image) {
                finish(true);
            }

            @Override
            public void fail(SJImageRequest ignored, String message) {
                finish(false);
            }
        };
        try {
            delegate.load(mContext, request, response);
        } catch (RuntimeException exception) {
            response.fail(request, exception.toString());
        }
    }

    /**
     * 本地路径查询允许在后台执行，不创建解码图片或纹理资源。
     */
    private void getImageLocalPath(SJImageRequest request, MethodChannel.Result result) {
        SJImageLoader.SJGetImageLocalPathDelegate delegate = SJImageLoader.getImageLocalPathDelegate;
        if (delegate == null) {
            result.success(errorResponse(request, "getImageLocalPathDelegate is invalid."));
            return;
        }
        SJImageLoader.SJGetImageLocalPathResponse response = new SJImageLoader.SJGetImageLocalPathResponse() {
            private void finish(Map<String, Object> value) {
                if (executed.getAndIncrement() == 0) {
                    InMainThread.run(() -> result.success(value));
                }
            }

            @Override
            public void success(SJImageRequest ignored, String path) {
                Map<String, Object> value = new HashMap<>();
                value.put("requestId", request.requestId);
                value.put("requestUrl", request.url);
                value.put("path", path);
                finish(value);
            }

            @Override
            public void fail(SJImageRequest ignored, String message) {
                finish(errorResponse(request, message));
            }
        };
        try {
            delegate.getImageLocalPath(mContext, request, response);
        } catch (RuntimeException exception) {
            response.fail(request, exception.toString());
        }
    }

    /**
     * 登记请求后交给加载器；纹理和 bytes 共用取消、限次和晚到回调校验。
     */
    private void loadImage(SJImageRequest request, boolean texture, MethodChannel.Result result) {
        SJImageLoader.SJLoadImageDelegate delegate = SJImageLoader.loadImageDelegate;
        if (delegate == null) {
            result.success(errorResponse(request, "loadImageDelegate is invalid."));
            return;
        }
        if ((texture && SJImageTextureManager.get(request) != null)
                || (!texture && SJImageBytesManager.get(request) != null)) {
            result.success(errorResponse(request, "requestId still owns an image; release it before loading again."));
            return;
        }
        SJPendingRequest pending = new SJPendingRequest(request, texture, result);
        if (mRequestManager.putIfAbsent(request.requestId, pending) != null) {
            result.success(errorResponse(request, "requestId is already loading."));
            return;
        }
        SJImageLoader.SJLoadImageResponse response = new SJImageLoader.SJLoadImageResponse() {
            @Override
            public void success(SJImageRequest ignored, SJMultiFrameImage image) {
                if (executed.getAndIncrement() == 0) {
                    InMainThread.run(() -> onImageLoaded(pending, null, image));
                }
            }

            @Override
            public void success(SJImageRequest ignored, Bitmap image) {
                if (executed.getAndIncrement() == 0) {
                    InMainThread.run(() -> onImageLoaded(pending, image, null));
                }
            }

            @Override
            public void fail(SJImageRequest ignored, String message) {
                if (executed.getAndIncrement() == 0) {
                    InMainThread.run(() -> failRequest(pending, message));
                }
            }
        };
        try {
            delegate.load(mContext, request, response);
        } catch (RuntimeException exception) {
            response.fail(request, exception.toString());
        }
    }

    /**
     * 在主线程处理加载结果；动图的首帧也应在确认请求有效后再读取。
     */
    private void onImageLoaded(SJPendingRequest pending, Bitmap bitmap, SJMultiFrameImage animation) {
        if (!isCurrent(pending)) {
            return;
        }
        try {
            if (pending.texture) {
                drawTexture(pending, bitmap, animation);
            } else {
                deliverBytes(pending, animation == null ? bitmap : animation.getFirstFrame());
            }
        } catch (RuntimeException exception) {
            failRequest(pending, exception.toString());
        }
    }

    private void drawTexture(SJPendingRequest pending, Bitmap bitmap, SJMultiFrameImage animation) {
        TextureRegistry registry = mWeakTextureRegistry.get();
        if (registry == null || (animation == null && (bitmap == null || bitmap.isRecycled()))) {
            failRequest(pending, "textureRegistry or bitmap is invalid.");
            return;
        }
        SJImageRequest request = pending.request;
        // 动画的首帧可晚于尺寸就绪，由纹理已有的首帧重试处理。
        int width = animation == null ? bitmap.getWidth() : animation.getWidth();
        int height = animation == null ? bitmap.getHeight() : animation.getHeight();
        SJImageTexture texture = SJImageTexture.create(registry, request.scale, request.width, request.height, width,
                height);
        texture.setBackgroundState(mAppInBackground::get);
        pending.drawingTexture = texture;
        SJImageTextureManager.put(request, texture);
        SJImageTexture.DrawCompletionCallback callback = success ->
                onTextureDrawCompleted(pending, texture, animation != null, success);
        if (animation == null) {
            texture.draw(bitmap, callback);
        } else {
            texture.drawFirstFrame(animation, callback);
        }
    }

    private void onTextureDrawCompleted(SJPendingRequest pending, SJImageTexture texture,
                                        boolean multiFrame, boolean success) {
        if (!isCurrent(pending)) {
            return;
        }
        if (!success || texture.getTextureId() < 0 || texture.getTextureWidth() <= 0
                || texture.getTextureHeight() <= 0) {
            failRequest(pending, "drawing image texture failed.");
            return;
        }
        Map<String, Object> response = new HashMap<>();
        response.put("textureId", texture.getTextureId());
        response.put("textureWidth", texture.getTextureWidth());
        response.put("textureHeight", texture.getTextureHeight());
        response.put("isMultiFrameImage", multiFrame);
        // 首帧交付完成，后续由 manager / release 管理纹理。
        pending.drawingTexture = null;
        completeRequest(pending, response);
    }

    private void deliverBytes(SJPendingRequest pending, Bitmap source) {
        if (source == null || source.isRecycled()) {
            failRequest(pending, "bitmap is invalid.");
            return;
        }
        Bitmap bitmap = source;
        if (bitmap.getConfig() != Bitmap.Config.ARGB_8888) {
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O && bitmap.getConfig() == Bitmap.Config.HARDWARE) {
                failRequest(pending, "bitmap config HARDWARE is not supported.");
                return;
            }
            bitmap = bitmap.copy(Bitmap.Config.ARGB_8888, false);
        }
        if (bitmap == null) {
            failRequest(pending, "bitmap conversion failed.");
            return;
        }
        SJImageBytes bytes = new SJImageBytes(bitmap);
        SJImageBytesManager.put(pending.request, bytes);
        completeRequest(pending, bytes.toMap());
    }

    private boolean isCurrent(SJPendingRequest pending) {
        return !pending.completed && mBinding != null && mRequestManager.get(pending.request.requestId) == pending;
    }

    /**
     * 先终结请求并释放回调引用，再调用外部 Result，避免重入或晚到回调二次回复。
     */
    private MethodChannel.Result takeResult(SJPendingRequest pending) {
        if (pending.completed) {
            return null;
        }
        pending.completed = true;
        mRequestManager.remove(pending.request.requestId, pending);
        MethodChannel.Result callback = pending.result;
        pending.result = null;
        return callback;
    }

    private void completeRequest(SJPendingRequest pending, Map<String, Object> response) {
        MethodChannel.Result callback = takeResult(pending);
        if (callback != null) {
            callback.success(response);
        }
    }

    private void failRequest(SJPendingRequest pending, String message) {
        if (!isCurrent(pending)) {
            return;
        }
        MethodChannel.Result callback = takeResult(pending);
        try {
            disposeDrawing(pending);
        } finally {
            callback.success(errorResponse(pending.request, message));
        }
    }

    private void cancelRequest(SJPendingRequest pending, String message) {
        MethodChannel.Result callback = takeResult(pending);
        if (callback == null) {
            return;
        }
        // 先终结并清理，再回复；回复中重入的新请求不能被旧 cancel/release 清理。
        disposeDrawing(pending);
        cancelLoad(pending.request);
        callback.success(errorResponse(pending.request, message));
    }

    private void cancelLoad(SJImageRequest request) {
        SJImageLoader.SJLoadImageDelegate delegate = SJImageLoader.loadImageDelegate;
        if (delegate != null && mContext != null) {
            try {
                delegate.cancel(mContext, request);
            } catch (RuntimeException exception) {
                Log.e(TAG, "cancel image request", exception);
            }
        }
    }

    private void releaseImage(SJImageRequest request, boolean texture) {
        SJPendingRequest pending = mRequestManager.get(request.requestId);
        if (pending != null && pending.texture == texture && pending.request.uniqueKey().equals(request.uniqueKey())) {
            cancelRequest(pending, "image request was released.");
        } else {
            if (texture) {
                SJImageTextureManager.remove(request);
            } else {
                SJImageBytesManager.remove(request);
            }
            if (pending == null) {
                cancelLoad(request);
            }
        }
    }

    /**
     * 仅清理尚未交付的纹理；已交付资源由 manager 按请求或插件实例释放。
     */
    private void disposeDrawing(SJPendingRequest pending) {
        SJImageTexture texture = pending.drawingTexture;
        pending.drawingTexture = null;
        if (texture != null) {
            try {
                if (SJImageTextureManager.get(pending.request) == texture) {
                    SJImageTextureManager.remove(pending.request);
                } else {
                    texture.dispose();
                }
            } catch (RuntimeException exception) {
                Log.e(TAG, "dispose image texture", exception);
            }
        }
    }

    private static Map<String, Object> errorResponse(SJImageRequest request, String message) {
        Map<String, Object> response = new HashMap<>();
        response.put("requestId", request.requestId);
        response.put("requestUrl", request.url);
        response.put("error", message);
        return response;
    }

    /**
     * 一项清理失败不能跳过其它请求和资源，保留异常供调用方检查。
     */
    private static RuntimeException cleanup(RuntimeException failure, Runnable operation) {
        try {
            operation.run();
        } catch (RuntimeException error) {
            if (failure == null) {
                return error;
            }
            if (failure != error) {
                failure.addSuppressed(error);
            }
        }
        return failure;
    }

    /**
     * 尚未回复的请求。所有字段仅在主线程修改。
     */
    private static final class SJPendingRequest {
        final SJImageRequest request;
        final boolean texture;
        MethodChannel.Result result;
        SJImageTexture drawingTexture;
        boolean completed;

        SJPendingRequest(SJImageRequest request, boolean texture, MethodChannel.Result result) {
            this.request = request;
            this.texture = texture;
            this.result = result;
        }
    }
}
