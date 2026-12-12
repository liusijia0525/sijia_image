import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:sijia_base_kit/utils/data_parser/map_parser.dart';
import 'package:sijia_image/utils/image_log.dart';
import 'package:sijia_image/utils/image_helper.dart';
import 'image_platform_interface.dart';

const String tag = 'SJImage';
const String tag1 = 'SJImageMethodChannel';

/// An implementation of [SJImagePlatformInterface] that uses method channels.
class SJImageMethodChannel extends SJImagePlatformInterface {
  /// The method channel used to interact with the native platform.
  @visibleForTesting
  final methodChannel = const MethodChannel('com.sijia.flutter/ImageMethodChannel');

  /// 预加载
  @override
  Future<bool> preload(String requestId, String url, int width, int height, double scale) async {
    await SJImageHelper.ensureLifecycleObserver();
    SJImageLog.d('preload()', {'requestId': requestId, 'url': url}, tag: tag, tag1: tag1);
    final result = await methodChannel.invokeMethod<bool>('preload', {
      'requestId': requestId, // UUID
      'url': url, // URL of the image to load.
      'width': width, // Maximum width of the loaded image.
      'height': height, // Maximum height of the loaded image.
      'scale': scale, // Scale of the image.
    });
    SJImageLog.d('preload(), result=$result', null, tag: tag, tag1: tag1);
    return result ?? false;
  }

  /// 获取图片本地路径
  @override
  Future<String?> getImageLocalPath(String requestId, String url, int width, int height, double scale) async {
    await SJImageHelper.ensureLifecycleObserver();
    SJImageLog.d('getImageLocalPath()', {'requestId': requestId, 'url': url}, tag: tag, tag1: tag1);
    final result = await methodChannel.invokeMethod<Map>('getImageLocalPath', {
      'requestId': requestId, // UUID
      'url': url, // URL of the image to load.
      'width': width, // Maximum width of the loaded image.
      'height': height, // Maximum height of the loaded image.
      'scale': scale, // Scale of the image.
    });
    SJImageLog.d('getImageLocalPath(), result', result, tag: tag, tag1: tag1);
    String? error = SJMapParser.readString(result, 'error');
    if (error != null) {
      SJImageLog.d('getImageLocalPath(), MethodChannel请求失败', {'url': url, 'error': error}, tag: tag, tag1: tag1);
      return null;
    }
    String path = SJMapParser.readString(result, 'path') ?? '';
    if (path.isEmpty) {
      SJImageLog.d('getImageLocalPath(), no cached local file', {'url': url}, tag: tag, tag1: tag1);
      return null;
    }
    return path;
  }

  @override
  Future<Map?> requestImageTexture(String requestId, String url, int width, int height, double scale) async {
    await SJImageHelper.ensureLifecycleObserver();
    SJImageLog.d('requestImageTexture()', {'requestId': requestId, 'url': url}, tag: tag, tag1: tag1);
    final result = await methodChannel.invokeMethod<Map>('requestImageTexture', {
      'requestId': requestId, // UUID
      'url': url, // URL of the image to load.
      'width': width, // Maximum width of the loaded image.
      'height': height, // Maximum height of the loaded image.
      'scale': scale, // Scale of the image.
    });
    String? error = SJMapParser.readString(result, 'error');
    if (error != null) {
      SJImageLog.d('requestImageTexture(), MethodChannel请求失败, error: $error', {'url': url}, tag: tag, tag1: tag1);
      return null;
    }

    int textureId = result?.getInt('textureId') ?? -1;
    int textureWidth = result?.getInt('textureWidth') ?? 0;
    int textureHeight = result?.getInt('textureHeight') ?? 0;
    bool isMultiFrameImage = result?.getBool('isMultiFrameImage') ?? false;
    if (textureId >= 0) {
      return {
        'requestId': requestId,
        'requestUrl': url,
        'textureId': textureId,
        'textureWidth': textureWidth,
        'textureHeight': textureHeight,
        'isMultiFrameImage': isMultiFrameImage,
      };
    }
    return null;
  }

  @override
  Future<bool> releaseImageTexture(String requestId, String url, int width, int height, double scale) async {
    SJImageLog.d('releaseImageTexture()', {'requestId': requestId, 'url': url}, tag: tag, tag1: tag1);
    final result = await methodChannel.invokeMethod<Map>('releaseImageTexture', {
      'requestId': requestId, // UUID
      'url': url, // URL of the image to load.
      'width': width, // Maximum width of the loaded image.
      'height': height, // Maximum height of the loaded image.
      'scale': scale, // Scale of the image.
    });
    return result?.getBool('success') ?? false;
  }

  @override
  Future<Map?> requestImageBytes(String requestId, String url, int width, int height, double scale) async {
    await SJImageHelper.ensureLifecycleObserver();
    SJImageLog.d('requestImageBytes()', {'url': url}, tag: tag, tag1: tag1);
    final result = await methodChannel.invokeMethod<Map>('requestImageBytes', {
      'requestId': requestId, // UUID
      'url': url, // URL of the image to load.
      'width': width, // Maximum width of the loaded image.
      'height': height, // Maximum height of the loaded image.
      'scale': scale, // Scale of the image.
    });
    String? error = SJMapParser.readString(result, 'error');
    if (error != null) {
      SJImageLog.d('requestImageBytes(), MethodChannel请求失败, error: $error', {'url': url}, tag: tag, tag1: tag1);
      return null;
    }
    return result;
  }

  @override
  Future<bool> releaseImageBytes(String requestId, String url, int width, int height, double scale) async {
    SJImageLog.d('releaseImageBytes()', {'url': url}, tag: tag, tag1: tag1);
    final result = await methodChannel.invokeMethod<Map>('releaseImageBytes', {
      'requestId': requestId, // UUID
      'url': url, // URL of the image to load.
      'width': width, // Maximum width of the loaded image.
      'height': height, // Maximum height of the loaded image.
      'scale': scale, // Scale of the image.
    });
    return result?.getBool('success') ?? false;
  }

  /// Set app in background
  @override
  Future<void> setAppInBackground(bool isAppInBackground) async {
    SJImageLog.d('setAppInBackground()', {'isAppInBackground': isAppInBackground}, tag: tag, tag1: tag1);
    await methodChannel.invokeMethod<void>('setAppInBackground', {
      'isAppInBackground': isAppInBackground, // Is app in background.
    });
  }
}
