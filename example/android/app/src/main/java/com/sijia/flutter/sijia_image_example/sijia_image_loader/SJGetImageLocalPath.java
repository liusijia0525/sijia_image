package com.sijia.flutter.sijia_image_example.sijia_image_loader;

import android.content.Context;
import android.graphics.drawable.Drawable;
import android.net.Uri;
import android.util.Log;

import androidx.annotation.NonNull;
import androidx.annotation.Nullable;

import com.bumptech.glide.Glide;
import com.bumptech.glide.request.target.CustomTarget;
import com.bumptech.glide.request.transition.Transition;

import com.sijia.flutter.sijia_image.loader.SJImageLoader;
import com.sijia.flutter.sijia_image.loader.SJImageRequest;

import java.io.File;
import java.net.URI;

import io.flutter.embedding.engine.loader.FlutterLoader;

public class SJGetImageLocalPath implements SJImageLoader.SJGetImageLocalPathDelegate {
    private static final String TAG = "SJGetImageLocalPath";

    @Override
    public void getImageLocalPath(Context context, SJImageRequest request, SJImageLoader.SJGetImageLocalPathResponse response) {
        Log.i(TAG, "getImageLocalPath(), url=" + request.url);
        if (request.url.startsWith("http")) {
            loadNetworkImage(context, request, response);
        } else {
            loadLocalImage(context, request, response);
        }
    }

    private void loadNetworkImage(Context context, SJImageRequest request, SJImageLoader.SJGetImageLocalPathResponse response) {
        try {
            Log.i(TAG, "loadNetworkImage() url=" + request.url);
            new URI(request.url); // 检查url是否合法，不合法会抛出异常
            final Uri uri = Uri.parse(request.url);
            Glide
                    .with(context)
                    .downloadOnly()
                    .load(uri)
                    .into(new CustomTarget<File>(request.width, request.height) {
                        @Override
                        public void onResourceReady(@NonNull File resource, @Nullable Transition<? super File> transition) {
                            response.success(request, resource.getAbsolutePath());
                        }

                        @Override
                        public void onLoadCleared(@Nullable Drawable placeholder) {
                            response.fail(request, "Native加载失败: onLoadCleared");
                        }
                    });
        } catch (Exception e) {
            response.fail(request, "Native加载失败: " + e.getMessage());
            e.printStackTrace();
        }
    }

    private void loadLocalImage(Context context, SJImageRequest request, SJImageLoader.SJGetImageLocalPathResponse response) {
        try {
            Uri uri;
            if (request.url.startsWith("file://")) {
                uri = Uri.parse(request.url);
            } else if (request.url.startsWith("asset://")) {
                Log.i(TAG, "loadLocalImage(), asset has no filesystem path, url=" + request.url);
                response.success(request, "");
                return;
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
            String path = uri.getPath();
            Log.i(TAG, "loadLocalImage(), path=" + path);
            response.success(request, path);
        } catch (Exception e) {
            response.fail(request, "Native加载失败: " + e.getMessage());
            e.printStackTrace();
        }
    }
}
