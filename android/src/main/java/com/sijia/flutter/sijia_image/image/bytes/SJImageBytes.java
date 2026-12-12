package com.sijia.flutter.sijia_image.image.bytes;

import android.graphics.Bitmap;

import com.sijia.flutter.sijia_image.utils.SJBitmapUtils;

import java.util.HashMap;
import java.util.Map;

public class SJImageBytes {
    private static final int FLUTTER_PIXEL_FORMAT_RGBA8888 = 0;
    private static final int FLUTTER_PIXEL_FORMAT_BGRA8888 = 1;


    private Bitmap bitmap;
    private long pointer;
    private long length;
    private int width;
    private int height;
    private int rowBytes;
    private int flutterPixelFormat;

    public SJImageBytes(Bitmap bitmap) {
        this.bitmap = bitmap;
        this.pointer = SJBitmapUtils.getBitmapPixelsPtr(bitmap);
        this.length = bitmap.getByteCount();
        this.width = bitmap.getWidth();
        this.height = bitmap.getHeight();
        this.rowBytes = bitmap.getRowBytes();
        this.flutterPixelFormat = FLUTTER_PIXEL_FORMAT_RGBA8888;
    }

    /**
     * Dispose the texture.
     */
    public synchronized void dispose() {
        if (bitmap != null) {
            SJBitmapUtils.releaseBitmapPixels(bitmap);
            bitmap = null;
        }
        pointer = 0;
        length = 0;
        width = 0;
        height = 0;
        rowBytes = 0;
        flutterPixelFormat = FLUTTER_PIXEL_FORMAT_RGBA8888;
    }

    /**
     * to Map
     */
    public synchronized Map<String, Object> toMap() {
        Map<String, Object> map = new HashMap<>();
        map.put("pointer", pointer);
        map.put("length", length);
        map.put("width", width);
        map.put("height", height);
        map.put("rowBytes", rowBytes);
        map.put("flutterPixelFormat", flutterPixelFormat);
        return map;
    }
}
