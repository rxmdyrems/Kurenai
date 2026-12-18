import 'package:flutter/foundation.dart';
import 'package:hive/hive.dart';

import '../../core/hive/safe_box.dart';
import '../../core/ui/music_mode_pref.dart';

/// Music feature preferences. Music is off by default and must be enabled in
/// Settings, where it is labelled BETA. All values are local to the device.
class MusicPrefs {
  MusicPrefs._();

  static const String boxName = 'app_prefs';
  static const String _enabledKey = 'musicEnabled';
  static const String _countryKey = 'musicDiscoveryCountry';

  static final ValueNotifier<int> revision = ValueNotifier<int>(0);

  static Future<void> init() async {
    if (!Hive.isBoxOpen(boxName)) await openBoxSafely(boxName);
  }

  static Box? get _box => Hive.isBoxOpen(boxName) ? Hive.box(boxName) : null;

  static bool get enabled => _box?.get(_enabledKey) == true;

  static Future<void> setEnabled(bool value) async {
    final box = _box;
    if (box == null) return;
    await box.put(_enabledKey, value);
    if (!value) await MusicModePref.setEnabled(false);
    revision.value++;
  }

  /// Manual discovery country (ISO 3166-1 alpha-2). Empty means automatic.
  static String get country {
    final raw = _box?.get(_countryKey);
    if (raw is! String) return '';
    final code = raw.trim().toUpperCase();
    return code.length == 2 ? code : '';
  }

  static Future<void> setCountry(String code) async {
    final box = _box;
    if (box == null) return;
    final clean = code.trim().toUpperCase();
    await box.put(_countryKey, clean.length == 2 ? clean : '');
    revision.value++;
  }

  static String get deviceCountry {
    final code =
        (PlatformDispatcher.instance.locale.countryCode ?? '')
            .trim()
            .toUpperCase();
    return code.length == 2 ? code : 'US';
  }

  /// The country used for discovery: manual choice, then device region, then US.
  static String get effectiveCountry =>
      country.isNotEmpty ? country : deviceCountry;

  static String labelFor(String code) {
    if (code.isEmpty) return 'Auto ($deviceCountry)';
    return '$code · ${countryName(code)}';
  }

  static const List<(String, String)> countries = [
    ('US', 'United States'),
    ('GB', 'United Kingdom'),
    ('CA', 'Canada'),
    ('AU', 'Australia'),
    ('IN', 'India'),
    ('ID', 'Indonesia'),
    ('PH', 'Philippines'),
    ('SG', 'Singapore'),
    ('MY', 'Malaysia'),
    ('TH', 'Thailand'),
    ('VN', 'Vietnam'),
    ('JP', 'Japan'),
    ('KR', 'South Korea'),
    ('CN', 'China'),
    ('TW', 'Taiwan'),
    ('HK', 'Hong Kong'),
    ('DE', 'Germany'),
    ('FR', 'France'),
    ('IT', 'Italy'),
    ('ES', 'Spain'),
    ('PT', 'Portugal'),
    ('NL', 'Netherlands'),
    ('SE', 'Sweden'),
    ('NO', 'Norway'),
    ('DK', 'Denmark'),
    ('PL', 'Poland'),
    ('TR', 'Turkey'),
    ('RU', 'Russia'),
    ('UA', 'Ukraine'),
    ('BR', 'Brazil'),
    ('MX', 'Mexico'),
    ('AR', 'Argentina'),
    ('CL', 'Chile'),
    ('CO', 'Colombia'),
    ('PE', 'Peru'),
    ('NG', 'Nigeria'),
    ('GH', 'Ghana'),
    ('KE', 'Kenya'),
    ('ZA', 'South Africa'),
    ('EG', 'Egypt'),
    ('SA', 'Saudi Arabia'),
    ('AE', 'United Arab Emirates'),
    ('IL', 'Israel'),
    ('PK', 'Pakistan'),
    ('BD', 'Bangladesh'),
    ('LK', 'Sri Lanka'),
    ('NP', 'Nepal'),
    ('NZ', 'New Zealand'),
  ];

  static String countryName(String code) {
    for (final entry in countries) {
      if (entry.$1 == code) return entry.$2;
    }
    return code;
  }
}
