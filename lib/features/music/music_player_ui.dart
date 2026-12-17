import 'dart:async';

import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/material.dart';
import '../../core/ui/dock_visibility.dart';
import 'package:share_plus/share_plus.dart';

import '../../core/theme/app_colors.dart';
import '../../core/theme/app_text.dart';
import 'music_hub.dart';
import 'music_info_screens.dart';
import 'music_lyrics.dart';
import 'music_player.dart';
import 'music_player_expressive.dart';
import 'music_room.dart';
import 'ytmusic_api.dart';

/// Square artwork with a neutral placeholder.
class MusicArtwork extends StatelessWidget {
  const MusicArtwork({required this.url, required this.size, super.key});

  final String url;
  final double size;

  @override
  Widget build(BuildContext context) {
    final placeholder = Container(
      width: size,
      height: size,
      color: AppColors.surface2,
      child: Icon(
        Icons.music_note_rounded,
        color: AppColors.textTertiary,
        size: size * 0.4,
      ),
    );
    if (url.isEmpty) return placeholder;
    return CachedNetworkImage(
      imageUrl: url,
      width: size,
      height: size,
      fit: BoxFit.cover,
      placeholder: (_, _) => placeholder,
      errorWidget: (_, _, _) => placeholder,
    );
  }
}

String musicTime(Duration d) {
  final m = d.inMinutes;
  final s = d.inSeconds % 60;
  return '$m:${s.toString().padLeft(2, '0')}';
}

/// Opens the full player as a bottom sheet that expands to full screen.
/// The layout comes from Settings → Appearance → Player style.
void openMusicPlayer(BuildContext context) {
  final hub = MusicHub.instance;
  hub.ensureStarted();
  showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    backgroundColor: Colors.transparent,
    barrierColor: Colors.black54,
    builder: (sheetContext) => SizedBox(
      height: MediaQuery.sizeOf(sheetContext).height,
      child: ClipRRect(
        borderRadius: const BorderRadius.vertical(top: Radius.circular(24)),
        child: MusicPlayerHost(
          player: hub.player,
          room: hub.room,
          onOpenRoom: () => openMusicRoom(context),
        ),
      ),
    ),
  );
}

/// Opens the listen-together sheet (start / join / manage).
void openMusicRoom(BuildContext context) {
  final hub = MusicHub.instance;
  showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    backgroundColor: Colors.transparent,
    builder: (_) => _MusicRoomSheet(player: hub.player, room: hub.room),
  );
}

/// Floating mini-player that sits just above the dock on every tab.
///
/// It follows the same scroll-responsive motion as the bottom dock:
/// scrolling down shrinks it, narrows it and slides it slightly to the right;
/// scrolling up restores its full size smoothly. Tap or swipe up opens the
/// full player, swipe left/right changes track, play/pause and close stay
/// reachable. Closing only hides the bar (audio keeps playing); long-press
/// the close button for a separate Stop playback action.
class MusicMiniPlayer extends StatelessWidget {
  const MusicMiniPlayer({super.key});

  static const Curve _dockEase = Cubic(0.32, 0.72, 0, 1);

  void _showMiniMenu(BuildContext context, MusicPlayerController player) {
    showModalBottomSheet<void>(
      context: context,
      backgroundColor: Colors.transparent,
      builder: (ctx) => Container(
        decoration: BoxDecoration(
          color: AppColors.surface,
          borderRadius: BorderRadius.vertical(top: Radius.circular(22)),
        ),
        padding: const EdgeInsets.fromLTRB(20, 12, 20, 16),
        child: SafeArea(
          top: false,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              ListTile(
                leading: const Icon(Icons.visibility_off_outlined),
                title: const Text('Hide player bar'),
                subtitle: const Text('Audio keeps playing'),
                onTap: () {
                  Navigator.of(ctx).pop();
                  player.dismissMiniPlayer();
                },
              ),
              ListTile(
                leading: const Icon(Icons.stop_circle_outlined),
                title: const Text('Stop playback'),
                onTap: () {
                  Navigator.of(ctx).pop();
                  player.stop();
                },
              ),
            ],
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final hub = MusicHub.instance;
    return ValueListenableBuilder<bool>(
      valueListenable: dockCollapsedByScroll,
      builder: (context, collapsed, _) {
        return AnimatedBuilder(
          animation: hub.player,
          builder: (context, _) {
            final player = hub.player;
            final track = player.current;
            if (track == null || player.miniPlayerDismissed) {
              return const SizedBox.shrink();
            }
            final maxMs = player.duration.inMilliseconds;
            final frac = maxMs > 0
                ? (player.position.inMilliseconds / maxMs).clamp(0.0, 1.0)
                : 0.0;
            return TweenAnimationBuilder<double>(
              tween: Tween<double>(begin: 0, end: collapsed ? 1 : 0),
              duration: const Duration(milliseconds: 340),
              curve: _dockEase,
              builder: (context, t, _) {
                return LayoutBuilder(
                  builder: (context, constraints) {
                    final available = constraints.maxWidth;
                    final fullWidth = (available - 24).clamp(0.0, available);
                    // Navbar-style collapse: width narrows and the bar shifts
                    // to the right while its height gives way.
                    final shutWidth = (fullWidth * 0.80).clamp(
                      250.0,
                      fullWidth,
                    );
                    final shrink = fullWidth - shutWidth;
                    final left = 12 + shrink * 0.85;
                    final right = 12 - shrink * 0.15;
                    final height = 64 - 12 * t;
                    final art = 48 - 12 * t;
                    final padV = 8 - 4 * t;
                    // Fixed slot height: the bar shrinks inside its slot, so
                    // the Scaffold's bottom inset (and the page body) never
                    // relayouts during the scroll animation.
                    return SizedBox(
                      height: 72,
                      child: Padding(
                        padding: EdgeInsets.fromLTRB(left, 0, right, 0),
                        child: Align(
                          alignment: Alignment.bottomCenter,
                          child: Padding(
                            padding: EdgeInsets.only(bottom: padV),
                            child: GestureDetector(
                        behavior: HitTestBehavior.opaque,
                        onVerticalDragEnd: (d) {
                          if ((d.primaryVelocity ?? 0) < -300) {
                            openMusicPlayer(context);
                          }
                        },
                        onHorizontalDragEnd: (d) {
                          final v = d.primaryVelocity ?? 0;
                          if (v < -400) {
                            player.next();
                          } else if (v > 400) {
                            player.previous();
                          }
                        },
                        child: Material(
                          color: AppColors.surface,
                          elevation: 8 - 3 * t,
                          borderRadius: BorderRadius.circular(16 + 6 * t),
                          clipBehavior: Clip.antiAlias,
                          child: InkWell(
                            borderRadius: BorderRadius.circular(16 + 6 * t),
                            onTap: () => openMusicPlayer(context),
                            child: SizedBox(
                              height: height,
                              child: Column(
                                children: [
                                  Expanded(
                                    child: Padding(
                                      padding: const EdgeInsets.fromLTRB(
                                        8,
                                        0,
                                        2,
                                        0,
                                      ),
                                      child: Row(
                                        children: [
                                          ClipRRect(
                                            borderRadius: BorderRadius.circular(
                                              9,
                                            ),
                                            child: MusicArtwork(
                                              url: track.thumbnail,
                                              size: art,
                                            ),
                                          ),
                                          SizedBox(width: 10 - 2 * t),
                                          Expanded(
                                            child: Column(
                                              mainAxisAlignment:
                                                  MainAxisAlignment.center,
                                              crossAxisAlignment:
                                                  CrossAxisAlignment.start,
                                              children: [
                                                Text(
                                                  track.title,
                                                  maxLines: 1,
                                                  overflow:
                                                      TextOverflow.ellipsis,
                                                  style: AppText.body.copyWith(
                                                    color:
                                                        AppColors.textPrimary,
                                                    fontWeight: FontWeight.w600,
                                                    fontSize: 14.5 - 1.5 * t,
                                                  ),
                                                ),
                                                Text(
                                                  player.loading
                                                      ? 'Loading…'
                                                      : (player.error != null
                                                            ? player.error!
                                                            : (player.playbackState ==
                                                                      MusicPlaybackState
                                                                          .stopped
                                                                  ? 'Stopped'
                                                                  : (track.artist
                                                                            .isNotEmpty
                                                                        ? track
                                                                              .artist
                                                                        : (track
                                                                                  .subtitle
                                                                                  .isEmpty
                                                                              ? 'YouTube Music'
                                                                              : track
                                                                                    .subtitle)))),
                                                  maxLines: 1,
                                                  overflow:
                                                      TextOverflow.ellipsis,
                                                  style: AppText.caption
                                                      .copyWith(
                                                        color:
                                                            player.error !=
                                                                null
                                                            ? AppColors.accent
                                                            : AppColors
                                                                  .textSecondary,
                                                      ),
                                                ),
                                              ],
                                            ),
                                          ),
                                          IconButton(
                                            tooltip: player.playing
                                                ? 'Pause'
                                                : 'Play',
                                            onPressed: player.toggle,
                                            visualDensity:
                                                VisualDensity.compact,
                                            padding: EdgeInsets.zero,
                                            constraints: const BoxConstraints(
                                              minWidth: 34,
                                              minHeight: 34,
                                            ),
                                            icon: Icon(
                                              player.playing
                                                  ? Icons.pause_rounded
                                                  : Icons.play_arrow_rounded,
                                              color: AppColors.textPrimary,
                                              size: 27 - 4 * t,
                                            ),
                                          ),
                                          if (fullWidth > 300 || t < 0.5)
                                            IconButton(
                                              tooltip: 'Next',
                                              onPressed: () => player.next(),
                                              visualDensity:
                                                  VisualDensity.compact,
                                              padding: EdgeInsets.zero,
                                              constraints:
                                                  const BoxConstraints(
                                                    minWidth: 32,
                                                    minHeight: 32,
                                                  ),
                                              icon: Icon(
                                                Icons.skip_next_rounded,
                                                color: AppColors.textPrimary,
                                                size: 25 - 4 * t,
                                              ),
                                            ),
                                          GestureDetector(
                                            onLongPress: () => _showMiniMenu(
                                              context,
                                              player,
                                            ),
                                            child: IconButton(
                                              tooltip:
                                                  'Hide player bar (long-press to stop)',
                                              onPressed:
                                                  player.dismissMiniPlayer,
                                              visualDensity:
                                                  VisualDensity.compact,
                                              padding: EdgeInsets.zero,
                                              constraints:
                                                  const BoxConstraints(
                                                    minWidth: 30,
                                                    minHeight: 30,
                                                  ),
                                              icon: Icon(
                                                Icons.close_rounded,
                                                color:
                                                    AppColors.textSecondary,
                                                size: 20 - 2 * t,
                                              ),
                                            ),
                                          ),
                                        ],
                                      ),
                                    ),
                                  ),
                                  LinearProgressIndicator(
                                    value: frac,
                                    minHeight: 2,
                                    backgroundColor: AppColors.surface2,
                                    color: AppColors.accent,
                                  ),
                                ],
                              ),
                            ),
                          ),
                        ),
                      ),
                          ),
                        ),
                      ),
                    );
                  },
                );
              },
            );
          },
        );
      },
    );
  }
}

/// Full player, Huni-style: "Now Playing" header, large artwork, title +
/// artist + share/like, seek bar, prev / white Play pill / next, and a
/// utility row (queue, sleep timer, shuffle, lyrics, repeat). Lyrics open
/// as a full-screen view over the player.
class MusicPlayerScreen extends StatefulWidget {
  const MusicPlayerScreen({
    super.key,
    required this.player,
    required this.room,
    this.onOpenRoom,
  });

  final MusicPlayerController player;
  final MusicRoomController room;
  final VoidCallback? onOpenRoom;

  @override
  State<MusicPlayerScreen> createState() => _MusicPlayerScreenState();
}

class _MusicPlayerScreenState extends State<MusicPlayerScreen> {
  final ScrollController _scroll = ScrollController();

  @override
  void initState() {
    super.initState();
    widget.player.addListener(_refresh);
  }

  void _refresh() {
    if (mounted) setState(() {});
  }

  @override
  void dispose() {
    _scroll.dispose();
    widget.player.removeListener(_refresh);
    super.dispose();
  }

  void _openQueue() {
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (_) => MusicQueueSheet(player: widget.player),
    );
  }

  void _openSleep() {
    showModalBottomSheet<void>(
      context: context,
      backgroundColor: Colors.transparent,
      builder: (_) => MusicSleepSheet(player: widget.player),
    );
  }

  void _openLyrics() {
    Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => MusicLyricsScreen(
          player: widget.player,
          api: MusicHub.instance.api,
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final player = widget.player;
    final track = player.current;
    final store = MusicHub.instance.store;
    final maxMs = player.duration.inMilliseconds;
    final posMs = player.position.inMilliseconds.clamp(
      0,
      maxMs > 0 ? maxMs : 0,
    );
    return DefaultTabController(
      length: 2,
      child: Scaffold(
        backgroundColor: AppColors.bg,
        appBar: AppBar(
          backgroundColor: Colors.transparent,
          elevation: 0,
          bottom: PreferredSize(
            preferredSize: const Size.fromHeight(38),
            child: TabBar(
              indicatorColor: AppColors.accent,
              labelColor: AppColors.textPrimary,
              unselectedLabelColor: AppColors.textSecondary,
              labelStyle: const TextStyle(fontWeight: FontWeight.w700),
              tabs: const [
                Tab(text: 'Now Playing'),
                Tab(text: 'Lyrics'),
              ],
            ),
          ),
          title: Column(
            children: [
              Text(
                'Now Playing',
                style: AppText.caption.copyWith(
                  color: AppColors.textSecondary,
                  fontWeight: FontWeight.w600,
                ),
              ),
              if (widget.room.inRoom)
                Text(
                  'Room ${widget.room.code ?? ''}',
                  style: AppText.caption.copyWith(color: AppColors.accent),
                ),
            ],
          ),
          centerTitle: true,
          actions: [
            IconButton(
              tooltip: 'Listen together',
              onPressed: widget.onOpenRoom,
              icon: Icon(
                widget.room.inRoom
                    ? Icons.groups_rounded
                    : Icons.groups_outlined,
                color: widget.room.inRoom ? AppColors.accent : null,
              ),
            ),
          ],
        ),
        body: SafeArea(
          child: TabBarView(
            children: [
              ListView(
                controller: _scroll,
                padding: const EdgeInsets.fromLTRB(20, 8, 20, 24),
                children: [
                  AnimatedBuilder(
                    animation: _scroll,
                    builder: (context, _) {
                      final t = (_scroll.hasClients
                              ? (_scroll.offset / 140.0)
                              : 0.0)
                          .clamp(0.0, 1.0);
                      final size = MediaQuery.sizeOf(context).width *
                          (0.78 - (0.33 * t));
                      return Center(
                        child: ClipRRect(
                          borderRadius: BorderRadius.circular(18),
                          child: MusicArtwork(
                            url: track?.thumbnail ?? '',
                            size: size,
                          ),
                        ),
                      );
                    },
                  ),
                  const SizedBox(height: 22),
                  Row(
                    children: [
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              track?.title ?? 'Nothing playing',
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: AppText.headline.copyWith(
                                color: AppColors.textPrimary,
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                            const SizedBox(height: 2),
                            GestureDetector(
                              onTap: track == null
                                  ? null
                                  : () => openArtistForTrack(context, track),
                              child: Text(
                                track?.subtitle.isNotEmpty == true
                                    ? track!.subtitle
                                    : (track?.artist.isNotEmpty == true
                                          ? track!.artist
                                          : 'YouTube Music'),
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: AppText.body.copyWith(
                                  color: AppColors.textSecondary,
                                  decoration: TextDecoration.underline,
                                  decorationColor: AppColors.textTertiary,
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                      IconButton(
                        tooltip: 'Share',
                        onPressed: track == null
                            ? null
                            : () => shareMusicTrack(context, track),
                        icon: const Icon(Icons.share_outlined),
                      ),
                      AnimatedBuilder(
                        animation: store,
                        builder: (_, _) => IconButton(
                          tooltip: 'Like',
                          onPressed: track == null
                              ? null
                              : () => store.toggleLiked(track),
                          icon: Icon(
                            track != null && store.isLiked(track)
                                ? Icons.favorite_rounded
                                : Icons.favorite_border_rounded,
                            color: track != null && store.isLiked(track)
                                ? AppColors.accent
                                : null,
                          ),
                        ),
                      ),
                    ],
                  ),
                  if (player.error != null) ...[
                    const SizedBox(height: 8),
                    Text(
                      player.error!,
                      style: AppText.caption.copyWith(color: AppColors.accent),
                    ),
                    if (player.playbackState == MusicPlaybackState.failed)
                      Wrap(
                        spacing: 4,
                        children: [
                          TextButton.icon(
                            onPressed: player.retry,
                            icon: const Icon(Icons.refresh_rounded, size: 18),
                            label: const Text('Retry'),
                          ),
                          TextButton.icon(
                            onPressed: player.stop,
                            icon: const Icon(
                              Icons.stop_circle_outlined,
                              size: 18,
                            ),
                            label: const Text('Stop playback'),
                          ),
                        ],
                      ),
                  ],
                  const SizedBox(height: 14),
                  SliderTheme(
                    data: SliderTheme.of(context).copyWith(
                      thumbShape: const RoundSliderThumbShape(
                        enabledThumbRadius: 7,
                      ),
                      trackHeight: 4,
                    ),
                    child: Slider(
                      min: 0,
                      max: maxMs > 0 ? maxMs.toDouble() : 1,
                      value: maxMs > 0 ? posMs.toDouble() : 0,
                      activeColor: Colors.white,
                      inactiveColor: AppColors.surface2,
                      onChanged: maxMs > 0
                          ? (v) =>
                                player.seek(Duration(milliseconds: v.round()))
                          : null,
                    ),
                  ),
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      Text(musicTime(player.position), style: AppText.caption),
                      Text(musicTime(player.duration), style: AppText.caption),
                    ],
                  ),
                  const SizedBox(height: 8),
                  Row(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      _roundControl(
                        icon: Icons.skip_previous_rounded,
                        tooltip: 'Previous',
                        onPressed: player.previous,
                      ),
                      const SizedBox(width: 18),
                      FilledButton.icon(
                        onPressed: player.loading ? null : player.toggle,
                        style: FilledButton.styleFrom(
                          backgroundColor: Colors.white,
                          foregroundColor: Colors.black,
                          padding: const EdgeInsets.symmetric(
                            horizontal: 34,
                            vertical: 14,
                          ),
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(999),
                          ),
                        ),
                        icon: Icon(
                          player.loading
                              ? Icons.hourglass_empty_rounded
                              : (player.playing
                                    ? Icons.pause_rounded
                                    : Icons.play_arrow_rounded),
                          size: 22,
                        ),
                        label: Text(
                          player.loading
                              ? 'Loading'
                              : (player.playing ? 'Pause' : 'Play'),
                          style: const TextStyle(fontWeight: FontWeight.w700),
                        ),
                      ),
                      const SizedBox(width: 18),
                      _roundControl(
                        icon: Icons.skip_next_rounded,
                        tooltip: 'Next',
                        onPressed: () => player.next(),
                      ),
                    ],
                  ),
                  const SizedBox(height: 20),
                  Wrap(
                    alignment: WrapAlignment.center,
                    spacing: 8,
                    runSpacing: 6,
                    children: [
                      _utilButton(
                        icon: Icons.queue_music_rounded,
                        tooltip: 'Queue',
                        onPressed: _openQueue,
                      ),
                      MusicDownloadButton(track: track),
                      _utilButton(
                        icon: Icons.radio_rounded,
                        tooltip: player.isRadio ? 'Radio is on' : 'Start radio',
                        active: player.isRadio,
                        onPressed: track == null
                            ? () {}
                            : () => player.startRadioFromCurrent(),
                      ),
                      _utilButton(
                        icon: Icons.bedtime_outlined,
                        tooltip: 'Sleep timer',
                        active: player.sleepUntil != null,
                        onPressed: _openSleep,
                      ),
                      _utilButton(
                        icon: Icons.shuffle_rounded,
                        tooltip: 'Shuffle',
                        active: player.shuffle,
                        onPressed: player.toggleShuffle,
                      ),
                      _utilButton(
                        icon: Icons.lyrics_outlined,
                        tooltip: 'Lyrics',
                        onPressed: _openLyrics,
                      ),
                      _utilButton(
                        icon: player.repeatMode == 2
                            ? Icons.repeat_one_rounded
                            : Icons.repeat_rounded,
                        tooltip: 'Repeat',
                        active: player.repeatMode != 0,
                        onPressed: player.cycleRepeat,
                      ),
                      _utilButton(
                        icon: Icons.info_outline_rounded,
                        tooltip: 'Song details',
                        onPressed: track == null
                            ? () {}
                            : () => openSongDetails(context, track),
                      ),
                      _utilButton(
                        icon: Icons.stop_circle_outlined,
                        tooltip: 'Stop playback',
                        onPressed: player.stop,
                      ),
                    ],
                  ),
                ],
              ),
              _InlineLyricsTab(player: widget.player),
            ],
          ),
        ),
      ),
    );
  }

  Widget _roundControl({
    required IconData icon,
    required String tooltip,
    required VoidCallback onPressed,
  }) => IconButton(
    tooltip: tooltip,
    onPressed: onPressed,
    style: IconButton.styleFrom(
      backgroundColor: AppColors.surface2,
      padding: const EdgeInsets.all(14),
    ),
    icon: Icon(icon, size: 26),
  );

  Widget _utilButton({
    required IconData icon,
    required String tooltip,
    required VoidCallback onPressed,
    bool active = false,
  }) => IconButton(
    tooltip: tooltip,
    onPressed: onPressed,
    style: IconButton.styleFrom(
      backgroundColor: active ? AppColors.accentSoft : AppColors.surface2,
      padding: const EdgeInsets.all(12),
    ),
    icon: Icon(icon, color: active ? AppColors.accent : null),
  );
}

Future<void> shareMusicTrack(BuildContext context, MusicTrack track) async {
  try {
    await SharePlus.instance.share(
      ShareParams(
        subject: track.title,
        text:
            '${track.title}'
            '${track.artist.isEmpty ? '' : ' — ${track.artist}'}'
            '${track.videoId.isEmpty ? '' : '\nhttps://music.youtube.com/watch?v=${track.videoId}'}',
      ),
    );
  } catch (_) {
    /* best-effort */
  }
}

/// Queue sheet: reorder by tapping a row to jump, remove, shuffle/repeat.
class MusicQueueSheet extends StatelessWidget {
  const MusicQueueSheet({super.key, required this.player});

  final MusicPlayerController player;

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: player,
      builder: (context, _) => Container(
        constraints: BoxConstraints(
          maxHeight: MediaQuery.sizeOf(context).height * 0.82,
        ),
        decoration: BoxDecoration(
          color: AppColors.surface,
          borderRadius: BorderRadius.vertical(top: Radius.circular(22)),
        ),
        padding: const EdgeInsets.fromLTRB(20, 12, 20, 16),
        child: SafeArea(
          top: false,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Center(
                child: Container(
                  width: 40,
                  height: 4,
                  decoration: BoxDecoration(
                    color: AppColors.textTertiary.withValues(alpha: 0.4),
                    borderRadius: BorderRadius.circular(2),
                  ),
                ),
              ),
              const SizedBox(height: 14),
              Row(
                children: [
                  Expanded(child: Text('Queue', style: AppText.title)),
                  TextButton.icon(
                    onPressed: player.current == null
                        ? null
                        : () => player.startRadioFromCurrent(),
                    icon: Icon(
                      Icons.radio_rounded,
                      size: 18,
                      color: player.isRadio
                          ? AppColors.accent
                          : AppColors.textSecondary,
                    ),
                    label: Text(
                      player.isRadio ? 'Radio on' : 'Start radio',
                      style: TextStyle(
                        color: player.isRadio
                            ? AppColors.accent
                            : AppColors.textSecondary,
                      ),
                    ),
                  ),
                  TextButton(
                    onPressed: player.current == null ? null : player.stop,
                    child: const Text('Stop'),
                  ),
                  TextButton(
                    onPressed: player.queue.isEmpty ? null : player.clearQueue,
                    child: const Text('Clear'),
                  ),
                ],
              ),
              const SizedBox(height: 4),
              Text(
                '${player.queue.length} songs'
                '${player.isRadio ? ' • YouTube Music radio' : ''}',
                style: AppText.caption.copyWith(color: AppColors.textSecondary),
              ),
              const SizedBox(height: 10),
              Flexible(
                child: player.queue.isEmpty
                    ? Padding(
                        padding: const EdgeInsets.symmetric(vertical: 24),
                        child: Text(
                          'Queue is empty.',
                          style: AppText.body.copyWith(
                            color: AppColors.textSecondary,
                          ),
                        ),
                      )
                    : ReorderableListView.builder(
                        shrinkWrap: true,
                        buildDefaultDragHandles: false,
                        itemCount: player.queue.length,
                        onReorder: player.reorder,
                        itemBuilder: (_, i) {
                          final t = player.queue[i];
                          final isCurrent = i == player.index;
                          return ListTile(
                            key: ValueKey('${t.key}-$i'),
                            leading: ClipRRect(
                              borderRadius: BorderRadius.circular(10),
                              child: MusicArtwork(url: t.thumbnail, size: 44),
                            ),
                            title: Text(
                              t.title,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                color: isCurrent
                                    ? AppColors.accent
                                    : AppColors.textPrimary,
                                fontWeight: isCurrent
                                    ? FontWeight.w700
                                    : FontWeight.w500,
                              ),
                            ),
                            subtitle: t.subtitle.isEmpty
                                ? null
                                : Text(
                                    t.subtitle,
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                  ),
                            trailing: Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                IconButton(
                                  tooltip: 'Remove',
                                  icon: const Icon(
                                    Icons.close_rounded,
                                    size: 20,
                                  ),
                                  onPressed: () => player.removeAt(i),
                                ),
                                ReorderableDragStartListener(
                                  index: i,
                                  child: const Padding(
                                    padding: EdgeInsets.all(8),
                                    child: Icon(
                                      Icons.drag_handle_rounded,
                                      size: 20,
                                      color: AppColors.textTertiary,
                                    ),
                                  ),
                                ),
                              ],
                            ),
                            onTap: () => player.jumpTo(i),
                          );
                        },
                      ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Sleep timer picker.
class MusicSleepSheet extends StatefulWidget {
  const MusicSleepSheet({super.key, required this.player});

  final MusicPlayerController player;

  @override
  State<MusicSleepSheet> createState() => _MusicSleepSheetState();
}

class _MusicSleepSheetState extends State<MusicSleepSheet> {
  @override
  Widget build(BuildContext context) {
    final player = widget.player;
    final options = <(String, Duration?)>[
      ('Off', null),
      ('5 minutes', const Duration(minutes: 5)),
      ('10 minutes', const Duration(minutes: 10)),
      ('15 minutes', const Duration(minutes: 15)),
      ('30 minutes', const Duration(minutes: 30)),
      ('1 hour', const Duration(hours: 1)),
      ('End of track', const Duration(seconds: 1)),
    ];
    return Container(
      decoration: BoxDecoration(
        color: AppColors.surface,
        borderRadius: BorderRadius.vertical(top: Radius.circular(22)),
      ),
      padding: const EdgeInsets.fromLTRB(20, 12, 20, 16),
      child: SafeArea(
        top: false,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Center(
              child: Container(
                width: 40,
                height: 4,
                decoration: BoxDecoration(
                  color: AppColors.textTertiary.withValues(alpha: 0.4),
                  borderRadius: BorderRadius.circular(2),
                ),
              ),
            ),
            const SizedBox(height: 14),
            Row(
              children: [
                const Icon(Icons.bedtime_outlined),
                const SizedBox(width: 10),
                Text('Sleep timer', style: AppText.title),
              ],
            ),
            if (player.sleepUntil != null) ...[
              const SizedBox(height: 6),
              Text(
                'Stops at ${player.sleepUntil}',
                style: AppText.caption.copyWith(color: AppColors.textSecondary),
              ),
            ],
            const SizedBox(height: 8),
            for (final (label, dur) in options)
              ListTile(
                title: Text(label),
                trailing: (dur == null && player.sleepUntil == null)
                    ? Icon(Icons.check_rounded, color: AppColors.accent)
                    : null,
                onTap: () {
                  player.setSleepTimer(dur);
                  Navigator.of(context).pop();
                },
              ),
          ],
        ),
      ),
    );
  }
}

/// Timed lyrics view. Fetches YouTube Music lyrics for the current track
/// (LRCLIB as fallback), highlights the active line, tap-to-seek, with a
/// Re-sync (refetch) button — the Huni/BetterLyrics shape.
class MusicLyricsScreen extends StatefulWidget {
  const MusicLyricsScreen({super.key, required this.player, required this.api});

  final MusicPlayerController player;
  final YtMusicApi api;

  @override
  State<MusicLyricsScreen> createState() => _MusicLyricsScreenState();
}

class _MusicLyricsScreenState extends State<MusicLyricsScreen> {
  final MusicLyricsApi _lyricsApi = MusicLyricsApi();
  final LyricsClock _clock = LyricsClock();
  MusicLyrics? _lyrics;
  bool _loading = true;
  int _offsetMs = 0;
  String _loadedKey = '';
  String _requestKey = '';
  int _requestId = 0;
  int _scrolledIndex = -2;
  Timer? _ticker;
  final ScrollController _scroll = ScrollController();

  @override
  void initState() {
    super.initState();
    widget.player.addListener(_refresh);
    unawaited(_load());
  }

  bool get _isPlayingNow =>
      widget.player.playing &&
      widget.player.playbackState == MusicPlaybackState.playing;

  void _syncClock() {
    _clock.anchor(
      LyricsTiming.displayPosition(widget.player.position, _offsetMs),
      running: _isPlayingNow,
    );
    _syncTicker();
  }

  void _syncTicker() {
    if (_isPlayingNow && _lyrics != null && _lyrics!.synced) {
      _ticker ??= Timer.periodic(const Duration(milliseconds: 100), (_) {
        if (!mounted) return;
        if (!_isPlayingNow) {
          _syncTicker();
          return;
        }
        setState(() {});
        _maybeAutoScroll();
      });
    } else {
      _ticker?.cancel();
      _ticker = null;
    }
  }

  void _refresh() {
    final key = widget.player.current?.key ?? '';
    if (key.isNotEmpty && key != _loadedKey && key != _requestKey) {
      // A new track always supersedes any older request.
      unawaited(_load());
    } else if (key == _loadedKey && key != _requestKey) {
      // Switched back to the already-loaded track while another was pending.
      _requestId++;
      _requestKey = key;
      _loading = false;
    } else {
      _syncClock();
    }
    if (mounted) setState(() {});
    _maybeAutoScroll();
  }

  @override
  void dispose() {
    _ticker?.cancel();
    widget.player.removeListener(_refresh);
    _scroll.dispose();
    super.dispose();
  }

  Future<void> _load({bool force = false}) async {
    final t = widget.player.current;
    if (t == null) {
      if (mounted) setState(() => _loading = false);
      return;
    }
    final req = ++_requestId;
    final changed = _loadedKey != t.key;
    _requestKey = t.key;
    setState(() => _loading = true);
    final savedOffset = await _lyricsApi.offsetMs(t.key);
    if (!mounted || req != _requestId) return;
    var res = force || changed ? null : await _lyricsApi.cached(t.key);
    if (!mounted || req != _requestId) return;
    res ??= await _lyricsApi.fetch(
      trackKey: t.key,
      title: t.title,
      artist: t.artist,
      album: t.album,
      duration: widget.player.duration > Duration.zero
          ? widget.player.duration
          : t.duration,
      fromYouTube: t.videoId.isEmpty
          ? null
          : () => widget.api.lyrics(t.videoId),
      force: force,
    );
    // A late answer for an old track or an older request is dropped.
    if (!mounted ||
        req != _requestId ||
        widget.player.current?.key != t.key) {
      return;
    }
    setState(() {
      _lyrics = res;
      _offsetMs = savedOffset;
      _loadedKey = t.key;
      _requestKey = '';
      _loading = false;
      _scrolledIndex = -2;
    });
    _syncClock();
    _maybeAutoScroll();
  }

  Future<void> _shiftOffset(int deltaMs) async {
    final key = _loadedKey;
    final next = (_offsetMs + deltaMs).clamp(-15000, 15000);
    setState(() => _offsetMs = next);
    _syncClock();
    if (key.isNotEmpty) await _lyricsApi.setOffsetMs(key, next);
    _maybeAutoScroll();
  }

  void _maybeAutoScroll() {
    final lyrics = _lyrics;
    if (lyrics == null || !lyrics.synced || !_scroll.hasClients) return;
    final active = LyricsTiming.activeIndex(lyrics, _clock.position);
    if (active < 0 || active == _scrolledIndex) return;
    _scrolledIndex = active;
    final target = (active * 56.0 - 180).clamp(
      0.0,
      _scroll.position.maxScrollExtent,
    );
    _scroll.animateTo(
      target,
      duration: const Duration(milliseconds: 350),
      curve: Curves.easeOutCubic,
    );
  }

  @override
  Widget build(BuildContext context) {
    final player = widget.player;
    final track = player.current;
    final lyrics = _lyrics;
    final displayPos = _clock.position;
    final active = (lyrics != null && lyrics.synced)
        ? LyricsTiming.activeIndex(lyrics, displayPos)
        : -1;
    final maxMs = player.duration.inMilliseconds;
    final lyricsView = _loading
        ? const Center(child: CircularProgressIndicator(strokeWidth: 2))
        : lyrics == null || lyrics.isEmpty
        ? Center(
            child: Padding(
              padding: const EdgeInsets.all(24),
              child: Text(
                'No lyrics found for this song.',
                textAlign: TextAlign.center,
                style: AppText.body.copyWith(color: AppColors.textSecondary),
              ),
            ),
          )
        : ListView.builder(
            controller: _scroll,
            padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 20),
            itemCount: lyrics.lines.length,
            itemBuilder: (_, i) {
              final line = lyrics.lines[i];
              final isActive = i == active;
              return InkWell(
                borderRadius: BorderRadius.circular(12),
                onTap: lyrics.synced
                    ? () => player.seek(
                        LyricsTiming.seekPosition(line.time, _offsetMs),
                      )
                    : null,
                child: Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 12,
                    vertical: 10,
                  ),
                  decoration: BoxDecoration(
                    color: isActive
                        ? AppColors.accent.withValues(alpha: 0.16)
                        : Colors.transparent,
                    borderRadius: BorderRadius.circular(12),
                  ),
                  child: _LyricLineText(
                    line: line,
                    active: isActive,
                    positionMs: displayPos.inMilliseconds,
                    lineEndMs: LyricsTiming.lineEndMs(lyrics, i),
                  ),
                ),
              );
            },
          );
    final offsetRow = lyrics == null
        ? null
        : Padding(
            padding: const EdgeInsets.only(bottom: 8),
            child: Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                TextButton.icon(
                  onPressed: () => _shiftOffset(-500),
                  icon: const Icon(Icons.remove_rounded, size: 16),
                  label: const Text('0.5s'),
                ),
                Text(
                  'Offset ${_offsetMs >= 0 ? '+' : ''}'
                  '${(_offsetMs / 1000).toStringAsFixed(1)}s',
                  style: AppText.caption.copyWith(
                    color: AppColors.textSecondary,
                  ),
                ),
                TextButton.icon(
                  onPressed: () => _shiftOffset(500),
                  icon: const Icon(Icons.add_rounded, size: 16),
                  label: const Text('0.5s'),
                ),
                const SizedBox(width: 6),
                IconButton(
                  tooltip: 'Re-sync lyrics',
                  onPressed: () => _load(force: true),
                  icon: const Icon(Icons.sync_rounded, size: 18),
                ),
              ],
            ),
          );
    final transport = Container(
      padding: const EdgeInsets.fromLTRB(16, 10, 16, 14),
      decoration: BoxDecoration(
        color: AppColors.surface,
        border: Border(top: BorderSide(color: AppColors.hairline, width: 0.5)),
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Row(
            children: [
              ClipRRect(
                borderRadius: BorderRadius.circular(8),
                child: MusicArtwork(url: track?.thumbnail ?? '', size: 44),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      track?.title ?? '',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: AppText.body.copyWith(
                        color: AppColors.textPrimary,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    Text(
                      track?.artist ?? '',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: AppText.caption.copyWith(
                        color: AppColors.textSecondary,
                      ),
                    ),
                  ],
                ),
              ),
              IconButton(
                tooltip: player.playing ? 'Pause' : 'Play',
                onPressed: player.toggle,
                icon: Icon(
                  player.playing
                      ? Icons.pause_rounded
                      : Icons.play_arrow_rounded,
                  size: 28,
                ),
              ),
            ],
          ),
          const SizedBox(height: 8),
          SliderTheme(
            data: SliderTheme.of(context).copyWith(
              thumbShape: const RoundSliderThumbShape(enabledThumbRadius: 6),
              trackHeight: 3,
            ),
            child: Slider(
              min: 0,
              max: maxMs > 0 ? maxMs.toDouble() : 1,
              value: maxMs > 0
                  ? player.position.inMilliseconds.clamp(0, maxMs).toDouble()
                  : 0,
              activeColor: Colors.white,
              inactiveColor: AppColors.surface2,
              onChanged: maxMs > 0
                  ? (v) => player.seek(Duration(milliseconds: v.round()))
                  : null,
            ),
          ),
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Text(musicTime(player.position), style: AppText.caption),
              Text(musicTime(player.duration), style: AppText.caption),
            ],
          ),
        ],
      ),
    );
    return Scaffold(
      backgroundColor: AppColors.bg,
      appBar: AppBar(
        backgroundColor: Colors.transparent,
        elevation: 0,
        title: Text(
          lyrics == null ? 'Lyrics' : 'Lyrics from ${lyrics.source}',
          style: AppText.caption.copyWith(color: AppColors.textSecondary),
        ),
        centerTitle: true,
      ),
      body: SafeArea(
        child: LayoutBuilder(
          builder: (context, constraints) {
            final landscape = constraints.maxWidth > constraints.maxHeight;
            if (landscape) {
              // Landscape: lyrics on the left, controls on the right.
              return Row(
                children: [
                  Expanded(
                    child: Column(
                      children: [
                        Expanded(child: lyricsView),
                        if (offsetRow != null) offsetRow,
                      ],
                    ),
                  ),
                  Container(
                    width: 330,
                    decoration: BoxDecoration(
                      color: AppColors.surface,
                      border: Border(
                        left: BorderSide(color: AppColors.hairline, width: 0.5),
                      ),
                    ),
                    child: Center(
                      child: SingleChildScrollView(child: transport),
                    ),
                  ),
                ],
              );
            }
            // Portrait: lyrics above the transport controls.
            return Column(
              children: [
                Expanded(child: lyricsView),
                if (offsetRow != null) offsetRow,
                transport,
              ],
            );
          },
        ),
      ),
    );
  }
}

/// Offline download button for the current track. Shows download, progress,
/// done, or failed state; tapping a finished download removes it.
class MusicDownloadButton extends StatelessWidget {
  const MusicDownloadButton({super.key, required this.track});

  final MusicTrack? track;

  @override
  Widget build(BuildContext context) {
    final hub = MusicHub.instance;
    return AnimatedBuilder(
      animation: Listenable.merge([hub.downloads, hub.player]),
      builder: (context, _) {
        final t = track;
        final id = t?.videoId ?? '';
        if (t == null || id.isEmpty || t.isLocal) {
          return IconButton(
            tooltip: 'Download for offline',
            onPressed: null,
            style: IconButton.styleFrom(
              backgroundColor: AppColors.surface2,
              padding: const EdgeInsets.all(12),
            ),
            icon: const Icon(Icons.download_rounded),
          );
        }
        final downloads = hub.downloads;
        final done = downloads.isDownloaded(id);
        final busy = downloads.isDownloading(id);
        final failed = downloads.hasFailed(id);
        final progress = downloads.progressOf(id);
        return IconButton(
          tooltip: done
              ? 'Remove download'
              : busy
              ? 'Cancel download'
              : failed
              ? 'Retry download'
              : 'Download for offline',
          onPressed: () async {
            if (busy) {
              downloads.cancel(id);
              return;
            }
            if (done) {
              await downloads.delete(id);
              return;
            }
            final ok = await downloads.download(t, hub.api.audioUrl);
            if (!ok && context.mounted) {
              ScaffoldMessenger.maybeOf(context)?.showSnackBar(
                const SnackBar(
                  content: Text('Download failed. Check your connection.'),
                ),
              );
            }
          },
          style: IconButton.styleFrom(
            backgroundColor: done ? AppColors.accentSoft : AppColors.surface2,
            padding: const EdgeInsets.all(12),
          ),
          icon: busy
              ? SizedBox(
                  width: 22,
                  height: 22,
                  child: CircularProgressIndicator(
                    value: progress,
                    strokeWidth: 2,
                    color: AppColors.accent,
                  ),
                )
              : Icon(
                  done
                      ? Icons.download_done_rounded
                      : failed
                      ? Icons.download_for_offline_outlined
                      : Icons.download_rounded,
                  color: done || failed ? AppColors.accent : null,
                ),
        );
      },
    );
  }
}

/// One lyric line. When the provider gave word timing (BetterLyrics TTML),
/// words light up as they are sung; otherwise the whole active line stands out.
class _LyricLineText extends StatelessWidget {
  const _LyricLineText({
    required this.line,
    required this.active,
    required this.positionMs,
    this.lineEndMs = 1 << 40,
  });

  final LyricLine line;
  final bool active;
  final int positionMs;
  final int lineEndMs;

  @override
  Widget build(BuildContext context) {
    final base = TextStyle(
      fontSize: active ? 20 : 16,
      fontWeight: active ? FontWeight.w700 : FontWeight.w500,
      color: active ? Colors.white : AppColors.textSecondary,
      height: 1.35,
    );
    if (line.words.isEmpty) return Text(line.text, style: base);
    // A word is highlighted only inside its own [start, end) interval.
    final activeWord = active
        ? LyricsTiming.activeWordIndex(
            line,
            positionMs,
            lineEndMs: lineEndMs,
          )
        : -1;
    return Text.rich(
      TextSpan(
        style: base,
        children: [
          for (var i = 0; i < line.words.length; i++)
            TextSpan(
              text: line.words[i].text,
              style: i == activeWord
                  ? base.copyWith(
                      color: AppColors.accent,
                      fontWeight: FontWeight.w800,
                    )
                  : base,
            ),
        ],
      ),
    );
  }
}

/// Lyrics tab inside the full player. Swipe between Now Playing and Lyrics.
class _InlineLyricsTab extends StatefulWidget {
  const _InlineLyricsTab({required this.player});

  final MusicPlayerController player;

  @override
  State<_InlineLyricsTab> createState() => _InlineLyricsTabState();
}

class _InlineLyricsTabState extends State<_InlineLyricsTab> {
  final MusicLyricsApi _api = MusicLyricsApi();
  final LyricsClock _clock = LyricsClock();
  final ScrollController _scroll = ScrollController();
  MusicLyrics? _lyrics;
  bool _loading = true;
  int _offsetMs = 0;
  String _key = '';
  String _requestKey = '';
  int _requestId = 0;
  Timer? _ticker;

  @override
  void initState() {
    super.initState();
    widget.player.addListener(_refresh);
    unawaited(_load());
  }

  @override
  void dispose() {
    _ticker?.cancel();
    widget.player.removeListener(_refresh);
    _scroll.dispose();
    super.dispose();
  }

  bool get _isPlayingNow =>
      widget.player.playing &&
      widget.player.playbackState == MusicPlaybackState.playing;

  void _syncClock() {
    _clock.anchor(
      LyricsTiming.displayPosition(widget.player.position, _offsetMs),
      running: _isPlayingNow,
    );
    if (_isPlayingNow && _lyrics != null && _lyrics!.synced) {
      _ticker ??= Timer.periodic(const Duration(milliseconds: 100), (_) {
        if (!mounted) return;
        if (!_isPlayingNow) {
          _ticker?.cancel();
          _ticker = null;
          return;
        }
        setState(() {});
      });
    } else {
      _ticker?.cancel();
      _ticker = null;
    }
  }

  void _refresh() {
    final key = widget.player.current?.key ?? '';
    if (key.isNotEmpty && key != _key && key != _requestKey) {
      // A new track always supersedes any older request.
      unawaited(_load());
    } else if (key == _key && key != _requestKey) {
      _requestId++;
      _requestKey = key;
      _loading = false;
    } else {
      _syncClock();
    }
    if (mounted) setState(() {});
  }

  Future<void> _load({bool force = false}) async {
    final t = widget.player.current;
    if (t == null) {
      if (mounted) setState(() => _loading = false);
      return;
    }
    final req = ++_requestId;
    final changed = _key != t.key;
    _requestKey = t.key;
    setState(() => _loading = true);
    final off = await _api.offsetMs(t.key);
    if (!mounted || req != _requestId) return;
    var res = force || changed ? null : await _api.cached(t.key);
    if (!mounted || req != _requestId) return;
    res ??= await _api.fetch(
      trackKey: t.key,
      title: t.title,
      artist: t.artist,
      album: t.album,
      duration: widget.player.duration > Duration.zero
          ? widget.player.duration
          : t.duration,
      fromYouTube: t.videoId.isEmpty
          ? null
          : () => MusicHub.instance.api.lyrics(t.videoId),
      force: force,
    );
    // Drop a late answer for an old track or an older request.
    if (!mounted ||
        req != _requestId ||
        widget.player.current?.key != t.key) {
      return;
    }
    setState(() {
      _lyrics = res;
      _offsetMs = off;
      _key = t.key;
      _requestKey = '';
      _loading = false;
    });
    _syncClock();
  }

  Future<void> _shiftOffset(int deltaMs) async {
    final next = (_offsetMs + deltaMs).clamp(-15000, 15000);
    setState(() => _offsetMs = next);
    _syncClock();
    if (_key.isNotEmpty) await _api.setOffsetMs(_key, next);
  }

  @override
  Widget build(BuildContext context) {
    final lyrics = _lyrics;
    final displayPos = _clock.position;
    final active = (lyrics != null && lyrics.synced)
        ? LyricsTiming.activeIndex(lyrics, displayPos)
        : -1;
    final posMs = displayPos.inMilliseconds;
    if (_loading) {
      return const Center(child: CircularProgressIndicator(strokeWidth: 2));
    }
    if (lyrics == null || lyrics.isEmpty) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Text(
            'No lyrics found for this song.',
            textAlign: TextAlign.center,
            style: AppText.body.copyWith(color: AppColors.textSecondary),
          ),
        ),
      );
    }
    return Column(
      children: [
        Expanded(
          child: ListView.builder(
            controller: _scroll,
            padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 12),
            itemCount: lyrics.lines.length,
            itemBuilder: (_, i) {
              final line = lyrics.lines[i];
              final isActive = i == active;
              return InkWell(
                borderRadius: BorderRadius.circular(12),
                onTap: lyrics.synced
                    ? () => widget.player.seek(
                        LyricsTiming.seekPosition(line.time, _offsetMs),
                      )
                    : null,
                child: Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 12,
                    vertical: 10,
                  ),
                  decoration: BoxDecoration(
                    color: isActive
                        ? AppColors.accent.withValues(alpha: 0.16)
                        : Colors.transparent,
                    borderRadius: BorderRadius.circular(12),
                  ),
                  child: _LyricLineText(
                    line: line,
                    active: isActive,
                    positionMs: posMs,
                    lineEndMs: LyricsTiming.lineEndMs(lyrics, i),
                  ),
                ),
              );
            },
          ),
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(12, 0, 12, 10),
          child: Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Text(
                lyrics.source == 'BetterLyrics'
                    ? 'BetterLyrics'
                    : 'Lyrics from ${lyrics.source}',
                style: AppText.caption.copyWith(color: AppColors.textSecondary),
              ),
              const SizedBox(width: 10),
              TextButton.icon(
                onPressed: () => _shiftOffset(-500),
                icon: const Icon(Icons.remove_rounded, size: 15),
                label: const Text('0.5s'),
              ),
              Text(
                '${_offsetMs >= 0 ? '+' : ''}'
                '${(_offsetMs / 1000).toStringAsFixed(1)}s',
                style: AppText.caption.copyWith(color: AppColors.textSecondary),
              ),
              TextButton.icon(
                onPressed: () => _shiftOffset(500),
                icon: const Icon(Icons.add_rounded, size: 15),
                label: const Text('0.5s'),
              ),
              IconButton(
                tooltip: 'Re-sync lyrics',
                onPressed: () => _load(force: true),
                icon: const Icon(Icons.sync_rounded, size: 18),
              ),
            ],
          ),
        ),
      ],
    );
  }
}

/// Listen-together sheet (start / join / manage), moved from the old
/// MusicScreen so the player and the Music tab share one implementation.
class _MusicRoomSheet extends StatefulWidget {
  const _MusicRoomSheet({required this.player, required this.room});

  final MusicPlayerController player;
  final MusicRoomController room;

  @override
  State<_MusicRoomSheet> createState() => _MusicRoomSheetState();
}

class _MusicRoomSheetState extends State<_MusicRoomSheet> {
  final TextEditingController _code = TextEditingController();
  bool _busy = false;

  @override
  void initState() {
    super.initState();
    widget.room.addListener(_refresh);
  }

  void _refresh() {
    if (mounted) setState(() {});
  }

  @override
  void dispose() {
    widget.room.removeListener(_refresh);
    _code.dispose();
    super.dispose();
  }

  Future<void> _host() async {
    final track = widget.player.current;
    if (track == null) {
      ScaffoldMessenger.maybeOf(context)?.showSnackBar(
        const SnackBar(content: Text('Play a song first, then start a room.')),
      );
      return;
    }
    setState(() => _busy = true);
    await widget.room.host(track);
    if (mounted) setState(() => _busy = false);
  }

  Future<void> _join() async {
    final code = _code.text.trim();
    if (code.isEmpty) return;
    setState(() => _busy = true);
    await widget.room.join(code);
    if (mounted) setState(() => _busy = false);
  }

  @override
  Widget build(BuildContext context) {
    final room = widget.room;
    return Container(
      decoration: BoxDecoration(
        color: AppColors.surface,
        borderRadius: BorderRadius.vertical(top: Radius.circular(22)),
      ),
      padding: const EdgeInsets.fromLTRB(20, 12, 20, 24),
      child: SafeArea(
        top: false,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Icon(Icons.groups_rounded, color: AppColors.accent),
                const SizedBox(width: 10),
                Expanded(child: Text('Listen together', style: AppText.title)),
              ],
            ),
            const SizedBox(height: 12),
            if (!room.inRoom) ...[
              Text(
                'Start a room and everyone hears the same song at the same '
                'time, or join a friend with their code.',
                style: AppText.body.copyWith(
                  color: AppColors.textSecondary,
                  height: 1.4,
                ),
              ),
              const SizedBox(height: 16),
              SizedBox(
                width: double.infinity,
                child: FilledButton.icon(
                  onPressed: _busy ? null : _host,
                  style: FilledButton.styleFrom(
                    backgroundColor: AppColors.accent,
                    foregroundColor: Colors.white,
                    minimumSize: const Size.fromHeight(48),
                  ),
                  icon: const Icon(Icons.play_arrow_rounded),
                  label: const Text('Start a room with this song'),
                ),
              ),
              const SizedBox(height: 16),
              TextField(
                controller: _code,
                textCapitalization: TextCapitalization.characters,
                decoration: const InputDecoration(
                  labelText: 'Room code',
                  hintText: 'ABC123',
                ),
                onSubmitted: (_) => _join(),
              ),
              const SizedBox(height: 10),
              SizedBox(
                width: double.infinity,
                child: OutlinedButton(
                  onPressed: _busy ? null : _join,
                  child: const Text('Join room'),
                ),
              ),
            ] else ...[
              Text(
                room.isHost ? 'You are the host' : 'You are listening in',
                style: AppText.caption.copyWith(color: AppColors.textSecondary),
              ),
              const SizedBox(height: 6),
              SelectableText(
                room.code ?? '',
                style: AppText.largeTitle.copyWith(
                  color: AppColors.accent,
                  letterSpacing: 4,
                ),
              ),
              const SizedBox(height: 12),
              Text(
                '${room.participants.length} in the room',
                style: AppText.body.copyWith(color: AppColors.textSecondary),
              ),
              const SizedBox(height: 6),
              for (final p in room.participants)
                Padding(
                  padding: const EdgeInsets.symmetric(vertical: 3),
                  child: Row(
                    children: [
                      const Icon(
                        Icons.person_outline_rounded,
                        size: 18,
                        color: AppColors.textTertiary,
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Text(
                          p.name.isEmpty ? 'Guest' : p.name,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: AppText.body.copyWith(
                            color: AppColors.textPrimary,
                          ),
                        ),
                      ),
                      if (p.userId == room.room?.hostId)
                        Text(
                          'Host',
                          style: AppText.caption.copyWith(
                            color: AppColors.accent,
                          ),
                        ),
                    ],
                  ),
                ),
              const SizedBox(height: 16),
              SizedBox(
                width: double.infinity,
                child: OutlinedButton(
                  onPressed: () async {
                    await room.leave();
                    if (context.mounted) Navigator.of(context).pop();
                  },
                  child: const Text('Leave room'),
                ),
              ),
            ],
            if (room.error != null) ...[
              const SizedBox(height: 10),
              Text(
                room.error!,
                style: AppText.caption.copyWith(color: AppColors.accent),
              ),
            ],
          ],
        ),
      ),
    );
  }
}
