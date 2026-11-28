import 'package:flutter_test/flutter_test.dart';

import '../lib/models/collection.dart';
import '../lib/models/track.dart';
import '../lib/services/playlist_share.dart';

void main() {
  test('el QR guarda la playlist y la reconstruye', () {
    final tracks = List.generate(
      23,
      (i) => Track(
        id: 'video${i.toString().padLeft(2, '0')}',
        title: 'Canción número $i con un título bastante largo',
        artist: 'Artista de prueba',
        thumbnail: '',
        duration: 200 + i,
      ),
    );
    final original = MusicCollection(
      id: 'yt_playlist',
      name: 'Mis canciones',
      isAlbum: true,
      artist: 'Artista de prueba',
      coverUrl: 'https://i.ytimg.com/vi/video00/hq720.jpg',
      source: 'youtube',
      tracks: tracks,
    );

    final link = PlaylistShare.encode(original);
    final shared = PlaylistShare.decode('Mira esta lista: $link');

    expect(link.length, lessThan(1000));
    expect(shared, isNotNull);
    expect(shared!.name, original.name);
    expect(shared.isAlbum, isTrue);
    expect(shared.artist, original.artist);
    expect(shared.coverUrl, original.coverUrl);
    expect(shared.count, 23);
    expect(shared.tracks.first.title, tracks.first.title);
    expect(shared.tracks.first.duration, tracks.first.duration);
  });

  test('rechaza enlaces rotos o de otra app', () {
    final track = Track(
      id: 'abc',
      title: 'Título',
      artist: 'Artista',
      thumbnail: '',
      duration: 10,
    );
    final link = PlaylistShare.encode(
      MusicCollection(id: 'x', name: 'Lista', tracks: [track]),
    );
    expect(PlaylistShare.decode('https://otro-sitio.com/$link'), isNull);
    expect(PlaylistShare.decode('${link}recorte'), isNull);
  });
}
