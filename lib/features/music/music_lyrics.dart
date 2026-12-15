import 'package:dio/dio.dart';

/// One timed (or untimed) lyric line.
class LyricLine {
  const LyricLine({required this.time, required this.text});

  final Duration time;
  final String text;
}

/// Lyrics for a track, with its provider credited.
class MusicLyrics {
  const MusicLyrics({
    required this.lines,
    required this.source,
    required this.synced,
  });

  final List<LyricLine> lines;
  final String source;
  final bool synced;

  bool get isEmpty => lines.isEmpty;
}

/// Fetches lyrics from YouTube Music (the same source Huni.app uses) when
/// [fromYouTube] is given, then from LRCLIB (free, no key). Best-effort:
/// any failure returns empty lines.
class MusicLyricsApi {
  MusicLyricsApi({Dio? dio}) : _dio = dio ?? Dio();

  final Dio _dio;

  static const String _api = 'https://lrclib.net/api';

  Future<MusicLyrics> fetch({
    required String title,
    required String artist,
    Future<MusicLyrics?> Function()? fromYouTube,
  }) async {
    final cleanTitle = _clean(title);
    final cleanArtist = _clean(artist);
    if (fromYouTube != null) {
      try {
        final yt = await fromYouTube();
        if (yt != null && !yt.isEmpty) return yt;
      } catch (_) {
        // Fall through to LRCLIB.
      }
    }
    try {
      // Exact lookup first.
      final exact = await _get('/get', {
        'track_name': cleanTitle,
        'artist_name': cleanArtist,
        'duration': '',
      });
      final fromExact = _parse(exact);
      if (fromExact != null) return fromExact;

      // Then a loose search; take the first result that has text.
      final results = await _get('/search', {
        'track_name': cleanTitle,
        'artist_name': cleanArtist,
      });
      if (results is List) {
        for (final r in results) {
          if (r is Map) {
            final parsed = _parse(r);
            if (parsed != null) return parsed;
          }
        }
      }
    } catch (_) {
      /* fall through to empty */
    }
    return const MusicLyrics(lines: [], source: 'LRCLIB', synced: false);
  }

  Future<dynamic> _get(String path, Map<String, String> q) async {
    final res = await _dio.get<dynamic>(
      '$_api$path',
      queryParameters: q,
      options: Options(
        headers: {'User-Agent': 'Kurenai/2.3.7 (lrclib client)'},
        sendTimeout: const Duration(seconds: 8),
        receiveTimeout: const Duration(seconds: 10),
      ),
    );
    return res.data;
  }

  MusicLyrics? _parse(dynamic data) {
    if (data is! Map) return null;
    final syncedText = '${data['syncedLyrics'] ?? ''}'.trim();
    if (syncedText.isNotEmpty) {
      final lines = parseLrc(syncedText);
      if (lines.isNotEmpty) {
        return MusicLyrics(lines: lines, source: 'LRCLIB', synced: true);
      }
    }
    final plain = '${data['plainLyrics'] ?? ''}'.trim();
    if (plain.isNotEmpty) {
      return MusicLyrics(
        lines: [
          for (final line in plain.split('\n'))
            if (line.trim().isNotEmpty)
              LyricLine(time: Duration.zero, text: line.trim()),
        ],
        source: 'LRCLIB',
        synced: false,
      );
    }
    return null;
  }

  /// "[mm:ss.xx] text" (and "[hh:mm:ss.xx]") → timed lines, sorted.
  static List<LyricLine> parseLrc(String lrc) {
    final out = <LyricLine>[];
    final re = RegExp(r'\[(\d{1,2}):(\d{2})(?:\.(\d{1,3}))?\]');
    for (final raw in lrc.split('\n')) {
      final matches = re.allMatches(raw).toList();
      if (matches.isEmpty) continue;
      final text = raw.replaceAll(re, '').trim();
      for (final m in matches) {
        final minutes = int.parse(m.group(1)!);
        final seconds = int.parse(m.group(2)!);
        final frac = m.group(3) ?? '0';
        final ms = int.parse(frac.padRight(3, '0'));
        out.add(
          LyricLine(
            time: Duration(
              minutes: minutes,
              seconds: seconds,
              milliseconds: ms,
            ),
            text: text,
          ),
        );
      }
    }
    out.sort((a, b) => a.time.compareTo(b.time));
    return out;
  }

  static String _clean(String s) =>
      s.replaceAll(RegExp(r'\(feat\.[^)]*\)', caseSensitive: false), '').trim();
}
