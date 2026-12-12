import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter_svg/svg.dart';
import 'package:sijia_image/sijia_image.dart';
import 'package:sijia_image/platform_image/platform_image_provider.dart';
import 'package:sijia_image/texture_image/texture_image.dart';

part 'avatar_widget.dart';

/// url:
///  - 网络图片：http://xxx
///  - 本地图片：file://xxx
///  - Native Asset： asset://xxx
///  - Flutter Asset：assets/images/xxx
class ImageWidget extends StatelessWidget {
  const ImageWidget(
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
  Widget build(BuildContext context) {
    /// SvgPicture
    if (imageUrl.toLowerCase().endsWith(".svg")) {
      return _buildSVG(context);
    }

    return SJImage(
      imageUrl,
      textureImageProvider: textureImageProvider,
      platformImageProvider: platformImageProvider,
      loadingBuilder: loadingBuilder,
      errorBuilder: errorBuilder,
      width: width,
      height: height,
      scale: scale,
      fit: fit,
      alignment: alignment,
      requestSmallImage: requestSmallImage,
      showSmallImage: showSmallImage,
      useCacheProvider: useCacheProvider,
      useSijiaPlatformImage: useSijiaPlatformImage,
    );
  }

  Widget _buildSVG(BuildContext context) {
    if (imageUrl.startsWith("http")) {
      return SvgPicture.network(
        imageUrl,
        width: width,
        height: height,
        fit: fit,
        alignment: alignment,
      );
    } else if (imageUrl.startsWith("file://")) {
      return SvgPicture.file(
        File(imageUrl),
        width: width,
        height: height,
        fit: fit,
        alignment: alignment,
      );
    } else if (imageUrl.startsWith("asset://")) {
      // 不处理
      return Container();
    } else {
      return SvgPicture.asset(
        imageUrl,
        width: width,
        height: height,
        fit: fit,
        alignment: alignment,
      );
    }
  }

  /// 获取缩略图
  static String getSmallImageUrl(BuildContext context, String url, double maxWidth, double maxHeight, {bool multiplyByDPR = true}) {
    return SJImageHelper.getSmallImageUrl(context, url, maxWidth, maxHeight, multiplyByDPR: multiplyByDPR);
  }

  /// 获取视频封面
  static String getVideoSnapshotUrl({required String videoUrl, int atTime = 0, width = 0, height = 0}) {
    return SJImageHelper.getVideoSnapshotUrl(videoUrl: videoUrl, atTime: atTime, width: width, height: height);
  }
}
