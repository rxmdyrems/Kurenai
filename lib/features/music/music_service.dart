import 'dart:async';

import 'package:audio_service/audio_service.dart';
import 'package:audio_session/audio_session.dart';

import '../tts/system_tts.dart';
import 'music_player.dart';

/// Bridges the music player to the app's foreground audio service.
///
/// Kurenai already initialises one `audio_service` handler for novel
/// read-aloud. That same handler is reused here: while a song plays it holds
/// the foreground notification with play/pause/next/previous/stop controls,
/// keeps the process alive through backgrounding and screen lock, and routes
/// media-button and lockscreen commands back to [MusicPlayerController].
class MusicPlaybackService {
  MusicPlaybackService._();

  static final MusicPlaybackService instance = MusicPlaybackService._();

  bool _started = false;

  Future<void> attach(MusicPlayerController player) async {
    if (_started) return;
    _started = true;
    try {
      final handler = await SystemTts.instance();
      handler.bindMusic(
        MusicAudioControls(
          play: () => player.resume(),
          pause: () => player.pause(),
          next: () => player.next(),
          previous: () => player.previous(),
          stop: () => player.stop(),
          seek: (d) => player.seek(d),
        ),
      );
      player.addListener(() => _publish(handler, player));
      _publish(handler, player);
      try {
        final session = await AudioSession.instance;
        await session.configure(const AudioSessionConfiguration.music());
        session.interruptionEventStream.listen((event) {
          if (!event.begin) return;
          if (event.type == AudioInterruptionType.duck) {
            // Keep playing softly on a short notification sound.
            return;
          }
          unawaited(player.pause());
        });
        session.becomingNoisyEventStream.listen((_) {
          // Headphones unplugged / Bluetooth lost.
          unawaited(player.pause());
        });
      } catch (_) {
        // Audio focus is best-effort; playback still works.
      }
    } catch (_) {
      // The notification service is optional; the player still plays.
    }
  }

  void _publish(SystemTts handler, MusicPlayerController player) {
    final t = player.current;
    if (t == null) {
      handler.clearMusic();
      return;
    }
    handler.publishMusic(
      item: MediaItem(
        id: t.key,
        title: t.title,
        artist: t.artist.isEmpty ? 'YouTube Music' : t.artist,
        album: t.album.isEmpty ? null : t.album,
        artUri: t.thumbnail.isEmpty ? null : Uri.tryParse(t.thumbnail),
        duration: player.duration > Duration.zero
            ? player.duration
            : t.duration,
      ),
      playing: player.playing,
      loading: player.loading,
      position: player.position,
      buffered: player.duration,
    );
  }
}
