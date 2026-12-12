import 'dart:async';
import 'dart:ui' as ui;
import 'package:sijia_base_kit/sijia_base_kit.dart';
import 'package:sijia_image/image_platform_interface.dart';
import 'package:sijia_image/utils/image_log.dart';

/// 工具类
class SJImageHelper {
  static Future<void> _backgroundSync = Future<void>.value();
  static _SJImageLifecycleObserver? _lifecycleObserver;
  static SJImagePlatformInterface? _pendingPlatform;
  static SJImagePlatformInterface? _syncedPlatform;
  static bool? _requestedBackground;
  static bool? _nativeBackground;
  static int _backgroundRevision = 0;

  static final SJDataModel<bool> appInBackground = SJDataModel<bool>(false);
  static bool get isAppInBackground => appInBackground.value;
  static bool get isAppInForeground => !isAppInBackground;

  /// Register once per Dart isolate and synchronize the initial state with its engine.
  static Future<void> ensureLifecycleObserver() {
    _bindLifecycleObserver();
    final state = WidgetsBinding.instance.lifecycleState;
    if (_requestedBackground == null && state == null) {
      // A prewarmed engine has no reliable foreground snapshot yet.
      // Keep Dart paused without overriding a native Ability background event.
      if (!appInBackground.value) {
        appInBackground.update(true);
      }
      return Future<void>.value();
    }
    return setAppInBackground(_requestedBackground ?? _isBackgroundState(state));
  }

  static void _bindLifecycleObserver() {
    if (_lifecycleObserver != null) {
      return;
    }
    _lifecycleObserver = _SJImageLifecycleObserver();
    WidgetsBinding.instance.addObserver(_lifecycleObserver!);
  }

  static bool _isBackgroundState(AppLifecycleState? state) =>
      state == AppLifecycleState.hidden || state == AppLifecycleState.paused || state == AppLifecycleState.detached;

  /// Pause Dart immediately; notify foreground listeners after native synchronization.
  static Future<void> setAppInBackground(bool isAppInBackground) {
    _bindLifecycleObserver();
    final platform = SJImagePlatformInterface.instance;
    if (_requestedBackground == isAppInBackground && identical(_pendingPlatform, platform)) {
      return _backgroundSync;
    }
    final revision = ++_backgroundRevision;
    _requestedBackground = isAppInBackground;
    _pendingPlatform = platform;
    _backgroundSync = _backgroundSync.then((_) async {
      if (revision != _backgroundRevision) {
        return;
      }
      try {
        if (!identical(_syncedPlatform, platform) || _nativeBackground != isAppInBackground) {
          await platform.setAppInBackground(isAppInBackground);
          _syncedPlatform = platform;
          _nativeBackground = isAppInBackground;
        }
        if (revision == _backgroundRevision && appInBackground.value != isAppInBackground) {
          appInBackground.update(isAppInBackground);
        }
      } catch (error) {
        if (revision == _backgroundRevision) {
          // Allow the next request to retry. A failed foreground sync must not resume Dart early.
          _pendingPlatform = null;
        }
        SJImageLog.d('setAppInBackground() failed', {'error': '$error'}, tag: 'SJImage');
      }
    });
    if (isAppInBackground && !appInBackground.value) {
      appInBackground.update(true);
    }
    return _backgroundSync;
  }

  /// 图片缓存
  static void setupImageCacheSize() {
    // 50
    PaintingBinding.instance.imageCache.maximumSize = 50;
    // 30M
    PaintingBinding.instance.imageCache.maximumSizeBytes = 30 * 1024 * 1024;
  }

  /// 预加载
  static Future<bool> preload(String url, int width, int height, {double scale = 1.0}) async {
    await ensureLifecycleObserver();
    final String requestId = SJUniqueKey.uuid();
    return await SJImagePlatformInterface.instance.preload(requestId, url, width, height, scale);
  }

  /// 读取第一帧并结束监听；调用方负责释放返回的 [ui.Image]。
  static Future<ui.Image> loadImageByProvider(
    ImageProvider provider, {
    ImageConfiguration config = ImageConfiguration.empty,
  }) async {
    final completer = Completer<ui.Image>();
    final stream = provider.resolve(config);
    late ImageStreamListener listener;
    listener = ImageStreamListener(
      (ImageInfo frame, bool sync) {
        stream.removeListener(listener);
        try {
          if (!completer.isCompleted) {
            completer.complete(frame.image.clone());
          }
        } catch (error, stack) {
          if (!completer.isCompleted) {
            completer.completeError(error, stack);
          }
        } finally {
          frame.dispose();
        }
      },
      onError: (Object error, StackTrace? stack) {
        stream.removeListener(listener);
        if (!completer.isCompleted) {
          completer.completeError(error, stack);
        }
      },
    );
    stream.addListener(listener);
    return completer.future;
  }

  /// 读取第一帧；调用方负责释放返回的 [ui.Image]。
  static Future<ui.Image> loadImage(ImageProvider image) => loadImageByProvider(image);

  /// 依次读取第一帧；成功后由调用方释放所有图片，失败时释放此前已读取的图片。
  static Future<List<ui.Image>> loadImages(List<ImageProvider> images) async {
    final List<ui.Image> result = [];
    try {
      for (final image in images) {
        result.add(await loadImageByProvider(image));
      }
      return result;
    } catch (_) {
      for (final image in result) {
        image.dispose();
      }
      rethrow;
    }
  }

  /// Get the small image url.
  static String getSmallImageUrl(BuildContext context, String url, double maxWidth, double maxHeight, {bool multiplyByDPR = true}) {
    if (url.isEmpty || maxWidth <= 0.0 || maxHeight <= 0.0) {
      return url;
    }

    /// 获取当前设备的像素比
    if (multiplyByDPR) {
      final double dpr = View.of(context).devicePixelRatio; // 获取当前设备的像素比
      maxWidth = maxWidth * dpr;
      maxHeight = maxHeight * dpr;
    }

    /// 最大值保护
    if (maxWidth > 4096.0) {
      maxWidth = 4096.0;
    }
    if (maxHeight > 4096.0) {
      maxHeight = 4096.0;
    }

    /// 拼接裁剪参数
    if (url.startsWith('http') && !url.contains('x-oss-process=')) {
      String resize = 'x-oss-process=image/resize,m_lfit,w_${maxWidth.toInt()},h_${maxHeight.toInt()}';
      if (url.contains('?')) {
        return '$url&$resize';
      } else {
        return '$url?$resize';
      }
    }

    // if (url.contains('aliyun')) {
    //   /// 阿里云
    //   if (!url.contains('x-oss-process=image/resize')) {
    //     String? resize;
    //     int length = max(maxWidth, maxHeight);
    //     if (length <= 90) {
    //       resize = 'x-oss-process=image/resize,m_lfit,l_90';
    //     } else if (length <= 180) {
    //       resize = 'x-oss-process=image/resize,m_lfit,l_180';
    //     } else if (length <= 360) {
    //       resize = 'x-oss-process=image/resize,m_lfit,l_360';
    //     } else if (length <= 540) {
    //       resize = 'x-oss-process=image/resize,m_lfit,l_540';
    //     } else if (length <= 720) {
    //       resize = 'x-oss-process=image/resize,m_lfit,l_720';
    //     }
    //     if (resize != null) {
    //       if (url.contains('?')) {
    //         return '$url&$resize';
    //       } else {
    //         return '$url?$resize';
    //       }
    //     }
    //   }
    // } else if (url.contains('腾讯云')) {
    //   /// 腾讯云
    //   // https://cloud.tencent.com/product/cos
    //   // https://cloud.tencent.com/document/product/460/36540
    //   // http://www.5imoban.net/jiaocheng/fuwuqi/202006103867.html
    //   if (!url.contains('?')) {
    //     return '$url?imageView2/2/w/$maxWidth/h/$maxHeight';
    //   }
    // } else if (url.contains('百度云')) {
    //   /// 百度云
    //   // https://cloud.baidu.com/product/bos.html
    //   // https://aca.bce.baidu.com/doc/BOS/s/Rkbiti1se
    //   if (!url.contains('?') && !url.contains('@')) {
    //     return '$url@s_0,w_$maxWidth,h_$maxHeight';
    //   }
    // } else if (url.contains('华为云')) {
    //   /// 华为云
    //   // https://support.huaweicloud.com/fg-obs/obs_01_0430.html
    //   if (!url.contains('x-image-process=image/resize')) {
    //     int length = max(maxWidth, maxHeight);
    //     String resize = 'x-image-process=image/resize,m_lfit,l_$length';
    //     if (url.contains('?')) {
    //       return '$url&$resize';
    //     } else {
    //       return '$url?$resize';
    //     }
    //   }
    // } else if (url.contains('亚马逊')) {
    //   /// 亚马逊
    //   // https://www.infoq.cn/article/NOKZUWamQAGQNAGhQJoU/
    // } else if (url.contains('微软云')) {
    //   /// 微软云
    // }
    return url;
  }

  /// 获取视频封面
  static String getVideoSnapshotUrl({required String videoUrl, int atTime = 0, width = 0, height = 0}) {
    if (videoUrl.isNotEmpty && !videoUrl.contains('x-oss-process=')) {
      if (atTime < 0) {
        atTime = 0;
      }
      String process = 'x-oss-process=video/snapshot,t_$atTime,f_png';
      if (width > 0 && height > 0) {
        process = '$process,w_$width,h_$height';
      }
      process = '$process,m_fast';
      if (videoUrl.contains('?')) {
        return '$videoUrl&$process';
      } else {
        return '$videoUrl?$process';
      }
    }
    return videoUrl;
  }
}

class _SJImageLifecycleObserver with WidgetsBindingObserver {
  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    unawaited(SJImageHelper.setAppInBackground(SJImageHelper._isBackgroundState(state)));
  }
}
