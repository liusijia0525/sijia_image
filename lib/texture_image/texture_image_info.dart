import 'dart:ui' as ui;
import 'dart:async';
import 'dart:typed_data';
import 'package:flutter/material.dart';

/// SJTextureImageInfo
class SJTextureImageInfo extends ImageInfo {
  SJTextureImageInfo({
    required this.url,
    required this.requestId,
    required this.textureId,
    required this.textureWidth,
    required this.textureHeight,
    required this.isMultiFrameImage,
    required super.image,
    super.scale = 1.0,
    super.debugLabel,
  });

  final String url;
  final String requestId;
  final int textureId;
  final int textureWidth;
  final int textureHeight;
  final bool isMultiFrameImage;

  @override
  SJTextureImageInfo clone() {
    return SJTextureImageInfo(
      url: url,
      requestId: requestId,
      textureId: textureId,
      textureWidth: textureWidth,
      textureHeight: textureHeight,
      isMultiFrameImage: isMultiFrameImage,
      image: image.clone(),
      scale: scale,
      debugLabel: debugLabel,
    );
  }

  @override
  bool isCloneOf(ImageInfo other) {
    return other is SJTextureImageInfo &&
        other.url == url &&
        other.requestId == requestId &&
        other.textureId == textureId &&
        other.textureWidth == textureWidth &&
        other.textureHeight == textureHeight &&
        super.isCloneOf(other);
  }

  @override
  String toString() {
    return '${super.toString()}(url: $url, requestId: $requestId, textureId: $textureId, textureWidth: $textureWidth, textureHeight: $textureHeight)';
  }

  @override
  int get hashCode => Object.hash(super.hashCode, url, requestId, textureId, textureWidth, textureHeight);

  @override
  bool operator ==(Object other) {
    return other is SJTextureImageInfo &&
        other.url == url &&
        other.requestId == requestId &&
        other.textureId == textureId &&
        other.textureWidth == textureWidth &&
        other.textureHeight == textureHeight &&
        super == other;
  }
}

/// Create
class SJTextureImageInfoFactory {
  static Future<SJTextureImageInfo> create({
    required String url,
    required String requestId,
    required int textureId,
    required int textureWidth,
    required int textureHeight,
    required bool isMultiFrameImage,
    double scale = 1.0,
    String? debugLabel,
  }) async {
    ui.Image dummy = await _createImage(1, 1);
    return SJTextureImageInfo(
      url: url,
      requestId: requestId,
      textureId: textureId,
      textureWidth: textureWidth,
      textureHeight: textureHeight,
      isMultiFrameImage: isMultiFrameImage,
      image: dummy,
      scale: scale,
      debugLabel: debugLabel,
    );
  }

  static Future<ui.Image> _createImage(int width, int height) async {
    final Completer<ui.Image> completer = Completer<ui.Image>();
    ui.decodeImageFromPixels(
      Uint8List.fromList(List<int>.filled(width * height * 4, 0, growable: false)),
      width,
      height,
      ui.PixelFormat.rgba8888,
      (ui.Image image) {
        completer.complete(image);
      },
    );
    return completer.future;
  }
}
