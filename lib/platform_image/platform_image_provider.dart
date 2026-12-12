import 'package:sijia_image/utils/cancellable_image_stream_completer.dart';
import 'dart:async';
import 'dart:io';
import 'dart:ui' as ui;
import 'dart:ffi' as ffi;
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart' show rootBundle;
import 'package:sijia_base_kit/sijia_base_kit.dart';
import 'package:sijia_image/image_platform_interface.dart';
import 'package:sijia_image/utils/image_log.dart';
import 'package:sijia_image/utils/image_helper.dart';
import 'package:flutter_cache_manager/flutter_cache_manager.dart';

const String tag = 'SJImage';
const String tag1 = 'SJPlatformImageProvider';

/// Load image on IO platforms.
class SJPlatformImageProvider extends ImageProvider<SJPlatformImageProvider> {
  SJPlatformImageProvider(
    this.url,
    this.width,
    this.height,
    this.scale, {
    this.isOneFrameImage = true,
    this.onImageReady,
  }) : super();

  /// The default cache manager used for image caching.
  static DefaultCacheManager defaultCacheManager = DefaultCacheManager();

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

  /// Loader type
  final bool isOneFrameImage;

  /// Callback when texture is ready
  final void Function()? onImageReady;

  /// 加载中
  bool _loading = false;
  bool get loading => _loading;

  /// 是否已释放
  bool _disposed = false;

  /// 当前加载版本
  int _currentLoadVersion = 0;

  /// 释放图片
  void dispose() {
    _loading = false;
    _disposed = true;
    _currentLoadVersion++;
    SJImageLog.d('dispose()', {'requestId': requestId, 'url': url}, tag: tag, tag1: tag1);
    PaintingBinding.instance.imageCache.evict(this);
  }

  @override
  bool operator ==(Object other) {
    if (other.runtimeType != runtimeType) {
      return false;
    }
    if (other is SJPlatformImageProvider) {
      return requestId == other.requestId && url == other.url && width == other.width && height == other.height && scale == other.scale;
    }
    return false;
  }

  @override
  int get hashCode => Object.hash(requestId, url, width, height, scale);

  @override
  Future<SJPlatformImageProvider> obtainKey(ImageConfiguration configuration) {
    return SynchronousFuture<SJPlatformImageProvider>(this);
  }

  @override
  ImageStreamCompleter loadImage(SJPlatformImageProvider key, ImageDecoderCallback decode) {
    if (isOneFrameImage) {
      SJImageLog.d('loadOneFrameImage()', {'requestId': requestId, 'url': url}, tag: tag, tag1: tag1);

      /// One-frame image
      return CancellableImageStreamCompleter(
        loadOneFrameImage(),
        isCancelled: () => _disposed,
      );
    } else {
      SJImageLog.d('loadMultiFrameImage()', {'requestId': requestId, 'url': url}, tag: tag, tag1: tag1);

      /// Multi-frame image
      final streamChunkEvents = StreamController<ImageChunkEvent>();
      final codec = loadMultiFrameImage(key, decode, streamChunkEvents);
      final imageStreamCompleter = CancellableMultiFrameImageStreamCompleter(
        isCancelled: () => _disposed,
        codec: codec,
        scale: key.scale,
        chunkEvents: streamChunkEvents.stream,
        informationCollector: () => <DiagnosticsNode>[
          DiagnosticsProperty<SJPlatformImageProvider>('Image key', key),
          DiagnosticsProperty<ImageProvider>('Image provider', this),
          DiagnosticsProperty<String>('Image url', url),
        ],
      );
      // 先让流接管异步 codec，再释放保活；无监听者的流也会清理晚到的 codec。
      final handle = imageStreamCompleter.keepAlive();
      codec.then<void>((_) => handle.dispose(), onError: (Object error, StackTrace stack) => handle.dispose());
      return imageStreamCompleter;
    }
  }

  Future<ImageInfo> loadOneFrameImage() async {
    await SJImageHelper.ensureLifecycleObserver();
    SJImageLog.d('loadOneFrameImage()', {'requestId': requestId, 'url': url}, tag: tag, tag1: tag1);
    if (_disposed) {
      throw StateError('provider already disposed: $requestId');
    }
    final int currentLoadVersion = ++_currentLoadVersion;

    /// 等待上一次请求完成
    while (loading) {
      if (_disposed || currentLoadVersion != _currentLoadVersion) {
        throw StateError('provider disposed during loading: $requestId');
      }
      await Future.delayed(const Duration(milliseconds: 100));
    }
    if (_disposed || currentLoadVersion != _currentLoadVersion) {
      throw StateError('provider invalid before request: $requestId');
    }

    _loading = true;
    bool hasRequestedNativeBytes = false;
    ImageInfo? image;
    final platform = SJImagePlatformInterface.instance;
    try {
      try {
        Map? info = await platform.requestImageBytes(requestId, url, width, height, scale);
        // 先记录原生内存所有权，即使此时已取消，也由 finally 释放返回的字节。
        hasRequestedNativeBytes = info != null;
        if (_disposed || currentLoadVersion != _currentLoadVersion) {
          throw StateError('provider disposed after request: $requestId');
        }
        int imgPtr = info?.getInt('pointer') ?? 0;
        int imgLength = info?.getInt('length') ?? 0;
        int imgWidth = info?.getInt('width') ?? 0;
        int imgHeight = info?.getInt('height') ?? 0;
        int? imgRowBytes = info?.getInt('rowBytes');
        int? flutterPixelFormat = info?.getInt('flutterPixelFormat');

        if (imgPtr == 0 || imgLength == 0 || imgWidth == 0 || imgHeight == 0) {
          throw Exception('requestImageBytes() failed: url=$url');
        }

        image = await _createImageInfo(
          pointer: imgPtr,
          length: imgLength,
          width: imgWidth,
          height: imgHeight,
          scale: scale,
          rowBytes: imgRowBytes,
          flutterPixelFormat: flutterPixelFormat,
        );
        if (_disposed || currentLoadVersion != _currentLoadVersion) {
          throw StateError('provider disposed during decode: $requestId');
        }
        onImageReady?.call();
      } finally {
        try {
          if (hasRequestedNativeBytes) {
            await platform.releaseImageBytes(requestId, url, width, height, scale);
          }
        } finally {
          _loading = false;
        }
      }
      if (_disposed || currentLoadVersion != _currentLoadVersion) {
        throw StateError('provider disposed before image delivery: $requestId');
      }
      final delivered = image;
      image = null;
      return delivered;
    } catch (e) {
      SJImageLog.d('loadOneFrameImage() error', {'requestId': requestId, 'url': url}, tag: tag, tag1: tag1);
      rethrow;
    } finally {
      // 回调、取消或原生 release 失败时，清理尚未交付给图片流的 ImageInfo。
      image?.dispose();
    }
  }

  Future<ui.Codec> loadMultiFrameImage(
    SJPlatformImageProvider key,
    ImageDecoderCallback decode,
    StreamController<ImageChunkEvent> chunkEvents,
  ) async {
    ui.ImmutableBuffer? buffer;
    ui.Codec? codec;
    bool startedLoading = false;
    try {
      await SJImageHelper.ensureLifecycleObserver();
      SJImageLog.d('loadMultiFrameImage()', {'requestId': requestId, 'url': url}, tag: tag, tag1: tag1);
      if (_disposed) {
        throw StateError('provider already disposed: $requestId');
      }

      /// 当前加载版本
      final int currentLoadVersion = ++_currentLoadVersion;

      /// 确保当前加载版本正确
      void ensureCurrentLoad() {
        if (_disposed || currentLoadVersion != _currentLoadVersion) {
          throw StateError('provider invalid during loading: $requestId');
        }
      }

      /// 等待上一次请求完成，包括异步解码和晚到资源的释放。
      while (loading) {
        ensureCurrentLoad();
        await Future<void>.delayed(const Duration(milliseconds: 100));
      }
      ensureCurrentLoad();
      _loading = true;
      startedLoading = true;

      /// 读取本地图片
      Future<void> readFile(File file) async {
        final bytes = await file.readAsBytes();
        ensureCurrentLoad();
        final nextBuffer = await ui.ImmutableBuffer.fromUint8List(bytes);
        // 缓存流可能先返回旧文件再返回更新文件，只保留最终交付的 buffer。
        buffer?.dispose();
        buffer = nextBuffer;
        ensureCurrentLoad();
      }

      /// url:
      ///  - 网络图片：http://xxx
      ///  - 本地图片：file://xxx
      ///  - Native Asset： asset://xxx
      ///  - Flutter Asset：assets/images/xxx
      if (url.startsWith('http://') || url.startsWith('https://')) {
        String? path = await SJImagePlatformInterface.instance.getImageLocalPath(requestId, url, width, height, scale);
        ensureCurrentLoad();
        if (path != null && path.isNotEmpty) {
          await readFile(File(path));
        } else {
          final stream = defaultCacheManager.getImageFile(
            url,
            maxWidth: width,
            maxHeight: height,
            key: requestId,
          );

          await for (final result in stream) {
            ensureCurrentLoad();
            if (result is DownloadProgress) {
              chunkEvents.add(
                ImageChunkEvent(
                  cumulativeBytesLoaded: result.downloaded,
                  expectedTotalBytes: result.totalSize,
                ),
              );
            }
            if (result is FileInfo) {
              await readFile(result.file);
            }
          }
        }
      } else if (url.startsWith('file://')) {
        await readFile(File.fromUri(Uri.parse(url)));
      } else if (url.startsWith('asset://')) {
        if (Platform.isIOS) {
          String? path = await SJImagePlatformInterface.instance.getImageLocalPath(requestId, url, width, height, scale);
          ensureCurrentLoad();
          if (path != null && path.isNotEmpty) {
            await readFile(File(path));
          }
        }
      } else {
        buffer = await rootBundle.loadBuffer(url);
      }

      if (buffer == null) {
        throw Exception('loadMultiFrameImage() failed: url=$url');
      }
      ensureCurrentLoad();

      // decode 接管 buffer；仅在 codec 交付前由本方法负责释放 codec。
      final decodeBuffer = buffer!;
      buffer = null;
      codec = await decode(decodeBuffer);
      ensureCurrentLoad();
      onImageReady?.call();
      ensureCurrentLoad();
      final delivered = codec;
      codec = null;
      return delivered;
    } catch (e) {
      SJImageLog.d('loadMultiFrameImage() error', {'requestId': requestId, 'url': url}, tag: tag, tag1: tag1);
      rethrow;
    } finally {
      buffer?.dispose();
      codec?.dispose();
      if (startedLoading) {
        _loading = false;
      }
      unawaited(chunkEvents.close());
    }
  }

  /// 创建图片
  static FutureOr<ImageInfo> _createImageInfo({
    required int pointer,
    required int length,
    required int width,
    required int height,
    required double scale,
    int? rowBytes,
    int? flutterPixelFormat,
  }) {
    Completer<ImageInfo> completer = Completer<ImageInfo>();
    ffi.Pointer<ffi.Uint8> ptr = ffi.Pointer<ffi.Uint8>.fromAddress(pointer);
    Uint8List pixels = ptr.asTypedList(length);
    ui.PixelFormat pixelFormat = ui.PixelFormat.values[flutterPixelFormat ?? 0];
    ui.decodeImageFromPixels(
      pixels,
      width,
      height,
      pixelFormat,
      (ui.Image image) {
        ImageInfo imageInfo = ImageInfo(image: image, scale: scale);
        completer.complete(imageInfo);
      },
      rowBytes: rowBytes,
      targetWidth: width,
      targetHeight: height,
    );
    return completer.future;
  }
}
