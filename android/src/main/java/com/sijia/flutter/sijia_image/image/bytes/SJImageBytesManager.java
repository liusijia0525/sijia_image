package com.sijia.flutter.sijia_image.image.bytes;

import com.sijia.flutter.sijia_image.loader.SJImageRequest;

import java.util.Iterator;
import java.util.ArrayList;
import java.util.List;
import java.util.Map;
import java.util.Objects;
import java.util.concurrent.ConcurrentHashMap;

/**
 * 图片管理
 */
public class SJImageBytesManager {

    /**
     * 缓存
     */
    private static final Map<SJImageRequest, SJImageBytes> mCached = new ConcurrentHashMap<>();

    /**
     * 添加缓存
     */
    public static synchronized void put(SJImageRequest request, SJImageBytes imageBytes) {
        if (request == null || imageBytes == null) {
            return;
        }

        // Remove old request
        remove(request);

        // Put new request
        mCached.put(request, imageBytes);
    }

    /**
     * 获取缓存
     */
    public static synchronized SJImageBytes get(SJImageRequest request) {
        Iterator<Map.Entry<SJImageRequest, SJImageBytes>> iterator = mCached.entrySet().iterator();
        while (iterator.hasNext()) {
            Map.Entry<SJImageRequest, SJImageBytes> entry = iterator.next();
            SJImageRequest imageRequest = entry.getKey();
            SJImageBytes imageBytes = entry.getValue();
            if (imageRequest.uniqueKey().equals(request.uniqueKey())) {
                return imageBytes;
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

        Iterator<Map.Entry<SJImageRequest, SJImageBytes>> iterator = mCached.entrySet().iterator();
        while (iterator.hasNext()) {
            Map.Entry<SJImageRequest, SJImageBytes> entry = iterator.next();
            SJImageRequest imageRequest = entry.getKey();
            SJImageBytes imageBytes = entry.getValue();
            if (imageRequest.uniqueKey().equals(request.uniqueKey())) {
                // 移除缓存
                iterator.remove();
                // 先移出缓存再释放，避免同步回调删除重入的新资源。
                imageBytes.dispose();
                break;
            }
        }
    }

    /**
     * 清空缓存
     */
    public static synchronized void clear(String pluginId) {
        if (pluginId == null) {
            return;
        }

        // 先摘除旧资源，再调用外部 dispose；重入时新增的图片不属于本轮清理。
        List<SJImageBytes> removed = new ArrayList<>();
        Iterator<Map.Entry<SJImageRequest, SJImageBytes>> iterator = mCached.entrySet().iterator();
        while (iterator.hasNext()) {
            Map.Entry<SJImageRequest, SJImageBytes> entry = iterator.next();
            SJImageRequest imageRequest = entry.getKey();
            SJImageBytes imageBytes = entry.getValue();
            if (Objects.equals(imageRequest.pluginId, pluginId)) {
                // 移除缓存
                iterator.remove();
                removed.add(imageBytes);
            }
        }
        RuntimeException failure = null;
        for (SJImageBytes bytes : removed) {
            try {
                bytes.dispose();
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

}
