import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:dio/dio.dart';
import 'package:flutter/foundation.dart';
import 'package:hive/hive.dart';
import 'package:path_provider/path_provider.dart';

import 'ytmusic_api.dart';

/// A track saved on the device for offline playback.
class MusicDownload {
  const MusicDownload({
    required this.track,
    required this.path,
    required this.bytes,
    required this.savedAt,
  });

  final MusicTrack track;
  final String path;
  final int bytes;
  final int savedAt;

  Map<String, dynamic> toMap() => {
    'track': track.toMap(),
    'path': path,
    'bytes': bytes,
    'savedAt': savedAt,
  };

  static MusicDownload fromMap(Map m) => MusicDownload(
    track: MusicTrack.fromMap(
      m['track'] is Map ? (m['track'] as Map) : const {},
    ),
    path: '${m['path'] ?? ''}',
    bytes: (m['bytes'] as num?)?.toInt() ?? 0,
    savedAt: (m['savedAt'] as num?)?.toInt() ?? 0,
  );
}

/// Dual cache for music.
///
/// [DownloadCache] is the persistent cache: user-initiated downloads live in
/// app-specific external storage (`Android/data/.../files/music`), survive
/// restarts, and play without a network. If the file is gone or corrupt, the
/// player ignores it and streams the track instead (the same fallback
/// `CacheDataSource.FLAG_IGNORE_CACHE_ON_ERROR` gives on ExoPlayer).
///
/// [PlayerCache] is the temporary cache: resolved stream URLs live in memory
/// for a short time so replaying or seeking a track does not resolve it again.
class PlayerCache {
  PlayerCache({this.ttl = const Duration(minutes: 20)});

  final Duration ttl;
  final Map<String, ({String url, Map<String, String> headers, DateTime at})>
      _urls = {};

  String? url(String videoId) {
    final hit = _urls[videoId];
    if (hit == null) return null;
    if (DateTime.now().difference(hit.at) > ttl) {
      _urls.remove(videoId);
      return null;
    }
    return hit.url;
  }

  Map<String, String>? headers(String videoId) {
    final hit = _urls[videoId];
    if (hit == null) return null;
    if (DateTime.now().difference(hit.at) > ttl) {
      _urls.remove(videoId);
      return null;
    }
    return hit.headers;
  }

  void putUrl(String videoId, String url, {Map<String, String>? headers}) {
    if (videoId.isEmpty || url.isEmpty) return;
    _urls[videoId] = (
      url: url,
      headers: headers ?? const {},
      at: DateTime.now(),
    );
  }

  /// Age of the cached entry, or null on a miss/expiry.
  Duration? ageOf(String videoId) {
    final hit = _urls[videoId];
    if (hit == null) return null;
    final age = DateTime.now().difference(hit.at);
    if (age > ttl) {
      _urls.remove(videoId);
      return null;
    }
    return age;
  }

  void clear() => _urls.clear();

  /// Drop one cached stream URL so an expired link can be re-resolved.
  void remove(String videoId) => _urls.remove(videoId);
}

/// Persistent offline cache + per-track download manager.
class DownloadCache extends ChangeNotifier {
  static const String boxName = 'music_downloads';
  static const String _key = 'downloads_v1';

  final Dio _dio = Dio();
  final Map<String, MusicDownload> _done = {};
  final Map<String, double> _progress = {};
  final Map<String, CancelToken> _cancels = {};
  final Set<String> _failed = {};
  bool _loaded = false;
  Directory? _dir;

  bool get isLoaded => _loaded;

  Future<void> ensureLoaded() async {
    if (_loaded) return;
    _loaded = true;
    try {
      if (!Hive.isBoxOpen(boxName)) await Hive.openBox<dynamic>(boxName);
      final raw = Hive.box<dynamic>(boxName).get(_key);
      if (raw is String && raw.isNotEmpty) {
        final map = jsonDecode(raw) as Map<String, dynamic>;
        for (final entry in map.entries) {
          if (entry.value is! Map) continue;
          final d = MusicDownload.fromMap(entry.value as Map);
          if (d.path.isEmpty) continue;
          // Ignore entries whose file disappeared or is not valid audio: the
          // player then streams instead of opening a broken local file.
          if (await _validAudioFile(File(d.path))) _done[entry.key] = d;
        }
      }
    } catch (_) {
      // Corrupt or unavailable storage: start empty, never block music.
    }
    notifyListeners();
  }

  Future<void> _save() async {
    try {
      if (!Hive.isBoxOpen(boxName)) await Hive.openBox<dynamic>(boxName);
      await Hive.box<dynamic>(boxName).put(
        _key,
        jsonEncode({for (final e in _done.entries) e.key: e.value.toMap()}),
      );
    } catch (_) {
      /* best-effort */
    }
  }

  Future<Directory> _musicDir() async {
    if (_dir != null) return _dir!;
    Directory? base;
    try {
      base = await getExternalStorageDirectory();
    } catch (_) {
      base = null;
    }
    base ??= await getApplicationSupportDirectory();
    final dir = Directory('${base.path}/music');
    if (!await dir.exists()) await dir.create(recursive: true);
    _dir = dir;
    return dir;
  }

  bool isDownloaded(String videoId) => _done.containsKey(videoId);

  bool isDownloading(String videoId) => _progress.containsKey(videoId);

  bool hasFailed(String videoId) => _failed.contains(videoId);

  double? progressOf(String videoId) => _progress[videoId];

  String? localPath(String videoId) => _done[videoId]?.path;

  List<MusicDownload> get all =>
      _done.values.toList()..sort((a, b) => b.savedAt.compareTo(a.savedAt));

  static Future<bool> _validAudioFile(File file) async {
    try {
      if (!await file.exists()) return false;
      final len = await file.length();
      if (len <= 0) return false;
      final raf = await file.open();
      try {
        final head = await raf.read(64);
        final text = String.fromCharCodes(head).toLowerCase();
        if (text.contains('<html') ||
            text.contains('<!doctype') ||
            text.startsWith('<?xml')) {
          return false;
        }
      } finally {
        await raf.close();
      }
      return true;
    } catch (_) {
      return false;
    }
  }

  /// Download [track] using a fresh stream URL and matching headers from
  /// [resolve]. Retries with a new resolve up to three times and validates the
  /// saved file before moving it into place. Returns true when the file is saved.
  Future<bool> download(
    MusicTrack track,
    Future<({String? url, Map<String, String> headers, String error})>
    Function(String videoId)
    resolve, {
    Map<String, String> Function()? resolveHeaders,
  }) async {
    final id = track.videoId;
    if (id.isEmpty || track.isLocal) return false;
    await ensureLoaded();
    if (_done.containsKey(id) || _progress.containsKey(id)) return true;
    _failed.remove(id);
    _progress[id] = 0;
    notifyListeners();
    final cancel = CancelToken();
    _cancels[id] = cancel;
    File? temp;
    const maxAttempts = 3;
    for (var attempt = 1; attempt <= maxAttempts; attempt++) {
      try {
        _progress[id] = 0;
        final resolved = await resolve(id);
        if (cancel.isCancelled) break;
        final url = resolved.url ?? '';
        if (url.isEmpty) {
          throw StateError(
            resolved.error.isEmpty ? 'no audio url' : resolved.error,
          );
        }
        final dir = await _musicDir();
        final ext =
            url.contains('mime=audio%2Fwebm') ||
                url.contains('mime=audio/webm')
            ? 'webm'
            : 'm4a';
        final safeId = id.replaceAll(RegExp(r'[^A-Za-z0-9_-]'), '_');
        final target = File('${dir.path}/$safeId.$ext');
        temp = File('${dir.path}/$safeId.part');
        if (await temp.exists()) await temp.delete();
        await _dio.download(
          url,
          temp.path,
          cancelToken: cancel,
          options: Options(
            headers: {
              ...YtMusicApi.streamHeaders,
              ...resolved.headers,
              ...?resolveHeaders?.call(),
            },
            followRedirects: true,
            maxRedirects: 5,
            connectTimeout: const Duration(seconds: 6),
            sendTimeout: const Duration(seconds: 15),
            receiveTimeout: const Duration(minutes: 10),
          ),
          onReceiveProgress: (received, total) {
            if (total > 0) {
              _progress[id] = (received / total).clamp(0.0, 1.0);
              notifyListeners();
            }
          },
        );
        if (cancel.isCancelled) break;
        if (!await _validAudioFile(temp)) {
          throw StateError('download is not valid audio');
        }
        final len = await temp.length();
        if (await target.exists()) await target.delete();
        await temp.rename(target.path);
        temp = null;
        _done[id] = MusicDownload(
          track: track,
          path: target.path,
          bytes: len,
          savedAt: DateTime.now().millisecondsSinceEpoch,
        );
        _progress.remove(id);
        _cancels.remove(id);
        await _save();
        notifyListeners();
        return true;
      } catch (e) {
        debugPrint(
          '[music-download] attempt=$attempt/$maxAttempts id=$id failed: $e',
        );
        try {
          if (temp != null && await temp.exists()) await temp.delete();
        } catch (_) {}
        if (cancel.isCancelled || attempt >= maxAttempts) break;
        await Future<void>.delayed(Duration(milliseconds: 350 * attempt));
      }
    }
    _progress.remove(id);
    _cancels.remove(id);
    _failed.add(id);
    notifyListeners();
    return false;
  }

  void cancel(String videoId) {
    _cancels.remove(videoId)?.cancel('cancelled');
    _progress.remove(videoId);
    notifyListeners();
  }

  Future<void> delete(String videoId) async {
    final d = _done.remove(videoId);
    _progress.remove(videoId);
    _failed.remove(videoId);
    if (d != null) {
      try {
        final f = File(d.path);
        if (await f.exists()) await f.delete();
      } catch (_) {
        /* best-effort */
      }
      await _save();
    }
    notifyListeners();
  }

  /// Forget a download entry whose file is missing or unreadable.
  Future<void> discardIfMissing(String videoId) async {
    final d = _done[videoId];
    if (d == null) return;
    try {
      final f = File(d.path);
      if (await f.exists() && await f.length() > 0) return;
    } catch (_) {
      // treat as missing
    }
    _done.remove(videoId);
    await _save();
    notifyListeners();
  }
}
