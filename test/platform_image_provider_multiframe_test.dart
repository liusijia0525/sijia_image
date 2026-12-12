import 'dart:async';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/painting.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sijia_image/image_platform_interface.dart';
import 'package:sijia_image/platform_image/platform_image_provider.dart';

class _Platform extends SJImagePlatformInterface {
  Future<String?> Function()? localPath;
  int localPathRequests = 0;

  @override
  Future<void> setAppInBackground(bool isAppInBackground) async {}

  @override
  Future<String?> getImageLocalPath(String requestId, String url, int width, int height, double scale) async {
    localPathRequests++;
    return localPath?.call();
  }
}

class _Codec implements ui.Codec {
  int disposeCount = 0;
  final disposed = Completer<void>();

  @override
  int get frameCount => 3;
  @override
  int get repetitionCount => -1;
  @override
  Future<ui.FrameInfo> getNextFrame() => throw StateError('No frame should be requested in this ownership test.');
  @override
  void dispose() {
    disposeCount++;
    if (!disposed.isCompleted) disposed.complete();
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late Directory directory;
  late _Platform platform;
  late SJImagePlatformInterface previousPlatform;

  setUp(() async {
    directory = await Directory.systemTemp.createTemp('sj-image-file-uri-');
    platform = _Platform();
    previousPlatform = SJImagePlatformInterface.instance;
    SJImagePlatformInterface.instance = platform;
  });
  tearDown(() async {
    SJImagePlatformInterface.instance = previousPlatform;
    await directory.delete(recursive: true);
  });

  Future<File> fixture(String extension) async {
    // %20 is part of the actual filename: the URI must decode %2520 once.
    return File('test/fixtures/animated.$extension').copy('${directory.path}/space 中文 #+%20.$extension');
  }

  StreamController<ImageChunkEvent> events() {
    final controller = StreamController<ImageChunkEvent>();
    controller.stream.listen((_) {});
    return controller;
  }

  for (final extension in ['gif', 'webp']) {
    test('file URI preserves $extension frames, Unicode, plus and escaped percent', () async {
      final file = await fixture(extension);
      final provider = SJPlatformImageProvider(file.uri.toString(), 64, 32, 1, isOneFrameImage: false);
      final chunks = events();
      final codec = await provider.loadMultiFrameImage(provider, ui.instantiateImageCodecWithSize, chunks);
      try {
        expect(codec.frameCount, 3);
        final pixels = <String>{};
        final durations = <int>[];
        for (var index = 0; index < codec.frameCount; index++) {
          final frame = await codec.getNextFrame();
          try {
            durations.add(frame.duration.inMilliseconds);
            pixels.add((await frame.image.toByteData())!.buffer.asUint8List().toString());
          } finally {
            frame.image.dispose();
          }
        }
        expect(pixels.length, 3);
        expect(durations, [160, 160, 160]);
        expect(platform.localPathRequests, 0);
        expect(provider.loading, isFalse);
        expect(chunks.isClosed, isTrue);
      } finally {
        codec.dispose();
        provider.dispose();
      }
    });
  }

  test('native cached HTTP file keeps the multi-frame decode path', () async {
    final file = await fixture('gif');
    platform.localPath = () async => file.path;
    final provider = SJPlatformImageProvider('https://example.invalid/animated.gif', 64, 32, 1, isOneFrameImage: false);
    final codec = await provider.loadMultiFrameImage(provider, ui.instantiateImageCodecWithSize, events());
    try {
      expect(codec.frameCount, 3);
      expect(platform.localPathRequests, 1);
    } finally {
      codec.dispose();
      provider.dispose();
    }
  });

  test('loading and ready callback wait for the codec, then transfer ownership', () async {
    final file = await fixture('gif');
    final entered = Completer<void>();
    final decode = Completer<ui.Codec>();
    final codec = _Codec();
    var ready = 0;
    final provider = SJPlatformImageProvider(file.uri.toString(), 64, 32, 1, isOneFrameImage: false, onImageReady: () => ready++);
    final chunks = events();
    final result = provider.loadMultiFrameImage(provider, (buffer, {getTargetSize}) {
      buffer.dispose();
      entered.complete();
      return decode.future;
    }, chunks);
    await entered.future;
    expect(provider.loading, isTrue);
    expect(ready, 0);
    decode.complete(codec);
    expect(await result, same(codec));
    expect(codec.disposeCount, 0);
    expect(ready, 1);
    expect(provider.loading, isFalse);
    expect(chunks.isClosed, isTrue);
    codec.dispose();
    provider.dispose();
  });

  test('dispose during asynchronous decode frees the late codec without notifying ready', () async {
    final file = await fixture('gif');
    final entered = Completer<void>();
    final decode = Completer<ui.Codec>();
    final codec = _Codec();
    var ready = 0;
    final provider = SJPlatformImageProvider(file.uri.toString(), 64, 32, 1, isOneFrameImage: false, onImageReady: () => ready++);
    final chunks = events();
    final result = provider.loadMultiFrameImage(provider, (buffer, {getTargetSize}) {
      buffer.dispose();
      entered.complete();
      return decode.future;
    }, chunks);
    await entered.future;
    final failed = expectLater(result, throwsStateError);
    provider.dispose();
    decode.complete(codec);
    await failed;
    expect(codec.disposeCount, 1);
    expect(ready, 0);
    expect(provider.loading, isFalse);
    expect(chunks.isClosed, isTrue);
  });

  test('ready callback failure frees the codec that was not delivered', () async {
    final file = await fixture('gif');
    final codec = _Codec();
    final error = StateError('ready callback failed');
    final provider = SJPlatformImageProvider(file.uri.toString(), 64, 32, 1, isOneFrameImage: false, onImageReady: () => throw error);
    await expectLater(
      provider.loadMultiFrameImage(provider, (buffer, {getTargetSize}) async {
        buffer.dispose();
        return codec;
      }, events()),
      throwsA(same(error)),
    );
    expect(codec.disposeCount, 1);
    expect(provider.loading, isFalse);
    provider.dispose();
  });

  test('dispose from the ready callback does not deliver or retain the codec', () async {
    final file = await fixture('gif');
    final codec = _Codec();
    late SJPlatformImageProvider provider;
    provider = SJPlatformImageProvider(file.uri.toString(), 64, 32, 1, isOneFrameImage: false, onImageReady: () => provider.dispose());
    await expectLater(
      provider.loadMultiFrameImage(provider, (buffer, {getTargetSize}) async {
        buffer.dispose();
        return codec;
      }, events()),
      throwsStateError,
    );
    expect(codec.disposeCount, 1);
    expect(provider.loading, isFalse);
  });

  test('a superseded load releases its late codec before the next load finishes', () async {
    final file = await fixture('gif');
    final firstEntered = Completer<void>();
    final firstDecode = Completer<ui.Codec>();
    final firstCodec = _Codec();
    final nextCodec = _Codec();
    var ready = 0;
    final provider = SJPlatformImageProvider(file.uri.toString(), 64, 32, 1, isOneFrameImage: false, onImageReady: () => ready++);
    final first = provider.loadMultiFrameImage(provider, (buffer, {getTargetSize}) {
      buffer.dispose();
      firstEntered.complete();
      return firstDecode.future;
    }, events());
    await firstEntered.future;
    final firstFailed = expectLater(first, throwsStateError);
    final next = provider.loadMultiFrameImage(provider, (buffer, {getTargetSize}) async {
      buffer.dispose();
      return nextCodec;
    }, events());
    await Future<void>.delayed(Duration.zero);
    expect(provider.loading, isTrue);
    firstDecode.complete(firstCodec);
    await firstFailed;
    expect(await next.timeout(const Duration(seconds: 2)), same(nextCodec));
    expect(firstCodec.disposeCount, 1);
    expect(nextCodec.disposeCount, 0);
    expect(ready, 1);
    nextCodec.dispose();
    provider.dispose();
  });

  test('dispose while waiting for a native path never starts decoding', () async {
    final path = Completer<String?>();
    final entered = Completer<void>();
    platform.localPath = () {
      entered.complete();
      return path.future;
    };
    final provider = SJPlatformImageProvider('https://example.invalid/late.gif', 64, 32, 1, isOneFrameImage: false);
    var decodes = 0;
    final chunks = events();
    final result = provider.loadMultiFrameImage(provider, (buffer, {getTargetSize}) async {
      decodes++;
      buffer.dispose();
      return _Codec();
    }, chunks);
    await entered.future;
    final failed = expectLater(result, throwsStateError);
    provider.dispose();
    path.complete((await fixture('gif')).path);
    await failed;
    expect(decodes, 0);
    expect(chunks.isClosed, isTrue);
    expect(provider.loading, isFalse);
  });

  test('the decoder owns its buffer even when decoding fails', () async {
    final file = await fixture('gif');
    final provider = SJPlatformImageProvider(file.uri.toString(), 64, 32, 1, isOneFrameImage: false);
    final error = StateError('decoder failed');
    ui.ImmutableBuffer? passedBuffer;
    await expectLater(
      provider.loadMultiFrameImage(provider, (buffer, {getTargetSize}) async {
        passedBuffer = buffer;
        buffer.dispose();
        throw error;
      }, events()),
      throwsA(same(error)),
    );
    expect(passedBuffer!.debugDisposed, isTrue);
    expect(provider.loading, isFalse);
    provider.dispose();
  });

  test('a completer with no listeners disposes an asynchronously delivered codec', () async {
    final file = await fixture('gif');
    final entered = Completer<void>();
    final decode = Completer<ui.Codec>();
    final codec = _Codec();
    final provider = SJPlatformImageProvider(file.uri.toString(), 64, 32, 1, isOneFrameImage: false);
    provider.loadImage(provider, (buffer, {getTargetSize}) {
      buffer.dispose();
      entered.complete();
      return decode.future;
    });
    await entered.future;
    decode.complete(codec);
    await codec.disposed.future.timeout(const Duration(seconds: 2));
    expect(codec.disposeCount, 1);
    provider.dispose();
  });
}
