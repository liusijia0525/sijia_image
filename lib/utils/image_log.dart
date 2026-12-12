import 'package:sijia_base_kit/log/log.dart';

/// 日志
class SJImageLog {
  /// 是否打印日志
  static bool debugEnabled = false;

  static void d(
    String msg,
    Map? extra, {
    required String tag,
    String? tag1,
    String? tag2,
    String? tag3,
  }) {
    if (debugEnabled) {
      SJLog.d(msg, extra, tag: tag, tag1: tag1, tag2: tag2, tag3: tag3);
    }
  }

  static void i(
    String msg,
    Map? extra, {
    required String tag,
    String? tag1,
    String? tag2,
    String? tag3,
  }) {
    SJLog.i(msg, extra, tag: tag, tag1: tag1, tag2: tag2, tag3: tag3);
  }

  static void e(
    String msg,
    Map? extra, {
    required String tag,
    String? tag1,
    String? tag2,
    String? tag3,
  }) {
    SJLog.e(msg, extra, tag: tag, tag1: tag1, tag2: tag2, tag3: tag3);
  }
}
