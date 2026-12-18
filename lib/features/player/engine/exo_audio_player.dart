import 'dart:async';

import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';

import 'z_player.dart';

/// Audio-only playback backed by AndroidX Media3/ExoPlayer through a native
/// Kotlin bridge. Used for music so stream URLs are handled by ExoPlayer
/// instead of MPV.
class ExoAudioPlayer implements ZPlayer {
  ExoAudioPlayer() {
    _events = EventChannel('kurenai/audio_events')
        .receiveBroadcastStream()
        .listen(_onEvent, onError: (Object e) {
      _emitError(e.toString());
    });
    _channel.invokeMethod('init');
  }

  final MethodChannel _channel = const MethodChannel('kurenai/audio');
  StreamSubscription<dynamic>? _events;

  PlayerState _state = const PlayerState();
  @override
  PlayerState get state => _state;

  final _playing = StreamController<bool>.broadcast();
  final _completed = StreamController<bool>.broadcast();
  final _position = StreamController<Duration>.broadcast();
  final _duration = StreamController<Duration>.broadcast();
  final _volume = StreamController<double>.broadcast();
  final _rate = StreamController<double>.broadcast();
  final _buffering = StreamController<bool>.broadcast();
  final _buffer = StreamController<Duration>.broadcast();
  final _track = StreamController<Track>.broadcast();
  final _tracks = StreamController<Tracks>.broadcast();
  final _width = StreamController<int?>.broadcast();
  final _height = StreamController<int?>.broadcast();
  final _subtitle = StreamController<List<String>>.broadcast();
  final _error = StreamController<String>.broadcast();

  @override
  late final PlayerStream stream = PlayerStream(
    playing: _playing.stream,
    completed: _completed.stream,
    position: _position.stream,
    duration: _duration.stream,
    volume: _volume.stream,
    rate: _rate.stream,
    buffering: _buffering.stream,
    buffer: _buffer.stream,
    track: _track.stream,
    tracks: _tracks.stream,
    width: _width.stream,
    height: _height.stream,
    subtitle: _subtitle.stream,
    error: _error.stream,
  );

  final _firstFrame = Completer<void>();
  bool _lastCompleted = false;
  bool _disposed = false;
  String? _lastError;

  void _emitError(String message) {
    if (_disposed || message.isEmpty) return;
    // Edge-triggered: the native side sends each error once, and this guard
    // drops any duplicate so a failed stream cannot start a retry storm.
    if (_lastError == message) return;
    _lastError = message;
    _error.add(message);
  }

  void _onEvent(dynamic raw) {
    if (_disposed || raw is! Map) return;
    final playing = raw['playing'] == true;
    final posMs = (raw['positionMs'] as num?)?.toInt() ?? 0;
    final durMs = (raw['durationMs'] as num?)?.toInt() ?? 0;
    final buffering = raw['buffering'] == true;
    final completedNow = raw['completed'] == true;
    final state = raw['state']?.toString();
    final err = raw['error']?.toString();

    _state = _state.copyWith(
      playing: playing,
      position: Duration(milliseconds: posMs),
      duration: Duration(milliseconds: durMs),
      buffering: buffering,
    );
    _playing.add(playing);
    _position.add(_state.position);
    _duration.add(_state.duration);
    _buffering.add(buffering);
    // Edge-trigger: the native tick repeats `completed: true` while the
    // track has ended, so emit once or the controller would call next()
    // on every tick and skip through the queue.
    if (completedNow && !_lastCompleted) {
      _completed.add(true);
    }
    _lastCompleted = completedNow;
    if (state == 'idle' && playing == false) {
      _lastError = null;
    }
    if (err != null && err.isNotEmpty) {
      _emitError(err);
    }
    if (!_firstFrame.isCompleted) _firstFrame.complete();
  }

  @override
  ZMpv? get mpv => null;

  /// Contract: native `open` prepares the media item AND starts playback.
  /// With `play: false`, playback is paused right after prepare.
  @override
  Future<void> open(Media media, {bool play = true}) async {
    _lastError = null;
    _lastCompleted = false;
    final sw = Stopwatch()..start();
    debugPrint('[music-timing] native_open_call');
    try {
      await _channel.invokeMethod('open', {
        'url': media.uri,
        'headers': media.httpHeaders,
      });
    } on PlatformException catch (e) {
      final msg = e.message ?? 'open failed';
      _emitError(msg);
      throw StateError(msg);
    }
    debugPrint('[music-timing] native_open_ack ms=${sw.elapsedMilliseconds}');
    if (!play) {
      try {
        await _channel.invokeMethod('pause');
      } on PlatformException catch (_) {}
    }
  }

  /// Ask the native side to warm the next track in a separate silent player.
  /// Failures are ignored: preload never interrupts current audio.
  Future<void> preload(Media media) async {
    if (_disposed) return;
    try {
      await _channel.invokeMethod('preload', {
        'url': media.uri,
        'headers': media.httpHeaders,
      });
    } on PlatformException catch (_) {
    } catch (_) {}
  }

  @override
  Future<void> play() => _channel.invokeMethod('play');

  @override
  Future<void> pause() => _channel.invokeMethod('pause');

  @override
  Future<void> playOrPause() async {
    if (_state.playing) {
      await pause();
    } else {
      await play();
    }
  }

  @override
  Future<void> stop() async {
    _lastError = null;
    await _channel.invokeMethod('stop');
  }

  @override
  Future<void> seek(Duration position) =>
      _channel.invokeMethod('seek', {'ms': position.inMilliseconds});

  @override
  Future<void> setRate(double rate) async {}

  @override
  Future<void> setLoop(bool loop) async {}

  @override
  Future<void> setVolume(double volume) =>
      _channel.invokeMethod('setVolume', {'volume': volume});

  @override
  Future<void> setAudioTrack(AudioTrack track) async {}

  @override
  Future<void> setSubtitleTrack(SubtitleTrack track) async {}

  @override
  Future<void> setVideoTrack(VideoTrack track) async {}

  @override
  Future<Uint8List?> screenshot({String? format}) async => null;

  @override
  Future<void> dispose() async {
    _disposed = true;
    await _events?.cancel();
    await _channel.invokeMethod('dispose');
  }

  @override
  void applyVideoConfig(ZVideoConfig Function() config) {}

  @override
  Widget buildVideo({required BoxFit fit, bool showEngineSubtitles = false}) =>
      const SizedBox.shrink();

  @override
  Future<void> get firstFrame => _firstFrame.future;

  @override
  int? get textureId => null;
}
