# Kurenai migration status

**Branch:** `migration/kurenai-phase2`

**Merge baseline:** `35ce8951` (merges the Android-only `origin/main` commit `5a7f41ed`)

**Release:** none published

## Completed migration work

- Added the production asset library under `assets/branding/kurenai/`, including lotus and wordmark masters, transparent mascot art and expressions, app-icon source images, palette data, and repeatable render/validation tools.
- Integrated the Kurenai identity into Android launcher/adaptive icons, splash, onboarding, selected empty states, app-icon previews, notifications, exports, and user-facing names. Existing package IDs, native channels, icon alias IDs, preference keys, backup markers, and legacy deep links remain unchanged.
- Retained the Android-only platform scope from `main`. iOS and tvOS files are not restored.
- Preserved the account-free first-run choice: users can sign in, create an account, or continue without an account. Local app use does not require a Supabase account, and no production Supabase schema or data was changed.
- Removed the Telegram/Discord community sheet, Discord from Connected Services, Discord rich-presence startup, and Discord profile links from in-app credits. The logo creator remains credited without a social link. The in-app community list excludes the `zangetsu` GitHub login; repository notices and applicable upstream attribution remain intact.
- Added a Music screen for audio files selected from the device. YouTube Music search and launch open YouTube's official app or web player. Kurenai does not capture, extract, download, or cache YouTube audio in the Music feature.
- Strengthened launcher-alias reconciliation for upgrade states where an old explicit alias and a newly manifest-enabled alias are both live. A non-icon launch now keeps the already explicit user-selected alias first. Alias component names and persisted IDs were not changed.
- Kept subtitle-font downloads disabled unless `KURENAI_SUBTITLE_FONT_BASE_URL` is explicitly configured. Donation controls remain hidden without a configured Kurenai-owned URL.

## YouTube implementation review

The user-owned [`Huni.app` repository](https://github.com/rxmdyrems/Huni.app) is GPL-3.0-licensed. Its Android music player resolves YouTube through undocumented InnerTube endpoints and handles raw stream URLs, caching, and precaching. No Huni source code was copied into Kurenai.

The [YouTube Terms of Service](https://www.youtube.com/static?template=terms) restrict downloading and automated scraping except where authorized. The [YouTube API Developer Policies](https://developers.google.com/youtube/terms/developer-policies) prohibit unauthorized downloading, caching, offline or background playback, separation of audio and video, and use of undocumented APIs. Kurenai's new Music screen therefore delegates YouTube playback to YouTube's official player.

The existing trailer feature still uses `youtube_explode_dart` to resolve direct YouTube streams. That inherited behavior was not changed in this migration pass. It remains a separate YouTube policy risk and should be replaced with official-player handoff before claiming the entire app avoids direct YouTube stream extraction.

## Validation and blockers

- The branding renderer and validator completed; the validator passed **77 static checks** for artwork, references, localization JSON, Android XML, and platform metadata.
- Python byte-compilation of the brand tools and `git diff --check` passed.
- The sandbox has no `flutter`, `dart`, `sdkmanager`, or configured Android SDK. Dart formatting, `flutter test`, `flutter analyze`, and `flutter build apk --debug` could not run. No new APK was built.
- An earlier environment run, before the current Android-only merge and branding pass, recorded 5,353 passing tests, 111 failures, and 3 skipped tests. It reported 335 analyzer issues with no normalized delta from its then-current baseline. Those results do not validate this tree.
- The previous dependency review found unresolved distribution-license metadata for `zangetsu_source_bridge` and source/notice obligations for `spyou_mpv`. Resolve those rights before distributing a build that bundles them.
- Test alias reconciliation on an actual Android upgrade and launcher. The code preserves the selected alias on normal and non-icon launch paths, but launcher caches vary by device.

No release has been published.
