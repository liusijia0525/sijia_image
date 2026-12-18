import 'dart:async';
import 'dart:convert';
import 'dart:developer' as developer;
import 'dart:ffi' as ffi;
import 'dart:io';
import 'dart:isolate';
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:sijia_base_kit/sijia_base_kit.dart' show SJBaseKit;
import 'package:sijia_image/image_platform_interface.dart';
import 'package:sijia_image/bytes_image/bytes_image_provider.dart';
import 'package:sijia_image/texture_image/texture_image.dart';
import 'package:sijia_image/texture_image/texture_image_info.dart';

const _host = MethodChannel('sj_deep_test/host');
Map<String, dynamic> _map(Object? value) => Map<String, dynamic>.from(value as Map);
List<Map<String, dynamic>> _maps(Object? value) => value is List ? value.whereType<Map>().map(_map).toList() : [];
int _hash(List<int> bytes) {
  var value = 2166136261;
  for (final byte in bytes) {
    value = ((value ^ byte) * 16777619) & 0xffffffff;
  }
  return value;
}

bool _color(List<int> a, List<int> b) => a.length == 4 && b.length == 4 && List.generate(4, (i) => (a[i] - b[i]).abs() <= 3).every((v) => v);

Future<void> main() {
  // This file is a device entry point. The Flutter test runner discovers it, but the native host is not available there.
  if (Platform.environment['FLUTTER_TEST'] == 'true') {
    return Future<void>.value();
  }
  return _start(false);
}

@pragma('vm:entry-point')
Future<void> deepChildMain() => _start(true);

Future<void> _start(bool child) async {
  WidgetsFlutterBinding.ensureInitialized();
  SJBaseKit.initialize();
  final bootstrap = _map(await _host.invokeMethod<Object>('bootstrap'));
  final runner = ImageDeepRunner(bootstrap);
  FlutterError.onError = (details) {
    FlutterError.presentError(details);
    runner.unexpected(details.exception, details.stack);
  };
  ui.PlatformDispatcher.instance.onError = (error, stack) {
    runner.unexpected(error, stack);
    return true;
  };
  runner.registerExtensions();
  _host.setMethodCallHandler((call) async {
    if (call.method == 'runAll') return runner.runAll();
    throw MissingPluginException(call.method);
  });
  if (!child && bootstrap['isChild'] != true) {
    runApp(
      MaterialApp(
        home: Scaffold(
          body: Center(
            child: RepaintBoundary(
              key: runner.captureKey,
              child: SizedBox(
                width: 128,
                height: 128,
                child: ValueListenableBuilder<Widget>(
                  valueListenable: runner.stage,
                  builder: (_, value, _) => ColoredBox(
                    color: Colors.black,
                    child: Center(child: value),
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
    WidgetsBinding.instance.addPostFrameCallback((_) {
      unawaited(runner.runAll());
    });
  }
  final service = await developer.Service.getInfo();
  runner.event('vm.service', {'serverUri': service.serverUri?.toString(), 'isolateId': developer.Service.getIsolateId(Isolate.current)});
  if (child || bootstrap['isChild'] == true) {
    // A viewless engine intentionally has no attached Ability. Verify its real gate.
    await SJImageHelper.ensureLifecycleObserver();
    final response = await const MethodChannel('com.sijia.flutter/ImageMethodChannel').invokeMapMethod<String, dynamic>('requestImageBytes', {
      'requestId': 'child-${bootstrap['engineId']}',
      'url': '${bootstrap['httpBaseUrl']}/red.png',
      'width': 32,
      'height': 32,
      'scale': 1.0,
    });
    final denied = response?['error'] == 'app is in background.';
    runner.check(denied, 'unattached child explicitly refuses native allocation', {'response': response});
    await _host.invokeMethod<void>('probe.childReady', {'engineId': bootstrap['engineId'], 'denied': denied});
    runner.event('child.ready', {'nativeAllocationDenied': denied});
  }
}

// Keep ImageProvider.resolve, ImageCache and the production stream completer in
// the test path. Delay only delivery of a codec decoded by Flutter's real decoder.
class GatedCodecProvider extends SJBytesImageProvider {
  GatedCodecProvider() : super('assets/images/deep_animated.gif', 0, 0, 1, isOneFrameImage: false);
  final entered = Completer<ui.Codec>();
  final releaseCodec = Completer<void>();

  @override
  Future<ui.Codec> loadMultiFrameImage(
    SJBytesImageProvider key,
    ImageDecoderCallback decode,
    StreamController<ImageChunkEvent> chunkEvents,
  ) => super.loadMultiFrameImage(key, (buffer, {getTargetSize}) async {
    final codec = await decode(buffer, getTargetSize: getTargetSize);
    entered.complete(codec);
    await releaseCodec.future;
    return codec;
  }, chunkEvents);
}

class ImageDeepRunner {
  ImageDeepRunner(this.bootstrap);
  final Map<String, dynamic> bootstrap;
  final stage = ValueNotifier<Widget>(const SizedBox.shrink());
  final captureKey = GlobalKey();
  final checks = <Map<String, dynamic>>[];
  final errors = <String>[];
  final providerRefs = <WeakReference<Object>>[];
  final imageRefs = <WeakReference<ui.Image>>[];
  final codecRefs = <WeakReference<ui.Codec>>[];
  Future<void> records = Future<void>.value();
  int runIndex = 0;
  int sequence = 0;
  bool busy = false;
  Map<String, dynamic>? lastReport;
  String get base => bootstrap['httpBaseUrl'] as String;
  String get filesDir => bootstrap['filesDir'] as String;

  void event(String name, [Map<String, dynamic> fields = const {}]) {
    final row = <String, dynamic>{
      'package': 'sijia_image',
      'runIndex': runIndex,
      'engineId': bootstrap['engineId'],
      'sessionId': bootstrap['sessionId'],
      'event': name,
      'time': DateTime.now().toIso8601String(),
      ...fields,
    };
    debugPrintSynchronously('[SJDeepTest] ${jsonEncode(row)}');
    records = records.then((_) => _host.invokeMethod<void>('recordEvent', row)).catchError((Object e) {
      errors.add('recordEvent: $e');
    });
  }

  void check(bool passed, String name, [Map<String, dynamic> details = const {}]) {
    checks.add({'runIndex': runIndex, 'name': name, 'passed': passed, ...details});
    event('check', {'name': name, 'passed': passed, ...details});
    if (!passed) throw StateError(name);
  }

  void unexpected(Object error, StackTrace? stack) {
    errors.add('$error');
    checks.add({'runIndex': runIndex, 'name': 'unexpected async error', 'passed': false, 'error': '$error'});
    event('async.error', {'name': 'unexpected async error', 'passed': false, 'error': '$error', 'stack': '$stack'});
  }

  Future<Map<String, dynamic>> call(String method, [Map<String, dynamic> args = const {}]) async =>
      _map(await _host.invokeMethod<Object>(method, args).timeout(const Duration(seconds: 25)));
  Future<Map<String, dynamic>> native() async => _map((await call('snapshot'))['packageState']);
  Future<Map<String, dynamic>> pixels(String id) => call('probe.pixels', {'requestId': id});
  Future<void> show(Widget widget) async {
    stage.value = widget;
    await WidgetsBinding.instance.endOfFrame;
  }

  Future<void> clear() => show(const SizedBox.shrink());

  Future<void> wait(String name, FutureOr<bool> Function() predicate, {int seconds = 12}) async {
    final watch = Stopwatch()..start();
    while (watch.elapsed < Duration(seconds: seconds)) {
      if (await predicate()) return;
      await Future<void>.delayed(const Duration(milliseconds: 70));
    }
    throw TimeoutException(name);
  }

  Future<void> test(String name, Future<void> Function() body) async {
    event('case.start', {'name': name});
    final before = checks.length;
    try {
      await body();
      event('case.finish', {'name': name, 'passed': true});
    } catch (error, stack) {
      if (!checks.skip(before).any((c) => c['passed'] == false)) {
        checks.add({'runIndex': runIndex, 'name': name, 'passed': false, 'error': '$error', 'status': 'needs-fix'});
      }
      event('case.error', {'name': name, 'passed': false, 'status': 'needs-fix', 'error': '$error', 'stack': '$stack'});
    } finally {
      await clear();
    }
  }

  Future<Uint8List> download(String path) async {
    final client = HttpClient()..connectionTimeout = const Duration(seconds: 8);
    try {
      final response = await (await client.getUrl(Uri.parse('$base/$path'))).close();
      if (response.statusCode != 200) throw HttpException('HTTP ${response.statusCode}: $path');
      return Uint8List.fromList(await response.fold<List<int>>([], (a, b) => a..addAll(b)));
    } finally {
      client.close(force: true);
    }
  }

  Future<Map<String, dynamic>> reference(Uint8List bytes) async {
    final codec = await ui.instantiateImageCodec(bytes);
    final colors = <List<int>>[];
    Map<String, dynamic>? first;
    try {
      for (var n = 0; n < codec.frameCount.clamp(1, 4); n++) {
        final frame = await codec.getNextFrame();
        try {
          final data = (await frame.image.toByteData(format: ui.ImageByteFormat.rawRgba))!.buffer.asUint8List();
          final center = ((frame.image.height ~/ 2) * frame.image.width + frame.image.width ~/ 2) * 4;
          colors.add(data.sublist(center, center + 4));
          first ??= {'width': frame.image.width, 'height': frame.image.height, 'hash': _hash(data)};
        } finally {
          frame.image.dispose();
        }
      }
      return {...first!, 'frameCount': codec.frameCount, 'colors': colors};
    } finally {
      codec.dispose();
    }
  }

  Future<void> absent(String id) => wait('native manager releases $id', () async {
    final rows = _maps((await native())['records']).where((r) => r['requestId'] == id).toList();
    return rows.isNotEmpty && rows.every((r) => r['bytesManaged'] == false && r['textureManaged'] == false && r['completed'] == true);
  });

  Future<void> bytesCase(String url, {Map<String, dynamic>? expected, int width = 0, int height = 0, double scale = 1}) async {
    final id = 'deep-bytes-$runIndex-${++sequence}';
    final api = SJImagePlatformInterface.instance;
    final value = await api.requestImageBytes(id, url, width, height, scale);
    try {
      check(value != null, 'bytes request returns actual native data', {'url': url});
      final result = _map(value);
      final pointer = result['pointer'] as int;
      final length = result['length'] as int;
      final w = result['width'] as int, h = result['height'] as int;
      final rowBytes = result['rowBytes'] as int;
      check(pointer > 0 && w > 0 && h > 0 && rowBytes >= w * 4 && length >= rowBytes * h, 'native pointer/row layout valid', result);
      final data = Uint8List.fromList(ffi.Pointer<ffi.Uint8>.fromAddress(pointer).asTypedList(length));
      final logical = <int>[];
      for (var y = 0; y < h; y++) {
        logical.addAll(data.sublist(y * rowBytes, y * rowBytes + w * 4));
      }
      if (result['flutterPixelFormat'] == 1) {
        for (var p = 0; p < logical.length; p += 4) {
          final r = logical[p];
          logical[p] = logical[p + 2];
          logical[p + 2] = r;
        }
      }
      final actual = await pixels(id);
      check(_hash(logical) == actual['rgbaHash'], 'Dart reads real bytes equal to actual PixelMap', {
        'requestId': id,
        'hash': _hash(logical),
        'native': actual,
      });
      if (expected != null) {
        check(w == expected['width'] && h == expected['height'] && _hash(logical) == expected['hash'], 'native bytes equal independent Flutter decode', {
          'actualWidth': w,
          'actualHeight': h,
          'actualHash': _hash(logical),
          'expected': expected,
        });
      }
      if (width > 0) check(w <= width, 'width bound is not multiplied by scale twice');
      if (height > 0) check(h <= height, 'height bound is respected');
    } finally {
      await api.releaseImageBytes(id, url, width, height, scale);
    }
    await absent(id);
  }

  Future<List<int>> screenPixel() async {
    final boundary = captureKey.currentContext!.findRenderObject()! as RenderRepaintBoundary;
    final image = await boundary.toImage(pixelRatio: 1);
    try {
      final data = (await image.toByteData(format: ui.ImageByteFormat.rawRgba))!.buffer.asUint8List();
      final offset = ((image.height ~/ 2) * image.width + image.width ~/ 2) * 4;
      return data.sublist(offset, offset + 4);
    } finally {
      image.dispose();
    }
  }

  Future<void> textureCase(String url, {bool animated = false, List<List<int>>? expectedColors}) async {
    final provider = SJTextureImageProvider(url, 0, 0, 1);
    providerRefs.add(WeakReference(provider));
    ImageInfo? info;
    try {
      info = await provider.load();
      imageRefs.add(WeakReference(info.image));
      check(info is SJTextureImageInfo && info.textureId >= 0 && info.textureWidth > 0 && info.textureHeight > 0, 'provider supplies real texture metadata', {
        'url': url,
      });
      final texture = info as SJTextureImageInfo;
      final actual = await pixels(provider.requestId);
      check(actual['width'] == texture.textureWidth && actual['height'] == texture.textureHeight, 'texture size equals native PixelMap');
      if (animated) check(actual['frameCount'] > 1 && texture.isMultiFrameImage, 'actual animated image has multiple decoded frames');
      await show(
        SizedBox(
          width: 128,
          height: 128,
          child: Texture(textureId: texture.textureId, filterQuality: FilterQuality.none),
        ),
      );
      final colors = expectedColors ?? [(actual['centerRgba'] as List).cast<int>()];
      final rendered = <String>{};
      final indices = <int>{};
      for (var n = 0; n < (animated ? 24 : 8); n++) {
        final color = await screenPixel();
        if (colors.any((c) => _color(color, c))) rendered.add(color.join(','));
        indices.add((await pixels(provider.requestId))['frameIndex'] as int);
        if (!animated && rendered.isNotEmpty) break;
        await Future<void>.delayed(const Duration(milliseconds: 90));
      }
      check(rendered.isNotEmpty, 'rendered external texture has expected real pixel color', {'colors': rendered.toList(), 'expected': colors});
      if (animated) {
        check(rendered.length >= 2 && indices.length >= 2, 'native frames and rendered texture both advance', {
          'rendered': rendered.toList(),
          'indices': indices.toList(),
        });
      }
    } finally {
      await clear();
      info?.dispose();
      await provider.dispose();
    }
    await absent(provider.requestId);
  }

  Future<void> retryFile(String path, Uint8List valid) async {
    final file = File(path);
    await file.writeAsBytes([0, 1, 2, 3], flush: true);
    final provider = SJBytesImageProvider(Uri.file(path).toString(), 0, 0, 1);
    providerRefs.add(WeakReference(provider));
    ImageInfo? info;
    try {
      var rejected = false;
      try {
        final unexpected = await provider.loadOneFrameImage();
        unexpected.dispose();
      } catch (_) {
        rejected = true;
      }
      check(rejected, 'corrupt bytes fail normally');
      await file.writeAsBytes(valid, flush: true);
      info = await provider.loadOneFrameImage();
      check(info.image.width > 0 && info.image.height > 0, 'same provider retries after real file repair');
      imageRefs.add(WeakReference(info.image));
    } finally {
      info?.dispose();
      provider.dispose();
    }
    await absent(provider.requestId);
  }

  Future<void> cancelledTexture() async {
    final session = Uri.encodeQueryComponent('${bootstrap['sessionId']}');
    final provider = SJTextureImageProvider(
      '$base/slow/red.png?session=$session&run=$runIndex&n=${++sequence}&nonce=${DateTime.now().microsecondsSinceEpoch}',
      64,
      64,
      1,
    );
    providerRefs.add(WeakReference(provider));
    final result = provider.load().then<bool>((info) {
      info.dispose();
      return true;
    }, onError: (Object _) => false);
    try {
      await wait(
        'actual delayed native load entered',
        () async => _maps((await native())['records']).any((row) => row['requestId'] == provider.requestId && row['completed'] == false),
      );
      await provider.dispose();
      await provider.dispose();
      check(!await result, 'late texture delivery is cancelled after dispose');
      await absent(provider.requestId);
      check(!provider.isReady, 'cancelled provider retains no texture');
    } finally {
      // A cache hit or observation failure must still release the actual load,
      // so this fixture cannot contaminate the subsequent pressure measurement.
      await provider.dispose();
      await result.timeout(const Duration(seconds: 15));
      await absent(provider.requestId);
    }
  }

  Future<void> networkCodec() async {
    final session = Uri.encodeQueryComponent('${bootstrap['sessionId']}');
    final provider = SJBytesImageProvider('$base/animated.gif?codec=$runIndex&session=$session', 0, 0, 1, isOneFrameImage: false);
    providerRefs.add(WeakReference(provider));
    final chunks = StreamController<ImageChunkEvent>();
    var finished = false;
    ui.Codec? actual;
    try {
      // Use the runner's global error hooks. A local error Zone created here
      // could be retained by the shared cache's initialization Future together
      // with this method's provider/codec context, creating a fixture leak.
      actual = await provider
          .loadMultiFrameImage(
            provider,
            (buffer, {getTargetSize}) => ui.instantiateImageCodecWithSize(buffer, getTargetSize: getTargetSize),
            chunks,
          )
          .then((codec) {
            if (finished) {
              codec.dispose();
              throw StateError('Fixture already finished before codec delivery');
            }
            return codec;
          })
          .timeout(const Duration(seconds: 15));
      codecRefs.add(WeakReference(actual));
      check(actual.frameCount == 3, 'HTTP provider decodes actual three-frame GIF');
      final frame = await actual.getNextFrame();
      try {
        check(frame.image.width == 64 && frame.image.height == 32, 'HTTP codec exposes real fixture dimensions');
      } finally {
        frame.image.dispose();
      }
    } finally {
      finished = true;
      provider.dispose();
      actual?.dispose();
      unawaited(chunks.close());
      event('network.codec.result', {'completed': actual != null, 'errorHandling': 'global runner hooks; no local error zone'});
    }
  }

  Future<void> networkErrorAndCancel() async {
    final session = Uri.encodeQueryComponent('${bootstrap['sessionId']}');
    final bad = SJBytesImageProvider('$base/missing.gif?session=$session&run=$runIndex', 0, 0, 1, isOneFrameImage: false);
    providerRefs.add(WeakReference(bad));
    final badChunks = StreamController<ImageChunkEvent>();
    Object? failure;
    try {
      final codec = await bad
          .loadMultiFrameImage(bad, (buffer, {getTargetSize}) => ui.instantiateImageCodecWithSize(buffer, getTargetSize: getTargetSize), badChunks)
          .timeout(const Duration(seconds: 8));
      codec.dispose();
    } catch (error) {
      failure = error;
    } finally {
      bad.dispose();
      unawaited(badChunks.close());
    }
    check(failure is HttpException && !bad.loading, 'HTTP failure completes and clears provider loading', {'error': '$failure'});
    // The preceding failed download must not poison the next real HTTP load.
    await networkCodec();

    var ready = 0;
    var progress = 0;
    var decoded = 0;
    Future<int> streamRequestCount() async {
      final state = _map(jsonDecode(utf8.decode(await download('state'))));
      return (state['/stream/animated.gif'] as int?) ?? 0;
    }

    final requestsBefore = await streamRequestCount();
    var requestsAtDispose = requestsBefore;
    final requestTimer = Stopwatch()..start();
    final provider = SJBytesImageProvider(
      '$base/stream/animated.gif?session=$session&run=$runIndex',
      0,
      0,
      1,
      isOneFrameImage: false,
      onImageReady: () => ready++,
    );
    providerRefs.add(WeakReference(provider));
    final chunks = StreamController<ImageChunkEvent>();
    final subscription = chunks.stream.listen((event) {
      progress++;
    });
    final pending = provider
        .loadMultiFrameImage(provider, (buffer, {getTargetSize}) {
          decoded++;
          return ui.instantiateImageCodecWithSize(buffer, getTargetSize: getTargetSize);
        }, chunks)
        .then<Object?>((codec) {
          codec.dispose();
          return null;
        }, onError: (Object error) => error);
    try {
      // DefaultCacheManager does not emit progress unless explicitly requested.
      // Observe the real server request instead, while its second half remains
      // delayed for 1.5s. Provider disposal may drop the eventual result without
      // aborting that shared download's socket immediately.
      await wait('actual HTTP stream request starts on server', () async {
        requestsAtDispose = await streamRequestCount();
        return requestsAtDispose >= requestsBefore + 1;
      });
      final requestStartedAfterMs = requestTimer.elapsedMilliseconds;
      await Future<void>.delayed(const Duration(milliseconds: 100));
      final timer = Stopwatch()..start();
      provider.dispose();
      provider.dispose();
      final result = await pending.timeout(const Duration(seconds: 15));
      final stoppedProgress = progress;
      check(result is StateError && !provider.loading && ready == 0 && decoded == 0, 'dispose cancels an actual partially received GIF before decode', {
        'error': '$result',
        'elapsedMs': timer.elapsedMilliseconds,
        'requestStartedAfterMs': requestStartedAfterMs,
        'serverRequestsBefore': requestsBefore,
        'serverRequestsAtDispose': requestsAtDispose,
        'disposeAfterRequestObservedMs': 100,
        'immediateTransportAbortRequired': false,
        'progress': progress,
        'ready': ready,
        'decoded': decoded,
      });
      await Future<void>.delayed(const Duration(milliseconds: 1700));
      check(progress == stoppedProgress && ready == 0 && decoded == 0, 'cancelled HTTP produces no late progress image or codec', {'progress': progress});
    } finally {
      provider.dispose();
      await pending.timeout(const Duration(seconds: 15));
      await subscription.cancel();
      unawaited(chunks.close());
    }
  }

  Future<void> lateCodec() async {
    // A real Flutter asset bypasses only the unrelated HTTP cache dependency;
    // the production provider, stream completer and engine codec remain real.
    final provider = GatedCodecProvider();
    providerRefs.add(WeakReference(provider));
    ui.Codec? actual;
    final stream = provider.resolve(const ImageConfiguration());
    var delivered = 0;
    var attached = false;
    final streamErrors = <String>[];
    final listener = ImageStreamListener(
      (info, _) {
        delivered++;
        info.dispose();
      },
      onError: (Object error, StackTrace? stack) {
        streamErrors.add('$error');
        if (!provider.entered.isCompleted) provider.entered.completeError(error, stack);
      },
    );
    var disposed = false;
    var framesFlushed = 0;
    final ownership = <Map<String, dynamic>>[];
    void observe(String phase) {
      final status = PaintingBinding.instance.imageCache.statusForKey(provider);
      final row = <String, dynamic>{
        'phase': phase,
        'cachePending': status.pending,
        'cacheLive': status.live,
        'cacheKeepAlive': status.keepAlive,
        'streamBound': stream.completer != null,
        'listenerAttached': attached,
        'codecGateReleased': provider.releaseCodec.isCompleted,
        'framesFlushed': framesFlushed,
        'codecOwnership': 'Flutter provider/completer; probe has a borrowed reference and never disposes it',
      };
      ownership.add(row);
      event('codec.ownership', row);
    }

    Future<void> flushFrame() async {
      WidgetsBinding.instance.scheduleFrame();
      await WidgetsBinding.instance.endOfFrame.timeout(const Duration(seconds: 5));
      framesFlushed++;
      observe('after-real-frame-$framesFlushed');
    }

    try {
      stream.addListener(listener);
      attached = true;
      actual = await provider.entered.future.timeout(const Duration(seconds: 15));
      codecRefs.add(WeakReference(actual));
      check(actual.frameCount == 3, 'late codec uses actual three-frame GIF');
      observe('real-codec-decoded-and-gated');
      attached = false;
      stream.removeListener(listener);
      // Public disposal evicts the pending ImageCache listener. The provider's
      // production keepAlive handle remains until this real codec is returned.
      provider.dispose();
      observe('evicted-before-codec-return');
      provider.releaseCodec.complete();
      // ImageCache releases its keepAlive handle in a post-frame callback. A
      // timer alone does not request that frame in an otherwise idle test UI.
      await Future<void>.delayed(Duration.zero);
      observe('codec-returned-to-completer');
      await flushFrame();
      await flushFrame();
      try {
        final frame = await actual.getNextFrame();
        frame.image.dispose();
      } catch (_) {
        disposed = true;
      }
      final status = PaintingBinding.instance.imageCache.statusForKey(provider);
      check(delivered == 0 && disposed && streamErrors.isEmpty && status.untracked, 'actual late codec is disposed without delivering to removed listener', {
        'delivered': delivered,
        'codecDisposed': disposed,
        'streamErrors': streamErrors,
        'ownership': ownership,
        'path': 'provider.resolve -> remove listener -> evict cache -> return real codec -> two real frames',
      });
    } finally {
      if (attached) {
        attached = false;
        stream.removeListener(listener);
      }
      provider.dispose();
      if (!provider.releaseCodec.isCompleted) provider.releaseCodec.complete();
      // The codec belongs to the completer, including on a failed assertion.
      // Give its actual cache handles their frame callbacks; do not dispose a
      // borrowed codec and cause a later SDK double disposal.
      while (framesFlushed < 2) {
        await flushFrame();
      }
    }
  }

  Future<void> sharedProvider() async {
    final provider = SJTextureImageProvider('$base/red.png?shared=$runIndex', 64, 64, 1);
    providerRefs.add(WeakReference(provider));
    Widget image(String key) => SJTextureImage(provider.url, 64, 64, provider: provider, requestSmallImage: false, showSmallImage: false, key: ValueKey(key));
    try {
      await show(Row(mainAxisSize: MainAxisSize.min, children: [image('first'), image('second')]));
      await wait('shared provider completes', () => provider.isReady);
      check(
        _maps((await native())['records']).where((r) => r['requestId'] == provider.requestId).length == 1,
        'two widgets share one actual native texture request',
      );
      await show(image('second'));
      check(provider.isReady && (await pixels(provider.requestId))['width'] > 0, 'removing one widget preserves externally-owned shared provider');
    } finally {
      await clear();
      await provider.dispose();
    }
    await absent(provider.requestId);
  }

  Future<void> cachedProvider() async {
    final first = SJTextureImageProvider('$base/blue.png?cache=$runIndex', 32, 32, 1);
    final second = SJTextureImageProvider(first.url, 32, 32, 1);
    final cached = SJImageCache.getTextureImageProvider(first);
    final again = SJImageCache.getTextureImageProvider(second);
    providerRefs.add(WeakReference(cached));
    ImageInfo? info;
    try {
      check(identical(cached, again), 'public provider cache shares actual provider');
      info = await cached.load();
      check((await pixels(cached.requestId))['width'] > 0, 'cached provider has real native pixels');
    } finally {
      info?.dispose();
      SJImageCache.clearTextureCache();
      await first.dispose();
      await second.dispose();
    }
    await absent(cached.requestId);
  }

  Future<void> childEngine() async {
    final result = await call('createEngine');
    final id = result['engineId'];
    await wait(
      'viewless child actually ran Dart and exercised native allocation gate',
      () async => _maps((await native())['childReports']).any((r) => r['engineId'] == id && r['denied'] == true),
    );
    await _host.invokeMethod<Object?>('destroyEngine', {'engineId': id}).timeout(const Duration(seconds: 25));
    // Engine.destroy() and ArkTS WeakRef collection are asynchronous. Keep
    // waiting for the native destroy callback, but do not make a runtime GC
    // deadline a false leak failure.
    var snapshot = <String, dynamic>{};
    var engine = <String, dynamic>{};
    for (var attempt = 0; attempt < 8; attempt++) {
      await call('collect');
      snapshot = await call('snapshot');
      final matches = _maps(snapshot['engines']).where((e) => e['engineId'] == id).toList();
      if (matches.isNotEmpty) {
        engine = matches.single;
        if (engine['destroyCount'] == 1 && engine['attached'] == false) break;
      }
      await Future<void>.delayed(const Duration(milliseconds: 250));
    }
    final weakCollected = engine['alive'] == false;
    check(
      engine['destroyCount'] == 1 && engine['attached'] == false,
      'actual child engine destroyed once and detached',
      {...engine, 'weakCollected': weakCollected, 'weakCollectionDeferred': !weakCollected},
    );
    event('child.engine.weakCollection', {'engineId': id, 'weakCollected': weakCollected});
    final pluginRows = _maps(snapshot['pluginRefs']).where((p) => p['engineId'] == id).toList();
    final pluginWeakCollected = pluginRows.any((p) => p['name'] == 'SJImagePlugin') && pluginRows.every((p) => p['alive'] == false);
    check(
      pluginRows.any((p) => p['name'] == 'SJImagePlugin') && (!weakCollected || pluginWeakCollected),
      'child plugin weak references release after engine teardown',
      {'rows': pluginRows, 'weakCollected': pluginWeakCollected, 'weakCollectionDeferred': !weakCollected},
    );
    event('child.plugin.weakCollection', {
      'engineId': id,
      'weakCollected': pluginWeakCollected,
      'weakCollectionDeferred': !weakCollected,
    });
  }

  Future<void> background() async {
    final provider = SJTextureImageProvider('$base/animated.gif?background=$runIndex', 0, 0, 1);
    ImageInfo? info;
    final samples = <Map<String, dynamic>>[];
    Timer? monitor;
    Future<void> pending = Future<void>.value();
    try {
      info = await provider.load();
      await show(Texture(textureId: (info as SJTextureImageInfo).textureId));
      monitor = Timer.periodic(const Duration(milliseconds: 110), (_) {
        pending = pending.then((_) async {
          final state = WidgetsBinding.instance.lifecycleState?.name;
          final rows = _maps((await native())['records']).where((r) => r['requestId'] == provider.requestId).toList();
          samples.add({'state': state, 'index': rows.last['currentIndex'], 'time': DateTime.now().millisecondsSinceEpoch});
        });
      });
      final observed = await call('backgroundRoundTrip', {'holdMillis': 1800});
      monitor.cancel();
      await pending;
      check(observed['backgrounds'] == 1 && observed['foregrounds'] == 1, 'actual native Ability Home/resume once', observed);
      final paused = samples.where((s) => s['state'] == 'paused' || s['state'] == 'hidden').toList();
      check(
        paused.length >= 3 && paused.skip(1).map((s) => s['index']).toSet().length == 1,
        'actual native animation is stable while application is backgrounded',
        {'samples': samples},
      );
      final indices = <Object?>{};
      for (var n = 0; n < 12; n++) {
        indices.add((await pixels(provider.requestId))['frameIndex']);
        await Future<void>.delayed(const Duration(milliseconds: 100));
      }
      check(indices.length >= 2 && !SJImageHelper.isAppInBackground, 'foreground resumes real animation without stale paused state');
    } finally {
      monitor?.cancel();
      await pending;
      await clear();
      info?.dispose();
      await provider.dispose();
    }
    await absent(provider.requestId);
  }

  Map<String, dynamic> dartState() => {
    'providerWeakAlive': providerRefs.where((r) => r.target != null).length,
    'imageWeakAlive': imageRefs.where((r) => r.target != null).length,
    'codecWeakAlive': codecRefs.where((r) => r.target != null).length,
    'note': 'weak counts require external Dart VM getAllocationProfile(gc:true), not native ArkGC',
    'imageCacheBytes': PaintingBinding.instance.imageCache.currentSizeBytes,
    'imageCacheLive': PaintingBinding.instance.imageCache.liveImageCount,
    'lifecycle': WidgetsBinding.instance.lifecycleState?.name,
  };

  Future<Map<String, dynamic>> pressure({int cycles = 20}) async {
    for (var n = 0; n < cycles; n++) {
      await bytesCase('$base/red.png?pressure=$runIndex-$n');
      final p = SJTextureImageProvider('$base/blue.png?pressure=$runIndex-$n', 32, 32, 1);
      providerRefs.add(WeakReference(p));
      ImageInfo? info;
      try {
        info = await p.load();
        imageRefs.add(WeakReference(info.image));
      } finally {
        info?.dispose();
        await p.dispose();
      }
      await absent(p.requestId);
    }
    await clear();
    await call('collect');
    final state = await native();
    final managersReleased = state['knownBytesCount'] == 0 && state['knownTextureCount'] == 0;
    final weakObjectsCollected = state['imageAliveCount'] == 0 && state['pixelMapAliveCount'] == 0;
    check(
      managersReleased,
      'pressure returns all actual known managers to zero',
      {...state, 'weakObjectsCollected': weakObjectsCollected, 'weakCollectionDeferred': !weakObjectsCollected},
    );
    event('pressure.weakCollection', {
      'weakObjectsCollected': weakObjectsCollected,
      'weakCollectionDeferred': !weakObjectsCollected,
      'imageAliveCount': state['imageAliveCount'],
      'pixelMapAliveCount': state['pixelMapAliveCount'],
    });
    return {'native': state, 'dart': dartState()};
  }

  Future<Map<String, dynamic>> runAll() async {
    if (busy) return {'accepted': false, 'reason': 'busy'};
    busy = true;
    runIndex++;
    final before = checks.length;
    event('suite.start');
    try {
      await wait('Flutter foreground is known', () => WidgetsBinding.instance.lifecycleState == AppLifecycleState.resumed);
      await SJImageHelper.ensureLifecycleObserver();
      await test('actual observer installed', () async => check((await native())['observerInstalled'] == true, 'native observer installed'));
      final red = await download('red.png');
      final redRef = await reference(red);
      for (final path in ['red.png', 'animated.gif', 'animated.webp']) {
        await test('bytes real $path', () async => bytesCase('$base/$path', expected: await reference(await download(path))));
        await test('texture real $path', () async {
          final ref = await reference(await download(path));
          if (path != 'red.png') check(ref['frameCount'] > 1, 'fixture is truly animated: $path', ref);
          await textureCase('$base/$path', animated: path != 'red.png', expectedColors: (ref['colors'] as List).cast<List<int>>());
        });
      }
      for (final source in ['asset://deep_test/deep_red.png', 'asset://deep_test/deep_gif.gif', 'asset://deep_test/deep_webp.webp', 'assets/images/good.png']) {
        await test('native bytes asset $source', () => bytesCase(source));
        await test('actual texture asset $source', () async {
          if (source == 'assets/images/good.png') {
            final data = await rootBundle.load(source);
            final codec = await ui.instantiateImageCodec(data.buffer.asUint8List(data.offsetInBytes, data.lengthInBytes));
            final frame = await codec.getNextFrame();
            late List<int> expected;
            try {
              await show(RawImage(image: frame.image, width: 128, height: 128, fit: BoxFit.fill, filterQuality: FilterQuality.none));
              expected = await screenPixel();
              await clear();
            } finally {
              frame.image.dispose();
              codec.dispose();
            }
            await textureCase(source, expectedColors: [expected]);
          } else {
            final animated = source.contains('deep_gif') || source.contains('deep_webp');
            final path = source.contains('deep_gif')
                ? 'animated.gif'
                : source.contains('deep_webp')
                ? 'animated.webp'
                : 'red.png';
            final ref = await reference(await download(path));
            await textureCase(source, animated: animated, expectedColors: (ref['colors'] as List).cast<List<int>>());
          }
        });
      }
      final directory = await Directory('$filesDir/sj-image-deep').create(recursive: true);
      final plain = File('${directory.path}/plain.png');
      await plain.writeAsBytes(red, flush: true);
      final special = File('${directory.path}/空 格 中文#%.png');
      await special.writeAsBytes(red, flush: true);
      await test('ordinary file URI', () => bytesCase(plain.uri.toString(), expected: redRef));
      await test('encoded file URI spaces Chinese hash percent', () async {
        final url = special.uri.toString();
        await bytesCase(url, expected: redRef);
        await textureCase(url, expectedColors: (redRef['colors'] as List).cast<List<int>>());
        final path = await SJImagePlatformInterface.instance.getImageLocalPath('encoded-path-$runIndex', url, 0, 0, 1);
        check(path == special.path, 'encoded file URI path delegate returns exact original filename', {'path': path, 'expected': special.path});
      });
      await test('file URI literal percent escapes decode exactly once', () async {
        final literal = File('${directory.path}/literal%20name.png');
        await literal.writeAsBytes(red);
        await bytesCase(literal.uri.toString(), expected: redRef);
        final path = await SJImagePlatformInterface.instance.getImageLocalPath('literal-percent-$runIndex', literal.uri.toString(), 0, 0, 1);
        check(path == literal.path, 'percent-encoded percent is decoded once', {'path': path, 'expected': literal.path});
      });
      await test('legacy raw file path control', () => bytesCase('file://${special.path}', expected: redRef));
      await test('bad file and same-provider repair', () => retryFile('${directory.path}/retry.png', red));
      await test('missing/corrupt recover without manager retention', () async {
        for (final url in ['$base/missing.png', '$base/corrupt.png', '$base/status/500', 'file://${directory.path}/missing.png']) {
          final id = 'bad-$runIndex-${++sequence}';
          final result = await SJImagePlatformInterface.instance.requestImageBytes(id, url, 64, 64, 1);
          check(result == null, 'bad image reports error: $url');
        }
        await bytesCase('$base/red.png?after-error=$runIndex', expected: redRef);
      });
      await test('dimension/scale limits', () async {
        await bytesCase('$base/red.png?limit=$runIndex', width: 8, height: 8, scale: 2);
        for (final scale in [0.0, -1.0, double.nan]) {
          final result = await SJImagePlatformInterface.instance.requestImageBytes('invalid-$runIndex-${++sequence}', '$base/red.png', 8, 8, scale);
          check(result == null, 'invalid scale rejects native allocation', {'scale': '$scale'});
        }
      });
      await test('one-frame provider scale metadata', () async {
        final p = SJBytesImageProvider('$base/red.png?scale=$runIndex', 0, 0, 2);
        ImageInfo? info;
        providerRefs.add(WeakReference(p));
        try {
          info = await p.loadOneFrameImage();
          check(info.scale == 2, 'one-frame ImageInfo retains requested scale', {'requestedScale': 2, 'actualScale': info.scale});
        } finally {
          info?.dispose();
          p.dispose();
        }
      });
      await test('shared provider and one widget removed', sharedProvider);
      await test('public provider cache lifecycle', cachedProvider);
      await test('late native texture then duplicate dispose', cancelledTexture);
      await test('HTTP multi-frame codec dependency integration', networkCodec);
      await test('HTTP error retry and in-flight cancellation', networkErrorAndCancel);
      await test('late real Flutter-asset GIF codec and no listeners', lateCodec);
      await test('actual Ability background/foreground animation', background);
      await test('pressure managers/PixelMap reclamation', () async {
        await pressure();
      });
      await test('viewless child real plugin lifecycle', childEngine);
    } catch (error, stack) {
      unexpected(error, stack);
    } finally {
      busy = false;
      await clear();
    }
    final current = checks.skip(before).toList();
    lastReport = {
      'package': 'sijia_image',
      'runIndex': runIndex,
      'passed': current.where((c) => c['passed'] == true).length,
      'failed': current.where((c) => c['passed'] == false).length,
      'checks': current,
      'asyncErrors': errors.toList(),
      'snapshot': await call('snapshot'),
      'dart': dartState(),
    };
    await records;
    final file = await _host.invokeMethod<Object>('finish', lastReport);
    event('suite.finish', {...lastReport!, 'report': file});
    return lastReport!;
  }

  void registerExtensions() {
    if (!kDebugMode) return;
    Future<developer.ServiceExtensionResponse> protect(Future<Map<String, dynamic>> Function() body) async {
      try {
        return developer.ServiceExtensionResponse.result(jsonEncode(await body()));
      } catch (error) {
        return developer.ServiceExtensionResponse.error(developer.ServiceExtensionResponse.extensionError, jsonEncode({'error': '$error'}));
      }
    }

    developer.registerExtension('ext.sj.deepTest.runAll', (_, _) => protect(runAll));
    developer.registerExtension(
      'ext.sj.deepTest.pressure',
      (_, params) => protect(() => pressure(cycles: (int.tryParse(params['cycles'] ?? '') ?? 20).clamp(1, 100))),
    );
    developer.registerExtension('ext.sj.deepTest.nativeSnapshot', (_, _) => protect(() async => {'native': await call('snapshot'), 'dart': dartState()}));
    developer.registerExtension('ext.sj.deepTest.heap', (_, _) => protect(() => call('heapSnapshot')));
    developer.registerExtension(
      'ext.sj_deep_test.host',
      (_, params) => protect(() async {
        final method = params['method'] ?? 'snapshot';
        if (!const {'snapshot', 'collect', 'heapSnapshot', 'closeRootAndSnapshot', 'detachPlugins'}.contains(method)) {
          throw ArgumentError.value(method, 'method', 'Not an allowed common host action');
        }
        return _map(await _host.invokeMethod<Object>(method).timeout(Duration(seconds: method == 'heapSnapshot' ? 90 : 25)));
      }),
    );
  }
}
