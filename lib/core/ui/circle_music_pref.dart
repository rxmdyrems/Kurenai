import 'package:flutter/foundation.dart';
import 'package:hive/hive.dart';

import '../hive/safe_box.dart';
import 'nav_prefs.dart';

/// Whether Music appears in the centre-circle menu (Settings → Navigation).
///
/// Music is not a dock tab. It is the first line of the circle menu, above
/// Anime, and this switch turns it off. The value is stored in the `nav_prefs`
/// box beside the dock tabs, and [revision] lets the shell rebuild.
class CircleMusicPref {
  CircleMusicPref._();

  static const String boxName = NavPrefs.boxName;
  static const String _key = 'circleMusic';

  static final ValueNotifier<int> revision = ValueNotifier<int>(0);

  static Future<void> init() async {
    if (!Hive.isBoxOpen(boxName)) {
      await openBoxSafely(boxName);
    }
  }

  static Box? get _boxOrNull =>
      Hive.isBoxOpen(boxName) ? Hive.box(boxName) : null;

  static bool get shown => _boxOrNull?.get(_key) != false;

  static Future<void> setShown(bool value) async {
    if (value == shown) return;
    final box = _boxOrNull;
    if (box == null) return;
    await box.put(_key, value);
    revision.value++;
  }
}
