import 'package:dio/dio.dart';
import 'package:youtube_explode_dart/youtube_explode_dart.dart';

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
    final data = await _post('search', {'query': query});
    final tracks = <MusicTrack>[];
    final collections = <MusicCollection>[];
    for (final item in _findAll(data, 'musicResponsiveListItemRenderer')) {
      final track = _track(item);
      if (track != null) tracks.add(track);
    }
    for (final item in _findAll(data, 'musicTwoRowItemRenderer')) {
      final c = _collection(item);
      if (c != null) collections.add(c);
    }
    return MusicSearchResult(tracks: tracks, collections: collections);
  }

  Future<List<MusicShelf>> home() async {
    final data = await _post('browse', {'browseId': 'FEmusic_home'});
    return _shelves(data);
  }

  Future<MusicBrowseResult> browse(String browseId) async {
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
  Future<String?> audioUrl(String videoId) async {
    final yt = YoutubeExplode();
    try {
      final manifest = await yt.videos.streamsClient.getManifest(videoId);
      final audio = manifest.audioOnly;
      if (audio.isEmpty) return null;
      return audio.withHighestBitrate().url.toString();
    } catch (_) {
      return null;
    } finally {
      yt.close();
    }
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
