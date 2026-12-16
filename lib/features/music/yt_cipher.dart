import 'dart:async';
import 'dart:convert';
import 'dart:isolate';

import 'package:flutter/services.dart';
import 'package:flutter_js/flutter_js.dart';
import 'package:youtube_explode_dart/js_challenge.dart';

import '../../core/provider/js_engine.dart';

/// Solves YouTube's `n` and `sig` stream challenges in QuickJS, so the
/// ciphered WEB_REMIX media URLs become playable.
///
/// `youtube_explode_dart` can do this too, but its bundled solver runs in
/// Deno (not available inside this Android app) and its EJS 0.8.0 modules
/// are too old for the current player. So this solver bundles the free,
/// open-source yt-dlp EJS **0.9.0** lib and core as assets
/// (`assets/js/yt_ejs_lib.js`, `assets/js/yt_ejs_core.js`) and runs the same
/// request/response protocol on the app's `flutter_js` runtime: it hands
/// the solver the current player JS plus the `n`/`sig` challenges and gets
/// solved values back. The player JS is ~3 MB and solving takes a second or
/// two of synchronous JS, so on Android the work runs on a background
/// isolate (the same `runsOffUiIsolate` gate the provider engines use);
/// elsewhere it runs in-process.
///
/// No paid API and no key: the only network calls are the YouTube pages the
/// app already fetches.
class YtCipherSolver extends BaseEJSSolver {
  YtCipherSolver._();

  /// Shared instance: [BaseEJSSolver] caches the player JS and solved
  /// challenges per player URL, so one solver serves every play. [dispose]
  /// is a no-op for the same reason (youtube_explode calls it on close).
  static final YtCipherSolver shared = YtCipherSolver._();

  static Future<String>? _moduleFuture;

  /// The bundled EJS 0.9.0 modules: lib, then the `require` shim yt-dlp's
  /// own QuickJS runner uses (the 0.9.0 lib build is an IIFE returning
  /// `{lib: {meriyah, astring}}`), a `structuredClone` polyfill (QuickJS
  /// has none), then core, which defines `jsc` as `{default: function}`.
  static Future<String> _modules() => _moduleFuture ??= _loadModules();

  static Future<String> _loadModules() async {
    final lib = await rootBundle.loadString('assets/js/yt_ejs_lib.js');
    final core = await rootBundle.loadString('assets/js/yt_ejs_core.js');
    return '''
$lib
function require(name) {
  const result = (lib?.lib ?? lib)[name];
  if (!result) { throw 'Missing library: ' + name; }
  return result;
}
if (typeof structuredClone !== 'function') {
  globalThis.structuredClone = function (x) { return JSON.parse(JSON.stringify(x)); };
}
$core
// yt-dlp 0.9.0 exposes jsc.default; youtube_explode calls jsc(...) directly.
globalThis.jsc = jsc.default || jsc;
''';
  }

  @override
  Future<String> executeJavaScript(String jsCode) async {
    final modules = await _modules();
    if (JsEngine.runsOffUiIsolate) {
      return _runIsolated(modules, jsCode);
    }
    return _runInProcess(modules, jsCode);
  }

  String _runInProcess(String modules, String jsCode) {
    final runtime = getJavascriptRuntime(xhr: false);
    try {
      final setup = runtime.evaluate(modules);
      if (setup.isError) {
        throw StateError('cipher setup failed: ${setup.rawResult}');
      }
      final result = runtime.evaluate(jsCode);
      if (result.isError) {
        throw StateError('cipher solve failed: ${result.rawResult}');
      }
      final raw = result.stringResult;
      if (raw.isEmpty) throw StateError('cipher solve returned no result');
      return raw;
    } finally {
      runtime.dispose();
    }
  }

  Future<String> _runIsolated(String modules, String jsCode) async {
    final port = ReceivePort();
    final isolate = await Isolate.spawn(
      _cipherWorker,
      (port.sendPort, modules, jsCode),
      onError: port.sendPort,
      onExit: port.sendPort,
    );
    try {
      final message = await port.first.timeout(
        const Duration(seconds: 90),
        onTimeout: () => throw StateError('cipher solver timed out'),
      );
      if (message is List && message.length == 2) {
        if (message[0] == true) return message[1] as String;
        throw StateError('cipher solve failed: ${message[1]}');
      }
      throw StateError('cipher solve failed: $message');
    } finally {
      port.close();
      isolate.kill(priority: Isolate.immediate);
    }
  }

  @override
  void dispose() {
    // Shared and stateless between calls; nothing to release.
  }
}

/// Runs the bundled modules plus [jsCode] in QuickJS on a background
/// isolate and replies `[ok, resultOrError]`.
void _cipherWorker((SendPort, String, String) args) {
  final (reply, modules, jsCode) = args;
  try {
    final runtime = getJavascriptRuntime(xhr: false);
    try {
      final setup = runtime.evaluate(modules);
      if (setup.isError) {
        reply.send([false, 'setup: ${setup.rawResult}']);
        return;
      }
      final result = runtime.evaluate(jsCode);
      if (result.isError) {
        reply.send([false, '${result.rawResult}']);
        return;
      }
      final raw = result.stringResult;
      reply.send([raw.isNotEmpty, raw.isEmpty ? 'empty result' : raw]);
    } finally {
      runtime.dispose();
    }
  } catch (e) {
    reply.send([false, '$e']);
  }
}

/// Solves [nChallenges] and [sigChallenges] against player JS the caller
/// already fetched (the WEB_REMIX path). Returns challenge → solved value;
/// challenges the solver could not solve map to null.
Future<Map<String, String?>> solveYouTubeChallenges(
  String playerJs, {
  List<String> nChallenges = const [],
  List<String> sigChallenges = const [],
}) async {
  if (nChallenges.isEmpty && sigChallenges.isEmpty) return const {};
  final requests = <String, List<String>>{
    if (nChallenges.isNotEmpty) 'n': nChallenges,
    if (sigChallenges.isNotEmpty) 'sig': sigChallenges,
  };
  final input = {
    'type': 'player',
    'player': playerJs,
    'requests': [
      for (final e in requests.entries) {'type': e.key, 'challenges': e.value},
    ],
    'output_preprocessed': true,
  };
  // `_loadModules` aliases `jsc` to its exported function, so call `jsc(...)`
  // directly; `jsc.default` does not exist after that alias.
  final resultJson = await YtCipherSolver.shared.executeJavaScript(
    'JSON.stringify(jsc(${jsonEncode(input)}))',
  );
  final data = jsonDecode(resultJson) as Map<String, dynamic>;
  if (data['type'] != 'result') {
    throw StateError('unexpected cipher response: ${data['type']}');
  }
  final out = <String, String?>{};
  for (final response in data['responses'] as List) {
    final map = response as Map<String, dynamic>;
    if (map['type'] != 'result') continue;
    final responseData = map['data'] as Map<String, dynamic>;
    for (final entry in responseData.entries) {
      out[entry.key] = entry.value as String?;
    }
  }
  return out;
}
