<p align="center">
  <img src="assets/branding/kurenai/logo/kurenai-wordmark.png" alt="Kurenai logo" width="120">
</p>

# Kurenai

Kurenai is an Android app for discovering and tracking anime, films, series, manga, and light novels. It brings supported content sources, reading and playback tools, and optional account integrations into one app.

![GPL-3.0 license](https://img.shields.io/badge/license-GPL--3.0-blue.svg)
![Android](https://img.shields.io/badge/platform-Android-3DDC84?logo=android&logoColor=white)
![Flutter 3.44.7](https://img.shields.io/badge/Flutter-3.44.7-02569B?logo=flutter&logoColor=white)

## Table of contents

- [Overview and features](#overview-and-features)
- [Tech stack and architecture](#tech-stack-and-architecture)
- [Getting started](#getting-started)
- [Usage and common workflows](#usage-and-common-workflows)
- [Configuration and environment variables](#configuration-and-environment-variables)
- [Testing and quality checks](#testing-and-quality-checks)
- [Build and deployment](#build-and-deployment)
- [Troubleshooting](#troubleshooting)
- [Contributing and license](#contributing-and-license)

## Overview and features

Kurenai is maintained as a separate Android-first app. It stores user data locally by default. Sign-in and cloud sync are optional and require Kurenai-owned service configuration at build time.

The app supports discovery and tracking across anime, films, series, manga, and light novels through installed content sources and metadata integrations. It includes readers, video playback, downloads, watch-together features, and optional Google Cast support.

The Music screen can play audio files selected from the device. YouTube Music searches open the official YouTube Music app or web player. Kurenai does not host or distribute media sources.

### Brand assets

The brand sheet previews Kurenai’s logo, mascot, and visual assets. It is not an in-app screenshot.

<p align="center">
  <img src="assets/brand/kurenai-brand-sheet.png" alt="Kurenai brand sheet showing the logo, mascot, and interface identity assets" width="720">
</p>

## Tech stack and architecture

- **App and UI:** Flutter and Dart.
- **Android platform code:** Kotlin, Android Gradle Plugin, and Android SDK.
- **Video playback:** Android media-player integrations, including the bundled MPV plugin.
- **Audio playback:** AndroidX Media3/ExoPlayer through the app’s Android playback layer.
- **State and persistence:** BLoC, Hive, and shared preferences. User data is local by default.
- **Optional cloud services:** Supabase-compatible authentication and Kurenai VPS sync, enabled only when build-time configuration is supplied.
- **Content integrations:** Installed source/provider systems and external metadata/tracker services.

Key directories:

```text
lib/
  core/       Shared services, storage, networking, playback, and integrations
  features/   App screens and feature modules
  l10n/       Localization resources
android/      Android application and native Kotlin code
assets/       Branding, fonts, icons, and bundled support files
providers/    Provider JavaScript examples and implementations
extractors/   Shared media-host extractor scripts
test/         Flutter unit, widget, and integration tests
tools/        Development and data-migration utilities
supabase/     Supabase project configuration and migrations
```

## Getting started

### Prerequisites

- Flutter **3.44.7** on the stable channel. This is the version used by the repository’s manual Android build workflow.
- Java **17**.
- Android Studio or Android command-line tools with an installed Android SDK and an available emulator or Android device.
- Git.

Check the local toolchain before building:

```bash
flutter --version
flutter doctor -v
java -version
```

### Clone and run

The repository’s default development branch is `main`.

```bash
git clone --branch main https://github.com/rxmdyrems/Kurenai.git
cd Kurenai
flutter pub get
flutter run
```

Select a connected Android device or emulator when prompted. The default app configuration supports local use without cloud credentials. Optional services and integrations remain disabled or unavailable until their relevant build-time settings are supplied.

To build a local debug APK:

```bash
flutter build apk --debug
```

The output is `build/app/outputs/flutter-apk/app-debug.apk`. Debug signing is for development and testing, not public distribution.

## Usage and common workflows

- **Browse content:** Open a supported source in the app’s Sources area, then search or browse its catalog.
- **Read manga or light novels:** Select a title and open its reader. Reading history and preferences are stored on the device by default.
- **Play video:** Select an available episode or video from a supported source. Availability depends on the installed source and its own service.
- **Play local music:** Open Music and choose an audio file available on the device. YouTube Music search opens the official YouTube Music app or web player.
- **Link a tracker:** Configure the relevant OAuth client ID at build time, then link the account in the app.
- **Run project checks:** Use `flutter analyze` and `flutter test` before submitting a change.

Kurenai does not supply or host third-party media sources. Review a source’s terms and privacy practices before installing or using it.

## Configuration and environment variables

Flutter reads these values at build time through `--dart-define` or `--dart-define-from-file`. The repository does not include a `.env.example`; these settings are declared in the Dart source. Empty values mean the associated optional integration is not configured unless noted.

| Variable | Required? | Default | Purpose |
|---|---|---|---|
| `KURENAI_SUPABASE_URL` | Optional | Empty | Kurenai-owned Supabase-compatible authentication endpoint. |
| `KURENAI_SUPABASE_ANON_KEY` | Optional | Empty | Public client key for that endpoint. |
| `KURENAI_VPS_SYNC_URL` | Optional | Empty | Kurenai VPS endpoint for account data sync. Cloud services require valid cloud configuration. |
| `KURENAI_VPS_AUTH_URL` | Optional | Empty | Optional authentication-routing endpoint. |
| `KURENAI_ENABLE_FIREBASE` | Optional | `false` | Enables Firebase analytics, crash reporting, and push integration when configured with `android/app/google-services.json`. |
| `KURENAI_PASSWORD_RESET_URL` | Optional | Empty | Password-reset landing-page setting retained in app configuration. |
| `KURENAI_SITE_BASE_URL` | Optional | Empty | Optional Kurenai website base URL. |
| `KURENAI_SITE_OPEN_URL` | Optional | Empty | Optional share-link landing page. |
| `KURENAI_SITE_PAIR_URL` | Optional | Empty | Optional pairing-page URL. Phone-to-TV pairing is not supported. |
| `KURENAI_ANILIST_CLIENT_ID` | Optional | Empty | AniList account-linking client ID. |
| `KURENAI_MAL_CLIENT_ID` | Optional | Empty | MyAnimeList OAuth client ID. |
| `KURENAI_SIMKL_CLIENT_ID` | Optional | Empty | Simkl OAuth client ID. |
| `KURENAI_SIMKL_CLIENT_SECRET` | Optional | Empty | Simkl authorization-code exchange setting. Treat build-time values as extractable from a distributed app. |
| `KURENAI_MANGABAKA_CLIENT_ID` | Optional | Empty | MangaBaka OAuth client ID. |
| `KURENAI_SUPPORT_DONATION_URL` | Optional | Empty | Shows the configured support/donation destination. |
| `KURENAI_LOG_INTAKE_URL` | Optional | Empty | Public endpoint for diagnostic log submission. |
| `KURENAI_PROFILE_ARTWORK_MANIFEST_URL` | Optional | Empty | Optional profile-picker artwork manifest. |
| `KURENAI_ANNOUNCEMENTS_URL` | Optional | Empty | Optional announcements JSON feed. |
| `TMDB_API_KEY` | Optional | Empty | Enables movie/TV trailer lookups that need a TMDB key. Anime trailer lookup uses AniList. |
| `SUBDL_API_KEY` | Optional | Empty | Enables the SubDL subtitle-search tier. Without it, the keyless Stremio tier remains available. |
| `KURENAI_SUBTITLE_FONT_BASE_URL` | Optional | Empty | Base URL for downloading optional subtitle fonts. |
| `KURENAI_DISCORD_APPLICATION_ID` | Optional | `0` | Discord Rich Presence application ID. Rich Presence is inactive until configured. |
| `KURENAI_DISCORD_APP_LOGO_URL` | Optional | Empty | Optional externally hosted Discord Rich Presence logo. |
| `KURENAI_TV_PREVIEW` | Optional | `false` | Enables the developer TV preview mode. |
| `EXO_SPIKE` | Optional | `false` | Enables the ExoPlayer spike screen used for development. |

For a local build, place only the values you need in a gitignored `secrets.json` file using JSON keys that match the variable names, then run:

```bash
flutter run --dart-define-from-file=secrets.json
```

Or pass an individual value directly:

```bash
flutter run --dart-define=TMDB_API_KEY=your_key
```

Build-time values are compiled into the application and can be extracted from an APK. Do not put service-role keys, private server credentials, or secrets that must remain confidential in app build defines. Migration-tool credentials are separate environment variables and are not app settings; see [`tools/migration/export_import.py`](tools/migration/export_import.py).

The one-time Appwrite-to-Supabase migration script reads process environment variables. `APPWRITE_API_KEY` is required. `APPWRITE_ENDPOINT` defaults to `https://sgp.cloud.appwrite.io/v1`, and `APPWRITE_PROJECT_ID` defaults to `6a1ed44f0029b50bccde`. A normal migration also requires `SUPABASE_URL` and `SUPABASE_SERVICE_ROLE_KEY`; the script allows those two to be omitted with `--dry-run`. These credentials are for the migration utility only and must not be compiled into the app.

## Testing and quality checks

Run the Dart analyzer and Flutter test suite from the repository root:

```bash
flutter analyze
flutter test
```

The repository includes Flutter tests under `test/` and migration-tool tests under `tools/migration/`. The migration Python dependencies are listed in [`tools/migration/requirements.txt`](tools/migration/requirements.txt).

## Build and deployment

The repository includes a manually triggered GitHub Actions workflow at [`.github/workflows/nightly.yml`](.github/workflows/nightly.yml). It installs Java 17 and Flutter 3.44.7, builds a debug APK, and uploads it as an artifact for 14 days. It does not publish a release or distribute the APK to an app store.

A local debug build uses:

```bash
flutter build apk --debug
```

Release signing and public distribution are not documented as configured deployment paths. See `TODO` in the project’s release setup before planning a production release.

## Troubleshooting

- **Flutter SDK not found by Gradle:** Run `flutter doctor -v` and ensure the Android project’s generated `android/local.properties` points to the installed Flutter SDK.
- **Android toolchain or device unavailable:** Install the Android SDK platform/build tools through Android Studio, accept licenses with `flutter doctor --android-licenses`, and reconnect or start an emulator.
- **Dependency resolution fails:** Confirm network access, then rerun `flutter pub get`. The project includes pinned Git dependencies declared in `pubspec.yaml`.
- **Cloud sign-in or sync is unavailable:** Cloud functionality is optional. Check the configured Supabase URL and public client key, and the VPS sync URL. Do not substitute credentials from another project.
- **A provider has no results:** Content availability depends on the installed provider and its service. Check the provider’s own configuration and availability.
- **Subtitle search has limited results:** Without `SUBDL_API_KEY`, the SubDL tier is disabled; the keyless Stremio source remains available.

## Contributing and license

Read [`CONTRIBUTING.md`](CONTRIBUTING.md), [`AI_POLICY.md`](AI_POLICY.md), and [`CLA.md`](CLA.md) before opening a pull request. Keep changes focused, add or update tests where appropriate, and update [`NOTICE.md`](NOTICE.md) when adding third-party code or assets.

Kurenai is licensed under GPL-3.0 with additional terms and attribution requirements. Read [`LICENSE`](LICENSE) and [`NOTICE.md`](NOTICE.md) before modifying or redistributing the project.

- [Repository](https://github.com/rxmdyrems/Kurenai)
- [Issue tracker](https://github.com/rxmdyrems/Kurenai/issues)
- [Security reporting](https://github.com/rxmdyrems/Kurenai/security/advisories/new)

**TODO:** Add a public release/download page and in-app screenshots when those are available.
