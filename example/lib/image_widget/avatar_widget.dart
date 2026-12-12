part of 'image_widget.dart';

/// 用户头像（网络图）
class AvatarWidget extends ImageWidget {
  AvatarWidget(String url, {super.key}) : super(checkAvatarUrl(url));

  /// URL兼容处理
  static String checkAvatarUrl(String url) {
    if (url.isEmpty || url == 'null' || url == '{}' || url == '[]') {
      return '';
    }
    if (url.startsWith('http')) {
      return url;
    }
    if (url.startsWith('//')) {
      return 'https:$url';
    }
    return 'https://$url';
  }
}
