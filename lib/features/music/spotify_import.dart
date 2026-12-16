import 'dart:async';
import 'dart:convert';

import 'package:dio/dio.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart' show MethodChannel;
import 'package:flutter_secure_storage/flutter_secure_storage.dart';

import 'music_store.dart';
import 'ytmusic_api.dart';

class SpotifyPlaylist {
  const SpotifyPlaylist({
    required this.id,
    required this.name,
    this.image = '',
    this.trackCount = 0,
  });

  final String id;
  final String name;
  final String image;
  final int trackCount;
}

class SpotifyTrack {
  const SpotifyTrack({
    required this.title,
    required this.artist,
    this.album = '',
    this.duration = Duration.zero,
  });

  final String title;
  final String artist;
  final String album;
  final Duration duration;
}

/// Import-only Spotify support: playlists are read from Spotify and each
/// song is matched to a YouTube Music track, then saved as a local playlist.
/// Kurenai never streams from Spotify.
///
/// Sign-in is the same WebView pattern as the YouTube Music account: the user
/// signs in at `open.spotify.com`, the app reads the `sp_dc` cookie from the
/// platform cookie store, exchanges it for a web access token, and calls the
/// public Spotify Web API. No client secret or backend is stored anywhere.
class SpotifyImportService extends ChangeNotifier {
  SpotifyImportService({required YtMusicApi api, required MusicStore store})
    : _api = api,
      _store = store;

  final YtMusicApi _api;
  final MusicStore _store;
  final Dio _dio = Dio();
  final FlutterSecureStorage _secure = const FlutterSecureStorage();
  static const MethodChannel _cookies = MethodChannel('kurenai/web_cookies');
  static const String _cookieKey = 'kurenai_spotify_sp_dc';

  static const String _userAgent =
      'Mozilla/5.0 (X11; Linux x86_64) AppleWebKit/537.36 '
      '(KHTML, like Gecko) Chrome/131.0.0.0 Safari/537.36';

  bool connected = false;
  bool busy = false;
  String? error;
  String? status;
  List<SpotifyPlaylist> playlists = const [];

  Future<String> webCookies(String url) async {
    try {
      final raw = await _cookies.invokeMethod<String>('getCookies', {
        'url': url,
      });
      return raw ?? '';
    } catch (_) {
      return '';
    }
  }

  /// Exchange the WebView cookies for a Spotify web token and load the
  /// user's playlists. Returns true when connected.
  Future<bool> connectWithCookie(String cookie) async {
    busy = true;
    error = null;
    status = 'Connecting to Spotify…';
    notifyListeners();
    try {
      final map = <String, String>{};
      for (final part in cookie.split(';')) {
        final i = part.indexOf('=');
        if (i <= 0) continue;
        map[part.substring(0, i).trim()] = part.substring(i + 1).trim();
      }
      final dc = map['sp_dc'] ?? '';
      if (dc.isEmpty) {
        error = 'Sign in to Spotify, then tap Done.';
        busy = false;
        notifyListeners();
        return false;
      }
      final token = await _webToken(dc);
      if (token == null || token.isEmpty) {
        error = 'Spotify did not accept the session. Try signing in again.';
        busy = false;
        notifyListeners();
        return false;
      }
      await _secure.write(key: _cookieKey, value: dc);
      _token = token;
      connected = true;
      playlists = await _loadPlaylists();
      if (playlists.isEmpty) {
        error = 'No playlists found on this Spotify account.';
      }
      status = null;
      busy = false;
      notifyListeners();
      return true;
    } catch (_) {
      error = 'Could not load Spotify playlists. Check your connection.';
      status = null;
      busy = false;
      notifyListeners();
      return false;
    }
  }

  String? _token;

  /// Try a saved Spotify session (so the import list opens without the WebView).
  Future<bool> ensureConnected() async {
    if (connected) return true;
    try {
      final dc = await _secure.read(key: _cookieKey) ?? '';
      if (dc.isEmpty) return false;
      final token = await _webToken(dc);
      if (token == null || token.isEmpty) return false;
      _token = token;
      connected = true;
      playlists = await _loadPlaylists();
      notifyListeners();
      return true;
    } catch (_) {
      return false;
    }
  }

  Future<String?> _webToken(String dc) async {
    final res = await _dio.get<Map<String, dynamic>>(
      'https://open.spotify.com/get_access_token',
      queryParameters: const {
        'reason': 'transport',
        'productType': 'web_player',
      },
      options: Options(
        headers: {
          'User-Agent': _userAgent,
          'Cookie': 'sp_dc=$dc',
          'Accept': 'application/json',
        },
        sendTimeout: const Duration(seconds: 10),
        receiveTimeout: const Duration(seconds: 15),
      ),
    );
    final data = res.data;
    if (data == null) return null;
    if (data['isAnonymous'] == true) return null;
    return '${data['accessToken'] ?? ''}';
  }

  Map<String, String> _apiHeaders() => {
    'Authorization': 'Bearer ${_token ?? ''}',
    'User-Agent': _userAgent,
    'Accept': 'application/json',
  };

  Future<List<SpotifyPlaylist>> _loadPlaylists() async {
    if (_token == null) return const [];
    final out = <SpotifyPlaylist>[];
    var url = 'https://api.spotify.com/v1/me/playlists?limit=50';
    var guard = 0;
    while (url.isNotEmpty && guard < 4) {
      guard++;
      final res = await _dio.get<Map<String, dynamic>>(
        url,
        options: Options(
          headers: _apiHeaders(),
          sendTimeout: const Duration(seconds: 10),
          receiveTimeout: const Duration(seconds: 20),
        ),
      );
      final data = res.data ?? const <String, dynamic>{};
      for (final raw in (data['items'] as List? ?? const [])) {
        if (raw is! Map) continue;
        final id = '${raw['id'] ?? ''}';
        final name = '${raw['name'] ?? ''}';
        if (id.isEmpty || name.isEmpty) continue;
        final images = raw['images'];
        var image = '';
        if (images is List && images.isNotEmpty && images.first is Map) {
          image = '${(images.first as Map)['url'] ?? ''}';
        }
        final tracks = raw['tracks'];
        final count = tracks is Map
            ? (tracks['total'] as num?)?.toInt() ?? 0
            : 0;
        out.add(
          SpotifyPlaylist(id: id, name: name, image: image, trackCount: count),
        );
      }
      final next = '${data['next'] ?? ''}';
      url = next.startsWith('http') ? next : '';
    }
    return out;
  }

  Future<List<SpotifyTrack>> _playlistTracks(String playlistId) async {
    final out = <SpotifyTrack>[];
    var url =
        'https://api.spotify.com/v1/playlists/$playlistId/tracks'
        '?limit=100&fields=next,items(track(name,artists,album(name),duration_ms,type))';
    var guard = 0;
    while (url.isNotEmpty && guard < 5) {
      guard++;
      final res = await _dio.get<Map<String, dynamic>>(
        url,
        options: Options(
          headers: _apiHeaders(),
          sendTimeout: const Duration(seconds: 10),
          receiveTimeout: const Duration(seconds: 20),
        ),
      );
      final data = res.data ?? const <String, dynamic>{};
      for (final raw in (data['items'] as List? ?? const [])) {
        if (raw is! Map) continue;
        final track = raw['track'];
        if (track is! Map) continue;
        if ('${track['type'] ?? 'track'}' != 'track') continue;
        final title = '${track['name'] ?? ''}'.trim();
        if (title.isEmpty) continue;
        final artists = track['artists'];
        final artist =
            artists is List && artists.isNotEmpty && artists.first is Map
            ? '${(artists.first as Map)['name'] ?? ''}'
            : '';
        final albumMap = track['album'];
        final album = albumMap is Map ? '${albumMap['name'] ?? ''}' : '';
        final ms = (track['duration_ms'] as num?)?.toInt() ?? 0;
        out.add(
          SpotifyTrack(
            title: title,
            artist: artist,
            album: album,
            duration: Duration(milliseconds: ms),
          ),
        );
      }
      final next = '${data['next'] ?? ''}';
      url = next.startsWith('http') ? next : '';
    }
    return out;
  }

  /// Import [playlist]: read its tracks, search each on YouTube Music, save
  /// the matches as a local playlist. Returns how many tracks were matched.
  Future<int> importPlaylist(
    SpotifyPlaylist playlist, {
    void Function(int done, int total)? onProgress,
  }) async {
    if (_token == null) {
      error = 'Connect Spotify first.';
      notifyListeners();
      return 0;
    }
    busy = true;
    error = null;
    status = 'Reading “${playlist.name}”…';
    notifyListeners();
    try {
      final source = await _playlistTracks(playlist.id);
      if (source.isEmpty) {
        error = 'That playlist has no importable songs.';
        busy = false;
        status = null;
        notifyListeners();
        return 0;
      }
      final limit = source.length > 200 ? 200 : source.length;
      final matched = <MusicTrack>[];
      final seen = <String>{};
      for (var i = 0; i < limit; i++) {
        final s = source[i];
        status = 'Matching ${i + 1} of $limit on YouTube Music…';
        onProgress?.call(i, limit);
        notifyListeners();
        try {
          final query = [s.title, if (s.artist.isNotEmpty) s.artist].join(' ');
          final res = await _api.search(query);
          if (res.tracks.isNotEmpty) {
            final t = res.tracks.first;
            if (seen.add(t.key)) matched.add(t);
          }
        } catch (_) {
          // Skip a song that fails to match; keep going.
        }
      }
      onProgress?.call(limit, limit);
      if (matched.isNotEmpty) {
        await _store.upsertPlaylist(
          'sp_${playlist.id}',
          playlist.name,
          matched,
        );
      }
      status = matched.isEmpty
          ? 'No songs matched on YouTube Music.'
          : 'Imported ${matched.length} of $limit songs as “${playlist.name}”.';
      error = matched.isEmpty ? status : null;
      return matched.length;
    } catch (_) {
      error = 'Import failed. Check your connection and try again.';
      status = null;
      return 0;
    } finally {
      busy = false;
      notifyListeners();
    }
  }

}

/// Parse a Cookie header string into a map (kept for tests and callers).
Map<String, String> parseCookieHeader(String header) {
  final map = <String, String>{};
  for (final part in header.split(';')) {
    final i = part.indexOf('=');
    if (i <= 0) continue;
    map[part.substring(0, i).trim()] = part.substring(i + 1).trim();
  }
  return map;
}

/// Kept so callers can decode a stored token map if needed.
Map<String, dynamic>? decodeJsonMap(String raw) {
  try {
    final v = jsonDecode(raw);
    return v is Map<String, dynamic> ? v : null;
  } catch (_) {
    return null;
  }
}
