package com.sijia.flutter.sijia_image_example.sijia_image_loader;

import android.content.Context;
import android.graphics.Bitmap;
import android.graphics.drawable.AnimatedImageDrawable;
import android.graphics.drawable.BitmapDrawable;
import android.graphics.drawable.Drawable;
import android.net.Uri;
import android.os.Build;
import android.util.Log;

import androidx.annotation.Nullable;

import com.bumptech.glide.Glide;
import com.bumptech.glide.RequestBuilder;
import com.bumptech.glide.load.DataSource;
import com.bumptech.glide.load.engine.DiskCacheStrategy;
import com.bumptech.glide.load.engine.GlideException;
import com.bumptech.glide.load.resource.gif.GifDrawable;
import com.bumptech.glide.request.FutureTarget;
import com.bumptech.glide.request.RequestListener;
import com.bumptech.glide.request.target.Target;

import com.sijia.flutter.sijia_image.loader.SJImageLoader;
import com.sijia.flutter.sijia_image.loader.SJImageRequest;
import com.sijia.flutter.sijia_image.utils.SJBitmapUtils;
import com.sijia.flutter.sijia_image_example.sijia_image_loader.glide.GlideAnimatedImageDrawable;
import com.sijia.flutter.sijia_image_example.sijia_image_loader.glide.GlideGifDrawable;

import java.net.URI;
import java.util.HashMap;
import java.util.Map;

import io.flutter.embedding.engine.loader.FlutterLoader;

public class SJLoadImage implements SJImageLoader.SJLoadImageDelegate {
    private static final String TAG = "SJLoadImage";
    private final Map<String, FutureTarget<Drawable>> mRequestManager = new HashMap<>();

    @Override
    public void load(Context context, SJImageRequest request, SJImageLoader.SJLoadImageResponse response) {
        if (request.url.startsWith("http")) {
            loadNetworkImage(context, request, response);
        } else {
            loadLocalImage(context, request, response);
        }
    }

    @Override
    public void cancel(Context context, SJImageRequest request) {
        FutureTarget<Drawable> target = mRequestManager.remove(request.requestId);
        if (target != null) {
            Glide.with(context).clear(target);
        }
    }

    private static FutureTarget<Drawable> submit(RequestBuilder<Drawable> builder, SJImageRequest request) {
        if (request.width <= 0 && request.height <= 0) {
            return builder.submit();
        }
        // SJImageRequest already contains pixel bounds; scale must not multiply them again.
        // SIZE_ORIGINAL leaves an unspecified side unbounded; Glide preserves the aspect ratio.
        int width = request.width > 0 ? request.width : Target.SIZE_ORIGINAL;
        int height = request.height > 0 ? request.height : Target.SIZE_ORIGINAL;
        return builder.optionalCenterInside().submit(width, height);
    }

    private void loadNetworkImage(Context context, SJImageRequest request, SJImageLoader.SJLoadImageResponse response) {
        try {
            Log.d(TAG, "loadNetworkImage() url=" + request.url);
            new URI(request.url); // 检查url是否合法，不合法会抛出异常
            final Uri uri = Uri.parse(request.url);
            // 将网络加载策略从 DiskCacheStrategy.ALL 改为 DiskCacheStrategy.DATA，这样会只缓存原始数据，不再要求对 AnimatedImageDrawable 做结果编码，能避免这类失败。
            FutureTarget<Drawable> target = submit(Glide.with(context).asDrawable().diskCacheStrategy(DiskCacheStrategy.DATA).load(uri).listener(new RequestListener<Drawable>() {
                @Override
                public boolean onLoadFailed(@Nullable GlideException e, Object model, Target<Drawable> target, boolean isFirstResource) {
                    mRequestManager.remove(request.requestId);
                    response.fail(request, "Native加载失败: " + (e != null ? e.getMessage() : "null"));
                    return true;
                }

                @Override
                public boolean onResourceReady(Drawable resource, Object model, Target<Drawable> target, DataSource dataSource, boolean isFirstResource) {
                    mRequestManager.remove(request.requestId);
                    if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.P) {
                        if (resource instanceof AnimatedImageDrawable) {
                            GlideAnimatedImageDrawable animatedImageDrawable = new GlideAnimatedImageDrawable((AnimatedImageDrawable) resource);
                            response.success(request, animatedImageDrawable);
                            return true;
                        }
                    }
                    if (resource instanceof GifDrawable) {
                        GlideGifDrawable gif = new GlideGifDrawable((GifDrawable) resource);
                        response.success(request, gif);
                    } else if (resource instanceof BitmapDrawable) {
                        response.success(request, ((BitmapDrawable) resource).getBitmap());
                    } else {
                        Bitmap bitmap = SJBitmapUtils.toBitmap(resource);
                        if (bitmap != null) {
                            response.success(request, bitmap);
                        } else {
                            response.fail(request, "Native加载失败:  resource : " + resource);
                        }
                    }
                    return true;
                }
            }), request);
            mRequestManager.put(request.requestId, target);
        } catch (Exception e) {
            response.fail(request, "Native加载失败: " + e.getMessage());
            e.printStackTrace();
        }
    }

    private void loadLocalImage(Context context, SJImageRequest request, SJImageLoader.SJLoadImageResponse response) {
        try {
            if (request.url == null || request.url.isEmpty()) {
                response.fail(request, "Native加载失败: url为空");
                return;
            }

            // 加载本地图片
            Uri uri;
            if (request.url.startsWith("file://")) {
                uri = Uri.parse(request.url);
            } else if (request.url.startsWith("asset://")) {
                String path = request.url.substring(8);
                if (path.startsWith("/")) {
                    uri = Uri.parse("file:///android_asset" + path);
                } else {
                    uri = Uri.parse("file:///android_asset/" + path);
                }
            } else {
                FlutterLoader flutterLoader = new FlutterLoader();
                flutterLoader.startInitialization(context);
                flutterLoader.ensureInitializationComplete(context, null);
                String path;
                if (request.flutterPackageName != null && !request.flutterPackageName.isEmpty()) {
                    path = flutterLoader.getLookupKeyForAsset(request.url, request.flutterPackageName);
                } else {
                    path = flutterLoader.getLookupKeyForAsset(request.url);
                }
                uri = Uri.parse("file:///android_asset/" + path);
            }
            Log.i(TAG, "loadLocalImage(), uri=" + uri.toString());
            FutureTarget<Drawable> target = submit(Glide.with(context).asDrawable().load(uri).listener(new RequestListener<Drawable>() {
                @Override
                public boolean onLoadFailed(@Nullable GlideException e, Object model, Target<Drawable> target, boolean isFirstResource) {
                    mRequestManager.remove(request.requestId);
                    response.fail(request, "Native加载失败: " + (e != null ? e.getMessage() : "null"));
                    return true;
                }

                @Override
                public boolean onResourceReady(Drawable resource, Object model, Target<Drawable> target, DataSource dataSource, boolean isFirstResource) {
                    mRequestManager.remove(request.requestId);
                    if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.P) {
                        if (resource instanceof AnimatedImageDrawable) {
                            GlideAnimatedImageDrawable animatedImageDrawable = new GlideAnimatedImageDrawable((AnimatedImageDrawable) resource);
                            response.success(request, animatedImageDrawable);
                            return true;
                        }
                    }

                    if (resource instanceof GifDrawable) {
                        GlideGifDrawable gif = new GlideGifDrawable((GifDrawable) resource);
                        response.success(request, gif);
                    } else if (resource instanceof BitmapDrawable) {
                        response.success(request, ((BitmapDrawable) resource).getBitmap());
                    } else {
                        Bitmap bitmap = SJBitmapUtils.toBitmap(resource);
                        if (bitmap != null) {
                            response.success(request, bitmap);
                        } else {
                            response.fail(request, "Native加载失败:  resource : " + resource);
                        }
                    }
                    return true;
                }
            }), request);
            mRequestManager.put(request.requestId, target);
        } catch (Exception e) {
            response.fail(request, "Native加载失败: " + e.getMessage());
            e.printStackTrace();
        }
    }
}
