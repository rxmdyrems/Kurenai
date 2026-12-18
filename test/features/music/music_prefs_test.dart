import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:hive/hive.dart';
import 'package:kurenai/features/music/music_prefs.dart';

void main() {
  late Directory dir;

  setUp(() async {
    dir = await Directory.systemTemp.createTemp('kurenai-music-prefs');
    Hive.init(dir.path);
    await Hive.openBox<dynamic>(MusicPrefs.boxName);
    await MusicPrefs.init();
  });

  tearDown(() async {
    await Hive.close();
    if (await dir.exists()) await dir.delete(recursive: true);
  });

  test('music is disabled by default and persists enablement', () async {
    expect(MusicPrefs.enabled, isFalse);
    await MusicPrefs.setEnabled(true);
    expect(MusicPrefs.enabled, isTrue);
    await MusicPrefs.setEnabled(false);
    expect(MusicPrefs.enabled, isFalse);
  });

  test('discovery country can be set manually and cleared to auto', () async {
    expect(MusicPrefs.country, isEmpty);
    expect(MusicPrefs.effectiveCountry, MusicPrefs.deviceCountry);
    await MusicPrefs.setCountry('in');
    expect(MusicPrefs.country, 'IN');
    expect(MusicPrefs.effectiveCountry, 'IN');
    await MusicPrefs.setCountry('');
    expect(MusicPrefs.country, isEmpty);
    expect(MusicPrefs.effectiveCountry, MusicPrefs.deviceCountry);
  });
}
