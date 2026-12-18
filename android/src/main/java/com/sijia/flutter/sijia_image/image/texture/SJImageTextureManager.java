package com.sijia.flutter.sijia_image.image.texture;

import com.sijia.flutter.sijia_image.loader.SJImageRequest;

import java.util.HashMap;
import java.util.ArrayList;
import java.util.Iterator;
import java.util.List;
import java.util.Map;
import java.util.Objects;

/**
 * 纹理管理
 */
public class SJImageTextureManager {

    /**
     * 缓存
     */
    private static final Map<SJImageRequest, SJImageTexture> mCached = new HashMap<>();

    /**
     * 添加缓存
     */
    public static synchronized void put(SJImageRequest request, SJImageTexture texture) {
        if (request == null || texture == null) {
            return;
        }

        // Remove old request
        remove(request);

        // Put new request
        mCached.put(request, texture);

        // Print memory
        printMemoryInfo("put", request);
    }

    /**
     * 获取缓存
     */
    public static synchronized SJImageTexture get(SJImageRequest request) {
        for (Map.Entry<SJImageRequest, SJImageTexture> entry : mCached.entrySet()) {
            SJImageRequest imageRequest = entry.getKey();
            SJImageTexture imageTexture = entry.getValue();
            if (imageRequest.uniqueKey().equals(request.uniqueKey())) {
                return imageTexture;
            }
        }
        return null;
    }

    /**
     * 移除缓存
     */
    public static synchronized void remove(SJImageRequest request) {
        if (request == null) {
            return;
        }

        Iterator<Map.Entry<SJImageRequest, SJImageTexture>> iterator = mCached.entrySet().iterator();
        while (iterator.hasNext()) {
            Map.Entry<SJImageRequest, SJImageTexture> entry = iterator.next();
            SJImageRequest imageRequest = entry.getKey();
            SJImageTexture imageTexture = entry.getValue();
            if (imageRequest.uniqueKey().equals(request.uniqueKey())) {
                // 移除缓存
                iterator.remove();
                // 释放纹理
                imageTexture.dispose();
                break;
            }
        }

        // Print memory
        printMemoryInfo("remove", request);
    }

    /**
     * 清空缓存
     */
    public static synchronized void clear(String pluginId) {
        if (pluginId == null) {
            return;
        }

        // 先摘除旧资源，再调用外部 dispose；重入时新增的图片不属于本轮清理。
        List<SJImageTexture> removed = new ArrayList<>();
        Iterator<Map.Entry<SJImageRequest, SJImageTexture>> iterator = mCached.entrySet().iterator();
        while (iterator.hasNext()) {
            Map.Entry<SJImageRequest, SJImageTexture> entry = iterator.next();
            SJImageRequest imageRequest = entry.getKey();
            SJImageTexture imageTexture = entry.getValue();
            if (Objects.equals(imageRequest.pluginId, pluginId)) {
                // 移除缓存
                iterator.remove();
                removed.add(imageTexture);
            }
        }
        RuntimeException failure = null;
        for (SJImageTexture texture : removed) {
            try {
                texture.dispose();
            } catch (RuntimeException error) {
                if (failure == null)
                    failure = error;
                else if (failure != error)
                    failure.addSuppressed(error);
            }
        }
        if (failure != null)
            throw failure;
    }

    /**
     * 打印内存
     */
    private static void printMemoryInfo(String stage, SJImageRequest request) {
        /*
        final Runtime runtime = Runtime.getRuntime();
        // 总内存（MB）
        final int totalMB = (int) ((double) runtime.totalMemory() / 8 / 1024);
        // 空闲内存（MB）
        final int freeMB = (int) ((double) runtime.freeMemory() / 8 / 1024);
        // 已使用内存（MB）
        final int usedMB = totalMB - freeMB;
        // 已使用内存百分比
        final int usedPercentage = (int) ((double) usedMB * 100 / (double) totalMB);
        Log.d("SJImageTextureManager", "print-memory(" + stage + "): request=" + request.requestId);
        Log.d("SJImageTextureManager", "print-memory(" + stage + "): used=" + usedMB + "M" + "(" + usedPercentage + "%)" + ", max=" + totalMB + "M");
        */
    }
}
