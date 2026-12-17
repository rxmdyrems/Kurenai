import 'dart:async';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter/widgets.dart';
import 'package:path_provider/path_provider.dart';
import 'package:spyou_mpv/spyou_mpv.dart' as spyou;

import 'z_player.dart';

/// [ZPlayer] on top of the spyou_mpv plugin.
///
/// The plugin creates its player asynchronously, the app wants one straight
/// away, so every call waits on [_ready]. State and streams are ours, filled in
/// from the plugin's events.
class KurenaiZPlayer implements ZPlayer {
  KurenaiZPlayer({bool libass = false, bool audioOnly = false}) {
    _ready = _create(libass: libass, audioOnly: audioOnly);
  }

  late final Future<spyou.MpvPlayer> _ready;
  spyou.MpvPlayer? _p;
  StreamSubscription<spyou.MpvEvent>? _events;
  ZVideoConfig Function()? _videoConfig;
  bool _disposed = false;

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
  Duration _lastPosEmit = Duration.zero;

  /// mpv log file for this player, read only when a load fails so the error
  /// line shows the real reason (HTTP 403, TLS, unsupported codec) instead of
  /// mpv's generic "loading failed".
  String? _logFile;

  Future<spyou.MpvPlayer> _create({
    required bool libass,
    required bool audioOnly,
  }) async {
    String? logFile;
    try {
      final dir = await getTemporaryDirectory();
      logFile =
          '${dir.path}/kurenai_mpv_${DateTime.now().microsecondsSinceEpoch}.log';
      _logFile = logFile;
    } catch (_) {
      // Without a log file errors still fall back to mpv's error string.
    }
    final p = await spyou.MpvPlayer.create(
      options: {
        'vo': audioOnly ? 'null' : 'gpu-next',
        'hwdec': 'auto',
        'network-timeout': '30',
        'demuxer-readahead-secs': '20',
        // Same split as before: with styled subtitles mpv draws them, otherwise
        // the app draws plain text itself and mpv must stay quiet.
        'sub-ass': libass ? 'yes' : 'no',
        'sub-visibility': libass ? 'yes' : 'no',
        'secondary-sub-visibility': libass ? 'yes' : 'no',
        if (logFile != null) 'log-file': logFile,
        if (logFile != null)       'msg-level': 'all=warn',
      },
    );
    _p = p;
    if (_disposed) {
      await p.dispose();
      return p;
    }
    _events = p.events.listen((e) => _onEvent(p, e));
    return p;
  }

  // ---- events -> state ---------------------------------------------------

  void _set(PlayerState s) => _state = s;

  void _onEvent(spyou.MpvPlayer p, spyou.MpvEvent e) {
    if (_disposed) return;
    if (e.event != 'property' ||
        e.name == 'duration' ||
        e.name == 'video-params/w' ||
        e.name == 'pause')
      if (e.event == 'file-loaded') {
        if (!_firstFrame.isCompleted) _firstFrame.complete();
        return;
      }
    if (e.event == 'end-file') {
      final m = e.value;
      if (m is Map) {
        if (m['reason'] == 'eof') {
          _set(_state.copyWith(completed: true));
          _completed.add(true);
        } else if (m['reason'] == 'error') {
          unawaited(_emitError((m['error'] as String?) ?? 'playback error'));
        }
      }
      return;
    }
    if (e.event != 'property') return;
    switch (e.name) {
      case 'pause':
        final playing = !p.paused;
        if (playing != _state.playing) {
          _set(_state.copyWith(playing: playing));
          _playing.add(playing);
        }
      case 'time-pos':
        // The plugin already updated p.position; tell listeners ~10x a second.
        _set(_state.copyWith(position: p.position));
        if ((p.position - _lastPosEmit).abs() >=
            const Duration(milliseconds: 100)) {
          _lastPosEmit = p.position;
          _position.add(p.position);
        }
      case 'duration':
        _set(_state.copyWith(duration: p.duration));
        _duration.add(p.duration);
      case 'paused-for-cache':
        _set(_state.copyWith(buffering: p.buffering));
        _buffering.add(p.buffering);
      case 'demuxer-cache-time':
        _set(_state.copyWith(buffer: p.bufferedTo));
        _buffer.add(p.bufferedTo);
      case 'speed':
        _set(_state.copyWith(rate: p.speed));
        _rate.add(p.speed);
      case 'video-params/w':
        _set(_state.copyWith(width: p.videoWidth));
        _width.add(p.videoWidth);
        if (p.videoWidth > 0 && !_firstFrame.isCompleted)
          _firstFrame.complete();

      case 'video-params/h':
        _set(_state.copyWith(height: p.videoHeight));
        _height.add(p.videoHeight);
      case 'sub-text':
        final lines = [p.subtitleText, ''];
        _set(_state.copyWith(subtitle: lines));
        _subtitle.add(lines);
      case 'track-list':
        _onTracks(p);
    }
  }

  /// Emits the playback error with the last useful mpv log line appended.
  ///
  /// mpv's `end-file` error string is often only "loading failed", so the log
  /// (HTTP status, TLS or codec message) is what makes a failure diagnosable.
  Future<void> _emitError(String generic) async {
    var message = generic.trim().isEmpty ? 'playback error' : generic.trim();
    final path = _logFile;
    if (path != null) {
      try {
        await Future<void>.delayed(const Duration(milliseconds: 250));
        final file = File(path);
        if (await file.exists()) {
          final lines = (await file.readAsString())
              .split('\n')
              .map((l) => l.trim())
              .where((l) => l.isNotEmpty)
              .where((l) => !_noiseLine.hasMatch(l))
              .where(_errorLine.hasMatch)
              .map((l) => l.replaceFirst(RegExp(r'^\[[^\]]*\]\s*'), ''))
              .toList();
          if (lines.isNotEmpty) {
            final detail = lines.last;
            if (!detail.contains(message)) {
              final short = detail.length > 220
                  ? '${detail.substring(0, 217)}...'
                  : detail;
              message = '$message: $short';
            }
          } else {
            // Fall back to the last non-noise log line so the real failure is
            // never hidden behind the benign ytdl_hook message.
            final fallback = (await file.readAsString())
                .split('\n')
                .map((l) => l.trim())
                .where((l) => l.isNotEmpty)
                .where((l) => !_noiseLine.hasMatch(l))
                .map((l) => l.replaceFirst(RegExp(r'^\[[^\]]*\]\s*'), ''))
                .toList();
            if (fallback.isNotEmpty) {
              final detail = fallback.last;
              if (!detail.contains(message) && detail.length > 4) {
                final short = detail.length > 220
                    ? '${detail.substring(0, 217)}...'
                    : detail;
                message = '$message: $short';
              }
            }
          }
        }
      } catch (_) {
        // Keep mpv's error string when the log cannot be read.
      }
    }
    if (!_disposed) _error.add(message);
  }

  static final RegExp _errorLine = RegExp(
    r'error|fail|forbid|refus|timed out|timeout|unable|cannot|invalid|SSL|TLS|resolve|HTTP [45]\d\d|network',
    caseSensitive: false,
  );
  static final RegExp _noiseLine = RegExp(
    r'ytdl|hook command|Removing hook|on_after_end_file',
    caseSensitive: false,
  );

  // The user-picked external subtitle. mpv lists it among the tracks once loaded,
  // but the app keys on the address it asked for.
  SubtitleTrack? _external;

  void _onTracks(spyou.MpvPlayer p) {
    final video = <VideoTrack>[VideoTrack.auto(), VideoTrack.no()];
    final audio = <AudioTrack>[AudioTrack.auto(), AudioTrack.no()];
    final sub = <SubtitleTrack>[SubtitleTrack.auto(), SubtitleTrack.no()];
    VideoTrack curV = VideoTrack.no();
    AudioTrack curA = AudioTrack.no();
    SubtitleTrack curS = SubtitleTrack.no();
    for (final t in p.tracks) {
      final id = '${t.id}';
      switch (t.type) {
        case 'video':
          final v = VideoTrack(id, t.title, t.lang, codec: t.codec);
          video.add(v);
          if (t.selected) curV = v;
        case 'audio':
          final a = AudioTrack(id, t.title, t.lang, codec: t.codec);
          audio.add(a);
          if (t.selected) curA = a;
        case 'sub':
          final s = SubtitleTrack(id, t.title, t.lang, codec: t.codec);
          sub.add(s);
          if (t.selected)
            curS = (_external != null && t.external) ? _external! : s;
      }
    }
    final tracks = Tracks(video: video, audio: audio, subtitle: sub);
    final track = Track(video: curV, audio: curA, subtitle: curS);
    _set(_state.copyWith(tracks: tracks, track: track));
    _tracks.add(tracks);
    _track.add(track);
  }

  // ---- controls ----------------------------------------------------------

  Future<T> _do<T>(Future<T> Function(spyou.MpvPlayer p) f) async =>
      f(await _ready);

  @override
  ZMpv? get mpv => _KurenaiMpv(this);

  @override
  Future<void> open(Media media, {bool play = true}) => _do((p) async {
    _external = null;
    _set(_state.copyWith(completed: false));
    _completed.add(false);
    final headers = media.httpHeaders;
    // Decoder asked for by the app (Apple-only today); harmless to apply on Android.
    final hwdec = _videoConfig?.call().hwdec;
    if (hwdec != null) await p.setProperty('hwdec', hwdec);
    // The system hands over local files as `file://sdcard/x` (host swallowed the
    // leading slash); mpv wants a plain path.
    var uri = media.uri;
    if (uri.startsWith('file://')) {
      uri = Uri.decodeFull(uri.substring(7));
      if (!uri.startsWith('/')) uri = '/$uri';
    }
    await p.open(
      uri,
      start: media.start,
      play: play,
      headers: headers == null
          ? null
          : [for (final e in headers.entries) '${e.key}: ${e.value}'],
    );
  });

  @override
  Future<void> play() => _do((p) => p.play());
  @override
  Future<void> pause() => _do((p) => p.pause());
  @override
  Future<void> playOrPause() => _do((p) => p.paused ? p.play() : p.pause());
  @override
  Future<void> stop() => _do((p) => p.command(['stop']));
  @override
  Future<void> seek(Duration position) => _do((p) => p.seek(position));
  @override
  Future<void> setRate(double rate) => _do((p) => p.setSpeed(rate));
  @override
  Future<void> setLoop(bool loop) =>
      _do((p) => p.setProperty('loop-file', loop ? 'inf' : 'no'));
  @override
  Future<void> setVolume(double volume) => _do((p) => p.setVolume(volume));

  @override
  Future<void> setAudioTrack(AudioTrack track) => _do((p) async {
    if (track.uri) return p.addAudio(track.id);
    return p.setProperty('aid', track.id);
  });

  @override
  Future<void> setSubtitleTrack(SubtitleTrack track) => _do((p) async {
    if (track.uri) {
      _external = track;
      return p.addSubtitle(track.id, title: track.title, lang: track.language);
    }
    if (track.data) {
      _external = track;
      return p.command([
        'sub-add',
        'memory://${track.id}',
        'select',
        track.title ?? '',
        track.language ?? '',
      ]);
    }
    _external = null;
    return p.setProperty('sid', track.id);
  });

  @override
  Future<void> setVideoTrack(VideoTrack track) =>
      _do((p) => p.setProperty('vid', track.id));

  @override
  Future<Uint8List?> screenshot({String? format}) => _do((p) async {
    final ext = (format ?? 'image/jpeg').contains('png') ? 'png' : 'jpg';
    final dir = await getTemporaryDirectory();
    final file = File(
      '${dir.path}/kurenai_shot_${DateTime.now().microsecondsSinceEpoch}.$ext',
    );
    await p.command(['screenshot-to-file', file.path, 'video']);
    // The command is queued; wait for mpv to write the file.
    for (var i = 0; i < 20; i++) {
      await Future<void>.delayed(const Duration(milliseconds: 100));
      if (await file.exists() && await file.length() > 0) {
        final bytes = await file.readAsBytes();
        unawaited(file.delete().catchError((_) => file));
        return bytes;
      }
    }
    return null;
  });

  @override
  Future<void> dispose() async {
    if (_disposed) return;
    _disposed = true;
    await _events?.cancel();
    final p = _p ?? await _ready;
    await p.dispose();
    for (final c in [
      _playing,
      _completed,
      _position,
      _duration,
      _volume,
      _rate,
      _buffering,
      _buffer,
      _track,
      _tracks,
      _width,
      _height,
      _subtitle,
      _error,
    ]) {
      unawaited(c.close());
    }
  }

  // ---- picture -----------------------------------------------------------

  @override
  void applyVideoConfig(ZVideoConfig Function() config) =>
      _videoConfig = config;

  @override
  Widget buildVideo({required BoxFit fit, bool showEngineSubtitles = false}) =>
      _KurenaiVideo(key: _videoKey, player: this, fit: fit);

  // One key per player: fullscreen, the watch page and the mini player each
  // build the video in a different spot. With the key Flutter moves the same
  // native view between them; without it every switch made a new view that
  // stayed black until its first frame.
  final _videoKey = GlobalKey();

  @override
  Future<void> get firstFrame => _firstFrame.future;

  // Not needed: Android draws through the plugin's own surface, not a texture.
  @override
  int? get textureId => null;
}

class _KurenaiMpv implements ZMpv {
  _KurenaiMpv(this._z);
  final KurenaiZPlayer _z;

  @override
  Future<void> setProperty(String name, String value) =>
      _z._do((p) => p.setProperty(name, value));
  @override
  Future<String> getProperty(String name) =>
      _z._do((p) async => (await p.getProperty(name)) ?? '');
}

/// The plugin's view, filled black behind, with the box fit applied to it.
class _KurenaiVideo extends StatefulWidget {
  const _KurenaiVideo({super.key, required this.player, required this.fit});
  final KurenaiZPlayer player;
  final BoxFit fit;

  @override
  State<_KurenaiVideo> createState() => _KurenaiVideoState();
}

class _KurenaiVideoState extends State<_KurenaiVideo> {
  BoxFit? _applied;

  spyou.MpvResizeMode _mode(BoxFit fit) => switch (fit) {
    BoxFit.cover => spyou.MpvResizeMode.fill,
    BoxFit.fill => spyou.MpvResizeMode.stretch,
    _ => spyou.MpvResizeMode.fit,
  };

  @override
  Widget build(BuildContext context) {
    return ColoredBox(
      color: const Color(0xFF000000),
      child: FutureBuilder<spyou.MpvPlayer>(
        future: widget.player._ready,
        builder: (context, snap) {
          final p = snap.data;
          if (p == null) return const SizedBox.expand();
          if (_applied != widget.fit) {
            _applied = widget.fit;
            p.setResizeMode(_mode(widget.fit));
          }
          return spyou.MpvView(player: p, fit: widget.fit);
        },
      ),
    );
  }
}
