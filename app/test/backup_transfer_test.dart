import 'package:flutter_test/flutter_test.dart';
import 'package:xsound/models/track.dart';
import 'package:xsound/services/backup_service.dart';
import 'package:xsound/services/library_store.dart';

/// El respaldo debe poder llevarse a otro dispositivo y fusionarse sin
/// duplicar canciones ni listas.
void main() {
  Track demo(String id, String title) => Track(
    id: id,
    title: title,
    artist: 'Artista de prueba',
    thumbnail: '',
    duration: 200,
  );

  test('exportar e importar respaldo no duplica la biblioteca', () {
    final origin = LibraryStore();
    origin.toggleLike(demo('t1', 'Uno'));
    origin.toggleLike(demo('t2', 'Dos'));
    origin.createCollection(
      name: 'Viaje',
      source: 'local',
      tracks: [demo('t1', 'Uno'), demo('t3', 'Tres')],
    );
    origin.addSearch('daft punk');

    final payload = origin.exportBackup();
    expect(payload['format'], BackupService.currentFormat);
    expect(payload['version'], 1);
    expect(payload['liked'], hasLength(2));
    expect(payload['collections'], hasLength(1));

    final destination = LibraryStore();
    destination.toggleLike(demo('t1', 'Uno'));
    destination.createCollection(
      name: 'Viaje',
      source: 'local',
      tracks: [demo('t1', 'Uno')],
    );

    final added = destination.importBackup(payload);
    expect(added, 2); // t2 en Me gusta + t3 en la playlist
    expect(destination.liked, hasLength(2));
    expect(destination.collections, hasLength(1));
    expect(
      destination
          .collectionById(destination.collections.single.id)!
          .tracks
          .map((t) => t.id),
      containsAll(<String>['t1', 't3']),
    );
    expect(destination.recentSearches, contains('daft punk'));

    // Volver a importar el mismo archivo no añade nada.
    expect(destination.importBackup(payload), 0);
    expect(destination.liked, hasLength(2));
    expect(destination.collections.single.tracks, hasLength(2));
  });

  test('se acepta el formato antiguo xsound-link', () {
    final payload = {
      'format': 'xsound-link',
      'version': 1,
      'liked': [demo('t1', 'Uno').toJson()],
      'collections': [],
      'searches': [],
    };
    final library = LibraryStore();
    expect(library.importBackup(payload), 1);
    expect(library.liked.single.id, 't1');
  });
}
