import 'package:flutter/foundation.dart';
import 'package:hive/hive.dart';

import '../hive/safe_box.dart';

/// Local diagnostics preferences.
///
/// Diagnostic logs stay on the device by default. Remote crash and log
/// reporting are optional and only turn on after explicit consent.
class DiagnosticsPrefs {
  DiagnosticsPrefs._();

  static const String boxName = 'app_prefs';
  static const String _remoteKey = 'diagnosticsRemoteConsent';

  static final ValueNotifier<int> revision = ValueNotifier<int>(0);

  static Future<void> init() async {
    if (!Hive.isBoxOpen(boxName)) await openBoxSafely(boxName);
  }

  static Box? get _box => Hive.isBoxOpen(boxName) ? Hive.box(boxName) : null;

  static bool get remoteConsent => _box?.get(_remoteKey) == true;

  static Future<void> setRemoteConsent(bool value) async {
    final box = _box;
    if (box == null) return;
    await box.put(_remoteKey, value);
    revision.value++;
  }
}
