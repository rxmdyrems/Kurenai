import 'dart:async';

import 'music_prefs.dart';
import 'dart:convert' show utf8;
import 'dart:io';
import 'dart:ui' show PlatformDispatcher;

import 'package:flutter/foundation.dart' show debugPrint;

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
    this.artistId = '',
    this.albumId = '',
    this.releaseDate = '',
    this.year = 0,
    this.trackNumber = 0,
    this.discNumber = 0,
    this.genre = '',
    this.description = '',
  });

  final String title;
  final String videoId;
  final String localPath;
  final String artist;
  final String album;
  final Duration duration;
  final String thumbnail;

  /// YouTube Music artist (channel) browse id, when the source gave one.
  final String artistId;

  /// YouTube Music album browse id (MPRE…), when the source gave one.
  final String albumId;

  /// Release date text (e.g. 2022-05-01) and year.
  final String releaseDate;
  final int year;

  /// Track and disc number inside the album (0 when unknown).
  final int trackNumber;
  final int discNumber;

  /// Genre and description from YouTube Music metadata, when available.
  final String genre;
  final String description;

  bool get isLocal => localPath.isNotEmpty;

  /// Stable identity for liked songs, history, playlists and "now playing".
  String get key => videoId.isNotEmpty ? 'v:$videoId' : 'l:$localPath:$title';

  String get subtitle {
    final parts = [artist, album].where((p) => p.trim().isNotEmpty);
    return parts.join(' • ');
  }

  MusicTrack copyWith({
    String? title,
    String? artist,
    String? album,
    String? thumbnail,
    String? artistId,
    String? albumId,
    String? releaseDate,
    int? year,
    int? trackNumber,
    int? discNumber,
    String? genre,
    String? description,
    Duration? duration,
  }) => MusicTrack(
    title: title ?? this.title,
    videoId: videoId,
    localPath: localPath,
    artist: artist ?? this.artist,
    album: album ?? this.album,
    duration: duration ?? this.duration,
    thumbnail: thumbnail ?? this.thumbnail,
    artistId: artistId ?? this.artistId,
    albumId: albumId ?? this.albumId,
    releaseDate: releaseDate ?? this.releaseDate,
    year: year ?? this.year,
    trackNumber: trackNumber ?? this.trackNumber,
    discNumber: discNumber ?? this.discNumber,
    genre: genre ?? this.genre,
    description: description ?? this.description,
  );

  Map<String, dynamic> toMap() => {
    'title': title,
    'videoId': videoId,
    'localPath': localPath,
    'artist': artist,
    'album': album,
    'durationMs': duration.inMilliseconds,
    'thumbnail': thumbnail,
    if (artistId.isNotEmpty) 'artistId': artistId,
    if (albumId.isNotEmpty) 'albumId': albumId,
    if (releaseDate.isNotEmpty) 'releaseDate': releaseDate,
    if (year > 0) 'year': year,
    if (trackNumber > 0) 'trackNumber': trackNumber,
    if (discNumber > 0) 'discNumber': discNumber,
    if (genre.isNotEmpty) 'genre': genre,
    if (description.isNotEmpty) 'description': description,
  };

  static MusicTrack fromMap(Map m) => MusicTrack(
    title: '${m['title'] ?? ''}',
    videoId: '${m['videoId'] ?? ''}',
    localPath: '${m['localPath'] ?? ''}',
    artist: '${m['artist'] ?? ''}',
    album: '${m['album'] ?? ''}',
    duration: Duration(milliseconds: (m['durationMs'] as num?)?.toInt() ?? 0),
    thumbnail: '${m['thumbnail'] ?? ''}',
    artistId: '${m['artistId'] ?? ''}',
    albumId: '${m['albumId'] ?? ''}',
    releaseDate: '${m['releaseDate'] ?? ''}',
    year: (m['year'] as num?)?.toInt() ?? 0,
    trackNumber: (m['trackNumber'] as num?)?.toInt() ?? 0,
    discNumber: (m['discNumber'] as num?)?.toInt() ?? 0,
    genre: '${m['genre'] ?? ''}',
    description: '${m['description'] ?? ''}',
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
    this.pageType = '',
  });

  final String browseId;
  final String title;
  final String subtitle;
  final String thumbnail;
  final String kind;

  /// InnerTube page type (MUSIC_PAGE_TYPE_ALBUM, _ARTIST, _PLAYLIST…).
  final String pageType;

  bool get isArtist =>
      pageType.contains('ARTIST') ||
      kind.toLowerCase() == 'artist' ||
      browseId.startsWith('UC') ||
      browseId.startsWith('MPAD');

  bool get isAlbum =>
      pageType.contains('ALBUM') ||
      browseId.startsWith('MPRE') ||
      const ['album', 'single', 'ep'].contains(kind.toLowerCase());
}

/// Structured artist page data.
class MusicArtistInfo {
  const MusicArtistInfo({
    required this.browseId,
    required this.name,
    this.thumbnail = '',
    this.description = '',
    this.popular = const [],
    this.albums = const [],
    this.singles = const [],
    this.appearingOn = const [],
    this.related = const [],
    this.shelves = const [],
  });

  final String browseId;
  final String name;
  final String thumbnail;
  final String description;
  final List<MusicTrack> popular;
  final List<MusicCollection> albums;
  final List<MusicCollection> singles;
  final List<MusicCollection> appearingOn;
  final List<MusicCollection> related;
  final List<MusicShelf> shelves;
}

/// Structured album page data.
class MusicAlbumInfo {
  const MusicAlbumInfo({
    required this.browseId,
    required this.title,
    this.artist = '',
    this.artistId = '',
    this.thumbnail = '',
    this.albumType = '',
    this.releaseDate = '',
    this.year = 0,
    this.trackCount = 0,
    this.duration = Duration.zero,
    this.description = '',
    this.tracks = const [],
  });

  final String browseId;
  final String title;
  final String artist;
  final String artistId;
  final String thumbnail;
  final String albumType;
  final String releaseDate;
  final int year;
  final int trackCount;
  final Duration duration;
  final String description;
  final List<MusicTrack> tracks;
}

/// Full song metadata for the song details screen.
class MusicSongInfo {
  const MusicSongInfo({
    required this.videoId,
    required this.title,
    this.artwork = '',
    this.artist = '',
    this.artistId = '',
    this.album = '',
    this.albumId = '',
    this.duration = Duration.zero,
    this.releaseDate = '',
    this.year = 0,
    this.genre = '',
    this.description = '',
    this.source = 'YouTube Music',
    this.channelId = '',
    this.category = '',
    this.viewCount = 0,
    this.trackNumber = 0,
    this.discNumber = 0,
    this.isrc = '',
  });

  final String videoId;
  final String title;
  final String artwork;
  final String artist;
  final String artistId;
  final String album;
  final String albumId;
  final Duration duration;
  final String releaseDate;
  final int year;
  final String genre;
  final String description;
  final String source;
  final String channelId;
  final String category;
  final int viewCount;
  final int trackNumber;
  final int discNumber;
  final String isrc;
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
    setRegion(region);
  }

  final Dio _dio;
  late String _gl;

  /// Active discovery country (ISO 3166-1 alpha-2).
  String get region => _gl;

  /// Changes the discovery country. Null or malformed input falls back to the
  /// device country, then to US.
  void setRegion(String? region) {
    var code = (region ?? '').trim().toUpperCase();
    if (code.length != 2) {
      code =
          (PlatformDispatcher.instance.locale.countryCode ?? '')
              .trim()
              .toUpperCase();
    }
    _gl = code.length == 2 ? code : 'US';
  }

  CancelToken? _resolveCancel;

  /// Cancels any in-flight [resolveAudio] call (used when the user switches
  /// songs or stops playback).
  void cancelResolve() {
    final token = _resolveCancel;
    _resolveCancel = null;
    if (token != null && !token.isCancelled) token.cancel('superseded');
  }

  static const String _host = 'https://music.youtube.com/youtubei/v1';
  static const String _clientVersion = '1.20260707.12.00';
  static const String _clientId = '67';

  /// Connection timeout shared by every request on this client. Without it a
  /// dead DNS lookup can block a request longer than its read timeout.
  static const Duration _connectTimeout = Duration(seconds: 6);

  /// Upper bound for one [resolveAudio] call across all fallback stages.
  static const Duration _resolveBudget = Duration(seconds: 45);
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
        connectTimeout: _connectTimeout,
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
    final country = MusicPrefs.countryName(_gl);
    final charts = await _searchCollections('Trending 20 $country', limit: 5);
    for (final c in charts) {
      try {
        final page = await browse(c.browseId);
        if (page.tracks.isNotEmpty) {
          return MusicShelf(
            title: 'Trending in $country',
            tracks: page.tracks.take(20).toList(),
          );
        }
      } catch (_) {
        // Try the next chart playlist.
      }
    }
    var tracks = await _safeTracks('trending songs $country', limit: 12);
    if (tracks.isEmpty) tracks = await _safeTracks('trending songs', limit: 12);
    if (tracks.isEmpty) return null;
    return MusicShelf(title: 'Trending in $country', tracks: tracks);
  }

  Future<List<MusicShelf>> home() async {
    // YouTube Music's home sends mostly playlists. The song rows (Trending,
    // Remixes) come from YouTube Music search and charts, the same way
    // Huni.app builds its music home. All requests start together so a slow
    // row never holds back the page.
    final homeFuture = _safeHomeShelves();
    final country = MusicPrefs.countryName(_gl);
    final trendingFuture = _safeShelf(_trendingShelf);
    final localFuture = _safeShelf(
      () => _trackShelf('Popular in $country', '$country top songs', limit: 12),
    );
    final remixFuture = _safeShelf(
      () => _trackShelf('Remixes', 'remix', limit: 12),
    );
    final playlistsFuture = _safeShelf(
      () => _playlistShelf('Playlists', 'Top hits', limit: 12),
    );

    final shelves = <MusicShelf>[];
    final trending = await trendingFuture;
    if (trending != null) shelves.add(trending);
    final local = await localFuture;
    if (local != null) shelves.add(local);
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

  /// Dedicated artist page. [browseId] is the artist's channel browse id
  /// (UC…). Popular songs, albums, singles/EPs, appearing-on releases and
  /// related artists come from their real browse ids wherever YouTube Music
  /// sends them.
  Future<MusicArtistInfo> artistInfo(
    String browseId, {
    String fallbackName = '',
  }) async {
    final data = await _post('browse', {'browseId': browseId});
    final header =
        _findFirst(data, 'musicImmersiveHeaderRenderer') ??
        _findFirst(data, 'musicVisualHeaderRenderer') ??
        _findFirst(data, 'musicResponsiveHeaderRenderer') ??
        _findFirst(data, 'musicDetailHeaderRenderer');
    var name = _runsText(header?['title']) ?? '';
    if (name.isEmpty) {
      name = _runsText(_asMap(header?['header'])?['title']) ?? fallbackName;
    }
    var description = _runsText(header?['description']);
    description ??= _runsText(
      _findFirst(data, 'musicDescriptionShelfRenderer')?['description'],
    );
    final shelves = _shelves(data);
    final popular = <MusicTrack>[];
    final albums = <MusicCollection>[];
    final singles = <MusicCollection>[];
    final appearing = <MusicCollection>[];
    final related = <MusicCollection>[];
    final seenTracks = <String>{};
    final seenCollections = <String>{};

    void addTracks(Iterable<MusicTrack> list) {
      for (final t in list) {
        if (seenTracks.add(t.key)) popular.add(t);
      }
    }

    void addCollections(
      Iterable<MusicCollection> list,
      List<MusicCollection> target,
    ) {
      for (final c in list) {
        if (seenCollections.add('${c.browseId}:${c.title}')) target.add(c);
      }
    }

    for (final s in shelves) {
      final lower = s.title.toLowerCase();
      if (s.tracks.isNotEmpty) {
        if (lower.contains('appear') ||
            lower.contains('featur') ||
            lower.contains('collab')) {
          // Not a song list we can label confidently; skip to collections.
        } else {
          addTracks(s.tracks);
        }
      }
      if (s.collections.isEmpty) continue;
      if (lower.contains('single') || lower.contains('ep')) {
        addCollections(s.collections, singles);
      } else if (lower.contains('appear') || lower.contains('featur')) {
        addCollections(s.collections, appearing);
      } else if (lower.contains('related') || lower.contains('similar') || lower.contains('fans')) {
        addCollections(s.collections, related);
      } else if (lower.contains('album')) {
        addCollections(s.collections, albums);
      } else {
        for (final c in s.collections) {
          if (c.isArtist) {
            addCollections([c], related);
          } else if (c.isAlbum) {
            if (c.kind.toLowerCase() == 'single' ||
                c.kind.toLowerCase() == 'ep' ||
                c.title.toLowerCase().contains('single')) {
              addCollections([c], singles);
            } else {
              addCollections([c], albums);
            }
          } else {
            addCollections([c], appearing);
          }
        }
      }
    }
    // Fallback: any stray song rows on the page belong to popular songs.
    if (popular.isEmpty) {
      final list = <MusicTrack>[];
      for (final raw in _findAll(data, 'musicResponsiveListItemRenderer')) {
        final m = _asMap(raw);
        if (m == null) continue;
        final t = _track(m);
        if (t != null) list.add(t);
      }
      addTracks(list);
    }
    return MusicArtistInfo(
      browseId: browseId,
      name: name.isEmpty ? fallbackName : name,
      thumbnail: _thumbnail(header ?? data),
      description: description ?? '',
      popular: popular,
      albums: albums,
      singles: singles,
      appearingOn: appearing,
      related: related,
      shelves: shelves,
    );
  }

  /// Dedicated album (or single / EP) page from its browse id (MPRE…).
  Future<MusicAlbumInfo> albumInfo(String browseId, {String fallbackTitle = ''}) async {
    final data = await _post('browse', {'browseId': browseId});
    final header =
        _findFirst(data, 'musicResponsiveHeaderRenderer') ??
        _findFirst(data, 'musicDetailHeaderRenderer') ??
        _findFirst(data, 'musicEditablePlaylistDetailHeaderRenderer');
    final title = _runsText(header?['title']) ?? fallbackTitle;
    final subtitle = _runsText(header?['subtitle']) ?? '';
    final subtitleParts = subtitle
        .split('•')
        .map((p) => p.trim())
        .where((p) => p.isNotEmpty)
        .toList();
    var albumType = '';
    var year = 0;
    for (final part in subtitleParts) {
      if (RegExp(r'^(19|20)\d{2}$').hasMatch(part)) {
        year = int.tryParse(part) ?? year;
      } else if (albumType.isEmpty && part.toLowerCase() != 'song') {
        albumType = part;
      }
    }
    var artist = _runsText(header?['straplineTextOne']) ?? '';
    if (artist.isEmpty && subtitleParts.isNotEmpty && year == 0) {
      artist = subtitleParts.first;
    }
    var artistId = '';
    for (final raw in _findAll(header?['straplineTextOne'], 'browseEndpoint')) {
      final be = _asMap(raw);
      final id = '${be?['browseId'] ?? ''}';
      if (id.isNotEmpty) {
        artistId = id;
        break;
      }
    }
    if (artist.isEmpty) {
      for (final raw in _findAll(header, 'browseEndpoint')) {
        final be = _asMap(raw);
        final id = '${be?['browseId'] ?? ''}';
        if (id.startsWith('UC')) {
          artistId = id;
          break;
        }
      }
    }
    var description = _runsText(
      _findFirst(data, 'musicDescriptionShelfRenderer')?['description'],
    );
    description ??= '';
    final tracks = <MusicTrack>[];
    final seen = <String>{};
    for (final raw in _findAll(data, 'musicResponsiveListItemRenderer')) {
      final m = _asMap(raw);
      if (m == null) continue;
      final t = _track(m);
      if (t == null || !seen.add(t.key)) continue;
      final numText = _runsText(m['index']);
      final trackNo = int.tryParse((numText ?? '').trim()) ?? 0;
      tracks.add(
        t.copyWith(
          album: title.isNotEmpty ? title : t.album,
          albumId: browseId,
          artist: t.artist.isNotEmpty ? t.artist : artist,
          artistId: t.artistId.isNotEmpty ? t.artistId : artistId,
          year: t.year > 0 ? t.year : year,
          trackNumber: t.trackNumber > 0 ? t.trackNumber : trackNo,
          thumbnail: t.thumbnail.isNotEmpty
              ? t.thumbnail
              : _thumbnail(header),
        ),
      );
    }
    var total = Duration.zero;
    for (final t in tracks) {
      total += t.duration;
    }
    final second = _runsText(header?['secondSubtitle']) ?? '';
    var trackCount = tracks.length;
    final countMatch = RegExp(r'(\d+)\s+song').firstMatch(second);
    if (countMatch != null) {
      trackCount = int.tryParse(countMatch.group(1)!) ?? trackCount;
    }
    return MusicAlbumInfo(
      browseId: browseId,
      title: title,
      artist: artist,
      artistId: artistId,
      thumbnail: _thumbnail(header ?? data),
      albumType: albumType.isEmpty ? 'Album' : albumType,
      releaseDate: year > 0 ? '$year' : '',
      year: year,
      trackCount: trackCount,
      duration: total,
      description: description,
      tracks: tracks,
    );
  }

  /// Full metadata for one song. Uses the WEB_REMIX player response for
  /// description, channel, category and view count, then enriches album /
  /// artist identifiers from search when the player response has none.
  Future<MusicSongInfo?> songInfo(
    String videoId, {
    String fallbackTitle = '',
    String fallbackArtist = '',
  }) async {
    if (videoId.isEmpty) return null;
    Map<String, dynamic> data = const {};
    try {
      data = await _requestPlayer(videoId, _playerClients.first);
    } catch (_) {
      data = const {};
    }
    final details = _asMap(data['videoDetails']) ?? const <String, dynamic>{};
    final mf =
        _asMap(_asMap(data['microformat'])?['playerMicroformatRenderer']) ??
        const <String, dynamic>{};
    final title = '${details['title'] ?? mf['title'] ?? fallbackTitle}';
    final author = '${details['author'] ?? mf['ownerChannelName'] ?? fallbackArtist}';
    final channelId = '${details['channelId'] ?? mf['externalChannelId'] ?? ''}';
    final length = int.tryParse('${details['lengthSeconds'] ?? ''}') ?? 0;
    final keywords = details['keywords'];
    final genre = keywords is List && keywords.isNotEmpty
        ? '${keywords.first}'
        : '';
    final desc = '${details['shortDescription'] ?? ''}'.trim();
    final publishDate = '${mf['publishDate'] ?? mf['uploadDate'] ?? ''}';
    final year = int.tryParse(
      RegExp(r'^(\d{4})').firstMatch(publishDate)?.group(1) ?? '',
    ) ?? 0;
    var thumbnail = _thumbnail(details) ;
    if (thumbnail.isEmpty) thumbnail = _thumbnail(mf);
    // Enrich album / artist ids and album name from a search match.
    var album = '';
    var albumId = '';
    var artistId = channelId.startsWith('UC') ? channelId : '';
    try {
      final res = await search('$title $author'.trim());
      for (final t in res.tracks) {
        if (t.videoId == videoId) {
          if (t.album.isNotEmpty) album = t.album;
          if (t.albumId.isNotEmpty) albumId = t.albumId;
          if (t.artistId.isNotEmpty) artistId = t.artistId;
          if (thumbnail.isEmpty) thumbnail = t.thumbnail;
          break;
        }
      }
    } catch (_) {}
    return MusicSongInfo(
      videoId: videoId,
      title: title,
      artwork: thumbnail,
      artist: author,
      artistId: artistId,
      album: album,
      albumId: albumId,
      duration: Duration(seconds: length),
      releaseDate: publishDate,
      year: year,
      genre: genre,
      description: desc,
      source: 'YouTube Music',
      channelId: channelId,
      category: '${mf['category'] ?? ''}',
      viewCount: int.tryParse('${details['viewCount'] ?? ''}') ?? 0,
    );
  }

  /// Find an artist browse id for [name] through search. Returns the first
  /// artist result whose title matches (case-insensitive), or the first
  /// artist browse id when no exact match exists.
  Future<String?> findArtistId(String name) async {
    final q = name.trim();
    if (q.isEmpty) return null;
    try {
      final data = await _searchRaw(q);
      String? first;
      for (final raw in _findAll(data, 'musicResponsiveListItemRenderer')) {
        final m = _asMap(raw);
        if (m == null) continue;
        final pageType = _firstString(m, 'pageType') ?? '';
        String? id;
        for (final be in _findAll(m, 'browseEndpoint')) {
          final map = _asMap(be);
          final b = '${map?['browseId'] ?? ''}';
          if (b.startsWith('UC') || b.startsWith('MPAD')) {
            id = b;
            break;
          }
        }
        if (id == null) continue;
        if (!pageType.contains('ARTIST') && !id.startsWith('UC') && !id.startsWith('MPAD')) {
          continue;
        }
        final t = _track(m);
        if (t != null) continue; // songs, not artist rows
        first ??= id;
        final col = _collectionFromItem(m);
        final title = col?.title ?? '';
        if (title.toLowerCase() == q.toLowerCase() ||
            title.toLowerCase().contains(q.toLowerCase())) {
          return id;
        }
      }
      return first;
    } catch (_) {
      return null;
    }
  }

  /// Find an album browse id for [album] by [artist] through search.
  Future<String?> findAlbumId(String album, {String artist = ''}) async {
    final q = album.trim();
    if (q.isEmpty) return null;
    try {
      final res = await _searchCollections('$q $artist'.trim(), limit: 12);
      for (final c in res) {
        if (c.browseId.startsWith('MPRE') ||
            c.isAlbum ||
            c.title.toLowerCase().contains(q.toLowerCase())) {
          if (c.title.toLowerCase().contains(q.toLowerCase()) &&
              (c.browseId.startsWith('MPRE') || c.isAlbum)) {
            return c.browseId;
          }
        }
      }
      for (final c in res) {
        if (c.browseId.startsWith('MPRE')) return c.browseId;
      }
    } catch (_) {}
    return null;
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
  Map<String, String> lastStreamHeaders = const {};

  /// Resolves [videoId] to an audio stream and the headers that match it.
  ///
  /// Returns its own result instead of shared fields, so two playback actions
  /// that overlap cannot attach one track's headers to another track's URL.
  Future<({String? url, Map<String, String> headers, String error})>
  resolveAudio(String videoId) async {
    _resolveCancel?.cancel('superseded');
    final cancel = CancelToken();
    _resolveCancel = cancel;
    try {
      return await _resolveAudioBody(videoId, cancel);
    } on DioException catch (e) {
      if (CancelToken.isCancel(e)) {
        return (
          url: null,
          headers: const <String, String>{},
          error: 'Resolve cancelled',
        );
      }
      rethrow;
    } finally {
      if (identical(_resolveCancel, cancel)) _resolveCancel = null;
    }
  }

  Future<({String? url, Map<String, String> headers, String error})>
  _resolveAudioBody(String videoId, CancelToken cancel) async {
    if (videoId.isEmpty) {
      return (
        url: null,
        headers: const <String, String> {},
        error: 'No video ID for this track.',
      );
    }
    ({String? url, Map<String, String> headers, String error}) cancelled() => (
      url: null,
      headers: const <String, String>{},
      error: 'Resolve cancelled',
    );
    final notes = <String>[];
    final sw = Stopwatch()..start();
    void stage(String s) =>
        debugPrint('[music-resolve] $s ms=${sw.elapsedMilliseconds}');
    bool overBudget() => sw.elapsed > _resolveBudget;
    stage('start');
    // 1) WEB_REMIX with the player script solved (sig + n).
    //
    // This is the primary path, for the same reason Metrolist marks
    // ANDROID_VR / VISIONOS / IOS as probe-only: their direct googlevideo
    // URLs answer a tiny probe with 206 but are capped to the first ~1 MB of
    // the file, so sustained playback gets HTTP 403. A WEB_REMIX URL with a
    // solved `n` signature serves every bounded range, mid-file seeks and
    // the full file. A PO token is tried only if the tokenless URL fails.
    ({String js, int signatureTimestamp})? config;
    try {
      config = await _playerConfig(videoId, cancel: cancel);
    } catch (e) {
      if (cancel.isCancelled) return cancelled();
      notes.add('player config: ${_shortError(e)}');
    }
    if (cancel.isCancelled) return cancelled();
    if (_visitorData.isEmpty) {
      try {
        await _post('browse', {
          'browseId': 'FEmusic_home',
        }, timeout: const Duration(seconds: 8));
      } catch (_) {
        // The player requests below still try without a visitor id.
      }
    }
    if (cancel.isCancelled) return cancelled();
    stage('config ${config != null ? 'ok' : 'miss'}');
    if (config != null) {
      try {
        final remix = await _urlFromPlayerResponse(
          label: 'WEB_REMIX',
          videoId: videoId,
          client: _playerClients.first,
          config: config,
          tokens: null,
          notes: notes,
        );
        if (remix != null) {
          stage('web_remix_ok');
          return (url: remix.url, headers: remix.headers, error: '');
        }
        stage('web_remix_miss');
      } catch (e) {
        notes.add('WEB_REMIX: ${_shortError(e)}');
        stage('web_remix_error');
      }
      // Some tracks answer only with a visitor-bound PO token. Mint one in
      // the WebView (BotGuard) and retry WEB_REMIX, then the other clients.
      if (overBudget()) {
        notes.add('resolve budget reached before PO token');
      } else {
        PoTokenResult? tokens;
        if (_visitorData.isNotEmpty) {
          tokens = await PoTokenService.instance.tokens(
            videoId: videoId,
            visitorData: _visitorData,
          );
          if (tokens == null) {
            final why = PoTokenService.instance.lastError;
            notes.add('PO token: ${why.isEmpty ? 'unavailable' : why}');
          }
        } else {
          notes.add('PO token skipped (no visitor data)');
        }
        if (tokens != null) {
          try {
            final remixPot = await _urlFromPlayerResponse(
              label: 'WEB_REMIX+pot',
              videoId: videoId,
              client: _playerClients.first,
              config: config,
              tokens: tokens,
              notes: notes,
            );
            if (remixPot != null) {
              stage('web_remix_pot_ok');
              return (
                url: remixPot.url,
                headers: remixPot.headers,
                error: '',
              );
            }
          } catch (e) {
            notes.add('WEB_REMIX+pot: ${_shortError(e)}');
          }
          stage('web_remix_pot_miss');
        }
      }
    } else {
      notes.add('WEB_REMIX skipped (no player config)');
    }
    // 2) Direct clients. Accepted only when the URL passes the sustained
    // range check (a probe beyond the first megabyte), so a capped
    // probe-only URL is never handed to the player. Stop when the total
    // resolve budget is used up instead of walking every client.
    for (final client in _playerClients.skip(1)) {
      if (cancel.isCancelled) return cancelled();
      if (overBudget()) {
        notes.add('resolve budget reached before ${client.name}');
        break;
      }
      stage('client_${client.name}_try');
      try {
        final url = await _urlFromPlayerResponse(
          label: client.name,
          videoId: videoId,
          client: client,
          config: config,
          tokens: null,
          notes: notes,
        );
        if (url != null) {
          stage('client_${client.name}_ok');
          return (url: url.url, headers: url.headers, error: '');
        }
      } catch (e) {
        notes.add('${client.name}: ${_shortError(e)}');
      }
      stage('client_${client.name}_miss');
    }
    // 3) Last resort: the extractor used for trailers.
    final clientSets = <List<YoutubeApiClient>>[
      [YoutubeApiClient.androidVr],
      [YoutubeApiClient.androidSdkless],
      [YoutubeApiClient.tv],
      [YoutubeApiClient.ios],
      [YoutubeApiClient.androidMusic],
      [YoutubeApiClient.mweb],
    ];
    for (final clients in clientSets) {
      if (cancel.isCancelled) return cancelled();
      if (overBudget()) {
        notes.add('resolve budget reached before extractor');
        break;
      }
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
          if (code == 200 || code == 206) {
            stage('extractor_ok');
            return (url: url, headers: const <String, String> {}, error: '');
          }
          notes.add('extractor media HTTP ${code ?? 'no response'}');
        }
      } catch (e) {
        notes.add('extractor: ${_shortError(e)}');
      } finally {
        yt.close();
      }
    }
    stage('failed');
    return (
      url: null,
      headers: const <String, String> {},
      error: notes.isEmpty
          ? 'Could not get an audio stream for this track.'
          : 'Could not load audio: ${notes.join('; ')}',
    );
  }

  /// Resolves [videoId] to a direct audio stream URL. These URLs are
  /// short-lived, so resolve fresh for every play — never store them.
  /// The result is also stored in [lastStreamError] / [lastStreamHeaders]
  /// for callers that only need one request at a time.
  Future<String?> audioUrl(String videoId) async {
    final result = await resolveAudio(videoId);
    lastStreamError = result.url == null ? result.error : '';
    lastStreamHeaders = result.url == null ? const {} : result.headers;
    return result.url;
  }

  /// Fetches one player response, turns its audio formats into playable URLs
  /// (solving the cipher when needed), adds the PO token, and checks that the
  /// media URL answers before returning it.
  Future<({String url, Map<String, String> headers})?> _urlFromPlayerResponse({
    required String label,
    required String videoId,
    required _PlayerClient client,
    required ({String js, int signatureTimestamp})? config,
    required PoTokenResult? tokens,
    required List<String> notes,
  }) async {
    final headers = _streamHeadersFor(client.name, client.userAgent);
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
      debugPrint('[music-resolve] $label playability=$state');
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
      final probeSw = Stopwatch()..start();
      final code = await _checkStream(url, headers);
      debugPrint(
        '[music-resolve] $label probe code=$code ms=${probeSw.elapsedMilliseconds}',
      );
      if (code == 200 || code == 206) {
        return (url: url, headers: headers);
      }
      notes.add(
        code == -1
            ? '$label ${f.mime.split(';').first} range capped (HTTP 403 beyond 1 MB)'
            : '$label ${f.mime.split(';').first} HTTP ${code ?? 'no response'}',
      );
    }
    return null;
  }

  /// Checks a media URL the way the player will use it: a small range at the
  /// start AND (when the file is bigger than 1.1 MB) a range past 1,000,000
  /// bytes. googlevideo streams without a valid `n`/token answer the first
  /// probe with 206 and everything past ~1 MB with 403; this rejects those.
  /// Returns the HTTP status, or -1 when only the first probe passed.
  Future<int?> _checkStream(
    String url,
    Map<String, String> headers,
  ) async {
    final first = await _probeUrl(url, headers: headers, range: 'bytes=0-1023');
    if (first != 200 && first != 206) return first;
    final clen = int.tryParse(
      Uri.tryParse(url)?.queryParameters['clen'] ?? '',
    );
    if (clen != null && clen > 1100000) {
      const offset = 1000000;
      final mid = await _probeUrl(
        url,
        headers: headers,
        range: 'bytes=$offset-${offset + 1023}',
      );
      if (mid != 200 && mid != 206) return -1;
    }
    return first;
  }

  /// Checks that a media URL answers a small range request. Returns the HTTP
  /// status, or null on a network error.
  Future<int?> _probeUrl(
    String url, {
    Map<String, String> headers = const {},
    String range = 'bytes=0-1023',
  }) async {
    final host = Uri.tryParse(url)?.host ?? '?';
    try {
      final res = await _dio.getUri<ResponseBody>(
        Uri.parse(url),
        cancelToken: _resolveCancel,
        options: Options(
          headers: {...headers, 'Range': range},
          responseType: ResponseType.stream,
          validateStatus: (_) => true,
          connectTimeout: _connectTimeout,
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
    } catch (e) {
      // Do not report a DNS or connection failure as a bad HTTP response.
      _logNetFailure('probe', host, e);
      return null;
    }
  }

  /// Logs the stage, host, exception type and recovery hint for a failed
  /// request. URLs are stripped so stream signatures never reach the log.
  void _logNetFailure(String stage, String host, Object e) {
    String kind;
    if (e is DioException) {
      kind = 'DioException.${e.type.name}';
      if (e.error != null) kind += '/${e.error.runtimeType}';
    } else {
      kind = e.runtimeType.toString();
    }
    debugPrint(
      '[music-net] stage=$stage host=$host type=$kind msg=${_safeNetError(e)}',
    );
    final lower = '$e'.toLowerCase();
    if (lower.contains('failed host lookup') ||
        lower.contains('nodename') ||
        lower.contains('no address associated')) {
      unawaited(_diagnoseDns(host));
    }
  }

  /// Independent DNS check after a lookup failure: separates a device DNS
  /// problem from an endpoint or HTTP client problem.
  Future<void> _diagnoseDns(String host) async {
    final sw = Stopwatch()..start();
    try {
      final addrs = await InternetAddress.lookup(
        host,
      ).timeout(const Duration(seconds: 4));
      final v4 = addrs.where((a) => a.type == InternetAddressType.IPv4).length;
      debugPrint(
        '[music-net] dns host=$host ok=${addrs.isNotEmpty} '
        'v4=$v4 total=${addrs.length} ms=${sw.elapsedMilliseconds}',
      );
    } catch (e) {
      debugPrint(
        '[music-net] dns host=$host ok=false type=${e.runtimeType} '
        'ms=${sw.elapsedMilliseconds} msg=${_safeNetError(e)}',
      );
    }
  }

  static String _stripUrls(String s) =>
      s.replaceAll(RegExp(r'https?://[^\s]+'), '<url>');

  static String _safeNetError(Object e) {
    if (e is DioException) {
      String message = e.message ?? '';
      final inner = e.error;
      if (inner != null) {
        message = '$message (${inner.runtimeType}: $inner)';
      }
      return _shortError(_stripUrls(message));
    }
    return _shortError(_stripUrls('$e'));
  }

  static String _shortError(Object e) {
    final s = _stripUrls('$e').replaceAll('\n', ' ').trim();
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
    String videoId, {
    CancelToken? cancel,
  }) async {
    late final Response<String> page;
    try {
      page = await _dio.get<String>(
        'https://www.youtube.com/watch?v=$videoId&bpctr=9999999999&has_verified=1',
        cancelToken: cancel,
        options: Options(
          headers: {'User-Agent': _userAgent},
          responseType: ResponseType.plain,
          connectTimeout: _connectTimeout,
          sendTimeout: const Duration(seconds: 10),
          receiveTimeout: const Duration(seconds: 20),
        ),
      );
    } catch (e) {
      _logNetFailure('watch_page', 'www.youtube.com', e);
      rethrow;
    }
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
    late final Response<String> jsRes;
    try {
      jsRes = await _dio.get<String>(
        jsUrl,
        cancelToken: cancel,
        options: Options(
          headers: {'User-Agent': _userAgent},
          responseType: ResponseType.plain,
          connectTimeout: _connectTimeout,
          sendTimeout: const Duration(seconds: 15),
          receiveTimeout: const Duration(seconds: 30),
        ),
      );
    } catch (e) {
      _logNetFailure('player_js', 'www.youtube.com', e);
      rethrow;
    }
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
    late final Response<Map<String, dynamic>> res;
    try {
      res = await _dio.post<Map<String, dynamic>>(
      '$host/youtubei/v1/player',
      cancelToken: _resolveCancel,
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
        connectTimeout: _connectTimeout,
        sendTimeout: const Duration(seconds: 10),
        receiveTimeout: const Duration(seconds: 15),
      ),
      );
    } catch (e) {
      _logNetFailure('player_${client.name}', host, e);
      rethrow;
    }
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
  /// Headers are resolved per stream by [audioUrl] and exposed via
  /// [lastStreamHeaders]. ANDROID_VR streams need no custom headers, matching
  /// Metrolist's InnerTubeX buildHeaders.
  static const Map<String, String> streamHeaders = {};

  /// Headers for a resolved stream, following Metrolist's InnerTubeX
  /// buildHeaders. ANDROID_VR / VISIONOS / TVHTML5_SIMPLY use none.
  static Map<String, String> _streamHeadersFor(String clientName, String userAgent) {
    if (clientName == 'ANDROID_VR' ||
        clientName == 'VISIONOS' ||
        clientName == 'TVHTML5_SIMPLY') {
      return const {};
    }
    final headers = <String, String>{
      'User-Agent': userAgent,
      'Accept': '*/*',
      'Accept-Language': 'en-US,en;q=0.9',
    };
    if (clientName == 'WEB_REMIX') {
      headers['Referer'] = 'https://music.youtube.com/';
      headers['Origin'] = 'https://music.youtube.com';
    } else if (clientName == 'MWEB') {
      headers['Referer'] = 'https://m.youtube.com/';
      headers['Origin'] = 'https://m.youtube.com';
    } else if (clientName == 'WEB_CREATOR') {
      headers['Referer'] = 'https://studio.youtube.com/';
      headers['Origin'] = 'https://studio.youtube.com';
    } else {
      headers['Referer'] = 'https://www.youtube.com/';
      headers['Origin'] = 'https://www.youtube.com';
    }
    return headers;
  }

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
    var year = 0;
    for (final part in parts) {
      final d = _parseDuration(part);
      if (d != null) {
        duration = d;
      } else if (RegExp(r'^(19|20)\d{2}$').hasMatch(part)) {
        year = int.tryParse(part) ?? year;
      } else if (RegExp(r'^(19|20)\d{2}-\d{2}-\d{2}$').hasMatch(part)) {
        year = int.tryParse(part.substring(0, 4)) ?? year;
      } else if (part.toLowerCase() == 'song' ||
          part.toLowerCase() == 'video' ||
          part.toLowerCase() == 'episode' ||
          part.toLowerCase() == 'album') {
        continue;
      } else if (artist.isEmpty) {
        artist = part;
      } else if (album.isEmpty) {
        album = part;
      }
    }
    var artistId = '';
    var albumId = '';
    for (final raw in _findAll(item, 'browseEndpoint')) {
      final be = _asMap(raw);
      if (be == null) continue;
      final id = '${be['browseId'] ?? ''}';
      final pt = '${be['pageType'] ?? ''}';
      if (id.isEmpty) continue;
      if (artistId.isEmpty &&
          (pt == 'MUSIC_PAGE_TYPE_ARTIST' ||
              id.startsWith('UC') ||
              id.startsWith('MPAD'))) {
        artistId = id;
      }
      if (albumId.isEmpty &&
          (pt == 'MUSIC_PAGE_TYPE_ALBUM' || id.startsWith('MPRE'))) {
        albumId = id;
      }
    }
    // Some rows carry the two browse ids in flex-column runs without
    // pageType; fall back to the first UC id and first MPRE id in the tree.
    if (artistId.isEmpty) {
      for (final raw in _findAll(item, 'browseId')) {
        if (raw is String && raw.startsWith('UC')) {
          artistId = raw;
          break;
        }
      }
    }
    if (albumId.isEmpty) {
      for (final raw in _findAll(item, 'browseId')) {
        if (raw is String && raw.startsWith('MPRE')) {
          albumId = raw;
          break;
        }
      }
    }
    final trackNo = int.tryParse((_runsText(item['index']) ?? '').trim()) ?? 0;
    return MusicTrack(
      title: title.trim(),
      videoId: videoId,
      artist: artist,
      album: album,
      duration: duration,
      thumbnail: _thumbnail(item),
      artistId: artistId,
      albumId: albumId,
      year: year,
      trackNumber: trackNo,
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
    final pageType = _firstString(item, 'pageType') ?? '';
    return MusicCollection(
      browseId: browseId,
      title: title.trim(),
      subtitle: subtitle,
      thumbnail: _thumbnail(item),
      kind: kind,
      pageType: pageType,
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
    final pageType =
        _firstString(_findFirst(item, 'navigationEndpoint'), 'pageType') ??
        _firstString(item, 'pageType') ??
        '';
    return MusicCollection(
      browseId: browseId,
      title: title,
      subtitle: subtitle,
      thumbnail: _thumbnail(item),
      kind: kind,
      pageType: pageType,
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
