import 'package:flutter/foundation.dart';
import 'package:hive/hive.dart';

import './hive/safe_box.dart';
import './profiles/profile_sources.dart';

/// Default extension repos, seeded once on first run so a new user does not
/// have to find them. Every entry is a normal repo afterwards: the user can
/// remove it from its Sources screen and it stays removed.
abstract final class DefaultRepos {
  /// How many default extension repos the app seeds (2 JS, 2 CloudStream,
  /// 1 Aniyomi, 1 Mihon, 1 LNReader, 9 Mangayomi). Shown on the Profile page.
  static const int defaultExtensionCount = 16;

  /// Zangetsu JS repos (anime + movie sources for the Kurenai JS engine).
  static const String zangetsuOfficial =
      'https://raw.githubusercontent.com/Spyou/zangetsu-providers/main/index.json';
  static const String zangetsuExtra =
      'https://raw.githubusercontent.com/Spyou/Zangetsu-spyou-provider/main/index.json';

  /// CloudStream repos.
  static const String cloudstreamPhisher =
      'https://raw.githubusercontent.com/phisher98/cloudstream-extensions-phisher/refs/heads/builds/repo.json';
  static const String cloudstreamCncverse =
      'https://raw.githubusercontent.com/NivinCNC/CNCVerse-Cloud-Stream-Extension/refs/heads/builds/CNC.json';

  /// Aniyomi repo. Stored as the base directory (see AniyomiRepo.normalizeBase).
  static const String aniyomiYuzono =
      'https://raw.githubusercontent.com/yuzono/anime-repo/repo';

  /// Mihon repo. Stored as the base directory the fetcher appends indexes to.
  static const String mihonKeiyoushi =
      'https://github.com/keiyoushi/extensions/raw/repo';

  /// LNReader plugins index.
  static const String lnreader =
      'https://raw.githubusercontent.com/LNReader/lnreader-plugins/plugins/v3.0.0/.dist/plugins.min.json';

  /// Mangayomi repositories shown by default on the Sources page.
  ///
  /// Each is only a repository entry: nothing is installed automatically. A
  /// repository that is offline or gone shows its own error without hiding
  /// the others.
  static const String mangayomiM2k3a =
      'https://m2k3a.github.io/mangayomi-extensions/';
  static const String mangayomiMallyd11 =
      'https://raw.githubusercontent.com/Mallyd11/mangayomi-anime-extensions/main/';
  static const String mangayomiSwakshan =
      'https://raw.githubusercontent.com/Swakshan/mangayomi-swak-extensions/refs/heads/main/';
  static const String mangayomiForked =
      'https://raw.githubusercontent.com/mangayomi-forked/mangayomi-extensions/main/';
  static const String mangayomiMrandhawa14 =
      'https://raw.githubusercontent.com/mrandhawa14/mangayomi-extensions/main/';
  static const String mangayomiQuillDev =
      'https://raw.githubusercontent.com/QuillDev/mangayomi-extensions/main/anime_index.json';
  static const String mangayomiTympanicblock61 =
      'https://raw.githubusercontent.com/tympanicblock61/mangayomi-extensions/main/';
  static const String mangayomiVzpyr =
      'https://raw.githubusercontent.com/vzpyr/mangayomi/main/';
  static const String mangayomiIlNinja =
      'https://IlNinjaDiBattipaglia.github.io/mangayomi-extensions/index.json';

  static const List<String> mangayomiRepositories = [
    mangayomiM2k3a,
    mangayomiMallyd11,
    mangayomiSwakshan,
    mangayomiForked,
    mangayomiMrandhawa14,
    mangayomiQuillDev,
    mangayomiTympanicblock61,
    mangayomiVzpyr,
    mangayomiIlNinja,
  ];

  static const String _seededKey = 'defaultReposSeededV1';
  static const String _mangayomiSeededKey = 'defaultMangayomiReposSeededV2';
  static const String _prefsBox = 'app_prefs';

  /// Seed the URL-only repos (Aniyomi, Mihon, LNReader) synchronously into
  /// their Hive boxes. Returns true when this was the first seeding run.
  ///
  /// These three ecosystems only store the URL; the index is fetched when
  /// the user opens the Sources screen. The fetch-based repos (Kurenai JS,
  /// CloudStream, Mangayomi) are seeded by [seedFetchedRepos] because they
  /// need a network call and must never block boot.
  static Future<bool> seedUrlRepos(ProfileSources? owners) async {
    if (!Hive.isBoxOpen(_prefsBox)) {
      await openBoxSafely(_prefsBox);
    }
    final prefs = Hive.box<dynamic>(_prefsBox);
    if (prefs.get(_seededKey) == true) return false;

    Future<void> seedStringBox(String boxName, String url, String ns) async {
      if (!Hive.isBoxOpen(boxName)) {
        await openBoxSafely<String>(boxName);
      }
      final box = Hive.box<String>(boxName);
      final existed = box.values.contains(url);
      if (!existed) await box.add(url);
      await owners?.addOwner(ns, url, alreadyOnDevice: existed);
    }

    await seedStringBox(
      'aniyomi_repos',
      aniyomiYuzono,
      ProfileSources.nsAniRepo,
    );
    await seedStringBox(
      'mihon_repos',
      mihonKeiyoushi,
      ProfileSources.nsMihonRepo,
    );
    await seedStringBox('lnreader_repos', lnreader, ProfileSources.nsLnrRepo);
    await prefs.put(_seededKey, true);
    return true;
  }

  /// Seed the fetch-based repos. Each one is best-effort alone: a network
  /// failure leaves that repo out and the rest still seed. Call in a
  /// guarded microtask after boot.
  static Future<void> seedFetchedRepos({
    required Future<void> Function(String url) addJsRepo,
    required Future<void> Function(String url) addCloudStreamRepo,
    required Future<void> Function(Uri url) seedMangayomiRepo,
    required bool Function(String url) hasJsRepo,
    required bool Function(String url) hasCloudStreamRepo,
    required bool Function(Uri url) hasMangayomiRepo,
  }) async {
    Future<void> one(Future<void> Function() run) async {
      try {
        await run();
      } catch (e) {
        debugPrint('[default-repos] seed step failed (non-fatal): $e');
      }
    }

    for (final url in const [zangetsuOfficial, zangetsuExtra]) {
      if (!hasJsRepo(url)) await one(() => addJsRepo(url));
    }
    for (final url in const [cloudstreamPhisher, cloudstreamCncverse]) {
      if (!hasCloudStreamRepo(url)) await one(() => addCloudStreamRepo(url));
    }
    // Mangayomi default repositories are saved locally without a network
    // call, so the Sources page shows them immediately. A one-time marker
    // keeps a repository the user removed from coming back.
    if (Hive.isBoxOpen(_prefsBox)) {
      final prefs = Hive.box<dynamic>(_prefsBox);
      if (prefs.get(_mangayomiSeededKey) != true) {
        for (final raw in mangayomiRepositories) {
          final uri = Uri.parse(raw);
          if (!hasMangayomiRepo(uri)) {
            await one(() => seedMangayomiRepo(uri));
          }
        }
        await one(() => prefs.put(_mangayomiSeededKey, true).then((_) {}));
      }
    }
  }
}
