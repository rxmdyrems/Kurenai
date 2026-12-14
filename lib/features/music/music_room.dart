import 'dart:async';

import 'package:flutter/foundation.dart';

import '../../core/di/injector.dart';
import '../auth/auth_cubit.dart';
import '../watch_together/model/room_state.dart';
import '../watch_together/watch_room_service.dart';
import 'music_player.dart';
import 'ytmusic_api.dart';

/// Listen-together for music.
///
/// Reuses the Watch Together transport (one Supabase Realtime channel per room
/// plus a `watch_rooms` row as the anchor), so a music room behaves like a
/// video room: the host's transport drives everyone, and a late joiner seeds
/// from the row. The room's `episodeId` carries the YouTube video id.
class MusicRoomController extends ChangeNotifier {
  MusicRoomController(this._player);

  final MusicPlayerController _player;
  WatchRoomService? _svc;

  RoomState? room;
  RoomRole role = RoomRole.none;
  List<RoomParticipant> participants = const [];
  String? error;

  StreamSubscription<RoomState>? _roomSub;
  StreamSubscription<void>? _partSub;
  Timer? _beat;
  String? _lastVideoId;
  bool _disposed = false;

  bool get isHost => role == RoomRole.host;
  bool get inRoom => room != null;
  String? get code => room?.code;

  String get _uid => sl<AuthCubit>().state.user?.id ?? '';
  String get _uname => sl<AuthCubit>().state.user?.name ?? 'Guest';
  int get _now => DateTime.now().millisecondsSinceEpoch;

  WatchRoomService get _service => _svc ??= sl<WatchRoomService>();

  /// Start a room with [track] as the first song. Returns the room code, or
  /// null when the user is not signed in.
  Future<String?> host(MusicTrack track) async {
    if (_uid.isEmpty) {
      error = 'Sign in to listen together.';
      notifyListeners();
      return null;
    }
    final initial = RoomState(
      code: '',
      hostId: _uid,
      hostName: _uname,
      hostAvatar: '',
      sourceId: 'music',
      sourceLabel: 'YouTube Music',
      showUrl: track.artist,
      showTitle: track.title,
      cover: track.thumbnail,
      episodeId: track.videoId,
      episodeNumber: null,
      episodeUrl: track.videoId,
      category: 'music',
      malId: null,
      tmdbId: null,
      positionMs: _player.position.inMilliseconds,
      playing: _player.playing,
      rate: 1,
      updatedAt: _now,
      status: 'active',
      mode: 'playing',
    );
    try {
      final created = await _service.createRoom(initial);
      room = created;
      role = RoomRole.host;
      _lastVideoId = track.videoId;
      _player.onUserAction = _broadcast;
      _subscribe(created.code);
      _startBeat();
      await _refreshParticipants(created.code);
      notifyListeners();
      return created.code;
    } catch (_) {
      error = 'Could not start the room. Check your connection.';
      notifyListeners();
      return null;
    }
  }

  /// Join [code]. Returns false when the room is missing, ended, or the user is
  /// signed out.
  Future<bool> join(String code) async {
    if (_uid.isEmpty) {
      error = 'Sign in to listen together.';
      notifyListeners();
      return false;
    }
    try {
      final r = await _service.getRoom(code.trim());
      if (r == null || r.status == 'ended') {
        error = 'That room does not exist.';
        notifyListeners();
        return false;
      }
      room = r;
      role = r.hostId == _uid ? RoomRole.host : RoomRole.client;
      _lastVideoId = r.episodeId;
      _player.onUserAction = isHost ? _broadcast : null;
      _subscribe(r.code);
      if (isHost) _startBeat();
      await _refreshParticipants(r.code);
      await _applyTrack(r, force: true);
      notifyListeners();
      return true;
    } catch (_) {
      error = 'Could not join the room. Check your connection.';
      notifyListeners();
      return false;
    }
  }

  Future<void> leave() async {
    final r = room;
    final code = r?.code;
    _beat?.cancel();
    _beat = null;
    _roomSub?.cancel();
    _roomSub = null;
    _partSub?.cancel();
    _partSub = null;
    _player.onUserAction = null;
    if (code != null) {
      try {
        if (isHost) {
          await _service.updateRoom(code, {'status': 'ended'});
        }
        await _service.removeParticipant(code, _uid);
        _service.closeChannel(code);
      } catch (_) {
        // Leaving must always succeed locally.
      }
    }
    room = null;
    role = RoomRole.none;
    participants = const [];
    _lastVideoId = null;
    if (!_disposed) notifyListeners();
  }

  void _subscribe(String code) {
    _roomSub?.cancel();
    _roomSub = _service.watchRoom(code).listen((r) {
      room = r;
      if (r.hostId == _uid && role != RoomRole.host) {
        role = RoomRole.host;
        _startBeat();
      } else if (r.hostId != _uid && role == RoomRole.host) {
        role = RoomRole.client;
        _beat?.cancel();
        _beat = null;
        _player.onUserAction = null;
      }
      if (!isHost) unawaited(_applyTrack(r));
      if (!_disposed) notifyListeners();
    });
    _partSub?.cancel();
    _partSub = _service.watchParticipants(code).listen((_) {
      unawaited(_refreshParticipants(code));
    });
  }

  Future<void> _refreshParticipants(String code) async {
    participants = await _service.listParticipants(code);
    if (!_disposed) notifyListeners();
  }

  Future<void> _applyTrack(RoomState r, {bool force = false}) async {
    if (r.episodeId.isEmpty) return;
    final track = MusicTrack(
      title: r.showTitle,
      videoId: r.episodeId,
      artist: r.showUrl,
      thumbnail: r.cover,
    );
    if (force || r.episodeId != _lastVideoId) {
      _lastVideoId = r.episodeId;
      await _player.loadRemote(track, shouldPlay: r.playing);
    }
    await _player.applyRemote(
      shouldPlay: r.playing,
      at: Duration(milliseconds: r.positionMs),
    );
  }

  void _startBeat() {
    _beat?.cancel();
    _beat = Timer.periodic(const Duration(seconds: 4), (_) {
      final code = room?.code;
      if (code == null || !isHost) return;
      _service.broadcastHostState(
        code,
        posMs: _player.position.inMilliseconds,
        rate: 1,
        playing: _player.playing,
      );
    });
  }

  /// Host: a transport action happened. Broadcast it now and write the anchor
  /// row so a late joiner lands on the same song and position.
  void _broadcast() {
    final r = room;
    final code = r?.code;
    final track = _player.current;
    if (r == null || code == null || track == null) return;
    final map = <String, dynamic>{
      ...r.toMap(),
      'episodeId': track.videoId,
      'episodeUrl': track.videoId,
      'showTitle': track.title,
      'showUrl': track.artist,
      'cover': track.thumbnail,
      'positionMs': _player.position.inMilliseconds,
      'playing': _player.playing,
      'updatedAt': _now,
    };
    final updated = RoomState.fromMap(map);
    room = updated;
    _lastVideoId = track.videoId;
    _service.broadcastHostState(
      code,
      posMs: updated.positionMs,
      rate: 1,
      playing: updated.playing,
    );
    unawaited(
      _service.updateRoom(code, {
        'content': map,
        'host_key': updated.hostId,
        'host_pos_ms': updated.positionMs,
        'host_rate': 1,
        'host_playing': updated.playing,
        'status': 'active',
      }),
    );
  }

  @override
  void dispose() {
    _disposed = true;
    _beat?.cancel();
    _roomSub?.cancel();
    _partSub?.cancel();
    _player.onUserAction = null;
    super.dispose();
  }
}
