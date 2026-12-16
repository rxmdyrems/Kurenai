import 'package:flutter/material.dart';

import '../../core/theme/app_colors.dart';
import '../../core/theme/app_text.dart';
import '../../core/ui/settings_widgets.dart';
import '../music/music_player_prefs.dart';

/// Settings → Appearance → Player style.
///
/// Mirrors Metrolist's music player choices: layout (Default / Classic),
/// background, button style, slider style and the opt-in bottom actions row.
class MusicPlayerSettingsScreen extends StatefulWidget {
  const MusicPlayerSettingsScreen({super.key});

  @override
  State<MusicPlayerSettingsScreen> createState() =>
      _MusicPlayerSettingsScreenState();
}

class _MusicPlayerSettingsScreenState extends State<MusicPlayerSettingsScreen> {
  Future<void> _pick(String kind, String value) async {
    switch (kind) {
      case 'style':
        await MusicPlayerPrefs.setStyle(value);
      case 'bg':
        await MusicPlayerPrefs.setBackground(value);
      case 'buttons':
        await MusicPlayerPrefs.setButtons(value);
      case 'slider':
        await MusicPlayerPrefs.setSlider(value);
      case 'bottom':
        await MusicPlayerPrefs.setActionsAtBottom(value == 'on');
    }
    if (mounted) setState(() {});
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: AppColors.bg,
      appBar: settingsAppBar('Player style'),
      body: ListView(
        padding: const EdgeInsets.only(top: 4, bottom: 32),
        children: [
          SettingsSectionLabel('Layout', first: true),
          _blurb('How the music player looks when you tap the mini player.'),
          const SizedBox(height: 10),
          _choices('style', MusicPlayerPrefs.style, const [
            ('default', 'Default', 'Material 3 Expressive player'),
            ('classic', 'Classic', 'The older, simpler layout'),
          ]),
          SettingsSectionLabel('Background'),
          _blurb('Behind the album artwork in the full player.'),
          const SizedBox(height: 10),
          _choices('bg', MusicPlayerPrefs.background, const [
            ('default', 'Default', 'App background colour'),
            ('blur', 'Blur', 'Blurred album art'),
            ('gradient', 'Gradient', 'Colour gradient from the album art'),
          ]),
          SettingsSectionLabel('Buttons'),
          const SizedBox(height: 10),
          _choices('buttons', MusicPlayerPrefs.buttons, const [
            ('default', 'Default', 'Filled accent buttons'),
            ('secondary', 'Secondary', 'Tonal surface buttons'),
          ]),
          SettingsSectionLabel('Slider'),
          const SizedBox(height: 10),
          _choices('slider', MusicPlayerPrefs.slider, const [
            ('default', 'Default', 'Material slider'),
            ('squiggly', 'Squiggly', 'Wavy line that moves while playing'),
            ('slim', 'Slim', 'Thin minimal line'),
          ]),
          SettingsSectionLabel('Actions at bottom'),
          SettingsCard(
            children: [
              SettingsTile(
                icon: Icons.queue_music_rounded,
                title: 'Actions at bottom',
                subtitle:
                    'Show queue, lyrics and extra actions under Like and Share',
                trailing: Switch.adaptive(
                  value: MusicPlayerPrefs.actionsAtBottom,
                  activeThumbColor: AppColors.accent,
                  onChanged: (v) => _pick('bottom', v ? 'on' : 'off'),
                ),
                onTap: () => _pick(
                  'bottom',
                  MusicPlayerPrefs.actionsAtBottom ? 'off' : 'on',
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _blurb(String text) => Padding(
    padding: const EdgeInsets.fromLTRB(16, 0, 16, 2),
    child: Text(text, style: AppText.caption.copyWith(height: 1.35)),
  );

  Widget _choices(
    String kind,
    String current,
    List<(String, String, String)> options,
  ) {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16),
      child: Wrap(
        spacing: 10,
        runSpacing: 10,
        children: [
          for (final (id, label, desc) in options)
            _ChoiceCard(
              key: ValueKey('music-player-$kind-$id'),
              label: label,
              description: desc,
              selected: current == id,
              onTap: () => _pick(kind, id),
            ),
        ],
      ),
    );
  }
}

class _ChoiceCard extends StatelessWidget {
  const _ChoiceCard({
    super.key,
    required this.label,
    required this.description,
    required this.selected,
    required this.onTap,
  });

  final String label;
  final String description;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      button: true,
      selected: selected,
      child: Material(
        color: Color.lerp(
          AppColors.surface,
          AppColors.accent,
          selected ? 0.14 : 0.0,
        ),
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(16),
          side: BorderSide(
            color: selected ? AppColors.accent : AppColors.hairline,
            width: selected ? 2 : 1,
          ),
        ),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: selected ? null : onTap,
          child: SizedBox(
            width: 156,
            child: Padding(
              padding: const EdgeInsets.fromLTRB(12, 12, 12, 12),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  Row(
                    children: [
                      if (selected) ...[
                        Icon(
                          Icons.check_circle_rounded,
                          size: 16,
                          color: AppColors.accent,
                        ),
                        const SizedBox(width: 5),
                      ],
                      Expanded(
                        child: Text(
                          label,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: AppText.body.copyWith(
                            color: selected
                                ? AppColors.accent
                                : AppColors.textPrimary,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 4),
                  Text(
                    description,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: AppText.caption.copyWith(
                      color: AppColors.textTertiary,
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
