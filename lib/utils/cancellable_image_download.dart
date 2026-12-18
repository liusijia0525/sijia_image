import 'dart:async';
import 'dart:io';
import 'dart:typed_data';

/// 单次图片下载。取消会同时结束等待并关闭连接，不留下全局缓存中的未决任务。
class CancellableImageDownload {
  CancellableImageDownload({this.requestTimeout = const Duration(seconds: 30)});

  final Duration requestTimeout;

  final HttpClient _client = HttpClient();
  final Completer<void> _cancelled = Completer<void>();
  HttpClientRequest? _request;
  void Function(int received, int? total)? _onProgress;
  bool _started = false;
  bool _finished = false;

  Future<Uint8List> load(
    Uri uri, {
    void Function(int received, int? total)? onProgress,
  }) async {
    if (_started) throw StateError('Image download has already started.');
    _started = true;
    _onProgress = onProgress;
    try {
      _ensureActive();
      _client.connectionTimeout = requestTimeout;
      return await Future.any<Uint8List>([
        _read(uri),
        _cancelled.future.then<Uint8List>((_) => throw StateError('Image download cancelled.')),
      ]).timeout(requestTimeout);
    } catch (_) {
      if (_cancelled.isCompleted) throw StateError('Image download cancelled.');
      rethrow;
    } finally {
      _finished = true;
      _onProgress = null;
      // timeout 与取消都必须真正中止底层请求，不能只结束外层 Future。
      _request?.abort();
      _request = null;
      _client.close(force: true);
    }
  }

  void cancel() {
    if (_finished || _cancelled.isCompleted) return;
    _onProgress = null;
    _cancelled.complete();
    _request?.abort();
    _client.close(force: true);
  }

  Future<Uint8List> _read(Uri uri) async {
    final request = await _client.getUrl(uri);
    if (_finished || _cancelled.isCompleted) {
      request.abort();
      throw StateError('Image download cancelled.');
    }
    _request = request;
    _ensureActive();
    final response = await request.close();
    _ensureActive();
    if (response.statusCode < 200 || response.statusCode >= 300) {
      throw HttpException('HTTP status ${response.statusCode}', uri: uri);
    }
    final bytes = BytesBuilder(copy: false);
    final total = response.contentLength < 0 ? null : response.contentLength;
    await for (final chunk in response) {
      _ensureActive();
      bytes.add(chunk);
      _onProgress?.call(bytes.length, total);
    }
    _ensureActive();
    return bytes.takeBytes();
  }

  void _ensureActive() {
    if (_finished || _cancelled.isCompleted) throw StateError('Image download cancelled.');
  }
}
