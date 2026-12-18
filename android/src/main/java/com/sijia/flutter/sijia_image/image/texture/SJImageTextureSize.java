package com.sijia.flutter.sijia_image.image.texture;

/**
 * V1 / V2 共用的纹理像素尺寸；请求宽高是上限，0 表示未指定。
 */
final class SJImageTextureSize {
    static final int MAX_RESIZE_WIDTH = 1920;
    static final int MAX_RESIZE_HEIGHT = 1920;

    final int width;
    final int height;
    final float scaleX;
    final float scaleY;

    private SJImageTextureSize(int width, int height, int bitmapWidth, int bitmapHeight) {
        this.width = width;
        this.height = height;
        // 使用实际整数尺寸，避免极小 scale 转为 float 后归零，或取整后裁掉边缘。
        scaleX = (float) ((double) width / bitmapWidth);
        scaleY = (float) ((double) height / bitmapHeight);
    }

    static SJImageTextureSize calculate(double scale, int viewWidth, int viewHeight, int bitmapWidth, int bitmapHeight) {
        if (!Double.isFinite(scale) || scale <= 0.0 || viewWidth < 0 || viewHeight < 0 || bitmapWidth <= 0 || bitmapHeight <= 0) {
            throw new IllegalArgumentException("Invalid image dimensions or scale");
        }

        double ratio = scale;
        if (scale >= 1.0 && bitmapWidth > 120 && bitmapHeight > 120) {
            // 大图按目标上限缩小，不因 scale >= 1 放大；保留原小图缩放行为。
            ratio = 1.0;
        }
        ratio = Math.min(ratio, (double) MAX_RESIZE_WIDTH / bitmapWidth);
        ratio = Math.min(ratio, (double) MAX_RESIZE_HEIGHT / bitmapHeight);
        if (viewWidth > 0) {
            ratio = Math.min(ratio, (double) viewWidth / bitmapWidth);
        }
        if (viewHeight > 0) {
            ratio = Math.min(ratio, (double) viewHeight / bitmapHeight);
        }

        // 在乘法前限制比例；窄长图或极小 scale 的短边至少保留一个像素。
        int width = Math.max(1, Math.min(MAX_RESIZE_WIDTH, (int) (ratio * bitmapWidth)));
        int height = Math.max(1, Math.min(MAX_RESIZE_HEIGHT, (int) (ratio * bitmapHeight)));
        return new SJImageTextureSize(width, height, bitmapWidth, bitmapHeight);
    }
}
