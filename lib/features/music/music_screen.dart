import 'dart:async';

import 'package:cached_network_image/cached_network_image.dart';
import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';

import '../../core/theme/app_colors.dart';
import '../../core/theme/app_text.dart';
import '../../core/ui/settings_widgets.dart';
import 'music_player.dart';
import 'music_room.dart';
import 'ytmusic_api.dart';

/// Music: YouTube Music search, home shelves, album/playlist pages, playback
/// and listen-together rooms — in Kurenai's own dark/red design.
class MusicScreen extends StatefulWidget {
  const MusicScreen({super.key, this.showBack = false});

  /// True when pushed as a route (Home header shortcut); false when it is a
  /// dock tab, where the dock itself is the way back.
  final bool showBack;

  @override
  State<MusicScreen> createState() => _MusicScreenState();
}

class _MusicScreenState extends State<MusicScreen> {
  final YtMusicApi _api = YtMusicApi();
  late final MusicPlayerController _player = MusicPlayerController(_api);
  late final MusicRoomController _room = MusicRoomController(_player);
  final TextEditingController _search = TextEditingController();

  List<MusicShelf> _home = const [];
  MusicSearchResult? _results;
  bool _loading = true;
  bool _searching = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    _player.addListener(_refresh);
    _room.addListener(_refresh);
    // Keeps the clear button in step with what is typed.
    _search.addListener(_refresh);
    unawaited(_loadHome());
  }

  void _refresh() {
    if (mounted) setState(() {});
  }

  @override
  void dispose() {
    _player.removeListener(_refresh);
    _room.removeListener(_refresh);
    _search.removeListener(_refresh);
    _search.dispose();
    _room.dispose();
    _player.dispose();
    super.dispose();
  }

  Future<void> _loadHome() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final shelves = await _api.home();
      if (!mounted) return;
      setState(() {
        _home = shelves;
        _loading = false;
      });
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _loading = false;
        _error = 'Could not reach YouTube Music. Check your connection.';
      });
    }
  }

  Future<void> _runSearch(String query) async {
    final q = query.trim();
    if (q.isEmpty) {
      setState(() {
        _results = null;
        _searching = false;
      });
      return;
    }
    setState(() {
      _searching = true;
      _error = null;
    });
    try {
      final res = await _api.search(q);
      if (!mounted) return;
      setState(() {
        _results = res;
        _searching = false;
      });
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _searching = false;
        _error = 'Search failed. Check your connection.';
      });
    }
  }

  void _playTrack(MusicTrack track, {List<MusicTrack>? queue, int index = 0}) {
    if (queue != null && queue.length > 1) {
      unawaited(_player.playQueue(queue, startAt: index));
    } else {
      unawaited(_player.playTrack(track));
    }
  }

  void _openCollection(MusicCollection collection) {
    Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => MusicCollectionScreen(
          api: _api,
          player: _player,
          room: _room,
          collection: collection,
        ),
      ),
    );
  }

  Future<void> _pickLocalFiles() async {
    try {
      final files = await FilePicker.pickFiles(
        type: FileType.audio,
        allowMultiple: true,
      );
      if (!mounted || files.isEmpty) return;
      final tracks = <MusicTrack>[];
      for (final f in files) {
        final path = f.path;
        if (path == null || path.isEmpty) continue;
        tracks.add(
          MusicTrack(
            title: f.name.replaceFirst(RegExp(r'\.[^.]+$'), '').trim(),
            localPath: path,
          ),
        );
      }
      if (tracks.isEmpty) return;
      await _player.playQueue(tracks);
    } catch (_) {
      if (!mounted) return;
      ScaffoldMessenger.maybeOf(context)?.showSnackBar(
        const SnackBar(content: Text('Could not read those audio files.')),
      );
    }
  }

  void _openPlayerSheet() {
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (_) => _PlayerSheet(player: _player, room: _room),
    );
  }

  void _openRoomSheet() {
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (_) => _RoomSheet(player: _player, room: _room),
    );
  }

  @override
  Widget build(BuildContext context) {
    final results = _results;
    return Scaffold(
      backgroundColor: AppColors.bg,
      appBar: settingsAppBar(
        'Music',
        showBack: widget.showBack,
        actions: [
          IconButton(
            tooltip: 'Listen together',
            onPressed: _openRoomSheet,
            icon: Icon(
              _room.inRoom
                  ? Icons.groups_rounded
                  : Icons.groups_outlined,
              color: _room.inRoom ? AppColors.accent : null,
            ),
          ),
          PopupMenuButton<String>(
            tooltip: 'More',
            onSelected: (v) {
              if (v == 'local') _pickLocalFiles();
              if (v == 'refresh') _loadHome();
            },
            itemBuilder: (_) => const [
              PopupMenuItem(
                value: 'local',
                child: Text('Play files on this device'),
              ),
              PopupMenuItem(value: 'refresh', child: Text('Refresh')),
            ],
          ),
        ],
      ),
      bottomNavigationBar: _player.hasTrack
          ? _MiniPlayer(player: _player, onOpen: _openPlayerSheet)
          : null,
      body: RefreshIndicator(
        color: AppColors.accent,
        onRefresh: _loadHome,
        child: ListView(
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 28),
          children: [
            _searchField(),
            if (_room.inRoom) ...[
              const SizedBox(height: 12),
              _roomBanner(),
            ],
            if (_error != null) ...[
              const SizedBox(height: 14),
              Text(
                _error!,
                style: AppText.caption.copyWith(color: AppColors.accent),
              ),
            ],
            const SizedBox(height: 18),
            if (_searching)
              const Padding(
                padding: EdgeInsets.symmetric(vertical: 40),
                child: Center(
                  child: CircularProgressIndicator(strokeWidth: 2),
                ),
              )
            else if (results != null)
              ..._searchResults(results)
            else if (_loading)
              const Padding(
                padding: EdgeInsets.symmetric(vertical: 40),
                child: Center(
                  child: CircularProgressIndicator(strokeWidth: 2),
                ),
              )
            else
              ..._homeSections(),
          ],
        ),
      ),
    );
  }

  Widget _searchField() {
    return TextField(
      controller: _search,
      textInputAction: TextInputAction.search,
      onSubmitted: _runSearch,
      onChanged: (v) {
        if (v.trim().isEmpty) _runSearch('');
      },
      style: AppText.body.copyWith(color: AppColors.textPrimary),
      decoration: InputDecoration(
        hintText: 'Search songs, albums, artists',
        hintStyle: AppText.body.copyWith(color: AppColors.textTertiary),
        prefixIcon: const Icon(Icons.search_rounded, size: 20),
        suffixIcon: _search.text.isEmpty
            ? null
            : IconButton(
                tooltip: 'Clear',
                icon: const Icon(Icons.close_rounded, size: 18),
                onPressed: () {
                  _search.clear();
                  _runSearch('');
                },
              ),
        filled: true,
        fillColor: AppColors.surface,
        contentPadding: const EdgeInsets.symmetric(
          horizontal: 16,
          vertical: 14,
        ),
        enabledBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(14),
          borderSide: const BorderSide(color: AppColors.hairline, width: 0.5),
        ),
        focusedBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(14),
          borderSide: BorderSide(color: AppColors.accent, width: 1),
        ),
      ),
    );
  }

  Widget _roomBanner() {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
      decoration: BoxDecoration(
        color: AppColors.accentSoft,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: AppColors.accent.withValues(alpha: 0.4)),
      ),
      child: Row(
        children: [
          Icon(Icons.groups_rounded, color: AppColors.accent, size: 20),
          const SizedBox(width: 10),
          Expanded(
            child: Text(
              _room.isHost
                  ? 'Hosting room ${_room.code}'
                  : 'Listening in room ${_room.code}',
              style: AppText.caption.copyWith(color: AppColors.textPrimary),
            ),
          ),
          TextButton(
            onPressed: _openRoomSheet,
            child: const Text('Open'),
          ),
        ],
      ),
    );
  }

  List<Widget> _searchResults(MusicSearchResult res) {
    if (res.isEmpty) {
      return [
        Padding(
          padding: const EdgeInsets.symmetric(vertical: 24),
          child: Text(
            'No results.',
            style: AppText.body.copyWith(color: AppColors.textSecondary),
          ),
        ),
      ];
    }
    return [
      if (res.collections.isNotEmpty) ...[
        _sectionLabel('Albums & playlists'),
        SizedBox(
          height: 196,
          child: ListView.separated(
            scrollDirection: Axis.horizontal,
            itemCount: res.collections.length,
            separatorBuilder: (_, _) => const SizedBox(width: 12),
            itemBuilder: (_, i) => _CollectionCard(
              collection: res.collections[i],
              onTap: () => _openCollection(res.collections[i]),
            ),
          ),
        ),
        const SizedBox(height: 20),
      ],
      if (res.tracks.isNotEmpty) ...[
        _sectionLabel('Songs'),
        for (var i = 0; i < res.tracks.length; i++)
          _TrackTile(
            track: res.tracks[i],
            playing: _player.current?.videoId == res.tracks[i].videoId &&
                _player.playing,
            onTap: () => _playTrack(res.tracks[i], queue: res.tracks, index: i),
          ),
      ],
    ];
  }

  List<Widget> _homeSections() {
    if (_home.isEmpty) {
      return [
        Padding(
          padding: const EdgeInsets.symmetric(vertical: 24),
          child: Text(
            'Nothing to show right now. Pull down to refresh.',
            style: AppText.body.copyWith(color: AppColors.textSecondary),
          ),
        ),
      ];
    }
    final out = <Widget>[];
    for (final shelf in _home) {
      if (shelf.collections.isNotEmpty) {
        out
          ..add(_sectionLabel(shelf.title))
          ..add(
            SizedBox(
              height: 196,
              child: ListView.separated(
                scrollDirection: Axis.horizontal,
                itemCount: shelf.collections.length,
                separatorBuilder: (_, _) => const SizedBox(width: 12),
                itemBuilder: (_, i) => _CollectionCard(
                  collection: shelf.collections[i],
                  onTap: () => _openCollection(shelf.collections[i]),
                ),
              ),
            ),
          )
          ..add(const SizedBox(height: 20));
      } else if (shelf.tracks.isNotEmpty) {
        out
          ..add(_sectionLabel(shelf.title))
          ..addAll([
            for (var i = 0; i < shelf.tracks.length; i++)
              _TrackTile(
                track: shelf.tracks[i],
                playing:
                    _player.current?.videoId == shelf.tracks[i].videoId &&
                    _player.playing,
                onTap: () =>
                    _playTrack(shelf.tracks[i], queue: shelf.tracks, index: i),
              ),
          ])
          ..add(const SizedBox(height: 20));
      }
    }
    return out;
  }

  Widget _sectionLabel(String text) => Padding(
    padding: const EdgeInsets.only(bottom: 10),
    child: Text(
      text,
      style: AppText.headline.copyWith(
        color: AppColors.textPrimary,
        fontWeight: FontWeight.w700,
      ),
    ),
  );
}

/// One album / playlist / artist card.
class _CollectionCard extends StatelessWidget {
  const _CollectionCard({required this.collection, required this.onTap});

  final MusicCollection collection;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      width: 148,
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            ClipRRect(
              borderRadius: BorderRadius.circular(14),
              child: AspectRatio(
                aspectRatio: 1,
                child: _Artwork(url: collection.thumbnail, size: 148),
              ),
            ),
            const SizedBox(height: 8),
            Text(
              collection.title,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: AppText.body.copyWith(
                color: AppColors.textPrimary,
                fontWeight: FontWeight.w600,
              ),
            ),
            if (collection.subtitle.isNotEmpty)
              Text(
                collection.subtitle,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: AppText.caption.copyWith(
                  color: AppColors.textTertiary,
                ),
              ),
          ],
        ),
      ),
    );
  }
}

/// One song row.
class _TrackTile extends StatelessWidget {
  const _TrackTile({
    required this.track,
    required this.onTap,
    this.playing = false,
  });

  final MusicTrack track;
  final VoidCallback onTap;
  final bool playing;

  @override
  Widget build(BuildContext context) {
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(12),
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 7),
        child: Row(
          children: [
            ClipRRect(
              borderRadius: BorderRadius.circular(10),
              child: _Artwork(url: track.thumbnail, size: 52),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    track.title,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: AppText.body.copyWith(
                      color: playing ? AppColors.accent : AppColors.textPrimary,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                  if (track.subtitle.isNotEmpty)
                    Text(
                      track.subtitle,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: AppText.caption.copyWith(
                        color: AppColors.textSecondary,
                      ),
                    ),
                ],
              ),
            ),
            const SizedBox(width: 8),
            Icon(
              playing ? Icons.equalizer_rounded : Icons.play_arrow_rounded,
              color: playing ? AppColors.accent : AppColors.textTertiary,
            ),
          ],
        ),
      ),
    );
  }
}

/// Square artwork with a neutral placeholder.
class _Artwork extends StatelessWidget {
  const _Artwork({required this.url, required this.size});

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

/// The bar above the dock while a song is loaded.
class _MiniPlayer extends StatelessWidget {
  const _MiniPlayer({required this.player, required this.onOpen});

  final MusicPlayerController player;
  final VoidCallback onOpen;

  @override
  Widget build(BuildContext context) {
    final track = player.current;
    if (track == null) return const SizedBox.shrink();
    return Material(
      color: AppColors.surface,
      child: InkWell(
        onTap: onOpen,
        child: SafeArea(
          top: false,
          child: Padding(
            padding: const EdgeInsets.fromLTRB(12, 8, 8, 8),
            child: Row(
              children: [
                ClipRRect(
                  borderRadius: BorderRadius.circular(10),
                  child: _Artwork(url: track.thumbnail, size: 46),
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
                            : (track.subtitle.isEmpty
                                  ? 'YouTube Music'
                                  : track.subtitle),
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
                    color: AppColors.textPrimary,
                  ),
                ),
                IconButton(
                  tooltip: 'Next',
                  onPressed: player.next,
                  icon: const Icon(
                    Icons.skip_next_rounded,
                    color: AppColors.textPrimary,
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// Full player sheet.
class _PlayerSheet extends StatelessWidget {
  const _PlayerSheet({required this.player, required this.room});

  final MusicPlayerController player;
  final MusicRoomController room;

  String _time(Duration d) {
    final m = d.inMinutes;
    final s = d.inSeconds % 60;
    return '$m:${s.toString().padLeft(2, '0')}';
  }

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: player,
      builder: (context, _) {
        final track = player.current;
        final max = player.duration.inMilliseconds;
        final pos = player.position.inMilliseconds.clamp(
          0,
          max > 0 ? max : 0,
        );
        return Container(
          decoration: BoxDecoration(
            color: AppColors.surface,
            borderRadius: const BorderRadius.vertical(
              top: Radius.circular(22),
            ),
          ),
          padding: const EdgeInsets.fromLTRB(20, 10, 20, 24),
          child: SafeArea(
            top: false,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Container(
                  width: 40,
                  height: 4,
                  decoration: BoxDecoration(
                    color: AppColors.textTertiary.withValues(alpha: 0.4),
                    borderRadius: BorderRadius.circular(2),
                  ),
                ),
                const SizedBox(height: 18),
                ClipRRect(
                  borderRadius: BorderRadius.circular(18),
                  child: _Artwork(
                    url: track?.thumbnail ?? '',
                    size: MediaQuery.sizeOf(context).width * 0.62,
                  ),
                ),
                const SizedBox(height: 18),
                Text(
                  track?.title ?? 'Nothing playing',
                  maxLines: 2,
                  textAlign: TextAlign.center,
                  overflow: TextOverflow.ellipsis,
                  style: AppText.title,
                ),
                const SizedBox(height: 4),
                Text(
                  track?.subtitle.isNotEmpty == true
                      ? track!.subtitle
                      : 'YouTube Music',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: AppText.caption.copyWith(
                    color: AppColors.textSecondary,
                  ),
                ),
                if (player.error != null) ...[
                  const SizedBox(height: 8),
                  Text(
                    player.error!,
                    textAlign: TextAlign.center,
                    style: AppText.caption.copyWith(color: AppColors.accent),
                  ),
                ],
                const SizedBox(height: 12),
                Slider(
                  min: 0,
                  max: max > 0 ? max.toDouble() : 1,
                  value: max > 0 ? pos.toDouble() : 0,
                  activeColor: AppColors.accent,
                  onChanged: max > 0
                      ? (v) => player.seek(
                          Duration(milliseconds: v.round()),
                        )
                      : null,
                ),
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Text(_time(player.position), style: AppText.caption),
                    Text(_time(player.duration), style: AppText.caption),
                  ],
                ),
                const SizedBox(height: 6),
                Row(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    IconButton(
                      tooltip: 'Previous',
                      onPressed: player.previous,
                      iconSize: 34,
                      icon: const Icon(Icons.skip_previous_rounded),
                    ),
                    const SizedBox(width: 12),
                    FilledButton(
                      onPressed: player.toggle,
                      style: FilledButton.styleFrom(
                        shape: const CircleBorder(),
                        padding: const EdgeInsets.all(16),
                        backgroundColor: AppColors.accent,
                        foregroundColor: Colors.white,
                      ),
                      child: Icon(
                        player.playing
                            ? Icons.pause_rounded
                            : Icons.play_arrow_rounded,
                        size: 32,
                      ),
                    ),
                    const SizedBox(width: 12),
                    IconButton(
                      tooltip: 'Next',
                      onPressed: player.next,
                      iconSize: 34,
                      icon: const Icon(Icons.skip_next_rounded),
                    ),
                  ],
                ),
                const SizedBox(height: 6),
                TextButton.icon(
                  onPressed: () {
                    Navigator.of(context).pop();
                    showModalBottomSheet<void>(
                      context: context,
                      isScrollControlled: true,
                      backgroundColor: Colors.transparent,
                      builder: (_) => _RoomSheet(player: player, room: room),
                    );
                  },
                  icon: const Icon(Icons.groups_outlined, size: 18),
                  label: Text(
                    room.inRoom
                        ? 'Room ${room.code}'
                        : 'Listen together',
                  ),
                ),
              ],
            ),
          ),
        );
      },
    );
  }
}

/// Start / join / manage a listen-together room.
class _RoomSheet extends StatefulWidget {
  const _RoomSheet({required this.player, required this.room});

  final MusicPlayerController player;
  final MusicRoomController room;

  @override
  State<_RoomSheet> createState() => _RoomSheetState();
}

class _RoomSheetState extends State<_RoomSheet> {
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
        borderRadius: const BorderRadius.vertical(top: Radius.circular(22)),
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

/// Album / playlist / artist page.
class MusicCollectionScreen extends StatefulWidget {
  const MusicCollectionScreen({
    super.key,
    required this.api,
    required this.player,
    required this.room,
    required this.collection,
  });

  final YtMusicApi api;
  final MusicPlayerController player;
  final MusicRoomController room;
  final MusicCollection collection;

  @override
  State<MusicCollectionScreen> createState() => _MusicCollectionScreenState();
}

class _MusicCollectionScreenState extends State<MusicCollectionScreen> {
  MusicBrowseResult? _result;
  bool _loading = true;

  @override
  void initState() {
    super.initState();
    widget.player.addListener(_refresh);
    unawaited(_load());
  }

  void _refresh() {
    if (mounted) setState(() {});
  }

  @override
  void dispose() {
    widget.player.removeListener(_refresh);
    super.dispose();
  }

  Future<void> _load() async {
    try {
      final res = await widget.api.browse(widget.collection.browseId);
      if (!mounted) return;
      setState(() {
        _result = res;
        _loading = false;
      });
    } catch (_) {
      if (!mounted) return;
      setState(() => _loading = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final res = _result;
    final tracks = res?.tracks ?? const <MusicTrack>[];
    return Scaffold(
      backgroundColor: AppColors.bg,
      appBar: settingsAppBar(widget.collection.title),
      bottomNavigationBar: widget.player.hasTrack
          ? _MiniPlayer(
              player: widget.player,
              onOpen: () => showModalBottomSheet<void>(
                context: context,
                isScrollControlled: true,
                backgroundColor: Colors.transparent,
                builder: (_) => _PlayerSheet(
                  player: widget.player,
                  room: widget.room,
                ),
              ),
            )
          : null,
      body: _loading
          ? const Center(
              child: CircularProgressIndicator(strokeWidth: 2),
            )
          : ListView(
              padding: const EdgeInsets.fromLTRB(16, 8, 16, 28),
              children: [
                Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    ClipRRect(
                      borderRadius: BorderRadius.circular(14),
                      child: _Artwork(
                        url: res?.thumbnail.isNotEmpty == true
                            ? res!.thumbnail
                            : widget.collection.thumbnail,
                        size: 120,
                      ),
                    ),
                    const SizedBox(width: 14),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            res?.title.isNotEmpty == true
                                ? res!.title
                                : widget.collection.title,
                            style: AppText.title,
                          ),
                          const SizedBox(height: 4),
                          Text(
                            res?.subtitle.isNotEmpty == true
                                ? res!.subtitle
                                : widget.collection.subtitle,
                            style: AppText.caption.copyWith(
                              color: AppColors.textSecondary,
                            ),
                          ),
                          const SizedBox(height: 12),
                          if (tracks.isNotEmpty)
                            FilledButton.icon(
                              onPressed: () => widget.player.playQueue(tracks),
                              style: FilledButton.styleFrom(
                                backgroundColor: AppColors.accent,
                                foregroundColor: Colors.white,
                              ),
                              icon: const Icon(Icons.play_arrow_rounded),
                              label: const Text('Play all'),
                            ),
                        ],
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 18),
                for (var i = 0; i < tracks.length; i++)
                  _TrackTile(
                    track: tracks[i],
                    playing:
                        widget.player.current?.videoId == tracks[i].videoId &&
                        widget.player.playing,
                    onTap: () =>
                        widget.player.playQueue(tracks, startAt: i),
                  ),
                if (tracks.isEmpty)
                  Padding(
                    padding: const EdgeInsets.symmetric(vertical: 20),
                    child: Text(
                      'No songs on this page.',
                      style: AppText.body.copyWith(
                        color: AppColors.textSecondary,
                      ),
                    ),
                  ),
              ],
            ),
    );
  }
}
