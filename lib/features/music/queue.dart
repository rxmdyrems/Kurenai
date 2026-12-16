import 'ytmusic_api.dart';

/// The three queue kinds the player can hold.
///
/// [EmptyQueue] has no media. [ListQueue] is a fixed list (playlist, search
/// results, album). [YouTubeQueue] is dynamic: when playback reaches the end
/// of [items], the player asks InnerTube's `next` endpoint for the radio
/// continuation and appends the result.
sealed class MusicQueue {
  const MusicQueue();

  List<MusicTrack> get items;

  bool get isEmpty => items.isEmpty;
  bool get isNotEmpty => items.isNotEmpty;
  int get length => items.length;

  /// Stable kind name for persistence.
  String get kind;
}

final class EmptyQueue extends MusicQueue {
  const EmptyQueue();

  @override
  List<MusicTrack> get items => const [];

  @override
  String get kind => 'empty';
}

final class ListQueue extends MusicQueue {
  const ListQueue(this.items);

  @override
  final List<MusicTrack> items;

  @override
  String get kind => 'list';
}

final class YouTubeQueue extends MusicQueue {
  const YouTubeQueue({
    required this.seed,
    required this.items,
    this.playlistId,
  });

  /// The track the radio was started from. Used when [items] is empty.
  final MusicTrack seed;

  /// Current radio items (mutable so new pages can be appended).
  @override
  final List<MusicTrack> items;

  /// The InnerTube mix/playlist id, when YouTube returned one.
  final String? playlistId;

  @override
  String get kind => 'youtube';
}
