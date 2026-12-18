import 'package:plugin_platform_interface/plugin_platform_interface.dart';
import 'image_method_channel.dart';

const String tag = 'SJImage';
const String tag1 = 'SJImagePlatformInterface';

abstract class SJImagePlatformInterface extends PlatformInterface {
  /// Constructs a SJImagePlatformInterface.
  SJImagePlatformInterface() : super(token: _token);

  static final Object _token = Object();

  static SJImagePlatformInterface _instance = SJImageMethodChannel();

  /// The default instance of [SJImagePlatformInterface] to use.
  ///
  /// Defaults to [SJImageMethodChannel].
  static SJImagePlatformInterface get instance => _instance;

  /// Platform-specific implementations should set this with their own
  /// platform-specific class that extends [SJImagePlatformInterface] when
  /// they register themselves.
  static set instance(SJImagePlatformInterface instance) {
    PlatformInterface.verifyToken(instance, _token);
    _instance = instance;
  }

  /// 预加载
  Future<bool> preload(String requestId, String url, int width, int height, double scale) async {
    throw UnimplementedError('preload() has not been implemented.');
  }

  /// 获取图片本地路径
  /// [url]: URL of the image to load.
  /// [width]: Maximum width of the loaded image.
  /// [height]: Maximum height of the loaded image.
  /// [scale]: Scale of the image.
  /// Returns the local path of the loaded image.
  Future<String?> getImageLocalPath(String requestId, String url, int width, int height, double scale) async {
    throw UnimplementedError('getImageLocalPath() has not been implemented.');
  }

  /// ImageTexture
  /// [url]: URL of the image to load.
  /// [width]: Maximum width of the loaded image.
  /// [height]: Maximum height of the loaded image.
  /// [scale]: Scale of the image.
  /// Returns the texture id of the loaded image.
  Future<Map?> requestImageTexture(String requestId, String url, int width, int height, double scale) async {
    throw UnimplementedError('requestImageTexture() has not been implemented.');
  }

  /// ImageTexture
  /// [url]: URL of the image to load.
  /// [width]: Maximum width of the loaded image.
  /// [height]: Maximum height of the loaded image.
  /// [scale]: Scale of the image.
  /// Returns true if the image is released successfully, otherwise false.
  Future<bool> releaseImageTexture(String requestId, String url, int width, int height, double scale) async {
    throw UnimplementedError('releaseImageTexture() has not been implemented.');
  }

  /// ImageBytes
  /// [url]: URL of the image to load.
  /// [width]: Maximum width of the loaded image.
  /// [height]: Maximum height of the loaded image.
  /// [scale]: Scale of the image.
  /// Returns info of the loaded image.
  Future<Map?> requestImageBytes(String requestId, String url, int width, int height, double scale) async {
    throw UnimplementedError('requestImageBytes() has not been implemented.');
  }

  /// ImageBytes
  /// [url]: URL of the image to load.
  /// [width]: Maximum width of the loaded image.
  /// [height]: Maximum height of the loaded image.
  /// [scale]: Scale of the image.
  /// Returns true if the image is released successfully, otherwise false.
  Future<bool> releaseImageBytes(String requestId, String url, int width, int height, double scale) async {
    throw UnimplementedError('releaseImageBytes() has not been implemented.');
  }

  /// Set app in background
  Future<void> setAppInBackground(bool isAppInBackground) async {
    throw UnimplementedError('setAppInBackground() has not been implemented.');
  }
}
