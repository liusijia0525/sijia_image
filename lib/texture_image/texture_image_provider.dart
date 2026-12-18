import 'package:sijia_image/utils/cancellable_image_stream_completer.dart';
import 'dart:async';
import 'package:flutter/foundation.dart';
import 'package:sijia_base_kit/sijia_base_kit.dart';
import 'package:sijia_image/image_platform_interface.dart';
import 'package:sijia_image/texture_image/texture_image_info.dart';
import 'package:sijia_image/utils/image_log.dart';
import 'package:sijia_image/utils/image_helper.dart';

const String tag = 'SJImage';
const String tag1 = 'SJTextureImageProvider';

/// Load image texture.
class SJTextureImageProvider extends ImageProvider<SJTextureImageProvider> {
  SJTextureImageProvider(
    this.url,
    this.width,
    this.height,
    this.scale, {
    this.onImageReady,
  });

  /// The image key
  final String requestId = SJUniqueKey.uuid();

  /// URL of the image to load.
  final String url;

  /// Maximum width of the loaded image.
  final int width;

  /// Maximum height of the loaded image.
  final int height;

  /// Scale of the image.
  final double scale;

  /// Callback when texture is ready
  final void Function()? onImageReady;

  /// 加载中
  bool _loading = false;
  bool get loading => _loading;

  /// 是否已释放
  bool _disposed = false;

  /// 已转交原生清理的当前纹理，重复释放等待同一次清理。
  Future<void>? _releasingTexture;

  /// 当前加载版本
  int _currentLoadVersion = 0;

  /// Texture{textureId, textureWidth, textureHeight}
  Map? texture;

  /// Is ready
  bool get isReady => (texture?.getInt('textureId') ?? -1) >= 0;

  /// 释放图片。
  /// 请求还没返回时不调用 release，下载继续跑完；结果回来后由 [load] 释放。
  Future<void> dispose() async {
    _disposed = true;
    _currentLoadVersion++;
    SJImageLog.d(
      'dispose()',
      {'requestId': requestId, 'url': url, 'hasTexture': texture != null},
      tag: tag,
      tag1: tag1,
    );
    await _releaseTexture();
    PaintingBinding.instance.imageCache.evict(this);
  }

  /// 释放已经返回的纹理。进行中的下载不在这里取消。
  Future<void> _releaseTexture() {
    if (texture == null) {
      return _releasingTexture ?? Future<void>.value();
    }
    // 先转移这一份纹理的所有权；后续重新申请的纹理仍有自己的释放责任。
    texture = null;
    final completion = Completer<void>();
    _releasingTexture = completion.future;
    unawaited(_releaseNativeTexture(completion));
    return completion.future;
  }

  Future<void> _releaseNativeTexture(Completer<void> completion) async {
    try {
      await SJImagePlatformInterface.instance.releaseImageTexture(requestId, url, width, height, scale);
    } catch (e) {
      SJImageLog.d('releaseTexture() error', {'requestId': requestId, 'url': url, 'error': '$e'}, tag: tag, tag1: tag1);
    } finally {
      if (identical(_releasingTexture, completion.future)) {
        _releasingTexture = null;
      }
      completion.complete();
    }
  }

  @override
  bool operator ==(Object other) {
    if (other.runtimeType != runtimeType) {
      return false;
    }
    if (other is SJTextureImageProvider) {
      return requestId == other.requestId && url == other.url && width == other.width && height == other.height && scale == other.scale;
    }
    return false;
  }

  @override
  int get hashCode => Object.hash(requestId, url, width, height, scale);

  @override
  Future<SJTextureImageProvider> obtainKey(ImageConfiguration configuration) {
    return SynchronousFuture<SJTextureImageProvider>(this);
  }

  // @override
  // ImageStreamCompleter loadBuffer(SJTextureImageProvider key, DecoderBufferCallback decode) {
  //   return OneFrameImageStreamCompleter(load());
  // }

  @override
  ImageStreamCompleter loadImage(SJTextureImageProvider key, ImageDecoderCallback decode) {
    return CancellableImageStreamCompleter(
      load(),
      isCancelled: () => _disposed,
    );
  }

  Future<ImageInfo> load() async {
    await SJImageHelper.ensureLifecycleObserver();
    SJImageLog.d('load()', {'requestId': requestId, 'url': url}, tag: tag, tag1: tag1);
    if (_disposed) {
      throw StateError('provider already disposed. requestId: $requestId, url: $url');
    }
    final int currentLoadVersion = ++_currentLoadVersion;

    /// Wait for the previous request to complete
    while (loading) {
      if (_disposed || currentLoadVersion != _currentLoadVersion) {
        throw StateError('provider disposed during loading. requestId: $requestId, url: $url');
      }
      await Future.delayed(const Duration(milliseconds: 100));
    }
    if (_disposed || currentLoadVersion != _currentLoadVersion) {
      throw StateError('provider invalid before request. requestId: $requestId, url: $url');
    }

    _loading = true;
    ImageInfo? imageInfo;
    try {
      texture ??= await SJImagePlatformInterface.instance.requestImageTexture(requestId, url, width, height, scale);
      if (_disposed || currentLoadVersion != _currentLoadVersion) {
        throw StateError('provider disposed after request. requestId: $requestId, url: $url');
      }

      int textureId = texture?.getInt('textureId') ?? -1;
      int textureWidth = texture?.getInt('textureWidth') ?? 0;
      int textureHeight = texture?.getInt('textureHeight') ?? 0;
      bool isMultiFrameImage = texture?.getBool('isMultiFrameImage') ?? false;
      if (!isReady) {
        throw Exception('requestImageTexture() failed: url=$url');
      }

      onImageReady?.call();
      if (_disposed || currentLoadVersion != _currentLoadVersion) {
        throw StateError('provider invalid before image creation. requestId: $requestId, url: $url');
      }
      imageInfo = await SJTextureImageInfoFactory.create(
        url: url,
        requestId: requestId,
        textureId: textureId,
        textureWidth: textureWidth,
        textureHeight: textureHeight,
        isMultiFrameImage: isMultiFrameImage,
        scale: scale,
      );
      if (_disposed || currentLoadVersion != _currentLoadVersion) {
        throw StateError('provider invalid after image creation. requestId: $requestId, url: $url');
      }
      return imageInfo;
    } catch (e) {
      imageInfo?.dispose();
      await _releaseTexture();
      SJImageLog.d('load() error', {'requestId': requestId, 'url': url}, tag: tag, tag1: tag1);
      rethrow;
    } finally {
      _loading = false;
    }
  }
}
