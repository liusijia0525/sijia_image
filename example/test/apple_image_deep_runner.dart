import 'dart:async';
import 'dart:convert';
import 'dart:developer' as developer;
import 'dart:ffi' as ffi;
import 'dart:io';
import 'dart:isolate';
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:sijia_image/bytes_image/bytes_image_provider.dart';
import 'package:sijia_image/image_platform_interface.dart';
import 'package:sijia_image/texture_image/texture_image.dart';
import 'package:sijia_image/texture_image/texture_image_info.dart';

const _host = MethodChannel('sj_deep_test/host');

Map<String, dynamic> _map(Object? value) => Map<String, dynamic>.from(value as Map);

int _hash(List<int> bytes) {
  var value = 2166136261;
  for (final byte in bytes) {
    value = ((value ^ byte) * 16777619) & 0xffffffff;
  }
  return value;
}

Future<void> runAppleImageDeepTest(String platformName) async {
  if (Platform.environment['FLUTTER_TEST'] == 'true') return;
  WidgetsFlutterBinding.ensureInitialized();
  final runner = AppleImageDeepRunner(platformName);
  final bootstrap = _map(await _host.invokeMethod<Object>('bootstrap'));
  runner.bootstrap = bootstrap;
  final server = await runner.startFixtureServer();
  runner.httpBaseUrl = 'http://${server.address.address}:${server.port}';
  runner.registerExtensions();
  _host.setMethodCallHandler((call) async {
    if (call.method == 'runAll') return runner.runAll();
    throw MissingPluginException(call.method);
  });
  FlutterError.onError = (details) {
    FlutterError.presentError(details);
    runner.unexpected(details.exception, details.stack);
  };
  ui.PlatformDispatcher.instance.onError = (error, stack) {
    runner.unexpected(error, stack);
    return true;
  };
  runApp(
    MaterialApp(
      home: Scaffold(
        body: Center(
          child: RepaintBoundary(
            key: runner.captureKey,
            child: ValueListenableBuilder<Widget>(
              valueListenable: runner.stage,
              builder: (_, child, _) => ColoredBox(color: Colors.black, child: child),
            ),
          ),
        ),
      ),
    ),
  );
  WidgetsBinding.instance.addPostFrameCallback((_) => unawaited(runner.runAll()));
  final service = await developer.Service.getInfo();
  runner.event('vm.service', {
    'serverUri': service.serverUri?.toString(),
    'isolateId': developer.Service.getIsolateId(Isolate.current),
  });
}

class AppleImageDeepRunner {
  AppleImageDeepRunner(this.platformName);

  final String platformName;
  final stage = ValueNotifier<Widget>(const SizedBox.shrink());
  final captureKey = GlobalKey();
  final checks = <Map<String, dynamic>>[];
  final errors = <String>[];
  final cases = <Map<String, dynamic>>[];
  final providerRefs = <WeakReference<Object>>[];
  final imageRefs = <WeakReference<ui.Image>>[];
  final codecRefs = <WeakReference<ui.Codec>>[];
  final records = <Map<String, dynamic>>[];
  late Map<String, dynamic> bootstrap;
  late String httpBaseUrl;
  HttpServer? server;
  int runIndex = 0;
  int sequence = 0;
  bool busy = false;
  Map<String, dynamic>? lastReport;

  Future<HttpServer> startFixtureServer() async {
    final good = await _assetBytes('assets/images/good.png');
    final animated = await _assetBytes('assets/images/deep_animated.gif');
    final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    this.server = server;
    unawaited(
      server.forEach((request) async {
        final path = request.uri.path;
        if (path == '/slow.gif') {
          await Future<void>.delayed(const Duration(seconds: 3));
        }
        if (path == '/missing.png') {
          request.response.statusCode = HttpStatus.notFound;
          await request.response.close();
          return;
        }
        if (path == '/corrupt.png') {
          request.response.statusCode = HttpStatus.ok;
          request.response.add(const [1, 2, 3, 4, 5]);
          await request.response.close();
          return;
        }
        final bytes = path.endsWith('.gif') ? animated : good;
        request.response.headers.contentType = ContentType('image', path.endsWith('.gif') ? 'gif' : 'png');
        request.response.contentLength = bytes.length;
        request.response.add(bytes);
        await request.response.close();
      }),
    );
    return server;
  }

  Future<Uint8List> _assetBytes(String name) async {
    final data = await rootBundle.load(name);
    return Uint8List.fromList(data.buffer.asUint8List(data.offsetInBytes, data.lengthInBytes));
  }

  void event(String name, [Map<String, dynamic> fields = const {}]) {
    final row = <String, dynamic>{
      'package': 'sijia_image',
      'platform': platformName,
      'runIndex': runIndex,
      'engineId': bootstrap['engineId'],
      'sessionId': bootstrap['sessionId'],
      'event': name,
      'time': DateTime.now().toIso8601String(),
      ...fields,
    };
    records.add(row);
    debugPrintSynchronously('[SJDeepTest] ${jsonEncode(row)}');
    unawaited(
      _host.invokeMethod<void>('recordEvent', row).catchError((Object error) {
        errors.add('recordEvent: $error');
      }),
    );
  }

  void check(bool passed, String name, [Map<String, dynamic> details = const {}]) {
    final row = <String, dynamic>{'runIndex': runIndex, 'name': name, 'passed': passed, ...details};
    checks.add(row);
    event('check', row);
    if (!passed) throw StateError(name);
  }

  void unexpected(Object error, StackTrace? stack) {
    errors.add('$error');
    event('async.error', {'error': '$error', 'stack': '$stack'});
  }

  Future<Map<String, dynamic>> call(String method, [Map<String, dynamic> args = const {}]) async {
    return _map(await _host.invokeMethod<Object>(method, args).timeout(const Duration(seconds: 30)));
  }

  Future<void> show(Widget widget) async {
    stage.value = widget;
    await WidgetsBinding.instance.endOfFrame;
  }

  Future<void> clear() => show(const SizedBox.shrink());

  Future<void> waitFor(String name, FutureOr<bool> Function() predicate, {int seconds = 12}) async {
    final watch = Stopwatch()..start();
    while (watch.elapsed < Duration(seconds: seconds)) {
      if (await predicate()) return;
      await Future<void>.delayed(const Duration(milliseconds: 60));
    }
    throw TimeoutException(name);
  }

  Future<void> test(String name, Future<void> Function() body) async {
    final before = checks.length;
    final watch = Stopwatch()..start();
    event('case.start', {'name': name});
    try {
      await body().timeout(const Duration(seconds: 45));
    } catch (error, stack) {
      if (!checks.skip(before).any((check) => check['passed'] == false)) {
        checks.add({'runIndex': runIndex, 'name': name, 'passed': false, 'error': '$error'});
      }
      event('case.error', {'name': name, 'error': '$error', 'stack': '$stack'});
    } finally {
      cases.add({'name': name, 'passed': !checks.skip(before).any((check) => check['passed'] == false), 'ms': watch.elapsedMilliseconds});
      await clear();
    }
  }

  Future<Map<String, dynamic>> reference(Uint8List bytes) async {
    final codec = await ui.instantiateImageCodec(bytes);
    codecRefs.add(WeakReference(codec));
    try {
      final frame = await codec.getNextFrame();
      imageRefs.add(WeakReference(frame.image));
      try {
        final data = (await frame.image.toByteData(format: ui.ImageByteFormat.rawRgba))!.buffer.asUint8List();
        return {'width': frame.image.width, 'height': frame.image.height, 'hash': _hash(data), 'frameCount': codec.frameCount};
      } finally {
        frame.image.dispose();
      }
    } finally {
      codec.dispose();
    }
  }

  Future<Uint8List> download(String path) async {
    final client = HttpClient()..connectionTimeout = const Duration(seconds: 8);
    try {
      final response = await (await client.getUrl(Uri.parse('$httpBaseUrl/$path'))).close();
      if (response.statusCode != HttpStatus.ok) throw HttpException('HTTP ${response.statusCode}: $path');
      return Uint8List.fromList(await response.fold<List<int>>(<int>[], (all, chunk) => all..addAll(chunk)));
    } finally {
      client.close(force: true);
    }
  }

  Future<void> bytesCase(String url, {Map<String, dynamic>? expected, int width = 0, int height = 0, double scale = 1}) async {
    final id = 'apple-bytes-$runIndex-${++sequence}';
    final api = SJImagePlatformInterface.instance;
    final value = await api.requestImageBytes(id, url, width, height, scale);
    try {
      check(value != null, 'native bytes request returns data', {'url': url});
      final result = _map(value);
      final pointer = result['pointer'] as int? ?? 0;
      final length = result['length'] as int? ?? 0;
      final actualWidth = result['width'] as int? ?? 0;
      final actualHeight = result['height'] as int? ?? 0;
      final rowBytes = result['rowBytes'] as int? ?? 0;
      check(pointer != 0 && length >= rowBytes * actualHeight && actualWidth > 0 && actualHeight > 0, 'native bytes expose a valid row layout', result);
      final raw = ffi.Pointer<ffi.Uint8>.fromAddress(pointer).asTypedList(length);
      final logical = <int>[];
      for (var y = 0; y < actualHeight; y++) {
        logical.addAll(raw.sublist(y * rowBytes, y * rowBytes + actualWidth * 4));
      }
      check(logical.any((byte) => byte != 0), 'native bytes contain non-zero image pixels', {'hash': _hash(logical)});
      if (expected != null) {
        check(actualWidth == expected['width'] && actualHeight == expected['height'], 'native bytes dimensions match independent Flutter decode', {
          'actual': [actualWidth, actualHeight],
          'expected': [expected['width'], expected['height']],
        });
      }
      if (width > 0) check(actualWidth <= width, 'native bytes honor width bound', {'actualWidth': actualWidth, 'width': width});
      if (height > 0) check(actualHeight <= height, 'native bytes honor height bound', {'actualHeight': actualHeight, 'height': height});
    } finally {
      await api.releaseImageBytes(id, url, width, height, scale);
    }
  }

  Future<void> textureCase(String url, {bool animated = false, int width = 0, int height = 0, double scale = 1}) async {
    final provider = SJTextureImageProvider(url, width, height, scale);
    providerRefs.add(WeakReference(provider));
    ImageInfo? info;
    try {
      info = await provider.load();
      imageRefs.add(WeakReference(info.image));
      check(info is SJTextureImageInfo, 'texture provider returns SJTextureImageInfo', {'url': url, 'type': '${info.runtimeType}'});
      final texture = info as SJTextureImageInfo;
      check(texture.textureId >= 0 && texture.textureWidth > 0 && texture.textureHeight > 0, 'texture metadata has valid dimensions', {
        'textureId': texture.textureId,
        'textureWidth': texture.textureWidth,
        'textureHeight': texture.textureHeight,
      });
      if (animated) check(texture.isMultiFrameImage, 'native texture reports animated source', {'url': url});
      await show(SizedBox(width: 128, height: 128, child: Texture(textureId: texture.textureId)));
      await Future<void>.delayed(const Duration(milliseconds: 150));
    } finally {
      info?.dispose();
      await provider.dispose();
    }
  }

  Future<void> multiframeCase(String url) async {
    final provider = SJBytesImageProvider(url, 0, 0, 1, isOneFrameImage: false);
    providerRefs.add(WeakReference(provider));
    final chunks = StreamController<ImageChunkEvent>();
    final chunkSubscription = chunks.stream.listen((_) {});
    ui.Codec? codec;
    try {
      codec = await provider.loadMultiFrameImage(provider, ui.instantiateImageCodecWithSize, chunks);
      codecRefs.add(WeakReference(codec));
      check(codec.frameCount > 1, 'production bytes provider keeps multiple frames', {'frameCount': codec.frameCount, 'url': url});
      for (var n = 0; n < codec.frameCount.clamp(1, 3); n++) {
        final frame = await codec.getNextFrame();
        imageRefs.add(WeakReference(frame.image));
        frame.image.dispose();
      }
    } finally {
      codec?.dispose();
      provider.dispose();
      await chunks.close();
      await chunkSubscription.cancel();
    }
  }

  Future<void> cancellationCase() async {
    final url = '$httpBaseUrl/slow.gif?run=$runIndex&n=${++sequence}';
    final provider = SJBytesImageProvider(url, 0, 0, 1, isOneFrameImage: false);
    providerRefs.add(WeakReference(provider));
    final chunks = StreamController<ImageChunkEvent>();
    final chunkSubscription = chunks.stream.listen((_) {});
    final future = provider.loadMultiFrameImage(provider, ui.instantiateImageCodecWithSize, chunks);
    await Future<void>.delayed(const Duration(milliseconds: 120));
    provider.dispose();
    Object? error;
    try {
      final codec = await future.timeout(const Duration(seconds: 10));
      codec.dispose();
    } catch (value) {
      error = value;
    } finally {
      await chunkSubscription.cancel();
      unawaited(chunks.close());
    }
    check(error != null, 'disposing an in-flight HTTP provider rejects late decode', {'error': '$error'});
    check(!provider.loading, 'cancelled provider clears loading state');
  }

  Future<void> lifecycleCase() async {
    final api = SJImagePlatformInterface.instance;
    await api.setAppInBackground(true);
    final blocked = await api.requestImageBytes('background-$runIndex', '$httpBaseUrl/image.png', 0, 0, 1);
    check(blocked == null, 'native bytes reject allocation while Dart app is backgrounded', {'result': blocked});
    await api.setAppInBackground(false);
    final resumed = await api.requestImageBytes('foreground-$runIndex', '$httpBaseUrl/image.png', 0, 0, 1);
    check(resumed != null, 'native bytes resume after foreground transition');
    await api.releaseImageBytes('foreground-$runIndex', '$httpBaseUrl/image.png', 0, 0, 1);
  }

  Future<void> runAll() async {
    if (busy) return;
    busy = true;
    runIndex++;
    event('suite.start');
    final before = checks.length;
    try {
      await SJImageHelper.ensureLifecycleObserver();
      await SJImagePlatformInterface.instance.setAppInBackground(false);
      final png = await download('image.png');
      final gif = await download('image.gif');
      final pngReference = await reference(png);
      final gifReference = await reference(gif);

      await test('startup', () async {
        check(Platform.isIOS || Platform.isMacOS, 'running on requested Apple platform', {'platform': platformName});
        check(pngReference['width'] > 0 && pngReference['height'] > 0, 'HTTP PNG fixture is deterministic', pngReference);
      });
      await test('bytes.http.static', () => bytesCase('$httpBaseUrl/image.png?run=$runIndex', expected: pngReference));
      await test('bytes.http.animated', () => bytesCase('$httpBaseUrl/image.gif?run=$runIndex', expected: gifReference));
      await test('texture.http.static', () => textureCase('$httpBaseUrl/image.png?run=$runIndex'));
      await test('texture.http.animated', () => textureCase('$httpBaseUrl/image.gif?run=$runIndex', animated: true));
      await test('preload.http.static', () async {
        final api = SJImagePlatformInterface.instance;
        final requestId = 'preload-$runIndex-${++sequence}';
        final url = '$httpBaseUrl/image.png?preload=$runIndex';
        final loaded = await api.preload(requestId, url, 0, 0, 1);
        check(loaded, 'native preload resolves a valid HTTP image', {'url': url, 'requestId': requestId});
      });
      await test('preload.invalid', () async {
        final api = SJImagePlatformInterface.instance;
        final requestId = 'preload-invalid-$runIndex-${++sequence}';
        final loaded = await api.preload(requestId, '$httpBaseUrl/missing.png', 0, 0, 1);
        check(!loaded, 'native preload reports an unavailable image', {'requestId': requestId});
      });
      await test('bytes.multiframe.flutter.asset', () => multiframeCase('assets/images/deep_animated.gif'));

      final directory = await Directory('${bootstrap['filesDir']}/sijia-image-deep').create(recursive: true);
      final local = File('${directory.path}/space 中文 #+%20.png');
      await local.writeAsBytes(png, flush: true);
      await test('bytes.file.encoded', () => bytesCase(local.uri.toString(), expected: pngReference));
      await test('texture.file.encoded', () => textureCase(local.uri.toString()));
      await test('local.path.delegate', () async {
        final path = await SJImagePlatformInterface.instance.getImageLocalPath('path-$runIndex', local.uri.toString(), 0, 0, 1);
        check(path == local.path, 'file URL delegate preserves Unicode and escaped percent', {'path': path, 'expected': local.path});
      });

      await test('bytes.flutter.asset', () async {
        await bytesCase('assets/images/good.png', expected: await reference(await _assetBytes('assets/images/good.png')));
      });
      await test('bytes.native.asset', () => bytesCase('asset://images/img01.png'));
      await test('texture.flutter.asset', () => textureCase('assets/images/good.png'));
      await test('texture.native.asset', () => textureCase('asset://images/img01.png'));
      await test('bytes.malformed', () async {
        for (final url in ['$httpBaseUrl/missing.png', '$httpBaseUrl/corrupt.png', 'file://${directory.path}/missing.png']) {
          final id = 'malformed-$runIndex-${++sequence}';
          final result = await SJImagePlatformInterface.instance.requestImageBytes(id, url, 0, 0, 1);
          check(result == null, 'invalid image returns null', {'url': url, 'result': result});
        }
      });
      await test('bytes.size.bound', () => bytesCase('$httpBaseUrl/image.png?bound=$runIndex', width: 8, height: 8, scale: 1));
      await test('provider.scale', () async {
        final provider = SJBytesImageProvider('$httpBaseUrl/image.png?scale=$runIndex', 0, 0, 2);
        providerRefs.add(WeakReference(provider));
        ImageInfo? info;
        try {
          info = await provider.loadOneFrameImage();
          check(info.scale == 2, 'ImageInfo keeps requested scale', {'scale': info.scale});
        } finally {
          info?.dispose();
          provider.dispose();
        }
      });
      await test('provider.cancellation', cancellationCase);
      await test('lifecycle.background.foreground', lifecycleCase);
      await test('pressure.release', () async {
        for (var n = 0; n < 8; n++) {
          await bytesCase('$httpBaseUrl/image.png?pressure=$runIndex-$n');
          await textureCase('$httpBaseUrl/image.png?pressure=$runIndex-$n');
        }
        await call('collect');
        check(providerRefs.where((ref) => ref.target != null).length < 16, 'provider references are released after pressure', {
          'aliveProviders': providerRefs.where((ref) => ref.target != null).length,
        });
      });
    } catch (error, stack) {
      unexpected(error, stack);
    } finally {
      await clear();
      await _host.invokeMethod<void>('finish', {
        'package': 'sijia_image',
        'platform': platformName,
        'runIndex': runIndex,
        'passed': checks.skip(before).where((check) => check['passed'] == true).length,
        'failed': checks.skip(before).where((check) => check['passed'] == false).length,
        'checks': checks.skip(before).toList(),
        'cases': cases.toList(),
        'asyncErrors': errors.toList(),
        'bootstrap': bootstrap,
      });
      event('suite.finish', {
        'passed': checks.where((check) => check['passed'] == true).length,
        'failed': checks.where((check) => check['passed'] == false).length,
      });
      busy = false;
      await server?.close(force: true);
      lastReport = {'platform': platformName, 'runIndex': runIndex, 'checks': checks.toList(), 'cases': cases.toList(), 'asyncErrors': errors.toList()};
    }
  }

  void registerExtensions() {
    if (!kDebugMode) return;
    developer.registerExtension('ext.sj.deepTest.runAll', (_, _) async {
      await runAll();
      return developer.ServiceExtensionResponse.result(jsonEncode(lastReport ?? {}));
    });
  }
}
