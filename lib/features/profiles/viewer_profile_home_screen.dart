import 'dart:io';

import 'package:flutter/material.dart';
import 'package:cached_network_image/cached_network_image.dart';
import 'package:hive_flutter/hive_flutter.dart';

import '../../core/cache/app_image_cache.dart';
import '../../core/default_repos.dart';
import '../../core/di/injector.dart';
import '../../core/mangayomi/mangayomi_manager.dart';
import '../../core/mihon/mihon_manager.dart';
import '../../core/lnreader/lnreader_manager.dart';
import '../../core/models/watch_status.dart';
import '../../core/playback/list_status_store.dart';
import '../../core/playback/my_list.dart';
import '../../core/playback/source_health_store.dart';
import '../../core/playback/watch_history.dart';
import '../../core/profiles/profile_scope.dart';
import '../../core/profiles/viewer_profile.dart';
import '../../core/profiles/viewer_profile_avatar.dart';
import '../../core/provider/cloudstream_provider.dart';
import '../../core/provider/provider_manager.dart';
import '../../core/theme/app_colors.dart';
import '../../core/theme/app_text.dart';
import '../auth/auth_cubit.dart';
import '../settings/settings_route.dart';
import '../settings/settings_screen.dart';
import '../home/my_list_screen.dart';
import '../history/history_screen.dart';
import 'viewer_profile_editor_screen.dart';
import 'viewer_profiles_screen.dart';

class ViewerProfileHomeScreen extends StatelessWidget {
  const ViewerProfileHomeScreen({
    super.key,
    this.onProfileSelected,
    this.onPickerClosed,
  });

  final VoidCallback? onProfileSelected;
  final VoidCallback? onPickerClosed;

  ViewerProfileStore get _profiles => sl<ViewerProfileStore>();

  String? _accountPhoto() =>
      sl.isRegistered<AuthCubit>() && sl<AuthCubit>().state.isLoggedIn
      ? sl<AuthCubit>().state.avatarUrl
      : null;

  /// Delete a profile stored on this device, after a confirm dialog.
  Future<bool> _deleteProfile(
    BuildContext dialogContext,
    ViewerProfile profile,
  ) async {
    final confirmed = await showDialog<bool>(
      context: dialogContext,
      builder: (context) => AlertDialog(
        title: const Text('Delete profile?'),
        content: Text(
          'Delete ${profile.name} and its saved lists and progress from this phone?',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Cancel'),
          ),
          TextButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text('Delete'),
          ),
        ],
      ),
    );
    if (confirmed != true) return false;
    final deleted = await _profiles.delete(profile.id);
    if (!deleted && dialogContext.mounted) {
      ScaffoldMessenger.maybeOf(dialogContext)?.showSnackBar(
        const SnackBar(content: Text('Could not delete this profile.')),
      );
    }
    return deleted;
  }

  void _openSettings(BuildContext context) => pushSettingsRoute<void>(
    context,
    SettingsScreen.route(
      showBackButton: true,
      originRect: settingsNavigatorOriginRect(context),
      fromIcon: true,
    ),
  );

  Future<void> _openChooser(BuildContext context) async {
    final route = ProfilePickerRoute(
      reduceMotion: MediaQuery.disableAnimationsOf(context),
      builder: (pickerContext) => ViewerProfilesScreen(
        selectionOnly: true,
        onProfilePrepared: onProfileSelected,
        onSelected: onProfileSelected == null
            ? null
            : () async {
                await WidgetsBinding.instance.endOfFrame;
                if (pickerContext.mounted) Navigator.of(pickerContext).pop();
              },
      ),
    );
    await Navigator.of(context).push<void>(route);
    await route.completed;
    onPickerClosed?.call();
  }

  /// All stores whose changes should refresh the stats on this page.
  List<Listenable> _statsListenables({
    MyListStore? myList,
    ListStatusStore? statuses,
  }) {
    // Every store lookup is guarded: a broken or not-yet-ready extension box
    // must never take the whole profile page down to an error screen.
    final out = <Listenable>[_profiles.revision];
    try {
      if (myList != null) out.add(myList.revision);
      if (statuses != null) out.add(statuses.revision);
      if (sl.isRegistered<WatchHistory>() &&
          Hive.isBoxOpen(WatchHistory.boxName)) {
        out.add(Hive.box(WatchHistory.boxName).listenable());
      }
      if (sl.isRegistered<SourceHealthStore>()) out.add(sl<SourceHealthStore>());
      if (sl.isRegistered<CloudStreamManager>()) {
        out.add(sl<CloudStreamManager>());
      }
      if (sl.isRegistered<AniyomiManager>()) out.add(sl<AniyomiManager>());
      if (sl.isRegistered<MihonManager>()) out.add(sl<MihonManager>());
      if (sl.isRegistered<MangayomiManager>()) {
        out.add(sl<MangayomiManager>());
      }
    } catch (_) {
      // Keep whatever listenables were valid; profile still renders.
    }
    return out;
  }

  /// Ids of every source the active profile has installed, for health lookup.
  Set<String> _installedSourceIds() {
    final ids = <String>{};
    void add(Iterable<String> Function() read) {
      try {
        ids.addAll(read());
      } catch (_) {
        // One bad extension store must not hide the rest of the profile.
      }
    }

    if (sl.isRegistered<ProviderManager>()) {
      add(() => sl<ProviderManager>().installedIds);
    }
    if (sl.isRegistered<CloudStreamManager>()) {
      add(() => sl<CloudStreamManager>().all.map((p) => p.sourceId));
    }
    if (sl.isRegistered<AniyomiManager>()) {
      add(() => sl<AniyomiManager>().allInstalled.map((p) => p.sourceId));
    }
    if (sl.isRegistered<MihonManager>()) {
      add(() => sl<MihonManager>().all.map((p) => p.sourceId));
    }
    if (sl.isRegistered<LnReaderManager>()) {
      // Reading the stored metadata is cheap and does not build the runtime.
      add(() => sl<LnReaderManager>().installedSources.map((s) => s.id));
    }
    if (sl.isRegistered<MangayomiManager>()) {
      add(() => sl<MangayomiManager>().installed.map((s) => s.source.key));
    }
    return ids;
  }

  int _watchedMovies() {
    if (!sl.isRegistered<WatchHistory>() ||
        !Hive.isBoxOpen(WatchHistory.boxName)) {
      return 0;
    }
    // Read the box defensively instead of WatchHistory.all(): one malformed
    // legacy row must not throw during build and blank the profile page.
    try {
      final box = Hive.box(WatchHistory.boxName);
      final profileId = _profiles.activeId;
      final done = <String>{};
      for (final key in box.keys) {
        if (!profileOwnsKey(key, profileId)) continue;
        final raw = box.get(key);
        if (raw is! Map) continue;
        final m = Map<String, dynamic>.from(raw);
        final pos = (m['positionMs'] as num?)?.toInt() ?? 0;
        final dur = (m['durationMs'] as num?)?.toInt() ?? 0;
        if (dur > 0 && pos >= dur * 0.92) {
          done.add('${m['sourceId']}::${m['showId']}');
        }
      }
      return done.length;
    } catch (_) {
      return 0;
    }
  }

  @override
  Widget build(BuildContext context) {
    // Local profile: always shown, signed in or not. No account is needed to
    // edit the local name, picture, cover or to delete profile details.
    final myList = sl.isRegistered<MyListStore>() ? sl<MyListStore>() : null;
    final statuses = sl.isRegistered<ListStatusStore>()
        ? sl<ListStatusStore>()
        : null;
    return Scaffold(
      backgroundColor: AppColors.bg,
      body: AnimatedBuilder(
        animation: Listenable.merge(
          _statsListenables(myList: myList, statuses: statuses),
        ),
        builder: (context, _) {
          final profile = _profiles.activeProfile;
          final saved = myList?.all() ?? [];
          final inProgress = statuses == null
              ? 0
              : saved
                    .where(
                      (item) => statuses.statusOf(item) == WatchStatus.watching,
                    )
                    .length;
          final completed = statuses == null
              ? 0
              : saved
                    .where(
                      (item) =>
                          statuses.statusOf(item) == WatchStatus.completed,
                    )
                    .length;
          final sourceIds = _installedSourceIds();
          final watched = _watchedMovies();
          var healthy = 0;
          if (sl.isRegistered<SourceHealthStore>()) {
            final health = sl<SourceHealthStore>();
            for (final id in sourceIds) {
              if (health.statusOf(id) != SourceHealth.dead) healthy++;
            }
          } else {
            healthy = sourceIds.length;
          }
          final healthLabel = sourceIds.isEmpty
              ? '—'
              : '$healthy/${sourceIds.length}';
          return Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 760),
              child: ListView(
                padding: EdgeInsets.zero,
                children: [
                  _cover(context, profile),
                  Padding(
                    padding: const EdgeInsets.fromLTRB(20, 58, 20, 124),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.center,
                      children: [
                        AnimatedSwitcher(
                          duration: const Duration(milliseconds: 260),
                          switchInCurve: Curves.easeOutCubic,
                          transitionBuilder: (child, animation) =>
                              FadeTransition(
                                opacity: animation,
                                child: SlideTransition(
                                  position: Tween<Offset>(
                                    begin: const Offset(0, 0.08),
                                    end: Offset.zero,
                                  ).animate(animation),
                                  child: child,
                                ),
                              ),
                          child: Column(
                            key: ValueKey(profile.id),
                            crossAxisAlignment: CrossAxisAlignment.center,
                            children: [
                              Stack(
                                alignment: Alignment.center,
                                children: [
                                  Padding(
                                    padding: const EdgeInsets.symmetric(
                                      horizontal: 40,
                                    ),
                                    child: Text(
                                      profile.name,
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      textAlign: TextAlign.center,
                                      style: AppText.title,
                                    ),
                                  ),
                                  Positioned(
                                    right: 0,
                                    child: IconButton(
                                      tooltip: 'Edit profile',
                                      onPressed: () => openViewerProfileEditor(
                                        context,
                                        _profiles,
                                        profile: profile,
                                        onDelete: profile.isDefault
                                            ? null
                                            : (dialogContext) =>
                                                _deleteProfile(
                                                  dialogContext,
                                                  profile,
                                                ),
                                      ),
                                      icon: const Icon(
                                        Icons.edit_outlined,
                                        size: 20,
                                      ),
                                    ),
                                  ),
                                ],
                              ),
                              if (profile.isKids)
                                Text('Kids profile', style: AppText.caption),
                              GestureDetector(
                                onTap: () => openViewerProfileEditor(
                                  context,
                                  _profiles,
                                  profile: profile,
                                ),
                                child: Text(
                                  profile.bio.isEmpty
                                      ? 'Add a bio'
                                      : profile.bio,
                                  textAlign: TextAlign.center,
                                  style: AppText.body.copyWith(
                                    fontSize: 14,
                                    color: profile.bio.isEmpty
                                        ? AppColors.textTertiary
                                        : AppColors.textSecondary,
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ),
                        const SizedBox(height: 26),
                        _stats(context, saved.length, inProgress, completed),
                        const SizedBox(height: 18),
                        _progressGrid(
                          context,
                          watchedMovies: watched,
                          defaultExtensions: DefaultRepos.defaultExtensionCount,
                          installedExtensions: sourceIds.length,
                          extensionHealth: healthLabel,
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          );
        },
      ),
    );
  }

  Widget _cover(BuildContext context, ViewerProfile profile) {
    final photo = profilePhotoForFace(
      profile: profile,
      accountPhotoUrl: _accountPhoto(),
    );
    final topInset = MediaQuery.paddingOf(context).top;
    final imageWidth =
        (MediaQuery.sizeOf(context).width *
                MediaQuery.devicePixelRatioOf(context))
            .round()
            .clamp(1, 1600);
    return SizedBox(
      height: topInset + 190,
      child: Stack(
        clipBehavior: Clip.none,
        children: [
          Positioned.fill(
            child: Stack(
              fit: StackFit.expand,
              children: [
                DecoratedBox(
                  decoration: BoxDecoration(
                    gradient: LinearGradient(
                      begin: Alignment.topCenter,
                      end: Alignment.bottomCenter,
                      colors: [AppColors.surface, AppColors.bg],
                    ),
                  ),
                ),
                if (profile.coverUrl != null)
                  _coverImage(profile.coverUrl!, imageWidth),
                if (profile.coverUrl != null)
                  DecoratedBox(
                    decoration: BoxDecoration(
                      gradient: LinearGradient(
                        begin: Alignment.topCenter,
                        end: Alignment.bottomCenter,
                        colors: [
                          Colors.transparent,
                          AppColors.bg.withValues(alpha: 0.04),
                          AppColors.bg.withValues(alpha: 0.22),
                          AppColors.bg,
                        ],
                        stops: const [0, 0.52, 0.82, 1],
                      ),
                    ),
                  ),
              ],
            ),
          ),
          Positioned(
            top: topInset + 10,
            left: 20,
            right: 20,
            child: Row(
              children: [
                Material(
                  color: AppColors.bg.withValues(alpha: 0.65),
                  borderRadius: BorderRadius.circular(24),
                  child: InkWell(
                    key: const ValueKey('profile-home-switch'),
                    borderRadius: BorderRadius.circular(24),
                    onTap: () => _openChooser(context),
                    child: Padding(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 14,
                        vertical: 10,
                      ),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          ConstrainedBox(
                            constraints: const BoxConstraints(maxWidth: 180),
                            child: Text(
                              profile.name,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: AppText.button,
                            ),
                          ),
                          const SizedBox(width: 6),
                          const Icon(
                            Icons.keyboard_arrow_down_rounded,
                            size: 20,
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
                const Spacer(),
                Builder(
                  builder: (btnContext) => IconButton(
                    tooltip: 'Settings',
                    onPressed: () => _openSettings(btnContext),
                    style: IconButton.styleFrom(
                      foregroundColor: AppColors.textPrimary,
                      backgroundColor: Colors.black.withValues(alpha: 0.5),
                      shape: const CircleBorder(),
                    ),
                    icon: const Icon(Icons.settings_outlined),
                  ),
                ),
              ],
            ),
          ),
          Positioned(
            bottom: -45,
            left: 0,
            right: 0,
            child: Center(
              child: AnimatedSwitcher(
                duration: const Duration(milliseconds: 260),
                switchInCurve: Curves.easeOutCubic,
                child: Semantics(
                  key: ValueKey(profile.id),
                  label: '${profile.name} avatar',
                  child: Container(
                    width: 90,
                    height: 90,
                    padding: const EdgeInsets.all(3),
                    decoration: BoxDecoration(
                      shape: BoxShape.circle,
                      color: AppColors.bg,
                    ),
                    child: CircleAvatar(
                      backgroundColor: viewerProfileAvatarColor(profile.avatar),
                      child: ProfileAvatarFace(
                        profile: profile,
                        photoUrl: photo,
                        iconSize: 38,
                        photoDiameter: 84,
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }

  /// Cover art: a local file picked on this phone, or a remote URL.
  Widget _coverImage(String url, int width) {
    final isLocal =
        url.startsWith('file://') ||
        (!url.startsWith('http://') && !url.startsWith('https://'));
    final path = url.startsWith('file://') ? url.substring(7) : url;
    if (isLocal) {
      return Image.file(
        File(path),
        fit: BoxFit.cover,
        errorBuilder: (_, _, _) => const SizedBox.shrink(),
      );
    }
    return CachedNetworkImage(
      imageUrl: url,
      cacheManager: AppImageCache.cacheManagerOrDefault,
      fit: BoxFit.cover,
      memCacheWidth: width,
      fadeInDuration: const Duration(milliseconds: 240),
      errorWidget: (_, _, _) => const SizedBox.shrink(),
    );
  }

  Widget _stats(BuildContext context, int saved, int inProgress, int completed) => Row(
    children: [
      _stat(context, '$saved', 'My List', onTap: () => Navigator.of(context).push(
        MaterialPageRoute(builder: (_) => const MyListScreen()),
      )),
      _stat(context, '$inProgress', 'In progress', onTap: () => Navigator.of(context).push(
        MaterialPageRoute(builder: (_) => const MyListScreen()),
      )),
      _stat(context, '$completed', 'Completed', onTap: () => Navigator.of(context).push(
        MaterialPageRoute(builder: (_) => const MyListScreen()),
      )),
    ],
  );

  /// The four progress counters asked for on the profile page.
  Widget _progressGrid(
    BuildContext context, {
    required int watchedMovies,
    required int defaultExtensions,
    required int installedExtensions,
    required String extensionHealth,
  }) {
    Widget cell(String value, String label, IconData icon, {VoidCallback? onTap}) => Expanded(
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(16),
        child: Container(
        padding: const EdgeInsets.fromLTRB(14, 14, 14, 14),
        decoration: BoxDecoration(
          color: AppColors.surface,
          borderRadius: BorderRadius.circular(16),
          border: Border.all(color: AppColors.hairline),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Icon(icon, color: AppColors.accent, size: 20),
            const SizedBox(height: 8),
            Text(
              value,
              style: AppTitleStyle.value,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
            ),
            const SizedBox(height: 2),
            Text(
              label,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: AppText.caption.copyWith(color: AppColors.textSecondary),
            ),
          ],
        ),
      ),
    ),
  );
    return Column(
      children: [
        Row(
          children: [
            cell('$watchedMovies', 'Watched movies', Icons.movie_outlined, onTap: () => Navigator.of(context).push(MaterialPageRoute(builder: (_) => const HistoryScreen(showBack: true)))),
            const SizedBox(width: 12),
            cell(
              extensionHealth,
              'Extension health',
              Icons.health_and_safety_outlined,
              onTap: () => _openSettings(context),
            ),
          ],
        ),
        const SizedBox(height: 12),
        Row(
          children: [
            cell(
              '$installedExtensions',
              'Installed extensions',
              Icons.extension_outlined,
              onTap: () => _openSettings(context),
            ),
            const SizedBox(width: 12),
            cell(
              '$defaultExtensions',
              'Default extensions',
              Icons.auto_awesome_motion_outlined,
              onTap: () => _openSettings(context),
            ),
          ],
        ),
      ],
    );
  }

  Widget _stat(BuildContext context, String value, String label, {VoidCallback? onTap}) => Expanded(
    child: InkWell(
      onTap: onTap,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(value, style: AppText.title),
          const SizedBox(height: 3),
          Text(label, style: AppText.caption),
        ],
      ),
    ),
  );
}

/// Small helper so the progress numbers stay bold even if the shared title
/// style changes later.
abstract final class AppTitleStyle {
  static TextStyle get value => AppText.title.copyWith(fontSize: 20);
}
