import 'package:flutter_test/flutter_test.dart';
import 'package:kurenai/features/music/music_lyrics.dart';

void main() {
  test('parseLrc handles plain lines, multiple timestamps and offset', () {
    const lrc = '[offset:500]\n[00:10.00][00:30.50]Hello\n[00:12.25]World';
    final lines = MusicLyricsApi.parseLrc(lrc);
    expect(lines.length, 3);
    expect(lines[0].time, const Duration(milliseconds: 10500));
    expect(lines[0].text, 'Hello');
    expect(lines[1].time, const Duration(milliseconds: 12750));
    expect(lines[1].text, 'World');
    expect(lines[2].time, const Duration(milliseconds: 31000));
    expect(lines[2].text, 'Hello');
  });

  test('parseLrc keeps Enhanced LRC word timestamps and end times', () {
    const lrc =
        '[00:10.00]<00:10.00>Hello <00:10.60>big <00:11.20>world\n'
        '[00:13.00]Next line';
    final lines = MusicLyricsApi.parseLrc(lrc);
    expect(lines.length, 2);
    expect(lines[0].text, 'Hello big world');
    expect(lines[0].words.length, 3);
    expect(lines[0].words[0].time, const Duration(seconds: 10));
    expect(lines[0].words[0].end, const Duration(milliseconds: 10600));
    expect(lines[0].words[1].text.trim(), 'big');
    expect(lines[0].words[2].time, const Duration(milliseconds: 11200));
    expect(lines[1].words, isEmpty);
  });

  test('parseTtml reads namespaced TTML with end and dur', () {
    const ttml = '''
<tt xmlns="http://www.w3.org/ns/ttml" xmlns:ttm="http://www.w3.org/ns/ttml#metadata">
  <body><div>
    <p begin="00:00:01.000" end="00:00:03.000">
      <span begin="00:00:01.000" end="00:00:01.500">Hel</span><span begin="00:00:01.500" end="00:00:02.000">lo</span>
    </p>
    <p begin="00:00:04.000" dur="2s">Plain line</p>
    <p begin="00:00:07.000" end="00:00:09.000"><span ttm:role="x-bg" begin="00:00:07.000">(ooh)</span><span begin="00:00:07.000" end="00:00:08.000">Main</span></p>
  </div></body>
</tt>''';
    final lines = MusicLyricsApi.parseTtml(ttml);
    expect(lines.length, 3);
    expect(lines[0].text, 'Hello');
    expect(lines[0].words.length, 2);
    expect(lines[0].words[0].end, const Duration(milliseconds: 1500));
    expect(lines[1].time, const Duration(seconds: 4));
    expect(lines[1].end, const Duration(seconds: 6));
    expect(lines[1].words, isEmpty);
    expect(lines[2].text, 'Main');
    expect(lines[2].words.length, 1);
  });

  test('parseTtml rejects malformed markup without throwing', () {
    expect(MusicLyricsApi.parseTtml('<tt><p begin="00:01">x'), isEmpty);
    expect(MusicLyricsApi.parseTtml(''), isEmpty);
  });

  test('LyricsTiming applies offset to seek and active line', () {
    const lyrics = MusicLyrics(
      lines: [
        LyricLine(time: Duration(seconds: 10), text: 'a'),
        LyricLine(time: Duration(seconds: 20), text: 'b'),
      ],
      source: 'test',
      synced: true,
    );
    // Positive offset: lyrics appear later, so line 10s plays at 10.5s.
    expect(
      LyricsTiming.seekPosition(const Duration(seconds: 10), 500),
      const Duration(milliseconds: 10500),
    );
    expect(
      LyricsTiming.seekPosition(const Duration(seconds: 1), -500),
      const Duration(milliseconds: 500),
    );
    expect(
      LyricsTiming.seekPosition(const Duration(milliseconds: 100), -500),
      Duration.zero,
    );
    final display = LyricsTiming.displayPosition(
      const Duration(milliseconds: 10500),
      500,
    );
    expect(LyricsTiming.activeIndex(lyrics, display), 0);
    expect(
      LyricsTiming.activeIndex(
        lyrics,
        LyricsTiming.displayPosition(
          const Duration(milliseconds: 20500),
          500,
        ),
      ),
      1,
    );
  });

  test('word activity stops at the word end', () {
    const line = LyricLine(
      time: Duration(seconds: 1),
      text: 'ab cd',
      words: [
        LyricWord(
          time: Duration(seconds: 1),
          end: Duration(milliseconds: 1500),
          text: 'ab ',
        ),
        LyricWord(
          time: Duration(milliseconds: 1500),
          end: Duration(milliseconds: 2000),
          text: 'cd',
        ),
      ],
    );
    int activeAt(int ms) => LyricsTiming.activeWordIndex(
      line,
      ms,
      lineEndMs: 3000,
    );
    expect(activeAt(999), -1);
    expect(activeAt(1000), 0);
    expect(activeAt(1499), 0);
    expect(activeAt(1500), 1);
    expect(activeAt(2000), -1);
  });

  test('MusicLyrics cache metadata survives serialization', () {
    const lyrics = MusicLyrics(
      lines: [LyricLine(time: Duration(seconds: 1), text: 'x')],
      source: 'LRCLIB',
      synced: true,
      cachedAtMs: 123456,
      matchBasis: 'lrclib:search',
    );
    final back = MusicLyrics.fromMap(lyrics.toMap());
    expect(back, isNotNull);
    expect(back!.cachedAtMs, 123456);
    expect(back.matchBasis, 'lrclib:search');
  });
}
