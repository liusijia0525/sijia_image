package com.sijia.flutter.sijia_image_example;

import android.app.Application;
import android.content.Context;
import android.os.Build;
import android.os.Bundle;
import android.os.Environment;

import androidx.annotation.Nullable;
import androidx.lifecycle.Lifecycle;
import androidx.lifecycle.LifecycleEventObserver;
import androidx.lifecycle.ProcessLifecycleOwner;

import com.bumptech.glide.Glide;
import com.bumptech.glide.GlideBuilder;
import com.bumptech.glide.load.engine.cache.ExternalPreferredCacheDiskCacheFactory;
import com.bumptech.glide.load.engine.cache.InternalCacheDiskCacheFactory;
import com.bumptech.glide.load.engine.cache.LruResourceCache;

import com.sijia.flutter.sijia_base_kit.plugin.platform_info.SJPlatformInfoUtils;
import com.sijia.flutter.sijia_base_kit.plugin.platform_info.bridge.SJPlatformInfoBridge;
import com.sijia.flutter.sijia_base_kit.utils.InMainThread;
import com.sijia.flutter.sijia_image.SJImage;
import com.sijia.flutter.sijia_image.loader.SJImageLoader;
import com.sijia.flutter.sijia_image.loader.SJImageRequest;
import com.sijia.flutter.sijia_image_example.sijia_image_loader.SJGetImageLocalPath;
import com.sijia.flutter.sijia_image_example.sijia_image_loader.SJLoadImage;

import java.util.HashMap;
import java.util.Map;

import io.flutter.embedding.android.FlutterActivity;

public class MainActivity extends FlutterActivity {
    private static volatile boolean sGlideInitialized = false;
    private static LifecycleEventObserver mAppLifecycleObserver;

    @Override
    protected void onCreate(@Nullable Bundle savedInstanceState) {
        super.onCreate(savedInstanceState);
        initGlide();
        initSijiaImage();
        setupPlatformInfo(this.getApplication());
    }

    /**
     * Glide
     */
    private void initGlide() {
        if (sGlideInitialized) {
            return;
        }
        sGlideInitialized = true;
        // Glide 的缓存配置随进程存活，使用 Application Context，避免持有 Activity。
        final Context applicationContext = getApplicationContext();
        final GlideBuilder glideBuilder = new GlideBuilder();
        // 设置内存缓存大小为20mb
        int memoryCacheSize = 1024 * 1024 * 20; // 20mb
        // 设置内存缓存大小
        glideBuilder.setMemoryCache(new LruResourceCache(memoryCacheSize));
        // 设置硬盘缓存大小为200mb
        long diskCacheSize = 1024 * 1024 * 200; // 200mb
        // 根据SD卡是否可用选择是在内部缓存还是SD卡缓存
        if (Environment.getExternalStorageState().equals(Environment.MEDIA_MOUNTED)) {
            glideBuilder.setDiskCache(new ExternalPreferredCacheDiskCacheFactory(applicationContext, "glide_images", diskCacheSize));
        } else {
            glideBuilder.setDiskCache(new InternalCacheDiskCacheFactory(applicationContext, "glide_images", diskCacheSize));
        }
        Glide.init(applicationContext, glideBuilder);
    }

    /**
     * SJImage
     */
    private void initSijiaImage() {
        SJImage.registerLoadImageDelegate(new SJLoadImage());
        SJImage.registerGetImageLocalPathDelegate(new SJGetImageLocalPath());
    }

    /**
     * 平台信息
     */
    private static void setupPlatformInfo(Application application) {
        SJPlatformInfoBridge.delegate = new SJPlatformInfoBridge.SJPlatformInfoDelegate() {
            @Override
            public Map<Object, Object> getPlatformInfo() {
                Map<Object, Object> map = getDeviceInfo();
                return map;
            }

            @Override
            public Map<Object, Object> getDeviceInfo() {
                Map<Object, Object> map = new HashMap<>();
                map.put("deviceBrand", Build.BRAND != null ? Build.BRAND : "");
                map.put("deviceModel", Build.MODEL != null ? Build.MODEL : "");
                map.put("systemName", "Android");
                map.put("systemVersion", Build.VERSION.RELEASE != null ? Build.VERSION.RELEASE : "");
                return map;
            }

            @Override
            public Map<Object, Object> getUserInfo() {
                return new HashMap<>();
            }

            @Override
            public void updateUserInfo(Map<Object, Object> info) {
            }
        };

        // 监听后台事件
        InMainThread.run(() -> {
            if (mAppLifecycleObserver != null) {
                return;
            }
            Lifecycle lifecycle = ProcessLifecycleOwner.get().getLifecycle();
            LifecycleEventObserver observer = (source, event) -> {
                if (event == Lifecycle.Event.ON_START) {
                    SJPlatformInfoUtils.appEnterForeground();
                } else if (event == Lifecycle.Event.ON_STOP) {
                    SJPlatformInfoUtils.appEnterBackground();
                }
            };

            // 初始值
            try {
                // 已在前台时 addObserver 会补发 ON_START；失焦的 ON_PAUSE 不代表后台。
                mAppLifecycleObserver = observer;
                lifecycle.addObserver(observer);
                Lifecycle.State state = lifecycle.getCurrentState();
                if (state != Lifecycle.State.STARTED && state != Lifecycle.State.RESUMED) {
                    SJPlatformInfoUtils.appEnterBackground();
                } else {
                    SJPlatformInfoUtils.appEnterForeground();
                }
            } catch (RuntimeException error) {
                mAppLifecycleObserver = null;
                lifecycle.removeObserver(observer);
                throw error;
            }
        });
    }

}
