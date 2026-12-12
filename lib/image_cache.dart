import 'package:sijia_base_kit/utils/data_parser/list_parser.dart';
import 'package:sijia_image/bytes_image/bytes_image_provider.dart';
import 'package:sijia_image/texture_image/texture_image_provider.dart';

class SJImageCache {
  /// Bytes
  static final List<CacheBytesImageProvider> _cacheBytesImageProvider = [];

  /// Texture
  static final List<CacheTextureImageProvider> _cacheTextureImageProvider = [];

  /// get Bytes image provider
  static SJBytesImageProvider getBytesImageProvider(SJBytesImageProvider provider) {
    // find
    CacheBytesImageProvider? cached = _cacheBytesImageProvider.findOrNull((item) {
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
    SJBytesImageProvider copied = SJBytesImageProvider(
      provider.url,
      provider.width,
      provider.height,
      provider.scale,
      isOneFrameImage: provider.isOneFrameImage,
    );
    _cacheBytesImageProvider.add(CacheBytesImageProvider(copied));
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
    // Bytes
    _cacheBytesImageProvider.removeWhere((item) =>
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
    // Bytes
    clearBytesCache();
    // Texture
    clearTextureCache();
  }

  /// clear Bytes
  static void clearBytesCache() {
    for (final CacheBytesImageProvider item in _cacheBytesImageProvider) {
      item.provider.dispose();
    }
    _cacheBytesImageProvider.clear();
  }

  /// clear Texture
  static void clearTextureCache() {
    for (final CacheTextureImageProvider item in _cacheTextureImageProvider) {
      item.provider.dispose();
    }
    _cacheTextureImageProvider.clear();
  }
}

/// Bytes
class CacheBytesImageProvider {
  CacheBytesImageProvider(this.provider);

  final SJBytesImageProvider provider;
}

/// Texture
class CacheTextureImageProvider {
  CacheTextureImageProvider(this.provider);

  final SJTextureImageProvider provider;
}
