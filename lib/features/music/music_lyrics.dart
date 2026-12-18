import 'dart:async';
import 'dart:convert';
import 'dart:math' as math;

import 'package:dio/dio.dart';
import 'package:hive/hive.dart';
import 'package:xml/xml.dart';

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

  /// Word/syllable timings (BetterLyrics TTML, Enhanced LRC); empty for
  /// plain line lyrics.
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
    this.cachedAtMs = 0,
    this.matchBasis = '',
  });

  final List<LyricLine> lines;
  final String source;
  final bool synced;

  /// When this result was stored, in ms since epoch. Zero for old entries.
  final int cachedAtMs;

  /// How a fallback provider result was matched (for diagnostics).
  final String matchBasis;

  bool get isEmpty => lines.isEmpty;

  bool get hasWordTiming => lines.any((l) => l.words.isNotEmpty);

  MusicLyrics copyWith({
    List<LyricLine>? lines,
    String? source,
    bool? synced,
    int? cachedAtMs,
    String? matchBasis,
  }) => MusicLyrics(
    lines: lines ?? this.lines,
    source: source ?? this.source,
    synced: synced ?? this.synced,
    cachedAtMs: cachedAtMs ?? this.cachedAtMs,
    matchBasis: matchBasis ?? this.matchBasis,
  );

  Map<String, dynamic> toMap() => {
    'source': source,
    'synced': synced,
    'cachedAtMs': cachedAtMs,
    'matchBasis': matchBasis,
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
      cachedAtMs: (data['cachedAtMs'] as num?)?.toInt() ?? 0,
      matchBasis: '${data['matchBasis'] ?? ''}',
    );
  }
}

/// Offset-aware timeline math shared by the full-screen and inline lyric
/// views. All positions passed in are playback positions; `offsetMs` follows
/// the stored convention: positive = lyrics appear later.
class LyricsTiming {
  const LyricsTiming._();

  /// Playback position → position in the lyric timeline.
  static Duration displayPosition(Duration playback, int offsetMs) =>
      playback - Duration(milliseconds: offsetMs);

  /// Lyric timeline position → playback position for tap-to-seek.
  static Duration seekPosition(Duration lineTime, int offsetMs) {
    final ms = lineTime.inMilliseconds + offsetMs;
    return Duration(milliseconds: ms < 0 ? 0 : ms);
  }

  /// Index of the active line for a lyric-timeline position, or -1.
  static int activeIndex(MusicLyrics lyrics, Duration displayPos) {
    var active = -1;
    for (var i = 0; i < lyrics.lines.length; i++) {
      if (lyrics.lines[i].time <= displayPos) {
        active = i;
      } else {
        break;
      }
    }
    return active;
  }

  /// End of line [index] in the lyric timeline (ms). Uses the provider end,
  /// else the next line start, else [fallbackMs] (or a large value).
  static int lineEndMs(
    MusicLyrics lyrics,
    int index, {
    int fallbackMs = 1 << 40,
  }) {
    if (index < 0 || index >= lyrics.lines.length) return fallbackMs;
    final line = lyrics.lines[index];
    if (line.end > line.time) return line.end.inMilliseconds;
    if (index + 1 < lyrics.lines.length) {
      final next = lyrics.lines[index + 1].time.inMilliseconds;
      if (next > line.time.inMilliseconds) return next;
    }
    final lastWord = line.words.isEmpty ? null : line.words.last;
    if (lastWord != null && lastWord.end > line.time) {
      return lastWord.end.inMilliseconds;
    }
    return fallbackMs;
  }

  /// Active word index inside [line] for a lyric-timeline position, or -1.
  /// A word is active only between its own start and end.
  static int activeWordIndex(
    LyricLine line,
    int positionMs, {
    required int lineEndMs,
  }) {
    if (line.words.isEmpty) return -1;
    var active = -1;
    for (var i = 0; i < line.words.length; i++) {
      final w = line.words[i];
      final start = w.time.inMilliseconds;
      int end;
      if (w.end.inMilliseconds > start) {
        end = w.end.inMilliseconds;
      } else if (i + 1 < line.words.length &&
          line.words[i + 1].time.inMilliseconds > start) {
        end = line.words[i + 1].time.inMilliseconds;
      } else if (lineEndMs > start) {
        end = lineEndMs;
      } else {
        end = 1 << 40;
      }
      if (positionMs >= start && positionMs < end) {
        active = i;
        break;
      }
    }
    return active;
  }
}

/// A pause-aware local clock for smooth lyric rendering. Anchor it on every
/// native position event, seek, pause/resume and track switch.
class LyricsClock {
  Duration _anchor = Duration.zero;
  DateTime _anchorAt = DateTime.now();
  bool _running = false;

  bool get running => _running;

  void anchor(Duration position, {required bool running}) {
    _anchor = position < Duration.zero ? Duration.zero : position;
    _anchorAt = DateTime.now();
    _running = running;
  }

  void setRunning(bool running) {
    if (running == _running) return;
    final now = position;
    _anchor = now;
    _anchorAt = DateTime.now();
    _running = running;
  }

  Duration get position {
    if (!_running) return _anchor;
    final p = _anchor + DateTime.now().difference(_anchorAt);
    return p < Duration.zero ? Duration.zero : p;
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

  /// Cached lyrics older than this are ignored and fetched again.
  static const Duration cacheMaxAge = Duration(days: 30);

  final Map<String, MusicLyrics> _memory = {};
  final Map<String, int> _offsetMemory = {};
  Future<Box<dynamic>>? _boxFuture;

  Future<Box<dynamic>> _box() => _boxFuture ??= () async {
    if (!Hive.isBoxOpen(boxName)) await Hive.openBox<dynamic>(boxName);
    return Hive.box<dynamic>(boxName);
  }();

  /// Cached lyrics for [trackKey], or null when not cached or stale.
  Future<MusicLyrics?> cached(String trackKey) async {
    if (trackKey.isEmpty) return null;
    final hit = _memory[trackKey];
    if (hit != null && !_isExpired(hit)) return hit;
    if (hit != null) _memory.remove(trackKey);
    try {
      final box = await _box();
      final raw = box.get('lyrics:$trackKey');
      if (raw is String && raw.isNotEmpty) {
        var parsed = MusicLyrics.fromMap(jsonDecode(raw));
        if (parsed != null) {
          if (parsed.cachedAtMs <= 0) {
            // Old entry with no age: start its age now so it can expire.
            parsed = parsed.copyWith(
              cachedAtMs: DateTime.now().millisecondsSinceEpoch,
            );
            final stamped = parsed;
            unawaited(
              box
                  .put('lyrics:$trackKey', jsonEncode(stamped.toMap()))
                  .catchError((_) => null),
            );
          }
          if (_isExpired(parsed)) return null;
          _memory[trackKey] = parsed;
          return parsed;
        }
      }
    } catch (_) {
      // Cache is best-effort.
    }
    return null;
  }

  bool _isExpired(MusicLyrics lyrics) {
    final at = lyrics.cachedAtMs;
    if (at <= 0) return false;
    final age = DateTime.now().millisecondsSinceEpoch - at;
    return age > cacheMaxAge.inMilliseconds;
  }

  Future<void> _store(String trackKey, MusicLyrics lyrics) async {
    final stamped = lyrics.cachedAtMs > 0
        ? lyrics
        : lyrics.copyWith(
            cachedAtMs: DateTime.now().millisecondsSinceEpoch,
          );
    _memory[trackKey] = stamped;
    try {
      await (await _box()).put(
        'lyrics:$trackKey',
        jsonEncode(stamped.toMap()),
      );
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
          final trimmed = _trimToDuration(yt, duration);
          if (!trimmed.isEmpty) {
            await _remember(
              trackKey,
              trimmed.copyWith(matchBasis: 'videoId'),
            );
            return trimmed;
          }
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
        final trimmed = _trimToDuration(better, duration);
        if (!trimmed.isEmpty) {
          final out = trimmed.copyWith(
            matchBasis: 'betterlyrics:title+artist+duration',
          );
          await _remember(trackKey, out);
          return out;
        }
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
      if (exact is Map && _responseMatches(
        title: cleanTitle,
        artist: cleanArtist,
        duration: duration,
        data: exact,
        requireMetadata: false,
      )) {
        final fromExact = _parseLrclib(exact);
        if (fromExact != null) {
          final trimmed = _trimToDuration(fromExact, duration);
          if (!trimmed.isEmpty) {
            final out = trimmed.copyWith(matchBasis: 'lrclib:exact');
            await _remember(trackKey, out);
            return out;
          }
        }
      }
      final results = await _getLrclib('/search', {
        'track_name': cleanTitle,
        'artist_name': cleanArtist,
      });
      if (results is List) {
        for (final r in results) {
          if (r is! Map) continue;
          if (!_responseMatches(
            title: cleanTitle,
            artist: cleanArtist,
            duration: duration,
            data: r,
            requireMetadata: true,
          )) {
            continue;
          }
          final parsed = _parseLrclib(r);
          if (parsed != null) {
            final trimmed = _trimToDuration(parsed, duration);
            if (!trimmed.isEmpty) {
              final out = trimmed.copyWith(matchBasis: 'lrclib:search');
              await _remember(trackKey, out);
              return out;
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

  /// Drop lines that start far beyond the track duration (bad match or
  /// malformed timestamps) and clamp negative timestamps.
  MusicLyrics _trimToDuration(MusicLyrics lyrics, Duration duration) {
    if (duration <= Duration.zero) return lyrics;
    final limitMs = duration.inMilliseconds + 15000;
    final kept = <LyricLine>[
      for (final l in lyrics.lines)
        if (l.time.inMilliseconds <= limitMs)
          l.time.inMilliseconds < 0
              ? LyricLine(
                  time: Duration.zero,
                  end: l.end,
                  text: l.text,
                  words: l.words,
                )
              : l,
    ];
    return kept.length == lyrics.lines.length
        ? lyrics
        : lyrics.copyWith(lines: kept);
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
        connectTimeout: const Duration(seconds: 6),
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
        connectTimeout: const Duration(seconds: 6),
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

  /// Checks that a metadata-based provider result is the requested song.
  static bool _responseMatches({
    required String title,
    required String artist,
    required Duration duration,
    required Map data,
    required bool requireMetadata,
  }) {
    final rt = _normalize('${data['trackName'] ?? data['title'] ?? ''}');
    final ra = _normalize('${data['artistName'] ?? data['artist'] ?? ''}');
    final rd = (data['duration'] as num?)?.toDouble() ?? 0;
    final hasMetadata = rt.isNotEmpty || ra.isNotEmpty || rd > 0;
    if (!hasMetadata) return !requireMetadata;
    final nt = _normalize(title);
    final na = _normalize(artist);
    if (rt.isNotEmpty && nt.isNotEmpty && !_similarText(nt, rt)) return false;
    if (ra.isNotEmpty && na.isNotEmpty && !_similarText(na, ra)) return false;
    if (rd > 0 && duration.inSeconds > 0) {
      final tolerance = math.max(5.0, duration.inSeconds * 0.05);
      if ((rd - duration.inSeconds).abs() > tolerance) return false;
    }
    return true;
  }

  static String _normalize(String s) => s
      .toLowerCase()
      .replaceAll(RegExp(r'\(feat\.[^)]*\)', caseSensitive: false), ' ')
      .replaceAll(RegExp(r'\[feat\.[^\]]*\]', caseSensitive: false), ' ')
      .replaceAll(RegExp(r'\b(feat\.?|ft\.?)\b.*$'), ' ')
      .replaceAll(RegExp(r'[^\p{L}\p{N}]+', unicode: true), ' ')
      .trim();

  static bool _similarText(String a, String b) {
    if (a.isEmpty || b.isEmpty) return false;
    if (a == b || a.contains(b) || b.contains(a)) return true;
    final ta = a.split(' ').where((w) => w.isNotEmpty).toSet();
    final tb = b.split(' ').where((w) => w.isNotEmpty).toSet();
    if (ta.isEmpty || tb.isEmpty) return false;
    final overlap = ta.intersection(tb).length;
    return overlap / math.min(ta.length, tb.length) >= 0.6;
  }

  /// Parses LRC: `[mm:ss.xx] text` (and `[hh:mm:ss.xx]`), multiple timestamps
  /// per line, `[offset:N]` metadata and Enhanced LRC inline word timestamps
  /// (`<mm:ss.xx>`). A positive `[offset:N]` moves timestamps later by N ms.
  static List<LyricLine> parseLrc(String lrc) {
    var offsetMs = 0;
    final offRe = RegExp(r'\[offset:\s*([+-]?\d+)\s*\]', caseSensitive: false);
    final offMatch = offRe.firstMatch(lrc);
    if (offMatch != null) {
      offsetMs = int.tryParse(offMatch.group(1)!) ?? 0;
    }
    final body = lrc.replaceAll(offRe, '');
    final out = <LyricLine>[];
    final bracketRe = RegExp(r'\[(\d{1,2}):(\d{2})(?:[.:](\d{1,3}))?\]');
    final wordRe = RegExp(r'<(\d{1,2}):(\d{2})(?:[.:](\d{1,3}))?>');
    for (final raw in body.split('\n')) {
      final matches = bracketRe.allMatches(raw).toList();
      final hasWords = wordRe.hasMatch(raw);
      final content = raw.replaceAll(bracketRe, '').trim();
      if (matches.isEmpty && !hasWords) continue;
      final text = content.replaceAll(wordRe, '').trim();
      if (text.isEmpty) continue;
      final words = <LyricWord>[];
      if (hasWords) {
        final wm = wordRe.allMatches(content).toList();
        for (var i = 0; i < wm.length; i++) {
          final m = wm[i];
          final segStart = m.end;
          final segEnd = i + 1 < wm.length ? wm[i + 1].start : content.length;
          final seg = content.substring(segStart, segEnd).trimLeft();
          if (seg.trim().isEmpty) continue;
          final ms = _timeMs(m.group(1)!, m.group(2)!, m.group(3)) + offsetMs;
          final startMs = ms < 0 ? 0 : ms;
          words.add(
            LyricWord(
              time: Duration(milliseconds: startMs),
              text: seg,
            ),
          );
        }
        for (var i = 0; i + 1 < words.length; i++) {
          final end = words[i + 1].time;
          if (end > words[i].time) {
            words[i] = LyricWord(
              time: words[i].time,
              end: end,
              text: words[i].text,
            );
          }
        }
      }
      if (matches.isEmpty) {
        if (words.isEmpty) continue;
        out.add(
          LyricLine(time: words.first.time, text: text, words: words),
        );
        continue;
      }
      for (var i = 0; i < matches.length; i++) {
        final m = matches[i];
        final ms = _timeMs(m.group(1)!, m.group(2)!, m.group(3)) + offsetMs;
        out.add(
          LyricLine(
            time: Duration(milliseconds: ms < 0 ? 0 : ms),
            text: text,
            words: i == 0 ? words : const [],
          ),
        );
      }
    }
    out.sort((a, b) => a.time.compareTo(b.time));
    return out;
  }

  static int _timeMs(String minutes, String seconds, String? frac) {
    final m = int.parse(minutes);
    final s = int.parse(seconds);
    final f = frac ?? '0';
    final ms = int.parse(f.padRight(3, '0').substring(0, 3));
    return Duration(minutes: m, seconds: s, milliseconds: ms).inMilliseconds;
  }

  /// Parses a TTML document with a real XML parser into timed lines with
  /// word/syllable timing.
  ///
  /// `<p begin="..." end|dur="...">` is one line; child `<span begin="..."
  /// end|dur="...">` elements are its words. Plain text inside `<p>` without
  /// spans is kept as one untimed word (line still timed). Background-vocal
  /// spans (`ttm:role="x-bg"`) are skipped.
  static List<LyricLine> parseTtml(String ttml) {
    final out = <LyricLine>[];
    if (ttml.trim().isEmpty) return out;
    XmlDocument doc;
    try {
      doc = XmlDocument.parse(ttml);
    } catch (_) {
      return out;
    }
    for (final p in doc.descendants
        .whereType<XmlElement>()
        .where((e) => e.name.local == 'p')) {
      final begin = _ttmlTime(_xmlAttr(p, 'begin'));
      if (begin == null) continue;
      final endAttr = _ttmlTime(_xmlAttr(p, 'end'));
      final durAttr = _ttmlTime(_xmlAttr(p, 'dur'));
      final end = endAttr ??
          (durAttr != null && durAttr > Duration.zero ? begin + durAttr : Duration.zero);
      final spans = <XmlElement>[];
      void collect(XmlElement el) {
        for (final c in el.childElements) {
          if (c.name.local == 'span') {
            if (_xmlAttr(c, 'role') == 'x-bg') continue;
            spans.add(c);
          } else {
            collect(c);
          }
        }
      }

      collect(p);
      final words = <LyricWord>[];
      for (final s in spans) {
        final wBegin = _ttmlTime(_xmlAttr(s, 'begin'));
        final wEndAttr = _ttmlTime(_xmlAttr(s, 'end'));
        final wDur = _ttmlTime(_xmlAttr(s, 'dur'));
        final wEnd = wEndAttr ??
            (wDur != null && wDur > Duration.zero && wBegin != null
                ? wBegin + wDur
                : null);
        final text = s.innerText.replaceAll(RegExp(r'\s+'), ' ').trim();
        if (text.isEmpty) continue;
        if (wBegin != null) {
          words.add(
            LyricWord(
              time: wBegin,
              end: wEnd ?? Duration.zero,
              text: text,
            ),
          );
        } else if (words.isNotEmpty) {
          final last = words.removeLast();
          words.add(
            LyricWord(
              time: last.time,
              end: last.end,
              text: last.text + text,
            ),
          );
        } else {
          words.add(LyricWord(time: begin, end: end, text: text));
        }
      }
      // Fill missing word ends from the next word's start.
      for (var i = 0; i + 1 < words.length; i++) {
        if (words[i].end <= words[i].time &&
            words[i + 1].time > words[i].time) {
          words[i] = LyricWord(
            time: words[i].time,
            end: words[i + 1].time,
            text: words[i].text,
          );
        }
      }
      String text;
      if (words.isNotEmpty) {
        text = words.map((w) => w.text).join();
      } else {
        text = p.innerText;
      }
      text = text.replaceAll(RegExp(r'\s+'), ' ').trim();
      if (text.isEmpty) continue;
      out.add(
        LyricLine(
          time: begin,
          end: end > begin ? end : Duration.zero,
          text: text,
          words: words.isEmpty ? const [] : words,
        ),
      );
    }
    out.sort((a, b) => a.time.compareTo(b.time));
    return out;
  }

  static String? _xmlAttr(XmlElement el, String local) {
    for (final a in el.attributes) {
      if (a.name.local == local) return a.value;
    }
    return null;
  }

  /// TTML clock values: "hh:mm:ss.mmm", "mm:ss.mmm", "ss.mmm", "1.5s",
  /// "1500ms" and frame form "hh:mm:ss:ff" (30 fps).
  static Duration? _ttmlTime(String? raw) {
    if (raw == null) return null;
    final s = raw.trim().toLowerCase();
    if (s.isEmpty) return null;
    if (s.endsWith('ms')) {
      final v = double.tryParse(s.substring(0, s.length - 2).trim());
      return v == null ? null : Duration(milliseconds: v.round());
    }
    if (s.endsWith('s')) {
      final v = double.tryParse(s.substring(0, s.length - 1).trim());
      return v == null ? null : Duration(milliseconds: (v * 1000).round());
    }
    final parts = s.split(':');
    if (parts.isEmpty || parts.length > 4) return null;
    var seconds = 0.0;
    var multiplier = 1.0;
    for (var i = parts.length - 1; i >= 0; i--) {
      var part = parts[i];
      double? value;
      if (i == parts.length - 1 &&
          parts.length == 4 &&
          !part.contains('.') &&
          !part.contains(',')) {
        // Frames: hh:mm:ss:ff.
        final frames = double.tryParse(part);
        if (frames == null) return null;
        value = frames / 30.0;
      } else {
        value = double.tryParse(part.replaceAll(',', '.'));
      }
      if (value == null) return null;
      seconds += value * multiplier;
      multiplier *= 60;
    }
    return Duration(milliseconds: (seconds * 1000).round());
  }

  static String _clean(String s) =>
      s.replaceAll(RegExp(r'\(feat\.[^)]*\)', caseSensitive: false), '').trim();
}
