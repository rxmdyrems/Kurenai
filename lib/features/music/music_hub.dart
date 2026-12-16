import 'dart:async';

import 'music_auth.dart';
import 'music_downloads.dart';
import 'music_player.dart';
import 'music_room.dart';
import 'music_service.dart';
import 'music_store.dart';
import 'spotify_import.dart';
import 'ytmusic_api.dart';

/// The app-wide music state: ONE api, ONE player, ONE room, ONE store.
///
/// Created lazily by [MusicHub.instance] and shared by the Music tab, the
/// floating mini-player (in the root shell), the full player, and the
/// collection pages. Before this, [MusicScreen] owned its player and
/// disposed it with the tab, so playback died on a tab switch and no
/// floating bar outside Music could control it.
class MusicHub {
  MusicHub._();

  static final MusicHub instance = MusicHub._();

  late final YtMusicApi api = YtMusicApi();
  late final MusicStore store = MusicStore();
  late final DownloadCache downloads = DownloadCache();
  late final PlayerCache streamCache = PlayerCache();
  late final MusicPlayerController player = MusicPlayerController(
    api,
    downloads: downloads,
    streamCache: streamCache,
  );
  late final MusicRoomController room = MusicRoomController(player);
  late final MusicAuthService auth = MusicAuthService(api: api, store: store);
  late final SpotifyImportService spotify = SpotifyImportService(
    api: api,
    store: store,
  );

  bool _started = false;

  /// Starts the store load, queue restore, history recording and the
  /// foreground playback service. Idempotent.
  void ensureStarted() {
    if (_started) return;
    _started = true;
    store.ensureLoaded();
    player.onTrackStarted = (t) => store.recordHistory(t);
    unawaited(player.restore());
    unawaited(auth.ensureLoaded());
    unawaited(MusicPlaybackService.instance.attach(player));
  }
}
