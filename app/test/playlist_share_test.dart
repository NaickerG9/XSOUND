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

  test('una playlist pequeña cabe en un solo QR', () {
    final collection = MusicCollection(
      id: 'x',
      name: 'Cortita',
      tracks: List.generate(
        5,
        (i) => Track(
          id: 'video$i',
          title: 'Canción $i',
          artist: 'Artista',
          thumbnail: '',
          duration: 120,
        ),
      ),
    );
    final links = PlaylistShare.qrLinks(collection);
    expect(links.length, 1);
    expect(PlaylistShare.decode(links.single), isNotNull);
  });

  test('una playlist grande se parte en QRs legibles y se recompone', () {
    final tracks = List.generate(
      220,
      (i) => Track(
        id: 'video${i.toString().padLeft(3, '0')}',
        title: 'Canción número $i con un título bastante largo',
        artist: 'Artista de prueba con nombre largo',
        thumbnail: '',
        duration: 200 + i,
      ),
    );
    final original = MusicCollection(
      id: 'spotify',
      name: 'Playlist importada de Spotify',
      source: 'spotify',
      tracks: tracks,
    );

    final links = PlaylistShare.qrLinks(original);
    expect(links.length, greaterThan(1));
    for (final link in links) {
      expect(link.length, lessThanOrEqualTo(PlaylistShare.qrMaxChars));
      expect(PlaylistShare.decode(link), isNull);
    }

    final collected = <String, List<String?>>{};
    for (final link in links) {
      final chunk = PlaylistShare.parseChunk(link);
      expect(chunk, isNotNull);
      final parts = collected.putIfAbsent(
        chunk!.key,
        () => List<String?>.filled(chunk.total, null),
      );
      parts[chunk.part - 1] = chunk.data;
    }

    final shared = PlaylistShare.decodeCollected(
      collected,
      collected.keys.single,
    );
    expect(shared, isNotNull);
    expect(shared!.name, original.name);
    expect(shared.count, tracks.length);
    expect(shared.tracks.last.title, tracks.last.title);
  });
}
