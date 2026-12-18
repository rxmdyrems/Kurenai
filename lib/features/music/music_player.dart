import 'dart:async';
import 'dart:convert';
import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:hive/hive.dart';

import '../player/engine/z_player.dart';
import '../player/engine/exo_audio_player.dart';
import 'music_downloads.dart';
import 'music_prefs.dart';
import 'queue.dart';
import 'ytmusic_api.dart';

/// Distinct playback states shared by the mini-player and the full player.
/// [dismissed] means the mini-player bar was closed on purpose; audio may
/// still be playing and the bar stays hidden until a new playback action.
enum MusicPlaybackState {
  idle,
  loading,
  playing,
  paused,
  failed,
  stopped,
  dismissed,
}

/// Owns the one music player: the queue, the current track and the transport.
///
/// Playback uses the app's own audio-only engine (the same mpv core the video
/// player uses, with the video output switched off). The queue is one of
/// [EmptyQueue], [ListQueue] or [YouTubeQueue]; every queue command goes
/// through this controller. Queue, index and position are saved to Hive so
/// they survive an app restart.
class MusicPlayerController extends ChangeNotifier {
  MusicPlayerController(
    this._api, {
    DownloadCache? downloads,
    PlayerCache? streamCache,
  }) : downloads = downloads ?? DownloadCache(),
       _streamCache = streamCache ?? PlayerCache();

  final YtMusicApi _api;
  final DownloadCache downloads;
  final PlayerCache _streamCache;
  late final ExoAudioPlayer _exo = ExoAudioPlayer();
  ZPlayer get _player => _exo;
  final List<StreamSubscription<dynamic>> _subs = [];

  /// Separate resolver for background next-track preload, so preload work
  /// never touches the active resolver's headers/error fields.
  late final YtMusicApi _preloadApi = YtMusicApi();
  int _queueGeneration = 0;
  String _preloadKey = '';
  int _openWallMs = 0;
  String _firstPosKey = '';
  int _timingQueue = 0;

  static const String boxName = 'music_player_state';
  static const String _stateKey = 'state_v1';

  MusicQueue _queue = const EmptyQueue();
  int index = -1;
  bool playing = false;
  bool loading = false;
  Duration position = Duration.zero;
  Duration duration = Duration.zero;
  String? error;
  MusicPlaybackState playbackState = MusicPlaybackState.idle;

  /// True while the radio is fetching the next page from InnerTube.
  bool extendingRadio = false;

  /// True when the user closed the mini-player. Audio keeps playing; the next
  /// track or explicit play resets it so the bar can come back.
  bool miniPlayerDismissed = false;

  void dismissMiniPlayer() {
    // Hides the bar only. Audio keeps playing; the state stays dismissed
    // until the user starts a new track or asks to play again.
    miniPlayerDismissed = true;
    if (playbackState == MusicPlaybackState.playing ||
        playbackState == MusicPlaybackState.paused ||
        playbackState == MusicPlaybackState.loading) {
      playbackState = MusicPlaybackState.dismissed;
    }
    notifyListeners();
  }

  /// Set by the listen-together room: called on every user-driven transport
  /// action so the host can broadcast it. Remote-applied changes do not fire.
  void Function()? onUserAction;

  /// Set by the app-wide hub: called when a track starts, so history and
  /// "recently played" stay in step no matter which screen started it.
  void Function(MusicTrack track)? onTrackStarted;

  /// Shuffle on/off. When on, next() picks a random other track.
  bool shuffle = false;

  /// Repeat modes: 0 off, 1 all, 2 one.
  int repeatMode = 0;

  /// Sleep timer deadline; when set, playback pauses when it passes.
  DateTime? sleepUntil;

  Timer? _sleepTimer;
  Timer? _persistTimer;

  bool _applyingRemote = false;
  bool _disposed = false;
  bool _engineStarted = false;
  bool _retryingStream = false;
  String _openedKey = '';
  int _openGen = 0;
  int _errorSeq = 0;
  bool _restored = false;
  final Map<String, int> _retryCounts = {};
  static const int _maxAutoRetries = 1;

  List<MusicTrack> get queue => _queue.items;

  MusicQueue get currentQueue => _queue;

  bool get isRadio => _queue is YouTubeQueue;

  MusicTrack? get radioSeed {
    final q = _queue;
    return q is YouTubeQueue ? q.seed : null;
  }

  MusicTrack? get current =>
      index >= 0 && index < queue.length ? queue[index] : null;

  bool get hasTrack => current != null;

  bool get canNext => index + 1 < queue.length || isRadio;

  void _init() {
    if (_subs.isNotEmpty) return;
    _subs
      ..add(
        _player.stream.playing.listen((v) {
          if (_disposed) return;
          playing = v;
          if (!miniPlayerDismissed &&
              playbackState != MusicPlaybackState.failed &&
              playbackState != MusicPlaybackState.stopped) {
            if (v) {
              playbackState = MusicPlaybackState.playing;
            } else if (playbackState == MusicPlaybackState.playing) {
              playbackState = MusicPlaybackState.paused;
            }
          }
          notifyListeners();
        }),
      )
      ..add(
        _player.stream.position.listen((v) {
          if (_disposed) return;
          position = v;
          if (playing &&
              v > Duration.zero &&
              _openedKey.isNotEmpty &&
              _firstPosKey != _openedKey &&
              _openWallMs > 0) {
            _firstPosKey = _openedKey;
            debugPrint(
              '[music-timing] first_position posMs=${v.inMilliseconds} '
              'ms=${DateTime.now().millisecondsSinceEpoch - _openWallMs} '
              'q=$_timingQueue',
            );
          }
          notifyListeners();
        }),
      )
      ..add(
        _player.stream.duration.listen((v) {
          if (_disposed) return;
          duration = v;
          notifyListeners();
        }),
      )
      ..add(
        _player.stream.completed.listen((done) {
          if (!done || _disposed) return;
          unawaited(next(auto: true));
        }),
      )
      ..add(
        _player.stream.error.listen((message) {
          if (_disposed || message.isEmpty) return;
          _errorSeq++;
          error = message;
          loading = false;
          playing = false;
          playbackState = MusicPlaybackState.failed;
          // The engine is no longer on this track. Clearing the opened key
          // makes the next Play resolve a fresh stream URL instead of calling
          // play() on the failed one.
          _openedKey = '';
          notifyListeners();
          final track = current;
          if (track != null &&
              !track.isLocal &&
              !_retryingStream &&
              _isRetryableStreamError(message) &&
              (_retryCounts[track.key] ?? 0) < _maxAutoRetries) {
            _retryCounts[track.key] = (_retryCounts[track.key] ?? 0) + 1;
            unawaited(_retryWithFreshStream(track.key));
          }
        }),
      );
  }

  /// Restore the saved queue, track, position, shuffle and repeat from Hive.
  /// Playback stays paused until the user presses play.
  Future<void> restore() async {
    if (_restored) return;
    _restored = true;
    try {
      await downloads.ensureLoaded();
      if (!Hive.isBoxOpen(boxName)) await Hive.openBox<dynamic>(boxName);
      final raw = Hive.box<dynamic>(boxName).get(_stateKey);
      if (raw is! String || raw.isEmpty) return;
      final m = jsonDecode(raw) as Map<String, dynamic>;
      final tracks = [
        for (final t in (m['tracks'] as List? ?? const []))
          if (t is Map) MusicTrack.fromMap(t),
      ];
      if (tracks.isEmpty) return;
      final kind = '${m['queueKind'] ?? 'list'}';
      if (kind == 'youtube') {
        final seedMap = m['seed'];
        _queue = YouTubeQueue(
          seed: seedMap is Map ? MusicTrack.fromMap(seedMap) : tracks.first,
          items: List<MusicTrack>.of(tracks),
          playlistId: m['playlistId'] as String?,
        );
      } else {
        _queue = ListQueue(List<MusicTrack>.of(tracks));
      }
      index = ((m['index'] as num?)?.toInt() ?? 0).clamp(0, tracks.length - 1);
      shuffle = m['shuffle'] == true;
      repeatMode = ((m['repeatMode'] as num?)?.toInt() ?? 0).clamp(0, 2);
      position = Duration(
        milliseconds: (m['positionMs'] as num?)?.toInt() ?? 0,
      );
      final t = current;
      if (t != null && duration == Duration.zero) duration = t.duration;
      notifyListeners();
    } catch (_) {
      // Corrupt state: start empty.
    }
  }

  void _schedulePersist() {
    _persistTimer ??= Timer(const Duration(milliseconds: 1500), () {
      _persistTimer = null;
      unawaited(_saveState());
    });
  }

  Future<void> _saveState() async {
    try {
      if (!Hive.isBoxOpen(boxName)) await Hive.openBox<dynamic>(boxName);
      final q = _queue;
      await Hive.box<dynamic>(boxName).put(
        _stateKey,
        jsonEncode({
          'queueKind': q.kind,
          'tracks': [for (final t in q.items) t.toMap()],
          'seed': q is YouTubeQueue ? q.seed.toMap() : null,
          'playlistId': q is YouTubeQueue ? q.playlistId : null,
          'index': index,
          'positionMs': position.inMilliseconds,
          'shuffle': shuffle,
          'repeatMode': repeatMode,
        }),
      );
    } catch (_) {
      /* best-effort */
    }
  }

  @override
  void notifyListeners() {
    super.notifyListeners();
    if (_restored && !_disposed) _schedulePersist();
  }

  /// Replace the queue with [tracks] and start at [startAt].
  Future<void> playQueue(List<MusicTrack> tracks, {int startAt = 0}) async {
    if (tracks.isEmpty) return;
    _queueGeneration++;
    _preloadKey = '';
    _queue = ListQueue(List<MusicTrack>.of(tracks));
    index = startAt.clamp(0, queue.length - 1);
    _retryCounts.remove(current?.key);
    await _openCurrent();
    _userAction();
  }

  /// Play one track on its own (search result tap).
  Future<void> playTrack(MusicTrack track) => playQueue([track], startAt: 0);

  /// Start a YouTube Music radio from [seed]. The seed plays at once; the
  /// rest of the mix is fetched from InnerTube and appended.
  Future<void> startRadio(MusicTrack seed, {List<MusicTrack>? initial}) async {
    final items = <MusicTrack>[];
    final seen = <String>{};
    for (final t in [seed, ...?initial]) {
      if (seen.add(t.key)) items.add(t);
    }
    _queueGeneration++;
    _preloadKey = '';
    _queue = YouTubeQueue(seed: seed, items: items);
    index = 0;
    await _openCurrent();
    _userAction();
    unawaited(_extendRadio());
  }

  /// Turn the current song into a radio queue (adds the mix after it).
  Future<void> startRadioFromCurrent() async {
    final t = current;
    if (t == null) return;
    final rest = queue.sublist(index + 1);
    await startRadio(t, initial: rest);
  }

  Future<void> _extendRadio() async {
    final q = _queue;
    if (q is! YouTubeQueue || extendingRadio) return;
    extendingRadio = true;
    notifyListeners();
    try {
      final page = await _api.radioTracks(
        q.seed.videoId,
        playlistId: q.playlistId,
      );
      final seen = {for (final t in q.items) t.key};
      var added = 0;
      for (final t in page.tracks) {
        if (seen.add(t.key)) {
          q.items.add(t);
          added++;
        }
      }
      if (q.playlistId == null && page.playlistId != null) {
        _queue = YouTubeQueue(
          seed: q.seed,
          items: q.items,
          playlistId: page.playlistId,
        );
      }
      if (added > 0) notifyListeners();
    } catch (_) {
      // Radio is best-effort; the current queue keeps playing.
    } finally {
      extendingRadio = false;
      notifyListeners();
    }
  }

  /// Append to the queue without interrupting playback.
  void enqueue(List<MusicTrack> tracks, {bool playNext = false}) {
    if (tracks.isEmpty) return;
    _queueGeneration++;
    _preloadKey = '';
    if (_queue is EmptyQueue) {
      _queue = ListQueue(<MusicTrack>[]);
    }
    final items = queue;
    if (playNext && index >= 0 && index + 1 <= items.length) {
      items.insertAll(index + 1, tracks);
    } else {
      items.addAll(tracks);
    }
    notifyListeners();
    _schedulePreload();
    _userAction();
  }

  /// Insert a track right after the current one.
  void playNext(MusicTrack track) => enqueue([track], playNext: true);

  /// Move a queue row from [oldIndex] to [newIndex] (drag reorder).
  void reorder(int oldIndex, int newIndex) {
    final items = queue;
    if (oldIndex < 0 || oldIndex >= items.length) return;
    var to = newIndex;
    if (to > oldIndex) to -= 1;
    if (to < 0 || to >= items.length || to == oldIndex) return;
    _queueGeneration++;
    _preloadKey = '';
    final currentTrack = current;
    final moved = items.removeAt(oldIndex);
    items.insert(to, moved);
    // Keep the same track playing after the move.
    if (currentTrack != null) {
      final newIndex = items.indexWhere((t) => t.key == currentTrack.key);
      if (newIndex >= 0) index = newIndex;
    }
    notifyListeners();
    _schedulePreload();
    _userAction();
  }

  Future<void> _openCurrent({Duration? startAt, bool isRetry = false}) async {
    final track = current;
    if (track == null) return;
    _init();
    // A new selection makes every older network resolve obsolete.
    _api.cancelResolve();
    final myGen = ++_openGen;
    _engineStarted = true;
    loading = true;
    playing = false;
    if (!isRetry) {
      miniPlayerDismissed = false;
      _retryCounts.remove(track.key);
    }
    playbackState = MusicPlaybackState.loading;
    error = null;
    position = startAt ?? Duration.zero;
    duration = track.duration;
    notifyListeners();
    final sw = Stopwatch()..start();
    _timingQueue++;
    final qid = _timingQueue;
    debugPrint(
      '[music-timing] select q=$qid local=${track.isLocal} '
      'retry=$isRetry',
    );
    try {
      String? uri;
      var streamHeaders = const <String, String>{};
      var resolveError = '';
      var isRemote = false;
      if (track.isLocal) {
        uri = track.localPath.startsWith('content://')
            ? track.localPath
            : Uri.file(track.localPath).toString();
      } else {
        // Offline cache first; ignore a missing/corrupt file and stream.
        await downloads.discardIfMissing(track.videoId);
        if (myGen != _openGen || _disposed || current?.key != track.key) return;
        final local = downloads.localPath(track.videoId);
        if (local != null) {
          uri = Uri.file(local).toString();
          debugPrint(
            '[music-timing] offline_hit q=$qid ms=${sw.elapsedMilliseconds}',
          );
        } else {
          final cachedUrl = _streamCache.url(track.videoId);
          final cachedHeaders = _streamCache.headers(track.videoId);
          if (cachedUrl != null) {
            uri = cachedUrl;
            streamHeaders = Map<String, String>.from(
              cachedHeaders ?? const {},
            );
            debugPrint(
              '[music-timing] cache_hit q=$qid ageMs='
              '${_streamCache.ageOf(track.videoId)?.inMilliseconds ?? 0}',
            );
          } else {
            debugPrint('[music-timing] cache_miss q=$qid');
            final resolveSw = Stopwatch()..start();
            final resolved = await _api.resolveAudio(track.videoId);
            uri = resolved.url;
            streamHeaders = Map<String, String>.from(resolved.headers);
            resolveError = resolved.error;
            debugPrint(
              '[music-timing] resolve q=$qid ms=${resolveSw.elapsedMilliseconds} '
              'ok=${uri != null && uri.isNotEmpty}',
            );
            if (myGen != _openGen || _disposed || current?.key != track.key) {
              return;
            }
            if (uri != null && uri.isNotEmpty) {
              _streamCache.putUrl(
                track.videoId,
                uri,
                headers: streamHeaders,
              );
            }
          }
          if (uri == null || uri.isEmpty) {
            uri = null;
          }
        }
        isRemote = true;
      }
      if (myGen != _openGen || _disposed || current?.key != track.key) return;
      if (uri == null || uri.isEmpty) {
        // Do not leave the previous track's audio running behind a failed
        // track: stop the engine, then report the failure.
        try {
          await _player.stop();
        } catch (_) {}
        if (myGen != _openGen || _disposed || current?.key != track.key) return;
        loading = false;
        playing = false;
        playbackState = MusicPlaybackState.failed;
        error = resolveError.isNotEmpty
            ? resolveError
            : (_api.lastStreamError.isNotEmpty
                ? _api.lastStreamError
                : 'Could not get an audio stream for this track.');
        notifyListeners();
        return;
      }
      final openSw = Stopwatch()..start();
      _openWallMs = DateTime.now().millisecondsSinceEpoch;
      final errSeq = _errorSeq;
      await _player.open(
        Media(
          uri,
          // YouTube media URLs only play with browser-like headers from a
          // YouTube origin; local files ignore this.
          httpHeaders: isRemote && !uri.startsWith('file:')
              ? (streamHeaders.isEmpty ? null : Map<String, String>.from(streamHeaders))
              : null,
        ),
        play: true,
      );
      debugPrint(
        '[music-timing] native_open q=$qid ms=${openSw.elapsedMilliseconds} '
        'totalMs=${sw.elapsedMilliseconds}',
      );
      if (myGen != _openGen ||
          _errorSeq != errSeq ||
          _disposed ||
          current?.key != track.key) {
        return;
      }
      _openedKey = track.key;
      if (startAt != null && startAt > Duration.zero) {
        await _player.seek(startAt);
        if (myGen != _openGen || _disposed || current?.key != track.key) return;
      }
      if (myGen != _openGen || _disposed || current?.key != track.key) return;
      loading = false;
      // Mark playing now instead of waiting for the first engine event.
      playing = true;
      playbackState = miniPlayerDismissed
          ? MusicPlaybackState.dismissed
          : MusicPlaybackState.playing;
      notifyListeners();
      onTrackStarted?.call(track);
      _schedulePreload();
    } catch (e) {
      if (myGen != _openGen || _disposed || current?.key != track.key) return;
      loading = false;
      playing = false;
      playbackState = MusicPlaybackState.failed;
      error = 'Could not play this track: $e';
      notifyListeners();
    }
  }

  /// HTTP 403 / 410 / expired-URL errors mean the resolved googlevideo link
  /// went stale. Resolve a fresh one once instead of leaving the track dead.
  static bool _isRetryableStreamError(String message) {
    final lower = message.toLowerCase();
    final codeMatch = RegExp(r'http (\d{3})').firstMatch(lower);
    if (codeMatch != null) {
      final code = int.tryParse(codeMatch.group(1)!) ?? 0;
      if (code == 401 ||
          code == 403 ||
          code == 408 ||
          code == 410 ||
          code == 429 ||
          (code >= 500 && code <= 599)) {
        return true;
      }
      return false;
    }
    return lower.contains('error_code_io') ||
        lower.contains('timeout') ||
        lower.contains('connection') ||
        lower.contains('failed host lookup') ||
        lower.contains('socketexception');
  }

  MusicTrack? _nextPreloadTrack() {
    if (queue.isEmpty || index < 0) return null;
    var next = index + 1;
    if (next >= queue.length) {
      if (isRadio || repeatMode != 1 || queue.length < 2) return null;
      next = 0;
    }
    final t = queue[next];
    if (t.key == current?.key) return null;
    return t;
  }

  /// Resolve the next queue item off the playback path so pressing Next is
  /// faster. Bounded to one request, guarded by queue generation and track
  /// identity, and it never changes the current item or its audio.
  void _schedulePreload() {
    final next = _nextPreloadTrack();
    if (next == null || next.isLocal || next.videoId.isEmpty) return;
    if (downloads.localPath(next.videoId) != null) return;
    if (_streamCache.url(next.videoId) != null) return;
    if (_preloadKey == next.key) return;
    final gen = _queueGeneration;
    final currentKey = current?.key ?? '';
    _preloadKey = next.key;
    unawaited(_preloadTrack(gen, currentKey, next.key, next.videoId));
  }

  Future<void> _preloadTrack(
    int gen,
    String currentKey,
    String trackKey,
    String videoId,
  ) async {
    final sw = Stopwatch()..start();
    try {
      _preloadApi.setRegion(MusicPrefs.effectiveCountry);
      final resolved = await _preloadApi.resolveAudio(videoId);
      if (_disposed || gen != _queueGeneration) return;
      if (current?.key != currentKey) return;
      if (_nextPreloadTrack()?.key != trackKey) return;
      final url = resolved.url;
      if (url == null || url.isEmpty) {
        debugPrint(
          '[music-timing] preload_fail ms=${sw.elapsedMilliseconds}',
        );
        return;
      }
      final headers = Map<String, String>.from(resolved.headers);
      _streamCache.putUrl(videoId, url, headers: headers);
      debugPrint('[music-timing] preload_ok ms=${sw.elapsedMilliseconds}');
      // Warm the native side in a separate silent player. If this fails or
      // the user picks another track, current audio is not affected.
      try {
        await _exo.preload(
          Media(url, httpHeaders: headers.isEmpty ? null : headers),
        );
      } catch (_) {}
    } catch (_) {
      // Preload is best-effort.
    } finally {
      if (_preloadKey == trackKey) _preloadKey = '';
    }
  }

  Future<void> _retryWithFreshStream(String key) async {
    _retryingStream = true;
    final t = current;
    if (t != null) _streamCache.remove(t.videoId);
    try {
      await Future<void>.delayed(const Duration(milliseconds: 400));
      if (_disposed || current?.key != key) return;
      error = null;
      await _openCurrent(
        startAt: position > Duration.zero ? position : null,
        isRetry: true,
      );
    } finally {
      _retryingStream = false;
    }
  }

  /// Explicit user retry after a failure: resolve a fresh stream once.
  Future<void> retry() async {
    final track = current;
    if (track == null) return;
    _retryCounts.remove(track.key);
    miniPlayerDismissed = false;
    await _openCurrent(startAt: position > Duration.zero ? position : null);
    _userAction();
  }

  /// Resume the current track (opens it if the engine is not on it yet).
  Future<void> resume() async {
    final track = current;
    if (track == null) return;
    miniPlayerDismissed = false;
    if (_openedKey == track.key &&
        _engineStarted &&
        playbackState != MusicPlaybackState.failed &&
        playbackState != MusicPlaybackState.stopped) {
      await _player.play();
    } else {
      _retryCounts.remove(track.key);
      await _openCurrent(startAt: position > Duration.zero ? position : null);
    }
    _userAction();
  }

  Future<void> pause() async {
    if (!playing) return;
    await _player.pause();
    _userAction();
  }

  Future<void> toggle() async {
    if (!hasTrack) return;
    if (playing) {
      await _player.pause();
      _userAction();
    } else {
      await resume();
    }
  }

  Future<void> next({bool auto = false}) async {
    if (queue.isEmpty) return;
    if (auto && repeatMode == 2) {
      await seek(Duration.zero);
      if (!playing) await _player.play();
      return;
    }
    if (index + 1 >= queue.length && isRadio) {
      await _extendRadio();
    }
    if (shuffle && queue.length > 1) {
      var pick = index;
      while (pick == index) {
        pick = math.Random().nextInt(queue.length);
      }
      index = pick;
    } else if (index + 1 >= queue.length) {
      if (auto && repeatMode == 0) {
        await _player.pause();
        return;
      }
      index = 0;
    } else {
      index++;
    }
    _queueGeneration++;
    _preloadKey = '';
    _retryCounts.remove(current?.key);
    await _openCurrent();
    if (!auto) _userAction();
  }

  void toggleShuffle() {
    shuffle = !shuffle;
    notifyListeners();
    _userAction();
  }

  void toggleRepeat() => cycleRepeat();

  void cycleRepeat() {
    repeatMode = (repeatMode + 1) % 3;
    notifyListeners();
    _userAction();
  }

  /// Sleep timer: pauses playback after [after]. Null clears it.
  void setSleepTimer(Duration? after) {
    _sleepTimer?.cancel();
    _sleepTimer = null;
    sleepUntil = null;
    if (after != null && after > Duration.zero) {
      sleepUntil = DateTime.now().add(after);
      _sleepTimer = Timer(after, () {
        sleepUntil = null;
        unawaited(_player.pause().catchError((_) {}));
        notifyListeners();
      });
    }
    notifyListeners();
  }

  /// Jump the queue to [i] (queue sheet tap).
  Future<void> jumpTo(int i) async {
    if (i < 0 || i >= queue.length || i == index) return;
    index = i;
    _queueGeneration++;
    _preloadKey = '';
    _retryCounts.remove(current?.key);
    await _openCurrent();
    _userAction();
  }

  void removeAt(int i) {
    if (i < 0 || i >= queue.length) return;
    _queueGeneration++;
    _preloadKey = '';
    final wasCurrent = i == index;
    queue.removeAt(i);
    if (queue.isEmpty) {
      index = -1;
      _queue = const EmptyQueue();
      stop();
      notifyListeners();
      return;
    }
    if (wasCurrent) {
      index = i.clamp(0, queue.length - 1);
      _openCurrent();
    } else if (i < index) {
      index--;
    }
    notifyListeners();
  }

  Future<void> previous() async {
    if (queue.isEmpty) return;
    if (position.inSeconds > 4) {
      await seek(Duration.zero);
      return;
    }
    index = index <= 0 ? queue.length - 1 : index - 1;
    _queueGeneration++;
    _preloadKey = '';
    _retryCounts.remove(current?.key);
    await _openCurrent();
    _userAction();
  }

  Future<void> seek(Duration to) async {
    if (!hasTrack) return;
    final max = duration.inMilliseconds;
    final ms = to.inMilliseconds.clamp(0, max > 0 ? max : to.inMilliseconds);
    position = Duration(milliseconds: ms);
    notifyListeners();
    await _player.seek(position);
    _userAction();
  }

  Future<void> stop() async {
    _openGen++;
    _errorSeq++;
    _api.cancelResolve();
    await _player.stop();
    playing = false;
    loading = false;
    error = null;
    position = Duration.zero;
    _openedKey = '';
    playbackState = MusicPlaybackState.stopped;
    notifyListeners();
  }

  /// Clear the queue and stop playback (queue sheet "clear").
  Future<void> clearQueue() async {
    _queueGeneration++;
    _preloadKey = '';
    _queue = const EmptyQueue();
    index = -1;
    await stop();
    notifyListeners();
  }

  void _userAction() {
    if (_applyingRemote) return;
    onUserAction?.call();
  }

  /// Apply the host's transport state without echoing it back.
  Future<void> applyRemote({
    required bool shouldPlay,
    required Duration at,
  }) async {
    if (!hasTrack) return;
    _applyingRemote = true;
    try {
      if ((position - at).abs() > const Duration(seconds: 2)) {
        await _player.seek(at);
      }
      if (shouldPlay && !playing) {
        await _player.play();
      } else if (!shouldPlay && playing) {
        await _player.pause();
      }
    } catch (_) {
      // Best-effort: the next host tick retries.
    } finally {
      _applyingRemote = false;
    }
  }

  /// Load a track chosen by the host (listen-together room).
  Future<void> loadRemote(MusicTrack track, {required bool shouldPlay}) async {
    _applyingRemote = true;
    try {
      if (current?.key != track.key || !hasTrack) {
        _queueGeneration++;
        _preloadKey = '';
        _queue = ListQueue([track]);
        index = 0;
        await _openCurrent();
      }
      if (!shouldPlay) await _player.pause();
    } finally {
      _applyingRemote = false;
    }
  }

  @override
  void dispose() {
    _disposed = true;
    _sleepTimer?.cancel();
    _persistTimer?.cancel();
    for (final s in _subs) {
      unawaited(s.cancel());
    }
    _subs.clear();
    // Only touch the engine when it was actually created: `_player` is late, so
    // disposing an untouched Music tab would otherwise start an mpv instance
    // just to shut it down.
    if (_engineStarted) {
      unawaited(_player.stop().catchError((_) {}));
      unawaited(_player.dispose().catchError((_) {}));
    }
    super.dispose();
  }
}
