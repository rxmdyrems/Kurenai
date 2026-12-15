import 'package:flutter/foundation.dart';
import 'package:hive/hive.dart';

import '../hive/safe_box.dart';
import 'nav_prefs.dart';

/// Whether the Home tab is showing the Music home instead of video rows.
///
/// Picking Music in the centre menu or mode bar turns this on, and Home
/// draws the music home in place (no separate pushed page). Picking any
/// other content mode turns it off. Stored in the `nav_prefs` box beside the
/// dock tabs, and [revision] lets Home rebuild.
class MusicModePref {
  MusicModePref._();

  static const String boxName = NavPrefs.boxName;
  static const String _key = 'musicMode';

  static final ValueNotifier<int> revision = ValueNotifier<int>(0);

  static Future<void> init() async {
    if (!Hive.isBoxOpen(boxName)) {
      await openBoxSafely(boxName);
    }
  }

  static Box? get _boxOrNull =>
      Hive.isBoxOpen(boxName) ? Hive.box(boxName) : null;

  static bool get enabled => _boxOrNull?.get(_key) == true;

  static Future<void> setEnabled(bool value) async {
    if (value == enabled) return;
    final box = _boxOrNull;
    if (box == null) return;
    await box.put(_key, value);
    revision.value++;
  }
}
