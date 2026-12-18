import 'dart:async';
import 'dart:convert';
import 'dart:math' as math;

import 'package:dio/dio.dart';
import 'package:flutter/services.dart' show rootBundle;
import 'package:webview_flutter/webview_flutter.dart';

/// One pair of YouTube PO tokens for a video.
class PoTokenResult {
  const PoTokenResult({
    required this.playerRequestToken,
    required this.streamingDataToken,
  });

  /// Bound to the visitor data; goes in the player request body.
  final String playerRequestToken;

  /// Bound to the video id; goes in the `pot` query of the media URL.
  final String streamingDataToken;
}

/// Mints YouTube PO tokens with BotGuard in a hidden WebView, the same way
/// Huni.app does. Tokens are optional: if the WebView or network fails,
/// callers fall back to tokenless playback clients.
class PoTokenService {
  PoTokenService._();

  static final PoTokenService instance = PoTokenService._();

  static const String _requestKey = 'O43z0dpjhgX20SCx4KAo';

  /// Public YouTube web key used by the BotGuard Create/GenerateIT service.
  static const String _apiKey = 'AIzaSyDyT5W0Jh49F30Pqqtyfdf7pDLFKLJoAnw';
  static const String _userAgent =
      'Mozilla/5.0 (Windows NT 10.0; Win64; x64) '
      'AppleWebKit/537.36 (KHTML, like Gecko) Chrome/131.0.0.0 Safari/537.3';
  static const String _channel = 'KurenaiPoToken';
  static const Duration _initTimeout = Duration(seconds: 45);
  static const Duration _mintTimeout = Duration(seconds: 15);

  final Dio _dio = Dio();
  WebViewController? _controller;
  bool _ready = false;
  String _visitor = '';
  DateTime? _failedAt;
  String? _playerToken;
  DateTime? _expiresAt;
  final Map<String, String> _videoTokens = {};
  final Map<String, Completer<String>> _pending = {};
  Future<void>? _starting;
  int _counter = 0;

  /// Last readable reason why a PO token was not returned. Shown in the
  /// player's error line so a failure can be diagnosed.
  String lastError = '';

  void _fail(String message) {
    lastError = message.replaceAll('\n', ' ').trim();
    if (lastError.length > 140) lastError = '${lastError.substring(0, 137)}...';
  }

  /// Returns a player token and a stream token for [videoId], or null when
  /// the WebView cannot mint them. [visitorData] must match the YouTube
  /// Music visitor id sent with the player request.
  Future<PoTokenResult?> tokens({
    required String videoId,
    required String visitorData,
  }) async {
    if (videoId.isEmpty || visitorData.isEmpty) return null;
    try {
      if (!await _ensureReady(visitorData)) return null;
      final player = _playerToken;
      if (player == null || player.isEmpty) {
        if (lastError.isEmpty) _fail('BotGuard gave no player token');
        return null;
      }
      var gvs = _videoTokens[videoId];
      if (gvs == null || gvs.isEmpty) {
        final minted = await _mint(videoId);
        if (minted.isEmpty) {
          if (lastError.isEmpty) _fail('BotGuard gave no stream token');
          return null;
        }
        gvs = minted;
        _videoTokens[videoId] = minted;
      }
      lastError = '';
      return PoTokenResult(playerRequestToken: player, streamingDataToken: gvs);
    } catch (e) {
      _fail('$e');
      _reset();
      _failedAt = DateTime.now();
      return null;
    }
  }

  Future<bool> _ensureReady(String visitor) async {
    final now = DateTime.now();
    final fresh =
        _ready &&
        _controller != null &&
        _visitor == visitor &&
        _playerToken != null &&
        _expiresAt != null &&
        now.isBefore(_expiresAt!);
    if (fresh) return true;
    final failed = _failedAt;
    if (failed != null && now.difference(failed) < const Duration(minutes: 2)) {
      if (lastError.isEmpty) _fail('BotGuard failed recently');
      return false;
    }
    final pending = _starting;
    if (pending != null && _visitor == visitor) {
      try {
        await pending.timeout(_initTimeout);
        if (!_ready && lastError.isEmpty) _fail('BotGuard init did not finish');
        return _ready;
      } catch (e) {
        _fail('BotGuard init: $e');
        return false;
      }
    }
    _reset();
    _visitor = visitor;
    final start = _start();
    _starting = start;
    try {
      await start.timeout(_initTimeout);
      if (_ready) {
        _failedAt = null;
        lastError = '';
      } else if (lastError.isEmpty) {
        _fail('BotGuard init did not finish');
      }
      return _ready;
    } catch (e) {
      _fail('BotGuard init: $e');
      _reset();
      _failedAt = DateTime.now();
      return false;
    } finally {
      if (identical(_starting, start)) _starting = null;
    }
  }

  Future<void> _start() async {
    final html = await rootBundle.loadString('assets/po_token.html');
    final ready = Completer<void>();
    final controller = WebViewController();
    unawaited(controller.setJavaScriptMode(JavaScriptMode.unrestricted));
    unawaited(controller.setUserAgent(_userAgent));
    unawaited(
      controller.addJavaScriptChannel(
        _channel,
        onMessageReceived: (m) => _onMessage(m.message, ready),
      ),
    );
    _controller = controller;
    final injected = html.replaceFirst(
      '</script>',
      '\nwindow.$_channel.postMessage(${jsonEncode('botguard')})</script>',
    );
    await controller.loadHtmlString(
      injected,
      baseUrl: 'https://www.youtube.com',
    );
    await ready.future;
  }

  void _onMessage(String raw, Completer<void> ready) {
    Map<String, dynamic> msg;
    try {
      final decoded = jsonDecode(raw);
      msg = decoded is Map
          ? decoded.cast<String, dynamic>()
          : <String, dynamic>{'type': '$decoded'};
    } catch (_) {
      msg = <String, dynamic>{'type': raw};
    }
    switch (msg['type']) {
      case 'botguard':
        unawaited(_downloadAndRunBotguard(ready));
      case 'botguardResult':
        unawaited(_onBotguardResult('${msg['value'] ?? ''}', ready));
      case 'minterReady':
        unawaited(_onMinterReady(ready));
      case 'error':
        _fail('${msg['message'] ?? 'PO token error'}');
        if (!ready.isCompleted) {
          ready.completeError(
            StateError('${msg['message'] ?? 'PO token error'}'),
          );
        }
      case 'token':
        final c = _pending.remove('${msg['key'] ?? ''}');
        if (c != null && !c.isCompleted) c.complete('${msg['value'] ?? ''}');
      case 'tokenError':
        _fail('${msg['message'] ?? 'token error'}');
        final c = _pending.remove('${msg['key'] ?? ''}');
        if (c != null && !c.isCompleted) {
          c.completeError(StateError('${msg['message'] ?? 'token error'}'));
        }
    }
  }

  Map<String, String> _jnnHeaders() => const {
    'User-Agent': _userAgent,
    'Accept': 'application/json',
    'Content-Type': 'application/json+protobuf',
    'x-goog-api-key': _apiKey,
    'x-user-agent': 'grpc-web-javascript/0.1',
  };

  Future<void> _downloadAndRunBotguard(Completer<void> ready) async {
    try {
      final res = await _dio.post<String>(
        'https://www.youtube.com/api/jnn/v1/Create',
        data: jsonEncode([_requestKey]),
        options: Options(
          responseType: ResponseType.plain,
          headers: _jnnHeaders(),
          connectTimeout: const Duration(seconds: 6),
          sendTimeout: const Duration(seconds: 12),
          receiveTimeout: const Duration(seconds: 12),
        ),
      );
      final raw = res.data ?? '';
      if (raw.isEmpty) throw StateError('empty BotGuard challenge');
      final data = _parseChallengeData(raw);
      await _controller?.runJavaScript('''try {
  data = $data;
  runBotGuard(data).then(function (result) {
    window.webPoSignalOutput = result.webPoSignalOutput;
    window.$_channel.postMessage(JSON.stringify({type: 'botguardResult', value: result.botguardResponse}));
  }, function (error) {
    window.$_channel.postMessage(JSON.stringify({type: 'error', message: String(error)}));
  });
} catch (error) {
  window.$_channel.postMessage(JSON.stringify({type: 'error', message: String(error)}));
}''');
    } catch (e) {
      _fail('BotGuard challenge: $e');
      if (!ready.isCompleted) ready.completeError(e);
    }
  }

  Future<void> _onBotguardResult(String snapshot, Completer<void> ready) async {
    try {
      final res = await _dio.post<String>(
        'https://www.youtube.com/api/jnn/v1/GenerateIT',
        data: jsonEncode([_requestKey, snapshot]),
        options: Options(
          responseType: ResponseType.plain,
          headers: _jnnHeaders(),
          connectTimeout: const Duration(seconds: 6),
          sendTimeout: const Duration(seconds: 12),
          receiveTimeout: const Duration(seconds: 12),
        ),
      );
      final raw = res.data ?? '';
      if (raw.isEmpty) throw StateError('empty integrity token');
      final arr = jsonDecode(raw) as List;
      final tokenU8 = _base64ToU8('${arr[0]}');
      final lifetime = arr.length > 1 && arr[1] is num
          ? (arr[1] as num).toInt()
          : 3600;
      final margin = math.min(600, lifetime ~/ 2);
      _expiresAt = DateTime.now().add(
        Duration(seconds: math.max(60, lifetime - margin)),
      );
      await _controller?.runJavaScript('''try {
  window.integrityToken = $tokenU8;
  createPoTokenMinter(window.webPoSignalOutput, window.integrityToken).then(function () {
    window.$_channel.postMessage(JSON.stringify({type: 'minterReady'}));
  }, function (error) {
    window.$_channel.postMessage(JSON.stringify({type: 'error', message: String(error)}));
  });
} catch (error) {
  window.$_channel.postMessage(JSON.stringify({type: 'error', message: String(error)}));
}''');
    } catch (e) {
      _fail('BotGuard integrity: $e');
      if (!ready.isCompleted) ready.completeError(e);
    }
  }

  Future<void> _onMinterReady(Completer<void> ready) async {
    try {
      // The player request token is bound to the visitor data, like Huni's
      // "streaming pot". Mint it once per visitor session.
      final token = _mint(_visitor);
      final value = await token;
      _playerToken = value;
      _ready = true;
      if (!ready.isCompleted) ready.complete();
    } catch (e) {
      _fail('BotGuard minter: $e');
      if (!ready.isCompleted) ready.completeError(e);
    }
  }

  Future<String> _mint(String identifier) async {
    final controller = _controller;
    if (controller == null) throw StateError('PO token WebView is not ready');
    final key = '$identifier#${++_counter}';
    final c = Completer<String>();
    _pending[key] = c;
    final idU8 = _stringToU8(identifier);
    await controller.runJavaScript('''(function () {
  var requestKey = ${jsonEncode(key)};
  try {
    var u8Identifier = $idU8;
    obtainPoToken(u8Identifier).then(function (t) {
      window.$_channel.postMessage(JSON.stringify({type: 'token', key: requestKey, value: t.join(',')}));
    }).catch(function (error) {
      window.$_channel.postMessage(JSON.stringify({type: 'tokenError', key: requestKey, message: String(error)}));
    });
  } catch (error) {
    window.$_channel.postMessage(JSON.stringify({type: 'tokenError', key: requestKey, message: String(error)}));
  }
})()''');
    final raw = await c.future.timeout(
      _mintTimeout,
      onTimeout: () {
        _pending.remove(key);
        throw TimeoutException('PO token mint timed out');
      },
    );
    if (raw.isEmpty) throw StateError('empty PO token');
    final bytes = <int>[];
    for (final part in raw.split(',')) {
      final v = int.tryParse(part.trim());
      if (v == null) throw StateError('bad PO token byte');
      bytes.add(v & 0xFF);
    }
    return base64.encode(bytes).replaceAll('+', '-').replaceAll('/', '_');
  }

  void _reset() {
    _controller = null;
    _ready = false;
    _visitor = '';
    _playerToken = null;
    _expiresAt = null;
    _videoTokens.clear();
    for (final c in _pending.values) {
      if (!c.isCompleted) c.completeError(StateError('PO token WebView reset'));
    }
    _pending.clear();
  }

  /// BotGuard Create response to the object the page's runBotGuard expects.
  static String _parseChallengeData(String raw) {
    final root = jsonDecode(raw) as List;
    List challenge;
    if (root.length > 1 && root[1] is String) {
      challenge = jsonDecode(_descramble(root[1] as String)) as List;
    } else {
      challenge = root[0] as List;
    }
    String str(int i) => i < challenge.length ? '${challenge[i]}' : '';
    String? firstString(dynamic v) {
      if (v is List) {
        for (final item in v) {
          if (item is String) return item;
        }
      }
      return null;
    }

    return jsonEncode({
      'messageId': str(0),
      'interpreterJavascript': {
        'privateDoNotAccessOrElseSafeScriptWrappedValue': firstString(
          challenge[1],
        ),
        'privateDoNotAccessOrElseTrustedResourceUrlWrappedValue': firstString(
          challenge[2],
        ),
      },
      'interpreterHash': str(3),
      'program': str(4),
      'globalName': str(5),
      'clientExperimentsStateBlob': str(7),
    });
  }

  /// Scrambled challenge: base64, then add 97 to each byte.
  static String _descramble(String scrambled) {
    final bytes = _b64Bytes(scrambled);
    final out = List<int>.generate(bytes.length, (i) => (bytes[i] + 97) & 0xFF);
    return utf8.decode(out);
  }

  static String _base64ToU8(String b64) {
    final bytes = _b64Bytes(b64);
    return 'new Uint8Array([${bytes.join(',')}])';
  }

  static String _stringToU8(String value) {
    final bytes = utf8.encode(value);
    return 'new Uint8Array([${bytes.join(',')}])';
  }

  static List<int> _b64Bytes(String b64) {
    var norm = b64
        .replaceAll('-', '+')
        .replaceAll('_', '/')
        .replaceAll('.', '=');
    final pad = (4 - norm.length % 4) % 4;
    if (pad > 0) norm = norm.padRight(norm.length + pad, '=');
    return base64.decode(norm);
  }
}
