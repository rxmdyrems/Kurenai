# Kurenai

Kurenai is a separately maintained Android-mobile app derived from [Spyou/Kurenai](https://github.com/Spyou/Kurenai). This repository preserves upstream history and the applicable license, copyright, and attribution notices.

The app brings together anime, film, series, manga, and light-novel discovery and tracking. It supports phone playback and general Google Cast playback. Android TV, Leanback launch, TV-specific player/navigation, and the native phone-to-TV receiver are outside this app's target.

## Local-first defaults

Kurenai stores user data locally by default. First-run onboarding offers sign-in, account creation, or continuing without an account. Sign-in and cloud sync are optional; local browsing and device audio do not require an account. Cloud and Firebase features remain unavailable unless the build is supplied with Kurenai-owned service configuration. No Kurenai private credentials or cloud account are included.

Third-party integrations can require their own user accounts, API registrations, or source repositories. Review each provider's terms and privacy practices before use. Kurenai does not host or distribute media sources.

## Music

The Music screen can play audio files selected from the device without uploading them or requiring an account. YouTube Music searches hand off to the official YouTube Music app or web player; Kurenai does not capture, download, cache, or extract YouTube audio.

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

## License and attribution

Read [`LICENSE`](LICENSE) and [`NOTICE.md`](NOTICE.md) before modifying or redistributing this project. Preserve applicable upstream copyright, license terms, third-party notices, and attribution. Record Kurenai changes in modified versions as required by those terms.
