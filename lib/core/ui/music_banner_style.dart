import 'package:flutter/foundation.dart';
import 'package:hive/hive.dart';

/// One selectable Music banner shape. Mirrors [BannerStyle] (Home banner):
/// same three ids, same persisted-in-app_prefs pattern, separate key.
class MusicBannerStyleOption {
  const MusicBannerStyleOption({
    required this.id,
    required this.label,
    required this.blurb,
  });

  /// Persisted — never rename.
  final String id;
  final String label;
  final String blurb;
}

/// Which banner the Music home draws at the top. Editable in Settings →
/// Icon, splash & banner, next to the Home banner picker.
class MusicBannerStyle {
  MusicBannerStyle._();

  static const String boxName = 'app_prefs';
  static const String _key = 'musicBannerStyle';

  static const String defaultId = 'edge';
  static const String panelsId = 'panels';
  static const String edgeId = 'edge';
  static const String cardId = 'card';

  static const List<MusicBannerStyleOption> options = [
    MusicBannerStyleOption(id: edgeId, label: 'Edge', blurb: 'Full-width artwork'),
    MusicBannerStyleOption(id: cardId, label: 'Card', blurb: 'Inset artwork card'),
    MusicBannerStyleOption(id: panelsId, label: 'Panels', blurb: 'A collage of covers'),
  ];

  static String get selectedId {
    if (!Hive.isBoxOpen(boxName)) return defaultId;
    final v = Hive.box(boxName).get(_key);
    if (v is String && options.any((o) => o.id == v)) return v;
    return defaultId;
  }

  static final ValueNotifier<String> current = ValueNotifier<String>(selectedId);

  static Future<void> select(String id) async {
    if (!options.any((o) => o.id == id)) return;
    if (!Hive.isBoxOpen(boxName)) return;
    await Hive.box(boxName).put(_key, id);
    current.value = id;
  }
}
