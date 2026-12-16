import 'dart:async';
import 'dart:convert';

import 'package:dio/dio.dart';
import 'package:hive/hive.dart';

/// One timed (or untimed) lyric line.
class LyricLine {
  const LyricLine({
    required this.time,
    required this.text,
    this.end = Duration.zero,
    this.words = const [],
  });

  final Duration time;
  final String text;

  /// End of the line when the provider gives it (TTML); zero otherwise.
  final Duration end;

  /// Word/syllable timings (BetterLyrics TTML); empty for plain line lyrics.
  final List<LyricWord> words;

  Map<String, dynamic> toMap() => {
    'time': time.inMilliseconds,
    'end': end.inMilliseconds,
    'text': text,
    'words': [for (final w in words) w.toMap()],
  };

  static LyricLine fromMap(Map m) => LyricLine(
    time: Duration(milliseconds: (m['time'] as num?)?.toInt() ?? 0),
    end: Duration(milliseconds: (m['end'] as num?)?.toInt() ?? 0),
    text: '${m['text'] ?? ''}',
    words: [
      for (final w in (m['words'] as List? ?? const []))
        if (w is Map) LyricWord.fromMap(w),
    ],
  );
}

/// One timed word/syllable inside a [LyricLine].
class LyricWord {
  const LyricWord({
    required this.time,
    required this.text,
    this.end = Duration.zero,
  });

  final Duration time;
  final Duration end;
  final String text;

  Map<String, dynamic> toMap() => {
    'time': time.inMilliseconds,
    'end': end.inMilliseconds,
    'text': text,
  };

  static LyricWord fromMap(Map m) => LyricWord(
    time: Duration(milliseconds: (m['time'] as num?)?.toInt() ?? 0),
    end: Duration(milliseconds: (m['end'] as num?)?.toInt() ?? 0),
    text: '${m['text'] ?? ''}',
  );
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

  bool get hasWordTiming => lines.any((l) => l.words.isNotEmpty);

  Map<String, dynamic> toMap() => {
    'source': source,
    'synced': synced,
    'lines': [for (final l in lines) l.toMap()],
  };

  static MusicLyrics? fromMap(dynamic data) {
    if (data is! Map) return null;
    final lines = <LyricLine>[];
    for (final raw in (data['lines'] as List? ?? const [])) {
      if (raw is Map) lines.add(LyricLine.fromMap(raw));
    }
    if (lines.isEmpty) return null;
    return MusicLyrics(
      lines: lines,
      source: '${data['source'] ?? 'Lyrics'}',
      synced: data['synced'] == true,
    );
  }
}

/// Lyrics providers and cache.
///
/// Order: YouTube Music (when [fromYouTube] is given) → BetterLyrics
/// (`api.betterlyrics.org`, TTML word/syllable timing) → LRCLIB (free, no
/// key, LRC line timing). Every result is cached in the `music_lyrics` Hive
/// box so a song plays with lyrics offline, and a user lyric offset is stored
/// beside it.
class MusicLyricsApi {
  MusicLyricsApi({Dio? dio}) : _dio = dio ?? Dio();

  final Dio _dio;

  static const String _lrclib = 'https://lrclib.net/api';
  static const String _betterLyrics = 'https://api.betterlyrics.org/getLyrics';
  static const String boxName = 'music_lyrics';

  final Map<String, MusicLyrics> _memory = {};
  final Map<String, int> _offsetMemory = {};
  Future<Box<dynamic>>? _boxFuture;

  Future<Box<dynamic>> _box() => _boxFuture ??= () async {
    if (!Hive.isBoxOpen(boxName)) await Hive.openBox<dynamic>(boxName);
    return Hive.box<dynamic>(boxName);
  }();

  /// Cached lyrics for [trackKey], or null when not cached.
  Future<MusicLyrics?> cached(String trackKey) async {
    if (trackKey.isEmpty) return null;
    final hit = _memory[trackKey];
    if (hit != null) return hit;
    try {
      final raw = (await _box()).get('lyrics:$trackKey');
      if (raw is String && raw.isNotEmpty) {
        final parsed = MusicLyrics.fromMap(jsonDecode(raw));
        if (parsed != null) _memory[trackKey] = parsed;
        return parsed;
      }
    } catch (_) {
      // Cache is best-effort.
    }
    return null;
  }

  Future<void> _store(String trackKey, MusicLyrics lyrics) async {
    _memory[trackKey] = lyrics;
    try {
      await (await _box()).put('lyrics:$trackKey', jsonEncode(lyrics.toMap()));
    } catch (_) {
      /* best-effort */
    }
  }

  /// Saved per-song offset in milliseconds (positive = lyrics later).
  Future<int> offsetMs(String trackKey) async {
    if (trackKey.isEmpty) return 0;
    final hit = _offsetMemory[trackKey];
    if (hit != null) return hit;
    try {
      final raw = (await _box()).get('offset:$trackKey');
      final value = raw is int ? raw : int.tryParse('$raw') ?? 0;
      _offsetMemory[trackKey] = value;
      return value;
    } catch (_) {
      return 0;
    }
  }

  Future<void> setOffsetMs(String trackKey, int ms) async {
    if (trackKey.isEmpty) return;
    final clamped = ms.clamp(-15000, 15000);
    _offsetMemory[trackKey] = clamped;
    try {
      await (await _box()).put('offset:$trackKey', clamped);
    } catch (_) {
      /* best-effort */
    }
  }

  /// Fetch lyrics (cache first). Any provider failure falls through to the
  /// next one; an empty result is returned only when all providers miss.
  Future<MusicLyrics> fetch({
    String trackKey = '',
    required String title,
    required String artist,
    String album = '',
    Duration duration = Duration.zero,
    Future<MusicLyrics?> Function()? fromYouTube,
    bool force = false,
  }) async {
    if (!force && trackKey.isNotEmpty) {
      final hit = await cached(trackKey);
      if (hit != null && !hit.isEmpty) return hit;
    }
    final cleanTitle = _clean(title);
    final cleanArtist = _clean(artist);
    final cleanAlbum = _clean(album);

    if (fromYouTube != null) {
      try {
        final yt = await fromYouTube();
        if (yt != null && !yt.isEmpty) {
          await _remember(trackKey, yt);
          return yt;
        }
      } catch (_) {
        // Fall through to the next provider.
      }
    }

    try {
      final better = await _fetchBetterLyrics(
        title: cleanTitle,
        artist: cleanArtist,
        album: cleanAlbum,
        duration: duration,
      );
      if (better != null && !better.isEmpty) {
        await _remember(trackKey, better);
        return better;
      }
    } catch (_) {
      // Fall through to LRCLIB.
    }

    try {
      final exact = await _getLrclib('/get', {
        'track_name': cleanTitle,
        'artist_name': cleanArtist,
        'duration': duration.inSeconds > 0 ? '${duration.inSeconds}' : '',
      });
      final fromExact = _parseLrclib(exact);
      if (fromExact != null) {
        await _remember(trackKey, fromExact);
        return fromExact;
      }
      final results = await _getLrclib('/search', {
        'track_name': cleanTitle,
        'artist_name': cleanArtist,
      });
      if (results is List) {
        for (final r in results) {
          if (r is Map) {
            final parsed = _parseLrclib(r);
            if (parsed != null) {
              await _remember(trackKey, parsed);
              return parsed;
            }
          }
        }
      }
    } catch (_) {
      /* fall through to empty */
    }
    return const MusicLyrics(lines: [], source: 'LRCLIB', synced: false);
  }

  Future<void> _remember(String trackKey, MusicLyrics lyrics) async {
    if (trackKey.isNotEmpty) await _store(trackKey, lyrics);
  }

  Future<MusicLyrics?> _fetchBetterLyrics({
    required String title,
    required String artist,
    required String album,
    required Duration duration,
  }) async {
    if (title.isEmpty && artist.isEmpty) return null;
    final res = await _dio.get<dynamic>(
      _betterLyrics,
      queryParameters: {
        's': title,
        'a': artist,
        if (album.isNotEmpty) 'al': album,
        if (duration.inSeconds > 0) 'd': '${duration.inSeconds}',
      },
      options: Options(
        headers: {'User-Agent': 'Kurenai/2.3.7 (betterlyrics client)'},
        sendTimeout: const Duration(seconds: 8),
        receiveTimeout: const Duration(seconds: 12),
      ),
    );
    final data = res.data;
    if (data is! Map) return null;
    final ttml = '${data['ttml'] ?? ''}'.trim();
    if (ttml.isEmpty) return null;
    final parsed = parseTtml(ttml);
    if (parsed.isEmpty) return null;
    return MusicLyrics(lines: parsed, source: 'BetterLyrics', synced: true);
  }

  Future<dynamic> _getLrclib(String path, Map<String, String> q) async {
    final res = await _dio.get<dynamic>(
      '$_lrclib$path',
      queryParameters: q,
      options: Options(
        headers: {'User-Agent': 'Kurenai/2.3.7 (lrclib client)'},
        sendTimeout: const Duration(seconds: 8),
        receiveTimeout: const Duration(seconds: 10),
      ),
    );
    return res.data;
  }

  MusicLyrics? _parseLrclib(dynamic data) {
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

  /// Parses a TTML document into timed lines with word/syllable timing.
  ///
  /// `<p begin="..." end="...">` is one line; nested `<span begin="..." end="...">
  /// </span>` elements are its words. Plain text inside `<p>` without spans is
  /// kept as one untimed word (line still timed).
  static List<LyricLine> parseTtml(String ttml) {
    final out = <LyricLine>[];
    final pRe = RegExp(r'<p\b([^>]*)>([\s\S]*?)</p>', caseSensitive: false);
    for (final p in pRe.allMatches(ttml)) {
      final attrs = p.group(1) ?? '';
      final inner = p.group(2) ?? '';
      final begin = _ttmlTime(_attr(attrs, 'begin'));
      if (begin == null) continue;
      final end = _ttmlTime(_attr(attrs, 'end')) ?? Duration.zero;
      final words = <LyricWord>[];
      final spanRe = RegExp(
        r'<span\b([^>]*)>([\s\S]*?)</span>',
        caseSensitive: false,
      );
      for (final s in spanRe.allMatches(inner)) {
        final sAttrs = s.group(1) ?? '';
        final wBegin = _ttmlTime(_attr(sAttrs, 'begin'));
        final wEnd = _ttmlTime(_attr(sAttrs, 'end'));
        final text = _decodeEntities(s.group(2) ?? '');
        if (text.isEmpty) continue;
        if (wBegin != null) {
          words.add(
            LyricWord(time: wBegin, end: wEnd ?? Duration.zero, text: text),
          );
        } else {
          // A span without timing: keep the text as part of the line.
          if (words.isNotEmpty) {
            final last = words.removeLast();
            words.add(
              LyricWord(time: last.time, end: last.end, text: last.text + text),
            );
          } else {
            words.add(LyricWord(time: begin, end: end, text: text));
          }
        }
      }
      String text;
      if (words.isNotEmpty) {
        text = words.map((w) => w.text).join();
      } else {
        text = _decodeEntities(inner.replaceAll(RegExp(r'<[^>]+>'), ''));
      }
      text = text.replaceAll(RegExp(r'\s+'), ' ').trim();
      if (text.isEmpty) continue;
      out.add(
        LyricLine(
          time: begin,
          end: end,
          text: text,
          words: words.isEmpty ? const [] : words,
        ),
      );
    }
    out.sort((a, b) => a.time.compareTo(b.time));
    return out;
  }

  static String? _attr(String attrs, String name) {
    final m = RegExp(
      '$name\\s*=\\s*"([^"]*)"',
      caseSensitive: false,
    ).firstMatch(attrs);
    return m?.group(1);
  }

  /// "hh:mm:ss.mmm", "mm:ss.mmm" or "ss.mmm" (also with ':' fractions).
  static Duration? _ttmlTime(String? raw) {
    if (raw == null || raw.trim().isEmpty) return null;
    final parts = raw.trim().split(':');
    double seconds = 0;
    var multiplier = 1.0;
    for (final part in parts.reversed) {
      final value = double.tryParse(part.replaceAll(',', '.'));
      if (value == null) return null;
      seconds += value * multiplier;
      multiplier *= 60;
    }
    return Duration(milliseconds: (seconds * 1000).round());
  }

  static String _decodeEntities(String text) => text
      .replaceAll('&amp;', '&')
      .replaceAll('&lt;', '<')
      .replaceAll('&gt;', '>')
      .replaceAll('&quot;', '"')
      .replaceAll('&#39;', "'")
      .replaceAll('&apos;', "'")
      .replaceAll('&nbsp;', ' ');

  static String _clean(String s) =>
      s.replaceAll(RegExp(r'\(feat\.[^)]*\)', caseSensitive: false), '').trim();
}
