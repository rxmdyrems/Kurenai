# Kurenai

Kurenai is a separately maintained Android-mobile app derived from [Spyou/Kurenai](https://github.com/Spyou/Kurenai). This repository preserves upstream history and the applicable license, copyright, and attribution notices.

The app brings together anime, film, series, manga, and light-novel discovery and tracking. It supports phone playback and general Google Cast playback. Android TV, Leanback launch, TV-specific player/navigation, and the native phone-to-TV receiver are outside this app's target.

## Local-first defaults

Kurenai stores user data locally by default. First-run onboarding offers sign-in, account creation, or continuing without an account. Sign-in and cloud sync are optional; local browsing and device audio do not require an account. Cloud and Firebase features remain unavailable unless the build is supplied with Kurenai-owned service configuration. No Kurenai private credentials or cloud account are included.

Third-party integrations can require their own user accounts, API registrations, or source repositories. Review each provider's terms and privacy practices before use. Kurenai does not host or distribute media sources.

## Music

Music is a first-class destination (Home header → Music, or add it to the dock in Settings → Navigation). It has three parts:

- **YouTube Music** — search songs, albums, playlists and artists, browse the music home shelves, and play audio inside Kurenai. The catalogue comes from YouTube Music's public web API (InnerTube, `WEB_REMIX`); no account or API key of your own is needed. Stream URLs are resolved fresh for each play and never stored.
- **Listen together** — start a room from the current song or join one with a code. The host's play, pause, seek and track changes reach everyone in the room, and a late joiner starts on the same song and position. Rooms use the same Supabase Realtime transport as Watch Together, so both people need to be signed in.
- **Device files** — play audio files from the phone without uploading them.

The music player is Kurenai's own audio-only engine (the same mpv core as the video player). The YouTube Music client and the listen-together flow follow the approach used in [Huni.app](https://github.com/rxmdyrems/Huni.app), rebuilt for Flutter and Kurenai's design.

## Build and test

The Android application ID is `com.rxmdyrems.kurenai`. The Dart package and Android namespace retain inherited compatibility values where changing them would affect native/plugin wiring.

Use Flutter 3.44.7 with Java 17 and a configured Android SDK. A local debug APK can be built with:

```sh
flutter pub get
flutter build apk --debug
```

The debug build uses Android's debug signing key. It is for testing, not public distribution. No Kurenai release has been published from this repository.

The project uses pinned Git dependencies listed in `pubspec.yaml`. They currently include public repositories maintained by the upstream project. Their licensing and long-term availability remain under review; do not treat those dependencies as independently maintained by Kurenai.

A manual GitHub Actions workflow can build a debug APK artifact for review. It does not publish a GitHub release.

## Branding and project links

Kurenai's production launcher, wordmark, mascot, and lotus assets are maintained in [`assets/branding/kurenai/`](assets/branding/kurenai/). Use those sources and the included renderer/validator for brand changes; do not reintroduce inherited crescent artwork as the active identity.

- Repository: [rxmdyrems/Kurenai](https://github.com/rxmdyrems/Kurenai)
- Issues: [Kurenai issue tracker](https://github.com/rxmdyrems/Kurenai/issues)

No separate website, privacy-policy URL, or support site has been configured.

## Updates

The app checks GitHub Releases at launch and from Settings → About → Check for updates. When a newer tag than the installed version exists, it shows the release notes and can download and install the APK.

To publish an update, push a version tag:

```sh
git tag v2.3.8
git push origin v2.3.8
```

`.github/workflows/release.yml` then builds the release APK and attaches it to a GitHub release. Add `KURENAI_SUPABASE_URL`, `KURENAI_SUPABASE_ANON_KEY` and `KURENAI_VPS_SYNC_URL` as repository secrets so the published APK has cloud login and sync.

## Credits

Kurenai is developed and maintained by **Remy Camiguel** ([@rxmdyrems](https://github.com/rxmdyrems)). The About screen credits him only.

Upstream and community credit, kept here and in the source (see `NOTICE.md` and `lib/core/ui/team_section.dart`) rather than in the app UI:

- **Krishna Vishwakarma (Spyou)** — author of the upstream Kurenai/Ketsuren codebase this app derives from.
- **NeighborhoodNerd**, **Ombryal** — upstream contributors.
- **Riyoc** — logo artwork.

## License and attribution

Read [`LICENSE`](LICENSE) and [`NOTICE.md`](NOTICE.md) before modifying or redistributing this project. Preserve applicable upstream copyright, license terms, third-party notices, and attribution. Record Kurenai changes in modified versions as required by those terms.
