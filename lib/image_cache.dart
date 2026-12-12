import 'package:sijia_base_kit/utils/data_parser/list_parser.dart';
import 'package:sijia_image/platform_image/platform_image_provider.dart';
import 'package:sijia_image/texture_image/texture_image_provider.dart';

class SJImageCache {
  /// Platform
  static final List<CachePlatformImageProvider> _cachePlatformImageProvider = [];

  /// Texture
  static final List<CacheTextureImageProvider> _cacheTextureImageProvider = [];

  /// get Platform image provider
  static SJPlatformImageProvider getPlatformImageProvider(SJPlatformImageProvider provider) {
    // find
    CachePlatformImageProvider? cached = _cachePlatformImageProvider.findOrNull((item) {
      return item.provider.url == provider.url &&
          item.provider.width == provider.width &&
          item.provider.height == provider.height &&
          item.provider.scale == provider.scale &&
          item.provider.isOneFrameImage == provider.isOneFrameImage;
    });
    if (cached != null) {
      return cached.provider;
    }

    // add copied
    SJPlatformImageProvider copied = SJPlatformImageProvider(
      provider.url,
      provider.width,
      provider.height,
      provider.scale,
      isOneFrameImage: provider.isOneFrameImage,
    );
    _cachePlatformImageProvider.add(CachePlatformImageProvider(copied));
    return copied;
  }

  /// get Texture image provider
  static SJTextureImageProvider getTextureImageProvider(SJTextureImageProvider provider) {
    // find
    CacheTextureImageProvider? cached = _cacheTextureImageProvider.findOrNull((item) {
      return item.provider.url == provider.url &&
          item.provider.width == provider.width &&
          item.provider.height == provider.height &&
          item.provider.scale == provider.scale;
    });
    if (cached != null) {
      return cached.provider;
    }

    // add copied
    SJTextureImageProvider copied = SJTextureImageProvider(
      provider.url,
      provider.width,
      provider.height,
      provider.scale,
    );

    _cacheTextureImageProvider.add(CacheTextureImageProvider(copied));
    return copied;
  }

  /// remove
  static void remove(SJTextureImageProvider provider) {
    // Platform
    _cachePlatformImageProvider.removeWhere((item) =>
        item.provider.url == provider.url &&
        item.provider.width == provider.width &&
        item.provider.height == provider.height &&
        item.provider.scale == provider.scale);
    // Texture
    _cacheTextureImageProvider.removeWhere((item) =>
        item.provider.url == provider.url &&
        item.provider.width == provider.width &&
        item.provider.height == provider.height &&
        item.provider.scale == provider.scale);
  }

  /// clear all
  static void clearAll() {
    // Platform
    clearPlatformCache();
    // Texture
    clearTextureCache();
  }

  /// clear Platform
  static void clearPlatformCache() {
    for (final CachePlatformImageProvider item in _cachePlatformImageProvider) {
      item.provider.dispose();
    }
    _cachePlatformImageProvider.clear();
  }

  /// clear Texture
  static void clearTextureCache() {
    for (final CacheTextureImageProvider item in _cacheTextureImageProvider) {
      item.provider.dispose();
    }
    _cacheTextureImageProvider.clear();
  }
}

/// Platform
class CachePlatformImageProvider {
  CachePlatformImageProvider(this.provider);

  final SJPlatformImageProvider provider;
}

/// Texture
class CacheTextureImageProvider {
  CacheTextureImageProvider(this.provider);

  final SJTextureImageProvider provider;
}
