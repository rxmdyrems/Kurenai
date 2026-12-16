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

Music features:

- **Background playback** — a foreground audio service holds the notification with play, pause, next, previous and stop controls, so music keeps playing through backgrounding, screen lock and media buttons.
- **Queue** — three queue kinds: empty, a fixed list (playlist, album, search), and a YouTube Music radio that asks InnerTube for more songs when the list ends. The queue can be reordered by drag, cleared, and edited (play next, add to queue, remove). The queue, current song and position are saved and restored after an app restart.
- **Offline downloads** — the download button in the player or song menu saves a track to app storage. A downloaded track plays without a network; if its file is missing or broken, playback falls back to streaming. Resolved stream links are cached for a short time so replays do not resolve them again.
- **Lyrics** — YouTube Music timed lyrics first, then BetterLyrics (TTML word/syllable timing), then LRCLIB (LRC lines). Lyrics are cached for offline use. The full player has a swipeable Lyrics tab; lines and words highlight in time, tap a line to seek, and the offset can be moved in 0.5 s steps and is saved per song.
- **Optional Google / YouTube Music sign-in** — a WebView at `music.youtube.com`, then the WebView cookies are confirmed with InnerTube and stored in encrypted storage. Signed in, the liked songs and library playlists can be synced to the device. Sign-in is optional; search and playback work logged out.
- **Import from Spotify** — sign in at Spotify in a WebView, pick a playlist, and each song is matched on YouTube Music and saved as a local playlist. Kurenai never streams from Spotify.
- **Two-state player** — a floating mini-player (title, artist, progress, play/pause, next, swipe to change track) expands to the full player (large art, seek bar, transport, queue, radio, download, like, share and the lyrics tab).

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

## Credits / Based on

- **[MetrolistGroup/Metrolist](https://github.com/MetrolistGroup/Metrolist)** — the music feature architecture follows Metrolist's design (foreground playback service, queue types and reactive player bridge, dual offline cache with streaming fallback, LRCLIB and BetterLyrics providers, WebView login with cookie extraction and InnerTube confirmation, and import-only Spotify playlists). Kurenai uses its own code, design system, assets, colours and typography.
- **[Huni.app](https://github.com/rxmdyrems/Huni.app)** — YouTube Music client flow and listen-together approach.
- **yt-dlp EJS** — the bundled `assets/js/yt_ejs_lib.js` and `assets/js/yt_ejs_core.js` solve YouTube stream cipher challenges; see `NOTICE.md`.

## License and attribution

Kurenai is licensed under the **GNU General Public License v3.0** (see [`LICENSE`](LICENSE)). Read [`LICENSE`](LICENSE) and [`NOTICE.md`](NOTICE.md) before modifying or redistributing this project. Preserve applicable upstream copyright, license terms, third-party notices, and attribution. Record Kurenai changes in modified versions as required by those terms.
