import 'dart:async';

import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/material.dart';
import 'package:share_plus/share_plus.dart';

import '../../core/theme/app_colors.dart';
import '../../core/theme/app_text.dart';
import 'music_hub.dart';
import 'music_lyrics.dart';
import 'music_player.dart';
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

/// Opens the full Huni-style player as a route above the shell.
void openMusicPlayer(BuildContext context) {
  final hub = MusicHub.instance;
  hub.ensureStarted();
  Navigator.of(context).push(
    MaterialPageRoute<void>(
      builder: (_) => MusicPlayerScreen(
        player: hub.player,
        room: hub.room,
        onOpenRoom: () => openMusicRoom(context),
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
/// Tap or swipe up → full player. Swipe left/right → previous/next.
/// Play/pause and next stay reachable without opening the player.
class MusicMiniPlayer extends StatelessWidget {
  const MusicMiniPlayer({super.key});

  @override
  Widget build(BuildContext context) {
    final hub = MusicHub.instance;
    return AnimatedBuilder(
      animation: hub.player,
      builder: (context, _) {
        final player = hub.player;
        final track = player.current;
        if (track == null) return const SizedBox.shrink();
        final maxMs = player.duration.inMilliseconds;
        final frac = maxMs > 0
            ? (player.position.inMilliseconds / maxMs).clamp(0.0, 1.0)
            : 0.0;
        return Padding(
          padding: const EdgeInsets.fromLTRB(12, 0, 12, 8),
          child: GestureDetector(
            onVerticalDragEnd: (d) {
              if ((d.primaryVelocity ?? 0) < -300) openMusicPlayer(context);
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
              elevation: 8,
              borderRadius: BorderRadius.circular(18),
              child: InkWell(
                borderRadius: BorderRadius.circular(18),
                onTap: () => openMusicPlayer(context),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Padding(
                      padding: const EdgeInsets.fromLTRB(10, 8, 6, 8),
                      child: Row(
                        children: [
                          ClipRRect(
                            borderRadius: BorderRadius.circular(10),
                            child: MusicArtwork(url: track.thumbnail, size: 46),
                          ),
                          const SizedBox(width: 12),
                          Expanded(
                            child: Column(
                              mainAxisSize: MainAxisSize.min,
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  track.title,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: AppText.body.copyWith(
                                    color: AppColors.textPrimary,
                                    fontWeight: FontWeight.w600,
                                  ),
                                ),
                                Text(
                                  player.loading
                                      ? 'Loading…'
                                      : player.error ??
                                            (track.subtitle.isEmpty
                                                ? 'YouTube Music'
                                                : track.subtitle),
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: AppText.caption.copyWith(
                                    color: player.error != null
                                        ? AppColors.accent
                                        : AppColors.textSecondary,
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
                              color: AppColors.textPrimary,
                              size: 28,
                            ),
                          ),
                          IconButton(
                            tooltip: 'Next',
                            onPressed: () => player.next(),
                            icon: const Icon(
                              Icons.skip_next_rounded,
                              color: AppColors.textPrimary,
                            ),
                          ),
                          const Icon(
                            Icons.keyboard_arrow_up_rounded,
                            color: AppColors.textTertiary,
                            size: 20,
                          ),
                          const SizedBox(width: 2),
                        ],
                      ),
                    ),
                    LinearProgressIndicator(
                      value: frac,
                      minHeight: 2.5,
                      backgroundColor: AppColors.surface2,
                      color: AppColors.accent,
                      borderRadius: BorderRadius.circular(2),
                    ),
                  ],
                ),
              ),
            ),
          ),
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
    widget.player.removeListener(_refresh);
    super.dispose();
  }

  void _openQueue() {
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (_) => _QueueSheet(player: widget.player),
    );
  }

  void _openSleep() {
    showModalBottomSheet<void>(
      context: context,
      backgroundColor: Colors.transparent,
      builder: (_) => _SleepSheet(player: widget.player),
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
    return Scaffold(
      backgroundColor: AppColors.bg,
      appBar: AppBar(
        backgroundColor: Colors.transparent,
        elevation: 0,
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
        child: ListView(
          padding: const EdgeInsets.fromLTRB(20, 8, 20, 24),
          children: [
            Center(
              child: ClipRRect(
                borderRadius: BorderRadius.circular(18),
                child: MusicArtwork(
                  url: track?.thumbnail ?? '',
                  size: MediaQuery.sizeOf(context).width * 0.78,
                ),
              ),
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
                      Text(
                        track?.subtitle.isNotEmpty == true
                            ? track!.subtitle
                            : (track?.artist.isNotEmpty == true
                                  ? track!.artist
                                  : 'YouTube Music'),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: AppText.body.copyWith(
                          color: AppColors.textSecondary,
                        ),
                      ),
                    ],
                  ),
                ),
                IconButton(
                  tooltip: 'Share',
                  onPressed: track == null
                      ? null
                      : () => _shareTrack(context, track),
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
                      color:
                          track != null && store.isLiked(track)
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
            ],
            const SizedBox(height: 14),
            SliderTheme(
              data: SliderTheme.of(context).copyWith(
                thumbShape: const RoundSliderThumbShape(enabledThumbRadius: 7),
                trackHeight: 4,
              ),
              child: Slider(
                min: 0,
                max: maxMs > 0 ? maxMs.toDouble() : 1,
                value: maxMs > 0 ? posMs.toDouble() : 0,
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
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceAround,
              children: [
                _utilButton(
                  icon: Icons.queue_music_rounded,
                  tooltip: 'Queue',
                  onPressed: _openQueue,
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
              ],
            ),
          ],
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

Future<void> _shareTrack(BuildContext context, MusicTrack track) async {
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
class _QueueSheet extends StatelessWidget {
  const _QueueSheet({required this.player});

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
              Text('Queue', style: AppText.title),
              const SizedBox(height: 4),
              Text(
                '${player.queue.length} songs',
                style: AppText.caption.copyWith(
                  color: AppColors.textSecondary,
                ),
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
                    : ListView.builder(
                        shrinkWrap: true,
                        itemCount: player.queue.length,
                        itemBuilder: (_, i) {
                          final t = player.queue[i];
                          final isCurrent = i == player.index;
                          return ListTile(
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
                            trailing: IconButton(
                              tooltip: 'Remove',
                              icon: const Icon(Icons.close_rounded, size: 20),
                              onPressed: () => player.removeAt(i),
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
class _SleepSheet extends StatefulWidget {
  const _SleepSheet({required this.player});

  final MusicPlayerController player;

  @override
  State<_SleepSheet> createState() => _SleepSheetState();
}

class _SleepSheetState extends State<_SleepSheet> {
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
                style: AppText.caption.copyWith(
                  color: AppColors.textSecondary,
                ),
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

/// Timed lyrics view. Fetches LRCLIB lyrics for the current track, highlights
/// the active line, tap-to-seek, with a Re-sync (refetch) button — the
/// Huni/BetterLyrics shape.
class MusicLyricsScreen extends StatefulWidget {
  const MusicLyricsScreen({super.key, required this.player, required this.api});

  final MusicPlayerController player;
  final YtMusicApi api;

  @override
  State<MusicLyricsScreen> createState() => _MusicLyricsScreenState();
}

class _MusicLyricsScreenState extends State<MusicLyricsScreen> {
  final MusicLyricsApi _lyricsApi = MusicLyricsApi();
  MusicLyrics? _lyrics;
  bool _loading = true;
  final ScrollController _scroll = ScrollController();

  @override
  void initState() {
    super.initState();
    widget.player.addListener(_refresh);
    _load();
  }

  void _refresh() {
    if (mounted) setState(() {});
    _maybeAutoScroll();
  }

  @override
  void dispose() {
    widget.player.removeListener(_refresh);
    _scroll.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    final t = widget.player.current;
    if (t == null) {
      if (mounted) setState(() => _loading = false);
      return;
    }
    setState(() => _loading = true);
        final res = await _lyricsApi.fetch(title: t.title, artist: t.artist);
    if (!mounted) return;
    setState(() {
      _lyrics = res;
      _loading = false;
    });
  }

  void _maybeAutoScroll() {
    final lyrics = _lyrics;
    if (lyrics == null || !lyrics.synced || !_scroll.hasClients) return;
    final active = _activeIndex(lyrics);
    if (active < 0) return;
    final target = (active * 56.0 - 180).clamp(0.0, _scroll.position.maxScrollExtent);
    _scroll.animateTo(
      target,
      duration: const Duration(milliseconds: 350),
      curve: Curves.easeOutCubic,
    );
  }

  int _activeIndex(MusicLyrics lyrics) {
    final pos = widget.player.position;
    var active = -1;
    for (var i = 0; i < lyrics.lines.length; i++) {
      if (lyrics.lines[i].time <= pos) {
        active = i;
      } else {
        break;
      }
    }
    return active;
  }

  @override
  Widget build(BuildContext context) {
    final player = widget.player;
    final track = player.current;
    final lyrics = _lyrics;
    final active = (lyrics != null && lyrics.synced)
        ? _activeIndex(lyrics)
        : -1;
    final maxMs = player.duration.inMilliseconds;
    return Scaffold(
      backgroundColor: AppColors.bg,
      appBar: AppBar(
        backgroundColor: Colors.transparent,
        elevation: 0,
        title: Text(
          lyrics == null
              ? 'Lyrics'
              : 'Lyrics from ${lyrics.source}',
          style: AppText.caption.copyWith(color: AppColors.textSecondary),
        ),
        centerTitle: true,
      ),
      body: SafeArea(
        child: Column(
          children: [
            Expanded(
              child: _loading
                  ? const Center(
                      child: CircularProgressIndicator(strokeWidth: 2),
                    )
                  : lyrics == null || lyrics.isEmpty
                  ? Center(
                      child: Padding(
                        padding: const EdgeInsets.all(24),
                        child: Text(
                          'No lyrics found for this song.',
                          textAlign: TextAlign.center,
                          style: AppText.body.copyWith(
                            color: AppColors.textSecondary,
                          ),
                        ),
                      ),
                    )
                  : ListView.builder(
                      controller: _scroll,
                      padding: const EdgeInsets.symmetric(
                        horizontal: 24,
                        vertical: 20,
                      ),
                      itemCount: lyrics.lines.length,
                      itemBuilder: (_, i) {
                        final line = lyrics.lines[i];
                        final isActive = i == active;
                        return InkWell(
                          borderRadius: BorderRadius.circular(12),
                          onTap: lyrics.synced
                              ? () => player.seek(line.time)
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
                            child: Text(
                              line.text,
                              style: TextStyle(
                                fontSize: isActive ? 20 : 16,
                                fontWeight: isActive
                                    ? FontWeight.w700
                                    : FontWeight.w500,
                                color: isActive
                                    ? Colors.white
                                    : AppColors.textSecondary,
                                height: 1.35,
                              ),
                            ),
                          ),
                        );
                      },
                    ),
            ),
            if (lyrics != null && lyrics.synced)
              Padding(
                padding: const EdgeInsets.only(bottom: 8),
                child: OutlinedButton.icon(
                  onPressed: _loading ? null : _load,
                  icon: const Icon(Icons.sync_rounded, size: 16),
                  label: const Text('Re-sync'),
                ),
              ),
            // Keep the bottom transport reachable, like the Huni lyrics view.
            Container(
              padding: const EdgeInsets.fromLTRB(16, 10, 16, 14),
              decoration: BoxDecoration(
                color: AppColors.surface,
                border: Border(
                  top: BorderSide(color: AppColors.hairline, width: 0.5),
                ),
              ),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Row(
                    children: [
                      ClipRRect(
                        borderRadius: BorderRadius.circular(8),
                        child: MusicArtwork(
                          url: track?.thumbnail ?? '',
                          size: 44,
                        ),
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
                      thumbShape: const RoundSliderThumbShape(
                        enabledThumbRadius: 6,
                      ),
                      trackHeight: 3,
                    ),
                    child: Slider(
                      min: 0,
                      max: maxMs > 0 ? maxMs.toDouble() : 1,
                      value: maxMs > 0
                          ? player.position.inMilliseconds
                                .clamp(0, maxMs)
                                .toDouble()
                          : 0,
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
                ],
              ),
            ),
          ],
        ),
      ),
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
                Expanded(
                  child: Text('Listen together', style: AppText.title),
                ),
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
                style: AppText.caption.copyWith(
                  color: AppColors.textSecondary,
                ),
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
