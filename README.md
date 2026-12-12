# sijia_image

在原生侧解码图片，再交给 Flutter 显示的插件。支持网络图、本地文件、原生资源和 Flutter 资源，也能播放 GIF、WebP 等多帧图。

默认走 **Texture**：原生解码后交给 Flutter 纹理。把 `useBytesImage` 设为 `true` 时走 **Bytes Image**：原生返回图像数据，由 Flutter `Image` 绘制，并可以使用 `flutter_cache_manager` 做磁盘缓存。

图片的下载和解码由宿主 App 注册的原生加载器完成。未注册加载器时，请求会失败。

## 平台

| 平台 | 要求 |
| --- | --- |
| Android | minSdk 24 |
| iOS | 15.0 |
| macOS | 12.0 |
| HarmonyOS | 示例工程目标 SDK 5.1.0(18) |

Dart `>=3.9.2 <4.0.0`，Flutter `>=3.35.7`。

## 安装

插件未发布到 pub.dev，通过 Git 引入：

```yaml
dependencies:
  sijia_image:
    git:
      url: https://github.com/liusijia0525/sijia_image.git
```

`sijia_base_kit` 和 `flutter_cache_manager` 会随插件一起解析。`sijia_base_kit` 使用 MIT 许可，并固定到提交 `f0038b17480b882a750defe22b7eeabce9c3f8394f8d47a4ea45ffd734580162`。

## 注册原生加载器

显示图片前，在原生启动流程里注册加载器。加载器负责按地址取出 `http` / `https`、`file://`、`asset://` 图片，并回传单帧位图或多帧序列。查询「图片在本地的缓存路径」时，再注册路径回调。

示例实现：

- Android（Glide）：`example/android/app/src/main/java/com/sijia/flutter/sijia_image_example/sijia_image_loader/`
- iOS（SDWebImage）：`example/ios/Runner/SijiaImageLoader/`
- macOS：`example/macos/Runner/SijiaImageLoader/`
- HarmonyOS：`example/ohos/entry/src/main/ets/image_loader/`

Android：

```java
SJImage.registerLoadImageDelegate(new SJLoadImage());
SJImage.registerGetImageLocalPathDelegate(new SJGetImageLocalPath());
```

iOS / macOS：

```objc
[SJImage registerLoadImageDelegate:[[SJLoadImage alloc] init]];
[SJImage registerGetImageLocalPathDelegate:[[SJGetImageLocalPath alloc] init]];
```

HarmonyOS，在 `configureFlutterEngine` 中：

```ets
import { SJImageLoader } from 'sijia_image/src/main/ets/components/plugin/loader/SJImageLoader'

SJImageLoader.loadImageDelegate = new SJLoadImage(applicationContext, context)
SJImageLoader.getImageLocalPathDelegate = new SJGetImageLocalPath(applicationContext, context)
```

插件能显示哪些格式，取决于加载器。示例里的 SVG 由 `flutter_svg` 单独绘制，没有交给 `SJImage`。

## 图片地址

| 类型 | 写法 |
| --- | --- |
| 网络图片 | `https://example.com/a.jpg` |
| 本地文件 | `file:///path/to/a.png` |
| 原生资源 | `asset://images/a.png` |
| Flutter 资源 | `assets/images/a.png` |

## 使用

```dart
import 'package:sijia_image/sijia_image.dart';

SJImage(
  'https://example.com/photo.jpg',
  width: 120,
  height: 120,
  fit: BoxFit.cover,
  loadingBuilder: (context, child, progress) {
    if (progress == null) {
      return child;
    }
    return const Center(child: CircularProgressIndicator());
  },
  errorBuilder: (context, error, stackTrace) {
    return const Icon(Icons.broken_image);
  },
)
```

不传 `width` / `height` 时，组件用父级约束作为显示尺寸。约束无效（宽或高不大于 0）时不绘制。

常用参数：

| 参数 | 默认值 | 作用 |
| --- | --- | --- |
| `fit` / `alignment` / `scale` | `BoxFit.cover` / `Alignment.center` / `1.0` | 与 Flutter `Image` 一致 |
| `requestSmallImage` | `true` | 按显示尺寸向地址追加阿里云 OSS 缩放参数 |
| `showSmallImage` | `true` | 按显示尺寸让原生解码；关闭后按最大 4096 像素解码 |
| `useCacheProvider` | `false` | 复用相同地址和尺寸的 `ImageProvider` |
| `useBytesImage` | `false` | 改用 Bytes Image |

`requestSmallImage` 只处理还没有 `x-oss-process=` 的 `http` / `https` 地址，追加：

```text
x-oss-process=image/resize,m_lfit,w_<像素宽>,h_<像素高>
```

像素宽高是控件逻辑尺寸乘以设备像素比，单边不超过 4096。已带 `x-oss-process` 的地址保持原样。

直接指定渲染方式时，使用 `SJTextureImage` 或 `SJBytesImage`。参数与 `SJImage` 相同，并且需要同时传入宽高。

## 预加载和缓存

```dart
// 提前解码。宽高是交给原生的像素上限。
await SJImageHelper.preload(url, 400, 400);

// 把 Flutter ImageCache 调成最多 50 张、30MB。
SJImageHelper.setupImageCacheSize();

// 清空插件自己持有的 Provider 缓存。
SJImageCache.clearAll();
```

阿里云 OSS 视频截帧：

```dart
final cover = SJImageHelper.getVideoSnapshotUrl(
  videoUrl: videoUrl,
  atTime: 0,
  width: 200,
  height: 200,
);
```

应用进入后台时，插件会暂停图片加载，回到前台后继续。

## 示例

```shell
cd example
flutter run
```

示例覆盖网络图、本地文件、原生资源、Flutter 资源，以及 GIF / WebP。鸿蒙工程在 `example/ohos`，克隆后需要在 DevEco Studio 中配置本机签名。

## 参考

- [鸿蒙原生开发示例](https://gitee.com/openharmony/applications_app_samples/tree/master/code/BasicFeature/Native)

## 测试

示例里的 Dart 测试在 `example/test/`。不依赖设备的用例：

```shell
cd example
flutter test test/bytes_image_provider_multiframe_test.dart
```

Android 与鸿蒙的深度测试是设备入口，分别用 `example/test/android_deep_test.dart` 和 `example/test/ohos_deep_test.dart` 启动。鸿蒙宿主在 `example/ohos/entry/src/main/ets/deep_test/`。

## License

本仓库使用 [MIT](LICENSE)。依赖 `sijia_base_kit` 同样使用 MIT。
