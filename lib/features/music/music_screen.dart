import 'dart:async';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';

import '../../core/theme/app_colors.dart';
import '../../core/theme/app_text.dart';
import '../../core/ui/banner_style.dart';
import '../../core/ui/featured_carousel.dart' show heroHeightFor;
import '../../core/ui/music_banner_style.dart';
import '../../core/ui/settings_widgets.dart';
import '../../core/ui/content_row.dart';
import '../home/home_banner_header.dart';
import 'music_account_ui.dart';
import 'music_hub.dart';
import 'music_info_screens.dart';
import 'music_player.dart';
import 'music_player_ui.dart';
import 'music_room.dart';
import 'music_store.dart';
import 'ytmusic_api.dart';

/// Music home: banner (shape picked in Settings → Icon, splash & banner),
/// quick access to Liked songs / History / your playlists, mood & genre
/// chips, mixes + trending shelves, then "Music for you" and the rest of
/// the YouTube Music home. All state lives in [MusicHub], so playback
/// continues across tabs and the floating mini-player above the dock
/// always reflects the same player.
class MusicScreen extends StatefulWidget {
  const MusicScreen({super.key, this.showBack = false, this.embedded = false});

  /// True only when pushed as a route; false as a dock tab, where the dock
  /// itself is the way back.
  final bool showBack;

  /// True when shown inside the Home tab as the Music home. Draws no Scaffold
  /// or app bar of its own, so Home itself becomes the music page.
  final bool embedded;

  @override
  State<MusicScreen> createState() => _MusicScreenState();
}

class _MusicScreenState extends State<MusicScreen> {
  MusicHub get _hub => MusicHub.instance;
  YtMusicApi get _api => _hub.api;
  MusicPlayerController get _player => _hub.player;
  MusicRoomController get _room => _hub.room;
  MusicStore get _store => _hub.store;

  final TextEditingController _search = TextEditingController();

  List<MusicShelf> _home = const [];
  MusicSearchResult? _results;
  bool _loading = true;
  bool _searching = false;
  String? _error;
  String? _activeMood;

  static const List<(String, IconData)> _moods = [
    ('Chill', Icons.self_improvement_outlined),
    ('Focus', Icons.center_focus_strong_outlined),
    ('Energize', Icons.bolt_outlined),
    ('Romance', Icons.favorite_border_rounded),
    ('Sad', Icons.cloud_outlined),
    ('Happy', Icons.sentiment_satisfied_alt_outlined),
    ('Workout', Icons.fitness_center_outlined),
    ('Sleep', Icons.bedtime_outlined),
    ('Party', Icons.celebration_outlined),
    ('Drive', Icons.directions_car_outlined),
    ('Rock', Icons.electric_bolt_outlined),
    ('Pop', Icons.star_outline_rounded),
    ('Hip-hop', Icons.mic_outlined),
    ('OPM', Icons.music_note_outlined),
  ];

  @override
  void initState() {
    super.initState();
    _hub.ensureStarted();
    _player.addListener(_refresh);
    _room.addListener(_refresh);
    _store.addListener(_refresh);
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
    _store.removeListener(_refresh);
    _search.removeListener(_refresh);
    _search.dispose();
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
        _error = 'Could not load music. Check your connection.';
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
      _activeMood = null;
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

  void _pickMood(String label) {
    final next = _activeMood == label ? null : label;
    setState(() {
      _activeMood = next;
      if (next == null) _results = null;
    });
    if (next != null) {
      unawaited(_runGenre(next));
    }
  }

  /// Genre chip: loads songs for the picked genre from YouTube Music.
  Future<void> _runGenre(String genre) async {
    setState(() {
      _searching = true;
      _error = null;
    });
    try {
      final tracks = await _api.genreTracks(genre);
      if (!mounted || _activeMood != genre) return;
      setState(() {
        _results = MusicSearchResult(tracks: tracks);
        _searching = false;
      });
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _searching = false;
        _error = 'Could not load songs for $genre. Check your connection.';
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
    if (collection.isArtist) {
      openArtistPage(
        context,
        name: collection.title,
        browseId: collection.browseId,
        thumbnail: collection.thumbnail,
      );
      return;
    }
    if (collection.isAlbum) {
      openAlbumPage(
        context,
        title: collection.title,
        browseId: collection.browseId,
        thumbnail: collection.thumbnail,
      );
      return;
    }
    Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => MusicBrowseCollectionScreen(collection: collection),
      ),
    );
  }

  void _openPlayer() {
    if (_player.current != null) openMusicPlayer(context);
  }

  void _openRoom() {
    openMusicRoom(context);
  }

  void _openLiked() {
    Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => MusicTrackListScreen(
          title: 'Liked songs',
          tracks: _store.liked,
          store: _store,
          player: _player,
        ),
      ),
    );
  }

  void _openHistoryPage() {
    Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => MusicTrackListScreen(
          title: 'Recently played',
          tracks: _store.history,
          store: _store,
          player: _player,
        ),
      ),
    );
  }

  void _openPlaylist(MusicPlaylist p) {
    Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => MusicTrackListScreen(
          title: p.name,
          tracks: p.tracks,
          store: _store,
          player: _player,
          playlistId: p.id,
        ),
      ),
    );
  }

  Future<void> _newPlaylist() async {
    final name = await _askName(title: 'New playlist', hint: 'Playlist name');
    if (name == null || name.trim().isEmpty || !mounted) return;
    _store.createPlaylist(name);
  }

  Future<String?> _askName({required String title, required String hint}) {
    final ctrl = TextEditingController();
    return showDialog<String>(
      context: context,
      builder: (_) => AlertDialog(
        title: Text(title),
        content: TextField(
          controller: ctrl,
          autofocus: true,
          decoration: InputDecoration(hintText: hint),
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

  void _showTrackActions(MusicTrack track) {
    unawaited(showMusicTrackActions(context, track));
  }

  Widget _roomButton({bool edgeBanner = false}) => IconButton(
    tooltip: 'Listen together',
    style: _headerButtonStyle(edgeBanner),
    onPressed: _openRoom,
    icon: Icon(
      _room.inRoom ? Icons.groups_rounded : Icons.groups_outlined,
      color: _room.inRoom
          ? AppColors.accent
          : (edgeBanner ? Colors.white : AppColors.textSecondary),
    ),
  );

  Widget _downloadTile(MusicTrack track) {
    return AnimatedBuilder(
      animation: _hub.downloads,
      builder: (context, _) {
        final id = track.videoId;
        if (id.isEmpty || track.isLocal) return const SizedBox.shrink();
        final downloading = _hub.downloads.isDownloading(id);
        final done = _hub.downloads.isDownloaded(id);
        final progress = _hub.downloads.progressOf(id);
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
                : (done ? 'Remove download' : 'Download for offline'),
          ),
          onTap: () async {
            final messenger = ScaffoldMessenger.maybeOf(context);
            if (downloading) {
              _hub.downloads.cancel(id);
              Navigator.of(context).pop();
              return;
            }
            if (done) {
              await _hub.downloads.delete(id);
              if (context.mounted) Navigator.of(context).pop();
              return;
            }
            Navigator.of(context).pop();
            final ok = await _hub.downloads.download(track, _api.resolveAudio);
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

  ButtonStyle? _headerButtonStyle(bool edgeBanner) => edgeBanner
      ? IconButton.styleFrom(
          backgroundColor: Colors.black.withValues(alpha: 0.5),
          side: BorderSide(color: Colors.white.withValues(alpha: 0.16)),
          shape: const CircleBorder(),
        )
      : null;

  Widget _accountButton({bool edgeBanner = false}) => AnimatedBuilder(
    animation: _hub.auth,
    builder: (context, _) {
      final signedIn = _hub.auth.signedIn;
      return IconButton(
        tooltip: 'Music account',
        style: _headerButtonStyle(edgeBanner),
        onPressed: () => openMusicAccountSheet(context),
        icon: Icon(
          signedIn
              ? Icons.account_circle_rounded
              : Icons.account_circle_outlined,
          color: signedIn
              ? AppColors.accent
              : (edgeBanner ? Colors.white : AppColors.textSecondary),
        ),
      );
    },
  );

  Widget _moreButton({bool edgeBanner = false}) => PopupMenuButton<String>(
    tooltip: 'More',
    style: _headerButtonStyle(edgeBanner),
    iconColor: edgeBanner ? Colors.white : AppColors.textSecondary,
    onSelected: (v) {
      if (v == 'local') _pickLocalFiles();
      if (v == 'refresh') _loadHome();
      if (v == 'new') _newPlaylist();
      if (v == 'account') openMusicAccountSheet(context);
      if (v == 'spotify') {
        Navigator.of(context).push<void>(
          MaterialPageRoute<void>(builder: (_) => const SpotifyImportScreen()),
        );
      }
    },
    itemBuilder: (_) => const [
      PopupMenuItem(value: 'new', child: Text('New playlist')),
      PopupMenuItem(value: 'account', child: Text('Music account')),
      PopupMenuItem(value: 'spotify', child: Text('Import from Spotify')),
      PopupMenuItem(value: 'local', child: Text('Play files on this device')),
      PopupMenuItem(value: 'refresh', child: Text('Refresh')),
    ],
  );

  /// Same floating brand header as Anime / Movie / Manga Home: the 36 dp
  /// logo mark over an edge banner (wordmark over card/panels), actions in
  /// matching circular buttons on the right.
  Widget _embeddedHeader({required bool edgeBanner}) {
    final brand = edgeBanner
        ? Padding(
            padding: const EdgeInsets.all(6),
            child: Image.asset(
              'assets/icon/logo_mark.png',
              width: 36,
              height: 36,
              fit: BoxFit.contain,
            ),
          )
        : Padding(
            padding: const EdgeInsets.symmetric(vertical: 8),
            child: Image.asset(
              'assets/icon/wordmark.png',
              height: 22,
              fit: BoxFit.contain,
            ),
          );
    return SafeArea(
      bottom: false,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
        child: Row(
          children: [
            brand,
            const Spacer(),
            _accountButton(edgeBanner: edgeBanner),
            _roomButton(edgeBanner: edgeBanner),
            _moreButton(edgeBanner: edgeBanner),
          ],
        ),
      ),
    );
  }

  List<Widget> _contentSlivers({required MusicSearchResult? results}) {
    return [
      _searchField(),
      if (_room.inRoom) ...[const SizedBox(height: 12), _roomBanner()],
      if (_error != null) ...[
        const SizedBox(height: 14),
        Row(
          children: [
            Expanded(
              child: Text(
                _error!,
                style: AppText.caption.copyWith(color: AppColors.accent),
              ),
            ),
            TextButton(
              onPressed: _loading ? null : _loadHome,
              child: const Text('Retry'),
            ),
          ],
        ),
      ],
      const SizedBox(height: 14),
      _quickAccess(),
      AnimatedBuilder(
        animation: _store,
        builder: (context, _) {
          if (_store.speedDial.isEmpty) return const SizedBox.shrink();
          return Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const SizedBox(height: 18),
              _sectionLabel('Speed Dial'),
              const SizedBox(height: 8),
              SizedBox(
                height: 92,
                child: ListView.separated(
                  scrollDirection: Axis.horizontal,
                  itemCount: _store.speedDial.length,
                  separatorBuilder: (_, __) => const SizedBox(width: 12),
                  itemBuilder: (context, i) {
                    final t = _store.speedDial[i];
                    return GestureDetector(
                      onTap: () => _player.playQueue(_store.speedDial, startAt: i),
                      onLongPress: () => showMusicTrackActions(context, t),
                      child: SizedBox(
                        width: 76,
                        child: Column(
                          children: [
                            ClipRRect(
                              borderRadius: BorderRadius.circular(14),
                              child: MusicArtwork(url: t.thumbnail, size: 64),
                            ),
                            const SizedBox(height: 4),
                            Text(
                              t.title,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: AppText.caption,
                            ),
                          ],
                        ),
                      ),
                    );
                  },
                ),
              ),
            ],
          );
        },
      ),
      const SizedBox(height: 18),
      _moodChips(),
      if (_store.playlists.isNotEmpty) ...[
        const SizedBox(height: 20),
        _sectionLabel('Your playlists'),
        _playlistsRow(),
      ],
      const SizedBox(height: 18),
      if (_searching)
        const Padding(
          padding: EdgeInsets.symmetric(vertical: 40),
          child: Center(child: CircularProgressIndicator(strokeWidth: 2)),
        )
      else if (results != null)
        ..._searchResults(results)
      else if (_loading)
        const Padding(
          padding: EdgeInsets.symmetric(vertical: 40),
          child: Center(child: CircularProgressIndicator(strokeWidth: 2)),
        )
      else
        ..._homeSections(),
      const SizedBox(height: 18),
    ];
  }

  @override
  Widget build(BuildContext context) {
    final results = _results;
    final topInset = MediaQuery.paddingOf(context).top;
    final bottomPad = widget.embedded
        ? 28 + MediaQuery.paddingOf(context).bottom
        : 28.0;
    if (widget.embedded) {
      // Music on Home uses the exact HomeBannerHeader geometry and brand
      // header as Anime / Movie / Manga Home, then the music rows below.
      return ColoredBox(
        color: AppColors.bg,
        child: RefreshIndicator(
          color: AppColors.accent,
          onRefresh: _loadHome,
          child: ListView(
            padding: EdgeInsets.only(bottom: bottomPad),
            children: [
              HomeBannerHeader(
                bannerStyle: BannerStyle.current,
                hasHero: true,
                bannerBuilder: (bannerId) =>
                    _banner(hero: true, bannerId: bannerId),
                headerBuilder: (edgeBanner) =>
                    _embeddedHeader(edgeBanner: edgeBanner),
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 14, 16, 0),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: _contentSlivers(results: results),
                ),
              ),
            ],
          ),
        ),
      );
    }
    final body = RefreshIndicator(
      color: AppColors.accent,
      onRefresh: _loadHome,
      child: ListView(
        padding: EdgeInsets.fromLTRB(16, topInset > 0 ? 8 : 8, 16, bottomPad),
        children: [
          _banner(),
          const SizedBox(height: 18),
          ..._contentSlivers(results: results),
        ],
      ),
    );
    return Scaffold(
      backgroundColor: AppColors.bg,
      appBar: settingsAppBar(
        'Music',
        showBack: widget.showBack,
        actions: [_accountButton(), _roomButton(), _moreButton()],
      ),
      body: body,
    );
  }

  Widget _searchField() {
    return TextField(
      controller: _search,
      textInputAction: TextInputAction.search,
      onSubmitted: _runSearch,
      onChanged: (v) {
        if (v.trim().isEmpty) {
          setState(() {
            _activeMood = null;
            _results = null;
          });
        }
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
                  setState(() {
                    _activeMood = null;
                    _results = null;
                  });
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
          TextButton(onPressed: _openRoom, child: const Text('Open')),
        ],
      ),
    );
  }

  /// The music banner. On Home ([bannerId] from [BannerStyle]) it follows the
  /// same edge / card / panels shapes as the other Home modes; on the pushed
  /// Music page it keeps using [MusicBannerStyle]. The art is the first home
  /// shelf item / cover.
  Widget _banner({bool hero = false, String? bannerId}) {
    MusicCollection? featured;
    MusicTrack? firstTrack;
    for (final shelf in _home) {
      if (featured == null && shelf.collections.isNotEmpty) {
        featured = shelf.collections.first;
      }
      if (firstTrack == null && shelf.tracks.isNotEmpty) {
        firstTrack = shelf.tracks.first;
      }
      if (featured != null && firstTrack != null) break;
    }
    final art = firstTrack?.thumbnail ?? featured?.thumbnail ?? '';
    final subtitle = firstTrack == null
        ? 'Mixes, playlists and music for you'
        : '${firstTrack.title}${firstTrack.subtitle.isEmpty ? '' : ' • ${firstTrack.subtitle}'}';
    Widget buildFor(String id) => InkWell(
      onTap: _openPlayer,
      borderRadius: BorderRadius.circular(hero ? 0 : 18),
      child: switch (id) {
        MusicBannerStyle.cardId => Container(
          margin: hero
              ? const EdgeInsets.fromLTRB(16, 0, 16, 0)
              : const EdgeInsets.symmetric(horizontal: 12),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(18),
            border: Border.all(color: AppColors.hairline, width: 0.5),
          ),
          clipBehavior: Clip.antiAlias,
          child: _bannerBody(art, subtitle, hero: hero),
        ),
        MusicBannerStyle.panelsId => ClipRRect(
          borderRadius: BorderRadius.circular(hero ? 0 : 18),
          child: _bannerPanels(art, subtitle, hero: hero),
        ),
        _ => ClipRRect(
          borderRadius: BorderRadius.circular(hero ? 0 : 18),
          child: _bannerBody(art, subtitle, hero: hero),
        ),
      },
    );
    if (bannerId != null) return buildFor(bannerId);
    return ValueListenableBuilder<String>(
      valueListenable: MusicBannerStyle.current,
      builder: (context, id, _) => buildFor(id),
    );
  }

  Widget _bannerBody(String art, String subtitle, {bool hero = false}) {
    // Fixed height: this sits in a ListView, where StackFit.expand has no
    // bounded height and would throw during layout. On Home use the same
    // screen-relative hero height as Anime / Movie / Manga banners.
    return SizedBox(
      height: hero ? heroHeightFor(context) : 190,
      child: Stack(
        fit: StackFit.expand,
        children: [
          art.isEmpty
              ? Container(
                  color: AppColors.surface2,
                  child: const Icon(
                    Icons.music_note_rounded,
                    color: AppColors.textTertiary,
                    size: 56,
                  ),
                )
              : MusicArtwork(url: art, size: 400),
          Positioned.fill(
            child: DecoratedBox(
              decoration: BoxDecoration(
                gradient: LinearGradient(
                  begin: Alignment.topCenter,
                  end: Alignment.bottomCenter,
                  colors: [
                    if (hero) Colors.black.withValues(alpha: 0.45),
                    Colors.transparent,
                    AppColors.bg.withValues(alpha: 0.92),
                  ],
                  stops: hero ? const [0, 0.32, 1] : const [0.35, 1],
                ),
              ),
            ),
          ),
          Positioned(
            left: 16,
            right: 16,
            bottom: 14,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  'Music',
                  style: AppText.headline.copyWith(
                    color: Colors.white,
                    fontWeight: FontWeight.w800,
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  subtitle,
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
    );
  }

  Widget _bannerPanels(String art, String subtitle, {bool hero = false}) {
    final covers = <String>[];
    for (final shelf in _home) {
      for (final c in shelf.collections) {
        if (c.thumbnail.isNotEmpty) covers.add(c.thumbnail);
        if (covers.length >= 3) break;
      }
      if (covers.length >= 3) break;
    }
    if (art.isNotEmpty && covers.isEmpty) covers.add(art);
    return SizedBox(
      height: hero ? heroHeightFor(context) : 190,
      child: Row(
        children: [
          Expanded(
            flex: 2,
            child: covers.isEmpty
                ? Container(color: AppColors.surface2)
                : MusicArtwork(url: covers.first, size: 260),
          ),
          const SizedBox(width: 4),
          Expanded(
            child: Column(
              children: [
                Expanded(
                  child: covers.length > 1
                      ? MusicArtwork(url: covers[1], size: 140)
                      : Container(color: AppColors.surface2),
                ),
                const SizedBox(height: 4),
                Expanded(
                  child: covers.length > 2
                      ? MusicArtwork(url: covers[2], size: 140)
                      : Container(color: AppColors.surface2),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  /// Liked songs, History, New playlist — the Huni quick-access row.
  Widget _quickAccess() {
    Widget tile({
      required IconData icon,
      required String label,
      required String sub,
      required VoidCallback onTap,
    }) {
      return Expanded(
        child: InkWell(
          onTap: onTap,
          borderRadius: BorderRadius.circular(14),
          child: Container(
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(
              color: AppColors.surface,
              borderRadius: BorderRadius.circular(14),
              border: Border.all(color: AppColors.hairline, width: 0.5),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Icon(icon, color: AppColors.accent, size: 22),
                const SizedBox(height: 8),
                Text(
                  label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: AppText.caption.copyWith(
                    color: AppColors.textPrimary,
                    fontWeight: FontWeight.w700,
                  ),
                ),
                Text(
                  sub,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: AppText.caption.copyWith(
                    color: AppColors.textTertiary,
                  ),
                ),
              ],
            ),
          ),
        ),
      );
    }

    return Row(
      children: [
        tile(
          icon: Icons.favorite_rounded,
          label: 'Liked songs',
          sub: '${_store.liked.length} songs',
          onTap: _openLiked,
        ),
        const SizedBox(width: 10),
        tile(
          icon: Icons.history_rounded,
          label: 'Recent',
          sub: '${_store.history.length} played',
          onTap: _openHistoryPage,
        ),
        const SizedBox(width: 10),
        tile(
          icon: Icons.playlist_add_rounded,
          label: 'New playlist',
          sub: 'Make your own',
          onTap: _newPlaylist,
        ),
      ],
    );
  }

  Widget _moodChips() {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        _sectionLabel('Genres'),
        SizedBox(
          height: 38,
          child: ListView.separated(
            scrollDirection: Axis.horizontal,
            itemCount: _moods.length,
            separatorBuilder: (_, _) => const SizedBox(width: 8),
            itemBuilder: (_, i) {
              final (label, icon) = _moods[i];
              final active = _activeMood == label;
              return ChoiceChip(
                label: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(icon, size: 15),
                    const SizedBox(width: 6),
                    Text(label),
                  ],
                ),
                selected: active,
                onSelected: (_) => _pickMood(label),
                selectedColor: AppColors.accentSoft,
                labelStyle: AppText.caption.copyWith(
                  color: active ? AppColors.accent : AppColors.textPrimary,
                  fontWeight: FontWeight.w600,
                ),
                side: BorderSide(
                  color: active ? AppColors.accent : AppColors.hairline,
                  width: 0.5,
                ),
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(999),
                ),
              );
            },
          ),
        ),
      ],
    );
  }

  Widget _playlistsRow() {
    return SizedBox(
      height: 196,
      child: ListView.separated(
        scrollDirection: Axis.horizontal,
        itemCount: _store.playlists.length,
        separatorBuilder: (_, _) => const SizedBox(width: 12),
        itemBuilder: (_, i) {
          final p = _store.playlists[i];
          final art = p.tracks.isEmpty ? '' : p.tracks.first.thumbnail;
          return SizedBox(
            width: 148,
            child: InkWell(
              onTap: () => _openPlaylist(p),
              borderRadius: BorderRadius.circular(14),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  ClipRRect(
                    borderRadius: BorderRadius.circular(14),
                    child: AspectRatio(
                      aspectRatio: 1,
                      child: MusicArtwork(url: art, size: 148),
                    ),
                  ),
                  const SizedBox(height: 8),
                  Text(
                    p.name,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: AppText.body.copyWith(
                      color: AppColors.textPrimary,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                  Text(
                    '${p.tracks.length} songs',
                    maxLines: 1,
                    style: AppText.caption.copyWith(
                      color: AppColors.textTertiary,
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
      if (res.collections.isNotEmpty)
        ContentRow(
          title: 'Albums & playlists',
          itemCount: res.collections.length,
          itemWidth: 148,
          itemHeight: 196,
          onSeeAll: () => _openSeeAll(
            title: 'Albums & playlists',
            collections: res.collections,
          ),
          itemBuilder: (_, i) => _CollectionCard(
            collection: res.collections[i],
            onTap: () => _openCollection(res.collections[i]),
          ),
        ),
      if (res.tracks.isNotEmpty)
        ContentRow(
          title: 'Songs',
          itemCount: res.tracks.length,
          itemWidth: 148,
          itemHeight: 196,
          onSeeAll: () => _openSeeAll(title: 'Songs', tracks: res.tracks),
          itemBuilder: (_, i) => _TrackCard(
            track: res.tracks[i],
            playing: _currentKey == res.tracks[i].key && _player.playing,
            onTap: () => _playTrack(res.tracks[i], queue: res.tracks, index: i),
            onLongPress: () => _showTrackActions(res.tracks[i]),
          ),
        ),
    ];
  }

  String? get _currentKey => _player.current?.key;

  void _openSeeAll({
    required String title,
    List<MusicTrack> tracks = const [],
    List<MusicCollection> collections = const [],
  }) {
    Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => MusicSeeAllScreen(
          title: title,
          tracks: tracks,
          collections: collections,
          store: _store,
          onPlayTrack: (track, queue, index) =>
              _playTrack(track, queue: queue, index: index),
          onLongPressTrack: _showTrackActions,
          onOpenCollection: _openCollection,
          currentId: () => _currentKey,
          isPlaying: () => _player.playing,
        ),
      ),
    );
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
    // "Music for you" first (history Quick Picks when there is history),
    // then every shelf YouTube Music sent, mixes/trending included.
    // Rows are Novel-style cards (ContentRow + square cards), not lists.
    if (_store.history.isNotEmpty) {
      final picks = _store.history.take(8).toList();
      out.add(
        ContentRow(
          title: 'Recently played',
          itemCount: picks.length,
          itemWidth: 148,
          itemHeight: 196,
          onSeeAll: () => _openSeeAll(title: 'Recently played', tracks: picks),
          itemBuilder: (_, i) => _TrackCard(
            track: picks[i],
            playing: _currentKey == picks[i].key && _player.playing,
            onTap: () => _playTrack(picks[i], queue: picks, index: i),
            onLongPress: () => _showTrackActions(picks[i]),
          ),
        ),
      );
    }
    for (final shelf in _home) {
      final title = shelf.title.trim().isEmpty
          ? 'Listeners also liked'
          : shelf.title;
      // A shelf can hold both kinds; show collections first, then tracks.
      if (shelf.collections.isNotEmpty) {
        final cols = shelf.collections;
        out.add(
          ContentRow(
            title: title,
            itemCount: cols.length,
            itemWidth: 148,
            itemHeight: 196,
            onSeeAll: cols.length > 6
                ? () => _openSeeAll(title: title, collections: cols)
                : null,
            itemBuilder: (_, i) => _CollectionCard(
              collection: cols[i],
              onTap: () => _openCollection(cols[i]),
            ),
          ),
        );
      }
      if (shelf.tracks.isNotEmpty) {
        final tracks = shelf.tracks;
        out.add(
          ContentRow(
            title: shelf.collections.isNotEmpty ? '$title — Songs' : title,
            itemCount: tracks.length,
            itemWidth: 148,
            itemHeight: 196,
            onSeeAll: tracks.length > 6
                ? () => _openSeeAll(title: title, tracks: tracks)
                : null,
            itemBuilder: (_, i) => _TrackCard(
              track: tracks[i],
              playing: _currentKey == tracks[i].key && _player.playing,
              onTap: () => _playTrack(tracks[i], queue: tracks, index: i),
              onLongPress: () => _showTrackActions(tracks[i]),
            ),
          ),
        );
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

/// Square track card (Novel-style row cell). Tap plays the shelf queue;
/// long-press opens the track actions sheet. Square art is not cropped.
class _TrackCard extends StatelessWidget {
  const _TrackCard({
    required this.track,
    required this.playing,
    required this.onTap,
    this.onLongPress,
  });

  final MusicTrack track;
  final bool playing;
  final VoidCallback onTap;
  final VoidCallback? onLongPress;

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      width: 148,
      child: InkWell(
        onTap: onTap,
        onLongPress: onLongPress,
        borderRadius: BorderRadius.circular(14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            ClipRRect(
              borderRadius: BorderRadius.circular(14),
              child: AspectRatio(
                aspectRatio: 1,
                child: Stack(
                  fit: StackFit.expand,
                  children: [
                    MusicArtwork(url: track.thumbnail, size: 148),
                    if (playing)
                      Container(
                        color: Colors.black38,
                        child: const Icon(
                          Icons.equalizer_rounded,
                          color: Colors.white,
                          size: 28,
                        ),
                      ),
                  ],
                ),
              ),
            ),
            const SizedBox(height: 8),
            Text(
              track.title,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: AppText.body.copyWith(
                color: playing ? AppColors.accent : AppColors.textPrimary,
                fontWeight: FontWeight.w600,
              ),
            ),
            Text(
              track.artist.isNotEmpty ? track.artist : track.album,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: AppText.caption.copyWith(color: AppColors.textTertiary),
            ),
          ],
        ),
      ),
    );
  }
}

/// See-All grid for a Music row: square cards in 3 columns.
class MusicSeeAllScreen extends StatelessWidget {
  const MusicSeeAllScreen({
    super.key,
    required this.title,
    required this.tracks,
    required this.collections,
    required this.store,
    required this.onPlayTrack,
    required this.onLongPressTrack,
    required this.onOpenCollection,
    required this.currentId,
    required this.isPlaying,
  });

  final String title;
  final List<MusicTrack> tracks;
  final List<MusicCollection> collections;
  final MusicStore store;
  final void Function(MusicTrack track, List<MusicTrack> queue, int index)
  onPlayTrack;
  final void Function(MusicTrack track) onLongPressTrack;
  final void Function(MusicCollection collection) onOpenCollection;
  final String? Function() currentId;
  final bool Function() isPlaying;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: AppColors.bg,
      appBar: settingsAppBar(title, showBack: true),
      body: GridView.builder(
        padding: const EdgeInsets.fromLTRB(16, 12, 16, 28),
        gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
          crossAxisCount: 3,
          mainAxisSpacing: 14,
          crossAxisSpacing: 12,
          childAspectRatio: 0.78,
        ),
        itemCount: collections.length + tracks.length,
        itemBuilder: (_, i) {
          if (i < collections.length) {
            return _CollectionCard(
              collection: collections[i],
              onTap: () => onOpenCollection(collections[i]),
            );
          }
          final ti = i - collections.length;
          return _TrackCard(
            track: tracks[ti],
            playing: currentId() == tracks[ti].key && isPlaying(),
            onTap: () => onPlayTrack(tracks[ti], tracks, ti),
            onLongPress: () => onLongPressTrack(tracks[ti]),
          );
        },
      ),
    );
  }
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
                child: MusicArtwork(url: collection.thumbnail, size: 148),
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
                style: AppText.caption.copyWith(color: AppColors.textTertiary),
              ),
          ],
        ),
      ),
    );
  }
}

/// One song row with like + long-press actions.
class _TrackTile extends StatelessWidget {
  const _TrackTile({
    required this.track,
    required this.store,
    required this.onTap,
    this.onLongPress,
    this.playing = false,
    this.trailing,
  });

  final MusicTrack track;
  final MusicStore store;
  final VoidCallback onTap;
  final VoidCallback? onLongPress;
  final bool playing;
  final Widget? trailing;

  @override
  Widget build(BuildContext context) {
    return InkWell(
      onTap: onTap,
      onLongPress: onLongPress,
      borderRadius: BorderRadius.circular(12),
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 7),
        child: Row(
          children: [
            ClipRRect(
              borderRadius: BorderRadius.circular(10),
              child: MusicArtwork(url: track.thumbnail, size: 52),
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
                  if (track.artist.isNotEmpty || track.album.isNotEmpty)
                    Wrap(
                      crossAxisAlignment: WrapCrossAlignment.center,
                      children: [
                        if (track.artist.isNotEmpty)
                          _metaLink(
                            track.artist,
                            () => openArtistForTrack(context, track),
                          ),
                        if (track.artist.isNotEmpty && track.album.isNotEmpty)
                          Text(
                            ' • ',
                            style: AppText.caption.copyWith(
                              color: AppColors.textTertiary,
                            ),
                          ),
                        if (track.album.isNotEmpty)
                          _metaLink(
                            track.album,
                            () => openAlbumForTrack(context, track),
                          ),
                      ],
                    )
                  else if (track.subtitle.isNotEmpty)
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
            const SizedBox(width: 4),
            AnimatedBuilder(
              animation: store,
              builder: (_, _) {
                final liked = store.isLiked(track);
                return IconButton(
                  tooltip: liked ? 'Unlike' : 'Like',
                  onPressed: () => store.toggleLiked(track),
                  icon: Icon(
                    liked ? Icons.favorite_rounded : Icons.favorite_border,
                    size: 20,
                    color: liked ? AppColors.accent : AppColors.textTertiary,
                  ),
                );
              },
            ),
            if (trailing != null) trailing!,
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

/// Liked songs / History / one of your playlists: a plain track list page
/// over the shared player, with remove-from-playlist when it is one.
class MusicTrackListScreen extends StatefulWidget {
  const MusicTrackListScreen({
    super.key,
    required this.title,
    required this.tracks,
    required this.store,
    required this.player,
    this.playlistId,
  });

  final String title;
  final List<MusicTrack> tracks;
  final MusicStore store;
  final MusicPlayerController player;
  final String? playlistId;

  @override
  State<MusicTrackListScreen> createState() => _MusicTrackListScreenState();
}

class _MusicTrackListScreenState extends State<MusicTrackListScreen> {
  @override
  void initState() {
    super.initState();
    widget.store.addListener(_refresh);
    widget.player.addListener(_refresh);
  }

  void _refresh() {
    if (mounted) setState(() {});
  }

  @override
  void dispose() {
    widget.store.removeListener(_refresh);
    widget.player.removeListener(_refresh);
    super.dispose();
  }

  void _playAt(int i) {
    unawaited(widget.player.playQueue(widget.tracks, startAt: i));
  }

  Future<void> _actions(BuildContext context, MusicTrack track) async {
    await showMusicTrackActions(context, track);
  }

  @override
  Widget build(BuildContext context) {
    final tracks = widget.tracks;
    return Scaffold(
      backgroundColor: AppColors.bg,
      appBar: settingsAppBar(widget.title),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(16, 8, 16, 28),
        children: [
          if (tracks.isNotEmpty)
            Padding(
              padding: const EdgeInsets.only(bottom: 12),
              child: FilledButton.icon(
                onPressed: () => _playAt(0),
                style: FilledButton.styleFrom(
                  backgroundColor: AppColors.accent,
                  foregroundColor: Colors.white,
                ),
                icon: const Icon(Icons.play_arrow_rounded),
                label: const Text('Play all'),
              ),
            ),
          if (tracks.isEmpty)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 24),
              child: Text(
                'No songs here yet.',
                style: AppText.body.copyWith(color: AppColors.textSecondary),
              ),
            )
          else
            for (var i = 0; i < tracks.length; i++)
              _TrackTile(
                track: tracks[i],
                store: widget.store,
                playing:
                    widget.player.current?.key == tracks[i].key &&
                    widget.player.playing,
                onTap: () => _playAt(i),
                onLongPress: () => _actions(context, tracks[i]),
                trailing: widget.playlistId != null
                    ? IconButton(
                        tooltip: 'Remove',
                        icon: const Icon(Icons.close_rounded, size: 20),
                        onPressed: () => widget.store.removeFromPlaylist(
                          widget.playlistId!,
                          tracks[i],
                        ),
                      )
                    : null,
              ),
        ],
      ),
    );
  }
}

/// Pick a playlist (or make a new one) to add [track] to.
class MusicAsyncTrackListScreen extends StatefulWidget {
  const MusicAsyncTrackListScreen({
    super.key,
    required this.title,
    required this.loader,
    this.subtitle = '',
    this.thumbnail = '',
  });

  final String title;
  final Future<List<MusicTrack>> Function() loader;
  final String subtitle;
  final String thumbnail;

  @override
  State<MusicAsyncTrackListScreen> createState() =>
      _MusicAsyncTrackListScreenState();
}

class _MusicAsyncTrackListScreenState extends State<MusicAsyncTrackListScreen> {
  List<MusicTrack> _tracks = const [];
  bool _loading = true;
  String? _error;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final tracks = await widget.loader();
      if (!mounted) return;
      setState(() {
        _tracks = tracks;
        _loading = false;
      });
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _loading = false;
        _error = 'Could not load songs. Check your connection.';
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final player = MusicHub.instance.player;
    final store = MusicHub.instance.store;
    return Scaffold(
      backgroundColor: AppColors.bg,
      appBar: settingsAppBar(widget.title, showBack: true),
      body: _loading
          ? const Center(child: CircularProgressIndicator(strokeWidth: 2))
          : _error != null
          ? Center(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    _error!,
                    style: AppText.body.copyWith(
                      color: AppColors.textSecondary,
                    ),
                  ),
                  const SizedBox(height: 10),
                  FilledButton(onPressed: _load, child: const Text('Retry')),
                ],
              ),
            )
          : ListView(
              padding: const EdgeInsets.fromLTRB(16, 8, 16, 28),
              children: [
                if (widget.thumbnail.isNotEmpty || widget.subtitle.isNotEmpty) ...[
                  Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      if (widget.thumbnail.isNotEmpty)
                        ClipRRect(
                          borderRadius: BorderRadius.circular(14),
                          child: MusicArtwork(
                            url: widget.thumbnail,
                            size: 96,
                          ),
                        ),
                      if (widget.thumbnail.isNotEmpty)
                        const SizedBox(width: 14),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(widget.title, style: AppText.title),
                            if (widget.subtitle.isNotEmpty) ...[
                              const SizedBox(height: 4),
                              Text(
                                widget.subtitle,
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
                  const SizedBox(height: 14),
                  if (_tracks.isNotEmpty)
                    FilledButton.icon(
                      onPressed: () => player.playQueue(_tracks),
                      style: FilledButton.styleFrom(
                        backgroundColor: AppColors.accent,
                        foregroundColor: Colors.white,
                      ),
                      icon: const Icon(Icons.play_arrow_rounded),
                      label: const Text('Play all'),
                    ),
                  const SizedBox(height: 14),
                ],
                if (_tracks.isEmpty)
                  Padding(
                    padding: const EdgeInsets.symmetric(vertical: 24),
                    child: Text(
                      'No songs here yet.',
                      style: AppText.body.copyWith(
                        color: AppColors.textSecondary,
                      ),
                    ),
                  )
                else
                  for (var i = 0; i < _tracks.length; i++)
                    _TrackTile(
                      track: _tracks[i],
                      store: store,
                      playing:
                          player.current?.key == _tracks[i].key &&
                          player.playing,
                      onTap: () => player.playQueue(_tracks, startAt: i),
                      onLongPress: () =>
                          showMusicTrackActions(context, _tracks[i]),
                    ),
              ],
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
  bool _error = false;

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
    if (mounted) {
      setState(() {
        _loading = true;
        _error = false;
      });
    }
    try {
      final res = await widget.api.browse(widget.collection.browseId);
      if (!mounted) return;
      setState(() {
        _result = res;
        _loading = false;
      });
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _loading = false;
        _error = true;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final res = _result;
    final tracks = res?.tracks ?? const <MusicTrack>[];
    return Scaffold(
      backgroundColor: AppColors.bg,
      appBar: settingsAppBar(widget.collection.title),
      body: _loading
          ? const Center(child: CircularProgressIndicator(strokeWidth: 2))
          : _error && tracks.isEmpty
          ? Center(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    'Could not load this playlist. Check your connection.',
                    style: AppText.body.copyWith(
                      color: AppColors.textSecondary,
                    ),
                  ),
                  const SizedBox(height: 10),
                  FilledButton(onPressed: _load, child: const Text('Retry')),
                ],
              ),
            )
          : ListView(
              padding: const EdgeInsets.fromLTRB(16, 8, 16, 28),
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
                    store: MusicHub.instance.store,
                    playing:
                        widget.player.current?.key == tracks[i].key &&
                        widget.player.playing,
                    onTap: () => widget.player.playQueue(tracks, startAt: i),
                    onLongPress: () => _trackActions(context, tracks[i]),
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

  void _trackActions(BuildContext context, MusicTrack track) {
    unawaited(showMusicTrackActions(context, track));
  }

  void _deletedUnusedPlaceholder() {}

}

/// Music banner + top mixes row shown on Home while the Music dock tab is
/// active. The banner shape follows [MusicBannerStyle]; tap opens the
/// Music tab.
class MusicHomeBanner extends StatefulWidget {
  const MusicHomeBanner({super.key});

  @override
  State<MusicHomeBanner> createState() => _MusicHomeBannerState();
}

class _MusicHomeBannerState extends State<MusicHomeBanner> {
  List<MusicShelf> _home = const [];

  @override
  void initState() {
    super.initState();
    MusicHub.instance.ensureStarted();
    unawaited(_load());
  }

  Future<void> _load() async {
    try {
      final shelves = await MusicHub.instance.api.home();
      if (!mounted) return;
      setState(() {
        _home = shelves;
      });
    } catch (_) {
      if (mounted) setState(() {});
    }
  }

  @override
  Widget build(BuildContext context) {
    MusicCollection? featured;
    MusicTrack? firstTrack;
    for (final shelf in _home) {
      if (featured == null && shelf.collections.isNotEmpty) {
        featured = shelf.collections.first;
      }
      if (firstTrack == null && shelf.tracks.isNotEmpty) {
        firstTrack = shelf.tracks.first;
      }
      if (featured != null && firstTrack != null) break;
    }
    final art = firstTrack?.thumbnail ?? featured?.thumbnail ?? '';
    final title = featured?.title ?? 'Music for you';
    final subtitle = firstTrack == null
        ? 'Mixes, playlists and trending'
        : '${firstTrack.title}${firstTrack.subtitle.isEmpty ? '' : ' • ${firstTrack.subtitle}'}';
    return ValueListenableBuilder<String>(
      valueListenable: MusicBannerStyle.current,
      builder: (context, id, _) => InkWell(
        onTap: () {
          // Nothing switches tabs from Home directly; the Music tab is one
          // tap away in the dock — this banner drops the user into the
          // player/full Music home instead.
          if (MusicHub.instance.player.current != null) {
            openMusicPlayer(context);
          } else {
            Navigator.of(context).push(
              MaterialPageRoute<void>(
                builder: (_) => const MusicScreen(showBack: true),
              ),
            );
          }
        },
        borderRadius: BorderRadius.circular(18),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 18),
          child: ClipRRect(
            borderRadius: BorderRadius.circular(18),
            child: SizedBox(
              height: 190,
              child: id == MusicBannerStyle.cardId
                  ? Container(
                      margin: const EdgeInsets.symmetric(horizontal: 12),
                      decoration: BoxDecoration(
                        borderRadius: BorderRadius.circular(18),
                        border: Border.all(
                          color: AppColors.hairline,
                          width: 0.5,
                        ),
                      ),
                      clipBehavior: Clip.antiAlias,
                      child: _body(art, title, subtitle, id),
                    )
                  : _body(art, title, subtitle, id),
            ),
          ),
        ),
      ),
    );
  }

  Widget _body(String art, String title, String subtitle, String id) {
    if (id == MusicBannerStyle.panelsId) {
      final covers = <String>[];
      for (final shelf in _home) {
        for (final c in shelf.collections) {
          if (c.thumbnail.isNotEmpty) covers.add(c.thumbnail);
          if (covers.length >= 3) break;
        }
        if (covers.length >= 3) break;
      }
      if (art.isNotEmpty && covers.isEmpty) covers.add(art);
      return Row(
        children: [
          Expanded(
            flex: 2,
            child: covers.isEmpty
                ? Container(color: AppColors.surface2)
                : MusicArtwork(url: covers.first, size: 260),
          ),
          const SizedBox(width: 4),
          Expanded(
            child: Column(
              children: [
                Expanded(
                  child: covers.length > 1
                      ? MusicArtwork(url: covers[1], size: 140)
                      : Container(color: AppColors.surface2),
                ),
                const SizedBox(height: 4),
                Expanded(
                  child: covers.length > 2
                      ? MusicArtwork(url: covers[2], size: 140)
                      : Container(color: AppColors.surface2),
                ),
              ],
            ),
          ),
        ],
      );
    }
    return Stack(
      fit: StackFit.expand,
      children: [
        art.isEmpty
            ? Container(
                color: AppColors.surface2,
                child: const Icon(
                  Icons.music_note_rounded,
                  color: AppColors.textTertiary,
                  size: 56,
                ),
              )
            : MusicArtwork(url: art, size: 400),
        Positioned.fill(
          child: DecoratedBox(
            decoration: BoxDecoration(
              gradient: LinearGradient(
                begin: Alignment.topCenter,
                end: Alignment.bottomCenter,
                colors: [
                  Colors.transparent,
                  AppColors.bg.withValues(alpha: 0.92),
                ],
                stops: const [0.35, 1],
              ),
            ),
          ),
        ),
        Positioned(
          left: 16,
          right: 16,
          bottom: 14,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                title,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: AppText.headline.copyWith(
                  color: Colors.white,
                  fontWeight: FontWeight.w800,
                ),
              ),
              const SizedBox(height: 2),
              Text(
                subtitle,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: AppText.caption.copyWith(color: AppColors.textSecondary),
              ),
            ],
          ),
        ),
      ],
    );
  }
}

/// Shows the full song context menu (all 13 actions) for [track].
Widget _metaLink(String text, VoidCallback onTap) => InkWell(
  onTap: onTap,
  borderRadius: BorderRadius.circular(4),
  child: Padding(
    padding: const EdgeInsets.symmetric(vertical: 1),
    child: Text(
      text,
      maxLines: 1,
      overflow: TextOverflow.ellipsis,
      style: AppText.caption.copyWith(
        color: AppColors.textSecondary,
        decoration: TextDecoration.underline,
        decorationColor: AppColors.textTertiary,
      ),
    ),
  ),
);
