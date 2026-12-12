# Pinned dependency review

Reviewed on 2026-12-12 against the repositories and exact revisions in `pubspec.yaml`. This is a technical inventory, not a legal opinion.

## `zangetsu_source_bridge`

Kurenai pins commit `9e72a71c68f0d0bfb806477d0dd764519f4cae68`, and GitHub resolves that revision [1]. The repository describes an extension runtime for JavaScript and Dart source plugins [2]. Its pinned `pubspec.yaml` declares version 0.1.0, Dart `^3.12.2`, and Flutter `>=3.44.0`, which matches the installed Dart 3.12.2 / Flutter 3.44.7 toolchain [3].

The repository page lists `LICENSES/` and `NOTICE.md` but no root `LICENSE` [2]. The notice says the Apache-2.0 file in `LICENSES/` applies to test fixtures copied from Mangayomi Extensions; it does not state a license for the bridge package itself [4]. Its package manifest has no `license` field [3]. The exact commit is available, but the repository is small and project-specific; continued access and maintenance depend on the upstream owner. GitHub reports the commit as unsigned [1].

**Decision:** retain the dependency for now because it is central to source-plugin functionality, but do not claim its package-level distribution rights are settled. Before shipping an APK that bundles it, obtain an explicit package license/permission from its rights holder or a compatible licensed source. Do not repoint or fork it without approval.

## `spyou_mpv`

Kurenai pins commit `71d24b9efc2108e126ef9c3060005209020b5df9`, and GitHub resolves that revision [5]. The repository declares GPL-3.0, and its notice states that the bundled GPL builds of mpv and FFmpeg make the plugin and an app that ships it GPL-3.0 [6] [8]. The pinned package metadata targets Android and iOS, requires Dart `^3.12.2`, and supports Flutter `>=3.3.0` [7]. The notice lists mpv, FFmpeg, Android `mpv-android-lib`, iOS MPVKit, and further dependencies with their licenses [8]. The README states Android API 24+ and arm64-v8a, armeabi-v7a, x86 and x86_64 ABIs [6]. GitHub reports the pinned commit as unsigned [5].

The plugin is a core playback dependency. Kurenai's upstream repository carries the GNU GPL version 3 license text [9], matching the plugin's declared GPL-3.0 terms at the version-family level. Shipping still requires carrying the plugin's license/notices and meeting applicable source-distribution obligations for the bundled native binaries. The precise obligations for any APK distribution should be checked before release.

**Decision:** retain the pinned plugin; do not remove or repoint it. Its exact revision and stated GPL terms are documented. Long-term availability remains tied to the upstream GitHub repository; no Kurenai-owned fork is authorized or necessary for this migration branch.

## References

[1]: https://api.github.com/repos/Spyou/Zangetsu-Source-Bridge/commits/9e72a71c68f0d0bfb806477d0dd764519f4cae68 "Source Bridge pinned commit metadata"
[2]: https://github.com/Spyou/Zangetsu-Source-Bridge "Source Bridge repository"
[3]: https://raw.githubusercontent.com/Spyou/Zangetsu-Source-Bridge/9e72a71c68f0d0bfb806477d0dd764519f4cae68/pubspec.yaml "Source Bridge pinned package metadata"
[4]: https://raw.githubusercontent.com/Spyou/Zangetsu-Source-Bridge/9e72a71c68f0d0bfb806477d0dd764519f4cae68/NOTICE.md "Source Bridge pinned notice"
[5]: https://api.github.com/repos/Spyou/Spyou-MPV/commits/71d24b9efc2108e126ef9c3060005209020b5df9 "Spyou MPV pinned commit metadata"
[6]: https://github.com/Spyou/Spyou-MPV "Spyou MPV repository and README"
[7]: https://raw.githubusercontent.com/Spyou/Spyou-MPV/71d24b9efc2108e126ef9c3060005209020b5df9/pubspec.yaml "Spyou MPV pinned package metadata"
[8]: https://raw.githubusercontent.com/Spyou/Spyou-MPV/71d24b9efc2108e126ef9c3060005209020b5df9/NOTICE.md "Spyou MPV third-party notice"
[9]: https://raw.githubusercontent.com/Spyou/Zangetsu/main/LICENSE "Upstream project GPL v3 license text"
