import 'package:flutter/foundation.dart';
import 'package:flutter/painting.dart';

/// 单帧图片流：组件释放后的结果只做清理，不再通知已经离开的页面。
class CancellableImageStreamCompleter extends ImageStreamCompleter {
  /// 加载期间保持图片流存活，待结果处理完成后再释放，避免提前销毁流。
  CancellableImageStreamCompleter(
    Future<ImageInfo> image, {
    required bool Function() isCancelled,
  }) {
    final ImageStreamCompleterHandle handle = keepAlive();
    image.then<void>(
      (ImageInfo info) {
        try {
          if (isCancelled()) {
            // 原生请求无法立即取消时，晚到的 Dart 图片也必须释放。
            info.dispose();
            return;
          }
          setImage(info);
        } finally {
          handle.dispose();
        }
      },
      onError: (Object error, StackTrace stack) {
        try {
          // 页面退出引起的取消无需上报；仍在展示的图片加载失败走正常错误回调。
          if (!isCancelled()) {
            reportError(
              context: ErrorDescription('resolving a single-frame image stream'),
              exception: error,
              stack: stack,
              silent: true,
            );
          }
        } finally {
          handle.dispose();
        }
      },
    );
  }
}

/// 多帧图片流：取消后忽略晚到的错误，codec 仍由原有图片流负责释放。
class CancellableMultiFrameImageStreamCompleter extends MultiFrameImageStreamCompleter {
  CancellableMultiFrameImageStreamCompleter({
    required this.isCancelled,
    required super.codec,
    required super.scale,
    super.debugLabel,
    super.chunkEvents,
    super.informationCollector,
  });

  final bool Function() isCancelled;

  @override
  void reportError({
    DiagnosticsNode? context,
    required Object exception,
    StackTrace? stack,
    InformationCollector? informationCollector,
    bool silent = false,
  }) {
    if (isCancelled()) return;
    super.reportError(
      context: context,
      exception: exception,
      stack: stack,
      informationCollector: informationCollector,
      silent: silent,
    );
  }
}
