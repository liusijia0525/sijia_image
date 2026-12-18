import 'dart:async';
import 'package:flutter/widgets.dart';
import 'package:sijia_image/image_cache.dart';
import 'package:sijia_image/image_config.dart';
import 'package:sijia_image/texture_image/texture_image_provider.dart';
import 'package:sijia_image/utils/image_helper.dart';
import 'package:sijia_image/utils/image_log.dart';
import 'texture_image_info.dart';

export 'package:sijia_image/texture_image/texture_image_provider.dart';
export 'package:sijia_image/utils/image_helper.dart';
export 'package:sijia_image/image_cache.dart';

const String tag = 'SJImage';
const String tag1 = 'SJTextureImage';

/// 基于 Texture 的图片展示
/// url:
///   - 网络图片：http://xxx, https://xxx
///   - 本地图片：file:///xxx
///   - Native Asset： asset://xxx
///   - Flutter Asset：assets/images/xxx
class SJTextureImage extends StatefulWidget {
  SJTextureImage(
    this.url,
    this.width,
    this.height, {
    this.provider,
    this.loadingBuilder,
    this.errorBuilder,
    this.scale = 1.0,
    this.fit = BoxFit.cover,
    this.alignment = Alignment.center,
    this.requestSmallImage = true, // 请求小图
    this.showSmallImage = true, // 显示小图
    this.useCacheProvider = false, // 使用缓存图片
    Key? key,
  }) : super(key: key ?? ValueKey('SJTextureImage|$url|$width|$height'));

  /// The image to display.
  final SJTextureImageProvider? provider;

  /// A builder that specifies the widget to display to the user while an image is still loading.
  final ImageLoadingBuilder? loadingBuilder;

  /// A builder function that is called if an error occurs during image loading.
  final ImageErrorWidgetBuilder? errorBuilder;

  /// URL of the image to load.
  final String url;

  /// Width of the loaded image.
  final double width;

  /// Height of the loaded image.
  final double height;

  /// Scale of the loaded image.
  final double scale;

  /// How to inscribe the image into the space allocated during layout.
  final BoxFit fit;

  /// How to align the image within its bounds.
  final AlignmentGeometry alignment;

  /// 请求小图
  final bool requestSmallImage;

  /// 显示小图
  final bool showSmallImage;

  /// 使用缓存图片
  final bool useCacheProvider;

  @override
  State<StatefulWidget> createState() => SJTextureImageState();
}

class SJTextureImageState extends State<SJTextureImage> {
  SJTextureImageProvider? _imageProvider;
  ImageStream? _imageStream;
  ImageStreamCompleterHandle? _imageStreamCompleterHandle;
  ImageInfo? _imageInfo;
  late ImageStreamListener _imageStreamListener;
  VoidCallback? _appInBackgroundListener;

  /// 上次加载签名
  String? _lastLoadSignature;

  /// 上次加载异常
  Object? _lastException;
  StackTrace? _lastStackTrace;

  /// 是否需要更新 UI
  bool _pendingSetState = false;

  /// 当前子树 Ticker 是否启用
  bool get isTickerEnabled => TickerMode.of(context);

  /// Image Provider
  SJTextureImageProvider get imageProvider {
    // 使用外部的 ImageProvider
    if (widget.provider != null) {
      return widget.provider!;
    }

    // 如果没有提供 ImageProvider，则创建一个新的
    _imageProvider ??= _getImageProvider();
    return _imageProvider!;
  }

  SJTextureImageProvider _getImageProvider() {
    /// 创建一个新的 ImageProvider
    SJTextureImageProvider provider = SJTextureImageProvider(
      _getImageUrl(),
      _getImageWidth().toInt(),
      _getImageHeight().toInt(),
      widget.scale,
    );

    /// Cache
    if (widget.useCacheProvider) {
      provider = SJImageCache.getTextureImageProvider(provider);
    }

    return provider;
  }

  /// URL of the image to load.
  String _getImageUrl() {
    if (widget.requestSmallImage && widget.width != double.infinity && widget.height != double.infinity) {
      // 请求小图（根据设备的像素比，计算出实际的宽高）
      final double dpr = View.of(context).devicePixelRatio;
      final double width = widget.width * dpr;
      final double height = widget.height * dpr;
      final String url = SJImageHelper.getSmallImageUrl(context, widget.url, width, height, multiplyByDPR: false);
      return url;
    } else {
      // 请求原图
      return widget.url;
    }
  }

  /// Width of the loaded image.
  int _getImageWidth() {
    if (widget.showSmallImage && widget.width != double.infinity) {
      // 小图宽度
      final double dpr = View.of(context).devicePixelRatio;
      final double width = widget.width * dpr;
      return width.toInt();
    } else {
      // 大图宽度
      return SJImageConfig.imageMaxSize;
    }
  }

  /// Height of the loaded image.
  int _getImageHeight() {
    if (widget.showSmallImage && widget.height != double.infinity) {
      // 小图高度
      final double dpr = View.of(context).devicePixelRatio;
      final double height = widget.height * dpr;
      return height.toInt();
    } else {
      // 大图高度
      return SJImageConfig.imageMaxSize;
    }
  }

  @override
  void initState() {
    super.initState();
    _addAppInBackgroundListener();
    unawaited(SJImageHelper.ensureLifecycleObserver());
    SJImageLog.d('initState()', null, tag: tag, tag1: tag1);
    _imageStreamListener = ImageStreamListener(
      _updateImageInfo,
      onChunk: _onImageChunk,
      onError: _onImageError,
    );
  }

  @override
  void dispose() {
    _resetImageState();
    _removeAppInBackgroundListener();
    super.dispose();
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    SJImageLog.d('didChangeDependencies()', {'url': widget.url}, tag: tag, tag1: tag1);
    _updateWidgetState();
    if (_reloadImageOnSignatureChanged()) {
      return;
    }
    if (_reloadImageOnError()) {
      return;
    }
  }

  @override
  void didUpdateWidget(SJTextureImage oldWidget) {
    super.didUpdateWidget(oldWidget);
    SJImageLog.d('didUpdateWidget', {'newWidget.url': widget.url, 'oldWidget.url': oldWidget.url}, tag: tag, tag1: tag1);
    if (_reloadImageOnSignatureChanged()) {
      return;
    }
    if (_reloadImageOnError()) {
      return;
    }
  }

  /// 重置图片加载状态
  void _resetImageState() {
    if (widget.useCacheProvider) {
      _imageProvider = null;
    } else {
      final SJTextureImageProvider? pendingDisposeImageProvider = _imageProvider;
      _disposeImageProvider(pendingDisposeImageProvider);
      _imageProvider = null;
    }
    _imageStreamCompleterHandle?.dispose();
    _imageStreamCompleterHandle = null;
    _imageStream?.removeListener(_imageStreamListener);
    _imageStream = null;
    _imageInfo?.dispose();
    _imageInfo = null;
  }

  /// 避免和当前 raster 帧重叠，延后到下一帧释放 native texture。
  void _disposeImageProvider(SJTextureImageProvider? provider) {
    if (provider == null) {
      return;
    }
    WidgetsBinding.instance.addPostFrameCallback((_) {
      unawaited(
        provider.dispose().catchError((Object error, StackTrace stackTrace) {
          SJImageLog.d('_disposeImageProvider() error', {'error': '$error'}, tag: tag, tag1: tag1);
        }),
      );
    });
  }

  /// 加载图片
  void _loadImage(SJTextureImageProvider provider) {
    final ImageStream newStream = provider.resolve(createLocalImageConfiguration(context));
    _updateImageStream(newStream);
  }

  void _updateImageStream(ImageStream newStream) {
    if (_imageStream?.key == newStream.key) return;

    _imageStream?.removeListener(_imageStreamListener);
    _imageStreamCompleterHandle?.dispose();
    _imageStreamCompleterHandle = null;

    _imageStream = newStream;
    _imageStream!.addListener(_imageStreamListener);
    _imageStreamCompleterHandle = _imageStream!.completer?.keepAlive();
  }

  /// 加载失败，重试加载图片
  bool _reloadImageOnError() {
    /// 如果当前不可见，则不重新加载图片
    if (!isTickerEnabled) {
      return false;
    }

    /// 如果应用在后台，则不重新加载图片
    if (SJImageHelper.isAppInBackground) {
      return false;
    }

    /// 如果图片已释放，则不重新加载图片
    final provider = widget.provider ?? _imageProvider;
    if (provider == null) {
      return false;
    }

    /// 如果图片没有异常，则不重新加载图片
    if (_lastException == null) {
      return false;
    }

    // 其它组件可能已建立共享重试流，先加入它，避免互相驱逐和取消。
    ImageStream retryStream = provider.resolve(createLocalImageConfiguration(context));
    if (retryStream.key == _imageStream?.key) {
      if (provider.loading) {
        return false;
      }
      // 只有缓存仍是本组件失败的旧流，才驱逐并重新申请。
      PaintingBinding.instance.imageCache.evict(provider);
      retryStream = provider.resolve(createLocalImageConfiguration(context));
    }

    /// 重新加载图片
    SJImageLog.d('_reloadImageOnError()', {'url': imageProvider.url}, tag: tag, tag1: tag1);
    if (mounted) {
      setState(() {
        _lastException = null;
        _lastStackTrace = null;
      });
    } else {
      _lastException = null;
      _lastStackTrace = null;
    }
    _updateImageStream(retryStream);
    return true;
  }

  void _addAppInBackgroundListener() {
    _appInBackgroundListener ??= SJImageHelper.appInBackground.addListenerV2(() {
      if (mounted && SJImageHelper.isAppInForeground) {
        // 首次加载、参数变更和成功帧也可能在后台等待，恢复时先处理新签名。
        if (!_reloadImageOnSignatureChanged()) {
          _reloadImageOnError();
        }
        _updateWidgetState();
      }
    });
  }

  void _removeAppInBackgroundListener() {
    _appInBackgroundListener?.call();
    _appInBackgroundListener = null;
  }

  /// 如果 LoadSignature 发生变化，则重新加载图片
  bool _reloadImageOnSignatureChanged() {
    if (isTickerEnabled && SJImageHelper.isAppInForeground) {
      final String loadSignature = _buildLoadSignature();
      if (loadSignature == _lastLoadSignature) {
        return false;
      }

      if (_lastLoadSignature != null) {
        _resetImageState();
      }
      _lastLoadSignature = loadSignature;
      _lastException = null;
      _lastStackTrace = null;
      _pendingSetState = true;
      _loadImage(imageProvider);
      _updateWidgetState();
      return true;
    }
    return false;
  }

  String _buildLoadSignature() {
    final double dpr = View.of(context).devicePixelRatio;
    final SJTextureImageProvider? provider = widget.provider;
    return '${widget.url}|${widget.width}|${widget.height}|${widget.scale}|${widget.requestSmallImage}|${widget.showSmallImage}|$dpr|${provider?.requestId}';
  }

  /// 图片加载完成(每当图像变化时触发构建)
  void _updateImageInfo(ImageInfo imageInfo, bool synchronousCall) {
    SJImageLog.d('_updateImageInfo()', null, tag: tag, tag1: tag1);
    if (!mounted) {
      imageInfo.dispose();
      return;
    }
    _imageInfo?.dispose();
    _imageInfo = null;
    _lastException = null;
    _lastStackTrace = null;
    if (imageInfo is SJTextureImageInfo) {
      final SJTextureImageInfo textureImageInfo = imageInfo;
      if (textureImageInfo.textureId < 0 || textureImageInfo.textureWidth <= 0 || textureImageInfo.textureHeight <= 0) {
        _addAppInBackgroundListener();
        _lastException = Exception('textureId < 0 or textureWidth <= 0 or textureHeight <= 0');
        _lastStackTrace = StackTrace.current;
      } else {
        _imageInfo = imageInfo;
      }
    }
    _pendingSetState = true;
    _updateWidgetState();
  }

  void _updateWidgetState() {
    if (_pendingSetState && isTickerEnabled && SJImageHelper.isAppInForeground) {
      if (mounted) {
        setState(() {
          _pendingSetState = false;
        });
      }
    }
  }

  /// 图片加载进度
  void _onImageChunk(ImageChunkEvent event) {
    SJImageLog.d('_onImageChunk()', {'event': event}, tag: tag, tag1: tag1);
    if (!mounted) {
      return;
    }
  }

  /// 图片加载异常
  void _onImageError(Object error, StackTrace? stackTrace) {
    SJImageLog.d('_onImageError()', {'error': '$error'}, tag: tag, tag1: tag1);
    if (!mounted) {
      return;
    }
    _addAppInBackgroundListener();
    _lastException = error;
    _lastStackTrace = stackTrace;
    _pendingSetState = true;
    _updateWidgetState();
  }

  @override
  Widget build(BuildContext context) {
    /// log
    if (SJImageConfig.printDebugLog) {
      SJImageLog.d(
        'build()',
        {
          'requestId': imageProvider.requestId,
          'url': imageProvider.url,
          'width': widget.width == double.infinity ? 'infinity' : widget.width.toInt(),
          'height': widget.height == double.infinity ? 'infinity' : widget.height.toInt(),
        },
        tag: tag,
        tag1: tag1,
      );
    }

    /// 加载中
    if (imageProvider.loading) {
      if (widget.loadingBuilder != null) {
        return SizedBox(
          width: widget.width,
          height: widget.height,
          child: widget.loadingBuilder!.call(context, const SizedBox.shrink(), null),
        );
      }
    }

    /// 加载异常
    ImageErrorWidgetBuilder errorWidgetBuilder;
    if (widget.errorBuilder != null) {
      errorWidgetBuilder = (BuildContext context, Object exception, StackTrace? stackTrace) {
        return SizedBox(
          width: widget.width,
          height: widget.height,
          child: widget.errorBuilder!.call(context, exception, stackTrace),
        );
      };
    } else {
      errorWidgetBuilder = (BuildContext context, Object exception, StackTrace? stackTrace) {
        return SizedBox(width: widget.width, height: widget.height);
      };
    }

    /// 异常
    if (imageProvider.url.isEmpty) {
      return errorWidgetBuilder(context, 'url is empty', null);
    }
    if (_lastException != null) {
      return errorWidgetBuilder(context, _lastException!, _lastStackTrace);
    }

    return _buildImage(context, _imageInfo);
  }

  Widget _buildImage(BuildContext context, ImageInfo? imageInfo) {
    final double fallbackWidth = widget.width == double.infinity ? 0.0 : widget.width;
    final double fallbackHeight = widget.height == double.infinity ? 0.0 : widget.height;
    if (imageInfo is! SJTextureImageInfo) {
      return SizedBox(
        width: fallbackWidth,
        height: fallbackHeight,
        child: widget.loadingBuilder?.call(context, const SizedBox.shrink(), null),
      );
    }

    final SJTextureImageInfo textureImageInfo = imageInfo;
    final double textureWidth = textureImageInfo.textureWidth.toDouble();
    final double textureHeight = textureImageInfo.textureHeight.toDouble();
    if (textureImageInfo.textureId < 0 || textureWidth <= 0 || textureHeight <= 0) {
      return SizedBox(
        width: fallbackWidth,
        height: fallbackHeight,
        child: widget.loadingBuilder?.call(context, const SizedBox.shrink(), null),
      );
    }

    final Size viewSize = _resolveViewSize(textureWidth, textureHeight);

    return ClipRect(
      child: SizedBox(
        width: viewSize.width,
        height: viewSize.height,
        child: FittedBox(
          fit: widget.fit,
          alignment: widget.alignment,
          child: SizedBox(
            width: textureWidth,
            height: textureHeight,
            child: Texture(
              key: ValueKey('Texture|${textureImageInfo.textureId}'),
              textureId: textureImageInfo.textureId,
            ),
          ),
        ),
      ),
    );
  }

  Size _resolveViewSize(double textureWidth, double textureHeight) {
    double viewWidth = widget.width;
    double viewHeight = widget.height;

    if (viewWidth == double.infinity && viewHeight == double.infinity) {
      return Size(textureWidth, textureHeight);
    }

    if (viewWidth == double.infinity) {
      viewWidth = viewHeight * textureWidth / textureHeight;
    } else if (viewHeight == double.infinity) {
      viewHeight = viewWidth * textureHeight / textureWidth;
    }

    return Size(viewWidth, viewHeight);
  }
}
