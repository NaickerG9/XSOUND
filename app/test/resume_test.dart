import 'package:flutter_test/flutter_test.dart';
import 'package:xsound/models/track.dart';
import 'package:xsound/services/library_store.dart';

const _track = Track(
  id: 'resume-1',
  title: 'Perreo Pesau',
  artist: 'Rauw Alejandro',
  thumbnail: '',
  duration: 210,
);

void main() {
  group('Memoria de escucha', () {
    test('guarda, recupera y olvida el punto exacto', () {
      final library = LibraryStore();
      expect(library.resumeEnabled, isTrue);
      expect(library.resumeSecondsFor(_track.id), isNull);

      library.saveResumePoint(_track, 75);
      expect(library.hasResume(_track.id), isTrue);
      expect(library.resumeSecondsFor(_track.id), 75);
      expect(library.resumePoints.single.track.title, 'Perreo Pesau');

      library.clearResumePoint(_track.id);
      expect(library.hasResume(_track.id), isFalse);
      library.dispose();
    });

    test('no guarda los primeros segundos ni al desactivarla', () {
      final library = LibraryStore();
      library.saveResumePoint(_track, 5);
      expect(library.hasResume(_track.id), isFalse);

      library.saveResumePoint(_track, 90);
      expect(library.hasResume(_track.id), isTrue);
      library.setResumeEnabled(false);
      expect(library.resumeEnabled, isFalse);
      expect(library.hasResume(_track.id), isFalse);
      library.dispose();
    });
  });
}
