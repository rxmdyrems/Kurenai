import 'ytmusic_api.dart';
import 'music_player.dart';
import 'music_room.dart';
import 'music_store.dart';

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
  late final MusicPlayerController player = MusicPlayerController(api);
  late final MusicRoomController room = MusicRoomController(player);
  late final MusicStore store = MusicStore();

  bool _started = false;

  /// Starts the store load and history recording. Idempotent.
  void ensureStarted() {
    if (_started) return;
    _started = true;
    store.ensureLoaded();
    player.onTrackStarted = (t) => store.recordHistory(t);
  }
}
