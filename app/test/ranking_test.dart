import 'package:flutter_test/flutter_test.dart';
import 'package:xsound/models/track.dart';
import 'package:xsound/services/track_ranking.dart';

Track song(
  String id,
  String title,
  String artist, {
  int duration = 210,
  bool verified = false,
}) => Track(
  id: id,
  title: title,
  artist: artist,
  thumbnail: '',
  duration: duration,
  isVerified: verified,
);

void main() {
  group('TrackRanking.rankSearch', () {
    test('el canal oficial va antes que un cover aunque encaje mejor', () {
      final ranked = TrackRanking.rankSearch('Bichote Anuel AA', [
        song('pirate', 'Anuel AA - BICHOTE (Cover Karaoke)', 'Karaokes Music'),
        song('official', 'BICHOTE', 'Anuel AA VEVO', verified: true),
      ]);
      expect(ranked.first.id, 'official');
      expect(ranked.last.id, 'pirate');
    });

    test('reconoce el canal original de la canción', () {
      expect(
        TrackRanking.isOfficialTrack(song('a', 'Mia', 'Bad Bunny VEVO')),
        isTrue,
      );
      expect(
        TrackRanking.isOfficialTrack(song('b', 'Mia cover', 'Random Music')),
        isFalse,
      );
    });

    test('un canal que solo dice Music no se cuenta como oficial', () {
      final ranked = TrackRanking.rankSearch('Bichote', [
        song('pirate', 'Bichote cover', 'Random Music'),
        song('official', 'Bichote', 'Anuel AA Records'),
      ]);
      expect(ranked.first.id, 'official');
      expect(TrackRanking.isOfficialChannel('Random Music'), isFalse);
      expect(TrackRanking.isOfficialChannel('Anuel AA Records'), isTrue);
    });

    test('quita duplicados y se queda con la mejor versión', () {
      final ranked = TrackRanking.rankSearch('Mia', [
        song('dupe-bad', 'Bad Bunny - MIA', 'Reupload', duration: 45),
        song('dupe-good', 'Bad Bunny - MIA', 'Bad Bunny VEVO'),
      ]);
      expect(ranked, hasLength(1));
      expect(ranked.first.id, 'dupe-good');
    });

    test('descarta clips y mixes de una hora', () {
      final ranked = TrackRanking.rankSearch('Mia', [
        song('short', 'Mia', 'Bad Bunny VEVO', duration: 22),
        song('long', 'Mia mix 1 hora', 'Bad Bunny VEVO', duration: 3900),
        song('good', 'Mia', 'Bad Bunny VEVO', duration: 210),
      ]);
      expect(ranked.first.id, 'good');
    });
  });

  group('recomendaciones', () {
    test('affinity prefiere el mismo artista y penaliza karaokes', () {
      final seed = song('seed', 'Mia', 'Bad Bunny');
      final same = song('same', 'Callaíta', 'Bad Bunny');
      final karaoke = song('karaoke', 'Mia karaoke', 'Karaokes Music');
      expect(
        TrackRanking.affinity(seed, same),
        greaterThan(TrackRanking.affinity(seed, karaoke)),
      );
    });

    test('pickSeeds reparte entre artistas distintos', () {
      final seeds = [
        song('a1', 'Uno', 'Feid'),
        song('a2', 'Dos', 'Feid'),
        song('b1', 'Tres', 'Karol G'),
        song('c1', 'Cuatro', 'Shakira'),
      ];
      final picked = TrackRanking.pickSeeds(seeds, 3);
      expect(picked.map((t) => t.id), ['a1', 'b1', 'c1']);
    });
  });
}
