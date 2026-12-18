package com.sijia.flutter.sijia_image.utils;

import android.graphics.Bitmap;
import android.graphics.Canvas;
import android.graphics.PixelFormat;
import android.graphics.drawable.Drawable;
import android.util.Log;

public class SJBitmapUtils {
    static {
        Log.d("sijia_image", "sijia_image loadLibrary start");
        System.loadLibrary("sijia_image");
        Log.d("sijia_image", "sijia_image loadLibrary end");
    }

    /**
     * 获取Bitmap的指针
     */
    public static native long getBitmapPixelsPtr(Bitmap bitmap);

    /**
     * 释放Bitmap的指针
     */
    public static native void releaseBitmapPixels(Bitmap bitmap);

    /**
     * Drawable --> Bitmap
     */
    public static Bitmap toBitmap(Drawable drawable) {
        // 获取Drawable宽高
        int width = drawable.getIntrinsicWidth();
        int height = drawable.getIntrinsicHeight();

        // 绘制Canvas需要先设置好Bounds
        drawable.setBounds(0, 0, width, height);

        // 获取drawable的颜色格式
        Bitmap.Config config = drawable.getOpacity() != PixelFormat.OPAQUE ? Bitmap.Config.ARGB_8888 : Bitmap.Config.RGB_565;

        // 创建Bitmap
        Bitmap bitmap = Bitmap.createBitmap(width, height, config);

        // 创建Canvas
        Canvas canvas = new Canvas(bitmap);

        // 将drawable绘制到Bitmap上
        drawable.draw(canvas);

        return bitmap;
    }
}
