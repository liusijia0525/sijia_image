import 'package:flutter/material.dart';

/// 配置信息
class SJImageConfig {
  /// 图片最大尺寸
  static const int imageMaxSize = 4096;

  /// 是否打印日志
  static bool printDebugLog = false;

  /// 图片缓存
  static void setImageCacheSize() {
    // 50
    PaintingBinding.instance.imageCache.maximumSize = 50;
    // 30M
    PaintingBinding.instance.imageCache.maximumSizeBytes = 30 * 1024 * 1024;
  }
}
