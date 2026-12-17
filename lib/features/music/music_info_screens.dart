import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../../core/theme/app_colors.dart';
import '../../core/theme/app_text.dart';
import '../../core/ui/settings_widgets.dart';
import 'music_hub.dart';
import 'music_player.dart';
import 'music_player_ui.dart' show MusicArtwork, musicTime, shareMusicTrack;
import 'music_room.dart';
import 'music_store.dart';
import 'ytmusic_api.dart';

/// Opens the dedicated artist page for [name], using [browseId] when known.
void openArtistPage(
  BuildContext context, {
  required String name,
  String browseId = '',
  String thumbnail = '',
}) {
  if (name.trim().isEmpty && browseId.isEmpty) return;
  Navigator.of(context).push(
    MaterialPageRoute<void>(
      builder: (_) => MusicArtistScreen(
        name: name,
        browseId: browseId,
        thumbnail: thumbnail,
      ),
    ),
  );
}

/// Opens the dedicated album page, using [browseId] when known.
void openAlbumPage(
  BuildContext context, {
  required String title,
  String browseId = '',
  String artist = '',
  String thumbnail = '',
}) {
  if (title.trim().isEmpty && browseId.isEmpty) return;
  Navigator.of(context).push(
    MaterialPageRoute<void>(
      builder: (_) => MusicAlbumScreen(
        title: title,
        browseId: browseId,
        artist: artist,
        thumbnail: thumbnail,
      ),
    ),
  );
}

/// Opens the song details screen for [track].
void openSongDetails(BuildContext context, MusicTrack track) {
  Navigator.of(context).push(
    MaterialPageRoute<void>(builder: (_) => MusicSongDetailsScreen(track: track)),
  );
}

/// Resolve an artist browse id for [track] (uses the stored id, else search)
/// and remember it on the track in the local store.
Future<String?> resolveArtistId(MusicTrack track) async {
  if (track.artistId.isNotEmpty) return track.artistId;
  final name = track.artist.isNotEmpty ? track.artist : track.subtitle;
  if (name.trim().isEmpty) return null;
  final id = await MusicHub.instance.api.findArtistId(name);
  if (id != null && id.isNotEmpty) {
    await MusicHub.instance.store.editTrack(
      track,
      track.copyWith(artistId: id),
    );
  }
  return id;
}

/// Resolve an album browse id for [track] and remember it.
Future<String?> resolveAlbumId(MusicTrack track) async {
  if (track.albumId.isNotEmpty) return track.albumId;
  if (track.album.trim().isEmpty) return null;
  final id = await MusicHub.instance.api.findAlbumId(
    track.album,
    artist: track.artist,
  );
  if (id != null && id.isNotEmpty) {
    await MusicHub.instance.store.editTrack(
      track,
      track.copyWith(albumId: id),
    );
  }
  return id;
}

Future<void> openArtistForTrack(BuildContext context, MusicTrack track) async {
  final name = track.artist.isNotEmpty ? track.artist : track.subtitle;
  final messenger = ScaffoldMessenger.maybeOf(context);
  var id = track.artistId;
  if (id.isEmpty && name.trim().isNotEmpty) {
    try {
      id = await resolveArtistId(track) ?? '';
    } catch (_) {}
  }
  if (!context.mounted) return;
  if (name.isEmpty && id.isEmpty) {
    messenger?.showSnackBar(
      const SnackBar(content: Text('No artist metadata for this song.')),
    );
    return;
  }
  openArtistPage(
    context,
    name: name.isEmpty ? 'Artist' : name,
    browseId: id,
    thumbnail: track.thumbnail,
  );
}

Future<void> openAlbumForTrack(BuildContext context, MusicTrack track) async {
  final messenger = ScaffoldMessenger.maybeOf(context);
  var id = track.albumId;
  if (id.isEmpty && track.album.trim().isNotEmpty) {
    try {
      id = await resolveAlbumId(track) ?? '';
    } catch (_) {}
  }
  if (id.isEmpty) {
    try {
      final res = await MusicHub.instance.api.search(
        '${track.title} ${track.artist}'.trim(),
      );
      for (final t in res.tracks) {
        if (t.videoId == track.videoId && t.albumId.isNotEmpty) {
          id = t.albumId;
          break;
        }
      }
    } catch (_) {}
  }
  if (!context.mounted) return;
  if (id.isEmpty && track.album.trim().isEmpty) {
    messenger?.showSnackBar(
      const SnackBar(content: Text('No album metadata for this song.')),
    );
    return;
  }
  openAlbumPage(
    context,
    title: track.album.isEmpty ? 'Album' : track.album,
    browseId: id,
    artist: track.artist,
    thumbnail: track.thumbnail,
  );
}

// ---------------------------------------------------------------------------
// Shared track row
// ---------------------------------------------------------------------------

class _InfoTrackTile extends StatelessWidget {
  const _InfoTrackTile({
    required this.track,
    required this.player,
    required this.store,
    required this.onTap,
    this.leading,
  });

  final MusicTrack track;
  final MusicPlayerController player;
  final MusicStore store;
  final VoidCallback onTap;
  final Widget? leading;

  @override
  Widget build(BuildContext context) {
    final playing = player.current?.key == track.key && player.playing;
    return InkWell(
      onTap: onTap,
      onLongPress: () => showMusicTrackActions(context, track),
      borderRadius: BorderRadius.circular(12),
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 6),
        child: Row(
          children: [
            if (leading != null) leading!,
            ClipRRect(
              borderRadius: BorderRadius.circular(9),
              child: MusicArtwork(url: track.thumbnail, size: 48),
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
                  Builder(
                    builder: (ctx) {
                      final parts = <Widget>[];
                      if (track.artist.isNotEmpty) {
                        parts.add(
                          _LinkedText(
                            track.artist,
                            onTap: () => openArtistForTrack(ctx, track),
                          ),
                        );
                      }
                      if (track.album.isNotEmpty) {
                        if (parts.isNotEmpty) parts.add(const _Dot());
                        parts.add(
                          _LinkedText(
                            track.album,
                            onTap: () => openAlbumForTrack(ctx, track),
                          ),
                        );
                      }
                      if (track.duration > Duration.zero) {
                        if (parts.isNotEmpty) parts.add(const _Dot());
                        parts.add(
                          Text(
                            musicTime(track.duration),
                            style: AppText.caption.copyWith(
                              color: AppColors.textTertiary,
                            ),
                          ),
                        );
                      }
                      if (parts.isEmpty) return const SizedBox.shrink();
                      return Wrap(
                        crossAxisAlignment: WrapCrossAlignment.center,
                        children: parts,
                      );
                    },
                  ),
                ],
              ),
            ),
            AnimatedBuilder(
              animation: store,
              builder: (_, _) {
                final liked = store.isLiked(track);
                return IconButton(
                  tooltip: liked ? 'Unlike' : 'Like',
                  visualDensity: VisualDensity.compact,
                  onPressed: () => store.toggleLiked(track),
                  icon: Icon(
                    liked ? Icons.favorite_rounded : Icons.favorite_border,
                    size: 20,
                    color: liked ? AppColors.accent : AppColors.textTertiary,
                  ),
                );
              },
            ),
            IconButton(
              tooltip: 'More actions',
              visualDensity: VisualDensity.compact,
              onPressed: () => showMusicTrackActions(context, track),
              icon: const Icon(
                Icons.more_vert_rounded,
                size: 20,
                color: AppColors.textSecondary,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _Dot extends StatelessWidget {
  const _Dot();

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.symmetric(horizontal: 4),
    child: Text(
      '•',
      style: AppText.caption.copyWith(color: AppColors.textTertiary),
    ),
  );
}

/// A tappable metadata text (artist or album name).
class _LinkedText extends StatelessWidget {
  const _LinkedText(this.text, {required this.onTap, this.style});

  final String text;
  final VoidCallback onTap;
  final TextStyle? style;

  @override
  Widget build(BuildContext context) {
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(4),
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 1),
        child: Text(
          text,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style:
              style ??
              AppText.caption.copyWith(
                color: AppColors.textSecondary,
                decoration: TextDecoration.underline,
                decorationColor: AppColors.textTertiary,
              ),
        ),
      ),
    );
  }
}

Widget _collectionCard(
  BuildContext context,
  MusicCollection c, {
  String fallbackArtist = '',
}) {
  return SizedBox(
    width: 132,
    child: InkWell(
      borderRadius: BorderRadius.circular(14),
      onTap: () => _openCollection(context, c, fallbackArtist: fallbackArtist),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          ClipRRect(
            borderRadius: BorderRadius.circular(14),
            child: AspectRatio(
              aspectRatio: 1,
              child: MusicArtwork(url: c.thumbnail, size: 132),
            ),
          ),
          const SizedBox(height: 8),
          Text(
            c.title,
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
            style: AppText.body.copyWith(
              color: AppColors.textPrimary,
              fontWeight: FontWeight.w600,
            ),
          ),
          if (c.subtitle.isNotEmpty)
            Text(
              c.subtitle,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: AppText.caption.copyWith(color: AppColors.textTertiary),
            ),
        ],
      ),
    ),
  );
}

void _openCollection(
  BuildContext context,
  MusicCollection c, {
  String fallbackArtist = '',
}) {
  if (c.isArtist) {
    openArtistPage(
      context,
      name: c.title,
      browseId: c.browseId,
      thumbnail: c.thumbnail,
    );
    return;
  }
  if (c.isAlbum) {
    openAlbumPage(
      context,
      title: c.title,
      browseId: c.browseId,
      artist: fallbackArtist,
      thumbnail: c.thumbnail,
    );
    return;
  }
  Navigator.of(context).push(
    MaterialPageRoute<void>(
      builder: (_) => MusicBrowseCollectionScreen(collection: c),
    ),
  );
}

// ---------------------------------------------------------------------------
// Artist page
// ---------------------------------------------------------------------------

class MusicArtistScreen extends StatefulWidget {
  const MusicArtistScreen({
    super.key,
    required this.name,
    this.browseId = '',
    this.thumbnail = '',
  });

  final String name;
  final String browseId;
  final String thumbnail;

  @override
  State<MusicArtistScreen> createState() => _MusicArtistScreenState();
}

class _MusicArtistScreenState extends State<MusicArtistScreen> {
  MusicArtistInfo? _info;
  String _artistId = '';
  bool _loading = true;
  bool _failed = false;

  MusicHub get _hub => MusicHub.instance;

  @override
  void initState() {
    super.initState();
    _artistId = widget.browseId;
    _hub.player.addListener(_refresh);
    _hub.store.addListener(_refresh);
    unawaited(_load());
  }

  void _refresh() {
    if (mounted) setState(() {});
  }

  @override
  void dispose() {
    _hub.player.removeListener(_refresh);
    _hub.store.removeListener(_refresh);
    super.dispose();
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _failed = false;
    });
    try {
      final api = _hub.api;
      var id = _artistId;
      if (id.isEmpty) {
        id = await api.findArtistId(widget.name) ?? '';
        _artistId = id;
      }
      if (id.isNotEmpty) {
        try {
          final info = await api.artistInfo(id, fallbackName: widget.name);
          if (!mounted) return;
          setState(() {
            _info = info;
            _loading = false;
          });
          return;
        } catch (_) {
          // Fall through to the search fallback.
        }
      }
      // No browse id: show the songs search gives for the artist name.
      final res = await api.search(widget.name);
      if (!mounted) return;
      setState(() {
        _info = MusicArtistInfo(
          browseId: id,
          name: widget.name,
          thumbnail: widget.thumbnail,
          popular: res.tracks,
        );
        _loading = false;
      });
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _loading = false;
        _failed = true;
      });
    }
  }

  Future<void> _playAll({bool shuffle = false}) async {
    final tracks = _info?.popular ?? const <MusicTrack>[];
    if (tracks.isEmpty) return;
    final list = List<MusicTrack>.of(tracks);
    if (shuffle) list.shuffle(math.Random());
    await _hub.player.playQueue(list);
  }

  @override
  Widget build(BuildContext context) {
    final info = _info;
    final name = info?.name.isNotEmpty == true ? info!.name : widget.name;
    final thumb = info?.thumbnail.isNotEmpty == true
        ? info!.thumbnail
        : widget.thumbnail;
    return Scaffold(
      backgroundColor: AppColors.bg,
      appBar: settingsAppBar(name.isEmpty ? 'Artist' : name, showBack: true),
      body: _loading
          ? const Center(child: CircularProgressIndicator(strokeWidth: 2))
          : _failed
          ? Center(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    'Could not load this artist. Check your connection.',
                    style: AppText.body.copyWith(color: AppColors.textSecondary),
                  ),
                  const SizedBox(height: 10),
                  FilledButton(onPressed: _load, child: const Text('Retry')),
                ],
              ),
            )
          : ListView(
              padding: const EdgeInsets.fromLTRB(16, 8, 16, 36),
              children: [
                Center(
                  child: ClipOval(
                    child: MusicArtwork(url: thumb, size: 128),
                  ),
                ),
                const SizedBox(height: 12),
                Text(
                  name,
                  textAlign: TextAlign.center,
                  style: AppText.headline.copyWith(
                    color: AppColors.textPrimary,
                    fontWeight: FontWeight.w700,
                  ),
                ),
                if (info != null && info.description.isNotEmpty) ...[
                  const SizedBox(height: 8),
                  Text(
                    info.description,
                    maxLines: 6,
                    overflow: TextOverflow.ellipsis,
                    style: AppText.body.copyWith(
                      color: AppColors.textSecondary,
                    ),
                  ),
                ],
                const SizedBox(height: 14),
                if (info != null && info.popular.isNotEmpty)
                  Wrap(
                    spacing: 10,
                    runSpacing: 8,
                    alignment: WrapAlignment.center,
                    children: [
                      FilledButton.icon(
                        onPressed: () => _playAll(),
                        style: FilledButton.styleFrom(
                          backgroundColor: AppColors.accent,
                          foregroundColor: Colors.white,
                        ),
                        icon: const Icon(Icons.play_arrow_rounded),
                        label: const Text('Play'),
                      ),
                      OutlinedButton.icon(
                        onPressed: () => _playAll(shuffle: true),
                        icon: const Icon(Icons.shuffle_rounded),
                        label: const Text('Shuffle'),
                      ),
                    ],
                  ),
                if (info != null && info.popular.isNotEmpty) ...[
                  const SizedBox(height: 18),
                  Text('Popular songs', style: AppText.title),
                  const SizedBox(height: 6),
                  for (var i = 0; i < info.popular.length; i++)
                    _InfoTrackTile(
                      track: info.popular[i],
                      player: _hub.player,
                      store: _hub.store,
                      onTap: () => _hub.player
                          .playQueue(info.popular, startAt: i),
                    ),
                ],
                if (info != null && info.albums.isNotEmpty)
                  _collectionSection('Albums', info.albums, name),
                if (info != null && info.singles.isNotEmpty)
                  _collectionSection('Singles and EPs', info.singles, name),
                if (info != null && info.appearingOn.isNotEmpty)
                  _collectionSection('Appearing on', info.appearingOn, name),
                if (info != null && info.related.isNotEmpty)
                  _collectionSection('Related artists', info.related, name),
              ],
            ),
    );
  }

  Widget _collectionSection(
    String title,
    List<MusicCollection> items,
    String artistName,
  ) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const SizedBox(height: 20),
        Text(title, style: AppText.title),
        const SizedBox(height: 10),
        SizedBox(
          height: 198,
          child: ListView.separated(
            scrollDirection: Axis.horizontal,
            itemCount: items.length,
            separatorBuilder: (_, _) => const SizedBox(width: 12),
            itemBuilder: (context, i) =>
                _collectionCard(context, items[i], fallbackArtist: artistName),
          ),
        ),
      ],
    );
  }
}

// ---------------------------------------------------------------------------
// Album page
// ---------------------------------------------------------------------------

class MusicAlbumScreen extends StatefulWidget {
  const MusicAlbumScreen({
    super.key,
    required this.title,
    this.browseId = '',
    this.artist = '',
    this.thumbnail = '',
  });

  final String title;
  final String browseId;
  final String artist;
  final String thumbnail;

  @override
  State<MusicAlbumScreen> createState() => _MusicAlbumScreenState();
}

class _MusicAlbumScreenState extends State<MusicAlbumScreen> {
  MusicAlbumInfo? _info;
  bool _loading = true;
  bool _failed = false;

  MusicHub get _hub => MusicHub.instance;

  @override
  void initState() {
    super.initState();
    _hub.player.addListener(_refresh);
    _hub.store.addListener(_refresh);
    unawaited(_load());
  }

  void _refresh() {
    if (mounted) setState(() {});
  }

  @override
  void dispose() {
    _hub.player.removeListener(_refresh);
    _hub.store.removeListener(_refresh);
    super.dispose();
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _failed = false;
    });
    try {
      final api = _hub.api;
      var id = widget.browseId;
      if (id.isEmpty) {
        id = await api.findAlbumId(widget.title, artist: widget.artist) ?? '';
      }
      if (id.isNotEmpty) {
        try {
          final info = await api.albumInfo(id, fallbackTitle: widget.title);
          if (!mounted) return;
          setState(() {
            _info = MusicAlbumInfo(
              browseId: id,
              title: info.title.isEmpty ? widget.title : info.title,
              artist: info.artist.isEmpty ? widget.artist : info.artist,
              artistId: info.artistId,
              thumbnail: info.thumbnail.isEmpty
                  ? widget.thumbnail
                  : info.thumbnail,
              albumType: info.albumType,
              releaseDate: info.releaseDate,
              year: info.year,
              trackCount: info.trackCount,
              duration: info.duration,
              description: info.description,
              tracks: info.tracks,
            );
            _loading = false;
          });
          return;
        } catch (_) {}
      }
      // Fallback: search for the album name and show the songs found.
      final res = await api.search(
        '${widget.title} ${widget.artist}'.trim(),
      );
      if (!mounted) return;
      setState(() {
        _info = MusicAlbumInfo(
          browseId: id,
          title: widget.title,
          artist: widget.artist,
          thumbnail: widget.thumbnail,
          albumType: '',
          trackCount: res.tracks.length,
          tracks: res.tracks,
        );
        _loading = false;
      });
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _loading = false;
        _failed = true;
      });
    }
  }

  List<MusicTrack> get _tracks => _info?.tracks ?? const <MusicTrack>[];

  Future<void> _play({bool shuffle = false, int? at}) async {
    final list = List<MusicTrack>.of(_tracks);
    if (list.isEmpty) return;
    if (at != null) {
      await _hub.player.playQueue(list, startAt: at);
      return;
    }
    if (shuffle) list.shuffle(math.Random());
    await _hub.player.playQueue(list);
  }

  Future<void> _saveToLibrary() async {
    final store = _hub.store;
    await store.ensureLoaded();
    var added = 0;
    for (final t in _tracks) {
      if (!store.inLibrary(t)) {
        await store.addToLibrary(t);
        added++;
      }
    }
    if (!mounted) return;
    ScaffoldMessenger.maybeOf(context)?.showSnackBar(
      SnackBar(
        content: Text(
          added > 0 ? 'Saved $added songs to your library' : 'Already in your library',
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final info = _info;
    final title = info?.title.isNotEmpty == true ? info!.title : widget.title;
    final artist = info?.artist.isNotEmpty == true ? info!.artist : widget.artist;
    final thumb = info?.thumbnail.isNotEmpty == true
        ? info!.thumbnail
        : widget.thumbnail;
    final metaParts = <String>[
      if (info != null && info.albumType.isNotEmpty) info.albumType,
      if (info != null && info.year > 0) '${info.year}',
      if (_tracks.isNotEmpty) '${info?.trackCount ?? _tracks.length} songs',
      if (info != null && info.duration > Duration.zero)
        '${info.duration.inMinutes} min',
    ];
    return Scaffold(
      backgroundColor: AppColors.bg,
      appBar: settingsAppBar(title.isEmpty ? 'Album' : title, showBack: true),
      body: _loading
          ? const Center(child: CircularProgressIndicator(strokeWidth: 2))
          : _failed
          ? Center(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    'Could not load this album. Check your connection.',
                    style: AppText.body.copyWith(color: AppColors.textSecondary),
                  ),
                  const SizedBox(height: 10),
                  FilledButton(onPressed: _load, child: const Text('Retry')),
                ],
              ),
            )
          : ListView(
              padding: const EdgeInsets.fromLTRB(16, 8, 16, 36),
              children: [
                Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    ClipRRect(
                      borderRadius: BorderRadius.circular(14),
                      child: MusicArtwork(url: thumb, size: 136),
                    ),
                    const SizedBox(width: 14),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            title,
                            style: AppText.title.copyWith(
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                          if (artist.isNotEmpty) ...[
                            const SizedBox(height: 4),
                            _LinkedText(
                              artist,
                              style: AppText.body.copyWith(
                                color: AppColors.accent,
                              ),
                              onTap: () => openArtistPage(
                                context,
                                name: artist,
                                browseId: info?.artistId ?? '',
                                thumbnail: thumb,
                              ),
                            ),
                          ],
                          if (metaParts.isNotEmpty) ...[
                            const SizedBox(height: 4),
                            Text(
                              metaParts.join(' • '),
                              style: AppText.caption.copyWith(
                                color: AppColors.textSecondary,
                              ),
                            ),
                          ],
                        ],
                      ),
                    ),
                  ],
                ),
                if (info != null && info.description.isNotEmpty) ...[
                  const SizedBox(height: 10),
                  Text(
                    info.description,
                    maxLines: 4,
                    overflow: TextOverflow.ellipsis,
                    style: AppText.caption.copyWith(
                      color: AppColors.textSecondary,
                    ),
                  ),
                ],
                const SizedBox(height: 14),
                if (_tracks.isNotEmpty) ...[
                  Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    children: [
                      FilledButton.icon(
                        onPressed: () => _play(),
                        style: FilledButton.styleFrom(
                          backgroundColor: AppColors.accent,
                          foregroundColor: Colors.white,
                        ),
                        icon: const Icon(Icons.play_arrow_rounded),
                        label: const Text('Play'),
                      ),
                      OutlinedButton.icon(
                        onPressed: () => _play(shuffle: true),
                        icon: const Icon(Icons.shuffle_rounded),
                        label: const Text('Shuffle'),
                      ),
                      OutlinedButton.icon(
                        onPressed: () {
                          _hub.player.enqueue(_tracks);
                          ScaffoldMessenger.maybeOf(context)?.showSnackBar(
                            const SnackBar(content: Text('Added to queue')),
                          );
                        },
                        icon: const Icon(Icons.queue_music_rounded),
                        label: const Text('Queue'),
                      ),
                      OutlinedButton.icon(
                        onPressed: () => addTracksToPlaylist(context, _tracks),
                        icon: const Icon(Icons.playlist_add_rounded),
                        label: const Text('Playlist'),
                      ),
                      OutlinedButton.icon(
                        onPressed: _saveToLibrary,
                        icon: const Icon(Icons.library_add_outlined),
                        label: const Text('Save'),
                      ),
                    ],
                  ),
                  const SizedBox(height: 16),
                ],
                if (_tracks.isEmpty)
                  Padding(
                    padding: const EdgeInsets.symmetric(vertical: 20),
                    child: Text(
                      'No songs on this album.',
                      style: AppText.body.copyWith(
                        color: AppColors.textSecondary,
                      ),
                    ),
                  )
                else
                  for (var i = 0; i < _tracks.length; i++)
                    _InfoTrackTile(
                      track: _tracks[i],
                      player: _hub.player,
                      store: _hub.store,
                      leading: SizedBox(
                        width: 28,
                        child: Text(
                          '${_tracks[i].trackNumber > 0 ? _tracks[i].trackNumber : i + 1}',
                          textAlign: TextAlign.center,
                          style: AppText.caption.copyWith(
                            color: AppColors.textSecondary,
                          ),
                        ),
                      ),
                      onTap: () => _play(at: i),
                    ),
              ],
            ),
    );
  }
}

// ---------------------------------------------------------------------------
// Generic browse page (playlists)
// ---------------------------------------------------------------------------

/// Playlist / mix page (album and artist links go to their own screens).
class MusicBrowseCollectionScreen extends StatefulWidget {
  const MusicBrowseCollectionScreen({super.key, required this.collection});

  final MusicCollection collection;

  @override
  State<MusicBrowseCollectionScreen> createState() =>
      _MusicBrowseCollectionScreenState();
}

class _MusicBrowseCollectionScreenState
    extends State<MusicBrowseCollectionScreen> {
  MusicBrowseResult? _result;
  bool _loading = true;
  bool _failed = false;

  MusicHub get _hub => MusicHub.instance;

  @override
  void initState() {
    super.initState();
    _hub.player.addListener(_refresh);
    _hub.store.addListener(_refresh);
    unawaited(_load());
  }

  void _refresh() {
    if (mounted) setState(() {});
  }

  @override
  void dispose() {
    _hub.player.removeListener(_refresh);
    _hub.store.removeListener(_refresh);
    super.dispose();
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _failed = false;
    });
    try {
      final res = await _hub.api.browse(widget.collection.browseId);
      if (!mounted) return;
      setState(() {
        _result = res;
        _loading = false;
      });
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _loading = false;
        _failed = true;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final res = _result;
    final tracks = res?.tracks ?? const <MusicTrack>[];
    return Scaffold(
      backgroundColor: AppColors.bg,
      appBar: settingsAppBar(widget.collection.title, showBack: true),
      body: _loading
          ? const Center(child: CircularProgressIndicator(strokeWidth: 2))
          : _failed && tracks.isEmpty
          ? Center(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    'Could not load this page. Check your connection.',
                    style: AppText.body.copyWith(color: AppColors.textSecondary),
                  ),
                  const SizedBox(height: 10),
                  FilledButton(onPressed: _load, child: const Text('Retry')),
                ],
              ),
            )
          : ListView(
              padding: const EdgeInsets.fromLTRB(16, 8, 16, 36),
              children: [
                Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    ClipRRect(
                      borderRadius: BorderRadius.circular(14),
                      child: MusicArtwork(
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
                          if ((res?.subtitle.isNotEmpty == true
                                  ? res!.subtitle
                                  : widget.collection.subtitle)
                              .isNotEmpty) ...[
                            const SizedBox(height: 4),
                            Text(
                              res?.subtitle.isNotEmpty == true
                                  ? res!.subtitle
                                  : widget.collection.subtitle,
                              style: AppText.caption.copyWith(
                                color: AppColors.textSecondary,
                              ),
                            ),
                          ],
                          const SizedBox(height: 12),
                          if (tracks.isNotEmpty)
                            Wrap(
                              spacing: 8,
                              runSpacing: 8,
                              children: [
                                FilledButton.icon(
                                  onPressed: () => _hub.player.playQueue(tracks),
                                  style: FilledButton.styleFrom(
                                    backgroundColor: AppColors.accent,
                                    foregroundColor: Colors.white,
                                  ),
                                  icon: const Icon(Icons.play_arrow_rounded),
                                  label: const Text('Play'),
                                ),
                                OutlinedButton.icon(
                                  onPressed: () {
                                    final list = List<MusicTrack>.of(tracks)
                                      ..shuffle(math.Random());
                                    _hub.player.playQueue(list);
                                  },
                                  icon: const Icon(Icons.shuffle_rounded),
                                  label: const Text('Shuffle'),
                                ),
                                OutlinedButton.icon(
                                  onPressed: () {
                                    _hub.player.enqueue(tracks);
                                    ScaffoldMessenger.maybeOf(context)
                                        ?.showSnackBar(
                                      const SnackBar(
                                        content: Text('Added to queue'),
                                      ),
                                    );
                                  },
                                  icon: const Icon(Icons.queue_music_rounded),
                                  label: const Text('Queue'),
                                ),
                              ],
                            ),
                        ],
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 18),
                if (tracks.isEmpty)
                  Padding(
                    padding: const EdgeInsets.symmetric(vertical: 20),
                    child: Text(
                      'No songs on this page.',
                      style: AppText.body.copyWith(
                        color: AppColors.textSecondary,
                      ),
                    ),
                  )
                else
                  for (var i = 0; i < tracks.length; i++)
                    _InfoTrackTile(
                      track: tracks[i],
                      player: _hub.player,
                      store: _hub.store,
                      onTap: () => _hub.player.playQueue(tracks, startAt: i),
                    ),
                for (final shelf in res?.shelves ?? const <MusicShelf>[]) ...[
                  if (shelf.collections.isNotEmpty) ...[
                    const SizedBox(height: 18),
                    Text(
                      shelf.title.isEmpty ? 'More' : shelf.title,
                      style: AppText.title,
                    ),
                    const SizedBox(height: 10),
                    SizedBox(
                      height: 198,
                      child: ListView.separated(
                        scrollDirection: Axis.horizontal,
                        itemCount: shelf.collections.length,
                        separatorBuilder: (_, _) => const SizedBox(width: 12),
                        itemBuilder: (context, i) =>
                            _collectionCard(context, shelf.collections[i]),
                      ),
                    ),
                  ],
                ],
              ],
            ),
    );
  }
}

// ---------------------------------------------------------------------------
// Song details page
// ---------------------------------------------------------------------------

class MusicSongDetailsScreen extends StatefulWidget {
  const MusicSongDetailsScreen({super.key, required this.track});

  final MusicTrack track;

  @override
  State<MusicSongDetailsScreen> createState() => _MusicSongDetailsScreenState();
}

class _MusicSongDetailsScreenState extends State<MusicSongDetailsScreen> {
  MusicSongInfo? _info;
  bool _loading = true;
  bool _failed = false;

  MusicHub get _hub => MusicHub.instance;

  @override
  void initState() {
    super.initState();
    _hub.player.addListener(_refresh);
    _hub.store.addListener(_refresh);
    unawaited(_load());
  }

  void _refresh() {
    if (mounted) setState(() {});
  }

  @override
  void dispose() {
    _hub.player.removeListener(_refresh);
    _hub.store.removeListener(_refresh);
    super.dispose();
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _failed = false;
    });
    try {
      final api = _hub.api;
      final t = widget.track;
      MusicSongInfo? info;
      if (t.videoId.isNotEmpty) {
        info = await api.songInfo(
          t.videoId,
          fallbackTitle: t.title,
          fallbackArtist: t.artist,
        );
      }
      var artistId = t.artistId.isNotEmpty ? t.artistId : (info?.artistId ?? '');
      var albumId = t.albumId.isNotEmpty ? t.albumId : (info?.albumId ?? '');
      final artistName = t.artist.isNotEmpty
          ? t.artist
          : (info?.artist ?? '');
      final albumName = t.album.isNotEmpty ? t.album : (info?.album ?? '');
      if (artistId.isEmpty && artistName.isNotEmpty) {
        try {
          artistId = await api.findArtistId(artistName) ?? '';
        } catch (_) {}
      }
      if (albumId.isEmpty && albumName.isNotEmpty) {
        try {
          albumId = await api.findAlbumId(albumName, artist: artistName) ?? '';
        } catch (_) {}
      }
      if (!mounted) return;
      setState(() {
        _info = (info ??
                MusicSongInfo(
                  videoId: t.videoId,
                  title: t.title,
                  artwork: t.thumbnail,
                  artist: artistName,
                  album: albumName,
                  duration: t.duration,
                  releaseDate: t.releaseDate,
                  year: t.year,
                  genre: t.genre,
                  description: t.description,
                ))
            .copyWithIds(artistId: artistId, albumId: albumId, album: albumName);
        _loading = false;
      });
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _loading = false;
        _failed = true;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final t = widget.track;
    final info = _info;
    final title = info?.title.isNotEmpty == true ? info!.title : t.title;
    final artwork = info?.artwork.isNotEmpty == true
        ? info!.artwork
        : (t.thumbnail.isNotEmpty ? t.thumbnail : '');
    final artist = info?.artist.isNotEmpty == true ? info!.artist : t.artist;
    final album = info?.album.isNotEmpty == true ? info!.album : t.album;
    final artistId = (info?.artistId.isNotEmpty == true
        ? info!.artistId
        : t.artistId);
    final albumId = info?.albumId.isNotEmpty == true
        ? info!.albumId
        : t.albumId;
    final duration = (info?.duration ?? Duration.zero) > Duration.zero
        ? info!.duration
        : t.duration;
    final year = (info?.year ?? 0) > 0 ? info!.year : t.year;
    final release = info?.releaseDate.isNotEmpty == true
        ? info!.releaseDate
        : t.releaseDate;
    return Scaffold(
      backgroundColor: AppColors.bg,
      appBar: settingsAppBar('Song details', showBack: true),
      body: _loading
          ? const Center(child: CircularProgressIndicator(strokeWidth: 2))
          : ListView(
              padding: const EdgeInsets.fromLTRB(16, 8, 16, 36),
              children: [
                Center(
                  child: ClipRRect(
                    borderRadius: BorderRadius.circular(18),
                    child: MusicArtwork(url: artwork, size: 190),
                  ),
                ),
                const SizedBox(height: 14),
                Text(
                  title,
                  textAlign: TextAlign.center,
                  style: AppText.headline.copyWith(
                    color: AppColors.textPrimary,
                    fontWeight: FontWeight.w700,
                  ),
                ),
                const SizedBox(height: 6),
                Center(
                  child: Wrap(
                    alignment: WrapAlignment.center,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    children: [
                      if (artist.isNotEmpty)
                        _LinkedText(
                          artist,
                          style: AppText.body.copyWith(color: AppColors.accent),
                          onTap: () => openArtistPage(
                            context,
                            name: artist,
                            browseId: artistId,
                            thumbnail: artwork,
                          ),
                        ),
                      if (album.isNotEmpty) ...[
                        if (artist.isNotEmpty) const _Dot(),
                        _LinkedText(
                          album,
                          style: AppText.body.copyWith(
                            color: AppColors.textSecondary,
                          ),
                          onTap: () => openAlbumPage(
                            context,
                            title: album,
                            browseId: albumId,
                            artist: artist,
                            thumbnail: artwork,
                          ),
                        ),
                      ],
                    ],
                  ),
                ),
                const SizedBox(height: 12),
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  alignment: WrapAlignment.center,
                  children: [
                    FilledButton.icon(
                      onPressed: () {
                        if (_hub.player.current?.key == t.key) {
                          _hub.player.toggle();
                        } else {
                          _hub.player.playTrack(t);
                        }
                      },
                      style: FilledButton.styleFrom(
                        backgroundColor: AppColors.accent,
                        foregroundColor: Colors.white,
                      ),
                      icon: Icon(
                        _hub.player.current?.key == t.key && _hub.player.playing
                            ? Icons.pause_rounded
                            : Icons.play_arrow_rounded,
                      ),
                      label: Text(
                        _hub.player.current?.key == t.key && _hub.player.playing
                            ? 'Pause'
                            : 'Play',
                      ),
                    ),
                    OutlinedButton.icon(
                      onPressed: () => _hub.store.toggleLiked(t),
                      icon: AnimatedBuilder(
                        animation: _hub.store,
                        builder: (_, _) => Icon(
                          _hub.store.isLiked(t)
                              ? Icons.favorite_rounded
                              : Icons.favorite_border,
                          size: 18,
                        ),
                      ),
                      label: const Text('Like'),
                    ),
                    OutlinedButton.icon(
                      onPressed: () async {
                        if (_hub.store.inLibrary(t)) {
                          await _hub.store.removeFromLibrary(t);
                        } else {
                          await _hub.store.addToLibrary(t);
                        }
                        if (!context.mounted) return;
                        setState(() {});
                      },
                      icon: const Icon(Icons.library_add_outlined, size: 18),
                      label: Text(
                        _hub.store.inLibrary(t) ? 'In library' : 'Save to library',
                      ),
                    ),
                    OutlinedButton.icon(
                      onPressed: () => showMusicPlaylistPicker(context, t),
                      icon: const Icon(Icons.playlist_add_rounded, size: 18),
                      label: const Text('Add to playlist'),
                    ),
                  ],
                ),
                const SizedBox(height: 18),
                if (_failed)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 8),
                    child: Text(
                      'Some metadata could not be loaded. Showing what is saved on this device.',
                      style: AppText.caption.copyWith(
                        color: AppColors.textSecondary,
                      ),
                    ),
                  ),
                _sectionTitle('Metadata'),
                _detailRow('Title', title),
                _detailRow('Artist', artist),
                _detailRow('Album', album),
                _detailRow('Release date', release),
                _detailRow('Year', year > 0 ? '$year' : ''),
                _detailRow(
                  'Duration',
                  duration > Duration.zero ? musicTime(duration) : '',
                ),
                _detailRow(
                  'Track number',
                  (info?.trackNumber ?? t.trackNumber) > 0
                      ? '${info?.trackNumber ?? t.trackNumber}'
                      : '',
                ),
                _detailRow(
                  'Disc number',
                  (info?.discNumber ?? t.discNumber) > 0
                      ? '${info?.discNumber ?? t.discNumber}'
                      : '',
                ),
                _detailRow(
                  'Genre',
                  (info?.genre ?? '').isNotEmpty ? info!.genre : t.genre,
                ),
                _detailRow(
                  'Description',
                  (info?.description ?? '').isNotEmpty
                      ? info!.description
                      : t.description,
                ),
                const SizedBox(height: 8),
                _sectionTitle('YouTube Music'),
                _detailRow(
                  'Source',
                  info?.source.isNotEmpty == true
                      ? info!.source
                      : (t.isLocal ? 'Local file' : 'YouTube Music'),
                ),
                _detailRow('Video ID', t.videoId),
                _detailRow('Artist ID', artistId),
                _detailRow('Album ID', albumId),
                _detailRow('Channel ID', info?.channelId ?? ''),
                _detailRow('Category', info?.category ?? ''),
                _detailRow(
                  'Views',
                  (info?.viewCount ?? 0) > 0
                      ? '${info!.viewCount}'
                      : '',
                ),
                _detailRow('Local path', t.localPath),
                _detailRow('Library key', t.key),
              ],
            ),
    );
  }

  Widget _sectionTitle(String text) => Padding(
    padding: const EdgeInsets.only(top: 6, bottom: 6),
    child: Text(
      text,
      style: AppText.body.copyWith(
        color: AppColors.accent,
        fontWeight: FontWeight.w700,
      ),
    ),
  );

  Widget _detailRow(String label, String value) {
    if (value.trim().isEmpty) return const SizedBox.shrink();
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 5),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SizedBox(
            width: 112,
            child: Text(
              label,
              style: AppText.caption.copyWith(color: AppColors.textSecondary),
            ),
          ),
          Expanded(
            child: SelectableText(value, style: AppText.body),
          ),
        ],
      ),
    );
  }
}

extension on MusicSongInfo {
  MusicSongInfo copyWithIds({
    String? artistId,
    String? albumId,
    String? album,
  }) => MusicSongInfo(
    videoId: videoId,
    title: title,
    artwork: artwork,
    artist: artist,
    artistId: artistId ?? this.artistId,
    album: album ?? this.album,
    albumId: albumId ?? this.albumId,
    duration: duration,
    releaseDate: releaseDate,
    year: year,
    genre: genre,
    description: description,
    source: source,
    channelId: channelId,
    category: category,
    viewCount: viewCount,
    trackNumber: trackNumber,
    discNumber: discNumber,
    isrc: isrc,
  );
}

// ---------------------------------------------------------------------------
// Track context menu (13 actions) + playlist picker + edit
// ---------------------------------------------------------------------------

/// Shows the full song context menu for [track].
Future<void> showMusicTrackActions(BuildContext context, MusicTrack track) async {
  final hub = MusicHub.instance;
  final player = hub.player;
  final store = hub.store;
  await showModalBottomSheet<void>(
    context: context,
    backgroundColor: Colors.transparent,
    builder: (_) => Container(
      decoration: BoxDecoration(
        color: AppColors.surface,
        borderRadius: BorderRadius.vertical(top: Radius.circular(22)),
      ),
      padding: const EdgeInsets.fromLTRB(20, 12, 20, 16),
      child: SafeArea(
        top: false,
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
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
              const SizedBox(height: 10),
              Row(
                children: [
                  ClipRRect(
                    borderRadius: BorderRadius.circular(10),
                    child: MusicArtwork(url: track.thumbnail, size: 46),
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
                            color: AppColors.textPrimary,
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
                ],
              ),
              const SizedBox(height: 8),
              _actionTile(
                context,
                icon: Icons.edit_outlined,
                title: 'Edit',
                onTap: () async {
                  Navigator.of(context).pop();
                  await _editTrackDialog(context, track);
                },
              ),
              _actionTile(
                context,
                icon: Icons.playlist_add_rounded,
                title: 'Add to playlist',
                onTap: () async {
                  Navigator.of(context).pop();
                  await showMusicPlaylistPicker(context, track);
                },
              ),
              _actionTile(
                context,
                icon: Icons.share_outlined,
                title: 'Share',
                onTap: () {
                  Navigator.of(context).pop();
                  shareMusicTrack(context, track);
                },
              ),
              _actionTile(
                context,
                icon: Icons.radio_rounded,
                title: 'Start radio',
                onTap: () {
                  Navigator.of(context).pop();
                  unawaited(player.startRadio(track));
                },
              ),
              _actionTile(
                context,
                icon: Icons.playlist_play_rounded,
                title: 'Play next',
                onTap: () {
                  player.playNext(track);
                  Navigator.of(context).pop();
                  ScaffoldMessenger.maybeOf(context)?.showSnackBar(
                    const SnackBar(content: Text('Plays next')),
                  );
                },
              ),
              _actionTile(
                context,
                icon: Icons.queue_music_rounded,
                title: 'Add to queue',
                onTap: () {
                  player.enqueue([track]);
                  Navigator.of(context).pop();
                  ScaffoldMessenger.maybeOf(context)?.showSnackBar(
                    const SnackBar(content: Text('Added to queue')),
                  );
                },
              ),
              _actionTile(
                context,
                icon: store.isPinnedToSpeedDial(track)
                    ? Icons.push_pin_rounded
                    : Icons.push_pin_outlined,
                title: store.isPinnedToSpeedDial(track)
                    ? 'Unpin from Speed Dial'
                    : 'Pin to Speed Dial',
                onTap: () async {
                  await store.toggleSpeedDial(track);
                  if (context.mounted) Navigator.of(context).pop();
                  ScaffoldMessenger.maybeOf(context)?.showSnackBar(
                    SnackBar(
                      content: Text(
                        store.isPinnedToSpeedDial(track)
                            ? 'Pinned to Speed Dial'
                            : 'Unpinned from Speed Dial',
                      ),
                    ),
                  );
                },
              ),
              _actionTile(
                context,
                icon: store.inLibrary(track)
                    ? Icons.library_add_check_rounded
                    : Icons.library_add_outlined,
                title: store.inLibrary(track)
                    ? 'Remove from library'
                    : 'Add to library',
                onTap: () async {
                  if (store.inLibrary(track)) {
                    await store.removeFromLibrary(track);
                  } else {
                    await store.addToLibrary(track);
                  }
                  if (context.mounted) Navigator.of(context).pop();
                  ScaffoldMessenger.maybeOf(context)?.showSnackBar(
                    SnackBar(
                      content: Text(
                        store.inLibrary(track)
                            ? 'Saved to library'
                            : 'Removed from library',
                      ),
                    ),
                  );
                },
              ),
              _downloadActionTile(context, track),
              _actionTile(
                context,
                icon: Icons.person_outline_rounded,
                title: 'View artist',
                onTap: () {
                  Navigator.of(context).pop();
                  unawaited(openArtistForTrack(context, track));
                },
              ),
              _actionTile(
                context,
                icon: Icons.album_outlined,
                title: 'View album',
                onTap: () {
                  Navigator.of(context).pop();
                  unawaited(openAlbumForTrack(context, track));
                },
              ),
              _actionTile(
                context,
                icon: Icons.refresh_rounded,
                title: 'Refetch metadata',
                onTap: () async {
                  Navigator.of(context).pop();
                  await _refetchTrack(context, track);
                },
              ),
              _actionTile(
                context,
                icon: Icons.info_outline_rounded,
                title: 'Song details',
                onTap: () {
                  Navigator.of(context).pop();
                  openSongDetails(context, track);
                },
              ),
            ],
          ),
        ),
      ),
    ),
  );
}

Widget _actionTile(
  BuildContext context, {
  required IconData icon,
  required String title,
  required VoidCallback onTap,
}) {
  return ListTile(
    leading: Icon(icon),
    title: Text(title),
    onTap: onTap,
  );
}

Widget _downloadActionTile(BuildContext context, MusicTrack track) {
  final hub = MusicHub.instance;
  return AnimatedBuilder(
    animation: hub.downloads,
    builder: (context, _) {
      final id = track.videoId;
      if (id.isEmpty || track.isLocal) return const SizedBox.shrink();
      final downloading = hub.downloads.isDownloading(id);
      final done = hub.downloads.isDownloaded(id);
      final progress = hub.downloads.progressOf(id);
      return ListTile(
        leading: downloading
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
                done ? Icons.download_done_rounded : Icons.download_rounded,
                color: done ? AppColors.accent : null,
              ),
        title: Text(
          downloading
              ? 'Downloading… ${((progress ?? 0) * 100).round()}%'
              : (done ? 'Remove download' : 'Download'),
        ),
        onTap: () async {
          final messenger = ScaffoldMessenger.maybeOf(context);
          if (downloading) {
            hub.downloads.cancel(id);
            if (context.mounted) Navigator.of(context).pop();
            return;
          }
          if (done) {
            await hub.downloads.delete(id);
            if (context.mounted) Navigator.of(context).pop();
            return;
          }
          if (context.mounted) Navigator.of(context).pop();
          final ok = await hub.downloads.download(
            track,
            hub.api.audioUrl,
            resolveHeaders: () => hub.api.lastStreamHeaders,
          );
          if (!ok) {
            messenger?.showSnackBar(
              const SnackBar(
                content: Text('Download failed. Check your connection.'),
              ),
            );
          }
        },
      );
    },
  );
}

Future<void> _editTrackDialog(BuildContext context, MusicTrack track) async {
  final titleCtrl = TextEditingController(text: track.title);
  final artistCtrl = TextEditingController(text: track.artist);
  final albumCtrl = TextEditingController(text: track.album);
  final genreCtrl = TextEditingController(text: track.genre);
  final result = await showDialog<bool>(
    context: context,
    builder: (_) => AlertDialog(
      title: const Text('Edit song'),
      content: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            TextField(
              controller: titleCtrl,
              decoration: const InputDecoration(labelText: 'Title'),
            ),
            TextField(
              controller: artistCtrl,
              decoration: const InputDecoration(labelText: 'Artist'),
            ),
            TextField(
              controller: albumCtrl,
              decoration: const InputDecoration(labelText: 'Album'),
            ),
            TextField(
              controller: genreCtrl,
              decoration: const InputDecoration(labelText: 'Genre'),
            ),
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(false),
          child: const Text('Cancel'),
        ),
        FilledButton(
          onPressed: () => Navigator.of(context).pop(true),
          child: const Text('Save'),
        ),
      ],
    ),
  );
  if (result != true) return;
  final updated = track.copyWith(
    title: titleCtrl.text.trim().isEmpty ? track.title : titleCtrl.text.trim(),
    artist: artistCtrl.text.trim(),
    album: albumCtrl.text.trim(),
    genre: genreCtrl.text.trim(),
  );
  await MusicHub.instance.store.editTrack(track, updated);
  if (context.mounted) {
    ScaffoldMessenger.maybeOf(context)?.showSnackBar(
      const SnackBar(content: Text('Song updated')),
    );
  }
}

Future<void> _refetchTrack(BuildContext context, MusicTrack track) async {
  final hub = MusicHub.instance;
  final api = hub.api;
  final store = hub.store;
  try {
    final res = await api.search('${track.title} ${track.artist}'.trim());
    MusicTrack? found;
    for (final t in res.tracks) {
      if (t.videoId == track.videoId) {
        found = t;
        break;
      }
    }
    MusicSongInfo? info;
    if (track.videoId.isNotEmpty) {
      info = await api.songInfo(
        track.videoId,
        fallbackTitle: track.title,
        fallbackArtist: track.artist,
      );
    }
    final updated = track.copyWith(
      title: found?.title.trim().isNotEmpty == true
          ? found!.title
          : (info?.title.isNotEmpty == true ? info!.title : track.title),
      artist: found?.artist.isNotEmpty == true
          ? found!.artist
          : (info?.artist.isNotEmpty == true ? info!.artist : track.artist),
      album: found?.album.isNotEmpty == true
          ? found!.album
          : (info?.album.isNotEmpty == true ? info!.album : track.album),
      thumbnail: found?.thumbnail.isNotEmpty == true
          ? found!.thumbnail
          : (info?.artwork.isNotEmpty == true ? info!.artwork : track.thumbnail),
      artistId: found?.artistId.isNotEmpty == true
          ? found!.artistId
          : (info?.artistId.isNotEmpty == true ? info!.artistId : track.artistId),
      albumId: found?.albumId.isNotEmpty == true
          ? found!.albumId
          : (info?.albumId.isNotEmpty == true ? info!.albumId : track.albumId),
      year: found?.year != null && found!.year > 0
          ? found.year
          : (info?.year != null && info!.year > 0 ? info.year : track.year),
      releaseDate: info?.releaseDate.isNotEmpty == true
          ? info!.releaseDate
          : (found?.releaseDate.isNotEmpty == true
                ? found!.releaseDate
                : track.releaseDate),
      genre: info?.genre.isNotEmpty == true ? info!.genre : track.genre,
      description: info?.description.isNotEmpty == true
          ? info!.description
          : track.description,
      duration: found?.duration != null && found!.duration > Duration.zero
          ? found.duration
          : (info != null && info.duration > Duration.zero
                ? info.duration
                : track.duration),
    );
    await store.editTrack(track, updated);
    if (context.mounted) {
      ScaffoldMessenger.maybeOf(context)?.showSnackBar(
        SnackBar(
          content: Text(
            found != null || info != null
                ? 'Metadata refreshed'
                : 'Already up to date',
          ),
        ),
      );
    }
  } catch (_) {
    if (context.mounted) {
      ScaffoldMessenger.maybeOf(context)?.showSnackBar(
        const SnackBar(content: Text('Could not refresh this song.')),
      );
    }
  }
}

/// Pick a playlist (or make a new one) to add [track] to.
Future<void> showMusicPlaylistPicker(
  BuildContext context,
  MusicTrack track,
) async {
  final store = MusicHub.instance.store;
  await store.ensureLoaded();
  if (!context.mounted) return;
  final picked = await _pickPlaylist(context, store);
  if (picked == null || !context.mounted) return;
  if (picked == '__new__') {
    final name = await _askPlaylistName(context);
    if (name == null || name.trim().isEmpty || !context.mounted) return;
    final p = store.createPlaylist(name);
    await store.addToPlaylist(p.id, track);
  } else {
    await store.addToPlaylist(picked, track);
  }
  if (context.mounted) {
    ScaffoldMessenger.maybeOf(
      context,
    )?.showSnackBar(const SnackBar(content: Text('Added to playlist')));
  }
}

/// Add several tracks (an album / queue) to a new or existing playlist.
Future<void> addTracksToPlaylist(
  BuildContext context,
  List<MusicTrack> tracks,
) async {
  if (tracks.isEmpty) return;
  final store = MusicHub.instance.store;
  await store.ensureLoaded();
  if (!context.mounted) return;
  final picked = await _pickPlaylist(context, store);
  if (picked == null || !context.mounted) return;
  if (picked == '__new__') {
    final name = await _askPlaylistName(context);
    if (name == null || name.trim().isEmpty || !context.mounted) return;
    final p = store.createPlaylist(name);
    for (final t in tracks) {
      await store.addToPlaylist(p.id, t);
    }
  } else {
    for (final t in tracks) {
      await store.addToPlaylist(picked, t);
    }
  }
  if (context.mounted) {
    ScaffoldMessenger.maybeOf(context)?.showSnackBar(
      SnackBar(content: Text('Added ${tracks.length} songs to playlist')),
    );
  }
}

Future<String?> _pickPlaylist(BuildContext context, MusicStore store) {
  return showModalBottomSheet<String>(
    context: context,
    backgroundColor: Colors.transparent,
    builder: (_) => AnimatedBuilder(
      animation: store,
      builder: (context, _) => Container(
        constraints: BoxConstraints(
          maxHeight: MediaQuery.sizeOf(context).height * 0.7,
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
              Text('Add to playlist', style: AppText.title),
              const SizedBox(height: 8),
              Flexible(
                child: ListView(
                  shrinkWrap: true,
                  children: [
                    ListTile(
                      leading: const Icon(Icons.playlist_add_rounded),
                      title: const Text('New playlist'),
                      onTap: () => Navigator.of(context).pop('__new__'),
                    ),
                    for (final p in store.playlists)
                      ListTile(
                        leading: ClipRRect(
                          borderRadius: BorderRadius.circular(8),
                          child: MusicArtwork(
                            url: p.tracks.isEmpty ? '' : p.tracks.first.thumbnail,
                            size: 40,
                          ),
                        ),
                        title: Text(
                          p.name,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                        subtitle: Text('${p.tracks.length} songs'),
                        onTap: () => Navigator.of(context).pop(p.id),
                      ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    ),
  );
}

Future<String?> _askPlaylistName(BuildContext context) {
  final ctrl = TextEditingController();
  return showDialog<String>(
    context: context,
    builder: (_) => AlertDialog(
      title: const Text('New playlist'),
      content: TextField(
        controller: ctrl,
        autofocus: true,
        decoration: const InputDecoration(hintText: 'Playlist name'),
        onSubmitted: (v) => Navigator.of(context).pop(v),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('Cancel'),
        ),
        FilledButton(
          onPressed: () => Navigator.of(context).pop(ctrl.text),
          child: const Text('Create'),
        ),
      ],
    ),
  );
}

/// Kept for callers that imported the room/player types alongside this file.
typedef MusicInfoRoom = MusicRoomController;
