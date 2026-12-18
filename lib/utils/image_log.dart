import 'package:sijia_base_kit/log/log.dart';
import 'package:sijia_image/image_config.dart';

/// 日志
class SJImageLog {
  static void d(
    String msg,
    Map? extra, {
    required String tag,
    String? tag1,
    String? tag2,
    String? tag3,
  }) {
    if (SJImageConfig.printDebugLog) {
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
