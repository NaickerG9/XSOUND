import 'package:flutter_test/flutter_test.dart';
import 'package:xsound/models/track.dart';

void main() {
  group('Track.cleanArtist', () {
    test('usa el artista real cuando YouTube pone el título como canal', () {
      const track = Track(
        id: '1',
        title: 'Perreo Pesau - Rauw Alejandro',
        artist: 'Perreo Pesau',
        thumbnail: '',
        duration: 180,
      );
      expect(track.cleanArtist, 'Rauw Alejandro');
      expect(track.displayTitle, 'Perreo Pesau');
    });

    test('también limpia el artista cuando viene delante del título', () {
      const track = Track(
        id: '2',
        title: 'Rauw Alejandro — Perreo Pesau',
        artist: 'Rauw Alejandro',
        thumbnail: '',
        duration: 180,
      );
      expect(track.cleanArtist, 'Rauw Alejandro');
      expect(track.displayTitle, 'Perreo Pesau');
    });

    test('no inventa artista si no hay datos claros', () {
      const track = Track(
        id: '3',
        title: 'Perreo Pesau',
        artist: 'YouTube',
        thumbnail: '',
        duration: 180,
      );
      expect(track.cleanArtist, '');
    });
  });
}
