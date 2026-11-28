import '../core/artists.dart';
import '../models/track.dart';

/// Reglas puras para ordenar resultados y recomendaciones.
///
/// Están separadas de YouTubeService para poder probarlas sin red y para que
/// búsqueda, radio y recomendaciones usen exactamente los mismos criterios.
class TrackRanking {
  const TrackRanking._();

  /// Normaliza texto para comparar ignorando acentos y ruido de YouTube.
  static String normalize(String value) => value
      .toLowerCase()
      .replaceAll(RegExp(r'\s*-\s*topic$'), '')
      .replaceAll(RegExp(r'[\[\(\{][^\]\)\}]*[\]\)\}]'), ' ')
      .replaceAll(RegExp(r'[^a-z0-9áéíóúñü ]'), ' ')
      .replaceAll(RegExp(r'\s+'), ' ')
      .trim();

  /// Ordena los resultados: oficiales primero, mejor coincidencia después y
  /// versiones piratas al final. Quita duplicados del mismo vídeo/artista.
  static List<Track> rankSearch(String query, List<Track> tracks) {
    final q = normalize(query);
    final tokens = q.split(' ').where((t) => t.length > 1).toSet();
    final best = <String, _Candidate>{};

    for (var i = 0; i < tracks.length; i++) {
      final track = tracks[i];
      final title = normalize(track.title);
      final artist = normalize(track.cleanArtist);
      if (title.isEmpty && artist.isEmpty) continue;

      final official = isOfficialChannel(track.artist) || track.isVerified;
      var score = _matchScore(q, tokens, title, artist);
      score += official ? 12 : 0;
      score -= piracyPenalty(track.title, track.artist);
      score += _durationScore(track.duration);

      final key = '$title|$artist';
      final previous = best[key];
      if (previous == null ||
          (official && !previous.official) ||
          (official == previous.official && score > previous.score)) {
        best[key] = _Candidate(track, score, official, i);
      }
    }

    final ranked = best.values.toList();
    ranked.sort((a, b) {
      final byOfficial = (b.official ? 1 : 0).compareTo(a.official ? 1 : 0);
      if (byOfficial != 0) return byOfficial;
      final byScore = b.score.compareTo(a.score);
      if (byScore != 0) return byScore;
      return a.index.compareTo(b.index);
    });
    return ranked.map((candidate) => candidate.track).toList();
  }

  /// Afinidad entre la semilla y una canción candidata para la radio.
  /// Se usa para ordenar cada pool de "relacionados" antes de mezclarlos.
  static double affinity(Track seed, Track candidate) {
    final seedArtist = normalize(seed.cleanArtist);
    final artist = normalize(candidate.cleanArtist);
    final seedTitle = normalize(seed.title);
    final title = normalize(candidate.title);
    if (seedArtist.isNotEmpty && seedArtist == artist) return 100;

    var score = 0.0;
    if (seedArtist.isNotEmpty && artist.contains(seedArtist)) score += 8;
    final artistHits = _sharedTokens(seedArtist, artist);
    score += artistHits * 3;
    score += _sharedTokens(seedTitle, title) * 1.5;
    if (isOfficialChannel(candidate.artist) || candidate.isVerified) score += 5;
    score -= piracyPenalty(candidate.title, candidate.artist);
    score += _durationScore(candidate.duration);
    return score;
  }

  /// Elige semillas de artistas distintos: tres canciones del mismo artista
  /// no dan variedad, aunque estén en recientes, me gusta y descargas.
  static List<Track> pickSeeds(List<Track> tracks, int count) {
    final picked = <Track>[];
    final ids = <String>{};
    final artists = <String>{};
    for (final track in tracks) {
      if (track.id.isEmpty || !ids.add(track.id)) continue;
      final artist = normalize(track.cleanArtist);
      if (artist.isNotEmpty && !artists.add(artist)) continue;
      picked.add(track);
      if (picked.length >= count) break;
    }
    // Si no hay suficientes artistas distintos, completamos con lo que haya.
    for (final track in tracks) {
      if (picked.length >= count) break;
      if (track.id.isEmpty || !ids.add(track.id)) continue;
      picked.add(track);
    }
    return picked;
  }

  /// Canal original, VEVO o sello verificado.
  static bool isOfficialTrack(Track track) =>
      track.isVerified || isOfficialChannel(track.artist);

  /// Canales de artista, VEVO o sello. "Music" suelto ya no cuenta: muchos
  /// canales de covers y karaokes lo usan y antes colaban como oficiales.
  static bool isOfficialChannel(String raw) {
    final channel = normalize(raw);
    if (channel.isEmpty) return false;
    if (KnownArtists.isVerified(raw)) return true;
    for (final mark in const [
      'topic',
      'vevo',
      'records',
      'recordings',
      'oficial',
      'official',
      'discos',
      'sello',
      'label',
    ]) {
      if (channel.contains(mark)) return true;
    }
    return false;
  }

  /// Subidas no oficiales típicas. Se penalizan, no se eliminan: el usuario
  /// puede querer una versión alternativa, pero nunca por encima del oficial.
  static int piracyPenalty(String title, String rawAuthor) {
    final text = '${normalize(title)} ${normalize(rawAuthor)}';
    var penalty = 0;
    for (final word in const [
      'cover',
      'karaoke',
      'parodia',
      'parody',
      'tributo',
      'tribute',
      'homenaje',
      'version piano',
      'reupload',
      'reaction',
      'reaccion',
    ]) {
      if (text.contains(word)) penalty += 12;
    }
    return penalty > 40 ? 40 : penalty;
  }

  static int _matchScore(
    String q,
    Set<String> tokens,
    String title,
    String artist,
  ) {
    if (q.isEmpty) return 0;
    var score = 0;
    if (title == q || artist == q) score += 12;
    if (title.startsWith(q) || artist.startsWith(q)) score += 5;
    if (title.contains(q)) score += 5;
    if (artist.contains(q)) score += 4;
    if (tokens.isNotEmpty) {
      final hits = tokens.where((t) => title.contains(t) || artist.contains(t));
      score += (hits.length / tokens.length * 8).round();
      if (tokens.every(title.contains) && tokens.every(artist.contains)) {
        score += 3;
      }
    }
    return score;
  }

  static int _sharedTokens(String a, String b) {
    if (a.isEmpty || b.isEmpty) return 0;
    final left = a.split(' ').where((t) => t.length > 2).toSet();
    final right = b.split(' ').where((t) => t.length > 2).toSet();
    return left.intersection(right).length;
  }

  static int _durationScore(int seconds) {
    if (seconds <= 0) return 0;
    if (seconds < 60 || seconds > 900) return -4;
    if (seconds >= 120 && seconds <= 420) return 2;
    if (seconds > 600) return -2;
    return 0;
  }
}

class _Candidate {
  const _Candidate(this.track, this.score, this.official, this.index);

  final Track track;
  final num score;
  final bool official;
  final int index;
}
