import 'dart:async';
import 'dart:ui' as ui;

import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/material.dart';
import 'package:palette_generator/palette_generator.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../core/cast/cast_controller.dart';
import '../../core/di/injector.dart';
import '../../core/theme/app_colors.dart';
import '../../core/theme/app_text.dart';
import '../player/wavy_seekbar.dart';
import 'music_hub.dart';
import 'music_player.dart';
import 'music_player_prefs.dart';
import 'music_player_ui.dart';
import 'music_room.dart';
import 'music_store.dart';
import 'ytmusic_api.dart';

/// Chooses the player layout from Settings → Appearance → Player style.
class MusicPlayerHost extends StatelessWidget {
  const MusicPlayerHost({
    super.key,
    required this.player,
    required this.room,
    this.onOpenRoom,
  });

  final MusicPlayerController player;
  final MusicRoomController room;
  final VoidCallback? onOpenRoom;

  @override
  Widget build(BuildContext context) {
    return ValueListenableBuilder<int>(
      valueListenable: MusicPlayerPrefs.revision,
      builder: (context, _, _) {
        if (MusicPlayerPrefs.style == MusicPlayerPrefs.styleClassic) {
          return MusicPlayerScreen(
            player: player,
            room: room,
            onOpenRoom: onOpenRoom,
          );
        }
        return ExpressiveMusicPlayer(
          player: player,
          room: room,
          onOpenRoom: onOpenRoom,
        );
      },
    );
  }
}

/// Material 3 Expressive music player, modelled after Metrolist.
///
/// Swipe the artwork left/right to switch tracks, double-tap its sides to
/// seek, swipe up for the queue, and pick background, buttons and slider
/// styles in Settings → Appearance → Player style.
class ExpressiveMusicPlayer extends StatefulWidget {
  const ExpressiveMusicPlayer({
    super.key,
    required this.player,
    required this.room,
    this.onOpenRoom,
  });

  final MusicPlayerController player;
  final MusicRoomController room;
  final VoidCallback? onOpenRoom;

  @override
  State<ExpressiveMusicPlayer> createState() => _ExpressiveMusicPlayerState();
}

class _ExpressiveMusicPlayerState extends State<ExpressiveMusicPlayer> {
  PageController? _pages;
  Color? _dominant;
  String _dominantUrl = '';
  bool _loadingDominant = false;
  bool _scrubbing = false;
  double _scrubMs = 0;
  double _doubleTapDx = 0;

  MusicPlayerController get _player => widget.player;

  @override
  void initState() {
    super.initState();
    _player.addListener(_onPlayer);
    _syncArtwork();
  }

  @override
  void dispose() {
    _player.removeListener(_onPlayer);
    _pages?.dispose();
    super.dispose();
  }

  void _syncArtwork() {
    final art = _player.current?.thumbnail ?? '';
    if (art == _dominantUrl && _dominant != null) return;
    if (art.isEmpty) {
      _dominantUrl = '';
      _dominant = null;
      return;
    }
    if (art == _dominantUrl && _loadingDominant) return;
    _dominantUrl = art;
    _loadingDominant = true;
    unawaited(_extractDominant(art));
  }

  Future<void> _extractDominant(String url) async {
    Color? colour;
    try {
      final palette = await PaletteGenerator.fromImageProvider(
        CachedNetworkImageProvider(url),
        maximumColorCount: 6,
        size: const Size(64, 64),
      );
      colour =
          palette.dominantColor?.color ??
          palette.vibrantColor?.color ??
          palette.mutedColor?.color;
    } catch (_) {
      colour = null;
    }
    _loadingDominant = false;
    if (!mounted || _dominantUrl != url) return;
    setState(() => _dominant = colour);
  }

  void _onPlayer() {
    if (!mounted) return;
    _syncArtwork();
    final idx = _player.index;
    final pages = _pages;
    if (pages != null &&
        pages.hasClients &&
        idx >= 0 &&
        idx < _player.queue.length) {
      final currentPage = pages.page?.round() ?? 0;
      if (currentPage != idx) {
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (!mounted || !pages.hasClients) return;
          final target = _player.index;
          if (target >= 0 &&
              target < _player.queue.length &&
              pages.hasClients &&
              (pages.page?.round() ?? 0) != target) {
            pages.jumpToPage(target);
          }
        });
      }
    }
    setState(() {});
  }

  void _seekBy(int seconds) {
    final max = _player.duration.inMilliseconds;
    var next = _player.position.inMilliseconds + seconds * 1000;
    if (next < 0) next = 0;
    if (max > 0 && next > max) next = max;
    unawaited(_player.seek(Duration(milliseconds: next)));
  }

  void _openQueue() {
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (_) => MusicQueueSheet(player: _player),
    );
  }

  void _openSleep() {
    showModalBottomSheet<void>(
      context: context,
      backgroundColor: Colors.transparent,
      builder: (_) => MusicSleepSheet(player: _player),
    );
  }

  void _openLyrics() {
    Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) =>
            MusicLyricsScreen(player: _player, api: MusicHub.instance.api),
      ),
    );
  }

  Future<void> _openVideo() async {
    final id = _player.current?.videoId ?? '';
    if (id.isEmpty) return;
    await launchUrl(
      Uri.parse('https://music.youtube.com/watch?v=$id'),
      mode: LaunchMode.externalApplication,
    );
  }

  void _openCast() {
    if (!sl.isRegistered<CastController>()) {
      ScaffoldMessenger.maybeOf(context)?.showSnackBar(
        const SnackBar(
          content: Text('Casting is not available on this device.'),
        ),
      );
      return;
    }
    final cast = sl<CastController>();
    showModalBottomSheet<void>(
      context: context,
      backgroundColor: AppColors.surface,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(22)),
      ),
      builder: (ctx) => AnimatedBuilder(
        animation: cast,
        builder: (context, _) => SafeArea(
          top: false,
          child: Padding(
            padding: const EdgeInsets.fromLTRB(20, 16, 20, 20),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Icon(Icons.cast_rounded, color: AppColors.accent),
                    const SizedBox(width: 10),
                    Text('Cast', style: AppText.title),
                  ],
                ),
                const SizedBox(height: 8),
                Text(
                  cast.deviceName != null
                      ? 'Connected to ${cast.deviceName}'
                      : 'No Cast device connected.',
                  style: AppText.body.copyWith(color: AppColors.textSecondary),
                ),
                const SizedBox(height: 14),
                SizedBox(
                  width: double.infinity,
                  child: FilledButton.icon(
                    style: FilledButton.styleFrom(
                      backgroundColor: AppColors.accent,
                    ),
                    onPressed: () => cast.pickDevice(),
                    icon: const Icon(Icons.tv_rounded),
                    label: const Text('Choose cast device'),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  void _openArtist(String artist) {
    final same = _player.queue
        .asMap()
        .entries
        .where(
          (e) =>
              (e.value.artist.isNotEmpty ? e.value.artist : e.value.subtitle) ==
              artist,
        )
        .toList();
    showModalBottomSheet<void>(
      context: context,
      backgroundColor: AppColors.surface,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(22)),
      ),
      builder: (ctx) => SafeArea(
        top: false,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(20, 16, 20, 16),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                artist.isEmpty ? 'Unknown artist' : artist,
                style: AppText.title,
              ),
              const SizedBox(height: 8),
              if (same.isNotEmpty)
                Flexible(
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(maxHeight: 260),
                    child: ListView(
                      shrinkWrap: true,
                      children: [
                        for (final e in same)
                          ListTile(
                            dense: true,
                            contentPadding: EdgeInsets.zero,
                            leading: ClipRRect(
                              borderRadius: BorderRadius.circular(8),
                              child: MusicArtwork(
                                url: e.value.thumbnail,
                                size: 40,
                              ),
                            ),
                            title: Text(
                              e.value.title,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                            ),
                            onTap: () {
                              Navigator.of(ctx).pop();
                              unawaited(_player.jumpTo(e.key));
                            },
                          ),
                      ],
                    ),
                  ),
                ),
              const SizedBox(height: 8),
              SizedBox(
                width: double.infinity,
                child: OutlinedButton.icon(
                  onPressed: () {
                    Navigator.of(ctx).pop();
                    unawaited(_player.startRadioFromCurrent());
                  },
                  icon: const Icon(Icons.radio_rounded),
                  label: const Text('Start radio from this song'),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    MusicPlayerPrefs.revision.value;
    final player = _player;
    final track = player.current;
    final store = MusicHub.instance.store;
    final maxMs = player.duration.inMilliseconds;
    final posMs = player.position.inMilliseconds.clamp(
      0,
      maxMs > 0 ? maxMs : 0,
    );

    return Scaffold(
      backgroundColor: AppColors.bg,
      body: Stack(
        children: [
          Positioned.fill(
            child: AnimatedSwitcher(
              duration: const Duration(milliseconds: 400),
              child: KeyedSubtree(
                key: ValueKey(
                  '${MusicPlayerPrefs.background}::${track?.thumbnail ?? ''}',
                ),
                child: _background(track?.thumbnail ?? ''),
              ),
            ),
          ),
          SafeArea(
            child: Column(
              children: [
                _topBar(),
                if (track == null)
                  Expanded(
                    child: Center(
                      child: Text(
                        'Nothing playing',
                        style: AppText.body.copyWith(
                          color: AppColors.textSecondary,
                        ),
                      ),
                    ),
                  )
                else
                  Expanded(
                    child: LayoutBuilder(
                      builder: (context, constraints) {
                        final landscape =
                            constraints.maxWidth > constraints.maxHeight &&
                            constraints.maxHeight < 560;
                        if (landscape) {
                          final side = (constraints.maxHeight - 16)
                              .clamp(100.0, 420.0)
                              .toDouble();
                          final maxSide = constraints.maxWidth / 2 - 24;
                          final artSize = side < maxSide ? side : maxSide;
                          return Row(
                            children: [
                              Expanded(
                                child: Center(child: _artwork(track, artSize)),
                              ),
                              Expanded(
                                child: SingleChildScrollView(
                                  padding: const EdgeInsets.fromLTRB(
                                    8,
                                    4,
                                    16,
                                    16,
                                  ),
                                  child: _controlsColumn(
                                    track,
                                    store,
                                    maxMs,
                                    posMs,
                                  ),
                                ),
                              ),
                            ],
                          );
                        }
                        final artSize = (constraints.maxWidth - 56)
                            .clamp(120.0, 420.0)
                            .toDouble();
                        return GestureDetector(
                          behavior: HitTestBehavior.translucent,
                          onVerticalDragEnd: (d) {
                            if ((d.primaryVelocity ?? 0) < -320) _openQueue();
                          },
                          child: Column(
                            children: [
                              Expanded(
                                child: Center(child: _artwork(track, artSize)),
                              ),
                              Padding(
                                padding: const EdgeInsets.fromLTRB(
                                  20,
                                  4,
                                  20,
                                  12,
                                ),
                                child: _controlsColumn(
                                  track,
                                  store,
                                  maxMs,
                                  posMs,
                                ),
                              ),
                            ],
                          ),
                        );
                      },
                    ),
                  ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _background(String art) {
    final mode = MusicPlayerPrefs.background;
    if (mode == MusicPlayerPrefs.bgBlur && art.isNotEmpty) {
      return Stack(
        fit: StackFit.expand,
        children: [
          ImageFiltered(
            imageFilter: ui.ImageFilter.blur(sigmaX: 48, sigmaY: 48),
            child: CachedNetworkImage(
              imageUrl: art,
              fit: BoxFit.cover,
              width: double.infinity,
              height: double.infinity,
              errorWidget: (_, _, _) => const SizedBox.shrink(),
            ),
          ),
          ColoredBox(color: Colors.black.withValues(alpha: 0.45)),
          DecoratedBox(
            decoration: BoxDecoration(
              gradient: LinearGradient(
                begin: Alignment.topCenter,
                end: Alignment.bottomCenter,
                colors: [
                  AppColors.bg.withValues(alpha: 0.30),
                  AppColors.bg.withValues(alpha: 0.88),
                ],
              ),
            ),
          ),
        ],
      );
    }
    if (mode == MusicPlayerPrefs.bgGradient) {
      final base = _dominant ?? AppColors.accent;
      return AnimatedContainer(
        duration: const Duration(milliseconds: 500),
        decoration: BoxDecoration(
          gradient: LinearGradient(
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
            colors: [
              Color.lerp(base, Colors.black, 0.35)!,
              Color.lerp(base, AppColors.bg, 0.78)!,
              AppColors.bg,
            ],
            stops: const [0, 0.55, 1],
          ),
        ),
      );
    }
    return ColoredBox(color: AppColors.bg);
  }

  Widget _topBar() {
    return Padding(
      padding: const EdgeInsets.fromLTRB(8, 4, 4, 0),
      child: Row(
        children: [
          IconButton(
            tooltip: 'Collapse',
            onPressed: () => Navigator.of(context).maybePop(),
            icon: const Icon(Icons.keyboard_arrow_down_rounded, size: 30),
          ),
          const Spacer(),
          IconButton(
            tooltip: 'Cast',
            onPressed: _openCast,
            icon: const Icon(Icons.cast_rounded),
          ),
          IconButton(
            tooltip: 'Open video on YouTube Music',
            onPressed: _openVideo,
            icon: const Icon(Icons.ondemand_video_rounded),
          ),
          IconButton(
            tooltip: 'Sleep timer',
            onPressed: _openSleep,
            icon: Icon(
              Icons.bedtime_outlined,
              color: _player.sleepUntil != null ? AppColors.accent : null,
            ),
          ),
          PopupMenuButton<String>(
            tooltip: 'More',
            icon: const Icon(Icons.more_vert_rounded),
            onSelected: (value) {
              switch (value) {
                case 'queue':
                  _openQueue();
                case 'lyrics':
                  _openLyrics();
                case 'radio':
                  _player.startRadioFromCurrent();
                case 'room':
                  widget.onOpenRoom?.call();
                case 'share':
                  final t = _player.current;
                  if (t != null) shareMusicTrack(context, t);
                case 'sleep':
                  _openSleep();
              }
            },
            itemBuilder: (_) => [
              const PopupMenuItem(value: 'queue', child: Text('Queue')),
              const PopupMenuItem(value: 'lyrics', child: Text('Lyrics')),
              const PopupMenuItem(value: 'radio', child: Text('Start radio')),
              const PopupMenuItem(
                value: 'room',
                child: Text('Listen together'),
              ),
              const PopupMenuItem(value: 'sleep', child: Text('Sleep timer')),
              const PopupMenuItem(value: 'share', child: Text('Share')),
            ],
          ),
        ],
      ),
    );
  }

  Widget _artwork(MusicTrack track, double size) {
    final queue = _player.queue;
    if (queue.isEmpty) {
      return ClipRRect(
        borderRadius: BorderRadius.circular(26),
        child: MusicArtwork(url: track.thumbnail, size: size),
      );
    }
    final start = _player.index.clamp(0, queue.length - 1);
    _pages ??= PageController(initialPage: start);
    return GestureDetector(
      onDoubleTapDown: (d) => _doubleTapDx = d.localPosition.dx,
      onDoubleTap: () => _seekBy(_doubleTapDx < size / 2 ? -10 : 10),
      child: SizedBox(
        width: size,
        height: size,
        child: PageView.builder(
          controller: _pages,
          itemCount: queue.length,
          onPageChanged: (i) {
            if (i != _player.index) unawaited(_player.jumpTo(i));
          },
          itemBuilder: (_, i) => Padding(
            padding: const EdgeInsets.all(4),
            child: ClipRRect(
              borderRadius: BorderRadius.circular(26),
              child: Stack(
                fit: StackFit.expand,
                children: [
                  MusicArtwork(url: queue[i].thumbnail, size: size - 8),
                  if (i == _player.index && _player.loading)
                    ColoredBox(
                      color: Colors.black.withValues(alpha: 0.45),
                      child: const Center(
                        child: CircularProgressIndicator(
                          strokeWidth: 2,
                          color: Colors.white,
                        ),
                      ),
                    ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _controlsColumn(
    MusicTrack track,
    MusicStore store,
    int maxMs,
    int posMs,
  ) {
    final player = _player;
    final artist = track.artist.isNotEmpty ? track.artist : track.subtitle;
    final buttons = MusicPlayerPrefs.buttons;
    final slider = MusicPlayerPrefs.slider;
    final maxValue = maxMs > 0 ? maxMs.toDouble() : 1.0;
    final sliderValue = _scrubbing
        ? _scrubMs.clamp(0, maxValue).toDouble()
        : (maxMs > 0 ? posMs.toDouble() : 0.0);

    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        Text(
          track.title,
          textAlign: TextAlign.center,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: AppText.headline.copyWith(
            color: Colors.white,
            fontSize: 22,
            fontWeight: FontWeight.w700,
          ),
        ),
        const SizedBox(height: 4),
        GestureDetector(
          onTap: artist.isEmpty ? null : () => _openArtist(artist),
          child: Text(
            artist.isEmpty ? 'YouTube Music' : artist,
            textAlign: TextAlign.center,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: AppText.body.copyWith(
              color: AppColors.textSecondary,
              decoration: TextDecoration.underline,
              decorationColor: AppColors.textSecondary,
            ),
          ),
        ),
        if (player.error != null) ...[
          const SizedBox(height: 8),
          Container(
            width: double.infinity,
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
            decoration: BoxDecoration(
              color: AppColors.accent.withValues(alpha: 0.14),
              borderRadius: BorderRadius.circular(12),
              border: Border.all(
                color: AppColors.accent.withValues(alpha: 0.4),
              ),
            ),
            child: SelectableText(
              player.error!,
              textAlign: TextAlign.center,
              style: AppText.caption.copyWith(color: AppColors.accent),
            ),
          ),
        ],
        const SizedBox(height: 10),
        if (slider == MusicPlayerPrefs.sliderSquiggly)
          WavySeekbar(
            min: 0,
            max: maxValue,
            value: sliderValue,
            buffered: 0,
            primaryColor: AppColors.accent,
            isPlaying: player.playing,
            hudVisible: true,
            isScrubbing: _scrubbing,
            height: 34,
            onChangeStart: (v) => setState(() {
              _scrubbing = true;
              _scrubMs = v;
            }),
            onChanged: (v) => setState(() => _scrubMs = v),
            onChangeEnd: (v) {
              setState(() => _scrubbing = false);
              if (maxMs > 0) {
                unawaited(_player.seek(Duration(milliseconds: v.round())));
              }
            },
          )
        else
          SliderTheme(
            data: SliderTheme.of(context).copyWith(
              trackHeight: slider == MusicPlayerPrefs.sliderSlim ? 2.5 : 4,
              activeTrackColor: slider == MusicPlayerPrefs.sliderSlim
                  ? Colors.white
                  : AppColors.accent,
              inactiveTrackColor: Colors.white24,
              thumbColor: slider == MusicPlayerPrefs.sliderSlim
                  ? Colors.white
                  : Colors.white,
              thumbShape: RoundSliderThumbShape(
                enabledThumbRadius: slider == MusicPlayerPrefs.sliderSlim
                    ? 5
                    : 7,
              ),
              overlayShape: SliderComponentShape.noOverlay,
            ),
            child: Slider(
              min: 0,
              max: maxValue,
              value: sliderValue.clamp(0, maxValue),
              onChanged: maxMs > 0
                  ? (v) => unawaited(
                      _player.seek(Duration(milliseconds: v.round())),
                    )
                  : null,
            ),
          ),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 4),
          child: Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Text(
                musicTime(
                  _scrubbing
                      ? Duration(milliseconds: _scrubMs.round())
                      : player.position,
                ),
                style: AppText.caption.copyWith(color: AppColors.textSecondary),
              ),
              Text(
                musicTime(player.duration),
                style: AppText.caption.copyWith(color: AppColors.textSecondary),
              ),
            ],
          ),
        ),
        const SizedBox(height: 8),
        Row(
          mainAxisAlignment: MainAxisAlignment.spaceEvenly,
          children: [
            _roundButton(
              icon: Icons.shuffle_rounded,
              tooltip: 'Shuffle',
              active: player.shuffle,
              onPressed: player.toggleShuffle,
              secondary: buttons == MusicPlayerPrefs.buttonsSecondary,
            ),
            _roundButton(
              icon: Icons.skip_previous_rounded,
              tooltip: 'Previous',
              onPressed: player.previous,
              secondary: buttons == MusicPlayerPrefs.buttonsSecondary,
            ),
            _playButton(
              secondary: buttons == MusicPlayerPrefs.buttonsSecondary,
            ),
            _roundButton(
              icon: Icons.skip_next_rounded,
              tooltip: 'Next',
              onPressed: () => player.next(),
              secondary: buttons == MusicPlayerPrefs.buttonsSecondary,
            ),
            _roundButton(
              icon: player.repeatMode == 2
                  ? Icons.repeat_one_rounded
                  : Icons.repeat_rounded,
              tooltip: 'Repeat',
              active: player.repeatMode != 0,
              onPressed: player.cycleRepeat,
              secondary: buttons == MusicPlayerPrefs.buttonsSecondary,
            ),
          ],
        ),
        const SizedBox(height: 10),
        Row(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            AnimatedBuilder(
              animation: store,
              builder: (_, _) => IconButton(
                tooltip: 'Like',
                onPressed: () => store.toggleLiked(track),
                icon: Icon(
                  store.isLiked(track)
                      ? Icons.favorite_rounded
                      : Icons.favorite_border_rounded,
                  color: store.isLiked(track) ? AppColors.accent : Colors.white,
                ),
              ),
            ),
            IconButton(
              tooltip: 'Share',
              onPressed: () => shareMusicTrack(context, track),
              icon: const Icon(Icons.share_outlined, color: Colors.white),
            ),
            IconButton(
              tooltip: 'Lyrics',
              onPressed: _openLyrics,
              icon: const Icon(Icons.lyrics_outlined, color: Colors.white),
            ),
            IconButton(
              tooltip: 'Queue',
              onPressed: _openQueue,
              icon: const Icon(Icons.queue_music_rounded, color: Colors.white),
            ),
          ],
        ),
        if (MusicPlayerPrefs.actionsAtBottom)
          Padding(
            padding: const EdgeInsets.only(top: 6),
            child: Wrap(
              alignment: WrapAlignment.center,
              spacing: 6,
              runSpacing: 6,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                MusicDownloadButton(track: track),
                IconButton(
                  tooltip: player.isRadio ? 'Radio is on' : 'Start radio',
                  onPressed: () => player.startRadioFromCurrent(),
                  style: IconButton.styleFrom(
                    backgroundColor: player.isRadio
                        ? AppColors.accentSoft
                        : AppColors.surface2,
                  ),
                  icon: Icon(
                    Icons.radio_rounded,
                    color: player.isRadio ? AppColors.accent : Colors.white,
                  ),
                ),
                IconButton(
                  tooltip: 'Listen together',
                  onPressed: widget.onOpenRoom,
                  style: IconButton.styleFrom(
                    backgroundColor: AppColors.surface2,
                  ),
                  icon: Icon(
                    widget.room.inRoom
                        ? Icons.groups_rounded
                        : Icons.groups_outlined,
                    color: widget.room.inRoom ? AppColors.accent : Colors.white,
                  ),
                ),
                IconButton(
                  tooltip: 'Sleep timer',
                  onPressed: _openSleep,
                  style: IconButton.styleFrom(
                    backgroundColor: player.sleepUntil != null
                        ? AppColors.accentSoft
                        : AppColors.surface2,
                  ),
                  icon: Icon(
                    Icons.bedtime_outlined,
                    color: player.sleepUntil != null
                        ? AppColors.accent
                        : Colors.white,
                  ),
                ),
              ],
            ),
          ),
      ],
    );
  }

  Widget _roundButton({
    required IconData icon,
    required String tooltip,
    required VoidCallback onPressed,
    bool active = false,
    required bool secondary,
  }) {
    final isActive = active;
    final Color bg;
    final Color fg;
    if (secondary) {
      bg = isActive ? AppColors.accentSoft : AppColors.surface2;
      fg = isActive ? AppColors.accent : Colors.white;
    } else {
      bg = isActive
          ? AppColors.accent
          : AppColors.accent.withValues(alpha: 0.22);
      fg = Colors.white;
    }
    return IconButton(
      tooltip: tooltip,
      onPressed: onPressed,
      style: IconButton.styleFrom(
        backgroundColor: bg,
        foregroundColor: fg,
        padding: const EdgeInsets.all(13),
        side: secondary ? const BorderSide(color: AppColors.hairline) : null,
      ),
      icon: Icon(icon, size: 24, color: fg),
    );
  }

  Widget _playButton({required bool secondary}) {
    final player = _player;
    return IconButton(
      tooltip: player.playing ? 'Pause' : 'Play',
      onPressed: player.loading ? null : player.toggle,
      style: IconButton.styleFrom(
        backgroundColor: secondary ? AppColors.surface2 : AppColors.accent,
        foregroundColor: Colors.white,
        padding: const EdgeInsets.all(18),
        side: secondary ? const BorderSide(color: AppColors.hairline) : null,
      ),
      icon: AnimatedSwitcher(
        duration: const Duration(milliseconds: 180),
        transitionBuilder: (child, anim) =>
            ScaleTransition(scale: anim, child: child),
        child: player.loading
            ? const SizedBox(
                key: ValueKey('loading'),
                width: 30,
                height: 30,
                child: CircularProgressIndicator(
                  strokeWidth: 2.5,
                  color: Colors.white,
                ),
              )
            : Icon(
                player.playing ? Icons.pause_rounded : Icons.play_arrow_rounded,
                key: ValueKey(player.playing),
                size: 34,
                color: Colors.white,
              ),
      ),
    );
  }
}
