import 'package:flutter_test/flutter_test.dart';
import 'package:kurenai/features/music/ytmusic_api.dart';

void main() {
  test('MusicTrack keeps all metadata through save and restore', () {
    const t = MusicTrack(
      title: 'Song',
      videoId: 'abc123',
      artist: 'Artist',
      album: 'Album',
      artistId: 'UC123',
      albumId: 'MPRE123',
      releaseDate: '2020-01-02',
      year: 2020,
      trackNumber: 3,
      discNumber: 1,
      genre: 'Pop',
      description: 'About the song',
      duration: Duration(minutes: 3, seconds: 20),
      thumbnail: 'https://example.com/a.jpg',
    );
    final r = MusicTrack.fromMap(t.toMap());
    expect(r.title, 'Song');
    expect(r.videoId, 'abc123');
    expect(r.artistId, 'UC123');
    expect(r.albumId, 'MPRE123');
    expect(r.releaseDate, '2020-01-02');
    expect(r.year, 2020);
    expect(r.trackNumber, 3);
    expect(r.discNumber, 1);
    expect(r.genre, 'Pop');
    expect(r.description, 'About the song');
    expect(r.duration, const Duration(minutes: 3, seconds: 20));
    expect(r.key, 'v:abc123');
  });

  test('MusicCollection routes albums and artists to their own pages', () {
    const album = MusicCollection(
      browseId: 'MPREb_123',
      title: 'Album',
      kind: 'Album',
    );
    const artist = MusicCollection(
      browseId: 'UC123',
      title: 'Artist',
      kind: 'Artist',
    );
    const playlist = MusicCollection(
      browseId: 'OLAK5uy_x',
      title: 'Playlist',
      pageType: 'MUSIC_PAGE_TYPE_PLAYLIST',
    );
    expect(album.isAlbum, isTrue);
    expect(album.isArtist, isFalse);
    expect(artist.isArtist, isTrue);
    expect(artist.isAlbum, isFalse);
    expect(playlist.isAlbum, isFalse);
    expect(playlist.isArtist, isFalse);
  });

  test('copyWith preserves identifiers when editing text fields', () {
    const t = MusicTrack(
      title: 'Song',
      videoId: 'v1',
      artist: 'Artist',
      artistId: 'UC1',
      albumId: 'MPRE1',
    );
    final u = t.copyWith(title: 'New title', genre: 'Rock');
    expect(u.title, 'New title');
    expect(u.videoId, 'v1');
    expect(u.artistId, 'UC1');
    expect(u.albumId, 'MPRE1');
    expect(u.genre, 'Rock');
    expect(u.artist, 'Artist');
  });
}
