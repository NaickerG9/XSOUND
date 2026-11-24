import 'track.dart';

/// Álbum encontrado en YouTube Music.
///
/// Se usa tanto en los resultados de búsqueda (sin pistas) como en la pantalla
/// del álbum (con la lista completa de canciones).
class MusicAlbum {
  MusicAlbum({
    required this.browseId,
    required this.name,
    this.artist = '',
    this.year = 0,
    this.coverUrl = '',
    this.description = '',
    this.tracks = const [],
  });

  final String browseId;
  final String name;
  final String artist;
  final int year;
  final String coverUrl;
  final String description;
  final List<Track> tracks;

  int get count => tracks.length;

  int get totalSeconds => tracks.fold(0, (sum, t) => sum + t.duration);

  String get durationLabel => formatDuration(Duration(seconds: totalSeconds));

  String get subtitle {
    final parts = <String>[
      if (artist.isNotEmpty) artist,
      if (year > 0) '$year',
      if (tracks.isNotEmpty) plural(tracks.length, 'canción', 'canciones'),
    ];
    return parts.join(' · ');
  }

  /// Id estable para guardarlo como colección (no duplica al volver a abrirlo).
  String get collectionId => 'yt_$browseId';
}
