import 'package:flutter/material.dart';

import '../core/artists.dart';

/// Modelo de una canción. Inmutable: el estado (me gusta, descarga) vive
/// en el LibraryStore usando el id como clave.
class Track {
  final String id;
  final String title;
  final String artist;
  final String thumbnail;

  /// Portada animada (WebP) si YouTube la ofrece para este video.
  final String animatedThumbnail;

  /// Canal del artista (para abrir su perfil con discografía).
  final String channelId;

  /// Si el artista/canal está verificado en YouTube.
  final bool isVerified;
  final int duration; // segundos
  final int? views;

  const Track({
    required this.id,
    required this.title,
    required this.artist,
    required this.thumbnail,
    this.animatedThumbnail = '',
    this.channelId = '',
    this.isVerified = false,
    required this.duration,
    this.views,
  });

  factory Track.fromJson(Map<String, dynamic> json) => Track(
    id: json['id'] as String,
    title: (json['title'] ?? 'Sin título') as String,
    artist: (json['artist'] ?? json['uploader'] ?? '') as String,
    thumbnail: (json['thumbnail'] ?? '') as String,
    animatedThumbnail: (json['animated'] ?? '') as String,
    channelId: (json['channelId'] ?? '') as String,
    isVerified: (json['isVerified'] as bool?) ?? false,
    duration: (json['duration'] as num?)?.toInt() ?? 0,
    views: (json['views'] as num?)?.toInt(),
  );

  Map<String, dynamic> toJson() => {
    'id': id,
    'title': title,
    'artist': artist,
    'thumbnail': thumbnail,
    'animated': animatedThumbnail,
    'channelId': channelId,
    'isVerified': isVerified,
    'duration': duration,
    'views': views,
  };

  String get durationLabel =>
      formatDuration(duration > 0 ? Duration(seconds: duration) : null);

  String get sourceUrl => 'https://www.youtube.com/watch?v=$id';

  /// "Daft Punk - Get Lucky" -> artista/título mas limpios para mostrar.
  ///
  /// Si YouTube da como autor el título de la canción y el artista real está
  /// en el otro lado del guion, preferimos el nombre del artista. Si no hay
  /// forma de identificar al dueño, no inventamos uno.
  String get cleanArtist {
    final parts = _titleParts;
    final who = artist.trim();
    final whoName = KnownArtists.normalize(who);

    if (parts != null) {
      final left = parts.$1;
      final right = parts.$2;
      final leftName = KnownArtists.normalize(left);
      final rightName = KnownArtists.normalize(right);
      final leftKnown = KnownArtists.isVerified(left);
      final rightKnown = KnownArtists.isVerified(right);

      if (whoName.isNotEmpty && whoName != 'youtube') {
        if (leftName == whoName) {
          if (rightKnown && !leftKnown) return right;
          return left;
        }
        if (rightName == whoName) {
          if (leftKnown && !rightKnown) return left;
          return right;
        }
        // El autor no coincide con ningún lado: suele ser el canal.
        if (leftKnown && !rightKnown) return left;
        if (rightKnown && !leftKnown) return right;
        return who;
      }

      if (leftKnown && !rightKnown) return left;
      if (rightKnown && !leftKnown) return right;
      return left;
    }

    if (who.isNotEmpty && whoName != 'youtube') return who;
    return '';
  }

  /// Título para mostrar: quita el nombre del artista que a veces YouTube
  /// antepone o añade con un guion. "Perreo Pesau - Rauw Alejandro" -> "Perreo Pesau".
  String get displayTitle {
    final parts = _titleParts;
    if (parts == null) return title;
    final left = parts.$1;
    final right = parts.$2;
    final who = cleanArtist.trim();
    final whoName = KnownArtists.normalize(who);
    final leftName = KnownArtists.normalize(left);
    final rightName = KnownArtists.normalize(right);

    if (whoName.isNotEmpty) {
      if (leftName == whoName && right.isNotEmpty) return right;
      if (rightName == whoName && left.isNotEmpty) return left;
    }
    return title;
  }

  (String, String)? get _titleParts {
    const separators = [' - ', ' – ', ' | ', ' — '];
    for (final sep in separators) {
      final i = title.indexOf(sep);
      if (i > 0 && i < 80) {
        final left = title.substring(0, i).trim();
        final right = title.substring(i + sep.length).trim();
        if (left.isNotEmpty && right.isNotEmpty) return (left, right);
      }
    }
    return null;
  }

  /// Artista y título "limpios" (sin "Official Video", "ft.", corchetes...).
  /// Se usan para buscar la letra y para las recomendaciones.
  (String, String) get lyricParts {
    var raw = title
        .replaceAll(RegExp(r'[\(\[][^\)\]]*[\)\]]'), ' ')
        .replaceAll(
          RegExp(
            r'\s+(?:ft\.?|feat\.?|featuring|prod\.?)\s+.*$',
            caseSensitive: false,
          ),
          ' ',
        )
        .replaceAll(RegExp(r'\s{2,}'), ' ')
        .trim();
    var who = artist.trim();
    if (who.toLowerCase() == 'youtube') who = '';

    final match = RegExp(r'\s+[-–—]\s+').firstMatch(raw);
    if (match != null && match.start > 0 && match.start < 60) {
      final left = raw.substring(0, match.start).trim();
      final right = raw.substring(match.start + match[0]!.length).trim();
      if (left.isEmpty || right.isEmpty)
        return (who.isEmpty ? cleanArtist : who, raw);
      if (who.isNotEmpty && _sameName(left, who)) return (who, right);
      return (left, right);
    }
    raw = raw.replaceAll(RegExp(r'\s*[-–—]\s*$'), '').trim();
    return (who.isEmpty ? cleanArtist : who, raw);
  }

  static bool _sameName(String a, String b) {
    final x = a.toLowerCase().trim();
    final y = b.toLowerCase().trim();
    return x == y || x.contains(y) || y.contains(x);
  }

  @override
  bool operator ==(Object other) => other is Track && other.id == id;

  @override
  int get hashCode => id.hashCode;
}

String formatDuration(Duration? d) {
  if (d == null || d.inMilliseconds <= 0) return '0:00';
  final h = d.inHours;
  final m = d.inMinutes.remainder(60);
  final s = d.inSeconds.remainder(60);
  if (h > 0)
    return '$h:${m.toString().padLeft(2, '0')}:${s.toString().padLeft(2, '0')}';
  return '$m:${s.toString().padLeft(2, '0')}';
}

String plural(int n, String singular, String many) =>
    '$n ${n == 1 ? singular : many}';

String formatBytes(int bytes) {
  if (bytes <= 0) return '0 MB';
  if (bytes < 1024 * 1024) return '${(bytes / 1024).toStringAsFixed(0)} KB';
  if (bytes < 1024 * 1024 * 1024)
    return '${(bytes / (1024 * 1024)).toStringAsFixed(1)} MB';
  return '${(bytes / (1024 * 1024 * 1024)).toStringAsFixed(2)} GB';
}

String formatCount(int? n) {
  if (n == null || n <= 0) return '';
  if (n >= 1000000000) return '${(n / 1000000000).toStringAsFixed(1)} mil M';
  if (n >= 1000000) return '${(n / 1000000).toStringAsFixed(1)} M';
  if (n >= 1000) return '${(n / 1000).toStringAsFixed(1)} mil';
  return '$n';
}

enum DownloadStatus { none, queued, downloading, done, error }

class DownloadInfo {
  final DownloadStatus status;
  final double progress;
  final String? path;
  final int? sizeBytes;
  final String? error;

  const DownloadInfo({
    this.status = DownloadStatus.none,
    this.progress = 0,
    this.path,
    this.sizeBytes,
    this.error,
  });

  bool get isDone => status == DownloadStatus.done && path != null;
  bool get isBusy =>
      status == DownloadStatus.queued || status == DownloadStatus.downloading;

  DownloadInfo copyWith({
    DownloadStatus? status,
    double? progress,
    String? path,
    int? sizeBytes,
    String? error,
  }) => DownloadInfo(
    status: status ?? this.status,
    progress: progress ?? this.progress,
    path: path ?? this.path,
    sizeBytes: sizeBytes ?? this.sizeBytes,
    error: error ?? this.error,
  );
}

/// Genero / acceso rapido para la pantalla de buscar.
class GenreTile {
  final String label;
  final String query;
  final Color color;
  const GenreTile(this.label, this.query, this.color);
}

const kGenres = <GenreTile>[
  GenreTile('Pop', 'pop hits en español', Color(0xFFDC148C)),
  GenreTile('Reggaetón', 'reggaeton exitos', Color(0xFF1E3264)),
  GenreTile('Rock', 'rock clasico en español', Color(0xFFE8115B)),
  GenreTile('Hip Hop', 'hip hop latino', Color(0xFFBA5D07)),
  GenreTile('Electrónica', 'electronic dance music', Color(0xFF158A08)),
  GenreTile('Chill', 'chill lofi beats', Color(0xFF477D95)),
  GenreTile('Éxitos', 'exitos del momento 2026', Color(0xFF8D67AB)),
  GenreTile('Entrenar', 'workout motivation music', Color(0xFFE13300)),
  GenreTile('Romántico', 'baladas romanticas', Color(0xFF8C1932)),
  GenreTile('Indie', 'indie pop 2026', Color(0xFF503750)),
  GenreTile('Cumbia', 'cumbia sonidera', Color(0xFFB02897)),
  GenreTile('Para dormir', 'sleep ambient music', Color(0xFF1E3264)),
];

/// Barandas de la pantalla de inicio: cada una es una búsqueda de YouTube.
class ShelfDef {
  final String title;
  final String query;
  const ShelfDef(this.title, this.query);
}

const kShelves = <ShelfDef>[
  ShelfDef('Éxitos del momento', 'exitos del momento 2026'),
  ShelfDef('Reggaetón para todos', 'reggaeton exitos 2026'),
  ShelfDef('Pop en español', 'pop en español exitos'),
  ShelfDef('Rock de siempre', 'rock clasicos en español'),
  ShelfDef('Modo chill', 'lofi chill beats'),
  ShelfDef('Para entrenar', 'workout music motivation'),
  ShelfDef('Indie y alternativo', 'indie pop mix'),
  ShelfDef('Nostalgia 2000s', 'hits 2000s pop'),
];
