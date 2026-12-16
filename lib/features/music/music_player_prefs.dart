import 'package:flutter/foundation.dart';
import 'package:hive/hive.dart';

/// Player look and layout choices, stored in the shared app_prefs box.
///
/// Mirrors the Metrolist player settings:
///  - style: default (Material 3 Expressive) or classic
///  - background: default, blur or gradient (from album art)
///  - buttons: default or secondary
///  - slider: default, squiggly or slim
///  - actionsAtBottom: extra actions row under Like / Share (opt-in)
class MusicPlayerPrefs {
  MusicPlayerPrefs._();

  static const String boxName = 'app_prefs';
  static const String _styleKey = 'musicPlayerStyle';
  static const String _bgKey = 'musicPlayerBackground';
  static const String _buttonsKey = 'musicPlayerButtons';
  static const String _sliderKey = 'musicPlayerSlider';
  static const String _bottomKey = 'musicPlayerActionsAtBottom';

  static const String styleDefault = 'default';
  static const String styleClassic = 'classic';

  static const String bgDefault = 'default';
  static const String bgBlur = 'blur';
  static const String bgGradient = 'gradient';

  static const String buttonsDefault = 'default';
  static const String buttonsSecondary = 'secondary';

  static const String sliderDefault = 'default';
  static const String sliderSquiggly = 'squiggly';
  static const String sliderSlim = 'slim';

  /// Bumped on every change so open players and the settings page rebuild.
  static final ValueNotifier<int> revision = ValueNotifier<int>(0);

  static Box? get _box => Hive.isBoxOpen(boxName) ? Hive.box(boxName) : null;

  static String _read(String key, String fallback, List<String> allowed) {
    final v = _box?.get(key);
    return v is String && allowed.contains(v) ? v : fallback;
  }

  static Future<void> _write(String key, Object value) async {
    final box = _box;
    if (box == null) return;
    await box.put(key, value);
    revision.value++;
  }

  static String get style =>
      _read(_styleKey, styleDefault, const [styleDefault, styleClassic]);
  static Future<void> setStyle(String v) =>
      _write(_styleKey, v == styleClassic ? styleClassic : styleDefault);

  static String get background =>
      _read(_bgKey, bgDefault, const [bgDefault, bgBlur, bgGradient]);
  static Future<void> setBackground(String v) => _write(
    _bgKey,
    const [bgDefault, bgBlur, bgGradient].contains(v) ? v : bgDefault,
  );

  static String get buttons => _read(_buttonsKey, buttonsDefault, const [
    buttonsDefault,
    buttonsSecondary,
  ]);
  static Future<void> setButtons(String v) => _write(
    _buttonsKey,
    v == buttonsSecondary ? buttonsSecondary : buttonsDefault,
  );

  static String get slider => _read(_sliderKey, sliderDefault, const [
    sliderDefault,
    sliderSquiggly,
    sliderSlim,
  ]);
  static Future<void> setSlider(String v) => _write(
    _sliderKey,
    const [sliderDefault, sliderSquiggly, sliderSlim].contains(v)
        ? v
        : sliderDefault,
  );

  static bool get actionsAtBottom => _box?.get(_bottomKey) == true;
  static Future<void> setActionsAtBottom(bool v) => _write(_bottomKey, v);
}
