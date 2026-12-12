import 'package:flutter_test/flutter_test.dart';
import 'package:kurenai/core/models/media_item.dart';
import 'package:kurenai/core/models/provider_info.dart';
import 'package:kurenai/core/zmode/metadata_provider_prefs.dart';
import 'package:kurenai/features/search/bloc/search_state.dart';
import 'package:kurenai/features/search/search_target.dart';

/// A result group for [sourceId] that arrived [arrival]th.
SourceResultGroup _group(String sourceId, {required int arrival}) =>
    SourceResultGroup(
      sourceId: sourceId,
      sourceName: sourceId,
      items: [
        MediaItem(
          id: 'id-$sourceId',
          title: 'Frieren',
          url: 'https://example.com/$sourceId',
          type: ProviderType.anime,
          sourceId: sourceId,
        ),
      ],
      arrivalIndex: arrival,
    );

void main() {
  test('catalogue rows lead a mixed search, sources keep their order', () {
    final state = SearchState().copyWith(
      groups: [
        _group('allanime', arrival: 0),
        _group(catalogueGroupId(PreferredProvider.tmdb), arrival: 2),
        _group('cs:AnimePahe', arrival: 1),
        _group(catalogueGroupId(PreferredProvider.anilist), arrival: 3),
      ],
    );
    expect(state.sortedVisibleGroups.map((g) => g.sourceId), [
      'meta:tmdb',
      'meta:anilist',
      'allanime',
      'cs:AnimePahe',
    ]);
  });

  test('a catalogue group id names its provider', () {
    expect(
      catalogueOfGroupId(catalogueGroupId(PreferredProvider.anilist)),
      PreferredProvider.anilist,
    );
    expect(catalogueOfGroupId('allanime'), isNull);
  });
}
