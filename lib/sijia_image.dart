import 'package:flutter/material.dart';
import 'package:sijia_image/platform_image/platform_image.dart';
import 'package:sijia_image/texture_image/texture_image.dart';
import 'package:sijia_image/utils/image_log.dart';

/// url:
///  - 网络图片：http://xxx
///  - 本地图片：file://xxx
///  - Native Asset： asset://xxx
///  - Flutter Asset：assets/images/xxx
class SJImage extends StatefulWidget {
  const SJImage(
    this.imageUrl, {
    this.textureImageProvider,
    this.platformImageProvider,
    this.loadingBuilder,
    this.errorBuilder,
    this.width,
    this.height,
    this.scale = 1.0,
    this.fit = BoxFit.cover,
    this.alignment = Alignment.center,
    this.requestSmallImage = true, // 请求小图
    this.showSmallImage = true, // 显示小图
    this.useCacheProvider = false, // 使用缓存图片
    this.useSijiaPlatformImage = false, // PlatformImage
    super.key,
  });

  /// SJImage 参数
  final String imageUrl;
  final SJTextureImageProvider? textureImageProvider;
  final SJPlatformImageProvider? platformImageProvider;
  final ImageLoadingBuilder? loadingBuilder;
  final ImageErrorWidgetBuilder? errorBuilder;
  final double? width;
  final double? height;
  final double scale;
  final BoxFit fit;
  final AlignmentGeometry alignment;

  /// 请求小图
  final bool requestSmallImage;

  /// 显示小图
  final bool showSmallImage;

  /// 使用缓存图片
  final bool useCacheProvider;

  /// PlatformImage
  final bool useSijiaPlatformImage;

  @override
  State<StatefulWidget> createState() => SJImageState();
}

class SJImageState extends State<SJImage> {
  @override
  void initState() {
    super.initState();
  }

  @override
  Widget build(BuildContext context) {
    if (widget.width != null && widget.height != null) {
      return _build(context, widget.width!, widget.height!);
    } else {
      return LayoutBuilder(
        builder: (BuildContext context, BoxConstraints constraints) {
          if (constraints.maxWidth <= 0 || constraints.maxHeight <= 0) {
            return Container();
          }
          return _build(context, widget.width ?? constraints.maxWidth, widget.height ?? constraints.maxHeight);
        },
      );
    }
  }

  Widget _build(BuildContext context, double width, double height) {
    SJImageLog.d(
      '_build()',
      {
        'width': width == double.infinity ? 'infinity' : width,
        'height': height == double.infinity ? 'infinity' : height,
      },
      tag: 'SJImage',
    );

    /// Platform Image
    if (widget.useSijiaPlatformImage) {
      return SJPlatformImage(
        widget.imageUrl,
        width,
        height,
        provider: widget.platformImageProvider,
        loadingBuilder: widget.loadingBuilder,
        errorBuilder: widget.errorBuilder,
        scale: widget.scale,
        fit: widget.fit,
        alignment: widget.alignment,
        requestSmallImage: widget.requestSmallImage,
        showSmallImage: widget.showSmallImage,
        useCacheProvider: widget.useCacheProvider,
      );
    }

    /// Texture Image
    return SJTextureImage(
      widget.imageUrl,
      width,
      height,
      provider: widget.textureImageProvider,
      loadingBuilder: widget.loadingBuilder,
      errorBuilder: widget.errorBuilder,
      scale: widget.scale,
      fit: widget.fit,
      alignment: widget.alignment,
      requestSmallImage: widget.requestSmallImage,
      showSmallImage: widget.showSmallImage,
      useCacheProvider: widget.useCacheProvider,
    );
  }
}
