import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/foundation.dart';

import '../player/engine/z_player.dart';
import '../player/engine/z_player_factory.dart';
import 'ytmusic_api.dart';

/// Owns the one music player: the queue, the current track and the transport.
///
/// Playback uses the app's own audio-only engine (the same mpv core the video
/// player uses, with the video output switched off), so there is no second
/// media stack to keep in sync with the rest of Kurenai.
class MusicPlayerController extends ChangeNotifier {
  MusicPlayerController(this._api);

  final YtMusicApi _api;
  late final ZPlayer _player = createZPlayer(audioOnly: true);
  final List<StreamSubscription<dynamic>> _subs = [];

  final List<MusicTrack> queue = [];
  int index = -1;
  bool playing = false;
  bool loading = false;
  Duration position = Duration.zero;
  Duration duration = Duration.zero;
  String? error;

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

  bool _applyingRemote = false;
  bool _disposed = false;
  bool _engineStarted = false;

  MusicTrack? get current =>
      index >= 0 && index < queue.length ? queue[index] : null;

  bool get hasTrack => current != null;

  void _init() {
    if (_subs.isNotEmpty) return;
    _subs
      ..add(
        _player.stream.playing.listen((v) {
          if (_disposed) return;
          playing = v;
          notifyListeners();
        }),
      )
      ..add(
        _player.stream.position.listen((v) {
          if (_disposed) return;
          position = v;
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
          error = message;
          loading = false;
          notifyListeners();
        }),
      );
  }

  /// Replace the queue with [tracks] and start at [startAt].
  Future<void> playQueue(List<MusicTrack> tracks, {int startAt = 0}) async {
    if (tracks.isEmpty) return;
    queue
      ..clear()
      ..addAll(tracks);
    index = startAt.clamp(0, queue.length - 1);
    await _openCurrent();
    _userAction();
  }

  /// Play one track on its own (search result tap).
  Future<void> playTrack(MusicTrack track) => playQueue([track], startAt: 0);

  /// Append to the queue without interrupting playback.
  void enqueue(List<MusicTrack> tracks) {
    if (tracks.isEmpty) return;
    queue.addAll(tracks);
    notifyListeners();
  }

  Future<void> _openCurrent() async {
    final track = current;
    if (track == null) return;
    _init();
    _engineStarted = true;
    loading = true;
    error = null;
    position = Duration.zero;
    duration = track.duration;
    notifyListeners();
    try {
      String? uri;
      if (track.isLocal) {
        uri = track.localPath.startsWith('content://')
            ? track.localPath
            : Uri.file(track.localPath).toString();
      } else {
        uri = await _api.audioUrl(track.videoId);
      }
      if (uri == null || uri.isEmpty) {
        loading = false;
        error = 'Could not get an audio stream for this track.';
        notifyListeners();
        return;
      }
      await _player.open(
        Media(
          uri,
          // YouTube media URLs only play with browser-like headers from a
          // YouTube origin; local files ignore this.
          httpHeaders: YtMusicApi.streamHeaders,
        ),
        play: true,
      );
      loading = false;
      notifyListeners();
      onTrackStarted?.call(track);
    } catch (e) {
      loading = false;
      error = 'Could not play this track.';
      notifyListeners();
    }
  }

  Future<void> toggle() async {
    if (!hasTrack) return;
    if (playing) {
      await _player.pause();
    } else {
      await _player.play();
    }
    _userAction();
  }

  Future<void> next({bool auto = false}) async {
    if (queue.isEmpty) return;
    if (auto && repeatMode == 2) {
      await seek(Duration.zero);
      if (!playing) await _player.play();
      return;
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
    await _openCurrent();
    if (!auto) _userAction();
  }

  void toggleShuffle() {
    shuffle = !shuffle;
    notifyListeners();
    _userAction();
  }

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
    await _openCurrent();
    _userAction();
  }

  void removeAt(int i) {
    if (i < 0 || i >= queue.length) return;
    final wasCurrent = i == index;
    queue.removeAt(i);
    if (queue.isEmpty) {
      index = -1;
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
    await _player.stop();
    playing = false;
    position = Duration.zero;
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
        queue
          ..clear()
          ..add(track);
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
