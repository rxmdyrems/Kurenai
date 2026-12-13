# Kurenai migration status

**Status:** Brand assets and app integrations are updated on `migration/kurenai-phase2`. This is not a release. Flutter tests, analysis, and APK packaging could not run in the current sandbox because the Flutter/Dart and Android SDK toolchains are absent.

## Completed branding work

- Built a production asset library under `assets/branding/kurenai/`: standalone lotus, wordmark, horizontal and circular logo masters; transparent mascot and five individual expression PNGs; app-icon masters; palette data; and repeatable export/validation scripts.
- Replaced active Flutter splash, onboarding, empty-state, app-icon previews, English and translated UI copy, export labels, notification defaults, and remaining direct app-name fallbacks with Kurenai branding.
- Regenerated Android launcher/adaptive icons and every iOS AppIcon catalog image. Updated iOS display and permission text, Remote Activity labels, Discord fallbacks, and the app display name.
- Updated the app manifest to register new Kurenai deep links. Kept legacy Zangetsu link schemes, Android component/resource names, persistent app-icon and splash-style IDs, backup format marker, package IDs, method-channel names, and stored settings keys where they are compatibility identifiers.
- New backup and download exports use Kurenai names. The old public backup folder remains a read path so older exports remain discoverable. The inherited Telegram link was removed; the community sheet remains hidden until a Kurenai-owned invite is configured.
- Updated README, contribution, security, and asset-library documentation. Removed unused inherited logo artwork and the obsolete logo-parser test.

## Validation completed

- `render_assets.py` completed and regenerated the logo, palette, Flutter icon assets, Android launcher resources, and iOS icon catalog.
- `validate_assets.py` passed **157** static checks for image alpha and dimensions, vector parsing, Dart asset references, localization JSON, Android XML, iOS icon sizes/opacity, and iOS plist branding.
- Python byte-compilation of both asset tools passed. `git diff --check` passed.
- The current sandbox has no `flutter`, `dart`, or `sdkmanager` executable. `ANDROID_HOME` and `ANDROID_SDK_ROOT` are unset. Therefore `flutter test`, `flutter analyze`, and `flutter build apk --debug` cannot run here. No APK was built or represented as new.

A prior environment run recorded 5,353 passing tests, 111 failures, and 3 skipped tests; the analyzer reported 335 issues with no normalized delta from its then-current baseline. Those results predate this brand pass and were not rerun here. The 111 failures remain unresolved until a Flutter-enabled environment runs the updated suite.

## Remaining blockers before a distributable release

- Run Flutter tests and analysis, then build and install a fresh APK using Flutter/Dart and a licensed Android SDK/build-tools installation.
- The previous repository audit found extensive TV screens and phone/TV remote code still wired into Flutter, despite removal of several native TV pieces. A coherent phone-only cleanup remains outside this brand pass.
- The previous dependency review found unresolved distribution-license metadata for `zangetsu_source_bridge` and source/notice obligations for `spyou_mpv`. Resolve those rights before distributing a build that bundles them.
- Kurenai-owned website, support/privacy destinations, cloud credentials, and a Discord community invite are not configured. Cloud features remain optional or disabled. The community UI stays suppressed while no Kurenai invite exists.
- Legacy `zangetsu` identifiers remain intentionally in compatibility paths, including native channels, saved preferences, old URI aliases, upstream extension integrations, and the old backup-folder reader. Review each before any future identifier migration.

No release has been published.