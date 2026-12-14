# Kurenai migration status

**Branch:** `main`

**Baseline:** `5a7f41ed` (Android-only target)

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

- The branding assets were rebuilt from `assets/Kurenai_identity_assets.zip` into `assets/branding/kurenai/` and `assets/icon/` (all PNG with alpha: logo mark, app logo, wordmark, hero mascot, five reactions), and the old `assets/brand/expressions/` crops were removed.
- Toolchain: Flutter 3.44.7 / Dart 3.12.2, Temurin JDK 17, Android SDK 36 with build-tools 36.0.0 and NDK 28.2.13676358. `android/local.properties` is local and not committed.
- `flutter pub get` passed; `flutter analyze` reported **0 errors** (331 pre-existing warnings/infos); `./gradlew :app:assembleDebug` finished with **BUILD SUCCESSFUL** and produced a 212 MB debug APK for `com.rxmdyrems.kurenai`, label `Kurenai`.
- `flutter test` on this tree: **5,322 passed, 104 failed, 3 skipped**. The failures are environment-bound (missing `libquickjs_c_bridge_plugin.so`, no network or Supabase backend, Hive temp paths, Discord/cast/AniList suites).
- The previous dependency review found unresolved distribution-license metadata for `zangetsu_source_bridge` and source/notice obligations for `spyou_mpv`. Resolve those rights before distributing a build that bundles them.
- No Android device or emulator is attached to the build machine, so install, first launch, onboarding, navigation, storage, Supabase init, playback, downloads, notifications, deep links, launcher icon and permission checks did not run.
- Supabase credentials were not provided. The app starts without them; cloud features stay inactive.
- Test alias reconciliation on an actual Android upgrade and launcher. The code preserves the selected alias on normal and non-icon launch paths, but launcher caches vary by device.

No release has been published.
