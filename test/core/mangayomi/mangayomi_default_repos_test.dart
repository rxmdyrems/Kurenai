import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:kurenai/core/default_repos.dart';
import 'package:kurenai_source_bridge/kurenai_source_bridge.dart';

void main() {
  test('default repositories include every requested Mangayomi repository', () {
    expect(DefaultRepos.mangayomiRepositories, hasLength(9));
    expect(
      DefaultRepos.mangayomiRepositories,
      containsAll([
        'https://m2k3a.github.io/mangayomi-extensions/',
        'https://raw.githubusercontent.com/Mallyd11/mangayomi-anime-extensions/main/',
        'https://raw.githubusercontent.com/Swakshan/mangayomi-swak-extensions/refs/heads/main/',
        'https://raw.githubusercontent.com/mangayomi-forked/mangayomi-extensions/main/',
        'https://raw.githubusercontent.com/mrandhawa14/mangayomi-extensions/main/',
        'https://raw.githubusercontent.com/QuillDev/mangayomi-extensions/main/anime_index.json',
        'https://raw.githubusercontent.com/tympanicblock61/mangayomi-extensions/main/',
        'https://raw.githubusercontent.com/vzpyr/mangayomi/main/',
        'https://IlNinjaDiBattipaglia.github.io/mangayomi-extensions/index.json',
      ]),
    );
  });

  test('ensureRepository stores a URL offline and prevents duplicates', () async {
    final dir = await Directory.systemTemp.createTemp('mg-offline-seed');
    addTearDown(() async {
      if (await dir.exists()) await dir.delete(recursive: true);
    });
    var requests = 0;
    final client = MockClient((request) async {
      requests++;
      return http.Response('', 404);
    });
    final service = MangayomiExtensionService(dir, client: client);
    final indexUrl = Uri.parse(
      'https://IlNinjaDiBattipaglia.github.io/mangayomi-extensions/index.json',
    );
    final base = Uri.parse(
      'https://IlNinjaDiBattipaglia.github.io/mangayomi-extensions/',
    );
    await service.ensureRepository(indexUrl);
    await service.ensureRepository(base);
    expect(requests, 0);
    expect(await service.repositories(), [base]);
    service.dispose();
    client.close();
  });

  test('legacy anime.json / manga.json / novel.json indexes are supported', () async {
    final dir = await Directory.systemTemp.createTemp('mg-legacy-index');
    addTearDown(() async {
      if (await dir.exists()) await dir.delete(recursive: true);
    });
    final client = MockClient((request) async {
      final name = request.url.pathSegments.last;
      if (name == 'anime.json') {
        return http.Response(
          jsonEncode([
            {
              'id': 11,
              'name': 'LegacyAnime',
              'baseUrl': 'https://anime.example.com',
              'sourceCodeUrl': 'https://repo.example.com/anime.js',
              'version': '1',
              'itemType': 1,
              'sourceCodeLanguage': 1,
              'lang': 'en',
            },
          ]),
          200,
        );
      }
      if (name == 'novel.json') {
        return http.Response(
          jsonEncode([
            {
              'id': 12,
              'name': 'LegacyNovel',
              'baseUrl': 'https://novel.example.com',
              'sourceCodeUrl': 'https://repo.example.com/novel.js',
              'version': '1',
              'itemType': 2,
              'sourceCodeLanguage': 1,
              'lang': 'en',
            },
          ]),
          200,
        );
      }
      return http.Response('', 404);
    });
    final service = MangayomiExtensionService(dir, client: client);
    final sources = await service.refreshRepository(
      Uri.parse('https://raw.githubusercontent.com/vzpyr/mangayomi/main/'),
    );
    expect(
      sources.map((s) => s.contentType),
      containsAll([MangayomiContentType.video, MangayomiContentType.novel]),
    );
    service.dispose();
    client.close();
  });
}
