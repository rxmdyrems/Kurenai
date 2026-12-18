import 'package:flutter/material.dart';

import '../../core/theme/app_colors.dart';
import '../../core/theme/app_text.dart';
import '../../core/ui/settings_widgets.dart';
import '../music/music_prefs.dart';

/// Settings → Music discovery country. Discovery and trending rows use this
/// country. Choosing Auto follows the device region, then falls back to US.
class MusicCountryScreen extends StatefulWidget {
  const MusicCountryScreen({super.key});

  @override
  State<MusicCountryScreen> createState() => _MusicCountryScreenState();
}

class _MusicCountryScreenState extends State<MusicCountryScreen> {
  Future<void> _select(String code) async {
    await MusicPrefs.setCountry(code);
    if (mounted) setState(() {});
  }

  Widget _row(String code, String label) {
    final selected = MusicPrefs.country == code;
    return ListTile(
      title: Text(label, style: AppText.body),
      trailing: selected
          ? Icon(Icons.check_rounded, color: AppColors.accent)
          : null,
      onTap: () => _select(code),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: AppColors.bg,
      appBar: settingsAppBar('Music discovery country'),
      body: ListView(
        padding: const EdgeInsets.only(top: 6, bottom: 32),
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(20, 4, 20, 10),
            child: Text(
              'Trending, new releases and local picks use this country. '
              'No location permission is needed.',
              style: AppText.caption.copyWith(height: 1.35),
            ),
          ),
          SettingsCard(
            children: [
              _row('', 'Auto (${MusicPrefs.deviceCountry})'),
              for (final entry in MusicPrefs.countries)
                _row(entry.$1, '${entry.$1} · ${entry.$2}'),
            ],
          ),
        ],
      ),
    );
  }
}
