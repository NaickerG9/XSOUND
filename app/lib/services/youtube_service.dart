import 'dart:async';
import 'dart:io';

import 'package:dio/dio.dart';
import 'package:youtube_explode_dart/youtube_explode_dart.dart';

import '../core/artists.dart';
import '../models/album.dart';
import '../models/track.dart';
import 'vision_client.dart';

class YouTubeException implements Exception {
  final String message;
  YouTubeException(this.message);
  @override
  String toString() => message;
}

/// Acceso directo a YouTube desde el telefono: busca canciones, resuelve el
/// audio (m4a) y descarga portadas. No necesita ningun servidor en el PC.
class YouTubeService {
  final YoutubeExplode _yt = YoutubeExplode();
  final VisionClient _vision = VisionClient();
  final Dio _dio = Dio(
    BaseOptions(
      connectTimeout: const Duration(seconds: 10),
      receiveTimeout: const Duration(seconds: 45),
    ),
  );

  final Map<String, List<Track>> _searchCache = {};
  final Map<String, int> _searchTime = {};
  final Map<String, Uri> _streamCache = {};
  final Map<String, int> _streamTime = {};

  static const _searchTtl = Duration(minutes: 10);
  static const _streamTtl = Duration(minutes: 40);

  bool _online = true;
  int _latencyMs = 0;
  bool _closed = false;

  bool get online => _online;
  int get latencyMs => _latencyMs;

  /// Las URLs de YouTube caducan. Si AVFoundation las rechaza, descartamos la
  /// guardada y resolvemos una nueva antes de mostrar un error al usuario.
  void invalidateStream(String videoId) {
    _streamCache.remove(videoId);
    _streamTime.remove(videoId);
  }

  /// Comprueba que haya internet (y que YouTube responda).
  ///
  /// Reintenta un par de veces: al abrir la app la red del telefono puede
  /// tardar un instante en estar lista y no queremos avisar de "sin conexion"
  /// por un fallo puntual.
  Future<bool> ping() async {
    for (var attempt = 0; attempt < 3; attempt++) {
      final sw = Stopwatch()..start();
      try {
        final res = await _dio.head<void>(
          'https://www.youtube.com/',
          options: Options(
            receiveTimeout: const Duration(seconds: 6),
            validateStatus: (code) => code != null && code < 500,
          ),
        );
        _latencyMs = sw.elapsedMilliseconds;
        _online = (res.statusCode ?? 0) < 500;
        if (_online) return true;
      } catch (_) {
        _latencyMs = sw.elapsedMilliseconds;
      }
      if (attempt < 2) {
        await Future<void>.delayed(const Duration(milliseconds: 700));
      }
    }
    _online = false;
    return false;
  }

  /// Comprobacion rapida de red (DNS). Sirve para no dejar al reproductor
  /// esperando 30 segundos cuando el telefono esta sin internet.
  Future<bool> quickReachable() async {
    try {
      final result = await InternetAddress.lookup('www.youtube.com')
          .timeout(const Duration(milliseconds: 2500));
      return result.isNotEmpty;
    } catch (_) {
      return false;
    }
  }

  Future<List<Track>> search(
    String query, {
    int limit = 20,
    bool fresh = false,
  }) async {
    final q = query.trim();
    if (q.isEmpty) return const [];
    final key = '${q.toLowerCase()}|$limit';
    final cachedAt = _searchTime[key];
    final cached = _searchCache[key];
    if (!fresh &&
        cached != null &&
        cachedAt != null &&
        DateTime.now().millisecondsSinceEpoch - cachedAt <
            _searchTtl.inMilliseconds) {
      return cached;
    }

    final sw = Stopwatch()..start();
    Object? error;
    try {
      final items = await _vision.search(q, limit: limit);
      final tracks = _rankResults(q, items.map(_fromSearch).toList());
      _latencyMs = sw.elapsedMilliseconds;
      _online = true;
      _searchCache[key] = tracks;
      _searchTime[key] = DateTime.now().millisecondsSinceEpoch;
      return tracks;
    } catch (e) {
      error = e;
    }

    // Respaldo: la libreria clasica, por si YouTube cambia algo.
    try {
      final results = await _yt.search.search(q);
      final tracks = <Track>[];
      for (final video in results.take(limit)) {
        if (video.isLive) continue;
        tracks.add(_toTrack(video));
      }
      final ranked = _rankResults(q, tracks);
      tracks
        ..clear()
        ..addAll(ranked);
      if (tracks.isEmpty) {
        throw YouTubeException('No encontramos canciones para esa búsqueda.');
      }
      _latencyMs = sw.elapsedMilliseconds;
      _online = true;
      _searchCache[key] = tracks;
      _searchTime[key] = DateTime.now().millisecondsSinceEpoch;
      return tracks;
    } catch (_) {
      _online = false;
      throw YouTubeException(
        _friendly(error, fallback: 'No se pudo buscar en YouTube.'),
      );
    }
  }

  /// Quita duplicados y pone delante la versión del canal oficial o de la
  /// disquera. Las subidas piratas (covers, karaokes, parodias, canales
  /// reupload) van después, aunque coincidan mejor con el texto buscado.
  /// Es trabajo ligero (decenas de resultados), se hace antes de cachear.
  List<Track> _rankResults(String query, List<Track> tracks) {
    final q = _normalize(query);
    // clave -> mejor candidato encontrado. Así el duplicado oficial gana al
    // pirata que viniera primero en la respuesta de YouTube.
    final best = <String, (Track track, bool official, int score, int index)>{};
    for (var i = 0; i < tracks.length; i++) {
      final track = tracks[i];
      final title = _normalize(track.title);
      final artist = _normalize(track.cleanArtist);
      final key = '$title|$artist';
      var score = 0;
      if (title == q || artist == q) score += 8;
      if (title.contains(q)) score += 4;
      if (artist.contains(q)) score += 3;
      for (final token in q.split(' ')) {
        if (token.length < 2) continue;
        if (title.contains(token)) score++;
        if (artist.contains(token)) score++;
      }
      final official = track.isVerified || _officialChannel(track.artist);
      final piracy = _piracyPenalty(track.title, track.artist);
      score += official ? 14 : 0;
      score -= piracy;
      final previous = best[key];
      if (previous == null ||
          (official && !previous.$2) ||
          (official == previous.$2 && score > previous.$3)) {
        best[key] = (track, official, score, i);
      }
    }
    final scored = best.values.toList();
    scored.sort((a, b) {
      final byOfficial = (b.$2 ? 1 : 0).compareTo(a.$2 ? 1 : 0);
      if (byOfficial != 0) return byOfficial;
      final byScore = b.$3.compareTo(a.$3);
      return byScore != 0 ? byScore : a.$4.compareTo(b.$4);
    });
    return scored.map((e) => e.$1).toList();
  }

  /// Canales de artista, VEVO o sello discográfico. YouTube no siempre manda
  /// la insignia de verificado, así que también miramos el nombre del canal.
  static bool _officialChannel(String raw) {
    final channel = _normalize(raw);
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
      'entertainment',
      'music',
    ]) {
      if (channel.contains(mark)) return true;
    }
    return false;
  }

  /// Subidas no oficiales típicas: versiones cantadas por otros, karaokes,
  /// parodias y tributos. Se penalizan, no se eliminan (el usuario puede
  /// quererlas), pero siempre quedan detrás del canal oficial.
  static int _piracyPenalty(String title, String rawAuthor) {
    final text = '${_normalize(title)} ${_normalize(rawAuthor)}';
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
    ]) {
      if (text.contains(word)) penalty += 10;
    }
    return penalty;
  }

  static String _normalize(String value) => value
      .toLowerCase()
      .replaceAll(RegExp(r'[^a-z0-9áéíóúñü ]'), ' ')
      .replaceAll(RegExp(r'\s+'), ' ')
      .trim();

  final Map<String, ({int at, List<MusicAlbum> albums})> _albumSearchCache = {};
  final Map<String, MusicAlbum> _albumCache = {};

  /// Álbumes de YouTube Music (portada, artista y año).
  Future<List<MusicAlbum>> searchAlbums(
    String query, {
    int limit = 20,
    bool fresh = false,
  }) async {
    final q = query.trim();
    if (q.isEmpty) return const [];
    final key = '${q.toLowerCase()}|$limit';
    final cached = _albumSearchCache[key];
    if (!fresh &&
        cached != null &&
        DateTime.now().millisecondsSinceEpoch - cached.at <
            _searchTtl.inMilliseconds) {
      return cached.albums;
    }
    try {
      final albums = await _vision.searchAlbums(q, limit: limit);
      _albumSearchCache[key] = (
        at: DateTime.now().millisecondsSinceEpoch,
        albums: albums,
      );
      _online = true;
      return albums;
    } catch (e) {
      throw YouTubeException(
        _friendly(e, fallback: 'No se pudieron buscar álbumes.'),
      );
    }
  }

  /// Álbum completo con sus canciones.
  Future<MusicAlbum> albumDetail(MusicAlbum album, {bool fresh = false}) async {
    final cached = _albumCache[album.browseId];
    if (!fresh && cached != null && cached.tracks.isNotEmpty) return cached;
    try {
      final detail = await _vision.albumDetail(
        album.browseId,
        artist: album.artist,
        year: album.year,
      );
      if (detail == null) {
        throw YouTubeException('Ese álbum no está disponible.');
      }
      final full = MusicAlbum(
        browseId: album.browseId,
        name: album.name.isNotEmpty ? album.name : detail.name,
        artist: album.artist.isNotEmpty ? album.artist : detail.artist,
        year: album.year > 0 ? album.year : detail.year,
        coverUrl: album.coverUrl.isNotEmpty ? album.coverUrl : detail.coverUrl,
        description: detail.description,
        tracks: detail.tracks,
      );
      _albumCache[album.browseId] = full;
      _online = true;
      return full;
    } catch (e) {
      _online = false;
      if (e is YouTubeException) rethrow;
      throw YouTubeException(
        _friendly(e, fallback: 'No se pudo abrir el álbum.'),
      );
    }
  }

  final Map<String, ({int at, List<Track> tracks})> _radioCache = {};

  /// Canciones parecidas para la radio: usa los "relacionados" de YouTube
  /// (mismo artista y estilo) y, si falla, una búsqueda por artista.
  Future<List<Track>> radioFor(
    Track track, {
    Set<String> exclude = const {},
    int limit = 15,
  }) async {
    final cached = _radioCache[track.id];
    List<Track> pool;
    if (cached != null &&
        DateTime.now().millisecondsSinceEpoch - cached.at <
            const Duration(minutes: 30).inMilliseconds) {
      pool = cached.tracks;
    } else {
      try {
        final items = await _vision.related(track.id, limit: 30);
        pool = items.map(_fromSearch).toList();
        _online = true;
      } catch (_) {
        pool = const [];
      }
      if (pool.length < 5) {
        try {
          final byArtist = await search('${track.cleanArtist} mix', limit: 20);
          pool = [...pool, ...byArtist];
        } catch (_) {}
      }
      if (pool.isEmpty) return const [];
      _radioCache[track.id] = (
        at: DateTime.now().millisecondsSinceEpoch,
        tracks: pool,
      );
    }

    // Solo canciones normales (ni clips de 30 s ni "mixes" de una hora).
    final out = <Track>[];
    final seen = <String>{...exclude, track.id};
    for (final t in pool) {
      if (t.duration < 90 || t.duration > 900) continue;
      if (!seen.add(t.id)) continue;
      out.add(t);
      if (out.length >= limit) break;
    }
    return out;
  }

  /// Radio de gustos: mezcla los "relacionados" de varias semillas (lo último
  /// que escuchaste, tus me gusta y tus descargas) y rellena con mezclas por
  /// artista. Es lo que hace que suene a ti y no solo a una canción.
  Future<List<Track>> tasteRadio({
    required List<Track> seeds,
    Set<String> exclude = const {},
    int limit = 20,
  }) async {
    if (seeds.isEmpty) return const [];
    final picked = <Track>[];
    final seedIds = <String>{};
    for (final seed in seeds) {
      if (seed.id.isEmpty || !seedIds.add(seed.id)) continue;
      picked.add(seed);
      if (picked.length >= 3) break;
    }
    if (picked.isEmpty) return const [];

    final seen = <String>{...exclude, ...seedIds};
    final pools = await Future.wait(
      picked.map(
        (seed) => radioFor(
          seed,
          exclude: seen,
          limit: 10,
        ).catchError((_) => <Track>[]),
      ),
    );

    final out = <Track>[];
    // Mezcla en ronda: una de cada semilla, para no encadenar diez canciones
    // del mismo artista antes de pasar a la siguiente.
    var added = true;
    var round = 0;
    while (added && out.length < limit) {
      added = false;
      for (final pool in pools) {
        if (round >= pool.length) continue;
        final track = pool[round];
        if (seen.add(track.id)) {
          out.add(track);
          added = true;
          if (out.length >= limit) break;
        }
      }
      round++;
      if (round > 30) break;
    }

    // Si las semillas eran muy nicho, probamos mezclas por artista.
    if (out.length < limit) {
      for (final seed in picked) {
        if (out.length >= limit) break;
        final artist = seed.cleanArtist;
        if (artist.isEmpty || artist.toLowerCase() == 'youtube') continue;
        try {
          final more = await search('$artist mix', limit: 14);
          for (final track in more) {
            if (track.duration < 90 || track.duration > 900) continue;
            if (!seen.add(track.id)) continue;
            out.add(track);
            if (out.length >= limit) break;
          }
        } catch (_) {}
      }
    }

    return out;
  }

  Future<Track?> trackInfo(String id) async {
    try {
      final info = await _vision.videoInfo(id);
      if (info != null) {
        _online = true;
        return Track(
          id: id,
          title: info.title,
          artist: info.author,
          thumbnail: _thumbUrl(id),
          duration: info.durationSeconds,
          views: info.views,
        );
      }
    } catch (_) {
      // probamos con la libreria clasica
    }
    try {
      final video = await _yt.videos.get(id);
      _online = true;
      return _toTrack(video);
    } catch (e) {
      _online = false;
      throw YouTubeException(
        _friendly(e, fallback: 'No se pudo obtener la canción.'),
      );
    }
  }

  /// URL de audio lista para reproducir (preferimos m4a/AAC).
  Future<Uri> streamUri(String videoId) async {
    final cachedAt = _streamTime[videoId];
    final cached = _streamCache[videoId];
    if (cached != null &&
        cachedAt != null &&
        DateTime.now().millisecondsSinceEpoch - cachedAt <
            _streamTtl.inMilliseconds) {
      return cached;
    }

    final sw = Stopwatch()..start();
    Object? visionError;

    // Camino principal: cliente VISIONOS (URLs completas, sin límite de 1 MB).
    try {
      final uri = await _vision.audioUri(videoId);
      _streamCache[videoId] = uri;
      _streamTime[videoId] = DateTime.now().millisecondsSinceEpoch;
      _latencyMs = sw.elapsedMilliseconds;
      _online = true;
      return uri;
    } catch (e) {
      visionError = e;
    }

    // Respaldo: la librería clásica (sirve para videos sin restricción).
    try {
      final manifest = await _yt.videos.streamsClient.getManifest(videoId);
      final audios = manifest.audioOnly.toList();
      if (audios.isEmpty) {
        throw YouTubeException('Esta canción no tiene audio disponible.');
      }
      audios.sort(
        (a, b) => b.bitrate.bitsPerSecond.compareTo(a.bitrate.bitsPerSecond),
      );
      final mp4 = audios
          .where((s) => s.container == StreamContainer.mp4)
          .toList();
      final best = mp4.isNotEmpty ? mp4.first : audios.first;
      _streamCache[videoId] = best.url;
      _streamTime[videoId] = DateTime.now().millisecondsSinceEpoch;
      _latencyMs = sw.elapsedMilliseconds;
      _online = true;
      return best.url;
    } catch (_) {
      _online = false;
      if (visionError is YouTubeAudioException) {
        throw YouTubeException(visionError.message);
      }
      throw YouTubeException(
        _friendly(visionError, fallback: 'No se pudo preparar el audio.'),
      );
    }
  }

  Future<Uri> audioUri(String videoId) => streamUri(videoId);

  Future<void> downloadCover(
    String videoId,
    String url,
    String targetPath,
  ) async {
    await _dio.download(
      url,
      targetPath,
      options: Options(
        responseType: ResponseType.bytes,
        receiveTimeout: const Duration(seconds: 30),
      ),
    );
  }

  Track _fromSearch(YouTubeSearchResult item) => Track(
    id: item.id,
    title: item.title,
    artist: item.author,
    thumbnail: _thumbUrl(item.id),
    animatedThumbnail: item.animated,
    channelId: item.channelId,
    isVerified: item.isVerified || KnownArtists.isVerified(item.author),
    duration: item.durationSeconds,
    views: item.views,
  );

  Track _toTrack(Video video) {
    final id = video.id.value;
    return Track(
      id: id,
      title: video.title,
      artist: video.author,
      thumbnail: _thumbUrl(id),
      duration: video.duration?.inSeconds ?? 0,
      views: video.engagement.viewCount,
    );
  }

  /// hq720 no tiene barras negras; si no existe, la UI cae a mqdefault.
  static String _thumbUrl(String id) => 'https://i.ytimg.com/vi/$id/hq720.jpg';

  /// Portada de respaldo (siempre existe, 16:9 sin barras).
  static String fallbackThumbUrl(String id) =>
      'https://i.ytimg.com/vi/$id/mqdefault.jpg';

  String _friendly(Object e, {required String fallback}) {
    final text = e.toString().toLowerCase();
    if (text.contains('socket') ||
        text.contains('connection') ||
        text.contains('timeout')) {
      return 'Sin conexión a internet.';
    }
    if (text.contains('private') ||
        text.contains('unavailable') ||
        text.contains('removed')) {
      return 'Esa canción no está disponible en YouTube.';
    }
    return fallback;
  }

  void dispose() {
    if (_closed) return;
    _closed = true;
    _vision.close();
    try {
      _yt.close();
    } catch (_) {}
  }
}
