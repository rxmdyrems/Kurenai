import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:hive/hive.dart';

import 'ytmusic_api.dart';

/// A user-made local playlist.
class MusicPlaylist {
  MusicPlaylist({
    required this.id,
    required this.name,
    List<MusicTrack>? tracks,
  }) : tracks = tracks ?? <MusicTrack>[];

  final String id;
  String name;
  final List<MusicTrack> tracks;

  Map<String, dynamic> toMap() => {
    'id': id,
    'name': name,
    'tracks': [for (final t in tracks) t.toMap()],
  };

  static MusicPlaylist fromMap(Map m) => MusicPlaylist(
    id: '${m['id'] ?? ''}',
    name: '${m['name'] ?? 'Playlist'}',
    tracks: [
      for (final t in (m['tracks'] as List? ?? const []))
        if (t is Map) MusicTrack.fromMap(t),
    ],
  );
}

/// Local music library: liked songs, play history, and user playlists.
///
/// Stored as one JSON blob in the `music_store` Hive box. Local-only on
/// purpose — it works signed out, and signed-in sync can be layered later.
class MusicStore extends ChangeNotifier {
  static const String boxName = 'music_store';
  static const String _key = 'library_v1';

  final List<MusicTrack> liked = [];
  final List<MusicTrack> history = [];
  final List<MusicTrack> library = [];
  final List<MusicTrack> speedDial = [];
  final List<MusicPlaylist> playlists = [];
  bool _loaded = false;

  static String keyOf(MusicTrack t) => t.key;

  Future<void> ensureLoaded() async {
    if (_loaded) return;
    _loaded = true;
    try {
      if (!Hive.isBoxOpen(boxName)) await Hive.openBox<dynamic>(boxName);
      final raw = Hive.box<dynamic>(boxName).get(_key);
      if (raw is String && raw.isNotEmpty) {
        final m = jsonDecode(raw) as Map<String, dynamic>;
        liked.addAll([
          for (final t in (m['liked'] as List? ?? const []))
            if (t is Map) MusicTrack.fromMap(t),
        ]);
        history.addAll([
          for (final t in (m['history'] as List? ?? const []))
            if (t is Map) MusicTrack.fromMap(t),
        ]);
        library.addAll([
          for (final t in (m['library'] as List? ?? const []))
            if (t is Map) MusicTrack.fromMap(t),
        ]);
        speedDial.addAll([
          for (final t in (m['speedDial'] as List? ?? const []))
            if (t is Map) MusicTrack.fromMap(t),
        ]);
        playlists.addAll([
          for (final p in (m['playlists'] as List? ?? const []))
            if (p is Map) MusicPlaylist.fromMap(p),
        ]);
      }
    } catch (_) {
      // Corrupt or unavailable storage: start empty, never block music.
    }
    notifyListeners();
  }

  Future<void> _save() async {
    try {
      if (!Hive.isBoxOpen(boxName)) await Hive.openBox<dynamic>(boxName);
      await Hive.box<dynamic>(boxName).put(
        _key,
        jsonEncode({
          'liked': [for (final t in liked) t.toMap()],
          'history': [for (final t in history) t.toMap()],
          'library': [for (final t in library) t.toMap()],
          'speedDial': [for (final t in speedDial) t.toMap()],
          'playlists': [for (final p in playlists) p.toMap()],
        }),
      );
    } catch (_) {
      /* best-effort */
    }
  }

  bool isLiked(MusicTrack t) => liked.any((e) => keyOf(e) == keyOf(t));

  Future<void> toggleLiked(MusicTrack t) async {
    await ensureLoaded();
    final i = liked.indexWhere((e) => keyOf(e) == keyOf(t));
    if (i >= 0) {
      liked.removeAt(i);
    } else {
      liked.insert(0, t);
    }
    notifyListeners();
    await _save();
  }

  bool inLibrary(MusicTrack t) =>
      library.any((e) => keyOf(e) == keyOf(t));

  Future<void> addToLibrary(MusicTrack t) async {
    await ensureLoaded();
    if (!library.any((e) => keyOf(e) == keyOf(t))) {
      library.insert(0, t);
      notifyListeners();
      await _save();
    }
  }

  Future<void> removeFromLibrary(MusicTrack t) async {
    await ensureLoaded();
    library.removeWhere((e) => keyOf(e) == keyOf(t));
    notifyListeners();
    await _save();
  }

  bool isPinnedToSpeedDial(MusicTrack t) =>
      speedDial.any((e) => keyOf(e) == keyOf(t));

  Future<void> toggleSpeedDial(MusicTrack t) async {
    await ensureLoaded();
    final i = speedDial.indexWhere((e) => keyOf(e) == keyOf(t));
    if (i >= 0) {
      speedDial.removeAt(i);
    } else {
      speedDial.insert(0, t);
    }
    notifyListeners();
    await _save();
  }

  Future<void> editTrack(MusicTrack oldTrack, MusicTrack newTrack) async {
    await ensureLoaded();
    for (final list in [liked, history, library, speedDial]) {
      final i = list.indexWhere((e) => keyOf(e) == keyOf(oldTrack));
      if (i >= 0) list[i] = newTrack;
    }
    for (final p in playlists) {
      final i = p.tracks.indexWhere((e) => keyOf(e) == keyOf(oldTrack));
      if (i >= 0) p.tracks[i] = newTrack;
    }
    notifyListeners();
    await _save();
  }

  Future<void> recordHistory(MusicTrack t) async {
    await ensureLoaded();
    history.removeWhere((e) => keyOf(e) == keyOf(t));
    history.insert(0, t);
    if (history.length > 80) history.length = 80;
    notifyListeners();
    await _save();
  }

  MusicPlaylist createPlaylist(String name) {
    final p = MusicPlaylist(
      id: DateTime.now().microsecondsSinceEpoch.toString(),
      name: name.trim().isEmpty ? 'New playlist' : name.trim(),
    );
    playlists.insert(0, p);
    notifyListeners();
    unawaitedSave();
    return p;
  }

  void unawaitedSave() {
    _save();
  }

  Future<void> renamePlaylist(String id, String name) async {
    await ensureLoaded();
    for (final p in playlists) {
      if (p.id == id && name.trim().isNotEmpty) p.name = name.trim();
    }
    notifyListeners();
    await _save();
  }

  Future<void> deletePlaylist(String id) async {
    await ensureLoaded();
    playlists.removeWhere((p) => p.id == id);
    notifyListeners();
    await _save();
  }

  Future<void> addToPlaylist(String playlistId, MusicTrack track) async {
    await ensureLoaded();
    for (final p in playlists) {
      if (p.id == playlistId &&
          !p.tracks.any((e) => keyOf(e) == keyOf(track))) {
        p.tracks.add(track);
      }
    }
    notifyListeners();
    await _save();
  }

  Future<void> removeFromPlaylist(String playlistId, MusicTrack track) async {
    await ensureLoaded();
    for (final p in playlists) {
      if (p.id == playlistId) {
        p.tracks.removeWhere((e) => keyOf(e) == keyOf(track));
      }
    }
    notifyListeners();
    await _save();
  }

  /// Insert or replace a playlist (account library sync / Spotify import).
  Future<MusicPlaylist> upsertPlaylist(
    String id,
    String name,
    List<MusicTrack> tracks,
  ) async {
    await ensureLoaded();
    final existing = playlists.indexWhere((p) => p.id == id);
    final p = MusicPlaylist(id: id, name: name, tracks: List.of(tracks));
    if (existing >= 0) {
      playlists[existing] = p;
    } else {
      playlists.insert(0, p);
    }
    notifyListeners();
    await _save();
    return p;
  }

  /// Merge [tracks] into liked songs; returns how many were new.
  Future<int> mergeLiked(List<MusicTrack> tracks) async {
    await ensureLoaded();
    var added = 0;
    for (final t in tracks) {
      if (!liked.any((e) => keyOf(e) == keyOf(t))) {
        liked.add(t);
        added++;
      }
    }
    if (added > 0) {
      notifyListeners();
      await _save();
    }
    return added;
  }
}
