import 'track.dart';

/// Playlist o álbum guardado en la biblioteca.
///
/// Un mismo modelo sirve para las dos cosas: `isAlbum` solo cambia cómo se
/// presenta (álbum = colección con artista y portada propia, playlist = lista
/// que crea el usuario o que viene de Spotify).
class MusicCollection {
  MusicCollection({
    required this.id,
    required this.name,
    this.isAlbum = false,
    this.description = '',
    this.artist = '',
    this.coverUrl = '',
    this.source = 'local',
    List<Track>? tracks,
    int? createdAt,
  }) : tracks = tracks ?? <Track>[],
       createdAt = createdAt ?? DateTime.now().millisecondsSinceEpoch;

  final String id;
  String name;
  bool isAlbum;
  String description;
  String artist;
  String coverUrl;

  /// 'local' | 'spotify' | 'youtube'
  String source;
  final List<Track> tracks;
  final int createdAt;

  static const _albumGlyphs = [
    '#1DB954',
    '#8E44AD',
    '#E8115B',
    '#0E7490',
    '#B45309',
  ];

  int get count => tracks.length;

  int get totalSeconds => tracks.fold(0, (sum, t) => sum + t.duration);

  String get durationLabel => formatDuration(Duration(seconds: totalSeconds));

  String get subtitle {
    final who = artist.isNotEmpty ? artist : (isAlbum ? 'Álbum' : 'Playlist');
    if (count == 0) return '$who · vacío';
    return '$who · ${plural(count, 'canción', 'canciones')} · $durationLabel';
  }

  String get cover {
    if (coverUrl.isNotEmpty) return coverUrl;
    for (final t in tracks) {
      if (t.thumbnail.isNotEmpty) return t.thumbnail;
    }
    return '';
  }

  bool contains(String trackId) => tracks.any((t) => t.id == trackId);

  Map<String, dynamic> toJson() => {
    'id': id,
    'name': name,
    'isAlbum': isAlbum,
    'description': description,
    'artist': artist,
    'coverUrl': coverUrl,
    'source': source,
    'createdAt': createdAt,
    'tracks': tracks.map((t) => t.toJson()).toList(),
  };

  factory MusicCollection.fromJson(Map<String, dynamic> json) =>
      MusicCollection(
        id: '${json['id']}',
        name: '${json['name'] ?? 'Sin nombre'}',
        isAlbum: json['isAlbum'] as bool? ?? false,
        description: '${json['description'] ?? ''}',
        artist: '${json['artist'] ?? ''}',
        coverUrl: '${json['coverUrl'] ?? ''}',
        source: '${json['source'] ?? 'local'}',
        createdAt: (json['createdAt'] as num?)?.toInt(),
        tracks: [
          for (final item in (json['tracks'] as List? ?? const []))
            if (item is Map) Track.fromJson(Map<String, dynamic>.from(item)),
        ],
      );

  /// Color estable para la portada generada cuando no hay imagen.
  static int paletteIndex(String id) =>
      id.codeUnits.fold<int>(7, (a, b) => (a * 31 + b) & 0x7fffffff) %
      _albumGlyphs.length;
}
