import 'dart:io';

import 'package:flutter/services.dart';
import 'package:sijia_base_kit/sijia_base_kit.dart';
import 'package:sijia_image/sijia_image.dart';
import 'package:sijia_image/image_platform_interface.dart';
import 'package:sijia_image/utils/image_helper.dart';
import 'package:sijia_image/utils/image_log.dart';
import 'package:sijia_image_example/local/prefs.dart';

const String tag = 'SJImage';
const String tag1 = 'SijiaImageExample';

void main() {
  final String uniqueId = WidgetsFlutterBinding.ensureInitialized().platformDispatcher.defaultRouteName;
  SJBaseKit.setup();
  SJLog.d('uniqueId=$uniqueId', null, tag: tag, tag1: tag1);
  SJImageLog.debugEnabled = true;
  runApp(const MyApp());
}

class MyApp extends StatefulWidget {
  const MyApp({
    super.key,
    this.isDetached = false,
  });

  /// 解决返回原生页面时dispose方法未被触发的问题
  final bool isDetached;

  @override
  State<MyApp> createState() => MyAppState();
}

class MyAppState extends State<MyApp> with WidgetsBindingObserver {
  SJDataModel<String> title = SJDataModel<String>('sijia_image');
  SJDataModel<int> bodyForType = SJDataModel<int>(0);
  List<String> list = [];
  int index = 0;
  String localPathResult = '';
  bool checkingLocalPath = false;

  @override
  void initState() {
    super.initState();

    /// AppLifecycleState
    WidgetsBinding.instance.addObserver(this);

    SP.getInt('bodyForType').then((value) {
      if (value != null) {
        bodyForType.value = value;
        bodyForType.refresh();
        SJLog.d('bodyForType.value=${bodyForType.value}', null, tag: tag, tag1: tag1);
      }
    });

    list.add('https://pic2.zhimg.com/v2-f5d7b263766067845e44b27de925c3ad_b.webp');
    list.add('https://huiliu-staging-resources.huiliu.net/resources/gmb53dut3kfnkvnwc5zvret1x3wi?x-oss-process=image/resize,m_lfit,w_155,h_155');
    list.add('https://huiliu-production-resources.huiliu.net/resources/izumdcqy8wsuolxvyy8rjl5jh2xj');
    list.add('https://t7.baidu.com/it/u=1500677962,618012949&fm=193');
    list.add('https://t7.baidu.com/it/u=965147486,2756855878&fm=193&f=GIF');
    list.add('https://pic.rmb.bdstatic.com/bjh/240726/dump/d6135c3a31be8c4ef08ddd05d9bb6e95.gif');

    list.add('https://oss-whale-peach.meetwhale.com/wos%2Fdefault%2FdThU7i90YBm8XrPIHLFlD%2Ficon_appfy_time_hourglass.svg'); // 网络SVG
    list.add('https://img.zcool.cn/community/017bc85fc0cdbb11013fdcc78f8de1.gif'); // 网络GIF
    list.add('https://img0.baidu.com/it/u=3358258296,36412822&fm=253&fmt=auto&app=120&f=JPEG?w=1422&h=800');
    list.add('asset://images/img01.png'); // Native assets
    list.add('asset://images/img02.gif'); // Native assets，GIF
    list.add('asset://images/img03.svg'); // Native assets，SVG
    list.add('asset://images/img04.webp'); // Native assets，WebP
    list.add('assets/images/good.png'); // Flutter assets
    list.add('assets/images/icon_lock.svg'); // Flutter assets
    list.add('assets/images/icon_hourglass.svg'); // Flutter assets，SVG
    prepareLocalFile();

    for (int i = 0; i < list.length; i++) {
      String url = list[i];
      if (url.startsWith('http')) {
        // 预加载网络图片
        // SJImageHelper.preload(url, 5000, 5000);
      }
    }
  }

  Future<void> prepareLocalFile() async {
    final ByteData data = await rootBundle.load('assets/images/good.png');
    final File file = File('${Directory.systemTemp.path}/sijia_image_local.png');
    await file.writeAsBytes(data.buffer.asUint8List(data.offsetInBytes, data.lengthInBytes), flush: true);
    if (!mounted) {
      return;
    }
    setState(() {
      list.add('file://${file.path}'); // Native file
    });
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    super.didChangeAppLifecycleState(state);
    switch (state) {
      case AppLifecycleState.detached:
        // 解决返回原生页面时dispose方法未被触发的问题
        runApp(const MyApp(isDetached: true));
        PaintingBinding.instance.imageCache.clear();
        PaintingBinding.instance.imageCache.clearLiveImages();
        break;
      case AppLifecycleState.paused:
        // 应用进入后台
        break;
      case AppLifecycleState.resumed:
        // 应用回到前台
        SJImageHelper.setAppInBackground(false);
        break;
      default:
        break;
    }
  }

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      home: Scaffold(
        appBar: AppBar(
          title: SJWidget(
            title,
            builder: (context) {
              return Text(title.value);
            },
          ),
          actions: <Widget>[
            IconButton(
              icon: const Icon(Icons.reorder),
              tooltip: '切换显示类型',
              onPressed: () {
                setState(() {
                  bodyForType.value++;
                  bodyForType.refresh();
                  SJLog.d('bodyForType.value=${bodyForType.value}', null, tag: tag, tag1: tag1);
                });
              },
            ),
            IconButton(
              icon: const Icon(Icons.skip_previous),
              tooltip: '上一个',
              onPressed: () {
                setState(() {
                  index--;
                  if (index == -1) {
                    index = list.length - 1;
                  }
                  SJLog.d('上一个, index=$index', null, tag: tag, tag1: tag1);
                });
              },
            ),
            IconButton(
              icon: const Icon(Icons.skip_next),
              tooltip: '下一个',
              onPressed: () {
                setState(() {
                  index++;
                  if (index >= list.length) {
                    index = 0;
                  }
                  SJLog.d('下一个, index=$index', null, tag: tag, tag1: tag1);
                });
              },
            ),
            IconButton(
              icon: const Icon(Icons.refresh),
              tooltip: '刷新',
              onPressed: () {
                setState(() {
                  SJLog.d('刷新, index=$index', null, tag: tag, tag1: tag1);
                });
              },
            ),
            IconButton(
              icon: const Icon(Icons.folder_open),
              tooltip: '验证本地路径',
              onPressed: checkingLocalPath ? null : verifyGetImageLocalPath,
            ),
          ],
        ),
        body: Stack(
          children: [
            SJWidget(
              bodyForType,
              builder: (context) {
                return _body(context);
              },
            ),
            Align(
              alignment: Alignment.topLeft,
              child: Container(
                constraints: const BoxConstraints(maxHeight: 220),
                color: Color(0xB3FFFFFF),
                child: SingleChildScrollView(
                  padding: const EdgeInsets.all(8),
                  child: Text(
                    'index=$index,\nurl=${list[index]}\n$localPathResult',
                    style: const TextStyle(
                      color: Colors.black,
                    ),
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Future<void> verifyGetImageLocalPath() async {
    if (checkingLocalPath || list.isEmpty) {
      return;
    }
    setState(() {
      checkingLocalPath = true;
      localPathResult = 'SJGetImageLocalPath 验证中...';
    });
    final StringBuffer buffer = StringBuffer();
    for (int i = 0; i < list.length; i++) {
      final String url = list[i];
      final String line = await _verifyLocalPath(i, url);
      buffer.writeln(line);
      SJLog.d(line, null, tag: tag, tag1: tag1);
    }
    if (!mounted) {
      return;
    }
    setState(() {
      checkingLocalPath = false;
      localPathResult = buffer.toString();
    });
  }

  Future<String> _verifyLocalPath(int i, String url) async {
    final String requestId = SJUniqueKey.uuid();
    try {
      final String? path = await SJImagePlatformInterface.instance.getImageLocalPath(requestId, url, 0, 0, 1.0);
      if (path == null || path.isEmpty) {
        return '[$i] empty | $url';
      }
      final File file = File(path);
      final bool exists = file.existsSync();
      final int length = exists ? file.lengthSync() : -1;
      return '[$i] exists=$exists, length=$length | $path | $url';
    } catch (error) {
      return '[$i] error=$error | $url';
    }
  }

  Widget _body(BuildContext context) {
    if (bodyForType.value == 0) {
      return _body01(context);
    } else if (bodyForType.value == 1) {
      return _body02(context);
    } else if (bodyForType.value == 2) {
      return _body03(context);
    }

    // reset
    bodyForType.value = 0;
    return _body(context);
  }

  Widget _body01(BuildContext context) {
    title.update('AssetImage', sync: false);
    return const Center(
      child: Image(
        image: AssetImage('assets/images/good.png'),
        fit: BoxFit.contain,
      ),
    );
  }

  /// SJPlatformImage
  Widget _body02(BuildContext context) {
    title.update('SJPlatformImage', sync: false);
    String url = list[index];
    SJLog.d('_body02: url=$url', null, tag: tag, tag1: tag1);
    return Center(
      child: Container(
        color: Colors.red,
        child: SJImage(
          url,
          fit: BoxFit.contain,
          useSijiaPlatformImage: true,
          loadingBuilder: (BuildContext context, Widget child, ImageChunkEvent? loadingProgress) {
            return Center(
              child: CircularProgressIndicator(
                backgroundColor: Colors.grey[200],
                valueColor: const AlwaysStoppedAnimation(Colors.blue),
              ),
            );
          },
        ),
      ),
    );
  }

  /// SJTextureImage
  Widget _body03(BuildContext context) {
    title.update('SJTextureImage', sync: false);
    String url = list[index];
    SJLog.d('_body03: url=$url', null, tag: tag, tag1: tag1);
    return Center(
      child: Container(
        color: Colors.red,
        child: SJImage(
          url,
          fit: BoxFit.contain,
          useSijiaPlatformImage: false,
          loadingBuilder: (BuildContext context, Widget child, ImageChunkEvent? loadingProgress) {
            return Center(
              child: CircularProgressIndicator(
                backgroundColor: Colors.grey[200],
                valueColor: const AlwaysStoppedAnimation<Color>(Colors.blue),
              ),
            );
          },
        ),
      ),
    );
  }
}
