import 'package:flutter/foundation.dart';
import 'package:hive/hive.dart';

import './hive/safe_box.dart';
import './profiles/profile_sources.dart';

/// Default extension repos, seeded once on first run so a new user does not
/// have to find them. Every entry is a normal repo afterwards: the user can
/// remove it from its Sources screen and it stays removed.
abstract final class DefaultRepos {
  /// How many default extension repos the app seeds (2 JS, 2 CloudStream,
  /// 1 Aniyomi, 1 Mihon, 1 LNReader, 1 Mangayomi). Shown on the Profile page.
  static const int defaultExtensionCount = 8;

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

  /// Mangayomi index that also works in this app.
  static const String mangayomiM2k3a =
      'https://m2k3a.github.io/mangayomi-extensions/index.json';

  static const String _seededKey = 'defaultReposSeededV1';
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
    required Future<void> Function(Uri url) addMangayomiRepo,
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
    final mg = Uri.parse(mangayomiM2k3a);
    if (!hasMangayomiRepo(mg)) await one(() => addMangayomiRepo(mg));
  }
}
