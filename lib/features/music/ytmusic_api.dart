import 'dart:convert';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:pointycastle/export.dart';
import 'package:youtube_explode_dart/youtube_explode_dart.dart';

/// One playable song. [videoId] is a YouTube video id; [localPath] is set
/// instead when the track came from a file on the device.
class MusicTrack {
  const MusicTrack({
    required this.title,
    this.videoId = '',
    this.saavnId = '',
    this.localPath = '',
    this.artist = '',
    this.album = '',
    this.duration = Duration.zero,
    this.thumbnail = '',
  });

  final String title;
  final String videoId;

  /// JioSaavn song id, when the track came from the JioSaavn source.
  final String saavnId;
  final String localPath;
  final String artist;
  final String album;
  final Duration duration;
  final String thumbnail;

  bool get isLocal => localPath.isNotEmpty;

  /// Stable identity for liked songs, history, playlists and "now playing".
  String get key => videoId.isNotEmpty
      ? 'v:$videoId'
      : saavnId.isNotEmpty
      ? 's:$saavnId'
      : 'l:$localPath:$title';

  String get subtitle {
    final parts = [artist, album].where((p) => p.trim().isNotEmpty);
    return parts.join(' • ');
  }

  Map<String, dynamic> toMap() => {
    'title': title,
    'videoId': videoId,
    'saavnId': saavnId,
    'localPath': localPath,
    'artist': artist,
    'album': album,
    'durationMs': duration.inMilliseconds,
    'thumbnail': thumbnail,
  };

  static MusicTrack fromMap(Map m) => MusicTrack(
    title: '${m['title'] ?? ''}',
    videoId: '${m['videoId'] ?? ''}',
    saavnId: '${m['saavnId'] ?? ''}',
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
  const MusicSearchResult({this.tracks = const [], this.collections = const []});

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

/// A small YouTube Music (InnerTube WEB_REMIX) client: search, home shelves,
/// album/playlist/artist pages, and audio stream resolution.
///
/// The public web key and client version are the same ones the YouTube Music
/// web player itself sends; no account or API key of the user's own is needed.
class YtMusicApi {
  YtMusicApi({Dio? dio}) : _dio = dio ?? Dio();

  final Dio _dio;

  static const String _host = 'https://music.youtube.com/youtubei/v1';
  static const String _key = 'AIzaSyAO_FJ2SlqU8Q4STEHLGCilw_Y9_11qcW8';
  static const String _clientVersion = '1.20241201.01.00';
  static const String _saavnApi = 'https://www.jiosaavn.com/api.php';
  static const List<String> _saavnHosts = [
    'https://jiosaavn-api-privatecvc2.vercel.app',
    'https://saavn.dev/api',
  ];
  static const String _userAgent =
      'Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 '
      '(KHTML, like Gecko) Chrome/120.0 Safari/537.36';

  Map<String, dynamic> get _context => {
    'context': {
      'client': {
        'clientName': 'WEB_REMIX',
        'clientVersion': _clientVersion,
        'hl': 'en',
        'gl': 'US',
      },
    },
  };

  Future<Map<String, dynamic>> _post(
    String endpoint,
    Map<String, dynamic> body,
  ) async {
    final res = await _dio.post<Map<String, dynamic>>(
      '$_host/$endpoint',
      queryParameters: {'prettyPrint': 'false', 'key': _key},
      data: {..._context, ...body},
      options: Options(
        headers: {
          'Content-Type': 'application/json',
          'User-Agent': _userAgent,
          'Origin': 'https://music.youtube.com',
        },
        sendTimeout: const Duration(seconds: 12),
        receiveTimeout: const Duration(seconds: 20),
      ),
    );
    return res.data ?? const {};
  }

  Future<MusicSearchResult> search(String query) async {
    final tracks = <MusicTrack>[];
    final collections = <MusicCollection>[];
    Map<String, dynamic> data = const {};
    try {
      data = await _post('search', {'query': query});
    } catch (_) {
      // YouTube Music failed: JioSaavn results below still fill the page.
    }
    for (final item in _findAll(data, 'musicResponsiveListItemRenderer')) {
      final track = _track(item);
      if (track != null) tracks.add(track);
    }
    for (final item in _findAll(data, 'musicTwoRowItemRenderer')) {
      final c = _collection(item);
      if (c != null) collections.add(c);
    }
    if (tracks.isEmpty) {
      tracks.addAll(await _saavnSearchTracks(query));
    }
    return MusicSearchResult(tracks: tracks, collections: collections);
  }

  /// Song search used by the genre filter chips on the Music home.
  Future<List<MusicTrack>> genreTracks(String genre) async {
    final q = genre.trim();
    if (q.isEmpty) return const [];
    var tracks = await _saavnSearchTracks(q, limit: 20);
    if (tracks.isEmpty) tracks = await _saavnSearchTracks('$q songs', limit: 20);
    if (tracks.isNotEmpty) return tracks;
    try {
      return (await search(q)).tracks;
    } catch (_) {
      return const [];
    }
  }

  Future<List<MusicShelf>> home() async {
    // JioSaavn fills the top rows (Trending, Remixes, Playlists) while the
    // YouTube Music home loads, so the page always opens with playable songs
    // even when YouTube Music sends only playlists (or fails).
    final ytFuture = _post('browse', {'browseId': 'FEmusic_home'})
        .timeout(const Duration(seconds: 8))
        .then<List<MusicShelf>>(_shelves)
        .catchError((_) => <MusicShelf>[]);
    final trendingFuture = _saavnTrendingShelf();
    final remixFuture = _saavnSearchShelf('Remixes', 'remix');
    final playlistsFuture = _saavnPlaylistsShelf();

    final shelves = <MusicShelf>[];
    final trending = await trendingFuture;
    if (trending != null) shelves.add(trending);
    final remixes = await remixFuture;
    if (remixes != null) shelves.add(remixes);
    final playlists = await playlistsFuture;
    if (playlists != null) shelves.add(playlists);
    shelves.addAll(await ytFuture);

    if (!shelves.any((s) => s.tracks.isNotEmpty)) {
      // Home sometimes sends playlists only. Add a songs shelf from Charts so
      // the page always has music that can be played right away.
      try {
        final charts = await _post('browse', {'browseId': 'FEmusic_charts'});
        shelves.addAll(_shelves(charts).where((s) => s.tracks.isNotEmpty));
      } catch (_) {}
    }
    if (!shelves.any((s) => s.tracks.isNotEmpty)) {
      // Still no songs: add a plain song search row, so Home always has
      // playable songs even when the playlist shelves fail to send tracks.
      try {
        final res = await search('Top hits');
        if (res.tracks.isNotEmpty) {
          shelves.add(MusicShelf(title: 'Top songs', tracks: res.tracks));
        }
      } catch (_) {}
    }
    return shelves;
  }

  Future<MusicBrowseResult> browse(String browseId) async {
    if (browseId.startsWith('saavn:playlist:')) {
      return _saavnBrowse(browseId.substring('saavn:playlist:'.length));
    }
    final data = await _post('browse', {'browseId': browseId});
    final header = _findFirst(data, 'musicResponsiveHeaderRenderer') ??
        _findFirst(data, 'musicDetailHeaderRenderer') ??
        _findFirst(data, 'musicImmersiveHeaderRenderer') ??
        _findFirst(data, 'musicEditablePlaylistDetailHeaderRenderer');
    final tracks = <MusicTrack>[];
    for (final item in _findAll(data, 'musicResponsiveListItemRenderer')) {
      final track = _track(item);
      if (track != null) tracks.add(track);
    }
    return MusicBrowseResult(
      title: _runsText(header?['title']) ?? '',
      subtitle: _runsText(header?['subtitle']) ?? '',
      thumbnail: _thumbnail(header),
      tracks: tracks,
      shelves: _shelves(data),
    );
  }

  /// Resolves [videoId] to a direct audio stream URL. These URLs are
  /// short-lived, so resolve fresh for every play — never store them.
  ///
  /// YouTube blocks one client at a time, so try the player API with several
  /// clients (Vision Pro first, then Android), then the extractor with each
  /// client, then a JioSaavn search by title + artist as a last resort.
  Future<String?> audioUrl(
    String videoId, {
    String title = '',
    String artist = '',
    String saavnId = '',
  }) async {
    // JioSaavn tracks resolve with one fast request and a direct CDN link.
    if (saavnId.isNotEmpty) {
      final url = await _saavnSongUrl(saavnId);
      if (url != null) return url;
    }
    if (videoId.isNotEmpty) {
      final direct = await _directAudioUrl(videoId);
      if (direct != null) return direct;
    }
    // Try JioSaavn by title before the slow YouTube client retries, so a
    // refused YouTube stream does not keep the player loading for a minute.
    if (title.trim().isNotEmpty) {
      final saavn = await _saavnAudioUrl(title, artist);
      if (saavn != null) return saavn;
    }
    if (videoId.isEmpty) return null;
    final clientSets = <List<YoutubeApiClient>>[
      [YoutubeApiClient.androidSdkless],
      [YoutubeApiClient.ios],
      [YoutubeApiClient.androidMusic],
      [YoutubeApiClient.mweb],
    ];
    for (final clients in clientSets) {
      final yt = YoutubeExplode();
      try {
        final manifest = await yt.videos.streamsClient
            .getManifest(videoId, ytClients: clients)
            .timeout(const Duration(seconds: 10));
        final audio = manifest.audioOnly;
        if (audio.isNotEmpty) {
          return audio.withHighestBitrate().url.toString();
        }
        final muxed = manifest.muxed;
        if (muxed.isNotEmpty) {
          return muxed.withHighestBitrate().url.toString();
        }
      } catch (_) {
        // Try the next client.
      } finally {
        yt.close();
      }
    }
    return null;
  }

  /// JioSaavn official API call. Its own site API works directly, with no
  /// third-party mirror in between; the public mirrors stay as a fallback.
  Future<dynamic> _saavnOfficial(
    String call, [
    Map<String, String> extra = const {},
  ]) async {
    final res = await _dio.get<dynamic>(
      _saavnApi,
      queryParameters: {
        '__call': call,
        'api_version': '4',
        '_format': 'json',
        '_marker': '0',
        'ctx': 'web6dot0',
        ...extra,
      },
      options: Options(
        headers: {
          'User-Agent': _userAgent,
          'Referer': 'https://www.jiosaavn.com/',
          'Origin': 'https://www.jiosaavn.com',
        },
        sendTimeout: const Duration(seconds: 8),
        receiveTimeout: const Duration(seconds: 10),
      ),
    );
    return res.data;
  }

  static MusicTrack? _saavnOfficialTrack(dynamic raw) {
    if (raw is! Map) return null;
    final id = '${raw['id'] ?? raw['saavnId'] ?? ''}';
    final title = _saavnText('${raw['title'] ?? raw['name'] ?? ''}');
    if (title.isEmpty) return null;
    final infoRaw = raw['more_info'];
    final info = infoRaw is Map ? infoRaw : const {};
    final map = info['artistMap'];
    var artist = map is Map
        ? _saavnArtist(map['primary_artists'] ?? map['artists'])
        : '';
    if (artist.trim().isEmpty) {
      artist = _saavnArtist(
        raw['primaryArtists'] ?? raw['artists'] ?? raw['artist'],
      );
    }
    final albumRaw = info['album'] ?? raw['album'];
    final album = albumRaw is Map
        ? _saavnText('${albumRaw['name'] ?? ''}')
        : _saavnText('${albumRaw ?? ''}');
    final seconds =
        int.tryParse('${info['duration'] ?? raw['duration'] ?? ''}') ?? 0;
    var image = raw['image'] ?? raw['thumbnail'];
    if (image is String && image.isNotEmpty) {
      image = image.replaceAll(RegExp(r'-\d+x\d+\.'), '-500x500.');
    }
    return MusicTrack(
      title: title,
      saavnId: id,
      artist: _saavnText(artist),
      album: album,
      duration: Duration(seconds: seconds),
      thumbnail: image is String ? image : _saavnImage(image),
    );
  }

  Future<List<MusicTrack>> _saavnOfficialTrending() async {
    final tracks = <MusicTrack>[];
    for (final lang in const ['english', 'hindi']) {
      try {
        final body = await _saavnOfficial('content.getTrending', {
          'entity_type': 'song',
          'entity_language': lang,
        });
        if (body is List) {
          for (final raw in body) {
            final t = _saavnOfficialTrack(raw);
            if (t != null && !tracks.any((e) => e.saavnId == t.saavnId)) {
              tracks.add(t);
            }
          }
        }
      } catch (_) {
        // Try the next language.
      }
      if (tracks.length >= 12) break;
    }
    return tracks;
  }

  Future<List<MusicTrack>> _saavnOfficialSearch(
    String query, {
    int limit = 12,
  }) async {
    try {
      final body = await _saavnOfficial('search.getResults', {
        'q': query,
        'p': '1',
        'n': '$limit',
      });
      final results = body is Map ? body['results'] : body;
      if (results is! List) return const [];
      final tracks = <MusicTrack>[];
      for (final raw in results) {
        final t = _saavnOfficialTrack(raw);
        if (t != null) tracks.add(t);
      }
      return tracks;
    } catch (_) {
      return const [];
    }
  }

  Future<List<MusicCollection>> _saavnOfficialPlaylists({
    int limit = 12,
  }) async {
    try {
      final body = await _saavnOfficial('content.getFeaturedPlaylists', {
        'limit': '$limit',
      });
      final data = body is Map ? body['data'] : body;
      if (data is! List) return const [];
      final out = <MusicCollection>[];
      for (final raw in data) {
        if (raw is! Map) continue;
        final id = '${raw['id'] ?? ''}';
        final title = _saavnText('${raw['title'] ?? raw['name'] ?? ''}');
        if (id.isEmpty || title.isEmpty) continue;
        final image = raw['image'];
        final info = raw['more_info'];
        final songs = info is Map ? '${info['song_count'] ?? ''}' : '';
        var subtitle = _saavnText('${raw['subtitle'] ?? ''}');
        if (subtitle.isEmpty && songs.isNotEmpty) subtitle = '$songs songs';
        out.add(
          MusicCollection(
            browseId: 'saavn:playlist:$id',
            title: title,
            subtitle: subtitle,
            thumbnail: image is String ? image : _saavnImage(image),
            kind: 'playlist',
          ),
        );
      }
      return out;
    } catch (_) {
      return const [];
    }
  }

  Future<List<Map>> _saavnOfficialSongs(String idsCsv) async {
    try {
      final body = await _saavnOfficial('song.getDetails', {'pids': idsCsv});
      final songs = body is Map ? body['songs'] : body;
      if (songs is! List) return const [];
      return [for (final s in songs) if (s is Map) s];
    } catch (_) {
      return const [];
    }
  }

  Future<String?> _saavnOfficialSongUrl(String id) async {
    final songs = await _saavnOfficialSongs(id);
    if (songs.isEmpty) return null;
    final info = songs.first['more_info'];
    if (info is! Map) return null;
    final enc = info['encrypted_media_url'] ?? info['encrypted_drm_media_url'];
    if (enc is! String || enc.isEmpty) return null;
    return _decryptSaavnUrl(enc);
  }

  /// JioSaavn encrypts its media links with DES (key 38346591). Decrypting
  /// gives the direct CDN audio link, so playback works without any mirror.
  static String? _decryptSaavnUrl(String encrypted) {
    try {
      // Single DES is DESede with the same key three times (K1 = K2 = K3).
      final key = Uint8List.fromList(
        utf8.encode('383465913834659138346591'),
      );
      final cipher = ECBBlockCipher(DESedeEngine());
      cipher.init(false, KeyParameter(key));
      final input = base64Decode(encrypted);
      if (input.isEmpty || input.length % 8 != 0) return null;
      final out = Uint8List(input.length);
      for (var i = 0; i < input.length; i += 8) {
        cipher.processBlock(input, i, out, i);
      }
      var url = utf8.decode(out, allowMalformed: true);
      url = url.replaceAll(RegExp(r'[\x00-\x1f\s]+$'), '').trim();
      if (url.contains('_96.mp4')) {
        url = url.replaceAll('_96.mp4', '_320.mp4');
      }
      if (!url.startsWith('http')) return null;
      return url;
    } catch (_) {
      return null;
    }
  }

  Future<MusicBrowseResult> _saavnBrowse(String id) async {
    var title = '';
    var subtitle = '';
    var thumb = '';
    final tracks = <MusicTrack>[];
    try {
      final body = await _saavnOfficial('playlist.getDetails', {'listid': id});
      if (body is Map) {
        title = _saavnText('${body['title'] ?? body['name'] ?? ''}');
        subtitle = _saavnText('${body['subtitle'] ?? ''}');
        final img = body['image'];
        thumb = img is String ? img : _saavnImage(img);
        final info = body['more_info'];
        final contents = info is Map ? info['contents'] : null;
        if (contents is String && contents.trim().isNotEmpty) {
          final songs = await _saavnOfficialSongs(contents.trim());
          for (final s in songs) {
            final t = _saavnOfficialTrack(s);
            if (t != null) tracks.add(t);
          }
        }
      }
    } catch (_) {}
    // Mirror fallback: returns the playlist songs in one response.
    if (tracks.isEmpty || title.isEmpty) {
      for (final host in _saavnHosts) {
        try {
          final res = await _dio.get<dynamic>(
            '$host/playlists',
            queryParameters: {'id': id},
            options: Options(
              sendTimeout: const Duration(seconds: 8),
              receiveTimeout: const Duration(seconds: 10),
            ),
          );
          final body = res.data;
          if (body is! Map) continue;
          final data = body['data'];
          if (data is! Map) continue;
          if (title.isEmpty) {
            title = _saavnText('${data['name'] ?? data['title'] ?? ''}');
          }
          if (thumb.isEmpty) thumb = _saavnImage(data['image']);
          final rawSongs = data['songs'] ?? data['list'];
          if (rawSongs is List && rawSongs.isNotEmpty) {
            tracks.clear();
            for (final raw in rawSongs) {
              final t = _saavnTrack(raw);
              if (t != null) tracks.add(t);
            }
          }
        } catch (_) {
          // Try the next host.
        }
        if (tracks.isNotEmpty) break;
      }
    }
    return MusicBrowseResult(
      title: title.isEmpty ? 'Playlist' : title,
      subtitle: subtitle,
      thumbnail: thumb,
      tracks: tracks,
    );
  }

  Future<MusicShelf?> _saavnSearchShelf(
    String title,
    String query, {
    int limit = 12,
  }) async {
    final tracks = await _saavnSearchTracks(query, limit: limit);
    if (tracks.isEmpty) return null;
    return MusicShelf(title: title, tracks: tracks);
  }

  Future<MusicShelf?> _saavnPlaylistsShelf() async {
    final cols = await _saavnOfficialPlaylists();
    if (cols.isNotEmpty) {
      return MusicShelf(title: 'Playlists', collections: cols);
    }
    for (final lang in const ['english,hindi', 'english']) {
      for (final host in _saavnHosts) {
        try {
          final res = await _dio.get<dynamic>(
            '$host/modules',
            queryParameters: {'language': lang},
            options: Options(
              sendTimeout: const Duration(seconds: 8),
              receiveTimeout: const Duration(seconds: 10),
            ),
          );
          final body = res.data;
          if (body is! Map) continue;
          final data = body['data'];
          final rawList = data is Map ? data['playlists'] : null;
          if (rawList is! List) continue;
          final out = <MusicCollection>[];
          for (final item in rawList) {
            if (item is! Map) continue;
            final id = '${item['id'] ?? ''}';
            final name = _saavnText('${item['title'] ?? item['name'] ?? ''}');
            if (id.isEmpty || name.isEmpty) continue;
            out.add(
              MusicCollection(
                browseId: 'saavn:playlist:$id',
                title: name,
                subtitle: _saavnText('${item['subtitle'] ?? ''}'),
                thumbnail: _saavnImage(item['image']),
                kind: 'playlist',
              ),
            );
          }
          if (out.isNotEmpty) return MusicShelf(title: 'Playlists', collections: out);
        } catch (_) {
          // Try the next language or host.
        }
      }
    }
    return null;
  }

  /// Trending JioSaavn songs as the first Home shelf. Works without any
  /// account and gives clean title, artist and cover data.
  Future<MusicShelf?> _saavnTrendingShelf() async {
    var tracks = await _saavnOfficialTrending();
    if (tracks.isNotEmpty) {
      return MusicShelf(title: 'Trending songs', tracks: tracks);
    }
    for (final lang in const ['english,hindi', 'english', 'hindi']) {
      for (final host in _saavnHosts) {
        try {
          final res = await _dio.get<dynamic>(
            '$host/modules',
            queryParameters: {'language': lang},
            options: Options(
              sendTimeout: const Duration(seconds: 8),
              receiveTimeout: const Duration(seconds: 10),
            ),
          );
          final body = res.data;
          if (body is! Map) continue;
          final data = body['data'];
          final trending = data is Map ? data['trending'] : null;
          final rawSongs = trending is Map ? trending['songs'] : null;
          if (rawSongs is! List) continue;
          tracks = <MusicTrack>[];
          for (final raw in rawSongs) {
            final t = _saavnTrack(raw);
            if (t != null) tracks.add(t);
          }
          if (tracks.isNotEmpty) {
            return MusicShelf(title: 'Trending songs', tracks: tracks);
          }
        } catch (_) {
          // Try the next language or host.
        }
      }
    }
    return null;
  }

  /// Direct CDN link for one JioSaavn song id.
  Future<String?> _saavnSongUrl(String id) async {
    final official = await _saavnOfficialSongUrl(id);
    if (official != null) return official;
    for (final host in _saavnHosts) {
      try {
        final res = await _dio.get<dynamic>(
          '$host/songs',
          queryParameters: {'id': id},
          options: Options(
            sendTimeout: const Duration(seconds: 8),
            receiveTimeout: const Duration(seconds: 10),
          ),
        );
        final body = res.data;
        if (body is! Map) continue;
        final data = body['data'];
        final item = data is List ? (data.isNotEmpty ? data.first : null) : data;
        if (item is! Map) continue;
        final link = _bestSaavnLink(item['downloadUrl'] ?? item['downloadUrls']);
        if (link != null) return link;
      } catch (_) {
        // Try the next host.
      }
    }
    return null;
  }

  /// JioSaavn song search used by search fallback and Home when YouTube Music
  /// sends no songs.
  Future<List<MusicTrack>> _saavnSearchTracks(String query, {int limit = 12}) async {
    final official = await _saavnOfficialSearch(query, limit: limit);
    if (official.isNotEmpty) return official;
    for (final host in _saavnHosts) {
      try {
        final res = await _dio.get<dynamic>(
          '$host/search/songs',
          queryParameters: {'query': query, 'limit': limit},
          options: Options(
            sendTimeout: const Duration(seconds: 8),
            receiveTimeout: const Duration(seconds: 10),
          ),
        );
        final body = res.data;
        if (body is! Map) continue;
        final data = body['data'];
        final results = data is Map
            ? data['results']
            : data is List
            ? data
            : body['results'];
        if (results is! List) continue;
        final tracks = <MusicTrack>[];
        for (final raw in results) {
          final t = _saavnTrack(raw);
          if (t != null) tracks.add(t);
        }
        if (tracks.isNotEmpty) return tracks;
      } catch (_) {
        // Try the next host.
      }
    }
    return const [];
  }

  static MusicTrack? _saavnTrack(dynamic raw) {
    if (raw is! Map) return null;
    final id = '${raw['id'] ?? raw['saavnId'] ?? ''}';
    final title = _saavnText('${raw['name'] ?? raw['title'] ?? ''}');
    if (title.isEmpty) return null;
    final albumRaw = raw['album'];
    final album = albumRaw is Map
        ? _saavnText('${albumRaw['name'] ?? ''}')
        : _saavnText('${albumRaw ?? raw['albumName'] ?? ''}');
    final seconds = int.tryParse('${raw['duration'] ?? ''}') ?? 0;
    return MusicTrack(
      title: title,
      saavnId: id,
      artist: _saavnText(
        _saavnArtist(raw['primaryArtists'] ?? raw['artists'] ?? raw['artist']),
      ),
      album: album,
      duration: Duration(seconds: seconds),
      thumbnail: _saavnImage(raw['image'] ?? raw['thumbnail']),
    );
  }

  static String _saavnArtist(dynamic v) {
    if (v is String) return v;
    if (v is Map) {
      final primary = v['primary'] ?? v['all'];
      if (primary is List) {
        return primary
            .map((e) => _saavnArtist(e))
            .where((s) => s.isNotEmpty)
            .join(', ');
      }
      return '${v['name'] ?? ''}';
    }
    if (v is List) {
      return v
          .map((e) => _saavnArtist(e))
          .where((s) => s.isNotEmpty)
          .join(', ');
    }
    return '';
  }

  static String _saavnImage(dynamic v) {
    if (v is String) return v;
    if (v is! List) return '';
    var best = '';
    var bestScore = -1;
    for (final e in v) {
      if (e is! Map) continue;
      final link = '${e['link'] ?? e['url'] ?? ''}';
      if (link.isEmpty) continue;
      final q = '${e['quality'] ?? ''}';
      final n = int.tryParse(RegExp(r'\d+').firstMatch(q)?.group(0) ?? '') ?? 0;
      if (n > bestScore) {
        bestScore = n;
        best = link;
      }
    }
    return best;
  }

  static String _saavnText(String value) => value
      .replaceAll('&quot;', '"')
      .replaceAll('&#39;', "'")
      .replaceAll('&apos;', "'")
      .replaceAll('&lt;', '<')
      .replaceAll('&gt;', '>')
      .replaceAll('&amp;', '&')
      .trim();

  /// InnerTube player request with clients that return direct stream URLs.
  /// A fresh visitor id from the first answer is reused on the retry.
  String? _visitorData;

  Future<String?> _directAudioUrl(String videoId) async {
    const clients = <_PlayerClient>[
      _PlayerClient(
        name: 'VISIONOS',
        nameId: '101',
        version: '1.02',
        userAgent:
            'Mozilla/5.0 (Macintosh; Intel Mac OS X 15_7_3) '
            'AppleWebKit/605.1.15 (KHTML, like Gecko) Version/26.0 '
            'Safari/605.1.15',
        extra: {
          'deviceMake': 'Apple',
          'deviceModel': 'RealityDevice17,1',
          'osName': 'visionOS',
          'osVersion': '26.5.23O471',
        },
        needsVisitor: true,
      ),
      _PlayerClient(
        name: 'ANDROID',
        nameId: '3',
        version: '20.10.41',
        userAgent:
            'com.google.android.youtube/20.10.41 (Linux; U; Android 11) gzip',
        apiKey: 'AIzaSyA8eiZmM1FaDVjRy-df2KTyQ_vz_yYM39w',
        platform: 'MOBILE',
        extra: {
          'deviceMake': 'Google',
          'deviceModel': 'Pixel 5',
          'osName': 'Android',
          'osVersion': '11',
          'androidSdkVersion': '30',
        },
      ),
      _PlayerClient(
        name: 'ANDROID',
        nameId: '3',
        version: '20.10.38',
        userAgent:
            'com.google.android.youtube/20.10.38 (Linux; U; Android 11) gzip',
        extra: {'osName': 'Android', 'osVersion': '11'},
      ),
    ];
    for (final client in clients) {
      try {
        final data = await _requestPlayer(videoId, client, _visitorData);
        if (data == null) continue;
        final context = _asMap(data['responseContext']);
        final fresh = context?['visitorData'];
        final sent = _visitorData;
        final status = _asMap(data['playabilityStatus'])?['status'];
        if (status != 'OK' &&
            client.needsVisitor &&
            fresh is String &&
            fresh.isNotEmpty &&
            fresh != sent) {
          _visitorData = fresh;
          final again = await _requestPlayer(videoId, client, fresh);
          final url = again == null ? null : _audioFromPlayer(again);
          if (url != null) return url;
        }
        final url = _audioFromPlayer(data);
        if (url != null) return url;
      } catch (_) {
        // Try the next client.
      }
    }
    return null;
  }

  Future<Map<String, dynamic>?> _requestPlayer(
    String videoId,
    _PlayerClient client,
    String? visitor,
  ) async {
    final key = client.apiKey == null ? '' : 'key=${client.apiKey}&';
    final res = await _dio.post<Map<String, dynamic>>(
      'https://www.youtube.com/youtubei/v1/player?${key}prettyPrint=false',
      data: {
        'videoId': videoId,
        'context': {
          'client': {
            'clientName': client.name,
            'clientVersion': client.version,
            'hl': 'en',
            'gl': 'US',
            if (client.platform != null) 'platform': client.platform,
            if (visitor != null) 'visitorData': visitor,
            ...client.extra,
          },
        },
        'contentCheckOk': true,
        'racyCheckOk': true,
      },
      options: Options(
        headers: {
          'Content-Type': 'application/json',
          'User-Agent': client.userAgent,
          'Origin': 'https://www.youtube.com',
          'Referer': 'https://www.youtube.com/',
          'X-YouTube-Client-Name': client.nameId,
          'X-YouTube-Client-Version': client.version,
          if (visitor != null) 'X-Goog-Visitor-Id': visitor,
        },
        sendTimeout: const Duration(seconds: 10),
        receiveTimeout: const Duration(seconds: 12),
      ),
    );
    return res.data;
  }

  static String? _audioFromPlayer(Map<String, dynamic> data) {
    final status = _asMap(data['playabilityStatus'])?['status'];
        if (status != null && status != 'OK') return null;
    final streaming = _asMap(data['streamingData']);
    if (streaming == null) return null;
    String? bestUrl;
    var bestBitrate = -1;
    for (final key in const ['adaptiveFormats', 'formats']) {
      for (final raw in _asList(streaming[key])) {
        final f = _asMap(raw);
        if (f == null) continue;
        final url = f['url'];
        final mime = '${f['mimeType'] ?? ''}';
        if (url is! String || url.isEmpty) continue;
        final isAudio = mime.startsWith('audio/');
        if (key == 'formats' && !isAudio && !mime.contains('mp4')) continue;
        final bitrate = (f['bitrate'] as num?)?.toInt() ?? 0;
        // Audio-only first; muxed only when it beats nothing.
        final score = bitrate + (isAudio ? 100000000 : 0);
        if (score > bestBitrate) {
          bestBitrate = score;
          bestUrl = url;
        }
      }
    }
    return bestUrl;
  }

  /// Free full-song fallback when YouTube refuses the stream. No account is
  /// needed. Matches the song by title and returns its best MP3/M4A link.
  Future<String?> _saavnAudioUrl(String title, String artist) async {
    final queries = _saavnQueries(title, artist);
    if (queries.isEmpty) return null;
    final want = _normalize(title.split(RegExp(r'[|(\[]')).first);
    for (final query in queries) {
      for (final host in _saavnHosts) {
        try {
          final res = await _dio.get<dynamic>(
            '$host/search/songs',
            queryParameters: {'query': query, 'limit': 8},
            options: Options(
              sendTimeout: const Duration(seconds: 8),
              receiveTimeout: const Duration(seconds: 10),
            ),
          );
          final body = res.data;
          if (body is! Map) continue;
          final data = body['data'];
          final results = data is Map
              ? data['results']
              : data is List
              ? data
              : body['results'];
          if (results is! List || results.isEmpty) continue;
          Map? best;
          var bestScore = -1;
          for (final raw in results) {
            if (raw is! Map) continue;
            final name = _normalize('${raw['name'] ?? raw['title'] ?? ''}');
            var score = 0;
            if (name == want) score = 3;
            if (name.contains(want) || want.contains(name)) score = 2;
            if (score > bestScore) {
              bestScore = score;
              best = raw;
            }
          }
          final item = best ??
              (results.first is Map ? results.first as Map : null);
          if (item == null) continue;
          final link = _bestSaavnLink(
            item['downloadUrl'] ?? item['downloadUrls'],
          );
          if (link != null) return link;
        } catch (_) {
          // Try the next host or query.
        }
      }
    }
    return null;
  }

  /// Search queries from a YouTube title: full title + artist first, then
  /// shorter forms (YouTube titles often add lyrics, HD, channel names).
  static List<String> _saavnQueries(String title, String artist) {
    final raw = title.trim();
    if (raw.isEmpty) return const [];
    final cleaned = raw
        .replaceAll(RegExp(r'\([^)]*\)|\[[^\]]*\]'), ' ')
        .replaceAll(RegExp(r'[|#].*$'), ' ')
        .replaceAll(RegExp(r'\b(official|lyrics?|audio|video|hd|full|mv|visualizer|performance)\b', caseSensitive: false), ' ')
        .replaceAll(RegExp(r'\s+'), ' ')
        .trim();
    final beforeDash = cleaned.split(RegExp(r'\s+-\s+|\s+–\s+')).first.trim();
    final beforeFt = cleaned.split(RegExp(r'\s+(?:ft\.?|feat\.?|featuring)\s+', caseSensitive: false)).first.trim();
    final words = beforeFt.split(' ').where((w) => w.isNotEmpty).take(5).join(' ');
    final a = artist.trim();
    final out = <String>[
      if (a.isNotEmpty && beforeFt.isNotEmpty) '$beforeFt $a',
      beforeFt,
      if (beforeDash.isNotEmpty && beforeDash != beforeFt) beforeDash,
      if (a.isNotEmpty) '$words $a',
      words,
    ];
    final seen = <String>{};
    return [
      for (final q in out)
        if (q.trim().isNotEmpty && seen.add(q.trim().toLowerCase())) q.trim(),
    ];
  }

  static String? _bestSaavnLink(dynamic raw) {
    if (raw is String && raw.isNotEmpty) return raw;
    if (raw is! List) return null;
    String? best;
    var bestScore = -1;
    for (final entry in raw) {
      if (entry is Map) {
        final link = entry['link'] ?? entry['url'];
        if (link is! String || link.isEmpty) continue;
        final quality = '${entry['quality'] ?? ''}'.toLowerCase();
        final score = int.tryParse(quality.replaceAll(RegExp(r'[^0-9]'), '')) ?? 0;
        if (score > bestScore) {
          bestScore = score;
          best = link;
        }
      } else if (entry is String && entry.isNotEmpty && best == null) {
        best = entry;
      }
    }
    return best;
  }

  static String _normalize(String value) => value
      .toLowerCase()
      .replaceAll(RegExp(r'\([^)]*\)|\[[^\]]*\]'), ' ')
      .replaceAll(RegExp(r'[^a-z0-9]+'), ' ')
      .trim();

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
          if (tr != null) tracks.add(tr);
        }
      }
      if (tracks.isEmpty && collections.isEmpty) return;
      out.add(
        MusicShelf(title: title.trim(), tracks: tracks, collections: collections),
      );
    }

    // 1) Carousel shelves (mixed collections and tracks).
    for (final shelf in _findAll(data, 'musicCarouselShelfRenderer')) {
      final header = shelf['header'];
      final title =
          _runsText(
            _asMap(header)?['musicCarouselShelfBasicHeaderRenderer']?['title'],
          ) ??
          '';
      addShelf(title, _asList(shelf['contents']));
    }

    // 2) Classic list shelves: musicShelfRenderer inside a section.
    for (final shelf in _findAll(data, 'musicShelfRenderer')) {
      final title =
          _runsText(_asMap(shelf['title'])) ??
          _runsText(
            _asMap(_asMap(shelf['header'])?['musicShelfHeaderBasicRenderer'])?['title'],
          ) ??
          '';
      addShelf(title, _asList(shelf['contents']));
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
        out.add(MusicShelf(title: 'Songs', tracks: tracks, collections: const []));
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
      _asMap(columns.first)?['musicResponsiveListItemFlexColumnRenderer']?['text'],
    );
    if (title == null || title.trim().isEmpty) return null;
    final subtitle = columns.length > 1
        ? _runsText(
                _asMap(columns[1])?['musicResponsiveListItemFlexColumnRenderer']?['text'],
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
    this.apiKey,
    this.platform,
    this.extra = const {},
    this.needsVisitor = false,
  });

  final String name;
  final String nameId;
  final String version;
  final String userAgent;
  final String? apiKey;
  final String? platform;
  final Map<String, Object?> extra;
  final bool needsVisitor;
}
