package com.sijia.flutter.sijia_image.loader;

/**
 * 加载请求
 */
public class SJImageRequest {

    /**
     * The identifier of the plugin that owns this request.
     */
    public final String pluginId;

    /**
     * The identifier of this request.
     */
    public final String requestId;

    /**
     * URL of the image to load.
     */
    public final String url;

    /**
     * Maximum width of the loaded image.
     */
    public final int width;

    /**
     * Maximum height of the loaded image.
     */
    public final int height;

    /**
     * Scale of the image.
     */
    public final double scale;

    /**
     * Flutter asset from package
     */
    public final String flutterPackageName;

    public SJImageRequest(String pluginId, String requestId, String url, int width, int height, double scale, String flutterPackageName) {
        this.pluginId = pluginId;
        this.requestId = requestId;
        this.url = url;
        this.width = width;
        this.height = height;
        this.scale = scale;
        this.flutterPackageName = flutterPackageName;
    }

    public String uniqueKey() {
        return pluginId + "^_^" + requestId + "^_^" + url + "^_^" + width + "^_^" + height + "^_^" + scale;
    }
}
