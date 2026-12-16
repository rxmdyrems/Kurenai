import 'dart:convert' show utf8;
import 'dart:ui' show PlatformDispatcher;

import 'package:crypto/crypto.dart' show sha1;
import 'package:dio/dio.dart';
import 'package:youtube_explode_dart/youtube_explode_dart.dart';

import 'music_lyrics.dart';
import 'po_token.dart';
import 'yt_cipher.dart';

/// One playable song. [videoId] is a YouTube video id; [localPath] is set
/// instead when the track came from a file on the device.
class MusicTrack {
  const MusicTrack({
    required this.title,
    this.videoId = '',
    this.localPath = '',
    this.artist = '',
    this.album = '',
    this.duration = Duration.zero,
    this.thumbnail = '',
  });

  final String title;
  final String videoId;
  final String localPath;
  final String artist;
  final String album;
  final Duration duration;
  final String thumbnail;

  bool get isLocal => localPath.isNotEmpty;

  /// Stable identity for liked songs, history, playlists and "now playing".
  String get key => videoId.isNotEmpty ? 'v:$videoId' : 'l:$localPath:$title';

  String get subtitle {
    final parts = [artist, album].where((p) => p.trim().isNotEmpty);
    return parts.join(' • ');
  }

  Map<String, dynamic> toMap() => {
    'title': title,
    'videoId': videoId,
    'localPath': localPath,
    'artist': artist,
    'album': album,
    'durationMs': duration.inMilliseconds,
    'thumbnail': thumbnail,
  };

  static MusicTrack fromMap(Map m) => MusicTrack(
    title: '${m['title'] ?? ''}',
    videoId: '${m['videoId'] ?? ''}',
    localPath: '${m['localPath'] ?? ''}',
    artist: '${m['artist'] ?? ''}',
    album: '${m['album'] ?? ''}',
    duration: Duration(milliseconds: (m['durationMs'] as num?)?.toInt() ?? 0),
    thumbnail: '${m['thumbnail'] ?? ''}',
  );
}

/// An album, single, EP, playlist or artist card.
class MusicCollection {
  const MusicCollection({
    required this.browseId,
    required this.title,
    this.subtitle = '',
    this.thumbnail = '',
    this.kind = '',
  });

  final String browseId;
  final String title;
  final String subtitle;
  final String thumbnail;
  final String kind;
}

/// One horizontal row of the music home or a browse page.
class MusicShelf {
  const MusicShelf({
    required this.title,
    this.tracks = const [],
    this.collections = const [],
  });

  final String title;
  final List<MusicTrack> tracks;
  final List<MusicCollection> collections;
}

class MusicSearchResult {
  const MusicSearchResult({
    this.tracks = const [],
    this.collections = const [],
  });

  final List<MusicTrack> tracks;
  final List<MusicCollection> collections;

  bool get isEmpty => tracks.isEmpty && collections.isEmpty;
}

class MusicBrowseResult {
  const MusicBrowseResult({
    required this.title,
    this.subtitle = '',
    this.thumbnail = '',
    this.tracks = const [],
    this.shelves = const [],
  });

  final String title;
  final String subtitle;
  final String thumbnail;
  final List<MusicTrack> tracks;
  final List<MusicShelf> shelves;
}

/// A signed-in YouTube Music account reduced to what the UI shows.
class YtAccount {
  const YtAccount({required this.name, this.channelId = '', this.photo = ''});

  final String name;
  final String channelId;
  final String photo;

  Map<String, dynamic> toMap() => {
    'name': name,
    'channelId': channelId,
    'photo': photo,
  };

  static YtAccount fromMap(Map m) => YtAccount(
    name: '${m['name'] ?? 'YouTube Music'}',
    channelId: '${m['channelId'] ?? ''}',
    photo: '${m['photo'] ?? ''}',
  );
}

/// A YouTube Music (InnerTube WEB_REMIX) client: search, home shelves,
/// album/playlist/artist pages, and audio stream resolution.
///
/// The requests follow the same shape as Huni.app: the public WEB_REMIX web
/// client signs in nowhere, sends a visitor id from the first answer, and
/// asks YouTube Music directly. No account or API key of your own is needed.
class YtMusicApi {
  YtMusicApi({Dio? dio, String? region}) : _dio = dio ?? Dio() {
    final code =
        (region ?? PlatformDispatcher.instance.locale.countryCode ?? '')
            .trim()
            .toUpperCase();
    _gl = code.length == 2 ? code : 'US';
  }

  final Dio _dio;
  late final String _gl;

  static const String _host = 'https://music.youtube.com/youtubei/v1';
  static const String _clientVersion = '1.20260707.12.00';
  static const String _clientId = '67';
  static const String _userAgent =
      'Mozilla/5.0 (Windows NT 10.0; Win64; x64; rv:140.0) '
      'Gecko/20100101 Firefox/140.0';

  /// YouTube Music search filters (song-only and playlist-only rows).
  static const String _songFilter = 'EgWKAQIIAWoKEAkQBRAKEAMQBA%3D%3D';
  static const String _playlistFilter = 'EgeKAQQoADgBagwQDhAKEAMQBRAJEAQ%3D';

  String _visitorData = '';
  String _cookie = '';
  String _sapisid = '';
  String _authUser = '0';

  /// True when account cookies are attached to requests.
  bool get signedIn => _cookie.isNotEmpty;

  /// Attach a signed-in account (cookies copied from the login WebView).
  void setAuth({required String cookie, String authUser = '0'}) {
    _cookie = cookie.trim();
    _authUser = authUser.trim().isEmpty ? '0' : authUser.trim();
    _sapisid = '';
    for (final part in _cookie.split(';')) {
      final i = part.indexOf('=');
      if (i <= 0) continue;
      final key = part.substring(0, i).trim();
      final value = part.substring(i + 1).trim();
      if (key == 'SAPISID' || key == '__Secure-3PAPISID') {
        if (value.isNotEmpty) _sapisid = value;
        if (key == 'SAPISID') break;
      }
    }
  }

  /// Attach account cookies given as a [Set] of `name=value` strings.
  void setAuthCookieMap(Map<String, String> cookies, {String authUser = '0'}) {
    setAuth(
      cookie: [
        for (final e in cookies.entries) '${e.key}=${e.value}',
      ].join('; '),
      authUser: authUser,
    );
  }

  void clearAuth() {
    _cookie = '';
    _sapisid = '';
    _authUser = '0';
  }

  Map<String, String> _authHeaders() {
    if (_cookie.isEmpty) return const {};
    const origin = 'https://music.youtube.com';
    final out = <String, String>{
      'Cookie': _cookie,
      'X-Goog-AuthUser': _authUser,
    };
    if (_sapisid.isNotEmpty) {
      final ts = DateTime.now().millisecondsSinceEpoch ~/ 1000;
      final hash = sha1
          .convert(utf8.encode('$ts $_sapisid $origin'))
          .toString();
      out['Authorization'] = 'SAPISIDHASH ${ts}_$hash';
      out['X-Origin'] = origin;
    }
    return out;
  }

  Map<String, Object?> _webClient() => {
    'clientName': 'WEB_REMIX',
    'clientVersion': _clientVersion,
    'hl': 'en',
    'gl': _gl,
    if (_visitorData.isNotEmpty) 'visitorData': _visitorData,
  };

  Map<String, String> _webHeaders() => {
    'Content-Type': 'application/json',
    'User-Agent': _userAgent,
    'Accept-Language': 'en-US,en;q=0.9',
    'X-Goog-Api-Format-Version': '1',
    'X-YouTube-Client-Name': _clientId,
    'X-YouTube-Client-Version': _clientVersion,
    'Origin': 'https://music.youtube.com',
    'X-Origin': 'https://music.youtube.com',
    'Referer': 'https://music.youtube.com/',
    if (_visitorData.isNotEmpty) 'X-Goog-Visitor-Id': _visitorData,
    ..._authHeaders(),
  };

  void _rememberVisitor(Map<String, dynamic> data) {
    final ctx = _asMap(data['responseContext']);
    final v = ctx?['visitorData'];
    if (v is String && v.isNotEmpty) _visitorData = v;
  }

  Future<Map<String, dynamic>> _post(
    String endpoint,
    Map<String, dynamic> body, {
    Duration timeout = const Duration(seconds: 15),
  }) async {
    final res = await _dio.post<Map<String, dynamic>>(
      '$_host/$endpoint',
      queryParameters: const {'prettyPrint': 'false'},
      data: {
        'context': {'client': _webClient()},
        ...body,
      },
      options: Options(
        headers: _webHeaders(),
        sendTimeout: const Duration(seconds: 10),
        receiveTimeout: timeout,
      ),
    );
    final data = res.data ?? const <String, dynamic>{};
    _rememberVisitor(data);
    return data;
  }

  Future<Map<String, dynamic>> _searchRaw(String query, {String? params}) =>
      _post('search', {'query': query, 'params': ?params});

  Future<List<MusicTrack>> _searchTracks(String query, {int limit = 20}) async {
    final data = await _searchRaw(query, params: _songFilter);
    final out = <MusicTrack>[];
    final seen = <String>{};
    for (final raw in _findAll(data, 'musicResponsiveListItemRenderer')) {
      final m = _asMap(raw);
      if (m == null) continue;
      final t = _track(m);
      if (t != null && seen.add(t.key)) {
        out.add(t);
        if (out.length >= limit) break;
      }
    }
    return out;
  }

  Future<List<MusicCollection>> _searchCollections(
    String query, {
    int limit = 12,
  }) async {
    final data = await _searchRaw(query, params: _playlistFilter);
    final out = <MusicCollection>[];
    final seen = <String>{};
    for (final raw in _findAll(data, 'musicResponsiveListItemRenderer')) {
      final m = _asMap(raw);
      if (m == null) continue;
      final c = _collectionFromItem(m);
      if (c != null && seen.add(c.browseId)) {
        out.add(c);
        if (out.length >= limit) break;
      }
    }
    return out;
  }

  Future<List<MusicTrack>> _safeTracks(String query, {int limit = 20}) async {
    try {
      return await _searchTracks(query, limit: limit);
    } catch (_) {
      return const [];
    }
  }

  Future<List<MusicCollection>> _safeCollections(
    String query, {
    int limit = 12,
  }) async {
    try {
      return await _searchCollections(query, limit: limit);
    } catch (_) {
      return const [];
    }
  }

  Future<List<MusicShelf>> _safeHomeShelves() async {
    try {
      final data = await _post('browse', {'browseId': 'FEmusic_home'});
      return _shelves(data);
    } catch (_) {
      return const [];
    }
  }

  Future<MusicShelf?> _safeShelf(Future<MusicShelf?> Function() run) async {
    try {
      return await run();
    } catch (_) {
      return null;
    }
  }

  Future<MusicSearchResult> search(String query) async {
    final q = query.trim();
    if (q.isEmpty) return const MusicSearchResult();
    final tracksFuture = _safeTracks(q, limit: 24);
    final collectionsFuture = _safeCollections(q, limit: 10);
    final tracks = await tracksFuture;
    final collections = await collectionsFuture;
    return MusicSearchResult(tracks: tracks, collections: collections);
  }

  /// Song search used by the genre filter chips on the Music home.
  Future<List<MusicTrack>> genreTracks(String genre) async {
    final q = genre.trim();
    if (q.isEmpty) return const [];
    var tracks = await _searchTracks(q, limit: 20);
    if (tracks.isEmpty) tracks = await _searchTracks('$q songs', limit: 20);
    return tracks;
  }

  Future<MusicShelf?> _trackShelf(
    String title,
    String query, {
    int limit = 12,
  }) async {
    final tracks = await _searchTracks(query, limit: limit);
    if (tracks.isEmpty) return null;
    return MusicShelf(title: title, tracks: tracks);
  }

  Future<MusicShelf?> _playlistShelf(
    String title,
    String query, {
    int limit = 12,
  }) async {
    final collections = await _searchCollections(query, limit: limit);
    if (collections.isEmpty) return null;
    return MusicShelf(title: title, collections: collections);
  }

  /// Trending songs come from the YouTube Charts "Trending 20" playlist for
  /// the device region, then fall back to a song search.
  Future<MusicShelf?> _trendingShelf() async {
    final charts = await _searchCollections('Trending 20', limit: 5);
    for (final c in charts) {
      try {
        final page = await browse(c.browseId);
        if (page.tracks.isNotEmpty) {
          return MusicShelf(
            title: 'Trending songs',
            tracks: page.tracks.take(20).toList(),
          );
        }
      } catch (_) {
        // Try the next chart playlist.
      }
    }
    final tracks = await _searchTracks('trending songs', limit: 12);
    if (tracks.isEmpty) return null;
    return MusicShelf(title: 'Trending songs', tracks: tracks);
  }

  Future<List<MusicShelf>> home() async {
    // YouTube Music's home sends mostly playlists. The song rows (Trending,
    // Remixes) come from YouTube Music search and charts, the same way
    // Huni.app builds its music home. All requests start together so a slow
    // row never holds back the page.
    final homeFuture = _safeHomeShelves();
    final trendingFuture = _safeShelf(_trendingShelf);
    final remixFuture = _safeShelf(
      () => _trackShelf('Remixes', 'remix', limit: 12),
    );
    final playlistsFuture = _safeShelf(
      () => _playlistShelf('Playlists', 'Top hits', limit: 12),
    );

    final shelves = <MusicShelf>[];
    final trending = await trendingFuture;
    if (trending != null) shelves.add(trending);
    final remixes = await remixFuture;
    if (remixes != null) shelves.add(remixes);
    final playlists = await playlistsFuture;
    if (playlists != null) shelves.add(playlists);
    shelves.addAll(await homeFuture);

    if (!shelves.any((s) => s.tracks.isNotEmpty)) {
      // Last resort: a plain song search, so Home always has playable songs.
      final tracks = await _safeTracks('Top hits', limit: 12);
      if (tracks.isNotEmpty) {
        shelves.add(MusicShelf(title: 'Top songs', tracks: tracks));
      }
    }
    return shelves;
  }

  Future<MusicBrowseResult> browse(String browseId) async {
    final data = await _post('browse', {'browseId': browseId});
    final header =
        _findFirst(data, 'musicResponsiveHeaderRenderer') ??
        _findFirst(data, 'musicDetailHeaderRenderer') ??
        _findFirst(data, 'musicImmersiveHeaderRenderer') ??
        _findFirst(data, 'musicEditablePlaylistDetailHeaderRenderer');
    var title = _runsText(header?['title']);
    if (title == null && header != null) {
      title = _runsText(_asMap(header['header'])?['title']);
    }
    final tracks = <MusicTrack>[];
    final seen = <String>{};
    for (final raw in _findAll(data, 'musicResponsiveListItemRenderer')) {
      final m = _asMap(raw);
      if (m == null) continue;
      final t = _track(m);
      if (t != null && seen.add(t.key)) tracks.add(t);
    }
    return MusicBrowseResult(
      title: title ?? '',
      subtitle: _runsText(header?['subtitle']) ?? '',
      thumbnail: _thumbnail(header),
      tracks: tracks,
      shelves: _shelves(data),
    );
  }

  /// Confirm the attached cookies and return the signed-in account name.
  /// Hits the public WEB `account_menu` endpoint (same call Metrolist uses
  /// after its WebView login). Returns null when not signed in or refused.
  Future<YtAccount?> accountsList() async {
    if (!signedIn) return null;
    try {
      final res = await _dio.post<Map<String, dynamic>>(
        'https://www.youtube.com/youtubei/v1/account/account_menu',
        queryParameters: const {'prettyPrint': 'false'},
        data: {
          'context': {
            'client': {
              'clientName': 'WEB',
              'clientVersion': '2.20260707.00.00',
              'hl': 'en',
              'gl': _gl,
              if (_visitorData.isNotEmpty) 'visitorData': _visitorData,
            },
          },
        },
        options: Options(
          headers: {
            'Content-Type': 'application/json',
            'User-Agent': _userAgent,
            'Origin': 'https://www.youtube.com',
            'Referer': 'https://www.youtube.com/',
            if (_visitorData.isNotEmpty) 'X-Goog-Visitor-Id': _visitorData,
            ..._authHeaders(),
          },
          sendTimeout: const Duration(seconds: 10),
          receiveTimeout: const Duration(seconds: 15),
        ),
      );
      final data = res.data ?? const <String, dynamic>{};
      _rememberVisitor(data);
      String? name;
      for (final key in const ['accountName', 'email', 'channelHandle']) {
        for (final v in _findAll(data, key)) {
          final text = v is String ? v.trim() : _runsText(v);
          if (text != null && text.trim().isNotEmpty) {
            name = text.trim();
            break;
          }
        }
        if (name != null) break;
      }
      final channelId =
          _firstString(data, 'channelId') ?? _firstString(data, 'pageId') ?? '';
      final photo = _thumbnail(_findFirst(data, 'avatar') ?? data);
      if (name == null && channelId.isEmpty) {
        // The call returned no account data: cookies are not valid.
        final hasAccountItem = _findAll(data, 'accountItem').isNotEmpty;
        if (!hasAccountItem) return null;
      }
      return YtAccount(
        name: name ?? 'YouTube Music',
        channelId: channelId,
        photo: photo,
      );
    } catch (_) {
      return null;
    }
  }

  /// Playlists in the signed-in account's library.
  Future<List<MusicCollection>> libraryPlaylists() async {
    final data = await _post('browse', {'browseId': 'FEmusic_liked_playlists'});
    final out = <MusicCollection>[];
    final seen = <String>{};
    for (final raw in _findAll(data, 'musicTwoRowItemRenderer')) {
      final m = _asMap(raw);
      if (m == null) continue;
      final c = _collection(m);
      if (c != null && seen.add(c.browseId)) out.add(c);
    }
    for (final raw in _findAll(data, 'musicResponsiveListItemRenderer')) {
      final m = _asMap(raw);
      if (m == null) continue;
      final c = _collectionFromItem(m);
      if (c != null && seen.add(c.browseId)) out.add(c);
    }
    return out;
  }

  /// Songs the signed-in account liked (YouTube Music "Liked music").
  Future<List<MusicTrack>> likedSongs() async {
    for (final id in const ['VLLM', 'FEmusic_liked_videos']) {
      try {
        final data = await _post('browse', {'browseId': id});
        final out = <MusicTrack>[];
        final seen = <String>{};
        for (final raw in _findAll(data, 'musicResponsiveListItemRenderer')) {
          final m = _asMap(raw);
          if (m == null) continue;
          final t = _track(m);
          if (t != null && seen.add(t.key)) out.add(t);
        }
        if (out.isNotEmpty) return out;
      } catch (_) {
        // Try the next browse id.
      }
    }
    return const [];
  }

  /// Radio / auto-continue: the InnerTube `next` endpoint for [videoId].
  /// Returns the suggested tracks (without the seed) and the mix playlist id
  /// when YouTube sends one.
  Future<({List<MusicTrack> tracks, String? playlistId})> radioTracks(
    String videoId, {
    String? playlistId,
  }) async {
    if (videoId.isEmpty) {
      return (tracks: const <MusicTrack>[], playlistId: playlistId);
    }
    final data = await _post('next', {
      'videoId': videoId,
      'playlistId': playlistId ?? 'RDAMVM$videoId',
      'isAudioOnly': true,
    });
    final out = <MusicTrack>[];
    final seen = <String>{videoId};
    for (final raw in _findAll(data, 'playlistPanelVideoRenderer')) {
      final m = _asMap(raw);
      if (m == null) continue;
      final id = _firstString(m, 'videoId');
      if (id == null || id.isEmpty || id == videoId) continue;
      final title = (_runsText(m['title']) ?? '').trim();
      if (title.isEmpty) continue;
      final byline =
          _runsText(m['longBylineText']) ??
          _runsText(m['shortBylineText']) ??
          '';
      final parts = byline
          .split('•')
          .map((p) => p.trim())
          .where((p) => p.isNotEmpty)
          .toList();
      var artist = '';
      var album = '';
      var duration = Duration.zero;
      for (final part in parts) {
        final d = _parseDuration(part);
        if (d != null) {
          duration = d;
        } else if (artist.isEmpty) {
          artist = part;
        } else if (album.isEmpty) {
          album = part;
        }
      }
      if (duration == Duration.zero) {
        final len = _runsText(m['lengthText']);
        if (len != null) duration = _parseDuration(len.trim()) ?? duration;
      }
      final t = MusicTrack(
        title: title,
        videoId: id,
        artist: artist,
        album: album,
        duration: duration,
        thumbnail: _thumbnail(m),
      );
      if (seen.add(t.key)) out.add(t);
    }
    String? pid;
    for (final v in _findAll(data, 'playlistId')) {
      if (v is String && v.isNotEmpty && v != 'RDAMVM$videoId') {
        pid = v;
        break;
      }
    }
    return (tracks: out, playlistId: pid ?? playlistId);
  }

  /// Last readable reason why [audioUrl] could not return a stream URL.
  /// The player shows it in the error line so a failure can be diagnosed.
  String lastStreamError = '';

  /// Resolves [videoId] to a direct audio stream URL. These URLs are
  /// short-lived, so resolve fresh for every play — never store them.
  ///
  /// It asks YouTube's player API with the same clients Metrolist uses
  /// (Web Remix first, then Android VR, visionOS, iOS/Android/mWeb), solves
  /// the `n`/`sig` cipher with the player JS, and falls back to the extractor
  /// used for trailers. Each failure is recorded in [lastStreamError].
  Future<String?> audioUrl(String videoId) async {
    lastStreamError = '';
    if (videoId.isEmpty) {
      lastStreamError = 'No video ID for this track.';
      return null;
    }
    final notes = <String>[];
    ({String js, int signatureTimestamp})? config;
    try {
      config = await _playerConfig(videoId);
    } catch (e) {
      notes.add('player config: ${_shortError(e)}');
    }
    if (_visitorData.isEmpty) {
      try {
        await _post('browse', {
          'browseId': 'FEmusic_home',
        }, timeout: const Duration(seconds: 8));
      } catch (_) {
        // The player requests below still try without a visitor id.
      }
    }
    // PO tokens from BotGuard (the same step Metrolist uses): the player
    // request takes the visitor-bound token, and the media URL takes the
    // video-bound token as `pot`. Mint after the watch-page config so the
    // token is bound to the same visitor data the request sends.
    PoTokenResult? tokens;
    if (_visitorData.isEmpty) {
      notes.add('PO token skipped (no visitor data)');
    } else {
      tokens = await PoTokenService.instance.tokens(
        videoId: videoId,
        visitorData: _visitorData,
      );
      if (tokens == null) {
        final why = PoTokenService.instance.lastError;
        notes.add('PO token: ${why.isEmpty ? 'unavailable' : why}');
      }
    }
    // WEB_REMIX answers with `signatureCipher` formats only (no direct url)
    // and refuses the request unless the client sends the current player
    // `signatureTimestamp`. Ask it first, solve the cipher with the player
    // JS, and validate the rebuilt media URL before handing it to mpv.
    if (config != null) {
      try {
        final remix = await _urlFromPlayerResponse(
          label: 'WEB_REMIX',
          videoId: videoId,
          client: _playerClients.first,
          config: config,
          tokens: tokens,
          notes: notes,
        );
        if (remix != null) return remix;
      } catch (e) {
        notes.add('WEB_REMIX: ${_shortError(e)}');
      }
    } else {
      notes.add('WEB_REMIX skipped (no player config)');
    }
    for (final client in _playerClients.skip(1)) {
      try {
        final url = await _urlFromPlayerResponse(
          label: client.name,
          videoId: videoId,
          client: client,
          config: config,
          tokens: tokens,
          notes: notes,
        );
        if (url != null) return url;
      } catch (e) {
        notes.add('${client.name}: ${_shortError(e)}');
      }
    }
    // Last resort: the extractor used for trailers.
    final clientSets = <List<YoutubeApiClient>>[
      [YoutubeApiClient.androidVr],
      [YoutubeApiClient.androidSdkless],
      [YoutubeApiClient.tv],
      [YoutubeApiClient.ios],
      [YoutubeApiClient.androidMusic],
      [YoutubeApiClient.mweb],
    ];
    for (final clients in clientSets) {
      final yt = YoutubeExplode(jsSolver: YtCipherSolver.shared);
      try {
        final manifest = await yt.videos.streamsClient
            .getManifest(videoId, ytClients: clients)
            .timeout(const Duration(seconds: 12));
        final audio = manifest.audioOnly;
        final String? url = audio.isNotEmpty
            ? audio.withHighestBitrate().url.toString()
            : (manifest.muxed.isNotEmpty
                  ? manifest.muxed.withHighestBitrate().url.toString()
                  : null);
        if (url != null && url.isNotEmpty) {
          final code = await _probeUrl(url);
          if (code == 200 || code == 206) return url;
          notes.add('extractor media HTTP ${code ?? 'no response'}');
        }
      } catch (e) {
        notes.add('extractor: ${_shortError(e)}');
      } finally {
        yt.close();
      }
    }
    lastStreamError = notes.isEmpty
        ? 'Could not get an audio stream for this track.'
        : 'Could not load audio: ${notes.join('; ')}';
    return null;
  }

  /// Fetches one player response, turns its audio formats into playable URLs
  /// (solving the cipher when needed), adds the PO token, and checks that the
  /// media URL answers before returning it.
  Future<String?> _urlFromPlayerResponse({
    required String label,
    required String videoId,
    required _PlayerClient client,
    required ({String js, int signatureTimestamp})? config,
    required PoTokenResult? tokens,
    required List<String> notes,
  }) async {
    final data = await _requestPlayer(
      videoId,
      client,
      poToken: tokens?.playerRequestToken,
      signatureTimestamp: client.name == 'WEB_REMIX'
          ? config?.signatureTimestamp
          : null,
    );
    final status = _asMap(data['playabilityStatus']);
    final state = '${status?['status'] ?? ''}';
    if (state.isNotEmpty && state != 'OK') {
      final reason = '${status?['reason'] ?? ''}'.trim();
      notes.add('$label $state${reason.isEmpty ? '' : ' ($reason)'}');
      return null;
    }
    final formats = _audioFormats(data);
    if (formats.isEmpty) {
      notes.add('$label: no audio formats');
      return null;
    }
    final parsed =
        <
          ({String url, String sigParam, String rawSig, String? n, String mime})
        >[];
    final sigChallenges = <String>{};
    final nChallenges = <String>{};
    for (final f in formats.take(6)) {
      var url = f.url;
      var rawSig = '';
      var sigParam = 'sig';
      if (f.cipher.isNotEmpty) {
        final cipher = Uri.splitQueryString(f.cipher);
        url = cipher['url'] ?? '';
        rawSig = cipher['s'] ?? '';
        sigParam = cipher['sp'] ?? 'sig';
      }
      if (url.isEmpty) continue;
      final n = Uri.tryParse(url)?.queryParameters['n'];
      parsed.add((
        url: url,
        sigParam: sigParam,
        rawSig: rawSig,
        n: n,
        mime: f.mime,
      ));
      if (rawSig.isNotEmpty) sigChallenges.add(rawSig);
      if (n != null && n.isNotEmpty) nChallenges.add(n);
    }
    if (parsed.isEmpty) {
      notes.add('$label: no playable audio format');
      return null;
    }
    Map<String, String?> solved = const {};
    if (sigChallenges.isNotEmpty || nChallenges.isNotEmpty) {
      if (config == null) {
        notes.add('$label: cipher needs the player script');
      } else {
        try {
          solved = await solveYouTubeChallenges(
            config.js,
            nChallenges: nChallenges.toList(),
            sigChallenges: sigChallenges.toList(),
          );
        } catch (e) {
          notes.add('$label cipher: ${_shortError(e)}');
        }
      }
    }
    for (final f in parsed) {
      var out = Uri.tryParse(f.url);
      if (out == null) continue;
      if (f.n != null && f.n!.isNotEmpty) {
        final solvedN = solved[f.n];
        if (solvedN != null && solvedN.isNotEmpty) {
          out = out.replace(
            queryParameters: {...out.queryParameters, 'n': solvedN},
          );
        }
      }
      if (f.rawSig.isNotEmpty) {
        final solvedSig = solved[f.rawSig];
        if (solvedSig == null || solvedSig.isEmpty) continue;
        out = out.replace(
          queryParameters: {...out.queryParameters, f.sigParam: solvedSig},
        );
      }
      final url = _withPot(out.toString(), tokens?.streamingDataToken);
      final code = await _probeUrl(url);
      if (code == 200 || code == 206) return url;
      notes.add(
        '$label ${f.mime.split(';').first} HTTP ${code ?? 'no response'}',
      );
    }
    return null;
  }

  /// Checks that a media URL answers a small range request. Returns the HTTP
  /// status, or null on a network error.
  Future<int?> _probeUrl(String url) async {
    try {
      final res = await _dio.getUri<ResponseBody>(
        Uri.parse(url),
        options: Options(
          headers: {...streamHeaders, 'Range': 'bytes=0-1023'},
          responseType: ResponseType.stream,
          validateStatus: (_) => true,
          sendTimeout: const Duration(seconds: 8),
          receiveTimeout: const Duration(seconds: 8),
        ),
      );
      final body = res.data;
      if (body != null) {
        try {
          await body.stream.listen((_) {}).cancel();
        } catch (_) {
          // Close the probe connection; the status is already known.
        }
      }
      return res.statusCode;
    } catch (_) {
      return null;
    }
  }

  static String _shortError(Object e) {
    final s = '$e'.replaceAll('\n', ' ').trim();
    return s.length <= 120 ? s : '${s.substring(0, 117)}...';
  }

  /// Last fetched player JS, kept in memory for one player version at a
  /// time. It is ~3 MB, so it is never written to disk.
  String? _playerJs;
  String? _playerJsUrl;
  int? _signatureTimestamp;

  /// The current player JS and its `signatureTimestamp`, from the watch
  /// page for [videoId]. The `ias` player file is the one whose solved URLs
  /// are accepted (the `es6_tcl` variant 403s), so swap that segment in.
  Future<({String js, int signatureTimestamp})> _playerConfig(
    String videoId,
  ) async {
    final page = await _dio.get<String>(
      'https://www.youtube.com/watch?v=$videoId&bpctr=9999999999&has_verified=1',
      options: Options(
        headers: {'User-Agent': _userAgent},
        responseType: ResponseType.plain,
        sendTimeout: const Duration(seconds: 10),
        receiveTimeout: const Duration(seconds: 20),
      ),
    );
    final html = page.data ?? '';
    if (html.isEmpty) throw StateError('empty watch page');
    // Keep the visitor id from the music session when there is one, so the
    // PO token minted for it stays valid across tracks.
    final visitor = RegExp(r'"VISITOR_DATA":"([^"]+)"').firstMatch(html);
    if (_visitorData.isEmpty &&
        visitor != null &&
        visitor.group(1)!.isNotEmpty) {
      _visitorData = visitor.group(1)!;
    }
    var jsPath = RegExp(
      r'src="(/s/player/[^"]+\.js)"',
    ).firstMatch(html)?.group(1);
    jsPath ??= RegExp(r'(/s/player/[^"\\ ]+\.js)').firstMatch(html)?.group(1);
    if (jsPath == null || jsPath.isEmpty) {
      throw StateError('player URL not found on watch page');
    }
    final jsUrl = _iasPlayerUrl(jsPath);
    if (_playerJs != null &&
        _playerJsUrl == jsUrl &&
        _signatureTimestamp != null) {
      return (js: _playerJs!, signatureTimestamp: _signatureTimestamp!);
    }
    final jsRes = await _dio.get<String>(
      jsUrl,
      options: Options(
        headers: {'User-Agent': _userAgent},
        responseType: ResponseType.plain,
        sendTimeout: const Duration(seconds: 15),
        receiveTimeout: const Duration(seconds: 30),
      ),
    );
    final js = jsRes.data ?? '';
    if (js.isEmpty) throw StateError('empty player script');
    var sts = _stsFrom(html);
    sts ??= _stsFrom(js);
    if (sts == null) throw StateError('signature timestamp not found');
    _playerJs = js;
    _playerJsUrl = jsUrl;
    _signatureTimestamp = sts;
    return (js: js, signatureTimestamp: sts);
  }

  static String _iasPlayerUrl(String path) {
    if (path.contains('player_ias')) return path;
    final swapped = path.replaceFirstMapped(
      RegExp(r'player_[a-z0-9_]+\.vflset'),
      (_) => 'player_ias.vflset',
    );
    return swapped.startsWith('http')
        ? swapped
        : 'https://www.youtube.com$swapped';
  }

  static int? _stsFrom(String text) {
    final m = RegExp(
      r'signatureTimestamp[^0-9]{1,12}(\d{4,6})',
    ).firstMatch(text);
    return m == null ? null : int.tryParse(m.group(1)!);
  }

  /// Audio (and, if no audio-only exists, muxed) formats from a player
  /// response, best first. Each entry carries either a direct [url] or a
  /// `signatureCipher` to solve.
  static List<({String mime, int score, String url, String cipher})>
  _audioFormats(Map<String, dynamic> data) {
    final out = <({String mime, int score, String url, String cipher})>[];
    final streaming = _asMap(data['streamingData']);
    if (streaming == null) return out;
    for (final key in const ['adaptiveFormats', 'formats']) {
      for (final raw in _asList(streaming[key])) {
        final f = _asMap(raw);
        if (f == null) continue;
        final mime = '${f['mimeType'] ?? ''}';
        final cipher = f['signatureCipher'];
        final url = f['url'];
        final hasCipher = cipher is String && cipher.isNotEmpty;
        final hasUrl = url is String && url.isNotEmpty;
        if (!hasCipher && !hasUrl) continue;
        final isAudio = mime.startsWith('audio/');
        if (!isAudio && key == 'formats' && !mime.contains('mp4')) continue;
        final bitrate = (f['bitrate'] as num?)?.toInt() ?? 0;
        out.add((
          mime: mime,
          score: bitrate + (isAudio ? 100000000 : 0),
          url: hasUrl ? url : '',
          cipher: hasCipher ? cipher : '',
        ));
      }
    }
    out.sort((a, b) => b.score.compareTo(a.score));
    return out;
  }

  /// Appends the video-bound PO token to a media URL (`pot` query).
  static String _withPot(String url, String? poToken) {
    if (poToken == null || poToken.isEmpty) return url;
    final uri = Uri.tryParse(url);
    if (uri == null || uri.queryParameters.containsKey('pot')) return url;
    final hash = url.indexOf('#');
    final base = hash >= 0 ? url.substring(0, hash) : url;
    final frag = hash >= 0 ? url.substring(hash) : '';
    final sep = base.contains('?') ? '&' : '?';
    return '$base${sep}pot=${Uri.encodeQueryComponent(poToken)}$frag';
  }

  Future<Map<String, dynamic>> _requestPlayer(
    String videoId,
    _PlayerClient client, {
    String? poToken,
    int? signatureTimestamp,
  }) async {
    final host = client.musicEndpoint
        ? 'https://music.youtube.com'
        : 'https://www.youtube.com';
    final origin = client.musicEndpoint
        ? 'https://music.youtube.com'
        : 'https://www.youtube.com';
    final res = await _dio.post<Map<String, dynamic>>(
      '$host/youtubei/v1/player',
      queryParameters: const {'prettyPrint': 'false'},
      data: {
        'context': {
          'client': {
            'clientName': client.name,
            'clientVersion': client.version,
            'hl': 'en',
            'gl': _gl,
            ...client.contextExtra,
            if (client.includeUserAgent) 'userAgent': client.userAgent,
            if (_visitorData.isNotEmpty) 'visitorData': _visitorData,
          },
        },
        'videoId': videoId,
        'contentCheckOk': true,
        'racyCheckOk': true,
        if (!client.musicEndpoint) 'videoCheckOk': true,
        if (signatureTimestamp != null)
          'playbackContext': {
            'contentPlaybackContext': {
              'signatureTimestamp': signatureTimestamp,
            },
          },
        if (poToken != null && poToken.isNotEmpty)
          'serviceIntegrityDimensions': {'poToken': poToken},
      },
      options: Options(
        headers: {
          'Content-Type': 'application/json',
          'User-Agent': client.userAgent,
          'X-Goog-Api-Format-Version': '1',
          'X-YouTube-Client-Name': client.nameId,
          'X-YouTube-Client-Version': client.version,
          'Origin': origin,
          'X-Origin': origin,
          'Referer': '$origin/',
          if (_visitorData.isNotEmpty) 'X-Goog-Visitor-Id': _visitorData,
          if (client.musicEndpoint && _cookie.isNotEmpty) ..._authHeaders(),
        },
        sendTimeout: const Duration(seconds: 10),
        receiveTimeout: const Duration(seconds: 15),
      ),
    );
    final data = res.data ?? const <String, dynamic>{};
    _rememberVisitor(data);
    return data;
  }

  static const List<_PlayerClient> _playerClients = [
    _PlayerClient(
      name: 'WEB_REMIX',
      nameId: '67',
      version: '1.20260707.12.00',
      userAgent: _userAgent,
      musicEndpoint: true,
    ),
    _PlayerClient(
      name: 'ANDROID_VR',
      nameId: '28',
      version: '1.65.10',
      userAgent:
          'com.google.android.apps.youtube.vr.oculus/1.65.10 '
          '(Linux; U; Android 12L; eureka-user Build/SQ3A.220605.009.A1) gzip',
      musicEndpoint: true,
      includeUserAgent: true,
      contextExtra: {
        'osName': 'Android',
        'osVersion': '12L',
        'deviceMake': 'Oculus',
        'deviceModel': 'Quest 3',
        'androidSdkVersion': '32',
      },
    ),
    _PlayerClient(
      name: 'ANDROID_VR',
      nameId: '28',
      version: '1.61.48',
      userAgent:
          'com.google.android.apps.youtube.vr.oculus/1.61.48 '
          '(Linux; U; Android 12; en_US; Oculus Quest 3; '
          'Build/SQ3A.220605.009.A1; Cronet/132.0.6808.3)',
      musicEndpoint: true,
      includeUserAgent: true,
      contextExtra: {
        'osName': 'Android',
        'osVersion': '12',
        'deviceMake': 'Oculus',
        'deviceModel': 'Quest 3',
        'androidSdkVersion': '32',
      },
    ),
    _PlayerClient(
      name: 'ANDROID_VR',
      nameId: '28',
      version: '1.43.32',
      userAgent:
          'com.google.android.apps.youtube.vr.oculus/1.43.32 '
          '(Linux; U; Android 12; en_US; Quest 3; '
          'Build/SQ3A.220605.009.A1; Cronet/107.0.5284.2)',
      musicEndpoint: true,
      includeUserAgent: true,
      contextExtra: {
        'osName': 'Android',
        'osVersion': '12',
        'deviceMake': 'Oculus',
        'deviceModel': 'Quest 3',
        'androidSdkVersion': '32',
      },
    ),
    _PlayerClient(
      name: 'VISIONOS',
      nameId: '101',
      version: '1.02',
      userAgent:
          'Mozilla/5.0 (Macintosh; Intel Mac OS X 15_7_3) '
          'AppleWebKit/605.1.15 (KHTML, like Gecko) Version/26.0 '
          'Safari/605.1.15',
      musicEndpoint: true,
      contextExtra: {
        'osName': 'visionOS',
        'osVersion': '26.5.23O471',
        'deviceMake': 'Apple',
        'deviceModel': 'RealityDevice17,1',
      },
    ),
    _PlayerClient(
      name: 'IOS',
      nameId: '5',
      version: '21.26.4',
      userAgent:
          'com.google.ios.youtube/21.26.4 '
          '(iPhone16,2; U; CPU iOS 18_3_2 like Mac OS X;)',
      includeUserAgent: true,
      contextExtra: {
        'osName': 'iPhone',
        'osVersion': '18.3.2.22D82',
        'deviceMake': 'Apple',
        'deviceModel': 'iPhone16,2',
      },
    ),
    _PlayerClient(
      name: 'ANDROID',
      nameId: '3',
      version: '21.26.364',
      userAgent:
          'com.google.android.youtube/21.26.364 (Linux; U; Android 11) gzip',
      includeUserAgent: true,
      contextExtra: {
        'osName': 'Android',
        'osVersion': '11',
        'androidSdkVersion': '30',
      },
    ),
    _PlayerClient(
      name: 'MWEB',
      nameId: '2',
      version: '2.20260708.05.00',
      userAgent:
          'Mozilla/5.0 (iPad; CPU OS 16_7_10 like Mac OS X) '
          'AppleWebKit/605.1.15 (KHTML, like Gecko) Version/16.6 '
          'Mobile/15E148 Safari/604.1,gzip(gfe)',
      includeUserAgent: true,
    ),
  ];

  /// The headers the googlevideo media request needs. The solved URL only
  /// plays with a browser-like request from a YouTube origin, so the player
  /// sends these with the media (mpv `http-header-fields`).
  static const Map<String, String> streamHeaders = {
    'User-Agent': _userAgent,
    'Origin': 'https://music.youtube.com',
    'Referer': 'https://music.youtube.com/',
  };

  /// YouTube Music lyrics for [videoId]: timed lines when the mobile music
  /// client serves them, else the plain lyrics block. Null when the song has
  /// no lyrics or the request fails.
  Future<MusicLyrics?> lyrics(String videoId) async {
    if (videoId.isEmpty) return null;
    String? browseId;
    try {
      final data = await _post('next', {'videoId': videoId});
      for (final raw in _findAll(data, 'tabRenderer')) {
        final tab = _asMap(raw);
        if (tab == null || tab['unselectable'] == true) continue;
        final endpoint = _asMap(tab['endpoint']);
        final browse = _asMap(endpoint?['browseEndpoint']);
        final id = browse?['browseId'];
        if (id is String && id.startsWith('MPLY')) {
          browseId = id;
          break;
        }
      }
    } catch (_) {
      browseId = null;
    }
    if (browseId == null || browseId.isEmpty) return null;

    // Line-timed lyrics: the Android Music client gets cue ranges.
    try {
      final data = await _postAndroidMusic('browse', {'browseId': browseId});
      final model = _asMap(_findAll(data, 'timedLyricsModel').firstOrNull);
      final lyricsData = _asMap(model?['lyricsData']);
      final rawLines = _asList(lyricsData?['timedLyricsData']);
      final lines = <LyricLine>[];
      for (final raw in rawLines) {
        final m = _asMap(raw);
        if (m == null) continue;
        final text = m['lyricLine'];
        if (text is! String || text.isEmpty) continue;
        final cue = _asMap(m['cueRange']);
        final start = int.tryParse('${cue?['startTimeMilliseconds'] ?? ''}');
        lines.add(
          LyricLine(
            time: Duration(milliseconds: start ?? 0),
            text: text,
          ),
        );
      }
      if (lines.isNotEmpty) {
        return MusicLyrics(lines: lines, source: 'YouTube Music', synced: true);
      }
    } catch (_) {
      // Fall back to the plain lyrics block below.
    }

    // Plain lyrics: the Web Remix client returns one text block.
    try {
      final data = await _post('browse', {'browseId': browseId});
      final shelf = _asMap(
        _findAll(data, 'musicDescriptionShelfRenderer').firstOrNull,
      );
      final text = _runsText(shelf?['description']);
      if (text != null && text.trim().isNotEmpty) {
        final lines = <LyricLine>[];
        for (final line in text.split('\n')) {
          if (line.trim().isNotEmpty) {
            lines.add(LyricLine(time: Duration.zero, text: line.trim()));
          }
        }
        if (lines.isNotEmpty) {
          return MusicLyrics(
            lines: lines,
            source: 'YouTube Music',
            synced: false,
          );
        }
      }
    } catch (_) {
      // No lyrics from YouTube Music.
    }
    return null;
  }

  /// A browse/search call as the Android Music client. Only the lyrics page
  /// needs it: it is the client that receives timed lyrics lines.
  Future<Map<String, dynamic>> _postAndroidMusic(
    String endpoint,
    Map<String, dynamic> body,
  ) async {
    const version = '5.34.51';
    const ua =
        'com.google.android.apps.youtube.music/5.34.51 (Linux; U; Android 11) gzip';
    final res = await _dio.post<Map<String, dynamic>>(
      'https://www.youtube.com/youtubei/v1/$endpoint',
      queryParameters: const {'prettyPrint': 'false'},
      data: {
        'context': {
          'client': {
            'clientName': 'ANDROID_MUSIC',
            'clientVersion': version,
            'hl': 'en',
            'gl': _gl,
            'osName': 'Android',
            'osVersion': '11',
            'androidSdkVersion': '30',
            'userAgent': ua,
            if (_visitorData.isNotEmpty) 'visitorData': _visitorData,
          },
        },
        ...body,
      },
      options: Options(
        headers: {
          'Content-Type': 'application/json',
          'User-Agent': ua,
          'X-Goog-Api-Format-Version': '1',
          'X-YouTube-Client-Name': '21',
          'X-YouTube-Client-Version': version,
          'Origin': 'https://www.youtube.com',
          'Referer': 'https://www.youtube.com/',
          if (_visitorData.isNotEmpty) 'X-Goog-Visitor-Id': _visitorData,
        },
        sendTimeout: const Duration(seconds: 10),
        receiveTimeout: const Duration(seconds: 15),
      ),
    );
    final data = res.data ?? const <String, dynamic>{};
    _rememberVisitor(data);
    return data;
  }

  // ── Parsing ──────────────────────────────────────────────────────────────

  List<MusicShelf> _shelves(Map<String, dynamic> data) {
    final out = <MusicShelf>[];

    void addShelf(String title, List<dynamic> contents) {
      final tracks = <MusicTrack>[];
      final collections = <MusicCollection>[];
      for (final item in contents) {
        final m = _asMap(item);
        if (m == null) continue;
        final twoRow = _asMap(m['musicTwoRowItemRenderer']);
        if (twoRow != null) {
          final c = _collection(twoRow);
          if (c != null) collections.add(c);
          continue;
        }
        final responsive = _asMap(m['musicResponsiveListItemRenderer']);
        if (responsive != null) {
          final tr = _track(responsive);
          if (tr != null) {
            tracks.add(tr);
          } else {
            final c = _collectionFromItem(responsive);
            if (c != null) collections.add(c);
          }
        }
      }
      if (tracks.isEmpty && collections.isEmpty) return;
      out.add(
        MusicShelf(
          title: title.trim(),
          tracks: tracks,
          collections: collections,
        ),
      );
    }

    // 1) Carousel shelves (mixed collections and tracks).
    for (final shelf in _findAll(data, 'musicCarouselShelfRenderer')) {
      final mapper = _asMap(shelf);
      if (mapper == null) continue;
      final header = mapper['header'];
      final title =
          _runsText(
            _asMap(header)?['musicCarouselShelfBasicHeaderRenderer']?['title'],
          ) ??
          '';
      addShelf(title, _asList(mapper['contents']));
    }

    // 2) Classic list shelves: musicShelfRenderer inside a section.
    for (final shelf in _findAll(data, 'musicShelfRenderer')) {
      final mapper = _asMap(shelf);
      if (mapper == null) continue;
      final title =
          _runsText(mapper['title']) ??
          _runsText(
            _asMap(
              _asMap(mapper['header'])?['musicShelfHeaderBasicRenderer'],
            )?['title'],
          ) ??
          '';
      addShelf(title, _asList(mapper['contents']));
    }

    // 2b) Playlist shelves: musicPlaylistShelfRenderer wraps track items.
    for (final shelf in _findAll(data, 'musicPlaylistShelfRenderer')) {
      final sm = _asMap(shelf);
      if (sm == null) continue;
      addShelf('', _asList(sm['contents']));
    }

    // 3) Section list: each section's contents may itself be a shelf or a
    //    run of responsive items (common on playlist/album browse pages).
    for (final section in _findAll(data, 'sectionListRenderer')) {
      final sm = _asMap(section);
      if (sm == null) continue;
      for (final item in _asList(sm['contents'])) {
        final m = _asMap(item);
        if (m == null) continue;
        final shelf = _asMap(m['musicShelfRenderer']);
        if (shelf != null) continue; // handled above
        final carousel = _asMap(m['musicCarouselShelfRenderer']);
        if (carousel != null) continue;
        final responsive = _asMap(m['musicResponsiveListItemRenderer']);
        if (responsive != null) {
          addShelf('', [item]);
        }
      }
    }

    // 4) Fallback: stray responsive items not inside any handled shelf.
    //    Group them as one "Songs" shelf so a playlist page still shows.
    if (out.isEmpty) {
      final tracks = <MusicTrack>[];
      for (final item in _findAll(data, 'musicResponsiveListItemRenderer')) {
        final m = _asMap(item);
        if (m == null) continue;
        final tr = _track(m);
        if (tr != null) tracks.add(tr);
      }
      if (tracks.isNotEmpty) {
        out.add(
          MusicShelf(title: 'Songs', tracks: tracks, collections: const []),
        );
      }
      final collections = <MusicCollection>[];
      for (final item in _findAll(data, 'musicTwoRowItemRenderer')) {
        final m = _asMap(item);
        if (m == null) continue;
        final c = _collection(m);
        if (c != null) collections.add(c);
      }
      if (collections.isNotEmpty) {
        out.add(
          MusicShelf(
            title: 'Albums and playlists',
            tracks: const [],
            collections: collections,
          ),
        );
      }
    }
    return out;
  }

  MusicTrack? _track(Map<String, dynamic> item) {
    final columns = _asList(item['flexColumns']);
    if (columns.isEmpty) return null;
    final title = _runsText(
      _asMap(
        columns.first,
      )?['musicResponsiveListItemFlexColumnRenderer']?['text'],
    );
    if (title == null || title.trim().isEmpty) return null;
    final subtitle = columns.length > 1
        ? _runsText(
                _asMap(
                  columns[1],
                )?['musicResponsiveListItemFlexColumnRenderer']?['text'],
              ) ??
              ''
        : '';
    final videoId = _firstString(item, 'videoId');
    if (videoId == null || videoId.isEmpty) return null;

    final parts = subtitle
        .split('•')
        .map((p) => p.trim())
        .where((p) => p.isNotEmpty)
        .toList();
    var artist = '';
    var album = '';
    var duration = Duration.zero;
    for (final part in parts) {
      final d = _parseDuration(part);
      if (d != null) {
        duration = d;
      } else if (part.toLowerCase() == 'song' ||
          part.toLowerCase() == 'video' ||
          part.toLowerCase() == 'episode') {
        continue;
      } else if (artist.isEmpty) {
        artist = part;
      } else if (album.isEmpty) {
        album = part;
      }
    }
    return MusicTrack(
      title: title.trim(),
      videoId: videoId,
      artist: artist,
      album: album,
      duration: duration,
      thumbnail: _thumbnail(item),
    );
  }

  /// Playlist/album card from a search result row (a responsive list item
  /// with a browse endpoint instead of a video id).
  MusicCollection? _collectionFromItem(Map<String, dynamic> item) {
    final columns = _asList(item['flexColumns']);
    if (columns.isEmpty) return null;
    final title = _runsText(
      _asMap(
        columns.first,
      )?['musicResponsiveListItemFlexColumnRenderer']?['text'],
    );
    if (title == null || title.trim().isEmpty) return null;
    final subtitle = columns.length > 1
        ? _runsText(
                _asMap(
                  columns[1],
                )?['musicResponsiveListItemFlexColumnRenderer']?['text'],
              ) ??
              ''
        : '';
    String browseId = '';
    for (final v in _findAll(item, 'browseId')) {
      if (v is String && v.startsWith('VL')) {
        browseId = v;
        break;
      }
    }
    if (browseId.isEmpty) {
      browseId = _firstString(item, 'browseId') ?? '';
    }
    if (browseId.isEmpty) return null;
    final kind = subtitle.split('•').first.trim();
    return MusicCollection(
      browseId: browseId,
      title: title.trim(),
      subtitle: subtitle,
      thumbnail: _thumbnail(item),
      kind: kind,
    );
  }

  MusicCollection? _collection(Map<String, dynamic> item) {
    final titleRuns = _asList(_asMap(item['title'])?['runs']);
    final title = titleRuns
        .map((r) => '${_asMap(r)?['text'] ?? ''}')
        .join()
        .trim();
    if (title.isEmpty) return null;
    final browseId = _firstString(item, 'browseId');
    if (browseId == null || browseId.isEmpty) return null;
    final subtitle =
        _runsText(item['subtitle']) ?? _runsText(item['subtitle2']) ?? '';
    final kind = subtitle.split('•').first.trim();
    return MusicCollection(
      browseId: browseId,
      title: title,
      subtitle: subtitle,
      thumbnail: _thumbnail(item),
      kind: kind,
    );
  }

  static Duration? _parseDuration(String text) {
    final m = RegExp(r'^(\d{1,2}):(\d{2})(?::(\d{2}))?$').firstMatch(text);
    if (m == null) return null;
    final a = int.parse(m.group(1)!);
    final b = int.parse(m.group(2)!);
    final c = m.group(3);
    return c == null
        ? Duration(minutes: a, seconds: b)
        : Duration(hours: a, minutes: b, seconds: int.parse(c));
  }

  static String? _runsText(dynamic node) {
    final map = _asMap(node);
    if (map == null) return null;
    final runs = _asList(map['runs']);
    if (runs.isEmpty) {
      final simple = map['simpleText'];
      return simple is String ? simple : null;
    }
    return runs.map((r) => '${_asMap(r)?['text'] ?? ''}').join();
  }

  static String _thumbnail(dynamic node) {
    final thumbs = _findAll(node, 'thumbnails');
    String best = '';
    var bestWidth = -1;
    for (final list in thumbs) {
      for (final t in _asList(list)) {
        final m = _asMap(t);
        if (m == null) continue;
        final url = '${m['url'] ?? ''}';
        final w = (m['width'] as num?)?.toInt() ?? 0;
        if (url.isNotEmpty && w > bestWidth) {
          best = url;
          bestWidth = w;
        }
      }
    }
    return best;
  }

  static String? _firstString(dynamic node, String key) {
    final found = _findAll(node, key);
    for (final v in found) {
      if (v is String && v.isNotEmpty) return v;
    }
    return null;
  }

  static Map<String, dynamic>? _findFirst(dynamic node, String key) {
    final all = _findAll(node, key);
    return all.isEmpty ? null : _asMap(all.first);
  }

  /// Every value stored under [key], anywhere in the tree.
  static List<dynamic> _findAll(dynamic node, String key) {
    final out = <dynamic>[];
    void walk(dynamic n) {
      if (n is Map) {
        for (final entry in n.entries) {
          if (entry.key == key) out.add(entry.value);
          walk(entry.value);
        }
      } else if (n is List) {
        for (final v in n) {
          walk(v);
        }
      }
    }

    walk(node);
    return out;
  }

  static Map<String, dynamic>? _asMap(dynamic v) {
    if (v is Map<String, dynamic>) return v;
    if (v is Map) return v.cast<String, dynamic>();
    return null;
  }

  static List<dynamic> _asList(dynamic v) => v is List ? v : const [];
}

class _PlayerClient {
  const _PlayerClient({
    required this.name,
    required this.nameId,
    required this.version,
    required this.userAgent,
    this.musicEndpoint = false,
    this.includeUserAgent = false,
    this.contextExtra = const {},
  });

  final String name;
  final String nameId;
  final String version;
  final String userAgent;

  /// True when the player request goes to music.youtube.com, like Huni.app
  /// does for WEB_REMIX, Android VR and visionOS.
  final bool musicEndpoint;
  final bool includeUserAgent;
  final Map<String, Object?> contextExtra;
}
